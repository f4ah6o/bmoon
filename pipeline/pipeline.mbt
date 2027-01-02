///|
fn compare_str_lex(a : String, b : String) -> Int32 {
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
  if la < lb {
    -1
  } else if la > lb {
    1
  } else {
    0
  }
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
  if s.length() == 0 {
    "root"
  } else {
    s
  }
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
fn count_lines(s : String) -> Int32 {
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
      buf.write_string("@0.1.2\",\n}\n")
    }
  }
  buf.to_string()
}

///|
fn emit_standalone_moon_work(runtime_dep_path : String) -> String {
  "members = [\n  \".\",\n  \"" + escape_moon_str(runtime_dep_path) + "\",\n]\n"
}

///|
fn parse_tuple_idx_str(fname : String) -> Int32? {
  if fname.length() == 0 {
    return None
  }
  let mut val = 0
  for ch in fname {
    if ch < '0' || ch > '9' {
      return None
    }
    val = val * 10 + (ch.to_int() - '0'.to_int())
  }
  Some(val)
}

///|
fn unwrap_tuple_lhs_chain(e : @ir.Expr) -> (@ir.Expr, Array[Int32])? {
  match e {
    Field(base, fname) =>
      match parse_tuple_idx_str(fname) {
        Some(idx) =>
          match unwrap_tuple_lhs_chain(base) {
            Some((root, idxs)) => {
              idxs.push(idx)
              Some((root, idxs))
            }
            None => Some((base, [idx]))
          }
        None => None
      }
    _ => None
  }
}

///|
fn resolve_ir_alias_depth(
  ty : @ir.TypeRef,
  aliases : Map[String, @ir.TypeRef],
  depth : Int32,
) -> @ir.TypeRef {
  if depth >= 8 {
    return ty
  }
  match ty {
    @ir.Named(n, args) if args.length() == 0 =>
      match aliases.get(n) {
        Some(t) => resolve_ir_alias_depth(t, aliases, depth + 1)
        None => ty
      }
    _ => ty
  }
}

///|
fn infer_simple_tuple_type(
  e : @ir.Expr,
  var_types : Map[String, @ir.TypeRef],
  aliases : Map[String, @ir.TypeRef],
) -> @ir.TypeRef {
  match e {
    Var(name) =>
      match var_types.get(name) {
        Some(t) => resolve_ir_alias_depth(t, aliases, 0)
        None => @ir.Infer
      }
    TupleExpr(es) => {
      let elem_tys : Array[@ir.TypeRef] = []
      for x in es {
        elem_tys.push(infer_simple_tuple_type(x, var_types, aliases))
      }
      @ir.Tuple(elem_tys)
    }
    IntLit(_) => @ir.I32
    FloatLit(_) => @ir.F64
    StringLit(_) | StringInterp(_) => @ir.Str
    BoolLit(_) => @ir.Bool
    StructLit(name, _, _) => @ir.Named(name, [])
    Field(base, fname) =>
      match parse_tuple_idx_str(fname) {
        Some(idx) =>
          match infer_simple_tuple_type(base, var_types, aliases) {
            @ir.Tuple(elems) if idx >= 0 && idx < elems.length() =>
              resolve_ir_alias_depth(elems[idx], aliases, 0)
            _ => @ir.Infer
          }
        None => @ir.Infer
      }
    _ => @ir.Infer
  }
}

