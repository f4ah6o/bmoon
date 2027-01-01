// Explicit compatibility transforms for context-dot-dev/blood-browser JS engine.
// ONLY invoked when CompileOptions.compat_mode == CompatMode::BloodBrowserJs.

///|
fn rename_ty(ty : @ir.TypeRef, tmap : Map[String, String]) -> @ir.TypeRef {
  match ty {
    Array(e) => Array(rename_ty(e, tmap))
    FixedArray(e, n) => FixedArray(rename_ty(e, tmap), n)
    Tuple(es) => Tuple(es.map(fn(x) { rename_ty(x, tmap) }))
    Option(e) => Option(rename_ty(e, tmap))
    Ref(e) => Ref(rename_ty(e, tmap))
    Fn(ps, r, effs, errs) =>
      Fn(
        ps.map(fn(x) { rename_ty(x, tmap) }),
        rename_ty(r, tmap),
        effs,
        errs.map(fn(e) {
          match tmap.get(e) {
            Some(ne) => ne
            None => e
          }
        }),
      )
    Named(n, args) => {
      let nn = match tmap.get(n) {
        Some(x) => x
        None => n
      }
      Named(nn, args.map(fn(x) { rename_ty(x, tmap) }))
    }
    _ => ty
  }
}

///|
fn rename_pat(
  p : @ir.Pattern,
  tmap : Map[String, String],
  vmap : Map[String, String],
  locals : Map[String, Bool],
) -> @ir.Pattern {
  match p {
    PatLiteral(e) => PatLiteral(rename_expr(e, tmap, vmap, locals))
    PatVariant(en, vn, args, fields, rest) => {
      let nen = match tmap.get(en) {
        Some(x) => x
        None => en
      }
      let nvn = if en.length() == 0 {
        match tmap.get(vn) {
          Some(x) => x
          None => vn
        }
      } else {
        vn
      }
      PatVariant(
        nen,
        nvn,
        args.map(fn(a) { rename_pat(a, tmap, vmap, locals) }),
        fields.map(fn(f) { (f.0, rename_pat(f.1, tmap, vmap, locals)) }),
        rest,
      )
    }
    PatTuple(ps) =>
      PatTuple(ps.map(fn(x) { rename_pat(x, tmap, vmap, locals) }))
    PatArray(ps) =>
      PatArray(ps.map(fn(x) { rename_pat(x, tmap, vmap, locals) }))
    PatRange(s, e, inc) =>
      PatRange(
        s.map(fn(x) { rename_expr(x, tmap, vmap, locals) }),
        e.map(fn(x) { rename_expr(x, tmap, vmap, locals) }),
        inc,
      )
    PatOr(ps) => PatOr(ps.map(fn(x) { rename_pat(x, tmap, vmap, locals) }))
    _ => p
  }
}

///|
fn collect_pat_locals(p : @ir.Pattern, out : Map[String, Bool]) -> Unit {
  match p {
    PatIdent(n, _) => out[n] = true
    PatVariant(_, _, args, fields, _) => {
      for a in args {
        collect_pat_locals(a, out)
      }
      for f in fields {
        collect_pat_locals(f.1, out)
      }
    }
    PatTuple(ps) | PatArray(ps) | PatOr(ps) =>
      for x in ps {
        collect_pat_locals(x, out)
      }
    _ => ()
  }
}

///|
fn collect_block_locals(b : @ir.Block, out : Map[String, Bool]) -> Unit {
  for s in b.stmts {
    match s {
      Let(p, _, _, _, eb) => {
        collect_pat_locals(p, out)
        match eb {
          Some(blk) => collect_block_locals(blk, out)
          None => ()
        }
      }
      TryFinally(_, body, _) => collect_block_locals(body, out)
      While(_, _, body) | Loop(_, body) => collect_block_locals(body, out)
      WhileLet(_, p, _, body) | For(_, p, _, body) => {
        collect_pat_locals(p, out)
        collect_block_locals(body, out)
      }
      _ => ()
    }
  }
}

