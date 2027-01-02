///|
test "tokenize basic function signature" {
  let src = "fn add(a: i32, b: i32) -> i32 { a + b }"
  let toks = @blood.tokenize(src)
  assert_eq(toks[0].kind, Ident("fn"))
  assert_eq(toks[1].kind, Ident("add"))
  assert_eq(toks[2].kind, LParen)
  assert_eq(toks[toks.length() - 1].kind, Eof)
}

///|
test "tokenize blood literals and operators" {
  let src =
    #|let hex: [u8; 16] = b"0123456789abcdef"
    #|let n = 0xff_u8 + 0b1010 + 1.5e-3
    #|let c = '\n'
    #|let s = "val=${foo("bar")}!"
    #|for i in 0..=10 { x <<= 1 }
  let toks = @blood.tokenize(src)
  for t in toks {
    match t.kind {
      Unknown(_) => fail("unexpected unknown token")
      _ => ()
    }
  }
  assert_true(toks.length() > 20)
}

///|
test "parse blood-browser style module with full AST" {
  let src =
    #|namespace js.json
    #|
    #|@inline
    #|priv fn sample(mut out: std.bytes.Bytes, x: u64) -> str
    #|    needs { std.sys.Fs }
    #|    fails { std.sys.IoError }
    #|{
    #|    defer out.clear()
    #|    let v = "x=${x}"
    #|    v
    #|}
    #|
    #|@derive(Eq, Clone)
    #|pub struct Pair<T> {
    #|    a: T,
    #|    b: T,
    #|}
    #|
    #|pub enum Kind {
    #|    Empty,
    #|    Value(i32),
    #|}
    #|
    #|const MAX: u64 = 1024
  let parsed = @blood.parse(src)
  assert_eq(parsed.errors.length(), 0)
  assert_eq(parsed.namespace_path, ["js", "json"])
  assert_eq(parsed.items.length(), 4)
  assert_eq(parsed.items[0].name(), "sample")
  assert_eq(parsed.items[0].vis, Priv)
  assert_eq(parsed.items[1].name(), "Pair")
  assert_eq(parsed.items[1].vis, Pub)
  assert_eq(parsed.items[2].name(), "Kind")
  assert_eq(parsed.items[3].name(), "MAX")
  let stats = @blood.analyze_file(parsed)
  assert_eq(stats.fn_count, 1)
  assert_eq(stats.stmt_count, 3)
  assert_true(stats.external_refs.contains("std.bytes.Bytes"))
  assert_true(stats.external_refs.contains("std.sys.Fs"))
  assert_true(stats.external_refs.contains("std.sys.IoError"))
}

///|
test "parse blood dotted method declarations" {
  let src =
    #|namespace js
    #|pub fn Runtime.eval(mut self, src: str) -> i32 { 0 }
    #|priv fn Vec<T>.push_item<U>(mut self, v: U) { () }
  let parsed = @blood.parse(src)
  assert_eq(parsed.errors.length(), 0)
  assert_eq(parsed.items.length(), 2)
  assert_eq(parsed.items[0].name(), "Runtime.eval")
  assert_eq(parsed.items[1].name(), "Vec.push_item")
}

///|
test "parse blood error and service declarations" {
  let src =
    #|namespace js
    #|pub error Throw { v: Value }
    #|pub service Clock {
    #|    fn now_ns() -> u64
    #|}
  let parsed = @blood.parse(src)
  assert_eq(parsed.errors.length(), 0)
  assert_eq(parsed.items.length(), 2)
  assert_eq(parsed.items[0].name(), "Throw")
  assert_eq(parsed.items[1].name(), "Clock")
}

///|
test "parse blood linear struct declaration" {
  let src =
    #|namespace js
    #|pub linear struct Runtime {
    #|    gc_ns: u64
    #|}
  let parsed = @blood.parse(src)
  assert_eq(parsed.errors.length(), 0)
  assert_eq(parsed.items.length(), 1)
  assert_eq(parsed.items[0].name(), "Runtime")
  assert_eq(parsed.items[0].vis, Pub)
  match parsed.items[0].kind {
    StructItem(s) => {
      assert_true(s.is_linear)
      assert_eq(s.fields.length(), 1)
      assert_eq(s.fields[0].name, "gc_ns")
    }
    _ => fail("expected StructItem")
  }
}

