///|
test "identifier endpoints, radix digits and token positions across lines" {
  let tokens = @blood.tokenize("a0 z9 A0 Z9\n0b01 0o07 0xAfaF 0xf32")
  assert_eq(tokens.map(t => t.kind), [
    Ident("a0"),
    Ident("z9"),
    Ident("A0"),
    Ident("Z9"),
    Newline,
    IntLit("0b01"),
    IntLit("0o07"),
    IntLit("0xAfaF"),
    IntLit("0xf32"),
    Eof,
  ])
  assert_eq(tokens[4].span, { start: 11, end: 12, line: 1, col: 12, })
  assert_eq(tokens[5].span, { start: 12, end: 16, line: 2, col: 1, })
  // Both operators must terminate the preceding hex literal without spaces.
  let dense = @blood.tokenize("0x2+0X4|1")
  assert_eq(dense.map(t => t.kind), [
    IntLit("0x2"),
    Plus,
    IntLit("0X4"),
    Pipe,
    IntLit("1"),
    Eof,
  ])
}

///|
test "range delimiters distinguish an omitted start and an inclusive end" {
  let (prefix, errors) = @blood.parse_expr_str("..=8")
  assert_eq(errors, [])
  guard prefix is RangeExpr(None, Some(IntLit("8", _)), true, _) else {
    fail("expected an inclusive prefix range")
  }
  let (bounded, errors) = @blood.parse_expr_str("3..7")
  assert_eq(errors, [])
  guard bounded
    is RangeExpr(Some(IntLit("3", _)), Some(IntLit("7", _)), false, _) else {
    fail("expected a half-open range")
  }
}

///|
test "subtraction groups left and multiplication binds before subtraction" {
  let (expr, errors) = @blood.parse_expr_str("8 - 3 - 2 * 4")
  assert_eq(errors, [])
  guard expr
    is Binary(
      "-",
      Binary("-", IntLit("8", _), IntLit("3", _), _),
      Binary("*", IntLit("2", _), IntLit("4", _), _),
      _,
    ) else {
    fail("expected (8 - 3) - (2 * 4)")
  }
}

///|
test "cast and pattern test bind to the right operand, catch covers the call" {
  let (mul, errors) = @blood.parse_expr_str("x * y as i64")
  assert_eq(errors, [])
  guard mul
    is Binary("*", Ident("x", _), Cast(Ident("y", _), Named(["i64"], []), _), _) else {
    fail("expected x * (y as i64)")
  }
  let (both, errors) = @blood.parse_expr_str("ok && v is .None")
  assert_eq(errors, [])
  guard both is Binary("&&", Ident("ok", _), IsPattern(Ident("v", _), _, _), _) else {
    fail("expected ok && (v is .None)")
  }
  let (caught, errors) = @blood.parse_expr_str("lookup() catch { _ => 0 }")
  assert_eq(errors, [])
  guard caught is CatchExpr(Call(Ident("lookup", _), [], [], _), [arm], _) else {
    fail("expected one catch arm on lookup()")
  }
  guard arm.body is IntLit("0", _) else { fail("expected fallback 0") }
}

///|
test "mismatched delimiter reports the closing token and preserves the next item" {
  let file = @blood.parse("mod broken { [ }\npub fn good() {}")
  assert_eq(file.errors.length(), 1)
  assert_true(file.errors[0].message.contains("mismatched"))
  assert_eq(file.errors[0].span, { start: 15, end: 16, line: 1, col: 16, })
  assert_eq(file.items.map(i => i.name()), ["broken", "good"])
}

///|
test "nested block comments advance positions and line comments leave the newline" {
  let ts = @blood.tokenize("a/*x\n/*y*/z*/b//q\nc")
  assert_eq(ts.map(t => t.kind), [
    Ident("a"),
    Ident("b"),
    Newline,
    Ident("c"),
    Eof,
  ])
  assert_eq(ts[1].span, { start: 13, end: 14, line: 2, col: 9, })
  assert_eq(ts[2].span, { start: 17, end: 18, line: 2, col: 13, })
  assert_eq(ts[3].span, { start: 18, end: 19, line: 3, col: 1, })
}

