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
  assert_true(out.contains("let _defer_res = try {"))
  assert_true(out.contains("raise Throw::Throw(msg={ let _sb = StringBuilder();"))
  assert_true(out.contains("_sb.write_string(\"bad=\")"))
  assert_true(out.contains("_sb.write_string(Show::to_string(delta.val))"))
}
