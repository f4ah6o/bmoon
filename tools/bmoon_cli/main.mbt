///|
extern "js" fn js_env(name : String) -> String =
  #| (name) => (typeof process !== 'undefined' && process.env && process.env[name]) || ""

///|
extern "js" fn js_list_blood_files(dir : String) -> String =
  #| (dir) => {
  #|   const fs = process.getBuiltinModule ? process.getBuiltinModule('node:fs') : require('fs');
  #|   const path = process.getBuiltinModule ? process.getBuiltinModule('node:path') : require('path');
  #|   const out = [];
  #|   if (!fs.existsSync(dir)) return "";
  #|   const st = fs.statSync(dir);
  #|   if (st.isFile()) {
  #|     if (dir.endsWith('.blood') && path.basename(dir) !== 'package.blood') out.push(dir);
  #|     return out.join('\n');
  #|   }
  #|   function walk(d) {
  #|     const entries = fs.readdirSync(d, { withFileTypes: true }).sort((a, b) => (a.name < b.name ? -1 : a.name > b.name ? 1 : 0));
  #|     for (const e of entries) {
  #|       if (e.name.startsWith('.') || e.name === '_build' || e.name === 'target' || e.name === 'node_modules') continue;
  #|       const full = path.join(d, e.name);
  #|       if (e.isDirectory()) walk(full);
  #|       else if (e.isFile() && e.name.endsWith('.blood') && e.name !== 'package.blood') out.push(full);
  #|     }
  #|   }
  #|   walk(dir);
  #|   return out.join('\n');
  #| }

///|
extern "js" fn js_read_file(path : String) -> String =
  #| (p) => {
  #|   const fs = process.getBuiltinModule ? process.getBuiltinModule('node:fs') : require('fs');
  #|   return fs.readFileSync(p, 'utf8');
  #| }

///|
extern "js" fn js_write_file(p : String, content : String) -> Unit =
  #| (p, content) => {
  #|   const fs = process.getBuiltinModule ? process.getBuiltinModule('node:fs') : require('fs');
  #|   const path = process.getBuiltinModule ? process.getBuiltinModule('node:path') : require('path');
  #|   fs.mkdirSync(path.dirname(p), { recursive: true });
  #|   fs.writeFileSync(p, content, 'utf8');
  #| }

///|
extern "js" fn js_dir_guard_status(dir : String) -> Int32 =
  #| (dir) => {
  #|   const fs = process.getBuiltinModule ? process.getBuiltinModule('node:fs') : require('fs');
  #|   const path = process.getBuiltinModule ? process.getBuiltinModule('node:path') : require('path');
  #|   if (!fs.existsSync(dir)) return 0; // does not exist
  #|   const st = fs.statSync(dir);
  #|   if (!st.isDirectory()) return 3; // exists and is not a directory
  #|   const entries = fs.readdirSync(dir);
  #|   if (entries.length === 0) return 0; // empty dir
  #|   if (fs.existsSync(path.join(dir, '.bmoon-generated'))) return 1; // owned by bmoon
  #|   return 2; // non-empty foreign directory
  #| }

///|
extern "js" fn js_exit(code : Int32) -> Unit =
  #| (code) => { if (typeof process !== 'undefined') process.exit(code); }

///|
fn split_lines(s : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  for ch in s {
    if ch == '\n' {
      let line = buf.to_string()
      if line.length() > 0 {
        out.push(line)
      }
      buf.reset()
    } else if ch != '\r' {
      buf.write_char(ch)
    }
  }
  let tail = buf.to_string()
  if tail.length() > 0 {
    out.push(tail)
  }
  out
}

///|
fn hex_digit(n : Int32) -> Char {
  if n < 10 {
    Int32::unsafe_to_char(48 + n)
  } else {
    Int32::unsafe_to_char(87 + n)
  }
}

///|
fn json_escape(s : String) -> String {
  let buf = StringBuilder()
  buf.write_char('"')
  for ch in s {
    match ch {
      '"' => buf.write_string("\\\"")
      '\\' => buf.write_string("\\\\")
      '\b' => buf.write_string("\\b")
      '\f' => buf.write_string("\\f")
      '\n' => buf.write_string("\\n")
      '\r' => buf.write_string("\\r")
      '\t' => buf.write_string("\\t")
      _ => {
        let cp = ch.to_int()
        if cp < 0x20 {
          buf.write_string("\\u00")
          buf.write_char(hex_digit((cp >> 4) & 0xF))
          buf.write_char(hex_digit(cp & 0xF))
        } else {
          buf.write_char(ch)
        }
      }
    }
  }
  buf.write_char('"')
  buf.to_string()
}

