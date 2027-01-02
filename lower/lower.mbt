///|
#derive(Eq, Debug)
pub(all) struct LowerError {
  file : String
  message : String
}

///|
#derive(Eq, Debug)
pub(all) struct LowerStats {
  mut modules_count : Int32
  mut structs_count : Int32
  mut enums_count : Int32
  mut errors_decl_count : Int32
  mut services_count : Int32
  mut fns_count : Int32
  mut tests_count : Int32
  mut defers_desugared : Int32
  mut interps_desugared : Int32
  mut mut_lets : Int32
  mut imm_lets : Int32
  mut mut_ref_params : Int32
  mut shorthand_total : Int32
  mut shorthand_resolved : Int32
}

///|
#derive(Eq, Debug)
pub(all) struct LowerResult {
  modules : Array[@ir.Module]
  errors : Array[LowerError]
  stats : LowerStats
}

///|
priv struct Lowerer {
  symtab : SymbolTable
  current_ns : String
  mut current_file : String
  imports_set : Map[String, Bool]
  errors : Array[LowerError]
  stats : LowerStats
  loop_param_stack : Array[(String?, Array[String])]
  mut loop_tmp_seq : Int32
  mut current_fails : Array[String]
  mut current_ret_enum : String?
  mut var_enum_types : Map[String, String]
}

///|
fn Lowerer::record_external_or_ns(
  self : Lowerer,
  parts : Array[String],
) -> Unit {
  if parts.length() < 2 {
    return
  }
  // Longest-prefix match against all discovered namespaces (supports arbitrary depth).
  let mut k = parts.length() - 1
  while k >= 2 {
    let buf = StringBuilder()
    for i = 0; i < k; i = i + 1 {
      if i > 0 {
        buf.write_char('.')
      }
      buf.write_string(parts[i])
    }
    let candidate = buf.to_string()
    if candidate != self.current_ns &&
      self.symtab.namespaces.contains(candidate) {
      self.imports_set[candidate] = true
      return
    }
    k = k - 1
  }
  let one = parts[0]
  if one != self.current_ns &&
    (
      self.symtab.namespaces.contains(one) ||
      one == "std" ||
      one == "base" ||
      one == "web" ||
      one == "unorm" ||
      one == "core"
    ) {
    self.imports_set[one] = true
  }
}

///|
fn Lowerer::lower_type(self : Lowerer, ty : @blood.TypeExpr) -> @ir.TypeRef {
  match ty {
    Unit => @ir.Unit
    Infer => @ir.Infer
    Ref(_, inner) => self.lower_type(inner)
    Optional(inner) => @ir.Option(self.lower_type(inner))
    Slice(elem) => @ir.Slice(self.lower_type(elem))
    Array(elem, len_expr) => {
      let len_str = match len_expr {
        IntLit(s, _) => s
        Ident(s, _) => s
        _ => "N"
      }
      @ir.FixedArray(self.lower_type(elem), len_str)
    }
    Tuple(elems) => {
      let out : Array[@ir.TypeRef] = []
      for e in elems {
        out.push(self.lower_type(e))
      }
      @ir.Tuple(out)
    }
    FnType(params, ret, needs, fails) => {
      let ps : Array[@ir.TypeRef] = []
      for p in params {
        ps.push(self.lower_type(p))
      }
      let r = match ret {
        Some(t) => self.lower_type(t)
        None => @ir.Unit
      }
      let effs : Array[String] = []
      for n in needs {
        effs.push(type_expr_name(n))
      }
      let errs : Array[String] = []
      for f in fails {
        errs.push(type_expr_name(f))
      }
      @ir.Fn(ps, r, effs, errs)
    }
    Named(parts, args) => {
      self.record_external_or_ns(parts)
      if parts.length() == 1 && args.length() == 0 {
        match parts[0] {
          "bool" => return @ir.Bool
          "u8" => return @ir.U8
          "u16" => return @ir.U16
          "u32" => return @ir.U32
          "u64" | "usize" => return @ir.U64
          "i8" => return @ir.I8
          "i16" => return @ir.I16
          "i32" => return @ir.I32
          "i64" | "isize" => return @ir.I64
          "f32" => return @ir.F32
          "f64" => return @ir.F64
          "char" => return @ir.Char
          "str" => return @ir.Str
          "!" => return @ir.Never
          _ => ()
        }
      }
      if parts.length() == 1 && parts[0] == "Vec" && args.length() == 1 {
        return @ir.Array(self.lower_type(args[0]))
      }
      if parts.length() == 1 && parts[0] == "buf" && args.length() == 1 {
        return @ir.Array(self.lower_type(args[0]))
      }
      if parts.length() == 1 && parts[0] == "Box" && args.length() == 1 {
        return @ir.Ref(self.lower_type(args[0]))
      }
      if parts.length() == 1 && parts[0] == "Option" && args.length() == 1 {
        return @ir.Option(self.lower_type(args[0]))
      }
      let lowered_args : Array[@ir.TypeRef] = []
      for a in args {
        lowered_args.push(self.lower_type(a))
      }
      @ir.Named(join_path(parts), lowered_args)
    }
  }
}

///|
fn type_expr_name(ty : @blood.TypeExpr) -> String {
  match ty {
    Named(parts, _) => join_path(parts)
    Ref(_, inner) => type_expr_name(inner)
    Optional(inner) => type_expr_name(inner) + "?"
    Unit => "Unit"
    _ => "_"
  }
}

///|
fn extract_derives(attrs : Array[@blood.Attribute]) -> Array[String] {
  let out : Array[String] = []
  for a in attrs {
    if a.name == "derive" {
      out.push("derive")
      for n in a.arg_names {
        out.push(n)
      }
    }
  }
  out
}

///|
/// Blood `@budget(max_heap_allocs: N)` -> the heap-allocation budget, if declared.
fn extract_budget_max_heap_allocs(attrs : Array[@blood.Attribute]) -> Int? {
  for a in attrs {
    if a.name == "budget" {
      for i = 0; i < a.arg_names.length(); i = i + 1 {
        if a.arg_names[i] == "max_heap_allocs" && i < a.arg_values.length() {
          let text = a.arg_values[i]
          if text.length() > 0 {
            let mut v = 0
            let mut ok = true
            for k = 0; k < text.length(); k = k + 1 {
              let c = text.code_unit_at(k).to_int()
              if c >= 48 && c <= 57 {
                v = v * 10 + (c - 48)
              } else {
                ok = false
              }
            }
            if ok {
              return Some(v)
            }
          }
        }
      }
    }
  }
  None
}

///|
fn is_pub_vis(vis : @blood.Visibility) -> Bool {
  vis == @blood.Pub
}

