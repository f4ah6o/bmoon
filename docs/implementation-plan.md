# `bmoon` 実装方針

## 1. ゴールと制約

### 最終ゴール
[`context-dot-dev/blood-browser`](https://github.com/context-dot-dev/blood-browser) の JavaScript エンジン（`pkg/engine/js/`）を **無改造** で Pure MoonBit コードへトランスパイルし、生成コードが `moon check --deny-warn` および全ターゲット（`native` / `js` / `wasm` / `wasm-gc`）でのテストを通過すること。

- **検証対象 Pinned Commit**: `b19ecb0e0e1c3501ef0f910569a9e6e826faf8fb`（2026-12-28）
- **対象ファイル群**: `pkg/engine/js/*.blood`（Stage 0 時点で約 180 ファイル、最大 `bytecode.blood` 2,278 行 / `intl_data.blood` 1,645 行 / `interpreter.blood` 1,522 行）

### 設計制約
- **Pure MoonBit / ゼロ FFI**: トランスパイラ本体および生成コードが依存するランタイムシムは Pure MoonBit で実装し、全ターゲット（`js` / `wasm` / `wasm-gc` / `native`）で動作させる。ファイル I/O を伴う CLI エントリポイントのみ最小限のホスト境界に閉じ込める。
- **無改造原則**: `blood-browser` 側の `.blood` ソースには一切パッチを当てない。変換不能な構文・意味論はすべて `bmoon` 側で解決する。
- **非ゴール（初期フェーズ）**: `pkg/paint` / `pkg/layout` / `pkg/netio` などブラウザ全体の変換は初期スコープ外とする（ただし設計上は汎用 Blood トランスパイラとして拡張可能にする）。

---

## 2. Blood の破壊的変更に耐えるアーキテクチャ

Blood は開発途上の言語であり、今後も構文・標準ライブラリ・エフェクト仕様に破壊的変更が入る前提でパイプラインを設計する。

```text
.blood ソース
  │
  ▼
frontend/blood   (Dialect-aware Lexer / Parser / Surface AST)
  │              ← Blood の構文変更・キーワード追加をここで隔離
  ▼
lower            (名前解決 / 型推論 / 脱糖: mut, fails, needs, defer)
  │
  ▼
ir               (構文非依存 Core IR)
  │              ← Blood 側の仕様変更から安定した中間表現
  ▼
codegen/moonbit  (Pure MoonBit .mbt / moon.pkg 出力)
  │
  ▼
runtime          (Pure MoonBit std.* 互換シム)
```

### 破壊的変更への具体的な対策
1. **Surface AST と Core IR の厳格な分離**: `codegen/moonbit` は `ir` のみを参照し、`frontend/blood` の構文詳細に依存しない。
2. **`BloodDialect` によるバージョン隔離**: セミコロン省略規則、デフォルト可変 `let`、エフェクト構文の揺れなどを `BloodDialect` の設定として切り出し、必要に応じて複数リビジョンの Blood を共存可能にする。
3. **Pinned Corpus + Drift Detection**:
   - 通常 CI では固定コミット SHA を対象に決定論的なラチェット（Parse 率 / Compile 率 / Test 合格数）を検証する。
   - 上流追従時は別ジョブ（手動 `workflow_dispatch` 等）で最新 HEAD との差分を検出し、破壊箇所を `frontend/blood` または `runtime` に局所化して取り込む。

---

## 3. Blood → MoonBit 変換方針（Stage 0 実測ベース）

Stage 0 の棚卸しで確認された `pkg/engine/js/` の主要機能ごとに、MoonBit への写像方針を以下に定める。

| Blood 機能 | 出現規模・特徴 | MoonBit への変換方針 |
|---|---|---|
| **Namespace** | `js`, `js.parse`, `js.wasm`, `js.regexp`, `js.num`, `js.date`, `js.big`, `js.json`, `js.ast`, `js.sym` | MoonBit パッケージ（または名前空間プレフィックス付きサブパッケージ）へ分割出力し、`moon.pkg` の `import` を自動生成する。循環参照がある名前空間ペアは同一パッケージへ統合するオプションを用意する。 |
| **基本型・複合型** | `u8`/`u16`/`u32`/`u64`/`i32`/`i64`/`f64`/`bool`/`str`, `Vec<T>`, `[T; N]`, `.Variant` | `Byte`/`UInt16`/`UInt`/`UInt64`/`Int`/`Int64`/`Double`/`Bool`/`String`、`Array[T]`、`FixedArray[T]` へ写像。省略バリアント `.Variant` は型推論で親 `enum` 型を補完する。 |
| **所有権・可変性** | `let`（デフォルト可変）、`mut`（仮引数・呼出側 `f(mut x)` で 5,475 箇所）、`move`（292 箇所） | MoonBit の GC モデルへ落とす。`let` は再代入の有無を解析し必要なもののみ `let mut` 化。`struct` / `Array` の `mut` 引数は可変フィールド・参照渡しとしてそのまま渡し、プリミティブ値型の `mut` 引数は `Ref[T]` 渡し（呼出側で一時 `Ref` 生成＋書き戻し）へ変換。`move` は所有権チェック不要のため式本体へ脱糖。 |
| **エラー処理** | `fails { ... }`（674 箇所）、`?`、`??`、`try { ... } catch { ... }`（331 箇所）、式位置 `try expr` | MoonBit の `suberror` + `raise` / `try` / `catch` へ写像。複数エラー型の和集合はモジュール共通または関数別 `suberror` に統合。`??` は `try?` / `catch` のフォールバック式へ展開。式位置の `try expr` は `Result[T, E]` を返す `try?` へ変換。 |
| **エフェクト・サービス** | `needs { ... }`（34 箇所）、`provide`（7）、`effect`（12）、`handler`（38）、`perform`（3）、`resume`（4）、`with`（259） | 1) `needs { ... }` / `provide` は明示的コンテキスト引数（ハンドラ構造体またはトレイトオブジェクト）として関数シグネチャへ引き回す。2) `effect` / `perform` / `resume` は `pkg/engine/js` 内での出現数が極めて限定的なため、まず継続が tail-resumptive か否かを分類し、tail-resumptive はクロージャ／コールバック呼び出しへ、非 tail-resumptive が必要な場合のみステートマシン変換を導入する。 |
| **制御構文・リソース** | `for i in 0..n`、`while`、`loop`、`match`、`defer`（224 箇所） | `defer` はスコープの正常終了・`return`・`break`・`continue`・`raise` 全出口で逆順実行されるよう `try { ... } finally` 相当（`try` / `catch` で再送出）へ脱糖。 |
| **数値演算・属性** | `@overflow`（105 箇所）、`@inline`（249）、`@derive`（118）、`@cold`（14）、`@repr`（3）、`@budget`（3） | `@overflow` はラップ／飽和演算ヘルパへ変換（Wasm / 数値演算の厳密性維持）。`@derive` は MoonBit の `#derive(...)` へ対応付け。最適化ヒント系（`@inline`, `@cold`）は無視またはコメント保持。`@budget(max_heap_allocs: N)` は generic 互換モードで関数・テスト宣言の先頭に `@runtime.perf_budget_unverified(name, N)` ガードを出力し、計測不能なテストを UNVERIFIED として明示集計する（blood-browser 互換モードの生成物は従来と同一）。 |
| **リテラル** | 文字列補間 `"$x"` / `"${expr}"`、バイト列 `b"..."`、文字 `'a'` | 文字列補間は `StringBuilder` または MoonBit の `"\{expr}"` へ変換。`b"..."` は `Bytes` / `FixedArray[Byte]` リテラルへ変換。 |

