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
extern "js" fn js_write_file(path : String, content : String) -> Unit =
  #| (p, c) => {
  #|   const fs = globalThis.process.getBuiltinModule("node:fs");
  #|   const path = globalThis.process.getBuiltinModule("node:path");
  #|   fs.mkdirSync(path.dirname(p), { recursive: true });
  #|   fs.writeFileSync(p, c, "utf8");
  #| }

///|
extern "js" fn js_exit(code : Int32) -> Unit =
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
fn split_csv(s : String) -> Array[String] {
  let out : Array[String] = []
  if s.length() == 0 {
    return out
  }
  let buf = StringBuilder()
  for ch in s {
    if ch == ',' {
      let item = buf.to_string()
      if item.length() > 0 {
        out.push(item)
      }
      buf.reset()
    } else if ch != ' ' {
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
fn rel_vfs_path(
  path : String,
  vfs_root : String,
  corpus_dir : String,
) -> String {
  if vfs_root.length() > 0 {
    let prefix = if vfs_root.has_suffix("/") {
      vfs_root
    } else {
      vfs_root + "/"
    }
    match path.strip_prefix(prefix) {
      Some(rest) => return rest.to_owned()
      None => ()
    }
  }
  match path.find("/pkg/") {
    Some(idx) =>
      return path.clamped_view(start=idx + 1, end=path.length()).to_owned()
    None => ()
  }
  let dir_prefix = if corpus_dir.has_suffix("/") {
    corpus_dir
  } else {
    corpus_dir + "/"
  }
  match path.strip_prefix(dir_prefix) {
    Some(rest) => rest.to_owned()
    None => path
  }
}

///|
fn is_valid_runtime_pkg_path(s : String) -> Bool {
  if s.length() == 0 ||
    s.has_prefix("/") ||
    s.has_suffix("/") ||
    s.contains("//") {
    return false
  }
  if !(s == "runtime" || s.has_suffix("/runtime")) {
    return false
  }
  for ch in s {
    let cp = ch.to_int()
    let ok = (cp >= 'a'.to_int() && cp <= 'z'.to_int()) ||
      (cp >= 'A'.to_int() && cp <= 'Z'.to_int()) ||
      (cp >= '0'.to_int() && cp <= '9'.to_int()) ||
      ch == '_' ||
      ch == '-' ||
      ch == '/'
    if !ok {
      return false
    }
  }
  true
}

///|
fn parse_nonneg_int(s : String) -> Int32? {
  if s.length() == 0 {
    return None
  }
  let mut acc = 0
  for ch in s {
    let cp = ch.to_int()
    if cp < '0'.to_int() || cp > '9'.to_int() {
      return None
    }
    acc = acc * 10 + (cp - '0'.to_int())
  }
  Some(acc)
}

///|
fn join_csv(items : Array[String]) -> String {
  let buf = StringBuilder()
  for i = 0; i < items.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    buf.write_string(items[i])
  }
  buf.to_string()
}

///|
fn main {
  let dir = js_env("BMOON_CORPUS_DIR")
  if dir.length() == 0 {
    println("BMOON_CORPUS_DIR is not set")
    js_exit(2)
    return
  }
  let out_dir = js_env("BMOON_OUT_DIR")
  let pkg_prefix_env = js_env("BMOON_PKG_PREFIX")
  let pkg_prefix = if pkg_prefix_env.length() > 0 {
    pkg_prefix_env
  } else {
    "f4ah6o/bmoon/" + out_dir
  }
  let runtime_pkg_env = js_env("BMOON_RUNTIME_PKG").trim().to_owned()
  let runtime_pkg = if runtime_pkg_env.length() > 0 {
    if !is_valid_runtime_pkg_path(runtime_pkg_env) {
      println(
        "BMOON_RUNTIME_PKG invalid (must use [A-Za-z0-9_/-], no empty segments, and end with /runtime or equal runtime): \{runtime_pkg_env}",
      )
      js_exit(2)
      return
    }
    runtime_pkg_env
  } else {
    "f4ah6o/bmoon/runtime"
  }
  let prod_mode = js_env("BMOON_PROD_MODE") == "1"
  let vfs_root = js_env("BMOON_VFS_ROOT")
  let emit_filter = split_csv(js_env("BMOON_EMIT_MODULES"))
  let compat_env = js_env("BMOON_COMPAT_MODE")
  // tools/corpus_check is the explicit blood-browser compatibility entrypoint
  // unless BMOON_COMPAT_MODE=generic is specified.
  let compat_mode : @pipeline.CompatMode = if compat_env == "generic" {
    Generic
  } else {
    BloodBrowserJs
  }

  let file_paths = split_lines(js_list_blood_files(dir))
  let inputs : Array[@pipeline.SourceInput] = []
  let src_by_path : Map[String, String] = Map([])
  let vfs_entries : Array[(String, String)] = []
  for path in file_paths {
    let src = js_read_file(path)
    inputs.push({ path, content: src, })
    src_by_path[path] = src
    if !prod_mode {
      vfs_entries.push((rel_vfs_path(path, vfs_root, dir), src))
    }
  }

  let res = @pipeline.compile_project(inputs, {
    dialect: @blood.BloodDialect::latest(),
    compat_mode,
    prod_mode,
    module_name: pkg_prefix,
    pkg_prefix,
    runtime_pkg,
    runtime_dep_path: "",
    emit_modules: emit_filter,
    emit_moon_mod: false,
    vfs_entries,
  })

  let mut printed_errors = 0
  for d in res.diagnostics {
    if d.stage == "parse" && printed_errors < 60 {
      let line_text = match src_by_path.get(d.file) {
        Some(src) => {
          let lines = split_lines_raw(src)
          if d.line >= 1 && d.line <= lines.length() {
            lines[d.line - 1]
          } else {
            ""
          }
        }
        None => ""
      }
      println(
        "PARSE_ERR \{d.file}:\{d.line}:\{d.col}: \{d.message} | \{line_text}",
      )
      printed_errors = printed_errors + 1
    }
  }

  let st = res.stats
  let ls = st.lower_stats
  println(
    "CORPUS_SUMMARY files=\{st.files_count} lex_ok=\{st.lex_ok}/\{st.files_count} parse_ok=\{st.parse_ok}/\{st.files_count} items=\{st.total_items} fns=\{st.total_fns} stmts=\{st.total_stmts} exprs=\{st.total_exprs} errors=\{st.parse_errors} external_refs=\{st.external_refs_count}",
  )
  println(
    "LOWER_SUMMARY modules=\{ls.modules_count} structs=\{ls.structs_count} enums=\{ls.enums_count} errors_decl=\{ls.errors_decl_count} services=\{ls.services_count} fns=\{ls.fns_count} tests=\{ls.tests_count} defers=\{ls.defers_desugared} interps=\{ls.interps_desugared} mut_lets=\{ls.mut_lets} imm_lets=\{ls.imm_lets} mut_ref_params=\{ls.mut_ref_params} shorthand_resolved=\{ls.shorthand_resolved}/\{ls.shorthand_total} lower_errors=\{st.lower_errors}",
  )

  if out_dir.length() > 0 {
    for f in res.files {
      js_write_file(out_dir + "/" + f.rel_path, f.content)
    }
  }

  for mr in res.module_reports {
    println(
      "MODULE \{mr.name} structs=\{mr.structs} enums=\{mr.enums} fns=\{mr.fns} tests=\{mr.tests} emitted_tests=\{mr.emitted_tests} skipped_tests=\{mr.skipped_tests} gen_lines=\{mr.gen_lines} imports=[\{join_csv(mr.imports)}]",
    )
  }
  let written_modules = if out_dir.length() > 0 {
    st.written_modules
  } else {
    0
  }
  let emitted_tests = if out_dir.length() > 0 { st.emitted_tests } else { 0 }
  let skipped_count = if out_dir.length() > 0 { st.skipped_tests } else { 0 }
  let vfs_files = if out_dir.length() > 0 { st.vfs_files_written } else { 0 }
  let prod_violations = if out_dir.length() > 0 {
    st.prod_violations
  } else {
    0
  }
  if out_dir.length() > 0 {
    for sk in res.skipped_tests {
      println(
        "SKIPPED_TEST module=\{sk.module_name} reason=\{sk.reason} name=\{sk.name}",
      )
    }
    for d in res.diagnostics {
      if d.code == "BM3002" {
        println("PROD_MODE_AUDIT_FAIL \{d.message}")
      }
    }
  }
  println(
    "TEST_AUDIT lowered=\{ls.tests_count} emitted=\{emitted_tests} skipped=\{skipped_count}",
  )
  println(
    "CODEGEN_SUMMARY modules=\{ls.modules_count} lines=\{st.total_gen_lines} chars=\{st.total_gen_chars} written=\{written_modules}",
  )

  let strict = js_env("BMOON_CORPUS_STRICT")
  let mut audit_failed = false
  if prod_mode {
    println(
      "PROD_MODE_AUDIT enabled=1 written_modules=\{written_modules} emitted_tests=\{emitted_tests} vfs_files=\{vfs_files} prod_violations=\{prod_violations}",
    )
    if out_dir.length() > 0 &&
      (emitted_tests != 0 || vfs_files != 0 || prod_violations != 0) {
      audit_failed = true
    }
  } else {
    if out_dir.length() > 0 && emitted_tests + skipped_count != ls.tests_count {
      println(
        "TEST_AUDIT_FAIL accounted=\{emitted_tests + skipped_count} != lowered=\{ls.tests_count}",
      )
      audit_failed = true
    }
    match parse_nonneg_int(js_env("BMOON_MAX_SKIPPED_TESTS")) {
      Some(max_skip) =>
        if skipped_count > max_skip {
          println(
            "TEST_AUDIT_FAIL skipped=\{skipped_count} > max_skipped=\{max_skip}",
          )
          audit_failed = true
        }
      None => ()
    }
    match parse_nonneg_int(js_env("BMOON_MIN_EMITTED_TESTS")) {
      Some(min_emit) =>
        if emitted_tests < min_emit {
          println(
            "TEST_AUDIT_FAIL emitted=\{emitted_tests} < min_emitted=\{min_emit}",
          )
          audit_failed = true
        }
      None => ()
    }
  }
  if strict == "1" &&
    (
      st.lex_ok != st.files_count ||
      st.parse_ok != st.files_count ||
      st.lower_errors != 0 ||
      audit_failed
    ) {
    js_exit(1)
  }
}