///|
test "parse control flow, match, try-catch, generics, and mut args" {
  let src =
    #|namespace js
    #|pub fn eval(mut vm: Vm, code: [u8]) -> i32 fails { Throw } {
    #|    let mut acc = 0
    #|    for i in 0..code.len() {
    #|        let b = code[i] as i32
    #|        acc += match b {
    #|            0..=9 => b,
    #|            _ => 1,
    #|        }
    #|    }
    #|    let v = Vec<u8>.new()
    #|    try {
    #|        helper(mut vm, move v)?
    #|    } catch {
    #|        Throw { v } => return 0,
    #|    }
    #|    acc
    #|}
  let parsed = @blood.parse(src)
  assert_eq(parsed.errors.length(), 0)
  let stats = @blood.analyze_file(parsed)
  assert_eq(stats.fn_count, 1)
  assert_true(stats.stmt_count >= 5)
  assert_true(stats.expr_count >= 15)
}

///|
test "parse blood dialect extensions: closures, nested generics, bounds, comprehensions, is/catch/assert/fail" {
  let src =
    #|namespace js.ext
    #|
    #|priv fn swap<T: ?Discard>(mut a: T, mut b: T) {
    #|    let tmp = a
    #|    a = b
    #|    b = tmp
    #|}
    #|
    #|priv fn build(strs: Vec<Vec<u32>>, v: view [u8]) -> Vec<u32> fails { Throw } {
    #|    assert strs.any({ x => x.len() > 0 })
    #|    let ys = [x + 1 for x in v if x > 0]
    #|    strs.drain_with { move s => s.clear() }
    #|    strs.sort_by { (a: Vec<u32>, b: Vec<u32>) -> Ordering => std.slice.cmp(a, b) }
    #|    if v is .Empty {
    #|        fail Throw { v: 0 }
    #|    }
    #|    let res = helper() catch { _ => 0 }
    #|    ys
    #|}
    #|
    #|test "seeded" (seed: u64) {
    #|    assert seed >= 0
    #|}
  let parsed = @blood.parse(src)
  assert_eq(parsed.errors.length(), 0)
  assert_eq(parsed.items.length(), 3)
  let stats = @blood.analyze_file(parsed)
  assert_eq(stats.fn_count, 2)
  assert_true(stats.external_refs.contains("std.slice.cmp"))
}

///|
test "tokenize triple-quoted multiline string dedent and escapes" {
  let src =
    #|let a = """
    #|        line1
    #|        eval("ok")
    #|        out.join('\\n')
    #|        """
    #|let b = """single"""
  let toks = @blood.tokenize(src)
  let strings : Array[String] = []
  for t in toks {
    match t.kind {
      StringLit(s) => strings.push(s)
      _ => ()
    }
  }
  assert_eq(strings.length(), 2)
  assert_eq(strings[0], "line1\\neval(\\\"ok\\\")\\nout.join('\\\\n')")
  assert_eq(strings[1], "single")
}

///|
test "tokenize raw identifiers without disturbing raw strings" {
  let src = "priv fn f() needs { std.r#test.Asserts } { let x = r#test }"
  let toks = @blood.tokenize(src)
  let idents : Array[String] = []
  for t in toks {
    match t.kind {
      Ident(n) => idents.push(n)
      _ => ()
    }
  }
  assert_eq(idents.filter(fn(n) { n == "test" }).length(), 2)
  let parsed = @blood.parse(src)
  assert_eq(parsed.errors.length(), 0)
}

///|
test "raw string literals still lex as strings after raw identifiers" {
  let src = "let s = r" + "#\"a b\"#"
  let toks = @blood.tokenize(src)
  let strings : Array[String] = []
  for t in toks {
    match t.kind {
      StringLit(v) => strings.push(v)
      _ => ()
    }
  }
  assert_eq(strings.length(), 1)
  assert_eq(strings[0], "a b")
}
