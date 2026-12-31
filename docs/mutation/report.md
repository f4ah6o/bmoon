# Blood → MoonBit Transpiler Mutation Measurement & Regression Report

## 1. Executive Summary

- **CP01 増分検証（PR #24 独立代替セット、main 未統合のため別枠集計）**:
  既存テストで見逃した **5 / 5 件** のうち、CP01（`frontend/blood/syntax_test.mbt` 5 テスト）で **5 / 5 件を新規検出**（`0.00%` → `100.00%`、**+100.00 pt**）。
  ※ PR #24（`2d64e1db3a73bdfb6c810f2d4bbecc5eda0e2de9`）および Git 履歴に元の手動変異 5 件の差分は記録されていなかったため、元の手動変異 5 件は **再現不能** と明記し、5 カテゴリ各 1 件の独立代替セット（`docs/mutation/cp01-mutations.json`）で同一本体 SHA の A/B 比較を実施した。
- **最新 `main` 弱点検出・回帰テスト追加（`f4acff93acff68ca4b5ea4cf9298d822c34a151a`、全 26 変異）**:
  既存スイート（A）で見逃した **24 / 26 件** のうち、新規回帰テスト（B: `tools/codegen_regression/main.mbt` 拡張）により **19 件を行動差で新規検出（`killed`）**、さらに **4 件を生成 MoonBit コードの型検証失敗（`gen_compile_fail`）として新規捕捉**、**1 件（`TI-06`）が残存（`survived`）** した。
  - 両側判定可能な非等価共通集合（`n = 22`、`killed` / `survived` のみ）：A `2 / 22 (9.09%)` → B `21 / 22 (95.45%)`、**+86.36 pt**。
  - 全 26 件ベース：A `killed 2 / survived 24` → B `killed 21 / gen_compile_fail 4 / survived 1`（`equivalent_excluded: 0`, `build_fail: 0`, `string_diff_only: 0`, `timeout: 0`, `env_error: 0`, `flaky: 0`）。
  - 既存検出から生存への退行（`A killed → B survived`）は **0 件**。

---

## 2. Scope, Environment & Methodology

- **対象リポジトリ**: `f4ah6o/bmoon` のみ（`f4ah6o/heme`・`context-dot-dev/blood-browser`・既存 open PR #24/#22 は参照専用で無変更）。
- **計測環境**: `moon 0.1.20261207`, `node v18.20.4`（`scripts/mutation_bench.mjs` が `process.getBuiltinModule` 用シムを自動注入）, `git 2.39.5`。
- **計測器**: `scripts/mutation_bench.mjs`
  - 手書き変換器（`frontend/blood/`, `lower/`, `codegen/moonbit/`）のみを変異対象とし、生成済みファイル・外部依存・テスト自体は変異しない。
  - 一時ワークツリーを隔離生成してキャッシュ汚染を防ぎ、各変異ごとに変換器を再ビルドして対象 Blood 入力を毎回再変換（`moon check --target native` + `moon test -v --target native` + `moon run tools/codegen_regression --target js` + `moon check generated/regress_{dep,app} --target native` + `moon test -v generated/regress_app --target native`；通常 CI では `--deny-warn` を併用）。
  - 初回実行前に全変異の置換文字列一意性（exact 1 match）を検証し、隔離一時コピー上での正常終了・異常終了双方の SHA-256 復元検証と最終 `POST_RESTORE_PASS`（無変異ベースライン再通過）チェックを実施。
  - 単体実行（`--id <ID>`）、全件実行（`--all`）、途中再開（`--resume`）、JSON 出力（`--out <path>`）に対応。
  - 重い全変異スイープは通常 CI（`.github/workflows/ci.yml`）には追加せず手動再現専用とし、追加した回帰テスト（`tools/codegen_regression/main.mbt`）のみ通常 CI 対象とする。

---

## 3. CP01 Incremental Verification (Isolated from Latest `main`)

- **参照 PR**: `f4ah6o/bmoon#24`（`test/blood-mootant-cp01`、open・未統合・参照専用）
- **比較対象**:
  - **A（CP01 なし）**: `806e4e41d780fa4eeac73982cd0793aa14d61a6f`
  - **B（CP01 あり）**: `2d64e1db3a73bdfb6c810f2d4bbecc5eda0e2de9`
  - テスト外差分確認: `git diff --name-only 806e4e41d780fa4eeac73982cd0793aa14d61a6f 2d64e1db3a73bdfb6c810f2d4bbecc5eda0e2de9 -- ':!frontend/blood/syntax_test.mbt'` は空（本体コード差分ゼロ）。
- **元変異 5 件の再現性**: PR #24 本文・コミット・レビューコメント・履歴に手動変異 5 件の差分は未記録のため **再現不能**。5 カテゴリ各 1 件の独立代替セット（`docs/mutation/cp01-mutations.json`）を使用。

