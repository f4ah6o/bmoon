# Blood v0.0.30 common compatibility fixes (PR②)

Input: `anomalyco/blood` `v0.0.30` (`c28f09053cb2fdabfd3bd6ee6aa8222ad3614309`),
production scope only (`package.blood` and `*_tests.blood` excluded). All runs use
`--compat generic` with no upstream edits or generated-output patching.

## Re-measured result

| Package | Files | Functions | Native before | Native after |
| --- | ---: | ---: | ---: | ---: |
| cbor | 7 | 275 | 397 | 0 |
| lz4 | 4 | 64 | 155 | 0 |
| toml | 17 | 440 | 1,297 | 0 |

The same counts hold on `js`, `wasm`, and `wasm-gc`. All three packages type-check
on all four targets.

## Generic defects fixed

1. **Slice representation**: Blood `[T]` now lowers to a distinct `Slice` IR type and
   emits as `MutArrayView[T]`; `Vec<T>` remains `Array[T]`. `buf<T>` maps to
   `Array[T]`. Runtime implements `BloodLen`, `Sliceable`, `ToByteArray`,
   `ByteMutBuf`, and `ToByteView` for views/byte buffers. To keep the pinned
   heme engine's Array-based API compatible, ordinary functions and struct methods
   expose `Array[T]` for slice parameters and shadow them as `MutArrayView[T]`
   inside the body; enum/suberror methods keep `MutArrayView[T]`.
2. **Error enums and error structs**: Blood enums used in `fails` clauses emit as
   MoonBit `suberror` variants; error structs emit as single-constructor suberrors;
   typed catch arms, `try` results, and error field assignment are generated for the
   caught error type instead of builtin `Error`.
3. **Enum constructor/pattern normalization**: positional record-variant construction
   and patterns become labelled (`Enum::Variant(field=value)`), with owner resolution
   by expected type, field arity, field/variable-name matching, and enum context.
4. **Leading-dot shorthand**: `.Variant { .. }` and `.Variant(x)` resolve to a
   qualified enum variant rather than emitting invalid `.Variant::{`.
5. **let-else across newlines**: the Blood parser now accepts `else` on the following
   line for `let ... = ... else { ... }`.
6. **Runtime std shims**: `std.bytes` load/store BE/LE, push helpers, `BytesBuf`
   spare/zeroed writers, `SpareWriter`, `ByteSet`, JSON string encoding helpers,
   `std.hash.wymix`, `std.enc.hex_*`, `std.text.cmp/fmt_quoted/write_i64`, SIMD
   store/mask/sub helpers, and `BloodClone` primitive impls.
7. **Codegen correctness**: shift RHS coerced to `Int`, byte/u16 bitwise operations
   narrowed correctly, `.len` properties lowered to `@runtime.len`, `Box<T>` to
   `Ref[T]`, `??`/Option unwrap and `vec_try_pop` typed, mutable for-loop writeback,
   tuple destructuring type hints, `Ref.view`, `Set.contains_str`, string push methods,
   and SRA disabled in closure-capturing functions.
8. **Parser/IR tests updated** for the new `Slice` type and shift coercion.
9. **Audit follow-ups**: complete error-set collection (direct `fail` keeps the
   catch binding catch-all), slice hints for `match` arms, bounded
   `slice_copy_bytes`, mutable-loop field writeback, `std.buf.slice_u8_mut`
   path form, and focused regression tests for these cases.

## Compatibility gates

- `moon test --target all`: 147/147 native, wasm, wasm-gc; 151/151 js.
- `scripts/check_heme_compat.mjs`: PASS, unclassified diffs 0; runtime 11/11,
  engine 14/14, consumer 2/2.

## TOML residual fixes (PR⑤)

The TOML residual was eliminated with generic fixes:
- pattern enum hints propagated through `match`, `is`, and nested `&&` chains;
- `Vec`/`buf` `get`/`set` lowered to direct indexing;
- alpha-renaming extended through `&&` pattern bindings so inlined `__bmoon_opt_*`
  temporaries keep the bound variable name;
- let-else pattern bindings registered as scoped variable types;
- `Option::Some`/`None` constructor type inference in `??` lowering;
- leading-dot enum literals prefer the expected enum hint when multiple enums
  share a variant name.

Reproduction:

```sh
node scripts/run_blood_official_pkgs.mjs --blood-src /tmp/blood-src \
  --out-dir /tmp/blood-official-out --out-json /tmp/blood-official.json \
  --blood-bin /tmp/blood-030/blood --mode report
```
