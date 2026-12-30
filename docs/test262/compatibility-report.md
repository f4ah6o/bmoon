# Test262 ECMAScript Compatibility Report (`bmoon-js` Native)

## 1. Execution Configuration & Provenance

| Item | Value |
| --- | --- |
| Engine under test | Pure MoonBit `bmoon-js` standalone native CLI (`packages/bmoon_js/cmd/bmoon_js`, `--target native --release`) |
| Upstream Blood commit | `b19ecb0e0e1c3501ef0f910569a9e6e826faf8fb` (`context-dot-dev/blood-browser`, unmodified) |
| Pinned `tc39/test262` commit | `3bdf15a6e251c469fea90cc613486b84272785a7` (unmodified) |
| Target suites | `test/language/`, `test/built-ins/` (`*_FIXTURE.js` excluded) |
| Strictness mode | `default` (1 variant per test file: `onlyStrict` -> strict, `noStrict` -> non-strict, `raw` -> raw, otherwise non-strict; `--mode both` supported for local dual-mode runs) |
| Timeout & memory limits | VM timeout `3000 ms` (`--timeout-ms 3000`; raised from `1500 ms` after post-merge runner CPU jitter caused 1 borderline timeout in `language/literals`), OS hard-kill grace `+1500 ms` (`SIGKILL`), VM heap limit `128 MiB` (`--heap-limit 134217728`) |
| Isolation & purity | Per-test OS process via stdin (`bmoon_js --test262 --json-result ... -`). Zero fallback to Node.js/V8/QuickJS; zero test-name-dependent branching. |
| Baseline CI run | GitHub Actions `test262` run `#2` (`52674617843`), `ubuntu-latest`, 4 workers, wall time `304.76 s`, artifact `test262-native-report` (`18209372067`) |

## 2. Frontmatter & `$262` Host Boundary Specification

The harness (`scripts/run_test262.mjs`) parses Test262 YAML frontmatter (`/*--- ... ---*/`) and enforces the following rules:

- **`flags`**:
  - `module`: Classified as `SKIP` (`skipReason: module_flag`, cause `harness_host_unsupported`) because `bmoon-js` CLI evaluates classic scripts rather than ES module graphs.
  - `raw`: Executed verbatim with no harness includes and no `"use strict"` prologue.
  - `onlyStrict`: Prepends `"use strict";` before harness includes and test source.
  - `noStrict`: Executed without `"use strict";`.
  - `async`: Appends `harness/doneprintHandle.js` and requires `Test262:AsyncTestComplete` on stdout (and absence of `Test262:AsyncTestFailure:`) for `PASS`.
- **`includes`**: Prepends `harness/assert.js`, `harness/sta.js`, plus all listed harness files in order (missing include -> `SKIP`).
- **`negative` (`phase` / `type`)**:
  - For non-`raw` tests, the harness inserts `console.log("__BMOON_T262_RUNTIME__");` between the harness includes and test source to distinguish early parse errors (`observedPhase === "parse"`) from runtime errors (`observedPhase === "runtime"`) without modifying engine internals.
  - `phase: parse` requires a parse-phase error matching `negative.type`.
  - `phase: runtime` / `phase: resolution` requires a runtime-phase error (or `Test262:AsyncTestFailure:` for `async` tests) matching `negative.type`.
- **`features`**: Preserved per test for root-cause attribution (never used to silently skip runnable tests).
- **`$262` Host Hook (`packages/bmoon_js/cmd/bmoon_js/main.mbt`, opt-in `--test262`)**:
  - Provides `globalThis.print` (delegates to `console.log`), `$262.global` (`globalThis`), `$262.evalScript` (indirect eval), and `$262.gc` (no-op).
  - Throws explicit host errors for `$262.createRealm` and `$262.detachArrayBuffer` (`bmoon-js host: ... unsupported`) so host-boundary gaps are transparently classified under `harness_host_unsupported`.

## 3. Overall Results (Strict 5-Status Accounting)

Invariant: `PASS + FAIL + SKIP + TIMEOUT + NOT_RUN === TOTAL` (`46053 + 1102 + 832 + 8 + 0 === 47995`).

