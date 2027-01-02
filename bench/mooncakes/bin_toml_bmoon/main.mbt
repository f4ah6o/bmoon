///|
/// Benchmark: official Blood pkg/toml (generated, unmodified) — parse each TOML
/// document then normalize the parsed tree to canonical sorted-key JSON.
///|
fn parse_iters() -> Int {
  let args = @env.args()
  if args.length() < 2 {
    return 200
  }
  let s = args[1]
  let mut acc = 0
  let mut ok = s.length() > 0
  for i = 0; i < s.length(); i = i + 1 {
    let c = s.code_unit_at(i).to_int()
    if c >= 48 && c <= 57 {
      acc = acc * 10 + (c - 48)
    } else {
      ok = false
    }
  }
  if ok && acc > 0 { acc } else { 200 }
}

///|
fn fnv1a32(s : String) -> UInt64 {
  let mut h : UInt64 = 2166136261UL
  for i = 0; i < s.length(); i = i + 1 {
    h = (h ^ s.code_unit_at(i).to_int().to_uint64()) * 16777619UL
    h = h & 4294967295UL
  }
  h
}

///|
fn json_escape(v : String) -> String {
  let sb = StringBuilder()
  for ch in v {
    let c = ch.to_int()
    if c == 0x22 {
      sb.write_string("\\\"")
    } else if c == 0x5c {
      sb.write_string("\\\\")
    } else if c == 0x0a {
      sb.write_string("\\n")
    } else if c == 0x09 {
      sb.write_string("\\t")
    } else if c == 0x0d {
      sb.write_string("\\r")
    } else {
      sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
/// UTF-16 code-unit lexicographic order (same as JS Array.prototype.sort default on
/// strings). MoonBit's built-in String::compare is shortlex, which would differ.
fn cmp_code_units(a : String, b : String) -> Int32 {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  for i = 0; i < n; i = i + 1 {
    let x = a.code_unit_at(i).to_int()
    let y = b.code_unit_at(i).to_int()
    if x != y {
      return if x < y { -1 } else { 1 }
    }
  }
  if a.length() < b.length() {
    -1
  } else if a.length() > b.length() {
    1
  } else {
    0
  }
}

///|
/// Canonical sorted-key JSON form over the parsed Blood toml Value tree. The Node.js
/// oracle computes the same canonical string from the TOML source independently.
fn canon(v : @toml.Value) -> String {
  match v {
    Str(v=x) => "\"" + json_escape(x) + "\""
    Int(v=x) => x.to_string()
    Bool(v=x) => if x { "true" } else { "false" }
    Float(v=_) => "__FLOAT_UNSUPPORTED__"
    DateTime(raw=x, kind=_) => "\"" + json_escape(x) + "\""
    Array(items=xs) => {
      let sb = StringBuilder()
      sb.write_char('[')
      for i = 0; i < xs.length(); i = i + 1 {
        if i > 0 {
          sb.write_char(',')
        }
        sb.write_string(canon(xs[i]))
      }
      sb.write_char(']')
      sb.to_string()
    }
    Table(entries=es) => {
      let keys : Array[String] = []
      let vals : Map[String, @toml.Value] = {}
      for e in es {
        keys.push(e.key)
        vals[e.key] = e.value
      }
      keys.sort_by(cmp_code_units)
      let sb = StringBuilder()
      sb.write_char('{')
      for i = 0; i < keys.length(); i = i + 1 {
        if i > 0 {
          sb.write_char(',')
        }
        sb.write_string("\"" + json_escape(keys[i]) + "\":")
        match vals.get(keys[i]) {
          Some(x) => sb.write_string(canon(x))
          None => ()
        }
      }
      sb.write_char('}')
      sb.to_string()
    }
  }
}

///|
fn main {
  let iters = parse_iters()
  let raw = @corpus_toml.toml_cases()
  let n = raw.length()
  let names : Array[String] = []
  let docs : Array[String] = []
  let mut total_bytes = 0
  for i = 0; i < n; i = i + 1 {
    let (name, text) = raw[i]
    names.push(name)
    total_bytes = total_bytes + text.length()
    docs.push(text)
  }

  let first_hash : Array[UInt64] = Array::make(n, 0UL)
  let mut checksum : UInt64 = 14695981039346656037UL

  for iter = 0; iter < iters; iter = iter + 1 {
    for i = 0; i < n; i = i + 1 {
      let value = try @toml.parse(docs[i]) catch { _ => abort("toml parse failed: " + names[i]) } noraise { v => v }
      let norm = canon(value)
      let h = fnv1a32(norm)
      if iter == 0 {
        first_hash[i] = h
      }
      let packed = (i * 1000003).to_uint64() + h
      checksum = (checksum ^ packed) * 1099511628211UL
    }
  }

  for i = 0; i < n; i = i + 1 {
    println("CASE " + names[i] + " NORM_HASH=" + first_hash[i].to_string())
  }
  println(
    "SUMMARY ops=" + (iters * n).to_string() +
    " cases=" + n.to_string() +
    " iters=" + iters.to_string() +
    " input_bytes=" + total_bytes.to_string() +
    " checksum=" + checksum.to_string(),
  )
}