///|
fn split_method_name(full_name : String) -> (String?, String) {
  let chars = full_name.to_array()
  let mut dot_idx = -1
  for i = 0; i < chars.length(); i = i + 1 {
    if chars[i] == '.' {
      dot_idx = i
      break
    }
  }
  if dot_idx < 0 {
    return (None, full_name)
  }
  let recv = StringBuilder()
  for i = 0; i < dot_idx; i = i + 1 {
    recv.write_char(chars[i])
  }
  let meth = StringBuilder()
  for i = dot_idx + 1; i < chars.length(); i = i + 1 {
    meth.write_char(chars[i])
  }
  (Some(recv.to_string()), meth.to_string())
}

///|
fn Lowerer::lower_param(self : Lowerer, p : @blood.Param) -> @ir.Param {
  let ty = match p.ty {
    Some(t) => self.lower_type(t)
    None => @ir.Infer
  }
  let pass_by_ref = p.is_mut && !p.is_self && ty.is_value_primitive()
  if pass_by_ref {
    self.stats.mut_ref_params = self.stats.mut_ref_params + 1
  }
  let default_val = match p.default_val {
    Some(e) => Some(self.lower_expr(e, None))
    None => None
  }
  { name: p.name, ty, is_mut: p.is_mut, pass_by_ref, default_val, }
}

///|
fn Lowerer::lower_field_decl(
  self : Lowerer,
  f : @blood.FieldDecl,
) -> @ir.FieldDef {
  let default_val = match f.default_val {
    Some(e) => Some(self.lower_expr(e, None))
    None => None
  }
  {
    name: f.name,
    ty: self.lower_type(f.ty),
    is_pub: is_pub_vis(f.vis),
    default_val,
  }
}

///|
fn Lowerer::lower_fn_decl(
  self : Lowerer,
  vis : @blood.Visibility,
  f : @blood.FnDecl,
  attrs : Array[@blood.Attribute],
) -> @ir.Func {
  self.stats.fns_count = self.stats.fns_count + 1
  let (receiver, short_name) = split_method_name(f.name)
  let type_params : Array[String] = []
  let type_param_bounds : Array[(String, Array[String])] = []
  for tp in f.type_params {
    type_params.push(tp.name)
    if tp.bounds.length() > 0 {
      let bs : Array[String] = []
      for b in tp.bounds {
        bs.push(type_expr_name(b))
      }
      type_param_bounds.push((tp.name, bs))
    }
  }
  let params : Array[@ir.Param] = []
  for p in f.params {
    params.push(self.lower_param(p))
  }
  let ret_type = match f.ret_type {
    Some(t) => self.lower_type(t)
    None => @ir.Unit
  }
  let ret_hint : String? = match ret_type {
    @ir.Named(n, _) => Some(n)
    _ => None
  }
  let effects : Array[String] = []
  for n in f.needs {
    effects.push(type_expr_name(n))
  }
  let errors : Array[String] = []
  for e in f.fails {
    errors.push(type_expr_name(e))
  }
  let prev_fails = self.current_fails
  let prev_ret_enum = self.current_ret_enum
  let prev_enum_types = self.var_enum_types.copy()
  self.current_fails = errors
  self.current_ret_enum = ret_hint
  for p in params {
    match p.ty {
      @ir.Named(n, _) => self.var_enum_types[p.name] = n
      _ => ()
    }
  }
  let body = match f.body {
    Some(b) => Some(self.lower_block(b, ret_hint))
    None => None
  }
  self.current_fails = prev_fails
  self.current_ret_enum = prev_ret_enum
  self.var_enum_types = prev_enum_types
  {
    name: short_name,
    receiver,
    is_pub: is_pub_vis(vis),
    type_params,
    type_param_bounds,
    params,
    ret_type,
    effects,
    errors,
    body,
    budget_max_heap_allocs: extract_budget_max_heap_allocs(attrs),
  }
}

///|
/// Collect all variable names mutated (assigned or passed as `mut`) inside a block.
fn collect_mutated_vars_block(
  block : @blood.Block,
  out : Map[String, Bool],
) -> Unit {
  for stmt in block.stmts {
    collect_mutated_vars_stmt(stmt, out)
  }
}

///|
fn collect_mutated_vars_stmt(
  stmt : @blood.Stmt,
  out : Map[String, Bool],
) -> Unit {
  match stmt {
    Let(_, _, _, init, else_blk, _) => {
      match init {
        Some(e) => collect_mutated_vars_expr(e, out)
        None => ()
      }
      match else_blk {
        Some(b) => collect_mutated_vars_block(b, out)
        None => ()
      }
    }
    Defer(e, _) | ErrDefer(e, _) => collect_mutated_vars_expr(e, out)
    Return(e, _) | Break(_, e, _) =>
      match e {
        Some(x) => collect_mutated_vars_expr(x, out)
        None => ()
      }
    Continue(_, args, _) =>
      for a in args {
        collect_mutated_vars_expr(a, out)
      }
    While(_, cond, body, _) | WhileLet(_, _, cond, body, _) => {
      collect_mutated_vars_expr(cond, out)
      collect_mutated_vars_block(body, out)
    }
    For(_, _, iter, body, _) => {
      collect_mutated_vars_expr(iter, out)
      collect_mutated_vars_block(body, out)
    }
    Loop(_, bindings, body, _) => {
      for b in bindings {
        collect_mutated_vars_expr(b.init, out)
      }
      collect_mutated_vars_block(body, out)
    }
    ExprStmt(e, _, _) => collect_mutated_vars_expr(e, out)
    ItemStmt(_) => ()
  }
}

///|
fn is_assign_op_str(op : String) -> Bool {
  match op {
    "="
    | "+="
    | "-="
    | "*="
    | "/="
    | "%="
    | "&="
    | "|="
    | "^="
    | "<<="
    | ">>=" => true
    _ => false
  }
}

///|
fn root_ident_of_expr(e : @blood.Expr) -> String? {
  match e {
    Ident(name, _) => Some(name)
    Field(recv, _, _) => root_ident_of_expr(recv)
    Index(recv, _, _) => root_ident_of_expr(recv)
    _ => None
  }
}

