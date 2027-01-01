///|
test "emitted arithmetic preserves significant grouping and ignores redundant parentheses" {
  fn emit(expr : String) -> String raise {
    let source = "namespace calc\npub fn value(a: i32, b: i32, c: i32) -> i32 { " +
      expr +
      " }"
    let (code, parse_errors, lower_errors) = @bmoon.transpile_blood_single(
      source,
    )
    assert_eq((parse_errors, lower_errors), (0, 0))
    code
  }
  // At (8, 3, 2), the first expression gives 2, the second grouping gives 10.
  let implicit = emit("a - b * c")
  assert_true(implicit.contains("a - (b * c)"))
  assert_eq(implicit, emit("a - (b * c)"))
  assert_false(implicit == emit("(a - b) * c"))
  assert_eq(emit("a - b - c"), emit("(a - b) - c"))
  assert_false(emit("a - b - c") == emit("a - (b - c)"))
}

///|
test "omitted arguments resolve in the defining package and explicit arguments win" {
  let dep = @blood.parse(
    (
      #|namespace demo.dep
      #|pub const STEP: i32 = 7
      #|pub fn add(n: i32, step: i32 = STEP, extra: i32 = 3) -> i32 {
      #|  n + step + extra
      #|}
    ),
  )
  let app = @blood.parse(
    (
      #|namespace demo.app
      #|pub fn a() -> i32 { demo.dep.add(10) }
      #|pub fn b() -> i32 { demo.dep.add(10, 5) }
      #|pub fn c() -> i32 { demo.dep.add(10, 5, 1) }
    ),
  )
  assert_eq(dep.errors, [])
  assert_eq(app.errors, [])
  let result = @lower.lower_files([("dep.blood", dep), ("app.blood", app)])
  assert_eq(result.errors, [])
  let apps = result.modules.filter(m => m.name == "demo.app")
  assert_eq(apps.length(), 1)
  let code = @moonbit.emit_module_with_ext(
    apps[0],
    Map([("demo", "@parent"), ("demo.dep", "@dep")]),
    Map([]),
    result.modules,
  )
  assert_true(code.contains("@dep.add(10, @dep.STEP, 3)"))
  assert_true(code.contains("@dep.add(10, 5, 3)"))
  assert_true(code.contains("@dep.add(10, 5, 1)"))
  assert_false(code.contains("@parent."))
}

///|
test "package imports account for explicit siblings and runtime requirements independently" {
  let sf = @blood.parse("namespace demo\npub fn id(x: i32) -> i32 { x }")
  assert_eq(sf.errors, [])
  let lowered = @lower.lower_single(sf)
  assert_eq(lowered.errors, [])
  let m = lowered.modules[0]
  let runtime = "org/lib/runtime"
  assert_false(@moonbit.emit_moon_pkg(m, runtime).contains("import {"))
  let sibling = @moonbit.emit_moon_pkg_with_deps(m, runtime, ["org/lib/data"])
  assert_true(sibling.contains("\"org/lib/data\""))
  assert_false(sibling.contains(runtime))
  let forced = @moonbit.emit_moon_pkg_with_deps_and_runtime(
    m,
    runtime,
    [],
    true,
  )
  assert_true(forced.contains("\"org/lib/runtime\""))
  for dep in ["std", "base", "web", "unorm", "core"] {
    let pkg = @moonbit.emit_moon_pkg({ ..m, imports: [dep], }, runtime)
    assert_true(pkg.contains("\"org/lib/runtime\""))
  }
}

///|
test "VFS initialization quotes paths and line separators without changing file contents" {
  let code = @moonbit.emit_vfs_init([
    ("a\"b\\c", "a\r\n\t\u{00}\u{1f} \u{7f}\u{2028}\u{2029}終"),
    ("empty", ""),
  ])
  let escaped =
    #|@runtime.fs_register_text("a\"b\\c", "a\r\n\t\u{00}\u{1f} \u{7f}\u{2028}\u{2029}終")
  assert_true(code.contains(escaped))
  assert_true(code.contains("@runtime.fs_register_text(\"empty\", \"\")"))
}

