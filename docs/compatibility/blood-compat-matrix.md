# Blood Language Compatibility Matrix (`2026-12-30-phase6`)

- **Schema version**: `1.0.0`
- **Reference Blood compiler**: `anomalyco/blood` `v0.0.28` (`#de7e0ab5`, SHA-256 `6722f48ec0407017595c0539682077132385607710f1657e3766884a6483365b`)
- **Fixed denominator**: `24` cases (`15` `SUPPORTED`, `4` `DIAGNOSTIC_REJECTED`, `5` `UNSUPPORTED`, `0` `UNCLASSIFIED`)
- **Machine-readable source**: `docs/compatibility/blood-compat-matrix.json`

## Phase 6 Fixed Semantic Bug Groups

1. **`phase6_eval_order`** (`codegen/moonbit/emit_expr.mbt`): Single-evaluation LHS (`_bmoon_lhs_arr`, `_bmoon_lhs_idx`) for side-effecting compound index assignments (`arr[idx()] op= rhs`). Fixture: `tests/fixtures/phase6/eval_order`.
2. **`phase6_defer_control`** (`codegen/moonbit/emit.mbt`, `codegen/moonbit/emit_expr.mbt`): Loop-scoped `defer` execution on `break`/`continue` and error-path `defer` unwinding inside local `try`/`catch` blocks in non-`fails` functions. Fixture: `tests/fixtures/phase6/defer_control`.
3. **`phase6_effects_catch`** (`frontend/blood/parser_expr.mbt`, `codegen/moonbit/emit_expr.mbt`): Parsing and emission of `catch { pat => ? }` reraise arms and unhandled error propagation from nested `try`/`catch` blocks. Fixture: `tests/fixtures/phase6/effects_catch`.

## Case Matrix (Fixed Denominator = 24)