| Scope | Total | Executed | PASS | FAIL | SKIP | TIMEOUT | NOT_RUN | Pass Rate (Executed) | Pass Rate (Total) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **All (`language` + `built-ins`)** | **47,995** | **47,163** | **46,053** | **1,102** | **832** | **8** | **0** | **97.65%** | **95.95%** |
| `language` | 23,987 | 23,168 | 22,724 | 444 | 819 | 0 | 0 | 98.08% | 94.73% |
| `built-ins` | 24,008 | 23,995 | 23,329 | 658 | 13 | 8 | 0 | 97.22% | 97.17% |

## 4. Failure & Skip Root-Cause Classification

Every non-`PASS` result (`1,102 FAIL + 832 SKIP + 8 TIMEOUT = 1,942`) is deterministically attributed to one of five causes:

| Cause | Count | Share of Non-PASS | Description & Key Drivers |
| --- | ---: | ---: | --- |
| `harness_host_unsupported` | 1,277 | 65.76% | `832` ES module tests (`flags: [module]`) skipped + `445` failures requiring unsupported host hooks (`$262.createRealm`, `$262.detachArrayBuffer`, `$262.agent`, `IsHTMLDDA`). |
| `builtins_runtime` | 322 | 16.58% | Runtime semantic/built-in mismatches and dynamic-import fixture resolution failures (`Failed to resolve module specifier './..._FIXTURE.js'`), plus `Atomics`/`Proxy`/`TypedArray`/`String`/`RegExp` edge cases. |
| `upstream_blood_constraint` | 223 | 11.48% | Newer/optional ECMAScript proposal gaps or upstream Blood limitations (e.g. `decorators`, `import-attributes`/`json-modules`, `Temporal`/`Float16Array` edge cases) plus `8` VM/hard timeouts on exhaustive loops (`decodeURI`, `decodeURIComponent`, `TypedArray`, `Array`). |
| `syntax_parser` | 120 | 6.18% | Lexer/parser gaps, predominantly Unicode 10–16 `ID_Start`/`ID_Continue` identifier tables (`language/identifiers/*`, 116 failures) and restricted-global parse-vs-runtime phase differences (`language/global-code/*`). |
| `transpiler_shim` | **0** | **0.00%** | Native crashes (`SIGSEGV`/`SIGABRT`), non-JSON crashes, or MoonBit runtime panics (`PanicError` / `unreachable` / out-of-bounds). Zero occurrences across all 47,163 executed tests. |

### Representative Failure & Skip Examples (from `summary.json`)

- **`syntax_parser`**
  - `language/global-code/decl-lex-restricted-global.js` (`FAIL`, `wrong_runtime_error`): `Expected runtime SyntaxError, got parse SyntaxError: Identifier 'undefined' has already been declared`
  - `language/identifiers/other_id_start.js` (`FAIL`, `unexpected_parse_error`): `SyntaxError: Invalid or unexpected token`
  - `language/identifiers/part-unicode-10.0.0-escaped.js` (`FAIL`, `unexpected_parse_error`): `SyntaxError: Invalid Unicode escape sequence`
- **`builtins_runtime`**
  - `language/expressions/dynamic-import/assignment-expression/array-literal.js` (`FAIL`, `async_test_failure`, features: `dynamic-import`): `Test262:AsyncTestFailure:TypeError: Failed to resolve module specifier './module-code_FIXTURE.js'`
- **`upstream_blood_constraint`**
  - `language/expressions/class/decorator/syntax/valid/decorator-call-expr-identifier-reference.js` (`FAIL`, `unexpected_parse_error`, features: `class`, `decorators`): `SyntaxError: Invalid or unexpected token`
  - `language/expressions/dynamic-import/import-attributes/2nd-param-with-type-text.js` (`FAIL`, `async_test_failure`, features: `dynamic-import`, `import-attributes`, `import-text`): `Test262:AsyncTestFailure:TypeError: Failed to resolve module specifier './2nd-param_FIXTURE.json'`
- **`harness_host_unsupported`**
  - `language/comments/hashbang/module.js` (`SKIP`, `module_flag`)
  - `language/eval-code/indirect/realm.js` (`FAIL`, `unexpected_runtime_error`, features: `cross-realm`): `Error: bmoon-js host: $262.createRealm unsupported`
