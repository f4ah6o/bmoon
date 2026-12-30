# Round 2 PR B: test262 Timeout Variance Investigation

## Summary

Comparing the failing PR #35 run (`52761884313`, artifact `18245564707`) with the passing post-merge `main` run (`52763296526`, artifact `18245259636`) at the identical pinned `tc39/test262` commit (`3bdf15a6e251c469fea90cc613486b84272785a7`) proves **zero semantic regressions**:

| Metric | PR #35 FAIL (`52761884313`) | `main` PASS (`52763296526`) | Delta |
|---|---:|---:|---:|
| `wall_sec` | 310.98 s | 221.06 s | -89.92 s (-28.9%) |
| `total` | 47,995 | 47,995 | 0 |
| `pass` | 46,043 | 46,056 | +13 |
| `fail` | 1,102 | 1,102 | 0 |
| `skip` | 832 | 832 | 0 |
| `timeout` | 18 | 5 | -13 |
| `not_run` | 0 | 0 | 0 |
| `pass + timeout` | 46,061 | 46,061 | 0 (invariant) |
| `transpiler_shim` | 0 | 0 | 0 |

## Per-Category Transition Breakdown

Every single category delta between the two runs is strictly `PASS ↔ TIMEOUT` under 4-worker parallel contention (`timeout_ms=1500`, `hard_kill_grace_ms=1500`, `heap_limit_bytes=134217728`):

| Category | FAIL `52761884313` (pass/fail/timeout) | PASS `52763296526` (pass/fail/timeout) | Timeout Delta |
|---|---:|---:|---:|
| `built-ins/decodeURI` | 50 / 0 / 5 | 54 / 0 / 1 | -4 |
| `built-ins/decodeURIComponent` | 50 / 0 / 6 | 55 / 0 / 1 | -5 |
| `built-ins/TypedArrayConstructors` | 667 / 76 / 1 | 668 / 76 / 0 | -1 |
| `language/literals` | 533 / 0 / 3 | 536 / 0 / 0 | -3 |
| `built-ins/Array` | 3,077 / 16 / 1 | 3,077 / 16 / 1 | 0 |
| `built-ins/TypedArray` | 1,318 / 133 / 2 | 1,318 / 133 / 2 | 0 |

## Action Taken

- `docs/test262/baseline.json` (`min_pass=46048`, `max_timeout=13`, `max_transpiler_shim=0`) and `scripts/check_test262_ratchet.mjs` remain **completely unchanged**.
- Added `scripts/reverify_test262_timeouts.mjs` and wired it into `.github/workflows/test262.yml` (runs with `if: always()` after the suite) to re-run every parallel `TIMEOUT` sequentially (`workers=1`) with the exact same `timeout_ms`, `hard_kill_grace_ms`, and `heap_limit_bytes`.
- Both original parallel results (`summary.json`, `results.jsonl`) and isolated re-verification results (`timeout_reverify.json`) are uploaded in the CI artifact for full transparency. The ratchet still enforces the strict parallel `summary.json` output.
