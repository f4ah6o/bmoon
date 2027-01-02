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
        budget_max_heap_allocs: None,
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


///|
test "real_corpus_regression: parameterized loop simultaneous continue" {
  let src =
    #|namespace demo.fib
    #|
    #|pub fn fib(n: u64) -> u64 {
    #|    loop (i: u64 = 0, a: u64 = 0, b: u64 = 1) {
    #|        if i >= n { break a }
    #|        continue(i + 1, b, a + b)
    #|    }
    #|}
  let (out, parse_errs, lower_errs) = @bmoon.transpile_blood_single(src)
  assert_eq(parse_errs, 0)
  assert_eq(lower_errs, 0)
  // Simultaneous evaluation via uniquely-sequenced temporary variables before assigning loop state
  assert_true(out.contains("_bmoon_lp_1_0"))
  assert_true(out.contains("_bmoon_lp_1_1"))
  assert_true(out.contains("_bmoon_lp_1_2"))
}

///|
test "real_corpus_regression: non-main pub fn main mangled to main_" {
  let src =
    #|namespace demo.app
    #|
    #|pub fn main() -> i32 {
    #|    42
    #|}
  let (out, parse_errs, lower_errs) = @bmoon.transpile_blood_single(src)
  assert_eq(parse_errs, 0)
  assert_eq(lower_errs, 0)
  assert_true(out.contains("pub fn main_("))
  assert_false(out.contains("pub fn main("))
}

///|
test "real_corpus_regression: trailing closure appends to existing call args" {
  let src =
    #|namespace demo.closure
    #|
    #|pub fn apply_with(a: i32, b: i32, f: fn(i32) -> i32) -> i32 {
    #|    f(a + b)
    #|}
    #|
    #|pub fn run() -> i32 {
    #|    apply_with(10, 20) { x => x * 2 }
    #|}
  let (out, parse_errs, lower_errs) = @bmoon.transpile_blood_single(src)
  assert_eq(parse_errs, 0)
  assert_eq(lower_errs, 0)
  assert_true(out.contains("apply_with(10, 20, fn("))
  assert_false(out.contains("apply_with(10, 20)(fn("))
}

///|
test "real_corpus_regression: try expression with Result return type and 0 catch arms" {
  let src =
    #|namespace demo.res
    #|
    #|pub error BadInput
    #|
    #|pub fn parse_pos(x: i32) -> i32 fails { BadInput } {
    #|    if x < 0 { fail BadInput }
    #|    x
    #|}
    #|
    #|pub fn wrap(x: i32) -> Result<i32, BadInput> {
    #|    try { parse_pos(x) }
    #|}
  let (out, parse_errs, lower_errs) = @bmoon.transpile_blood_single(src)
  assert_eq(parse_errs, 0)
  assert_eq(lower_errs, 0)
  assert_true(out.contains("Result[Int, BadInput]"))
  assert_true(out.contains("Ok("))
  assert_true(out.contains("Err("))
}

///|
test "real_corpus_regression: checked arithmetic and integer limits" {
  let src =
    #|namespace demo.ints
    #|
    #|pub fn max_u8_add() -> u8 fails { std.Overflow } {
    #|    let m: u8 = std.u8.MAX
    #|    m.checked_add(1u8)
    #|}
  let (out, parse_errs, lower_errs) = @bmoon.transpile_blood_single(src)
  assert_eq(parse_errs, 0)
  assert_eq(lower_errs, 0)
  assert_true(out.contains("@runtime.u8_max"))
  assert_true(out.contains("checked_add"))
}

///|
test "real_corpus_regression: generic enum record shorthand and contract clauses" {
  let src =
    #|namespace demo.shapes
    #|
    #|pub enum Shape {
    #|    Circle { r: i32 }
    #|    Rect { w: i32, h: i32 }
    #|}
    #|
    #|pub fn make_circle(r: i32) -> Shape
    #|    requires r >= 0
    #|{
    #|    .Circle(r)
    #|}
    #|
    #|pub fn make_rect(w: i32, h: i32) -> Shape {
    #|    .Rect { w: w, h: h }
    #|}
  let (out, parse_errs, lower_errs) = @bmoon.transpile_blood_single(src)
  assert_eq(parse_errs, 0)
  assert_eq(lower_errs, 0)
  assert_true(out.contains("Shape::Circle(r=r)"))
  assert_true(out.contains("Shape::Rect(w=w, h=h)"))
}

///|
test "pbt_regression: typed u64 literal array index converts to int" {
  let src =
    #|namespace demo.idx
    #|
    #|pub fn first(arr: Vec<i32>) -> i32 {
    #|    arr[0u64]
    #|}
  let (out, parse_errs, lower_errs) = @bmoon.transpile_blood_single(src)
  assert_eq(parse_errs, 0)
  assert_eq(lower_errs, 0)
  assert_true(out.contains("arr[(0UL).to_int()]"))
}

