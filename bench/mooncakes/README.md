# Isolated Mooncakes Practical Benchmark Module

This module is intentionally isolated from the root `f4ah6o/bmoon` module so the transpiler itself stays Pure MoonBit with zero external dependencies.

`scripts/perf_mooncakes.mjs` copies this directory, current `runtime/`, and freshly regenerated `generated/` modules (transpiled from CI-pinned `blood-browser` in `blood-browser-js` compat mode, with zero manual edits) into a temporary build workspace and builds 6 separate Native release binaries so binary size and peak RSS are measured per implementation.

Pair 3 compares `js_date` (ISO-8601 parse via `parse_in(..., Zone::utc())` and `iso_string`) against `moonbitlang/x/time@0.5.10` (`PlainDateTime::from_str` and `to_string`), both normalized to JS `toISOString` millisecond form. The mooncakes side applies a `canonical_iso` adapter inside the timed loop to pad/trim `to_string()` fractional seconds and append `Z`; this asymmetric adapter cost is disclosed in the result metadata. The expected values come from Node.js `Date.parse` / `Date.prototype.toISOString`; any wrong answer fails verification and suppresses the speed ratio.

Independence was confirmed at the source level: `js_date` is generated from the pinned `blood-browser` `pkg/engine/js/date_parse.blood` and `date.blood`, while `moonbitlang/x@0.5.10` implements `PlainDateTime` parsing and formatting in its own `time/plain_date_time.mbt` / `plain_time.mbt` / `plain_date.mbt` sources. The two binaries are built separately and measure execution time, binary size, and peak RSS independently.
