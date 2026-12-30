///|
fn compare_str_lex(a : String, b : String) -> Int {
  let la = a.length()
  let lb = b.length()
  let n = if la < lb { la } else { lb }
  for i = 0; i < n; i = i + 1 {
    let ca = a[i].to_int()
    let cb = b[i].to_int()
    if ca < cb {
      return -1
    }
    if ca > cb {
      return 1
    }
  }
  if la < lb { -1 } else if la > lb { 1 } else { 0 }
}

///|
/// Convert a Blood module namespace (e.g. "calc.math") to a MoonBit package
/// directory name (e.g. "calc_math"). Empty namespace maps to "root".
pub fn module_dir_name(mod_name : String) -> String {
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
fn is_known_runtime_ns(imp : String) -> Bool {
  imp == "std" ||
  imp == "base" ||
  imp == "web" ||
  imp == "unorm" ||
  imp == "core"
}

///|
fn count_lines(s : String) -> Int {
  let mut lines = 1
  for ch in s {
    if ch == '\n' {
      lines = lines + 1
    }
  }
  lines
}

///|
fn format_cycle(comp : Array[String]) -> String {
  let buf = StringBuilder()
  for i = 0; i < comp.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(" <-> ")
    }
    buf.write_string(comp[i])
  }
  buf.to_string()
}

///|
fn runtime_dep_module_name(runtime_pkg : String) -> String {
  match runtime_pkg.strip_suffix("/runtime") {
    Some(prefix) => prefix.to_owned()
    None => runtime_pkg
  }
}