---

## 4. Runtime Shim (`runtime`) と外部境界

`pkg/engine/js/` を単体でビルド・実行可能にするため、以下の外部依存を `runtime` パッケージ群として Pure MoonBit で提供する。

1. **Blood 標準ライブラリ (`std.*`)**:
   - `std.bytes` (`Bytes`, ビュー操作)
   - `std.num` (数値パース・ビット変換・IEEE 754 操作)
   - `std.json` (エンコード／デコード補助)
   - `std.perf` (`now_ns` 等の時計抽象 — 決定論テスト時はモック差し替え可能)
   - `std.sys` / `std.os` (`IoError`, `Env`, `Fs`, `Stdio` — エフェクト／ホスト境界として注入可能)
2. **ブラウザ内他パッケージ境界 (`pkg/base`, `pkg/engine/web`, `pkg/unorm` 等)**:
   - Stage 1 完了時点で `pkg/engine/js/` からの外部参照シンボルを全量抽出し、必要最小限の依存パッケージ（`pkg/base` 等）をそのままトランスパイル対象に含めるか、ホスト境界インターフェースとして切り出すかを決定する。

---

## 5. 段階的マイルストーンと CI ラチェット

各ステージに定量的な通過ゲート（CI ラチェット）を設け、一度到達した水準を下げない運用とする。