///|
test "raw strings close only at the matching hash count and keep literal dollars" {
  let source =
    #|r##"one"#
    #|$two"## end
  let raw =
    #|one\"#\n\$two
  let ts = @blood.tokenize(source)
  assert_eq(ts.map(t => t.kind), [StringLit(raw), Ident("end"), Eof])
  assert_eq(ts[0].span, { start: 0, end: 17, line: 1, col: 1, })
  assert_eq(ts[1].span, { start: 18, end: 21, line: 2, col: 9, })
}

///|
test "longest operators stay distinct from decimal points and typed literals" {
  let ts = @blood.tokenize(
    "0..=1 1.25e-3f64 7u32 . ... >>= >> >= > <<= << <= < ?? ?",
  )
  assert_eq(ts.map(t => t.kind), [
    IntLit("0"),
    DotDotEq,
    IntLit("1"),
    FloatLit("1.25e-3f64"),
    IntLit("7u32"),
    Dot,
    DotDotDot,
    ShrEq,
    Shr,
    Ge,
    Gt,
    ShlEq,
    Shl,
    Le,
    Lt,
    QuestionQuestion,
    Question,
    Eof,
  ])
}

///|
test "shifts follow addition and comparisons bind inside logical operators" {
  let (expr, errors) = @blood.parse_expr_str("a || b && c < d << e + f")
  assert_eq(errors, [])
  guard expr is Binary("||", Ident("a", _), rest, _) else {
    fail("expected logical or")
  }
  guard rest is Binary("&&", Ident("b", _), cmp, _) else {
    fail("expected logical and")
  }
  guard cmp is Binary("<", Ident("c", _), shift, _) else {
    fail("expected comparison")
  }
  guard shift
    is Binary(
      "<<",
      Ident("d", _),
      Binary("+", Ident("e", _), Ident("f", _), _),
      _,
    ) else {
    fail("expected d << (e + f)")
  }
}

///|
test "a double closing angle ends two generic levels and still permits a shift in the body" {
  let file = @blood.parse(
    "fn shift(data: Vec<Option<u8>>, n: u32) -> u32 { n >> 1 }",
  )
  assert_eq(file.errors, [])
  guard file.items[0].kind is FnItem(decl) else { fail("expected shift") }
  assert_eq(
    decl.params[0].ty,
    Some(Named(["Vec"], [Named(["Option"], [Named(["u8"], [])])])),
  )
  guard decl.body
    is Some(
      {
        stmts: [ExprStmt(Binary(">>", Ident("n", _), IntLit("1", _), _), _, _)],
        ..
      },
    ) else {
    fail("expected right shift after nested generic")
  }
  let bad = @blood.parse("fn open<T,")
  assert_true(
    bad.errors.any(e => e.span == { start: 7, end: 8, line: 1, col: 8, }),
  )
}

///|
test "byte and character escapes keep their spelling and count scalar positions" {
  let src =
    #|b"\x41" '\'' '😀' end
  let ts = @blood.tokenize(src)
  assert_eq(ts.map(t => t.kind), [
    ByteStringLit("\\x41"),
    CharLit("\\'"),
    CharLit("😀"),
    Ident("end"),
    Eof,
  ])
  assert_eq(ts[3].span, { start: 17, end: 20, line: 1, col: 18, })
}

///|
test "triple strings trim CRLF and only the closing indentation" {
  let ts = @blood.tokenize("\"\"\"\r\n\tfirst\r\n\t\tsecond\r\n\t\"\"\" tail")
  assert_eq(ts.map(t => t.kind), [
    StringLit("first\\n\\tsecond"),
    Ident("tail"),
    Eof,
  ])
  assert_eq(ts[1].span, { start: 28, end: 32, line: 4, col: 6, })
}

///|
test "fraction, signed exponent and float suffix preserve numeric spelling" {
  let ts = @blood.tokenize("0X1_A 0B1_0 0O7_0 1_2.3_4E+5_6 1f32 3f64 1e0")
  assert_eq(ts.map(t => t.kind), [
    IntLit("0X1_A"),
    IntLit("0B1_0"),
    IntLit("0O7_0"),
    FloatLit("1_2.3_4E+5_6"),
    FloatLit("1f32"),
    FloatLit("3f64"),
    FloatLit("1e0"),
    Eof,
  ])
  assert_eq(ts[7].span, { start: 44, end: 44, line: 1, col: 45, })
}

