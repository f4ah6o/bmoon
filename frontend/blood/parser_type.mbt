///|
fn Parser::peek_is_gt(self : Parser) -> Bool {
  self.gt_pending > 0 || self.peek().kind == Gt || self.peek().kind == Shr
}

///|
fn Parser::consume_gt(self : Parser) -> Bool {
  if self.gt_pending > 0 {
    self.gt_pending = self.gt_pending - 1
    return true
  }
  match self.peek().kind {
    Gt => {
      let _ = self.advance()
      true
    }
    Shr => {
      let _ = self.advance()
      self.gt_pending = 1
      true
    }
    _ => false
  }
}

///|
fn Parser::parse_type_params(self : Parser) -> Array[TypeParam] {
  let params : Array[TypeParam] = []
  if self.peek().kind != Lt {
    return params
  }
  let open_tok = self.advance()
  while true {
    self.skip_newlines()
    if self.peek_is_gt() {
      let _ = self.consume_gt()
      break
    }
    if self.peek().kind == Eof {
      self.push_error("unclosed type parameter list '<'", open_tok.span)
      break
    }
    let p_span = self.peek().span
    // Support const generic parameter: `const N: usize`
    if self.peek().kind == Ident("const") {
      let _ = self.advance()
    }
    let name = match self.peek().kind {
      Ident(n) => {
        let _ = self.advance()
        n
      }
      _ => {
        self.push_error("expected type parameter name", self.peek().span)
        let _ = self.advance()
        "<err>"
      }
    }
    let bounds : Array[TypeExpr] = []
    if self.peek().kind == Colon {
      let _ = self.advance()
      if self.peek().kind == Question {
        let _ = self.advance()
      }
      bounds.push(self.parse_type())
      while self.peek().kind == Plus {
        let _ = self.advance()
        if self.peek().kind == Question {
          let _ = self.advance()
        }
        bounds.push(self.parse_type())
      }
    }
    if self.peek().kind == Eq {
      let _ = self.advance()
      let _ = self.parse_type()
    }
    params.push({ name, bounds, span: p_span, })
    self.skip_newlines()
    if self.peek_is_gt() {
      let _ = self.consume_gt()
      break
    } else if self.peek().kind == Comma {
      let _ = self.advance()
    } else {
      self.push_error(
        "expected ',' or '>' in type parameters",
        self.peek().span,
      )
      let _ = self.advance()
    }
  }
  params
}

///|
fn Parser::parse_type_args(self : Parser) -> Array[TypeExpr] {
  let args : Array[TypeExpr] = []
  if self.peek().kind != Lt {
    return args
  }
  let open_tok = self.advance()
  while true {
    self.skip_newlines()
    if self.peek_is_gt() {
      let _ = self.consume_gt()
      break
    }
    if self.peek().kind == Eof {
      self.push_error("unclosed type argument list '<'", open_tok.span)
      break
    }
    // Support integer literal const generic arguments like `Array<u8, 16>`
    match self.peek().kind {
      IntLit(n) => {
        let _ = self.advance()
        args.push(Named([n], []))
      }
      _ => args.push(self.parse_type())
    }
    self.skip_newlines()
    if self.peek_is_gt() {
      let _ = self.consume_gt()
      break
    } else if self.peek().kind == Comma {
      let _ = self.advance()
    } else {
      self.push_error("expected ',' or '>' in type arguments", self.peek().span)
      break
    }
  }
  args
}

///|
fn Parser::parse_type(self : Parser) -> TypeExpr {
  self.parse_type_with_arrow(true)
}

