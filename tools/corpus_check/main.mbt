///|
extern "js" fn js_env(name : String) -> String =
  #| (name) => (globalThis.process && globalThis.process.env && globalThis.process.env[name]) || ""

///|
extern "js" fn js_list_blood_files(dir : String) -> String =
  #| (dir) => {
  #|   const fs = globalThis.process.getBuiltinModule("node:fs");
  #|   const path = globalThis.process.getBuiltinModule("node:path");
  #|   const out = [];
  #|   const walk = (d) => {
  #|     for (const ent of fs.readdirSync(d, { withFileTypes: true })) {
  #|       const full = path.join(d, ent.name);
  #|       if (ent.isDirectory()) walk(full);
  #|       else if (ent.isFile() && ent.name.endsWith(".blood")) out.push(full);
  #|     }
  #|   };
  #|   if (fs.existsSync(dir)) walk(dir);
  #|   out.sort();
  #|   return out.join("\n");
  #| }

///|
extern "js" fn js_read_file(path : String) -> String =
  #| (p) => globalThis.process.getBuiltinModule("node:fs").readFileSync(p, "utf8")

///|
extern "js" fn js_write_file(path : String, content : String) -> Unit =
  #| (p, c) => {
  #|   const fs = globalThis.process.getBuiltinModule("node:fs");
  #|   const path = globalThis.process.getBuiltinModule("node:path");
  #|   fs.mkdirSync(path.dirname(p), { recursive: true });
  #|   fs.writeFileSync(p, c, "utf8");
  #| }

///|
extern "js" fn js_exit(code : Int) -> Unit =
  #| (code) => { if (globalThis.process) globalThis.process.exit(code); }

///|
fn split_lines(s : String) -> Array[String] {
  let out : Array[String] = []
  if s.length() == 0 {
    return out
  }
  let buf = StringBuilder()
  for ch in s {
    if ch == '\n' {
      let line = buf.to_string()
      if line.length() > 0 {
        out.push(line)
      }
      buf.reset()
    } else {
      buf.write_char(ch)
    }
  }
  let last = buf.to_string()
  if last.length() > 0 {
    out.push(last)
  }
  out
}

///|
fn split_lines_raw(s : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  for ch in s {
    if ch == '\n' {
      out.push(buf.to_string())
      buf.reset()
    } else if ch != '\r' {
      buf.write_char(ch)
    }
  }
  out.push(buf.to_string())
  out
}

///|
fn module_dir_name(mod_name : String) -> String {
  let buf = StringBuilder()
  for ch in mod_name {
    if ch == '.' {
      buf.write_char('_')
    } else {
      buf.write_char(ch)
    }
  }
  let s = buf.to_string()
  if s.length() == 0 { "root" } else { s }
}

