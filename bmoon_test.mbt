///|
test "pipeline smoke test" {
  let toks = @bmoon.tokenize_blood("fn main() -> i32 { 0 }")
  assert_true(toks.length() > 0)
  let m : @ir.Module = {
    name: "smoke",
    imports: [],
    structs: [],
    enums: [],
    errors: [],
    services: [],
    traits: [],
    impls: [],
    consts: [],
    type_aliases: [],
    functions: [
      {
        name: "main_entry",
        receiver: None,
        is_pub: true,
        type_params: [],
        type_param_bounds: [],
        params: [],
        ret_type: @ir.I32,
        effects: [],
        errors: [],
        body: None,
      },
    ],
    tests: [],
  }
  let code = @bmoon.emit_moonbit(m)
  assert_true(code.contains("pub fn main_entry() -> Int"))
}

///|
test "end-to-end Blood to Pure MoonBit transpilation" {
  let src =
    #|namespace js.demo
    #|
    #|pub error Throw { msg: str }
    #|
    #|pub enum Kind {
    #|    Empty,
    #|    Num(i32),
    #|}
    #|
    #|pub struct Counter {
    #|    val: i32,
    #|}
    #|
    #|pub fn Counter.inc(mut self, mut delta: i32) -> i32 fails { Throw } {
    #|    defer log("done")
    #|    let mut acc = self.val
    #|    if delta < 0 {
    #|        fail Throw { msg: "bad=${delta}" }
    #|    }
    #|    acc += delta
    #|    acc
    #|}
  let (out, parse_errs, lower_errs) = @bmoon.transpile_blood_single(src)
  assert_eq(parse_errs, 0)
  assert_eq(lower_errs, 0)
  assert_true(out.contains("pub suberror Throw"))
  assert_true(out.contains("pub(all) enum Kind"))
  assert_true(out.contains("pub(all) struct Counter"))
  assert_true(out.contains("pub fn Counter::inc(self : Counter, delta : Ref[Int]) -> Int raise"))
  assert_true(out.contains("try {\n"))
  assert_true(out.contains("} noraise {\n"))
  assert_true(out.contains("raise Throw::Throw(msg={ let _sb = StringBuilder();"))
  assert_true(out.contains("_sb.write_string(\"bad=\")"))
  assert_true(out.contains("_sb.write_string(Show::to_string(delta.val))"))
}

///|
test "option propagate runs active defers inner to outer on None" {
  let src =
    #|namespace demo.defer_opt
    #|
    #|pub fn f(x: Option<i32>, mut log: Vec<str>) -> Option<i32> {
    #|    defer log.push("outer")
    #|    {
    #|        defer log.push("inner")
    #|        let v = x?
    #|        Some(v + 1)
    #|    }
    #|}
    #|
    #|pub fn g(x: Option<i32>, mut log: Vec<str>) -> Option<i32> {
    #|    defer log.push("outer")
    #|    {
    #|        defer log.push("inner")
    #|        let id = fn(a: Option<i32>) { a }
    #|        let v = id(x)?
    #|        Some(v + 1)
    #|    }
    #|}
  let (out, parse_errs, lower_errs) = @bmoon.transpile_blood_single(src)
  assert_eq(parse_errs, 0)
  assert_eq(lower_errs, 0)
  assert_true(
    out.contains(
      "None => { let _ret_val = None; log.push(\"inner\"); log.push(\"outer\"); return _ret_val }",
    ),
  )
  assert_false(out.contains("None => return None"))
  assert_false(out.contains("{ {"))
}

///|
test "try catch NotFound re-raises non-matching errors" {
  let src =
    #|namespace demo.catch_nf
    #|
    #|pub error Boom {}
    #|
    #|pub fn maybe_lookup(mode: i32) -> Option<i32> fails { NotFound, Boom } {
    #|    if mode == 0 { return Some(10) }
    #|    if mode == 1 { return None }
    #|    fail Boom
    #|}
    #|
    #|pub fn unwrap_nf(mode: i32) -> i32 fails { Boom } {
    #|    try { maybe_lookup(mode) } catch { NotFound => 99 }
    #|}
  let (out, parse_errs, lower_errs) = @bmoon.transpile_blood_single(src)
  assert_eq(parse_errs, 0)
  assert_eq(lower_errs, 0)
  assert_true(
    out.contains(
      "catch { @runtime.NotFound => None; _err => raise _err }",
    ),
  )
  assert_false(out.contains("catch { _ => None }"))
}

///|
test "emit_module_with_ext_info audits emitted and skipped tests" {
  let src =
    #|namespace js.parse
    #|
    #|test "normal_test" {
    #|    assert 1 + 1 == 2
    #|}
    #|
    #|test "prop_u64"(seed: u64) {
    #|    assert (seed | 1) != 0
    #|}
    #|
    #|test "needs_root_js" {
    #|    let _ = js.Runtime.new()
    #|}
    #|
    #|test "param_multi"(x: i32, y: str) {
    #|    assert x == x
    #|}
  let sf = @blood.parse(src)
  assert_eq(sf.errors.length(), 0)
  let lowered = @lower.lower_single(sf)
  assert_eq(lowered.errors.length(), 0)
  assert_eq(lowered.modules.length(), 1)
  let emitted = @moonbit.emit_module_with_ext_info(
    lowered.modules[0],
    Map([]),
    Map([]),
    lowered.modules,
  )
  assert_eq(emitted.emitted_tests, 2)
  assert_true(emitted.code.contains("test \"prop_u64\""))
  assert_true(emitted.code.contains("_bmoon_seeds"))
  assert_eq(emitted.skipped_tests.length(), 2)
  assert_eq(emitted.skipped_tests[0].module_name, "js.parse")
  assert_eq(emitted.skipped_tests[0].name, "needs_root_js")
  assert_eq(emitted.skipped_tests[0].reason, "requires_root_js")
  assert_eq(emitted.skipped_tests[1].module_name, "js.parse")
  assert_eq(emitted.skipped_tests[1].name, "param_multi")
  assert_eq(emitted.skipped_tests[1].reason, "parameterized(x: Int, y: String)")
}

