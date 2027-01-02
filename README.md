# bmoon

A Pure MoonBit transpiler from [Blood](https://blood-lang.org/) to [MoonBit](https://www.moonbitlang.com/).

## Goal

Transpile unmodified Blood source directories into dependency-resolved, buildable Pure MoonBit projects across all four MoonBit targets (`native`, `js`, `wasm`, `wasm-gc`), while preserving byte-compatible generation for the [`context-dot-dev/blood-browser`](https://github.com/context-dot-dev/blood-browser) JS engine (`--compat blood-browser-js`).

## Quick Start (General Blood Projects)

Prerequisites: MoonBit toolchain (`moon`) and Node.js 20+.

```bash
# 1. Check an unmodified Blood project (lex, parse, lower, DAG/SCC, collision check, optional MoonBit target check)
node scripts/bmoon.mjs check tests/fixtures/general/multi_package --module demo/multi --targets native,js

# 2. Emit machine-readable JSON report (schema_version 1.0.0)
node scripts/bmoon.mjs report tests/fixtures/general/multi_package --format json --module demo/multi

# 3. Print the machine-readable Blood language compatibility matrix
node scripts/bmoon.mjs compat-report --json

# 4. Transpile to a standalone buildable Pure MoonBit project
node scripts/bmoon.mjs transpile tests/fixtures/general/multi_package -o /tmp/demo_multi --module demo/multi

# 5. Run generated tests directly via CLI (supports `.` from a Blood project directory)
node scripts/bmoon.mjs test tests/fixtures/general/single_file --targets native

# 6. Differential test against a pinned official Blood compiler binary
#    (exits 3 / status=BLOCKED if --blood-bin or BMOON_BLOOD_BIN is not provided)
node scripts/bmoon.mjs test --differential tests/fixtures/general/single_file --blood-bin /path/to/blood
```

### CLI Options & Safety Guards

- `--compat generic` (default): pure general-purpose transpilation (never applies `blood-browser` JS package merges or test hoisting, even if a project defines `js`, `js.ast`, or `js.parse`).
- `--compat blood-browser-js`: explicit compatibility mode for `blood-browser` / `f4ah6o/heme`.
- Destructive-write protection (`BM4002`, exit code `2`): refuses to write into a non-empty directory that lacks a `.bmoon-generated` marker unless `--force` is passed.
- Runtime dependency resolution: when generated code uses `@runtime`, `bmoon` emits both `moon.mod` (`import { "f4ah6o/bmoon@0.1.2", }`) and `moon.work` pointing to `--runtime-path` (defaults to the `bmoon` repo root).

### Diagnostic Codes

| Code | Stage | Meaning |
| --- | --- | --- |
| `BM1001` | `lex` | Unknown token |
| `BM1002` | `parse` | Syntax / parse error |
| `BM2001` | `lower` | Lowering error |
| `BM2002` | `resolve` | Unresolved external module import (warning) |
| `BM2003` | `plan` | Cyclic module dependency (Tarjan SCC) |
| `BM2004` | `plan` | Package directory collision (e.g. `foo.bar` vs `foo_bar`) |
| `BM2006` | `validate` | `std.json.decode<T>` conversion unsupported: only `std.json.decode<std.json.Value>` is decoded |
| `BM3001` | `emit` | Skipped test warning |
| `BM3002` | `audit` | Production-mode purity violation |
| `BM4001` | `cli` | Invalid CLI arguments or missing `.blood` inputs |
| `BM4002` | `cli` | Refused overwrite of non-empty foreign output directory |
| `BM5001` | `differential` | Differential verification blocked (no official Blood binary) |

## Architecture

```text
.blood source
  └─▶ frontend/blood  (dialect-aware Lexer / Parser / Surface AST)
        └─▶ ir        (syntax-independent Core IR: types, mutability, fails, needs)
              └─▶ lower       (arbitrary N-segment namespace & symbol resolution)
                    └─▶ pipeline  (zero-I/O DAG/Tarjan SCC, package plan, compat isolation)
                          └─▶ codegen/moonbit  (Pure MoonBit .mbt + moon.pkg + moon.mod/moon.work)
                                └─▶ runtime    (Pure MoonBit std.* compatibility shims)
```

## Verification Suites

```bash
# Compiler & unit tests across all 4 targets
moon check --deny-warn && moon test --target all

# General CLI E2E (4 positive fixtures x 4 targets, 3 negative fixtures, BM4002 guard, BM5001 BLOCKED)
node scripts/check_general_cli.mjs

# Phase 6 language compatibility matrix & semantic fixtures (requires pinned Blood v0.0.28)
BLOOD_BIN=/path/to/blood-0.0.28 node scripts/check_phase6_compat.mjs

# Phase 7 4-target semantic differential verification (6 fault-injections + 24 cases x 4 targets = 96 runs)
BLOOD_BIN=/path/to/blood-0.0.28 node scripts/run_blood_differential.mjs --seed 20261230 --generated-cases 12

# Single-project CLI differential check against pinned Blood v0.0.28
node scripts/bmoon.mjs test --differential tests/fixtures/phase6/eval_order --blood-bin /path/to/blood-0.0.28 --json

# Official Blood v0.0.30 package reproduction (production lane + L4/L5 upstream-test lane + L6 official parity)
node --test scripts/run_blood_official_pkgs_test.mjs scripts/verify_blood_official_pkgs_exec_test.mjs \
  scripts/run_blood_official_pkgs_upstream_tests_test.mjs scripts/run_blood_official_pkgs_parity_test.mjs
node scripts/run_blood_official_pkgs.mjs --blood-src /tmp/blood-official \
  --out-dir /tmp/blood-official-out --out-json /tmp/blood-official.json \
  --baseline docs/blood-official-pkgs-baseline.json \
  --blood-bin /tmp/blood-official-bin/blood --upstream-tests --mode require
# Release builds (3 packages x 4 targets) + external consumer execution (4 targets)
node scripts/verify_blood_official_pkgs_exec.mjs --out-dir /tmp/blood-official-out \
  --out-json /tmp/blood-official-exec.json
```

See [docs/blood-official-pkgs.md](docs/blood-official-pkgs.md) for the pinned
upstream SHA, scope rules, the L1–L6 attainment ladder, and log layout.

### Syntax and compiler coverage

Run `BLOOD_BIN=/path/to/blood-0.0.28 node scripts/check_syntax_coverage.mjs`
from the repository root. The two suites in `tests/fixtures/syntax` cover arrow
callback types, trailing closures, condition blocks, and mixed `defer` and
`errdefer` cleanup on normal and failing exits. Each suite counts once per
target (8 combinations). A pass requires the pinned Blood VM and that target
to execute and pass every declared test. Missing results fail the check.

Run `moon test --enable-coverage` then `moon coverage report -f summary` for MoonBit source coverage. CI records the output
in the check job summary. Neither measure estimates the percentage of the
entire Blood grammar supported. The historical matrix below stays fixed.

### Language Compatibility Matrix

Machine-readable and human-readable compatibility matrices live in:

- [`docs/compatibility/blood-compat-matrix.json`](docs/compatibility/blood-compat-matrix.json) (schema `1.0.0`, fixed denominator `24`)
- [`docs/compatibility/blood-compat-matrix.md`](docs/compatibility/blood-compat-matrix.md)
- [`docs/compatibility/heme-semantic-diffs.json`](docs/compatibility/heme-semantic-diffs.json) (verbatim audited semantic diffs for `f4ah6o/heme`)

## Releasing

Mooncakes publication and GitHub Releases are driven by GitHub Actions:

- **`release`** (manual dispatch): choose `patch`, `minor`, or `major` to bump `f4ah6o/bmoon`, validate the module, commit `chore(release): vX.Y.Z`, create the tag and GitHub Release, then publish to Mooncakes. Choose `none` to release the current version without bumping again, or to retry a failed publish. `dry_run` validates without committing, tagging, releasing, or publishing.
- **`publish-mooncakes`**: reusable workflow called by `release`. It can also be dispatched manually with `dry_run=true` to validate the current package; actual manual publication requires the release tag to point at the checked-out commit.

Only the root module `f4ah6o/bmoon` is published to Mooncakes. `f4ah6o/bmoon_js` is not published; the bump script keeps its dependency pin on `f4ah6o/bmoon` synchronized.

Configure the repository secret `MOONCAKES_CREDENTIALS_JSON` with the contents of `~/.moon/credentials.json`.

## Benchmarks & Dashboard

Live Zero-CDN benchmark dashboard (auto-published to `gh-pages` on `main` pushes):

- **Dashboard**: <https://f4ah6o.github.io/bmoon/>

Reproduce the overflow-safe official Blood `v0.0.28` vs `bmoon` (`native` / `wasm-gc` / `js`) vs hand-written MoonBit benchmark suite and static dashboard build locally:

```bash
# Run overflow-safe 6-category multi-target ABBA benchmark (smoke or full)
BLOOD_NATIVE_BIN=/path/to/blood-0.0.28 node scripts/perf_blood_vs_bmoon.mjs full --out /tmp/bvb-out

# Run static site builder unit tests (Zero-CDN, run_id idempotency, 200-run history cap)
node --test scripts/build_bench_site_test.mjs

# Build static dashboard preview from benchmark results
node scripts/build_bench_site.mjs --input /tmp/bvb-out/results.json --out /tmp/bvb-site
```
