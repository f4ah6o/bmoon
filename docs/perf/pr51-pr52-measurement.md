# PR #51 & PR #52 Optimization Measurements (ABBA)

- **Raw data**: `docs/perf/pr51-pr52-measurement.json`
- **Harness**: `scripts/bench_pr51_pr52.mjs`
- **Protocol**: Common harness, same machine, fixed toolchain, same deterministic inputs (`seed=20261231`), warmup `2` runs, ABBA interleaved order (`20` samples/side for 10k-line & #52 execution workloads; `10` samples/side = 20 interleaved runs for 100k-line workloads).
- **Environment**:
  - CPU: `AMD EPYC 9B45 128-Core Processor` (`2` vCPUs), RAM `7948 MiB`
  - OS: `linux 6.12.117+` (`x64`)
  - MoonBit: `moon 0.1.20261207 (454d7df 2026-12-07)`, `moonc v1.0.0-rc2+ca74ebe6d (2026-12-04)`, `moonrun 0.1.20261207`
  - Node.js: `v18.20.4`

## 1. PR #51 (`6a18f7ec` vs parent `e639f961`) — Transpiler Throughput, RSS & 10x Scaling

All 6 shape/scale pairs verified **byte-identical output** (`output_hash_match: true`).

| Shape & Lines | `e639f961` Median (IQR) | `e639f961` l/s | `e639f961` Peak RSS | `6a18f7ec` Median (IQR) | `6a18f7ec` l/s | `6a18f7ec` Peak RSS | Speedup (`A/B`) | Output Hash Match |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| `single_file_10k` (10,000) | 423.472 ms (28.531) | 23,614 | 96.87 MiB | 360.090 ms (31.186) | 27,771 | 86.55 MiB | **1.176x** | `true` |
| `single_file_100k` (100,000) | 2,130.070 ms (128.650) | 46,947 | 327.13 MiB | 2,011.913 ms (68.456) | 49,704 | 322.10 MiB | **1.059x** | `true` |
| `many_files_10k` (10,000) | 337.222 ms (28.665) | 29,654 | 79.71 MiB | 344.693 ms (33.667) | 29,011 | 80.73 MiB | 0.978x | `true` |
| `many_files_100k` (100,000) | 1,726.818 ms (244.749) | 57,910 | 186.24 MiB | 1,781.367 ms (144.412) | 56,137 | 189.02 MiB | 0.969x | `true` |
| `dep_dag_10k` (10,000) | 392.571 ms (20.285) | 25,473 | 83.87 MiB | 401.915 ms (26.573) | 24,881 | 82.91 MiB | 0.977x | `true` |
| `dep_dag_100k` (100,000) | 2,670.560 ms (181.983) | 37,445 | 229.47 MiB | 2,376.928 ms (120.136) | 42,071 | 252.37 MiB | **1.124x** | `true` |

### 10x Scaling Ratio (`100k / 10k` median ms)

| Shape | `e639f961` | `6a18f7ec` |
| --- | ---: | ---: |
| `single_file` | 5.030x | 5.587x |
| `many_files` | 5.121x | 5.168x |
| `dep_dag` | 6.803x | **5.914x** |

## 2. PR #52 (`07b394c5` vs parent `6a18f7ec`) — IR Optimization Activation & Build-Separated Native Execution

- **IR optimization fired**: `ir_opt_changed_output: true` (`gen_mbt_lines`: `250 -> 312`, `+62`; `gen_mbt_bytes`: `7,991 -> 12,160`).
- **Build-separated native binary size**: `490,560 B -> 490,504 B` (`-56 B`).
- **Semantic equivalence**: All 6 workloads produced identical checksum answers (`semantic_match: true`).

| Workload | `6a18f7ec` Median (IQR) | `07b394c5` Median (IQR) | Speedup (`A/B`) | Semantic Match |
| --- | ---: | ---: | ---: | :---: |
| `int_bitmix` | 2.605 ms (0.152) | 2.582 ms (0.065) | 1.009x | `true` |
| `array_stencil` | 2.135 ms (0.153) | 2.101 ms (0.052) | 1.016x | `true` |
| `branch_dispatch` | 4.737 ms (0.409) | 4.651 ms (0.154) | 1.018x | `true` |
| `adt_pattern` | 4.466 ms (0.069) | **2.361 ms** (0.073) | **1.892x** | `true` |
| `alloc_churn` | 2.243 ms (0.549) | 2.263 ms (0.575) | 0.991x | `true` |
| `ascii_scan` | 26.420 ms (0.200) | 26.425 ms (0.164) | 1.000x | `true` |

## 3. Post-PR2 vs Baseline `main` (`f3ed5354`) — Regression Check

- **Transpile (`single_file` / `many_files` / `dep_dag`, 10k & 100k)**:
  - All 6 cases `output_hash_match: true`.
  - Speedup range: `0.958x`–`1.001x` (10x scaling: `single_file` `4.623x -> 4.496x`, `many_files` `5.455x -> 5.298x`, `dep_dag` `6.285x -> 6.385x`).
- **Build-separated native execution (6 workloads)**:
  - `gen_mbt_sha256` and `binary_bytes` (`490,504 B`) identical (`binary_byte_delta: 0`, `gen_mbt_line_delta: 0`).
  - Speedup range: `0.991x`–`1.007x`, all 6 `semantic_match: true` (zero regression).

## Reproduction

```bash
node scripts/bench_pr51_pr52.mjs --out-json /tmp/pr51-pr52.json
```