- **`transpiler_shim`**
  - None (`0` crashes / `0` MoonBit panics).

## 5. Category-by-Category Compatibility Breakdown

### `language/*` (28 categories)

| Category | Total | PASS | FAIL | SKIP | TIMEOUT | Pass Rate (Exec) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `language/arguments-object` | 263 | 263 | 0 | 0 | 0 | 100.00% |
| `language/asi` | 102 | 102 | 0 | 0 | 0 | 100.00% |
| `language/block-scope` | 145 | 145 | 0 | 0 | 0 | 100.00% |
| `language/comments` | 52 | 51 | 0 | 1 | 0 | 100.00% |
| `language/computed-property-names` | 48 | 48 | 0 | 0 | 0 | 100.00% |
| `language/destructuring` | 19 | 19 | 0 | 0 | 0 | 100.00% |
| `language/directive-prologue` | 62 | 62 | 0 | 0 | 0 | 100.00% |
| `language/eval-code` | 347 | 342 | 1 | 4 | 0 | 99.71% |
| `language/export` | 3 | 0 | 0 | 3 | 0 | 0.00% |
| `language/expressions` | 11,241 | 10,877 | 295 | 69 | 0 | 97.36% |
| `language/function-code` | 217 | 217 | 0 | 0 | 0 | 100.00% |
| `language/future-reserved-words` | 55 | 55 | 0 | 0 | 0 | 100.00% |
| `language/global-code` | 42 | 33 | 9 | 0 | 0 | 78.57% |
| `language/identifier-resolution` | 14 | 14 | 0 | 0 | 0 | 100.00% |
| `language/identifiers` | 268 | 152 | 116 | 0 | 0 | 56.72% |
| `language/import` | 129 | 6 | 0 | 123 | 0 | 100.00% |
| `language/keywords` | 25 | 25 | 0 | 0 | 0 | 100.00% |
| `language/line-terminators` | 41 | 34 | 7 | 0 | 0 | 82.93% |
| `language/literals` | 536 | 536 | 0 | 0 | 0 | 100.00% |
| `language/module-code` | 601 | 2 | 1 | 598 | 0 | 66.67% |
| `language/punctuators` | 11 | 11 | 0 | 0 | 0 | 100.00% |
| `language/reserved-words` | 27 | 26 | 0 | 1 | 0 | 100.00% |
| `language/rest-parameters` | 21 | 21 | 0 | 0 | 0 | 100.00% |
| `language/source-text` | 1 | 1 | 0 | 0 | 0 | 100.00% |
| `language/statementList` | 80 | 80 | 0 | 0 | 0 | 100.00% |
| `language/statements` | 9,457 | 9,425 | 12 | 20 | 0 | 99.87% |
| `language/types` | 113 | 110 | 3 | 0 | 0 | 97.35% |
| `language/white-space` | 67 | 67 | 0 | 0 | 0 | 100.00% |

### `built-ins/*` (64 categories)