///|
fn collect_mutated_vars_expr(
  expr : @blood.Expr,
  out : Map[String, Bool],
) -> Unit {
  match expr {
    Binary(op, lhs, rhs, _) => {
      if is_assign_op_str(op) {
        match lhs {
          Ident(name, _) => out[name] = true
          _ => ()
        }
      }
      collect_mutated_vars_expr(lhs, out)
      collect_mutated_vars_expr(rhs, out)
    }
    Unary(op, inner, _) => {
      if op == "mut" || op == "&mut" {
        match root_ident_of_expr(inner) {
          Some(name) => out[name] = true
          None => ()
        }
      }
      collect_mutated_vars_expr(inner, out)
    }
    Call(callee, _, args, _) => {
      collect_mutated_vars_expr(callee, out)
      match callee {
        Field(recv, meth, _) if meth.has_prefix("push") =>
          match root_ident_of_expr(recv) {
            Some(name) => out[name] = true
            None => ()
          }
        _ => ()
      }
      for a in args {
        if a.is_mut {
          match root_ident_of_expr(a.value) {
            Some(name) => out[name] = true
            None => ()
          }
        }
        collect_mutated_vars_expr(a.value, out)
      }
    }
    Field(e, _, _) | TryPostfix(e, _) | Cast(e, _, _) | IsPattern(e, _, _) =>
      collect_mutated_vars_expr(e, out)
    Index(a, b, _) | ArrayRepeat(a, b, _) => {
      collect_mutated_vars_expr(a, out)
      collect_mutated_vars_expr(b, out)
    }
    CatchExpr(e, clauses, _) => {
      collect_mutated_vars_expr(e, out)
      for c in clauses {
        collect_mutated_vars_expr(c.body, out)
      }
    }
    Tuple(es, _) | ArrayLit(es, _) =>
      for e in es {
        collect_mutated_vars_expr(e, out)
      }
    ListComp(e, _, iter, guard_e, _) => {
      collect_mutated_vars_expr(e, out)
      collect_mutated_vars_expr(iter, out)
      match guard_e {
        Some(g) => collect_mutated_vars_expr(g, out)
        None => ()
      }
    }
    StructLit(_, _, fields, spread, _) => {
      for f in fields {
        match f.value {
          Some(v) => collect_mutated_vars_expr(v, out)
          None => ()
        }
      }
      match spread {
        Some(s) => collect_mutated_vars_expr(s, out)
        None => ()
      }
    }
    BlockExpr(b) => collect_mutated_vars_block(b, out)
    If(c, tb, eb, _) | IfLet(_, c, tb, eb, _) => {
      collect_mutated_vars_expr(c, out)
      collect_mutated_vars_block(tb, out)
      match eb {
        Some(e) => collect_mutated_vars_expr(e, out)
        None => ()
      }
    }
    Match(scrut, arms, _) => {
      collect_mutated_vars_expr(scrut, out)
      for arm in arms {
        match arm.guard_expr {
          Some(g) => collect_mutated_vars_expr(g, out)
          None => ()
        }
        collect_mutated_vars_expr(arm.body, out)
      }
    }
    TryCatch(b, clauses, _) => {
      collect_mutated_vars_block(b, out)
      for c in clauses {
        collect_mutated_vars_expr(c.body, out)
      }
    }
    WithExpr(hs, b, _) => {
      for h in hs {
        collect_mutated_vars_expr(h, out)
      }
      collect_mutated_vars_block(b, out)
    }
    Provide(s, b, _) => {
      collect_mutated_vars_expr(s, out)
      match b {
        Some(blk) => collect_mutated_vars_block(blk, out)
        None => ()
      }
    }
    Perform(e, _) | FailExpr(e, _) | AssertExpr(e, _) =>
      collect_mutated_vars_expr(e, out)
    Resume(e, _) | ReturnExpr(e, _) | BreakExpr(_, e, _) =>
      match e {
        Some(x) => collect_mutated_vars_expr(x, out)
        None => ()
      }
    ContinueExpr(_, args, _) =>
      for a in args {
        collect_mutated_vars_expr(a, out)
      }
    Closure(_, _, body, _) => collect_mutated_vars_expr(body, out)
    WhileExpr(_, c, b, _) => {
      collect_mutated_vars_expr(c, out)
      collect_mutated_vars_block(b, out)
    }
    ForExpr(_, _, iter, b, eb, _) => {
      collect_mutated_vars_expr(iter, out)
      collect_mutated_vars_block(b, out)
      match eb {
        Some(eblk) => collect_mutated_vars_block(eblk, out)
        None => ()
      }
    }
    LoopExpr(_, bindings, b, _) => {
      for bd in bindings {
        collect_mutated_vars_expr(bd.init, out)
      }
      collect_mutated_vars_block(b, out)
    }
    RangeExpr(s, e, _, _) => {
      match s {
        Some(x) => collect_mutated_vars_expr(x, out)
        None => ()
      }
      match e {
        Some(x) => collect_mutated_vars_expr(x, out)
        None => ()
      }
    }
    _ => ()
  }
}

///|
fn pattern_is_mutated(
  pat : @blood.Pattern,
  mutated : Map[String, Bool],
) -> Bool {
  match pat {
    Ident(name, is_mut) => is_mut || mutated.contains(name)
    Variant(_, _, args, fields, _) => {
      for a in args {
        if pattern_is_mutated(a, mutated) {
          return true
        }
      }
      for f in fields {
        if pattern_is_mutated(f.1, mutated) {
          return true
        }
      }
      false
    }
    Tuple(ps) | Array(ps) | Or(ps) => {
      for p in ps {
        if pattern_is_mutated(p, mutated) {
          return true
        }
      }
      false
    }
    _ => false
  }
}

///|
fn mark_mut_pattern(pat : @blood.Pattern) -> @blood.Pattern {
  match pat {
    Ident(name, _) => Ident(name, true)
    _ => pat
  }
}

///|
/// Lower a block from `start`, nesting each `defer` around only the following statements
/// so bindings declared before `defer` remain in scope for the deferred expression.
fn Lowerer::lower_block_from(
  self : Lowerer,
  block : @blood.Block,
  start : Int32,
  mutated : Map[String, Bool],
  expected_enum : String?,
) -> Array[@ir.Stmt] {
  let stmts : Array[@ir.Stmt] = []
  let n = block.stmts.length()
  for i = start; i < n; i = i + 1 {
    let is_last = i == n - 1
    let hint = if is_last { expected_enum } else { None }
    match block.stmts[i] {
      ErrDefer(action, _) => {
        // Coalescing across a change in exit policy would reorder mixed cleanups.
        self.stats.defers_desugared = self.stats.defers_desugared + 1
        let cleanup = self.lower_expr(action, None)
        let rest = self.lower_block_from(block, i + 1, mutated, expected_enum)
        stmts.push(@ir.TryFinally(true, { stmts: rest, }, [cleanup]))
        break
      }
      Defer(_, _) => {
        let defers : Array[@ir.Expr] = []
        let mut j = i
        while j < n {
          match block.stmts[j] {
            Defer(de, _) => {
              self.stats.defers_desugared = self.stats.defers_desugared + 1
              defers.push(self.lower_expr(de, None))
              j = j + 1
            }
            _ => break
          }
        }
        defers.rev_in_place()
        let rest = self.lower_block_from(block, j, mutated, expected_enum)
        stmts.push(@ir.TryFinally(false, { stmts: rest, }, defers))
        break
      }
      other => stmts.push(self.lower_stmt(other, mutated, hint))
    }
  }
  stmts
}

///|
/// Lower a block: performs `let` mutability analysis and desugars `defer` into `TryFinally`.
fn Lowerer::lower_block(
  self : Lowerer,
  block : @blood.Block,
  expected_enum : String?,
) -> @ir.Block {
  let mutated : Map[String, Bool] = Map([])
  collect_mutated_vars_block(block, mutated)
  let prev_enum_types = self.var_enum_types.copy()
  let out : @ir.Block = {
    stmts: self.lower_block_from(block, 0, mutated, expected_enum),
  }
  self.var_enum_types = prev_enum_types
  out
}

