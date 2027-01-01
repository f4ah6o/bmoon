///|
/// Structural AST statistics and external reference inventory for a parsed file.
#derive(Eq, Debug)
pub(all) struct FileStats {
  fn_count : Int32
  stmt_count : Int32
  expr_count : Int32
  external_refs : Array[String]
}

///|
fn record_path_if_external(
  parts : Array[String],
  seen : Map[String, Bool],
  out : Array[String],
) -> Unit {
  if parts.length() < 2 {
    return
  }
  let root = parts[0]
  if root == "std" ||
    root == "base" ||
    root == "web" ||
    root == "unorm" ||
    root == "core" {
    let buf = StringBuilder()
    let max_segs = if parts.length() >= 3 { 3 } else { parts.length() }
    for i = 0; i < max_segs; i = i + 1 {
      if i > 0 {
        buf.write_char('.')
      }
      buf.write_string(parts[i])
    }
    let key = buf.to_string()
    match seen.get(key) {
      Some(_) => ()
      None => {
        seen[key] = true
        out.push(key)
      }
    }
  }
}

///|
fn walk_type_refs(
  ty : TypeExpr,
  seen : Map[String, Bool],
  out : Array[String],
) -> Unit {
  match ty {
    Named(parts, args) => {
      record_path_if_external(parts, seen, out)
      for a in args {
        walk_type_refs(a, seen, out)
      }
    }
    Array(elem, _) => walk_type_refs(elem, seen, out)
    Slice(elem) => walk_type_refs(elem, seen, out)
    Tuple(elems) =>
      for e in elems {
        walk_type_refs(e, seen, out)
      }
    FnType(params, ret, needs, fails) => {
      for p in params {
        walk_type_refs(p, seen, out)
      }
      match ret {
        Some(r) => walk_type_refs(r, seen, out)
        None => ()
      }
      for n in needs {
        walk_type_refs(n, seen, out)
      }
      for f in fails {
        walk_type_refs(f, seen, out)
      }
    }
    Ref(_, inner) | Optional(inner) => walk_type_refs(inner, seen, out)
    Unit | Infer => ()
  }
}

///|
fn extract_field_chain(expr : Expr, out : Array[String]) -> Bool {
  match expr {
    Ident(name, _) => {
      out.push(name)
      true
    }
    Field(recv, name, _) =>
      if extract_field_chain(recv, out) {
        out.push(name)
        true
      } else {
        false
      }
    _ => false
  }
}

