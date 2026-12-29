///|
/// Cross-target Pure MoonBit differential test runner.
///
/// Executes all cases generated from `tests/differential/corpus.json` through
/// the public `@engine` API and emits one deterministic JSONL line per case.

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
fn error_kind_str(kind : @engine.JsErrorKind) -> String {
  match kind {
    SyntaxError => "SyntaxError"
    ReferenceError => "ReferenceError"
    TypeError => "TypeError"
    RangeError => "RangeError"
    EvalError => "EvalError"
    URIError => "URIError"
    AggregateError => "AggregateError"
    TimeoutError => "TimeoutError"
    HeapLimitError => "HeapLimitError"
    DisposedError => "DisposedError"
    RuntimeError => "RuntimeError"
  }
}

///|
fn console_level_str(level : @engine.ConsoleLevel) -> String {
  match level {
    Log => "Log"
    Info => "Info"
    Warn => "Warn"
    Error => "Error"
  }
}

///|
fn format_console_json(entries : Array[@engine.ConsoleEntry]) -> String {
  let sb = StringBuilder()
  sb.write_char('[')
  for i = 0; i < entries.length(); i = i + 1 {
    if i > 0 {
      sb.write_char(',')
    }
    let e = entries[i]
    sb.write_string("{\"level\":")
    sb.write_string(json_escape(console_level_str(e.level)))
    sb.write_string(",\"message\":")
    sb.write_string(json_escape(e.message))
    sb.write_char('}')
  }
  sb.write_char(']')
  sb.to_string()
}

///|
fn main {
  let cases = diff_cases()
  let config : @engine.EngineConfig = {
    ..@engine.EngineConfig::default(),
    instruction_budget: 2000UL,
  }
  let engine = @engine.Engine::new(config~)
  for item in cases {
    let (id, category, code) = item
    let ctx = engine.create_context()
    let line = try {
      let val = ctx.eval_and_drain(code, filename=id + ".js")
      let res_json = ctx.to_json_string(val)
      let console_json = format_console_json(ctx.take_console_entries())
      "{\"id\":" +
      json_escape(id) +
      ",\"category\":" +
      json_escape(category) +
      ",\"ok\":true,\"result\":" +
      res_json +
      ",\"console\":" +
      console_json +
      "}"
    } catch {
      @engine.EngineError(err) => {
        let console_json = format_console_json(ctx.take_console_entries())
        "{\"id\":" +
        json_escape(id) +
        ",\"category\":" +
        json_escape(category) +
        ",\"ok\":false,\"error\":{\"kind\":" +
        json_escape(error_kind_str(err.kind)) +
        ",\"name\":" +
        json_escape(err.name) +
        "},\"console\":" +
        console_json +
        "}"
      }
    }
    ctx.dispose()
    println(line)
  }
}
