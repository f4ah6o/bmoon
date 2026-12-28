# Stage 0 Inventory: `context-dot-dev/blood-browser`

- **Pinned commit**: `b19ecb0e0e1c3501ef0f910569a9e6e826faf8fb` (2026-12-28 21:50:56 +0100)
- **JS engine location**: `pkg/engine/js/` (part of `pkg/engine/package.blood`)

## Observed Blood Surface Features in `pkg/engine/js/`

From the Stage 0 CI survey (`stage0-blood-browser-inventory`):

- **Namespaces**: `js`, `js.parse`, `js.wasm`, `js.regexp`, `js.regexp.data`, `js.num`, `js.date`, `js.big`, `js.json`, `js.ast`, `js.sym`
- **Visibility & Declarations**: `pub`, `priv`, `fn`, `struct`, `enum`, `const`, `static`, `type`, `trait`, `impl`
- **Ownership & Mutability**: `let` (default mutable), `mut` (parameter and call-site `f(mut x)`), `move` (`move x`)
- **Error Handling**: `fails { ... }`, `?`, `??`, `try { ... } catch { ... }`, inline `try expr`
- **Effects / Services**: `needs { ... }`, `provide`, `effect`, `handler`, `perform`, `resume`, `with`
- **Control Flow & Resource Management**: `if`/`else`, `match`, `for ... in ...` (with ranges `0..n`), `while`, `loop`, `break`, `continue`, `return`, `defer`
- **Literals & Types**:
  - String interpolation: `"$ident"` and `"${expr}"`
  - Byte string literals: `b"..."`
  - Char literals: `'a'`
  - Fixed-size arrays: `[u8; 16]`, generics: `Vec<u16>`
  - Shorthand enum variants: `.Variant`
- **Attributes**: `@inline`, `@derive`, `@overflow`, `@cold`, `@repr`, `@budget`

## Next Stage (Stage 1)

1. Expand `frontend/blood` lexer & parser to handle all Blood constructs observed in `pkg/engine/js/`.
2. Add a native CLI / CI ratchet that parses 100% of `pkg/engine/js/*.blood` unmodified against the pinned commit.