///|
fn walk_expr(
  expr : Expr,
  stmt_count : Ref[Int32],
  expr_count : Ref[Int32],
  fn_count : Ref[Int32],
  seen : Map[String, Bool],
  refs : Array[String],
) -> Unit {
  expr_count.val = expr_count.val + 1
  match expr {
    Field(_, _, _) => {
      let chain : Array[String] = []
      if extract_field_chain(expr, chain) {
        record_path_if_external(chain, seen, refs)
      }
      match expr {
        Field(recv, _, _) =>
          walk_expr(recv, stmt_count, expr_count, fn_count, seen, refs)
        _ => ()
      }
    }
    Unary(_, inner, _)
    | TryPostfix(inner, _)
    | Perform(inner, _)
    | FailExpr(inner, _)
    | AssertExpr(inner, _) =>
      walk_expr(inner, stmt_count, expr_count, fn_count, seen, refs)
    Cast(inner, ty, _) => {
      walk_expr(inner, stmt_count, expr_count, fn_count, seen, refs)
      walk_type_refs(ty, seen, refs)
    }
    IsPattern(inner, _, _) =>
      walk_expr(inner, stmt_count, expr_count, fn_count, seen, refs)
    CatchExpr(inner, catches, _) => {
      walk_expr(inner, stmt_count, expr_count, fn_count, seen, refs)
      for c in catches {
        walk_expr(c.body, stmt_count, expr_count, fn_count, seen, refs)
      }
    }
    Binary(_, l, r, _) | Index(l, r, _) | ArrayRepeat(l, r, _) => {
      walk_expr(l, stmt_count, expr_count, fn_count, seen, refs)
      walk_expr(r, stmt_count, expr_count, fn_count, seen, refs)
    }
    ListComp(elem, _, iter, guard_e, _) => {
      walk_expr(elem, stmt_count, expr_count, fn_count, seen, refs)
      walk_expr(iter, stmt_count, expr_count, fn_count, seen, refs)
      match guard_e {
        Some(g) => walk_expr(g, stmt_count, expr_count, fn_count, seen, refs)
        None => ()
      }
    }
    Call(callee, targs, args, _) => {
      walk_expr(callee, stmt_count, expr_count, fn_count, seen, refs)
      for ta in targs {
        walk_type_refs(ta, seen, refs)
      }
      for a in args {
        walk_expr(a.value, stmt_count, expr_count, fn_count, seen, refs)
      }
    }
    Tuple(elems, _) | ArrayLit(elems, _) =>
      for e in elems {
        walk_expr(e, stmt_count, expr_count, fn_count, seen, refs)
      }
    StructLit(path, _, fields, spread, _) => {
      record_path_if_external(path, seen, refs)
      for f in fields {
        match f.value {
          Some(v) => walk_expr(v, stmt_count, expr_count, fn_count, seen, refs)
          None => ()
        }
      }
      match spread {
        Some(s) => walk_expr(s, stmt_count, expr_count, fn_count, seen, refs)
        None => ()
      }
    }
    BlockExpr(blk) =>
      walk_block(blk, stmt_count, expr_count, fn_count, seen, refs)
    If(cond, then_b, else_e, _) => {
      walk_expr(cond, stmt_count, expr_count, fn_count, seen, refs)
      walk_block(then_b, stmt_count, expr_count, fn_count, seen, refs)
      match else_e {
        Some(e) => walk_expr(e, stmt_count, expr_count, fn_count, seen, refs)
        None => ()
      }
    }
    IfLet(_, scrut, then_b, else_e, _) => {
      walk_expr(scrut, stmt_count, expr_count, fn_count, seen, refs)
      walk_block(then_b, stmt_count, expr_count, fn_count, seen, refs)
      match else_e {
        Some(e) => walk_expr(e, stmt_count, expr_count, fn_count, seen, refs)
        None => ()
      }
    }
    Match(scrut, arms, _) => {
      walk_expr(scrut, stmt_count, expr_count, fn_count, seen, refs)
      for arm in arms {
        match arm.guard_expr {
          Some(g) => walk_expr(g, stmt_count, expr_count, fn_count, seen, refs)
          None => ()
        }
        walk_expr(arm.body, stmt_count, expr_count, fn_count, seen, refs)
      }
    }
    TryCatch(blk, catches, _) => {
      walk_block(blk, stmt_count, expr_count, fn_count, seen, refs)
      for c in catches {
        walk_expr(c.body, stmt_count, expr_count, fn_count, seen, refs)
      }
    }
    WithExpr(handlers, blk, _) => {
      for h in handlers {
        walk_expr(h, stmt_count, expr_count, fn_count, seen, refs)
      }
      walk_block(blk, stmt_count, expr_count, fn_count, seen, refs)
    }
    Provide(svc, blk, _) => {
      walk_expr(svc, stmt_count, expr_count, fn_count, seen, refs)
      match blk {
        Some(b) => walk_block(b, stmt_count, expr_count, fn_count, seen, refs)
        None => ()
      }
    }
    Resume(val, _) | ReturnExpr(val, _) | BreakExpr(_, val, _) =>
      match val {
        Some(v) => walk_expr(v, stmt_count, expr_count, fn_count, seen, refs)
        None => ()
      }
    Closure(_, ret, body, _) => {
      match ret {
        Some(r) => walk_type_refs(r, seen, refs)
        None => ()
      }
      walk_expr(body, stmt_count, expr_count, fn_count, seen, refs)
    }
    WhileExpr(_, cond, blk, _) => {
      walk_expr(cond, stmt_count, expr_count, fn_count, seen, refs)
      walk_block(blk, stmt_count, expr_count, fn_count, seen, refs)
    }
    ForExpr(_, _, cond, blk, eb, _) => {
      walk_expr(cond, stmt_count, expr_count, fn_count, seen, refs)
      walk_block(blk, stmt_count, expr_count, fn_count, seen, refs)
      match eb {
        Some(eblk) =>
          walk_block(eblk, stmt_count, expr_count, fn_count, seen, refs)
        None => ()
      }
    }
    LoopExpr(_, bindings, blk, _) => {
      for lb in bindings {
        walk_expr(lb.init, stmt_count, expr_count, fn_count, seen, refs)
      }
      walk_block(blk, stmt_count, expr_count, fn_count, seen, refs)
    }
    RangeExpr(s, e, _, _) => {
      match s {
        Some(x) => walk_expr(x, stmt_count, expr_count, fn_count, seen, refs)
        None => ()
      }
      match e {
        Some(x) => walk_expr(x, stmt_count, expr_count, fn_count, seen, refs)
        None => ()
      }
    }
    IntLit(_, _)
    | FloatLit(_, _)
    | StringLit(_, _)
    | ByteStringLit(_, _)
    | CharLit(_, _)
    | BoolLit(_, _)
    | Ident(_, _)
    | ShorthandVariant(_, _) => ()
    ContinueExpr(_, args, _) =>
      for a in args {
        walk_expr(a, stmt_count, expr_count, fn_count, seen, refs)
      }
  }
}

