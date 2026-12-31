# Real-World Blood Project Corpus Baseline (`f3ed5354`)

- **bmoon baseline commit**: `f3ed5354776a1b539176e2fdc3683f5465f840af` (`main`, after PR #53)
- **Reference Blood compiler**: `blood 0.0.28 (#de7e0ab5, store vintage #b6a0044a)` (tarball SHA256 `6722f48ec0407017595c0539682077132385607710f1657e3766884a6483365b`, binary SHA256 `988ce52183d0709b86602a9cc49d8a83282b25a636c196c384806868568cba10`)
- **MoonBit toolchain**: `moon 0.1.20261207 (454d7df 2026-12-07)` / `moonc v1.0.0-rc2+ca74ebe6d`
- **Node.js**: `v18.20.4` (local sandbox), `v24` (GitHub Actions CI)
- **Manifest**: `tests/real_corpus/manifest.json` (`2026-12-31-real-v1`, fixed denominator = **7 projects** across **3 MIT-licensed repositories**, 21 input files, 55 tests)

## Start-Time CLI Baseline (Task 1)

| Check | Command | Result |
| --- | --- | --- |
| Compatibility matrix | `node scripts/bmoon.mjs compat-report --json` | `PASS` (fixed denominator 24: 15 supported, 4 diagnostic_rejected, 5 unsupported) |
| General CLI E2E | `env -u BMOON_BLOOD_BIN -u BLOOD_BIN node scripts/check_general_cli.mjs` | `PASS` (positive=4, negative=4, guard=1, diff_blocked=1, cli_contract=5) |
| Differential (`eval_order`) | `node scripts/bmoon.mjs test --differential tests/fixtures/phase6/eval_order --blood-bin "$BMOON_BLOOD_BIN" --json` | `PASS` (11/11 fault-injection negative controls caught; 4/4 targets matched `3/3`) |

## Real-World Corpus Baseline (`0/7` Full 4-Target Semantic Match)

All external repositories are checked out read-only at pinned 40-char SHAs, with every input file SHA256 verified before and after transpilation (`all_input_hashes_intact: true`).

| Project ID | Repository (License) | Origin | Files / Deps | Blood v0.0.28 Ref | Transpile (2x Det.) | 4 Targets (`native/js/wasm/wasm-gc`) | Primary Blocker at `f3ed5354` |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `blood_lab_01_hello` | `ocrosby/blood-lab@3ef945f2` (MIT) | third-party | 3 files | `PASS` (3/3) | `PASS` (`true`) | `FAIL` (0/4) | `pub fn main()` in library pkg, `StringBuilder()`, `std.sys.Stdio.write_out` |
| `blood_lab_05_failures` | `ocrosby/blood-lab@3ef945f2` (MIT) | third-party | 3 files | `PASS` (6/6) | `PASS` (`true`) | `FAIL` (0/4) | `try { ... }` -> `Result` error binding type, `pub fn main()`, `std.sys.Stdio.eprintln` |
| `html_parser_htmltokens` | `Citation-Media/html-parser@9a377d69` (MIT) | third-party | 5 files | `PASS` (13/13) | `FAIL` (`false`) | `NOT_RUN` | Parse error: `from { src }` return provenance clause (`tokens.blood:131`) |
| `blood_ex_filter` | `anomalyco/blood@c3b7430d` (MIT) | official | 1 file | `PASS` (3/3) | `FAIL` (`false`) | `NOT_RUN` | Parse error: parameterized `loop (at: u64 = 0, k: u64 = 1)` (`filter.blood:11`) |
| `blood_ex_ints` | `anomalyco/blood@c3b7430d` (MIT) | official | 1 file | `PASS` (9/9) | `PASS` (`true`) | `FAIL` (0/4) | `std.<int>.MIN/MAX` companions, `checked_add`/`std.Overflow`, float/int types |
| `blood_ex_tour` | `anomalyco/blood@c3b7430d` (MIT) | official | 1 file | `PASS` (8/8) | `FAIL` (`false`) | `NOT_RUN` | Parse error: parameterized `loop (i: u64 = 0, acc: u64 = 0)` (`tour.blood:60`) |
| `blood_pkg_semver` | `anomalyco/blood@c3b7430d` (MIT) | official | 7 files (multi-mod deps) | `PASS` (13/13) | `FAIL` (`false`) | `NOT_RUN` | Parse errors: `pub const Type.NAME`, `requires` contract clause (`ident.blood`) |

## Reproduction

```bash
node scripts/run_real_corpus.mjs --self-test
node scripts/run_real_corpus.mjs \
  --blood-bin "$BMOON_BLOOD_BIN" \
  --out-json /tmp/real_corpus_report.json
```
