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
fn main {
  let dep_src =
    #|namespace regress.dep
    #|
    #|pub const DEFAULT_STEP: i32 = 7
    #|
    #|pub fn add_with_defaults(base: i32, step: i32 = DEFAULT_STEP, bonus: i32 = 3) -> i32 {
    #|    base + step + bonus
    #|}
  let app_src =
    #|namespace regress.app
    #|
    #|import regress.dep
    #|import std
    #|
    #|pub error Boom {}
    #|
    #|fn inner_opt_defer(x: Option<i32>, mut log: Vec<str>) -> Option<i32> {
    #|    defer log.push("outer")
    #|    {
    #|        defer log.push("inner")
    #|        let v = x?
    #|        Some(v + 1)
    #|    }
    #|}
    #|
    #|fn inner_infer_defer(x: Option<i32>, mut log: Vec<str>) -> Option<i32> {
    #|    defer log.push("outer")
    #|    {
    #|        defer log.push("inner")
    #|        let id = fn(a: Option<i32>) { a }
    #|        let v = id(x)?
    #|        Some(v + 1)
    #|    }
    #|}
    #|
    #|fn maybe_lookup(mode: i32) -> Option<i32> fails { NotFound, Boom } {
    #|    if mode == 0 {
    #|        return Some(10)
    #|    }
    #|    if mode == 1 {
    #|        return None
    #|    }
    #|    if mode == 2 {
    #|        let empty: Option<i32> = None
    #|        let v = empty?
    #|        return Some(v)
    #|    }
    #|    fail Boom
    #|}
    #|
    #|fn unwrap_not_found(mode: i32) -> i32 fails { Boom } {
    #|    try { maybe_lookup(mode) } catch { NotFound => 99 }
    #|}
    #|
    #|test "option propagate runs nested defers inner to outer once on None" {
    #|    let mut log: Vec<str> = Vec.new()
    #|    let r = inner_opt_defer(None, log)
    #|    assert r == None
    #|    assert log.len() == 2
    #|    assert log[0] == "inner"
    #|    assert log[1] == "outer"
    #|
    #|    let mut log2: Vec<str> = Vec.new()
    #|    let r2 = inner_opt_defer(Some(41), log2)
    #|    assert r2 == Some(42)
    #|    assert log2.len() == 2
    #|    assert log2[0] == "inner"
    #|    assert log2[1] == "outer"
    #|
    #|    let mut log3: Vec<str> = Vec.new()
    #|    let r3 = inner_infer_defer(None, log3)
    #|    assert r3 == None
    #|    assert log3.len() == 2
    #|    assert log3[0] == "inner"
    #|    assert log3[1] == "outer"
    #|}
    #|
    #|test "try catch NotFound defaults NotFound and propagates other errors" {
    #|    let a = try { unwrap_not_found(0) } catch { Boom => -1 }
    #|    assert a == 10
    #|    let b = try { unwrap_not_found(1) } catch { Boom => -1 }
    #|    assert b == 99
    #|    let c = try { unwrap_not_found(2) } catch { Boom => -1 }
    #|    assert c == 99
    #|    let d = try { unwrap_not_found(3) } catch { Boom => -1 }
    #|    assert d == -1
    #|}
    #|
    #|test "cross package omitted trailing default arguments" {
    #|    assert regress.dep.add_with_defaults(10) == 20
    #|    assert regress.dep.add_with_defaults(10, 5) == 18
    #|    assert regress.dep.add_with_defaults(10, 5, 1) == 16
    #|}
    #|
    #|test "tuple element assign mutability inference without prior whole-tuple reassign" {
    #|    let mut pair: (i32, i32) = (10, 20)
    #|    pair.1 = 99
    #|    assert pair.0 == 10
    #|    assert pair.1 == 99
    #|}
    #|
    #|test "assert equality with u8-suffixed integer literals preserves Byte type" {
    #|    let hinted_byte: u8 = 10 + 20
    #|    assert hinted_byte == 30u8
    #|    assert 30u8 == hinted_byte
    #|    assert 30u8 == 30u8
    #|}
  let dep_sf = @blood.parse(dep_src)
  let app_sf = @blood.parse(app_src)
  if dep_sf.errors.length() > 0 || app_sf.errors.length() > 0 {
    println(
      "REGRESS_PARSE_ERR dep=\{dep_sf.errors.length()} app=\{app_sf.errors.length()}",
    )
    js_exit(1)
    return
  }
  let lowered = @lower.lower_files([
    ("regress_dep.blood", dep_sf),
    ("regress_app.blood", app_sf),
  ])
  if lowered.errors.length() > 0 {
    println("REGRESS_LOWER_ERR count=\{lowered.errors.length()}")
    js_exit(1)
    return
  }
  let all_renamed_consts : Map[String, String] = Map([])
  for m in lowered.modules {
    let rc = @moonbit.collect_renamed_consts(m)
    rc.each(fn(k, v) { all_renamed_consts[k] = v })
  }
  for m in lowered.modules {
    if m.name == "regress.dep" {
      let emitted = @moonbit.emit_module_with_ext_info(
        m,
        Map([]),
        all_renamed_consts,
        lowered.modules,
      )
      js_write_file(
        "generated/regress_dep/moon.pkg",
        @moonbit.emit_moon_pkg_with_deps_and_runtime(
          m,
          "f4ah6o/bmoon/runtime",
          [],
          emitted.uses_runtime,
        ),
      )
      js_write_file("generated/regress_dep/module.mbt", emitted.code)
    } else if m.name == "regress.app" {
      let pkg_imports : Map[String, String] = Map([
        ("regress.dep", "@regress_dep"),
      ])
      let emitted = @moonbit.emit_module_with_ext_info(
        m,
        pkg_imports,
        all_renamed_consts,
        lowered.modules,
      )
      js_write_file(
        "generated/regress_app/moon.pkg",
        @moonbit.emit_moon_pkg_with_deps_and_runtime(
          m,
          "f4ah6o/bmoon/runtime",
          ["f4ah6o/bmoon/generated/regress_dep"],
          emitted.uses_runtime,
        ),
      )
      js_write_file("generated/regress_app/module.mbt", emitted.code)
      let vfs_sample = "a\u{2028}b\u{2029}c\\u{2028}\\u{2029}\\{x}\n\"\\"
      js_write_file(
        "generated/regress_app/vfs_init.mbt",
        @moonbit.emit_vfs_init([("pkg/regress/seps.blood", vfs_sample)]),
      )
      js_write_file(
        "generated/regress_app/vfs_regression_test.mbt",
        "///|\ntest \"vfs_init preserves U+2028/U+2029 and literal backslash escapes\" {\n  let expected = \"a\\u{2028}b\\u{2029}c\\\\u{2028}\\\\u{2029}\\\\{x}\\n\\\"\\\\\"\n  assert_eq(@runtime.fs_read_text(\"pkg/regress/seps.blood\"), expected)\n  let missing = try {\n    ignore(@runtime.fs_read_text(\"pkg/regress/missing.blood\"))\n    false\n  } catch {\n    @runtime.NotFound => true\n    _ => false\n  }\n  assert_true(missing)\n}\n",
      )
    }
  }
  println("REGRESS_EMIT_OK")
}
