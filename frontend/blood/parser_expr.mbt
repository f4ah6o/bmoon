///|
fn starts_with_upper(s : String) -> Bool {
  for ch in s {
    return ch >= 'A' && ch <= 'Z'
  }
  false
}

///|
fn Parser::peek_at(self : Parser, offset : Int) -> Token {
  let idx = self.pos + offset
  if idx >= 0 && idx < self.tokens.length() {
    self.tokens[idx]
  } else {
    self.tokens[self.tokens.length() - 1]
  }
}

///|
fn Parser::parse_block(self : Parser) -> Block {
  self.skip_newlines()
  let open_tok = self.peek()
  if open_tok.kind != LBrace {
    self.push_error("expected '{' to start block", open_tok.span)
    return { stmts: [], span: open_tok.span }
  }
  let _ = self.advance()
  // Patterns inside a block are never ambiguous with the enclosing if/while then-block.
  let saved_cond_ctx = self.cond_ctx
  self.cond_ctx = 0
  let stmts : Array[Stmt] = []
  while true {
    self.skip_newlines_and_semis()
    if self.peek().kind == RBrace {
      let _ = self.advance()
      break
    }
    if self.peek().kind == Eof {
      self.push_error("unclosed block '{'", open_tok.span)
      break
    }
    let before = self.pos
    stmts.push(self.parse_stmt())
    if self.pos == before {
      self.push_error("unexpected token in block", self.peek().span)
      let _ = self.advance()
    }
  }
  self.cond_ctx = saved_cond_ctx
  { stmts, span: open_tok.span }
}

///|
fn Parser::is_stmt_terminator(self : Parser) -> Bool {
  match self.peek().kind {
    Eof | Newline | Semi | RBrace | RParen | RBracket | Comma => true
    _ => false
  }
}

///|
fn Parser::parse_stmt(self : Parser) -> Stmt {
  let start_span = self.peek().span
  // Handle statement-level attributes like @overflow(wrap)
  if self.peek().kind == At {
    let attrs = self.parse_attributes()
    self.skip_newlines()
    match self.peek().kind {
      Ident("pub")
      | Ident("priv")
      | Ident("struct")
      | Ident("enum")
      | Ident("const")
      | Ident("static")
      | Ident("type")
      | Ident("use")
      | Ident("fn") =>
        match self.parse_item_with_attrs(attrs) {
          Some(item) => return ItemStmt(item)
          None => ()
        }
      _ => ()
    }
  }
  match self.peek().kind {
    Ident("let") => {
      let _ = self.advance()
      let is_mut = if self.peek().kind == Ident("mut") {
        let _ = self.advance()
        true
      } else {
        false
      }
      let pat = self.parse_pattern_unambiguous()
      let ty : TypeExpr? = if self.peek().kind == Colon {
        let _ = self.advance()
        Some(self.parse_type())
      } else {
        None
      }
      let init : Expr? = if self.peek().kind == Eq {
        let _ = self.advance()
        self.skip_newlines()
        Some(self.parse_expr(true))
      } else {
        None
      }
      let else_block : Block? = if self.peek().kind == Ident("else") {
        let _ = self.advance()
        Some(self.parse_block())
      } else {
        None
      }
      if self.peek().kind == Semi {
        let _ = self.advance()
      }
      Let(pat, is_mut, ty, init, else_block, start_span)
    }
    Ident("defer") => {
      let _ = self.advance()
      let body = self.parse_expr(true)
      if self.peek().kind == Semi {
        let _ = self.advance()
      }
      Defer(body, start_span)
    }
    Ident("return") => {
      let _ = self.advance()
      let val : Expr? = if self.is_stmt_terminator() {
        None
      } else {
        Some(self.parse_expr(true))
      }
      if self.peek().kind == Semi {
        let _ = self.advance()
      }
      Return(val, start_span)
    }
    Ident("break") => {
      let _ = self.advance()
      let val : Expr? = if self.is_stmt_terminator() {
        None
      } else {
        Some(self.parse_expr(true))
      }
      if self.peek().kind == Semi {
        let _ = self.advance()
      }
      Break(None, val, start_span)
    }
    Ident("continue") => {
      let _ = self.advance()
      let args = self.parse_continue_args()
      if self.peek().kind == Semi {
        let _ = self.advance()
      }
      Continue(None, args, start_span)
    }
    Ident("while") => self.parse_while_stmt(None, start_span)
    Ident("for") => self.parse_for_stmt(None, start_span)
    Ident("loop") => {
      let _ = self.advance()
      let bindings = self.parse_loop_bindings()
      let body = self.parse_block()
      Loop(None, bindings, body, start_span)
    }
    Ident("const")
    | Ident("static")
    | Ident("struct")
    | Ident("enum")
    | Ident("type")
    | Ident("use") =>
      match self.parse_item_with_attrs([]) {
        Some(item) => ItemStmt(item)
        None => ExprStmt(Tuple([], start_span), false, start_span)
      }
    Ident("fn") =>
      // Local named function vs closure expression `fn(...) { ... }`
      match self.peek_at(1).kind {
        Ident(_) =>
          match self.parse_item_with_attrs([]) {
            Some(item) => ItemStmt(item)
            None => ExprStmt(Tuple([], start_span), false, start_span)
          }
        _ => {
          let expr = self.parse_expr(true)
          let has_semi = if self.peek().kind == Semi {
            let _ = self.advance()
            true
          } else {
            false
          }
          ExprStmt(expr, has_semi, start_span)
        }
      }
    _ => {
      let expr = self.parse_expr(true)
      let has_semi = if self.peek().kind == Semi {
        let _ = self.advance()
        true
      } else {
        false
      }
      ExprStmt(expr, has_semi, start_span)
    }
  }
}

///|
fn Parser::parse_while_stmt(
  self : Parser,
  label : String?,
  start_span : Span,
) -> Stmt {
  let _ = self.advance() // consume `while`
  if self.peek().kind == Ident("let") {
    let _ = self.advance()
    let pat = self.parse_pattern_unambiguous()
    if self.peek().kind == Eq {
      let _ = self.advance()
    } else {
      self.push_error("expected '=' in while-let", self.peek().span)
    }
    let expr = self.parse_expr(false)
    let body = self.parse_block()
    WhileLet(label, pat, expr, body, start_span)
  } else {
    self.cond_ctx = self.cond_ctx + 1
    let cond = self.parse_expr(false)
    self.cond_ctx = self.cond_ctx - 1
    let body = self.parse_block()
    While(label, cond, body, start_span)
  }
}

///|
fn Parser::parse_for_stmt(
  self : Parser,
  label : String?,
  start_span : Span,
) -> Stmt {
  let _ = self.advance() // consume `for`
  let pat = self.parse_pattern_unambiguous()
  // Blood allows an explicit loop-variable type (`for i: u64 in 0..n`).
  // The type is only an annotation for the reference compiler; bmoon infers it.
  if self.peek().kind == Colon {
    let _ = self.advance()
    let _ = self.parse_type()
  }
  if self.peek().kind == Ident("in") {
    let _ = self.advance()
  } else {
    self.push_error("expected 'in' in for loop", self.peek().span)
  }
  let iter = self.parse_expr(false)
  let body = self.parse_block()
  For(label, pat, iter, body, start_span)
}

///|
fn Parser::parse_pattern(self : Parser) -> Pattern {
  self.parse_pattern_with_opts(true)
}

///|
/// Parse a pattern in a context where `{ ... }` cannot be a then-block.
fn Parser::parse_pattern_unambiguous(self : Parser) -> Pattern {
  let saved = self.cond_ctx
  self.cond_ctx = 0
  let pat = self.parse_pattern()
  self.cond_ctx = saved
  pat
}

