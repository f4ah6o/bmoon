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
    #|test "arbitrary-arity and nested tuple element assignment" {
    #|    let mut quint: (i32, i32, i32, i32, i32) = (1, 2, 3, 4, 5)
    #|    quint.4 = 55
    #|    quint.0 = 11
    #|    assert quint.0 == 11
    #|    assert quint.1 == 2
    #|    assert quint.4 == 55
    #|
    #|    let mut nested: ((i32, i32), (i32, (i32, i32))) = ((1, 2), (3, (4, 5)))
    #|    nested.1.1.0 = 44
    #|    nested.0.1 = 22
    #|    assert nested.0.0 == 1
    #|    assert nested.0.1 == 22
    #|    assert nested.1.0 == 3
    #|    assert nested.1.1.0 == 44
    #|    assert nested.1.1.1 == 5
    #|}
    #|
    #|test "TI-06 behavioral kill: binary type-hint propagation without outer annotation" {
    #|    let xs = Vec.filled<u64>(1, (1 << 31) + 0)
    #|    assert std.text.show(xs[0]) == "2147483648"
    #|}
    #|
    #|test "assert equality with u8-suffixed integer literals preserves Byte type" {
    #|    let hinted_byte: u8 = 10 + 20
    #|    assert hinted_byte == 30u8
    #|    assert 30u8 == hinted_byte
    #|    assert 30u8 == 30u8
    #|}
    #|
    #|struct PlainBox {
    #|    x: i32,
    #|}
    #|
    #|struct PaddedPair {
    #|    a: u64,
    #|    b: u8,
    #|}
    #|
    #|fn add_in_place(mut target: i32, delta: i32) {
    #|    target += delta
    #|}
    #|
    #|fn forward_add_in_place(mut target: i32, delta: i32) {
    #|    add_in_place(mut target, delta)
    #|}
    #|
    #|test "inclusive for-ranges and inclusive slices include endpoint" {
    #|    let end_i: i32 = 4
    #|    let mut typed_sum: i32 = 0
    #|    for i in 0..=end_i {
    #|        typed_sum += i
    #|    }
    #|    assert typed_sum == 10
    #|
    #|    let mut untyped_sum = 0
    #|    for i in 1..=4 {
    #|        untyped_sum += i
    #|    }
    #|    assert untyped_sum == 10
    #|
    #|    let nums: Vec<i32> = [10, 20, 30, 40, 50]
    #|    let sub = nums[1..=3]
    #|    assert sub.len() == 3
    #|    assert sub[0] == 20
    #|    assert sub[2] == 40
    #|}
    #|
    #|test "tuple element assign and compound bitwise/shift assignments" {
    #|    let mut pair: (i32, i32) = (0, 0)
    #|    pair = (10, 20)
    #|    pair.1 = 99
    #|    assert pair.0 == 10
    #|    assert pair.1 == 99
    #|
    #|    let mut bits: i32 = 12
    #|    bits ^= 10
    #|    assert bits == 6
    #|
    #|    let mut shifted: i32 = 32
    #|    shifted >>= 2
    #|    assert shifted == 8
    #|}
    #|
    #|test "string <= comparison, list comprehension guard, char/string escapes, and bitwise not" {
    #|    let s1: str = "abc"
    #|    let s2: str = "abc"
    #|    assert s1 <= s2
    #|    assert !("abd" <= s2)
    #|
    #|    let src_nums: Vec<i32> = [1, 2, 3, 4, 5]
    #|    let evens = [x * 10 for x in src_nums if x % 2 == 0]
    #|    assert evens.len() == 2
    #|    assert evens[0] == 20
    #|    assert evens[1] == 40
    #|
    #|    let tab_code: i32 = '\t'
    #|    assert tab_code == 9
    #|
    #|    let nul_str: str = "a\0b"
    #|    assert nul_str.len() == 3
    #|    assert nul_str != "a0b"
    #|
    #|    let v: i32 = 5
    #|    assert ~v == -6
    #|}
    #|
    #|test "unsigned literal signedness and float32 precision" {
    #|    let hi64 = 1u64 << 63
    #|    assert hi64 > 0u64
    #|
    #|    let hi32 = 1u32 << 31
    #|    assert hi32 > 0u32
    #|
    #|    let f32_val = 1.0f32 + 1.0e-8f32
    #|    assert f32_val == 1.0f32
    #|}
    #|
    #|test "mixed unsigned comparisons, binary type-hint propagation, and struct size_of alignment" {
    #|    assert 10u32 < 20u64
    #|    assert (10u32 + 5u32) < 20u64
    #|
    #|    let hinted_byte: u8 = 10 + 20
    #|    let expected_byte: u8 = 30
    #|    assert hinted_byte == expected_byte
    #|
    #|    let narrow: u32 = 10u32
    #|    let wide: u64 = 20u64
    #|    assert narrow < wide
    #|
    #|    assert std.mem.size_of<PaddedPair>() == 16u64
    #|}
    #|
    #|test "mut ref parameter write-back and nested forwarding" {
    #|    let mut counter: i32 = 9
    #|    counter += 1
    #|    add_in_place(mut counter, 5)
    #|    assert counter == 15
    #|
    #|    forward_add_in_place(mut counter, 7)
    #|    assert counter == 22
    #|}
    #|
    #|test "plain struct value copy, array repeat copy, and slice to_vec independence" {
    #|    let mut a = PlainBox { x: 1 }
    #|    let mut b = a
    #|    b.x = 99
    #|    assert a.x == 1
    #|    assert b.x == 99
    #|
    #|    let arr = [PlainBox { x: 1 }; 3]
    #|    arr[0].x = 42
    #|    assert arr[0].x == 42
    #|    assert arr[1].x == 1
    #|    assert arr[2].x == 1
    #|
    #|    let mut orig: Vec<i32> = [1, 2]
    #|    let mut cloned = std.slice.to_vec(orig)
    #|    cloned.push(3)
    #|    assert orig.len() == 2
    #|    assert cloned.len() == 3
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