///|
fn walk_block(
  blk : Block,
  stmt_count : Ref[Int32],
  expr_count : Ref[Int32],
  fn_count : Ref[Int32],
  seen : Map[String, Bool],
  refs : Array[String],
) -> Unit {
  for stmt in blk.stmts {
    stmt_count.val = stmt_count.val + 1
    match stmt {
      Let(_, _, ty, init, else_b, _) => {
        match ty {
          Some(t) => walk_type_refs(t, seen, refs)
          None => ()
        }
        match init {
          Some(e) => walk_expr(e, stmt_count, expr_count, fn_count, seen, refs)
          None => ()
        }
        match else_b {
          Some(b) => walk_block(b, stmt_count, expr_count, fn_count, seen, refs)
          None => ()
        }
      }
      Defer(e, _) | ErrDefer(e, _) | ExprStmt(e, _, _) =>
        walk_expr(e, stmt_count, expr_count, fn_count, seen, refs)
      Return(val, _) | Break(_, val, _) =>
        match val {
          Some(e) => walk_expr(e, stmt_count, expr_count, fn_count, seen, refs)
          None => ()
        }
      Continue(_, args, _) =>
        for a in args {
          walk_expr(a, stmt_count, expr_count, fn_count, seen, refs)
        }
      While(_, cond, body, _)
      | WhileLet(_, _, cond, body, _)
      | For(_, _, cond, body, _) => {
        walk_expr(cond, stmt_count, expr_count, fn_count, seen, refs)
        walk_block(body, stmt_count, expr_count, fn_count, seen, refs)
      }
      Loop(_, bindings, body, _) => {
        for b in bindings {
          walk_expr(b.init, stmt_count, expr_count, fn_count, seen, refs)
        }
        walk_block(body, stmt_count, expr_count, fn_count, seen, refs)
      }
      ItemStmt(item) =>
        walk_item(item, stmt_count, expr_count, fn_count, seen, refs)
    }
  }
}