///|
fn rename_expr(
  e : @ir.Expr,
  tmap : Map[String, String],
  vmap : Map[String, String],
  locals : Map[String, Bool],
) -> @ir.Expr {
  match e {
    Var(n) =>
      if !locals.contains(n) {
        match vmap.get(n) {
          Some(nn) => Var(nn)
          None =>
            match tmap.get(n) {
              Some(nt) => Var(nt)
              None => e
            }
        }
      } else {
        e
      }
    EnumCtor(en, vn) => {
      let nen = match tmap.get(en) {
        Some(x) => x
        None => en
      }
      let nvn = if en.length() == 0 {
        match tmap.get(vn) {
          Some(x) => x
          None => vn
        }
      } else {
        vn
      }
      EnumCtor(nen, nvn)
    }
    StringInterp(parts) =>
      StringInterp(
        parts.map(fn(p) {
          match p {
            InterpLit(_) => p
            InterpExpr(x) => InterpExpr(rename_expr(x, tmap, vmap, locals))
          }
        }),
      )
    Unary(op, x) => Unary(op, rename_expr(x, tmap, vmap, locals))
    Binary(op, a, b) =>
      Binary(
        op,
        rename_expr(a, tmap, vmap, locals),
        rename_expr(b, tmap, vmap, locals),
      )
    Call(callee, targs, args) =>
      Call(
        rename_expr(callee, tmap, vmap, locals),
        targs.map(fn(t) { rename_ty(t, tmap) }),
        args.map(fn(a) {
          { ..a, value: rename_expr(a.value, tmap, vmap, locals), }
        }),
      )
    Field(recv, fname) => Field(rename_expr(recv, tmap, vmap, locals), fname)
    Index(a, b) =>
      Index(
        rename_expr(a, tmap, vmap, locals),
        rename_expr(b, tmap, vmap, locals),
      )
    Cast(x, ty) => Cast(rename_expr(x, tmap, vmap, locals), rename_ty(ty, tmap))
    IsPattern(x, p) =>
      IsPattern(
        rename_expr(x, tmap, vmap, locals),
        rename_pat(p, tmap, vmap, locals),
      )
    TupleExpr(es) =>
      TupleExpr(es.map(fn(x) { rename_expr(x, tmap, vmap, locals) }))
    ArrayLit(es) =>
      ArrayLit(es.map(fn(x) { rename_expr(x, tmap, vmap, locals) }))
    ArrayRepeat(a, b) =>
      ArrayRepeat(
        rename_expr(a, tmap, vmap, locals),
        rename_expr(b, tmap, vmap, locals),
      )
    ListComp(body, pat, iter, g) =>
      ListComp(
        rename_expr(body, tmap, vmap, locals),
        rename_pat(pat, tmap, vmap, locals),
        rename_expr(iter, tmap, vmap, locals),
        g.map(fn(x) { rename_expr(x, tmap, vmap, locals) }),
      )
    StructLit(n, fields, spread) => {
      let nn = match tmap.get(n) {
        Some(x) => x
        None => n
      }
      StructLit(
        nn,
        fields.map(fn(f) {
          (f.0, f.1.map(fn(x) { rename_expr(x, tmap, vmap, locals) }))
        }),
        spread.map(fn(x) { rename_expr(x, tmap, vmap, locals) }),
      )
    }
    BlockExpr(blk) => BlockExpr(rename_block(blk, tmap, vmap, locals))
    If(c, tb, eb) =>
      If(
        rename_expr(c, tmap, vmap, locals),
        rename_block(tb, tmap, vmap, locals),
        eb.map(fn(x) { rename_expr(x, tmap, vmap, locals) }),
      )
    IfLet(p, c, tb, eb) =>
      IfLet(
        rename_pat(p, tmap, vmap, locals),
        rename_expr(c, tmap, vmap, locals),
        rename_block(tb, tmap, vmap, locals),
        eb.map(fn(x) { rename_expr(x, tmap, vmap, locals) }),
      )
    Match(s, arms) =>
      Match(
        rename_expr(s, tmap, vmap, locals),
        arms.map(fn(a) {
          {
            pat: rename_pat(a.pat, tmap, vmap, locals),
            guard_expr: a.guard_expr.map(fn(x) {
              rename_expr(x, tmap, vmap, locals)
            }),
            body: rename_expr(a.body, tmap, vmap, locals),
          }
        }),
      )
    TryCatch(blk, arms) =>
      TryCatch(
        rename_block(blk, tmap, vmap, locals),
        arms.map(fn(a) {
          {
            pat: a.pat.map(fn(p) { rename_pat(p, tmap, vmap, locals) }),
            body: rename_expr(a.body, tmap, vmap, locals),
          }
        }),
      )
    TryResult(x) => TryResult(rename_expr(x, tmap, vmap, locals))
    Raise(x) => Raise(rename_expr(x, tmap, vmap, locals))
    Propagate(x) => Propagate(rename_expr(x, tmap, vmap, locals))
    Assert(x) => Assert(rename_expr(x, tmap, vmap, locals))
    WithContext(es, blk) =>
      WithContext(
        es.map(fn(x) { rename_expr(x, tmap, vmap, locals) }),
        rename_block(blk, tmap, vmap, locals),
      )
    Perform(x) => Perform(rename_expr(x, tmap, vmap, locals))
    Resume(x) => Resume(x.map(fn(e) { rename_expr(e, tmap, vmap, locals) }))
    Closure(ps, ret, body) => {
      let c_locals : Map[String, Bool] = Map([])
      locals.each(fn(k, v) { c_locals[k] = v })
      for p in ps {
        c_locals[p.name] = true
      }
      Closure(
        ps.map(fn(p) { { ..p, ty: rename_ty(p.ty, tmap), } }),
        rename_ty(ret, tmap),
        rename_expr(body, tmap, vmap, c_locals),
      )
    }
    Range(s, e, inc) =>
      Range(
        s.map(fn(x) { rename_expr(x, tmap, vmap, locals) }),
        e.map(fn(x) { rename_expr(x, tmap, vmap, locals) }),
        inc,
      )
    ReturnExpr(x) =>
      ReturnExpr(x.map(fn(e) { rename_expr(e, tmap, vmap, locals) }))
    BreakExpr(l, x) =>
      BreakExpr(l, x.map(fn(e) { rename_expr(e, tmap, vmap, locals) }))
    WhileExpr(l, c, b) =>
      WhileExpr(
        l,
        rename_expr(c, tmap, vmap, locals),
        rename_block(b, tmap, vmap, locals),
      )
    ForExpr(l, p, c, b, eb) =>
      ForExpr(
        l,
        rename_pat(p, tmap, vmap, locals),
        rename_expr(c, tmap, vmap, locals),
        rename_block(b, tmap, vmap, locals),
        match eb {
          Some(eblk) => Some(rename_block(eblk, tmap, vmap, locals))
          None => None
        },
      )
    LoopExpr(l, b) => LoopExpr(l, rename_block(b, tmap, vmap, locals))
    _ => e
  }
}