///|
fn Parser::parse_pattern_with_opts(
  self : Parser,
  allow_struct_pat : Bool,
) -> Pattern {
  let first = self.parse_single_pattern(allow_struct_pat)
  if self.peek().kind != Pipe {
    return first
  }
  let alts : Array[Pattern] = [first]
  while self.peek().kind == Pipe {
    let _ = self.advance()
    self.skip_newlines()
    alts.push(self.parse_single_pattern(allow_struct_pat))
  }
  Or(alts)
}

///|
fn Parser::parse_single_pattern(
  self : Parser,
  allow_struct_pat : Bool,
) -> Pattern {
  self.skip_newlines()
  let tok = self.peek()
  match tok.kind {
    Ident("_") => {
      let _ = self.advance()
      Wildcard
    }
    DotDot | DotDotDot => {
      let _ = self.advance()
      Rest
    }
    Ident("mut") => {
      let _ = self.advance()
      match self.peek().kind {
        Ident(name) => {
          let _ = self.advance()
          Ident(name, true)
        }
        _ => {
          self.push_error("expected identifier after 'mut' in pattern", self.peek().span)
          Wildcard
        }
      }
    }
    Ident("true") => {
      let _ = self.advance()
      Literal(BoolLit(true, tok.span))
    }
    Ident("false") => {
      let _ = self.advance()
      Literal(BoolLit(false, tok.span))
    }
    Dot => {
      let _ = self.advance()
      let name = match self.peek().kind {
        Ident(n) => {
          let _ = self.advance()
          n
        }
        _ => {
          self.push_error("expected variant name after '.' in pattern", self.peek().span)
          "<err>"
        }
      }
      self.parse_variant_pattern_tail([name], true, allow_struct_pat)
    }
    LParen => {
      let open_tok = self.advance()
      let elems : Array[Pattern] = []
      while true {
        self.skip_newlines()
        if self.peek().kind == RParen {
          let _ = self.advance()
          break
        }
        if self.peek().kind == Eof {
          self.push_error("unclosed '(' in pattern", open_tok.span)
          break
        }
        elems.push(self.parse_pattern_unambiguous())
        self.skip_newlines()
        if self.peek().kind == Comma {
          let _ = self.advance()
        } else if self.peek().kind == RParen {
          let _ = self.advance()
          break
        } else {
          self.push_error("expected ',' or ')' in tuple pattern", self.peek().span)
          break
        }
      }
      Tuple(elems)
    }
    LBracket => {
      let open_tok = self.advance()
      let elems : Array[Pattern] = []
      while true {
        self.skip_newlines()
        if self.peek().kind == RBracket {
          let _ = self.advance()
          break
        }
        if self.peek().kind == Eof {
          self.push_error("unclosed '[' in pattern", open_tok.span)
          break
        }
        elems.push(self.parse_pattern_unambiguous())
        self.skip_newlines()
        if self.peek().kind == Comma {
          let _ = self.advance()
        } else if self.peek().kind == RBracket {
          let _ = self.advance()
          break
        } else {
          self.push_error("expected ',' or ']' in array pattern", self.peek().span)
          break
        }
      }
      Array(elems)
    }
    Minus => {
      let _ = self.advance()
      let inner = self.parse_pat_literal()
      let lit = Unary("-", inner, tok.span)
      self.maybe_parse_range_pattern(lit)
    }
    IntLit(_) | FloatLit(_) | StringLit(_) | ByteStringLit(_) | CharLit(_) => {
      let lit = self.parse_pat_literal()
      self.maybe_parse_range_pattern(lit)
    }
    Ident(_) => {
      let path = self.parse_dotted_path()
      if self.peek().kind == LParen ||
        (allow_struct_pat && self.peek().kind == LBrace) {
        self.parse_variant_pattern_tail(path, false, allow_struct_pat)
      } else if self.peek().kind == DotDot || self.peek().kind == DotDotEq {
        let mut expr : Expr = Ident(path[0], tok.span)
        for i = 1; i < path.length(); i = i + 1 {
          expr = Field(expr, path[i], tok.span)
        }
        self.maybe_parse_range_pattern(expr)
      } else if path.length() == 1 {
        Ident(path[0], false)
      } else {
        Variant(path, false, [], [], false)
      }
    }
    _ => {
      self.push_error("unexpected token in pattern", tok.span)
      let _ = self.advance()
      Wildcard
    }
  }
}

///|
fn Parser::parse_pat_literal(self : Parser) -> Expr {
  let tok = self.advance()
  match tok.kind {
    IntLit(s) => IntLit(s, tok.span)
    FloatLit(s) => FloatLit(s, tok.span)
    StringLit(s) => StringLit(s, tok.span)
    ByteStringLit(s) => ByteStringLit(s, tok.span)
    CharLit(s) => CharLit(s, tok.span)
    Ident(s) => Ident(s, tok.span)
    _ => IntLit("0", tok.span)
  }
}

///|
fn Parser::maybe_parse_range_pattern(self : Parser, start : Expr) -> Pattern {
  if self.peek().kind == DotDot || self.peek().kind == DotDotEq {
    let inclusive = self.peek().kind == DotDotEq
    let _ = self.advance()
    let end_expr : Expr = if self.peek().kind == Minus {
      let m = self.advance()
      Unary("-", self.parse_pat_literal(), m.span)
    } else {
      self.parse_pat_literal()
    }
    Range(Some(start), Some(end_expr), inclusive)
  } else {
    Literal(start)
  }
}

///|
fn Parser::parse_variant_pattern_tail(
  self : Parser,
  path : Array[String],
  shorthand : Bool,
  allow_struct_pat : Bool,
) -> Pattern {
  let args : Array[Pattern] = []
  let fields : Array[(String, Pattern)] = []
  let mut has_rest = false
  if self.peek().kind == LParen {
    let open_tok = self.advance()
    while true {
      self.skip_newlines()
      if self.peek().kind == RParen {
        let _ = self.advance()
        break
      }
      if self.peek().kind == Eof {
        self.push_error("unclosed '(' in variant pattern", open_tok.span)
        break
      }
      args.push(self.parse_pattern_unambiguous())
      self.skip_newlines()
      if self.peek().kind == Comma {
        let _ = self.advance()
      } else if self.peek().kind == RParen {
        let _ = self.advance()
        break
      } else {
        self.push_error("expected ',' or ')' in variant pattern", self.peek().span)
        break
      }
    }
  } else if allow_struct_pat && self.peek().kind == LBrace && self.brace_is_struct_pattern() {
    let open_tok = self.advance()
    while true {
      self.skip_newlines()
      if self.peek().kind == RBrace {
        let _ = self.advance()
        break
      }
      if self.peek().kind == Eof {
        self.push_error("unclosed '{' in struct pattern", open_tok.span)
        break
      }
      if self.peek().kind == DotDot || self.peek().kind == DotDotDot {
        let _ = self.advance()
        has_rest = true
        self.skip_newlines()
        if self.peek().kind == Comma {
          let _ = self.advance()
        }
        continue
      }
      let is_mut = if self.peek().kind == Ident("mut") {
        let _ = self.advance()
        true
      } else {
        false
      }
      let fname = match self.peek().kind {
        Ident(n) => {
          let _ = self.advance()
          n
        }
        _ => {
          self.push_error("expected field name in struct pattern", self.peek().span)
          let _ = self.advance()
          "<err>"
        }
      }
      let fpat = if self.peek().kind == Colon {
        let _ = self.advance()
        self.parse_pattern_unambiguous()
      } else {
        Ident(fname, is_mut)
      }
      fields.push((fname, fpat))
      self.skip_newlines()
      if self.peek().kind == Comma {
        let _ = self.advance()
      } else if self.peek().kind == RBrace {
        let _ = self.advance()
        break
      } else {
        self.push_error("expected ',' or '}' in struct pattern", self.peek().span)
        break
      }
    }
  }
  Variant(path, shorthand, args, fields, has_rest)
}

