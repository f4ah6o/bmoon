///|
test "external consumer embeds f4ah6o/bmoon_js/engine without generated internals" {
  let eng = @engine.Engine::new()
  let ctx_a = eng.create_context()
  let ctx_b = eng.create_context()

  // Named source evaluation + typed values
  assert_eq(ctx_a.eval("1 + 2 * 3", filename="math.js"), @engine.JsValue::Number(7.0))
  assert_eq(ctx_a.eval("9007199254740993n * 2n", filename="big.js"), @engine.JsValue::BigInt("18014398509481986"))
  assert_eq(ctx_a.eval("undefined"), @engine.JsValue::Undefined)
  assert_eq(ctx_a.eval("null"), @engine.JsValue::Null)
  assert_eq(ctx_a.eval("false"), @engine.JsValue::Boolean(false))

  // Construct objects & arrays from host, pass into JS, verify identity & GC rooting
  let obj = ctx_a.new_object()
  ctx_a.set_property(obj, "label", @engine.JsValue::String("emoon"))
  ctx_a.set_global("hostObj", @engine.JsValue::Object(obj))
  let arr = ctx_a.new_array([@engine.JsValue::Number(10.0), @engine.JsValue::Number(20.0)])
  ctx_a.set_global("hostArr", @engine.JsValue::Array(arr))
  assert_eq(ctx_a.array_length(arr), 2)
  assert_eq(ctx_a.array_get(arr, 1), @engine.JsValue::Number(20.0))

  // Context isolation
  assert_eq(ctx_b.eval("typeof hostObj"), @engine.JsValue::String("undefined"))

  // Identity + GC survival
  let fetched = match ctx_a.eval("hostObj") {
    @engine.JsValue::Object(h) => h
    _ => abort("expected Object handle")
  }
  assert_true(ctx_a.same_handle(obj, fetched))
  ctx_a.collect_garbage()
  assert_eq(ctx_a.get_property(fetched, "label"), @engine.JsValue::String("emoon"))

  // Async/Promise microtask drain + global function invocation
  ignore(
    ctx_a.eval_and_drain(
      "var asyncOut = []; async function run(x) { const y = await Promise.resolve(x * 3); asyncOut.push(y); return y; } run(14);",
      filename="async.js",
    ),
  )
  let out_arr = match ctx_a.get_global("asyncOut") {
    @engine.JsValue::Array(h) => h
    _ => abort("expected Array handle")
  }
  assert_eq(ctx_a.array_length(out_arr), 1)
  assert_eq(ctx_a.array_get(out_arr, 0), @engine.JsValue::Number(42.0))

  // Structured error with source name & line
  let got_err = try {
    ignore(ctx_a.eval("\nthrow new TypeError('bad input');", filename="check.js"))
    false
  } catch {
    @engine.EngineError(e) =>
      e.kind == @engine.JsErrorKind::TypeError &&
      e.filename == "check.js" &&
      e.line == 2 &&
      e.message == "bad input"
  }
  assert_true(got_err)

  ctx_a.dispose()
  ctx_b.dispose()
}