### Stage 0: 棚卸しと基盤構築（完了）
- `f4ah6o/bmoon` モジュール・パッケージ骨格、CI（`moon check --deny-warn`, `moon test --target all`）
- `context-dot-dev/blood-browser` の自動棚卸しと SHA 固定（`docs/stage0-inventory.md`）

### Stage 1: Frontend 100% 無改造パース
- **実装内容**:
  - `frontend/blood` の Lexer 完全化（全演算子・リテラル・ネスト補間文字列・`b"..."`・`'a'`・コメント）
  - `frontend/blood` の Surface AST & 再帰下降 Parser（エラー回復付き）
  - ゼロ FFI で動作するコーパス検証ランナー（JS ターゲットまたは最小 CLI）
- **通過ゲート**:
  - `pkg/engine/js/*.blood` 全ファイルで `Unknown` トークン **0 件**
  - `pkg/engine/js/*.blood` 全ファイルで Parse 成功率 **100%**（CI ラチェット化）
  - 外部参照（`std.*` / 他パッケージ）の完全インベントリを自動出力

### Stage 2: 名前解決・型推論・Lowering (`surface_ast` → `ir`)
- **実装内容**:
  - 複数ファイル・複数 `namespace` にまたがるシンボルテーブル構築
  - `.Variant` 省略解決、ジェネリクス・メソッド解決、`mut` 引数解析
  - `defer` / `fails` / `needs` / `try`・`catch` / 文字列補間の Core IR への脱糖
- **通過ゲート**:
  - `pkg/engine/js/*.blood` 全ファイルの Lowering エラー **0 件**
  - 主要 Blood 構文ごとの IR スナップショットテスト整備

### Stage 3: Codegen + Runtime Shim によるコンパイル 100%
- **実装内容**:
  - `codegen/moonbit` によるマルチパッケージ `.mbt` + `moon.pkg` 生成
  - `runtime` の Pure MoonBit 実装
  - 必要最小限の依存パッケージ（`pkg/base` 等）の同時変換
- **通過ゲート**:
  - 無改造の `pkg/engine/js/` から生成された MoonBit プロジェクトが `moon check --deny-warn` を **エラー・警告ゼロ** で通過

### Stage 4: 差分実行検証（Differential Testing）
- **実装内容**:
  - `pkg/engine/js/*_tests.blood` の変換・実行
  - JS 評価スモークテスト（算術、クロージャ、オブジェクト、配列、RegExp、Promise、JSON、Wasm サブセット等）の実行
- **通過ゲート**:
  - 生成 JS エンジンの実行結果が `native` / `js` / `wasm-gc` の各 MoonBit ターゲット間で完全一致
  - 代表的な JS テストケースで期待出力と一致

---

## 6. MoonBit 開発規約

[`moonbitlang/skills`](https://github.com/moonbitlang/skills) および `AGENTS.md` に準拠する。

- **ブロック構造**: トップレベル定義は `///|` で区切る。
- **品質ゲート**: 変更ごとに `moon check --deny-warn`、`moon test --target all`、`moon fmt`、`moon info` を確認する。
- **テスト記述**:
  - 仕様が確定した出力は `assert_eq` / `assert_true` を用いる。
  - AST / IR などの構造化デバッグ出力のスナップショットは `#derive(Debug)` + `debug_inspect` を用いる（デバッグ目的で `Show` を乱用しない）。
  - ブラックボックステスト（`*_test.mbt`）ではパッケージ修飾（`@bmoon.*`, `@blood.*` 等）を明示する。