///|
/// Decide whether a `{ ... }` following a variant pattern is a struct pattern
/// or the then-block of an `if`/`while` condition. In a condition context, a
/// brace group is a struct pattern only when it is clearly one (`..`), contains
/// field bindings (`name: pat`), or is followed by another block.
fn Parser::brace_is_struct_pattern(self : Parser) -> Bool {
  if self.cond_ctx == 0 {
    return true
  }
  let start = self.pos
  let mut first = start + 1
  while first < self.tokens.length() && self.tokens[first].kind == Newline {
    first = first + 1
  }
  if first >= self.tokens.length() {
    return false
  }
  let mut first_idx = first
  let mut is_field_binding = false
  match self.tokens[first_idx].kind {
    DotDot | DotDotDot => return true
    Ident(name) => {
      match name {
        "let"
        | "if"
        | "for"
        | "while"
        | "match"
        | "return"
        | "break"
        | "continue"
        | "defer"
        | "try"
        | "pub"
        | "fn"
        | "const"
        | "static"
        | "struct"
        | "enum"
        | "type"
        | "use" => return self.brace_followed_by_block(start)
        _ => ()
      }
      if name == "mut" && first_idx + 1 < self.tokens.length() {
        first_idx = first_idx + 1
      }
      if first_idx + 1 < self.tokens.length() &&
        self.tokens[first_idx + 1].kind == Colon {
        is_field_binding = true
      }
    }
    _ => ()
  }
  if is_field_binding {
    return true
  }
  let end = self.brace_end_index(start)
  if self.brace_followed_by_block(start) {
    return true
  }
  let kind = self.brace_field_list_kind(start, end)
  if kind == 2 {
    return true
  }
  kind == 1 && self.brace_followed_by_continuation(end)
}

///|
/// Returns 0 if the brace is not a field list, 1 for shorthand-only fields, and
/// 2 when a field binds a sub-pattern or uses `..`.
fn Parser::brace_field_list_kind(self : Parser, start : Int, end : Int) -> Int {
  let mut idx = start + 1
  let mut saw = false
  let mut has_binding = false
  let mut expect_field = true
  while idx < end {
    match self.tokens[idx].kind {
      Newline => ()
      Comma =>
        if expect_field {
          return 0
        } else {
          expect_field = true
        }
      DotDot | DotDotDot =>
        if !expect_field {
          return 0
        } else {
          saw = true
          has_binding = true
          expect_field = false
        }
      Ident("mut") =>
        if !expect_field {
          return 0
        }
      Ident(_) =>
        if expect_field {
          saw = true
          expect_field = false
          idx = idx + 1
          if idx < end && self.tokens[idx].kind == Colon {
            has_binding = true
            let mut depth = 0
            idx = idx + 1
            while idx < end {
              match self.tokens[idx].kind {
                LParen | LBracket | LBrace => depth = depth + 1
                RParen | RBracket | RBrace => if depth > 0 { depth = depth - 1 }
                Comma => if depth == 0 { break }
                _ => ()
              }
              idx = idx + 1
            }
            continue
          }
          continue
        } else {
          return 0
        }
      _ => return 0
    }
    idx = idx + 1
  }
  if !saw {
    return 0
  }
  if has_binding {
    2
  } else {
    1
  }
}

///|
fn Parser::brace_end_index(self : Parser, start : Int) -> Int {
  let mut idx = start + 1
  let mut depth = 1
  while idx < self.tokens.length() && depth > 0 {
    match self.tokens[idx].kind {
      LBrace => depth = depth + 1
      RBrace => depth = depth - 1
      Eof => depth = 0
      _ => ()
    }
    if depth > 0 {
      idx = idx + 1
    }
  }
  idx
}

///|
fn Parser::brace_followed_by_block(self : Parser, start : Int) -> Bool {
  let end = self.brace_end_index(start)
  let mut after = end + 1
  while after < self.tokens.length() && self.tokens[after].kind == Newline {
    after = after + 1
  }
  after < self.tokens.length() && self.tokens[after].kind == LBrace
}

///|
fn Parser::brace_followed_by_continuation(self : Parser, end : Int) -> Bool {
  let mut after = end + 1
  while after < self.tokens.length() && self.tokens[after].kind == Newline {
    after = after + 1
  }
  if after >= self.tokens.length() {
    return false
  }
  match self.tokens[after].kind {
    AmpAmp
    | PipePipe
    | QuestionQuestion
    | RParen
    | Comma
    | Eq
    | FatArrow
    | EqEq
    | BangEq
    | Lt
    | Le
    | Gt
    | Ge
    | Plus
    | Minus
    | Star
    | Slash
    | Percent
    | Amp
    | Pipe
    | Caret
    | Shl
    | Shr
    | RBracket
    | RBrace
    | Ident("if")
    | Ident("in") => true
    _ => false
  }
}

///|
fn Parser::parse_expr(self : Parser, allow_struct_lit : Bool) -> Expr {
  self.parse_assign_expr(allow_struct_lit)
}

///|
fn is_assign_op(kind : TokenKind) -> String? {
  match kind {
    Eq => Some("=")
    PlusEq => Some("+=")
    MinusEq => Some("-=")
    StarEq => Some("*=")
    SlashEq => Some("/=")
    PercentEq => Some("%=")
    AmpEq => Some("&=")
    PipeEq => Some("|=")
    CaretEq => Some("^=")
    ShlEq => Some("<<=")
    ShrEq => Some(">>=")
    _ => None
  }
}

///|
fn Parser::parse_assign_expr(self : Parser, allow_struct_lit : Bool) -> Expr {
  let left = self.parse_range_expr(allow_struct_lit)
  match is_assign_op(self.peek().kind) {
    Some(op) => {
      let op_tok = self.advance()
      self.skip_newlines()
      let right = self.parse_assign_expr(allow_struct_lit)
      Binary(op, left, right, op_tok.span)
    }
    None => left
  }
}

///|
fn Parser::parse_range_expr(self : Parser, allow_struct_lit : Bool) -> Expr {
  if self.peek().kind == DotDot || self.peek().kind == DotDotEq {
    let tok = self.advance()
    let inclusive = tok.kind == DotDotEq
    let end_expr : Expr? = match self.peek().kind {
      Eof | Newline | Semi | RBrace | RParen | RBracket | Comma | LBrace => None
      _ => Some(self.parse_binary_expr(1, allow_struct_lit))
    }
    return RangeExpr(None, end_expr, inclusive, tok.span)
  }
  let left = self.parse_binary_expr(1, allow_struct_lit)
  if self.peek().kind == DotDot || self.peek().kind == DotDotEq {
    let tok = self.advance()
    let inclusive = tok.kind == DotDotEq
    let end_expr : Expr? = match self.peek().kind {
      Eof | Newline | Semi | RBrace | RParen | RBracket | Comma | LBrace => None
      _ => Some(self.parse_binary_expr(1, allow_struct_lit))
    }
    RangeExpr(Some(left), end_expr, inclusive, tok.span)
  } else {
    left
  }
}

///|
fn binary_prec(kind : TokenKind) -> (Int, String)? {
  match kind {
    QuestionQuestion => Some((1, "??"))
    PipePipe => Some((2, "||"))
    AmpAmp => Some((3, "&&"))
    EqEq => Some((4, "=="))
    BangEq => Some((4, "!="))
    Lt => Some((4, "<"))
    Le => Some((4, "<="))
    Gt => Some((4, ">"))
    Ge => Some((4, ">="))
    Pipe => Some((5, "|"))
    Caret => Some((6, "^"))
    Amp => Some((7, "&"))
    Shl => Some((8, "<<"))
    Shr => Some((8, ">>"))
    Plus => Some((9, "+"))
    Minus => Some((9, "-"))
    Star => Some((10, "*"))
    Slash => Some((10, "/"))
    Percent => Some((10, "%"))
    _ => None
  }
}

