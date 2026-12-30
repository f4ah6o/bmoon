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
