///|
priv struct Parser {
  tokens : Array[Token]
  mut pos : Int
  errors : Array[ParseError]
}

///|
fn Parser::new(tokens : Array[Token]) -> Parser {
  { tokens, pos: 0, errors: [] }
}

///|
fn Parser::peek(self : Parser) -> Token {
  if self.pos < self.tokens.length() {
    self.tokens[self.pos]
  } else {
    self.tokens[self.tokens.length() - 1]
  }
}

///|
fn Parser::advance(self : Parser) -> Token {
  let tok = self.peek()
  if self.pos + 1 < self.tokens.length() {
    self.pos = self.pos + 1
  }
  tok
}

///|
fn Parser::skip_newlines(self : Parser) -> Unit {
  while self.peek().kind == Newline {
    let _ = self.advance()
  }
}

///|
fn Parser::skip_newlines_and_semis(self : Parser) -> Unit {
  while self.peek().kind == Newline || self.peek().kind == Semi {
    let _ = self.advance()
  }
}

///|
fn Parser::push_error(self : Parser, message : String, span : Span) -> Unit {
  self.errors.push({ message, span })
}

///|
fn Parser::parse_dotted_path(self : Parser) -> Array[String] {
  let parts : Array[String] = []
  match self.peek().kind {
    Ident(name) => {
      parts.push(name)
      let _ = self.advance()
    }
    _ => return parts
  }
  while self.peek().kind == Dot || self.peek().kind == ColonColon {
    let _ = self.advance()
    match self.peek().kind {
      Ident(seg) => {
        parts.push(seg)
        let _ = self.advance()
      }
      Star => {
        parts.push("*")
        let _ = self.advance()
        break
      }
      _ => break
    }
  }
  parts
}

///|
/// Consume a balanced delimiter group `( ... )`, `{ ... }`, or `[ ... ]`.
/// Reports an error on mismatched or unclosed delimiters.
fn Parser::consume_balanced(
  self : Parser,
  open_kind : TokenKind,
  close_kind : TokenKind,
  label : String,
) -> Int {
  let open_tok = self.peek()
  if open_tok.kind != open_kind {
    self.push_error("expected " + label, open_tok.span)
    return 0
  }
  let _ = self.advance()
  let mut count = 0
  let stack : Array[TokenKind] = [close_kind]
  while stack.length() > 0 {
    let tok = self.peek()
    if tok.kind == Eof {
      self.push_error("unclosed " + label, open_tok.span)
      return count
    }
    let _ = self.advance()
    count = count + 1
    match tok.kind {
      LParen => stack.push(RParen)
      LBrace => stack.push(RBrace)
      LBracket => stack.push(RBracket)
      RParen | RBrace | RBracket => {
        let expected = stack[stack.length() - 1]
        if tok.kind == expected {
          let _ = stack.pop()
        } else {
          self.push_error("mismatched closing delimiter", tok.span)
          // Attempt recovery: pop if present deeper on stack
          let mut found = -1
          for idx = stack.length() - 1; idx >= 0; idx = idx - 1 {
            if stack[idx] == tok.kind {
              found = idx
              break
            }
          }
          if found >= 0 {
            while stack.length() > found {
              let _ = stack.pop()
            }
          }
        }
      }
      _ => ()
    }
  }
  count
}

///|
/// Skip an angle-bracket generic parameter/argument list `<...>` if present.
fn Parser::skip_angles_if_present(self : Parser) -> Unit {
  if self.peek().kind != Lt {
    return
  }
  let open_tok = self.advance()
  let mut depth = 1
  while depth > 0 {
    let tok = self.peek()
    if tok.kind == Eof {
      self.push_error("unclosed generic parameter list '<'", open_tok.span)
      return
    }
    match tok.kind {
      Lt => {
        depth = depth + 1
        let _ = self.advance()
      }
      Gt => {
        depth = depth - 1
        let _ = self.advance()
      }
      Shr => {
        // Handle nested generics like Vec<Vec<u8>>
        if depth >= 2 {
          depth = depth - 2
          let _ = self.advance()
        } else {
          depth = 0
          let _ = self.advance()
        }
      }
      LParen => {
        let _ = self.consume_balanced(LParen, RParen, "'('")
      }
      LBracket => {
        let _ = self.consume_balanced(LBracket, RBracket, "'['")
      }
      LBrace => {
        let _ = self.consume_balanced(LBrace, RBrace, "'{'")
      }
      _ => {
        let _ = self.advance()
      }
    }
  }
}