///|
fn severity_str(s : @pipeline.DiagnosticSeverity) -> String {
  match s {
    Error => "error"
    Warning => "warning"
    Info => "info"
  }
}

///|
fn diag_to_json(d : @pipeline.Diagnostic) -> String {
  "{\"code\":" +
  json_escape(d.code) +
  ",\"severity\":" +
  json_escape(severity_str(d.severity)) +
  ",\"stage\":" +
  json_escape(d.stage) +
  ",\"file\":" +
  json_escape(d.file) +
  ",\"line\":" +
  d.line.to_string() +
  ",\"col\":" +
  d.col.to_string() +
  ",\"message\":" +
  json_escape(d.message) +
  "}"
}

///|
fn str_array_to_json(arr : Array[String]) -> String {
  let buf = StringBuilder()
  buf.write_char('[')
  for i = 0; i < arr.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    buf.write_string(json_escape(arr[i]))
  }
  buf.write_char(']')
  buf.to_string()
}

///|
fn split_csv(s : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  for ch in s {
    if ch == ',' {
      let item = buf.to_string().trim().to_owned()
      if item.length() > 0 {
        out.push(item)
      }
      buf.reset()
    } else {
      buf.write_char(ch)
    }
  }
  let tail = buf.to_string().trim().to_owned()
  if tail.length() > 0 {
    out.push(tail)
  }
  out
}

///|
fn is_valid_target(t : String) -> Bool {
  t == "native" || t == "js" || t == "wasm" || t == "wasm-gc"
}

///|
fn build_report_json(
  cmd : String,
  input_dir : String,
  out_dir : String,
  compat_str : String,
  targets : Array[String],
  res : @pipeline.CompileResult,
  extra_diags : Array[@pipeline.Diagnostic],
  status_override : String,
) -> String {
  let all_diags : Array[@pipeline.Diagnostic] = []
  for d in res.diagnostics {
    all_diags.push(d)
  }
  for d in extra_diags {
    all_diags.push(d)
  }
  let mut err_count = 0
  let mut warn_count = 0
  for d in all_diags {
    match d.severity {
      Error => err_count = err_count + 1
      Warning => warn_count = warn_count + 1
      Info => ()
    }
  }
  let status = if status_override.length() > 0 {
    status_override
  } else if err_count > 0 {
    "error"
  } else {
    "ok"
  }
  let buf = StringBuilder()
  buf.write_string("{\"schema_version\":\"1.0.0\"")
  buf.write_string(",\"command\":" + json_escape(cmd))
  buf.write_string(",\"status\":" + json_escape(status))
  buf.write_string(",\"compat_mode\":" + json_escape(compat_str))
  buf.write_string(",\"input\":" + json_escape(input_dir))
  buf.write_string(",\"output\":" + json_escape(out_dir))
  if targets.length() > 0 {
    buf.write_string(",\"targets\":" + str_array_to_json(targets))
  }
  let st = res.stats
  buf.write_string(",\"summary\":{")
  buf.write_string("\"files\":" + st.files_count.to_string())
  buf.write_string(",\"lex_ok\":" + st.lex_ok.to_string())
  buf.write_string(",\"parse_ok\":" + st.parse_ok.to_string())
  buf.write_string(",\"modules\":" + st.lower_stats.modules_count.to_string())
  buf.write_string(",\"functions\":" + st.lower_stats.fns_count.to_string())
  buf.write_string(",\"tests\":" + st.lower_stats.tests_count.to_string())
  buf.write_string(",\"emitted_tests\":" + st.emitted_tests.to_string())
  buf.write_string(",\"skipped_tests\":" + st.skipped_tests.to_string())
  buf.write_string(",\"emitted_files\":" + res.files.length().to_string())
  buf.write_string(",\"cycles\":" + res.dep_graph.cycles.length().to_string())
  buf.write_string(",\"errors\":" + err_count.to_string())
  buf.write_string(",\"warnings\":" + warn_count.to_string())
  buf.write_string("}")
  buf.write_string(",\"modules\":[")
  for i = 0; i < res.module_reports.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    let mr = res.module_reports[i]
    buf.write_string(
      "{\"name\":" +
      json_escape(mr.name) +
      ",\"dir_name\":" +
      json_escape(mr.dir_name) +
      ",\"structs\":" +
      mr.structs.to_string() +
      ",\"enums\":" +
      mr.enums.to_string() +
      ",\"fns\":" +
      mr.fns.to_string() +
      ",\"tests\":" +
      mr.tests.to_string() +
      ",\"emitted_tests\":" +
      mr.emitted_tests.to_string() +
      ",\"skipped_tests\":" +
      mr.skipped_tests.to_string() +
      ",\"gen_lines\":" +
      mr.gen_lines.to_string() +
      ",\"imports\":" +
      str_array_to_json(mr.imports) +
      "}",
    )
  }
  buf.write_string("]")
  buf.write_string(",\"cycles\":[")
  for i = 0; i < res.dep_graph.cycles.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    buf.write_string(str_array_to_json(res.dep_graph.cycles[i]))
  }
  buf.write_string("]")
  buf.write_string(",\"diagnostics\":[")
  for i = 0; i < all_diags.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    buf.write_string(diag_to_json(all_diags[i]))
  }
  buf.write_string("]}")
  buf.to_string()
}