///|
test "pbt_regression: type-hinted block preserves mut for vars mutated in tail expr" {
  let src =
    #|namespace demo.tailmut
    #|
    #|pub fn sum_loop(n: i32) -> i64 {
    #|    let res: i64 = loop (i: i32 = 0, a: i64 = 1i64) {
    #|        if i >= n { break a }
    #|        continue(i + 1, a * 2i64)
    #|    }
    #|    res
    #|}
  let (out, parse_errs, lower_errs) = @bmoon.transpile_blood_single(src)
  assert_eq(parse_errs, 0)
  assert_eq(lower_errs, 0)
  assert_true(out.contains("let mut i : Int = "))
  assert_true(out.contains("let mut a : Int64 = "))
}

///|
test "p1_regression: u16 i16 i8 checked and wrapping codegen dispatch" {
  let src =
    #|namespace demo.narrowint
    #|
    #|pub fn f(a: i8, b: i16, c: u16) -> i32 {
    #|    let x: i8 = a.wrapping_add(1i8)
    #|    let y: i16 = b.wrapping_sub(1i16)
    #|    let z: u16 = try { c.checked_add(1u16)? } catch { std.Overflow { .. } => 0u16 }
    #|    let w: i8 = try { a.checked_add(1i8)? } catch { std.Overflow { .. } => 0i8 }
    #|    let v: i16 = try { b.checked_add(1i16)? } catch { std.Overflow { .. } => 0i16 }
    #|    x.to_i32() + y.to_i32() + z.to_i32() + w.to_i32() + v.to_i32()
    #|}
  let (out, parse_errs, lower_errs) = @bmoon.transpile_blood_single(src)
  assert_eq(parse_errs, 0)
  assert_eq(lower_errs, 0)
  assert_true(out.contains("@runtime.i8_wrapping_add("))
  assert_true(out.contains("@runtime.i16_wrapping_sub("))
  assert_true(out.contains("@runtime.checked_add("))
  assert_true(out.contains("@runtime.i8_checked_add("))
  assert_true(out.contains("@runtime.i16_checked_add("))
}

///|
test "p1_regression: continue args arity mismatch emits lower error" {
  let src =
    #|namespace demo.badcont
    #|
    #|pub fn f() -> i32 {
    #|    loop (a: i32 = 0, b: i32 = 1) {
    #|        continue(a + 1)
    #|    }
    #|}
  let (_out, parse_errs, lower_errs) = @bmoon.transpile_blood_single(src)
  assert_eq(parse_errs, 0)
  assert_eq(lower_errs, 1)
}

///|
test "p1_regression: outer var mutated in loop init and continue args keeps mut" {
  let src =
    #|namespace demo.loopmut
    #|
    #|pub fn f() -> i32 {
    #|    let mut k: i32 = 0
    #|    let mut m: i32 = 0
    #|    loop (i: i32 = { k = k + 1; 0 }) {
    #|        if i >= 2 { break k + m }
    #|        continue({ m = m + 1; i + 1 })
    #|    }
    #|}
  let (out, parse_errs, lower_errs) = @bmoon.transpile_blood_single(src)
  assert_eq(parse_errs, 0)
  assert_eq(lower_errs, 0)
  assert_true(out.contains("let mut k : Int = 0"))
  assert_true(out.contains("let mut m : Int = 0"))
}

///|
test "p1_regression: unlabeled continue args inside nested while emits lower error" {
  let src =
    #|namespace demo.nestedwhile
    #|
    #|pub fn f() -> i32 {
    #|    loop (a: i32 = 0) {
    #|        while a < 5 {
    #|            continue(a + 1)
    #|        }
    #|        break a
    #|    }
    #|}
  let (_out, parse_errs, lower_errs) = @bmoon.transpile_blood_single(src)
  assert_eq(parse_errs, 0)
  assert_eq(lower_errs, 1)
}

///|
test "p1_regression: outer var mutated in value-position ContinueExpr keeps mut" {
  let src =
    #|namespace demo.contexprmut
    #|
    #|pub fn f() -> i32 {
    #|    let mut m: i32 = 0
    #|    loop (i: i32 = 0) {
    #|        if i >= 2 { break m } else { continue({ m = m + 1; i + 1 }) }
    #|    }
    #|}
  let (out, parse_errs, lower_errs) = @bmoon.transpile_blood_single(src)
  assert_eq(parse_errs, 0)
  assert_eq(lower_errs, 0)
  assert_true(out.contains("let mut m : Int = 0"))
}
