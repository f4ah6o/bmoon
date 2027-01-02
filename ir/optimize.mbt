///|
/// Generic, syntax-independent Core IR optimization passes for CompatMode::Generic:
///   1. In-loop pure helper inlining (bounded, hygienic alpha-renaming, non-recursive)
///   2. Block flattening, fresh-alias forwarding, and match-over-if / known-constructor folding
///   3. Non-escaping local plain-struct Scalar Replacement of Aggregates (SRA)
///
/// Zero benchmark-name or symbol-name heuristics; strictly structural & semantics-preserving.

///|
priv struct OptCtx {
  mut next_id : Int32
}

///|
fn OptCtx::fresh(self : OptCtx, base : String) -> String {
  let id = self.next_id
  self.next_id = id + 1
  "__bmoon_opt_" + id.to_string() + "_" + base
}

///|
/// Count AST nodes and verify a helper body is pure & control-flow-self-contained
/// (no return/break/continue/raise/perform/resume/try/closure/assign).
/// Returns -1 if ineligible, otherwise the node count.
fn check_pure_helper_block(blk : Block, budget : Int32) -> Int32 {
  let mut count = 1
  for stmt in blk.stmts {
    let sc = check_pure_helper_stmt(stmt, budget - count)
    if sc < 0 {
      return -1
    }
    count = count + sc
    if count > budget {
      return -1
    }
  }
  count
}

///|
fn check_pure_helper_stmt(stmt : Stmt, budget : Int32) -> Int32 {
  if budget <= 0 {
    return -1
  }
  match stmt {
    Let(_, is_mut, _, init_opt, else_opt) => {
      if is_mut || else_opt != None {
        return -1
      }
      match init_opt {
        Some(e) => {
          let c = check_pure_helper_expr(e, budget - 1)
          if c < 0 {
            -1
          } else {
            c + 1
          }
        }
        None => -1
      }
    }
    ExprStmt(e) => {
      let c = check_pure_helper_expr(e, budget - 1)
      if c < 0 {
        -1
      } else {
        c + 1
      }
    }
    _ => -1
  }
}

///|
fn check_pure_helper_expr(expr : Expr, budget : Int32) -> Int32 {
  if budget <= 0 {
    return -1
  }
  match expr {
    IntLit(_)
    | FloatLit(_)
    | StringLit(_)
    | BytesLit(_)
    | CharLit(_)
    | BoolLit(_)
    | UnitLit
    | Var(_)
    | EnumCtor(_, _) => 1
    Unary(_, inner) | Field(inner, _) | Cast(inner, _) | IsPattern(inner, _) => {
      let c = check_pure_helper_expr(inner, budget - 1)
      if c < 0 {
        -1
      } else {
        c + 1
      }
    }
    Binary(_, a, b) | Index(a, b) | ArrayRepeat(a, b) => {
      let ca = check_pure_helper_expr(a, budget - 1)
      if ca < 0 {
        return -1
      }
      let cb = check_pure_helper_expr(b, budget - 1 - ca)
      if cb < 0 {
        -1
      } else {
        1 + ca + cb
      }
    }
    Call(callee, _, args) => {
      let cc = check_pure_helper_expr(callee, budget - 1)
      if cc < 0 {
        return -1
      }
      let mut total = 1 + cc
      for a in args {
        if a.is_mut || a.by_ref {
          return -1
        }
        let ca = check_pure_helper_expr(a.value, budget - total)
        if ca < 0 {
          return -1
        }
        total = total + ca
      }
      if total > budget {
        -1
      } else {
        total
      }
    }
    TupleExpr(es) | ArrayLit(es) => {
      let mut total = 1
      for e in es {
        let ce = check_pure_helper_expr(e, budget - total)
        if ce < 0 {
          return -1
        }
        total = total + ce
      }
      if total > budget {
        -1
      } else {
        total
      }
    }
    StructLit(_, fields, spread) => {
      let mut total = 1
      for f in fields {
        match f.1 {
          Some(v) => {
            let cv = check_pure_helper_expr(v, budget - total)
            if cv < 0 {
              return -1
            }
            total = total + cv
          }
          None => total = total + 1
        }
      }
      match spread {
        Some(s) => {
          let cs = check_pure_helper_expr(s, budget - total)
          if cs < 0 {
            return -1
          }
          total = total + cs
        }
        None => ()
      }
      if total > budget {
        -1
      } else {
        total
      }
    }
    BlockExpr(blk) => check_pure_helper_block(blk, budget)
    If(cond, tb, eb) => {
      let cc = check_pure_helper_expr(cond, budget - 1)
      if cc < 0 {
        return -1
      }
      let ct = check_pure_helper_block(tb, budget - 1 - cc)
      if ct < 0 {
        return -1
      }
      let mut total = 1 + cc + ct
      match eb {
        Some(e) => {
          let ce = check_pure_helper_expr(e, budget - total)
          if ce < 0 {
            return -1
          }
          total = total + ce
        }
        None => ()
      }
      if total > budget {
        -1
      } else {
        total
      }
    }
    Match(scrut, arms) => {
      let cs = check_pure_helper_expr(scrut, budget - 1)
      if cs < 0 {
        return -1
      }
      let mut total = 1 + cs
      for arm in arms {
        match arm.guard_expr {
          Some(g) => {
            let cg = check_pure_helper_expr(g, budget - total)
            if cg < 0 {
              return -1
            }
            total = total + cg
          }
          None => ()
        }
        let cb = check_pure_helper_expr(arm.body, budget - total)
        if cb < 0 {
          return -1
        }
        total = total + cb
      }
      if total > budget {
        -1
      } else {
        total
      }
    }
    _ => -1
  }
}

///|
fn expr_calls_name(e : Expr, target : String) -> Bool {
  match e {
    Call(callee, _, args) => {
      let hit = match callee {
        Var(n) => n == target
        _ => expr_calls_name(callee, target)
      }
      if hit {
        return true
      }
      for a in args {
        if expr_calls_name(a.value, target) {
          return true
        }
      }
      false
    }
    Unary(_, a) | Field(a, _) | Cast(a, _) | IsPattern(a, _) =>
      expr_calls_name(a, target)
    Binary(_, a, b) | Index(a, b) | ArrayRepeat(a, b) =>
      expr_calls_name(a, target) || expr_calls_name(b, target)
    TupleExpr(es) | ArrayLit(es) => {
      for x in es {
        if expr_calls_name(x, target) {
          return true
        }
      }
      false
    }
    StructLit(_, fields, spread) => {
      for f in fields {
        match f.1 {
          Some(v) => if expr_calls_name(v, target) { return true }
          None => ()
        }
      }
      match spread {
        Some(s) => expr_calls_name(s, target)
        None => false
      }
    }
    BlockExpr(b) => block_calls_name(b, target)
    If(c, tb, eb) =>
      expr_calls_name(c, target) ||
      block_calls_name(tb, target) ||
      (match eb {
        Some(x) => expr_calls_name(x, target)
        None => false
      })
    Match(s, arms) => {
      if expr_calls_name(s, target) {
        return true
      }
      for arm in arms {
        match arm.guard_expr {
          Some(g) => if expr_calls_name(g, target) { return true }
          None => ()
        }
        if expr_calls_name(arm.body, target) {
          return true
        }
      }
      false
    }
    _ => false
  }
}

