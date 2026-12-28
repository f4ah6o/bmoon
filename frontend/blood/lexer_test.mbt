///|
test "tokenize basic function signature" {
  let src = "fn add(a: i32, b: i32) -> i32 { a + b }"
  let toks = @blood.tokenize(src)
  assert_eq(toks[0].kind, Ident("fn"))
  assert_eq(toks[1].kind, Ident("add"))
  assert_eq(toks[2].kind, LParen)
  assert_eq(toks[toks.length() - 1].kind, Eof)
}