///|
fn Parser::can_continue_across_newline(self : Parser) -> Bool {
  let mut idx = self.pos
  while idx < self.tokens.length() && self.tokens[idx].kind == Newline {
    idx = idx + 1
  }
  if idx >= self.tokens.length() {
    return false
  }
  match self.tokens[idx].kind {
    QuestionQuestion | PipePipe | AmpAmp | Question | Plus | Pipe | Caret => true
    Ident("is") => true
    Dot =>
      // Only continue method chains like `\n .foo()`, never shorthand `.Variant`
      if idx + 1 < self.tokens.length() {
        match self.tokens[idx + 1].kind {
          Ident(name) => !starts_with_upper(name)
          _ => false
        }
      } else {
        false
      }
    _ => false
  }
}

///|
fn Parser::parse_binary_expr(
  self : Parser,
  min_prec : Int,
  allow_struct_lit : Bool,
) -> Expr {
  let mut left = self.parse_unary_expr(allow_struct_lit)
  while true {
    // Allow `as Type` cast at highest binary precedence
    if self.peek().kind == Ident("as") && min_prec <= 11 {
      let as_tok = self.advance()
      let ty = self.parse_type()
      left = Cast(left, ty, as_tok.span)
      continue
    }
    // Allow `expr is Pattern` at comparison precedence (4)
    if self.peek().kind == Ident("is") && min_prec <= 4 {
      let is_tok = self.advance()
      let pat = self.parse_pattern_with_opts(true)
      left = IsPattern(left, pat, is_tok.span)
      continue
    }
    // Allow postfix `expr catch { ... }` at coalesce precedence (1)
    if self.peek().kind == Ident("catch") && min_prec <= 1 {
      let c_tok = self.peek()
      let catches = self.parse_catch_clauses()
      left = CatchExpr(left, catches, c_tok.span)
      continue
    }
    // Check if an operator continues across a newline (e.g. `\n && b`, `\n ?? b`)
    let mut skipped_nl = false
    let saved_pos = self.pos
    if self.peek().kind == Newline {
      if self.can_continue_across_newline() {
        self.skip_newlines()
        skipped_nl = true
      }
    }
    if self.peek().kind == Dot || self.peek().kind == Question {
      // Continuation of postfix expression across newline (e.g. `foo\n .bar()`)
      left = self.parse_postfix_tail(left, allow_struct_lit)
      continue
    }
    if skipped_nl {
      match self.peek().kind {
        Ident("is") | Ident("as") | Ident("catch") => continue
        _ => ()
      }
    }
    match binary_prec(self.peek().kind) {
      Some((prec, op)) => {
        if prec < min_prec {
          if skipped_nl {
            self.pos = saved_pos
          }
          break
        }
        let op_tok = self.advance()
        self.skip_newlines()
        let right = self.parse_binary_expr(prec + 1, allow_struct_lit)
        left = Binary(op, left, right, op_tok.span)
      }
      None => {
        if skipped_nl {
          self.pos = saved_pos
        }
        break
      }
    }
  }
  left
}

///|
fn Parser::parse_unary_expr(self : Parser, allow_struct_lit : Bool) -> Expr {
  let tok = self.peek()
  match tok.kind {
    Bang => {
      let _ = self.advance()
      Unary("!", self.parse_unary_expr(allow_struct_lit), tok.span)
    }
    Minus => {
      let _ = self.advance()
      Unary("-", self.parse_unary_expr(allow_struct_lit), tok.span)
    }
    Tilde => {
      let _ = self.advance()
      Unary("~", self.parse_unary_expr(allow_struct_lit), tok.span)
    }
    Star => {
      let _ = self.advance()
      Unary("*", self.parse_unary_expr(allow_struct_lit), tok.span)
    }
    Amp => {
      let _ = self.advance()
      if self.peek().kind == Ident("mut") {
        let _ = self.advance()
        Unary("&mut", self.parse_unary_expr(allow_struct_lit), tok.span)
      } else {
        Unary("&", self.parse_unary_expr(allow_struct_lit), tok.span)
      }
    }
    Ident("mut") => {
      let _ = self.advance()
      Unary("mut", self.parse_unary_expr(allow_struct_lit), tok.span)
    }
    Ident("move") => {
      let _ = self.advance()
      Unary("move", self.parse_unary_expr(allow_struct_lit), tok.span)
    }
    Ident("await") => {
      let _ = self.advance()
      Unary("await", self.parse_unary_expr(allow_struct_lit), tok.span)
    }
    Ident("try") =>
      // `try { ... } catch ...` vs inline `try expr`
      if self.peek_after_newlines_from(self.pos + 1).kind == LBrace {
        self.parse_postfix_expr(allow_struct_lit)
      } else {
        let _ = self.advance()
        Unary("try", self.parse_unary_expr(allow_struct_lit), tok.span)
      }
    _ => self.parse_postfix_expr(allow_struct_lit)
  }
}

///|
fn Parser::peek_after_newlines_from(self : Parser, start : Int) -> Token {
  let mut idx = start
  while idx < self.tokens.length() && self.tokens[idx].kind == Newline {
    idx = idx + 1
  }
  if idx < self.tokens.length() {
    self.tokens[idx]
  } else {
    self.tokens[self.tokens.length() - 1]
  }
}

///|
fn Parser::parse_postfix_expr(self : Parser, allow_struct_lit : Bool) -> Expr {
  let base = self.parse_primary_expr(allow_struct_lit)
  self.parse_postfix_tail(base, allow_struct_lit)
}

///|
fn expr_to_path(e : Expr) -> (Array[String], Bool)? {
  match e {
    Ident(name, _) => Some(([name], false))
    ShorthandVariant(name, _) => Some(([name], true))
    Field(recv, name, _) =>
      match expr_to_path(recv) {
        Some((parts, shorthand)) => {
          parts.push(name)
          Some((parts, shorthand))
        }
        None => None
      }
    _ => None
  }
}

///|
fn Parser::looks_like_struct_lit_body(self : Parser) -> Bool {
  if self.peek().kind != LBrace {
    return false
  }
  let mut idx = self.pos + 1
  while idx < self.tokens.length() && self.tokens[idx].kind == Newline {
    idx = idx + 1
  }
  if idx >= self.tokens.length() {
    return false
  }
  match self.tokens[idx].kind {
    RBrace | DotDot | DotDotDot => true
    Ident(_) => {
      let next_idx = idx + 1
      if next_idx < self.tokens.length() {
        match self.tokens[next_idx].kind {
          Colon | Comma | RBrace => true
          _ => false
        }
      } else {
        false
      }
    }
    _ => false
  }
}

///|
fn Parser::parse_struct_lit_body(
  self : Parser,
  path : Array[String],
  shorthand : Bool,
  span : Span,
) -> Expr {
  let open_tok = self.advance() // consume `{`
  let fields : Array[StructFieldInit] = []
  let mut spread : Expr? = None
  while true {
    self.skip_newlines()
    if self.peek().kind == RBrace {
      let _ = self.advance()
      break
    }
    if self.peek().kind == Eof {
      self.push_error("unclosed struct literal '{'", open_tok.span)
      break
    }
    if self.peek().kind == DotDot || self.peek().kind == DotDotDot {
      let _ = self.advance()
      spread = Some(self.parse_expr(true))
      self.skip_newlines()
      if self.peek().kind == Comma {
        let _ = self.advance()
      }
      continue
    }
    let f_span = self.peek().span
    let fname = match self.peek().kind {
      Ident(n) => {
        let _ = self.advance()
        n
      }
      _ => {
        self.push_error("expected field name in struct literal", self.peek().span)
        let _ = self.advance()
        "<err>"
      }
    }
    let val : Expr? = if self.peek().kind == Colon {
      let _ = self.advance()
      self.skip_newlines()
      Some(self.parse_expr(true))
    } else {
      None
    }
    fields.push({ name: fname, value: val, span: f_span })
    self.skip_newlines()
    if self.peek().kind == Comma {
      let _ = self.advance()
    } else if self.peek().kind == RBrace {
      let _ = self.advance()
      break
    } else {
      continue
    }
  }
  StructLit(path, shorthand, fields, spread, span)
}

