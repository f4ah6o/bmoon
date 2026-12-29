# Stage 4C PR B: Cross-Target Generated Engine Qualification

- **Base commit**: `4e7185d00a8a327ee223061890b149f49c684178` (`main`, after PR #15 / Stage 4C PR A)
- **Pinned upstream**: `context-dot-dev/blood-browser@b19ecb0e0e1c3501ef0f910569a9e6e826faf8fb` (188 files, 11 modules, 1,940 functions, 391 emitted tests, 0 skipped)
- **Measured CI Run**: [#182](https://github.com/f4ah6o/bmoon/actions/runs/52540775789) (`b13f6ad5426b38c80460d41a6b99e64e6706d357`, `ubuntu-latest`, Node.js 24, MoonBit `--release`)
- **Default-stack baseline CI Run**: [#181](https://github.com/f4ah6o/bmoon/actions/runs/52539220093) (`dcb45c8c58cd00adb8c255c10c8dbcdc9e3dfeda`)

## 1. Cross-Target Qualification Summary

| Target | Gate | `moon check` | `moon build --release` | `moon test --release` (all 7 pkgs) | Executed / Passed / Failed | Root `js` (339) | Peak RSS (`js`) | Status |
|---|---|---:|---:|---:|---:|---:|---:|---|
| `native` | Mandatory | 3 s | 4 s | 253 s | 391 / 391 / 0 | 339 / 339 | 1,985,092 KB | **PASS** |
| `js` (`--stack-size=4096`) | Mandatory | 3 s | 2 s | 273 s | 391 / 391 / 0 | 339 / 339 | 1,701,264 KB | **PASS** |
| `wasm-gc` | Mandatory | 4 s | 5 s | 210 s | 391 / 391 / 0 | 339 / 339 | 590,324 KB | **PASS** |
| `wasm` (linear-memory) | Diagnostic | 3 s | 3 s | 182 s | 376 / 376 / 0 (`rc=255`) | 339 / 339 | 403,196 KB | **BLOCKED** (`js_regexp` only) |

> **All 3 mandatory gates (`native`, `js`, `wasm-gc`) pass 391/391 unmodified Blood JS engine tests (including all 339 root `js` tests) with 0 skipped and 0 failures.**

## 2. Per-Package Execution Time & Peak RSS (CI #182)

| Package | Tests | `native` wall / RSS | `js` wall / RSS | `wasm-gc` wall / RSS | `wasm` wall / RSS |
|---|---:|---:|---:|---:|---:|
| `generated/js_json` | 3 | 14.87 s / 154,292 KB | 0.24 s / 65,780 KB | 0.32 s / 56,336 KB | 0.38 s / 63,812 KB |
| `generated/js_num` | 11 | 4.06 s / 200,368 KB | 0.26 s / 61,220 KB | 0.36 s / 71,000 KB | 0.33 s / 66,720 KB |
| `generated/js_big` | 4 | 2.53 s / 140,612 KB | 0.14 s / 54,904 KB | 0.19 s / 62,360 KB | 0.24 s / 58,900 KB |
| `generated/js_date` | 4 | 2.69 s / 142,864 KB | 0.22 s / 59,844 KB | 0.21 s / 63,976 KB | 0.27 s / 62,640 KB |
| `generated/js_regexp` | 15 | 8.35 s / 334,008 KB | 0.79 s / 133,280 KB | 0.52 s / 78,792 KB | **ABORT (`rc=255`)** / 71,176 KB |
| `generated/js_parse` | 15 | 14.72 s / 346,480 KB | 0.45 s / 78,592 KB | 0.74 s / 81,484 KB | 0.70 s / 103,048 KB |
| `generated/js` | 339 | 204.83 s / 1,985,092 KB | 270.63 s / 1,701,264 KB | 207.44 s / 590,324 KB | 179.33 s / 403,196 KB |

## 3. Release Artifact Sizes (CI #182)

| Artifact | `native` | `js` | `wasm-gc` | `wasm` |
|---|---:|---:|---:|---:|
| `generated/js/js.core` | 8.9 M | 8.9 M | 8.9 M | 8.9 M |
| `generated/js_parse/js_parse.core` | 954 K | 955 K | 954 K | 954 K |
| `generated/js_regexp/js_regexp.core` | 648 K | 649 K | 648 K | 648 K |
| `runtime/runtime.core` | 457 K | 457 K | 457 K | 457 K |
| `generated/js` blackbox test artifact | 6.3 M (`.exe`) / 14 M (`.c`) | 2.8 M (`.js`) | 5.2 M (`.wasm`) | 5.2 M (`.wasm`) |
| `generated/js` internal test artifact (339 tests + VFS) | 38 M (`.exe`) / 46 M (`.c`) | 11 M (`.js`) | 9.4 M (`.wasm`) | 8.5 M (`.wasm`) |

## 4. Warning Histogram (`moon check --target <t> generated/js`)

Warning counts are identical across all 4 targets (**2,534 total** warnings on `generated/js`, 0 errors):

| Code | Count | Category |
|---|---:|---|
| `[0020]` | 2,162 | Unused variable / parameter in transpiled Blood bodies |
| `[0035]` | 211 | Redundant / unreachable pattern or branch |
| `[0092]` | 57 | Structural / style lint |
| `[0023]` | 30 | Unused mutability (`let mut` never mutated) |
| `[0027]` | 23 | Unused field / private item |
| `[0046]` | 19 | Unused type parameter / annotation |
| `[0012]` | 11 | Unused function / helper |
| `[0002]` | 11 | Unused constructor / variant |
| `[0024]` | 5 | Unused local binding |
| `[0033]` | 4 | Deprecated / redundant syntax |
| `[0004]` | 1 | Unused private helper |

## 5. Shared Transpiler Fix & Host Stack Limit Analysis

### 5.1 Shared Transpiler Fix (`lower` + `codegen/moonbit`)
- **Problem**: Consecutive `defer` statements in a Blood block were lowered into nested `TryFinally` nodes, and `codegen/moonbit` emitted nested `try { ... } catch { ... }` + IIFE closures for every `TryFinally` block. On V8-hosted targets (`js`, `wasm`), each nested `TryFinally` added extra JS/Wasm call frames in recursive parser/interpreter functions.
- **Fix**:
  - `lower/lower.mbt`: Coalesced consecutive `Defer` statements in a block into a single `TryFinally(body, defers)` in LIFO order.
  - `codegen/moonbit/emit_expr.mbt`: Emitted tail `try { ... } catch { ... } noraise { ... }` without wrapping IIFE closures when the `TryFinally` is the final statement of a block.
  - Added unit regression test in `lower/lower_test.mbt` and updated `bmoon_test.mbt`.

### 5.2 Node.js 24 Default V8 Stack (`984 KB`) vs Linux Native (`8192 KB`)
- Under Node.js 24's default `--stack-size=984` KB (CI #181):
  - `js` passed **389/391** tests and failed only **2** stack-limit tests with `RangeError: Maximum call stack size exceeded`:
    1. `generated/js_regexp/module.mbt:4979` (`"regexp rejects excessive nesting before exhausting the native stack"`, upstream `pkg/engine/js/regexp_tests.blood:130`: `Vec.filled(4096, '(')` and `Vec.filled(4096, '[')`)
    2. `generated/js/module.mbt:49414` (`"a script can catch running out of stack and go on"`)
  - With a 4096 KB V8 stack (`node --stack-size=4096`), Blood's own recursion/nesting guards trigger cleanly before V8's host stack limit and `js` passes **391/391** (CI #182).

### 5.3 `wasm` Diagnostic Gate: Minimal Repro & Root Cause
- **Status**: `BLOCKED` on `generated/js_regexp` only (**376/391** pass, including **339/339** root `js` tests, `js_json` 3/3, `js_num` 11/11, `js_big` 4/4, `js_date` 4/4, `js_parse` 15/15).
- **Minimal Repro**:
  ```bash
  moon test -v generated/js_regexp --target wasm --release
  ```
  Fails inside `"regexp rejects excessive nesting before exhausting the native stack"` (`pkg/engine/js/regexp_tests.blood:130`, parsing 4096 nested `'('` / `'['` groups) with:
  ```text
  Error: failed to execute a MoonBit test
      RangeError: Maximum call stack size exceeded
  Error: failed to run test for target Wasm
  ```
- **Root Cause**: `moon test --target wasm` executes `.wasm` test binaries via MoonBit's bundled `moonrun` binary (which embeds V8 with a fixed ~984 KB host stack and does not expose a `--stack-size` CLI flag). Unlike `wasm-gc` (whose WasmGC frames are smaller and pass 391/391 within `moonrun`'s stack) and `js` (which runs on `node` where `--stack-size=4096` can be configured), linear-memory `wasm` frames overflow `moonrun`'s embedded V8 stack before Blood's own regexp nesting depth guard is reached.
- **Verification**: All 339 root `js` engine tests — including stack-overflow catching, GC rooting, RegExp execution via JS, and Wasm-in-JS — pass 339/339 on `wasm`.