///|
fn collect_pattern_names(pat : @ir.Pattern, out : Array[String]) -> Unit {
  match pat {
    PatIdent(n, _) => out.push(n)
    PatVariant(_, _, args, fields, _) => {
      for a in args {
        collect_pattern_names(a, out)
      }
      for f in fields {
        collect_pattern_names(f.1, out)
      }
    }
    PatTuple(ps) | PatArray(ps) | PatOr(ps) =>
      for x in ps {
        collect_pattern_names(x, out)
      }
    _ => ()
  }
}

///|
fn pattern_bound_names(pat : @ir.Pattern) -> Array[String] {
  let out : Array[String] = []
  collect_pattern_names(pat, out)
  out
}

///|
fn Lowerer::expr_enum_hint(self : Lowerer, e : @blood.Expr) -> String? {
  match e {
    Ident(n, _) => self.var_enum_types.get(n)
    _ => None
  }
}

///|
fn Lowerer::resolve_loop_params(
  self : Lowerer,
  lbl : String?,
) -> Array[String]? {
  let mut i = self.loop_param_stack.length() - 1
  while i >= 0 {
    let entry = self.loop_param_stack[i]
    match lbl {
      None => return Some(entry.1)
      Some(want) =>
        match entry.0 {
          Some(have) if have == want => return Some(entry.1)
          _ => ()
        }
    }
    i = i - 1
  }
  None
}

///|
fn Lowerer::lower_continue_with_args(
  self : Lowerer,
  lbl : String?,
  args : Array[@blood.Expr],
) -> @ir.Block {
  let stmts : Array[@ir.Stmt] = []
  match self.resolve_loop_params(lbl) {
    Some(pnames) if pnames.length() == args.length() => {
      let seq = self.loop_tmp_seq
      self.loop_tmp_seq = seq + 1
      for i = 0; i < args.length(); i = i + 1 {
        let tmp = "_bmoon_lp_" + seq.to_string() + "_" + i.to_string()
        stmts.push(
          @ir.Let(
            @ir.PatIdent(tmp, false),
            false,
            @ir.Infer,
            Some(self.lower_expr(args[i], None)),
            None,
          ),
        )
      }
      for i = 0; i < pnames.length(); i = i + 1 {
        let tmp = "_bmoon_lp_" + seq.to_string() + "_" + i.to_string()
        stmts.push(@ir.Assign("=", @ir.Var(pnames[i]), @ir.Var(tmp)))
      }
    }
    Some(pnames) =>
      self.errors.push({
        file: self.current_file,
        message: "continue argument count mismatch: expected " +
        pnames.length().to_string() +
        ", got " +
        args.length().to_string(),
      })
    None =>
      self.errors.push({
        file: self.current_file,
        message: "continue with arguments does not match any enclosing parameterized loop",
      })
  }
  stmts.push(@ir.Continue(lbl))
  { stmts, }
}

///|
fn Lowerer::lower_param_loop(
  self : Lowerer,
  lbl : String?,
  bindings : Array[@blood.LoopBinding],
  body : @blood.Block,
  as_expr : Bool,
) -> @ir.Block {
  let stmts : Array[@ir.Stmt] = []
  let pnames : Array[String] = []
  let seq = self.loop_tmp_seq
  self.loop_tmp_seq = seq + 1
  for i = 0; i < bindings.length(); i = i + 1 {
    let b = bindings[i]
    pnames.push(b.name)
    let ty = match b.ty {
      Some(t) => self.lower_type(t)
      None => @ir.Infer
    }
    let tmp = "_bmoon_lp_init_" + seq.to_string() + "_" + i.to_string()
    let init = self.lower_expr(b.init, None)
    stmts.push(@ir.Let(@ir.PatIdent(tmp, false), false, ty, Some(init), None))
  }
  for i = 0; i < bindings.length(); i = i + 1 {
    let b = bindings[i]
    let tmp = "_bmoon_lp_init_" + seq.to_string() + "_" + i.to_string()
    let ty = match b.ty {
      Some(t) => self.lower_type(t)
      None => @ir.Infer
    }
    stmts.push(
      @ir.Let(@ir.PatIdent(b.name, true), true, ty, Some(@ir.Var(tmp)), None),
    )
  }
  self.loop_param_stack.push((lbl, pnames))
  let lowered_body = self.lower_block(body, None)
  let _ = self.loop_param_stack.pop()
  if as_expr {
    stmts.push(@ir.ExprStmt(@ir.LoopExpr(lbl, lowered_body)))
  } else {
    stmts.push(@ir.Loop(lbl, lowered_body))
  }
  { stmts, }
}

///|
fn Lowerer::lower_stmt(
  self : Lowerer,
  stmt : @blood.Stmt,
  mutated : Map[String, Bool],
  expected_enum : String?,
) -> @ir.Stmt {
  match stmt {
    Let(pat, explicit_mut, ty_opt, init_opt, else_opt, _) => {
      let computed_mut = explicit_mut || pattern_is_mutated(pat, mutated)
      if computed_mut {
        self.stats.mut_lets = self.stats.mut_lets + 1
      } else {
        self.stats.imm_lets = self.stats.imm_lets + 1
      }
      let ir_ty = match ty_opt {
        Some(t) => self.lower_type(t)
        None => @ir.Infer
      }
      let hint : String? = match ir_ty {
        @ir.Named(n, _) => Some(n)
        _ => None
      }
      let ir_pat = self.lower_pattern(pat, hint)
      match hint {
        Some(en) =>
          for n in pattern_bound_names(ir_pat) {
            self.var_enum_types[n] = en
          }
        None => ()
      }
      let ir_init = match init_opt {
        Some(e) => Some(self.lower_expr(e, hint))
        None => None
      }
      let ir_else = match else_opt {
        Some(b) => Some(self.lower_block(b, None))
        None => None
      }
      @ir.Let(ir_pat, computed_mut, ir_ty, ir_init, ir_else)
    }
    Defer(e, _) | ErrDefer(e, _) => @ir.ExprStmt(self.lower_expr(e, None))
    Return(e_opt, _) => {
      let hint = match expected_enum {
        Some(en) => Some(en)
        None => self.current_ret_enum
      }
      @ir.Return(
        match e_opt {
          Some(e) => Some(self.lower_expr(e, hint))
          None => None
        },
      )
    }
    Break(lbl, e_opt, _) =>
      @ir.Break(
        lbl,
        match e_opt {
          Some(e) => Some(self.lower_expr(e, None))
          None => None
        },
      )
    Continue(lbl, args, _) =>
      if args.length() == 0 {
        @ir.Continue(lbl)
      } else {
        @ir.ExprStmt(@ir.BlockExpr(self.lower_continue_with_args(lbl, args)))
      }
    While(lbl, cond, body, _) => {
      let lc = self.lower_expr(cond, None)
      self.loop_param_stack.push((lbl, []))
      let lb = self.lower_block(body, None)
      let _ = self.loop_param_stack.pop()
      @ir.While(lbl, lc, lb)
    }
    WhileLet(lbl, pat, expr, body, _) => {
      let hint = self.expr_enum_hint(expr)
      let lp = self.lower_pattern(pat, hint)
      let le = self.lower_expr(expr, None)
      self.loop_param_stack.push((lbl, []))
      let lb = self.lower_block(body, None)
      let _ = self.loop_param_stack.pop()
      @ir.WhileLet(lbl, lp, le, lb)
    }
    For(lbl, pat, iter, body, _) => {
      let (pat2, iter2) = match iter {
        Unary("mut", inner, _) => (mark_mut_pattern(pat), inner)
        _ => (pat, iter)
      }
      let lp = self.lower_pattern(pat2, None)
      let li = self.lower_expr(iter2, None)
      self.loop_param_stack.push((lbl, []))
      let lb = self.lower_block(body, None)
      let _ = self.loop_param_stack.pop()
      @ir.For(lbl, lp, li, lb)
    }
    Loop(lbl, bindings, body, _) =>
      if bindings.length() == 0 {
        self.loop_param_stack.push((lbl, []))
        let lb = self.lower_block(body, None)
        let _ = self.loop_param_stack.pop()
        @ir.Loop(lbl, lb)
      } else {
        @ir.ExprStmt(
          @ir.BlockExpr(self.lower_param_loop(lbl, bindings, body, false)),
        )
      }
    ExprStmt(e, _, _) =>
      match e {
        Binary(op, lhs, rhs, _) =>
          if is_assign_op_str(op) {
            let hint = self.expr_enum_hint(lhs)
            @ir.Assign(
              op,
              self.lower_expr(lhs, None),
              self.lower_expr(rhs, hint),
            )
          } else {
            @ir.ExprStmt(self.lower_expr(e, expected_enum))
          }
        _ => @ir.ExprStmt(self.lower_expr(e, expected_enum))
      }
    ItemStmt(_) => @ir.ExprStmt(@ir.UnitLit)
  }
}

