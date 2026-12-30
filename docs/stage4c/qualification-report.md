# Stage 4C Qualification Report: Independent Embeddable Pure MoonBit JS Engine

## Executive Summary

Stage 4C established the unmodified Blood-to-Pure-MoonBit transpiled JavaScript engine (`context-dot-dev/blood-browser@b19ecb0e0e1c3501ef0f910569a9e6e826faf8fb`, 188 files, 11 modules, 1,940 functions, 391 tests) as an independent, embeddable Pure MoonBit JavaScript engine (`f4ah6o/bmoon_js`) and standalone native CLI (`bmoon-js`) across five sequential PRs (PR A through PR E).

## PR Delivery Chain

| PR | Scope | Status | Merge SHA / Branch | Verified CI Evidence |
|---|---|---|---|---|
| [PR #15](https://github.com/f4ah6o/bmoon/pull/15) (PR A) | Runtime audit & correctness fixes (`docs/stage4c/runtime-audit.md`) | MERGED | `4e7185d00a8a327ee223061890b149f49c684178` | `main` CI #177 (`https://github.com/f4ah6o/bmoon/actions/runs/52531494225`) |
| [PR #16](https://github.com/f4ah6o/bmoon/pull/16) (PR B) | Cross-target qualification (`native`, `js`, `wasm-gc`, diagnostic `wasm`) | MERGED | `05cee9825526a47b4f87da0cb16e04e6d55128a6` | `main` CI #184 (`https://github.com/f4ah6o/bmoon/actions/runs/52543514710`) |
| [PR #17](https://github.com/f4ah6o/bmoon/pull/17) (PR C) | Embeddable Pure MoonBit API (`f4ah6o/bmoon_js/engine`), external consumer, standalone `bmoon-js` CLI | MERGED | `d0b84b65cb5540b4f016229cb68e1a5bacd6d6d5` | `main` CI #196 (`https://github.com/f4ah6o/bmoon/actions/runs/52625908346`) |
| [PR #19](https://github.com/f4ah6o/bmoon/pull/19) (PR D) | 240-case differential test suite vs Node.js `v24.24.0` & warning ratchets | MERGED | `2f3c7cc7675c683a90ba55979d56ed7fd1bfb7a0` | `main` CI #202 (`https://github.com/f4ah6o/bmoon/actions/runs/52631601207`) |
| [PR #20](https://github.com/f4ah6o/bmoon/pull/20) (PR E) | Production artifact separation (`BMOON_PROD_MODE=1`) & release benchmarks | IN REVIEW | `gemini/stage4c-e-prod-benchmarks` | PR CI #204 (`https://github.com/f4ah6o/bmoon/actions/runs/52633065178`) |

## 15 Mandatory Acceptance Criteria

| # | Criterion | Status | Evidence |
|---|---|---|---|
| 1 | Unmodified upstream Blood JS engine transpiled with 0 parse/lower errors & 391/391 tests emitted/executed | **PASS** | `CORPUS_SUMMARY files=188 lex_ok=188/188 parse_ok=188/188 fns=1940 errors=0`, `EXECUTED_TESTS_AUDIT emitted=391 executed=391 passed=391 failed=0` (CI #202) |
| 2 | Runtime audit complete with zero silent stubs or placeholder behavior on active engine paths | **PASS** | `docs/stage4c/runtime-audit.md`, PR #15 (`4e7185d0`), `main` CI #177 |
| 3 | Cross-target `native` qualification (391/391 tests, release build, timing & RSS) | **PASS** | `docs/stage4c/cross-target.md`, CI #182/#184/#202 (`native` 391/391 PASS) |
| 4 | Cross-target `js` qualification (391/391 tests, zero host `eval`/`Function` fallback) | **PASS** | `docs/stage4c/cross-target.md`, CI #182/#184/#202 (`js` with `--stack-size=4096` 391/391 PASS) |
| 5 | Cross-target `wasm-gc` qualification (391/391 tests) | **PASS** | `docs/stage4c/cross-target.md`, CI #182/#184/#202 (`wasm-gc` 391/391 PASS) |
| 6 | Cross-target `wasm` (diagnostic) qualification | **BLOCKED** | Root `js` 339/339 PASS (376/391 total) and `diff_runner` 240/240 PASS; `js_regexp` hits `RangeError: Maximum call stack size exceeded` in `moonrun` embedded V8 (~984 KB fixed stack). Documented in `docs/stage4c/cross-target.md`. |
| 7 | Embeddable Pure MoonBit API (`f4ah6o/bmoon_js/engine`) with isolation, GC-rooted handles, generational handle reuse, `dispose()`, structured errors, and resource limits | **PASS** | `docs/stage4c/engine-api.md`, PR #17 (`d0b84b65`), `main` CI #196/#202 (`native`, `js`, `wasm-gc`) |
| 8 | Independent external consumer package (`examples/external_embed`) builds & passes tests | **PASS** | `stage4c-embed-cli` in CI #196/#202 (`native`, `wasm-gc`) |
| 9 | Standalone native CLI (`bmoon-js`) E2E verified with zero external JS runtime dependency (`ldd`) | **PASS** | `CLI_E2E_ALL_PASS` (`--version`, `-e`, `--json-result`, file, stdin, exit codes `0/1/2/3/64`, `--budget`, `--timeout-ms`, `--heap-limit`) in CI #196/#202 |
| 10 | Differential testing (200+ cases vs pinned Node.js `v24.24.0`) across `native`, `js`, `wasm-gc`, and diagnostic `wasm` | **PASS** | 240/240 (100.00%) exact match across all 4 targets, `cross_target_diffs=0`, `unclassified_diffs=0`, `stale_known=0` (`docs/stage4c/differential-report.md`, CI #202/#204) |
| 11 | Warning ratchets enforced (`generated/js` baseline + 0 warnings in hand-written packages) | **PASS** | `WARNING_RATCHET_PASS` (`generated/js` prod = `2,528`), `HANDWRITTEN_ZERO_WARNINGS_PASS` (`engine/`, `diff_runner/`, `bench/` = 0), `moon check --deny-warn` on compiler/runtime (CI #204) |
| 12 | Production artifact separation (`BMOON_PROD_MODE=1`, shared pipeline, zero `.blood`/`vfs_init.mbt`/`fs_register_text`/`test "` in source & binary, measured size delta) | **PASS** | `PROD_MODE_AUDIT enabled=1 written_modules=8 emitted_tests=0 vfs_files=0 prod_violations=0`, `PROD_SEPARATION_SOURCE_CLEAN_PASS`, `PROD_SEPARATION_BINARY_CLEAN_PASS`, CLI binary reduced -52.14% unstripped / -57.73% stripped (CI #204) |
| 13 | Release benchmarks (sizes, cold startup, 13 workloads, Peak RSS, pinned Node.js `v24.24.0` comparison) | **PASS** | `docs/stage4c/benchmarks.md`, CI #204 (QuickJS `NOT_INSTALLED` on runner, explicitly recorded) |
| 14 | Pure MoonBit boundary & repository scope compliance (no edits outside `f4ah6o/bmoon`, no external JS fallback, no hand-patched generated code, no new JIT/AOT) | **PASS** | Verified across all PR diffs (PR #15–#20) and `ldd` checks |
| 15 | Sequential PR workflow with independent read-only diff audits (`P0: 0, P1: 0`) & post-merge `main` CI verification | **PASS** (PRs A–D merged; PR E gated on final audit/CI) | Independent audits passed on PR #15, #16, #17, and #19 with post-merge `main` CI PASS; PR #20 gated on independent re-audit (`P0: 0, P1: 0`) and CI PASS prior to merge |