///|
fn rename_stmt(
  s : @ir.Stmt,
  tmap : Map[String, String],
  vmap : Map[String, String],
  locals : Map[String, Bool],
) -> @ir.Stmt {
  match s {
    Let(p, is_mut, ty, init_opt, else_opt) =>
      Let(
        rename_pat(p, tmap, vmap, locals),
        is_mut,
        rename_ty(ty, tmap),
        init_opt.map(fn(x) { rename_expr(x, tmap, vmap, locals) }),
        else_opt.map(fn(b) { rename_block(b, tmap, vmap, locals) }),
      )
    TryFinally(on_error, body, defers) =>
      TryFinally(
        on_error,
        rename_block(body, tmap, vmap, locals),
        defers.map(fn(d) { rename_expr(d, tmap, vmap, locals) }),
      )
    Assign(op, lhs, rhs) =>
      Assign(
        op,
        rename_expr(lhs, tmap, vmap, locals),
        rename_expr(rhs, tmap, vmap, locals),
      )
    Return(e_opt) =>
      Return(e_opt.map(fn(x) { rename_expr(x, tmap, vmap, locals) }))
    Break(l, e_opt) =>
      Break(l, e_opt.map(fn(x) { rename_expr(x, tmap, vmap, locals) }))
    Continue(_) => s
    While(l, c, b) =>
      While(
        l,
        rename_expr(c, tmap, vmap, locals),
        rename_block(b, tmap, vmap, locals),
      )
    WhileLet(l, p, c, b) =>
      WhileLet(
        l,
        rename_pat(p, tmap, vmap, locals),
        rename_expr(c, tmap, vmap, locals),
        rename_block(b, tmap, vmap, locals),
      )
    For(l, p, c, b) =>
      For(
        l,
        rename_pat(p, tmap, vmap, locals),
        rename_expr(c, tmap, vmap, locals),
        rename_block(b, tmap, vmap, locals),
      )
    Loop(l, b) => Loop(l, rename_block(b, tmap, vmap, locals))
    ExprStmt(e) => ExprStmt(rename_expr(e, tmap, vmap, locals))
  }
}