///|
fn Lowerer::resolve_shorthand_name(
  self : Lowerer,
  variant : String,
  expected_enum : String?,
) -> String {
  self.stats.shorthand_total = self.stats.shorthand_total + 1
  match self.symtab.resolve_shorthand(self.current_ns, variant, expected_enum) {
    Some(en) => {
      self.stats.shorthand_resolved = self.stats.shorthand_resolved + 1
      en
    }
    None => ""
  }
}

///|
fn Lowerer::lower_pattern(
  self : Lowerer,
  pat : @blood.Pattern,
  expected_enum : String?,
) -> @ir.Pattern {
  match pat {
    Wildcard => @ir.PatWildcard
    Rest => @ir.PatRest
    Ident(name, is_mut) => @ir.PatIdent(name, is_mut)
    Literal(e) => @ir.PatLiteral(self.lower_expr(e, expected_enum))
    Variant(path, shorthand, args, fields, has_rest) => {
      let (enum_name, variant_name) = if shorthand {
        let v = if path.length() > 0 { path[0] } else { "" }
        (self.resolve_shorthand_name(v, expected_enum), v)
      } else if path.length() >= 2 {
        let en_parts : Array[String] = []
        for i = 0; i < path.length() - 1; i = i + 1 {
          en_parts.push(path[i])
        }
        (join_path(en_parts), path[path.length() - 1])
      } else if path.length() == 1 {
        ("", path[0])
      } else {
        ("", "")
      }
      let ir_args : Array[@ir.Pattern] = []
      for a in args {
        ir_args.push(self.lower_pattern(a, None))
      }
      let ir_fields : Array[(String, @ir.Pattern)] = []
      for f in fields {
        ir_fields.push((f.0, self.lower_pattern(f.1, None)))
      }
      @ir.PatVariant(enum_name, variant_name, ir_args, ir_fields, has_rest)
    }
    Tuple(ps) => {
      let out : Array[@ir.Pattern] = []
      for p in ps {
        out.push(self.lower_pattern(p, None))
      }
      @ir.PatTuple(out)
    }
    Array(ps) => {
      let out : Array[@ir.Pattern] = []
      for p in ps {
        out.push(self.lower_pattern(p, None))
      }
      @ir.PatArray(out)
    }
    Range(s, e, inc) =>
      @ir.PatRange(
        match s {
          Some(x) => Some(self.lower_expr(x, None))
          None => None
        },
        match e {
          Some(x) => Some(self.lower_expr(x, None))
          None => None
        },
        inc,
      )
    Or(ps) => {
      let out : Array[@ir.Pattern] = []
      for p in ps {
        out.push(self.lower_pattern(p, expected_enum))
      }
      @ir.PatOr(out)
    }
  }
}

///|
fn expr_chain_parts(e : @blood.Expr) -> Array[String]? {
  match e {
    Ident(name, _) => Some([name])
    Field(recv, name, _) =>
      match expr_chain_parts(recv) {
        Some(parts) => {
          parts.push(name)
          Some(parts)
        }
        None => None
      }
    _ => None
  }
}

