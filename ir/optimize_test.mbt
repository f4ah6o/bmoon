///|
/// Minimal Core IR interpreter for semantic-equivalence verification of `optimize_module`.
priv enum Val {
  VInt(Int)
  VBool(Bool)
  VUnit
  VEnum(String, Array[Val])
  VStruct(Map[String, Val])
}

///|
fn val_to_int(v : Val) -> Int {
  match v {
    VInt(n) => n
    _ => 0
  }
}

///|
fn val_to_bool(v : Val) -> Bool {
  match v {
    VBool(b) => b
    _ => false
  }
}

///|
fn parse_int_lit_simple(s : String) -> Int {
  let mut acc = 0
  for ch in s {
    if ch >= '0' && ch <= '9' {
      acc = acc * 10 + (ch.to_int() - '0'.to_int())
    }
  }
  acc
}

///|
fn eval_expr(
  e : @ir.Expr,
  env : Map[String, Val],
  fns : Map[String, @ir.Func],
) -> Val {
  match e {
    IntLit(s) => VInt(parse_int_lit_simple(s))
    BoolLit(b) => VBool(b)
    UnitLit => VUnit
    Var(n) =>
      match env.get(n) {
        Some(v) => v
        None => VUnit
      }
    EnumCtor(_, vn) => VEnum(vn, [])
    Field(Var(en), vn) =>
      match env.get(en) {
        Some(VStruct(fs)) =>
          match fs.get(vn) {
            Some(v) => v
            None => VUnit
          }
        _ => VEnum(vn, [])
      }
    Field(base, fname) =>
      match eval_expr(base, env, fns) {
        VStruct(fs) =>
          match fs.get(fname) {
            Some(v) => v
            None => VUnit
          }
        _ => VUnit
      }
    Binary(op, a, b) => {
      let va = eval_expr(a, env, fns)
      let vb = eval_expr(b, env, fns)
      match op {
        "+" => VInt(val_to_int(va) + val_to_int(vb))
        "-" => VInt(val_to_int(va) - val_to_int(vb))
        "*" => VInt(val_to_int(va) * val_to_int(vb))
        "^" => VInt(val_to_int(va).lxor(val_to_int(vb)))
        "&" => VInt(val_to_int(va).land(val_to_int(vb)))
        "<" => VBool(val_to_int(va) < val_to_int(vb))
        "==" => VBool(val_to_int(va) == val_to_int(vb))
        _ => VUnit
      }
    }
    Call(callee, _, args) => {
      let arg_vals : Array[Val] = []
      for a in args {
        arg_vals.push(eval_expr(a.value, env, fns))
      }
      match callee {
        Var(fname) =>
          match fns.get(fname) {
            Some(f) =>
              match f.body {
                Some(body) => {
                  let fenv : Map[String, Val] = Map([])
                  for i = 0; i < f.params.length(); i = i + 1 {
                    fenv[f.params[i].name] = arg_vals[i]
                  }
                  eval_block(body, fenv, fns)
                }
                None => VUnit
              }
            None => VUnit
          }
        EnumCtor(_, vn) | Field(Var(_), vn) => VEnum(vn, arg_vals)
        _ => VUnit
      }
    }
    StructLit(_, fields, None) => {
      let fs : Map[String, Val] = Map([])
      for f in fields {
        match f.1 {
          Some(v) => fs[f.0] = eval_expr(v, env, fns)
          None => ()
        }
      }
      VStruct(fs)
    }
    BlockExpr(b) => eval_block(b, env, fns)
    If(c, tb, eb) =>
      if val_to_bool(eval_expr(c, env, fns)) {
        eval_block(tb, env, fns)
      } else {
        match eb {
          Some(x) => eval_expr(x, env, fns)
          None => VUnit
        }
      }
    Match(scrut, arms) => {
      let sv = eval_expr(scrut, env, fns)
      for arm in arms {
        match (sv, arm.pat) {
          (VEnum(vn, vals), PatVariant(_, pvn, pargs, _, _)) if vn == pvn &&
            vals.length() == pargs.length() => {
            let saved : Array[(String, Val?)] = []
            for i = 0; i < pargs.length(); i = i + 1 {
              match pargs[i] {
                PatIdent(bn, _) => {
                  saved.push((bn, env.get(bn)))
                  env[bn] = vals[i]
                }
                _ => ()
              }
            }
            let res = eval_expr(arm.body, env, fns)
            for pair in saved {
              match pair.1 {
                Some(old) => env[pair.0] = old
                None => env.remove(pair.0)
              }
            }
            return res
          }
          (_, PatWildcard) => return eval_expr(arm.body, env, fns)
          _ => ()
        }
      }
      VUnit
    }
    _ => VUnit
  }
}