///|
fn walk_item(
  item : Item,
  stmt_count : Ref[Int32],
  expr_count : Ref[Int32],
  fn_count : Ref[Int32],
  seen : Map[String, Bool],
  refs : Array[String],
) -> Unit {
  match item.kind {
    FnItem(d) => {
      fn_count.val = fn_count.val + 1
      for p in d.params {
        match p.ty {
          Some(t) => walk_type_refs(t, seen, refs)
          None => ()
        }
      }
      match d.ret_type {
        Some(t) => walk_type_refs(t, seen, refs)
        None => ()
      }
      for n in d.needs {
        walk_type_refs(n, seen, refs)
      }
      for f in d.fails {
        walk_type_refs(f, seen, refs)
      }
      match d.body {
        Some(b) => walk_block(b, stmt_count, expr_count, fn_count, seen, refs)
        None => ()
      }
    }
    StructItem(d) => {
      for f in d.fields {
        walk_type_refs(f.ty, seen, refs)
      }
      for t in d.tuple_fields {
        walk_type_refs(t, seen, refs)
      }
    }
    EnumItem(d) =>
      for v in d.variants {
        for t in v.tuple_fields {
          walk_type_refs(t, seen, refs)
        }
        for f in v.record_fields {
          walk_type_refs(f.ty, seen, refs)
        }
      }
    ConstItem(d) => {
      match d.ty {
        Some(t) => walk_type_refs(t, seen, refs)
        None => ()
      }
      match d.value {
        Some(v) => walk_expr(v, stmt_count, expr_count, fn_count, seen, refs)
        None => ()
      }
    }
    StaticItem(d) => {
      match d.ty {
        Some(t) => walk_type_refs(t, seen, refs)
        None => ()
      }
      match d.value {
        Some(v) => walk_expr(v, stmt_count, expr_count, fn_count, seen, refs)
        None => ()
      }
    }
    TypeItem(d) =>
      match d.target {
        Some(t) => walk_type_refs(t, seen, refs)
        None => ()
      }
    TraitItem(d) =>
      for m in d.members {
        walk_item(m, stmt_count, expr_count, fn_count, seen, refs)
      }
    ImplItem(d) => {
      match d.trait_ref {
        Some(t) => walk_type_refs(t, seen, refs)
        None => ()
      }
      walk_type_refs(d.target, seen, refs)
      for m in d.members {
        walk_item(m, stmt_count, expr_count, fn_count, seen, refs)
      }
    }
    EffectItem(d) =>
      for m in d.members {
        walk_item(m, stmt_count, expr_count, fn_count, seen, refs)
      }
    HandlerItem(d) => {
      match d.target {
        Some(t) => walk_type_refs(t, seen, refs)
        None => ()
      }
      for m in d.members {
        walk_item(m, stmt_count, expr_count, fn_count, seen, refs)
      }
    }
    ErrorItem(d) => {
      for f in d.fields {
        walk_type_refs(f.ty, seen, refs)
      }
      for t in d.tuple_fields {
        walk_type_refs(t, seen, refs)
      }
    }
    ServiceItem(d) =>
      for m in d.members {
        walk_item(m, stmt_count, expr_count, fn_count, seen, refs)
      }
    TestItem(d) =>
      walk_block(d.body, stmt_count, expr_count, fn_count, seen, refs)
    UseItem(d) => record_path_if_external(d.path, seen, refs)
    ModItem(_) | PackageItem => ()
  }
}

///|
/// Collect AST node counts and external references (`std.*`, `base.*`, etc.)
/// from a parsed `SourceFile`.
pub fn analyze_file(file : SourceFile) -> FileStats {
  let stmt_count : Ref[Int32] = { val: 0, }
  let expr_count : Ref[Int32] = { val: 0, }
  let fn_count : Ref[Int32] = { val: 0, }
  let seen : Map[String, Bool] = Map([])
  let refs : Array[String] = []
  for item in file.items {
    walk_item(item, stmt_count, expr_count, fn_count, seen, refs)
  }
  {
    fn_count: fn_count.val,
    stmt_count: stmt_count.val,
    expr_count: expr_count.val,
    external_refs: refs,
  }
}
