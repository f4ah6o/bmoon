# Official Compiler Differential Property-Based Testing (PBT)

- **Script**: `scripts/run_blood_pbt.mjs`
- **Extended run raw data**: `docs/pbt/pbt-1040-seed20261231.json`
- **Oracle**: Official `blood 0.0.28 (#de7e0ab5, store vintage #b6a0044a)` (`blood test --engine vm`)
- **Targets compared**: `native`, `js`, `wasm`, `wasm-gc` (4 targets)
- **Toolchain**: `moon 0.1.20261207 (454d7df 2026-12-07)`, Node.js `v18.20.4` (`linux-x64`)

## Extended Run Summary (`seed=20261231`, `cases=1040`)

| Metric | Value |
| --- | ---: |
| Status | **PASS** |
| Seed | `20261231` |
| Valid case comparisons vs Blood v0.0.28 | **1,040 / 1,040** |
| Total target-case comparisons (`1,040 x 4`) | **4,160 / 4,160** |
| Mismatches | **0** |
| Comparator negative controls | **6 / 6 CAUGHT** (`value_mutation`, `order_reversal`, `missing_case`, `duplicate_id`, `exit_code_mismatch`, `timeout_caught`) |
| Live Blood VM 1-bit-flip negative control | **1 / 1 CAUGHT** |

### Domain Distribution (Termination-Guaranteed Typed Blood Generator)

| Domain | Cases |
| --- | ---: |
| `eval_order` | 130 |
| `side_effect_index` | 130 |
| `nested_tuple_assign` | 130 |
| `defer_early_exit` | 130 |
| `exceptions` | 130 |
| `int_boundaries` | 130 |
| `match_patterns` | 130 |
| `struct_copy` | 130 |

## Real Compiler Bugs Found by PBT & Minimized to Permanent Tests

1. **Typed integer suffix in array index (`codegen/moonbit/emit_expr.mbt`)**:
   - **Minimal failing input**: `arr[0u64]` (and any non-`i32` suffixed integer literal index).
   - **Root cause**: `Index(recv, IntLit(s))` emitted `arr[0UL]` instead of converting to `Int` (`arr[(0UL).to_int()]`), causing MoonBit typecheck failure.
   - **Fix**: Check `has_int_suffix(s) && !s.has_suffix("i32")` and emit `.to_int()`.
   - **Regression test**: Added in `bmoon_test.mbt`.
2. **Tail-expression mutation dropped `mut` (`codegen/moonbit/emit_expr.mbt`)**:
   - **Minimal failing input**: local variable initialized before a block whose final expression (`LoopExpr` / `If` / `Match`) mutates that variable.
   - **Root cause**: `emit_block_stmts_with_hint` split `prefix` from the trailing `ExprStmt(last)` before running `collect_stmt_mutations`, so variables mutated only in `last` were emitted as immutable `let`.
   - **Fix**: Pass `last_hint` directly into `emit_block_stmts_impl` so mutation analysis covers the entire statement list.
   - **Regression test**: Added in `bmoon_test.mbt`.

## Reproduction

```bash
# Comparator negative controls only (no Blood binary required)
node scripts/run_blood_pbt.mjs --self-test

# CI smoke run (40 cases x 4 targets = 160 comparisons)
node scripts/run_blood_pbt.mjs --blood-bin /path/to/blood --seed 20261231 --cases 40 --batch-size 40

# Full extended run (1,040 cases x 4 targets = 4,160 comparisons)
node scripts/run_blood_pbt.mjs --blood-bin /path/to/blood --seed 20261231 --cases 1040 --batch-size 52 --out-json /tmp/pbt-1040.json
```