///|
fn eval_block(
  blk : @ir.Block,
  env : Map[String, Val],
  fns : Map[String, @ir.Func],
) -> Val {
  let mut last = VUnit
  for stmt in blk.stmts {
    match stmt {
      Let(PatIdent(name, _), _, _, Some(init), None) => {
        env[name] = eval_expr(init, env, fns)
        last = VUnit
      }
      Assign("=", Var(name), rhs) => {
        env[name] = eval_expr(rhs, env, fns)
        last = VUnit
      }
      Assign("=", Field(Var(name), fname), rhs) => {
        let rv = eval_expr(rhs, env, fns)
        match env.get(name) {
          Some(VStruct(fs)) => fs[fname] = rv
          _ => ()
        }
        last = VUnit
      }
      While(_, cond, body) => {
        while val_to_bool(eval_expr(cond, env, fns)) {
          let _ = eval_block(body, env, fns)
        }
        last = VUnit
      }
      ExprStmt(e) => last = eval_expr(e, env, fns)
      _ => ()
    }
  }
  last
}

///|
fn eval_module_fn(m : @ir.Module, fn_name : String, args : Array[Int]) -> Int {
  let fns : Map[String, @ir.Func] = Map([])
  for f in m.functions {
    fns[f.name] = f
  }
  match fns.get(fn_name) {
    Some(f) =>
      match f.body {
        Some(body) => {
          let env : Map[String, Val] = Map([])
          for i = 0; i < f.params.length(); i = i + 1 {
            env[f.params[i].name] = VInt(args[i])
          }
          val_to_int(eval_block(body, env, fns))
        }
        None => 0
      }
    None => 0
  }
}

///|
fn test_expr_calls_name(e : @ir.Expr, target : String) -> Bool {
  match e {
    Call(callee, _, args) => {
      let hit = match callee {
        Var(n) => n == target
        _ => test_expr_calls_name(callee, target)
      }
      if hit {
        return true
      }
      for a in args {
        if test_expr_calls_name(a.value, target) {
          return true
        }
      }
      false
    }
    Unary(_, a) | Field(a, _) | Cast(a, _) | IsPattern(a, _) =>
      test_expr_calls_name(a, target)
    Binary(_, a, b) | Index(a, b) | ArrayRepeat(a, b) =>
      test_expr_calls_name(a, target) || test_expr_calls_name(b, target)
    BlockExpr(b) => test_block_calls_name(b, target)
    If(c, tb, eb) =>
      test_expr_calls_name(c, target) ||
      test_block_calls_name(tb, target) ||
      (match eb {
        Some(x) => test_expr_calls_name(x, target)
        None => false
      })
    Match(s, arms) => {
      if test_expr_calls_name(s, target) {
        return true
      }
      for arm in arms {
        if test_expr_calls_name(arm.body, target) {
          return true
        }
      }
      false
    }
    _ => false
  }
}

