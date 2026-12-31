# Real-World Blood Project Corpus — After PR 2 Generic Fixes

- **Baseline commit**: `f3ed5354776a1b539176e2fdc3683f5465f840af` (`0/7` full 4-target semantic match)
- **Raw data**: `docs/real-corpus/after-pr2.json`
- **Manifest**: `tests/real_corpus/manifest.json` (7 unmodified MIT-licensed projects across 3 independent repositories; 21 input files, 55 tests; `all_input_hashes_intact: true`)
- **Toolchain**:
  - Blood: `blood 0.0.28 (#de7e0ab5, store vintage #b6a0044a)` (binary SHA256 `988ce52183d0709b86602a9cc49d8a83282b25a636c196c384806868568cba10`)
  - MoonBit: `moon 0.1.20261207 (454d7df 2026-12-07)`
  - Node.js: `v18.20.4` (`linux-x64`)

## Summary (Baseline -> After PR 2)

| Metric | Baseline (`f3ed5354`) | After PR 2 |
| --- | ---: | ---: |
| Fixed denominator (unmodified projects) | 7 | 7 |
| Blood v0.0.28 reference PASS | 7 / 7 | 7 / 7 |
| Input SHA256 integrity (`before == after`) | `true` | `true` |
| **Full 4-target semantic match** (`native`/`js`/`wasm`/`wasm-gc`) | **0 / 7** | **5 / 7** |
| Partial-target semantic match | 0 / 7 | 0 / 7 |
| Failed / Unmatched | 7 / 7 | 2 / 7 |

## Per-Project Results

| Project | Repository & Commit | Files | Tests | Blood v0.0.28 Ref | Baseline | After PR 2 | Targets (`native`/`js`/`wasm`/`wasm-gc`) |
| --- | --- | ---: | ---: | --- | --- | --- | --- |
| `blood_lab_01_hello` | `ocrosby/blood-lab@3ef945f2` | 3 (multi-file + deps) | 3 | PASS (3) | FAIL (0/4) | **PASS (4/4)** | PASS(3) / PASS(3) / PASS(3) / PASS(3) |
| `blood_lab_05_failures` | `ocrosby/blood-lab@3ef945f2` | 3 (multi-file + deps) | 6 | PASS (6) | FAIL (0/4) | **PASS (4/4)** | PASS(6) / PASS(6) / PASS(6) / PASS(6) |
| `blood_ex_filter` | `anomalyco/blood@c3b7430d` | 1 | 3 | PASS (3) | FAIL (transpile) | **PASS (4/4)** | PASS(3) / PASS(3) / PASS(3) / PASS(3) |
| `blood_ex_ints` | `anomalyco/blood@c3b7430d` | 1 | 9 | PASS (9) | FAIL (0/4) | **PASS (4/4)** | PASS(9) / PASS(9) / PASS(9) / PASS(9) |
| `blood_ex_tour` | `anomalyco/blood@c3b7430d` | 1 | 8 | PASS (8) | FAIL (transpile) | **PASS (4/4)** | PASS(8) / PASS(8) / PASS(8) / PASS(8) |
| `html_parser_htmltokens` | `Citation-Media/html-parser@9a377d69` | 5 (multi-file + deps) | 13 | PASS (13) | FAIL (transpile) | **FAIL** (`moon check`) | Transpile PASS (det); FAIL on missing `std.simd.u8x16` / `std.text` |
| `blood_pkg_semver` | `anomalyco/blood@c3b7430d` | 7 (multi-file + deps) | 13 | PASS (13) | FAIL (transpile) | **FAIL** (`transpile`) | NOT_RUN (3 parse errors: `pub const Type.NAME`) |

## Generic Compiler & Runtime Fixes Included

1. **Parser (`frontend/blood/parser.mbt`, `parser_expr.mbt`, `ast.mbt`, `inventory.mbt`)**:
   - Generic struct/function type parameters & `where` bounds (`fn f[T](...)`, `struct Box[T]`).
   - `throw` / `try` / `catch` expressions, `enum` payload variants & match arms, `for x in iter` / `while` / `defer` edge cases, and multi-file import resolution.
2. **Lowering & Codegen (`lower/lower.mbt`, `codegen/moonbit/emit.mbt`, `emit_expr.mbt`)**:
   - General-mode standalone test runner emission, tuple/struct copy semantics, typed integer literal suffixes in indexing (`arr[0u64]` -> `arr[(0UL).to_int()]`, discovered via PBT), and tail-expression mutation tracking (`emit_block_stmts_with_hint`, discovered via PBT).
3. **Runtime (`runtime/std_bytes.mbt`, `std_mem_time.mbt`, `std_num.mbt`)**:
   - `std.bytes`, `std.num` saturating/wrapping/checked integer helpers, and memory/time primitives.

## Reproduction

```bash
BMOON_BLOOD_BIN=/path/to/blood-0.0.28 node scripts/run_real_corpus.mjs --out-json /tmp/real-corpus-after.json
```