///|
test "signatures preserve fixed and dynamic arrays, optional callbacks and error effects" {
  let source =
    #|namespace api
    #|pub fn decode(key: [u8; 16], buf: Vec<u8>,
    #|    fallback: Option<fn(i32, str) -> bool fails { Bad }>,
    #|    check: fn(i32) -> bool, pair: (i64, u64)) -> Option<u32> fails { Bad } {
    #|    None
    #|}
  let (code, pe, le) = @bmoon.transpile_blood_single(source)
  assert_eq((pe, le), (0, 0))
  for
    fragment in [
      "key : FixedArray[Byte]", "buf : Array[Byte]", "fallback : ((Int, String) -> Bool raise)?",
      "check : (Int) -> Bool,", "pair : (Int64, UInt64)", ") -> UInt? raise",
    ] {
    assert_true(code.contains(fragment), msg=fragment)
  }
}

///|
test "runtime type aliases map to the types exported by the shim package" {
  let source =
    #|namespace api
    #|pub fn consume(buf: std.bytes.Bytes, text: std.text.Decoded,
    #|    mode: std.enc.Base64, date: std.time.Date, month: std.time.Month,
    #|    number: std.bigint.BigInt, order: std.cmp.Ordering, handle: web.Handle) {}
  let sf = @blood.parse(source)
  assert_eq(sf.errors, [])
  let res = @lower.lower_single(sf)
  assert_eq(res.errors, [])
  let output = @moonbit.emit_module_with_ext_info(
    res.modules[0],
    Map([]),
    Map([]),
    res.modules,
  )
  for
    fragment in [
      "buf : @runtime.BytesBuf", "text : @runtime.Utf8Decoded", "mode : @runtime.Base64Mode",
      "date : @runtime.TimeDate", "month : Byte", "number : BigInt", "order : @runtime.Ordering",
      "handle : @runtime.WebHandle",
    ] {
    assert_true(output.code.contains(fragment), msg=fragment)
  }
}

///|
test "only computed uppercase constants need renamed exports across modules" {
  let source =
    #|namespace lib
    #|pub const A: i32 = -5
    #|pub const Z: i32 = A + 1
    #|pub const small: i32 = A + 2
    #|pub fn read() -> i32 { A + Z + small }
  let sf = @blood.parse(source)
  assert_eq(sf.errors, [])
  let res = @lower.lower_single(sf)
  assert_eq(res.errors, [])
  let m = res.modules[0]
  let renamed = @moonbit.collect_renamed_consts(m)
  assert_eq(renamed, Map([("lib.Z", "c_Z")]))
  let code = @moonbit.emit_module(m)
  assert_true(code.contains("pub const A : Int = -5"))
  assert_true(code.contains("pub let c_Z : Int = (A + 1)"))
  assert_true(code.contains("((A + c_Z) + small)"))
}

///|
test "numeric suffixes keep widths and exponent markers in generated expressions" {
  let source =
    #|namespace values
    #|pub fn max64() -> u64 { 18446744073709551615u64 }
    #|pub fn small() -> i64 { -42i64 }
    #|pub fn max32() -> u32 { 4294967295u32 }
    #|pub fn exp32() -> f32 { 125E-2f32 }
    #|pub fn exp64() -> f64 { 2e3f64 }
    #|pub fn dot() -> f64 { 1.25e-3f64 }
  let (code, pe, le) = @bmoon.transpile_blood_single(source)
  assert_eq((pe, le), (0, 0))
  for
    expr in [
      "18446744073709551615UL", "-42L", "4294967295U\n", "Float::from_double(125.0E-2)",
      "2.0e3", "1.25e-3",
    ] {
    assert_true(code.contains(expr), msg=expr)
  }
}

