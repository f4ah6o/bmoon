///|
test "lower multi-file namespaces and resolve shorthand .Variant" {
  let src1 =
    #|namespace js
    #|pub enum Value {
    #|    Null,
    #|    Num(f64),
    #|}
  let src2 =
    #|namespace js
    #|pub fn make_null() -> Value {
    #|    .Null
    #|}
    #|pub fn is_null(v: Value) -> bool {
    #|    match v {
    #|        .Null => true,
    #|        .Num(_) => false,
    #|    }
    #|}
  let f1 = @blood.parse(src1)
  let f2 = @blood.parse(src2)
  assert_eq(f1.errors.length(), 0)
  assert_eq(f2.errors.length(), 0)
  let res = @lower.lower_files([("value.blood", f1), ("ops.blood", f2)])
  assert_eq(res.errors.length(), 0)
  assert_eq(res.modules.length(), 1)
  assert_eq(res.modules[0].name, "js")
  assert_eq(res.modules[0].enums.length(), 1)
  assert_eq(res.modules[0].functions.length(), 2)
  assert_eq(res.stats.shorthand_total, 3)
  assert_eq(res.stats.shorthand_resolved, 3)
  match res.modules[0].functions[0].body {
    Some(blk) =>
      assert_eq(blk.stmts, [@ir.ExprStmt(@ir.EnumCtor("Value", "Null"))])
    None => fail("expected body")
  }
}

///|
test "lower defer statements into reverse-order TryFinally" {
  let src =
    #|namespace js
    #|pub fn work() {
    #|    defer cleanup_a()
    #|    let x = 1
    #|    defer cleanup_b()
    #|    use_x(x)
    #|}
  let sf = @blood.parse(src)
  assert_eq(sf.errors.length(), 0)
  let res = @lower.lower_single(sf)
  assert_eq(res.errors.length(), 0)
  assert_eq(res.stats.defers_desugared, 2)
  match res.modules[0].functions[0].body {
    Some(blk) => {
      assert_eq(blk.stmts.length(), 1)
      match blk.stmts[0] {
        @ir.TryFinally(false, outer_body, outer_defers) => {
          // Outer TryFinally wraps statements after `defer cleanup_a()`
          assert_eq(outer_defers.length(), 1)
          match outer_defers[0] {
            @ir.Call(@ir.Var(name), _, _) => assert_eq(name, "cleanup_a")
            _ => fail("expected cleanup_a on outer TryFinally")
          }
          assert_eq(outer_body.stmts.length(), 2)
          match outer_body.stmts[1] {
            @ir.TryFinally(false, inner_body, inner_defers) => {
              assert_eq(inner_body.stmts.length(), 1)
              assert_eq(inner_defers.length(), 1)
              match inner_defers[0] {
                @ir.Call(@ir.Var(name), _, _) => assert_eq(name, "cleanup_b")
                _ => fail("expected cleanup_b on inner TryFinally")
              }
            }
            _ => fail("expected nested TryFinally for cleanup_b")
          }
        }
        _ => fail("expected TryFinally")
      }
    }
    None => fail("expected body")
  }
}

///|
test "lower consecutive defer statements into single LIFO TryFinally" {
  let src =
    #|namespace js
    #|pub fn work2() {
    #|    defer cleanup_a()
    #|    defer cleanup_b()
    #|    run_body()
    #|}
  let sf = @blood.parse(src)
  assert_eq(sf.errors.length(), 0)
  let res = @lower.lower_single(sf)
  assert_eq(res.errors.length(), 0)
  assert_eq(res.stats.defers_desugared, 2)
  match res.modules[0].functions[0].body {
    Some(blk) => {
      assert_eq(blk.stmts.length(), 1)
      match blk.stmts[0] {
        @ir.TryFinally(false, body, defers) => {
          assert_eq(body.stmts.length(), 1)
          assert_eq(defers.length(), 2)
          match (defers[0], defers[1]) {
            (@ir.Call(@ir.Var(d0), _, _), @ir.Call(@ir.Var(d1), _, _)) => {
              assert_eq(d0, "cleanup_b")
              assert_eq(d1, "cleanup_a")
            }
            _ => fail("expected cleanup_b then cleanup_a in LIFO order")
          }
        }
        _ => fail("expected single coalesced TryFinally")
      }
    }
    None => fail("expected body")
  }
}

///|
test "lower let mutability analysis and primitive mut pass_by_ref" {
  let src =
    #|namespace js
    #|pub fn bump(mut n: i32, mut xs: Vec<u8>) -> i32 {
    #|    let a = 1
    #|    let b = 2
    #|    b += 1
    #|    n += a + b
    #|    n
    #|}
  let sf = @blood.parse(src)
  assert_eq(sf.errors.length(), 0)
  let res = @lower.lower_single(sf)
  assert_eq(res.errors.length(), 0)
  let f = res.modules[0].functions[0]
  assert_true(f.params[0].pass_by_ref)
  assert_true(!f.params[1].pass_by_ref)
  assert_eq(res.stats.mut_ref_params, 1)
  // `a` is immutable, `b` is mutated via `+=`
  assert_eq(res.stats.imm_lets, 1)
  assert_eq(res.stats.mut_lets, 1)
}

///|
test "lower error handling (fail, ?, ??, catch, try expr) and string interp" {
  let src =
    #|namespace js
    #|pub error Throw { msg: str }
    #|pub fn check(x: i32) -> str fails { Throw } {
    #|    if x < 0 {
    #|        fail Throw { msg: "neg=${x}!" }
    #|    }
    #|    let v = helper()? ?? 0
    #|    let r = try other()
    #|    "ok=${v}"
    #|}
  let sf = @blood.parse(src)
  assert_eq(sf.errors.length(), 0)
  let res = @lower.lower_single(sf)
  assert_eq(res.errors.length(), 0)
  assert_eq(res.stats.interps_desugared, 2)
  assert_eq(res.modules[0].errors.length(), 1)
  assert_eq(res.modules[0].functions[0].errors, ["Throw"])
}

///|
test "resolve prelude Option, Result, and Ordering shorthands" {
  let src =
    #|namespace js
    #|pub fn pick(x: Option<i32>) -> Ordering {
    #|    match x {
    #|        .Some(_) => .Greater,
    #|        .None => .Equal,
    #|    }
    #|}
  let sf = @blood.parse(src)
  assert_eq(sf.errors.length(), 0)
  let res = @lower.lower_single(sf)
  assert_eq(res.errors.length(), 0)
  assert_eq(res.stats.shorthand_total, 4)
  assert_eq(res.stats.shorthand_resolved, 4)
}

///|
test "mixed exit policies keep their registration order" {
  let src =
    #|namespace cleanup
    #|fn work() {
    #|    defer first()
    #|    errdefer second()
    #|    defer third()
    #|    run()
    #|}
  let sf = @blood.parse(src)
  assert_eq(sf.errors, [])
  let res = @lower.lower_single(sf)
  assert_eq(res.errors, [])
  assert_eq(res.stats.defers_desugared, 3)
  guard res.modules[0].functions[0].body is Some(block) else {
    fail("expected work body")
  }
  guard block.stmts is [@ir.TryFinally(false, outer, [_])] else {
    fail("first cleanup runs on all exits")
  }
  guard outer.stmts is [@ir.TryFinally(true, middle, [_])] else {
    fail("second cleanup runs on failure")
  }
  guard middle.stmts is [@ir.TryFinally(false, _, [_])] else {
    fail("third cleanup runs on all exits")
  }
}
