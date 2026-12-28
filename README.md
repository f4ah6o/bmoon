# bmoon

A Pure MoonBit transpiler from [Blood](https://blood-lang.org/) to [MoonBit](https://www.moonbitlang.com/).

## Goal

Transpile the JavaScript engine from [`context-dot-dev/blood-browser`](https://github.com/context-dot-dev/blood-browser) **without modification** into Pure MoonBit that compiles and runs across all MoonBit targets (`native`, `js`, `wasm`, `wasm-gc`).

## Design for Blood's Breaking Changes

Because Blood is under active development and may introduce breaking syntax or semantic changes, `bmoon` decouples surface syntax from code generation:

```text
.blood source
  └─▶ frontend/blood  (dialect-aware Lexer / Parser / Surface AST)
        └─▶ ir        (syntax-independent Core IR: types, mutability, fails, needs)
              └─▶ codegen/moonbit  (Pure MoonBit .mbt + moon.pkg emitter)
                    └─▶ runtime    (Pure MoonBit std.* compatibility shims)
```

- **Pinned corpus & drift detection**: CI pins a verified commit of `blood-browser` for deterministic ratchets, while supporting on-demand upstream drift checks.
- **Dialect isolation**: Breaking changes in Blood syntax are absorbed in `frontend/blood` via `BloodDialect`, leaving `ir` and `codegen/moonbit` stable.

## Roadmap

- **Stage 0 (Inventory)**: Automated CI inventory of `context-dot-dev/blood-browser` (JS engine file tree, LOC, syntax/keyword/std/effect usage).
- **Stage 1 (Parse 100%)**: Lossless lexer & parser covering 100% of the JS engine's `.blood` files unmodified.
- **Stage 2 (Compile 100%)**: Lowering (`mut`/`move`, `fails`, `needs`, generics, impls) + `codegen/moonbit` + `runtime` passing `moon check --deny-warn`.
- **Stage 3 (Differential Execution)**: Behavioral equivalence tests for the transpiled JS engine across MoonBit targets.