///|
fn validate_tuple_assigns_expr(
  e : @ir.Expr,
  mod_name : String,
  var_types : Map[String, @ir.TypeRef],
  aliases : Map[String, @ir.TypeRef],
  tuple_structs : Map[String, Array[@ir.TypeRef]],
  diagnostics : Array[Diagnostic],
) -> Unit {
  match e {
    BlockExpr(blk) | LoopExpr(_, blk) | WithContext(_, blk) =>
      validate_tuple_assigns_block(
        blk, mod_name, var_types, aliases, tuple_structs, diagnostics,
      )
    If(c, tb, eb) | IfLet(_, c, tb, eb) => {
      validate_tuple_assigns_expr(
        c, mod_name, var_types, aliases, tuple_structs, diagnostics,
      )
      validate_tuple_assigns_block(
        tb, mod_name, var_types, aliases, tuple_structs, diagnostics,
      )
      match eb {
        Some(x) =>
          validate_tuple_assigns_expr(
            x, mod_name, var_types, aliases, tuple_structs, diagnostics,
          )
        None => ()
      }
    }
    Match(scrut, arms) => {
      validate_tuple_assigns_expr(
        scrut, mod_name, var_types, aliases, tuple_structs, diagnostics,
      )
      for arm in arms {
        validate_tuple_assigns_expr(
          arm.body,
          mod_name,
          var_types,
          aliases,
          tuple_structs,
          diagnostics,
        )
      }
    }
    TryCatch(blk, arms) => {
      validate_tuple_assigns_block(
        blk, mod_name, var_types, aliases, tuple_structs, diagnostics,
      )
      for arm in arms {
        validate_tuple_assigns_expr(
          arm.body,
          mod_name,
          var_types,
          aliases,
          tuple_structs,
          diagnostics,
        )
      }
    }
    WhileExpr(_, c, blk) => {
      validate_tuple_assigns_expr(
        c, mod_name, var_types, aliases, tuple_structs, diagnostics,
      )
      validate_tuple_assigns_block(
        blk, mod_name, var_types, aliases, tuple_structs, diagnostics,
      )
    }
    ForExpr(_, _, c, blk, eb) => {
      validate_tuple_assigns_expr(
        c, mod_name, var_types, aliases, tuple_structs, diagnostics,
      )
      validate_tuple_assigns_block(
        blk, mod_name, var_types, aliases, tuple_structs, diagnostics,
      )
      match eb {
        Some(eblk) =>
          validate_tuple_assigns_block(
            eblk, mod_name, var_types, aliases, tuple_structs, diagnostics,
          )
        None => ()
      }
    }
    Closure(params, _, body) => {
      let c_vars : Map[String, @ir.TypeRef] = Map([])
      var_types.each(fn(k, v) { c_vars[k] = v })
      for p in params {
        c_vars[p.name] = p.ty
      }
      validate_tuple_assigns_expr(
        body, mod_name, c_vars, aliases, tuple_structs, diagnostics,
      )
    }
    Call(callee, _, args) => {
      validate_tuple_assigns_expr(
        callee, mod_name, var_types, aliases, tuple_structs, diagnostics,
      )
      for a in args {
        validate_tuple_assigns_expr(
          a.value,
          mod_name,
          var_types,
          aliases,
          tuple_structs,
          diagnostics,
        )
      }
    }
    Binary(_, a, b) | Index(a, b) | ArrayRepeat(a, b) => {
      validate_tuple_assigns_expr(
        a, mod_name, var_types, aliases, tuple_structs, diagnostics,
      )
      validate_tuple_assigns_expr(
        b, mod_name, var_types, aliases, tuple_structs, diagnostics,
      )
    }
    Unary(_, inner)
    | Field(inner, _)
    | Cast(inner, _)
    | TryResult(inner)
    | Raise(inner)
    | Propagate(inner)
    | Assert(inner)
    | Perform(inner) =>
      validate_tuple_assigns_expr(
        inner, mod_name, var_types, aliases, tuple_structs, diagnostics,
      )
    TupleExpr(es) | ArrayLit(es) =>
      for x in es {
        validate_tuple_assigns_expr(
          x, mod_name, var_types, aliases, tuple_structs, diagnostics,
        )
      }
    _ => ()
  }
}