| Category | ID | Target (`path` / `function`) | A (No CP01) | B (With CP01) | Failing Test (B) |
| --- | --- | --- | --- | --- | --- |
| 識別子/基数/位置 | `CP01-M1` | `frontend/blood/lexer.mbt` `is_oct_digit` (`<= '7'` → `< '7'`) | survived | **killed** | `frontend/blood/syntax_test.mbt:2` |
| 範囲端点 | `CP01-M2` | `frontend/blood/parser_expr.mbt` `parse_range_expr` (prefix `..=` → `false`) | survived | **killed** | `frontend/blood/syntax_test.mbt:21` |
| 優先順位/結合 | `CP01-M3` | `frontend/blood/parser_expr.mbt` `parse_binary_expr` (`prec + 1` → `prec`) | survived | **killed** | `frontend/blood/syntax_test.mbt:36` |
| cast/pattern/catch | `CP01-M4` | `frontend/blood/parser_expr.mbt` `parse_binary_expr` (`min_prec <= 11` → `<= 9`) | survived | **killed** | `frontend/blood/syntax_test.mbt:51` |
| 区切りエラー回復 | `CP01-M5` | `frontend/blood/parser.mbt` `consume_balanced` (`found >= 0` → `found > 0`) | survived | **killed** | `frontend/blood/syntax_test.mbt:72` |

- **CP01 集計**:
  - 両側判定可能な非等価共通集合（`n = 5`）：A `0 / 5 (0.00%)` → B `5 / 5 (100.00%)`、改善幅 **+100.00 pt**。
  - A → B 4 遷移: `killed→killed: 0`, `survived→killed: 5`, `killed→survived: 0`, `survived→survived: 0`。
  - 既検出: 0 件 / 新規検出: 5 件 / 除外: 0 件 / 未判定: 0 件。
  - 所要時間: A `7,189 ms`（ベースライン含む）, B `6,866 ms`（`POST_RESTORE_PASS`）。

---

## 4. Latest `main` A/B Mutation Measurement

- **固定本体 SHA**: `f4acff93acff68ca4b5ea4cf9298d822c34a151a`（計測開始時点の最新 `main`、選定表 `docs/mutation/main-mutations.json` 全 26 件固定。後続の Phase 5C コミット `2ff9ced6286a63afb5dbb58c33fa8efb5d279483` は CLI / `pipeline` のみ追加で `frontend/blood/`, `lower/`, `codegen/moonbit/`, `tools/codegen_regression/` は無変更）。
- **比較条件**: 同一本体・同一 26 変異・同一ツールチェーン・同一範囲（全パッケージ `moon check --target native` / `moon test -v --target native` + `tools/codegen_regression` 再変換・`moon check generated/regress_{dep,app} --target native`・`moon test -v generated/regress_app --target native`）。

### 4.1 Domain Breakdown & Scores

| Domain | Total | A (`killed` / `survived`) | B (`killed` / `survived` / `gen_compile_fail`) | Common Decidable `n` | Score A | Score B | Delta (pt) |
| --- | ---: | --- | --- | ---: | ---: | ---: | ---: |
| Emitter | 12 | 1 / 11 | 12 / 0 / 0 | 12 | 8.33% | 100.00% | +91.67 pt |
| Type Inference & Conversion | 8 | 0 / 8 | 3 / 1 / 4 | 4 | 0.00% | 75.00% | +75.00 pt |
| Mutability & Pass-by-Ref | 6 | 1 / 5 | 6 / 0 / 0 | 6 | 16.67% | 100.00% | +83.33 pt |
| **Total** | **26** | **2 / 24** | **21 / 1 / 4** | **22** | **9.09%** | **95.45%** | **+86.36 pt** |

- **A → B 遷移内訳**:
  - 共通判定集合（`n = 22`）: `killed → killed: 2`（`EM-01`, `MR-01`）, `survived → killed: 19`, `killed → survived: 0`, `survived → survived: 1`（`TI-06`）。
  - 共通判定集合外: `survived → gen_compile_fail: 4`（`TI-01`, `TI-04`, `TI-05`, `TI-07`）。
  - その他分類: `string_diff_only: 0`, `build_fail: 0`, `timeout: 0`, `env_error: 0`, `flaky: 0`, `equivalent_excluded: 0`。
- **総所要時間**: A `89,351 ms`（ベースライン `6,155 ms`）, B `92,401 ms`（ベースライン `6,258 ms`）、いずれも `POST_RESTORE_PASS`。

### 4.2 Per-Mutation Results (A → B)

