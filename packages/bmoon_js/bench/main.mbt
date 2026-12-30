///|
/// Native release benchmark runner for `f4ah6o/bmoon_js/engine`.
/// Uses monotonic nanosecond timing, warmup + repeated runs, median/p95 stats,
/// and anti-DCE expected output verification.

///|
extern "C" fn bmoon_bench_monotonic_ns() -> UInt64 = "bmoon_bench_monotonic_ns"

///|
fn json_escape(s : String) -> String {
  let sb = StringBuilder()
  sb.write_char('"')
  for ch in s {
    match ch {
      '"' => sb.write_string("\\\"")
      '\\' => sb.write_string("\\\\")
      '\n' => sb.write_string("\\n")
      '\r' => sb.write_string("\\r")
      '\t' => sb.write_string("\\t")
      _ => {
        let cp = ch.to_int()
        if cp < 0x20 {
          let hex = "0123456789abcdef"
          sb.write_string("\\u00")
          sb.write_char(
            Int::unsafe_to_char(hex.code_unit_at((cp >> 4) & 0xf).to_int()),
          )
          sb.write_char(Int::unsafe_to_char(hex.code_unit_at(cp & 0xf).to_int()))
        } else {
          sb.write_char(ch)
        }
      }
    }
  }
  sb.write_char('"')
  sb.to_string()
}

///|
fn sort_u64(arr : Array[UInt64]) -> Unit {
  let n = arr.length()
  for i = 1; i < n; i = i + 1 {
    let key = arr[i]
    let mut j = i - 1
    while j >= 0 && arr[j] > key {
      arr[j + 1] = arr[j]
      j = j - 1
    }
    arr[j + 1] = key
  }
}

///|
fn ns_to_ms_str(ns : UInt64) -> String {
  let whole_ms = ns / 1000000UL
  let frac_us = (ns % 1000000UL) / 1000UL
  let f = frac_us.to_int()
  let pad = if f < 10 {
    "00"
  } else if f < 100 {
    "0"
  } else {
    ""
  }
  "\{whole_ms}.\{pad}\{f}"
}

///|
fn run_bench(
  name : String,
  warmup : Int,
  runs : Int,
  expected : String,
  work : () -> String,
) -> Bool {
  for _w = 0; _w < warmup; _w = _w + 1 {
    let out = work()
    if out != expected {
      println(
        "{\"engine\":\"bmoon-native\",\"workload\":\{json_escape(name)},\"ok\":false,\"expected\":\{json_escape(expected)},\"actual\":\{json_escape(out)}}",
      )
      return false
    }
  }
  let samples : Array[UInt64] = []
  let mut last_out = ""
  for _r = 0; _r < runs; _r = _r + 1 {
    let t0 = bmoon_bench_monotonic_ns()
    let out = work()
    let t1 = bmoon_bench_monotonic_ns()
    if out != expected {
      println(
        "{\"engine\":\"bmoon-native\",\"workload\":\{json_escape(name)},\"ok\":false,\"expected\":\{json_escape(expected)},\"actual\":\{json_escape(out)}}",
      )
      return false
    }
    last_out = out
    let dt = if t1 >= t0 { t1 - t0 } else { 0UL }
    samples.push(dt)
  }
  sort_u64(samples)
  let n = samples.length()
  let median = samples[n / 2]
  let mut p95_idx = (n * 95 + 99) / 100 - 1
  if p95_idx < 0 {
    p95_idx = 0
  }
  if p95_idx >= n {
    p95_idx = n - 1
  }
  let p95 = samples[p95_idx]
  let min_v = samples[0]
  println(
    "{\"engine\":\"bmoon-native\",\"workload\":\{json_escape(name)},\"warmup\":\{warmup},\"runs\":\{runs},\"median_ms\":\{ns_to_ms_str(median)},\"p95_ms\":\{ns_to_ms_str(p95)},\"min_ms\":\{ns_to_ms_str(min_v)},\"actual\":\{json_escape(last_out)},\"ok\":true}",
  )
  true
}

///|
fn eval_in_fresh_ctx(engine : @engine.Engine, code : String) -> String {
  let ctx = engine.create_context()
  let out = try {
    let v = ctx.eval_and_drain(code, filename="bench.js")
    ctx.to_json_string(v)
  } catch {
    @engine.EngineError(e) => "ERR:" + e.name + ":" + e.message
  }
  ctx.dispose()
  out
}

///|
fn build_parse_heavy_src() -> String {
  let sb = StringBuilder()
  for i = 0; i < 120; i = i + 1 {
    sb.write_string("function f\{i}(x) { return x + \{i + 1}; }\n")
  }
  sb.write_string("f0(1) + f119(1);")
  sb.to_string()
}