///|
fn Parser::parse_call_args(self : Parser) -> Array[CallArg] {
  let args : Array[CallArg] = []
  let open_tok = self.advance() // consume `(`
  while true {
    self.skip_newlines()
    if self.peek().kind == RParen {
      let _ = self.advance()
      break
    }
    if self.peek().kind == Eof {
      self.push_error("unclosed call argument list '('", open_tok.span)
      break
    }
    let a_span = self.peek().span
    let mut is_mut = false
    let mut is_move = false
    let mut label : String? = None
    // Check named argument `name: expr`
    let saved = self.pos
    match self.peek().kind {
      Ident(n) =>
        if n != "mut" && n != "move" && self.peek_at(1).kind == Colon {
          label = Some(n)
          let _ = self.advance()
          let _ = self.advance()
        }
      _ => ()
    }
    let _ = saved
    while true {
      match self.peek().kind {
        Ident("mut") => {
          is_mut = true
          let _ = self.advance()
        }
        Ident("move") => {
          is_move = true
          let _ = self.advance()
        }
        _ => break
      }
    }
    let value = self.parse_expr(true)
    args.push({ is_mut, is_move, label, value, span: a_span })
    self.skip_newlines()
    if self.peek().kind == Comma {
      let _ = self.advance()
    } else if self.peek().kind == RParen {
      let _ = self.advance()
      break
    } else {
      self.push_error("expected ',' or ')' in call arguments", self.peek().span)
      break
    }
  }
  args
}

///|
fn Parser::looks_like_trailing_closure(self : Parser) -> Bool {
  if self.peek().kind != LBrace {
    return false
  }
  let mut idx = self.pos + 1
  while idx < self.tokens.length() && self.tokens[idx].kind == Newline {
    idx = idx + 1
  }
  if idx >= self.tokens.length() {
    return false
  }
  // Check for `{ => ... }`
  if self.tokens[idx].kind == FatArrow {
    return true
  }
  // Check for `{ (a: T, b: U) [-> Ret] => ... }`
  if self.tokens[idx].kind == LParen {
    idx = idx + 1
    let mut depth = 1
    while idx < self.tokens.length() && depth > 0 {
      match self.tokens[idx].kind {
        LParen => depth = depth + 1
        RParen => depth = depth - 1
        Eof => return false
        _ => ()
      }
      idx = idx + 1
    }
    if depth != 0 {
      return false
    }
    while idx < self.tokens.length() && self.tokens[idx].kind == Newline {
      idx = idx + 1
    }
    if idx < self.tokens.length() && self.tokens[idx].kind == Arrow {
      idx = idx + 1
      let mut tdepth = 0
      while idx < self.tokens.length() {
        match self.tokens[idx].kind {
          LParen | LBracket | Lt => tdepth = tdepth + 1
          RParen | RBracket | Gt =>
            if tdepth > 0 {
              tdepth = tdepth - 1
            }
          Shr =>
            if tdepth >= 2 {
              tdepth = tdepth - 2
            } else {
              tdepth = 0
            }
          FatArrow =>
            if tdepth == 0 {
              return true
            }
          RBrace | Newline | Semi | Eof => return false
          _ => ()
        }
        idx = idx + 1
      }
      return false
    }
    return idx < self.tokens.length() && self.tokens[idx].kind == FatArrow
  }
  // Check for `{ [move|mut] param (, [move|mut] param)* [-> Ret] => ... }`
  while idx < self.tokens.length() {
    while idx < self.tokens.length() {
      match self.tokens[idx].kind {
        Ident("move") | Ident("mut") | Ident("own") => idx = idx + 1
        _ => break
      }
    }
    if idx >= self.tokens.length() {
      return false
    }
    match self.tokens[idx].kind {
      Ident(_) => {
        idx = idx + 1
        if idx < self.tokens.length() && self.tokens[idx].kind == Colon {
          // Optional type annotation on closure param: skip until `,`, `->`, or `=>`
          idx = idx + 1
          let mut depth = 0
          while idx < self.tokens.length() {
            match self.tokens[idx].kind {
              LParen | LBracket | Lt => depth = depth + 1
              RParen | RBracket | Gt =>
                if depth > 0 {
                  depth = depth - 1
                }
              Shr =>
                if depth >= 2 {
                  depth = depth - 2
                } else {
                  depth = 0
                }
              Comma | FatArrow | Arrow =>
                if depth == 0 {
                  break
                }
              RBrace | Newline | Semi | Eof => return false
              _ => ()
            }
            idx = idx + 1
          }
        }
        if idx < self.tokens.length() && self.tokens[idx].kind == Comma {
          idx = idx + 1
          while idx < self.tokens.length() && self.tokens[idx].kind == Newline {
            idx = idx + 1
          }
        } else if idx < self.tokens.length() && self.tokens[idx].kind == Arrow {
          idx = idx + 1
          let mut tdepth = 0
          while idx < self.tokens.length() {
            match self.tokens[idx].kind {
              LParen | LBracket | Lt => tdepth = tdepth + 1
              RParen | RBracket | Gt =>
                if tdepth > 0 {
                  tdepth = tdepth - 1
                }
              Shr =>
                if tdepth >= 2 {
                  tdepth = tdepth - 2
                } else {
                  tdepth = 0
                }
              FatArrow =>
                if tdepth == 0 {
                  return true
                }
              RBrace | Newline | Semi | Eof => return false
              _ => ()
            }
            idx = idx + 1
          }
          return false
        } else if idx < self.tokens.length() &&
          self.tokens[idx].kind == FatArrow {
          return true
        } else {
          return false
        }
      }
      _ => return false
    }
  }
  false
}

///|
fn Parser::parse_trailing_closure(self : Parser) -> Expr {
  let open_tok = self.advance() // consume `{`
  self.skip_newlines()
  self.in_closure_params = true
  let params : Array[Param] = if self.peek().kind == LParen {
    self.parse_param_list()
  } else if self.peek().kind == FatArrow {
    []
  } else {
    let ps : Array[Param] = []
    while true {
      self.skip_newlines()
      let p_span = self.peek().span
      let mut is_mut = false
      let mut is_move = false
      while true {
        match self.peek().kind {
          Ident("mut") => {
            is_mut = true
            let _ = self.advance()
          }
          Ident("move") | Ident("own") => {
            is_move = true
            let _ = self.advance()
          }
          _ => break
        }
      }
      let name = match self.peek().kind {
        Ident(n) => {
          let _ = self.advance()
          n
        }
        _ => break
      }
      let ty : TypeExpr? = if self.peek().kind == Colon {
        let _ = self.advance()
        Some(self.parse_type())
      } else {
        None
      }
      ps.push({
        name,
        is_mut,
        is_move,
        is_self: false,
        ty,
        default_val: None,
        span: p_span,
      })
      if self.peek().kind == Comma {
        let _ = self.advance()
      } else {
        break
      }
    }
    ps
  }
  self.in_closure_params = false
  self.skip_newlines()
  let ret : TypeExpr? = if self.peek().kind == Arrow {
    let _ = self.advance()
    Some(self.parse_type())
  } else {
    None
  }
  self.skip_newlines()
  if self.peek().kind == FatArrow {
    let _ = self.advance()
  }
  let stmts : Array[Stmt] = []
  while true {
    self.skip_newlines_and_semis()
    if self.peek().kind == RBrace {
      let _ = self.advance()
      break
    }
    if self.peek().kind == Eof {
      self.push_error("unclosed trailing closure '{'", open_tok.span)
      break
    }
    let before = self.pos
    stmts.push(self.parse_stmt())
    if self.pos == before {
      let _ = self.advance()
    }
  }
  Closure(params, ret, BlockExpr({ stmts, span: open_tok.span }), open_tok.span)
}

