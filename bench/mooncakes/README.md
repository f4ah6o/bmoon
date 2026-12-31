# Isolated Mooncakes Practical Benchmark Module

This module is intentionally isolated from the root `f4ah6o/bmoon` module so the transpiler itself stays Pure MoonBit with zero external dependencies.

`scripts/perf_mooncakes.mjs` copies this directory, current `runtime/`, and freshly regenerated `generated/` modules (transpiled from CI-pinned `blood-browser` in `blood-browser-js` compat mode, with zero manual edits) into a temporary build workspace and builds 4 separate Native release binaries so binary size and peak RSS are measured per implementation.
