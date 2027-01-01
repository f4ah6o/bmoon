///|
#derive(Eq, Debug)
pub(all) struct Span {
  start : Int32
  end : Int32
  line : Int32
  col : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum TokenKind {
  Ident(String)
  IntLit(String)
  FloatLit(String)
  StringLit(String)
  ByteStringLit(String)
  CharLit(String)
  LParen
  RParen
  LBrace
  RBrace
  LBracket
  RBracket
  Comma
  Colon
  ColonColon
  Semi
  Dot
  DotDot
  DotDotEq
  DotDotDot
  Arrow
  FatArrow
  Eq
  EqEq
  BangEq
  Bang
  Lt
  Le
  Gt
  Ge
  Shl
  Shr
  ShlEq
  ShrEq
  Plus
  PlusEq
  Minus
  MinusEq
  Star
  StarEq
  Slash
  SlashEq
  Percent
  PercentEq
  Amp
  AmpAmp
  AmpEq
  Pipe
  PipePipe
  PipeEq
  Caret
  CaretEq
  Tilde
  Question
  QuestionQuestion
  At
  Hash
  Dollar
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