///|
fn rename_block(
  b : @ir.Block,
  tmap : Map[String, String],
  vmap : Map[String, String],
  locals : Map[String, Bool],
) -> @ir.Block {
  { stmts: b.stmts.map(fn(s) { rename_stmt(s, tmap, vmap, locals) }), }
}

///|
fn rename_func(
  f : @ir.Func,
  tmap : Map[String, String],
  vmap : Map[String, String],
) -> @ir.Func {
  let locals : Map[String, Bool] = Map([])
  for p in f.params {
    locals[p.name] = true
  }
  match f.body {
    Some(blk) => collect_block_locals(blk, locals)
    None => ()
  }
  let nrecv = match f.receiver {
    Some(r) =>
      match tmap.get(r) {
        Some(nr) => Some(nr)
        None => Some(r)
      }
    None => None
  }
  let nname = match f.receiver {
    None =>
      match vmap.get(f.name) {
        Some(nn) => nn
        None => f.name
      }
    Some(_) => f.name
  }
  {
    ..f,
    name: nname,
    receiver: nrecv,
    params: f.params.map(fn(p) {
      {
        ..p,
        ty: rename_ty(p.ty, tmap),
        default_val: p.default_val.map(fn(dv) {
          rename_expr(dv, tmap, vmap, Map([]))
        }),
      }
    }),
    ret_type: rename_ty(f.ret_type, tmap),
    errors: f.errors.map(fn(e) {
      match tmap.get(e) {
        Some(ne) => ne
        None => e
      }
    }),
    body: f.body.map(fn(b) { rename_block(b, tmap, vmap, locals) }),
  }
}

