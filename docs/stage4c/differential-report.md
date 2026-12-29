# Stage 4C Differential Testing & Warning Ratchet Report

This document records the Stage 4C cross-target differential testing suite and warning ratchet results for the Pure MoonBit JS engine transpiled from unmodified `context-dot-dev/blood-browser@b19ecb0e0e1c3501ef0f910569a9e6e826faf8fb`.

## 1. Differential Suite Summary

- **Corpus**: `tests/differential/corpus.json` — **240 cases** across **27 categories** (`ok=222`, `err=18`).
- **Reference engine**: Pinned Node.js `v24.24.0` (`scripts/run_node_ref.mjs`, executed inside fresh `vm.createContext` realms with captured `console` output and microtask draining).
- **Target runner**: Pure MoonBit `packages/bmoon_js/diff_runner` compiled directly from `corpus.json` via `scripts/gen_diff_corpus.mjs` (no host filesystem dependency, identical harness across all 4 MoonBit backends).
- **Comparator & policy**: `scripts/compare_differential.mjs` with `tests/differential/known_diffs.json`. Expectations are never auto-rewritten; any unexplained or stale diff fails CI.

### Cross-Target Results

| Target | Role | Cases Executed | Exact Match vs Node.js v24.24.0 | Cross-Target Diffs | Unexplained Diffs | Status |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| `native` | Mandatory | 240 | 240 / 240 (100.00%) | 0 | 0 | **PASS** |
| `js` | Mandatory | 240 | 240 / 240 (100.00%) | 0 | 0 | **PASS** |
| `wasm-gc` | Mandatory | 240 | 240 / 240 (100.00%) | 0 | 0 | **PASS** |
| `wasm` | Diagnostic | 240 | 240 / 240 (100.00%) | 0 | 0 | **PASS** |

### 6-Category Diff Breakdown

| Category | Count | Notes |
| --- | ---: | --- |
| `transpiler defect` | 0 | None observed |
| `runtime shim defect` | 0 | None observed |
| `upstream engine behavior` | 0 | None observed |
| `target-specific defect` | 0 | Identical results across `native`, `js`, `wasm-gc`, and `wasm` |
| `unsupported feature` | 0 | None observed |
| `test harness defect` | 0 | None observed |

### Covered Categories (27 Categories, 240 Cases)