///|
test "inventory visits both calls and deduplicates external type paths" {
  let src =
    #|fn read(a: std.io.Input, b: local.Value) -> web.Answer
    #|    needs { base.Context } fails { core.Error } {
    #|    let y = unorm.fold(a)
    #|    return std.io.read(y, b)
    #|}
    #|fn again(x: std.io.Input) {}
  let file = @blood.parse(src)
  assert_eq(file.errors, [])
  let stats = @blood.analyze_file(file)
  assert_eq(stats.fn_count, 2)
  assert_eq(stats.stmt_count, 2)
  // Each call, its dotted callee (including the root), and all arguments.
  assert_eq(stats.expr_count, 4 + 6)
  let refs = [
    "std.io.Input", "web.Answer", "base.Context", "core.Error", "unorm.fold", "std.io.read",
    "std.io",
  ]
  assert_eq(stats.external_refs.length(), refs.length())
  for name in refs {
    assert_true(stats.external_refs.contains(name))
  }
}

///|
test "prefixes and longest complete operators end safely at EOF" {
  let cases : Array[(String, @blood.TokenKind)] = [
    ("b", Ident("b")),
    ("r", Ident("r")),
    ("0", IntLit("0")),
    ("/", Slash),
    (".", Dot),
    ("..", DotDot),
    ("..=", DotDotEq),
    (">", Gt),
    (">>", Shr),
    (">>=", ShrEq),
    ("\"\"", StringLit("")),
    ("r\"x\\t\t\r$\"", StringLit("x\\\\t\\t\\r\\$")),
  ]
  for (text, kind) in cases {
    let ts = @blood.tokenize(text)
    assert_eq(ts.map(t => t.kind), [kind, Eof], msg=text)
    let n = text.length()
    assert_eq(ts[0].span, { start: 0, end: n, line: 1, col: 1, })
    assert_eq(ts[1].span, { start: n, end: n, line: 1, col: n + 1, })
  }
}

///|
test "triple strings preserve escape spelling and encode literal dollars" {
  let escapes =
    #|\n\r\t\b\"\'\0\x41\u{03a9}\$
  let quotes = "\"\"\""
  for (body, expected) in [("", ""), ("  ", "  "), ("\n\n", ""), ("\r", "\\r")] {
    let blank = @blood.tokenize(quotes + body + quotes)
    assert_eq(blank.map(t => t.kind), [StringLit(expected), Eof])
  }
  let encoded = @blood.tokenize(quotes + escapes + quotes)
  assert_eq(encoded.map(t => t.kind), [StringLit(escapes), Eof])
  // An unrecognized escape in a path preserves the literal backslash.
  let path = @blood.tokenize(quotes + "C:\\queue" + quotes)
  assert_eq(path.map(t => t.kind), [StringLit("C:\\\\queue"), Eof])
  let multiline = @blood.tokenize(quotes + "cost $$\nitem$" + quotes)
  assert_eq(multiline.map(t => t.kind), [StringLit("cost \\$\\nitem\\$"), Eof])
}

///|
test "typed trailing closures keep both parameters and the nested return type" {
  let header = "mut xs: Vec<Option<i32>>,\nmove tag: (i32, u8)"
  for head in [header, "(" + header + ")\n"] {
    let (expr, errors) = @blood.parse_expr_str(
      "apply {\n" + head + " -> Option<Vec<Option<i32>>> => Some(xs) }",
    )
    assert_eq(errors, [])
    guard expr is Call(Ident("apply", _), [], [arg], _) else {
      fail("expected a call with one trailing closure")
    }
    guard arg.value is Closure([xs, tag], ret, BlockExpr(body), _) else {
      fail("expected a two-parameter closure with a block")
    }
    assert_eq((xs.name, xs.is_mut, xs.is_move), ("xs", true, false))
    assert_eq((tag.name, tag.is_mut, tag.is_move), ("tag", false, true))
    let payload : @blood.TypeExpr = Named(["Vec"], [
      Named(["Option"], [Named(["i32"], [])]),
    ])
    assert_eq(xs.ty, Some(payload))
    assert_eq(tag.ty, Some(Tuple([Named(["i32"], []), Named(["u8"], [])])))
    assert_eq(ret, Some(Named(["Option"], [payload])))
    guard body.stmts is [ExprStmt(Call(Ident("Some", _), [], [value], _), _, _)] else {
      fail("expected Some(xs) as the closure result")
    }
    guard value.value is Ident("xs", _) else { fail("expected xs") }
  }
}