///|
fn Lowerer::lower_expr(
  self : Lowerer,
  expr : @blood.Expr,
  expected_enum : String?,
) -> @ir.Expr {
  match expr {
    IntLit(s, _) => @ir.IntLit(s)
    FloatLit(s, _) => @ir.FloatLit(s)
    StringLit(s, _) => {
      let (res, did_desugar) = desugar_string_interp(s, fn(sub) {
        self.lower_expr(sub, None)
      })
      if did_desugar {
        self.stats.interps_desugared = self.stats.interps_desugared + 1
      }
      res
    }
    ByteStringLit(s, _) => @ir.BytesLit(s)
    CharLit(s, _) => @ir.CharLit(s)
    BoolLit(b, _) => @ir.BoolLit(b)
    Ident(name, _) => @ir.Var(name)
    ShorthandVariant(name, _) => {
      let enum_name = self.resolve_shorthand_name(name, expected_enum)
      @ir.EnumCtor(enum_name, name)
    }
    Unary(op, inner, _) =>
      if op == "move" {
        // Blood `move expr` desugars to `expr` under MoonBit GC
        self.lower_expr(inner, expected_enum)
      } else if op == "try" {
        // Expression-position `try expr` -> `TryResult(expr)` (`try?`)
        @ir.TryResult(self.lower_expr(inner, None))
      } else {
        @ir.Unary(op, self.lower_expr(inner, None))
      }
    Binary(op, lhs, rhs, _) =>
      if op == "??" {
        // Desugar `a ?? b` into `TryCatch({ stmts: [ExprStmt(a)] }, [{ pat: None, body: b }])`
        let ir_lhs = self.lower_expr(lhs, expected_enum)
        let ir_rhs = self.lower_expr(rhs, expected_enum)
        @ir.TryCatch({ stmts: [@ir.ExprStmt(ir_lhs)], }, [
          { pat: None, body: ir_rhs, },
        ])
      } else {
        @ir.Binary(op, self.lower_expr(lhs, None), self.lower_expr(rhs, None))
      }
    Call(callee, type_args, args, _) => {
      match expr_chain_parts(callee) {
        Some(parts) => self.record_external_or_ns(parts)
        None => ()
      }
      let ir_callee = self.lower_expr(callee, expected_enum)
      let ir_targs : Array[@ir.TypeRef] = []
      for ta in type_args {
        ir_targs.push(self.lower_type(ta))
      }
      let callee_ref_flags : Array[Bool]? = match expr_chain_parts(callee) {
        Some(parts) => self.symtab.fn_ref_params.get(join_path(parts))
        None => None
      }
      // Blood: `f(a, x: 1, y: 2)` fills one trailing struct parameter when the
      // labels name fields of that struct rather than parameters.
      let has_label = {
        let mut hl = false
        for a in args {
          if a.label is Some(_) {
            hl = true
          }
        }
        hl
      }
      let trailing_struct : String? = if has_label {
        match expr_chain_parts(callee) {
          Some(parts) => {
            let k = join_path(parts)
            match self.symtab.fn_last_param_struct.get(k) {
              Some(sn) => Some(sn)
              None =>
                self.symtab.fn_last_param_struct.get(parts[parts.length() - 1])
            }
          }
          None => None
        }
      } else {
        None
      }
      match trailing_struct {
        Some(struct_name) => {
          let positional : Array[@blood.CallArg] = []
          let labeled : Array[@blood.CallArg] = []
          for a in args {
            if a.label is Some(_) {
              labeled.push(a)
            } else {
              positional.push(a)
            }
          }
          if labeled.length() > 0 {
            let ir_args : Array[@ir.CallArg] = []
            for i = 0; i < positional.length(); i = i + 1 {
              let a = positional[i]
              let by_ref = if a.is_mut {
                match callee_ref_flags {
                  Some(flags) => i < flags.length() && flags[i]
                  None => false
                }
              } else {
                false
              }
              ir_args.push({
                is_mut: a.is_mut,
                by_ref,
                label: None,
                value: self.lower_expr(a.value, None),
              })
            }
            let ir_fields : Array[(String, @ir.Expr?)] = []
            for a in labeled {
              let fname = match a.label {
                Some(l) => l
                None => ""
              }
              ir_fields.push(
                (
                  fname,
                  Some(
                    self.lower_expr(
                      a.value,
                      self.symtab.field_enum_hints.get(
                        struct_name + "." + fname,
                      ),
                    ),
                  ),
                ),
              )
            }
            ir_args.push({
              is_mut: false,
              by_ref: false,
              label: None,
              value: @ir.StructLit(struct_name, ir_fields, None),
            })
            return @ir.Call(ir_callee, ir_targs, ir_args)
          }
          () // fallthrough handled below
        }
        None => ()
      }
      let ir_args : Array[@ir.CallArg] = []
      for i = 0; i < args.length(); i = i + 1 {
        let a = args[i]
        let by_ref = if a.is_mut {
          match callee_ref_flags {
            Some(flags) => i < flags.length() && flags[i]
            None => false
          }
        } else {
          false
        }
        ir_args.push({
          is_mut: a.is_mut,
          by_ref,
          label: a.label,
          value: self.lower_expr(a.value, None),
        })
      }
      @ir.Call(ir_callee, ir_targs, ir_args)
    }
    Field(recv, name, _) => {
      match expr_chain_parts(expr) {
        Some(parts) => self.record_external_or_ns(parts)
        None => ()
      }
      @ir.Field(self.lower_expr(recv, None), name)
    }
    Index(recv, idx, _) =>
      @ir.Index(self.lower_expr(recv, None), self.lower_expr(idx, None))
    TryPostfix(inner, _) => @ir.Propagate(self.lower_expr(inner, None))
    Cast(inner, ty, _) =>
      @ir.Cast(self.lower_expr(inner, None), self.lower_type(ty))
    IsPattern(inner, pat, _) =>
      @ir.IsPattern(
        self.lower_expr(inner, None),
        self.lower_pattern(pat, self.expr_enum_hint(inner)),
      )
    CatchExpr(inner, clauses, _) => {
      let ir_inner = self.lower_expr(inner, expected_enum)
      let arms : Array[@ir.CatchArm] = []
      for c in clauses {
        arms.push({
          pat: match c.pat {
            Some(p) => Some(self.lower_pattern(p, None))
            None => None
          },
          body: self.lower_expr(c.body, expected_enum),
        })
      }
      @ir.TryCatch({ stmts: [@ir.ExprStmt(ir_inner)], }, arms)
    }
    Tuple(es, _) =>
      if es.length() == 0 {
        @ir.UnitLit
      } else {
        let out : Array[@ir.Expr] = []
        for e in es {
          out.push(self.lower_expr(e, None))
        }
        @ir.TupleExpr(out)
      }
    ArrayLit(es, _) => {
      let out : Array[@ir.Expr] = []
      for e in es {
        out.push(self.lower_expr(e, None))
      }
      @ir.ArrayLit(out)
    }
    ArrayRepeat(val, len, _) =>
      @ir.ArrayRepeat(self.lower_expr(val, None), self.lower_expr(len, None))
    ListComp(body, pat, iter, guard_e, _) =>
      @ir.ListComp(
        self.lower_expr(body, None),
        self.lower_pattern(pat, None),
        self.lower_expr(iter, None),
        match guard_e {
          Some(g) => Some(self.lower_expr(g, None))
          None => None
        },
      )
    StructLit(path, shorthand, fields, spread, _) => {
      let struct_name = if shorthand {
        let v = if path.length() > 0 { path[0] } else { "" }
        let en = self.resolve_shorthand_name(v, expected_enum)
        if en.length() > 0 {
          en + "." + v
        } else {
          "." + v
        }
      } else {
        self.record_external_or_ns(path)
        join_path(path)
      }
      let ir_fields : Array[(String, @ir.Expr?)] = []
      for f in fields {
        ir_fields.push(
          (
            f.name,
            match f.value {
              Some(v) =>
                Some(
                  self.lower_expr(
                    v,
                    self.symtab.field_enum_hints.get(struct_name + "." + f.name),
                  ),
                )
              None => None
            },
          ),
        )
      }
      let ir_spread = match spread {
        Some(s) => Some(self.lower_expr(s, None))
        None => None
      }
      @ir.StructLit(struct_name, ir_fields, ir_spread)
    }
    BlockExpr(b) => @ir.BlockExpr(self.lower_block(b, expected_enum))
    If(c, tb, eb, _) =>
      @ir.If(
        self.lower_expr(c, None),
        self.lower_block(tb, expected_enum),
        match eb {
          Some(e) => Some(self.lower_expr(e, expected_enum))
          None => None
        },
      )
    IfLet(pat, scrut, tb, eb, _) =>
      @ir.IfLet(
        self.lower_pattern(pat, self.expr_enum_hint(scrut)),
        self.lower_expr(scrut, None),
        self.lower_block(tb, expected_enum),
        match eb {
          Some(e) => Some(self.lower_expr(e, expected_enum))
          None => None
        },
      )
    Match(scrut, arms, _) => {
      let ir_scrut = self.lower_expr(scrut, None)
      let scrut_hint = self.expr_enum_hint(scrut)
      let ir_arms : Array[@ir.MatchArm] = []
      for arm in arms {
        ir_arms.push({
          pat: self.lower_pattern(arm.pat, scrut_hint),
          guard_expr: match arm.guard_expr {
            Some(g) => Some(self.lower_expr(g, None))
            None => None
          },
          body: self.lower_expr(arm.body, expected_enum),
        })
      }
      @ir.Match(ir_scrut, ir_arms)
    }
    TryCatch(b, clauses, _) => {
      let ir_b = self.lower_block(b, expected_enum)
      let arms : Array[@ir.CatchArm] = []
      for c in clauses {
        arms.push({
          pat: match c.pat {
            Some(p) => Some(self.lower_pattern(p, None))
            None => None
          },
          body: self.lower_expr(c.body, expected_enum),
        })
      }
      @ir.TryCatch(ir_b, arms)
    }
    WithExpr(hs, b, _) => {
      let ir_hs : Array[@ir.Expr] = []
      for h in hs {
        ir_hs.push(self.lower_expr(h, None))
      }
      @ir.WithContext(ir_hs, self.lower_block(b, expected_enum))
    }
    Provide(svc, b_opt, _) => {
      let ir_svc = self.lower_expr(svc, None)
      let ir_b = match b_opt {
        Some(b) => self.lower_block(b, expected_enum)
        None => { stmts: [], }
      }
      @ir.WithContext([ir_svc], ir_b)
    }
    Perform(e, _) => @ir.Perform(self.lower_expr(e, None))
    Resume(e_opt, _) =>
      @ir.Resume(
        match e_opt {
          Some(e) => Some(self.lower_expr(e, None))
          None => None
        },
      )
    Closure(params, ret_opt, body, _) => {
      let ir_ps : Array[@ir.Param] = []
      for p in params {
        ir_ps.push(self.lower_param(p))
      }
      let ir_ret = match ret_opt {
        Some(t) => self.lower_type(t)
        None => @ir.Infer
      }
      @ir.Closure(ir_ps, ir_ret, self.lower_expr(body, None))
    }
    ReturnExpr(e_opt, _) =>
      @ir.ReturnExpr(
        match e_opt {
          Some(e) => Some(self.lower_expr(e, expected_enum))
          None => None
        },
      )
    FailExpr(e, _) => {
      let hint : String? = match e {
        ShorthandVariant(v, _) => {
          let mut found : String? = None
          for en in self.current_fails {
            match self.symtab.resolve_shorthand(self.current_ns, v, Some(en)) {
              Some(resolved) => {
                found = Some(resolved)
                break
              }
              None => ()
            }
          }
          found
        }
        _ => None
      }
      @ir.Raise(self.lower_expr(e, hint))
    }
    AssertExpr(e, _) => @ir.Assert(self.lower_expr(e, None))
    BreakExpr(lbl, e_opt, _) =>
      @ir.BreakExpr(
        lbl,
        match e_opt {
          Some(e) => Some(self.lower_expr(e, None))
          None => None
        },
      )
    ContinueExpr(lbl, args, _) =>
      if args.length() == 0 {
        @ir.ContinueExpr(lbl)
      } else {
        @ir.BlockExpr(self.lower_continue_with_args(lbl, args))
      }
    WhileExpr(lbl, c, b, _) => {
      let lc = self.lower_expr(c, None)
      self.loop_param_stack.push((lbl, []))
      let lb = self.lower_block(b, None)
      let _ = self.loop_param_stack.pop()
      @ir.WhileExpr(lbl, lc, lb)
    }
    ForExpr(lbl, pat, iter, b, eb, _) => {
      let (pat2, iter2) = match iter {
        Unary("mut", inner, _) => (mark_mut_pattern(pat), inner)
        _ => (pat, iter)
      }
      let lp = self.lower_pattern(pat2, None)
      let li = self.lower_expr(iter2, None)
      self.loop_param_stack.push((lbl, []))
      let lb = self.lower_block(b, None)
      let _ = self.loop_param_stack.pop()
      let leb : @ir.Block? = match eb {
        Some(eblk) => Some(self.lower_block(eblk, None))
        None => None
      }
      @ir.ForExpr(lbl, lp, li, lb, leb)
    }
    LoopExpr(lbl, bindings, b, _) =>
      if bindings.length() == 0 {
        self.loop_param_stack.push((lbl, []))
        let lb = self.lower_block(b, None)
        let _ = self.loop_param_stack.pop()
        @ir.LoopExpr(lbl, lb)
      } else {
        @ir.BlockExpr(self.lower_param_loop(lbl, bindings, b, true))
      }
    RangeExpr(s, e, inc, _) =>
      @ir.Range(
        match s {
          Some(x) => Some(self.lower_expr(x, None))
          None => None
        },
        match e {
          Some(x) => Some(self.lower_expr(x, None))
          None => None
        },
        inc,
      )
  }
}