///|
test "a mutable array is passed directly and move leaves the generated program unchanged" {
  fn emit(param : String, expr : String) -> String raise {
    let source = "namespace values\npub fn increment(mut ns: Vec<i32>) { ns[0] += 1 }\n" +
      "pub fn update(" +
      param +
      "ns: Vec<i32>) -> Vec<i32> {\n" +
      "  increment(mut ns)\n  " +
      expr +
      "ns\n}"
    let (code, pe, le) = @bmoon.transpile_blood_single(source)
    assert_eq((pe, le), (0, 0))
    code
  }
  let code = emit("move ", "move ")
  assert_eq(code, emit("", ""))
  assert_true(code.contains("increment(ns : Array[Int])"))
  assert_true(code.contains("increment(ns)"))
  assert_false(code.contains("Ref["))
}

///|
test "range ends and nested standard calls select the correct generated forms" {
  let sf = @blood.parse(
    (
      #|namespace values
      #|fn ends(n: i32) -> i32 {
      #|  let sum = 0
      #|  for i in 1..n { sum += i }
      #|  for j in 1..=n { sum += j }
      #|  sum
      #|}
      #|pub fn lower_twice(s: str) -> str {
      #|  std.text.repeat(std.text.ascii_lower_str(s), 2)
      #|}
    ),
  )
  assert_eq(sf.errors, [])
  let res = @lower.lower_single(sf)
  assert_eq(res.errors, [])
  let out = @moonbit.emit_module_with_ext_info(
    res.modules[0],
    Map([]),
    Map([]),
    res.modules,
  )
  assert_true(out.uses_runtime)
  assert_true(out.code.contains("for i in 1..<n"))
  assert_true(out.code.contains("for j in 1..=n"))
  assert_true(
    out.code.contains(
      "@runtime.text_repeat_num(@runtime.text_ascii_lower(s), 2)",
    ),
  )
}

///|
test "generic bounds keep the traits used by equality and interpolation" {
  fn emit(params : String) -> String raise {
    let src = "namespace values\npub fn describe<" +
      params +
      ">(a: A, b: B, other: A) -> (B, bool, str) { (b, a == other, \"$a\") }"
    let (code, pe, le) = @bmoon.transpile_blood_single(src)
    assert_eq((pe, le), (0, 0))
    code
  }
  let code = emit("A: Copy + Eq + Show, B: Send + Sync")
  assert_eq(code, emit("A: Eq + Show, B"))
  assert_true(
    code.contains("pub fn[A : Eq + Show, B] describe(a : A, b : B, other : A)"),
  )
  assert_true(code.contains("-> (B, Bool, String)"))
  assert_true(code.contains("a == other"))
  assert_true(code.contains("Show::to_string(a)"))
}

///|
test "an error record preserves its named payload through declaration and raise" {
  let source =
    #|namespace values
    #|pub error Bad { code: i32 }
    #|pub fn require(n: i32) -> i32 fails { Bad } {
    #|  if n < 0 { fail Bad { code: n } }
    #|  n
    #|}
  let (code, pe, le) = @bmoon.transpile_blood_single(source)
  assert_eq((pe, le), (0, 0))
  assert_true(code.contains("pub suberror Bad"))
  assert_true(code.contains("Bad(code~ : Int)"))
  assert_true(code.contains("pub fn require(n : Int) -> Int raise"))
  assert_true(code.contains("raise Bad::Bad(code=n)"))
}

///|
test "only the updated tuple binding is mutable inside conditional branches" {
  let src =
    #|namespace control
    #|pub fn adjust(p: (i32, i32), add: bool) -> (i32, i32) {
    #|    let (total, step) = p
    #|    if add { total += step } else { total -= step }
    #|    (total, step)
    #|}
  let (code, pe, le) = @bmoon.transpile_blood_single(src)
  assert_eq((pe, le), (0, 0))
  assert_true(code.contains("let mut total = "))
  assert_true(code.contains("let step = "))
  assert_false(code.contains("let mut step = "))
  assert_true(code.contains("total += step"))
  assert_true(code.contains("total -= step"))
  assert_true(code.contains("(total, step)"))
}