///|
fn escape_moon_str(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    match ch {
      '\\' => buf.write_string("\\\\")
      '"' => buf.write_string("\\\"")
      _ => buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
fn emit_standalone_moon_mod(
  module_name : String,
  runtime_pkg : String,
  runtime_dep_path : String,
  any_uses_runtime : Bool,
) -> String {
  let buf = StringBuilder()
  buf.write_string("name = \"")
  buf.write_string(escape_moon_str(module_name))
  buf.write_string("\"\n\nversion = \"0.1.0\"\n")
  if any_uses_runtime && runtime_dep_path.length() > 0 {
    let dep_mod = runtime_dep_module_name(runtime_pkg)
    if dep_mod != module_name {
      buf.write_string("\nimport {\n  \"")
      buf.write_string(escape_moon_str(dep_mod))
      buf.write_string("@0.1.0\",\n}\n")
    }
  }
  buf.to_string()
}

///|
fn emit_standalone_moon_work(runtime_dep_path : String) -> String {
  "members = [\n  \".\",\n  \"" + escape_moon_str(runtime_dep_path) + "\",\n]\n"
}

///|
/// Pure end-to-end compilation pipeline:
///   inputs -> sort -> lex/parse -> lower -> dep_graph + Tarjan SCC -> package plan -> emit.
/// Performs zero filesystem or process I/O.
pub fn compile_project(
  inputs : Array[SourceInput],
  options : CompileOptions,
) -> CompileResult {
  // 1. Deterministic input ordering (shuffle-invariant)
  let sorted_inputs : Array[SourceInput] = []
  for inp in inputs {
    sorted_inputs.push(inp)
  }
  sorted_inputs.sort_by(fn(a, b) { compare_str_lex(a.path, b.path) })

  let diagnostics : Array[Diagnostic] = []
  let mut ok_lex = 0
  let mut ok_parse = 0
  let mut total_items = 0
  let mut total_fns = 0
  let mut total_stmts = 0
  let mut total_exprs = 0
  let mut total_parse_errors = 0
  let ext_counts : Map[String, Int] = Map([])
  let parsed_files : Array[(String, @blood.SourceFile)] = []

  // 2. Lex & Parse
  for inp in sorted_inputs {
    let toks = @blood.tokenize(inp.content, dialect=options.dialect)
    let mut has_unknown = false
    for t in toks {
      match t.kind {
        Unknown(tok_txt) => {
          has_unknown = true
          diagnostics.push({
            code: "BM1001",
            severity: Error,
            stage: "lex",
            file: inp.path,
            line: t.span.line,
            col: t.span.col,
            message: "unknown token: " + tok_txt,
          })
        }
        _ => ()
      }
    }
    if !has_unknown {
      ok_lex = ok_lex + 1
    }
    let parsed = @blood.parse(inp.content, dialect=options.dialect)
    parsed_files.push((inp.path, parsed))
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
      total_parse_errors = total_parse_errors + parsed.errors.length()
      for err in parsed.errors {
        diagnostics.push({
          code: "BM1002",
          severity: Error,
          stage: "parse",
          file: inp.path,
          line: err.span.line,
          col: err.span.col,
          message: err.message,
        })
      }
    }
  }

  // 3. Lower to Core IR
  let lowered = @lower.lower_files(parsed_files)
  for lerr in lowered.errors {
    diagnostics.push({
      code: "BM2001",
      severity: Error,
      stage: "lower",
      file: lerr.file,
      line: 1,
      col: 1,
      message: lerr.message,
    })
  }

  // 4. Dependency Graph & Tarjan SCC
  let dep_graph = build_dep_graph(lowered.modules)

  let all_renamed_consts : Map[String, String] = Map([])
  for m in lowered.modules {
    let rc = @moonbit.collect_renamed_consts(m)
    rc.each(fn(k, v) { all_renamed_consts[k] = v })
  }

  let mod_by_name : Map[String, @ir.Module] = Map([])
  for m in lowered.modules {
    mod_by_name[m.name] = m
  }

  let files : Array[EmittedFile] = []
  let plans : Array[PackagePlan] = []
  let module_reports : Array[ModuleReport] = []
  let all_skipped_tests : Array[@moonbit.SkippedTest] = []
  let mut total_gen_lines = 0
  let mut total_gen_chars = 0
  let mut written_modules = 0
  let mut total_emitted_tests = 0
  let mut vfs_files_written = 0
  let mut prod_violations = 0
  let mut any_uses_runtime = false

  match options.compat_mode {
    Generic => {
      // Report cyclic SCCs as explicit errors in generic mode.
      for cyc in dep_graph.cycles {
        diagnostics.push({
          code: "BM2003",
          severity: Error,
          stage: "plan",
          file: "",
          line: 0,
          col: 0,
          message: "cyclic module dependency detected: " + format_cycle(cyc),
        })
      }
      // Detect package directory name collisions (e.g. a.b vs a_b).
      let dir_owner : Map[String, String] = Map([])
      let colliding_dirs : Map[String, Bool] = Map([])
      for m in lowered.modules {
        let dname = module_dir_name(m.name)
        match dir_owner.get(dname) {
          Some(prev) =>
            if prev != m.name {
              colliding_dirs[dname] = true
              diagnostics.push({
                code: "BM2004",
                severity: Error,
                stage: "plan",
                file: "",
                line: 0,
                col: 0,
                message: "package directory collision: modules '" +
                prev +
                "' and '" +
                m.name +
                "' both map to '" +
                dname +
                "'",
              })
            }
          None => dir_owner[dname] = m.name
        }
      }

      for m in lowered.modules {
        let emit_mod = if options.prod_mode { { ..m, tests: [] } } else { m }
        let pkg_imports : Map[String, String] = Map([])
        let dep_pkgs : Array[String] = []
        let dep_seen : Map[String, Bool] = Map([])
        for imp in emit_mod.imports {
          if imp == emit_mod.name {
            continue
          }
          if mod_by_name.contains(imp) {
            let dname = module_dir_name(imp)
            pkg_imports[imp] = "@" + dname
            if !dep_seen.contains(dname) {
              dep_seen[dname] = true
              dep_pkgs.push(options.pkg_prefix + "/" + dname)
            }
          } else if !is_known_runtime_ns(imp) {
            diagnostics.push({
              code: "BM2002",
              severity: Warning,
              stage: "resolve",
              file: "",
              line: 0,
              col: 0,
              message: "unresolved external module import '" +
              imp +
              "' in module '" +
              emit_mod.name +
              "'",
            })
          }
        }
        dep_pkgs.sort()
        let dir_name = module_dir_name(m.name)
        plans.push({
          module_name: m.name,
          dir_name,
          merged_members: [m.name],
          dep_pkgs,
          imports: emit_mod.imports,
        })
        let emitted = @moonbit.emit_module_with_ext_info(
          emit_mod, pkg_imports, all_renamed_consts, lowered.modules,
        )
        let mbt_code = emitted.code
        let lines = count_lines(mbt_code)
        total_gen_lines = total_gen_lines + lines
        total_gen_chars = total_gen_chars + mbt_code.length()
        let should_emit = !colliding_dirs.contains(dir_name) &&
          (
            options.emit_modules.length() == 0 ||
            options.emit_modules.contains(m.name)
          )
        if should_emit {
          let pkg_content = @moonbit.emit_moon_pkg_with_deps_and_runtime(
            emit_mod,
            options.runtime_pkg,
            dep_pkgs,
            emitted.uses_runtime,
          )
          if pkg_content.contains(options.runtime_pkg) {
            any_uses_runtime = true
          }
          files.push({ rel_path: dir_name + "/moon.pkg", content: pkg_content })
          files.push({ rel_path: dir_name + "/module.mbt", content: mbt_code })
          if !options.prod_mode &&
            mbt_code.contains("@runtime.fs_read_text") &&
            options.vfs_entries.length() > 0 {
            files.push({
              rel_path: dir_name + "/vfs_init.mbt",
              content: @moonbit.emit_vfs_init(options.vfs_entries),
            })
            vfs_files_written = vfs_files_written + 1
          }
          if options.prod_mode {
            if emitted.emitted_tests != 0 {
              prod_violations = prod_violations + 1
              diagnostics.push({
                code: "BM3002",
                severity: Error,
                stage: "audit",
                file: dir_name + "/module.mbt",
                line: 0,
                col: 0,
                message: "production mode audit failed: emitted_tests=" +
                emitted.emitted_tests.to_string(),
              })
            }
            if mbt_code.contains("@runtime.fs_read_text") ||
              mbt_code.contains("@runtime.fs_register_text") {
              prod_violations = prod_violations + 1
              diagnostics.push({
                code: "BM3002",
                severity: Error,
                stage: "audit",
                file: dir_name + "/module.mbt",
                line: 0,
                col: 0,
                message: "production mode audit failed: vfs reference present",
              })
            }
            if mbt_code.contains("\ntest \"") || mbt_code.has_prefix("test \"") {
              prod_violations = prod_violations + 1
              diagnostics.push({
                code: "BM3002",
                severity: Error,
                stage: "audit",
                file: dir_name + "/module.mbt",
                line: 0,
                col: 0,
                message: "production mode audit failed: test block present",
              })
            }
          }
          written_modules = written_modules + 1
          total_emitted_tests = total_emitted_tests + emitted.emitted_tests
          for sk in emitted.skipped_tests {
            all_skipped_tests.push(sk)
            diagnostics.push({
              code: "BM3001",
              severity: Warning,
              stage: "emit",
              file: dir_name + "/module.mbt",
              line: 0,
              col: 0,
              message: "skipped test '" +
              sk.name +
              "' (" +
              sk.reason +
              ")",
            })
          }
        }
        module_reports.push({
          name: m.name,
          dir_name,
          structs: m.structs.length(),
          enums: m.enums.length(),
          fns: m.functions.length(),
          tests: m.tests.length(),
          emitted_tests: emitted.emitted_tests,
          skipped_tests: emitted.skipped_tests.length(),
          gen_lines: lines,
          imports: emit_mod.imports,
        })
      }
      if options.emit_moon_mod {
        files.push({
          rel_path: "moon.mod",
          content: emit_standalone_moon_mod(
            options.module_name,
            options.runtime_pkg,
            options.runtime_dep_path,
            any_uses_runtime,
          ),
        })
        let dep_mod = runtime_dep_module_name(options.runtime_pkg)
        if any_uses_runtime &&
          options.runtime_dep_path.length() > 0 &&
          dep_mod != options.module_name {
          files.push({
            rel_path: "moon.work",
            content: emit_standalone_moon_work(options.runtime_dep_path),
          })
        }
      }
    }
    BloodBrowserJs => {
      // Explicit blood-browser JS engine compatibility mode (byte-identical to Stage 4C / heme).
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
      let hoisted_js_tests : Array[@ir.TestDef] = []
      let hoisted_exports : Map[String, Map[String, Bool]] = Map([])
      if !options.prod_mode && mod_by_name.contains("js") {
        for m in lowered.modules {
          if m.name == "js" || m.name == "js.sym" || m.name == "js.wasm" {
            continue
          }
          let mod_types : Map[String, Bool] = Map([])
          let mod_vals : Map[String, Bool] = Map([])
          collect_module_names(m, mod_types, mod_vals)
          if m.name == "js.parse" {
            match mod_by_name.get("js.ast") {
              Some(ast_m) => collect_module_names(ast_m, mod_types, mod_vals)
              None => ()
            }
          }
          let used_vals : Map[String, Bool] = Map([])
          for t in m.tests {
            if t.params.length() == 0 && @moonbit.test_uses_root_js(t) {
              hoisted_js_tests.push(
                qualify_test_for_mod(t, m.name, mod_types, mod_vals, used_vals),
              )
            }
          }
          if used_vals.length() > 0 {
            hoisted_exports[m.name] = used_vals
          }
        }
      }

      for m in lowered.modules {
        let merged_members : Array[String] = [m.name]
        let base_emit_mod = if m.name == "js.parse" {
          let merged_parse = match mod_by_name.get("js.ast") {
            Some(ast_m) => {
              merged_members.push("js.ast")
              merge_ir_modules("js.parse", [ast_m, m])
            }
            None => m
          }
          if mod_by_name.contains("js") {
            let kept_tests : Array[@ir.TestDef] = []
            for t in merged_parse.tests {
              if !(t.params.length() == 0 && @moonbit.test_uses_root_js(t)) {
                kept_tests.push(t)
              }
            }
            let exported_fns = match hoisted_exports.get("js.parse") {
              Some(used_vals) =>
                merged_parse.functions.map(fn(f) {
                  if f.receiver == None && used_vals.contains(f.name) {
                    { ..f, is_pub: true }
                  } else {
                    f
                  }
                })
              None => merged_parse.functions
            }
            let exported_consts = match hoisted_exports.get("js.parse") {
              Some(used_vals) =>
                merged_parse.consts.map(fn(c) {
                  if used_vals.contains(c.name) {
                    { ..c, is_pub: true }
                  } else {
                    c
                  }
                })
              None => merged_parse.consts
            }
            {
              ..merged_parse,
              functions: exported_fns,
              consts: exported_consts,
              tests: kept_tests,
            }
          } else {
            merged_parse
          }
        } else if m.name == "js" {
          let js_types : Map[String, Bool] = Map([])
          let js_vals : Map[String, Bool] = Map([])
          collect_module_names(m, js_types, js_vals)
          let scc : Array[@ir.Module] = [m]
          match mod_by_name.get("js.sym") {
            Some(sm) => {
              merged_members.push("js.sym")
              let sym_tmap : Map[String, String] = Map([])
              let sym_vmap : Map[String, String] = Map([])
              for s in sm.structs {
                if js_types.contains(s.name) {
                  sym_tmap[s.name] = "Sym_" + s.name
                }
              }
              for e in sm.enums {
                if js_types.contains(e.name) {
                  sym_tmap[e.name] = "Sym_" + e.name
                }
              }
              for e in sm.errors {
                if js_types.contains(e.name) {
                  sym_tmap[e.name] = "Sym_" + e.name
                }
              }
              for ta in sm.type_aliases {
                if js_types.contains(ta.name) {
                  sym_tmap[ta.name] = "Sym_" + ta.name
                }
              }
              for c in sm.consts {
                sym_vmap[c.name] = "sym_" + c.name
              }
              for f in sm.functions {
                if f.receiver == None {
                  sym_vmap[f.name] = "sym_" + f.name
                }
              }
              let rsm = rename_ir_module(sm, sym_tmap, sym_vmap)
              collect_module_names(rsm, js_types, js_vals)
              scc.push(rsm)
            }
            None => ()
          }
          match mod_by_name.get("js.wasm") {
            Some(wm) => {
              merged_members.push("js.wasm")
              let wasm_tmap : Map[String, String] = Map([])
              let wasm_vmap : Map[String, String] = Map([])
              for s in wm.structs {
                if js_types.contains(s.name) {
                  wasm_tmap[s.name] = "Wasm_" + s.name
                }
              }
              for e in wm.enums {
                if js_types.contains(e.name) {
                  wasm_tmap[e.name] = "Wasm_" + e.name
                }
              }
              for e in wm.errors {
                if js_types.contains(e.name) {
                  wasm_tmap[e.name] = "Wasm_" + e.name
                }
              }
              for ta in wm.type_aliases {
                if js_types.contains(ta.name) {
                  wasm_tmap[ta.name] = "Wasm_" + ta.name
                }
              }
              for c in wm.consts {
                if js_vals.contains(c.name) {
                  wasm_vmap[c.name] = "wasm_" + c.name
                }
              }
              for f in wm.functions {
                if f.receiver == None && js_vals.contains(f.name) {
                  wasm_vmap[f.name] = "wasm_" + f.name
                }
              }
              scc.push(rename_ir_module(wm, wasm_tmap, wasm_vmap))
            }
            None => ()
          }
          let merged_js = merge_ir_modules("js", scc)
          if hoisted_js_tests.length() > 0 {
            let all_js_tests : Array[@ir.TestDef] = []
            for t in merged_js.tests {
              all_js_tests.push(t)
            }
            for t in hoisted_js_tests {
              all_js_tests.push(t)
            }
            { ..merged_js, tests: all_js_tests }
          } else {
            merged_js
          }
        } else {
          m
        }
        let emit_mod = if options.prod_mode {
          { ..base_emit_mod, tests: [] }
        } else {
          base_emit_mod
        }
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
        for imp in emit_mod.imports {
          if sibling_pkgs.contains(imp) && imp != emit_mod.name {
            let dname = if imp == "js.ast" {
              "js_parse"
            } else {
              module_dir_name(imp)
            }
            pkg_imports[imp] = "@" + dname
            if !dep_seen.contains(dname) {
              dep_seen[dname] = true
              dep_pkgs.push(options.pkg_prefix + "/" + dname)
            }
          }
        }
        let dir_name = module_dir_name(m.name)
        plans.push({
          module_name: m.name,
          dir_name,
          merged_members,
          dep_pkgs,
          imports: emit_mod.imports,
        })
        let emitted = @moonbit.emit_module_with_ext_info(
          emit_mod, pkg_imports, all_renamed_consts, lowered.modules,
        )
        let mbt_code = emitted.code
        let lines = count_lines(mbt_code)
        total_gen_lines = total_gen_lines + lines
        total_gen_chars = total_gen_chars + mbt_code.length()
        let should_emit = options.emit_modules.length() == 0 ||
          options.emit_modules.contains(m.name)
        if should_emit {
          files.push({
            rel_path: dir_name + "/moon.pkg",
            content: @moonbit.emit_moon_pkg_with_deps_and_runtime(
              emit_mod,
              options.runtime_pkg,
              dep_pkgs,
              emitted.uses_runtime,
            ),
          })
          files.push({ rel_path: dir_name + "/module.mbt", content: mbt_code })
          if !options.prod_mode &&
            mbt_code.contains("@runtime.fs_read_text") &&
            options.vfs_entries.length() > 0 {
            files.push({
              rel_path: dir_name + "/vfs_init.mbt",
              content: @moonbit.emit_vfs_init(options.vfs_entries),
            })
            vfs_files_written = vfs_files_written + 1
          }
          if options.prod_mode {
            if emitted.emitted_tests != 0 {
              prod_violations = prod_violations + 1
              diagnostics.push({
                code: "BM3002",
                severity: Error,
                stage: "audit",
                file: dir_name + "/module.mbt",
                line: 0,
                col: 0,
                message: "module=" + m.name + " reason=emitted_tests=" + emitted.emitted_tests.to_string(),
              })
            }
            if mbt_code.contains("@runtime.fs_read_text") ||
              mbt_code.contains("@runtime.fs_register_text") {
              prod_violations = prod_violations + 1
              diagnostics.push({
                code: "BM3002",
                severity: Error,
                stage: "audit",
                file: dir_name + "/module.mbt",
                line: 0,
                col: 0,
                message: "module=" + m.name + " reason=vfs_reference_present",
              })
            }
            if mbt_code.contains("\ntest \"") || mbt_code.has_prefix("test \"") {
              prod_violations = prod_violations + 1
              diagnostics.push({
                code: "BM3002",
                severity: Error,
                stage: "audit",
                file: dir_name + "/module.mbt",
                line: 0,
                col: 0,
                message: "module=" + m.name + " reason=test_block_present",
              })
            }
          }
          written_modules = written_modules + 1
          total_emitted_tests = total_emitted_tests + emitted.emitted_tests
          for sk in emitted.skipped_tests {
            all_skipped_tests.push(sk)
          }
        }
        module_reports.push({
          name: m.name,
          dir_name,
          structs: m.structs.length(),
          enums: m.enums.length(),
          fns: m.functions.length(),
          tests: m.tests.length(),
          emitted_tests: emitted.emitted_tests,
          skipped_tests: emitted.skipped_tests.length(),
          gen_lines: lines,
          imports: emit_mod.imports,
        })
      }
    }
  }

  files.sort_by(fn(a, b) { compare_str_lex(a.rel_path, b.rel_path) })
  {
    files,
    diagnostics,
    dep_graph,
    plans,
    module_reports,
    skipped_tests: all_skipped_tests,
    stats: {
      files_count: sorted_inputs.length(),
      lex_ok: ok_lex,
      parse_ok: ok_parse,
      total_items,
      total_fns,
      total_stmts,
      total_exprs,
      parse_errors: total_parse_errors,
      external_refs_count: ext_counts.length(),
      lower_stats: lowered.stats,
      lower_errors: lowered.errors.length(),
      total_gen_lines,
      total_gen_chars,
      written_modules,
      emitted_tests: total_emitted_tests,
      skipped_tests: all_skipped_tests.length(),
      vfs_files_written,
      prod_violations,
    },
  }
}
