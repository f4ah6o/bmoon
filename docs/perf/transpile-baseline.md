# Transpilation Speed & Memory Baseline (`PR A`)

Reproducible benchmark harness for generic Blood -> MoonBit transpilation (`--compat generic`) and fixed `blood-browser` JS compatibility series (`--compat blood-browser-js`).

## Repro Commands

- Negative control self-tests:
  ```bash
  node scripts/perf_neg_tests.mjs
  ```
- Fast PR smoke check (1k & 10k lines, warmup=1, iters=3):
  ```bash
  node scripts/perf_harness.mjs smoke --out /tmp/perf-out
  ```
- Full baseline (1k / 10k / 100k lines x 3 topologies, warmup=3, iters=20, separate stage profile, `/usr/bin/time -v` peak RSS):
  ```bash
  node scripts/perf_harness.mjs full --out /tmp/perf-out
  ```
- Compare two runs:
  ```bash
  node scripts/perf_harness.mjs compare --base /tmp/base/raw_results.json --cand /tmp/cand/raw_results.json
  ```

## Provisional vs Long-Term Targets (Informational — Not CI Gate)

| Metric | Provisional Target | Long-Term Reference |
|---|---:|---:|
| Throughput | >= 100,000 lines/s | >= 1,000,000 lines/s |
| Peak RSS | <= 256 MiB | <= 100 MiB |
| 10x Scale Time Ratio | <= 15x | <= 11x |

## Baseline Results

Pending first `full` `workflow_dispatch` run on `ubuntu-latest` (will be recorded with exact SHA, run ID, and artifact link).