///|
test "enum patterns distinguish positional and reordered named payloads with rest" {
  let src =
    #|namespace control
    #|pub enum Packet {
    #|    Empty
    #|    Pair(i32, i32)
    #|    Span { lo: i32, hi: i32, tag: i32 }
    #|}
    #|pub fn width(p: Packet) -> i32 {
    #|    match p {
    #|        Packet.Empty => -1
    #|        Packet.Pair(a, b) => b - a
    #|        Packet.Span { hi: finish, lo: start, .. } => finish - start
    #|    }
    #|}
  let (code, pe, le) = @bmoon.transpile_blood_single(src)
  assert_eq((pe, le), (0, 0))
  assert_true(code.contains("Span(lo~ : Int, hi~ : Int, tag~ : Int)"))
  assert_true(code.contains("Packet::Empty => -1"))
  assert_true(code.contains("Packet::Pair(a, b) => (b - a)"))
  assert_true(
    code.contains("Packet::Span(hi=finish, lo=start, ..) => (finish - start)"),
  )
}

///|
test "range alternatives and a typed closure preserve inclusive and strict comparisons" {
  let src =
    #|namespace sample
    #|pub fn in_range(n: i32) -> bool {
    #|    match n { -4..=-2 | 0..3 => true, _ => false }
    #|}
    #|pub fn compare(a: i32, b: i32) -> bool {
    #|    let within = |n: i32, limit: i32| -> bool n < limit
    #|    within(a, b)
    #|}
  let (code, pe, le) = @bmoon.transpile_blood_single(src)
  assert_eq((pe, le), (0, 0))
  assert_true(code.contains("-4..=-2 | 0..<3 => true"))
  assert_true(code.contains("_ => false"))
  assert_true(code.contains("fn(n : Int, limit : Int) -> Bool { (n < limit) }"))
  assert_true(code.contains("within(a, b)"))
}

///|
fn assert_comparison_sequence(
  code : String,
  expressions : Array[String],
) -> Unit raise {
  let mut last = -1
  for expr in expressions {
    let pos = code.find("(" + expr + ")").unwrap_or(-1)
    assert_true(pos > last, msg=expr)
    last = pos
  }
}

///|
test "comparisons widen only the narrower unsigned operand in either position" {
  let source =
    #|namespace comparisons
    #|pub fn widths(a: u8, b: u16, c: u32, d: u64) -> Vec<bool> {
    #|    [a < b, b > a, a <= c, c >= a, a == d, d != a,
    #|     b != c, c == b, b >= d, d <= b, c > d, d < c]
    #|}
  let (code, pe, le) = @bmoon.transpile_blood_single(source)
  assert_eq((pe, le), (0, 0))
  assert_comparison_sequence(code, [
    "@runtime.to_u16(a) < b", "b > @runtime.to_u16(a)", "@runtime.to_u32(a) <= c",
    "c >= @runtime.to_u32(a)", "@runtime.to_u64(a) == d", "d != @runtime.to_u64(a)",
    "@runtime.to_u32(b) != c", "c == @runtime.to_u32(b)", "@runtime.to_u64(b) >= d",
    "d <= @runtime.to_u64(b)", "@runtime.to_u64(c) > d", "d < @runtime.to_u64(c)",
  ])
}

///|
test "string ordering, byte equality and shift counts use their own conversions" {
  let source =
    #|namespace comparisons
    #|pub fn text(a: str, b: str) -> Vec<bool> {
    #|    [a < b, a <= b, a > b, a >= b]
    #|}
    #|pub fn bytes(v: Vec<u8>, s: str) -> Vec<bool> {
    #|    [v == s, s != v, v == b"Ab", b"Ab" != v]
    #|}
    #|pub fn shift(x: u32, n: u8) -> u32 { (x << n) | (x >> 24) }
  let (code, pe, le) = @bmoon.transpile_blood_single(source)
  assert_eq((pe, le), (0, 0))
  assert_comparison_sequence(code, [
    "@runtime.str_lt(a, b)", "@runtime.str_le(a, b)", "@runtime.str_gt(a, b)", "@runtime.str_ge(a, b)",
  ])
  assert_comparison_sequence(code, [
    "v == @runtime.to_byte_array(s)", "@runtime.to_byte_array(s) != v", "v == @runtime.to_byte_array(b\"Ab\")",
    "@runtime.to_byte_array(b\"Ab\") != v",
  ])
  assert_true(
    code.contains("(x << @runtime.to_i32(n)) | (x >> @runtime.to_i32(24))"),
  )
}

