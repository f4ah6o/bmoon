///|
test "generic pipeline resolves multi-package DAG and emits moon.mod" {
  let math_src =
    #|namespace calc.math
    #|
    #|pub fn add(a: i32, b: i32) -> i32 {
    #|  a + b
    #|}
    #|
  let app_src =
    #|namespace calc.app
    #|
    #|pub fn double_add(x: i32, y: i32) -> i32 {
    #|  calc.math.add(x, y) * 2
    #|}
    #|
    #|test "double_add works" {
    #|  assert double_add(3, 4) == 14
    #|}
    #|
  let inputs : Array[@pipeline.SourceInput] = [
    { path: "math/math.blood", content: math_src, },
    { path: "app/app.blood", content: app_src, },
  ]
  let res = @pipeline.compile_project(
    inputs,
    @pipeline.CompileOptions::generic(module_name="acme/calc"),
  )
  assert_eq(res.has_errors(), false)
  assert_eq(res.dep_graph.cycles.length(), 0)
  assert_eq(res.dep_graph.nodes, ["calc.app", "calc.math"])
  assert_eq(res.dep_graph.edges.get("calc.app"), Some(["calc.math"]))
  let mut found_mod = false
  let mut found_app_pkg = false
  let mut found_app_mbt = false
  for f in res.files {
    if f.rel_path == "moon.mod" {
      found_mod = f.content.contains("name = \"acme/calc\"")
    } else if f.rel_path == "calc_app/moon.pkg" {
      found_app_pkg = f.content.contains("\"acme/calc/calc_math\"")
    } else if f.rel_path == "calc_app/module.mbt" {
      found_app_mbt = f.content.contains("@calc_math.add(x, y)")
    }
  }
  assert_eq(found_mod, true)
  assert_eq(found_app_pkg, true)
  assert_eq(found_app_mbt, true)
}

///|
test "generic pipeline does NOT auto-select blood-browser merges for unrelated js project" {
  let ast_src =
    #|namespace js.ast
    #|
    #|pub struct Node {
    #|  id: i32
    #|}
    #|
  let parse_src =
    #|namespace js.parse
    #|
    #|pub fn parse_id(n: js.ast.Node) -> i32 {
    #|  n.id
    #|}
    #|
  let js_src =
    #|namespace js
    #|
    #|pub fn run() -> i32 {
    #|  let n = js.ast.Node { id: 7 }
    #|  js.parse.parse_id(n)
    #|}
    #|
  let inputs : Array[@pipeline.SourceInput] = [
    { path: "ast.blood", content: ast_src, },
    { path: "parse.blood", content: parse_src, },
    { path: "js.blood", content: js_src, },
  ]
  let res = @pipeline.compile_project(
    inputs,
    @pipeline.CompileOptions::generic(module_name="demo/unrelated_js"),
  )
  assert_eq(res.has_errors(), false)
  assert_eq(res.dep_graph.cycles.length(), 0)
  // All 3 packages must be emitted separately without merging js.ast into js.parse
  assert_eq(res.plans.length(), 3)
  let dirs = res.plans.map(fn(p) { p.dir_name })
  assert_eq(dirs, ["js", "js_ast", "js_parse"])
  for p in res.plans {
    assert_eq(p.merged_members.length(), 1)
  }
}

///|
test "generic pipeline is invariant to input order shuffling and module renaming" {
  let s1 =
    #|namespace acme.v1.core.math
    #|
    #|pub fn mul(x: i32, y: i32) -> i32 {
    #|  x * y
    #|}
    #|
  let s2 =
    #|namespace acme.v1.core.math
    #|
    #|pub fn sq(x: i32) -> i32 {
    #|  mul(x, x)
    #|}
    #|
  let s3 =
    #|namespace acme.v1.app
    #|
    #|pub fn run(n: i32) -> i32 {
    #|  acme.v1.core.math.sq(n)
    #|}
    #|
  let a1 : @pipeline.SourceInput = { path: "a/core.blood", content: s1, }
  let a2 : @pipeline.SourceInput = { path: "b/extra.blood", content: s2, }
  let a3 : @pipeline.SourceInput = { path: "c/app.blood", content: s3, }
  let opts = @pipeline.CompileOptions::generic(module_name="acme/demo")
  let r1 = @pipeline.compile_project([a1, a2, a3], opts)
  let r2 = @pipeline.compile_project([a3, a2, a1], opts)
  let r3 = @pipeline.compile_project([a2, a3, a1], opts)
  assert_eq(r1.has_errors(), false)
  assert_eq(r1.files, r2.files)
  assert_eq(r1.files, r3.files)
  // 4-segment namespace resolved cleanly
  assert_eq(r1.dep_graph.edges.get("acme.v1.app"), Some(["acme.v1.core.math"]))
}

