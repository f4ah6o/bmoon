# Isolated Mooncakes Practical Benchmark Module

This module is intentionally isolated from the root `f4ah6o/bmoon` module so the transpiler itself stays Pure MoonBit with zero external dependencies.

`scripts/perf_mooncakes.mjs` copies this directory, current `runtime/`, and freshly regenerated `generated/` modules (transpiled from CI-pinned `blood-browser` in `blood-browser-js` compat mode, with zero manual edits) into a temporary build workspace and builds 6 separate Native release binaries so binary size and peak RSS are measured per implementation.

Pair 3 compares `js_date` (ISO-8601 parse via `parse_in(..., Zone::utc())` and `iso_string`) against `moonbitlang/x/time@0.5.10` (`PlainDateTime::from_str` and `to_string`), both normalized to JS `toISOString` millisecond form. The mooncakes side applies a `canonical_iso` adapter inside the timed loop to pad/trim `to_string()` fractional seconds and append `Z`; this asymmetric adapter cost is disclosed in the result metadata. The expected values come from Node.js `Date.parse` / `Date.prototype.toISOString`; any wrong answer fails verification and suppresses the speed ratio.

Independence was confirmed at the source level: `js_date` is generated from the pinned `blood-browser` `pkg/engine/js/date_parse.blood` and `date.blood`, while `moonbitlang/x@0.5.10` implements `PlainDateTime` parsing and formatting in its own `time/plain_date_time.mbt` / `plain_time.mbt` / `plain_date.mbt` sources. The two binaries are built separately and measure execution time, binary size, and peak RSS independently.

## Official Blood Packages (`pkg/cbor`, `pkg/toml`, `pkg/lz4`)

The next candidates are the unmodified official Blood packages from `anomalyco/blood` pinned at
`v0.0.30` (`c28f09053cb2fdabfd3bd6ee6aa8222ad3614309`), compared against independent Mooncakes
counterparts pinned in `scripts/perf_mooncakes.mjs`:

| Blood package | Mooncakes counterpart | Status |
| --- | --- | --- |
| `pkg/cbor` | `moonbitstack/moonjson@0.6.1` (`src/cbor`) | `NOT_RUN` |
| `pkg/toml` | `moonbit-community/toml@0.5.2` | `NOT_RUN` |
| `pkg/lz4` | `gaato/lz4@0.1.1` | `NOT_RUN` |

Production `.blood` files (excluding `package.blood` and `*_tests.blood`, matching the release
benchmark build scope) pass `bmoon check --compat generic` (cbor: 7 files / 275 fns / 0 errors; toml: 17 files /
440 fns / 0 errors; lz4: 4 files / 64 fns / 0 errors). Source review found no `extern`, FFI,
`unsafe`, or `moonbitlang/core` references in the Blood packages, and the Mooncakes counterparts are
separate MoonBit implementations. The unmodified generated MoonBit modules now pass
`moon check --target <t>` on all four targets with 0 errors (28 production files / 779 functions),
release-build on all four targets (12/12), pass the external consumer (4/4 targets), and pass the
upstream `*_tests.blood` lane (233 tests) and official Blood v0.0.30 parity (L6_OFFICIAL_PARITY).

Paired ABBA measurement against the Mooncakes counterparts is `NOT_RUN` in this benchmark: the
paired harness for the official packages and their counterpart APIs is not implemented yet, so
`speed_ratio_pct` and `time_ratio_x` remain `null` and no numbers are fabricated. The results JSON
records each candidate in `deferred_candidates` with the pinned SHA, preflight evidence (current
compile/execution status), correctness contract (CBOR RFC 8949 deterministic byte equality, TOML
normalized output equality, LZ4 mutual encode/decode equality), and `abba_status: NOT_RUN`. The
official-package negative control feeds a wrong domain output record (CBOR `HEX`, TOML
`NORM_HASH`, LZ4 `ROUNDTRIP_HASH`) through `verifyPairOutputs` / `evaluateMooncakesPair` and
asserts the ratio is suppressed. The dashboard renders these entries in the excluded/deferred
candidates table.
