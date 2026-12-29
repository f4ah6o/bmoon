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
    consts: [],
    type_aliases: [],
    functions: [
      {
        name: "main_entry",
        receiver: None,
        is_pub: true,
        type_params: [],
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