///|
fn split_dotted_tuple_indices(raw : String) -> Array[String]? {
  let parts : Array[String] = []
  let mut cur = StringBuilder()
  let mut cur_len = 0
  let mut saw_dot = false
  for ch in raw {
    if ch == '.' {
      if cur_len == 0 {
        return None
      }
      parts.push(cur.to_string())
      cur = StringBuilder()
      cur_len = 0
      saw_dot = true
    } else if ch >= '0' && ch <= '9' {
      cur.write_char(ch)
      cur_len = cur_len + 1
    } else {
      return None
    }
  }
  if !saw_dot || cur_len == 0 {
    return None
  }
  parts.push(cur.to_string())
  Some(parts)
}

///|
fn Parser::parse_postfix_tail(
  self : Parser,
  initial : Expr,
  allow_struct_lit : Bool,
) -> Expr {
  let mut expr = initial
  while true {
    match self.peek().kind {
      Dot | ColonColon => {
        let dot_tok = self.advance()
        self.skip_newlines()
        match self.peek().kind {
          Ident(name) => {
            let _ = self.advance()
            expr = Field(expr, name, dot_tok.span)
          }
          IntLit(idx) => {
            let _ = self.advance()
            expr = Field(expr, idx, dot_tok.span)
          }
          FloatLit(raw) =>
            match split_dotted_tuple_indices(raw) {
              Some(parts) => {
                let _ = self.advance()
                for p in parts {
                  expr = Field(expr, p, dot_tok.span)
                }
              }
              None => {
                self.push_error("expected field or method name after '.'", self.peek().span)
                break
              }
            }
          _ => {
            self.push_error("expected field or method name after '.'", self.peek().span)
            break
          }
        }
      }
      Lt =>
        match self.try_parse_expr_type_args() {
          Some(type_args) =>
            if self.peek().kind == LParen {
              let call_span = self.peek().span
              let args = self.parse_call_args()
              expr = Call(expr, type_args, args, call_span)
            } else if self.peek().kind == LBrace && allow_struct_lit {
              match expr_to_path(expr) {
                Some((path, shorthand)) =>
                  expr = self.parse_struct_lit_body(path, shorthand, self.peek().span)
                None => ()
              }
            } else {
              // e.g. `Vec<u8>.new()` -> keep expr and continue postfix loop
              ()
            }
          None => break
        }
      LParen => {
        let call_span = self.peek().span
        let args = self.parse_call_args()
        expr = Call(expr, [], args, call_span)
      }
      LBracket => {
        let open_tok = self.advance()
        self.skip_newlines()
        let index = self.parse_expr(true)
        self.skip_newlines()
        if self.peek().kind == RBracket {
          let _ = self.advance()
        } else {
          self.push_error("expected ']' after index expression", open_tok.span)
        }
        expr = Index(expr, index, open_tok.span)
      }
      Question => {
        let q_tok = self.advance()
        expr = TryPostfix(expr, q_tok.span)
      }
      LBrace =>
        if allow_struct_lit && self.looks_like_trailing_closure() {
          let cl_span = self.peek().span
          let cl = self.parse_trailing_closure()
          let cl_arg : CallArg = { is_mut: false, is_move: false, label: None, value: cl, span: cl_span }
          expr = match expr {
            Call(callee, targs, args, cspan) => {
              let next_args = args.copy()
              next_args.push(cl_arg)
              Call(callee, targs, next_args, cspan)
            }
            _ => Call(expr, [], [cl_arg], cl_span)
          }
        } else if allow_struct_lit && self.looks_like_struct_lit_body() {
          match expr_to_path(expr) {
            Some((path, shorthand)) =>
              if shorthand ||
                (path.length() > 0 && starts_with_upper(path[path.length() - 1])) {
                expr = self.parse_struct_lit_body(path, shorthand, self.peek().span)
              } else {
                break
              }
            None => break
          }
        } else {
          break
        }
      _ => break
    }
  }
  expr
}