///|
fn rename_ir_module(
  m : @ir.Module,
  tmap : Map[String, String],
  vmap : Map[String, String],
) -> @ir.Module {
  let empty_locals : Map[String, Bool] = Map([])
  {
    ..m,
    structs: m.structs.map(fn(s) {
      {
        ..s,
        name: match tmap.get(s.name) {
          Some(nn) => nn
          None => s.name
        },
        fields: s.fields.map(fn(fd) {
          {
            ..fd,
            ty: rename_ty(fd.ty, tmap),
            default_val: fd.default_val.map(fn(dv) {
              rename_expr(dv, tmap, vmap, empty_locals)
            }),
          }
        }),
        tuple_fields: s.tuple_fields.map(fn(t) { rename_ty(t, tmap) }),
      }
    }),
    enums: m.enums.map(fn(e) {
      {
        ..e,
        name: match tmap.get(e.name) {
          Some(nn) => nn
          None => e.name
        },
        variants: e.variants.map(fn(v) {
          {
            ..v,
            tuple_fields: v.tuple_fields.map(fn(t) { rename_ty(t, tmap) }),
            record_fields: v.record_fields.map(fn(fd) {
              {
                ..fd,
                ty: rename_ty(fd.ty, tmap),
                default_val: fd.default_val.map(fn(dv) {
                  rename_expr(dv, tmap, vmap, empty_locals)
                }),
              }
            }),
          }
        }),
      }
    }),
    errors: m.errors.map(fn(e) {
      {
        ..e,
        name: match tmap.get(e.name) {
          Some(nn) => nn
          None => e.name
        },
        fields: e.fields.map(fn(fd) { { ..fd, ty: rename_ty(fd.ty, tmap), } }),
        tuple_fields: e.tuple_fields.map(fn(t) { rename_ty(t, tmap) }),
      }
    }),
    type_aliases: m.type_aliases.map(fn(ta) {
      {
        ..ta,
        name: match tmap.get(ta.name) {
          Some(nn) => nn
          None => ta.name
        },
        target: rename_ty(ta.target, tmap),
      }
    }),
    consts: m.consts.map(fn(c) {
      {
        ..c,
        name: match vmap.get(c.name) {
          Some(nn) => nn
          None => c.name
        },
        ty: rename_ty(c.ty, tmap),
        value: c.value.map(fn(v) { rename_expr(v, tmap, vmap, empty_locals) }),
      }
    }),
    impls: m.impls.map(fn(imp) {
      {
        ..imp,
        target_ty: rename_ty(imp.target_ty, tmap),
        methods: imp.methods.map(fn(f) { rename_func(f, tmap, vmap) }),
      }
    }),
    functions: m.functions.map(fn(f) { rename_func(f, tmap, vmap) }),
    tests: m.tests.map(fn(t) {
      let t_locals : Map[String, Bool] = Map([])
      for p in t.params {
        t_locals[p.name] = true
      }
      collect_block_locals(t.body, t_locals)
      {
        ..t,
        params: t.params.map(fn(p) { { ..p, ty: rename_ty(p.ty, tmap), } }),
        body: rename_block(t.body, tmap, vmap, t_locals),
      }
    }),
  }
}

///|
fn make_qualified_var_expr(mod_name : String, sym : String) -> @ir.Expr {
  let parts : Array[String] = []
  let buf = StringBuilder()
  for ch in mod_name {
    if ch == '.' {
      parts.push(buf.to_string())
      buf.reset()
    } else {
      buf.write_char(ch)
    }
  }
  parts.push(buf.to_string())
  let mut acc : @ir.Expr = @ir.Var(parts[0])
  for i = 1; i < parts.length(); i = i + 1 {
    acc = @ir.Field(acc, parts[i])
  }
  @ir.Field(acc, sym)
}