///|
fn validate_tuple_assigns_block(
  blk : @ir.Block,
  mod_name : String,
  outer_vars : Map[String, @ir.TypeRef],
  aliases : Map[String, @ir.TypeRef],
  tuple_structs : Map[String, Array[@ir.TypeRef]],
  diagnostics : Array[Diagnostic],
) -> Unit {
  let var_types : Map[String, @ir.TypeRef] = Map([])
  outer_vars.each(fn(k, v) { var_types[k] = v })
  for stmt in blk.stmts {
    match stmt {
      Let(pat, _, ty, init_opt, else_opt) => {
        match init_opt {
          Some(init) =>
            validate_tuple_assigns_expr(
              init, mod_name, var_types, aliases, tuple_structs, diagnostics,
            )
          None => ()
        }
        match pat {
          PatIdent(vname, _) => {
            let resolved_ty = if ty != @ir.Infer {
              ty
            } else {
              match init_opt {
                Some(init) => infer_simple_tuple_type(init, var_types, aliases)
                None => @ir.Infer
              }
            }
            var_types[vname] = resolved_ty
          }
          _ => ()
        }
        match else_opt {
          Some(eb) =>
            validate_tuple_assigns_block(
              eb, mod_name, var_types, aliases, tuple_structs, diagnostics,
            )
          None => ()
        }
      }
      Assign(_, lhs, rhs) => {
        match unwrap_tuple_lhs_chain(lhs) {
          Some((root, indices)) => {
            let mut cur = infer_simple_tuple_type(root, var_types, aliases)
            for idx in indices {
              cur = resolve_ir_alias_depth(cur, aliases, 0)
              if cur == @ir.Infer {
                break
              }
              match cur {
                @ir.Tuple(elems) =>
                  if idx < 0 || idx >= elems.length() {
                    diagnostics.push({
                      code: "BM2005",
                      severity: Error,
                      stage: "validate",
                      file: mod_name,
                      line: 0,
                      col: 0,
                      message: "tuple element assignment index " +
                      idx.to_string() +
                      " out of bounds for tuple of arity " +
                      elems.length().to_string(),
                    })
                    break
                  } else {
                    cur = elems[idx]
                  }
                @ir.Named(sname, _) if tuple_structs.contains(sname) =>
                  match tuple_structs.get(sname) {
                    Some(elems) =>
                      if idx < 0 || idx >= elems.length() {
                        diagnostics.push({
                          code: "BM2005",
                          severity: Error,
                          stage: "validate",
                          file: mod_name,
                          line: 0,
                          col: 0,
                          message: "tuple element assignment index " +
                          idx.to_string() +
                          " out of bounds for tuple struct '" +
                          sname +
                          "' of arity " +
                          elems.length().to_string(),
                        })
                        break
                      } else {
                        cur = elems[idx]
                      }
                    None => break
                  }
                _ => {
                  diagnostics.push({
                    code: "BM2005",
                    severity: Error,
                    stage: "validate",
                    file: mod_name,
                    line: 0,
                    col: 0,
                    message: "tuple element assignment target is not a tuple type",
                  })
                  break
                }
              }
            }
          }
          None => ()
        }
        validate_tuple_assigns_expr(
          rhs, mod_name, var_types, aliases, tuple_structs, diagnostics,
        )
      }
      TryFinally(_, body, defers) => {
        validate_tuple_assigns_block(
          body, mod_name, var_types, aliases, tuple_structs, diagnostics,
        )
        for d in defers {
          validate_tuple_assigns_expr(
            d, mod_name, var_types, aliases, tuple_structs, diagnostics,
          )
        }
      }
      Return(Some(e)) | Break(_, Some(e)) | ExprStmt(e) =>
        validate_tuple_assigns_expr(
          e, mod_name, var_types, aliases, tuple_structs, diagnostics,
        )
      While(_, c, b) | WhileLet(_, _, c, b) | For(_, _, c, b) => {
        validate_tuple_assigns_expr(
          c, mod_name, var_types, aliases, tuple_structs, diagnostics,
        )
        validate_tuple_assigns_block(
          b, mod_name, var_types, aliases, tuple_structs, diagnostics,
        )
      }
      Loop(_, b) =>
        validate_tuple_assigns_block(
          b, mod_name, var_types, aliases, tuple_structs, diagnostics,
        )
      _ => ()
    }
  }
}

