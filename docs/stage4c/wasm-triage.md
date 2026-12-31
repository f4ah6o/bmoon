# Stage 4c `target=wasm` Failure Triage (`blood-browser@b19ecb0e`)

## Summary

- **CI Reference**: [`ci` run `52931472038`](https://github.com/f4ah6o/bmoon/actions/runs/52931472038) / job [`163875128385`](https://github.com/f4ah6o/bmoon/actions/runs/52931472038/job/163875128385) (`stage4c cross-target (wasm)`, step 7) on baseline `main` `f3ed5354776a1b539176e2fdc3683f5465f840af`.
- **Pinned Upstream**: `context-dot-dev/blood-browser@b19ecb0e0e1c3501ef0f910569a9e6e826faf8fb` (kept unchanged; distinct from drift candidate `f0302b6f`).
- **Classification**: **External runtime stack-size limitation (`moonrun` embedded V8 stack budget)** — **not** a `bmoon` codegen/lowering miscompilation.
- **Outcome by Phase (`target=wasm`)**:
  - `moon check generated/js --target wasm`: **PASS** (`CHECK_TIME_SEC target=wasm sec=2`)
  - `moon build generated/js --target wasm --release`: **PASS** (`BUILD_TIME_SEC target=wasm sec=3`)
  - `moon test --target wasm --release`: **FAIL** (`rc=255`, `emitted=391`, `executed=376`, `passed=376`, `failed=0`, `TOTAL_TEST_TIME_SEC target=wasm sec=234`)

## Isolated Package-Level Results (`blood-browser@b19ecb0e`)

| Package | `native` | `js` (`--stack-size=4096`) | `wasm-gc` | `wasm` (`moonrun`) |
| --- | --- | --- | --- | --- |
| `generated/js_json` | PASS (3/3) | PASS (3/3) | PASS (3/3) | PASS (3/3) |
| `generated/js_num` | PASS (11/11) | PASS (11/11) | PASS (11/11) | PASS (11/11) |
| `generated/js_big` | PASS (4/4) | PASS (4/4) | PASS (4/4) | PASS (4/4) |
| `generated/js_date` | PASS (4/4) | PASS (4/4) | PASS (4/4) | PASS (4/4) |
| `generated/js_parse` | PASS (15/15) | PASS (15/15) | PASS (15/15) | PASS (15/15) |
| `generated/js` | PASS (339/339) | PASS (339/339) | PASS (339/339) | PASS (339/339) |
| `generated/js_regexp` | PASS (15/15) | PASS (15/15) | PASS (15/15) | **FAIL** (`RangeError`, aborted) |
| **Total** | **391/391 PASS** | **391/391 PASS** | **391/391 PASS** | **376/391 PASS (1 pkg abort)** |

## Exact Failing Test & Stack Trace

Local reproduction with `moon 0.1.20261207 (454d7df 2026-12-07)`, `moonc v1.0.0-rc2+ca74ebe6d (2026-12-04)`, `moonrun 0.1.20261207` matches CI job `163875128385` identically:

- **Failing test**: `generated/js_regexp/module.mbt:4979` — `"regexp rejects excessive nesting before exhausting the native stack"`
- **Error**:
  ```text
  RangeError: Maximum call stack size exceeded
      at @f4ah6o/bmoon/runtime.len[Array[UInt16]] (...)
      at @f4ah6o/bmoon/generated/js_regexp.peek (...)
      at @f4ah6o/bmoon/generated/js_regexp.disjunction (...)
      at @f4ah6o/bmoon/generated/js_regexp.capture (...)
      at @f4ah6o/bmoon/generated/js_regexp.group (...)
      at @f4ah6o/bmoon/generated/js_regexp.term (...)
      at @f4ah6o/bmoon/generated/js_regexp.disjunction (...)
  ```

## Root Cause Analysis

1. The test constructs a deeply nested regular expression (`(((...)))`) specifically designed to hit `blood-browser`'s recursive-descent nesting depth guard before overflowing the host stack.
2. Each nesting level traverses a 4-frame mutual recursion cycle (`disjunction -> term -> group -> capture -> disjunction`) plus leaf helpers (`peek` -> `@runtime.len`).
3. On `target=js`, `.github/workflows/ci.yml` already wraps Node with `--stack-size=4096` (4 MiB) so the V8 JS stack exceeds the nesting guard threshold.
4. On `target=wasm`, `moon test` executes compiled linear-memory Wasm via `moonrun`'s embedded V8 runtime, which uses V8's default ~984 KiB call stack and does not expose a `--stack-size` passthrough option. Because MoonBit's linear-memory `wasm` backend allocates larger call frames per recursive step than `wasm-gc` or `native`, V8 throws `RangeError: Maximum call stack size exceeded` before `blood-browser`'s nesting guard triggers.
5. Because `check` and `--release` build pass cleanly, 6 of 7 packages (`376/376` tests) pass on `wasm`, and `js_regexp` passes `15/15` on `native`, `js` (4 MiB stack), and `wasm-gc`, this is confirmed as an external runtime stack-budget constraint rather than a `bmoon` transpilation defect.

## Third-Party Reproduction Commands

```bash
# 1. Checkout pinned blood-browser (read-only)
git init -q /tmp/blood-browser-pin
git -C /tmp/blood-browser-pin remote add origin https://github.com/context-dot-dev/blood-browser.git
git -C /tmp/blood-browser-pin fetch -q --depth 1 origin b19ecb0e0e1c3501ef0f910569a9e6e826faf8fb
git -C /tmp/blood-browser-pin checkout -q FETCH_HEAD

# 2. Generate packages in bmoon repo (matches .github/workflows/ci.yml)
BMOON_CORPUS_DIR=/tmp/blood-browser-pin/pkg/engine/js \
BMOON_VFS_ROOT=/tmp/blood-browser-pin \
BMOON_CORPUS_STRICT=1 \
BMOON_MAX_SKIPPED_TESTS=0 \
BMOON_MIN_EMITTED_TESTS=391 \
BMOON_OUT_DIR=generated \
BMOON_EMIT_MODULES=js.regexp.data,js.json,js.num,js.big,js.date,js.regexp,js.parse,js \
  moon run tools/corpus_check --target js

# 3. Isolate check / release build / per-package wasm test
moon check generated/js --target wasm
moon build generated/js --target wasm --release
moon test -v generated/js_regexp --target wasm --release     # Reproduces RangeError at module.mbt:4979
moon test -v generated/js_regexp --target wasm-gc --release  # PASS 15/15
moon test -v generated/js_regexp --target native --release   # PASS 15/15
# Note: to reproduce the target=js PASS (15/15) column, run with a Node wrapper passing --stack-size=4096 (as in .github/workflows/ci.yml).
```
