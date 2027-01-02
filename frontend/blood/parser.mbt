///|
priv struct Parser {
  tokens : Array[Token]
  mut pos : Int32
  mut gt_pending : Int32
  errors : Array[ParseError]
}

///|
fn Parser::new(tokens : Array[Token]) -> Parser {
  { tokens, pos: 0, gt_pending: 0, errors: [], }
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
  self.errors.push({ message, span, })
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
fn Parser::consume_balanced(
  self : Parser,
  open_kind : TokenKind,
  close_kind : TokenKind,
  label : String,
) -> Int32 {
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
    let arg_names : Array[String] = []
    let arg_values : Array[String] = []
    if self.peek().kind == LParen {
      let start_args = self.pos
      args_count = self.consume_balanced(LParen, RParen, "attribute arguments")
      for k = start_args; k < self.pos; k = k + 1 {
        match self.tokens[k].kind {
          Ident(n) => {
            arg_names.push(n)
            let mut value_text = ""
            if k + 1 < self.pos && self.tokens[k + 1].kind == Colon && k + 2 < self.pos {
              match self.tokens[k + 2].kind {
                IntLit(s) => value_text = s
                FloatLit(s) => value_text = s
                Ident(s) => value_text = s
                StringLit(s) => value_text = s
                _ => ()
              }
            }
            arg_values.push(value_text)
          }
          _ => ()
        }
      }
    }
    attrs.push({
      name,
      args_token_count: args_count,
      arg_names,
      arg_values,
      span: at_tok.span,
    })
  }
  attrs
}

///|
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
fn Parser::skip_where_clause(self : Parser) -> Unit {
  if self.peek().kind != Ident("where") {
    return
  }
  let _ = self.advance()
  while self.peek().kind != Eof &&
        self.peek().kind != LBrace &&
        self.peek().kind != Semi {
    if self.peek().kind == LParen {
      let _ = self.consume_balanced(LParen, RParen, "'('")
    } else if self.peek().kind == LBracket {
      let _ = self.consume_balanced(LBracket, RBracket, "'['")
    } else {
      let _ = self.advance()
    }
  }
}