///|
fn validate_tuple_assigns(
  m : @ir.Module,
  diagnostics : Array[Diagnostic],
) -> Unit {
  let aliases : Map[String, @ir.TypeRef] = Map([])
  for ta in m.type_aliases {
    aliases[ta.name] = ta.target
  }
  let tuple_structs : Map[String, Array[@ir.TypeRef]] = Map([])
  for s in m.structs {
    if s.tuple_fields.length() > 0 {
      tuple_structs[s.name] = s.tuple_fields
    }
  }
  for f in m.functions {
    match f.body {
      Some(body) => {
        let var_types : Map[String, @ir.TypeRef] = Map([])
        for p in f.params {
          if p.ty != @ir.Infer {
            var_types[p.name] = p.ty
          }
        }
        validate_tuple_assigns_block(
          body,
          m.name,
          var_types,
          aliases,
          tuple_structs,
          diagnostics,
        )
      }
      None => ()
    }
  }
  for t in m.tests {
    let var_types : Map[String, @ir.TypeRef] = Map([])
    for p in t.params {
      if p.ty != @ir.Infer {
        var_types[p.name] = p.ty
      }
    }
    validate_tuple_assigns_block(
      t.body,
      m.name,
      var_types,
      aliases,
      tuple_structs,
      diagnostics,
    )
  }
}

///|
/// Chain of Var/Field names for a dotted callee expression, e.g.
/// Field(Field(Var("std"), "json"), "decode") -> ["std", "json", "decode"].
fn ir_expr_chain_parts(e : @ir.Expr) -> Array[String]? {
  match e {
    Var(name) => Some([name])
    Field(recv, name) =>
      match ir_expr_chain_parts(recv) {
        Some(parts) => {
          parts.push(name)
          Some(parts)
        }
        None => None
      }
    _ => None
  }
}

///|
fn is_std_json_value_type(t : @ir.TypeRef) -> Bool {
  match t {
    Named(name, args) => name == "std.json.Value" && args.length() == 0
    _ => false
  }
}

///|
fn json_decode_type_name(t : @ir.TypeRef) -> String {
  match t {
    Named(name, args) =>
      if args.length() == 0 {
        name
      } else {
        let parts : Array[String] = []
        for a in args {
          parts.push(json_decode_type_name(a))
        }
        name + "<" + parts.join(", ") + ">"
      }
    Str => "str"
    Bool => "bool"
    U8 => "u8"
    U16 => "u16"
    U32 => "u32"
    U64 => "u64"
    I8 => "i8"
    I16 => "i16"
    I32 => "i32"
    I64 => "i64"
    F32 => "f32"
    F64 => "f64"
    Char => "char"
    Unit => "Unit"
    Array(x) => "Array<" + json_decode_type_name(x) + ">"
    Slice(x) => "[" + json_decode_type_name(x) + "]"
    Option(x) => json_decode_type_name(x) + "?"
    Ref(x) => "Ref<" + json_decode_type_name(x) + ">"
    Tuple(xs) => {
      let ps : Array[String] = []
      for x in xs {
        ps.push(json_decode_type_name(x))
      }
      "(" + ps.join(", ") + ")"
    }
    _ => "<type>"
  }
}