///|
fn print_human_diags(diags : Array[@pipeline.Diagnostic]) -> Unit {
  for d in diags {
    let loc = if d.file.length() > 0 {
      if d.line > 0 {
        " " + d.file + ":" + d.line.to_string() + ":" + d.col.to_string()
      } else {
        " " + d.file
      }
    } else {
      ""
    }
    println(
      "[\{d.code}] \{severity_str(d.severity)}(\{d.stage})\{loc}: \{d.message}",
    )
  }
}

///|
fn main {
  let cmd = js_env("BMOON_CLI_CMD")
  let input_dir = js_env("BMOON_CLI_INPUT")
  let out_dir = js_env("BMOON_CLI_OUT")
  let format = js_env("BMOON_CLI_FORMAT")
  let module_name_env = js_env("BMOON_CLI_MODULE")
  let pkg_prefix_env = js_env("BMOON_CLI_PKG_PREFIX")
  let runtime_pkg_env = js_env("BMOON_CLI_RUNTIME_PKG")
  let runtime_path = js_env("BMOON_CLI_RUNTIME_PATH")
  let compat_env = js_env("BMOON_CLI_COMPAT")
  let prod_mode = js_env("BMOON_CLI_PROD") == "1"
  let force = js_env("BMOON_CLI_FORCE") == "1"
  let targets_env = js_env("BMOON_CLI_TARGETS")
  let targets = split_csv(targets_env)

  let is_json = format == "json"
  if targets_env.length() > 0 {
    if targets.length() == 0 {
      let d : @pipeline.Diagnostic = {
        code: "BM4001",
        severity: Error,
        stage: "cli",
        file: "",
        line: 0,
        col: 0,
        message: "invalid --targets value (expected comma-separated list of native,js,wasm,wasm-gc)",
      }
      if is_json {
        println(
          "{\"schema_version\":\"1.0.0\",\"command\":" +
          json_escape(cmd) +
          ",\"status\":\"error\",\"diagnostics\":[" +
          diag_to_json(d) +
          "]}",
        )
      } else {
        print_human_diags([d])
      }
      js_exit(2)
      return
    }
    for t in targets {
      if !is_valid_target(t) {
        let d : @pipeline.Diagnostic = {
          code: "BM4001",
          severity: Error,
          stage: "cli",
          file: "",
          line: 0,
          col: 0,
          message: "unsupported target '" +
          t +
          "' (expected one of native, js, wasm, wasm-gc)",
        }
        if is_json {
          println(
            "{\"schema_version\":\"1.0.0\",\"command\":" +
            json_escape(cmd) +
            ",\"status\":\"error\",\"diagnostics\":[" +
            diag_to_json(d) +
            "]}",
          )
        } else {
          print_human_diags([d])
        }
        js_exit(2)
        return
      }
    }
  }
  if input_dir.length() == 0 {
    let d : @pipeline.Diagnostic = {
      code: "BM4001",
      severity: Error,
      stage: "cli",
      file: "",
      line: 0,
      col: 0,
      message: "missing input Blood source path",
    }
    if is_json {
      println(
        "{\"schema_version\":\"1.0.0\",\"command\":" +
        json_escape(cmd) +
        ",\"status\":\"error\",\"diagnostics\":[" +
        diag_to_json(d) +
        "]}",
      )
    } else {
      print_human_diags([d])
    }
    js_exit(2)
    return
  }

  let file_paths = split_lines(js_list_blood_files(input_dir))
  if file_paths.length() == 0 {
    let d : @pipeline.Diagnostic = {
      code: "BM4001",
      severity: Error,
      stage: "cli",
      file: input_dir,
      line: 0,
      col: 0,
      message: "no .blood source files found at input path",
    }
    if is_json {
      println(
        "{\"schema_version\":\"1.0.0\",\"command\":" +
        json_escape(cmd) +
        ",\"status\":\"error\",\"diagnostics\":[" +
        diag_to_json(d) +
        "]}",
      )
    } else {
      print_human_diags([d])
    }
    js_exit(2)
    return
  }

  let inputs : Array[@pipeline.SourceInput] = []
  for p in file_paths {
    inputs.push({ path: p, content: js_read_file(p), })
  }

  let compat_mode : @pipeline.CompatMode = if compat_env == "" ||
    compat_env == "generic" {
    Generic
  } else if compat_env == "blood-browser-js" {
    BloodBrowserJs
  } else {
    let d : @pipeline.Diagnostic = {
      code: "BM4001",
      severity: Error,
      stage: "cli",
      file: "",
      line: 0,
      col: 0,
      message: "invalid --compat mode '" +
      compat_env +
      "' (expected 'generic' or 'blood-browser-js')",
    }
    if is_json {
      println(
        "{\"schema_version\":\"1.0.0\",\"command\":" +
        json_escape(cmd) +
        ",\"status\":\"error\",\"diagnostics\":[" +
        diag_to_json(d) +
        "]}",
      )
    } else {
      print_human_diags([d])
    }
    js_exit(2)
    return
  }
  let compat_str = match compat_mode {
    Generic => "generic"
    BloodBrowserJs => "blood-browser-js"
  }
  let module_name = if module_name_env.length() > 0 {
    module_name_env
  } else {
    "bmoon/generated"
  }
  let pkg_prefix = if pkg_prefix_env.length() > 0 {
    pkg_prefix_env
  } else {
    module_name
  }
  let runtime_pkg = if runtime_pkg_env.length() > 0 {
    runtime_pkg_env
  } else {
    "f4ah6o/bmoon/runtime"
  }

  let res = @pipeline.compile_project(inputs, {
    dialect: @blood.BloodDialect::latest(),
    compat_mode,
    prod_mode,
    module_name,
    pkg_prefix,
    runtime_pkg,
    runtime_dep_path: runtime_path,
    emit_modules: [],
    emit_moon_mod: compat_mode == Generic,
    vfs_entries: [],
  })

  if cmd == "transpile" {
    if out_dir.length() == 0 {
      let d : @pipeline.Diagnostic = {
        code: "BM4001",
        severity: Error,
        stage: "cli",
        file: "",
        line: 0,
        col: 0,
        message: "transpile requires --out <dir>",
      }
      if is_json {
        println(
          build_report_json(
            cmd,
            input_dir,
            out_dir,
            compat_str,
            targets,
            res,
            [d],
            "error",
          ),
        )
      } else {
        print_human_diags([d])
      }
      js_exit(2)
      return
    }
    if res.has_errors() {
      if is_json {
        println(
          build_report_json(
            cmd,
            input_dir,
            out_dir,
            compat_str,
            targets,
            res,
            [],
            "error",
          ),
        )
      } else {
        print_human_diags(res.diagnostics)
      }
      js_exit(1)
      return
    }
    let guard_status = js_dir_guard_status(out_dir)
    if guard_status == 3 || (guard_status == 2 && !force) {
      let reason = if guard_status == 3 {
        "output path exists and is not a directory"
      } else {
        "output directory is non-empty and lacks .bmoon-generated marker (pass --force to overwrite)"
      }
      let d : @pipeline.Diagnostic = {
        code: "BM4002",
        severity: Error,
        stage: "cli",
        file: out_dir,
        line: 0,
        col: 0,
        message: reason,
      }
      if is_json {
        println(
          build_report_json(
            cmd,
            input_dir,
            out_dir,
            compat_str,
            targets,
            res,
            [d],
            "error",
          ),
        )
      } else {
        print_human_diags([d])
      }
      js_exit(2)
      return
    }
    for f in res.files {
      js_write_file(out_dir + "/" + f.rel_path, f.content)
    }
    js_write_file(
      out_dir + "/.bmoon-generated",
      "schema=1.0.0\nmodule=" + module_name + "\n",
    )
    if is_json {
      println(
        build_report_json(
          cmd,
          input_dir,
          out_dir,
          compat_str,
          targets,
          res,
          [],
          "ok",
        ),
      )
    } else {
      println(
        "OK transpile: \{res.files.length()} files written to \{out_dir} (modules=\{res.module_reports.length()}, tests=\{res.stats.emitted_tests})",
      )
      print_human_diags(res.diagnostics)
    }
    return
  }

  // check or report
  if is_json {
    println(
      build_report_json(
        cmd,
        input_dir,
        out_dir,
        compat_str,
        targets,
        res,
        [],
        "",
      ),
    )
  } else if res.has_errors() {
    print_human_diags(res.diagnostics)
  } else {
    println(
      "OK \{cmd}: files=\{res.stats.files_count} modules=\{res.module_reports.length()} fns=\{res.stats.lower_stats.fns_count} tests=\{res.stats.emitted_tests} cycles=\{res.dep_graph.cycles.length()}",
    )
    print_human_diags(res.diagnostics)
  }
  if res.has_errors() {
    js_exit(1)
  }
}