///|
fn split_csv(s : String) -> Array[String] {
  let out : Array[String] = []
  if s.length() == 0 {
    return out
  }
  let buf = StringBuilder()
  for ch in s {
    if ch == ',' {
      let item = buf.to_string()
      if item.length() > 0 {
        out.push(item)
      }
      buf.reset()
    } else if ch != ' ' {
      buf.write_char(ch)
    }
  }
  let last = buf.to_string()
  if last.length() > 0 {
    out.push(last)
  }
  out
}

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
    PatTuple(ps) => PatTuple(ps.map(fn(x) { rename_pat(x, tmap, vmap, locals) }))
    PatArray(ps) => PatArray(ps.map(fn(x) { rename_pat(x, tmap, vmap, locals) }))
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
      TryFinally(body, _) => collect_block_locals(body, out)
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
          { ..a, value: rename_expr(a.value, tmap, vmap, locals) }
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
        ps.map(fn(p) { { ..p, ty: rename_ty(p.ty, tmap) } }),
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
    ForExpr(l, p, c, b) =>
      ForExpr(
        l,
        rename_pat(p, tmap, vmap, locals),
        rename_expr(c, tmap, vmap, locals),
        rename_block(b, tmap, vmap, locals),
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
    TryFinally(body, defers) =>
      TryFinally(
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
  { stmts: b.stmts.map(fn(s) { rename_stmt(s, tmap, vmap, locals) }) }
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
        fields: e.fields.map(fn(fd) {
          { ..fd, ty: rename_ty(fd.ty, tmap) }
        }),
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
        params: t.params.map(fn(p) { { ..p, ty: rename_ty(p.ty, tmap) } }),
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
      Unary(op, qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals))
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
      TryResult(qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals))
    Raise(x) =>
      Raise(qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals))
    Propagate(x) =>
      Propagate(qualify_expr_for_mod(x, mod_name, tmap, vals, locals, used_vals))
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
    TryFinally(body, defers) =>
      TryFinally(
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
    params: t.params.map(fn(p) { { ..p, ty: rename_ty(p.ty, tmap) } }),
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

///|
fn rel_vfs_path(
  path : String,
  vfs_root : String,
  corpus_dir : String,
) -> String {
  if vfs_root.length() > 0 {
    let prefix = if vfs_root.has_suffix("/") {
      vfs_root
    } else {
      vfs_root + "/"
    }
    match path.strip_prefix(prefix) {
      Some(rest) => return rest.to_owned()
      None => ()
    }
  }
  match path.find("/pkg/") {
    Some(idx) =>
      return path.clamped_view(start=idx + 1, end=path.length()).to_owned()
    None => ()
  }
  let dir_prefix = if corpus_dir.has_suffix("/") {
    corpus_dir
  } else {
    corpus_dir + "/"
  }
  match path.strip_prefix(dir_prefix) {
    Some(rest) => rest.to_owned()
    None => path
  }
}

///|
fn is_valid_runtime_pkg_path(s : String) -> Bool {
  if s.length() == 0 ||
    s.has_prefix("/") ||
    s.has_suffix("/") ||
    s.contains("//") {
    return false
  }
  if !(s == "runtime" || s.has_suffix("/runtime")) {
    return false
  }
  for ch in s {
    let cp = ch.to_int()
    let ok = (cp >= 'a'.to_int() && cp <= 'z'.to_int()) ||
      (cp >= 'A'.to_int() && cp <= 'Z'.to_int()) ||
      (cp >= '0'.to_int() && cp <= '9'.to_int()) ||
      ch == '_' ||
      ch == '-' ||
      ch == '/'
    if !ok {
      return false
    }
  }
  true
}

///|
fn parse_nonneg_int(s : String) -> Int? {
  if s.length() == 0 {
    return None
  }
  let mut acc = 0
  for ch in s {
    let cp = ch.to_int()
    if cp < '0'.to_int() || cp > '9'.to_int() {
      return None
    }
    acc = acc * 10 + (cp - '0'.to_int())
  }
  Some(acc)
}

///|
fn main {
  let dir = js_env("BMOON_CORPUS_DIR")
  if dir.length() == 0 {
    println("BMOON_CORPUS_DIR is not set")
    js_exit(2)
    return
  }
  let files = split_lines(js_list_blood_files(dir))
  let mut ok_lex = 0
  let mut ok_parse = 0
  let mut total_items = 0
  let mut total_fns = 0
  let mut total_stmts = 0
  let mut total_exprs = 0
  let mut total_errors = 0
  let mut printed_errors = 0
  let ext_counts : Map[String, Int] = Map([])
  let parsed_files : Array[(String, @blood.SourceFile)] = []
  let prod_mode = js_env("BMOON_PROD_MODE") == "1"
  let vfs_entries : Array[(String, String)] = []
  let vfs_root = js_env("BMOON_VFS_ROOT")
  for path in files {
    let src = js_read_file(path)
    if !prod_mode {
      vfs_entries.push((rel_vfs_path(path, vfs_root, dir), src))
    }
    let toks = @blood.tokenize(src)
    let mut has_unknown = false
    for t in toks {
      match t.kind {
        Unknown(_) => has_unknown = true
        _ => ()
      }
    }
    if !has_unknown {
      ok_lex = ok_lex + 1
    }
    let parsed = @blood.parse(src)
    parsed_files.push((path, parsed))
    total_items = total_items + parsed.items.length()
    let stats = @blood.analyze_file(parsed)
    total_fns = total_fns + stats.fn_count
    total_stmts = total_stmts + stats.stmt_count
    total_exprs = total_exprs + stats.expr_count
    for r in stats.external_refs {
      match ext_counts.get(r) {
        Some(c) => ext_counts[r] = c + 1
        None => ext_counts[r] = 1
      }
    }
    if parsed.errors.length() == 0 {
      ok_parse = ok_parse + 1
    } else {
      total_errors = total_errors + parsed.errors.length()
      for err in parsed.errors {
        if printed_errors < 60 {
          let lines = split_lines_raw(src)
          let line_text = if err.span.line >= 1 &&
            err.span.line <= lines.length() {
            lines[err.span.line - 1]
          } else {
            ""
          }
          println(
            "PARSE_ERR \{path}:\{err.span.line}:\{err.span.col}: \{err.message} | \{line_text}",
          )
          printed_errors = printed_errors + 1
        }
      }
    }
  }
  println(
    "CORPUS_SUMMARY files=\{files.length()} lex_ok=\{ok_lex}/\{files.length()} parse_ok=\{ok_parse}/\{files.length()} items=\{total_items} fns=\{total_fns} stmts=\{total_stmts} exprs=\{total_exprs} errors=\{total_errors} external_refs=\{ext_counts.length()}",
  )
  // Stage 2: Lower all parsed files into Core IR
  let lowered = @lower.lower_files(parsed_files)
  let ls = lowered.stats
  println(
    "LOWER_SUMMARY modules=\{ls.modules_count} structs=\{ls.structs_count} enums=\{ls.enums_count} errors_decl=\{ls.errors_decl_count} services=\{ls.services_count} fns=\{ls.fns_count} tests=\{ls.tests_count} defers=\{ls.defers_desugared} interps=\{ls.interps_desugared} mut_lets=\{ls.mut_lets} imm_lets=\{ls.imm_lets} mut_ref_params=\{ls.mut_ref_params} shorthand_resolved=\{ls.shorthand_resolved}/\{ls.shorthand_total} lower_errors=\{lowered.errors.length()}",
  )
  let out_dir = js_env("BMOON_OUT_DIR")
  let pkg_prefix_env = js_env("BMOON_PKG_PREFIX")
  let pkg_prefix = if pkg_prefix_env.length() > 0 {
    pkg_prefix_env
  } else {
    "f4ah6o/bmoon/" + out_dir
  }
  let runtime_pkg_env = js_env("BMOON_RUNTIME_PKG").trim().to_owned()
  let runtime_pkg = if runtime_pkg_env.length() > 0 {
    if !is_valid_runtime_pkg_path(runtime_pkg_env) {
      println(
        "BMOON_RUNTIME_PKG invalid (must use [A-Za-z0-9_/-], no empty segments, and end with /runtime or equal runtime): \{runtime_pkg_env}",
      )
      js_exit(2)
      return
    }
    runtime_pkg_env
  } else {
    "f4ah6o/bmoon/runtime"
  }
  let emit_filter = split_csv(js_env("BMOON_EMIT_MODULES"))
  let sibling_pkgs : Map[String, Bool] = Map([
    ("js.regexp.data", true),
    ("js.json", true),
    ("js.num", true),
    ("js.big", true),
    ("js.date", true),
    ("js.regexp", true),
    ("js.ast", true),
    ("js.parse", true),
  ])
  let all_renamed_consts : Map[String, String] = Map([])
  for m in lowered.modules {
    let rc = @moonbit.collect_renamed_consts(m)
    rc.each(fn(k, v) { all_renamed_consts[k] = v })
  }
  let mut total_gen_lines = 0
  let mut total_gen_bytes = 0
  let mut written_modules = 0
  let mut total_emitted_tests = 0
  let mut vfs_files_written = 0
  let mut prod_violations = 0
  let all_skipped_tests : Array[@moonbit.SkippedTest] = []
  let mod_by_name : Map[String, @ir.Module] = Map([])
  for m in lowered.modules {
    mod_by_name[m.name] = m
  }
  // Hoist integration tests in non-root modules (such as `js.parse`) that
  // reference root `js` into `js`, qualifying references to their origin module.
  let hoisted_js_tests : Array[@ir.TestDef] = []
  let hoisted_exports : Map[String, Map[String, Bool]] = Map([])
  if !prod_mode && mod_by_name.contains("js") {
    for m in lowered.modules {
      if m.name == "js" || m.name == "js.sym" || m.name == "js.wasm" {
        continue
      }
      let mod_types : Map[String, Bool] = Map([])
      let mod_vals : Map[String, Bool] = Map([])
      collect_module_names(m, mod_types, mod_vals)
      if m.name == "js.parse" {
        match mod_by_name.get("js.ast") {
          Some(ast_m) => collect_module_names(ast_m, mod_types, mod_vals)
          None => ()
        }
      }
      let used_vals : Map[String, Bool] = Map([])
      for t in m.tests {
        if t.params.length() == 0 && @moonbit.test_uses_root_js(t) {
          hoisted_js_tests.push(
            qualify_test_for_mod(t, m.name, mod_types, mod_vals, used_vals),
          )
        }
      }
      if used_vals.length() > 0 {
        hoisted_exports[m.name] = used_vals
      }
    }
  }
  for m in lowered.modules {
    let base_emit_mod = if m.name == "js.parse" {
      let merged_parse = match mod_by_name.get("js.ast") {
        Some(ast_m) => merge_ir_modules("js.parse", [ast_m, m])
        None => m
      }
      if mod_by_name.contains("js") {
        let kept_tests : Array[@ir.TestDef] = []
        for t in merged_parse.tests {
          if !(t.params.length() == 0 && @moonbit.test_uses_root_js(t)) {
            kept_tests.push(t)
          }
        }
        let exported_fns = match hoisted_exports.get("js.parse") {
          Some(used_vals) =>
            merged_parse.functions.map(fn(f) {
              if f.receiver == None && used_vals.contains(f.name) {
                { ..f, is_pub: true }
              } else {
                f
              }
            })
          None => merged_parse.functions
        }
        let exported_consts = match hoisted_exports.get("js.parse") {
          Some(used_vals) =>
            merged_parse.consts.map(fn(c) {
              if used_vals.contains(c.name) {
                { ..c, is_pub: true }
              } else {
                c
              }
            })
          None => merged_parse.consts
        }
        {
          ..merged_parse,
          functions: exported_fns,
          consts: exported_consts,
          tests: kept_tests,
        }
      } else {
        merged_parse
      }
    } else if m.name == "js" {
      let js_types : Map[String, Bool] = Map([])
      let js_vals : Map[String, Bool] = Map([])
      collect_module_names(m, js_types, js_vals)
      let scc : Array[@ir.Module] = [m]
      match mod_by_name.get("js.sym") {
        Some(sm) => {
          let sym_tmap : Map[String, String] = Map([])
          let sym_vmap : Map[String, String] = Map([])
          for s in sm.structs {
            if js_types.contains(s.name) {
              sym_tmap[s.name] = "Sym_" + s.name
            }
          }
          for e in sm.enums {
            if js_types.contains(e.name) {
              sym_tmap[e.name] = "Sym_" + e.name
            }
          }
          for e in sm.errors {
            if js_types.contains(e.name) {
              sym_tmap[e.name] = "Sym_" + e.name
            }
          }
          for ta in sm.type_aliases {
            if js_types.contains(ta.name) {
              sym_tmap[ta.name] = "Sym_" + ta.name
            }
          }
          for c in sm.consts {
            sym_vmap[c.name] = "sym_" + c.name
          }
          for f in sm.functions {
            if f.receiver == None {
              sym_vmap[f.name] = "sym_" + f.name
            }
          }
          let rsm = rename_ir_module(sm, sym_tmap, sym_vmap)
          collect_module_names(rsm, js_types, js_vals)
          scc.push(rsm)
        }
        None => ()
      }
      match mod_by_name.get("js.wasm") {
        Some(wm) => {
          let wasm_tmap : Map[String, String] = Map([])
          let wasm_vmap : Map[String, String] = Map([])
          for s in wm.structs {
            if js_types.contains(s.name) {
              wasm_tmap[s.name] = "Wasm_" + s.name
            }
          }
          for e in wm.enums {
            if js_types.contains(e.name) {
              wasm_tmap[e.name] = "Wasm_" + e.name
            }
          }
          for e in wm.errors {
            if js_types.contains(e.name) {
              wasm_tmap[e.name] = "Wasm_" + e.name
            }
          }
          for ta in wm.type_aliases {
            if js_types.contains(ta.name) {
              wasm_tmap[ta.name] = "Wasm_" + ta.name
            }
          }
          for c in wm.consts {
            if js_vals.contains(c.name) {
              wasm_vmap[c.name] = "wasm_" + c.name
            }
          }
          for f in wm.functions {
            if f.receiver == None && js_vals.contains(f.name) {
              wasm_vmap[f.name] = "wasm_" + f.name
            }
          }
          scc.push(rename_ir_module(wm, wasm_tmap, wasm_vmap))
        }
        None => ()
      }
      let merged_js = merge_ir_modules("js", scc)
      if hoisted_js_tests.length() > 0 {
        let all_js_tests : Array[@ir.TestDef] = []
        for t in merged_js.tests {
          all_js_tests.push(t)
        }
        for t in hoisted_js_tests {
          all_js_tests.push(t)
        }
        { ..merged_js, tests: all_js_tests }
      } else {
        merged_js
      }
    } else {
      m
    }
    let emit_mod = if prod_mode {
      { ..base_emit_mod, tests: [] }
    } else {
      base_emit_mod
    }
    let imp_buf = StringBuilder()
    let pkg_imports : Map[String, String] = Map([])
    if m.name == "js.parse" {
      pkg_imports["js.ast"] = ""
      pkg_imports["js.parse"] = ""
    } else if m.name == "js" {
      pkg_imports["js"] = ""
      pkg_imports["js.sym"] = ""
      pkg_imports["js.wasm"] = ""
    }
    let dep_pkgs : Array[String] = []
    let dep_seen : Map[String, Bool] = Map([])
    for i = 0; i < emit_mod.imports.length(); i = i + 1 {
      let imp = emit_mod.imports[i]
      if i > 0 {
        imp_buf.write_string(",")
      }
      imp_buf.write_string(imp)
      if sibling_pkgs.contains(imp) && imp != emit_mod.name {
        let dir_name = if imp == "js.ast" {
          "js_parse"
        } else {
          module_dir_name(imp)
        }
        pkg_imports[imp] = "@" + dir_name
        if out_dir.length() > 0 && !dep_seen.contains(dir_name) {
          dep_seen[dir_name] = true
          dep_pkgs.push(pkg_prefix + "/" + dir_name)
        }
      }
    }
    let emitted = @moonbit.emit_module_with_ext_info(
      emit_mod, pkg_imports, all_renamed_consts, lowered.modules,
    )
    let mbt_code = emitted.code
    let mut lines = 1
    for ch in mbt_code {
      if ch == '\n' {
        lines = lines + 1
      }
    }
    total_gen_lines = total_gen_lines + lines
    total_gen_bytes = total_gen_bytes + mbt_code.length()
    if out_dir.length() > 0 {
      let should_emit = emit_filter.length() == 0 ||
        emit_filter.contains(m.name)
      if should_emit {
        let pkg_dir = out_dir + "/" + module_dir_name(m.name)
        js_write_file(
          pkg_dir + "/moon.pkg",
          @moonbit.emit_moon_pkg_with_deps_and_runtime(
            emit_mod,
            runtime_pkg,
            dep_pkgs,
            emitted.uses_runtime,
          ),
        )
        js_write_file(pkg_dir + "/module.mbt", mbt_code)
        if !prod_mode &&
          mbt_code.contains("@runtime.fs_read_text") &&
          vfs_entries.length() > 0 {
          js_write_file(
            pkg_dir + "/vfs_init.mbt",
            @moonbit.emit_vfs_init(vfs_entries),
          )
          vfs_files_written = vfs_files_written + 1
        }
        if prod_mode {
          if emitted.emitted_tests != 0 {
            println(
              "PROD_MODE_AUDIT_FAIL module=\{m.name} reason=emitted_tests count=\{emitted.emitted_tests}",
            )
            prod_violations = prod_violations + 1
          }
          if mbt_code.contains("@runtime.fs_read_text") ||
            mbt_code.contains("@runtime.fs_register_text") {
            println("PROD_MODE_AUDIT_FAIL module=\{m.name} reason=vfs_reference")
            prod_violations = prod_violations + 1
          }
          if mbt_code.contains("\ntest \"") || mbt_code.has_prefix("test \"") {
            println("PROD_MODE_AUDIT_FAIL module=\{m.name} reason=test_block")
            prod_violations = prod_violations + 1
          }
        }
        written_modules = written_modules + 1
        total_emitted_tests = total_emitted_tests + emitted.emitted_tests
        for sk in emitted.skipped_tests {
          all_skipped_tests.push(sk)
        }
      }
    }
    println(
      "MODULE \{m.name} structs=\{m.structs.length()} enums=\{m.enums.length()} fns=\{m.functions.length()} tests=\{m.tests.length()} emitted_tests=\{emitted.emitted_tests} skipped_tests=\{emitted.skipped_tests.length()} gen_lines=\{lines} imports=[\{imp_buf.to_string()}]",
    )
  }
  for sk in all_skipped_tests {
    println(
      "SKIPPED_TEST module=\{sk.module_name} reason=\{sk.reason} name=\{sk.name}",
    )
  }
  println(
    "TEST_AUDIT lowered=\{ls.tests_count} emitted=\{total_emitted_tests} skipped=\{all_skipped_tests.length()}",
  )
  println(
    "CODEGEN_SUMMARY modules=\{lowered.modules.length()} lines=\{total_gen_lines} chars=\{total_gen_bytes} written=\{written_modules}",
  )
  let strict = js_env("BMOON_CORPUS_STRICT")
  let mut audit_failed = false
  if prod_mode {
    println(
      "PROD_MODE_AUDIT enabled=1 written_modules=\{written_modules} emitted_tests=\{total_emitted_tests} vfs_files=\{vfs_files_written} prod_violations=\{prod_violations}",
    )
    if out_dir.length() > 0 &&
      (
        total_emitted_tests != 0 ||
        vfs_files_written != 0 ||
        prod_violations != 0
      ) {
      audit_failed = true
    }
  } else {
    if out_dir.length() > 0 &&
      total_emitted_tests + all_skipped_tests.length() != ls.tests_count {
      println(
        "TEST_AUDIT_FAIL accounted=\{total_emitted_tests + all_skipped_tests.length()} != lowered=\{ls.tests_count}",
      )
      audit_failed = true
    }
    match parse_nonneg_int(js_env("BMOON_MAX_SKIPPED_TESTS")) {
      Some(max_skip) =>
        if all_skipped_tests.length() > max_skip {
          println(
            "TEST_AUDIT_FAIL skipped=\{all_skipped_tests.length()} > max_skipped=\{max_skip}",
          )
          audit_failed = true
        }
      None => ()
    }
    match parse_nonneg_int(js_env("BMOON_MIN_EMITTED_TESTS")) {
      Some(min_emit) =>
        if total_emitted_tests < min_emit {
          println(
            "TEST_AUDIT_FAIL emitted=\{total_emitted_tests} < min_emitted=\{min_emit}",
          )
          audit_failed = true
        }
      None => ()
    }
  }
  if strict == "1" &&
    (
      ok_lex != files.length() ||
      ok_parse != files.length() ||
      lowered.errors.length() != 0 ||
      audit_failed
    ) {
    js_exit(1)
  }
}
