///|
test "mut scalar arguments need Ref but arrays and moved values do not" {
  let source =
    #|namespace sample
    #|fn fill(mut n: i32, mut bytes: Vec<u8>, move label: str) {
    #|    n += 1
    #|}
    #|fn caller(bytes: Vec<u8>, label: str) -> i32 {
    #|    let n = 0
    #|    fill(mut n, mut bytes, move label)
    #|    n
    #|}
  let sf = @blood.parse(source)
  assert_eq(sf.errors, [])
  guard sf.items[0].kind is FnItem(decl) else { fail("expected fill") }
  assert_true(decl.params[2].is_move)
  let res = @lower.lower_single(sf)
  assert_eq(res.errors, [])
  let funcs = res.modules[0].functions
  assert_eq(funcs[0].params.map(p => p.pass_by_ref), [true, false, false])
  assert_eq(funcs[0].params.map(p => p.ty), [I32, Array(U8), Str])
  guard funcs[1].body is Some({ stmts: [binding, call, result], }) else {
    fail("expected the binding, call and returned scalar")
  }
  guard binding is Let(PatIdent("n", _), true, _, Some(IntLit("0")), None) else {
    fail("passing n as mut requires a mutable binding")
  }
  guard call is ExprStmt(Call(Var("fill"), [], args)) else {
    fail("expected a direct call")
  }
  assert_eq(args.map(a => a.is_mut), [true, true, false])
  assert_eq(args.map(a => a.by_ref), [true, false, false])
  assert_eq(args.map(a => a.value), [Var("n"), Var("bytes"), Var("label")])
  assert_eq(result, ExprStmt(Var("n")))
}

///|
test "move erases ownership while nested types and effects keep their roles" {
  let source =
    #|namespace sample
    #|pub fn decode(move data: Vec<Option<u8>>, key: [u8; 16],
    #|    read: fn([u8]) -> i64 needs { Clock } fails { Bad }) -> Vec<Option<u8>>
    #|    needs { std.sys.Fs, Clock } fails { Bad, Empty } {
    #|    move data
    #|}
  let sf = @blood.parse(source)
  assert_eq(sf.errors, [])
  let res = @lower.lower_single(sf)
  assert_eq(res.errors, [])
  let f = res.modules[0].functions[0]
  assert_eq(f.effects, ["std.sys.Fs", "Clock"])
  assert_eq(f.errors, ["Bad", "Empty"])
  assert_eq(f.params.map(p => p.ty), [
    Array(Option(U8)),
    FixedArray(U8, "16"),
    Fn([Slice(U8)], I64, ["Clock"], ["Bad"]),
  ])
  assert_eq(f.ret_type, Array(Option(U8)))
  assert_eq(f.body, Some({ stmts: [ExprStmt(Var("data"))], }))
}

///|
test "interpolation separates identifiers, escaped dollars and quoted braces" {
  let source =
    #|namespace sample
    #|fn render(a0: str, Z9: str) -> str {
    #|    "$a0:$$:$Z9:${format("}", '{')}!"
    #|}
  let sf = @blood.parse(source)
  assert_eq(sf.errors, [])
  let res = @lower.lower_single(sf)
  assert_eq(res.errors, [])
  assert_eq(res.stats.interps_desugared, 1)
  guard res.modules[0].functions[0].body
    is Some({ stmts: [ExprStmt(StringInterp(parts))], }) else {
    fail("expected an interpolated string")
  }
  guard parts
    is [
      InterpExpr(Var("a0")),
      InterpLit(":$:"),
      InterpExpr(Var("Z9")),
      InterpLit(":"),
      InterpExpr(Call(Var("format"), [], args)),
      InterpLit("!"),
    ] else {
    fail("expected literal dollars and balanced interpolation")
  }
  assert_eq(args.map(a => a.value), [StringLit("}"), CharLit("{")])
}

///|
test "qualified type imports choose the longest registered namespace" {
  let app =
    #|namespace app
    #|struct Local {}
    #|fn use_all(e: js.regexp.data.Entry, p: js.regexp.Pattern,
    #|    b: std.bytes.Bytes, k: base.Key, h: web.Handle, c: core.Task,
    #|    t: unorm.Form, local: app.Local, foreign: vendor.Other) {}
  let files = [
    (
      "data.blood",
      @blood.parse("namespace js.regexp.data\npub struct Entry {}"),
    ),
    ("re.blood", @blood.parse("namespace js.regexp\npub struct Pattern {}")),
    ("app.blood", @blood.parse(app)),
    (
      "child.blood",
      @blood.parse("namespace child\nfn use_entry(e: js.regexp.data.Entry) {}"),
    ),
  ]
  for file in files {
    assert_eq(file.1.errors, [])
  }
  let res = @lower.lower_files(files)
  assert_eq(res.errors, [])
  let child = res.modules.filter(m => m.name == "child")
  assert_eq(child.length(), 1)
  assert_eq(child[0].imports, ["js.regexp.data"])
  let apps = res.modules.filter(m => m.name == "app")
  assert_eq(apps.length(), 1)
  let imports = apps[0].imports
  let names = [
    "js.regexp", "js.regexp.data", "std", "base", "web", "core", "unorm",
  ]
  assert_eq(imports.length(), names.length())
  for name in names {
    assert_true(imports.contains(name))
  }
}

