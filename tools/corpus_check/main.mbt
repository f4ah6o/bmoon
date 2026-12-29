///|
extern "js" fn js_env(name : String) -> String =
  #| (name) => (globalThis.process && globalThis.process.env && globalThis.process.env[name]) || ""

///|
extern "js" fn js_list_blood_files(dir : String) -> String =
  #| (dir) => {
  #|   const fs = globalThis.process.getBuiltinModule("node:fs");
  #|   const path = globalThis.process.getBuiltinModule("node:path");
  #|   const out = [];
  #|   const walk = (d) => {
  #|     for (const ent of fs.readdirSync(d, { withFileTypes: true })) {
  #|       const full = path.join(d, ent.name);
  #|       if (ent.isDirectory()) walk(full);
  #|       else if (ent.isFile() && ent.name.endsWith(".blood")) out.push(full);
  #|     }
  #|   };
  #|   if (fs.existsSync(dir)) walk(dir);
  #|   out.sort();
  #|   return out.join("\n");
  #| }

///|
extern "js" fn js_read_file(path : String) -> String =
  #| (p) => globalThis.process.getBuiltinModule("node:fs").readFileSync(p, "utf8")

///|
extern "js" fn js_exit(code : Int) -> Unit =
  #| (code) => { if (globalThis.process) globalThis.process.exit(code); }

///|
fn split_lines(s : String) -> Array[String] {
  let out : Array[String] = []
  if s.length() == 0 {
    return out
  }
  let buf = StringBuilder()
  for ch in s {
    if ch == '\n' {
      let line = buf.to_string()
      if line.length() > 0 {
        out.push(line)
      }
      buf.reset()
    } else {
      buf.write_char(ch)
    }
  }
  let last = buf.to_string()
  if last.length() > 0 {
    out.push(last)
  }
  out
}

///|
fn split_lines_raw(s : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  for ch in s {
    if ch == '\n' {
      out.push(buf.to_string())
      buf.reset()
    } else if ch != '\r' {
      buf.write_char(ch)
    }
  }
  out.push(buf.to_string())
  out
}

///|
fn main {
  let dir = js_env("BMOON_CORPUS_DIR")
  if dir.length() == 0 {
    println("BMOON_CORPUS_DIR is not set")
    js_exit(2)
    return
  }
  let files = split_lines(js_list_blood_files(dir))
  let mut ok_lex = 0
  let mut ok_parse = 0
  let mut total_items = 0
  let mut total_fns = 0
  let mut total_stmts = 0
  let mut total_exprs = 0
  let mut total_errors = 0
  let mut printed_errors = 0
  let ext_counts : Map[String, Int] = Map([])
  for path in files {
    let src = js_read_file(path)
    let toks = @blood.tokenize(src)
    let mut has_unknown = false
    for t in toks {
      match t.kind {
        Unknown(_) => has_unknown = true
        _ => ()
      }
    }
    if !has_unknown {
      ok_lex = ok_lex + 1
    }
    let parsed = @blood.parse(src)
    total_items = total_items + parsed.items.length()
    let stats = @blood.analyze_file(parsed)
    total_fns = total_fns + stats.fn_count
    total_stmts = total_stmts + stats.stmt_count
    total_exprs = total_exprs + stats.expr_count
    for r in stats.external_refs {
      match ext_counts.get(r) {
        Some(c) => ext_counts[r] = c + 1
        None => ext_counts[r] = 1
      }
    }
    if parsed.errors.length() == 0 {
      ok_parse = ok_parse + 1
    } else {
      total_errors = total_errors + parsed.errors.length()
      for err in parsed.errors {
        if printed_errors < 60 {
          let lines = split_lines_raw(src)
          let line_text = if err.span.line >= 1 &&
            err.span.line <= lines.length() {
            lines[err.span.line - 1]
          } else {
            ""
          }
          println(
            "PARSE_ERR \{path}:\{err.span.line}:\{err.span.col}: \{err.message} | \{line_text}",
          )
          printed_errors = printed_errors + 1
        }
      }
    }
  }
  println(
    "CORPUS_SUMMARY files=\{files.length()} lex_ok=\{ok_lex}/\{files.length()} parse_ok=\{ok_parse}/\{files.length()} items=\{total_items} fns=\{total_fns} stmts=\{total_stmts} exprs=\{total_exprs} errors=\{total_errors} external_refs=\{ext_counts.length()}",
  )
  let ext_keys : Array[String] = []
  for k, _ in ext_counts {
    ext_keys.push(k)
  }
  ext_keys.sort()
  for k in ext_keys {
    let c = match ext_counts.get(k) {
      Some(v) => v
      None => 0
    }
    println("EXTERNAL_REF \{k} files=\{c}")
  }
  let strict = js_env("BMOON_CORPUS_STRICT")
  if strict == "1" && (ok_lex != files.length() || ok_parse != files.length()) {
    js_exit(1)
  }
}