///|
test "a parameterless closure needs a matching closing brace" {
  let (ok, errors) = @blood.parse_expr_str("visit { => 3 }")
  assert_eq(errors, [])
  guard ok is Call(Ident("visit", _), [], [arg], _) else {
    fail("expected visit")
  }
  guard arg.value is Closure([], None, BlockExpr(body), _) else {
    fail("expected a closure with no parameters")
  }
  guard body.stmts is [ExprStmt(IntLit("3", _), _, _)] else {
    fail("expected 3")
  }
  let (_, unclosed) = @blood.parse_expr_str("visit { => 3")
  assert_eq(unclosed.length(), 1)
  assert_eq(unclosed[0].span, { start: 6, end: 7, line: 1, col: 7, })
}

///|
test "newlines continue a method and a fallback but begin a shorthand variant" {
  let src =
    #|fn load(src: Input) -> State {
    #|    let count = src
    #|        .read()
    #|        ?? 2
    #|        + 1
    #|    .Ready
    #|}
  let file = @blood.parse(src)
  assert_eq(file.errors, [])
  guard file.items[0].kind is FnItem(decl) else { fail("expected load") }
  guard decl.body is Some({ stmts: [binding, result], .. }) else {
    fail("expected a binding and a separate variant")
  }
  guard binding is Let(_, _, _, Some(Binary("??", lhs, rhs, _)), _, _) else {
    fail("expected a coalescing expression")
  }
  guard lhs is Call(Field(Ident("src", _), "read", _), [], [], _) else {
    fail("expected src.read()")
  }
  guard rhs is Binary("+", IntLit("2", _), IntLit("1", _), _) else {
    fail("expected the full fallback expression")
  }
  guard result is ExprStmt(ShorthandVariant("Ready", _), _, _) else {
    fail("expected a separate .Ready")
  }
}

///|
test "pipe closures distinguish mutable and inferred parameters from an empty list" {
  let (empty, empty_errors) = @blood.parse_expr_str("|| false")
  assert_eq(empty_errors, [])
  guard empty is Closure([], None, BoolLit(false, _), _) else {
    fail("expected a parameterless closure")
  }
  for tail in ["|", ",\n|"] {
    let (expr, errors) = @blood.parse_expr_str(
      "|mut n: i32,\nlimit" + tail + " -> bool n < limit",
    )
    assert_eq(errors, [])
    guard expr is Closure([n, limit], ret, body, _) else {
      fail("expected a two-parameter closure")
    }
    assert_eq((n.name, n.is_mut, n.is_move), ("n", true, false))
    assert_eq(n.ty, Some(Named(["i32"], [])))
    assert_eq((limit.name, limit.is_mut, limit.ty), ("limit", false, None))
    assert_eq(ret, Some(Named(["bool"], [])))
    guard body is Binary("<", Ident("n", _), Ident("limit", _), _) else {
      fail("expected n < limit")
    }
  }
}