///|
fn validate_json_decode_expr(
  e : @ir.Expr,
  mod_name : String,
  diagnostics : Array[Diagnostic],
) -> Unit {
  match e {
    Call(callee, targs, args) => {
      match ir_expr_chain_parts(callee) {
        Some(parts) =>
          if parts.length() == 3 &&
            parts[0] == "std" &&
            parts[1] == "json" &&
            parts[2] == "decode" &&
            !(targs.length() == 1 && is_std_json_value_type(targs[0])) {
            diagnostics.push({
              code: "BM2006",
              severity: Error,
              stage: "validate",
              file: mod_name,
              line: 0,
              col: 0,
              message: "std.json.decode<T> conversion is not supported: only std.json.decode<std.json.Value> is implemented (requested " +
              (
                if targs.length() == 0 {
                  "<inferred>"
                } else {
                  json_decode_type_name(targs[0])
                }
              ) +
              ")",
            })
          }
        None => ()
      }
      validate_json_decode_expr(callee, mod_name, diagnostics)
      for a in args {
        validate_json_decode_expr(a.value, mod_name, diagnostics)
      }
    }
    Unary(_, inner) | Cast(inner, _) | IsPattern(inner, _) => validate_json_decode_expr(inner, mod_name, diagnostics)
    Binary(_, a, b) | Index(a, b) | ArrayRepeat(a, b) => {
      validate_json_decode_expr(a, mod_name, diagnostics)
      validate_json_decode_expr(b, mod_name, diagnostics)
    }
    Field(inner, _) | Propagate(inner) | Raise(inner) | Perform(inner) | Assert(inner) | TryResult(inner) => validate_json_decode_expr(inner, mod_name, diagnostics)
    Resume(x) => {
      match x {
        Some(e) => validate_json_decode_expr(e, mod_name, diagnostics)
        None => ()
      }
    }
    TupleExpr(es) | ArrayLit(es) => {
      for x in es {
        validate_json_decode_expr(x, mod_name, diagnostics)
      }
    }
    StringInterp(parts) => {
      for p in parts {
        match p {
          InterpExpr(x) => validate_json_decode_expr(x, mod_name, diagnostics)
          _ => ()
        }
      }
    }
    StructLit(_, fields, spread) => {
      for f in fields {
        match f.1 {
          Some(x) => validate_json_decode_expr(x, mod_name, diagnostics)
          None => ()
        }
      }
      match spread {
        Some(x) => validate_json_decode_expr(x, mod_name, diagnostics)
        None => ()
      }
    }
    BlockExpr(b) => validate_json_decode_block(b, mod_name, diagnostics)
    If(c, tb, eb) => {
      validate_json_decode_expr(c, mod_name, diagnostics)
      validate_json_decode_block(tb, mod_name, diagnostics)
      match eb {
        Some(x) => validate_json_decode_expr(x, mod_name, diagnostics)
        None => ()
      }
    }
    IfLet(_, c, tb, eb) => {
      validate_json_decode_expr(c, mod_name, diagnostics)
      validate_json_decode_block(tb, mod_name, diagnostics)
      match eb {
        Some(x) => validate_json_decode_expr(x, mod_name, diagnostics)
        None => ()
      }
    }
    Match(s, arms) => {
      validate_json_decode_expr(s, mod_name, diagnostics)
      for arm in arms {
        match arm.guard_expr {
          Some(g) => validate_json_decode_expr(g, mod_name, diagnostics)
          None => ()
        }
        validate_json_decode_expr(arm.body, mod_name, diagnostics)
      }
    }
    TryCatch(body, arms) => {
      validate_json_decode_block(body, mod_name, diagnostics)
      for arm in arms {
        validate_json_decode_expr(arm.body, mod_name, diagnostics)
      }
    }
    WithContext(es, b) => {
      for x in es {
        validate_json_decode_expr(x, mod_name, diagnostics)
      }
      validate_json_decode_block(b, mod_name, diagnostics)
    }
    Closure(_, _, body) => validate_json_decode_expr(body, mod_name, diagnostics)
    Range(a, b, _) => {
      match a {
        Some(x) => validate_json_decode_expr(x, mod_name, diagnostics)
        None => ()
      }
      match b {
        Some(x) => validate_json_decode_expr(x, mod_name, diagnostics)
        None => ()
      }
    }
    ReturnExpr(x) => {
      match x {
        Some(e) => validate_json_decode_expr(e, mod_name, diagnostics)
        None => ()
      }
    }
    BreakExpr(_, x) => {
      match x {
        Some(e) => validate_json_decode_expr(e, mod_name, diagnostics)
        None => ()
      }
    }
    ContinueExpr(_) => ()
    WhileExpr(_, c, b) => {
      validate_json_decode_expr(c, mod_name, diagnostics)
      validate_json_decode_block(b, mod_name, diagnostics)
    }
    ForExpr(_, _, iter, b, eb) => {
      validate_json_decode_expr(iter, mod_name, diagnostics)
      validate_json_decode_block(b, mod_name, diagnostics)
      match eb {
        Some(x) => validate_json_decode_block(x, mod_name, diagnostics)
        None => ()
      }
    }
    LoopExpr(_, b) => validate_json_decode_block(b, mod_name, diagnostics)
    _ => ()
  }
}

