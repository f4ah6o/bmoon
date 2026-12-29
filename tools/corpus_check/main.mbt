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
fn module_dir_name(mod_name : String) -> String {
  let buf = StringBuilder()
  for ch in mod_name {
    if ch == '.' {
      buf.write_char('_')
    } else {
      buf.write_char(ch)
    }
  }
  let s = buf.to_string()
  if s.length() == 0 { "root" } else { s }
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
fn merge_ir_modules(name : String, mods : Array[@ir.Module]) -> @ir.Module {
  let merged_names : Map[String, Bool] = Map([])
  for m in mods {
    merged_names[m.name] = true
  }
  let structs : Array[@ir.StructDef] = []
  let enums : Array[@ir.EnumDef] = []
  let errors : Array[@ir.ErrorDef] = []
  let services : Array[@ir.ServiceDef] = []
  let traits : Array[@ir.TraitDef] = []
  let impls : Array[@ir.ImplDef] = []
  let consts : Array[@ir.ConstDef] = []
  let consts_seen : Map[String, Bool] = Map([])
  let type_aliases : Array[@ir.TypeAliasDef] = []
  let functions : Array[@ir.Func] = []
  let tests : Array[@ir.TestDef] = []
  let imports : Array[String] = []
  let imports_seen : Map[String, Bool] = Map([])
  for m in mods {
    for x in m.structs {
      structs.push(x)
    }
    for x in m.enums {
      enums.push(x)
    }
    for x in m.errors {
      errors.push(x)
    }
    for x in m.services {
      services.push(x)
    }
    for x in m.traits {
      traits.push(x)
    }
    for x in m.impls {
      impls.push(x)
    }
    for x in m.consts {
      if !consts_seen.contains(x.name) {
        consts_seen[x.name] = true
        consts.push(x)
      }
    }
    for x in m.type_aliases {
      type_aliases.push(x)
    }
    for x in m.functions {
      functions.push(x)
    }
    for x in m.tests {
      tests.push(x)
    }
    for imp in m.imports {
      if !merged_names.contains(imp) && !imports_seen.contains(imp) {
        imports_seen[imp] = true
        imports.push(imp)
      }
    }
  }
  {
    name,
    structs,
    enums,
    errors,
    services,
    traits,
    impls,
    consts,
    type_aliases,
    functions,
    tests,
    imports,
  }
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
  let parsed_files : Array[(String, @blood.SourceFile)] = []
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
    parsed_files.push((path, parsed))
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
  // Stage 2: Lower all parsed files into Core IR
  let lowered = @lower.lower_files(parsed_files)
  let ls = lowered.stats
  println(
    "LOWER_SUMMARY modules=\{ls.modules_count} structs=\{ls.structs_count} enums=\{ls.enums_count} errors_decl=\{ls.errors_decl_count} services=\{ls.services_count} fns=\{ls.fns_count} tests=\{ls.tests_count} defers=\{ls.defers_desugared} interps=\{ls.interps_desugared} mut_lets=\{ls.mut_lets} imm_lets=\{ls.imm_lets} mut_ref_params=\{ls.mut_ref_params} shorthand_resolved=\{ls.shorthand_resolved}/\{ls.shorthand_total} lower_errors=\{lowered.errors.length()}",
  )
  let out_dir = js_env("BMOON_OUT_DIR")
  let emit_filter = split_csv(js_env("BMOON_EMIT_MODULES"))
  let sibling_pkgs : Map[String, Bool] = Map([
    ("js.regexp.data", true),
    ("js.json", true),
    ("js.num", true),
    ("js.big", true),
    ("js.date", true),
    ("js.regexp", true),
    ("js.ast", true),
    ("js.parse", true),
  ])
  let all_renamed_consts : Map[String, String] = Map([])
  for m in lowered.modules {
    let rc = @moonbit.collect_renamed_consts(m)
    rc.each(fn(k, v) { all_renamed_consts[k] = v })
  }
  let mut total_gen_lines = 0
  let mut total_gen_bytes = 0
  let mut written_modules = 0
  let mod_by_name : Map[String, @ir.Module] = Map([])
  for m in lowered.modules {
    mod_by_name[m.name] = m
  }
  for m in lowered.modules {
    let emit_mod = if m.name == "js.parse" {
      match mod_by_name.get("js.ast") {
        Some(ast_m) => merge_ir_modules("js.parse", [ast_m, m])
        None => m
      }
    } else if m.name == "js" {
      let scc : Array[@ir.Module] = []
      match mod_by_name.get("js.sym") {
        Some(sm) => scc.push(sm)
        None => ()
      }
      match mod_by_name.get("js.wasm") {
        Some(wm) => scc.push(wm)
        None => ()
      }
      scc.push(m)
      merge_ir_modules("js", scc)
    } else {
      m
    }
    let imp_buf = StringBuilder()
    let pkg_imports : Map[String, String] = Map([])
    if m.name == "js.parse" {
      pkg_imports["js.ast"] = ""
      pkg_imports["js.parse"] = ""
    } else if m.name == "js" {
      pkg_imports["js"] = ""
      pkg_imports["js.sym"] = ""
      pkg_imports["js.wasm"] = ""
    }
    let dep_pkgs : Array[String] = []
    let dep_seen : Map[String, Bool] = Map([])
    for i = 0; i < emit_mod.imports.length(); i = i + 1 {
      let imp = emit_mod.imports[i]
      if i > 0 {
        imp_buf.write_string(",")
      }
      imp_buf.write_string(imp)
      if sibling_pkgs.contains(imp) && imp != emit_mod.name {
        let dir_name = if imp == "js.ast" {
          "js_parse"
        } else {
          module_dir_name(imp)
        }
        pkg_imports[imp] = "@" + dir_name
        if out_dir.length() > 0 && !dep_seen.contains(dir_name) {
          dep_seen[dir_name] = true
          dep_pkgs.push("f4ah6o/bmoon/" + out_dir + "/" + dir_name)
        }
      }
    }
    let mbt_code = @moonbit.emit_module_with_imports_and_consts(
      emit_mod, pkg_imports, all_renamed_consts,
    )
    let mut lines = 1
    for ch in mbt_code {
      if ch == '\n' {
        lines = lines + 1
      }
    }
    total_gen_lines = total_gen_lines + lines
    total_gen_bytes = total_gen_bytes + mbt_code.length()
    if out_dir.length() > 0 {
      let should_emit = emit_filter.length() == 0 ||
        emit_filter.contains(m.name)
      if should_emit {
        let pkg_dir = out_dir + "/" + module_dir_name(m.name)
        js_write_file(
          pkg_dir + "/moon.pkg",
          @moonbit.emit_moon_pkg_with_deps(
            emit_mod, "f4ah6o/bmoon/runtime", dep_pkgs,
          ),
        )
        js_write_file(pkg_dir + "/module.mbt", mbt_code)
        written_modules = written_modules + 1
      }
    }
    println(
      "MODULE \{m.name} structs=\{m.structs.length()} enums=\{m.enums.length()} fns=\{m.functions.length()} tests=\{m.tests.length()} gen_lines=\{lines} imports=[\{imp_buf.to_string()}]",
    )
  }
  println(
    "CODEGEN_SUMMARY modules=\{lowered.modules.length()} lines=\{total_gen_lines} chars=\{total_gen_bytes} written=\{written_modules}",
  )
  let strict = js_env("BMOON_CORPUS_STRICT")
  if strict == "1" &&
    (
      ok_lex != files.length() ||
      ok_parse != files.length() ||
      lowered.errors.length() != 0
    ) {
    js_exit(1)
  }
}