///|
test "parse_tokens matches parse including unknown tokens and synthetic eof" {
  let src =
    #|namespace demo.math
    #|pub struct Pair { a: i32, b: i32 }
    #|pub fn add(x: i32, y: i32) -> i32 { x + y }
  let via_parse = @blood.parse(src)
  let toks = @blood.tokenize(src)
  let via_tokens = @blood.parse_tokens(toks)
  assert_eq(via_tokens.namespace_path, via_parse.namespace_path)
  assert_eq(
    via_tokens.items.map(i => i.name()),
    via_parse.items.map(i => i.name()),
  )
  assert_eq(via_tokens.errors, via_parse.errors)
  // Missing trailing Eof token is handled safely via synthetic Eof.
  let no_eof : Array[@blood.Token] = []
  for i = 0; i < toks.length() - 1; i = i + 1 {
    no_eof.push(toks[i])
  }
  let via_no_eof = @blood.parse_tokens(no_eof)
  assert_eq(via_no_eof.namespace_path, via_parse.namespace_path)
  assert_eq(
    via_no_eof.items.map(i => i.name()),
    via_parse.items.map(i => i.name()),
  )
  assert_eq(via_no_eof.errors, [])
  // Empty token stream returns an empty SourceFile with no errors.
  let empty = @blood.parse_tokens([])
  assert_eq(empty.namespace_path, [])
  assert_eq(empty.items.length(), 0)
  assert_eq(empty.errors, [])
  // Unknown token errors preserve exact order and spans.
  let bad_src = "fn broken() { ` }"
  let bad_parse = @blood.parse(bad_src)
  let bad_tokens = @blood.parse_tokens(@blood.tokenize(bad_src))
  assert_eq(bad_tokens.errors, bad_parse.errors)
  assert_true(bad_tokens.errors.length() > 0)
}

///|
test "arrow types associate right and preserve a single tuple argument" {
  let file = @blood.parse(
    "fn apply(f: i32 -> u8 -> bool, g: ((i32, u8)) -> bool) {}",
  )
  assert_eq(file.errors, [])
  guard file.items[0].kind is FnItem(decl) else { fail("expected apply") }
  let i : @blood.TypeExpr = Named(["i32"], [])
  let u : @blood.TypeExpr = Named(["u8"], [])
  let b : @blood.TypeExpr = Named(["bool"], [])
  assert_eq(
    decl.params[0].ty,
    Some(FnType([i], Some(FnType([u], Some(b), [], [])), [], [])),
  )
  assert_eq(decl.params[1].ty, Some(FnType([Tuple([i, u])], Some(b), [], [])))
}

///|
test "an implicit trailing closure keeps existing call arguments and type arguments" {
  let (expr, errors) = @blood.parse_expr_str("apply<i32>(1) { 42 }")
  assert_eq(errors, [])
  guard expr is Call(Ident("apply", _), [ty], [arg, callback], _) else {
    fail("expected a call with two arguments")
  }
  assert_eq(ty, Named(["i32"], []))
  guard arg.value is IntLit("1", _) else {
    fail("expected the original argument")
  }
  guard callback.value is Closure([], None, BlockExpr(body), _) else {
    fail("expected a zero-argument closure")
  }
  assert_eq(body.stmts.length(), 1)
}

///|
test "a view prefix leaves the closure return arrow outside the parameter" {
  let (expr, errors) = @blood.parse_expr_str(
    "apply { x: view i32 -> i32 => x }",
  )
  assert_eq(errors, [])
  guard expr is Call(_, _, [arg], _) else { fail("expected apply") }
  guard arg.value is Closure([x], ret, _, _) else { fail("expected callback") }
  assert_eq(x.ty, Some(Named(["i32"], [])))
  assert_eq(ret, x.ty)
}