///|
fn validate_json_decode_block(
  b : @ir.Block,
  mod_name : String,
  diagnostics : Array[Diagnostic],
) -> Unit {
  for s in b.stmts {
    match s {
      Let(_, _, _, init, else_blk) => {
        match init {
          Some(x) => validate_json_decode_expr(x, mod_name, diagnostics)
          None => ()
        }
        match else_blk {
          Some(eb) => validate_json_decode_block(eb, mod_name, diagnostics)
          None => ()
        }
      }
      TryFinally(_, body, cleanups) => {
        validate_json_decode_block(body, mod_name, diagnostics)
        for c in cleanups {
          validate_json_decode_expr(c, mod_name, diagnostics)
        }
      }
      Assign(_, a, b) => {
        validate_json_decode_expr(a, mod_name, diagnostics)
        validate_json_decode_expr(b, mod_name, diagnostics)
      }
      Return(x) => {
        match x {
          Some(e) => validate_json_decode_expr(e, mod_name, diagnostics)
          None => ()
        }
      }
      Break(_, x) => {
        match x {
          Some(e) => validate_json_decode_expr(e, mod_name, diagnostics)
          None => ()
        }
      }
      Continue(_) => ()
      While(_, c, b2) => {
        validate_json_decode_expr(c, mod_name, diagnostics)
        validate_json_decode_block(b2, mod_name, diagnostics)
      }
      WhileLet(_, _, c, b2) => {
        validate_json_decode_expr(c, mod_name, diagnostics)
        validate_json_decode_block(b2, mod_name, diagnostics)
      }
      For(_, _, iter, b2) => {
        validate_json_decode_expr(iter, mod_name, diagnostics)
        validate_json_decode_block(b2, mod_name, diagnostics)
      }
      Loop(_, b2) => validate_json_decode_block(b2, mod_name, diagnostics)
      ExprStmt(e) => validate_json_decode_expr(e, mod_name, diagnostics)
    }
  }
}

///|
/// Validate std.json.decode<T>: only T = std.json.Value is supported by the
/// runtime decoder; any other conversion (struct, enum, scalar) must surface as
/// a diagnostic instead of being silently rewritten to a Unit-returning shim.
fn validate_json_decode_types(
  m : @ir.Module,
  diagnostics : Array[Diagnostic],
) -> Unit {
  for f in m.functions {
    match f.body {
      Some(body) => validate_json_decode_block(body, m.name, diagnostics)
      None => ()
    }
  }
  for t in m.tests {
    validate_json_decode_block(t.body, m.name, diagnostics)
  }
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
  let ext_counts : Map[String, Int32] = Map([])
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
    let parsed = @blood.parse_tokens(toks)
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
        validate_tuple_assigns(m, diagnostics)
        validate_json_decode_types(m, diagnostics)
        let opt_mod = @ir.optimize_module(m)
        let emit_mod = if options.prod_mode {
          { ..opt_mod, tests: [], }
        } else {
          opt_mod
        }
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
          emit_mod,
          pkg_imports,
          all_renamed_consts,
          lowered.modules,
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
          files.push({ rel_path: dir_name + "/moon.pkg", content: pkg_content, })
          files.push({ rel_path: dir_name + "/module.mbt", content: mbt_code, })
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
              message: "skipped test '" + sk.name + "' (" + sk.reason + ")",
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
                    { ..f, is_pub: true, }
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
                    { ..c, is_pub: true, }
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
            { ..merged_js, tests: all_js_tests, }
          } else {
            merged_js
          }
        } else {
          m
        }
        let emit_mod = if options.prod_mode {
          { ..base_emit_mod, tests: [], }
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
          emit_mod,
          pkg_imports,
          all_renamed_consts,
          lowered.modules,
          emit_unverified_wrapper=false,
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
          files.push({ rel_path: dir_name + "/module.mbt", content: mbt_code, })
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
                message: "module=" +
                m.name +
                " reason=emitted_tests=" +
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