///|
fn Parser::parse_primary_expr(self : Parser, allow_struct_lit : Bool) -> Expr {
  let tok = self.peek()
  match tok.kind {
    IntLit(s) => {
      let _ = self.advance()
      IntLit(s, tok.span)
    }
    FloatLit(s) => {
      let _ = self.advance()
      FloatLit(s, tok.span)
    }
    StringLit(s) => {
      let _ = self.advance()
      StringLit(s, tok.span)
    }
    ByteStringLit(s) => {
      let _ = self.advance()
      ByteStringLit(s, tok.span)
    }
    CharLit(s) => {
      let _ = self.advance()
      CharLit(s, tok.span)
    }
    Ident("true") => {
      let _ = self.advance()
      BoolLit(true, tok.span)
    }
    Ident("false") => {
      let _ = self.advance()
      BoolLit(false, tok.span)
    }
    Dot => {
      let _ = self.advance()
      match self.peek().kind {
        Ident(name) => {
          let _ = self.advance()
          ShorthandVariant(name, tok.span)
        }
        _ => {
          self.push_error("expected variant name after '.'", self.peek().span)
          ShorthandVariant("<err>", tok.span)
        }
      }
    }
    LBrace =>
      if self.looks_like_trailing_closure() {
        self.parse_trailing_closure()
      } else {
        BlockExpr(self.parse_block())
      }
    LParen => {
      let open_tok = self.advance()
      self.skip_newlines()
      if self.peek().kind == RParen {
        let _ = self.advance()
        return Tuple([], open_tok.span)
      }
      let elems : Array[Expr] = []
      let mut is_tuple = false
      while true {
        self.skip_newlines()
        if self.peek().kind == RParen {
          let _ = self.advance()
          break
        }
        if self.peek().kind == Eof {
          self.push_error("unclosed '(' in expression", open_tok.span)
          break
        }
        elems.push(self.parse_expr(true))
        self.skip_newlines()
        if self.peek().kind == Comma {
          is_tuple = true
          let _ = self.advance()
        } else if self.peek().kind == RParen {
          let _ = self.advance()
          break
        } else {
          self.push_error("expected ',' or ')' in expression", self.peek().span)
          break
        }
      }
      if !is_tuple && elems.length() == 1 {
        elems[0]
      } else {
        Tuple(elems, open_tok.span)
      }
    }
    LBracket => {
      let open_tok = self.advance()
      self.skip_newlines()
      if self.peek().kind == RBracket {
        let _ = self.advance()
        return ArrayLit([], open_tok.span)
      }
      let first = self.parse_expr(true)
      self.skip_newlines()
      if self.peek().kind == Ident("for") {
        let _ = self.advance()
        let pat = self.parse_pattern_unambiguous()
        if self.peek().kind == Ident("in") {
          let _ = self.advance()
        } else {
          self.push_error("expected 'in' in list comprehension", self.peek().span)
        }
        let iter = self.parse_expr(true)
        let guard_e : Expr? = if self.peek().kind == Ident("if") {
          let _ = self.advance()
          Some(self.parse_expr(true))
        } else {
          None
        }
        self.skip_newlines()
        if self.peek().kind == RBracket {
          let _ = self.advance()
        } else {
          self.push_error("expected ']' in list comprehension", open_tok.span)
        }
        return ListComp(first, pat, iter, guard_e, open_tok.span)
      }
      if self.peek().kind == Semi {
        let _ = self.advance()
        self.skip_newlines()
        let len = self.parse_expr(true)
        self.skip_newlines()
        if self.peek().kind == RBracket {
          let _ = self.advance()
        } else {
          self.push_error("expected ']' in array repeat literal", open_tok.span)
        }
        return ArrayRepeat(first, len, open_tok.span)
      }
      let elems : Array[Expr] = [first]
      while true {
        if self.peek().kind == Comma {
          let _ = self.advance()
        }
        self.skip_newlines()
        if self.peek().kind == RBracket || self.peek().kind == Eof {
          break
        }
        let before = self.pos
        elems.push(self.parse_expr(true))
        if self.pos == before {
          break
        }
      }
      if self.peek().kind == RBracket {
        let _ = self.advance()
      } else {
        self.push_error("expected ']' in array literal", open_tok.span)
      }
      ArrayLit(elems, open_tok.span)
    }
    Pipe | PipePipe => self.parse_pipe_closure(tok.span)
    Ident("if") => self.parse_if_expr(tok.span)
    Ident("match") => self.parse_match_expr(tok.span)
    Ident("try") => self.parse_try_expr(tok.span)
    Ident("with") => self.parse_with_expr(tok.span)
    Ident("provide") => self.parse_provide_expr(tok.span)
    Ident("perform") => {
      let _ = self.advance()
      let call = self.parse_expr(allow_struct_lit)
      Perform(call, tok.span)
    }
    Ident("resume") => {
      let _ = self.advance()
      let val : Expr? = if self.is_stmt_terminator() {
        None
      } else {
        Some(self.parse_expr(allow_struct_lit))
      }
      Resume(val, tok.span)
    }
    Ident("fn") => self.parse_fn_closure(tok.span)
    Ident("return") => {
      let _ = self.advance()
      let val : Expr? = if self.is_stmt_terminator() {
        None
      } else {
        Some(self.parse_expr(allow_struct_lit))
      }
      ReturnExpr(val, tok.span)
    }
    Ident("fail") => {
      let _ = self.advance()
      let val = self.parse_expr(allow_struct_lit)
      FailExpr(val, tok.span)
    }
    Ident("assert") => {
      let _ = self.advance()
      let cond = self.parse_expr(allow_struct_lit)
      AssertExpr(cond, tok.span)
    }
    Ident("break") => {
      let _ = self.advance()
      let val : Expr? = if self.is_stmt_terminator() {
        None
      } else {
        Some(self.parse_expr(allow_struct_lit))
      }
      BreakExpr(None, val, tok.span)
    }
    Ident("continue") => {
      let _ = self.advance()
      let args = self.parse_continue_args()
      ContinueExpr(None, args, tok.span)
    }
    Ident("while") => {
      let _ = self.advance()
      let cond = self.parse_expr(false)
      let body = self.parse_block()
      WhileExpr(None, cond, body, tok.span)
    }
    Ident("for") => {
      let _ = self.advance()
      let pat = self.parse_pattern_unambiguous()
      if self.peek().kind == Colon {
        let _ = self.advance()
        let _ = self.parse_type()
      }
      if self.peek().kind == Ident("in") {
        let _ = self.advance()
      }
      let iter = self.parse_expr(false)
      let body = self.parse_block()
      ForExpr(None, pat, iter, body, tok.span)
    }
    Ident("loop") => {
      let _ = self.advance()
      let bindings = self.parse_loop_bindings()
      let body = self.parse_block()
      LoopExpr(None, bindings, body, tok.span)
    }
    Ident(name) => {
      let _ = self.advance()
      Ident(name, tok.span)
    }
    _ => {
      self.push_error("expected expression", tok.span)
      let _ = self.advance()
      Tuple([], tok.span)
    }
  }
}

///|
fn Parser::parse_loop_bindings(self : Parser) -> Array[LoopBinding] {
  let bindings : Array[LoopBinding] = []
  if self.peek().kind != LParen {
    return bindings
  }
  let _ = self.advance() // consume `(`
  while true {
    self.skip_newlines()
    if self.peek().kind == RParen || self.peek().kind == Eof {
      if self.peek().kind == RParen {
        let _ = self.advance()
      }
      break
    }
    let bspan = self.peek().span
    if self.peek().kind == Ident("mut") {
      let _ = self.advance()
    }
    let name = match self.peek().kind {
      Ident(n) => {
        let _ = self.advance()
        n
      }
      _ => {
        self.push_error("expected loop binding name", self.peek().span)
        let _ = self.advance()
        "_"
      }
    }
    let ty : TypeExpr? = if self.peek().kind == Colon {
      let _ = self.advance()
      Some(self.parse_type())
    } else {
      None
    }
    if self.peek().kind == Eq {
      let _ = self.advance()
    } else {
      self.push_error("expected '=' in loop binding", self.peek().span)
    }
    let init = self.parse_expr(true)
    bindings.push({ name, ty, init, span: bspan })
    self.skip_newlines()
    if self.peek().kind == Comma {
      let _ = self.advance()
    } else if self.peek().kind == RParen {
      let _ = self.advance()
      break
    } else {
      break
    }
  }
  bindings
}

///|
fn Parser::parse_continue_args(self : Parser) -> Array[Expr] {
  let args : Array[Expr] = []
  if self.peek().kind != LParen {
    return args
  }
  let _ = self.advance() // consume `(`
  while true {
    self.skip_newlines()
    if self.peek().kind == RParen || self.peek().kind == Eof {
      if self.peek().kind == RParen {
        let _ = self.advance()
      }
      break
    }
    args.push(self.parse_expr(true))
    self.skip_newlines()
    if self.peek().kind == Comma {
      let _ = self.advance()
    } else if self.peek().kind == RParen {
      let _ = self.advance()
      break
    } else {
      break
    }
  }
  args
}

///|
fn Parser::parse_pipe_closure(self : Parser, start_span : Span) -> Expr {
  let params : Array[Param] = []
  if self.peek().kind == PipePipe {
    let _ = self.advance()
  } else {
    let _ = self.advance() // consume `|`
    while true {
      self.skip_newlines()
      if self.peek().kind == Pipe {
        let _ = self.advance()
        break
      }
      if self.peek().kind == Eof {
        self.push_error("unclosed closure parameter list '|'", start_span)
        break
      }
      let p_span = self.peek().span
      let mut is_mut = false
      if self.peek().kind == Ident("mut") {
        is_mut = true
        let _ = self.advance()
      }
      let name = match self.peek().kind {
        Ident(n) => {
          let _ = self.advance()
          n
        }
        _ => {
          let _ = self.advance()
          "<err>"
        }
      }
      let ty : TypeExpr? = if self.peek().kind == Colon {
        let _ = self.advance()
        Some(self.parse_type())
      } else {
        None
      }
      params.push({
        name,
        is_mut,
        is_move: false,
        is_self: false,
        ty,
        default_val: None,
        span: p_span,
      })
      if self.peek().kind == Comma {
        let _ = self.advance()
      } else if self.peek().kind == Pipe {
        let _ = self.advance()
        break
      } else {
        break
      }
    }
  }
  let ret : TypeExpr? = if self.peek().kind == Arrow {
    let _ = self.advance()
    Some(self.parse_type())
  } else {
    None
  }
  let body = self.parse_expr(true)
  Closure(params, ret, body, start_span)
}

///|
fn Parser::parse_fn_closure(self : Parser, start_span : Span) -> Expr {
  let _ = self.advance() // consume `fn`
  self.in_closure_params = true
  let params = self.parse_param_list()
  self.in_closure_params = false
  let ret : TypeExpr? = if self.peek().kind == Arrow {
    let _ = self.advance()
    Some(self.parse_type())
  } else {
    None
  }
  while self.peek().kind == Ident("needs") || self.peek().kind == Ident("fails") {
    let _ = self.advance()
    let _ = self.parse_type_set()
  }
  let body = BlockExpr(self.parse_block())
  Closure(params, ret, body, start_span)
}