///|
test "generic Blood syntax used by official packages: typed for, is-struct patterns, continuations, function types" {
  let src =
    #|pub fn scan(opt: Option<u64>, cb: Event -> () from { cb }) -> u64 {
    #|  let mut n = 0
    #|  for i: u64 in 0..n { n = n + i }
    #|  if opt is .Some { v: k } { n = n + k }
    #|  if opt is .None { n = n + 1 }
    #|  if opt is .Keep | .Json { n = n + 2 }
    #|  let d = std.bytes.load_u64_le(data, 0)
    #|      ^ std.bytes.load_u64_le(data, 1)
    #|  let f: u8 = 1u8
    #|      | 2u8
    #|  if opt is
    #|      .Some(v)
    #|      && v > 0 {
    #|    n = n + v
    #|  }
    #|  n
    #|}
  let file = @blood.parse(src)
  assert_eq(file.errors, [])
  guard file.items is [item] else { fail("expected one function item") }
  guard item.kind is FnItem(decl) else { fail("expected a function item") }
  guard decl.params is [opt, cb] else {
    fail("expected two function parameters")
  }
  assert_eq(opt.ty, Some(Named(["Option"], [Named(["u64"], [])])))
  guard cb.ty is Some(FnType([Named(["Event"], [])], Some(Unit), [], [])) else {
    fail("expected Event -> () to parse as a function type")
  }
  let (for_expr, errors) = @blood.parse_expr_str("for i: u64 in 0..n { i }")
  assert_eq(errors, [])
  guard for_expr
    is ForExpr(_, Ident("i", _), RangeExpr(_, _, false, _), _, _, _) else {
    fail("expected a typed for loop with an identifier pattern")
  }
  let (xor_expr, errors) = @blood.parse_expr_str("a\n ^ b")
  assert_eq(errors, [])
  guard xor_expr is Binary("^", Ident("a", _), Ident("b", _), _) else {
    fail("expected a leading ^ continuation")
  }
  let (or_expr, errors) = @blood.parse_expr_str("a\n | b")
  assert_eq(errors, [])
  guard or_expr is Binary("|", Ident("a", _), Ident("b", _), _) else {
    fail("expected a leading | continuation")
  }
  let (is_nl, errors) = @blood.parse_expr_str("opt is\n .Some(v)")
  assert_eq(errors, [])
  guard is_nl
    is IsPattern(
      Ident("opt", _),
      Variant(["Some"], true, [Ident("v", false)], [], false),
      _,
    ) else {
    fail("expected a newline-continued is pattern")
  }
  // A zero-field variant followed by a block is an if-body, not a struct pattern.
  let (if_block, errors) = @blood.parse_expr_str(
    "if focus is .Keep | .Json { d.selected = .Some(.Open(child)) }",
  )
  assert_eq(errors, [])
  guard if_block is If(IsPattern(_, Or(_), _), _, None, _) else {
    fail("expected an if with an or-pattern condition and a then-block")
  }
  // A variant with named fields binds them before its then-block.
  let (if_bind, errors) = @blood.parse_expr_str(
    "if b is .Unsigned { v: bv } { av == bv } else { false }",
  )
  assert_eq(errors, [])
  guard if_bind
    is If(
      IsPattern(_, Variant(_, true, [], _, false), _),
      _,
      Some(BlockExpr(_)),
      _,
    ) else {
    fail("expected a struct-pattern binding in the if condition")
  }
  // Shorthand fields followed by a continuation operator are a struct pattern, not a then-block.
  let (if_short, errors) = @blood.parse_expr_str(
    "if opt is .Some { v } && v > 0 { 1 } else { 0 }",
  )
  assert_eq(errors, [])
  guard if_short
    is If(
      Binary("&&", IsPattern(_, Variant(_, true, [], fields, false), _), _, _),
      _,
      Some(_),
      _,
    ) else {
    fail("expected a shorthand struct pattern in a compound condition")
  }
  assert_eq(fields.length(), 1)
  assert_eq(fields[0].0, "v")
  // Match/catch arm patterns nested in an if/while condition stay unambiguous.
  let (match_if, errors) = @blood.parse_expr_str(
    "if (match v { .Foo { a } => a, .Bar => 0 }) > 0 { 1 } else { 0 }",
  )
  assert_eq(errors, [])
  guard match_if is If(Binary(">", Match(_, arms, _), _, _), _, Some(_), _) else {
    fail("expected a match expression inside an if condition")
  }
  assert_eq(arms.length(), 2)
  let while_match = @blood.parse(
    "fn f(v: u64) -> u64 { while (match v { .Foo { a } => a, .Bar => 0 }) > 0 { 1 } }",
  )
  assert_eq(while_match.errors, [])
  // if-let, while-let, and list comprehensions inside an outer condition stay unambiguous.
  let (if_let_cond, errors) = @blood.parse_expr_str(
    "if (if let .Foo { a } = v { a > 0 } else { false }) { true } else { false }",
  )
  assert_eq(errors, [])
  assert_true(if_let_cond is If(_, _, _, _))
  let (closure_if_let, errors) = @blood.parse_expr_str(
    "if xs.any(|x| if let .Foo { a } = x { a > 0 } else { false }) { true } else { false }",
  )
  assert_eq(errors, [])
  assert_true(closure_if_let is If(_, _, _, _))
  let (list_comp_cond, errors) = @blood.parse_expr_str(
    "if [a for .Foo { a } in xs].length() > 0 { true } else { false }",
  )
  assert_eq(errors, [])
  assert_true(list_comp_cond is If(_, _, _, _))
  // Mixed, rest, and array-nested struct patterns remain patterns in compound conditions.
  let (if_mixed, errors) = @blood.parse_expr_str(
    "if opt is .Some { v, k: kk } && v > 0 { 1 } else { 0 }",
  )
  assert_eq(errors, [])
  guard if_mixed
    is If(
      Binary(
        "&&",
        IsPattern(_, Variant(_, true, [], mixed_fields, false), _),
        _,
        _,
      ),
      _,
      Some(_),
      _,
    ) else {
    fail("expected a mixed struct pattern in a compound condition")
  }
  assert_eq(mixed_fields.length(), 2)
  let (if_rest, errors) = @blood.parse_expr_str(
    "if opt is .Some { v, .. } && v > 0 { 1 } else { 0 }",
  )
  assert_eq(errors, [])
  guard if_rest
    is If(
      Binary("&&", IsPattern(_, Variant(_, true, [], _, true), _), _, _),
      _,
      Some(_),
      _,
    ) else {
    fail("expected a rest struct pattern in a compound condition")
  }
  let (if_array, errors) = @blood.parse_expr_str(
    "if xs is [ .Foo { a } ] && a > 0 { 1 } else { 0 }",
  )
  assert_eq(errors, [])
  assert_true(
    if_array is If(Binary("&&", IsPattern(_, Array(_), _), _, _), _, Some(_), _),
  )
}