///|
fn Parser::parse_field_list(self : Parser) -> Array[FieldDecl] {
  let fields : Array[FieldDecl] = []
  let open_tok = self.advance() // consume `{`
  while true {
    self.skip_newlines_and_semis()
    if self.peek().kind == RBrace {
      let _ = self.advance()
      break
    }
    if self.peek().kind == Eof {
      self.push_error("unclosed field list '{'", open_tok.span)
      break
    }
    let attrs = self.parse_attributes()
    self.skip_newlines()
    let f_span = self.peek().span
    let mut vis : Visibility = Default
    match self.peek().kind {
      Ident("pub") => {
        vis = Pub
        let _ = self.advance()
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
    let name = match self.peek().kind {
      Ident(n) => {
        let _ = self.advance()
        n
      }
      _ => {
        self.push_error("expected field name", self.peek().span)
        let _ = self.advance()
        "<err>"
      }
    }
    if self.peek().kind == Colon {
      let _ = self.advance()
    } else {
      self.push_error(
        "expected ':' after field name '" + name + "'",
        self.peek().span,
      )
    }
    let ty = self.parse_type()
    let default_val : Expr? = if self.peek().kind == Eq {
      let _ = self.advance()
      Some(self.parse_expr(true))
    } else {
      None
    }
    fields.push({ attrs, vis, name, ty, default_val, span: f_span, })
    if self.peek().kind == Comma {
      let _ = self.advance()
    }
  }
  fields
}

///|
fn Parser::parse_tuple_type_list(self : Parser) -> Array[TypeExpr] {
  let tys : Array[TypeExpr] = []
  let open_tok = self.advance() // consume `(`
  while true {
    self.skip_newlines()
    if self.peek().kind == RParen {
      let _ = self.advance()
      break
    }
    if self.peek().kind == Eof {
      self.push_error("unclosed tuple field list '('", open_tok.span)
      break
    }
    if self.peek().kind == Ident("pub") || self.peek().kind == Ident("priv") {
      let _ = self.advance()
    }
    tys.push(self.parse_type())
    self.skip_newlines()
    if self.peek().kind == Comma {
      let _ = self.advance()
    } else if self.peek().kind == RParen {
      let _ = self.advance()
      break
    } else {
      self.push_error("expected ',' or ')' in tuple fields", self.peek().span)
      break
    }
  }
  tys
}

///|
fn Parser::parse_enum_variants(self : Parser) -> Array[VariantDecl] {
  let variants : Array[VariantDecl] = []
  let open_tok = self.advance() // consume `{`
  while true {
    self.skip_newlines_and_semis()
    if self.peek().kind == RBrace {
      let _ = self.advance()
      break
    }
    if self.peek().kind == Eof {
      self.push_error("unclosed enum body '{'", open_tok.span)
      break
    }
    let attrs = self.parse_attributes()
    self.skip_newlines()
    let v_span = self.peek().span
    let name = match self.peek().kind {
      Ident(n) => {
        let _ = self.advance()
        n
      }
      _ => {
        self.push_error("expected enum variant name", self.peek().span)
        let _ = self.advance()
        "<err>"
      }
    }
    let mut tuple_fields : Array[TypeExpr] = []
    let mut record_fields : Array[FieldDecl] = []
    if self.peek().kind == LParen {
      tuple_fields = self.parse_tuple_type_list()
    } else if self.peek().kind == LBrace {
      record_fields = self.parse_field_list()
    }
    let discriminant : Expr? = if self.peek().kind == Eq {
      let _ = self.advance()
      Some(self.parse_expr(true))
    } else {
      None
    }
    variants.push({
      attrs,
      name,
      tuple_fields,
      record_fields,
      discriminant,
      span: v_span,
    })
    if self.peek().kind == Comma {
      let _ = self.advance()
    }
  }
  variants
}

///|
fn Parser::parse_member_block(self : Parser) -> Array[Item] {
  let members : Array[Item] = []
  let open_tok = self.peek()
  if open_tok.kind != LBrace {
    return members
  }
  let _ = self.advance()
  while true {
    self.skip_newlines_and_semis()
    if self.peek().kind == RBrace {
      let _ = self.advance()
      break
    }
    if self.peek().kind == Eof {
      self.push_error("unclosed member block '{'", open_tok.span)
      break
    }
    let before = self.pos
    match self.parse_item() {
      Some(item) => members.push(item)
      None => ()
    }
    if self.pos == before {
      self.push_error("unexpected token in member block", self.peek().span)
      let _ = self.advance()
    }
  }
  members
}

///|
/// Blood permits nested declaration names such as `enum Model.HeaderKind`
/// or `struct Draft.Note`. The canonical type name keeps the dotted path.
fn Parser::parse_decl_type_name(self : Parser, kind_label : String) -> String {
  match self.peek().kind {
    Ident(n) => {
      let _ = self.advance()
      let buf = StringBuilder()
      buf.write_string(n)
      while self.peek().kind == Dot || self.peek().kind == ColonColon {
        let saved = self.pos
        let _ = self.advance()
        match self.peek().kind {
          Ident(seg) => {
            let _ = self.advance()
            buf.write_char('.')
            buf.write_string(seg)
          }
          _ => {
            self.pos = saved
            break
          }
        }
      }
      buf.to_string()
    }
    _ => {
      self.push_error("expected " + kind_label + " name", self.peek().span)
      "<anon>"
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
  self.parse_item_with_attrs(attrs)
}

///|
fn Parser::parse_item_with_attrs(
  self : Parser,
  attrs : Array[Attribute],
) -> Item? {
  let start_span = self.peek().span
  let mut vis : Visibility = Default
  match self.peek().kind {
    Ident("pub") => {
      vis = Pub
      let _ = self.advance()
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
  let mut is_linear = false
  let mut is_affine = false
  while true {
    match self.peek().kind {
      Ident("async") | Ident("unsafe") => {
        let _ = self.advance()
      }
      Ident("linear") => {
        is_linear = true
        let _ = self.advance()
      }
      Ident("affine") => {
        is_affine = true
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
          return Some({ attrs, vis, kind: ModItem("extern"), span: start_span, })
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
      let type_params = self.parse_type_params()
      // Blood method syntax: `fn Receiver.method(...)` or `fn Receiver<T>.method<U>(...)`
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
        let extra_tp = self.parse_type_params()
        for tp in extra_tp {
          type_params.push(tp)
        }
      }
      let name = name_buf.to_string()
      let params = self.parse_param_list()
      let mut ret_type : TypeExpr? = None
      let needs : Array[TypeExpr] = []
      let fails : Array[TypeExpr] = []
      while true {
        let saved = self.pos
        self.skip_newlines()
        match self.peek().kind {
          Arrow => {
            let _ = self.advance()
            ret_type = Some(self.parse_type())
          }
          Ident("needs") => {
            let _ = self.advance()
            for t in self.parse_type_set() {
              needs.push(t)
            }
          }
          Ident("fails") => {
            let _ = self.advance()
            for t in self.parse_type_set() {
              fails.push(t)
            }
          }
          Ident("where") => self.skip_where_clause()
          Ident("from") => {
            let _ = self.advance()
            let _ = self.parse_type_set()
          }
          Ident("requires") | Ident("ensures") => {
            let _ = self.advance()
            let _ = self.parse_expr(false)
          }
          _ => {
            self.pos = saved
            break
          }
        }
      }
      let saved_before_body = self.pos
      self.skip_newlines()
      let body : Block? = if self.peek().kind == LBrace {
        Some(self.parse_block())
      } else {
        self.pos = saved_before_body
        if self.peek().kind == Semi {
          let _ = self.advance()
        }
        None
      }
      Some({
        attrs,
        vis,
        kind: FnItem({
          name,
          type_params,
          params,
          ret_type,
          needs,
          fails,
          body,
        }),
        span: start_span,
      })
    }
    Ident("struct") => {
      let _ = self.advance()
      let name = self.parse_decl_type_name("struct")
      let type_params = self.parse_type_params()
      self.skip_newlines()
      self.skip_where_clause()
      self.skip_newlines()
      let mut fields : Array[FieldDecl] = []
      let mut tuple_fields : Array[TypeExpr] = []
      if self.peek().kind == LBrace {
        fields = self.parse_field_list()
      } else if self.peek().kind == LParen {
        tuple_fields = self.parse_tuple_type_list()
      }
      Some({
        attrs,
        vis,
        kind: StructItem({
          name,
          is_linear,
          is_affine,
          type_params,
          fields,
          tuple_fields,
        }),
        span: start_span,
      })
    }
    Ident("enum") => {
      let _ = self.advance()
      let name = self.parse_decl_type_name("enum")
      let type_params = self.parse_type_params()
      self.skip_newlines()
      self.skip_where_clause()
      self.skip_newlines()
      let variants = if self.peek().kind == LBrace {
        self.parse_enum_variants()
      } else {
        []
      }
      Some({
        attrs,
        vis,
        kind: EnumItem({ name, type_params, variants, }),
        span: start_span,
      })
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
      let ty : TypeExpr? = if self.peek().kind == Colon {
        let _ = self.advance()
        Some(self.parse_type())
      } else {
        None
      }
      let value : Expr? = if self.peek().kind == Eq {
        let _ = self.advance()
        self.skip_newlines()
        Some(self.parse_expr(true))
      } else {
        None
      }
      if self.peek().kind == Semi {
        let _ = self.advance()
      }
      Some({
        attrs,
        vis,
        kind: ConstItem({ name, ty, value, }),
        span: start_span,
      })
    }
    Ident("static") => {
      let _ = self.advance()
      let is_mut = if self.peek().kind == Ident("mut") {
        let _ = self.advance()
        true
      } else {
        false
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
      let ty : TypeExpr? = if self.peek().kind == Colon {
        let _ = self.advance()
        Some(self.parse_type())
      } else {
        None
      }
      let value : Expr? = if self.peek().kind == Eq {
        let _ = self.advance()
        self.skip_newlines()
        Some(self.parse_expr(true))
      } else {
        None
      }
      if self.peek().kind == Semi {
        let _ = self.advance()
      }
      Some({
        attrs,
        vis,
        kind: StaticItem({ name, is_mut, ty, value, }),
        span: start_span,
      })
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
      let type_params = self.parse_type_params()
      let target : TypeExpr? = if self.peek().kind == Eq {
        let _ = self.advance()
        Some(self.parse_type())
      } else {
        None
      }
      if self.peek().kind == Semi {
        let _ = self.advance()
      }
      Some({
        attrs,
        vis,
        kind: TypeItem({ name, type_params, target, }),
        span: start_span,
      })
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
      let type_params = self.parse_type_params()
      while self.peek().kind != Eof && self.peek().kind != LBrace {
        let _ = self.advance()
      }
      let members = self.parse_member_block()
      Some({
        attrs,
        vis,
        kind: TraitItem({ name, type_params, members, }),
        span: start_span,
      })
    }
    Ident("impl") => {
      let _ = self.advance()
      let type_params = self.parse_type_params()
      let first_ty = self.parse_type()
      let mut trait_ref : TypeExpr? = None
      let mut target = first_ty
      if self.peek().kind == Ident("for") {
        let _ = self.advance()
        trait_ref = Some(first_ty)
        target = self.parse_type()
      }
      self.skip_newlines()
      self.skip_where_clause()
      self.skip_newlines()
      let members = self.parse_member_block()
      Some({
        attrs,
        vis,
        kind: ImplItem({ type_params, trait_ref, target, members, }),
        span: start_span,
      })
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
      let type_params = self.parse_type_params()
      self.skip_newlines()
      let members = self.parse_member_block()
      Some({
        attrs,
        vis,
        kind: EffectItem({ name, type_params, members, }),
        span: start_span,
      })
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
      let type_params = self.parse_type_params()
      let target : TypeExpr? = if self.peek().kind == Ident("for") {
        let _ = self.advance()
        Some(self.parse_type())
      } else {
        None
      }
      self.skip_newlines()
      let members = self.parse_member_block()
      Some({
        attrs,
        vis,
        kind: HandlerItem({ name, type_params, target, members, }),
        span: start_span,
      })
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
      let type_params = self.parse_type_params()
      self.skip_newlines()
      let mut fields : Array[FieldDecl] = []
      let mut tuple_fields : Array[TypeExpr] = []
      if self.peek().kind == LBrace {
        fields = self.parse_field_list()
      } else if self.peek().kind == LParen {
        tuple_fields = self.parse_tuple_type_list()
      }
      Some({
        attrs,
        vis,
        kind: ErrorItem({ name, type_params, fields, tuple_fields, }),
        span: start_span,
      })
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
      let type_params = self.parse_type_params()
      self.skip_newlines()
      let members = self.parse_member_block()
      Some({
        attrs,
        vis,
        kind: ServiceItem({ name, type_params, members, }),
        span: start_span,
      })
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
      let params = if self.peek().kind == LParen {
        self.parse_param_list()
      } else {
        []
      }
      while true {
        let saved = self.pos
        self.skip_newlines()
        match self.peek().kind {
          Ident("needs") | Ident("fails") => {
            let _ = self.advance()
            let _ = self.parse_type_set()
          }
          _ => {
            self.pos = saved
            break
          }
        }
      }
      let body = self.parse_block()
      Some({
        attrs,
        vis,
        kind: TestItem({ name, params, body, }),
        span: start_span,
      })
    }
    Ident("use") | Ident("import") => {
      let _ = self.advance()
      let path = self.parse_dotted_path()
      self.skip_until_stmt_end()
      Some({ attrs, vis, kind: UseItem({ path, }), span: start_span, })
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
      Some({ attrs, vis, kind: ModItem(name), span: start_span, })
    }
    Ident("Package") | Ident("Workspace") => {
      let _ = self.advance()
      self.skip_newlines()
      if self.peek().kind == LBrace {
        let _ = self.consume_balanced(LBrace, RBrace, "package manifest")
      }
      Some({ attrs, vis, kind: PackageItem, span: start_span, })
    }
    Ident("namespace") => {
      let _ = self.advance()
      let _ = self.parse_dotted_path()
      self.skip_until_stmt_end()
      Some({ attrs, vis, kind: ModItem("namespace"), span: start_span, })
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
/// Parse a pre-tokenized Blood token stream into a structured Surface AST `SourceFile`.
pub fn parse_tokens(tokens : Array[Token]) -> SourceFile {
  let toks = if tokens.length() == 0 {
    [{ kind: Eof, span: { start: 0, end: 0, line: 1, col: 1, }, }]
  } else if tokens[tokens.length() - 1].kind != Eof {
    let copy = tokens.copy()
    let last_span = tokens[tokens.length() - 1].span
    copy.push({
      kind: Eof,
      span: {
        start: last_span.end,
        end: last_span.end,
        line: last_span.line,
        col: last_span.col,
      },
    })
    copy
  } else {
    tokens
  }
  let p = Parser::new(toks)
  for tok in toks {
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
  { namespace_path, items, errors: p.errors, }
}

///|
/// Parse a Blood source file into a structured Surface AST `SourceFile`.
pub fn parse(
  source : String,
  dialect~ : BloodDialect = BloodDialect::latest(),
) -> SourceFile {
  parse_tokens(tokenize(source, dialect~))
}
