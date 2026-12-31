# bmoon Round 2 Performance Optimization & Quality Assurance Report

## Overview

- **Starting Baseline (`main`)**: `998bc2d38b94b932eeb962afd15001aac0153e34` (after Round 1 PRs `#30`/`#33`/`#35`/`#36`)
- **Current `main`**: `083988c9515dd43af465771582c50909f63c8f9c`
- **Hard Boundaries Respected**:
  - Open concurrent PRs `#22` (`gemini/test262-ratchet-stability`) and `#28` (`gemini/mutation-regression-suite`) untouched.
  - External repositories (`anomalyco/blood`, `context-dot-dev/blood-browser`, `f4ah6o/heme`) untouched.
  - Zero ratchet/threshold weakening (`min_pass`, `max_timeout`, `continue-on-error`, or failing-test exclusions).
  - Zero cross-runner speedup ratios, zero unmeasured extrapolations, zero benchmark-specific hardcoding.

---

## Round 2 PR Ledger

| Phase | PR | Status | Scope & Key Finding | Independent Review | Key CI / Artifact Evidence |
|---|---|---|---|---|---|
| **PR A** | [#37](https://github.com/f4ah6o/bmoon/pull/37) | **MERGED** (`b912d43e`) | Fixed `perf_abba.mjs` `output_sha256 === null` vacuous-match bug (64-hex required, non-zero exit on mismatch/null), per-case A/A noise floor, metadata recording, and mandatory negative tests | `APPROVE_EQUIVALENT` (`P0=0, P1=0, P2=0`) | `perf-transpile (abba)` [`52765603588`](https://github.com/f4ah6o/bmoon/actions/runs/52765603588) (artifact `18247632149`), `test262` [`52765611032`](https://github.com/f4ah6o/bmoon/actions/runs/52765611032) (`46054/47995`, `timeout=7`) |
| **PR B** | [#38](https://github.com/f4ah6o/bmoon/pull/38) | **MERGED** (`147d42e8`) | Proven runner CPU variance (0 semantic regressions) between `52761884313` (FAIL) and `52763296526` (PASS); added isolated timeout re-verification diagnostic without loosening ratchet | `APPROVE_EQUIVALENT` (`P0=0, P1=0, P2=0`) | Post-merge `main` `test262` [`52768349852`](https://github.com/f4ah6o/bmoon/actions/runs/52768349852) PASS |
| **PR C** | [#39](https://github.com/f4ah6o/bmoon/pull/39) | **OPEN** (`be4b08cc`) | Loop-hoisted ASCII fast path for `s.byte(i)` (`is_ascii` + UTF-16 code unit == UTF-8 byte) with exact UTF-8 fallback for non-ASCII, NUL, emoji, surrogates, OOB; **`string_proc` 94.7% of C** (`5.79ms` vs `5.49ms`) | `APPROVE_EQUIVALENT` (`P0=0, P1=0, P2=1`, `#6561719639`) | `perf-transpile (smoke)` [`52769184802`](https://github.com/f4ah6o/bmoon/actions/runs/52769184802) (artifact `18248671330`); blocked on `phase5a` `heme-semantic-diffs.json` (`js/module.mbt`) |
| **PR D** | [#40](https://github.com/f4ah6o/bmoon/pull/40) | **MERGED** (`4032ce71`) | Integrated Official Blood `v0.0.28` (`#de7e0ab5`, SHA-256 `988ce521...`) native AOT build & execution into `perf_exec_harness.mjs`; gated `a_over_b_pct` to `N/A` on non-zero exit/traps | `APPROVE_EQUIVALENT` (`P0=0, P1=0, P2=1`, `#6561746671`) | `perf-transpile (smoke)` [`52771427456`](https://github.com/f4ah6o/bmoon/actions/runs/52771427456) (artifact `18250255169`), `test262` [`52771427688`](https://github.com/f4ah6o/bmoon/actions/runs/52771427688) (`46059/47995`, `timeout=2`) |
| **PR E** | [#41](https://github.com/f4ah6o/bmoon/pull/41) | **OPEN** (`e25e624d`) | Immutable plain-struct `mut` field & `_bmoon_copy()` elision (`_bmoon_copy()=0`, `mut struct fields=0`); **`struct_enum` 104.3% of C** (`6.53ms` vs `6.81ms`) | `APPROVE_EQUIVALENT` (`P0=0, P1=0, P2=1`, `#6561866120`) | `perf-transpile (smoke)` [`52771873200`](https://github.com/f4ah6o/bmoon/actions/runs/52771873200) (artifact `18250500044`), `test262` [`52771873223`](https://github.com/f4ah6o/bmoon/actions/runs/52771873223) (`46058/47995`, `timeout=3`); blocked on `phase5a` (`js_parse/module.mbt`, `js_regexp/module.mbt`) |
| **PR F** | [#42](https://github.com/f4ah6o/bmoon/pull/42) | **MERGED** (`083988c9`) | Added `--expose-gc` live-heap vs RSS diagnostics and fresh-process iteration sweep (`warmup=0`, `iters=1,5,20[,50]`); proved **zero compiler memory leak** (after-GC live heap flat `9.9–11.0 MiB` vs V8 retained RSS `155.3 → 370.2 MiB`) | `APPROVE_EQUIVALENT` (`P0=0, P1=0, P2=0`, `#6561849260`) | `main` `perf-transpile (smoke)` [`52774000245`](https://github.com/f4ah6o/bmoon/actions/runs/52774000245) (artifact `18250462214`), `test262` [`52772256378`](https://github.com/f4ah6o/bmoon/actions/runs/52772256378) (`46058/47995`, `timeout=3`) |
| **PR G** | [#43](https://github.com/f4ah6o/bmoon/pull/43) | **OPEN** (`de60ba2e`) | Zero-copy BMP/ASCII lexer (`tokenize_bmp`, `scan_quoted_string_bmp`, bit-identical SHA-256 across all 16 `heme` files & all ABBA fixtures); same-runner ABBA: `single_file_10000` **1.06x (-5.7%)**, RSS **-16.9 MiB (-7.6%)**, `single_file_100000` RSS **-15.8 MiB**, `dep_dag_10000` +2.8% | `APPROVE_EQUIVALENT` (`P0=0, P1=0, P2=1`, `#6561864747`) | `perf-transpile (abba)` [`52772856929`](https://github.com/f4ah6o/bmoon/actions/runs/52772856929) (artifact `18249718374`), `phase5a` PASS (`163341435052`) |

---

## Key Verified Findings

### 1. Benchmark Integrity (PR #37)
- `scripts/perf_abba.mjs` previously allowed `output_sha256 === null` to evaluate as `null === null -> true`, silently masking missing hash verification.
- Fixed to enforce 64-char lowercase hex on every input/output SHA-256, non-zero exit on mismatch/null, per-case A/A noise floor (`|delta| = 0.01%` on `single_file_10000`, `n=20+20`), and mandatory negative self-tests (all PASS).

### 2. Test262 Stability Investigation (PR #38)
- Comparing `52761884313` (FAIL) vs `52763296526` (PASS) confirmed zero semantic regressions: failures were caused solely by parallel 4-worker CPU contention pushing slow tests past the `1500ms` timeout.
- Added diagnostic isolated re-verification (`scripts/reverify_test262_timeouts.mjs`) while preserving all ratchet thresholds (`min_pass=46048`, `max_timeout=13`, `transpiler_shim=0`).

### 3. Generated Native Code Speedups (PR #39 & PR #41)
- **`string_proc` (PR #39, `AMD EPYC 7763`, artifact `18248671330`)**: Loop-hoisted ASCII fast path lifted `string_proc` from **12.5–12.7% of C** (`25.52ms` vs `3.19ms`) to **94.7% of C** (`5.79ms` vs `5.49ms`), with exact UTF-8 fallback for non-ASCII, NUL, emoji, surrogate pairs, and out-of-bounds indices. Binary size: B=`490.5 KiB` vs C=`490.3 KiB` (`1.00x`).
- **`struct_enum` (PR #41, `AMD EPYC 9V45`, artifact `18250500044`)**: Eliding `mut` fields and `_bmoon_copy()` on immutable plain structs lifted `struct_enum` from **76.1% of C** to **104.3% of C** (`6.53ms` vs `6.81ms`), achieving `_bmoon_copy()=0` and `mut struct fields=0`, while passing full `test262` (`46058/47995`, `timeout=3`).
- **Remaining Gate for PR #39 & PR #41**: `phase5a` (`scripts/check_heme_compat.mjs`) requires verbatim hunk declarations in `docs/compatibility/heme-semantic-diffs.json` for any intentional generated `.mbt` change (`js/module.mbt` on PR #39; `js_parse/module.mbt` & `js_regexp/module.mbt` on PR #41). Both PRs have **0 runtime diffs** and pass `phase6`, `phase7`, and `stage4c`.

### 4. Official Blood `v0.0.28` Native AOT Comparison (PR #40)
- `scripts/perf_exec_harness.mjs` now builds and executes all 6 workloads using pinned Official Blood `0.0.28 (#de7e0ab5, store vintage #b6a0044a)` (SHA-256 `988ce52183d0709b86602a9cc49d8a83282b25a636c196c384806868568cba10`), producing 6/6 native binaries (`79–105 KiB`).
- At runtime, all 6/6 workloads trap with `exit_code: 101` (`blood trap: integer_overflow`) because Blood `v0.0.28` enforces checked integer arithmetic even under `--release` on wrapping `u64` hash/PRNG math. `a_over_b_pct` is explicitly reported as `N/A` (never computed from trap timings).

### 5. Compiler Memory / RSS Root Cause (PR #42)
- Fresh-process `--expose-gc` iteration sweep on `single_file_10000` (`warmup=0`, `Intel(R) Xeon(R) 6973P-C`, artifact `18250462214`):
  - `iters=1`: Peak RSS **155.3 MiB**, After-GC RSS **149.6 MiB**, Peak HeapUsed **53.1 MiB**, **After-GC HeapUsed 9.9 MiB** (`259.48ms`)
  - `iters=5`: Peak RSS **287.5 MiB**, After-GC RSS **274.9 MiB**, Peak HeapUsed **140.0 MiB**, **After-GC HeapUsed 10.6 MiB** (`142.29ms`)
  - `iters=20`: Peak RSS **370.2 MiB**, After-GC RSS **355.3 MiB**, Peak HeapUsed **215.2 MiB**, **After-GC HeapUsed 11.0 MiB** (`97.43ms`)
- **Root Cause Proven**: Zero compiler memory leak. Retained live heap after forced GC stays flat at `9.9–11.0 MiB`. Monotonic Peak RSS growth across in-memory iterations (`477.5 MiB` fresh-process vs `1373–1434 MiB` 20-iter in-memory at 100k lines) is caused by V8 delaying major GC and retaining freed OS heap pages.

### 6. Same-Runner ABBA Throughput & RSS (PR #43)
- Zero-copy BMP/ASCII lexer (`frontend/blood/lexer.mbt`, commit `de60ba2e`) verified on `INTEL(R) XEON(R) PLATINUM 8573C` (artifact `18249718374`):
  - `single_file_10000`: `132.13ms -> 124.58ms` (**1.06x, -5.7%**; A/A `0.01%`), RSS `222.9 -> 206.0 MiB` (**-16.9 MiB / -7.6%**), Bit-Identical: **YES**.
  - `single_file_100000`: RSS `477.5 -> 461.7 MiB` (**-15.8 MiB**), time `1512.37 -> 1538.13ms` (`+1.7%`, within `1.96%` A/A noise), Bit-Identical: **YES**.
  - `dep_dag_10000`: `143.62 -> 147.60ms` (`+2.8%`, exceeds `0.84%` A/A noise), RSS `172.5 -> 169.6 MiB`, Bit-Identical: **YES**.
  - All 10x scale ratios are under `15x`: `single_file` **14.51x**, `many_files` **11.61x**, `dep_dag` **13.88x**.
  - Remaining stage hotspots at 100k lines: `emit` (**32.9%**), `parse` (**32.5%**), `lower` (**20.5%**) vs `lex` (**12.4%**) and `analyze` (**1.7%**).

---

## Reproduction Commands

```bash
# Transpilation harness (smoke / full) + --expose-gc memory sweep
node scripts/perf_harness.mjs --mode smoke --out-dir /tmp/bmoon-perf-smoke
node scripts/perf_harness.mjs --mode full --out-dir /tmp/bmoon-perf-full

# Same-runner balanced ABBA + per-case A/A noise floor
node scripts/perf_abba.mjs --base-ref main --out-dir /tmp/bmoon-perf-abba

# Native execution A/B/C harness (with optional pinned Blood v0.0.28 binary)
node scripts/perf_exec_harness.mjs --mode smoke --blood-bin /path/to/blood --out-dir /tmp/bmoon-exec

# Test262 + isolated timeout diagnostic + ratchet
node scripts/run_test262.mjs --out-dir /tmp/test262-out
node scripts/reverify_test262_timeouts.mjs /tmp/test262-out/results.jsonl /tmp/test262-out/timeout_reverify.json
node scripts/check_test262_ratchet.mjs /tmp/test262-out/summary.json docs/test262/baseline.json
```