///|
test "an enclosing brace cannot turn a one-expression then block into fields" {
  let file = @blood.parse("fn f(x: T) { if x is .None { value } }")
  assert_eq(file.errors, [])
  let src =
    #|fn f(opt: Opt, u: ()) -> () {
    #|  if opt is .None { u }
    #|  while opt is .None { u }
    #|  g(if opt is .None { u })
    #|  if opt is .None { if opt is .None { u } }
    #|}
  let file2 = @blood.parse(src)
  assert_eq(file2.errors, [])
  let (if_block, errors) = @blood.parse_expr_str("if opt is .None { u }")
  assert_eq(errors, [])
  guard if_block
    is If(IsPattern(_, Variant(_, true, [], fields, false), _), _, None, _) else {
    fail("expected a variant condition with a then-block")
  }
  assert_eq(fields.length(), 0)
  let (in_call, errors) = @blood.parse_expr_str("g(if opt is .None { u })")
  assert_eq(errors, [])
  guard in_call is Call(_, _, _, _) else { fail("expected a call expression") }
}

///|
test "shorthand struct patterns in match guards bind before the arrow" {
  let src =
    #|fn f(opt: Opt) -> u64 {
    #|  match e {
    #|    .A if opt is .Some { v } => v
    #|    _ => 0
    #|  }
    #|}
  let file = @blood.parse(src)
  assert_eq(file.errors, [])
  let (expr, errors) = @blood.parse_expr_str(
    "match e { .A if opt is .Some { v } => v, _ => 0 }",
  )
  assert_eq(errors, [])
  guard expr is Match(_, arms, _) else { fail("expected a match expression") }
  assert_eq(arms.length(), 2)
  guard arms[0].guard_expr
    is Some(IsPattern(_, Variant(_, true, [], fields, false), _)) else {
    fail("expected a shorthand struct pattern in the match guard")
  }
  assert_eq(fields.length(), 1)
}

///|
test "arrow effects keep multiple callback arguments and closure result types" {
  let file = @blood.parse(
    "fn f(cb: (i32, u8) -> bool from { cb } needs { Log } fails { Bad }) {}",
  )
  assert_eq(file.errors, [])
  guard file.items[0].kind is FnItem(decl) else { fail("expected f") }
  guard decl.params[0].ty is Some(FnType([_, _], Some(_), [need], [err])) else {
    fail("expected a two-argument callback with both effects")
  }
  assert_eq(need, Named(["Log"], []))
  assert_eq(err, Named(["Bad"], []))
}