///|
/// Lower a collection of parsed Blood source files into namespace-grouped Core IR modules.
pub fn lower_files(files : Array[(String, @blood.SourceFile)]) -> LowerResult {
  let symtab = SymbolTable::build(files)
  let errors : Array[LowerError] = []
  let stats : LowerStats = {
    modules_count: 0,
    structs_count: 0,
    enums_count: 0,
    errors_decl_count: 0,
    services_count: 0,
    fns_count: 0,
    tests_count: 0,
    defers_desugared: 0,
    interps_desugared: 0,
    mut_lets: 0,
    imm_lets: 0,
    mut_ref_params: 0,
    shorthand_total: 0,
    shorthand_resolved: 0,
  }
  // Group files by namespace
  let ns_order : Array[String] = []
  let ns_files : Map[String, Array[(String, @blood.SourceFile)]] = Map([])
  for pair in files {
    let ns = join_path(pair.1.namespace_path)
    match ns_files.get(ns) {
      Some(arr) => arr.push(pair)
      None => {
        ns_order.push(ns)
        ns_files[ns] = [pair]
      }
    }
  }
  ns_order.sort()
  let modules : Array[@ir.Module] = []
  for ns in ns_order {
    let group = match ns_files.get(ns) {
      Some(g) => g
      None => []
    }
    let lowerer : Lowerer = {
      symtab,
      current_ns: ns,
      current_file: "",
      imports_set: Map([]),
      errors,
      stats,
      loop_param_stack: [],
      loop_tmp_seq: 0,
      current_fails: [],
      current_ret_enum: None,
      var_enum_types: Map([]),
    }
    let structs : Array[@ir.StructDef] = []
    let enums : Array[@ir.EnumDef] = []
    let error_defs : Array[@ir.ErrorDef] = []
    let services : Array[@ir.ServiceDef] = []
    let traits : Array[@ir.TraitDef] = []
    let impls : Array[@ir.ImplDef] = []
    let consts : Array[@ir.ConstDef] = []
    let type_aliases : Array[@ir.TypeAliasDef] = []
    let functions : Array[@ir.Func] = []
    let tests : Array[@ir.TestDef] = []
    for pair in group {
      lowerer.current_file = pair.0
      let sf = pair.1
      for item in sf.items {
        match item.kind {
          FnItem(f) => functions.push(lowerer.lower_fn_decl(item.vis, f, item.attrs))
          StructItem(s) => {
            stats.structs_count = stats.structs_count + 1
            let tps : Array[String] = []
            for tp in s.type_params {
              tps.push(tp.name)
            }
            let fds : Array[@ir.FieldDef] = []
            for fd in s.fields {
              fds.push(lowerer.lower_field_decl(fd))
            }
            let tfds : Array[@ir.TypeRef] = []
            for tf in s.tuple_fields {
              tfds.push(lowerer.lower_type(tf))
            }
            structs.push({
              name: s.name,
              is_pub: is_pub_vis(item.vis),
              is_linear: s.is_linear,
              type_params: tps,
              fields: fds,
              tuple_fields: tfds,
              derives: extract_derives(item.attrs),
            })
          }
          EnumItem(e) => {
            stats.enums_count = stats.enums_count + 1
            let tps : Array[String] = []
            for tp in e.type_params {
              tps.push(tp.name)
            }
            let vs : Array[@ir.VariantDef] = []
            for v in e.variants {
              let tfs : Array[@ir.TypeRef] = []
              for tf in v.tuple_fields {
                tfs.push(lowerer.lower_type(tf))
              }
              let rfs : Array[@ir.FieldDef] = []
              for rf in v.record_fields {
                rfs.push(lowerer.lower_field_decl(rf))
              }
              vs.push({ name: v.name, tuple_fields: tfs, record_fields: rfs, })
            }
            enums.push({
              name: e.name,
              is_pub: is_pub_vis(item.vis),
              type_params: tps,
              variants: vs,
              derives: extract_derives(item.attrs),
            })
          }
          ErrorItem(e) => {
            stats.errors_decl_count = stats.errors_decl_count + 1
            let fds : Array[@ir.FieldDef] = []
            for fd in e.fields {
              fds.push(lowerer.lower_field_decl(fd))
            }
            let tfs : Array[@ir.TypeRef] = []
            for tf in e.tuple_fields {
              tfs.push(lowerer.lower_type(tf))
            }
            error_defs.push({
              name: e.name,
              is_pub: is_pub_vis(item.vis),
              fields: fds,
              tuple_fields: tfs,
            })
          }
          ServiceItem(s) => {
            stats.services_count = stats.services_count + 1
            let meths : Array[@ir.Func] = []
            for m in s.members {
              match m.kind {
                FnItem(f) => meths.push(lowerer.lower_fn_decl(m.vis, f, m.attrs))
                _ => ()
              }
            }
            services.push({
              name: s.name,
              is_pub: is_pub_vis(item.vis),
              methods: meths,
            })
          }
          ConstItem(c) => {
            let ty = match c.ty {
              Some(t) => lowerer.lower_type(t)
              None => @ir.Infer
            }
            let val = match c.value {
              Some(v) => Some(lowerer.lower_expr(v, None))
              None => None
            }
            consts.push({
              name: c.name,
              is_pub: is_pub_vis(item.vis),
              is_mut: false,
              ty,
              value: val,
            })
          }
          StaticItem(s) => {
            let ty = match s.ty {
              Some(t) => lowerer.lower_type(t)
              None => @ir.Infer
            }
            let val = match s.value {
              Some(v) => Some(lowerer.lower_expr(v, None))
              None => None
            }
            consts.push({
              name: s.name,
              is_pub: is_pub_vis(item.vis),
              is_mut: s.is_mut,
              ty,
              value: val,
            })
          }
          TypeItem(t) => {
            let tps : Array[String] = []
            for tp in t.type_params {
              tps.push(tp.name)
            }
            let target = match t.target {
              Some(ty) => lowerer.lower_type(ty)
              None => @ir.Unit
            }
            type_aliases.push({
              name: t.name,
              is_pub: is_pub_vis(item.vis),
              type_params: tps,
              target,
            })
          }
          ImplItem(imp) =>
            match imp.trait_ref {
              Some(tr_ref) => {
                let meths : Array[@ir.Func] = []
                for m in imp.members {
                  match m.kind {
                    FnItem(f) => meths.push(lowerer.lower_fn_decl(m.vis, f, m.attrs))
                    _ => ()
                  }
                }
                impls.push({
                  trait_name: type_expr_name(tr_ref),
                  target_ty: lowerer.lower_type(imp.target),
                  methods: meths,
                })
              }
              None => {
                let recv_name = type_expr_name(imp.target)
                for m in imp.members {
                  match m.kind {
                    FnItem(f) => {
                      let ir_fn = lowerer.lower_fn_decl(m.vis, f, m.attrs)
                      functions.push({ ..ir_fn, receiver: Some(recv_name), })
                    }
                    _ => ()
                  }
                }
              }
            }
          HandlerItem(h) =>
            for m in h.members {
              match m.kind {
                FnItem(f) => {
                  let ir_fn = lowerer.lower_fn_decl(m.vis, f, m.attrs)
                  functions.push({ ..ir_fn, receiver: Some(h.name), })
                }
                _ => ()
              }
            }
          TestItem(t) => {
            stats.tests_count = stats.tests_count + 1
            let ps : Array[@ir.Param] = []
            for p in t.params {
              ps.push(lowerer.lower_param(p))
            }
            tests.push({
              name: t.name,
              params: ps,
              body: lowerer.lower_block(t.body, None),
              budget_max_heap_allocs: extract_budget_max_heap_allocs(item.attrs),
            })
          }
          TraitItem(tr) => {
            let meths : Array[@ir.Func] = []
            for m in tr.members {
              match m.kind {
                FnItem(f) => meths.push(lowerer.lower_fn_decl(m.vis, f, m.attrs))
                _ => ()
              }
            }
            traits.push({
              name: tr.name,
              is_pub: is_pub_vis(item.vis),
              methods: meths,
            })
          }
          UseItem(u) => lowerer.record_external_or_ns(u.path)
          EffectItem(_) | ModItem(_) | PackageItem => ()
        }
      }
    }
    let imports : Array[String] = []
    for k, _ in lowerer.imports_set {
      imports.push(k)
    }
    imports.sort()
    stats.modules_count = stats.modules_count + 1
    modules.push({
      name: ns,
      imports,
      structs,
      enums,
      errors: error_defs,
      services,
      traits,
      impls,
      consts,
      type_aliases,
      functions,
      tests,
    })
  }
  { modules, errors, stats, }
}

///|
/// Convenience helper for lowering a single parsed Blood source file.
pub fn lower_single(sf : @blood.SourceFile) -> LowerResult {
  lower_files([("<input>", sf)])
}