| ID | Domain | Target | A | B | Evidence (Failing Test / Actual Diff / Compiler Error) |
| --- | --- | --- | --- | --- | --- |
| `EM-01` | Emitter | `lower/lower.mbt` `defers.rev_in_place()` | killed | killed | `lower/lower_test.mbt:86` (既存検出) |
| `EM-02` | Emitter | `emit_expr.mbt` `For` typed `..=` → `..<` | survived | **killed** | `assertion failed: (typed_sum == 10) \| lhs=6 rhs=10` |
| `EM-03` | Emitter | `emit_expr.mbt` `Index` range `..=` `+1` drop | survived | **killed** | `assertion failed: (@runtime.len(sub) == 3UL) \| lhs=2 rhs=3` |
| `EM-04` | Emitter | `emit_expr.mbt` `Assign` tuple `.1` → `.0` | survived | **killed** | `assertion failed: (pair.0 == 10)` |
| `EM-05` | Emitter | `emit_expr.mbt` `Assign` `^=` → `\|` | survived | **killed** | `assertion failed: (bits == 6) \| lhs=14 rhs=6` |
| `EM-06` | Emitter | `emit_expr.mbt` `Assign` `>>=` → `<<` | survived | **killed** | `assertion failed: (shifted == 8) \| lhs=128 rhs=8` |
| `EM-07` | Emitter | `emit_expr.mbt` `Binary` str `<=` → `<` | survived | **killed** | `assertion failed: (@runtime.str_lt(s1, s2))` |
| `EM-08` | Emitter | `emit_expr.mbt` `ListComp` guard invert | survived | **killed** | `assertion failed: (@runtime.len(evens) == 2UL) \| lhs=3 rhs=2` |
| `EM-09` | Emitter | `emit_expr.mbt` `char_lit_to_int_str` `\t` `9`→`10` | survived | **killed** | `assertion failed: (tab_code == 9) \| lhs=10 rhs=9` |
| `EM-10` | Emitter | `emit_expr.mbt` `sanitize_mbt_str_lit` `\0`→`0` | survived | **killed** | `assertion failed: (nul_str != "a0b")` |
| `EM-11` | Emitter | `emit_expr.mbt` `Range` untyped `..=` → `..<` | survived | **killed** | `assertion failed: (untyped_sum == 10)` |
| `EM-12` | Emitter | `emit_expr.mbt` `Unary ~` → `-` | survived | **killed** | `assertion failed: (-(v) == -6) \| lhs=-5 rhs=-6` |
| `TI-01` | Type | `emit_expr.mbt` `emit_int_lit` `u64` `UL`→`L` | survived | **gen_compile_fail** | `Error [4014]: (@runtime.to_u64(10U) < 20L)` (wanted `UInt64`, got `Int64`) |
| `TI-02` | Type | `emit_expr.mbt` `emit_int_lit` `u32` `U`→`""` | survived | **killed** | `assertion failed: (hi32 > 0)` (signed 32-bit overflow wrap to negative) |
| `TI-03` | Type | `emit_expr.mbt` `emit_float_lit` `f32`→`f64` | survived | **killed** | `assertion failed: (f32_val == 1.0) \| lhs=1.00000001 rhs=1` (f32 rounding lost) |
| `TI-04` | Type | `emit_expr.mbt` `infer_expr_type` `u32`→`I32` | survived | **gen_compile_fail** | `Error [4014]: (10U < 20UL)` (missed widening coercion) |
| `TI-05` | Type | `emit_expr.mbt` `infer_expr_type` `Binary`→`Infer` | survived | **gen_compile_fail** | `Error [4014]: ((10U + 5U) < 20UL)` (missed widening coercion on binop) |
| `TI-06` | Type | `emit_expr.mbt` `emit_expr_with_hint` `Binary`→`Infer` | survived | **survived** | MoonBit の双方向整数リテラル型推論が `let hinted_byte : Byte = (10 + 20)` で吸収 |
| `TI-07` | Type | `emit_expr.mbt` `Binary` mixed unsigned cmp | survived | **gen_compile_fail** | `Error [4014]: (10U < 20UL)` (mixed `UInt` vs `UInt64` mismatch) |
| `TI-08` | Type | `emit_expr.mbt` `blood_type_size_align` tail pad | survived | **killed** | `assertion failed: (9UL == 16UL) \| lhs=9 rhs=16` (`size_of::<PaddedPair>()`) |
| `MR-01` | Mut/Ref | `lower/lower.mbt` `pass_by_ref` → `false` | killed | killed | `bmoon_test.mbt:37`, `lower/lower_test.mbt:122` (既存検出) |
| `MR-02` | Mut/Ref | `emit_expr.mbt` `Call` `ref_binds` write-back | survived | **killed** | `assertion failed: (counter == 15) \| lhs=10 rhs=15` |
| `MR-03` | Mut/Ref | `emit_expr.mbt` `needs_value_copy` → `false` | survived | **killed** | `assertion failed: (a.x == 1) \| lhs=99 rhs=1` (aliasing mutation) |
| `MR-04` | Mut/Ref | `emit_expr.mbt` `ArrayRepeat` struct copy | survived | **killed** | `assertion failed: (arr[1].x == 1) \| lhs=42 rhs=1` (shared element ref) |
| `MR-05` | Mut/Ref | `emit_expr.mbt` `std.slice.to_vec` `.copy()` drop | survived | **killed** | `assertion failed: (@runtime.len(orig) == 2UL) \| lhs=3 rhs=2` |
| `MR-06` | Mut/Ref | `emit_expr.mbt` `Call` forward `ref_params` | survived | **killed** | `assertion failed: (counter == 22) \| lhs=15 rhs=22` |

