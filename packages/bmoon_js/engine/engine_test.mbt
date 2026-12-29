///|
test "engine typed values, identity, cycles, GC rooting, and isolation" {
  let engine = Engine::new()
  let ctx1 = engine.create_context()
  let ctx2 = engine.create_context()

  // Typed primitives
  assert_eq(ctx1.eval("undefined"), Undefined)
  assert_eq(ctx1.eval("null"), Null)
  assert_eq(ctx1.eval("true"), Boolean(true))
  assert_eq(ctx1.eval("40 + 2"), Number(42.0))
  assert_eq(ctx1.eval("'hello' + ' world'"), String("hello world"))
  assert_eq(
    ctx1.eval("123456789012345678901234567890n + 1n"),
    BigInt("123456789012345678901234567891"),
  )

  // Context isolation
  ctx1.set_global("sharedName", String("from-ctx1"))
  assert_eq(ctx1.eval("sharedName"), String("from-ctx1"))
  assert_eq(ctx2.eval("typeof sharedName"), String("undefined"))

  // Object identity + GC rooting across explicit GC
  let h1 = match ctx1.eval("const o = { x: 10 }; o") {
    Object(h) => h
    _ => abort("expected object")
  }
  let h2 = match ctx1.eval("o") {
    Object(h) => h
    _ => abort("expected object")
  }
  let h3 = match ctx1.eval("({ x: 10 })") {
    Object(h) => h
    _ => abort("expected object")
  }
  assert_true(ctx1.same_handle(h1, h2))
  assert_true(!ctx1.same_handle(h1, h3))
  // Cross-context handle isolation: foreign handles are rejected and cannot release another context's roots
  let foreign_rejected = try {
    ignore(ctx2.get_property(h1, "x"))
    false
  } catch {
    EngineError(err) => err.kind == ReferenceError
  }
  assert_true(foreign_rejected)
  ctx2.release_handle(h1)
  ctx1.collect_garbage()
  assert_eq(ctx1.get_property(h1, "x"), Number(10.0))

  // Circular reference formatting & JSON serialization do not loop
  let circ = ctx1.eval("const c = { a: 1 }; c.self = c; c")
  assert_eq(ctx1.format_value(circ), "{a: 1, self: [Circular]}")
  assert_true(ctx1.to_json_string(circ).contains("\"type\":\"circular\""))

  // Global function calls + Promise microtask drain
  ignore(
    ctx1.eval(
      "var done = ''; function add(a, b) { return a + b; } Promise.resolve(99).then(v => { done = 'ok:' + v; });",
      filename="init.js",
    ),
  )
  assert_eq(ctx1.call_global("add", [Number(7.0), Number(8.0)]), Number(15.0))
  ctx1.drain_microtasks()
  assert_eq(ctx1.get_global("done"), String("ok:99"))

  // Console capture
  ignore(ctx1.eval("console.log('hi', 42); console.error('oops');"))
  let logs = ctx1.take_console_entries()
  assert_eq(logs.length(), 2)
  assert_eq(logs[0], { level: Log, message: "hi 42" })
  assert_eq(logs[1], { level: Error, message: "oops" })

  // Structured SyntaxError + RuntimeError with filename & location
  let syn_ok = try {
    ignore(ctx1.eval("function ( {", filename="bad_syntax.js"))
    false
  } catch {
    EngineError(err) =>
      err.kind == SyntaxError && err.filename == "bad_syntax.js"
  }
  assert_true(syn_ok)

  let rt_ok = try {
    ignore(ctx1.eval("\n\nmissingIdentifier + 1;", filename="bad_ref.js"))
    false
  } catch {
    EngineError(err) =>
      err.kind == ReferenceError &&
      err.filename == "bad_ref.js" &&
      err.line == 3
  }
  assert_true(rt_ok)

  // Exception value variant
  let exc_val = ctx1.eval("new TypeError('boom')")
  let is_exc = match exc_val {
    Exception(_) => true
    _ => false
  }
  assert_true(is_exc)

  // Disposal rejects subsequent operations
  ctx1.dispose()
  assert_true(ctx1.is_disposed())
  let disp_ok = try {
    ignore(ctx1.eval("1 + 1"))
    false
  } catch {
    EngineError(err) => err.kind == DisposedError
  }
  assert_true(disp_ok)
  ctx2.dispose()
}