///|
fn Parser::parse_type_with_arrow(self : Parser, allow_arrow : Bool) -> TypeExpr {
  self.skip_newlines()
  // The normalized tuple type loses the distinction between (A, B) and ((A, B)).
  let mut arrow_params : Array[TypeExpr]? = None
  let mut ty : TypeExpr = match self.peek().kind {
    Ident("mut") => {
      let _ = self.advance()
      Ref(true, self.parse_type_with_arrow(false))
    }
    Ident("own") | Ident("linear") | Ident("affine") | Ident("view") => {
      let _ = self.advance()
      self.parse_type_with_arrow(false)
    }
    Amp => {
      let _ = self.advance()
      let is_mut = if self.peek().kind == Ident("mut") {
        let _ = self.advance()
        true
      } else {
        false
      }
      Ref(is_mut, self.parse_type_with_arrow(false))
    }
    Star => {
      let _ = self.advance()
      let is_mut = if self.peek().kind == Ident("mut") {
        let _ = self.advance()
        true
      } else if self.peek().kind == Ident("const") {
        let _ = self.advance()
        false
      } else {
        false
      }
      Ref(is_mut, self.parse_type_with_arrow(false))
    }
    LParen => {
      let open_tok = self.advance()
      self.skip_newlines()
      if self.peek().kind == RParen {
        let _ = self.advance()
        arrow_params = Some([])
        Unit
      } else {
        let elems : Array[TypeExpr] = []
        let mut is_tuple = false
        while true {
          self.skip_newlines()
          if self.peek().kind == RParen {
            let _ = self.advance()
            break
          }
          if self.peek().kind == Eof {
            self.push_error("unclosed '(' in type", open_tok.span)
            break
          }
          elems.push(self.parse_type())
          self.skip_newlines()
          if self.peek().kind == Comma {
            is_tuple = true
            let _ = self.advance()
          } else if self.peek().kind == RParen {
            let _ = self.advance()
            break
          } else {
            self.push_error(
              "expected ',' or ')' in tuple type",
              self.peek().span,
            )
            break
          }
        }
        arrow_params = Some(elems)
        if !is_tuple && elems.length() == 1 {
          elems[0]
        } else {
          Tuple(elems)
        }
      }
    }
    LBracket => {
      let open_tok = self.advance()
      self.skip_newlines()
      let elem = self.parse_type()
      self.skip_newlines()
      if self.peek().kind == Semi {
        let _ = self.advance()
        let len_expr = self.parse_expr(false)
        self.skip_newlines()
        if self.peek().kind == RBracket {
          let _ = self.advance()
        } else {
          self.push_error("expected ']' in array type", open_tok.span)
        }
        Array(elem, len_expr)
      } else {
        if self.peek().kind == RBracket {
          let _ = self.advance()
        } else {
          self.push_error("expected ']' in slice type", open_tok.span)
        }
        Slice(elem)
      }
    }
    Ident("fn") => {
      let _ = self.advance()
      let param_tys : Array[TypeExpr] = []
      if self.peek().kind == LParen {
        let _ = self.advance()
        while true {
          self.skip_newlines()
          if self.peek().kind == RParen {
            let _ = self.advance()
            break
          }
          if self.peek().kind == Eof {
            break
          }
          // Allow optional parameter name `x: T` or bare `T`
          if self.peek().kind == Ident("mut") ||
            self.peek().kind == Ident("move") {
            let _ = self.advance()
          }
          let saved = self.pos
          match self.peek().kind {
            Ident(_) => {
              let _ = self.advance()
              if self.peek().kind == Colon {
                let _ = self.advance()
                param_tys.push(self.parse_type())
              } else {
                self.pos = saved
                param_tys.push(self.parse_type())
              }
            }
            _ => param_tys.push(self.parse_type())
          }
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
      }
      let ret : TypeExpr? = if self.peek().kind == Arrow {
        let _ = self.advance()
        Some(self.parse_type())
      } else {
        None
      }
      let needs : Array[TypeExpr] = []
      let fails : Array[TypeExpr] = []
      while self.peek().kind == Ident("needs") ||
            self.peek().kind == Ident("fails") {
        let is_needs = self.peek().kind == Ident("needs")
        let _ = self.advance()
        let list = self.parse_type_set()
        if is_needs {
          for t in list {
            needs.push(t)
          }
        } else {
          for t in list {
            fails.push(t)
          }
        }
      }
      FnType(param_tys, ret, needs, fails)
    }
    Ident("_") => {
      let _ = self.advance()
      Infer
    }
    Bang => {
      let _ = self.advance()
      Named(["!"], [])
    }
    Ident(_) => {
      let path = self.parse_dotted_path()
      let args = if self.peek().kind == Lt {
        self.parse_type_args()
      } else {
        []
      }
      Named(path, args)
    }
    _ => {
      self.push_error("expected type", self.peek().span)
      Infer
    }
  }
  while self.peek().kind == Question {
    let _ = self.advance()
    ty = Optional(ty)
    arrow_params = None
  }
  if allow_arrow && self.peek().kind == Arrow {
    let _ = self.advance()
    let params = match arrow_params {
      Some(elems) => elems
      None => [ty]
    }
    let ret = self.parse_type()
    let needs : Array[TypeExpr] = []
    let fails : Array[TypeExpr] = []
    while true {
      let saved = self.pos
      self.skip_newlines()
      match self.peek().kind {
        Ident("from") => {
          let _ = self.advance()
          let _ = self.parse_type_set()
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
        _ => {
          self.pos = saved
          break
        }
      }
    }
    FnType(params, Some(ret), needs, fails)
  } else {
    ty
  }
}

///|
/// Parse `{ Type1, Type2, ... }` or a single `Type` after `needs` / `fails`.
fn Parser::parse_type_set(self : Parser) -> Array[TypeExpr] {
  self.skip_newlines()
  let out : Array[TypeExpr] = []
  if self.peek().kind == LBrace {
    let open_tok = self.advance()
    while true {
      self.skip_newlines()
      if self.peek().kind == RBrace {
        let _ = self.advance()
        break
      }
      if self.peek().kind == Eof {
        self.push_error("unclosed '{' in needs/fails clause", open_tok.span)
        break
      }
      out.push(self.parse_type())
      self.skip_newlines()
      if self.peek().kind == Comma {
        let _ = self.advance()
      } else if self.peek().kind == RBrace {
        let _ = self.advance()
        break
      } else {
        // Allow newline-separated entries without comma
        continue
      }
    }
  } else {
    out.push(self.parse_type())
  }
  out
}

///|
fn Parser::parse_param_list(self : Parser) -> Array[Param] {
  let params : Array[Param] = []
  let open_tok = self.peek()
  if open_tok.kind != LParen {
    self.push_error("expected '(' for parameter list", open_tok.span)
    return params
  }
  let _ = self.advance()
  while true {
    self.skip_newlines()
    if self.peek().kind == RParen {
      let _ = self.advance()
      break
    }
    if self.peek().kind == Eof {
      self.push_error("unclosed parameter list '('", open_tok.span)
      break
    }
    let p_span = self.peek().span
    // Skip optional parameter attributes like @unused
    if self.peek().kind == At {
      let _ = self.parse_attributes()
    }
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
        Amp => {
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
      _ => {
        self.push_error("expected parameter name", self.peek().span)
        let _ = self.advance()
        "<err>"
      }
    }
    let is_self = name == "self"
    let ty : TypeExpr? = if self.peek().kind == Colon {
      let _ = self.advance()
      Some(self.parse_type())
    } else {
      None
    }
    // Optional default parameter value `= expr`
    let default_val : Expr? = if self.peek().kind == Eq {
      let _ = self.advance()
      Some(self.parse_expr(true))
    } else {
      None
    }
    params.push({
      name,
      is_mut,
      is_move,
      is_self,
      ty,
      default_val,
      span: p_span,
    })
    self.skip_newlines()
    if self.peek().kind == Comma {
      let _ = self.advance()
    } else if self.peek().kind == RParen {
      let _ = self.advance()
      break
    } else {
      self.push_error("expected ',' or ')' in parameter list", self.peek().span)
      break
    }
  }
  params
}

///|
/// Speculatively parse `<Type, ...>` in expression position.
/// Succeeds only if followed by `(`, `.`, `::`, or `{`.
fn Parser::try_parse_expr_type_args(self : Parser) -> Array[TypeExpr]? {
  if self.peek().kind != Lt {
    return None
  }
  let saved_pos = self.pos
  let saved_gt = self.gt_pending
  let saved_errs = self.errors.length()
  let args = self.parse_type_args()
  if self.errors.length() > saved_errs {
    self.pos = saved_pos
    self.gt_pending = saved_gt
    while self.errors.length() > saved_errs {
      let _ = self.errors.pop()
    }
    return None
  }
  match self.peek().kind {
    LParen | Dot | ColonColon | LBrace => Some(args)
    _ => {
      self.pos = saved_pos
      self.gt_pending = saved_gt
      None
    }
  }
}
