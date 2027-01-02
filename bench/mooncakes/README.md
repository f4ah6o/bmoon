# Isolated Mooncakes Practical Benchmark Module

This module is intentionally isolated from the root `f4ah6o/bmoon` module so the transpiler itself stays Pure MoonBit with zero external dependencies.

`scripts/perf_mooncakes.mjs` copies this directory, current `runtime/`, and freshly regenerated `generated/` modules (transpiled from CI-pinned `blood-browser` in `blood-browser-js` compat mode, with zero manual edits) into a temporary build workspace and builds 12 separate Native release binaries (six js_* pairs plus six binaries for the official Blood cbor/toml/lz4 pairs) so binary size and peak RSS are measured per implementation.

Pair 3 compares `js_date` (ISO-8601 parse via `parse_in(..., Zone::utc())` and `iso_string`) against `moonbitlang/x/time@0.5.10` (`PlainDateTime::from_str` and `to_string`), both normalized to JS `toISOString` millisecond form. The mooncakes side applies a `canonical_iso` adapter inside the timed loop to pad/trim `to_string()` fractional seconds and append `Z`; this asymmetric adapter cost is disclosed in the result metadata. The expected values come from Node.js `Date.parse` / `Date.prototype.toISOString`; any wrong answer fails verification and suppresses the speed ratio.

Independence was confirmed at the source level: `js_date` is generated from the pinned `blood-browser` `pkg/engine/js/date_parse.blood` and `date.blood`, while `moonbitlang/x@0.5.10` implements `PlainDateTime` parsing and formatting in its own `time/plain_date_time.mbt` / `plain_time.mbt` / `plain_date.mbt` sources. The two binaries are built separately and measure execution time, binary size, and peak RSS independently.

## Official Blood Packages (`pkg/cbor`, `pkg/toml`, `pkg/lz4`)

The official Blood packages from `anomalyco/blood` pinned at `v0.0.30`
(`c28f09053cb2fdabfd3bd6ee6aa8222ad3614309`) are compared against independent Mooncakes
counterparts pinned in `scripts/perf_mooncakes.mjs`:

| Blood package | Mooncakes counterpart | Pair id | Status |
| --- | --- | --- | --- |
| `pkg/cbor` | `moonbitstack/moonjson@0.6.1` (`src/cbor`) | `blood_pkg_cbor_vs_moonjson_cbor` | `MEASURED` |
| `pkg/toml` | `moonbit-community/toml@0.5.2` | `blood_pkg_toml_vs_moonbit_community_toml` | `MEASURED` |
| `pkg/lz4` | `gaato/lz4@0.1.1` | `blood_pkg_lz4_vs_gaato_lz4` | `MEASURED` |

Production `.blood` files (excluding `package.blood` and `*_tests.blood`, matching the release
benchmark build scope) are transpiled with `bmoon transpile --compat generic` as packages
`bench_mooncakes/generated/{cbor,toml,lz4}`. Source review found no `extern`, FFI, `unsafe`, or
`moonbitlang/core` references in the Blood packages, and the Mooncakes counterparts are separate
MoonBit implementations. Unmodified generated modules compile with 0 errors on all four targets
(28 production files / 779 functions), release-build 12/12, pass the external consumer (4/4
targets), pass the upstream `*_tests.blood` lane (233 tests) and official Blood v0.0.30 parity
(`L6_OFFICIAL_PARITY`).

### Paired ABBA harness (implemented)

`scripts/perf_mooncakes.mjs` now measures all three pairs with the same interleaved ABBA protocol as
the `js_*` pairs (smoke: warmup 2 / 3 blocks; full: warmup 3 / 10 blocks, 20 samples per side) and
verifies both sides against independent Node.js oracles before any speed ratio is emitted:

- **CBOR** (`bin_cbor_bmoon`, `bin_cbor_mooncakes`, `corpus_cbor`, 10 cases): decode each RFC 8949
  data item and re-encode it deterministically (Blood `@cbor.decode` +
  `@cbor.encode_deterministic`; Mooncakes `@cbor.load` + `@cbor.dump` with the default deterministic
  policy). Both sides must produce the same lowercase hex for every case, and that hex must equal
  the deterministic re-encoding computed by the independent Node.js CBOR oracle in
  `oracleCborCanonicalHex`. The corpus includes an unsorted map to exercise deterministic key
  ordering.
- **TOML** (`bin_toml_bmoon`, `bin_toml_mooncakes`, `corpus_toml`, 8 documents): parse each document
  and normalize the parsed tree to canonical sorted-key JSON (UTF-16 code-unit key order), then
  hash it with FNV-1a 32. The normalized hash must equal the independent Node.js TOML subset
  parser oracle (`oracleTomlCanonicalJson`). Floats and date-times are excluded from the corpus so
  the normalized form is unambiguous across implementations.
- **LZ4** (`bin_lz4_bmoon`, `bin_lz4_mooncakes`, `corpus_lz4`, 6 byte payloads incl. empty): frame
  compress each payload, decompress the frame and verify the round-trip equals the input; the
  FNV-1a 32 hash of the output hex is checked against the oracle. Because compressed frame bytes
  legitimately differ between implementations, the pair also runs a mutual decode pass: Blood
  frames are decoded by the Mooncakes binary and Mooncakes frames by the Blood binary (`decode`
  mode), and every decoded payload must match the same round-trip hash.

Each pair result in `results.json` carries `verified`, `speed_ratio_pct` (Mooncakes / bmoon *
100), `time_ratio_x` (bmoon / Mooncakes), per-case timings, binary sizes, peak RSS and the pinned
`blood_official_sha`. `OFFICIAL_PACKAGE_CANDIDATES` (exported by `scripts/perf_mooncakes.mjs` and
recorded as `official_package_candidates` in `results.json`) keeps the preflight evidence
(L3/L4/L5/L6) and correctness contracts; `deferred_candidates` is now empty. The official-package
negative control injects a wrong `HEX` / `NORM_HASH` / `ROUNDTRIP_HASH` record through
`verifyPairOutputs` / `evaluateMooncakesPair` and asserts the ratio is suppressed; it also asserts
nothing remains deferred and the candidates are marked `MEASURED`.

### Obtaining the official Blood source locally

`scripts/perf_mooncakes.mjs` needs the pinned official Blood source to transpile `pkg/cbor`,
`pkg/toml` and `pkg/lz4`. It defaults to `/tmp/blood-official`, can be overridden with
`--blood-official-src <dir>` or `BLOOD_OFFICIAL_SRC`, and verifies that the checkout HEAD equals
`BLOOD_OFFICIAL_PKG_PIN` (`c28f09053cb2fdabfd3bd6ee6aa8222ad3614309`):

```sh
git init /tmp/blood-official
git -C /tmp/blood-official remote add origin https://github.com/anomalyco/blood.git
git -C /tmp/blood-official fetch --depth 1 origin c28f09053cb2fdabfd3bd6ee6aa8222ad3614309
git -C /tmp/blood-official checkout FETCH_HEAD
node scripts/perf_mooncakes.mjs smoke \
  --blood-dir /tmp/blood-browser-pin \
  --blood-official-src /tmp/blood-official \
  --out /tmp/perf-out/mooncakes
```

The `perf-bench` workflow performs this checkout before invoking the benchmark.