///|
fn main {
  let engine = @engine.Engine::new()
  let warmup = 2
  let runs = 7
  let mut all_ok = true

  all_ok = run_bench("engine_new_x100", warmup, runs, "100", fn() {
    let mut cnt = 0
    for _i = 0; _i < 100; _i = _i + 1 {
      let _e = @engine.Engine::new()
      cnt = cnt + 1
    }
    cnt.to_string()
  }) &&
    all_ok

  all_ok = run_bench("context_new_x10", warmup, runs, "10", fn() {
    let mut cnt = 0
    for _i = 0; _i < 10; _i = _i + 1 {
      let c = engine.create_context()
      c.dispose()
      cnt = cnt + 1
    }
    cnt.to_string()
  }) &&
    all_ok

  all_ok = run_bench(
    "first_eval",
    warmup,
    runs,
    "{\"type\":\"number\",\"value\":3}",
    fn() { eval_in_fresh_ctx(engine, "1 + 2") },
  ) &&
    all_ok

  all_ok = run_bench(
    "repeated_eval_x200",
    warmup,
    runs,
    "200:{\"type\":\"number\",\"value\":3}",
    fn() {
      let ctx = engine.create_context()
      let mut last = ""
      let mut ok_count = 0
      for _i = 0; _i < 200; _i = _i + 1 {
        let res = try {
          let v = ctx.eval_and_drain("1 + 2", filename="rep.js")
          ctx.to_json_string(v)
        } catch {
          @engine.EngineError(e) => "ERR:" + e.message
        }
        last = res
        ok_count = ok_count + 1
      }
      ctx.dispose()
      "\{ok_count}:\{last}"
    },
  ) &&
    all_ok

  let parse_src = build_parse_heavy_src()
  all_ok = run_bench(
    "parse_heavy_120fn",
    warmup,
    runs,
    "{\"type\":\"number\",\"value\":123}",
    fn() { eval_in_fresh_ctx(engine, parse_src) },
  ) &&
    all_ok

  let int_loop_src = "let s = 0; for (let i = 0; i < 20000; i++) { s = (s + i) | 0; } s;"
  all_ok = run_bench(
    "int_loop_20k",
    warmup,
    runs,
    "{\"type\":\"number\",\"value\":199990000}",
    fn() { eval_in_fresh_ctx(engine, int_loop_src) },
  ) &&
    all_ok

  let float_loop_src = "let s = 0.0; for (let i = 1; i <= 20000; i++) { s += 1.0 / i; } Math.round(s * 1000000);"
  all_ok = run_bench(
    "float_loop_20k",
    warmup,
    runs,
    "{\"type\":\"number\",\"value\":10480728}",
    fn() { eval_in_fresh_ctx(engine, float_loop_src) },
  ) &&
    all_ok

  let fn_calls_src = "function fib(n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); } fib(18);"
  all_ok = run_bench(
    "fn_calls_fib18",
    warmup,
    runs,
    "{\"type\":\"number\",\"value\":2584}",
    fn() { eval_in_fresh_ctx(engine, fn_calls_src) },
  ) &&
    all_ok

  let closures_src = "function makeAdder(a) { return function(b) { return a + b; }; } let s = 0; for (let i = 0; i < 2000; i++) { const f = makeAdder(i); s += f(1); } s;"
  all_ok = run_bench(
    "closures_2k",
    warmup,
    runs,
    "{\"type\":\"number\",\"value\":2001000}",
    fn() { eval_in_fresh_ctx(engine, closures_src) },
  ) &&
    all_ok

  let obj_array_src = "const arr = []; for (let i = 0; i < 500; i++) arr.push({ k: i, v: i * 2 }); arr.filter(x => (x.k & 1) === 0).map(x => x.v + 1).reduce((a, b) => a + b, 0);"
  all_ok = run_bench(
    "obj_array_500",
    warmup,
    runs,
    "{\"type\":\"number\",\"value\":124750}",
    fn() { eval_in_fresh_ctx(engine, obj_array_src) },
  ) &&
    all_ok

  let json_src = "const obj = { items: [] }; for (let i = 0; i < 50; i++) obj.items.push({ id: i, name: 'item_' + i, ok: (i % 2) === 0 }); let acc = 0; for (let r = 0; r < 5; r++) { const s = JSON.stringify(obj); const p = JSON.parse(s); acc += p.items[49].id; } acc;"
  all_ok = run_bench(
    "json_roundtrip_50x5",
    warmup,
    runs,
    "{\"type\":\"number\",\"value\":245}",
    fn() { eval_in_fresh_ctx(engine, json_src) },
  ) &&
    all_ok

  let regexp_src = "const re = /([a-z]+)=([0-9]+)/g; const line = 'foo=12 bar=34 baz=56 qux=78'; let acc = 0; for (let i = 0; i < 100; i++) { re.lastIndex = 0; let m; while ((m = re.exec(line)) !== null) { acc += Number(m[2]); } } acc;"
  all_ok = run_bench(
    "regexp_match_100",
    warmup,
    runs,
    "{\"type\":\"number\",\"value\":18000}",
    fn() { eval_in_fresh_ctx(engine, regexp_src) },
  ) &&
    all_ok

  let gc_src = "let last = 0; for (let b = 0; b < 25; b++) { const tmp = []; for (let i = 0; i < 200; i++) tmp.push({ a: i, b: 's' + i }); last = tmp.length; } last;"
  all_ok = run_bench(
    "gc_pressure_5k",
    warmup,
    runs,
    "{\"type\":\"number\",\"value\":200}",
    fn() {
      let ctx = engine.create_context()
      let out = try {
        let v = ctx.eval_and_drain(gc_src, filename="gc.js")
        let s = ctx.to_json_string(v)
        ctx.collect_garbage()
        s
      } catch {
        @engine.EngineError(e) => "ERR:" + e.message
      }
      ctx.dispose()
      out
    },
  ) &&
    all_ok

  if !all_ok {
    abort("benchmark verification failed")
  }
}