///|
fn Parser::parse_if_expr(self : Parser, start_span : Span) -> Expr {
  let _ = self.advance() // consume `if`
  if self.peek().kind == Ident("let") {
    let _ = self.advance()
    let pat = self.parse_pattern_unambiguous()
    if self.peek().kind == Eq {
      let _ = self.advance()
    } else {
      self.push_error("expected '=' in if-let", self.peek().span)
    }
    let scrut = self.parse_expr(false)
    let then_block = self.parse_block()
    let else_branch = self.parse_optional_else()
    IfLet(pat, scrut, then_block, else_branch, start_span)
  } else {
    self.cond_ctx = self.cond_ctx + 1
    let cond = self.parse_expr(false)
    self.cond_ctx = self.cond_ctx - 1
    let then_block = self.parse_block()
    let else_branch = self.parse_optional_else()
    If(cond, then_block, else_branch, start_span)
  }
}

///|
fn Parser::parse_optional_else(self : Parser) -> Expr? {
  let saved = self.pos
  self.skip_newlines()
  if self.peek().kind == Ident("else") {
    let _ = self.advance()
    self.skip_newlines()
    if self.peek().kind == Ident("if") {
      Some(self.parse_if_expr(self.peek().span))
    } else {
      Some(BlockExpr(self.parse_block()))
    }
  } else {
    self.pos = saved
    None
  }
}

///|
fn Parser::parse_match_expr(self : Parser, start_span : Span) -> Expr {
  let _ = self.advance() // consume `match`
  let scrutinee = self.parse_expr(false)
  self.skip_newlines()
  let open_tok = self.peek()
  if open_tok.kind != LBrace {
    self.push_error("expected '{' after match scrutinee", open_tok.span)
    return Match(scrutinee, [], start_span)
  }
  let _ = self.advance()
  let arms : Array[MatchArm] = []
  let saved_cond_ctx = self.cond_ctx
  self.cond_ctx = 0
  while true {
    self.skip_newlines_and_semis()
    if self.peek().kind == RBrace {
      let _ = self.advance()
      break
    }
    if self.peek().kind == Eof {
      self.push_error("unclosed match block '{'", open_tok.span)
      break
    }
    let arm_span = self.peek().span
    let pat = self.parse_pattern_unambiguous()
    let guard_expr : Expr? = if self.peek().kind == Ident("if") {
      let _ = self.advance()
      Some(self.parse_expr(false))
    } else {
      None
    }
    self.skip_newlines()
    if self.peek().kind == FatArrow {
      let _ = self.advance()
    } else {
      self.push_error("expected '=>' in match arm", self.peek().span)
    }
    self.skip_newlines()
    let body = self.parse_expr(true)
    arms.push({ pat, guard_expr, body, span: arm_span })
    if self.peek().kind == Comma {
      let _ = self.advance()
    }
  }
  self.cond_ctx = saved_cond_ctx
  Match(scrutinee, arms, start_span)
}

///|
fn Parser::parse_catch_clauses(self : Parser) -> Array[CatchClause] {
  let catches : Array[CatchClause] = []
  let saved_cond_ctx = self.cond_ctx
  self.cond_ctx = 0
  while true {
    let saved = self.pos
    self.skip_newlines()
    if self.peek().kind != Ident("catch") {
      self.pos = saved
      break
    }
    let c_span = self.advance().span
    self.skip_newlines()
    if self.peek().kind == LBrace {
      let c_body = self.parse_catch_brace_or_arms(c_span, catches)
      match c_body {
        Some(expr) => catches.push({ pat: None, body: expr, span: c_span })
        None => ()
      }
    } else {
      let pat = self.parse_pattern_unambiguous()
      let c_body = BlockExpr(self.parse_block())
      catches.push({ pat: Some(pat), body: c_body, span: c_span })
    }
  }
  self.cond_ctx = saved_cond_ctx
  catches
}

///|
fn Parser::parse_try_expr(self : Parser, start_span : Span) -> Expr {
  let _ = self.advance() // consume `try`
  let body = self.parse_block()
  let catches = self.parse_catch_clauses()
  TryCatch(body, catches, start_span)
}

///|
/// Handle both `catch { ErrA => ..., ErrB => ... }` and `catch { stmts }`.
fn Parser::parse_catch_brace_or_arms(
  self : Parser,
  c_span : Span,
  catches : Array[CatchClause],
) -> Expr? {
  let saved_cond_ctx = self.cond_ctx
  self.cond_ctx = 0
  // Look ahead inside `{ ... }` to see if there is a top-level `=>`
  let mut idx = self.pos + 1
  let mut depth = 0
  let mut has_fat_arrow = false
  while idx < self.tokens.length() {
    match self.tokens[idx].kind {
      LBrace | LParen | LBracket => depth = depth + 1
      RBrace =>
        if depth == 0 {
          break
        } else {
          depth = depth - 1
        }
      RParen | RBracket =>
        if depth > 0 {
          depth = depth - 1
        }
      FatArrow =>
        if depth == 0 {
          has_fat_arrow = true
          break
        }
      _ => ()
    }
    idx = idx + 1
  }
  if !has_fat_arrow {
    let block = Some(BlockExpr(self.parse_block()))
    self.cond_ctx = saved_cond_ctx
    return block
  }
  let open_tok = self.advance() // consume `{`
  while true {
    self.skip_newlines_and_semis()
    if self.peek().kind == RBrace {
      let _ = self.advance()
      break
    }
    if self.peek().kind == Eof {
      self.push_error("unclosed catch block '{'", open_tok.span)
      break
    }
    let arm_span = self.peek().span
    let pat = self.parse_pattern_unambiguous()
    self.skip_newlines()
    if self.peek().kind == FatArrow {
      let _ = self.advance()
    } else {
      self.push_error("expected '=>' in catch arm", self.peek().span)
    }
    self.skip_newlines()
    let body = if self.peek().kind == Question {
      let q_tok = self.advance()
      FailExpr(Ident("__bmoon_reraise__", q_tok.span), q_tok.span)
    } else {
      self.parse_expr(true)
    }
    catches.push({ pat: Some(pat), body, span: arm_span })
    if self.peek().kind == Comma {
      let _ = self.advance()
    }
  }
  let _ = c_span
  self.cond_ctx = saved_cond_ctx
  None
}

///|
fn Parser::parse_with_expr(self : Parser, start_span : Span) -> Expr {
  let _ = self.advance() // consume `with`
  let handlers : Array[Expr] = []
  handlers.push(self.parse_expr(false))
  while self.peek().kind == Comma {
    let _ = self.advance()
    self.skip_newlines()
    handlers.push(self.parse_expr(false))
  }
  let body = self.parse_block()
  WithExpr(handlers, body, start_span)
}

///|
fn Parser::parse_provide_expr(self : Parser, start_span : Span) -> Expr {
  let _ = self.advance() // consume `provide`
  let svc = self.parse_expr(false)
  let saved = self.pos
  self.skip_newlines()
  let body : Block? = if self.peek().kind == LBrace {
    Some(self.parse_block())
  } else {
    self.pos = saved
    None
  }
  Provide(svc, body, start_span)
}

///|
/// Parse a single Blood expression from a source string (used for string interpolation).
pub fn parse_expr_str(
  source : String,
  dialect? : BloodDialect = BloodDialect::latest(),
) -> (Expr, Array[ParseError]) {
  let tokens = tokenize(source, dialect~)
  let p = Parser::new(tokens)
  p.skip_newlines()
  let expr = p.parse_expr(true)
  (expr, p.errors)
}
