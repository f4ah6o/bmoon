///|
test "hoisting qualifies module values without capturing a shadowing local" {
  let source =
    #|namespace js.parse
    #|const LIMIT: i32 = 10
    #|struct Parser {}
    #|fn Parser.next(mut self) -> i32 { 0 }
    #|fn check(x: i32) -> i32 { x }
    #|test "shadow" {
    #|    let _ = js.Runtime.new()
    #|    let LIMIT = 1
    #|    check(LIMIT)
    #|}
  let sf = @blood.parse(source)
  assert_eq(sf.errors, [])
  let lowered = @lower.lower_single(sf)
  assert_eq(lowered.errors, [])
  let m = lowered.modules[0]
  let types = Map([])
  let vals = Map([])
  collect_module_names(m, types, vals)
  assert_true(vals.contains("LIMIT"))
  assert_true(vals.contains("check"))
  assert_false(vals.contains("next"))
  assert_true(@moonbit.test_uses_root_js(m.tests[0]))
  let used = Map([])
  let t = qualify_test_for_mod(m.tests[0], m.name, types, vals, used)
  guard t.body.stmts is [_, _, ExprStmt(Call(callee, [], [arg]))] else {
    fail("expected a call in the moved test")
  }
  assert_eq(callee, Field(Field(Var("js"), "parse"), "check"))
  assert_eq(arg.value, Var("LIMIT"))
  assert_true(used.contains("check"))
  assert_false(used.contains("LIMIT"))
}

///|
test "merging a dependency cycle drops internal imports and retains external ones once" {
  let ast = @blood.parse(
    "namespace js.ast\nuse js.parse.Parser\nuse std.bytes.Bytes\npub struct Node {}\nconst MAX: i32 = 9",
  )
  let parser = @blood.parse(
    "namespace js.parse\nuse js.ast.Node\nuse std.bytes.Bytes\npub struct Parser {}\nconst MAX: i32 = 9",
  )
  assert_eq(ast.errors, [])
  assert_eq(parser.errors, [])
  let res = @lower.lower_files([("ast.blood", ast), ("parser.blood", parser)])
  assert_eq(res.errors, [])
  assert_eq(res.modules.length(), 2)
  for m in res.modules {
    let peer = if m.name == "js.ast" { "js.parse" } else { "js.ast" }
    assert_eq(m.consts.length(), 1)
    assert_true(m.imports.contains(peer))
    assert_true(m.imports.contains("std"))
  }
  let merged = merge_ir_modules("js.parse", res.modules)
  assert_eq(merged.imports, ["std"])
  assert_eq(merged.consts.map(c => c.name), ["MAX"])
  assert_eq(merged.structs.length(), 2)
  let names = merged.structs.map(s => s.name)
  assert_true(names.contains("Parser"))
  assert_true(names.contains("Node"))
}

///|
test "renaming resolves local shadowing and keeps qualified variant names" {
  let types = Map([("Token", "AstToken"), ("End", "AstEnd")])
  let values = Map([("limit", "ast_limit")])
  let locals = Map([])
  assert_eq(rename_expr(Var("limit"), types, values, locals), Var("ast_limit"))
  locals["limit"] = true
  assert_eq(rename_expr(Var("limit"), types, values, locals), Var("limit"))
  for item in [("Token", "AstToken", "End"), ("", "", "AstEnd")] {
    assert_eq(
      rename_expr(EnumCtor(item.0, "End"), types, values, locals),
      EnumCtor(item.1, item.2),
    )
    assert_eq(
      rename_pat(
        PatVariant(item.0, "End", [], [], false),
        types,
        values,
        locals,
      ),
      PatVariant(item.1, item.2, [], [], false),
    )
  }
}
