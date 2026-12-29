///|
fn emit_indent(buf : StringBuilder, indent : Int) -> Unit {
  for i = 0; i < indent; i = i + 1 {
    buf.write_string("  ")
  }
}

///|
fn emit_block_stmts(buf : StringBuilder, blk : @ir.Block, indent : Int) -> Unit {
  if blk.stmts.length() == 0 {
    emit_indent(buf, indent)
    buf.write_string("()\n")
    return
  }
  for stmt in blk.stmts {
    emit_stmt(buf, stmt, indent)
  }
}

///|
fn emit_stmt(buf : StringBuilder, stmt : @ir.Stmt, indent : Int) -> Unit {
  match stmt {
    Let(pat, is_mut, ty, init_opt, else_opt) => {
      emit_indent(buf, indent)
      buf.write_string("let ")
      if is_mut {
        buf.write_string("mut ")
      }
      emit_pattern(buf, pat)
      if ty != @ir.Infer {
        buf.write_string(" : ")
        buf.write_string(emit_type(ty))
      }
      match init_opt {
        Some(init) => {
          buf.write_string(" = ")
          emit_expr(buf, init, indent)
        }
        None => ()
      }
      match else_opt {
        Some(eb) => {
          buf.write_string(" // else-block desugared\n")
          let _ = eb
          return
        }
        None => ()
      }
      buf.write_char('\n')
    }
    TryFinally(body, defers) => {
      emit_indent(buf, indent)
      buf.write_string("let _defer_res = try {\n")
      emit_block_stmts(buf, body, indent + 1)
      emit_indent(buf, indent)
      buf.write_string("} catch {\n")
      emit_indent(buf, indent + 1)
      buf.write_string("_err => {\n")
      for d in defers {
        emit_indent(buf, indent + 2)
        emit_expr(buf, d, indent + 2)
        buf.write_char('\n')
      }
      emit_indent(buf, indent + 2)
      buf.write_string("raise _err\n")
      emit_indent(buf, indent + 1)
      buf.write_string("}\n")
      emit_indent(buf, indent)
      buf.write_string("}\n")
      for d in defers {
        emit_indent(buf, indent)
        emit_expr(buf, d, indent)
        buf.write_char('\n')
      }
      emit_indent(buf, indent)
      buf.write_string("_defer_res\n")
    }
    Assign(op, lhs, rhs) => {
      emit_indent(buf, indent)
      emit_expr(buf, lhs, indent)
      buf.write_char(' ')
      buf.write_string(op)
      buf.write_char(' ')
      emit_expr(buf, rhs, indent)
      buf.write_char('\n')
    }
    Return(e_opt) => {
      emit_indent(buf, indent)
      buf.write_string("return")
      match e_opt {
        Some(e) => {
          buf.write_char(' ')
          emit_expr(buf, e, indent)
        }
        None => ()
      }
      buf.write_char('\n')
    }
    Break(_, e_opt) => {
      emit_indent(buf, indent)
      buf.write_string("break")
      match e_opt {
        Some(e) => {
          buf.write_char(' ')
          emit_expr(buf, e, indent)
        }
        None => ()
      }
      buf.write_char('\n')
    }
    Continue(_) => {
      emit_indent(buf, indent)
      buf.write_string("continue\n")
    }
    While(_, cond, body) => {
      emit_indent(buf, indent)
      buf.write_string("while ")
      emit_expr(buf, cond, indent)
      buf.write_string(" {\n")
      emit_block_stmts(buf, body, indent + 1)
      emit_indent(buf, indent)
      buf.write_string("}\n")
    }
    WhileLet(_, pat, expr, body) => {
      emit_indent(buf, indent)
      buf.write_string("while true {\n")
      emit_indent(buf, indent + 1)
      buf.write_string("match ")
      emit_expr(buf, expr, indent + 1)
      buf.write_string(" {\n")
      emit_indent(buf, indent + 2)
      emit_pattern(buf, pat)
      buf.write_string(" => {\n")
      emit_block_stmts(buf, body, indent + 3)
      emit_indent(buf, indent + 2)
      buf.write_string("}\n")
      emit_indent(buf, indent + 2)
      buf.write_string("_ => break\n")
      emit_indent(buf, indent + 1)
      buf.write_string("}\n")
      emit_indent(buf, indent)
      buf.write_string("}\n")
    }
    For(_, pat, iter, body) => {
      emit_indent(buf, indent)
      buf.write_string("for ")
      emit_pattern(buf, pat)
      buf.write_string(" in ")
      emit_expr(buf, iter, indent)
      buf.write_string(" {\n")
      emit_block_stmts(buf, body, indent + 1)
      emit_indent(buf, indent)
      buf.write_string("}\n")
    }
    Loop(_, body) => {
      emit_indent(buf, indent)
      buf.write_string("while true {\n")
      emit_block_stmts(buf, body, indent + 1)
      emit_indent(buf, indent)
      buf.write_string("}\n")
    }
    ExprStmt(e) => {
      emit_indent(buf, indent)
      emit_expr(buf, e, indent)
      buf.write_char('\n')
    }
  }
}

