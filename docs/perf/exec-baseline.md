# Generated Native Code Execution Performance Baseline (`PR B`)

Reproducible native execution benchmark comparing:
- **A (Official Blood native)**: checked dynamically (`BLOOD_NATIVE_BIN`, `blood`, `bloodc`). Recorded as `BLOCKED` with exact reason and reproduction command when unavailable on the runner (never substituting an interpreter). Note: A vs B includes backend/runtime differences (LLVM/Blood runtime vs MoonBit C/native backend).
- **B (`bmoon` transpiled native)**: unmodified Blood source (`bench/perf/exec/blood/workloads.blood`) transpiled via `scripts/bmoon.mjs transpile --compat generic`, compiled with `moon build --target native --release`.
- **C (Hand-written MoonBit native)**: idiomatic MoonBit (`bench/perf/exec/handwritten/workloads.mbt`) implementing the exact same algorithms, `UInt64` widths, boundary conditions, and iteration counts without precomputation or faster stdlib substitutions, compiled with `moon build --target native --release`.

## Workload Suite (6 Supported Categories)

| Workload | Category | Description |
|---|---|---|
| `int_agg` | Integer aggregation | `u64` LCG + bitwise shift/xor accumulation |
| `array_scan` | Array scan & update | `Vec[u64]` fill + multi-round in-place neighbor update + checksum |
| `branch_call` | Branching & function calls | Multi-way branch dispatch across helper functions |
| `struct_enum` | Struct & enum dispatch | Plain struct value updates + 4-variant payload enum `match` |
| `high_alloc` | High allocation | Repeated temporary `Vec[u64]` allocation, transform, and fold |
| `string_proc` | String processing | ASCII byte scan, classification, and FNV-1a hash |

### Unsupported / Out-of-Scope Categories
- `multithreaded_concurrency`: `NOT_RUN` (generic Blood thread/channel runtime not yet mapped to MoonBit native threads)
- `resumable_effect_handlers`: `NOT_RUN` (multi-shot/resumable continuations outside direct lowering)
- `raw_pointer_ffi`: `NOT_RUN` (unsafe raw pointers outside safe Pure MoonBit codegen)

## Methodology & Repro Commands

- Multi-seed (`seed=0, 1, 42`) + minimum-size boundary check (`B.answer === C.answer`) and input-sensitivity check (`answer(1) !== answer(42)`).
- Same host, fresh OS process per sample, **ABBA** interleaved order (`smoke`: warmup=1, 2 blocks = 4 samples each; `full`: warmup=3, 10 blocks = 20 samples each).
- Relative speed: `C_median_ms / B_median_ms * 100%` (100% = B matches hand-written C).
- Smoke: `node scripts/perf_exec_harness.mjs smoke --out /tmp/perf-exec-out`
- Full: `node scripts/perf_exec_harness.mjs full --out /tmp/perf-exec-out`
- With official Blood native compiler (if installed): `BLOOD_NATIVE_BIN=/path/to/blood node scripts/perf_exec_harness.mjs full --out /tmp/perf-exec-out`

## Provisional vs Long-Term Targets (Informational — Not CI Gate)

| Metric | Provisional Target | Long-Term Reference |
|---|---:|---:|
| B vs A (Official Blood native) | >= 50% | >= 90% |
| B vs C (Hand-written MoonBit native) | >= 70% | >= 95% |