| Category | Cases | Coverage Highlights |
| --- | ---: | --- |
| `arithmetic` | 10 | `+`, `-`, `*`, `/`, `%`, `**`, precedence, bitwise, shifts, unary, compound, negative mod |
| `float` | 10 | IEEE-754 `0.1+0.2`, `MAX_SAFE_INTEGER`, `EPSILON`, subnormals, `Math.floor/ceil/round/trunc/fround/imul/clz32`, `parseInt`, `parseFloat`, `toFixed` |
| `special_numbers` | 10 | `NaN`, `-0`, `Object.is`, `±Infinity`, `Number.isNaN`/`isFinite`, `Math.sign(-0)`, `Math.min/max(+0,-0)` |
| `bigint` | 10 | BigInt `+`/`-`/`*`/`/`/`%`/`**`, bitwise, shifts, mixed comparisons, `asIntN`/`asUintN`, TypeError/RangeError paths |
| `closure` | 10 | Counter, currying, `for (let)` vs `for (var)`, IIFE, mutual recursion, composition, default param scope, memoization |
| `lexical_scope` | 8 | Block shadowing, TDZ `ReferenceError`, `const` reassignment `TypeError`, function hoisting, strict-mode undeclared, `switch`/`catch` scope |
| `object` | 10 | Computed keys/methods, getters/setters, `Object.keys/values/entries/assign/freeze/defineProperty/fromEntries`, `delete`/`in`, spread, `preventExtensions` |
| `prototype` | 8 | `Object.create`, shadowing, `getPrototypeOf`/`setPrototypeOf`, `instanceof`, `null` prototype, constructor prototype, `isPrototypeOf`, `for..in` |
| `class` | 8 | Constructors/methods, `extends`/`super`, `static` fields/methods, accessors, `instanceof`, class expressions, field initializers, `static {}` blocks |
| `private_fields` | 8 | `#field`, `#method`, `#getter/#setter`, `#brand in obj`, `static #field`, subclass isolation, invalid access `TypeError`, arrow `this.#v` |
| `destructuring` | 8 | Array rest/defaults/holes, object rename/defaults/rest, nested, parameter defaults, swap, computed keys, `for..of`, `null` destructuring `TypeError` |
| `array` | 12 | `push/pop/shift/unshift`, `splice/slice`, `map/filter/reduce/reduceRight`, `find/some/every/includes`, `flat/flatMap`, stable `sort`, `Array.from/isArray`, sparse arrays, `concat/reverse`, `at/indexOf/lastIndexOf` |
| `typed_array` | 10 | `Int8Array` wrap, `Uint8ClampedArray` round-to-even, `Int16`/`Int32`, `Float32`/`Float64`, `BigInt64Array`, `subarray` aliasing, `set`, numeric `sort`, `map/reduce`, `slice` copy |
| `array_buffer` | 8 | `ArrayBuffer.isView`, `DataView` big/little-endian `Uint16`/`Int32`/`Float64`, `ArrayBuffer.prototype.slice`, aliased views, `DataView` offset/length, OOB `RangeError` |
| `map_set` | 10 | `Map`/`Set` CRUD, object keys, `SameValueZero` (`NaN`/`-0`), insertion order, `forEach`, `WeakMap`/`WeakSet`, primitive key `TypeError` |
| `symbol` | 8 | Uniqueness, `Symbol.for`/`keyFor`, non-enumerable own symbols, `Symbol.toPrimitive`, `Symbol.toStringTag`, `Object.assign`, string concat `TypeError`, `new Symbol` `TypeError` |
| `proxy_reflect` | 10 | `get`/`set`/`has`/`deleteProperty`/`apply`/`construct`/`ownKeys`/`getPrototypeOf` traps, `Proxy.revocable`, `Reflect` receiver/defineProperty/apply/construct |
| `iterator` | 8 | Custom `[Symbol.iterator]`, spread/destructuring, Unicode code-point string iteration, `Map`/`Set` iteration, `return()` close on early `break` and destructuring, non-iterable `TypeError` |
| `generator` | 8 | `next()` completion records, two-way `yield`, `yield*` delegation (generator/array/string), `return()` + `finally`, `throw()` + `catch`, lazy infinite Fibonacci, generator methods |
| `promise` | 10 | `Promise.resolve`/`reject`, `then`/`catch`/`finally`, promise flattening, `Promise.all`/`race`/`allSettled`/`any`, executor throw rejection |
| `async_await` | 8 | `await` primitives/promises, `try`/`catch`/`finally`, async return promise, `Promise.all`, async arrows/methods, throw-to-rejection, `for..of` await |
| `microtask_order` | 8 | Sync-before-microtask, FIFO promise chains, nested `then`, `await` resume order, interleaved async functions, thenable resolution, catch chain ordering, multi-listener order |
| `regexp` | 10 | `i`/`m`/`s`/`u`/`y`/`g` flags, capturing & named groups, backreferences, lookahead, `replace` callback, `split`, sticky `lastIndex`, astral Unicode, `matchAll` |
| `json` | 8 | `JSON.stringify` primitives/objects/arrays/replacer/space, `JSON.parse` + reviver, `toJSON`, circular reference `TypeError` |
| `unicode_utf16` | 8 | Astral surrogate pairs (`length`/`charCodeAt`/`codePointAt`), `String.fromCodePoint`, `\u{...}` escapes, `normalize('NFC'/'NFD')`, case conversion (`ß` -> `SS`), UTF-16 `slice`, Unicode identifiers, `String.raw` |
| `exceptions` | 8 | `try`/`catch`/`finally`, `finally` return override, rethrow, custom `Error` subclass, `ReferenceError`, `TypeError`, `RangeError`, `SyntaxError` |
| `wasm_subset` | 6 | `typeof WebAssembly`, `WebAssembly.validate` (valid/invalid), `i32.add` export execution, `WebAssembly.Memory` read/write, JS host import call |

## 2. Warning Ratchet

Enforced in CI (`stage4c-differential` job) via `scripts/check_warning_ratchet.mjs` and `tests/differential/warning_baseline.json`:

- **Hand-written packages (`packages/bmoon_js/engine/`, `packages/bmoon_js/diff_runner/`)**: **0 warnings** enforced strictly.
- **Generated engine (`packages/bmoon_js/generated/js`)**: **2,534 total warnings** baseline across 11 MoonBit warning codes. CI fails if total warnings increase, any existing warning code count increases, or any new warning code appears.

| Warning Code | Baseline Count | Meaning |
| --- | ---: | --- |
| `0020` | 2,162 | Deprecated stdlib constructor/method calls in generated code |
| `0035` | 211 | Unused/redundant generated constructs |
| `0092` | 57 | Fragile catch-all patterns in generated error handlers |
| `0023` | 30 | Unused variables/bindings in generated lowering |
| `0027` | 23 | Deprecated syntax in generated code |
| `0046` | 19 | Unused helper/private items in generated modules |
| `0002` | 11 | Unused variables in generated functions |
| `0012` | 11 | Unreachable code in generated control flow |
| `0024` | 5 | Unused mutable variable |
| `0033` | 4 | Unused error/return value |
| `0004` | 1 | Unused loop/pattern variable |
| **Total** | **2,534** | **Ratcheted (`<= baseline` per code and total)** |