///|
fn emit_pattern(buf : StringBuilder, pat : @ir.Pattern) -> Unit {
  match pat {
    PatWildcard => buf.write_char('_')
    PatRest => buf.write_string("..")
    PatIdent(name, _) => buf.write_string(escape_ident(name))
    PatLiteral(e) => emit_expr(buf, e, 0)
    PatVariant(enum_name, variant_name, args, fields, has_rest) => {
      if enum_name.length() > 0 {
        buf.write_string(enum_name)
        buf.write_string("::")
      }
      buf.write_string(variant_name)
      if args.length() > 0 {
        buf.write_char('(')
        for i = 0; i < args.length(); i = i + 1 {
          if i > 0 {
            buf.write_string(", ")
          }
          emit_pattern(buf, args[i])
        }
        buf.write_char(')')
      } else if fields.length() > 0 || has_rest {
        buf.write_char('(')
        for i = 0; i < fields.length(); i = i + 1 {
          if i > 0 {
            buf.write_string(", ")
          }
          buf.write_string(escape_ident(fields[i].0))
          buf.write_string("=")
          emit_pattern(buf, fields[i].1)
        }
        if has_rest {
          if fields.length() > 0 {
            buf.write_string(", ")
          }
          buf.write_string("..")
        }
        buf.write_char(')')
      }
    }
    PatTuple(ps) => {
      buf.write_char('(')
      for i = 0; i < ps.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        emit_pattern(buf, ps[i])
      }
      buf.write_char(')')
    }
    PatArray(ps) => {
      buf.write_char('[')
      for i = 0; i < ps.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        emit_pattern(buf, ps[i])
      }
      buf.write_char(']')
    }
    PatRange(s, e, inc) => {
      match s {
        Some(x) => emit_expr(buf, x, 0)
        None => ()
      }
      if inc {
        buf.write_string("..=")
      } else {
        buf.write_string("..<")
      }
      match e {
        Some(x) => emit_expr(buf, x, 0)
        None => ()
      }
    }
    PatOr(ps) =>
      for i = 0; i < ps.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(" | ")
        }
        emit_pattern(buf, ps[i])
      }
  }
}