///|
test "tarjan SCC detects cyclic module dependencies in generic mode" {
  let a_src =
    #|namespace cyc.a
    #|
    #|pub fn fa(x: i32) -> i32 {
    #|  cyc.b.fb(x)
    #|}
    #|
  let b_src =
    #|namespace cyc.b
    #|
    #|pub fn fb(x: i32) -> i32 {
    #|  cyc.a.fa(x)
    #|}
    #|
  let inputs : Array[@pipeline.SourceInput] = [
    { path: "a.blood", content: a_src, },
    { path: "b.blood", content: b_src, },
  ]
  let res = @pipeline.compile_project(
    inputs,
    @pipeline.CompileOptions::generic(module_name="demo/cyc"),
  )
  assert_eq(res.has_errors(), true)
  assert_eq(res.dep_graph.cycles, [["cyc.a", "cyc.b"]])
  let mut has_bm2003 = false
  for d in res.diagnostics {
    if d.code == "BM2003" {
      has_bm2003 = true
    }
  }
  assert_eq(has_bm2003, true)
}

///|
test "generic pipeline detects package directory name collisions" {
  let one_src =
    #|namespace foo.bar
    #|pub fn a() -> i32 { 1 }
    #|
  let two_src =
    #|namespace foo_bar
    #|pub fn b() -> i32 { 2 }
    #|
  let inputs : Array[@pipeline.SourceInput] = [
    { path: "one.blood", content: one_src, },
    { path: "two.blood", content: two_src, },
  ]
  let res = @pipeline.compile_project(
    inputs,
    @pipeline.CompileOptions::generic(module_name="demo/collide"),
  )
  assert_eq(res.has_errors(), true)
  let mut has_bm2004 = false
  for d in res.diagnostics {
    if d.code == "BM2004" {
      has_bm2004 = true
    }
  }
  assert_eq(has_bm2004, true)
}

///|
test "generic pipeline optimizes in-loop helpers, match-over-if, and non-escaping structs without affecting blood-browser-js mode" {
  let src =
    #|namespace demo.opt
    #|
    #|pub struct Acc {
    #|  a: u64,
    #|  b: u64,
    #|}
    #|
    #|pub enum Step {
    #|  Inc(u64),
    #|  Flip,
    #|}
    #|
    #|fn apply_step(s: Acc, st: Step) -> Acc {
    #|  match st {
    #|    Step.Inc(v) => Acc { a: s.a + v, b: s.b ^ v },
    #|    Step.Flip => Acc { a: s.b, b: s.a },
    #|  }
    #|}
    #|
    #|pub fn run(n: u64) -> u64 {
    #|  let mut s: Acc = Acc { a: 1u64, b: 2u64 }
    #|  let mut i: u64 = 0u64
    #|  while i < n {
    #|    let st: Step = if (i & 1u64) == 0u64 {
    #|      Step.Inc(i + 3u64)
    #|    } else {
    #|      Step.Flip
    #|    }
    #|    let prev: Acc = s
    #|    s = apply_step(prev, st)
    #|    i = i + 1u64
    #|  }
    #|  s.a ^ s.b
    #|}
    #|
  let inputs : Array[@pipeline.SourceInput] = [
    { path: "opt.blood", content: src, },
  ]
  let gen_res = @pipeline.compile_project(
    inputs,
    @pipeline.CompileOptions::generic(module_name="demo/opt"),
  )
  let bb_res = @pipeline.compile_project(inputs, {
    ..@pipeline.CompileOptions::generic(module_name="demo/opt"),
    compat_mode: @pipeline.BloodBrowserJs,
  })
  assert_eq(gen_res.has_errors(), false)
  assert_eq(bb_res.has_errors(), false)
  let mut gen_code = ""
  for f in gen_res.files {
    if f.rel_path == "demo_opt/module.mbt" {
      gen_code = f.content
    }
  }
  let mut bb_code = ""
  for f in bb_res.files {
    if f.rel_path == "demo_opt/module.mbt" {
      bb_code = f.content
    }
  }
  assert_eq(gen_code.length() > 0, true)
  assert_eq(bb_code.length() > 0, true)
  // Generic mode must apply SRA (`__bmoon_sra_s_a`) and inline/fuse inside `run`
  assert_eq(gen_code.contains("__bmoon_sra_s_a"), true)
  // BloodBrowserJs mode must NOT run generic IR optimizations
  assert_eq(bb_code.contains("__bmoon_sra_"), false)
  assert_eq(bb_code.contains("__bmoon_opt_"), false)
  assert_eq(bb_code.contains("apply_step(prev, st)"), true)
}
