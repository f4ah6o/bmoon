///|
extern "js" fn js_env(name : String) -> String =
  #| (name) => (typeof process !== 'undefined' && process.env && process.env[name]) || ""

///|
extern "js" fn js_now_ms() -> Double =
  #| (() => {
  #|   const t0 = process.hrtime.bigint();
  #|   return () => Number(process.hrtime.bigint() - t0) / 1e6;
  #| })()

///|
extern "js" fn js_rss_mib() -> Double =
  #| () => process.memoryUsage().rss / (1024 * 1024)

///|
extern "js" fn js_heap_used_mib() -> Double =
  #| () => process.memoryUsage().heapUsed / (1024 * 1024)

///|
extern "js" fn js_heap_total_mib() -> Double =
  #| () => process.memoryUsage().heapTotal / (1024 * 1024)

///|
extern "js" fn js_external_mib() -> Double =
  #| () => (process.memoryUsage().external || 0) / (1024 * 1024)

///|
extern "js" fn js_array_buffers_mib() -> Double =
  #| () => (process.memoryUsage().arrayBuffers || 0) / (1024 * 1024)

///|
extern "js" fn js_has_gc() -> Bool =
  #| () => typeof globalThis.gc === 'function'

///|
extern "js" fn js_force_gc() -> Unit =
  #| () => { if (typeof globalThis.gc === 'function') globalThis.gc(); }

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
extern "js" fn js_rel_path(base : String, full : String) -> String =
  #| (base, full) => {
  #|   const path = process.getBuiltinModule ? process.getBuiltinModule('node:path') : require('path');
  #|   return path.relative(base, full).split(path.sep).join('/');
  #| }

///|
extern "js" fn js_read_file(path : String) -> String =
  #| (p) => {
  #|   const fs = process.getBuiltinModule ? process.getBuiltinModule('node:fs') : require('fs');
  #|   return fs.readFileSync(p, 'utf8');
  #| }

///|
extern "js" fn js_hash_reset() -> Unit =
  #| () => {
  #|   const crypto = process.getBuiltinModule ? process.getBuiltinModule('node:crypto') : require('crypto');
  #|   globalThis.__bmoon_perf_hash = crypto.createHash('sha256');
  #| }

///|
extern "js" fn js_hash_update(s : String) -> Unit =
  #| (s) => { globalThis.__bmoon_perf_hash.update(s, 'utf8'); }

///|
extern "js" fn js_hash_digest() -> String =
  #| () => globalThis.__bmoon_perf_hash.digest('hex')

///|
extern "js" fn js_utf8_bytes(s : String) -> Int32 =
  #| (s) => Buffer.byteLength(s, 'utf8')

///|
extern "js" fn js_parse_int(s : String, fallback : Int32) -> Int32 =
  #| (s, fb) => { const n = parseInt(s, 10); return Number.isFinite(n) ? n : fb; }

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
fn count_lines(s : String) -> Int32 {
  if s.length() == 0 {
    return 0
  }
  let mut n = 0
  let mut last_nl = false
  for ch in s {
    if ch == '\n' {
      n = n + 1
      last_nl = true
    } else {
      last_nl = false
    }
  }
  if last_nl {
    n
  } else {
    n + 1
  }
}

///|
fn hash_emitted_files(
  files : Array[@pipeline.EmittedFile],
) -> (String, Int32, Int32) {
  js_hash_reset()
  let mut total_bytes = 0
  let mut total_lines = 0
  for f in files {
    js_hash_update(f.rel_path)
    js_hash_update("\u0000")
    js_hash_update(f.content)
    js_hash_update("\u0000")
    total_bytes = total_bytes + js_utf8_bytes(f.content)
    total_lines = total_lines + count_lines(f.content)
  }
  (js_hash_digest(), total_bytes, total_lines)
}

///|
fn double_array_json(arr : Array[Double]) -> String {
  let buf = StringBuilder()
  buf.write_char('[')
  for i = 0; i < arr.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    buf.write_string(arr[i].to_string())
  }
  buf.write_char(']')
  buf.to_string()
}