///|
fn emit_expr(buf : StringBuilder, expr : @ir.Expr, indent : Int) -> Unit {
  match expr {
    IntLit(s) => buf.write_string(s)
    FloatLit(s) => buf.write_string(s)
    StringLit(s) => {
      buf.write_char('"')
      buf.write_string(s)
      buf.write_char('"')
    }
    StringInterp(parts) => {
      buf.write_char('"')
      for p in parts {
        match p {
          InterpLit(s) => buf.write_string(s)
          InterpExpr(e) => {
            buf.write_string("\\{")
            emit_expr(buf, e, indent)
            buf.write_char('}')
          }
        }
      }
      buf.write_char('"')
    }
    BytesLit(s) => {
      buf.write_string("b\"")
      buf.write_string(s)
      buf.write_char('"')
    }
    CharLit(s) => {
      buf.write_char('\'')
      buf.write_string(s)
      buf.write_char('\'')
    }
    BoolLit(b) => buf.write_string(if b { "true" } else { "false" })
    UnitLit => buf.write_string("()")
    Var(name) => buf.write_string(escape_ident(name))
    EnumCtor(enum_name, variant_name) => {
      if enum_name.length() > 0 {
        buf.write_string(enum_name)
        buf.write_string("::")
      }
      buf.write_string(variant_name)
    }
    Unary(op, inner) => {
      if op == "mut" || op == "&" || op == "&mut" || op == "*" {
        emit_expr(buf, inner, indent)
      } else {
        buf.write_string(op)
        emit_expr(buf, inner, indent)
      }
    }
    Binary(op, lhs, rhs) => {
      buf.write_char('(')
      emit_expr(buf, lhs, indent)
      buf.write_char(' ')
      buf.write_string(op)
      buf.write_char(' ')
      emit_expr(buf, rhs, indent)
      buf.write_char(')')
    }
    Call(callee, _, args) => {
      emit_expr(buf, callee, indent)
      buf.write_char('(')
      for i = 0; i < args.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        let a = args[i]
        match a.label {
          Some(lbl) => {
            buf.write_string(escape_ident(lbl))
            buf.write_char('=')
          }
          None => ()
        }
        if a.by_ref {
          buf.write_string("Ref::new(")
          emit_expr(buf, a.value, indent)
          buf.write_char(')')
        } else {
          emit_expr(buf, a.value, indent)
        }
      }
      buf.write_char(')')
    }
    Field(recv, name) => {
      emit_expr(buf, recv, indent)
      buf.write_char('.')
      buf.write_string(escape_ident(name))
    }
    Index(recv, idx) => {
      emit_expr(buf, recv, indent)
      buf.write_char('[')
      emit_expr(buf, idx, indent)
      buf.write_char(']')
    }
    Cast(inner, ty) => {
      buf.write_char('(')
      emit_expr(buf, inner, indent)
      buf.write_string(" : ")
      buf.write_string(emit_type(ty))
      buf.write_char(')')
    }
    IsPattern(inner, pat) => {
      buf.write_char('(')
      emit_expr(buf, inner, indent)
      buf.write_string(" is ")
      emit_pattern(buf, pat)
      buf.write_char(')')
    }
    TupleExpr(es) => {
      buf.write_char('(')
      for i = 0; i < es.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        emit_expr(buf, es[i], indent)
      }
      buf.write_char(')')
    }
    ArrayLit(es) => {
      buf.write_char('[')
      for i = 0; i < es.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        emit_expr(buf, es[i], indent)
      }
      buf.write_char(']')
    }
    ArrayRepeat(val, len) => {
      buf.write_string("Array::make(")
      emit_expr(buf, len, indent)
      buf.write_string(", ")
      emit_expr(buf, val, indent)
      buf.write_char(')')
    }
    ListComp(body, pat, iter, guard_opt) => {
      buf.write_string("{ let _out = []; for ")
      emit_pattern(buf, pat)
      buf.write_string(" in ")
      emit_expr(buf, iter, indent)
      buf.write_string(" { ")
      match guard_opt {
        Some(g) => {
          buf.write_string("if ")
          emit_expr(buf, g, indent)
          buf.write_string(" { _out.push(")
          emit_expr(buf, body, indent)
          buf.write_string(") }")
        }
        None => {
          buf.write_string("_out.push(")
          emit_expr(buf, body, indent)
          buf.write_char(')')
        }
      }
      buf.write_string(" }; _out }")
    }
    StructLit(name, fields, spread) => {
      buf.write_string("{ ")
      match spread {
        Some(s) => {
          buf.write_string("..")
          emit_expr(buf, s, indent)
          if fields.length() > 0 {
            buf.write_string(", ")
          }
        }
        None => ()
      }
      for i = 0; i < fields.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        buf.write_string(escape_ident(fields[i].0))
        match fields[i].1 {
          Some(v) => {
            buf.write_string(": ")
            emit_expr(buf, v, indent)
          }
          None => ()
        }
      }
      buf.write_string(" : ")
      buf.write_string(name)
      buf.write_string(" }")
    }
    BlockExpr(blk) => {
      buf.write_string("{\n")
      emit_block_stmts(buf, blk, indent + 1)
      emit_indent(buf, indent)
      buf.write_char('}')
    }
    If(cond, tb, eb_opt) => {
      buf.write_string("if ")
      emit_expr(buf, cond, indent)
      buf.write_string(" {\n")
      emit_block_stmts(buf, tb, indent + 1)
      emit_indent(buf, indent)
      buf.write_char('}')
      match eb_opt {
        Some(eb) => {
          buf.write_string(" else ")
          emit_expr(buf, eb, indent)
        }
        None => ()
      }
    }
    IfLet(pat, scrut, tb, eb_opt) => {
      buf.write_string("match ")
      emit_expr(buf, scrut, indent)
      buf.write_string(" {\n")
      emit_indent(buf, indent + 1)
      emit_pattern(buf, pat)
      buf.write_string(" => {\n")
      emit_block_stmts(buf, tb, indent + 2)
      emit_indent(buf, indent + 1)
      buf.write_string("}\n")
      emit_indent(buf, indent + 1)
      buf.write_string("_ => ")
      match eb_opt {
        Some(eb) => emit_expr(buf, eb, indent + 1)
        None => buf.write_string("()")
      }
      buf.write_char('\n')
      emit_indent(buf, indent)
      buf.write_char('}')
    }
    Match(scrut, arms) => {
      buf.write_string("match ")
      emit_expr(buf, scrut, indent)
      buf.write_string(" {\n")
      for arm in arms {
        emit_indent(buf, indent + 1)
        emit_pattern(buf, arm.pat)
        match arm.guard_expr {
          Some(g) => {
            buf.write_string(" if ")
            emit_expr(buf, g, indent + 1)
          }
          None => ()
        }
        buf.write_string(" => ")
        emit_expr(buf, arm.body, indent + 1)
        buf.write_char('\n')
      }
      emit_indent(buf, indent)
      buf.write_char('}')
    }
    TryCatch(body, arms) => {
      buf.write_string("try {\n")
      emit_block_stmts(buf, body, indent + 1)
      emit_indent(buf, indent)
      buf.write_string("} catch {\n")
      for arm in arms {
        emit_indent(buf, indent + 1)
        match arm.pat {
          Some(p) => emit_pattern(buf, p)
          None => buf.write_char('_')
        }
        buf.write_string(" => ")
        emit_expr(buf, arm.body, indent + 1)
        buf.write_char('\n')
      }
      emit_indent(buf, indent)
      buf.write_char('}')
    }
    TryResult(inner) => {
      buf.write_string("(try? ")
      emit_expr(buf, inner, indent)
      buf.write_char(')')
    }
    Raise(inner) => {
      buf.write_string("raise ")
      emit_expr(buf, inner, indent)
    }
    Propagate(inner) => emit_expr(buf, inner, indent)
    Assert(inner) => {
      buf.write_string("if !(")
      emit_expr(buf, inner, indent)
      buf.write_string(") { abort(\"assertion failed\") }")
    }
    WithContext(_, body) => {
      buf.write_string("{\n")
      emit_block_stmts(buf, body, indent + 1)
      emit_indent(buf, indent)
      buf.write_char('}')
    }
    Perform(inner) => emit_expr(buf, inner, indent)
    Resume(inner_opt) =>
      match inner_opt {
        Some(e) => emit_expr(buf, e, indent)
        None => buf.write_string("()")
      }
    Closure(params, ret, body) => {
      buf.write_string("fn(")
      for i = 0; i < params.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        buf.write_string(escape_ident(params[i].name))
        if params[i].ty != @ir.Infer {
          buf.write_string(" : ")
          buf.write_string(emit_type(params[i].ty))
        }
      }
      buf.write_char(')')
      if ret != @ir.Infer {
        buf.write_string(" -> ")
        buf.write_string(emit_type(ret))
      }
      buf.write_string(" { ")
      emit_expr(buf, body, indent)
      buf.write_string(" }")
    }
    Range(s, e, inc) => {
      match s {
        Some(x) => emit_expr(buf, x, indent)
        None => buf.write_char('0')
      }
      if inc {
        buf.write_string("..=")
      } else {
        buf.write_string("..<")
      }
      match e {
        Some(x) => emit_expr(buf, x, indent)
        None => ()
      }
    }
    ReturnExpr(e_opt) => {
      buf.write_string("return")
      match e_opt {
        Some(e) => {
          buf.write_char(' ')
          emit_expr(buf, e, indent)
        }
        None => ()
      }
    }
    BreakExpr(_, e_opt) => {
      buf.write_string("break")
      match e_opt {
        Some(e) => {
          buf.write_char(' ')
          emit_expr(buf, e, indent)
        }
        None => ()
      }
    }
    ContinueExpr(_) => buf.write_string("continue")
    WhileExpr(_, cond, body) => {
      buf.write_string("while ")
      emit_expr(buf, cond, indent)
      buf.write_string(" {\n")
      emit_block_stmts(buf, body, indent + 1)
      emit_indent(buf, indent)
      buf.write_char('}')
    }
    ForExpr(_, pat, iter, body) => {
      buf.write_string("for ")
      emit_pattern(buf, pat)
      buf.write_string(" in ")
      emit_expr(buf, iter, indent)
      buf.write_string(" {\n")
      emit_block_stmts(buf, body, indent + 1)
      emit_indent(buf, indent)
      buf.write_char('}')
    }
    LoopExpr(_, body) => {
      buf.write_string("while true {\n")
      emit_block_stmts(buf, body, indent + 1)
      emit_indent(buf, indent)
      buf.write_char('}')
    }
  }
}