### 4.3 Remaining Survived ID & Track 2 Follow-up (`TI-06` Killed -> 22/22, 100.00%)

- **Initial measurement (`f4acff93`)**: `TI-06` (`emit_expr_with_hint` Binary `lhint`/`rhint` -> `@ir.Infer`) survived because `let hinted_byte: u8 = 10 + 20` emitted an explicit `: Byte` annotation that MoonBit's bidirectional integer inference absorbed.
- **Track 2 resolution**: Added `TI-06 behavioral kill: binary type-hint propagation without outer annotation` in `tools/codegen_regression/main.mbt` using `let xs = Vec.filled<u64>(1, (1 << 31) + 0); assert std.text.show(xs[0]) == "2147483648"`. Without an outer type annotation on `xs`, dropping `lhint`/`rhint` causes `(1 << 31) + 0` to infer as signed 32-bit `Int` (`-2147483648`) and fail behaviorally at `gen_test_app` (`status=killed`), bringing the common decidable mutation suite to **22 / 22 (100.00%)**.

---

## 5. Real Unmutated Bugs Discovered (Strictly Separated from Artificial Mutations)

回帰テスト構築中に無変異の最新 `main` で発見した実バグ 2 件（本 PR では本体コードを修正せず、最小再現のみ記録する）：

1. **実バグ #1: タプル要素への直接代入のみの変数で `mut` 推論漏れ**
   - 最小再現:
     ```blood
     let mut pair: (i32, i32) = (10, 20)
     pair.1 = 99
     ```
   - 現象: 生成された MoonBit コードが `Error: [4087] The variable pair is not mutable` でコンパイル失敗。
   - 推定箇所: `codegen/moonbit/emit_expr.mbt` の `stmt_directly_mutates_var` が `Assign("=", Field(Var(v), "0"|"1"|"2"|"3"), _)` を直接変更として認識していない。
   - 回帰テストでの回避: `let mut pair: (i32, i32) = (0, 0); pair = (10, 20); pair.1 = 99` により `EM-04`（タプル要素更新のインデックス誤り）を独立検証。

2. **実バグ #2: `u8` サフィックス付き整数リテラルが `assert` 比較内で `Byte` にならず `Int` に落ちる**
   - 最小再現:
     ```blood
     let hinted_byte: u8 = 10 + 20
     assert hinted_byte == 30u8
     ```
   - 現象: 生成された MoonBit コードが `Error: [4014] Expr Type Mismatch (has type : Int, wanted : Byte)` でコンパイル失敗。
   - 推定箇所: `codegen/moonbit/emit_expr.mbt` の `emit_int_lit("30u8")` がサフィックス `u8` を剥がして無修飾の `"30"` を出力し、`assert` が生成する `{ let _a = hinted_byte; let _b = 30; ... }` の `_b` に型注釈が付かないため `Int` と推論される。
   - 回帰テストでの回避: `let expected_byte: u8 = 30; assert hinted_byte == expected_byte`。

---

## 6. Reproducible Commands

```bash
# 1. CP01 A/B incremental verification (isolated from main)
node scripts/mutation_bench.mjs --catalog docs/mutation/cp01-mutations.json --suite cp01 --all --label cp01_A --out /tmp/cp01_A.json
node scripts/mutation_bench.mjs --catalog docs/mutation/cp01-mutations.json --suite cp01 --all --label cp01_B --out /tmp/cp01_B.json

# 2. Latest main A/B measurement (full 26 mutations, or single ID / resume)
node scripts/mutation_bench.mjs --catalog docs/mutation/main-mutations.json --suite main --all --label main_B --out /tmp/main_B.json
node scripts/mutation_bench.mjs --catalog docs/mutation/main-mutations.json --suite main --id EM-05 --out /tmp/em05.json
node scripts/mutation_bench.mjs --catalog docs/mutation/main-mutations.json --suite main --all --resume --out /tmp/main_B.json

# 3. Normal CI verification (no heavy mutation sweep)
moon check --deny-warn && moon test --target all
moon run --target js tools/codegen_regression
moon check --deny-warn generated/regress_dep
moon check --deny-warn generated/regress_app
moon test --target all generated/regress_app
```