| Category | Total | PASS | FAIL | SKIP | TIMEOUT | Pass Rate (Exec) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `built-ins/AbstractModuleSource` | 8 | 0 | 0 | 8 | 0 | 0.00% |
| `built-ins/AggregateError` | 25 | 24 | 1 | 0 | 0 | 96.00% |
| `built-ins/Array` | 3,094 | 3,077 | 16 | 0 | 1 | 99.45% |
| `built-ins/ArrayBuffer` | 222 | 206 | 16 | 0 | 0 | 92.79% |
| `built-ins/ArrayIteratorPrototype` | 28 | 27 | 1 | 0 | 0 | 96.43% |
| `built-ins/AsyncDisposableStack` | 104 | 103 | 1 | 0 | 0 | 99.04% |
| `built-ins/AsyncFromSyncIteratorPrototype` | 38 | 38 | 0 | 0 | 0 | 100.00% |
| `built-ins/AsyncFunction` | 18 | 17 | 1 | 0 | 0 | 94.44% |
| `built-ins/AsyncGeneratorFunction` | 23 | 21 | 2 | 0 | 0 | 91.30% |
| `built-ins/AsyncGeneratorPrototype` | 48 | 48 | 0 | 0 | 0 | 100.00% |
| `built-ins/AsyncIteratorPrototype` | 13 | 13 | 0 | 0 | 0 | 100.00% |
| `built-ins/Atomics` | 398 | 272 | 126 | 0 | 0 | 68.34% |
| `built-ins/BigInt` | 77 | 76 | 1 | 0 | 0 | 98.70% |
| `built-ins/Boolean` | 51 | 50 | 1 | 0 | 0 | 98.04% |
| `built-ins/DataView` | 560 | 480 | 80 | 0 | 0 | 85.71% |
| `built-ins/Date` | 614 | 611 | 3 | 0 | 0 | 99.51% |
| `built-ins/DisposableStack` | 93 | 92 | 1 | 0 | 0 | 98.92% |
| `built-ins/Error` | 93 | 87 | 6 | 0 | 0 | 93.55% |
| `built-ins/FinalizationRegistry` | 47 | 46 | 1 | 0 | 0 | 97.87% |
| `built-ins/Function` | 509 | 495 | 14 | 0 | 0 | 97.25% |
| `built-ins/GeneratorFunction` | 23 | 21 | 2 | 0 | 0 | 91.30% |
| `built-ins/GeneratorPrototype` | 61 | 61 | 0 | 0 | 0 | 100.00% |
| `built-ins/Infinity` | 6 | 6 | 0 | 0 | 0 | 100.00% |
| `built-ins/Iterator` | 723 | 717 | 6 | 0 | 0 | 99.17% |
| `built-ins/JSON` | 166 | 164 | 2 | 0 | 0 | 98.80% |
| `built-ins/Map` | 207 | 206 | 1 | 0 | 0 | 99.52% |
| `built-ins/MapIteratorPrototype` | 11 | 11 | 0 | 0 | 0 | 100.00% |
| `built-ins/Math` | 327 | 327 | 0 | 0 | 0 | 100.00% |
| `built-ins/NaN` | 6 | 6 | 0 | 0 | 0 | 100.00% |
| `built-ins/NativeErrors` | 94 | 88 | 6 | 0 | 0 | 93.62% |
| `built-ins/Number` | 340 | 339 | 1 | 0 | 0 | 99.71% |
| `built-ins/Object` | 3,415 | 3,414 | 1 | 0 | 0 | 99.97% |
| `built-ins/Promise` | 736 | 735 | 1 | 0 | 0 | 99.86% |
| `built-ins/Proxy` | 311 | 273 | 37 | 1 | 0 | 88.06% |
| `built-ins/Reflect` | 153 | 153 | 0 | 0 | 0 | 100.00% |
| `built-ins/RegExp` | 1,897 | 1,882 | 15 | 0 | 0 | 99.21% |
| `built-ins/RegExpStringIteratorPrototype` | 17 | 17 | 0 | 0 | 0 | 100.00% |
| `built-ins/Set` | 384 | 383 | 1 | 0 | 0 | 99.74% |
| `built-ins/SetIteratorPrototype` | 11 | 11 | 0 | 0 | 0 | 100.00% |
| `built-ins/ShadowRealm` | 64 | 57 | 3 | 4 | 0 | 95.00% |
| `built-ins/SharedArrayBuffer` | 105 | 104 | 1 | 0 | 0 | 99.05% |
| `built-ins/String` | 1,238 | 1,219 | 19 | 0 | 0 | 98.47% |
| `built-ins/StringIteratorPrototype` | 7 | 7 | 0 | 0 | 0 | 100.00% |
| `built-ins/SuppressedError` | 22 | 21 | 1 | 0 | 0 | 95.45% |
| `built-ins/Symbol` | 98 | 81 | 17 | 0 | 0 | 82.65% |
| `built-ins/Temporal` | 4,628 | 4,572 | 56 | 0 | 0 | 98.79% |
| `built-ins/ThrowTypeError` | 14 | 13 | 1 | 0 | 0 | 92.86% |
| `built-ins/TypedArray` | 1,453 | 1,318 | 133 | 0 | 2 | 90.71% |
| `built-ins/TypedArrayConstructors` | 744 | 668 | 76 | 0 | 0 | 89.78% |
| `built-ins/Uint8Array` | 70 | 66 | 4 | 0 | 0 | 94.29% |
| `built-ins/WeakMap` | 141 | 140 | 1 | 0 | 0 | 99.29% |
| `built-ins/WeakRef` | 29 | 28 | 1 | 0 | 0 | 96.55% |
| `built-ins/WeakSet` | 85 | 84 | 1 | 0 | 0 | 98.82% |
| `built-ins/decodeURI` | 55 | 53 | 0 | 0 | 2 | 96.36% |
| `built-ins/decodeURIComponent` | 56 | 53 | 0 | 0 | 3 | 94.64% |
| `built-ins/encodeURI` | 31 | 31 | 0 | 0 | 0 | 100.00% |
| `built-ins/encodeURIComponent` | 31 | 31 | 0 | 0 | 0 | 100.00% |
| `built-ins/eval` | 10 | 10 | 0 | 0 | 0 | 100.00% |
| `built-ins/global` | 29 | 29 | 0 | 0 | 0 | 100.00% |
| `built-ins/isFinite` | 15 | 15 | 0 | 0 | 0 | 100.00% |
| `built-ins/isNaN` | 15 | 15 | 0 | 0 | 0 | 100.00% |
| `built-ins/parseFloat` | 54 | 54 | 0 | 0 | 0 | 100.00% |
| `built-ins/parseInt` | 55 | 55 | 0 | 0 | 0 | 100.00% |
| `built-ins/undefined` | 8 | 8 | 0 | 0 | 0 | 100.00% |