///|
fn test_block_calls_name(blk : @ir.Block, target : String) -> Bool {
  for s in blk.stmts {
    match s {
      Let(_, _, _, Some(e), _) | Assign(_, _, e) | ExprStmt(e) =>
        if test_expr_calls_name(e, target) {
          return true
        }
      While(_, c, b) =>
        if test_expr_calls_name(c, target) || test_block_calls_name(b, target) {
          return true
        }
      Loop(_, b) =>
        if test_block_calls_name(b, target) {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
fn block_has_match(blk : @ir.Block) -> Bool {
  for s in blk.stmts {
    match s {
      Let(_, _, _, Some(e), _) | Assign(_, _, e) | ExprStmt(e) =>
        if expr_has_match(e) {
          return true
        }
      While(_, c, b) =>
        if expr_has_match(c) || block_has_match(b) {
          return true
        }
      Loop(_, b) =>
        if block_has_match(b) {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
fn expr_has_match(e : @ir.Expr) -> Bool {
  match e {
    Match(_, _) => true
    BlockExpr(b) => block_has_match(b)
    If(c, tb, eb) =>
      expr_has_match(c) ||
      block_has_match(tb) ||
      (match eb {
        Some(x) => expr_has_match(x)
        None => false
      })
    _ => false
  }
}

///|
fn block_has_struct_lit(blk : @ir.Block) -> Bool {
  for s in blk.stmts {
    match s {
      Let(_, _, _, Some(e), _) | Assign(_, _, e) | ExprStmt(e) =>
        if expr_has_struct_lit(e) {
          return true
        }
      While(_, c, b) =>
        if expr_has_struct_lit(c) || block_has_struct_lit(b) {
          return true
        }
      Loop(_, b) =>
        if block_has_struct_lit(b) {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
fn expr_has_struct_lit(e : @ir.Expr) -> Bool {
  match e {
    StructLit(_, _, _) => true
    BlockExpr(b) => block_has_struct_lit(b)
    If(c, tb, eb) =>
      expr_has_struct_lit(c) ||
      block_has_struct_lit(tb) ||
      (match eb {
        Some(x) => expr_has_struct_lit(x)
        None => false
      })
    Match(s, arms) => {
      if expr_has_struct_lit(s) {
        return true
      }
      for arm in arms {
        if expr_has_struct_lit(arm.body) {
          return true
        }
      }
      false
    }
    _ => false
  }
}

///|
fn empty_module(
  structs : Array[@ir.StructDef],
  enums : Array[@ir.EnumDef],
  functions : Array[@ir.Func],
) -> @ir.Module {
  {
    name: "test.opt",
    imports: [],
    structs,
    enums,
    errors: [],
    services: [],
    traits: [],
    impls: [],
    consts: [],
    type_aliases: [],
    functions,
    tests: [],
  }
}

///|
fn plain_param(name : String, ty : @ir.TypeRef) -> @ir.Param {
  { name, ty, is_mut: false, pass_by_ref: false, default_val: None }
}

///|
fn plain_arg(value : @ir.Expr) -> @ir.CallArg {
  { is_mut: false, by_ref: false, label: None, value }
}

///|
test "optimize_module inlines pure helpers in loops and preserves semantics" {
  let leaf_fn : @ir.Func = {
    name: "helper_mix",
    receiver: None,
    is_pub: false,
    type_params: [],
    type_param_bounds: [],
    params: [plain_param("a", I32), plain_param("b", I32)],
    ret_type: I32,
    budget_max_heap_allocs: None,
    effects: [],
    errors: [],
    body: Some({
      stmts: [
        Let(
          PatIdent("t", false),
          false,
          I32,
          Some(Binary("+", Var("a"), Binary("*", Var("b"), IntLit("3")))),
          None,
        ),
        ExprStmt(Binary("^", Var("t"), IntLit("7"))),
      ],
    }),
  }
  let driver_fn : @ir.Func = {
    name: "driver",
    receiver: None,
    is_pub: true,
    type_params: [],
    type_param_bounds: [],
    params: [plain_param("n", I32)],
    ret_type: I32,
    budget_max_heap_allocs: None,
    effects: [],
    errors: [],
    body: Some({
      stmts: [
        Let(PatIdent("acc", true), true, I32, Some(IntLit("1")), None),
        Let(PatIdent("i", true), true, I32, Some(IntLit("0")), None),
        While(
          None,
          Binary("<", Var("i"), Var("n")),
          {
            stmts: [
              Assign(
                "=",
                Var("acc"),
                Call(
                  Var("helper_mix"),
                  [],
                  [plain_arg(Var("acc")), plain_arg(Var("i"))],
                ),
              ),
              Assign("=", Var("i"), Binary("+", Var("i"), IntLit("1"))),
            ],
          },
        ),
        ExprStmt(Var("acc")),
      ],
    }),
  }
  let orig = empty_module([], [], [leaf_fn, driver_fn])
  let opt = @ir.optimize_module(orig)
  // Helper call inside loop must be eliminated
  let opt_driver_body = opt.functions[1].body.unwrap()
  assert_eq(test_block_calls_name(opt_driver_body, "helper_mix"), false)
  // Semantic equivalence across inputs
  for n = 0; n < 8; n = n + 1 {
    assert_eq(
      eval_module_fn(orig, "driver", [n]),
      eval_module_fn(opt, "driver", [n]),
    )
  }
}

///|
test "optimize_module fuses match-over-if and applies SRA with exact equivalence" {
  let pair_struct : @ir.StructDef = {
    name: "Pair",
    is_pub: true,
    is_linear: false,
    type_params: [],
    fields: [
      { name: "x", ty: I32, is_pub: false, default_val: None },
      { name: "y", ty: I32, is_pub: false, default_val: None },
    ],
    tuple_fields: [],
    derives: [],
  }
  let op_enum : @ir.EnumDef = {
    name: "Op",
    is_pub: true,
    type_params: [],
    variants: [
      { name: "Add", tuple_fields: [I32], record_fields: [] },
      { name: "Swap", tuple_fields: [], record_fields: [] },
    ],
    derives: [],
  }
  let apply_fn : @ir.Func = {
    name: "apply_op",
    receiver: None,
    is_pub: false,
    type_params: [],
    type_param_bounds: [],
    params: [
      plain_param("p", Named("Pair", [])),
      plain_param("op", Named("Op", [])),
    ],
    ret_type: Named("Pair", []),
    budget_max_heap_allocs: None,
    effects: [],
    errors: [],
    body: Some({
      stmts: [
        ExprStmt(
          Match(
            Var("op"),
            [
              {
                pat: PatVariant("Op", "Add", [PatIdent("v", false)], [], false),
                guard_expr: None,
                body: StructLit(
                  "Pair",
                  [
                    ("x", Some(Binary("+", Field(Var("p"), "x"), Var("v")))),
                    ("y", Some(Binary("^", Field(Var("p"), "y"), Var("v")))),
                  ],
                  None,
                ),
              },
              {
                pat: PatVariant("Op", "Swap", [], [], false),
                guard_expr: None,
                body: StructLit(
                  "Pair",
                  [
                    ("x", Some(Field(Var("p"), "y"))),
                    ("y", Some(Field(Var("p"), "x"))),
                  ],
                  None,
                ),
              },
            ],
          ),
        ),
      ],
    }),
  }
  let run_fn : @ir.Func = {
    name: "run_loop",
    receiver: None,
    is_pub: true,
    type_params: [],
    type_param_bounds: [],
    params: [plain_param("seed", I32), plain_param("n", I32)],
    ret_type: I32,
    budget_max_heap_allocs: None,
    effects: [],
    errors: [],
    body: Some({
      stmts: [
        Let(
          PatIdent("p", true),
          true,
          Named("Pair", []),
          Some(
            StructLit(
              "Pair",
              [("x", Some(Var("seed"))), ("y", Some(IntLit("5")))],
              None,
            ),
          ),
          None,
        ),
        Let(PatIdent("i", true), true, I32, Some(IntLit("0")), None),
        While(
          None,
          Binary("<", Var("i"), Var("n")),
          {
            stmts: [
              Let(
                PatIdent("op", false),
                false,
                Named("Op", []),
                Some(
                  If(
                    Binary("==", Binary("&", Var("i"), IntLit("1")), IntLit("0")),
                    {
                      stmts: [
                        ExprStmt(
                          Call(
                            Field(Var("Op"), "Add"),
                            [],
                            [plain_arg(Binary("+", Var("i"), IntLit("3")))],
                          ),
                        ),
                      ],
                    },
                    Some(BlockExpr({ stmts: [ExprStmt(Field(Var("Op"), "Swap"))] })),
                  ),
                ),
                None,
              ),
              Let(
                PatIdent("prev", false),
                false,
                Named("Pair", []),
                Some(Var("p")),
                None,
              ),
              Assign(
                "=",
                Var("p"),
                Call(
                  Var("apply_op"),
                  [],
                  [plain_arg(Var("prev")), plain_arg(Var("op"))],
                ),
              ),
              Assign("=", Var("i"), Binary("+", Var("i"), IntLit("1"))),
            ],
          },
        ),
        ExprStmt(Binary("+", Field(Var("p"), "x"), Field(Var("p"), "y"))),
      ],
    }),
  }
  let orig = empty_module([pair_struct], [op_enum], [apply_fn, run_fn])
  let opt = @ir.optimize_module(orig)
  let opt_body = opt.functions[1].body.unwrap()
  // All three optimizations must have fired: no helper call, no Match, no StructLit
  assert_eq(test_block_calls_name(opt_body, "apply_op"), false)
  assert_eq(block_has_match(opt_body), false)
  assert_eq(block_has_struct_lit(opt_body), false)
  // Exact semantic equivalence across seeds and iteration counts
  for seed = 1; seed <= 5; seed = seed + 1 {
    for n = 0; n <= 8; n = n + 1 {
      assert_eq(
        eval_module_fn(orig, "run_loop", [seed, n]),
        eval_module_fn(opt, "run_loop", [seed, n]),
      )
    }
  }
}

///|
test "optimize_module preserves escaping structs and recursive helpers" {
  let pair_struct : @ir.StructDef = {
    name: "Pair",
    is_pub: true,
    is_linear: false,
    type_params: [],
    fields: [
      { name: "x", ty: I32, is_pub: false, default_val: None },
      { name: "y", ty: I32, is_pub: false, default_val: None },
    ],
    tuple_fields: [],
    derives: [],
  }
  let rec_fn : @ir.Func = {
    name: "rec_sum",
    receiver: None,
    is_pub: false,
    type_params: [],
    type_param_bounds: [],
    params: [plain_param("n", I32)],
    ret_type: I32,
    budget_max_heap_allocs: None,
    effects: [],
    errors: [],
    body: Some({
      stmts: [
        ExprStmt(
          If(
            Binary("==", Var("n"), IntLit("0")),
            { stmts: [ExprStmt(IntLit("0"))] },
            Some(
              BlockExpr({
                stmts: [
                  ExprStmt(
                    Binary(
                      "+",
                      Var("n"),
                      Call(
                        Var("rec_sum"),
                        [],
                        [plain_arg(Binary("-", Var("n"), IntLit("1")))],
                      ),
                    ),
                  ),
                ],
              }),
            ),
          ),
        ),
      ],
    }),
  }
  let escape_fn : @ir.Func = {
    name: "make_pair",
    receiver: None,
    is_pub: true,
    type_params: [],
    type_param_bounds: [],
    params: [plain_param("a", I32)],
    ret_type: Named("Pair", []),
    budget_max_heap_allocs: None,
    effects: [],
    errors: [],
    body: Some({
      stmts: [
        Let(
          PatIdent("p", false),
          false,
          Named("Pair", []),
          Some(
            StructLit(
              "Pair",
              [("x", Some(Var("a"))), ("y", Some(IntLit("1")))],
              None,
            ),
          ),
          None,
        ),
        ExprStmt(Var("p")),
      ],
    }),
  }
  let caller_fn : @ir.Func = {
    name: "call_rec_in_loop",
    receiver: None,
    is_pub: true,
    type_params: [],
    type_param_bounds: [],
    params: [plain_param("n", I32)],
    ret_type: I32,
    budget_max_heap_allocs: None,
    effects: [],
    errors: [],
    body: Some({
      stmts: [
        Let(PatIdent("acc", true), true, I32, Some(IntLit("0")), None),
        Let(PatIdent("i", true), true, I32, Some(IntLit("0")), None),
        While(
          None,
          Binary("<", Var("i"), Var("n")),
          {
            stmts: [
              Assign(
                "=",
                Var("acc"),
                Binary(
                  "+",
                  Var("acc"),
                  Call(Var("rec_sum"), [], [plain_arg(Var("i"))]),
                ),
              ),
              Assign("=", Var("i"), Binary("+", Var("i"), IntLit("1"))),
            ],
          },
        ),
        ExprStmt(Var("acc")),
      ],
    }),
  }
  let orig = empty_module([pair_struct], [], [rec_fn, escape_fn, caller_fn])
  let opt = @ir.optimize_module(orig)
  // Escaping struct must NOT be scalar-replaced
  assert_eq(block_has_struct_lit(opt.functions[1].body.unwrap()), true)
  // Recursive helper must NOT be inlined even when called inside a loop
  assert_eq(
    test_block_calls_name(opt.functions[2].body.unwrap(), "rec_sum"),
    true,
  )
}

///|
test "optimize_module respects helper shadowing and reorder-safety guards" {
  let helper_fn : @ir.Func = {
    name: "step",
    receiver: None,
    is_pub: false,
    type_params: [],
    type_param_bounds: [],
    params: [plain_param("x", I32)],
    ret_type: I32,
    budget_max_heap_allocs: None,
    effects: [],
    errors: [],
    body: Some({ stmts: [ExprStmt(Binary("+", Var("x"), IntLit("1")))] }),
  }
  // Parameter `step` shadows top-level helper `step`
  let shadowed_caller : @ir.Func = {
    name: "shadow_call",
    receiver: None,
    is_pub: true,
    type_params: [],
    type_param_bounds: [],
    params: [plain_param("step", I32), plain_param("n", I32)],
    ret_type: I32,
    budget_max_heap_allocs: None,
    effects: [],
    errors: [],
    body: Some({
      stmts: [
        Let(PatIdent("acc", true), true, I32, Some(IntLit("0")), None),
        Let(PatIdent("i", true), true, I32, Some(IntLit("0")), None),
        While(
          None,
          Binary("<", Var("i"), Var("n")),
          {
            stmts: [
              Assign(
                "=",
                Var("acc"),
                Call(Var("step"), [], [plain_arg(Var("acc"))]),
              ),
              Assign("=", Var("i"), Binary("+", Var("i"), IntLit("1"))),
            ],
          },
        ),
        ExprStmt(Var("acc")),
      ],
    }),
  }
  // Impure `init_if` containing an opaque call must NOT sink past `let prev = x`
  let op_enum : @ir.EnumDef = {
    name: "Op",
    is_pub: true,
    type_params: [],
    variants: [
      { name: "Add", tuple_fields: [I32], record_fields: [] },
      { name: "Swap", tuple_fields: [], record_fields: [] },
    ],
    derives: [],
  }
  let impure_fuse_fn : @ir.Func = {
    name: "impure_fuse_guard",
    receiver: None,
    is_pub: true,
    type_params: [],
    type_param_bounds: [],
    params: [plain_param("x", I32)],
    ret_type: I32,
    budget_max_heap_allocs: None,
    effects: [],
    errors: [],
    body: Some({
      stmts: [
        Let(
          PatIdent("op", false),
          false,
          Named("Op", []),
          Some(
            If(
              Binary("==", Var("x"), IntLit("0")),
              {
                stmts: [
                  ExprStmt(
                    Call(
                      Field(Var("Op"), "Add"),
                      [],
                      [plain_arg(Call(Var("opaque_effect"), [], []))],
                    ),
                  ),
                ],
              },
              Some(BlockExpr({ stmts: [ExprStmt(Field(Var("Op"), "Swap"))] })),
            ),
          ),
          None,
        ),
        Let(PatIdent("prev", false), false, I32, Some(Var("x")), None),
        ExprStmt(
          Match(
            Var("op"),
            [
              {
                pat: PatVariant("Op", "Add", [PatIdent("v", false)], [], false),
                guard_expr: None,
                body: Binary("+", Var("prev"), Var("v")),
              },
              {
                pat: PatVariant("Op", "Swap", [], [], false),
                guard_expr: None,
                body: Var("prev"),
              },
            ],
          ),
        ),
      ],
    }),
  }
  let orig = empty_module([], [op_enum], [helper_fn, shadowed_caller, impure_fuse_fn])
  let opt = @ir.optimize_module(orig)
  // Shadowed `step` call must remain intact
  assert_eq(test_block_calls_name(opt.functions[1].body.unwrap(), "step"), true)
  // Impure `init_if` must NOT be sunk past `let prev = x`
  assert_eq(block_has_match(opt.functions[2].body.unwrap()), true)
}
