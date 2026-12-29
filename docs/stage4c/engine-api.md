# Stage 4C PR C: Embeddable Pure MoonBit JS Engine API & Standalone CLI (`bmoon-js`)

## Overview

`packages/bmoon_js` packages the unmodified Blood-to-Pure-MoonBit transpiled JavaScript engine behind a standalone MoonBit module (`f4ah6o/bmoon_js`) with two clean layers:

1. **Pure MoonBit Embeddable API (`f4ah6o/bmoon_js/engine`)**:
   - Zero exposure of generated `@js` internals in any public type or function signature.
   - Compiles and runs across `native`, `js`, and `wasm-gc` targets.
   - Verified from an independent external consumer module (`examples/external_embed`, depending only on `f4ah6o/bmoon_js`).
2. **Native Standalone CLI (`packages/bmoon_js/cmd/bmoon_js`, binary `bmoon-js`)**:
   - All OS host interactions (`argc`/`argv`, file/stdin read, stdout/stderr write, process exit, `CLOCK_MONOTONIC` ns) are isolated to `host_stubs.c` and `host_native.mbt`.
   - Zero dependency on Node.js, V8, QuickJS, SpiderMonkey, JavaScriptCore, or any external JS runtime.

## Public API Surface (`f4ah6o/bmoon_js/engine`)

### Lifecycle & Configuration
- `engine_version() -> String`
- `set_clock_provider(provider : (() -> UInt64)?) -> Unit` — Pure MoonBit clock injection hook (default `None` uses the deterministic monotonic poll counter; native hosts may inject `CLOCK_MONOTONIC` ns for wall-clock timeouts).
- `EngineConfig::{ heap_limit_bytes, instruction_budget, timeout_ms, enable_console }` with `EngineConfig::default()`.
- `Engine::new(config?) -> Engine`, `Engine::create_context(self) -> Context`.
- `Context::new(config?) -> Context`, `Context::dispose(self) -> Unit`, `Context::is_disposed(self) -> Bool`.
- Multiple `Context` instances have completely isolated global objects, heaps, GC roots, and `console` sinks. After `dispose()`, all operations fail cleanly with `EngineError(DisposedError)`.

### Typed Values, GC-Rooted Handles & Identity
- `JsValue`: `Undefined | Null | Boolean(Bool) | Number(Double) | String(String) | BigInt(String) | Object(JsHandle) | Array(JsHandle) | Function(JsHandle) | Symbol(JsHandle) | Exception(JsHandle)`.
- `JsHandle { id, kind }` wraps a GC-rooted handle (`rt.root(v)`) inside its owning `Context`:
  - Survives `ctx.collect_garbage()`.
  - `ctx.same_handle(a, b)` checks JS strict object identity (`===`).
  - `ctx.release_handle(h)` releases individual roots early; `ctx.dispose()` releases all remaining roots.
  - `ctx.format_value(v)` and `ctx.to_json_string(v)` perform ancestor-tracked DFS to render circular references safely (`[Circular]` / `{"type":"circular"}`).

### Evaluation, Calls, Microtasks & Host Interop
- `ctx.eval(source, filename?) -> JsValue raise EngineError`
- `ctx.drain_microtasks() -> Unit raise EngineError`
- `ctx.eval_and_drain(source, filename?) -> JsValue raise EngineError`
- `ctx.get_global(name)`, `ctx.set_global(name, value)`, `ctx.call_global(name, args)`, `ctx.call_function(func, this_arg?, args)`
- `ctx.new_object()`, `ctx.new_array(items)`, `ctx.get_property(h, key)`, `ctx.set_property(h, key, value)`, `ctx.array_length(h)`, `ctx.array_get(h, index)`
- `ctx.set_console_handler(handler?)`, `ctx.take_console_entries()`

### Structured Errors & Resource Limits
- `EngineError(JsError { kind, name, message, filename, line, column, stack })`
- `JsErrorKind`: `SyntaxError | ReferenceError | TypeError | RangeError | EvalError | URIError | AggregateError | TimeoutError | HeapLimitError | DisposedError | RuntimeError`.
- `ctx.set_heap_limit(bytes)`, `ctx.set_instruction_budget(ticks)`, `ctx.set_timeout_ms(ms)`.

## Standalone Native CLI (`bmoon-js`)

### Flags & Modes
- `-e, --eval <code>`: evaluate inline JS source (filename `<eval>`).
- `<file>`: evaluate UTF-8 JS source file.
- `-` (or no `-e`/file): read JS source from `stdin` (filename `<stdin>`).
- `-p, --print`: print final evaluation value to `stdout`.
- `--json-result`: print structured JSON result (`{"ok":true,"result":...}`) to `stdout`, or structured JSON error (`{"ok":false,"error":{...}}`) to `stderr`.
- `--timeout-ms <ms>`: enforce wall-clock timeout via `CLOCK_MONOTONIC`.
- `--budget <ticks>`: enforce deterministic poll/instruction budget.
- `--heap-limit <bytes>`: enforce JS heap limit.
- `-v, --version`, `-h, --help`.

### Stream Separation & Exit Codes
- `console.log` / `console.info` and evaluation results write to `stdout`.
- `console.warn` / `console.error` and diagnostics/errors write to `stderr`.
- Exit codes:
  - `0`: success
  - `1`: uncaught runtime error (`ReferenceError`, `TypeError`, `RangeError`, etc.)
  - `2`: `SyntaxError`
  - `3`: resource limit exceeded (`TimeoutError` or `HeapLimitError`)
  - `64`: CLI usage or file I/O error