| Case ID | Spec Section | Dialect | Status | Parse | Resolve | Emit | native | js | wasm | wasm-gc | Blood Ref | Notes / Unsupported Reason |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `P5C-01` | 1.1 Single-file module | `blood-v0.0.28` | `SUPPORTED` | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | `tests/fixtures/general/single_file` |
| `P5C-02` | 1.2 Multi-package namespace & dependency graph | `blood-v0.0.28` | `SUPPORTED` | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | `tests/fixtures/general/multi_pkg` |
| `P5C-03` | 1.3 Same-name symbol isolation across namespaces | `blood-v0.0.28` | `SUPPORTED` | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | `tests/fixtures/general/name_collision` |
| `P5C-04` | 1.4 Unrelated `js` namespace isolation (generic mode) | `blood-v0.0.28` | `SUPPORTED` | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | `tests/fixtures/general/unrelated_js_pkg` |
| `P6-EVAL-01` | 2.1 Compound index assignment single LHS evaluation | `blood-v0.0.28` | `SUPPORTED` | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | `tests/fixtures/phase6/eval_order` |
| `P6-EVAL-02` | 2.2 Short-circuit boolean operators (`&&`, `\|\|`) | `blood-v0.0.28` | `SUPPORTED` | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | `tests/fixtures/phase6/eval_order` |
| `P6-EVAL-03` | 2.3 Block shadowing & lexical scope restoration | `blood-v0.0.28` | `SUPPORTED` | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | `tests/fixtures/phase6/eval_order` |
| `P6-DEFER-01` | 3.1 LIFO defer on normal exit and early return | `blood-v0.0.28` | `SUPPORTED` | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | `tests/fixtures/phase6/defer_control` |
| `P6-DEFER-02` | 3.2 Loop-scoped defer on `break` and `continue` | `blood-v0.0.28` | `SUPPORTED` | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | `tests/fixtures/phase6/defer_control` |
| `P6-DEFER-03` | 3.3 Defer unwinding on error inside local `try`/`catch` | `blood-v0.0.28` | `SUPPORTED` | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | `tests/fixtures/phase6/defer_control` |
| `P6-EFF-01` | 4.1 Catch-arm `?` reraise propagation | `blood-v0.0.28` | `SUPPORTED` | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | `tests/fixtures/phase6/effects_catch` |
| `P6-EFF-02` | 4.2 Nested `try`/`catch` unhandled error propagation | `blood-v0.0.28` | `SUPPORTED` | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | `tests/fixtures/phase6/effects_catch` |
| `P6-ADT-01` | 5.1 ADT enum + pattern matching + mutable struct update | `blood-v0.0.28` | `SUPPORTED` | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | `tests/fixtures/phase6/adt_generics_num` |
| `P6-NUM-01` | 5.2 Integer boundaries (`u32`/`u64`), bitwise ops, UTF-8 strings | `blood-v0.0.28` | `SUPPORTED` | PASS | PASS | PASS | PASS | PASS | PASS | PASS | PASS | `tests/fixtures/phase6/adt_generics_num` |
| `P5A-JS-01` | 6.1 Blood-browser JS engine corpus (`--compat blood-browser-js`) | `blood-browser` | `SUPPORTED` | PASS | PASS | PASS | PASS | PASS | PASS | PASS | N/A | `blood-browser/pkg/engine/js` |
| `NEG-01` | 7.1 Syntax error diagnostic (`BM1001`) | `blood-v0.0.28` | `DIAGNOSTIC_REJECTED` | FAIL_EXPECTED | SKIP | SKIP | SKIP | SKIP | SKIP | SKIP | FAIL_EXPECTED | Expected parse error `BM1001` |
| `NEG-02` | 7.2 Cyclic package dependency SCC detection (`BM2003`) | `blood-v0.0.28` | `DIAGNOSTIC_REJECTED` | PASS | FAIL_EXPECTED | SKIP | SKIP | SKIP | SKIP | SKIP | FAIL_EXPECTED | Expected Tarjan SCC cycle `BM2003` |
| `NEG-03` | 7.3 Output directory collision detection (`BM2004`) | `blood-v0.0.28` | `DIAGNOSTIC_REJECTED` | PASS | FAIL_EXPECTED | SKIP | SKIP | SKIP | SKIP | SKIP | N/A | Expected collision `BM2004` |
| `NEG-04` | 7.4 Non-empty output dir overwrite guard (`BM4002`) | `blood-v0.0.28` | `DIAGNOSTIC_REJECTED` | SKIP | SKIP | FAIL_EXPECTED | SKIP | SKIP | SKIP | SKIP | N/A | Expected overwrite guard `BM4002` |
| `UNSUP-01` | 8.1 Concurrency: `spawn` / actors / channels | `blood-v0.0.28` | `UNSUPPORTED` | PARTIAL | UNSUPPORTED | UNSUPPORTED | NOT_RUN | NOT_RUN | NOT_RUN | NOT_RUN | NOT_RUN | No portable preemptive actor runtime across wasm/wasm-gc/js/native |
| `UNSUP-02` | 8.2 Foreign Function Interface (`extern C` / `unsafe`) | `blood-v0.0.28` | `UNSUPPORTED` | PARTIAL | UNSUPPORTED | UNSUPPORTED | NOT_RUN | NOT_RUN | NOT_RUN | NOT_RUN | NOT_RUN | Violates Pure MoonBit zero-FFI portability invariant |
| `UNSUP-03` | 8.3 Algebraic effect handlers (`handle`/`resume`) | `blood-v0.0.28` | `UNSUPPORTED` | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED | NOT_RUN | NOT_RUN | NOT_RUN | NOT_RUN | NOT_RUN | Multi-shot/delimited continuations not yet lowered |
| `UNSUP-04` | 8.4 Linear/affine borrow checker & `Drop` hooks | `blood-v0.0.28` | `UNSUPPORTED` | PARTIAL | UNSUPPORTED | UNSUPPORTED | NOT_RUN | NOT_RUN | NOT_RUN | NOT_RUN | NOT_RUN | MoonBit GC lacks deterministic `Drop` finalizers |
| `UNSUP-05` | 8.5 Compile-time macros & reflection | `blood-v0.0.28` | `UNSUPPORTED` | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED | NOT_RUN | NOT_RUN | NOT_RUN | NOT_RUN | NOT_RUN | Requires full Blood macro evaluator prior to lowering |

## Verification Command

```bash
node scripts/check_phase6_compat.mjs
```
