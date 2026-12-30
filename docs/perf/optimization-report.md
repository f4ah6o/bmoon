# bmoon Evidence-Based Performance Optimization Report (PR C)

## Bottleneck Ranking (Transpiler vs Generated Code)

| Rank | Side | Bottleneck | Measured Cost | Optimization Headroom | Compatibility Risk | Selected |
|---:|---|---|---|---|---|---|
| **1** | Transpiler (`codegen/moonbit`) | `EmitCtx.var_types` $O(N^2)$ hash-map deep copy of all module constants on every function/block/branch/match arm | `emit` = **80.0%** of total compile time on `single_file_10000` (`225.92 ms` / `282.4 ms`); `10k/1k` time ratio = **15.98x** (quadratic blowup at 100k lines) | Very High (eliminates $O(N^2)$ scaling across all generic & compat Blood modules) | **Near-Zero** (bit-for-bit identical output; verified by `scripts/check_heme_compat.mjs`) | **YES (PR C)** |
| **2** | Generated Code (`runtime` / `emit_expr`) | `s.byte(i)` emits `@runtime.str_byte(s, i)` in hot loops (`string_proc`) | `string_proc` **C/B = 9.6%** (`42.27 ms` vs `4.05 ms`, **10.4x slower** than hand-written MoonBit `s.code_unit_at(i)`) | High (~10x on ASCII/UTF-8 string byte scans) | Medium (must preserve exact UTF-8 byte semantics vs UTF-16 code units across `heme`, Test262, and Blood v0.0.28 differential tests) | Next Candidate |

## Selected Optimization (PR C): Split Immutable `module_var_types` from Local `var_types`

- **Files**: `codegen/moonbit/emit.mbt`, `codegen/moonbit/emit_expr.mbt`
- **Mechanism**:
  1. Store module-level and imported constant types in immutable `EmitCtx.module_var_types : Map[String, @ir.TypeRef]` (populated once in `build_emit_ctx`, never copied).
  2. Keep `EmitCtx.var_types : Map[String, @ir.TypeRef]` strictly for function/block-local bindings (starting empty `Map([])`).
  3. Route all 6 type lookups (`lookup_var_type`, `has_var_type`) through local `var_types` first, falling back to `module_var_types` — preserving exact shadowing semantics and **bit-for-bit identical generated MoonBit output**.
- **Constraints Respected**: No input-specific branches, no test deletions, no diagnostic omissions, no semantic changes, no direct edits to generated artifacts; `scripts/check_heme_compat.mjs` maintained at 0 unclassified diff.

## Verification Protocol
- Same-runner **ABBA** interleaved fresh-process comparison (`scripts/perf_abba.mjs`) against `main` (`7c88268b`) + **A/A noise floor** check on `single_file_10000` (n=20+20).
- Bit-for-bit output SHA-256 identity check on every fixture.
- Full `ci` (13 jobs including `phase5a-heme-compat` & `phase7-blood-differential`), `test262`, and `perf-bench` (`smoke` + `abba`).