///|
fn run_stage_profile(
  inputs : Array[@pipeline.SourceInput],
  warmup : Int32,
  iters : Int32,
) -> Unit {
  let dialect = @blood.BloodDialect::latest()
  let lex_ms : Array[Double] = []
  let parse_ms : Array[Double] = []
  let analyze_ms : Array[Double] = []
  let lower_ms : Array[Double] = []
  let emit_ms : Array[Double] = []
  let mut total_tokens = 0
  let mut total_modules = 0

  let total_runs = warmup + iters
  for iter = 0; iter < total_runs; iter = iter + 1 {
    let t0 = js_now_ms()
    let mut tok_cnt = 0
    let tokenized : Array[(String, Array[@blood.Token])] = []
    for inp in inputs {
      let toks = @blood.tokenize(inp.content, dialect~)
      tok_cnt = tok_cnt + toks.length()
      tokenized.push((inp.path, toks))
    }
    let t1 = js_now_ms()
    let parsed_files : Array[(String, @blood.SourceFile)] = []
    for pair in tokenized {
      let sf = @blood.parse_tokens(pair.1)
      parsed_files.push((pair.0, sf))
    }
    let t2 = js_now_ms()
    let mut fn_cnt = 0
    for pf in parsed_files {
      let st = @blood.analyze_file(pf.1)
      fn_cnt = fn_cnt + st.fn_count
    }
    let t3 = js_now_ms()
    let lowered = @lower.lower_files(parsed_files)
    let t4 = js_now_ms()
    let all_renamed : Map[String, String] = Map([])
    for m in lowered.modules {
      let rc = @moonbit.collect_renamed_consts(m)
      rc.each(fn(k, v) { all_renamed[k] = v })
    }
    let mod_by_name : Map[String, Bool] = Map([])
    for m in lowered.modules {
      mod_by_name[m.name] = true
    }
    let mut emitted_chars = 0
    for m in lowered.modules {
      let pkg_imports : Map[String, String] = Map([])
      for imp in m.imports {
        if imp != m.name && mod_by_name.contains(imp) {
          pkg_imports[imp] = "@" + @pipeline.module_dir_name(imp)
        }
      }
      let em = @moonbit.emit_module_with_ext_info(
        m,
        pkg_imports,
        all_renamed,
        lowered.modules,
      )
      emitted_chars = emitted_chars + em.code.length()
    }
    let t5 = js_now_ms()
    if iter == warmup {
      total_tokens = tok_cnt + fn_cnt * 0 + emitted_chars * 0
      total_modules = lowered.modules.length()
    }
    if iter >= warmup {
      lex_ms.push(t1 - t0)
      parse_ms.push(t2 - t1)
      analyze_ms.push(t3 - t2)
      lower_ms.push(t4 - t3)
      emit_ms.push(t5 - t4)
    }
  }

  let buf = StringBuilder()
  buf.write_string("{\"mode\":\"stage_profile\"")
  buf.write_string(",\"warmup\":" + warmup.to_string())
  buf.write_string(",\"iters\":" + iters.to_string())
  buf.write_string(",\"total_tokens\":" + total_tokens.to_string())
  buf.write_string(",\"total_modules\":" + total_modules.to_string())
  buf.write_string(",\"rss_mib\":" + js_rss_mib().to_string())
  buf.write_string(",\"stages\":{")
  buf.write_string("\"lex_ms\":" + double_array_json(lex_ms))
  buf.write_string(",\"parse_ms\":" + double_array_json(parse_ms))
  buf.write_string(",\"analyze_ms\":" + double_array_json(analyze_ms))
  buf.write_string(",\"lower_ms\":" + double_array_json(lower_ms))
  buf.write_string(",\"emit_ms\":" + double_array_json(emit_ms))
  buf.write_string("}}")
  println(buf.to_string())
}