## 6. Reproduction Commands

```bash
# 1. Checkout pinned tc39/test262
git init /tmp/test262
git -C /tmp/test262 remote add origin https://github.com/tc39/test262.git
git -C /tmp/test262 fetch --depth 1 origin 3bdf15a6e251c469fea90cc613486b84272785a7
git -C /tmp/test262 checkout FETCH_HEAD

# 2. Build native standalone bmoon-js CLI (after generating packages/bmoon_js/generated)
(cd packages/bmoon_js && moon build cmd/bmoon_js --target native --release)
BMOON_JS_BIN=$(find packages/bmoon_js/_build/native/release/build -maxdepth 5 -type f \( -name 'bmoon_js.exe' -o -name 'bmoon_js' \) | head -n 1)

# 3. Run full Test262 suite (language + built-ins)
node scripts/run_test262.mjs \
  --config docs/test262/config.json \
  --test262-dir /tmp/test262 \
  --cli-bin "${BMOON_JS_BIN}" \
  --out /tmp/test262-out/summary.json \
  --jsonl /tmp/test262-out/results.jsonl

# 4. Enforce CI regression ratchet
node scripts/check_test262_ratchet.mjs /tmp/test262-out/summary.json docs/test262/baseline.json

# 5. Reproduce a single failing test directly on bmoon-js
cat /tmp/test262/harness/assert.js \
    /tmp/test262/harness/sta.js \
    /tmp/test262/test/language/identifiers/other_id_start.js \
  | "${BMOON_JS_BIN}" --test262 --json-result --timeout-ms 3000 --heap-limit 134217728 -
```

## 7. CI Regression Ratchet Policy

`.github/workflows/test262.yml` runs on every `push` to `main` and every `pull_request`, uploads `summary.json` + `results.jsonl` (`test262-native-report`), and enforces `scripts/check_test262_ratchet.mjs` against `docs/test262/baseline.json`:

- `test262_commit` must match `3bdf15a6e251c469fea90cc613486b84272785a7`.
- `not_run` must be `0`, and `total >= 47995`.
- `pass >= 46048` (measured `46053`; 5-test runner-CPU jitter margin solely for timeout-adjacent tests).
- `fail <= 1102` (strict zero tolerance on semantic failures).
- `timeout <= 13` (measured `8`; +5 runner-CPU jitter margin).
- `transpiler_shim <= 0` (strict zero tolerance for native crashes or MoonBit panics).
- Every category in `category_min_pass` must not regress (0 jitter on all 88 timeout-free categories; -2 jitter on the 4 categories with `1500 ms` timeouts: `built-ins/Array`, `built-ins/TypedArray`, `built-ins/decodeURI`, `built-ins/decodeURIComponent`).