///|
test "shorthand uses an expected enum to disambiguate shared variants" {
  let src =
    #|namespace kinds
    #|enum State { Ready, Waiting }
    #|enum Phase { Ready, Done }
  let sf = @blood.parse(src)
  assert_eq(sf.errors, [])
  let symbols = @lower.SymbolTable::build([("kinds.blood", sf)])
  assert_eq(symbols.resolve_shorthand("kinds", "Ready", None), None)
  for owner in ["Phase", "State"] {
    assert_eq(
      symbols.resolve_shorthand("kinds", "Ready", Some(owner)),
      Some(owner),
    )
  }
  assert_eq(symbols.resolve_shorthand("kinds", "Waiting", None), Some("State"))
  assert_eq(
    symbols.resolve_shorthand("client", "Waiting", None),
    Some("kinds.State"),
  )
  assert_eq(symbols.resolve_shorthand("client", "Unknown", None), None)
}

///|
test "qualified match arms keep the enum path separate from the variant and payload" {
  let src =
    #|namespace kinds
    #|enum State { Ready, Waiting(i32) }
    #|fn count(v: State) -> i32 {
    #|    match v { State.Ready => 0, kinds.State.Waiting(n) => n }
    #|}
  let sf = @blood.parse(src)
  assert_eq(sf.errors, [])
  let res = @lower.lower_single(sf)
  assert_eq(res.errors, [])
  guard res.modules[0].functions[0].body
    is Some({ stmts: [ExprStmt(Match(Var("v"), [a, b]))], }) else {
    fail("expected a two-arm match")
  }
  assert_eq(a.pat, PatVariant("State", "Ready", [], [], false))
  assert_eq(
    b.pat,
    PatVariant("kinds.State", "Waiting", [PatIdent("n", false)], [], false),
  )
  assert_eq([a.body, b.body], [IntLit("0"), Var("n")])
}

///|
test "adjacent substitutions preserve nested braces and escaped quotes without empty text" {
  let src =
    #|namespace sample
    #|fn plain(name: str) -> str { "$name" }
    #|fn render(name: str) -> str {
    #|    "${quote("\"}", '\'')}${if true { name } else { "?" }}\$name$name"
    #|}
  let sf = @blood.parse(src)
  assert_eq(sf.errors, [])
  let res = @lower.lower_single(sf)
  assert_eq(res.errors, [])
  let fs = res.modules[0].functions
  assert_eq(res.stats.interps_desugared, 2)
  assert_eq(
    fs[0].body,
    Some({ stmts: [ExprStmt(StringInterp([InterpExpr(Var("name"))]))], }),
  )
  guard fs[1].body is Some({ stmts: [ExprStmt(StringInterp(parts))], }) else {
    fail("expected substitutions in render")
  }
  guard parts
    is [
      InterpExpr(Call(Var("quote"), [], args)),
      InterpExpr(If(BoolLit(true), yes, Some(BlockExpr(no)))),
      InterpLit("\\$name"),
      InterpExpr(Var("name")),
    ] else {
    fail(
      "expected adjacent expressions, escaped text, and a trailing identifier",
    )
  }
  assert_eq(args.map(a => a.value), [StringLit("\\\"}"), CharLit("\\'")])
  assert_eq(yes.stmts, [ExprStmt(Var("name"))])
  assert_eq(no.stmts, [ExprStmt(StringLit("?"))])
}

///|
test "reference spelling, singleton tuples and callback effects survive parsing distinctly" {
  let src =
    #|namespace sample
    #|fn load(r: &mut i32, s: *const u8, single: (u16,), grouped: (u16),
    #|    read: fn(move key: str, mut dst: &mut [u8]) -> u32? needs Clock fails Bad) {}
  let file = @blood.parse(src)
  assert_eq(file.errors, [])
  guard file.items[0].kind is FnItem(decl) else { fail("expected load") }
  assert_eq(decl.params[0].ty, Some(Ref(true, Named(["i32"], []))))
  assert_eq(decl.params[1].ty, Some(Ref(false, Named(["u8"], []))))
  let result = @lower.lower_single(file)
  assert_eq(result.errors, [])
  let params = result.modules[0].functions[0].params
  assert_eq(params.map(p => p.ty), [
    I32,
    U8,
    Tuple([U16]),
    U16,
    Fn([Str, Slice(U8)], Option(U32), ["Clock"], ["Bad"]),
  ])
}

///|
test "alternatives retain negative inclusive and nonnegative half-open ranges" {
  let src =
    #|namespace sample
    #|fn in_range(n: i32) -> bool {
    #|    match n { -4..=-2 | 0..3 => true, _ => false }
    #|}
  let file = @blood.parse(src)
  assert_eq(file.errors, [])
  let result = @lower.lower_single(file)
  assert_eq(result.errors, [])
  guard result.modules[0].functions[0].body
    is Some({ stmts: [ExprStmt(Match(Var("n"), [yes, no]))], }) else {
    fail("expected two match arms")
  }
  assert_eq(
    yes.pat,
    PatOr([
      PatRange(
        Some(Unary("-", IntLit("4"))),
        Some(Unary("-", IntLit("2"))),
        true,
      ),
      PatRange(Some(IntLit("0")), Some(IntLit("3")), false),
    ]),
  )
  assert_eq(no.pat, PatWildcard)
  assert_eq([yes.body, no.body], [BoolLit(true), BoolLit(false)])
}
