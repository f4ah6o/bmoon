# Official Blood v0.0.30 package verification

This document records the reproducible verification lane for the unmodified
official Blood packages `pkg/cbor`, `pkg/toml`, and `pkg/lz4` from
`anomalyco/blood` at tag `v0.0.30`
(`c28f09053cb2fdabfd3bd6ee6aa8222ad3614309`).

## Scope

- Production lane: every `.blood` file except `package.blood` and
  `*_tests.blood`. Only this lane contributes to file, function, and generated
  compile error totals.
- Upstream-test lane: `*_tests.blood` is collected separately. It never
  contributes to production totals, and its execution is reported separately.
- `bmoon check` and `bmoon transpile` use `--compat generic`; no
  `blood-browser-js` merge or test hoisting is applied.
- Generated output is not patched, and the upstream checkout is read-only.

## Reproduction

```sh
# Read-only checkout of the fixed upstream input
git init /tmp/blood-official
git -C /tmp/blood-official remote add origin https://github.com/anomalyco/blood.git
git -C /tmp/blood-official fetch --depth 1 origin c28f09053cb2fdabfd3bd6ee6aa8222ad3614309
git -C /tmp/blood-official checkout FETCH_HEAD

# Pinned Blood v0.0.30 compiler (Linux x86_64, SHA-256 verified)
mkdir -p /tmp/blood-official-bin
curl -fsSL https://github.com/anomalyco/blood/releases/download/v0.0.30/blood-0.0.30-linux-x86_64.tar.gz -o /tmp/blood-official-bin.tar.gz
echo "634709a5df3dcea0b6922ad6d48c426cfe92987f1457c4a13e678ab4915cf1ab  /tmp/blood-official-bin.tar.gz" | sha256sum -c -
tar -xzf /tmp/blood-official-bin.tar.gz -C /tmp/blood-official-bin

# Unit tests for scope/error parsing helpers
node --test scripts/run_blood_official_pkgs_test.mjs

# Re-measure production lane and collect the upstream-test lane separately
node scripts/run_blood_official_pkgs.mjs \
  --blood-src /tmp/blood-official \
  --out-dir /tmp/blood-official-out \
  --out-json /tmp/blood-official.json \
  --blood-bin /tmp/blood-official-bin/blood \
  --mode report

# Later integration gate: fail unless all selected targets type-check
node scripts/run_blood_official_pkgs.mjs \
  --blood-src /tmp/blood-official \
  --out-dir /tmp/blood-official-out \
  --out-json /tmp/blood-official.json \
  --blood-bin /tmp/blood-official-bin/blood \
  --mode require
```

The JSON report contains the pinned SHA, per-file SHA-256, bmoon check and
transpile summaries, per-target MoonBit error counts and codes, log paths, and
the separate upstream-test inventory.

The script runs all four targets by default and prints one `OFFICIAL_TARGET`
line per target. `totals.by_target` holds per-target counts;
`totals.production_errors_sum_across_targets` is their sum. The table below is
the **native** count (1,849), not the four-target sum (7,396). `--mode check`
requires a pinned source plus passing bmoon check/transpile; `--mode require`
additionally requires every selected MoonBit target to type-check.

## L1–L6 Attainment Ladder & CI Regression Gate

Each unmodified official package (`pkg/cbor`, `pkg/toml`, `pkg/lz4`) is
classified on a strict six-level attainment ladder so unexecuted tests or
unverified parity are never promoted as PASS:

| Level | Requirement | Current status (`cbor` / `toml` / `lz4`) |
| --- | --- | --- |
| `L1_PARSE` | `bmoon check --compat generic` PASS | PASS / PASS / PASS |
| `L2_TRANSPILE` | `L1_PARSE` + `bmoon transpile --compat generic` PASS | PASS / PASS / PASS |
| `L3_MOON_CHECK` | `L2_TRANSPILE` + `moon check --target <t>` 0 errors on all 4 targets | FAIL (397 / 1,297 / 155) |
| `L4_MOON_TEST` | `L3_MOON_CHECK` + upstream `*_tests.blood` executed & PASS | `NOT_RUN` (`COLLECTED_NOT_RUN`) |
| `L5_CROSS_TARGET_EXEC` | `L4_MOON_TEST` across `native`, `js`, `wasm`, `wasm-gc` | `NOT_RUN` |
| `L6_OFFICIAL_PARITY` | `L5_CROSS_TARGET_EXEC` + differential parity vs pinned official Blood binary | `NOT_RUN` |

CI enforces `docs/blood-official-pkgs-baseline.json` via `--baseline` so
attained levels (`L2_TRANSPILE`), parsed/lowered production file & function
counts (`28` files / `779` functions), upstream test inventory (`233` tests),
and per-target `moon check` error ceilings (`397` / `1,297` / `155`) cannot
regress.

## Baseline at bmoon `42e7322` (#61 follow-up)

`bmoon check --compat generic` passes for all three production inputs. The
unmodified generated MoonBit fails `moon check` on all four targets at this
HEAD:

| Package | Production files | Functions | Native errors (HEAD) | #61 recorded |
| --- | ---: | ---: | ---: | ---: |
| `pkg/cbor` | 7 | 275 | 397 | 391 |
| `pkg/toml` | 17 | 440 | 1,297 | 1,303 |
| `pkg/lz4` | 4 | 64 | 155 | 155 |
| **Total** | **28** | **779** | **1,849** | **1,849** |

At base `42e7322` the same script already reproduces 397 / 1,297 / 155, so
#61's recorded 391 / 1,303 values are not reproducible at that base. They
remain historical until PR⑥ updates the benchmark metadata. JS, wasm, and
wasm-gc currently report the same error counts as native.

Upstream-test inventory (separate lane, not part of the production totals):

| Package | Test files | Declared tests | Status at baseline |
| --- | ---: | ---: | --- |
| `pkg/cbor` | 3 | 48 | `COLLECTED_NOT_RUN` |
| `pkg/toml` | 4 | 81 | `COLLECTED_NOT_RUN` |
| `pkg/lz4` | 6 | 104 | `COLLECTED_NOT_RUN` |
| **Total** | **13** | **233** | `COLLECTED_NOT_RUN` |

Until the generated modules type-check, paired ABBA timing, external consumer
execution, and speed ratios remain `NOT_RUN` / `null`.