///|
fn block_calls_name(blk : Block, target : String) -> Bool {
  for stmt in blk.stmts {
    match stmt {
      Let(_, _, _, Some(e), _) | ExprStmt(e) =>
        if expr_calls_name(e, target) {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
fn is_inlineable_helper(f : Func) -> Bool {
  if f.receiver != None ||
    f.type_params.length() > 0 ||
    f.effects.length() > 0 ||
    f.errors.length() > 0 {
    return false
  }
  for p in f.params {
    if p.is_mut || p.pass_by_ref || p.default_val != None {
      return false
    }
  }
  match f.body {
    Some(blk) =>
      blk.stmts.length() > 0 &&
      check_pure_helper_block(blk, 120) > 0 &&
      !block_calls_name(blk, f.name)
    None => false
  }
}

///|
fn clone_rename_map(m : Map[String, String]) -> Map[String, String] {
  let out : Map[String, String] = Map([])
  m.each(fn(k, v) { out[k] = v })
  out
}

///|
fn alpha_rename_pattern(
  pat : Pattern,
  ctx : OptCtx,
  env : Map[String, String],
) -> Pattern {
  match pat {
    PatIdent(name, is_mut) => {
      let fresh = ctx.fresh(name)
      env[name] = fresh
      PatIdent(fresh, is_mut)
    }
    PatVariant(en, vn, args, fields, has_rest) => {
      let new_args : Array[Pattern] = []
      for a in args {
        new_args.push(alpha_rename_pattern(a, ctx, env))
      }
      let new_fields : Array[(String, Pattern)] = []
      for f in fields {
        new_fields.push((f.0, alpha_rename_pattern(f.1, ctx, env)))
      }
      PatVariant(en, vn, new_args, new_fields, has_rest)
    }
    PatTuple(ps) => {
      let out : Array[Pattern] = []
      for p in ps {
        out.push(alpha_rename_pattern(p, ctx, env))
      }
      PatTuple(out)
    }
    PatArray(ps) => {
      let out : Array[Pattern] = []
      for p in ps {
        out.push(alpha_rename_pattern(p, ctx, env))
      }
      PatArray(out)
    }
    PatOr(ps) => {
      let out : Array[Pattern] = []
      for p in ps {
        out.push(alpha_rename_pattern(p, ctx, env))
      }
      PatOr(out)
    }
    PatLiteral(e) => PatLiteral(alpha_rename_expr(e, ctx, env))
    PatRange(a, b, inc) =>
      PatRange(
        match a {
          Some(x) => Some(alpha_rename_expr(x, ctx, env))
          None => None
        },
        match b {
          Some(x) => Some(alpha_rename_expr(x, ctx, env))
          None => None
        },
        inc,
      )
    PatWildcard | PatRest => pat
  }
}

///|
fn alpha_rename_block(
  blk : Block,
  ctx : OptCtx,
  outer_env : Map[String, String],
) -> Block {
  let env = clone_rename_map(outer_env)
  let stmts : Array[Stmt] = []
  for stmt in blk.stmts {
    match stmt {
      Let(pat, is_mut, ty, init_opt, else_opt) => {
        let new_init = match init_opt {
          Some(e) => Some(alpha_rename_expr(e, ctx, env))
          None => None
        }
        let new_else = match else_opt {
          Some(eb) => Some(alpha_rename_block(eb, ctx, env))
          None => None
        }
        let new_pat = alpha_rename_pattern(pat, ctx, env)
        stmts.push(Let(new_pat, is_mut, ty, new_init, new_else))
      }
      ExprStmt(e) => stmts.push(ExprStmt(alpha_rename_expr(e, ctx, env)))
      other => stmts.push(other)
    }
  }
  { stmts, }
}

///|
fn alpha_rename_and_expr(
  expr : Expr,
  ctx : OptCtx,
  env : Map[String, String],
) -> Expr {
  match expr {
    Binary("&&", a, b) =>
      Binary(
        "&&",
        alpha_rename_and_expr(a, ctx, env),
        alpha_rename_and_expr(b, ctx, env),
      )
    IsPattern(inner, pat) =>
      IsPattern(
        alpha_rename_expr(inner, ctx, env),
        alpha_rename_pattern(pat, ctx, env),
      )
    _ => alpha_rename_expr(expr, ctx, env)
  }
}

///|
fn alpha_rename_expr(
  expr : Expr,
  ctx : OptCtx,
  env : Map[String, String],
) -> Expr {
  match expr {
    Var(name) =>
      match env.get(name) {
        Some(mapped) => Var(mapped)
        None => expr
      }
    Unary(op, inner) => Unary(op, alpha_rename_expr(inner, ctx, env))
    Binary(op, a, b) =>
      if op == "&&" {
        let local_env = clone_rename_map(env)
        Binary(
          op,
          alpha_rename_and_expr(a, ctx, local_env),
          alpha_rename_and_expr(b, ctx, local_env),
        )
      } else {
        Binary(
          op,
          alpha_rename_expr(a, ctx, env),
          alpha_rename_expr(b, ctx, env),
        )
      }
    Call(callee, targs, args) => {
      let new_callee = alpha_rename_expr(callee, ctx, env)
      let new_args : Array[CallArg] = []
      for a in args {
        new_args.push({ ..a, value: alpha_rename_expr(a.value, ctx, env), })
      }
      Call(new_callee, targs, new_args)
    }
    Field(base, fname) => Field(alpha_rename_expr(base, ctx, env), fname)
    Index(a, b) =>
      Index(alpha_rename_expr(a, ctx, env), alpha_rename_expr(b, ctx, env))
    Cast(inner, ty) => Cast(alpha_rename_expr(inner, ctx, env), ty)
    IsPattern(inner, pat) => {
      let sub_env = clone_rename_map(env)
      IsPattern(
        alpha_rename_expr(inner, ctx, env),
        alpha_rename_pattern(pat, ctx, sub_env),
      )
    }
    TupleExpr(es) => {
      let out : Array[Expr] = []
      for e in es {
        out.push(alpha_rename_expr(e, ctx, env))
      }
      TupleExpr(out)
    }
    ArrayLit(es) => {
      let out : Array[Expr] = []
      for e in es {
        out.push(alpha_rename_expr(e, ctx, env))
      }
      ArrayLit(out)
    }
    ArrayRepeat(a, b) =>
      ArrayRepeat(
        alpha_rename_expr(a, ctx, env),
        alpha_rename_expr(b, ctx, env),
      )
    StructLit(sname, fields, spread) => {
      let new_fields : Array[(String, Expr?)] = []
      for f in fields {
        let new_val = match f.1 {
          Some(v) => Some(alpha_rename_expr(v, ctx, env))
          None =>
            match env.get(f.0) {
              Some(mapped) => Some(Var(mapped))
              None => None
            }
        }
        new_fields.push((f.0, new_val))
      }
      let new_spread = match spread {
        Some(s) => Some(alpha_rename_expr(s, ctx, env))
        None => None
      }
      StructLit(sname, new_fields, new_spread)
    }
    BlockExpr(blk) => BlockExpr(alpha_rename_block(blk, ctx, env))
    If(c, tb, eb) => {
      let then_env = clone_rename_map(env)
      let new_c = alpha_rename_and_expr(c, ctx, then_env)
      If(
        new_c,
        alpha_rename_block(tb, ctx, then_env),
        match eb {
          Some(e) => Some(alpha_rename_expr(e, ctx, clone_rename_map(env)))
          None => None
        },
      )
    }
    IfLet(pat, scrut, tb, eb) => {
      let then_env = clone_rename_map(env)
      let new_scrut = alpha_rename_expr(scrut, ctx, then_env)
      let new_pat = alpha_rename_pattern(pat, ctx, then_env)
      IfLet(
        new_pat,
        new_scrut,
        alpha_rename_block(tb, ctx, then_env),
        match eb {
          Some(e) => Some(alpha_rename_expr(e, ctx, clone_rename_map(env)))
          None => None
        },
      )
    }
    Match(scrut, arms) => {
      let new_scrut = alpha_rename_expr(scrut, ctx, env)
      let new_arms : Array[MatchArm] = []
      for arm in arms {
        let arm_env = clone_rename_map(env)
        let new_pat = alpha_rename_pattern(arm.pat, ctx, arm_env)
        let body_env = clone_rename_map(arm_env)
        let new_guard = match arm.guard_expr {
          Some(g) => Some(alpha_rename_and_expr(g, ctx, body_env))
          None => None
        }
        let new_body = alpha_rename_expr(arm.body, ctx, body_env)
        new_arms.push({ pat: new_pat, guard_expr: new_guard, body: new_body, })
      }
      Match(new_scrut, new_arms)
    }
    _ => expr
  }
}

///|
/// Pass 1: Inline small pure module-local helper calls inside loops.
fn inline_helpers_block(
  blk : Block,
  helpers : Map[String, Func],
  shadowed : Map[String, Int32],
  ctx : OptCtx,
  in_loop : Bool,
  depth : Int32,
  active : Array[String],
) -> Block {
  let stmts : Array[Stmt] = []
  for stmt in blk.stmts {
    stmts.push(
      inline_helpers_stmt(stmt, helpers, shadowed, ctx, in_loop, depth, active),
    )
  }
  { stmts, }
}

///|
fn inline_helpers_stmt(
  stmt : Stmt,
  helpers : Map[String, Func],
  shadowed : Map[String, Int32],
  ctx : OptCtx,
  in_loop : Bool,
  depth : Int32,
  active : Array[String],
) -> Stmt {
  match stmt {
    Let(pat, is_mut, ty, init_opt, else_opt) =>
      Let(
        pat,
        is_mut,
        ty,
        match init_opt {
          Some(e) =>
            Some(
              inline_helpers_expr(
                e, helpers, shadowed, ctx, in_loop, depth, active,
              ),
            )
          None => None
        },
        match else_opt {
          Some(b) =>
            Some(
              inline_helpers_block(
                b, helpers, shadowed, ctx, in_loop, depth, active,
              ),
            )
          None => None
        },
      )
    TryFinally(on_error, body, defers) => {
      let new_defers : Array[Expr] = []
      for d in defers {
        new_defers.push(
          inline_helpers_expr(d, helpers, shadowed, ctx, in_loop, depth, active),
        )
      }
      TryFinally(
        on_error,
        inline_helpers_block(
          body, helpers, shadowed, ctx, in_loop, depth, active,
        ),
        new_defers,
      )
    }
    Assign(op, lhs, rhs) =>
      Assign(
        op,
        inline_helpers_expr(lhs, helpers, shadowed, ctx, in_loop, depth, active),
        inline_helpers_expr(rhs, helpers, shadowed, ctx, in_loop, depth, active),
      )
    Return(e_opt) =>
      Return(
        match e_opt {
          Some(e) =>
            Some(
              inline_helpers_expr(
                e, helpers, shadowed, ctx, in_loop, depth, active,
              ),
            )
          None => None
        },
      )
    Break(lbl, e_opt) =>
      Break(
        lbl,
        match e_opt {
          Some(e) =>
            Some(
              inline_helpers_expr(
                e, helpers, shadowed, ctx, in_loop, depth, active,
              ),
            )
          None => None
        },
      )
    Continue(lbl) => Continue(lbl)
    While(lbl, cond, body) =>
      While(
        lbl,
        inline_helpers_expr(cond, helpers, shadowed, ctx, true, depth, active),
        inline_helpers_block(body, helpers, shadowed, ctx, true, depth, active),
      )
    WhileLet(lbl, pat, expr, body) =>
      WhileLet(
        lbl,
        pat,
        inline_helpers_expr(expr, helpers, shadowed, ctx, true, depth, active),
        inline_helpers_block(body, helpers, shadowed, ctx, true, depth, active),
      )
    For(lbl, pat, iter, body) =>
      For(
        lbl,
        pat,
        inline_helpers_expr(
          iter, helpers, shadowed, ctx, in_loop, depth, active,
        ),
        inline_helpers_block(body, helpers, shadowed, ctx, true, depth, active),
      )
    Loop(lbl, body) =>
      Loop(
        lbl,
        inline_helpers_block(body, helpers, shadowed, ctx, true, depth, active),
      )
    ExprStmt(e) =>
      ExprStmt(
        inline_helpers_expr(e, helpers, shadowed, ctx, in_loop, depth, active),
      )
  }
}

///|
fn inline_helpers_expr(
  expr : Expr,
  helpers : Map[String, Func],
  shadowed : Map[String, Int32],
  ctx : OptCtx,
  in_loop : Bool,
  depth : Int32,
  active : Array[String],
) -> Expr {
  match expr {
    Call(callee, targs, args) => {
      let new_args : Array[CallArg] = []
      for a in args {
        new_args.push({
          ..a,
          value: inline_helpers_expr(
            a.value,
            helpers,
            shadowed,
            ctx,
            in_loop,
            depth,
            active,
          ),
        })
      }
      if in_loop && depth < 3 && targs.length() == 0 {
        match callee {
          Var(fname) if !active.contains(fname) && !shadowed.contains(fname) =>
            match helpers.get(fname) {
              Some(f) if f.params.length() == new_args.length() => {
                let mut all_plain = true
                for a in new_args {
                  if a.is_mut || a.by_ref || a.label != None {
                    all_plain = false
                    break
                  }
                }
                if all_plain {
                  match f.body {
                    Some(fbody) => {
                      let env : Map[String, String] = Map([])
                      let stmts : Array[Stmt] = []
                      for i = 0; i < f.params.length(); i = i + 1 {
                        let p = f.params[i]
                        let fresh = ctx.fresh(p.name)
                        env[p.name] = fresh
                        stmts.push(
                          Let(
                            PatIdent(fresh, false),
                            false,
                            p.ty,
                            Some(new_args[i].value),
                            None,
                          ),
                        )
                      }
                      let renamed = alpha_rename_block(fbody, ctx, env)
                      for s in renamed.stmts {
                        stmts.push(s)
                      }
                      let next_active : Array[String] = []
                      for n in active {
                        next_active.push(n)
                      }
                      next_active.push(fname)
                      return BlockExpr(
                        inline_helpers_block(
                          { stmts, },
                          helpers,
                          shadowed,
                          ctx,
                          true,
                          depth + 1,
                          next_active,
                        ),
                      )
                    }
                    None => ()
                  }
                }
              }
              _ => ()
            }
          _ => ()
        }
      }
      Call(
        inline_helpers_expr(
          callee, helpers, shadowed, ctx, in_loop, depth, active,
        ),
        targs,
        new_args,
      )
    }
    Unary(op, inner) =>
      Unary(
        op,
        inline_helpers_expr(
          inner, helpers, shadowed, ctx, in_loop, depth, active,
        ),
      )
    Binary(op, a, b) =>
      Binary(
        op,
        inline_helpers_expr(a, helpers, shadowed, ctx, in_loop, depth, active),
        inline_helpers_expr(b, helpers, shadowed, ctx, in_loop, depth, active),
      )
    Field(base, fname) =>
      Field(
        inline_helpers_expr(
          base, helpers, shadowed, ctx, in_loop, depth, active,
        ),
        fname,
      )
    Index(a, b) =>
      Index(
        inline_helpers_expr(a, helpers, shadowed, ctx, in_loop, depth, active),
        inline_helpers_expr(b, helpers, shadowed, ctx, in_loop, depth, active),
      )
    Cast(inner, ty) =>
      Cast(
        inline_helpers_expr(
          inner, helpers, shadowed, ctx, in_loop, depth, active,
        ),
        ty,
      )
    IsPattern(inner, pat) =>
      IsPattern(
        inline_helpers_expr(
          inner, helpers, shadowed, ctx, in_loop, depth, active,
        ),
        pat,
      )
    TupleExpr(es) => {
      let out : Array[Expr] = []
      for e in es {
        out.push(
          inline_helpers_expr(e, helpers, shadowed, ctx, in_loop, depth, active),
        )
      }
      TupleExpr(out)
    }
    ArrayLit(es) => {
      let out : Array[Expr] = []
      for e in es {
        out.push(
          inline_helpers_expr(e, helpers, shadowed, ctx, in_loop, depth, active),
        )
      }
      ArrayLit(out)
    }
    ArrayRepeat(a, b) =>
      ArrayRepeat(
        inline_helpers_expr(a, helpers, shadowed, ctx, in_loop, depth, active),
        inline_helpers_expr(b, helpers, shadowed, ctx, in_loop, depth, active),
      )
    StructLit(sname, fields, spread) => {
      let new_fields : Array[(String, Expr?)] = []
      for f in fields {
        new_fields.push(
          (
            f.0,
            match f.1 {
              Some(v) =>
                Some(
                  inline_helpers_expr(
                    v, helpers, shadowed, ctx, in_loop, depth, active,
                  ),
                )
              None => None
            },
          ),
        )
      }
      StructLit(
        sname,
        new_fields,
        match spread {
          Some(s) =>
            Some(
              inline_helpers_expr(
                s, helpers, shadowed, ctx, in_loop, depth, active,
              ),
            )
          None => None
        },
      )
    }
    BlockExpr(blk) =>
      BlockExpr(
        inline_helpers_block(
          blk, helpers, shadowed, ctx, in_loop, depth, active,
        ),
      )
    If(c, tb, eb) =>
      If(
        inline_helpers_expr(c, helpers, shadowed, ctx, in_loop, depth, active),
        inline_helpers_block(tb, helpers, shadowed, ctx, in_loop, depth, active),
        match eb {
          Some(e) =>
            Some(
              inline_helpers_expr(
                e, helpers, shadowed, ctx, in_loop, depth, active,
              ),
            )
          None => None
        },
      )
    IfLet(pat, scrut, tb, eb) =>
      IfLet(
        pat,
        inline_helpers_expr(
          scrut, helpers, shadowed, ctx, in_loop, depth, active,
        ),
        inline_helpers_block(tb, helpers, shadowed, ctx, in_loop, depth, active),
        match eb {
          Some(e) =>
            Some(
              inline_helpers_expr(
                e, helpers, shadowed, ctx, in_loop, depth, active,
              ),
            )
          None => None
        },
      )
    Match(scrut, arms) => {
      let new_arms : Array[MatchArm] = []
      for arm in arms {
        new_arms.push({
          pat: arm.pat,
          guard_expr: match arm.guard_expr {
            Some(g) =>
              Some(
                inline_helpers_expr(
                  g, helpers, shadowed, ctx, in_loop, depth, active,
                ),
              )
            None => None
          },
          body: inline_helpers_expr(
            arm.body,
            helpers,
            shadowed,
            ctx,
            in_loop,
            depth,
            active,
          ),
        })
      }
      Match(
        inline_helpers_expr(
          scrut, helpers, shadowed, ctx, in_loop, depth, active,
        ),
        new_arms,
      )
    }
    TryCatch(blk, arms) => {
      let new_arms : Array[CatchArm] = []
      for arm in arms {
        new_arms.push({
          pat: arm.pat,
          body: inline_helpers_expr(
            arm.body,
            helpers,
            shadowed,
            ctx,
            in_loop,
            depth,
            active,
          ),
        })
      }
      TryCatch(
        inline_helpers_block(
          blk, helpers, shadowed, ctx, in_loop, depth, active,
        ),
        new_arms,
      )
    }
    WhileExpr(lbl, cond, body) =>
      WhileExpr(
        lbl,
        inline_helpers_expr(cond, helpers, shadowed, ctx, true, depth, active),
        inline_helpers_block(body, helpers, shadowed, ctx, true, depth, active),
      )
    ForExpr(lbl, pat, iter, body, else_body) =>
      ForExpr(
        lbl,
        pat,
        inline_helpers_expr(
          iter, helpers, shadowed, ctx, in_loop, depth, active,
        ),
        inline_helpers_block(body, helpers, shadowed, ctx, true, depth, active),
        match else_body {
          Some(b) =>
            Some(
              inline_helpers_block(
                b, helpers, shadowed, ctx, true, depth, active,
              ),
            )
          None => None
        },
      )
    LoopExpr(lbl, body) =>
      LoopExpr(
        lbl,
        inline_helpers_block(body, helpers, shadowed, ctx, true, depth, active),
      )
    _ => expr
  }
}

///|
/// Pass 2: Block flattening, fresh-alias forwarding, and match-over-if / known-constructor folding.
fn is_fresh_opt_let(stmt : Stmt) -> Bool {
  match stmt {
    Let(PatIdent(name, false), false, _, Some(_), None) =>
      name.has_prefix("__bmoon_opt_")
    _ => false
  }
}

///|
fn ensure_else_expr(e : Expr) -> Expr {
  match e {
    If(_, _, _) | IfLet(_, _, _, _) | BlockExpr(_) => e
    other => BlockExpr({ stmts: [ExprStmt(other)], })
  }
}

///|
fn flatten_else_expr(e : Expr) -> Expr {
  match e {
    If(_, _, _) | IfLet(_, _, _, _) => flatten_expr(e)
    BlockExpr(b) => BlockExpr(flatten_block_exprs(b))
    other => BlockExpr({ stmts: [ExprStmt(flatten_expr(other))], })
  }
}

///|
fn flatten_single_expr_block(expr : Expr) -> Expr {
  match expr {
    BlockExpr(blk) if blk.stmts.length() == 1 =>
      match blk.stmts[0] {
        ExprStmt(inner) => flatten_single_expr_block(inner)
        _ => expr
      }
    _ => expr
  }
}

///|
fn is_simple_assign_lhs(lhs : Expr) -> Bool {
  match lhs {
    Var(_) => true
    Field(Var(_), _) => true
    _ => false
  }
}

///|
fn flatten_block_exprs(blk : Block) -> Block {
  let out : Array[Stmt] = []
  for stmt in blk.stmts {
    match stmt {
      Assign("=", lhs, BlockExpr(inner)) if inner.stmts.length() >= 2 &&
        is_simple_assign_lhs(lhs) => {
        let flat_inner = flatten_block_exprs(inner)
        let n = flat_inner.stmts.length()
        let mut all_fresh_prefix = true
        for i = 0; i < n - 1; i = i + 1 {
          if !is_fresh_opt_let(flat_inner.stmts[i]) {
            all_fresh_prefix = false
            break
          }
        }
        match flat_inner.stmts[n - 1] {
          ExprStmt(last_e) if all_fresh_prefix => {
            for i = 0; i < n - 1; i = i + 1 {
              out.push(flat_inner.stmts[i])
            }
            out.push(
              Assign("=", lhs, flatten_single_expr_block(flatten_expr(last_e))),
            )
          }
          _ => out.push(Assign("=", lhs, BlockExpr(flat_inner)))
        }
      }
      Let(pat, is_mut, ty, Some(BlockExpr(inner)), None) if inner.stmts.length() >=
        2 => {
        let flat_inner = flatten_block_exprs(inner)
        let n = flat_inner.stmts.length()
        let mut all_fresh_prefix = true
        for i = 0; i < n - 1; i = i + 1 {
          if !is_fresh_opt_let(flat_inner.stmts[i]) {
            all_fresh_prefix = false
            break
          }
        }
        match flat_inner.stmts[n - 1] {
          ExprStmt(last_e) if all_fresh_prefix => {
            for i = 0; i < n - 1; i = i + 1 {
              out.push(flat_inner.stmts[i])
            }
            out.push(
              Let(
                pat,
                is_mut,
                ty,
                Some(flatten_single_expr_block(flatten_expr(last_e))),
                None,
              ),
            )
          }
          _ => out.push(Let(pat, is_mut, ty, Some(BlockExpr(flat_inner)), None))
        }
      }
      other => out.push(flatten_stmt(other))
    }
  }
  { stmts: out, }
}

///|
fn flatten_stmt(stmt : Stmt) -> Stmt {
  match stmt {
    Let(pat, is_mut, ty, init_opt, else_opt) =>
      Let(
        pat,
        is_mut,
        ty,
        match init_opt {
          Some(e) => Some(flatten_expr(e))
          None => None
        },
        match else_opt {
          Some(b) => Some(flatten_block_exprs(b))
          None => None
        },
      )
    TryFinally(on_error, body, defers) => {
      let ds : Array[Expr] = []
      for d in defers {
        ds.push(flatten_expr(d))
      }
      TryFinally(on_error, flatten_block_exprs(body), ds)
    }
    Assign(op, lhs, rhs) => Assign(op, flatten_expr(lhs), flatten_expr(rhs))
    Return(Some(e)) => Return(Some(flatten_expr(e)))
    Break(lbl, Some(e)) => Break(lbl, Some(flatten_expr(e)))
    While(lbl, c, b) => While(lbl, flatten_expr(c), flatten_block_exprs(b))
    WhileLet(lbl, p, c, b) =>
      WhileLet(lbl, p, flatten_expr(c), flatten_block_exprs(b))
    For(lbl, p, it, b) => For(lbl, p, flatten_expr(it), flatten_block_exprs(b))
    Loop(lbl, b) => Loop(lbl, flatten_block_exprs(b))
    ExprStmt(e) => ExprStmt(flatten_expr(e))
    other => other
  }
}

///|
fn flatten_expr(expr : Expr) -> Expr {
  let e = flatten_single_expr_block(expr)
  match e {
    Unary(op, inner) => Unary(op, flatten_expr(inner))
    Binary(op, a, b) => Binary(op, flatten_expr(a), flatten_expr(b))
    Call(callee, targs, args) => {
      let new_args : Array[CallArg] = []
      for a in args {
        new_args.push({ ..a, value: flatten_expr(a.value), })
      }
      Call(flatten_expr(callee), targs, new_args)
    }
    Field(base, fname) => Field(flatten_expr(base), fname)
    Index(a, b) => Index(flatten_expr(a), flatten_expr(b))
    Cast(inner, ty) => Cast(flatten_expr(inner), ty)
    IsPattern(inner, pat) => IsPattern(flatten_expr(inner), pat)
    TupleExpr(es) => TupleExpr(es.map(flatten_expr))
    ArrayLit(es) => ArrayLit(es.map(flatten_expr))
    ArrayRepeat(a, b) => ArrayRepeat(flatten_expr(a), flatten_expr(b))
    StructLit(sname, fields, spread) => {
      let new_fields : Array[(String, Expr?)] = []
      for f in fields {
        new_fields.push(
          (
            f.0,
            match f.1 {
              Some(v) => Some(flatten_expr(v))
              None => None
            },
          ),
        )
      }
      StructLit(
        sname,
        new_fields,
        match spread {
          Some(s) => Some(flatten_expr(s))
          None => None
        },
      )
    }
    BlockExpr(blk) =>
      flatten_single_expr_block(BlockExpr(flatten_block_exprs(blk)))
    If(c, tb, eb) =>
      If(
        flatten_expr(c),
        flatten_block_exprs(tb),
        match eb {
          Some(x) => Some(flatten_else_expr(x))
          None => None
        },
      )
    IfLet(pat, s, tb, eb) =>
      IfLet(
        pat,
        flatten_expr(s),
        flatten_block_exprs(tb),
        match eb {
          Some(x) => Some(flatten_else_expr(x))
          None => None
        },
      )
    Match(s, arms) => {
      let new_arms : Array[MatchArm] = []
      for arm in arms {
        new_arms.push({
          pat: arm.pat,
          guard_expr: match arm.guard_expr {
            Some(g) => Some(flatten_expr(g))
            None => None
          },
          body: flatten_expr(arm.body),
        })
      }
      Match(flatten_expr(s), new_arms)
    }
    TryCatch(blk, arms) => {
      let new_arms : Array[CatchArm] = []
      for arm in arms {
        new_arms.push({ pat: arm.pat, body: flatten_expr(arm.body), })
      }
      TryCatch(flatten_block_exprs(blk), new_arms)
    }
    WhileExpr(lbl, c, b) =>
      WhileExpr(lbl, flatten_expr(c), flatten_block_exprs(b))
    ForExpr(lbl, p, it, b, eb) =>
      ForExpr(
        lbl,
        p,
        flatten_expr(it),
        flatten_block_exprs(b),
        match eb {
          Some(blk) => Some(flatten_block_exprs(blk))
          None => None
        },
      )
    LoopExpr(lbl, b) => LoopExpr(lbl, flatten_block_exprs(b))
    _ => e
  }
}

///|
fn collect_mutated_or_bound_stmt(stmt : Stmt, out : Map[String, Bool]) -> Unit {
  match stmt {
    Let(pat, _, _, init_opt, else_opt) => {
      collect_pat_names(pat, out)
      match init_opt {
        Some(e) => collect_mutated_expr(e, out)
        None => ()
      }
      match else_opt {
        Some(b) => collect_mutated_or_bound_block(b, out)
        None => ()
      }
    }
    Assign(_, lhs, rhs) => {
      match root_var_name(lhs) {
        Some(n) => out[n] = true
        None => ()
      }
      collect_mutated_expr(lhs, out)
      collect_mutated_expr(rhs, out)
    }
    TryFinally(_, body, defers) => {
      collect_mutated_or_bound_block(body, out)
      for d in defers {
        collect_mutated_expr(d, out)
      }
    }
    Return(Some(e)) | Break(_, Some(e)) | ExprStmt(e) =>
      collect_mutated_expr(e, out)
    While(_, c, b) => {
      collect_mutated_expr(c, out)
      collect_mutated_or_bound_block(b, out)
    }
    WhileLet(_, pat, c, b) | For(_, pat, c, b) => {
      collect_pat_names(pat, out)
      collect_mutated_expr(c, out)
      collect_mutated_or_bound_block(b, out)
    }
    Loop(_, b) => collect_mutated_or_bound_block(b, out)
    _ => ()
  }
}

///|
fn collect_mutated_or_bound_block(blk : Block, out : Map[String, Bool]) -> Unit {
  for s in blk.stmts {
    collect_mutated_or_bound_stmt(s, out)
  }
}

///|
fn collect_mutated_expr(e : Expr, out : Map[String, Bool]) -> Unit {
  match e {
    Call(callee, _, args) => {
      collect_mutated_expr(callee, out)
      for a in args {
        if a.is_mut || a.by_ref {
          match root_var_name(a.value) {
            Some(n) => out[n] = true
            None => ()
          }
        }
        collect_mutated_expr(a.value, out)
      }
    }
    Unary(_, a) | Field(a, _) | Cast(a, _) | IsPattern(a, _) =>
      collect_mutated_expr(a, out)
    Binary(_, a, b) | Index(a, b) | ArrayRepeat(a, b) => {
      collect_mutated_expr(a, out)
      collect_mutated_expr(b, out)
    }
    TupleExpr(es) | ArrayLit(es) =>
      for x in es {
        collect_mutated_expr(x, out)
      }
    StructLit(_, fields, spread) => {
      for f in fields {
        match f.1 {
          Some(v) => collect_mutated_expr(v, out)
          None => ()
        }
      }
      match spread {
        Some(s) => collect_mutated_expr(s, out)
        None => ()
      }
    }
    BlockExpr(b) | LoopExpr(_, b) => collect_mutated_or_bound_block(b, out)
    If(c, tb, eb) => {
      collect_mutated_expr(c, out)
      collect_mutated_or_bound_block(tb, out)
      match eb {
        Some(x) => collect_mutated_expr(x, out)
        None => ()
      }
    }
    IfLet(pat, c, tb, eb) => {
      collect_pat_names(pat, out)
      collect_mutated_expr(c, out)
      collect_mutated_or_bound_block(tb, out)
      match eb {
        Some(x) => collect_mutated_expr(x, out)
        None => ()
      }
    }
    Match(s, arms) => {
      collect_mutated_expr(s, out)
      for arm in arms {
        collect_pat_names(arm.pat, out)
        match arm.guard_expr {
          Some(g) => collect_mutated_expr(g, out)
          None => ()
        }
        collect_mutated_expr(arm.body, out)
      }
    }
    TryCatch(b, arms) => {
      collect_mutated_or_bound_block(b, out)
      for arm in arms {
        match arm.pat {
          Some(p) => collect_pat_names(p, out)
          None => ()
        }
        collect_mutated_expr(arm.body, out)
      }
    }
    WhileExpr(_, c, b) => {
      collect_mutated_expr(c, out)
      collect_mutated_or_bound_block(b, out)
    }
    ForExpr(_, pat, c, b, eb) => {
      collect_pat_names(pat, out)
      collect_mutated_expr(c, out)
      collect_mutated_or_bound_block(b, out)
      match eb {
        Some(blk) => collect_mutated_or_bound_block(blk, out)
        None => ()
      }
    }
    Closure(ps, _, body) => {
      for p in ps {
        out[p.name] = true
      }
      collect_mutated_expr(body, out)
    }
    _ => ()
  }
}

///|
fn collect_pat_names(pat : Pattern, out : Map[String, Bool]) -> Unit {
  match pat {
    PatIdent(name, _) => out[name] = true
    PatVariant(_, _, args, fields, _) => {
      for a in args {
        collect_pat_names(a, out)
      }
      for f in fields {
        collect_pat_names(f.1, out)
      }
    }
    PatTuple(ps) | PatArray(ps) | PatOr(ps) =>
      for p in ps {
        collect_pat_names(p, out)
      }
    _ => ()
  }
}

///|
fn root_var_name(e : Expr) -> String? {
  match e {
    Var(n) => Some(n)
    Field(base, _) => root_var_name(base)
    Index(base, _) => root_var_name(base)
    _ => None
  }
}

///|
fn subst_var_stmt(stmt : Stmt, from : String, to : String) -> Stmt {
  match stmt {
    Let(pat, is_mut, ty, init_opt, else_opt) =>
      Let(
        pat,
        is_mut,
        ty,
        match init_opt {
          Some(e) => Some(subst_var_expr(e, from, to))
          None => None
        },
        match else_opt {
          Some(b) => Some(subst_var_block(b, from, to))
          None => None
        },
      )
    TryFinally(on_error, body, defers) => {
      let ds : Array[Expr] = []
      for d in defers {
        ds.push(subst_var_expr(d, from, to))
      }
      TryFinally(on_error, subst_var_block(body, from, to), ds)
    }
    Assign(op, lhs, rhs) =>
      Assign(op, subst_var_expr(lhs, from, to), subst_var_expr(rhs, from, to))
    Return(Some(e)) => Return(Some(subst_var_expr(e, from, to)))
    Break(lbl, Some(e)) => Break(lbl, Some(subst_var_expr(e, from, to)))
    While(lbl, c, b) =>
      While(lbl, subst_var_expr(c, from, to), subst_var_block(b, from, to))
    WhileLet(lbl, p, c, b) =>
      WhileLet(
        lbl,
        p,
        subst_var_expr(c, from, to),
        subst_var_block(b, from, to),
      )
    For(lbl, p, it, b) =>
      For(lbl, p, subst_var_expr(it, from, to), subst_var_block(b, from, to))
    Loop(lbl, b) => Loop(lbl, subst_var_block(b, from, to))
    ExprStmt(e) => ExprStmt(subst_var_expr(e, from, to))
    other => other
  }
}

///|
fn subst_var_block(blk : Block, from : String, to : String) -> Block {
  let out : Array[Stmt] = []
  for s in blk.stmts {
    out.push(subst_var_stmt(s, from, to))
  }
  { stmts: out, }
}

///|
fn subst_var_expr(expr : Expr, from : String, to : String) -> Expr {
  match expr {
    Var(n) => if n == from { Var(to) } else { expr }
    Unary(op, a) => Unary(op, subst_var_expr(a, from, to))
    Binary(op, a, b) =>
      Binary(op, subst_var_expr(a, from, to), subst_var_expr(b, from, to))
    Call(callee, targs, args) => {
      let new_args : Array[CallArg] = []
      for a in args {
        new_args.push({ ..a, value: subst_var_expr(a.value, from, to), })
      }
      Call(subst_var_expr(callee, from, to), targs, new_args)
    }
    Field(base, fname) => Field(subst_var_expr(base, from, to), fname)
    Index(a, b) =>
      Index(subst_var_expr(a, from, to), subst_var_expr(b, from, to))
    Cast(a, ty) => Cast(subst_var_expr(a, from, to), ty)
    IsPattern(a, pat) => IsPattern(subst_var_expr(a, from, to), pat)
    TupleExpr(es) => TupleExpr(es.map(fn(x) { subst_var_expr(x, from, to) }))
    ArrayLit(es) => ArrayLit(es.map(fn(x) { subst_var_expr(x, from, to) }))
    ArrayRepeat(a, b) =>
      ArrayRepeat(subst_var_expr(a, from, to), subst_var_expr(b, from, to))
    StructLit(sname, fields, spread) => {
      let new_fields : Array[(String, Expr?)] = []
      for f in fields {
        let nv = match f.1 {
          Some(v) => Some(subst_var_expr(v, from, to))
          None => if f.0 == from { Some(Var(to)) } else { None }
        }
        new_fields.push((f.0, nv))
      }
      StructLit(
        sname,
        new_fields,
        match spread {
          Some(s) => Some(subst_var_expr(s, from, to))
          None => None
        },
      )
    }
    BlockExpr(b) => BlockExpr(subst_var_block(b, from, to))
    If(c, tb, eb) =>
      If(
        subst_var_expr(c, from, to),
        subst_var_block(tb, from, to),
        match eb {
          Some(x) => Some(subst_var_expr(x, from, to))
          None => None
        },
      )
    IfLet(pat, s, tb, eb) =>
      IfLet(
        pat,
        subst_var_expr(s, from, to),
        subst_var_block(tb, from, to),
        match eb {
          Some(x) => Some(subst_var_expr(x, from, to))
          None => None
        },
      )
    Match(s, arms) => {
      let new_arms : Array[MatchArm] = []
      for arm in arms {
        new_arms.push({
          pat: arm.pat,
          guard_expr: match arm.guard_expr {
            Some(g) => Some(subst_var_expr(g, from, to))
            None => None
          },
          body: subst_var_expr(arm.body, from, to),
        })
      }
      Match(subst_var_expr(s, from, to), new_arms)
    }
    TryCatch(b, arms) => {
      let new_arms : Array[CatchArm] = []
      for arm in arms {
        new_arms.push({
          pat: arm.pat,
          body: subst_var_expr(arm.body, from, to),
        })
      }
      TryCatch(subst_var_block(b, from, to), new_arms)
    }
    WhileExpr(lbl, c, b) =>
      WhileExpr(lbl, subst_var_expr(c, from, to), subst_var_block(b, from, to))
    ForExpr(lbl, p, it, b, eb) =>
      ForExpr(
        lbl,
        p,
        subst_var_expr(it, from, to),
        subst_var_block(b, from, to),
        match eb {
          Some(blk) => Some(subst_var_block(blk, from, to))
          None => None
        },
      )
    LoopExpr(lbl, b) => LoopExpr(lbl, subst_var_block(b, from, to))
    _ => expr
  }
}

///|
/// Forward fresh `__bmoon_opt_*` immutable variable aliases when the source variable
/// is neither mutated nor shadowed in the remaining statements of the block.
fn forward_fresh_aliases_block(blk : Block) -> Block {
  let stmts : Array[Stmt] = []
  for s in blk.stmts {
    stmts.push(s)
  }
  let n = stmts.length()
  let mut i = 0
  let out : Array[Stmt] = []
  while i < n {
    let cur = stmts[i]
    let mut forwarded = false
    match cur {
      Let(PatIdent(alias_name, false), false, _, Some(Var(src_name)), None) if alias_name.has_prefix(
          "__bmoon_opt_",
        ) => {
        let mut_or_bound : Map[String, Bool] = Map([])
        for j = i + 1; j < n; j = j + 1 {
          collect_mutated_or_bound_stmt(stmts[j], mut_or_bound)
        }
        if !mut_or_bound.contains(src_name) &&
          !mut_or_bound.contains(alias_name) {
          for j = i + 1; j < n; j = j + 1 {
            stmts[j] = subst_var_stmt(stmts[j], alias_name, src_name)
          }
          forwarded = true
        }
      }
      _ => ()
    }
    if !forwarded {
      out.push(forward_fresh_aliases_stmt(cur))
    }
    i = i + 1
  }
  { stmts: out, }
}

///|
fn forward_fresh_aliases_stmt(stmt : Stmt) -> Stmt {
  match stmt {
    Let(pat, is_mut, ty, init_opt, else_opt) =>
      Let(
        pat,
        is_mut,
        ty,
        match init_opt {
          Some(e) => Some(forward_fresh_aliases_expr(e))
          None => None
        },
        match else_opt {
          Some(b) => Some(forward_fresh_aliases_block(b))
          None => None
        },
      )
    TryFinally(on_error, body, defers) =>
      TryFinally(
        on_error,
        forward_fresh_aliases_block(body),
        defers.map(forward_fresh_aliases_expr),
      )
    Assign(op, lhs, rhs) =>
      Assign(
        op,
        forward_fresh_aliases_expr(lhs),
        forward_fresh_aliases_expr(rhs),
      )
    Return(Some(e)) => Return(Some(forward_fresh_aliases_expr(e)))
    Break(lbl, Some(e)) => Break(lbl, Some(forward_fresh_aliases_expr(e)))
    While(lbl, c, b) =>
      While(lbl, forward_fresh_aliases_expr(c), forward_fresh_aliases_block(b))
    WhileLet(lbl, p, c, b) =>
      WhileLet(
        lbl,
        p,
        forward_fresh_aliases_expr(c),
        forward_fresh_aliases_block(b),
      )
    For(lbl, p, it, b) =>
      For(
        lbl,
        p,
        forward_fresh_aliases_expr(it),
        forward_fresh_aliases_block(b),
      )
    Loop(lbl, b) => Loop(lbl, forward_fresh_aliases_block(b))
    ExprStmt(e) => ExprStmt(forward_fresh_aliases_expr(e))
    other => other
  }
}

///|
fn forward_fresh_aliases_expr(expr : Expr) -> Expr {
  match expr {
    BlockExpr(b) => BlockExpr(forward_fresh_aliases_block(b))
    If(c, tb, eb) =>
      If(
        forward_fresh_aliases_expr(c),
        forward_fresh_aliases_block(tb),
        match eb {
          Some(x) => Some(forward_fresh_aliases_expr(x))
          None => None
        },
      )
    IfLet(pat, s, tb, eb) =>
      IfLet(
        pat,
        forward_fresh_aliases_expr(s),
        forward_fresh_aliases_block(tb),
        match eb {
          Some(x) => Some(forward_fresh_aliases_expr(x))
          None => None
        },
      )
    Match(s, arms) => {
      let new_arms : Array[MatchArm] = []
      for arm in arms {
        new_arms.push({
          pat: arm.pat,
          guard_expr: match arm.guard_expr {
            Some(g) => Some(forward_fresh_aliases_expr(g))
            None => None
          },
          body: forward_fresh_aliases_expr(arm.body),
        })
      }
      Match(forward_fresh_aliases_expr(s), new_arms)
    }
    TryCatch(b, arms) => {
      let new_arms : Array[CatchArm] = []
      for arm in arms {
        new_arms.push({
          pat: arm.pat,
          body: forward_fresh_aliases_expr(arm.body),
        })
      }
      TryCatch(forward_fresh_aliases_block(b), new_arms)
    }
    WhileExpr(lbl, c, b) =>
      WhileExpr(
        lbl,
        forward_fresh_aliases_expr(c),
        forward_fresh_aliases_block(b),
      )
    ForExpr(lbl, p, it, b, eb) =>
      ForExpr(
        lbl,
        p,
        forward_fresh_aliases_expr(it),
        forward_fresh_aliases_block(b),
        match eb {
          Some(blk) => Some(forward_fresh_aliases_block(blk))
          None => None
        },
      )
    LoopExpr(lbl, b) => LoopExpr(lbl, forward_fresh_aliases_block(b))
    _ => expr
  }
}

///|
fn extract_known_ctor(
  e : Expr,
  enums : Map[String, Map[String, Int32]],
) -> (String, String, Array[Expr])? {
  let e = flatten_single_expr_block(e)
  match e {
    EnumCtor(en, vn) =>
      match enums.get(en) {
        Some(vs) =>
          match vs.get(vn) {
            Some(0) => Some((en, vn, []))
            _ => None
          }
        None => None
      }
    Field(Var(en), vn) =>
      match enums.get(en) {
        Some(vs) =>
          match vs.get(vn) {
            Some(0) => Some((en, vn, []))
            _ => None
          }
        None => None
      }
    Call(callee, targs, args) if targs.length() == 0 => {
      let mut all_plain = true
      let vals : Array[Expr] = []
      for a in args {
        if a.is_mut || a.by_ref || a.label != None {
          all_plain = false
          break
        }
        vals.push(a.value)
      }
      if !all_plain {
        return None
      }
      let pair = match callee {
        EnumCtor(en, vn) => Some((en, vn))
        Field(Var(en), vn) => Some((en, vn))
        _ => None
      }
      match pair {
        Some((en, vn)) =>
          match enums.get(en) {
            Some(vs) =>
              match vs.get(vn) {
                Some(arity) if arity == vals.length() => Some((en, vn, vals))
                _ => None
              }
            None => None
          }
        None => None
      }
    }
    _ => None
  }
}

///|
fn match_ctor_against_arms(
  en : String,
  vn : String,
  args : Array[Expr],
  arms : Array[MatchArm],
  ctx : OptCtx,
) -> Expr? {
  for arm in arms {
    if arm.guard_expr != None {
      return None
    }
    match arm.pat {
      PatVariant(pen, pvn, pargs, pfields, has_rest) => {
        if pfields.length() > 0 || has_rest {
          return None
        }
        let enum_ok = pen.length() == 0 || pen == en
        if enum_ok && pvn == vn && pargs.length() == args.length() {
          let env : Map[String, String] = Map([])
          let stmts : Array[Stmt] = []
          for i = 0; i < pargs.length(); i = i + 1 {
            match pargs[i] {
              PatIdent(bname, false) => {
                let fresh = ctx.fresh(bname)
                env[bname] = fresh
                stmts.push(
                  Let(PatIdent(fresh, false), false, Infer, Some(args[i]), None),
                )
              }
              PatWildcard => stmts.push(ExprStmt(args[i]))
              _ => return None
            }
          }
          let body = if env.length() > 0 {
            alpha_rename_expr(arm.body, ctx, env)
          } else {
            arm.body
          }
          if stmts.length() == 0 {
            return Some(body)
          }
          stmts.push(ExprStmt(body))
          return Some(BlockExpr({ stmts, }))
        }
      }
      PatWildcard => {
        if args.length() == 0 {
          return Some(arm.body)
        }
        let stmts : Array[Stmt] = []
        for a in args {
          stmts.push(ExprStmt(a))
        }
        stmts.push(ExprStmt(arm.body))
        return Some(BlockExpr({ stmts, }))
      }
      _ => return None
    }
  }
  None
}

///|
fn can_fold_ctor_tree(
  e : Expr,
  arms : Array[MatchArm],
  enums : Map[String, Map[String, Int32]],
) -> Bool {
  let e = flatten_single_expr_block(e)
  match extract_known_ctor(e, enums) {
    Some((en, vn, args)) => {
      let dummy : OptCtx = { next_id: 0, }
      match_ctor_against_arms(en, vn, args, arms, dummy) != None
    }
    None =>
      match e {
        If(_, tb, Some(eb)) => {
          let t_ok = if tb.stmts.length() > 0 {
            match tb.stmts[tb.stmts.length() - 1] {
              ExprStmt(te) => can_fold_ctor_tree(te, arms, enums)
              _ => false
            }
          } else {
            false
          }
          t_ok && can_fold_ctor_tree(eb, arms, enums)
        }
        BlockExpr(b) if b.stmts.length() > 0 =>
          match b.stmts[b.stmts.length() - 1] {
            ExprStmt(le) => can_fold_ctor_tree(le, arms, enums)
            _ => false
          }
        _ => false
      }
  }
}

///|
fn fold_match_into_ctor_tree(
  e : Expr,
  arms : Array[MatchArm],
  enums : Map[String, Map[String, Int32]],
  ctx : OptCtx,
) -> Expr {
  let e = flatten_single_expr_block(e)
  match extract_known_ctor(e, enums) {
    Some((en, vn, args)) =>
      match match_ctor_against_arms(en, vn, args, arms, ctx) {
        Some(folded) => folded
        None => Match(e, arms)
      }
    None =>
      match e {
        If(cond, tb, Some(eb)) => {
          let new_tb_stmts : Array[Stmt] = []
          let n = tb.stmts.length()
          for i = 0; i < n - 1; i = i + 1 {
            new_tb_stmts.push(tb.stmts[i])
          }
          match tb.stmts[n - 1] {
            ExprStmt(te) =>
              new_tb_stmts.push(
                ExprStmt(fold_match_into_ctor_tree(te, arms, enums, ctx)),
              )
            other => new_tb_stmts.push(other)
          }
          If(
            cond,
            { stmts: new_tb_stmts, },
            Some(
              ensure_else_expr(fold_match_into_ctor_tree(eb, arms, enums, ctx)),
            ),
          )
        }
        BlockExpr(b) if b.stmts.length() > 0 => {
          let new_stmts : Array[Stmt] = []
          let n = b.stmts.length()
          for i = 0; i < n - 1; i = i + 1 {
            new_stmts.push(b.stmts[i])
          }
          match b.stmts[n - 1] {
            ExprStmt(le) =>
              new_stmts.push(
                ExprStmt(fold_match_into_ctor_tree(le, arms, enums, ctx)),
              )
            other => new_stmts.push(other)
          }
          BlockExpr({ stmts: new_stmts, })
        }
        _ => Match(e, arms)
      }
  }
}

///|
fn count_var_refs_expr(e : Expr, target : String) -> Int32 {
  match e {
    Var(n) => if n == target { 1 } else { 0 }
    Unary(_, a) | Field(a, _) | Cast(a, _) | IsPattern(a, _) =>
      count_var_refs_expr(a, target)
    Binary(_, a, b) | Index(a, b) | ArrayRepeat(a, b) =>
      count_var_refs_expr(a, target) + count_var_refs_expr(b, target)
    Call(callee, _, args) => {
      let mut c = count_var_refs_expr(callee, target)
      for a in args {
        c = c + count_var_refs_expr(a.value, target)
      }
      c
    }
    TupleExpr(es) | ArrayLit(es) => {
      let mut c = 0
      for x in es {
        c = c + count_var_refs_expr(x, target)
      }
      c
    }
    StructLit(_, fields, spread) => {
      let mut c = 0
      for f in fields {
        match f.1 {
          Some(v) => c = c + count_var_refs_expr(v, target)
          None => if f.0 == target { c = c + 1 }
        }
      }
      match spread {
        Some(s) => c = c + count_var_refs_expr(s, target)
        None => ()
      }
      c
    }
    BlockExpr(b) | LoopExpr(_, b) => count_var_refs_block(b, target)
    If(c, tb, eb) | IfLet(_, c, tb, eb) =>
      count_var_refs_expr(c, target) +
      count_var_refs_block(tb, target) +
      (match eb {
        Some(x) => count_var_refs_expr(x, target)
        None => 0
      })
    Match(s, arms) => {
      let mut c = count_var_refs_expr(s, target)
      for arm in arms {
        match arm.guard_expr {
          Some(g) => c = c + count_var_refs_expr(g, target)
          None => ()
        }
        c = c + count_var_refs_expr(arm.body, target)
      }
      c
    }
    TryCatch(b, arms) => {
      let mut c = count_var_refs_block(b, target)
      for arm in arms {
        c = c + count_var_refs_expr(arm.body, target)
      }
      c
    }
    WhileExpr(_, cond, b) =>
      count_var_refs_expr(cond, target) + count_var_refs_block(b, target)
    ForExpr(_, _, cond, b, eb) =>
      count_var_refs_expr(cond, target) +
      count_var_refs_block(b, target) +
      (match eb {
        Some(blk) => count_var_refs_block(blk, target)
        None => 0
      })
    Closure(_, _, body) => count_var_refs_expr(body, target)
    _ => 0
  }
}

///|
fn count_var_refs_stmt(stmt : Stmt, target : String) -> Int32 {
  match stmt {
    Let(_, _, _, init_opt, else_opt) =>
      (match init_opt {
        Some(e) => count_var_refs_expr(e, target)
        None => 0
      }) +
      (match else_opt {
        Some(b) => count_var_refs_block(b, target)
        None => 0
      })
    TryFinally(_, body, defers) => {
      let mut c = count_var_refs_block(body, target)
      for d in defers {
        c = c + count_var_refs_expr(d, target)
      }
      c
    }
    Assign(_, lhs, rhs) =>
      count_var_refs_expr(lhs, target) + count_var_refs_expr(rhs, target)
    Return(Some(e)) | Break(_, Some(e)) | ExprStmt(e) =>
      count_var_refs_expr(e, target)
    While(_, c, b) | WhileLet(_, _, c, b) | For(_, _, c, b) =>
      count_var_refs_expr(c, target) + count_var_refs_block(b, target)
    Loop(_, b) => count_var_refs_block(b, target)
    _ => 0
  }
}

///|
fn count_var_refs_block(blk : Block, target : String) -> Int32 {
  let mut c = 0
  for s in blk.stmts {
    c = c + count_var_refs_stmt(s, target)
  }
  c
}

///|
fn is_pure_local_snapshot_let(stmt : Stmt) -> Bool {
  match stmt {
    Let(PatIdent(_, false), false, _, Some(Var(_)), None) => true
    _ => false
  }
}

///|
fn expr_is_reorder_safe(
  e : Expr,
  enums : Map[String, Map[String, Int32]],
) -> Bool {
  match e {
    IntLit(_)
    | FloatLit(_)
    | StringLit(_)
    | BytesLit(_)
    | CharLit(_)
    | BoolLit(_)
    | UnitLit
    | Var(_)
    | EnumCtor(_, _) => true
    Unary(_, a) | Field(a, _) | Cast(a, _) | IsPattern(a, _) =>
      expr_is_reorder_safe(a, enums)
    Binary(_, a, b) | ArrayRepeat(a, b) =>
      expr_is_reorder_safe(a, enums) && expr_is_reorder_safe(b, enums)
    TupleExpr(es) | ArrayLit(es) => {
      for x in es {
        if !expr_is_reorder_safe(x, enums) {
          return false
        }
      }
      true
    }
    StructLit(_, fields, spread) => {
      for f in fields {
        match f.1 {
          Some(v) => if !expr_is_reorder_safe(v, enums) { return false }
          None => ()
        }
      }
      match spread {
        Some(s) => expr_is_reorder_safe(s, enums)
        None => true
      }
    }
    Call(_, _, _) =>
      match extract_known_ctor(e, enums) {
        Some((_, _, args)) => {
          for a in args {
            if !expr_is_reorder_safe(a, enums) {
              return false
            }
          }
          true
        }
        None => false
      }
    BlockExpr(b) => {
      for s in b.stmts {
        match s {
          Let(_, false, _, Some(init), None) =>
            if !expr_is_reorder_safe(init, enums) {
              return false
            }
          ExprStmt(x) => if !expr_is_reorder_safe(x, enums) { return false }
          _ => return false
        }
      }
      true
    }
    If(c, tb, eb) =>
      expr_is_reorder_safe(c, enums) &&
      expr_is_reorder_safe(BlockExpr(tb), enums) &&
      (match eb {
        Some(x) => expr_is_reorder_safe(x, enums)
        None => true
      })
    _ => false
  }
}

///|
fn fuse_match_over_if_block(
  blk : Block,
  enums : Map[String, Map[String, Int32]],
  ctx : OptCtx,
) -> Block {
  let stmts : Array[Stmt] = []
  for s in blk.stmts {
    stmts.push(fuse_match_over_if_stmt(s, enums, ctx))
  }
  let n = stmts.length()
  let skip : Array[Bool] = Array::make(n, false)
  for i = 0; i < n; i = i + 1 {
    if skip[i] {
      continue
    }
    match stmts[i] {
      Let(
        PatIdent(vname, false),
        false,
        _,
        Some(If(_, _, Some(_)) as init_if),
        None,
      ) => {
        // Look ahead past zero or more pure immutable local snapshots (e.g. `let prev = p`)
        // only when `init_if` is guaranteed side-effect-free (reorder-safe).
        let mut j = i + 1
        if expr_is_reorder_safe(init_if, enums) {
          while j < n &&
                is_pure_local_snapshot_let(stmts[j]) &&
                count_var_refs_stmt(stmts[j], vname) == 0 {
            j = j + 1
          }
        }
        if j < n {
          let mut after_refs = 0
          for k = j + 1; k < n; k = k + 1 {
            after_refs = after_refs + count_var_refs_stmt(stmts[k], vname)
          }
          if after_refs == 0 {
            match stmts[j] {
              Assign(op, lhs, Match(Var(sv), arms)) if sv == vname &&
                is_simple_assign_lhs(lhs) &&
                count_var_refs_expr(lhs, vname) == 0 &&
                count_var_refs_expr(Match(UnitLit, arms), vname) == 0 &&
                can_fold_ctor_tree(init_if, arms, enums) => {
                let fused = fold_match_into_ctor_tree(init_if, arms, enums, ctx)
                stmts[j] = Assign(op, lhs, fused)
                skip[i] = true
              }
              Let(pat, is_mut, ty, Some(Match(Var(sv), arms)), None) if sv ==
                vname &&
                count_var_refs_expr(Match(UnitLit, arms), vname) == 0 &&
                can_fold_ctor_tree(init_if, arms, enums) => {
                let fused = fold_match_into_ctor_tree(init_if, arms, enums, ctx)
                stmts[j] = Let(pat, is_mut, ty, Some(fused), None)
                skip[i] = true
              }
              ExprStmt(Match(Var(sv), arms)) if sv == vname &&
                count_var_refs_expr(Match(UnitLit, arms), vname) == 0 &&
                can_fold_ctor_tree(init_if, arms, enums) => {
                let fused = fold_match_into_ctor_tree(init_if, arms, enums, ctx)
                stmts[j] = ExprStmt(fused)
                skip[i] = true
              }
              _ => ()
            }
          }
        }
      }
      _ => ()
    }
  }
  let out : Array[Stmt] = []
  for i = 0; i < n; i = i + 1 {
    if !skip[i] {
      out.push(stmts[i])
    }
  }
  { stmts: out, }
}

///|
fn fuse_match_over_if_stmt(
  stmt : Stmt,
  enums : Map[String, Map[String, Int32]],
  ctx : OptCtx,
) -> Stmt {
  match stmt {
    Let(pat, is_mut, ty, init_opt, else_opt) =>
      Let(
        pat,
        is_mut,
        ty,
        match init_opt {
          Some(e) => Some(fuse_match_over_if_expr(e, enums, ctx))
          None => None
        },
        match else_opt {
          Some(b) => Some(fuse_match_over_if_block(b, enums, ctx))
          None => None
        },
      )
    TryFinally(on_error, body, defers) =>
      TryFinally(
        on_error,
        fuse_match_over_if_block(body, enums, ctx),
        defers.map(fn(d) { fuse_match_over_if_expr(d, enums, ctx) }),
      )
    Assign(op, lhs, rhs) =>
      Assign(
        op,
        fuse_match_over_if_expr(lhs, enums, ctx),
        fuse_match_over_if_expr(rhs, enums, ctx),
      )
    Return(Some(e)) => Return(Some(fuse_match_over_if_expr(e, enums, ctx)))
    Break(lbl, Some(e)) =>
      Break(lbl, Some(fuse_match_over_if_expr(e, enums, ctx)))
    While(lbl, c, b) =>
      While(
        lbl,
        fuse_match_over_if_expr(c, enums, ctx),
        fuse_match_over_if_block(b, enums, ctx),
      )
    WhileLet(lbl, p, c, b) =>
      WhileLet(
        lbl,
        p,
        fuse_match_over_if_expr(c, enums, ctx),
        fuse_match_over_if_block(b, enums, ctx),
      )
    For(lbl, p, it, b) =>
      For(
        lbl,
        p,
        fuse_match_over_if_expr(it, enums, ctx),
        fuse_match_over_if_block(b, enums, ctx),
      )
    Loop(lbl, b) => Loop(lbl, fuse_match_over_if_block(b, enums, ctx))
    ExprStmt(e) => ExprStmt(fuse_match_over_if_expr(e, enums, ctx))
    other => other
  }
}

///|
fn fuse_match_over_if_expr(
  expr : Expr,
  enums : Map[String, Map[String, Int32]],
  ctx : OptCtx,
) -> Expr {
  match expr {
    Match(scrut, arms) => {
      let s2 = fuse_match_over_if_expr(scrut, enums, ctx)
      let new_arms : Array[MatchArm] = []
      for arm in arms {
        new_arms.push({
          pat: arm.pat,
          guard_expr: match arm.guard_expr {
            Some(g) => Some(fuse_match_over_if_expr(g, enums, ctx))
            None => None
          },
          body: fuse_match_over_if_expr(arm.body, enums, ctx),
        })
      }
      if can_fold_ctor_tree(s2, new_arms, enums) {
        fold_match_into_ctor_tree(s2, new_arms, enums, ctx)
      } else {
        Match(s2, new_arms)
      }
    }
    BlockExpr(b) => BlockExpr(fuse_match_over_if_block(b, enums, ctx))
    If(c, tb, eb) =>
      If(
        fuse_match_over_if_expr(c, enums, ctx),
        fuse_match_over_if_block(tb, enums, ctx),
        match eb {
          Some(x) =>
            Some(ensure_else_expr(fuse_match_over_if_expr(x, enums, ctx)))
          None => None
        },
      )
    IfLet(pat, s, tb, eb) =>
      IfLet(
        pat,
        fuse_match_over_if_expr(s, enums, ctx),
        fuse_match_over_if_block(tb, enums, ctx),
        match eb {
          Some(x) =>
            Some(ensure_else_expr(fuse_match_over_if_expr(x, enums, ctx)))
          None => None
        },
      )
    TryCatch(b, arms) => {
      let new_arms : Array[CatchArm] = []
      for arm in arms {
        new_arms.push({
          pat: arm.pat,
          body: fuse_match_over_if_expr(arm.body, enums, ctx),
        })
      }
      TryCatch(fuse_match_over_if_block(b, enums, ctx), new_arms)
    }
    WhileExpr(lbl, c, b) =>
      WhileExpr(
        lbl,
        fuse_match_over_if_expr(c, enums, ctx),
        fuse_match_over_if_block(b, enums, ctx),
      )
    ForExpr(lbl, p, it, b, eb) =>
      ForExpr(
        lbl,
        p,
        fuse_match_over_if_expr(it, enums, ctx),
        fuse_match_over_if_block(b, enums, ctx),
        match eb {
          Some(blk) => Some(fuse_match_over_if_block(blk, enums, ctx))
          None => None
        },
      )
    LoopExpr(lbl, b) => LoopExpr(lbl, fuse_match_over_if_block(b, enums, ctx))
    _ => expr
  }
}

///|
/// Pass 3: Non-escaping local plain-struct Scalar Replacement of Aggregates (SRA).
fn inc_decl_count(counts : Map[String, Int32], name : String) -> Unit {
  match counts.get(name) {
    Some(c) => counts[name] = c + 1
    None => counts[name] = 1
  }
}

///|
fn count_pat_decls(pat : Pattern, counts : Map[String, Int32]) -> Unit {
  match pat {
    PatIdent(name, _) => inc_decl_count(counts, name)
    PatVariant(_, _, args, fields, _) => {
      for a in args {
        count_pat_decls(a, counts)
      }
      for f in fields {
        count_pat_decls(f.1, counts)
      }
    }
    PatTuple(ps) | PatArray(ps) | PatOr(ps) =>
      for p in ps {
        count_pat_decls(p, counts)
      }
    _ => ()
  }
}

///|
fn count_decls_block(blk : Block, counts : Map[String, Int32]) -> Unit {
  for stmt in blk.stmts {
    match stmt {
      Let(pat, _, _, init_opt, else_opt) => {
        count_pat_decls(pat, counts)
        match init_opt {
          Some(e) => count_decls_expr(e, counts)
          None => ()
        }
        match else_opt {
          Some(b) => count_decls_block(b, counts)
          None => ()
        }
      }
      TryFinally(_, body, defers) => {
        count_decls_block(body, counts)
        for d in defers {
          count_decls_expr(d, counts)
        }
      }
      Assign(_, lhs, rhs) => {
        count_decls_expr(lhs, counts)
        count_decls_expr(rhs, counts)
      }
      Return(Some(e)) | Break(_, Some(e)) | ExprStmt(e) =>
        count_decls_expr(e, counts)
      While(_, c, b) => {
        count_decls_expr(c, counts)
        count_decls_block(b, counts)
      }
      WhileLet(_, p, c, b) | For(_, p, c, b) => {
        count_pat_decls(p, counts)
        count_decls_expr(c, counts)
        count_decls_block(b, counts)
      }
      Loop(_, b) => count_decls_block(b, counts)
      _ => ()
    }
  }
}

///|
fn count_decls_expr(e : Expr, counts : Map[String, Int32]) -> Unit {
  match e {
    BlockExpr(b) | LoopExpr(_, b) => count_decls_block(b, counts)
    If(c, tb, eb) => {
      count_decls_expr(c, counts)
      count_decls_block(tb, counts)
      match eb {
        Some(x) => count_decls_expr(x, counts)
        None => ()
      }
    }
    IfLet(pat, c, tb, eb) => {
      count_pat_decls(pat, counts)
      count_decls_expr(c, counts)
      count_decls_block(tb, counts)
      match eb {
        Some(x) => count_decls_expr(x, counts)
        None => ()
      }
    }
    Match(s, arms) => {
      count_decls_expr(s, counts)
      for arm in arms {
        count_pat_decls(arm.pat, counts)
        match arm.guard_expr {
          Some(g) => count_decls_expr(g, counts)
          None => ()
        }
        count_decls_expr(arm.body, counts)
      }
    }
    TryCatch(b, arms) => {
      count_decls_block(b, counts)
      for arm in arms {
        match arm.pat {
          Some(p) => count_pat_decls(p, counts)
          None => ()
        }
        count_decls_expr(arm.body, counts)
      }
    }
    WhileExpr(_, c, b) => {
      count_decls_expr(c, counts)
      count_decls_block(b, counts)
    }
    ForExpr(_, p, c, b, eb) => {
      count_pat_decls(p, counts)
      count_decls_expr(c, counts)
      count_decls_block(b, counts)
      match eb {
        Some(blk) => count_decls_block(blk, counts)
        None => ()
      }
    }
    Closure(ps, _, body) => {
      for p in ps {
        inc_decl_count(counts, p.name)
      }
      count_decls_expr(body, counts)
    }
    _ => ()
  }
}

///|
fn struct_lit_is_complete(
  sname : String,
  fields : Array[(String, Expr?)],
  spread : Expr?,
  sdef : StructDef,
) -> Bool {
  if sname != sdef.name ||
    spread != None ||
    fields.length() != sdef.fields.length() {
    return false
  }
  let seen : Map[String, Bool] = Map([])
  for f in fields {
    match f.1 {
      Some(_) => seen[f.0] = true
      None => return false
    }
  }
  for fd in sdef.fields {
    if !seen.contains(fd.name) {
      return false
    }
  }
  true
}

///|
fn is_struct_producer(
  e : Expr,
  sname : String,
  sdef : StructDef,
  cands : Map[String, String],
) -> Bool {
  let e = flatten_single_expr_block(e)
  match e {
    StructLit(sn, fields, spread) =>
      struct_lit_is_complete(sn, fields, spread, sdef)
    Var(other) =>
      match cands.get(other) {
        Some(osn) => osn == sname
        None => false
      }
    If(_, tb, Some(eb)) => {
      let t_ok = if tb.stmts.length() > 0 {
        match tb.stmts[tb.stmts.length() - 1] {
          ExprStmt(te) => is_struct_producer(te, sname, sdef, cands)
          _ => false
        }
      } else {
        false
      }
      t_ok && is_struct_producer(eb, sname, sdef, cands)
    }
    BlockExpr(b) if b.stmts.length() > 0 =>
      match b.stmts[b.stmts.length() - 1] {
        ExprStmt(le) => is_struct_producer(le, sname, sdef, cands)
        _ => false
      }
    _ => false
  }
}

///|
fn collect_sra_candidates_block(
  blk : Block,
  plain_structs : Map[String, StructDef],
  decl_counts : Map[String, Int32],
  cands : Map[String, String],
) -> Unit {
  for stmt in blk.stmts {
    match stmt {
      Let(PatIdent(vname, _), _, ty, Some(init), None) => {
        if decl_counts.get(vname) == Some(1) {
          match init {
            StructLit(sn, fields, spread) =>
              match plain_structs.get(sn) {
                Some(sdef) if struct_lit_is_complete(sn, fields, spread, sdef) =>
                  cands[vname] = sn
                _ => ()
              }
            Var(_) =>
              match ty {
                Named(sn, targs) if targs.length() == 0 &&
                  plain_structs.contains(sn) => cands[vname] = sn
                _ => ()
              }
            _ => ()
          }
        }
        collect_sra_candidates_expr(init, plain_structs, decl_counts, cands)
      }
      While(_, _, b) | WhileLet(_, _, _, b) | For(_, _, _, b) | Loop(_, b) =>
        collect_sra_candidates_block(b, plain_structs, decl_counts, cands)
      TryFinally(_, b, _) =>
        collect_sra_candidates_block(b, plain_structs, decl_counts, cands)
      ExprStmt(e) | Assign(_, _, e) | Return(Some(e)) | Break(_, Some(e)) =>
        collect_sra_candidates_expr(e, plain_structs, decl_counts, cands)
      _ => ()
    }
  }
}

///|
fn collect_sra_candidates_expr(
  e : Expr,
  plain_structs : Map[String, StructDef],
  decl_counts : Map[String, Int32],
  cands : Map[String, String],
) -> Unit {
  match e {
    BlockExpr(b) | LoopExpr(_, b) | WhileExpr(_, _, b) =>
      collect_sra_candidates_block(b, plain_structs, decl_counts, cands)
    ForExpr(_, _, c, b, eb) => {
      collect_sra_candidates_expr(c, plain_structs, decl_counts, cands)
      collect_sra_candidates_block(b, plain_structs, decl_counts, cands)
      match eb {
        Some(blk) =>
          collect_sra_candidates_block(blk, plain_structs, decl_counts, cands)
        None => ()
      }
    }
    If(_, tb, eb) | IfLet(_, _, tb, eb) => {
      collect_sra_candidates_block(tb, plain_structs, decl_counts, cands)
      match eb {
        Some(x) =>
          collect_sra_candidates_expr(x, plain_structs, decl_counts, cands)
        None => ()
      }
    }
    Match(_, arms) =>
      for arm in arms {
        collect_sra_candidates_expr(arm.body, plain_structs, decl_counts, cands)
      }
    _ => ()
  }
}

///|
fn struct_has_field(sdef : StructDef, fname : String) -> Bool {
  for f in sdef.fields {
    if f.name == fname {
      return true
    }
  }
  false
}

///|
fn check_sra_escapes_block(
  blk : Block,
  plain_structs : Map[String, StructDef],
  cands : Map[String, String],
  escaped : Map[String, Bool],
) -> Unit {
  for stmt in blk.stmts {
    match stmt {
      Let(PatIdent(vname, _), _, _, Some(init), None) if cands.contains(vname) =>
        match init {
          StructLit(_, fields, None) =>
            for f in fields {
              match f.1 {
                Some(v) =>
                  check_sra_escapes_expr(v, plain_structs, cands, escaped)
                None => ()
              }
            }
          Var(other) => {
            let v_sn = cands.get(vname)
            let o_sn = cands.get(other)
            if v_sn != o_sn || o_sn == None {
              escaped[vname] = true
              if cands.contains(other) {
                escaped[other] = true
              }
            }
          }
          _ => {
            escaped[vname] = true
            check_sra_escapes_expr(init, plain_structs, cands, escaped)
          }
        }
      Let(_, _, _, init_opt, else_opt) => {
        match init_opt {
          Some(e) => check_sra_escapes_expr(e, plain_structs, cands, escaped)
          None => ()
        }
        match else_opt {
          Some(b) => check_sra_escapes_block(b, plain_structs, cands, escaped)
          None => ()
        }
      }
      Assign(op, lhs, rhs) =>
        match lhs {
          Var(vname) if cands.contains(vname) =>
            match cands.get(vname) {
              Some(sn) =>
                match plain_structs.get(sn) {
                  Some(sdef) if op == "=" &&
                    is_struct_producer(rhs, sn, sdef, cands) =>
                    check_sra_producer_escapes(
                      rhs, sn, sdef, plain_structs, cands, escaped,
                    )
                  _ => {
                    escaped[vname] = true
                    check_sra_escapes_expr(rhs, plain_structs, cands, escaped)
                  }
                }
              None => ()
            }
          Field(Var(vname), fname) if cands.contains(vname) => {
            match cands.get(vname) {
              Some(sn) =>
                match plain_structs.get(sn) {
                  Some(sdef) if struct_has_field(sdef, fname) => ()
                  _ => escaped[vname] = true
                }
              None => ()
            }
            check_sra_escapes_expr(rhs, plain_structs, cands, escaped)
          }
          _ => {
            check_sra_escapes_expr(lhs, plain_structs, cands, escaped)
            check_sra_escapes_expr(rhs, plain_structs, cands, escaped)
          }
        }
      TryFinally(_, body, defers) => {
        check_sra_escapes_block(body, plain_structs, cands, escaped)
        for d in defers {
          check_sra_escapes_expr(d, plain_structs, cands, escaped)
        }
      }
      Return(Some(e)) | Break(_, Some(e)) | ExprStmt(e) =>
        check_sra_escapes_expr(e, plain_structs, cands, escaped)
      While(_, c, b) | WhileLet(_, _, c, b) | For(_, _, c, b) => {
        check_sra_escapes_expr(c, plain_structs, cands, escaped)
        check_sra_escapes_block(b, plain_structs, cands, escaped)
      }
      Loop(_, b) => check_sra_escapes_block(b, plain_structs, cands, escaped)
      _ => ()
    }
  }
}

///|
fn check_sra_producer_escapes(
  e : Expr,
  sname : String,
  sdef : StructDef,
  plain_structs : Map[String, StructDef],
  cands : Map[String, String],
  escaped : Map[String, Bool],
) -> Unit {
  let e = flatten_single_expr_block(e)
  match e {
    StructLit(_, fields, None) =>
      for f in fields {
        match f.1 {
          Some(v) => check_sra_escapes_expr(v, plain_structs, cands, escaped)
          None => ()
        }
      }
    Var(_) => ()
    If(cond, tb, Some(eb)) => {
      check_sra_escapes_expr(cond, plain_structs, cands, escaped)
      let n = tb.stmts.length()
      for i = 0; i < n - 1; i = i + 1 {
        check_sra_escapes_block(
          { stmts: [tb.stmts[i]], },
          plain_structs,
          cands,
          escaped,
        )
      }
      if n > 0 {
        match tb.stmts[n - 1] {
          ExprStmt(te) =>
            check_sra_producer_escapes(
              te, sname, sdef, plain_structs, cands, escaped,
            )
          other =>
            check_sra_escapes_block(
              { stmts: [other], },
              plain_structs,
              cands,
              escaped,
            )
        }
      }
      check_sra_producer_escapes(eb, sname, sdef, plain_structs, cands, escaped)
    }
    BlockExpr(b) => {
      let n = b.stmts.length()
      for i = 0; i < n - 1; i = i + 1 {
        check_sra_escapes_block(
          { stmts: [b.stmts[i]], },
          plain_structs,
          cands,
          escaped,
        )
      }
      if n > 0 {
        match b.stmts[n - 1] {
          ExprStmt(le) =>
            check_sra_producer_escapes(
              le, sname, sdef, plain_structs, cands, escaped,
            )
          other =>
            check_sra_escapes_block(
              { stmts: [other], },
              plain_structs,
              cands,
              escaped,
            )
        }
      }
    }
    _ => check_sra_escapes_expr(e, plain_structs, cands, escaped)
  }
}

///|
fn check_sra_escapes_expr(
  e : Expr,
  plain_structs : Map[String, StructDef],
  cands : Map[String, String],
  escaped : Map[String, Bool],
) -> Unit {
  match e {
    Var(vname) => if cands.contains(vname) { escaped[vname] = true }
    Field(Var(vname), fname) if cands.contains(vname) =>
      match cands.get(vname) {
        Some(sn) =>
          match plain_structs.get(sn) {
            Some(sdef) if struct_has_field(sdef, fname) => ()
            _ => escaped[vname] = true
          }
        None => ()
      }
    Field(base, _) | Unary(_, base) | Cast(base, _) | IsPattern(base, _) =>
      check_sra_escapes_expr(base, plain_structs, cands, escaped)
    Binary(_, a, b) | Index(a, b) | ArrayRepeat(a, b) => {
      check_sra_escapes_expr(a, plain_structs, cands, escaped)
      check_sra_escapes_expr(b, plain_structs, cands, escaped)
    }
    Call(callee, _, args) => {
      check_sra_escapes_expr(callee, plain_structs, cands, escaped)
      for a in args {
        check_sra_escapes_expr(a.value, plain_structs, cands, escaped)
      }
    }
    TupleExpr(es) | ArrayLit(es) =>
      for x in es {
        check_sra_escapes_expr(x, plain_structs, cands, escaped)
      }
    StructLit(_, fields, spread) => {
      for f in fields {
        match f.1 {
          Some(v) => check_sra_escapes_expr(v, plain_structs, cands, escaped)
          None => if cands.contains(f.0) { escaped[f.0] = true }
        }
      }
      match spread {
        Some(s) => check_sra_escapes_expr(s, plain_structs, cands, escaped)
        None => ()
      }
    }
    BlockExpr(b) | LoopExpr(_, b) =>
      check_sra_escapes_block(b, plain_structs, cands, escaped)
    If(c, tb, eb) | IfLet(_, c, tb, eb) => {
      check_sra_escapes_expr(c, plain_structs, cands, escaped)
      check_sra_escapes_block(tb, plain_structs, cands, escaped)
      match eb {
        Some(x) => check_sra_escapes_expr(x, plain_structs, cands, escaped)
        None => ()
      }
    }
    Match(s, arms) => {
      check_sra_escapes_expr(s, plain_structs, cands, escaped)
      for arm in arms {
        match arm.guard_expr {
          Some(g) => check_sra_escapes_expr(g, plain_structs, cands, escaped)
          None => ()
        }
        check_sra_escapes_expr(arm.body, plain_structs, cands, escaped)
      }
    }
    TryCatch(b, arms) => {
      check_sra_escapes_block(b, plain_structs, cands, escaped)
      for arm in arms {
        check_sra_escapes_expr(arm.body, plain_structs, cands, escaped)
      }
    }
    WhileExpr(_, c, b) => {
      check_sra_escapes_expr(c, plain_structs, cands, escaped)
      check_sra_escapes_block(b, plain_structs, cands, escaped)
    }
    ForExpr(_, _, c, b, eb) => {
      check_sra_escapes_expr(c, plain_structs, cands, escaped)
      check_sra_escapes_block(b, plain_structs, cands, escaped)
      match eb {
        Some(blk) => check_sra_escapes_block(blk, plain_structs, cands, escaped)
        None => ()
      }
    }
    Closure(_, _, _) =>
      // Conservative: a closure may capture and mutate any surrounding SRA
      // candidate through a by-ref call. Disable SRA in such functions.
      cands.each(fn(vname, _) { escaped[vname] = true })
    StringInterp(parts) =>
      for p in parts {
        match p {
          InterpExpr(x) =>
            check_sra_escapes_expr(x, plain_structs, cands, escaped)
          InterpLit(_) => ()
        }
      }
    TryResult(x) | Raise(x) | Propagate(x) | Assert(x) | Perform(x) =>
      check_sra_escapes_expr(x, plain_structs, cands, escaped)
    Resume(Some(x)) | ReturnExpr(Some(x)) | BreakExpr(_, Some(x)) =>
      check_sra_escapes_expr(x, plain_structs, cands, escaped)
    WithContext(hs, b) => {
      for h in hs {
        check_sra_escapes_expr(h, plain_structs, cands, escaped)
      }
      check_sra_escapes_block(b, plain_structs, cands, escaped)
    }
    ListComp(body, _, iter, g_opt) => {
      check_sra_escapes_expr(body, plain_structs, cands, escaped)
      check_sra_escapes_expr(iter, plain_structs, cands, escaped)
      match g_opt {
        Some(g) => check_sra_escapes_expr(g, plain_structs, cands, escaped)
        None => ()
      }
    }
    Range(a, b, _) => {
      match a {
        Some(x) => check_sra_escapes_expr(x, plain_structs, cands, escaped)
        None => ()
      }
      match b {
        Some(x) => check_sra_escapes_expr(x, plain_structs, cands, escaped)
        None => ()
      }
    }
    _ => ()
  }
}

///|
fn sra_field_var(vname : String, fname : String) -> String {
  "__bmoon_sra_" + vname + "_" + fname
}

///|
fn find_field_expr(fields : Array[(String, Expr?)], fname : String) -> Expr {
  for f in fields {
    if f.0 == fname {
      match f.1 {
        Some(v) => return v
        None => ()
      }
    }
  }
  UnitLit
}

///|
fn emit_sra_assign_stmts(
  vname : String,
  sdef : StructDef,
  rhs : Expr,
  plain_structs : Map[String, StructDef],
  cands : Map[String, String],
  ctx : OptCtx,
) -> Array[Stmt] {
  let rhs = flatten_single_expr_block(rhs)
  match rhs {
    StructLit(_, fields, None) => {
      let out : Array[Stmt] = []
      let tmps : Array[(String, String)] = []
      for fd in sdef.fields {
        let fexpr = sra_rewrite_expr(
          find_field_expr(fields, fd.name),
          plain_structs,
          cands,
          ctx,
        )
        let tmp = ctx.fresh(fd.name)
        out.push(Let(PatIdent(tmp, false), false, fd.ty, Some(fexpr), None))
        tmps.push((fd.name, tmp))
      }
      for pair in tmps {
        out.push(Assign("=", Var(sra_field_var(vname, pair.0)), Var(pair.1)))
      }
      out
    }
    Var(other) => {
      if other == vname {
        return []
      }
      let out : Array[Stmt] = []
      for fd in sdef.fields {
        out.push(
          Assign(
            "=",
            Var(sra_field_var(vname, fd.name)),
            Var(sra_field_var(other, fd.name)),
          ),
        )
      }
      out
    }
    If(cond, tb, Some(eb)) => {
      let new_cond = sra_rewrite_expr(cond, plain_structs, cands, ctx)
      let new_tb : Array[Stmt] = []
      let n = tb.stmts.length()
      for i = 0; i < n - 1; i = i + 1 {
        let rewritten = sra_rewrite_block(
          { stmts: [tb.stmts[i]], },
          plain_structs,
          cands,
          ctx,
        )
        for rs in rewritten.stmts {
          new_tb.push(rs)
        }
      }
      if n > 0 {
        match tb.stmts[n - 1] {
          ExprStmt(te) => {
            let leaf_stmts = emit_sra_assign_stmts(
              vname, sdef, te, plain_structs, cands, ctx,
            )
            for ls in leaf_stmts {
              new_tb.push(ls)
            }
          }
          other => new_tb.push(other)
        }
      }
      let else_expr = match flatten_single_expr_block(eb) {
        If(_, _, Some(_)) as nested_if => {
          let nested = emit_sra_assign_stmts(
            vname, sdef, nested_if, plain_structs, cands, ctx,
          )
          if nested.length() == 1 {
            match nested[0] {
              ExprStmt(e) => ensure_else_expr(e)
              _ => BlockExpr({ stmts: nested, })
            }
          } else {
            BlockExpr({ stmts: nested, })
          }
        }
        other_else =>
          BlockExpr({
            stmts: emit_sra_assign_stmts(
              vname, sdef, other_else, plain_structs, cands, ctx,
            ),
          })
      }
      [ExprStmt(If(new_cond, { stmts: new_tb, }, Some(else_expr)))]
    }
    BlockExpr(b) => {
      let out : Array[Stmt] = []
      let n = b.stmts.length()
      for i = 0; i < n - 1; i = i + 1 {
        let rewritten = sra_rewrite_block(
          { stmts: [b.stmts[i]], },
          plain_structs,
          cands,
          ctx,
        )
        for rs in rewritten.stmts {
          out.push(rs)
        }
      }
      if n > 0 {
        match b.stmts[n - 1] {
          ExprStmt(le) => {
            let leaf = emit_sra_assign_stmts(
              vname, sdef, le, plain_structs, cands, ctx,
            )
            for ls in leaf {
              out.push(ls)
            }
          }
          other => out.push(other)
        }
      }
      out
    }
    _ =>
      [
        Assign(
          "=",
          Var(vname),
          sra_rewrite_expr(rhs, plain_structs, cands, ctx),
        ),
      ]
  }
}

///|
fn sra_rewrite_block(
  blk : Block,
  plain_structs : Map[String, StructDef],
  cands : Map[String, String],
  ctx : OptCtx,
) -> Block {
  let out : Array[Stmt] = []
  for stmt in blk.stmts {
    match stmt {
      Let(PatIdent(vname, _), is_mut, _, Some(init), None) if cands.contains(
          vname,
        ) =>
        match cands.get(vname) {
          Some(sn) =>
            match plain_structs.get(sn) {
              Some(sdef) =>
                match init {
                  StructLit(_, fields, None) =>
                    for fd in sdef.fields {
                      let fexpr = sra_rewrite_expr(
                        find_field_expr(fields, fd.name),
                        plain_structs,
                        cands,
                        ctx,
                      )
                      out.push(
                        Let(
                          PatIdent(sra_field_var(vname, fd.name), is_mut),
                          is_mut,
                          fd.ty,
                          Some(fexpr),
                          None,
                        ),
                      )
                    }
                  Var(other) =>
                    for fd in sdef.fields {
                      out.push(
                        Let(
                          PatIdent(sra_field_var(vname, fd.name), is_mut),
                          is_mut,
                          fd.ty,
                          Some(Var(sra_field_var(other, fd.name))),
                          None,
                        ),
                      )
                    }
                  _ => out.push(stmt)
                }
              None => out.push(stmt)
            }
          None => out.push(stmt)
        }
      Assign("=", Var(vname), rhs) if cands.contains(vname) =>
        match cands.get(vname) {
          Some(sn) =>
            match plain_structs.get(sn) {
              Some(sdef) => {
                let stmts = emit_sra_assign_stmts(
                  vname, sdef, rhs, plain_structs, cands, ctx,
                )
                for s in stmts {
                  out.push(s)
                }
              }
              None => out.push(stmt)
            }
          None => out.push(stmt)
        }
      Assign(op, Field(Var(vname), fname), rhs) if cands.contains(vname) =>
        out.push(
          Assign(
            op,
            Var(sra_field_var(vname, fname)),
            sra_rewrite_expr(rhs, plain_structs, cands, ctx),
          ),
        )
      Let(pat, is_mut, ty, init_opt, else_opt) =>
        out.push(
          Let(
            pat,
            is_mut,
            ty,
            match init_opt {
              Some(e) => Some(sra_rewrite_expr(e, plain_structs, cands, ctx))
              None => None
            },
            match else_opt {
              Some(b) => Some(sra_rewrite_block(b, plain_structs, cands, ctx))
              None => None
            },
          ),
        )
      Assign(op, lhs, rhs) =>
        out.push(
          Assign(
            op,
            sra_rewrite_expr(lhs, plain_structs, cands, ctx),
            sra_rewrite_expr(rhs, plain_structs, cands, ctx),
          ),
        )
      TryFinally(on_error, body, defers) =>
        out.push(
          TryFinally(
            on_error,
            sra_rewrite_block(body, plain_structs, cands, ctx),
            defers.map(fn(d) { sra_rewrite_expr(d, plain_structs, cands, ctx) }),
          ),
        )
      Return(Some(e)) =>
        out.push(Return(Some(sra_rewrite_expr(e, plain_structs, cands, ctx))))
      Break(lbl, Some(e)) =>
        out.push(
          Break(lbl, Some(sra_rewrite_expr(e, plain_structs, cands, ctx))),
        )
      While(lbl, c, b) =>
        out.push(
          While(
            lbl,
            sra_rewrite_expr(c, plain_structs, cands, ctx),
            sra_rewrite_block(b, plain_structs, cands, ctx),
          ),
        )
      WhileLet(lbl, p, c, b) =>
        out.push(
          WhileLet(
            lbl,
            p,
            sra_rewrite_expr(c, plain_structs, cands, ctx),
            sra_rewrite_block(b, plain_structs, cands, ctx),
          ),
        )
      For(lbl, p, it, b) =>
        out.push(
          For(
            lbl,
            p,
            sra_rewrite_expr(it, plain_structs, cands, ctx),
            sra_rewrite_block(b, plain_structs, cands, ctx),
          ),
        )
      Loop(lbl, b) =>
        out.push(Loop(lbl, sra_rewrite_block(b, plain_structs, cands, ctx)))
      ExprStmt(e) =>
        out.push(ExprStmt(sra_rewrite_expr(e, plain_structs, cands, ctx)))
      other => out.push(other)
    }
  }
  { stmts: out, }
}

///|
fn sra_rewrite_expr(
  expr : Expr,
  plain_structs : Map[String, StructDef],
  cands : Map[String, String],
  ctx : OptCtx,
) -> Expr {
  match expr {
    Field(Var(vname), fname) if cands.contains(vname) =>
      Var(sra_field_var(vname, fname))
    Field(base, fname) =>
      Field(sra_rewrite_expr(base, plain_structs, cands, ctx), fname)
    Unary(op, a) => Unary(op, sra_rewrite_expr(a, plain_structs, cands, ctx))
    Binary(op, a, b) =>
      Binary(
        op,
        sra_rewrite_expr(a, plain_structs, cands, ctx),
        sra_rewrite_expr(b, plain_structs, cands, ctx),
      )
    Call(callee, targs, args) => {
      let new_args : Array[CallArg] = []
      for a in args {
        new_args.push({
          ..a,
          value: sra_rewrite_expr(a.value, plain_structs, cands, ctx),
        })
      }
      Call(sra_rewrite_expr(callee, plain_structs, cands, ctx), targs, new_args)
    }
    Index(a, b) =>
      Index(
        sra_rewrite_expr(a, plain_structs, cands, ctx),
        sra_rewrite_expr(b, plain_structs, cands, ctx),
      )
    Cast(a, ty) => Cast(sra_rewrite_expr(a, plain_structs, cands, ctx), ty)
    IsPattern(a, pat) =>
      IsPattern(sra_rewrite_expr(a, plain_structs, cands, ctx), pat)
    TupleExpr(es) =>
      TupleExpr(
        es.map(fn(x) { sra_rewrite_expr(x, plain_structs, cands, ctx) }),
      )
    ArrayLit(es) =>
      ArrayLit(es.map(fn(x) { sra_rewrite_expr(x, plain_structs, cands, ctx) }))
    ArrayRepeat(a, b) =>
      ArrayRepeat(
        sra_rewrite_expr(a, plain_structs, cands, ctx),
        sra_rewrite_expr(b, plain_structs, cands, ctx),
      )
    StructLit(sn, fields, spread) => {
      let new_fields : Array[(String, Expr?)] = []
      for f in fields {
        new_fields.push(
          (
            f.0,
            match f.1 {
              Some(v) => Some(sra_rewrite_expr(v, plain_structs, cands, ctx))
              None => None
            },
          ),
        )
      }
      StructLit(
        sn,
        new_fields,
        match spread {
          Some(s) => Some(sra_rewrite_expr(s, plain_structs, cands, ctx))
          None => None
        },
      )
    }
    BlockExpr(b) => BlockExpr(sra_rewrite_block(b, plain_structs, cands, ctx))
    If(c, tb, eb) =>
      If(
        sra_rewrite_expr(c, plain_structs, cands, ctx),
        sra_rewrite_block(tb, plain_structs, cands, ctx),
        match eb {
          Some(x) => Some(sra_rewrite_expr(x, plain_structs, cands, ctx))
          None => None
        },
      )
    IfLet(pat, s, tb, eb) =>
      IfLet(
        pat,
        sra_rewrite_expr(s, plain_structs, cands, ctx),
        sra_rewrite_block(tb, plain_structs, cands, ctx),
        match eb {
          Some(x) => Some(sra_rewrite_expr(x, plain_structs, cands, ctx))
          None => None
        },
      )
    Match(s, arms) => {
      let new_arms : Array[MatchArm] = []
      for arm in arms {
        new_arms.push({
          pat: arm.pat,
          guard_expr: match arm.guard_expr {
            Some(g) => Some(sra_rewrite_expr(g, plain_structs, cands, ctx))
            None => None
          },
          body: sra_rewrite_expr(arm.body, plain_structs, cands, ctx),
        })
      }
      Match(sra_rewrite_expr(s, plain_structs, cands, ctx), new_arms)
    }
    TryCatch(b, arms) => {
      let new_arms : Array[CatchArm] = []
      for arm in arms {
        new_arms.push({
          pat: arm.pat,
          body: sra_rewrite_expr(arm.body, plain_structs, cands, ctx),
        })
      }
      TryCatch(sra_rewrite_block(b, plain_structs, cands, ctx), new_arms)
    }
    WhileExpr(lbl, c, b) =>
      WhileExpr(
        lbl,
        sra_rewrite_expr(c, plain_structs, cands, ctx),
        sra_rewrite_block(b, plain_structs, cands, ctx),
      )
    ForExpr(lbl, p, it, b, eb) =>
      ForExpr(
        lbl,
        p,
        sra_rewrite_expr(it, plain_structs, cands, ctx),
        sra_rewrite_block(b, plain_structs, cands, ctx),
        match eb {
          Some(blk) => Some(sra_rewrite_block(blk, plain_structs, cands, ctx))
          None => None
        },
      )
    LoopExpr(lbl, b) =>
      LoopExpr(lbl, sra_rewrite_block(b, plain_structs, cands, ctx))
    StringInterp(parts) => {
      let out : Array[InterpPart] = []
      for p in parts {
        match p {
          InterpExpr(x) =>
            out.push(InterpExpr(sra_rewrite_expr(x, plain_structs, cands, ctx)))
          InterpLit(s) => out.push(InterpLit(s))
        }
      }
      StringInterp(out)
    }
    TryResult(x) => TryResult(sra_rewrite_expr(x, plain_structs, cands, ctx))
    Raise(x) => Raise(sra_rewrite_expr(x, plain_structs, cands, ctx))
    Propagate(x) => Propagate(sra_rewrite_expr(x, plain_structs, cands, ctx))
    Assert(x) => Assert(sra_rewrite_expr(x, plain_structs, cands, ctx))
    Perform(x) => Perform(sra_rewrite_expr(x, plain_structs, cands, ctx))
    Resume(Some(x)) =>
      Resume(Some(sra_rewrite_expr(x, plain_structs, cands, ctx)))
    ReturnExpr(Some(x)) =>
      ReturnExpr(Some(sra_rewrite_expr(x, plain_structs, cands, ctx)))
    BreakExpr(lbl, Some(x)) =>
      BreakExpr(lbl, Some(sra_rewrite_expr(x, plain_structs, cands, ctx)))
    _ => expr
  }
}

///|
fn sra_optimize_block(
  blk : Block,
  params : Array[Param],
  plain_structs : Map[String, StructDef],
  ctx : OptCtx,
) -> Block {
  if plain_structs.length() == 0 {
    return blk
  }
  let decl_counts : Map[String, Int32] = Map([])
  for p in params {
    inc_decl_count(decl_counts, p.name)
  }
  count_decls_block(blk, decl_counts)
  let cands : Map[String, String] = Map([])
  collect_sra_candidates_block(blk, plain_structs, decl_counts, cands)
  if cands.length() == 0 {
    return blk
  }
  let mut changed = true
  while changed {
    changed = false
    let escaped : Map[String, Bool] = Map([])
    check_sra_escapes_block(blk, plain_structs, cands, escaped)
    let to_remove : Array[String] = []
    escaped.each(fn(k, _) { if cands.contains(k) { to_remove.push(k) } })
    if to_remove.length() > 0 {
      for k in to_remove {
        cands.remove(k)
      }
      changed = true
    }
  }
  if cands.length() == 0 {
    return blk
  }
  sra_rewrite_block(blk, plain_structs, cands, ctx)
}

///|
fn optimize_block_all(
  blk : Block,
  params : Array[Param],
  fn_name : String,
  helpers : Map[String, Func],
  enums : Map[String, Map[String, Int32]],
  plain_structs : Map[String, StructDef],
  ctx : OptCtx,
) -> Block {
  let decl_counts : Map[String, Int32] = Map([])
  for p in params {
    inc_decl_count(decl_counts, p.name)
  }
  count_decls_block(blk, decl_counts)
  let init_active : Array[String] = if fn_name.length() > 0 {
    [fn_name]
  } else {
    []
  }
  let b1 = inline_helpers_block(
    blk, helpers, decl_counts, ctx, false, 0, init_active,
  )
  let b2 = flatten_block_exprs(b1)
  let b3 = forward_fresh_aliases_block(b2)
  let b4 = fuse_match_over_if_block(b3, enums, ctx)
  let b5 = flatten_block_exprs(b4)
  sra_optimize_block(b5, params, plain_structs, ctx)
}

///|
/// Run all generic Core IR optimizations on a module.
/// Intended exclusively for CompatMode::Generic.
pub fn optimize_module(m : Module) -> Module {
  let helpers : Map[String, Func] = Map([])
  for f in m.functions {
    if is_inlineable_helper(f) {
      helpers[f.name] = f
    }
  }
  let enums : Map[String, Map[String, Int32]] = Map([])
  for en in m.enums {
    if en.type_params.length() == 0 {
      let vs : Map[String, Int32] = Map([])
      for v in en.variants {
        if v.record_fields.length() == 0 {
          vs[v.name] = v.tuple_fields.length()
        }
      }
      enums[en.name] = vs
    }
  }
  let plain_structs : Map[String, StructDef] = Map([])
  for s in m.structs {
    if s.fields.length() > 0 &&
      s.fields.length() <= 8 &&
      s.tuple_fields.length() == 0 &&
      s.type_params.length() == 0 {
      let mut all_typed = true
      for fd in s.fields {
        if fd.ty == Infer {
          all_typed = false
          break
        }
      }
      if all_typed {
        plain_structs[s.name] = s
      }
    }
  }
  let ctx : OptCtx = { next_id: 0, }
  let new_fns : Array[Func] = []
  for f in m.functions {
    match f.body {
      Some(body) => {
        let opt_body = optimize_block_all(
          body,
          f.params,
          f.name,
          helpers,
          enums,
          plain_structs,
          ctx,
        )
        new_fns.push({ ..f, body: Some(opt_body), })
      }
      None => new_fns.push(f)
    }
  }
  let new_tests : Array[TestDef] = []
  for t in m.tests {
    let opt_body = optimize_block_all(
      t.body,
      t.params,
      "",
      helpers,
      enums,
      plain_structs,
      ctx,
    )
    new_tests.push({ ..t, body: opt_body, })
  }
  { ..m, functions: new_fns, tests: new_tests, }
}