///|
fn qualify_expr_for_mod(
  e : @ir.Expr,
  mod_name : String,
  tmap : Map[String, String],
  vals : Map[String, Bool],
  locals : Map[String, Bool],
  used_vals : Map[String, Bool],
) -> @ir.Expr {
  match e {
    Var(n) =>
      if !locals.contains(n) && vals.contains(n) {
        used_vals[n] = true
        make_qualified_var_expr(mod_name, n)
      } else {
        rename_expr(e, tmap, Map([]), locals)
      }
    StringInterp(parts) =>
      StringInterp(
        parts.map(fn(p) {
          match p {
            InterpLit(_) => p
            InterpExpr(x) =>
              InterpExpr(
                qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals),
              )
          }
        }),
      )
    Unary(op, x) =>
      Unary(
        op,
        qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals),
      )
    Binary(op, a, b) =>
      Binary(
        op,
        qualify_expr_for_mod(a, mod_name, tmap, vals, locals, used_vals),
        qualify_expr_for_mod(b, mod_name, tmap, vals, locals, used_vals),
      )
    Call(callee, targs, args) =>
      Call(
        qualify_expr_for_mod(callee, mod_name, tmap, vals, locals, used_vals),
        targs.map(fn(t) { rename_ty(t, tmap) }),
        args.map(fn(a) {
          {
            ..a,
            value: qualify_expr_for_mod(
              a.value,
              mod_name,
              tmap,
              vals,
              locals,
              used_vals,
            ),
          }
        }),
      )
    Field(recv, fname) =>
      Field(
        qualify_expr_for_mod(recv, mod_name, tmap, vals, locals, used_vals),
        fname,
      )
    Index(a, b) =>
      Index(
        qualify_expr_for_mod(a, mod_name, tmap, vals, locals, used_vals),
        qualify_expr_for_mod(b, mod_name, tmap, vals, locals, used_vals),
      )
    Cast(x, ty) =>
      Cast(
        qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals),
        rename_ty(ty, tmap),
      )
    TupleExpr(es) =>
      TupleExpr(
        es.map(fn(x) {
          qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals)
        }),
      )
    ArrayLit(es) =>
      ArrayLit(
        es.map(fn(x) {
          qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals)
        }),
      )
    BlockExpr(blk) =>
      BlockExpr(
        qualify_block_for_mod(blk, mod_name, tmap, vals, locals, used_vals),
      )
    If(c, tb, eb) =>
      If(
        qualify_expr_for_mod(c, mod_name, tmap, vals, locals, used_vals),
        qualify_block_for_mod(tb, mod_name, tmap, vals, locals, used_vals),
        eb.map(fn(x) {
          qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals)
        }),
      )
    TryCatch(blk, arms) =>
      TryCatch(
        qualify_block_for_mod(blk, mod_name, tmap, vals, locals, used_vals),
        arms.map(fn(a) {
          {
            ..a,
            body: qualify_expr_for_mod(
              a.body,
              mod_name,
              tmap,
              vals,
              locals,
              used_vals,
            ),
          }
        }),
      )
    TryResult(x) =>
      TryResult(
        qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals),
      )
    Raise(x) =>
      Raise(qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals))
    Propagate(x) =>
      Propagate(
        qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals),
      )
    Assert(x) =>
      Assert(qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals))
    Range(s, e2, inc) =>
      Range(
        s.map(fn(x) {
          qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals)
        }),
        e2.map(fn(x) {
          qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals)
        }),
        inc,
      )
    _ => rename_expr(e, tmap, Map([]), locals)
  }
}

///|
fn qualify_stmt_for_mod(
  s : @ir.Stmt,
  mod_name : String,
  tmap : Map[String, String],
  vals : Map[String, Bool],
  locals : Map[String, Bool],
  used_vals : Map[String, Bool],
) -> @ir.Stmt {
  match s {
    Let(p, is_mut, ty, init_opt, else_opt) =>
      Let(
        rename_pat(p, tmap, Map([]), locals),
        is_mut,
        rename_ty(ty, tmap),
        init_opt.map(fn(x) {
          qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals)
        }),
        else_opt.map(fn(b) {
          qualify_block_for_mod(b, mod_name, tmap, vals, locals, used_vals)
        }),
      )
    TryFinally(on_error, body, defers) =>
      TryFinally(
        on_error,
        qualify_block_for_mod(body, mod_name, tmap, vals, locals, used_vals),
        defers.map(fn(d) {
          qualify_expr_for_mod(d, mod_name, tmap, vals, locals, used_vals)
        }),
      )
    Assign(op, lhs, rhs) =>
      Assign(
        op,
        qualify_expr_for_mod(lhs, mod_name, tmap, vals, locals, used_vals),
        qualify_expr_for_mod(rhs, mod_name, tmap, vals, locals, used_vals),
      )
    Return(e_opt) =>
      Return(
        e_opt.map(fn(x) {
          qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals)
        }),
      )
    Break(l, e_opt) =>
      Break(
        l,
        e_opt.map(fn(x) {
          qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals)
        }),
      )
    Continue(_) => s
    While(l, c, b) =>
      While(
        l,
        qualify_expr_for_mod(c, mod_name, tmap, vals, locals, used_vals),
        qualify_block_for_mod(b, mod_name, tmap, vals, locals, used_vals),
      )
    WhileLet(l, p, c, b) =>
      WhileLet(
        l,
        rename_pat(p, tmap, Map([]), locals),
        qualify_expr_for_mod(c, mod_name, tmap, vals, locals, used_vals),
        qualify_block_for_mod(b, mod_name, tmap, vals, locals, used_vals),
      )
    For(l, p, c, b) =>
      For(
        l,
        rename_pat(p, tmap, Map([]), locals),
        qualify_expr_for_mod(c, mod_name, tmap, vals, locals, used_vals),
        qualify_block_for_mod(b, mod_name, tmap, vals, locals, used_vals),
      )
    Loop(l, b) =>
      Loop(l, qualify_block_for_mod(b, mod_name, tmap, vals, locals, used_vals))
    ExprStmt(e) =>
      ExprStmt(qualify_expr_for_mod(e, mod_name, tmap, vals, locals, used_vals))
  }
}