///|
fn Parser::parse_attributes(self : Parser) -> Array[Attribute] {
  let attrs : Array[Attribute] = []
  while true {
    self.skip_newlines()
    if self.peek().kind != At {
      break
    }
    let at_tok = self.advance()
    let name = match self.peek().kind {
      Ident(n) => {
        let _ = self.advance()
        n
      }
      _ => {
        self.push_error("expected attribute name after '@'", self.peek().span)
        ""
      }
    }
    let mut args_count = 0
    if self.peek().kind == LParen {
      args_count = self.consume_balanced(LParen, RParen, "attribute arguments")
    }
    attrs.push({ name, args_token_count: args_count, span: at_tok.span })
  }
  attrs
}

///|
/// Skip tokens of an expression or declaration tail until a top-level newline
/// or semicolon (respecting balanced delimiters).
fn Parser::skip_until_stmt_end(self : Parser) -> Unit {
  while true {
    let tok = self.peek()
    match tok.kind {
      Eof | Newline | Semi => {
        if tok.kind == Semi {
          let _ = self.advance()
        }
        return
      }
      LParen => {
        let _ = self.consume_balanced(LParen, RParen, "'('")
      }
      LBrace => {
        let _ = self.consume_balanced(LBrace, RBrace, "'{'")
      }
      LBracket => {
        let _ = self.consume_balanced(LBracket, RBracket, "'['")
      }
      _ => {
        let _ = self.advance()
      }
    }
  }
}

///|
/// Skip signature/header clauses (return type, `needs { ... }`, `fails { ... }`,
/// `where ...`) until the opening `{` of a body, or a `;`/newline for
/// bodyless declarations (e.g. trait/extern signatures).
fn Parser::skip_fn_clauses_and_body(self : Parser) -> Unit {
  while true {
    let tok = self.peek()
    match tok.kind {
      Eof => return
      Semi => {
        let _ = self.advance()
        return
      }
      Newline => {
        // Check if next non-newline token continues the signature or starts `{`
        let saved = self.pos
        self.skip_newlines()
        match self.peek().kind {
          LBrace | Arrow => continue
          Ident("needs") | Ident("fails") | Ident("where") => continue
          _ => {
            self.pos = saved
            return
          }
        }
      }
      Ident("needs") | Ident("fails") => {
        let _ = self.advance()
        self.skip_newlines()
        if self.peek().kind == LBrace {
          let _ = self.consume_balanced(LBrace, RBrace, "effect/error set")
        }
      }
      LBrace => {
        let _ = self.consume_balanced(LBrace, RBrace, "function body")
        return
      }
      LParen => {
        let _ = self.consume_balanced(LParen, RParen, "'('")
      }
      LBracket => {
        let _ = self.consume_balanced(LBracket, RBracket, "'['")
      }
      _ => {
        let _ = self.advance()
      }
    }
  }
}

