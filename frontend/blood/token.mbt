///|
#derive(Eq, Debug)
pub(all) struct Span {
  start : Int
  end : Int
  line : Int
  col : Int
}

///|
#derive(Eq, Debug)
pub(all) enum TokenKind {
  Ident(String)
  IntLit(String)
  FloatLit(String)
  StringLit(String)
  LParen
  RParen
  LBrace
  RBrace
  LBracket
  RBracket
  Comma
  Colon
  Semi
  Dot
  Arrow
  FatArrow
  Eq
  EqEq
  BangEq
  Lt
  Le
  Gt
  Ge
  Plus
  Minus
  Star
  Slash
  Percent
  Question
  QuestionQuestion
  At
  Newline
  Eof
  Unknown(String)
}

///|
#derive(Eq, Debug)
pub(all) struct Token {
  kind : TokenKind
  span : Span
}