///|
fn qualify_block_for_mod(
  b : @ir.Block,
  mod_name : String,
  tmap : Map[String, String],
  vals : Map[String, Bool],
  locals : Map[String, Bool],
  used_vals : Map[String, Bool],
) -> @ir.Block {
  {
    stmts: b.stmts.map(fn(s) {
      qualify_stmt_for_mod(s, mod_name, tmap, vals, locals, used_vals)
    }),
  }
}

///|
fn qualify_test_for_mod(
  t : @ir.TestDef,
  mod_name : String,
  types : Map[String, Bool],
  vals : Map[String, Bool],
  used_vals : Map[String, Bool],
) -> @ir.TestDef {
  let tmap : Map[String, String] = Map([])
  types.each(fn(k, _) { tmap[k] = mod_name + "." + k })
  let locals : Map[String, Bool] = Map([])
  for p in t.params {
    locals[p.name] = true
  }
  collect_block_locals(t.body, locals)
  {
    ..t,
    params: t.params.map(fn(p) { { ..p, ty: rename_ty(p.ty, tmap), } }),
    body: qualify_block_for_mod(t.body, mod_name, tmap, vals, locals, used_vals),
  }
}

///|
fn collect_module_names(
  m : @ir.Module,
  types : Map[String, Bool],
  vals : Map[String, Bool],
) -> Unit {
  for s in m.structs {
    types[s.name] = true
  }
  for e in m.enums {
    types[e.name] = true
  }
  for e in m.errors {
    types[e.name] = true
  }
  for ta in m.type_aliases {
    types[ta.name] = true
  }
  for c in m.consts {
    vals[c.name] = true
  }
  for f in m.functions {
    if f.receiver == None {
      vals[f.name] = true
    }
  }
}

///|
fn merge_ir_modules(name : String, mods : Array[@ir.Module]) -> @ir.Module {
  let merged_names : Map[String, Bool] = Map([])
  for m in mods {
    merged_names[m.name] = true
  }
  let structs : Array[@ir.StructDef] = []
  let enums : Array[@ir.EnumDef] = []
  let errors : Array[@ir.ErrorDef] = []
  let services : Array[@ir.ServiceDef] = []
  let traits : Array[@ir.TraitDef] = []
  let impls : Array[@ir.ImplDef] = []
  let consts : Array[@ir.ConstDef] = []
  let consts_seen : Map[String, Bool] = Map([])
  let type_aliases : Array[@ir.TypeAliasDef] = []
  let functions : Array[@ir.Func] = []
  let tests : Array[@ir.TestDef] = []
  let imports : Array[String] = []
  let imports_seen : Map[String, Bool] = Map([])
  for m in mods {
    for x in m.structs {
      structs.push(x)
    }
    for x in m.enums {
      enums.push(x)
    }
    for x in m.errors {
      errors.push(x)
    }
    for x in m.services {
      services.push(x)
    }
    for x in m.traits {
      traits.push(x)
    }
    for x in m.impls {
      impls.push(x)
    }
    for x in m.consts {
      if !consts_seen.contains(x.name) {
        consts_seen[x.name] = true
        consts.push(x)
      }
    }
    for x in m.type_aliases {
      type_aliases.push(x)
    }
    for x in m.functions {
      functions.push(x)
    }
    for x in m.tests {
      tests.push(x)
    }
    for imp in m.imports {
      if !merged_names.contains(imp) && !imports_seen.contains(imp) {
        imports_seen[imp] = true
        imports.push(imp)
      }
    }
  }
  {
    name,
    structs,
    enums,
    errors,
    services,
    traits,
    impls,
    consts,
    type_aliases,
    functions,
    tests,
    imports,
  }
}
