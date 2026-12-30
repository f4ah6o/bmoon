# Stage 4C PR E: Production Artifact Separation & Release Benchmarks

## Test Environment (CI #204)

- **CI Run**: `https://github.com/f4ah6o/bmoon/actions/runs/52633065178/job/162876152364`
- **Upstream Blood Engine**: `context-dot-dev/blood-browser@b19ecb0e0e1c3501ef0f910569a9e6e826faf8fb` (unmodified)
- **Runner Hardware**: `AMD EPYC 7763 64-Core Processor` (4 vCPUs), `Linux 7.0.0-1024-azure x86_64`
- **MoonBit Toolchain**: `moon 0.1.20261218 (6ec65ea 2026-12-18)`, `moonc v1.0.0-rc3+59b6157b9 (2026-12-22)`, `moonrun 0.1.20261218`
- **Reference Runtimes**:
  - Node.js: `v24.24.0` (pinned via `actions/setup-node@v4` with `node-version: "24"`)
  - QuickJS (`qjs`): `NOT_INSTALLED` on GitHub-hosted `ubuntu-latest` runner
- **Methodology**: Release builds (`--release`), `warmup = 2`, `runs = 7`, monotonic nanosecond clock (`CLOCK_MONOTONIC` for `bmoon_bench`, `performance.now()` for Node.js & cold startup), median and p95 latency, anti-DCE exact expected output verification on every run, Peak RSS via `/usr/bin/time -f %M`.

## Production Artifact Separation & Size Delta

`BMOON_PROD_MODE=1` in `tools/corpus_check/main.mbt` uses the exact same lex/parse/lower/merge/codegen pipeline as test-included builds, omitting `vfs_entries`, `vfs_init.mbt`, test-only hoisted exports, and all 391 `test "..."` blocks. CI enforces zero `.blood` files, zero `vfs_init.mbt`, zero `fs_register_text`/`fs_read_text`/`^test "` matches in `packages/bmoon_js/generated`, and zero embedded Blood/VFS strings in the linked `bmoon_js.exe` binary.

| Artifact | Test-Included (`BMOON_PROD_MODE=0`) | Production (`BMOON_PROD_MODE=1`) | Delta |
|---|---:|---:|---:|
| Generated source (`packages/bmoon_js/generated`) | 5,737,727 B (5.47 MiB) | 2,561,950 B (2.44 MiB) | -3,175,777 B (-55.35%) |
| Native CLI (`bmoon_js.exe`, unstripped) | 10,314,416 B (9.84 MiB) | 4,936,832 B (4.71 MiB) | -5,377,584 B (-52.14%) |
| Native CLI (`bmoon_js.exe`, `strip`) | — | 4,359,496 B (4.16 MiB) | -5,954,920 B (-57.73% vs test unstripped) |
| Production linked `js` bundle (`diff_runner.js`) | — | 6,932,906 B (6.61 MiB) | — |
| Production linked `wasm-gc` bundle (`diff_runner.wasm`) | — | 2,562,178 B (2.44 MiB) | — |
| Production linked `wasm` bundle (`diff_runner.wasm`) | — | 2,778,394 B (2.65 MiB) | — |

## Cold Startup & Peak RSS

| Runtime | Command | Median (ms) | p95 (ms) | Peak RSS (KB) |
|---|---|---:|---:|---:|
| `bmoon-js` (native, prod) | `bmoon_js.exe -e "1+1"` | 4.078 | 4.868 | 6,420 |
| Node.js `v24.24.0` | `node -e "console.log(1+1)"` | 29.203 | 31.487 | 46,068 |
| QuickJS (`qjs`) | — | `NOT_INSTALLED` | `NOT_INSTALLED` | `NOT_INSTALLED` |

- `bmoon-js` native cold startup is **7.16x faster** (median) and uses **7.18x less Peak RSS** than pinned Node.js `v24.24.0`.
- Full `bmoon_bench` native suite Peak RSS across all 13 workloads: **10,772 KB (~10.5 MiB)**.

## In-Process Release Workload Benchmarks

`bmoon-native` executes through `f4ah6o/bmoon_js/engine` (Pure MoonBit interpreter, no JIT/AOT); Node.js `v24.24.0` executes the identical JS source strings via `vm.runInNewContext` (or `vm.runInContext` for `repeated_eval_x200`). Note: `gc_pressure_5k` includes an explicit `ctx.collect_garbage()` call inside the timed window on `bmoon-native`, whereas Node.js executes without `--expose-gc`.

| Workload | `bmoon-native` Median (ms) | `bmoon-native` p95 (ms) | Node.js `v24.24.0` Median (ms) | Node.js `v24.24.0` p95 (ms) | Anti-DCE Check |
|---|---:|---:|---:|---:|---|
| `engine_new_x100` | 0.002 | 0.002 | N/A | N/A | PASS (`100`) |
| `context_new_x10` | 11.234 | 11.362 | N/A | N/A | PASS (`10`) |
| `first_eval` | 1.167 | 1.177 | 0.502 | 0.556 | PASS (`3`) |
| `repeated_eval_x200` | 3.254 | 3.300 | 1.005 | 1.660 | PASS (`200:3`) |
| `parse_heavy_120fn` | 2.536 | 2.564 | 0.607 | 0.635 | PASS (`123`) |
| `int_loop_20k` | 7.003 | 7.054 | 0.978 | 1.146 | PASS (`199990000`) |
| `float_loop_20k` | 7.956 | 8.037 | 1.328 | 1.833 | PASS (`10480728`) |
| `fn_calls_fib18` | 1.446 | 1.506 | 1.468 | 1.557 | PASS (`2584`) |
| `closures_2k` | 3.485 | 3.527 | 0.971 | 1.656 | PASS (`2001000`) |
| `obj_array_500` | 2.091 | 2.220 | 0.506 | 0.582 | PASS (`124750`) |
| `json_roundtrip_50x5` | 2.783 | 2.812 | 0.601 | 1.350 | PASS (`245`) |
| `regexp_match_100` | 2.774 | 2.785 | 0.568 | 2.370 | PASS (`18000`) |
| `gc_pressure_5k` | 4.834 | 4.857 | 1.044 | 1.087 | PASS (`200`) |

## Observations

1. **Predictable tail latency**: `bmoon-native` exhibits very tight p95/median ratios across all workloads (typically 1.01x–1.06x), with zero JIT warm-up spikes.
2. **Small footprint & instant startup**: At 4.16 MiB stripped, ~4.1 ms cold startup, and ~6.4 MiB RSS, `bmoon-js` is well suited for lightweight CLI scripting and embedded Pure MoonBit runtimes without bundling V8/Node.js.
3. **Interpreter throughput**: On sustained numeric/allocation loops (`int_loop_20k`, `float_loop_20k`), the Pure MoonBit interpreter is ~6–7x slower than V8 (expected without JIT/AOT), while on short-lived `vm.runInNewContext` recursive call workloads (`fn_calls_fib18`), `bmoon-native` matches V8 (~1.45 ms vs ~1.47 ms).