///|
test "a short-circuit pattern binding keeps its byte type on the right" {
  let source =
    #|namespace comparisons
    #|pub fn matches(x: Option<u8>, limit: u16) -> bool {
    #|    x is Some(n) && n < limit
    #|}
  let (code, pe, le) = @bmoon.transpile_blood_single(source)
  assert_eq((pe, le), (0, 0))
  assert_true(code.contains("(x is Some(n)) && (@runtime.to_u16(n) < limit)"))
}

///|
test "std.slice.to_vec preserves non-byte fixed array element types" {
  let source =
    #|namespace slices
    #|type Seeds = [u64; 2]
    #|type ByteAlias = u8
    #|const SEEDS: [u64; 2] = [1u64, 2u64]
    #|const BYTES: [u8; 2] = [1u8, 2u8]
    #|pub fn copy_u64() -> Vec<u64> { std.slice.to_vec(SEEDS) }
    #|pub fn copy_alias(s: Seeds) -> Vec<u64> { std.slice.to_vec(s) }
    #|pub fn copy_byte_alias(b: [ByteAlias; 2]) -> Vec<u8> { std.slice.to_vec(b) }
    #|pub fn copy_u8() -> Vec<u8> { std.slice.to_vec(BYTES) }
    #|pub fn copy_vec(v: Vec<u64>) -> Vec<u64> { std.slice.to_vec(v) }
  let (code, pe, le) = @bmoon.transpile_blood_single(source)
  assert_eq((pe, le), (0, 0))
  assert_true(code.contains("Array::from_fixed_array(c_SEEDS)"))
  assert_true(code.contains("Array::from_fixed_array(s)"))
  assert_true(code.contains("@runtime.to_byte_array(b)"))
  assert_true(code.contains("@runtime.to_byte_array(c_BYTES)"))
  assert_true(code.contains("v.copy()"))
}

///|
test "match returning slice literals coerces every arm through a view" {
  let source =
    #|namespace slices
    #|pub fn pick(c: bool) -> [i32] {
    #|  match c { true => [1, 2], false => [3, 4] }
    #|}
  let (code, pe, le) = @bmoon.transpile_blood_single(source)
  assert_eq((pe, le), (0, 0))
  assert_true(code.contains("[1, 2].mut_view()"))
  assert_true(code.contains("[3, 4].mut_view()"))
}

///|
test "catch binding stays catch-all when direct fail mixes with known call errors" {
  let source =
    #|namespace errors
    #|error ErrA { a: i32 }
    #|error ErrB { b: i32 }
    #|fn may_a() fails { ErrA } { fail ErrA { a: 1 } }
    #|pub fn f(flag: bool) -> i32 {
    #|  try { if flag { may_a()? } else { fail ErrB { b: 2 } }; 1 }
    #|  catch { e => { let _ = e; 0 } }
    #|}
  let (code, pe, le) = @bmoon.transpile_blood_single(source)
  assert_eq((pe, le), (0, 0))
  assert_true(code.contains("e => {"))
  assert_false(code.contains("ErrA::ErrA as e"))
}