///|
test "engine enforces instruction budget and heap limit" {
  let ctx = Context::new(
    config={
      ..EngineConfig::default(),
      instruction_budget: 20UL,
    },
  )
  let timed_out = try {
    ignore(ctx.eval("while (true) {}", filename="inf.js"))
    false
  } catch {
    EngineError(err) => err.kind == TimeoutError
  }
  assert_true(timed_out)
  ctx.dispose()

  let ctx_mem = Context::new(
    config={
      ..EngineConfig::default(),
      heap_limit_bytes: 512_000UL,
    },
  )
  let oom = try {
    ignore(
      ctx_mem.eval(
        "let a = []; for (let i = 0; i < 100000; i++) a.push('x'.repeat(128));",
        filename="oom.js",
      ),
    )
    false
  } catch {
    EngineError(err) =>
      err.kind == HeapLimitError || err.kind == RangeError
  }
  assert_true(oom)
  ctx_mem.dispose()

  // Instruction budget must still trigger even if a custom constant wall-clock provider is installed,
  // and must restore the custom provider afterward.
  let clock_calls : Ref[Int] = { val: 0 }
  set_clock_provider(
    Some(fn() {
      clock_calls.val = clock_calls.val + 1
      1_000_000_000UL
    }),
  )
  let ctx_budget = Context::new(
    config={
      ..EngineConfig::default(),
      instruction_budget: 20UL,
    },
  )
  let calls_before_eval = clock_calls.val
  let budget_timed_out = try {
    ignore(
      ctx_budget.eval_and_drain(
        "Promise.resolve().then(() => { while (true) {} });",
        filename="budget_microtask.js",
      ),
    )
    false
  } catch {
    EngineError(err) => err.kind == TimeoutError
  }
  assert_true(budget_timed_out)
  assert_eq(clock_calls.val, calls_before_eval)
  // Verify the previous clock provider was restored
  let ctx_wall = Context::new(
    config={
      ..EngineConfig::default(),
      timeout_ms: 100UL,
    },
  )
  let calls_before_wall = clock_calls.val
  assert_eq(ctx_wall.eval("1 + 2"), Number(3.0))
  assert_true(clock_calls.val > calls_before_wall)
  set_clock_provider(None)
  ctx_budget.dispose()
  ctx_wall.dispose()
}

///|
test "engine call_global releases temporary roots and reuses slots with generation guard" {
  let ctx = Context::new()
  ignore(
    ctx.eval(
      "function inc(x) { return x + 1; }\n" +
      "function boom(x) { throw new TypeError('boom:' + x); }\n" +
      "var notFnObj = { a: 1 };\n" +
      "var notFnArr = [1, 2, 3];\n",
      filename="roots.js",
    ),
  )

  // Stale handle rejection across slot reuse (generation counter prevents resurrection)
  let h1 = ctx.new_object()
  ctx.set_property(h1, "tag", String("first"))
  assert_eq(ctx.active_handle_count(), 1)
  ctx.release_handle(h1)
  assert_eq(ctx.active_handle_count(), 0)

  let h2 = ctx.new_object()
  ctx.set_property(h2, "tag", String("second"))
  assert_eq(h2.id, h1.id)
  assert_true(h2.generation != h1.generation)
  assert_eq(ctx.active_handle_count(), 1)
  assert_eq(ctx.root_slot_capacity(), 1)

  let stale_rejected = try {
    ignore(ctx.get_property(h1, "tag"))
    false
  } catch {
    EngineError(err) => err.kind == ReferenceError
  }
  assert_true(stale_rejected)
  // Releasing stale handle must NOT release the newly allocated occupant of the same slot
  ctx.release_handle(h1)
  assert_eq(ctx.active_handle_count(), 1)
  assert_eq(ctx.get_property(h2, "tag"), String("second"))
  ctx.release_handle(h2)
  assert_eq(ctx.active_handle_count(), 0)

  // Exception path and non-function object/array paths must not leak roots
  for i = 0; i < 50; i = i + 1 {
    let threw = try {
      ignore(ctx.call_global("boom", [Number(i.to_double())]))
      false
    } catch {
      EngineError(err) => err.kind == TypeError
    }
    assert_true(threw)
    let non_fn_obj = try {
      ignore(ctx.call_global("notFnObj", []))
      false
    } catch {
      EngineError(err) => err.kind == TypeError
    }
    assert_true(non_fn_obj)
    let non_fn_arr = try {
      ignore(ctx.call_global("notFnArr", []))
      false
    } catch {
      EngineError(err) => err.kind == TypeError
    }
    assert_true(non_fn_arr)
  }
  assert_eq(ctx.active_handle_count(), 0)
  assert_true(ctx.root_slot_capacity() <= 2)

  // 100,000 call_global iterations with periodic GC must keep roots bounded
  let mut last = 0.0
  for i = 0; i < 100_000; i = i + 1 {
    match ctx.call_global("inc", [Number(i.to_double())]) {
      Number(n) => last = n
      _ => abort("expected number from inc")
    }
    if i % 25_000 == 24_999 {
      ctx.collect_garbage()
    }
  }
  assert_eq(last, 100_000.0)
  ctx.collect_garbage()
  assert_eq(ctx.active_handle_count(), 0)
  assert_true(ctx.root_slot_capacity() <= 2)
  ctx.dispose()
}