///|
fn Parser::parse_item(self : Parser) -> Item? {
  self.skip_newlines_and_semis()
  if self.peek().kind == Eof {
    return None
  }
  let attrs = self.parse_attributes()
  self.skip_newlines()
  let start_span = self.peek().span
  // Optional visibility modifier
  let mut vis : Visibility = Default
  match self.peek().kind {
    Ident("pub") => {
      vis = Pub
      let _ = self.advance()
      // Handle pub(crate) / pub(super) if ever used
      if self.peek().kind == LParen {
        let _ = self.consume_balanced(LParen, RParen, "visibility scope")
      }
    }
    Ident("priv") => {
      vis = Priv
      let _ = self.advance()
    }
    _ => ()
  }
  // Optional async / unsafe / linear / affine / extern qualifiers
  while true {
    match self.peek().kind {
      Ident("async") | Ident("unsafe") | Ident("linear") | Ident("affine") => {
        let _ = self.advance()
      }
      Ident("extern") => {
        let _ = self.advance()
        match self.peek().kind {
          StringLit(_) => {
            let _ = self.advance()
          }
          _ => ()
        }
        if self.peek().kind == LBrace {
          let _ = self.consume_balanced(LBrace, RBrace, "extern block")
          return Some({ attrs, vis, kind: ModItem("extern"), span: start_span })
        }
      }
      _ => break
    }
  }
  let tok = self.peek()
  match tok.kind {
    Ident("fn") => {
      let _ = self.advance()
      let name_buf = StringBuilder()
      match self.peek().kind {
        Ident(n) => {
          name_buf.write_string(n)
          let _ = self.advance()
        }
        _ => {
          self.push_error("expected function name after 'fn'", self.peek().span)
          name_buf.write_string("<anon>")
        }
      }
      self.skip_angles_if_present()
      // Blood method syntax: `fn Receiver.method_name(...)` or `fn Receiver<T>.method<U>(...)`
      while self.peek().kind == Dot || self.peek().kind == ColonColon {
        let _ = self.advance()
        name_buf.write_char('.')
        match self.peek().kind {
          Ident(m) => {
            name_buf.write_string(m)
            let _ = self.advance()
          }
          _ => {
            self.push_error("expected method name after '.'", self.peek().span)
            break
          }
        }
        self.skip_angles_if_present()
      }
      let name = name_buf.to_string()
      if self.peek().kind == LParen {
        let _ = self.consume_balanced(LParen, RParen, "function parameters")
      } else {
        self.push_error(
          "expected '(' after function name '" + name + "'",
          self.peek().span,
        )
      }
      self.skip_fn_clauses_and_body()
      Some({ attrs, vis, kind: FnItem(name), span: start_span })
    }
    Ident("struct") => {
      let _ = self.advance()
      let name = match self.peek().kind {
        Ident(n) => {
          let _ = self.advance()
          n
        }
        _ => {
          self.push_error("expected struct name", self.peek().span)
          "<anon>"
        }
      }
      self.skip_angles_if_present()
      self.skip_newlines()
      // Optional `where` clause before `{`
      while self.peek().kind != Eof &&
        self.peek().kind != LBrace &&
        self.peek().kind != LParen &&
        self.peek().kind != Semi &&
        self.peek().kind != Newline {
        let _ = self.advance()
      }
      if self.peek().kind == LBrace {
        let _ = self.consume_balanced(LBrace, RBrace, "struct body")
      } else if self.peek().kind == LParen {
        let _ = self.consume_balanced(LParen, RParen, "tuple struct body")
      }
      Some({ attrs, vis, kind: StructItem(name), span: start_span })
    }
    Ident("enum") => {
      let _ = self.advance()
      let name = match self.peek().kind {
        Ident(n) => {
          let _ = self.advance()
          n
        }
        _ => {
          self.push_error("expected enum name", self.peek().span)
          "<anon>"
        }
      }
      self.skip_angles_if_present()
      self.skip_newlines()
      while self.peek().kind != Eof &&
        self.peek().kind != LBrace &&
        self.peek().kind != Semi &&
        self.peek().kind != Newline {
        let _ = self.advance()
      }
      if self.peek().kind == LBrace {
        let _ = self.consume_balanced(LBrace, RBrace, "enum body")
      }
      Some({ attrs, vis, kind: EnumItem(name), span: start_span })
    }
    Ident("const") => {
      let _ = self.advance()
      let name = match self.peek().kind {
        Ident(n) => {
          let _ = self.advance()
          n
        }
        _ => {
          self.push_error("expected const name", self.peek().span)
          "<anon>"
        }
      }
      self.skip_until_stmt_end()
      Some({ attrs, vis, kind: ConstItem(name), span: start_span })
    }
    Ident("static") => {
      let _ = self.advance()
      if self.peek().kind == Ident("mut") {
        let _ = self.advance()
      }
      let name = match self.peek().kind {
        Ident(n) => {
          let _ = self.advance()
          n
        }
        _ => {
          self.push_error("expected static name", self.peek().span)
          "<anon>"
        }
      }
      self.skip_until_stmt_end()
      Some({ attrs, vis, kind: StaticItem(name), span: start_span })
    }
    Ident("type") => {
      let _ = self.advance()
      let name = match self.peek().kind {
        Ident(n) => {
          let _ = self.advance()
          n
        }
        _ => {
          self.push_error("expected type name", self.peek().span)
          "<anon>"
        }
      }
      self.skip_until_stmt_end()
      Some({ attrs, vis, kind: TypeItem(name), span: start_span })
    }
    Ident("trait") => {
      let _ = self.advance()
      let name = match self.peek().kind {
        Ident(n) => {
          let _ = self.advance()
          n
        }
        _ => {
          self.push_error("expected trait name", self.peek().span)
          "<anon>"
        }
      }
      while self.peek().kind != Eof && self.peek().kind != LBrace {
        if self.peek().kind == LParen {
          let _ = self.consume_balanced(LParen, RParen, "'('")
        } else {
          let _ = self.advance()
        }
      }
      if self.peek().kind == LBrace {
        let _ = self.consume_balanced(LBrace, RBrace, "trait body")
      }
      Some({ attrs, vis, kind: TraitItem(name), span: start_span })
    }
    Ident("impl") => {
      let _ = self.advance()
      self.skip_angles_if_present()
      let target = match self.peek().kind {
        Ident(n) => n
        _ => "<impl>"
      }
      while self.peek().kind != Eof && self.peek().kind != LBrace {
        if self.peek().kind == LParen {
          let _ = self.consume_balanced(LParen, RParen, "'('")
        } else {
          let _ = self.advance()
        }
      }
      if self.peek().kind == LBrace {
        let _ = self.consume_balanced(LBrace, RBrace, "impl body")
      }
      Some({ attrs, vis, kind: ImplItem(target), span: start_span })
    }
    Ident("effect") => {
      let _ = self.advance()
      let name = match self.peek().kind {
        Ident(n) => {
          let _ = self.advance()
          n
        }
        _ => "<anon>"
      }
      while self.peek().kind != Eof && self.peek().kind != LBrace {
        let _ = self.advance()
      }
      if self.peek().kind == LBrace {
        let _ = self.consume_balanced(LBrace, RBrace, "effect body")
      }
      Some({ attrs, vis, kind: EffectItem(name), span: start_span })
    }
    Ident("handler") => {
      let _ = self.advance()
      let name = match self.peek().kind {
        Ident(n) => {
          let _ = self.advance()
          n
        }
        _ => "<anon>"
      }
      while self.peek().kind != Eof && self.peek().kind != LBrace {
        let _ = self.advance()
      }
      if self.peek().kind == LBrace {
        let _ = self.consume_balanced(LBrace, RBrace, "handler body")
      }
      Some({ attrs, vis, kind: HandlerItem(name), span: start_span })
    }
    Ident("error") => {
      let _ = self.advance()
      let name = match self.peek().kind {
        Ident(n) => {
          let _ = self.advance()
          n
        }
        _ => {
          self.push_error("expected error name", self.peek().span)
          "<anon>"
        }
      }
      self.skip_angles_if_present()
      self.skip_newlines()
      if self.peek().kind == LBrace {
        let _ = self.consume_balanced(LBrace, RBrace, "error body")
      } else if self.peek().kind == LParen {
        let _ = self.consume_balanced(LParen, RParen, "error tuple body")
      }
      Some({ attrs, vis, kind: ErrorItem(name), span: start_span })
    }
    Ident("service") => {
      let _ = self.advance()
      let name = match self.peek().kind {
        Ident(n) => {
          let _ = self.advance()
          n
        }
        _ => {
          self.push_error("expected service name", self.peek().span)
          "<anon>"
        }
      }
      self.skip_angles_if_present()
      self.skip_newlines()
      if self.peek().kind == LBrace {
        let _ = self.consume_balanced(LBrace, RBrace, "service body")
      }
      Some({ attrs, vis, kind: ServiceItem(name), span: start_span })
    }
    Ident("test") => {
      let _ = self.advance()
      let name = match self.peek().kind {
        StringLit(s) => {
          let _ = self.advance()
          s
        }
        Ident(n) => {
          let _ = self.advance()
          n
        }
        _ => "<test>"
      }
      self.skip_fn_clauses_and_body()
      Some({ attrs, vis, kind: TestItem(name), span: start_span })
    }
    Ident("use") | Ident("import") => {
      let _ = self.advance()
      let path = self.parse_dotted_path()
      self.skip_until_stmt_end()
      let joined = StringBuilder()
      for idx = 0; idx < path.length(); idx = idx + 1 {
        if idx > 0 {
          joined.write_char('.')
        }
        joined.write_string(path[idx])
      }
      Some({ attrs, vis, kind: UseItem(joined.to_string()), span: start_span })
    }
    Ident("mod") => {
      let _ = self.advance()
      let name = match self.peek().kind {
        Ident(n) => {
          let _ = self.advance()
          n
        }
        _ => "<mod>"
      }
      if self.peek().kind == LBrace {
        let _ = self.consume_balanced(LBrace, RBrace, "mod body")
      } else {
        self.skip_until_stmt_end()
      }
      Some({ attrs, vis, kind: ModItem(name), span: start_span })
    }
    Ident("Package") | Ident("Workspace") => {
      let _ = self.advance()
      self.skip_newlines()
      if self.peek().kind == LBrace {
        let _ = self.consume_balanced(LBrace, RBrace, "package manifest")
      }
      Some({ attrs, vis, kind: PackageItem, span: start_span })
    }
    Ident("namespace") => {
      let _ = self.advance()
      let _ = self.parse_dotted_path()
      self.skip_until_stmt_end()
      Some({ attrs, vis, kind: ModItem("namespace"), span: start_span })
    }
    _ => {
      let detail = match tok.kind {
        Ident(s) => " '" + s + "'"
        _ => ""
      }
      self.push_error("unexpected top-level token" + detail, tok.span)
      let _ = self.advance()
      self.skip_until_stmt_end()
      None
    }
  }
}

///|
/// Parse a Blood source file into a Surface AST `SourceFile`.
pub fn parse(
  source : String,
  dialect? : BloodDialect = BloodDialect::latest(),
) -> SourceFile {
  let tokens = tokenize(source, dialect~)
  let p = Parser::new(tokens)
  // Check for Unknown tokens from lexing
  for tok in tokens {
    match tok.kind {
      Unknown(s) => p.push_error("unknown token '" + s + "'", tok.span)
      _ => ()
    }
  }
  p.skip_newlines_and_semis()
  let mut namespace_path : Array[String] = []
  if p.peek().kind == Ident("namespace") {
    let _ = p.advance()
    namespace_path = p.parse_dotted_path()
  }
  let items : Array[Item] = []
  while true {
    p.skip_newlines_and_semis()
    if p.peek().kind == Eof {
      break
    }
    match p.parse_item() {
      Some(item) => items.push(item)
      None => ()
    }
  }
  { namespace_path, items, errors: p.errors }
}