///|
test "for mut writeback covers field mutations and copy_from_slice owns views" {
  let source =
    #|namespace slices
    #|struct P { x: i32 }
    #|pub fn bump(ps: Vec<P>) -> i32 {
    #|  for mut p in ps { p.x = p.x + 1 }
    #|  ps[0].x
    #|}
    #|pub fn copy_u64(dst: Vec<u64>, src: [u64]) -> Unit {
    #|  std.buf.copy_from_slice<u64>(mut dst, 0u64, src, 0u64, 2u64)
    #|}
    #|pub fn view_mut(b: Vec<u8>) -> [u8] { std.buf.slice_u8_mut(mut b, 0u64, 2u64) }
  let (code, pe, le) = @bmoon.transpile_blood_single(source)
  assert_eq((pe, le), (0, 0))
  assert_true(code.contains("_bmoon_iter[_bmoon_i] = p"))
  assert_true(code.contains("(src).to_owned()"))
  assert_true(code.contains("b.mut_view(start="))
}

///|
test "byte-view equality and slice arguments preserve aliasing across functions, enums and closures" {
  let source =
    #|namespace audit
    #|struct P { x: i32 }
    #|enum E { A }
    #|pub fn eq_u8_str(a: [u8], b: str) -> bool { a == b }
    #|pub fn eq_u8_bytes(a: [u8], b: str) -> bool { a != b }
    #|pub fn bump(xs: [i32]) -> i32 {
    #|  for mut x in xs { x = x + 1 }
    #|  xs[0]
    #|}
    #|pub fn caller_slice() -> i32 {
    #|  let a = [1, 2, 3].to_vec()
    #|  let s: [i32] = a[0..2]
    #|  let _ = bump(s)
    #|  a[0]
    #|}
    #|pub fn E::first(self: E, xs: [i32]) -> i32 { xs[0] }
    #|pub fn enum_call() -> i32 { E::A.first([1, 2]) }
    #|pub fn closure_call() -> i32 {
    #|  let f = |xs: [i32]| -> i32 { xs[0] }
    #|  f([1, 2])
    #|}
    #|pub fn nested(ps: Vec<P>) -> i32 {
    #|  for mut p in ps { if p.x > 0 { p.x = p.x + 1 } }
    #|  ps[0].x
    #|}
  let (code, pe, le) = @bmoon.transpile_blood_single(source)
  assert_eq((pe, le), (0, 0))
  assert_true(code.contains("(@runtime.bytes_eq(a, b))"))
  assert_true(code.contains("(!(@runtime.bytes_eq(a, b)))"))
  assert_true(code.contains("bump__bmoon_view(s)"))
  assert_false(code.contains("to_owned()"))
  assert_true(code.contains("E::A.first([1, 2].mut_view())"))
  assert_true(code.contains("f([1, 2].mut_view())"))
  assert_true(code.contains("_bmoon_iter[_bmoon_i] = p"))
}

///|
test "enum-typed receivers and slice-function values resolve to view signatures" {
  let source =
    #|namespace audit2
    #|enum E { A }
    #|impl E { fn first(self, xs: [i32]) -> i32 { xs[0] } }
    #|pub fn enum_var() -> i32 {
    #|  let e = E::A
    #|  e.first([1, 2])
    #|}
    #|pub fn bump(xs: [i32]) -> i32 { xs[0] }
    #|pub fn apply(f: fn([i32]) -> i32, xs: [i32]) -> i32 { f(xs) }
    #|pub fn use_fp() -> i32 { apply(bump, [1, 2]) }
  let (code, pe, le) = @bmoon.transpile_blood_single(source)
  assert_eq((pe, le), (0, 0))
  assert_true(code.contains("e.first([1, 2].mut_view())"))
  assert_true(code.contains("apply__bmoon_view(bump__bmoon_view, [1, 2].mut_view())"))
}