///|
fn main {
  let input_dir = js_env("BMOON_PERF_INPUT")
  let mode = js_env("BMOON_PERF_MODE")
  let compat_env = js_env("BMOON_PERF_COMPAT")
  let raw_warmup = js_parse_int(js_env("BMOON_PERF_WARMUP"), 3)
  let raw_iters = js_parse_int(js_env("BMOON_PERF_ITERS"), 20)
  let warmup = if raw_warmup < 0 { 0 } else { raw_warmup }
  let iters = if raw_iters < 1 { 1 } else { raw_iters }

  if input_dir.length() == 0 {
    println(
      "{\"status\":\"error\",\"message\":\"BMOON_PERF_INPUT is required\"}",
    )
    js_exit(2)
    return
  }

  let file_paths = split_lines(js_list_blood_files(input_dir))
  if file_paths.length() == 0 {
    println("{\"status\":\"error\",\"message\":\"no .blood files found\"}")
    js_exit(2)
    return
  }

  let inputs : Array[@pipeline.SourceInput] = []
  let mut input_bytes = 0
  let mut input_lines = 0
  js_hash_reset()
  for p in file_paths {
    let content = js_read_file(p)
    let rel = js_rel_path(input_dir, p)
    input_bytes = input_bytes + js_utf8_bytes(content)
    input_lines = input_lines + count_lines(content)
    js_hash_update(rel)
    js_hash_update("\u0000")
    js_hash_update(content)
    js_hash_update("\u0000")
    inputs.push({ path: p, content, })
  }
  let input_sha256 = js_hash_digest()

  if mode == "stage_profile" {
    run_stage_profile(inputs, warmup, iters)
    return
  }

  let compat_mode : @pipeline.CompatMode = if compat_env == "blood-browser-js" {
    BloodBrowserJs
  } else {
    Generic
  }
  let opts : @pipeline.CompileOptions = {
    dialect: @blood.BloodDialect::latest(),
    compat_mode,
    prod_mode: false,
    module_name: "bmoon/perf_gen",
    pkg_prefix: "bmoon/perf_gen",
    runtime_pkg: "f4ah6o/bmoon/runtime",
    runtime_dep_path: "",
    emit_modules: [],
    emit_moon_mod: compat_mode == Generic,
    vfs_entries: [],
  }

  for w = 0; w < warmup; w = w + 1 {
    let wr = @pipeline.compile_project(inputs, opts)
    if wr.has_errors() {
      println(
        "{\"status\":\"error\",\"message\":\"compile_project failed during warmup\",\"errors\":" +
        wr.diagnostics.length().to_string() +
        "}",
      )
      js_exit(1)
      return
    }
  }

  let samples_ms : Array[Double] = []
  let mem_before_rss = js_rss_mib()
  let mem_before_heap = js_heap_used_mib()
  let mut peak_rss_mib = mem_before_rss
  let mut peak_heap_used_mib = mem_before_heap
  let mut peak_heap_total_mib = js_heap_total_mib()
  let mut peak_external_mib = js_external_mib()
  let mut peak_array_buffers_mib = js_array_buffers_mib()
  let sweep_iters : Array[Double] = []
  let sweep_rss_mib : Array[Double] = []
  let sweep_heap_used_mib : Array[Double] = []
  let mut first_hash = ""
  let mut deterministic = true
  let mut output_bytes = 0
  let mut output_lines = 0
  let mut emitted_files = 0
  let mut err_count = 0

  for i = 0; i < iters; i = i + 1 {
    let t0 = js_now_ms()
    let res = @pipeline.compile_project(inputs, opts)
    let t1 = js_now_ms()
    samples_ms.push(t1 - t0)
    let cur_rss = js_rss_mib()
    let cur_heap = js_heap_used_mib()
    let cur_heap_total = js_heap_total_mib()
    let cur_ext = js_external_mib()
    let cur_ab = js_array_buffers_mib()
    if cur_rss > peak_rss_mib {
      peak_rss_mib = cur_rss
    }
    if cur_heap > peak_heap_used_mib {
      peak_heap_used_mib = cur_heap
    }
    if cur_heap_total > peak_heap_total_mib {
      peak_heap_total_mib = cur_heap_total
    }
    if cur_ext > peak_external_mib {
      peak_external_mib = cur_ext
    }
    if cur_ab > peak_array_buffers_mib {
      peak_array_buffers_mib = cur_ab
    }
    let iter_num = i + 1
    if iter_num == 1 ||
      iter_num == 5 ||
      iter_num == 10 ||
      iter_num == 20 ||
      iter_num == 50 ||
      iter_num == 100 ||
      iter_num == iters {
      sweep_iters.push(iter_num.to_double())
      sweep_rss_mib.push(cur_rss)
      sweep_heap_used_mib.push(cur_heap)
    }
    if res.has_errors() {
      err_count = err_count + 1
    }
    let (h, ob, ol) = hash_emitted_files(res.files)
    if i == 0 {
      first_hash = h
      output_bytes = ob
      output_lines = ol
      emitted_files = res.files.length()
    } else if h != first_hash {
      deterministic = false
    }
  }
  let post_iters_rss = js_rss_mib()
  let post_iters_heap = js_heap_used_mib()
  let has_gc = js_has_gc()
  let mut post_gc_rss = post_iters_rss
  let mut post_gc_heap = post_iters_heap
  if has_gc {
    js_force_gc()
    post_gc_rss = js_rss_mib()
    post_gc_heap = js_heap_used_mib()
  }

  let status_str = if err_count > 0 { "error" } else { "ok" }
  let buf = StringBuilder()
  buf.write_string(
    "{\"status\":\"" + status_str + "\",\"mode\":\"pipeline_in_memory\"",
  )
  buf.write_string(",\"input_files\":" + inputs.length().to_string())
  buf.write_string(",\"input_lines\":" + input_lines.to_string())
  buf.write_string(",\"input_bytes\":" + input_bytes.to_string())
  buf.write_string(",\"input_sha256\":\"" + input_sha256 + "\"")
  buf.write_string(",\"emitted_files\":" + emitted_files.to_string())
  buf.write_string(",\"output_lines\":" + output_lines.to_string())
  buf.write_string(",\"output_bytes\":" + output_bytes.to_string())
  buf.write_string(",\"output_sha256\":\"" + first_hash + "\"")
  buf.write_string(
    ",\"deterministic\":" + (if deterministic { "true" } else { "false" }),
  )
  buf.write_string(",\"errors\":" + err_count.to_string())
  buf.write_string(",\"warmup\":" + warmup.to_string())
  buf.write_string(",\"iters\":" + iters.to_string())
  buf.write_string(",\"peak_rss_mib\":" + peak_rss_mib.to_string())
  buf.write_string(",\"memory\":{")
  buf.write_string("\"before_rss_mib\":" + mem_before_rss.to_string())
  buf.write_string(",\"before_heap_used_mib\":" + mem_before_heap.to_string())
  buf.write_string(",\"peak_rss_mib\":" + peak_rss_mib.to_string())
  buf.write_string(",\"peak_heap_used_mib\":" + peak_heap_used_mib.to_string())
  buf.write_string(
    ",\"peak_heap_total_mib\":" + peak_heap_total_mib.to_string(),
  )
  buf.write_string(",\"peak_external_mib\":" + peak_external_mib.to_string())
  buf.write_string(
    ",\"peak_array_buffers_mib\":" + peak_array_buffers_mib.to_string(),
  )
  buf.write_string(",\"after_iters_rss_mib\":" + post_iters_rss.to_string())
  buf.write_string(
    ",\"after_iters_heap_used_mib\":" + post_iters_heap.to_string(),
  )
  buf.write_string(",\"gc_exposed\":" + (if has_gc { "true" } else { "false" }))
  buf.write_string(",\"after_gc_rss_mib\":" + post_gc_rss.to_string())
  buf.write_string(",\"after_gc_heap_used_mib\":" + post_gc_heap.to_string())
  buf.write_string(",\"sweep_iters\":" + double_array_json(sweep_iters))
  buf.write_string(",\"sweep_rss_mib\":" + double_array_json(sweep_rss_mib))
  buf.write_string(
    ",\"sweep_heap_used_mib\":" + double_array_json(sweep_heap_used_mib),
  )
  buf.write_string("}")
  buf.write_string(",\"samples_ms\":" + double_array_json(samples_ms))
  buf.write_string("}")
  println(buf.to_string())
  if err_count > 0 {
    js_exit(1)
  }
}
