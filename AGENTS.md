# Project Agents.md Guide

This is a [MoonBit](https://docs.moonbitlang.com) project (`f4ah6o/bmoon`).

MoonBit agent skills reference:
<https://github.com/moonbitlang/skills>

## Goal & Architecture Principles

- **Primary Goal**: Unmodified transpilation of the JavaScript engine in
  `context-dot-dev/blood-browser` (written in [Blood](https://blood-lang.org/))
  into Pure MoonBit (`native`, `js`, `wasm`, `wasm-gc`).
- **Resilience to Blood Breaking Changes**: Blood is evolving rapidly and
  breaking syntax/semantics changes are expected. Keep a strict boundary between:
  1. `frontend/blood`: versioned/dialect-aware Blood lexer, parser, and surface AST.
  2. `ir`: syntax-independent normalized Core IR (types, ownership/mutability,
     typed errors, typed effects/capabilities).
  3. `codegen/moonbit`: Core IR -> Pure MoonBit code generator.
  4. `runtime`: Pure MoonBit shims for Blood `std.*` APIs.
- **Pure MoonBit, Zero FFI**: All compiler and runtime packages must compile
  and pass tests across `--target all` without external runtime dependencies.
- **Empirical Verification**: Every stage is gated by CI ratchets against a
  pinned commit of `context-dot-dev/blood-browser` plus drift checks against upstream.

## MoonBit Conventions

- Packages are organized per directory with `moon.pkg` and a top-level `moon.mod`.
- Use block style separated by `///|`.
- Run `moon check --deny-warn`, `moon fmt`, `moon info`, and `moon test --target all`.
- Prefer `assert_eq` for stable assertions and `#derive(Eq, Debug)` for AST/IR types.