///|
test "TOML residual patterns: let-else bindings, Option ctors, leading-dot and record variants" {
  let source =
    #|namespace tomlfix
    #|enum Child { Table { id: u64 }, Array { id: u64 } }
    #|enum Selected { Open { child: Child }, Closed }
    #|enum Value { Float { v: f64 }, Table { entries: Vec<Entry> } }
    #|struct Entry { pub key: str, pub value: Value }
    #|enum PathSeg { Key { name: str }, Index { index: i64 } }
    #|enum SeekSeg { Key { name: str, index: i64 }, Index { index: i64 } }
    #|fn find_cnt(xs: Vec<u64>) -> Option<u64> {
    #|  if xs.len > 0 { Option::Some(xs[0]) } else { Option::None }
    #|}
    #|pub fn total(xs: Vec<u64>) -> u64 { find_cnt(xs) ?? 0u64 }
    #|pub fn nested(sel: Selected) -> u64 {
    #|  match sel {
    #|    Selected::Open(child) => match child { Table(t) => t, Array(a) => a },
    #|    Closed => 0u64,
    #|  }
    #|}
    #|pub fn get_float(v: Value, i: u64) -> Option<f64> {
    #|  let .Table(entries) = v else { return Option::None }
    #|  let .Some(i) = Option::Some(i) else { return Option::None }
    #|  if entries[i].value is .Float(n) { Option::Some(n) } else { Option::None }
    #|}
    #|pub fn plan(segs: Vec<PathSeg>) -> Vec<SeekSeg> {
    #|  let out: Vec<SeekSeg> = []
    #|  for seg in segs {
    #|    match seg {
    #|      PathSeg::Key(name) => out.push(SeekSeg::Key { name, index: 0i64 }),
    #|      PathSeg::Index(index) => out.push(.Index { index }),
    #|    }
    #|  }
    #|  out
    #|}
  let (code, pe, le) = @bmoon.transpile_blood_single(source)
  assert_eq((pe, le), (0, 0))
  assert_true(code.contains("match find_cnt(xs)"))
  assert_true(code.contains("Child::Table(id=t)"))
  assert_true(code.contains("Child::Array(id=a)"))
  assert_true(code.contains("Value::Float(v=n)"))
  assert_true(code.contains("SeekSeg::Index(index=index)"))
}

///|
test "coalesce keeps fallible compound expressions and nested patterns use field hints" {
  let source =
    #|namespace p1regression
    #|error Boom
    #|fn boom(flag: bool) -> u64 fails { Boom } {
    #|  if flag { fail Boom {} } else { 7u64 }
    #|}
    #|pub fn coalesce_binary(flag: bool) -> u64 {
    #|  (boom(flag) + 1u64) ?? 0u64
    #|}
    #|enum Inner { A(u64), B }
    #|enum Outer { A(Inner), C }
    #|pub fn f(o: Outer) -> u64 {
    #|  match o {
    #|    .A(.A(n)) => n,
    #|    .A(.B) => 1u64,
    #|    .C => 0u64,
    #|  }
    #|}
    #|pub fn second(xs: [u64]) -> u64 { xs.get(1) ?? 0u64 }
    #|pub fn is_two(xs: [u64]) -> bool {
    #|  xs.get(1) is Some(v) && v == 2u64
    #|}
    #|pub fn at_or(xs: Vec<u64>, i: u64, _g_recv: u64) -> u64 {
    #|  xs.get(i) ?? _g_recv
    #|}
  let (code, pe, le) = @bmoon.transpile_blood_single(source)
  assert_eq((pe, le), (0, 0))
  assert_true(code.contains("try {"))
  assert_true(code.contains("boom(flag) + 1UL"))
  assert_true(code.contains("Outer::A(Inner::A(n))"))
  assert_true(code.contains("Outer::A(Inner::B)"))
  assert_true(code.contains("@runtime.slice_get_opt(xs, @runtime.to_i32(1))"))
  assert_true(code.contains("__bmoon_g_recv"))
}

///|
test "fixed-array get borrows as slice and returns Option" {
  let source =
    #|namespace fixedget
    #|pub fn is_first(xs: [u64; 2]) -> bool {
    #|  xs.get(0) is Some(v) && v == 1u64
    #|}
  let (code, pe, le) = @bmoon.transpile_blood_single(source)
  assert_eq((pe, le), (0, 0))
  assert_true(code.contains("@runtime.slice_get_opt((xs).mut_view(), @runtime.to_i32(0))"))
  assert_false(code.contains("xs[@runtime.to_i32(0)] is Some"))
}
