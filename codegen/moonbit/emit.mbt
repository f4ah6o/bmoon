///|
priv struct EmitCtx {
  error_types : Map[String, Bool]
  error_field_types : Map[String, @ir.TypeRef]
  struct_defs : Map[String, @ir.StructDef]
  plain_structs : Map[String, Bool]
  immutable_plain_structs : Map[String, Bool]
  enum_defs : Map[String, Bool]
  enum_variant_types : Map[String, Array[@ir.TypeRef]]
  enum_variant_single_field : Map[String, String]
  enum_variant_record_field_types : Map[String, @ir.TypeRef]
  enum_variants : Map[String, Array[String]]
  enum_variant_has_payload : Map[String, Bool]
  enum_variant_record_fields : Map[String, Array[String]]
  type_aliases : Map[String, @ir.TypeRef]
  renamed_consts : Map[String, String]
  pkg_renamed_consts : Map[String, String]
  ref_params : Map[String, Bool]
  fn_byte_slice_params : Map[String, Array[Bool]]
  fn_ref_params : Map[String, Array[Bool]]
  fn_param_types : Map[String, Array[@ir.TypeRef]]
  fn_param_defaults : Map[String, Array[@ir.Expr?]]
  fn_ret_types : Map[String, @ir.TypeRef]
  fn_has_errors : Map[String, Bool]
  fn_error_types : Map[String, Array[String]]
  fn_view_aliases : Map[String, String]
  module_var_types : Map[String, @ir.TypeRef]
  var_types : Map[String, @ir.TypeRef]
  str_byte_locals : Map[String, String]
  type_params : Map[String, Bool]
  pkg_imports : Map[String, String]
  cur_fn_returns_option : Bool
  cur_fn_ret_type : @ir.TypeRef
  cur_fn_has_errors : Bool
  error_has_payload : Map[String, Bool]
  in_try_catch : Bool
  loop_defer_depth : Int32
  active_defers : Array[@ir.Expr]
  uses_runtime : Ref[Bool]
  pat_enum_hint : Ref[String]
  expr_enum_hint : Ref[String]
}

///|
fn lookup_var_type(ctx : EmitCtx, name : String) -> @ir.TypeRef? {
  match ctx.var_types.get(name) {
    Some(ty) => Some(ty)
    None => ctx.module_var_types.get(name)
  }
}

///|
fn has_var_type(ctx : EmitCtx, name : String) -> Bool {
  ctx.var_types.contains(name) || ctx.module_var_types.contains(name)
}

///|
/// A Blood test that was not emitted as a runnable MoonBit `test` block.
pub(all) struct SkippedTest {
  module_name : String
  name : String
  reason : String
}

///|
/// Output of MoonBit code generation along with discovered package dependencies and test audit metadata.
pub(all) struct EmittedModule {
  code : String
  uses_runtime : Bool
  emitted_tests : Int32
  skipped_tests : Array[SkippedTest]
}

///|
/// Collect exported non-literal uppercase constants renamed to `c_NAME`.
pub fn collect_renamed_consts(m : @ir.Module) -> Map[String, String] {
  let out : Map[String, String] = Map([])
  for c in m.consts {
    let use_const = !c.is_mut &&
      starts_with_upper(c.name) &&
      (match c.value {
        Some(v) => is_const_literal(v)
        None => false
      }) &&
      (match c.ty {
        @ir.Slice(_) => false
        _ => true
      }) &&
      (match c.value {
        Some(@ir.BytesLit(_)) => false
        _ => true
      })
    if !use_const && starts_with_upper(c.name) {
      out[m.name + "." + c.name] = "c_" + c.name
    }
  }
  out
}

///|
fn rewrite_type_dot_to_colon(s : String) -> String {
  if !starts_with_upper(s) {
    return s
  }
  match s.find(".") {
    Some(dot) => {
      let head = str_slice(s, 0, dot)
      let tail = str_slice(s, dot + 1, s.length())
      escape_type_name(head) + "::" + escape_ident(tail)
    }
    None => s
  }
}

///|
fn rewrite_pkg_qualified(
  name : String,
  pkg_imports : Map[String, String],
  pkg_renamed_consts : Map[String, String],
) -> String {
  let mut best_mod = ""
  let mut best_alias = ""
  pkg_imports.each(fn(mod_name, alias_name) {
    let prefix = mod_name + "."
    if name.has_prefix(prefix) && mod_name.length() > best_mod.length() {
      best_mod = mod_name
      best_alias = alias_name
    }
  })
  if best_mod.length() > 0 {
    let raw_rest = match pkg_renamed_consts.get(name) {
      Some(renamed) => renamed
      None => str_slice(name, best_mod.length() + 1, name.length())
    }
    let rest = match raw_rest.find(".") {
      Some(dot) => {
        let head = str_slice(raw_rest, 0, dot)
        let tail = str_slice(raw_rest, dot + 1, raw_rest.length())
        match pkg_renamed_consts.get(best_mod + "." + head) {
          Some(renamed_head) => renamed_head + "." + escape_ident(tail)
          None => rewrite_type_dot_to_colon(raw_rest)
        }
      }
      None => rewrite_type_dot_to_colon(raw_rest)
    }
    if best_alias.length() == 0 {
      rest
    } else {
      best_alias + "." + rest
    }
  } else {
    name
  }
}

///|
fn escape_ident(name : String) -> String {
  match name {
    "type"
    | "trait"
    | "impl"
    | "fn"
    | "let"
    | "mut"
    | "pub"
    | "priv"
    | "struct"
    | "enum"
    | "suberror"
    | "match"
    | "if"
    | "else"
    | "while"
    | "for"
    | "in"
    | "loop"
    | "break"
    | "continue"
    | "return"
    | "try"
    | "catch"
    | "raise"
    | "noraise"
    | "is"
    | "as"
    | "test"
    | "init"
    | "extern"
    | "async"
    | "with"
    | "derive"
    | "guard"
    | "const"
    | "readonly"
    | "using"
    | "typealias"
    | "traitalias"
    | "fnalias"
    | "local"
    | "lazy"
    | "declare"
    | "extend" => name + "_"
    _ => name
  }
}

///|
/// MoonBit type identifiers cannot contain `.`; nested Blood declarations such
/// as `enum Model.HeaderKind` or `struct Draft.Note` keep their dotted path in
/// the IR and are emitted with `_` between path segments.
fn escape_type_name(name : String) -> String {
  match name {
    "Error" | "Unit" => name + "_"
    _ =>
      if name.contains(".") && !name.has_prefix("@") {
        let buf = StringBuilder()
        for ch in name {
          if ch == '.' {
            buf.write_char('_')
          } else {
            buf.write_char(ch)
          }
        }
        buf.to_string()
      } else {
        name
      }
  }
}

///|
fn starts_with_upper(name : String) -> Bool {
  if name.length() == 0 {
    return false
  }
  let c = name.code_unit_at(0).to_int()
  c >= 'A'.to_int() && c <= 'Z'.to_int()
}

///|
fn is_const_literal(e : @ir.Expr) -> Bool {
  match e {
    IntLit(_)
    | FloatLit(_)
    | StringLit(_)
    | BytesLit(_)
    | CharLit(_)
    | BoolLit(_) => true
    Unary("-", IntLit(_)) | Unary("-", FloatLit(_)) => true
    _ => false
  }
}

///|
fn emit_const_type(
  ty : @ir.TypeRef,
  val : @ir.Expr?,
  pkg_imports : Map[String, String],
) -> String {
  match (ty, val) {
    (@ir.FixedArray(@ir.U8, _), Some(@ir.BytesLit(_)))
    | (@ir.Array(@ir.U8), Some(@ir.BytesLit(_))) => "Bytes"
    _ => emit_type_with_imports(ty, pkg_imports)
  }
}

///|
fn emit_type_with_imports(
  ty : @ir.TypeRef,
  pkg_imports : Map[String, String],
) -> String {
  match ty {
    Unit => "Unit"
    Bool => "Bool"
    U8 => "Byte"
    U16 => "UInt16"
    U32 => "UInt"
    U64 => "UInt64"
    I8 | I16 | I32 => "Int"
    I64 => "Int64"
    F32 => "Float"
    F64 => "Double"
    Char => "Char"
    Str => "String"
    Never => "Unit"
    Array(elem) => "Array[" + emit_type_with_imports(elem, pkg_imports) + "]"
    Slice(elem) =>
      "MutArrayView[" + emit_type_with_imports(elem, pkg_imports) + "]"
    FixedArray(elem, _) =>
      "FixedArray[" + emit_type_with_imports(elem, pkg_imports) + "]"
    Tuple(elems) => {
      let buf = StringBuilder()
      buf.write_char('(')
      for i = 0; i < elems.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        buf.write_string(emit_type_with_imports(elems[i], pkg_imports))
      }
      buf.write_char(')')
      buf.to_string()
    }
    Option(inner) =>
      match inner {
        Fn(_, _, _, _) =>
          "(" + emit_type_with_imports(inner, pkg_imports) + ")?"
        _ => emit_type_with_imports(inner, pkg_imports) + "?"
      }
    Ref(inner) => "Ref[" + emit_type_with_imports(inner, pkg_imports) + "]"
    Fn(params, ret, _, errs) => {
      let buf = StringBuilder()
      buf.write_char('(')
      for i = 0; i < params.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        buf.write_string(emit_type_with_imports(params[i], pkg_imports))
      }
      buf.write_string(") -> ")
      buf.write_string(emit_type_with_imports(ret, pkg_imports))
      if errs.length() > 0 {
        buf.write_string(" raise")
      }
      buf.to_string()
    }
    Named(name, args) => {
      if name == "std.bytes.Bytes" && args.length() == 0 {
        return "@runtime.BytesBuf"
      }
      if name == "std.bytes.SpareWriter" && args.length() == 0 {
        return "@runtime.SpareWriter"
      }
      if name == "std.bytes.ByteSet" && args.length() == 0 {
        return "@runtime.ByteSet"
      }
      if name == "std.rand.Rng" && args.length() == 0 {
        return "@runtime.Rng"
      }
      if name == "std.Tape" && args.length() == 0 {
        return "@runtime.Tape"
      }
      if name == "std.text.Decoded" && args.length() == 0 {
        return "@runtime.Utf8Decoded"
      }
      if name == "std.enc.Base64" && args.length() == 0 {
        return "@runtime.Base64Mode"
      }
      if name == "std.time.Date" && args.length() == 0 {
        return "@runtime.TimeDate"
      }
      if name == "web.Host" && args.length() == 0 {
        if pkg_imports.contains("js.parse") {
          return "@runtime.WebHost[@js_parse.Program, ScriptCache]"
        }
        return "@runtime.WebHost[Unit, Unit]"
      }
      if name == "web.Cause" && args.length() == 0 {
        return "@runtime.WebCause"
      }
      if name == "web.SyncHook" && args.length() == 0 {
        return "@runtime.WebSyncHook"
      }
      if name == "web.Handle" && args.length() == 0 {
        return "@runtime.WebHandle"
      }
      if name == "std.time.Month" && args.length() == 0 {
        return "Byte"
      }
      if name == "std.bigint.BigInt" && args.length() == 0 {
        return "BigInt"
      }
      if (name == "Ordering" || name == "std.cmp.Ordering") &&
        args.length() == 0 {
        return "@runtime.Ordering"
      }
      if name == "std.Ordering" && args.length() == 0 {
        return "@runtime.Ordering"
      }
      if name == "simd" && args.length() == 2 {
        match (args[0], args[1]) {
          (@ir.U8, @ir.Named("16", _)) => return "@runtime.SimdU8x16"
          (@ir.U8, @ir.Named("32", _)) => return "@runtime.SimdU8x32"
          (@ir.U16, @ir.Named("16", _)) => return "@runtime.SimdU16x16"
          (@ir.Bool, @ir.Named("16", _)) => return "@runtime.SimdMask"
          (@ir.Bool, @ir.Named("32", _)) => return "@runtime.SimdMask"
          _ => ()
        }
      }
      let qname = escape_type_name(
        rewrite_pkg_qualified(name, pkg_imports, Map([])),
      )
      if args.length() == 0 {
        qname
      } else {
        let buf = StringBuilder()
        buf.write_string(qname)
        buf.write_char('[')
        for i = 0; i < args.length(); i = i + 1 {
          if i > 0 {
            buf.write_string(", ")
          }
          buf.write_string(emit_type_with_imports(args[i], pkg_imports))
        }
        buf.write_char(']')
        buf.to_string()
      }
    }
    TypeParam(name) => name
    Infer => "_"
  }
}

///|
fn emit_type_params(buf : StringBuilder, tps : Array[String]) -> Unit {
  if tps.length() == 0 {
    return
  }
  buf.write_char('[')
  for i = 0; i < tps.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(", ")
    }
    buf.write_string(tps[i])
  }
  buf.write_char(']')
}

///|
fn emit_fn_type_params(
  buf : StringBuilder,
  tps : Array[String],
  bounds : Array[(String, Array[String])],
) -> Unit {
  if tps.length() == 0 {
    return
  }
  buf.write_char('[')
  for i = 0; i < tps.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(", ")
    }
    let tp = tps[i]
    buf.write_string(tp)
    for bpair in bounds {
      if bpair.0 == tp && bpair.1.length() > 0 {
        let kept : Array[String] = []
        for b in bpair.1 {
          if b == "Copy" ||
            b == "std.Copy" ||
            b == "Send" ||
            b == "Sync" ||
            b == "Sized" ||
            b == "Discard" ||
            b == "base.Discard" {
            continue
          } else if b == "std.Ord" || b == "Ord" || b == "std.cmp.Ord" {
            kept.push("@runtime.BloodCmp")
          } else if b == "std.Eq" || b == "std.cmp.Eq" {
            kept.push("Eq")
          } else if b == "std.Show" || b == "std.text.Show" {
            kept.push("Show")
          } else if b == "std.Hash" {
            kept.push("Hash")
          } else {
            kept.push(escape_type_name(b))
          }
        }
        if kept.length() > 0 {
          buf.write_string(" : ")
          for j = 0; j < kept.length(); j = j + 1 {
            if j > 0 {
              buf.write_string(" + ")
            }
            buf.write_string(kept[j])
          }
        }
        break
      }
    }
  }
  buf.write_char(']')
}

///|
fn emit_trait_method_sig(
  buf : StringBuilder,
  f : @ir.Func,
  pkg_imports : Map[String, String],
) -> Unit {
  buf.write_string(escape_ident(f.name))
  buf.write_char('(')
  for idx = 0; idx < f.params.length(); idx = idx + 1 {
    if idx > 0 {
      buf.write_string(", ")
    }
    let p = f.params[idx]
    if p.pass_by_ref {
      buf.write_string("Ref[" + emit_type_with_imports(p.ty, pkg_imports) + "]")
    } else if p.name == "self" && p.ty == @ir.Infer {
      buf.write_string("Self")
    } else {
      buf.write_string(emit_type_with_imports(p.ty, pkg_imports))
    }
  }
  buf.write_string(") -> ")
  buf.write_string(emit_type_with_imports(f.ret_type, pkg_imports))
  if f.errors.length() > 0 {
    buf.write_string(" raise")
  }
}

///|
fn param_api_type(ty : @ir.TypeRef) -> @ir.TypeRef {
  match ty {
    @ir.Slice(e) | @ir.Named("MutArrayView", [e]) => @ir.Array(e)
    _ => ty
  }
}

///|
fn emit_func_sig(
  buf : StringBuilder,
  f : @ir.Func,
  is_trait_method : Bool,
  pkg_imports : Map[String, String],
  ref_flags : Array[Bool],
  map_slice_params : Bool,
  name_suffix : String,
) -> Unit {
  if is_trait_method {
    emit_trait_method_sig(buf, f, pkg_imports)
    return
  }
  if f.is_pub {
    buf.write_string("pub ")
  }
  buf.write_string("fn")
  emit_fn_type_params(buf, f.type_params, f.type_param_bounds)
  buf.write_char(' ')
  match f.receiver {
    Some(recv) => {
      buf.write_string(recv)
      buf.write_string("::")
      buf.write_string(escape_ident(f.name))
      buf.write_string(name_suffix)
    }
    None =>
      if f.name == "main" {
        buf.write_string("main_" + name_suffix)
      } else {
        buf.write_string(escape_ident(f.name))
        buf.write_string(name_suffix)
      }
  }
  buf.write_char('(')
  for idx = 0; idx < f.params.length(); idx = idx + 1 {
    if idx > 0 {
      buf.write_string(", ")
    }
    let p = f.params[idx]
    let by_ref = if idx < ref_flags.length() {
      ref_flags[idx]
    } else {
      p.pass_by_ref
    }
    buf.write_string(escape_ident(p.name))
    buf.write_string(" : ")
    if by_ref {
      buf.write_string("Ref[" + emit_type_with_imports(p.ty, pkg_imports) + "]")
    } else if p.name == "self" && p.ty == @ir.Infer {
      match f.receiver {
        Some(recv) => buf.write_string(recv)
        None => buf.write_string("Self")
      }
    } else {
      buf.write_string(
        emit_type_with_imports(
          if map_slice_params {
            param_api_type(p.ty)
          } else {
            p.ty
          },
          pkg_imports,
        ),
      )
    }
  }
  buf.write_string(") -> ")
  buf.write_string(emit_type_with_imports(f.ret_type, pkg_imports))
  if f.errors.length() > 0 {
    buf.write_string(" raise")
  }
}

///|
fn emit_slice_api_wrapper(
  buf : StringBuilder,
  f : @ir.Func,
  pkg_imports : Map[String, String],
  ref_flags : Array[Bool],
) -> Unit {
  buf.write_string("\n///|\n")
  emit_func_sig(buf, f, false, pkg_imports, ref_flags, true, "")
  buf.write_string(" {\n  ")
  let returns_value = f.ret_type != @ir.Unit && f.ret_type != @ir.Never
  if returns_value {
    buf.write_string("return ")
  }
  match f.receiver {
    Some(recv) => {
      buf.write_string(recv)
      buf.write_string("::")
      buf.write_string(escape_ident(f.name))
      buf.write_string("__bmoon_view")
    }
    None => {
      buf.write_string(escape_ident(f.name))
      buf.write_string("__bmoon_view")
    }
  }
  buf.write_char('(')
  for idx = 0; idx < f.params.length(); idx = idx + 1 {
    if idx > 0 {
      buf.write_string(", ")
    }
    let p = f.params[idx]
    buf.write_string(escape_ident(p.name))
    match p.ty {
      @ir.Slice(_) | @ir.Named("MutArrayView", _) =>
        buf.write_string(".mut_view()")
      _ => ()
    }
  }
  buf.write_string(")\n}\n")
}

///|
fn is_unit_only_enum(e : @ir.EnumDef) -> Bool {
  for v in e.variants {
    if v.tuple_fields.length() > 0 || v.record_fields.length() > 0 {
      return false
    }
  }
  true
}

///|
fn is_eq_derivable_type(
  ty : @ir.TypeRef,
  unit_enums : Map[String, Bool],
  plain_structs : Map[String, Bool],
  type_aliases : Map[String, @ir.TypeRef],
  pkg_imports : Map[String, String],
) -> Bool {
  match ty {
    Unit
    | Bool
    | U8
    | U16
    | U32
    | U64
    | I8
    | I16
    | I32
    | I64
    | F32
    | F64
    | Char
    | Str
    | TypeParam(_) => true
    Named(n, args) if args.length() == 0 => {
      let q = rewrite_pkg_qualified(n, pkg_imports, Map([]))
      if unit_enums.contains(q) || plain_structs.contains(q) {
        return true
      }
      match type_aliases.get(q) {
        Some(target) =>
          is_eq_derivable_type(
            target, unit_enums, plain_structs, type_aliases, pkg_imports,
          )
        None => false
      }
    }
    _ => false
  }
}

///|
fn is_general_eq_type(
  ty : @ir.TypeRef,
  unit_enums : Map[String, Bool],
  eq_structs : Map[String, Bool],
  type_aliases : Map[String, @ir.TypeRef],
  pkg_imports : Map[String, String],
) -> Bool {
  match ty {
    Unit
    | Bool
    | U8
    | U16
    | U32
    | U64
    | I8
    | I16
    | I32
    | I64
    | F32
    | F64
    | Char
    | Str => true
    Array(elem) | FixedArray(elem, _) | Option(elem) =>
      is_general_eq_type(
        elem, unit_enums, eq_structs, type_aliases, pkg_imports,
      )
    Tuple(elems) => {
      for el in elems {
        if !is_general_eq_type(
            el, unit_enums, eq_structs, type_aliases, pkg_imports,
          ) {
          return false
        }
      }
      true
    }
    Named(n, args) if args.length() == 0 => {
      let q = rewrite_pkg_qualified(n, pkg_imports, Map([]))
      if unit_enums.contains(q) || eq_structs.contains(q) {
        return true
      }
      match type_aliases.get(q) {
        Some(target) =>
          is_general_eq_type(
            target, unit_enums, eq_structs, type_aliases, pkg_imports,
          )
        None => false
      }
    }
    _ => false
  }
}

///|
fn is_general_eq_struct(
  s : @ir.StructDef,
  unit_enums : Map[String, Bool],
  eq_structs : Map[String, Bool],
  type_aliases : Map[String, @ir.TypeRef],
  pkg_imports : Map[String, String],
) -> Bool {
  for f in s.fields {
    let is_tp = match f.ty {
      @ir.Named(n, a) if a.length() == 0 && s.type_params.contains(n) => true
      @ir.TypeParam(_) => true
      _ => false
    }
    if !is_tp &&
      !is_general_eq_type(
        f.ty,
        unit_enums,
        eq_structs,
        type_aliases,
        pkg_imports,
      ) {
      return false
    }
  }
  for t in s.tuple_fields {
    if !is_general_eq_type(t, unit_enums, eq_structs, type_aliases, pkg_imports) {
      return false
    }
  }
  true
}

///|
fn derive_names_contain(derives : Array[String], name : String) -> Bool {
  for d in derives {
    if d == name || d.has_suffix("." + name) {
      return true
    }
  }
  false
}

///|
/// Structural derivability of Eq/Show for a type: primitives, Option/Array/
/// Tuple of derivable types, and named enums/structs already in the sets.
fn is_structurally_derivable_type(
  ty : @ir.TypeRef,
  enum_sets : Map[String, Bool],
  struct_sets : Map[String, Bool],
  type_aliases : Map[String, @ir.TypeRef],
  pkg_imports : Map[String, String],
) -> Bool {
  match ty {
    Unit
    | Bool
    | U8
    | U16
    | U32
    | U64
    | I8
    | I16
    | I32
    | I64
    | F32
    | F64
    | Char
    | Str
    | TypeParam(_) => true
    Option(inner) | Array(inner) | Slice(inner) | FixedArray(inner, _) =>
      is_structurally_derivable_type(
        inner, enum_sets, struct_sets, type_aliases, pkg_imports,
      )
    Named("MutArrayView", [inner]) =>
      is_structurally_derivable_type(
        inner, enum_sets, struct_sets, type_aliases, pkg_imports,
      )
    Tuple(elems) => {
      for e in elems {
        if !is_structurally_derivable_type(
            e, enum_sets, struct_sets, type_aliases, pkg_imports,
          ) {
          return false
        }
      }
      true
    }
    Named(n, args) => {
      let q = rewrite_pkg_qualified(n, pkg_imports, Map([]))
      if enum_sets.contains(q) || struct_sets.contains(q) {
        if args.length() == 0 {
          return true
        }
        let mut ok = true
        for a in args {
          if !is_structurally_derivable_type(
              a, enum_sets, struct_sets, type_aliases, pkg_imports,
            ) {
            ok = false
          }
        }
        return ok
      }
      match type_aliases.get(q) {
        Some(target) =>
          is_structurally_derivable_type(
            target, enum_sets, struct_sets, type_aliases, pkg_imports,
          )
        None => false
      }
    }
    _ => false
  }
}

///|
fn is_show_derivable_enum(
  e : @ir.EnumDef,
  unit_enums : Map[String, Bool],
  type_aliases : Map[String, @ir.TypeRef],
  pkg_imports : Map[String, String],
) -> Bool {
  for v in e.variants {
    for t in v.tuple_fields {
      let is_tp = match t {
        @ir.Named(n, a) if a.length() == 0 && e.type_params.contains(n) => true
        @ir.TypeParam(_) => true
        _ => false
      }
      if !is_tp &&
        !is_show_derivable_type(t, unit_enums, type_aliases, pkg_imports) {
        return false
      }
    }
    for f in v.record_fields {
      let is_tp = match f.ty {
        @ir.Named(n, a) if a.length() == 0 && e.type_params.contains(n) => true
        @ir.TypeParam(_) => true
        _ => false
      }
      if !is_tp &&
        !is_show_derivable_type(f.ty, unit_enums, type_aliases, pkg_imports) {
        return false
      }
    }
  }
  true
}

///|
fn is_show_derivable_type(
  ty : @ir.TypeRef,
  unit_enums : Map[String, Bool],
  type_aliases : Map[String, @ir.TypeRef],
  pkg_imports : Map[String, String],
) -> Bool {
  match ty {
    Unit
    | Bool
    | U8
    | U16
    | U32
    | U64
    | I8
    | I16
    | I32
    | I64
    | F32
    | F64
    | Char
    | Str
    | TypeParam(_) => true
    Named(n, args) if args.length() == 0 => {
      let q = rewrite_pkg_qualified(n, pkg_imports, Map([]))
      if unit_enums.contains(q) {
        return true
      }
      match type_aliases.get(q) {
        Some(target) =>
          is_show_derivable_type(target, unit_enums, type_aliases, pkg_imports)
        None => false
      }
    }
    _ => false
  }
}

///|
fn synth_zero_default(
  ty : @ir.TypeRef,
  defaultable_structs : Map[String, Bool],
  pkg_imports : Map[String, String],
) -> String? {
  match ty {
    Unit => Some("()")
    Bool => Some("false")
    U8 => Some("b'\\x00'")
    U16 => Some("(0 : UInt16)")
    U32 => Some("0U")
    U64 => Some("0UL")
    I8 | I16 | I32 => Some("0")
    I64 => Some("0L")
    F32 => Some("Float::from_double(0.0)")
    F64 => Some("0.0")
    Str => Some("\"\"")
    Array(_) => Some("[]")
    Slice(elem) =>
      Some(
        "([] : Array[" +
        emit_type_with_imports(elem, pkg_imports) +
        "]).mut_view()",
      )
    Option(_) => Some("None")
    Named("Map", _) => Some("Map::new()")
    Named("Set", _) => Some("Set::new()")
    Named(n, args) if args.length() == 0 => {
      let q = rewrite_pkg_qualified(n, pkg_imports, Map([]))
      if defaultable_structs.contains(q) {
        Some(escape_type_name(q) + "::_bmoon_default()")
      } else {
        None
      }
    }
    _ => None
  }
}

///|
fn is_plain_struct_field_ref(
  ty : @ir.TypeRef,
  plain_structs : Map[String, Bool],
  type_aliases : Map[String, @ir.TypeRef],
  pkg_imports : Map[String, String],
) -> Bool {
  match ty {
    Named(n, args) if args.length() == 0 => {
      let q = rewrite_pkg_qualified(n, pkg_imports, Map([]))
      if plain_structs.contains(q) {
        return true
      }
      match type_aliases.get(q) {
        Some(target) =>
          is_plain_struct_field_ref(
            target, plain_structs, type_aliases, pkg_imports,
          )
        None => false
      }
    }
    _ => false
  }
}

///|
fn is_plain_eq_struct(
  s : @ir.StructDef,
  unit_enums : Map[String, Bool],
  plain_structs : Map[String, Bool],
  type_aliases : Map[String, @ir.TypeRef],
  pkg_imports : Map[String, String],
) -> Bool {
  if s.type_params.length() > 0 {
    return false
  }
  for f in s.fields {
    if !is_eq_derivable_type(
        f.ty,
        unit_enums,
        plain_structs,
        type_aliases,
        pkg_imports,
      ) {
      return false
    }
  }
  for t in s.tuple_fields {
    if !is_eq_derivable_type(
        t, unit_enums, plain_structs, type_aliases, pkg_imports,
      ) {
      return false
    }
  }
  true
}

///|
fn make_mod_path_expr(mod_name : String, sym : String) -> @ir.Expr {
  let parts : Array[String] = []
  let mut start = 0
  let n = mod_name.length()
  for i = 0; i < n; i = i + 1 {
    if mod_name.code_unit_at(i).to_int() == '.'.to_int() {
      parts.push(str_slice(mod_name, start, i))
      start = i + 1
    }
  }
  parts.push(str_slice(mod_name, start, n))
  let mut acc : @ir.Expr = @ir.Var(parts[0])
  for i = 1; i < parts.length(); i = i + 1 {
    acc = @ir.Field(acc, parts[i])
  }
  @ir.Field(acc, sym)
}

///|
fn qualify_ext_type_for_mod(
  ty : @ir.TypeRef,
  em_name : String,
  em_types : Map[String, Bool],
) -> @ir.TypeRef {
  match ty {
    @ir.Named(n, args) => {
      let qargs = args.map(fn(a) {
        qualify_ext_type_for_mod(a, em_name, em_types)
      })
      if !n.contains(".") && em_types.contains(n) {
        @ir.Named(em_name + "." + n, qargs)
      } else {
        @ir.Named(n, qargs)
      }
    }
    @ir.Array(elem) =>
      @ir.Array(qualify_ext_type_for_mod(elem, em_name, em_types))
    @ir.FixedArray(elem, len) =>
      @ir.FixedArray(qualify_ext_type_for_mod(elem, em_name, em_types), len)
    @ir.Tuple(elems) =>
      @ir.Tuple(
        elems.map(fn(e) { qualify_ext_type_for_mod(e, em_name, em_types) }),
      )
    @ir.Option(elem) =>
      @ir.Option(qualify_ext_type_for_mod(elem, em_name, em_types))
    @ir.Ref(elem) => @ir.Ref(qualify_ext_type_for_mod(elem, em_name, em_types))
    _ => ty
  }
}

///|
fn qualify_ext_expr(
  e : @ir.Expr,
  em_name : String,
  em_syms : Map[String, Bool],
  em_types : Map[String, Bool],
) -> @ir.Expr {
  match e {
    @ir.Var(name) =>
      if em_syms.contains(name) {
        make_mod_path_expr(em_name, name)
      } else {
        e
      }
    @ir.EnumCtor(enum_name, variant_name) =>
      if enum_name.length() > 0 &&
        !enum_name.contains(".") &&
        em_types.contains(enum_name) {
        @ir.EnumCtor(em_name + "." + enum_name, variant_name)
      } else if enum_name.length() == 0 && em_types.contains(variant_name) {
        @ir.EnumCtor(em_name, variant_name)
      } else {
        e
      }
    @ir.StructLit(name, fields, spread) => {
      let qname = if !name.contains(".") && em_types.contains(name) {
        em_name + "." + name
      } else {
        name
      }
      let qfields = fields.map(fn(f) {
        match f.1 {
          Some(v) =>
            (f.0, Some(qualify_ext_expr(v, em_name, em_syms, em_types)))
          None =>
            if em_syms.contains(f.0) {
              (f.0, Some(make_mod_path_expr(em_name, f.0)))
            } else {
              (f.0, None)
            }
        }
      })
      let qspread = spread.map(fn(s) {
        qualify_ext_expr(s, em_name, em_syms, em_types)
      })
      @ir.StructLit(qname, qfields, qspread)
    }
    @ir.Field(recv, fname) =>
      @ir.Field(qualify_ext_expr(recv, em_name, em_syms, em_types), fname)
    @ir.Unary(op, inner) =>
      @ir.Unary(op, qualify_ext_expr(inner, em_name, em_syms, em_types))
    @ir.Binary(op, a, b) =>
      @ir.Binary(
        op,
        qualify_ext_expr(a, em_name, em_syms, em_types),
        qualify_ext_expr(b, em_name, em_syms, em_types),
      )
    @ir.Call(callee, targs, args) =>
      @ir.Call(
        qualify_ext_expr(callee, em_name, em_syms, em_types),
        targs.map(fn(t) { qualify_ext_type_for_mod(t, em_name, em_types) }),
        args.map(fn(a) {
          { ..a, value: qualify_ext_expr(a.value, em_name, em_syms, em_types), }
        }),
      )
    @ir.Index(a, b) =>
      @ir.Index(
        qualify_ext_expr(a, em_name, em_syms, em_types),
        qualify_ext_expr(b, em_name, em_syms, em_types),
      )
    @ir.Cast(inner, ty) =>
      @ir.Cast(
        qualify_ext_expr(inner, em_name, em_syms, em_types),
        qualify_ext_type_for_mod(ty, em_name, em_types),
      )
    @ir.TupleExpr(es) =>
      @ir.TupleExpr(
        es.map(fn(x) { qualify_ext_expr(x, em_name, em_syms, em_types) }),
      )
    @ir.ArrayLit(es) =>
      @ir.ArrayLit(
        es.map(fn(x) { qualify_ext_expr(x, em_name, em_syms, em_types) }),
      )
    @ir.ArrayRepeat(a, b) =>
      @ir.ArrayRepeat(
        qualify_ext_expr(a, em_name, em_syms, em_types),
        qualify_ext_expr(b, em_name, em_syms, em_types),
      )
    @ir.Range(s, e2, inc) =>
      @ir.Range(
        s.map(fn(x) { qualify_ext_expr(x, em_name, em_syms, em_types) }),
        e2.map(fn(x) { qualify_ext_expr(x, em_name, em_syms, em_types) }),
        inc,
      )
    _ => e
  }
}

///|
fn build_emit_ctx(
  m : @ir.Module,
  pkg_imports : Map[String, String],
  pkg_renamed_consts : Map[String, String],
  ext_mods : Array[@ir.Module],
) -> EmitCtx {
  let error_types : Map[String, Bool] = Map([])
  let error_field_types : Map[String, @ir.TypeRef] = Map([])
  let error_has_payload : Map[String, Bool] = Map([])
  for e in m.errors {
    error_types[e.name] = true
    if e.fields.length() > 0 || e.tuple_fields.length() > 0 {
      error_has_payload[e.name] = true
    }
    for fd in e.fields {
      error_field_types[e.name + "." + fd.name] = fd.ty
    }
  }
  for f in m.functions {
    for err in f.errors {
      error_types[err] = true
      let q = rewrite_pkg_qualified(err, pkg_imports, Map([]))
      error_types[q] = true
    }
  }
  for s in m.structs {
    if error_types.contains(s.name) {
      if s.fields.length() > 0 || s.tuple_fields.length() > 0 {
        error_has_payload[s.name] = true
      }
      for fd in s.fields {
        error_field_types[s.name + "." + fd.name] = fd.ty
      }
    }
  }
  let struct_defs : Map[String, @ir.StructDef] = Map([])
  for s in m.structs {
    struct_defs[s.name] = s
  }
  let enum_defs : Map[String, Bool] = Map([])
  let enum_variant_types : Map[String, Array[@ir.TypeRef]] = Map([])
  let enum_variant_single_field : Map[String, String] = Map([])
  let enum_variant_record_field_types : Map[String, @ir.TypeRef] = Map([])
  let enum_variants : Map[String, Array[String]] = Map([])
  let enum_variant_has_payload : Map[String, Bool] = Map([])
  let enum_variant_record_fields : Map[String, Array[String]] = Map([])
  let unit_enums : Map[String, Bool] = Map([])
  for e in m.enums {
    enum_defs[e.name] = true
    let vnames : Array[String] = []
    if is_unit_only_enum(e) {
      unit_enums[e.name] = true
    }
    for v in e.variants {
      vnames.push(v.name)
      if v.tuple_fields.length() > 0 || v.record_fields.length() > 0 {
        enum_variant_has_payload[e.name + "::" + v.name] = true
      }
      if v.record_fields.length() > 0 {
        let rfs : Array[String] = []
        for rf in v.record_fields {
          rfs.push(rf.name)
        }
        enum_variant_record_fields[e.name + "::" + v.name] = rfs
      }
      if v.tuple_fields.length() > 0 {
        enum_variant_types[e.name + "::" + v.name] = v.tuple_fields
      }
      for rf in v.record_fields {
        enum_variant_record_field_types[e.name + "::" + v.name + "." + rf.name] = rf.ty
      }
      if v.tuple_fields.length() == 0 && v.record_fields.length() == 1 {
        enum_variant_single_field[e.name + "::" + v.name] = v.record_fields[0].name
      }
    }
    enum_variants[e.name] = vnames
  }
  let type_aliases : Map[String, @ir.TypeRef] = Map([])
  for ta in m.type_aliases {
    if ta.type_params.length() == 0 {
      type_aliases[ta.name] = ta.target
    }
  }
  let plain_structs : Map[String, Bool] = Map([])
  let mut ps_changed = true
  while ps_changed {
    ps_changed = false
    for s in m.structs {
      if !plain_structs.contains(s.name) &&
        !error_types.contains(s.name) &&
        s.fields.length() > 0 &&
        is_plain_eq_struct(
          s, unit_enums, plain_structs, type_aliases, pkg_imports,
        ) {
        plain_structs[s.name] = true
        ps_changed = true
      }
    }
  }
  let renamed_consts : Map[String, String] = Map([])
  for c in m.consts {
    let use_const = !c.is_mut &&
      starts_with_upper(c.name) &&
      (match c.value {
        Some(v) => is_const_literal(v)
        None => false
      }) &&
      (match c.ty {
        @ir.Slice(_) => false
        _ => true
      }) &&
      (match c.value {
        Some(@ir.BytesLit(_)) => false
        _ => true
      })
    if !use_const && starts_with_upper(c.name) {
      renamed_consts[c.name] = "c_" + c.name
    }
  }
  let fn_byte_slice_params : Map[String, Array[Bool]] = Map([])
  let fn_ref_params : Map[String, Array[Bool]] = Map([])
  let fn_param_types : Map[String, Array[@ir.TypeRef]] = Map([])
  let fn_param_defaults : Map[String, Array[@ir.Expr?]] = Map([])
  let fn_ret_types : Map[String, @ir.TypeRef] = Map([])
  let fn_has_errors : Map[String, Bool] = Map([])
  let fn_error_types : Map[String, Array[String]] = Map([])
  let fn_view_aliases : Map[String, String] = Map([])
  for f in m.functions {
    let key = match f.receiver {
      None => f.name
      Some(recv) => recv + "::" + f.name
    }
    let bs : Array[Bool] = []
    let rp : Array[Bool] = []
    let pt : Array[@ir.TypeRef] = []
    let pd : Array[@ir.Expr?] = []
    let mut has_slice_param = false
    for p in f.params {
      bs.push(p.ty == @ir.Array(@ir.U8))
      match p.ty {
        @ir.Slice(_) | @ir.Named("MutArrayView", _) => has_slice_param = true
        _ => ()
      }
      rp.push(p.pass_by_ref)
      pt.push(p.ty)
      pd.push(p.default_val)
    }
    fn_byte_slice_params[key] = bs
    fn_ref_params[key] = rp
    fn_param_types[key] = pt
    fn_param_defaults[key] = pd
    if f.ret_type != @ir.Infer {
      fn_ret_types[key] = f.ret_type
    }
    fn_has_errors[key] = f.errors.length() > 0
    fn_error_types[key] = f.errors
    let can_wrap = match f.receiver {
      Some(r) => !(enum_defs.contains(r) || error_types.contains(r))
      None => true
    }
    if f.is_pub && has_slice_param && can_wrap {
      let view_key = key + "__bmoon_view"
      fn_view_aliases[key] = view_key
      fn_byte_slice_params[view_key] = Array::make(pt.length(), false)
      fn_ref_params[view_key] = rp
      fn_param_types[view_key] = pt
      fn_param_defaults[view_key] = pd
      if f.ret_type != @ir.Infer {
        fn_ret_types[view_key] = f.ret_type
      }
      fn_has_errors[view_key] = f.errors.length() > 0
      fn_error_types[view_key] = f.errors
    }
  }
  for em in ext_mods {
    if em.name == m.name {
      continue
    }
    for f in em.functions {
      if !f.is_pub {
        continue
      }
      let mut can_wrap = true
      match f.receiver {
        Some(r) => {
          for e in em.errors {
            if e.name == r {
              can_wrap = false
            }
          }
          for e in em.enums {
            if e.name == r {
              can_wrap = false
            }
          }
        }
        None => ()
      }
      if !can_wrap {
        continue
      }
      let pt : Array[@ir.TypeRef] = []
      let rp : Array[Bool] = []
      let pd : Array[@ir.Expr?] = []
      let mut has_slice_param = false
      for p in f.params {
        pt.push(p.ty)
        rp.push(p.pass_by_ref)
        pd.push(p.default_val)
        match p.ty {
          @ir.Slice(_) | @ir.Named("MutArrayView", _) => has_slice_param = true
          _ => ()
        }
      }
      if !has_slice_param {
        continue
      }
      let dotted = match f.receiver {
        Some(r) => em.name + "." + r + "." + f.name
        None => em.name + "." + f.name
      }
      let q = rewrite_pkg_qualified(dotted, pkg_imports, Map([]))
      let alias_key = match f.receiver {
        Some(r) => {
          let local_t = rewrite_pkg_qualified(
            em.name + "." + r,
            pkg_imports,
            Map([]),
          )
          local_t + "::" + f.name
        }
        None => if q != dotted { q } else { dotted }
      }
      let view_key = alias_key + "__bmoon_view"
      fn_view_aliases[alias_key] = view_key
      fn_view_aliases[dotted] = view_key
      fn_byte_slice_params[view_key] = Array::make(pt.length(), false)
      fn_ref_params[view_key] = rp
      fn_param_types[view_key] = pt
      fn_param_defaults[view_key] = pd
      if f.ret_type != @ir.Infer {
        fn_ret_types[view_key] = f.ret_type
      }
      fn_has_errors[view_key] = f.errors.length() > 0
      fn_error_types[view_key] = f.errors
    }
  }
  let module_var_types : Map[String, @ir.TypeRef] = Map([])
  for c in m.consts {
    if c.ty != @ir.Infer {
      module_var_types[c.name] = c.ty
    } else {
      match c.value {
        Some(@ir.IntLit(s)) =>
          if s.has_suffix("u64") {
            module_var_types[c.name] = @ir.U64
          } else if s.has_suffix("i64") {
            module_var_types[c.name] = @ir.I64
          } else if s.has_suffix("u32") {
            module_var_types[c.name] = @ir.U32
          } else if s.has_suffix("u16") {
            module_var_types[c.name] = @ir.U16
          } else if s.has_suffix("u8") {
            module_var_types[c.name] = @ir.U8
          }
        Some(@ir.FloatLit(s)) =>
          module_var_types[c.name] = if s.has_suffix("f32") {
            @ir.F32
          } else {
            @ir.F64
          }
        Some(@ir.StringLit(_)) => module_var_types[c.name] = @ir.Str
        Some(@ir.BoolLit(_)) => module_var_types[c.name] = @ir.Bool
        _ => ()
      }
    }
  }
  // Populate cross-package metadata from imported sibling modules
  for em in ext_mods {
    if em.name == m.name {
      continue
    }
    let prefix = match pkg_imports.get(em.name) {
      Some(a) if a.length() > 0 => a + "."
      _ => continue
    }
    let em_types : Map[String, Bool] = Map([])
    let em_syms : Map[String, Bool] = Map([])
    for s in em.structs {
      em_types[s.name] = true
      em_syms[s.name] = true
      let sk = prefix + s.name
      if !struct_defs.contains(sk) {
        struct_defs[sk] = s
      }
    }
    for e in em.enums {
      em_types[e.name] = true
      em_syms[e.name] = true
      let ek = prefix + e.name
      if !enum_defs.contains(ek) {
        enum_defs[ek] = true
      }
      for v in e.variants {
        if v.tuple_fields.length() > 0 {
          let vk = ek + "::" + v.name
          if !enum_variant_types.contains(vk) {
            enum_variant_types[vk] = v.tuple_fields
          }
        }
      }
    }
    for er in em.errors {
      em_types[er.name] = true
      em_syms[er.name] = true
    }
    for ta in em.type_aliases {
      em_types[ta.name] = true
    }
    for c in em.consts {
      em_syms[c.name] = true
    }
    for f in em.functions {
      if f.receiver is None {
        em_syms[f.name] = true
      }
    }
    for f in em.functions {
      let key = match f.receiver {
        None => prefix + f.name
        Some(recv) => prefix + recv + "::" + f.name
      }
      if !fn_param_types.contains(key) {
        let bs : Array[Bool] = []
        let pt : Array[@ir.TypeRef] = []
        let pd : Array[@ir.Expr?] = []
        for p in f.params {
          bs.push(p.ty == @ir.Array(@ir.U8))
          pt.push(qualify_ext_type_for_mod(p.ty, em.name, em_types))
          pd.push(
            match p.default_val {
              Some(dv) => Some(qualify_ext_expr(dv, em.name, em_syms, em_types))
              None => None
            },
          )
        }
        fn_byte_slice_params[key] = bs
        fn_param_types[key] = pt
        fn_param_defaults[key] = pd
        if f.ret_type != @ir.Infer {
          fn_ret_types[key] = qualify_ext_type_for_mod(
            f.ret_type,
            em.name,
            em_types,
          )
        }
        fn_has_errors[key] = f.errors.length() > 0
        fn_error_types[key] = f.errors
      }
    }
    for c in em.consts {
      let ck = prefix + c.name
      if !module_var_types.contains(ck) && c.ty != @ir.Infer {
        module_var_types[ck] = c.ty
      }
    }
  }
  let ctx : EmitCtx = {
    error_types,
    error_field_types,
    struct_defs,
    plain_structs,
    immutable_plain_structs: Map([]),
    enum_defs,
    enum_variant_types,
    enum_variant_single_field,
    enum_variant_record_field_types,
    enum_variants,
    enum_variant_has_payload,
    enum_variant_record_fields,
    type_aliases,
    renamed_consts,
    pkg_renamed_consts,
    ref_params: Map([]),
    fn_byte_slice_params,
    fn_ref_params,
    fn_param_types,
    fn_param_defaults,
    fn_ret_types,
    fn_has_errors,
    fn_error_types,
    fn_view_aliases,
    module_var_types,
    var_types: Map([]),
    str_byte_locals: Map([]),
    type_params: Map([]),
    pkg_imports,
    cur_fn_returns_option: false,
    cur_fn_ret_type: @ir.Infer,
    cur_fn_has_errors: false,
    error_has_payload,
    in_try_catch: false,
    loop_defer_depth: 0,
    active_defers: [],
    uses_runtime: Ref(false),
    pat_enum_hint: Ref(""),
    expr_enum_hint: Ref(""),
  }
  // Fixed-point: promote any `mut` non-self param whose binding is directly
  // reassigned (or forwarded to a Ref param) to pass-by-Ref so mutations
  // propagate back to the caller.
  let mut changed = true
  while changed {
    changed = false
    for f in m.functions {
      match f.body {
        Some(blk) => {
          let key = match f.receiver {
            None => f.name
            Some(recv) => recv + "::" + f.name
          }
          match fn_ref_params.get(key) {
            Some(flags) => {
              let fn_vars : Map[String, @ir.TypeRef] = Map([])
              for p in f.params {
                if p.ty != @ir.Infer {
                  fn_vars[p.name] = p.ty
                }
              }
              let tmp_ctx : EmitCtx = { ..ctx, var_types: fn_vars, }
              for idx = 0; idx < f.params.length(); idx = idx + 1 {
                let p = f.params[idx]
                if idx < flags.length() &&
                  !flags[idx] &&
                  p.is_mut &&
                  p.name != "self" &&
                  block_directly_mutates_var(blk, p.name, tmp_ctx) {
                  flags[idx] = true
                  changed = true
                }
              }
            }
            None => ()
          }
        }
        None => ()
      }
    }
  }
  ctx
}

///|
fn emit_suberror_def(
  buf : StringBuilder,
  name : String,
  is_pub : Bool,
  fields : Array[@ir.FieldDef],
  tuple_fields : Array[@ir.TypeRef],
  derives : Array[String],
  pkg_imports : Map[String, String],
) -> Unit {
  let ename = escape_type_name(name)
  buf.write_string("\n///|\n")
  let has_eq = derive_names_contain(derives, "Eq")
  let has_show = derive_names_contain(derives, "Show")
  if has_show {
    buf.write_string("#warnings(\"-deprecated_syntax\")\n")
  }
  if has_eq && has_show {
    buf.write_string("#derive(Eq, Show)\n")
  } else if has_eq {
    buf.write_string("#derive(Eq)\n")
  } else if has_show {
    buf.write_string("#derive(Show)\n")
  }
  if is_pub {
    buf.write_string("pub ")
  }
  buf.write_string("suberror ")
  buf.write_string(ename)
  if fields.length() > 0 {
    buf.write_string(" {\n  ")
    buf.write_string(ename)
    buf.write_char('(')
    for i = 0; i < fields.length(); i = i + 1 {
      if i > 0 {
        buf.write_string(", ")
      }
      buf.write_string(escape_ident(fields[i].name))
      buf.write_string("~ : ")
      buf.write_string(emit_type_with_imports(fields[i].ty, pkg_imports))
    }
    buf.write_string(")\n}\n")
  } else if tuple_fields.length() > 0 {
    buf.write_string(" {\n  ")
    buf.write_string(ename)
    buf.write_char('(')
    for i = 0; i < tuple_fields.length(); i = i + 1 {
      if i > 0 {
        buf.write_string(", ")
      }
      buf.write_string(emit_type_with_imports(tuple_fields[i], pkg_imports))
    }
    buf.write_string(")\n}\n")
  } else {
    buf.write_string(" {\n  ")
    buf.write_string(ename)
    buf.write_string("\n}\n")
  }
}

///|
fn collect_mutated_fields_expr(e : @ir.Expr, out : Map[String, Bool]) -> Unit {
  match e {
    Call(callee, _, args) => {
      collect_mutated_fields_expr(callee, out)
      for a in args {
        collect_mutated_fields_expr(a.value, out)
      }
    }
    Unary(_, inner)
    | Field(inner, _)
    | Cast(inner, _)
    | IsPattern(inner, _)
    | TryResult(inner)
    | Raise(inner)
    | Propagate(inner)
    | Assert(inner)
    | Perform(inner) => collect_mutated_fields_expr(inner, out)
    Binary(_, a, b) | Index(a, b) | ArrayRepeat(a, b) => {
      collect_mutated_fields_expr(a, out)
      collect_mutated_fields_expr(b, out)
    }
    TupleExpr(es) | ArrayLit(es) =>
      for x in es {
        collect_mutated_fields_expr(x, out)
      }
    BlockExpr(blk) | LoopExpr(_, blk) | WithContext(_, blk) =>
      collect_mutated_fields_block(blk, out)
    If(c, tb, eb) | IfLet(_, c, tb, eb) => {
      collect_mutated_fields_expr(c, out)
      collect_mutated_fields_block(tb, out)
      match eb {
        Some(x) => collect_mutated_fields_expr(x, out)
        None => ()
      }
    }
    Match(scrut, arms) => {
      collect_mutated_fields_expr(scrut, out)
      for arm in arms {
        collect_mutated_fields_expr(arm.body, out)
      }
    }
    TryCatch(blk, arms) => {
      collect_mutated_fields_block(blk, out)
      for arm in arms {
        collect_mutated_fields_expr(arm.body, out)
      }
    }
    WhileExpr(_, c, blk) => {
      collect_mutated_fields_expr(c, out)
      collect_mutated_fields_block(blk, out)
    }
    ForExpr(_, _, c, blk, eb) => {
      collect_mutated_fields_expr(c, out)
      collect_mutated_fields_block(blk, out)
      match eb {
        Some(b) => collect_mutated_fields_block(b, out)
        None => ()
      }
    }
    Closure(_, _, body) => collect_mutated_fields_expr(body, out)
    _ => ()
  }
}

///|
fn collect_mutated_fields_block(
  blk : @ir.Block,
  out : Map[String, Bool],
) -> Unit {
  for stmt in blk.stmts {
    match stmt {
      Assign(_, lhs, rhs) => {
        match lhs {
          Field(_, fname) => out[fname] = true
          _ => ()
        }
        collect_mutated_fields_expr(lhs, out)
        collect_mutated_fields_expr(rhs, out)
      }
      Let(_, _, _, init_opt, else_opt) => {
        match init_opt {
          Some(e) => collect_mutated_fields_expr(e, out)
          None => ()
        }
        match else_opt {
          Some(b) => collect_mutated_fields_block(b, out)
          None => ()
        }
      }
      TryFinally(_, body, defers) => {
        collect_mutated_fields_block(body, out)
        for d in defers {
          collect_mutated_fields_expr(d, out)
        }
      }
      Return(e_opt) | Break(_, e_opt) =>
        match e_opt {
          Some(e) => collect_mutated_fields_expr(e, out)
          None => ()
        }
      While(_, c, b) | WhileLet(_, _, c, b) | For(_, _, c, b) => {
        collect_mutated_fields_expr(c, out)
        collect_mutated_fields_block(b, out)
      }
      Loop(_, b) => collect_mutated_fields_block(b, out)
      ExprStmt(e) => collect_mutated_fields_expr(e, out)
      Continue(_) => ()
    }
  }
}

///|
/// Emit Pure MoonBit source code from a Core IR module.
pub fn emit_module(m : @ir.Module) -> String {
  emit_module_with_imports(m, Map([]))
}

///|
/// Emit Pure MoonBit source code from a Core IR module with cross-package import aliases.
pub fn emit_module_with_imports(
  m : @ir.Module,
  pkg_imports : Map[String, String],
) -> String {
  emit_module_with_imports_and_consts(m, pkg_imports, Map([]))
}

///|
/// Emit Pure MoonBit source code with cross-package import aliases and renamed const mappings.
pub fn emit_module_with_imports_and_consts(
  m : @ir.Module,
  pkg_imports : Map[String, String],
  pkg_renamed_consts : Map[String, String],
) -> String {
  emit_module_with_ext(m, pkg_imports, pkg_renamed_consts, [])
}

///|
/// Emit Pure MoonBit source code with cross-package import aliases, renamed consts, and sibling IR modules.
pub fn emit_module_with_ext(
  m : @ir.Module,
  pkg_imports : Map[String, String],
  pkg_renamed_consts : Map[String, String],
  ext_mods : Array[@ir.Module],
) -> String {
  emit_module_with_ext_info(m, pkg_imports, pkg_renamed_consts, ext_mods).code
}

///|
/// Return true if a Blood test body references root module `js`.
pub fn test_uses_root_js(t : @ir.TestDef) -> Bool {
  block_uses_root_js(t.body)
}

///|
fn deterministic_test_seeds(ty : @ir.TypeRef) -> Array[String]? {
  match ty {
    @ir.U64 =>
      Some([
        "0UL", "1UL", "2UL", "42UL", "0x9e3779b97f4a7c15UL", "0xbf58476d1ce4e5b9UL",
        "0x94d049bb133111ebUL", "0xffffffffffffffffUL",
      ])
    @ir.I64 =>
      Some([
        "0L", "1L", "-1L", "42L", "0x7fffffffffffffffL", "-0x7fffffffffffffffL",
      ])
    @ir.U32 => Some(["0U", "1U", "2U", "42U", "0x9e3779b9U", "0xffffffffU"])
    @ir.I32 => Some(["0", "1", "-1", "42", "2147483647", "-2147483648"])
    @ir.Bool => Some(["false", "true"])
    _ => None
  }
}

///|
fn join_comma(xs : Array[String]) -> String {
  let b = StringBuilder()
  for i = 0; i < xs.length(); i = i + 1 {
    if i > 0 {
      b.write_string(", ")
    }
    b.write_string(xs[i])
  }
  b.to_string()
}

///|
fn enum_type_needs_clone(ty : @ir.TypeRef, ctx : EmitCtx) -> Bool {
  match ty {
    @ir.Array(_) | @ir.FixedArray(_, _) => true
    @ir.Named(n, _) =>
      ctx.enum_defs.contains(n) || !ctx.plain_structs.contains(n)
    _ => false
  }
}

///|
fn enum_clone_expr(v : String, ty : @ir.TypeRef, ctx : EmitCtx) -> String {
  match ty {
    @ir.Array(elem) =>
      if enum_type_needs_clone(elem, ctx) {
        v + ".map(fn(_x) { " + enum_clone_expr("_x", elem, ctx) + " })"
      } else {
        v + ".copy()"
      }
    @ir.FixedArray(elem, _) =>
      if enum_type_needs_clone(elem, ctx) {
        v + ".map(fn(_x) { " + enum_clone_expr("_x", elem, ctx) + " })"
      } else {
        v
      }
    @ir.Named(n, _) =>
      if ctx.enum_defs.contains(n) {
        v + ".clone()"
      } else if ctx.plain_structs.contains(n) {
        v + "._bmoon_copy()"
      } else if ctx.struct_defs.contains(n) {
        v + ".clone()"
      } else {
        v
      }
    _ => v
  }
}

///|
/// Emit Pure MoonBit source code and discovered dependency metadata (such as `@runtime` usage).
pub fn emit_module_with_ext_info(
  m : @ir.Module,
  pkg_imports : Map[String, String],
  pkg_renamed_consts : Map[String, String],
  ext_mods : Array[@ir.Module],
  emit_unverified_wrapper? : Bool = true,
) -> EmittedModule {
  let ctx = build_emit_ctx(m, pkg_imports, pkg_renamed_consts, ext_mods)
  let mutated_fields : Map[String, Bool] = Map([])
  for f in m.functions {
    match f.body {
      Some(blk) => collect_mutated_fields_block(blk, mutated_fields)
      None => ()
    }
  }
  for t in m.tests {
    collect_mutated_fields_block(t.body, mutated_fields)
  }
  for em in ext_mods {
    if em.name == m.name {
      continue
    }
    for f in em.functions {
      match f.body {
        Some(blk) => collect_mutated_fields_block(blk, mutated_fields)
        None => ()
      }
    }
  }
  let immutable_plain_structs : Map[String, Bool] = Map([])
  let mut ips_changed = true
  while ips_changed {
    ips_changed = false
    for s in m.structs {
      if ctx.plain_structs.contains(s.name) &&
        !immutable_plain_structs.contains(s.name) {
        let mut ok = true
        for fd in s.fields {
          if (s.is_pub && fd.is_pub) || mutated_fields.contains(fd.name) {
            ok = false
            break
          }
          if is_plain_struct_field_ref(
              fd.ty,
              ctx.plain_structs,
              ctx.type_aliases,
              pkg_imports,
            ) &&
            !is_plain_struct_field_ref(
              fd.ty,
              immutable_plain_structs,
              ctx.type_aliases,
              pkg_imports,
            ) {
            ok = false
            break
          }
        }
        if ok {
          immutable_plain_structs[s.name] = true
          ips_changed = true
        }
      }
    }
  }
  let ctx : EmitCtx = { ..ctx, immutable_plain_structs, }
  let buf = StringBuilder()
  buf.write_string("// Generated by bmoon from module: ")
  buf.write_string(m.name)
  buf.write_char('\n')
  // Errors -> suberror
  for e in m.errors {
    emit_suberror_def(
      buf,
      e.name,
      e.is_pub,
      e.fields,
      e.tuple_fields,
      [],
      pkg_imports,
    )
  }
  // Type aliases
  for ta in m.type_aliases {
    buf.write_string("\n///|\n")
    if ta.is_pub {
      buf.write_string("pub ")
    }
    buf.write_string("type ")
    buf.write_string(ta.name)
    emit_type_params(buf, ta.type_params)
    buf.write_string(" = ")
    buf.write_string(emit_type_with_imports(ta.target, pkg_imports))
    buf.write_char('\n')
  }
  let unit_enums : Map[String, Bool] = Map([])
  for e in m.enums {
    if is_unit_only_enum(e) {
      unit_enums[e.name] = true
    }
  }
  let eq_structs : Map[String, Bool] = Map([])
  ctx.plain_structs.each(fn(k, v) { eq_structs[k] = v })
  let mut eq_changed = true
  while eq_changed {
    eq_changed = false
    for s in m.structs {
      if !eq_structs.contains(s.name) &&
        !ctx.error_types.contains(s.name) &&
        is_general_eq_struct(
          s,
          unit_enums,
          eq_structs,
          ctx.type_aliases,
          pkg_imports,
        ) {
        eq_structs[s.name] = true
        eq_changed = true
      }
    }
  }
  // Upstream `@derive(Eq, Show)` declarations: emit Eq/Show for enums and
  // structs whose fields are structurally derivable (MoonBit derives the
  // impls). Computed as a fixpoint so enums referencing each other work.
  let derive_eq_enums : Map[String, Bool] = Map([])
  let derive_show_enums : Map[String, Bool] = Map([])
  let derive_eq_structs : Map[String, Bool] = Map([])
  let derive_show_structs : Map[String, Bool] = Map([])
  let mut d_changed = true
  while d_changed {
    d_changed = false
    for e in m.enums {
      if ctx.error_types.contains(e.name) {
        continue
      }
      let want_eq = derive_names_contain(e.derives, "Eq") ||
        is_unit_only_enum(e)
      let want_show = derive_names_contain(e.derives, "Show") ||
        is_unit_only_enum(e)
      let mut fields_ok = true
      for v in e.variants {
        for t in v.tuple_fields {
          if !is_structurally_derivable_type(
              t,
              derive_eq_enums,
              derive_eq_structs,
              ctx.type_aliases,
              pkg_imports,
            ) {
            fields_ok = false
          }
        }
        for f in v.record_fields {
          if !is_structurally_derivable_type(
              f.ty,
              derive_eq_enums,
              derive_eq_structs,
              ctx.type_aliases,
              pkg_imports,
            ) {
            fields_ok = false
          }
        }
      }
      if fields_ok {
        if want_eq && !derive_eq_enums.contains(e.name) {
          derive_eq_enums[e.name] = true
          d_changed = true
        }
        if want_show && !derive_show_enums.contains(e.name) {
          derive_show_enums[e.name] = true
          d_changed = true
        }
      }
    }
    for st in m.structs {
      if ctx.error_types.contains(st.name) {
        continue
      }
      let want_eq = derive_names_contain(st.derives, "Eq")
      let want_show = derive_names_contain(st.derives, "Show")
      let mut fields_ok = true
      for fd in st.fields {
        if !is_structurally_derivable_type(
            fd.ty,
            derive_eq_enums,
            derive_eq_structs,
            ctx.type_aliases,
            pkg_imports,
          ) {
          fields_ok = false
        }
      }
      for t in st.tuple_fields {
        if !is_structurally_derivable_type(
            t,
            derive_eq_enums,
            derive_eq_structs,
            ctx.type_aliases,
            pkg_imports,
          ) {
          fields_ok = false
        }
      }
      if fields_ok {
        if want_eq && !derive_eq_structs.contains(st.name) {
          derive_eq_structs[st.name] = true
          d_changed = true
        }
        if want_show && !derive_show_structs.contains(st.name) {
          derive_show_structs[st.name] = true
          d_changed = true
        }
      }
    }
  }
  let defaultable_structs : Map[String, Bool] = Map([])
  let mut def_changed = true
  while def_changed {
    def_changed = false
    for s in m.structs {
      if !defaultable_structs.contains(s.name) &&
        !ctx.error_types.contains(s.name) &&
        s.type_params.length() == 0 &&
        s.fields.length() > 0 {
        let mut ok = true
        for fd in s.fields {
          match fd.default_val {
            Some(_) => ()
            None =>
              match
                synth_zero_default(fd.ty, defaultable_structs, pkg_imports) {
                Some(_) => ()
                None => {
                  ok = false
                  break
                }
              }
          }
        }
        if ok {
          defaultable_structs[s.name] = true
          def_changed = true
        }
      }
    }
  }
  // Structs (or suberror if used in `fails` clauses)
  for s in m.structs {
    if ctx.error_types.contains(s.name) && s.type_params.length() == 0 {
      emit_suberror_def(
        buf,
        s.name,
        s.is_pub,
        s.fields,
        s.tuple_fields,
        s.derives,
        pkg_imports,
      )
      continue
    }
    buf.write_string("\n///|\n")
    if ctx.plain_structs.contains(s.name) {
      buf.write_string("#derive(Eq, Hash)\n")
      if derive_show_structs.contains(s.name) {
        buf.write_string("#warnings(\"-deprecated_syntax\")\n")
        buf.write_string("#derive(Show)\n")
      }
    } else if eq_structs.contains(s.name) {
      if s.type_params.length() > 0 {
        buf.write_string("#derive(Eq, Show)\n")
      } else {
        buf.write_string("#derive(Eq)\n")
      }
    } else if derive_eq_structs.contains(s.name) {
      if derive_show_structs.contains(s.name) {
        buf.write_string("#warnings(\"-deprecated_syntax\")\n")
        buf.write_string("#derive(Eq, Show)\n")
      } else {
        buf.write_string("#derive(Eq)\n")
      }
    } else if derive_show_structs.contains(s.name) {
      buf.write_string("#warnings(\"-deprecated_syntax\")\n")
      buf.write_string("#derive(Show)\n")
    }
    buf.write_string("pub(all) ")
    buf.write_string("struct ")
    buf.write_string(escape_type_name(s.name))
    emit_type_params(buf, s.type_params)
    buf.write_string(" {\n")
    if s.fields.length() > 0 {
      let is_imm = ctx.immutable_plain_structs.contains(s.name)
      for f in s.fields {
        if is_imm {
          buf.write_string("  ")
        } else {
          buf.write_string("  mut ")
        }
        buf.write_string(escape_ident(f.name))
        buf.write_string(" : ")
        buf.write_string(emit_type_with_imports(f.ty, pkg_imports))
        buf.write_char('\n')
      }
    } else {
      for i = 0; i < s.tuple_fields.length(); i = i + 1 {
        buf.write_string("  mut f")
        buf.write_string(i.to_string())
        buf.write_string(" : ")
        buf.write_string(emit_type_with_imports(s.tuple_fields[i], pkg_imports))
        buf.write_char('\n')
      }
    }
    buf.write_string("}\n")
    if ctx.plain_structs.contains(s.name) {
      let sname = escape_type_name(s.name)
      buf.write_string("\n///|\npub fn ")
      buf.write_string(sname)
      buf.write_string("::_bmoon_copy(self : ")
      buf.write_string(sname)
      buf.write_string(") -> ")
      buf.write_string(sname)
      buf.write_string(" {\n  ")
      buf.write_string(sname)
      buf.write_string("::{ ")
      for i = 0; i < s.fields.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        let fn_i = escape_ident(s.fields[i].name)
        buf.write_string(fn_i)
        buf.write_string(": self.")
        buf.write_string(fn_i)
        if is_plain_struct_field_ref(
            s.fields[i].ty,
            ctx.plain_structs,
            ctx.type_aliases,
            pkg_imports,
          ) {
          buf.write_string("._bmoon_copy()")
        }
      }
      buf.write_string(" }\n}\n")
    }
    if !ctx.fn_param_types.contains(s.name + "::clone") && s.fields.length() > 0 {
      let sname = escape_type_name(s.name)
      buf.write_string("\n///|\npub fn")
      emit_type_params(buf, s.type_params)
      buf.write_char(' ')
      buf.write_string(sname)
      buf.write_string("::clone(self : ")
      buf.write_string(sname)
      emit_type_params(buf, s.type_params)
      buf.write_string(") -> ")
      buf.write_string(sname)
      emit_type_params(buf, s.type_params)
      buf.write_string(" {\n  ")
      buf.write_string(sname)
      buf.write_string("::{ ")
      for i = 0; i < s.fields.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        let fd = s.fields[i]
        let fn_i = escape_ident(fd.name)
        buf.write_string(fn_i)
        buf.write_string(": self.")
        buf.write_string(fn_i)
        match fd.ty {
          @ir.Array(inner) | @ir.FixedArray(inner, _) =>
            match inner {
              @ir.Named(n, _) if ctx.enum_defs.contains(n) &&
                !ctx.error_types.contains(n) =>
                buf.write_string(".map(fn(_x) { _x.clone() })")
              @ir.Array(_) => buf.write_string(".copy()")
              _ => buf.write_string(".copy()")
            }
          @ir.Named("Map", _) | @ir.Named("Set", _) =>
            buf.write_string(".copy()")
          @ir.Named(n, _) if ctx.enum_defs.contains(n) &&
            !ctx.error_types.contains(n) => buf.write_string(".clone()")
          @ir.Option(inner) =>
            match inner {
              @ir.Named(n, _) if ctx.enum_defs.contains(n) &&
                !ctx.error_types.contains(n) =>
                buf.write_string(".map(fn(_x) { _x.clone() })")
              _ => ()
            }
          _ =>
            if is_plain_struct_field_ref(
                fd.ty,
                ctx.plain_structs,
                ctx.type_aliases,
                pkg_imports,
              ) {
              buf.write_string("._bmoon_copy()")
            }
        }
      }
      buf.write_string(" }\n}\n")
    }
    if defaultable_structs.contains(s.name) {
      let sname = escape_type_name(s.name)
      buf.write_string("\n///|\npub fn ")
      buf.write_string(sname)
      buf.write_string("::_bmoon_default() -> ")
      buf.write_string(sname)
      buf.write_string(" {\n  ")
      buf.write_string(sname)
      buf.write_string("::{ ")
      for i = 0; i < s.fields.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        let fd = s.fields[i]
        buf.write_string(escape_ident(fd.name))
        buf.write_string(": ")
        match fd.default_val {
          Some(dv) => emit_expr_with_hint(buf, dv, fd.ty, 1, ctx, false)
          None =>
            match synth_zero_default(fd.ty, defaultable_structs, pkg_imports) {
              Some(zs) => buf.write_string(zs)
              None => buf.write_string("abort(\"default\")")
            }
        }
      }
      buf.write_string(" }\n}\n")
      if s.name == "ScriptCache" {
        buf.write_string(
          "\n///|\npub impl @runtime.WebDefault for ScriptCache with web_default() {\n  ScriptCache::_bmoon_default()\n}\n",
        )
      }
    }
  }
  // Enums
  for e in m.enums {
    if ctx.error_types.contains(e.name) {
      buf.write_string("\n///|\n")
      let has_eq = derive_names_contain(e.derives, "Eq")
      let has_show = derive_names_contain(e.derives, "Show")
      if has_show {
        buf.write_string("#warnings(\"-deprecated_syntax\")\n")
      }
      if has_eq && has_show {
        buf.write_string("#derive(Eq, Show)\n")
      } else if has_eq {
        buf.write_string("#derive(Eq)\n")
      } else if has_show {
        buf.write_string("#derive(Show)\n")
      }
      buf.write_string("pub(all) suberror ")
      buf.write_string(escape_type_name(e.name))
      emit_type_params(buf, e.type_params)
      buf.write_string(" {\n")
      for v in e.variants {
        buf.write_string("  ")
        buf.write_string(v.name)
        if v.tuple_fields.length() > 0 {
          buf.write_char('(')
          for i = 0; i < v.tuple_fields.length(); i = i + 1 {
            if i > 0 {
              buf.write_string(", ")
            }
            buf.write_string(
              emit_type_with_imports(v.tuple_fields[i], pkg_imports),
            )
          }
          buf.write_char(')')
        } else if v.record_fields.length() > 0 {
          buf.write_char('(')
          for i = 0; i < v.record_fields.length(); i = i + 1 {
            if i > 0 {
              buf.write_string(", ")
            }
            buf.write_string(escape_ident(v.record_fields[i].name))
            buf.write_string("~ : ")
            buf.write_string(
              emit_type_with_imports(v.record_fields[i].ty, pkg_imports),
            )
          }
          buf.write_char(')')
        }
        buf.write_char('\n')
      }
      buf.write_string("}\n")
      continue
    }
    buf.write_string("\n///|\n")
    if is_unit_only_enum(e) {
      buf.write_string("#derive(Eq, Show, Hash)\n")
    } else if is_show_derivable_enum(
        e,
        unit_enums,
        ctx.type_aliases,
        pkg_imports,
      ) {
      buf.write_string("#derive(Eq, Show, Hash)\n")
    } else if derive_eq_enums.contains(e.name) {
      if derive_show_enums.contains(e.name) {
        buf.write_string("#warnings(\"-deprecated_syntax\")\n")
        buf.write_string("#derive(Eq, Show)\n")
      } else {
        buf.write_string("#derive(Eq)\n")
      }
    } else if derive_show_enums.contains(e.name) {
      buf.write_string("#warnings(\"-deprecated_syntax\")\n")
      buf.write_string("#derive(Show)\n")
    }
    buf.write_string("pub(all) ")
    buf.write_string("enum ")
    buf.write_string(escape_type_name(e.name))
    emit_type_params(buf, e.type_params)
    buf.write_string(" {\n")
    for v in e.variants {
      buf.write_string("  ")
      buf.write_string(v.name)
      if v.tuple_fields.length() > 0 {
        buf.write_char('(')
        for i = 0; i < v.tuple_fields.length(); i = i + 1 {
          if i > 0 {
            buf.write_string(", ")
          }
          buf.write_string(
            emit_type_with_imports(v.tuple_fields[i], pkg_imports),
          )
        }
        buf.write_char(')')
      } else if v.record_fields.length() > 0 {
        buf.write_char('(')
        for i = 0; i < v.record_fields.length(); i = i + 1 {
          if i > 0 {
            buf.write_string(", ")
          }
          buf.write_string(escape_ident(v.record_fields[i].name))
          buf.write_string("~ : ")
          buf.write_string(
            emit_type_with_imports(v.record_fields[i].ty, pkg_imports),
          )
        }
        buf.write_char(')')
      }
      buf.write_char('\n')
    }
    buf.write_string("}\n")
    // Deep-copy helper for enums: MoonBit enums are reference values and
    // Blood `enum.clone()` must not alias the receiver's arrays.
    if !ctx.error_types.contains(e.name) &&
      !ctx.fn_param_types.contains(e.name + "::clone") {
      let en = escape_type_name(e.name)
      buf.write_string("\n///|\npub fn " + en + "::clone(self : " + en + ") -> " + en + " {\n  match self {\n")
      for v in e.variants {
        buf.write_string("    " + en + "::" + v.name)
        if v.tuple_fields.length() > 0 {
          buf.write_char('(')
          for i = 0; i < v.tuple_fields.length(); i = i + 1 {
            if i > 0 {
              buf.write_string(", ")
            }
            buf.write_string("_f" + i.to_string())
          }
          buf.write_string(") => " + en + "::" + v.name + "(")
          for i = 0; i < v.tuple_fields.length(); i = i + 1 {
            if i > 0 {
              buf.write_string(", ")
            }
            buf.write_string(
              enum_clone_expr("_f" + i.to_string(), v.tuple_fields[i], ctx),
            )
          }
          buf.write_string(")\n")
        } else if v.record_fields.length() > 0 {
          let arm_vals : Array[String] = []
          for i = 0; i < v.record_fields.length(); i = i + 1 {
            let f = v.record_fields[i]
            arm_vals.push(escape_ident(f.name) + "=_f" + i.to_string())
          }
          buf.write_string("(" + join_comma(arm_vals) + ") => " + en + "::" + v.name)
          buf.write_char('(')
          for i = 0; i < v.record_fields.length(); i = i + 1 {
            if i > 0 {
              buf.write_string(", ")
            }
            let f = v.record_fields[i]
            buf.write_string(escape_ident(f.name) + "=")
            buf.write_string(enum_clone_expr("_f" + i.to_string(), f.ty, ctx))
          }
          buf.write_string(")\n")
        } else {
          buf.write_string(" => " + en + "::" + v.name + "\n")
        }
      }
      buf.write_string("  }\n}\n")
    }
  }
  // Services -> trait
  for svc in m.services {
    buf.write_string("\n///|\n")
    if svc.is_pub {
      buf.write_string("pub(open) ")
    }
    buf.write_string("trait ")
    buf.write_string(svc.name)
    buf.write_string(" {\n")
    for meth in svc.methods {
      buf.write_string("  ")
      emit_func_sig(buf, meth, true, pkg_imports, [], false, "")
      buf.write_char('\n')
    }
    buf.write_string("}\n")
  }
  // Traits -> trait
  for tr in m.traits {
    buf.write_string("\n///|\n")
    if tr.is_pub {
      buf.write_string("pub(open) ")
    }
    buf.write_string("trait ")
    buf.write_string(escape_type_name(tr.name))
    buf.write_string(" {\n")
    for meth in tr.methods {
      buf.write_string("  ")
      emit_trait_method_sig(buf, meth, pkg_imports)
      buf.write_char('\n')
    }
    buf.write_string("}\n")
  }
  // Trait Impls -> impl Trait for Target with method
  for imp in m.impls {
    let target_s = emit_type_with_imports(imp.target_ty, pkg_imports)
    let mapped_trait = match imp.trait_name {
      "std.Eq" => Some("Eq")
      "std.Hash" => Some("Hash")
      _ => None
    }
    let tr_name = match mapped_trait {
      Some(t) => t
      None => escape_type_name(imp.trait_name)
    }
    for meth in imp.methods {
      buf.write_string("\n///|\n")
      if mapped_trait is None {
        buf.write_string("pub impl ")
      } else {
        buf.write_string("impl ")
      }
      buf.write_string(tr_name)
      buf.write_string(" for ")
      buf.write_string(target_s)
      buf.write_string(" with ")
      buf.write_string(
        if imp.trait_name == "std.Eq" && meth.name == "eq" {
          "equal"
        } else {
          escape_ident(meth.name)
        },
      )
      buf.write_char('(')
      for idx = 0; idx < meth.params.length(); idx = idx + 1 {
        if idx > 0 {
          buf.write_string(", ")
        }
        buf.write_string(escape_ident(meth.params[idx].name))
      }
      buf.write_string(") {\n")
      let fn_refs : Map[String, Bool] = Map([])
      let fn_vars : Map[String, @ir.TypeRef] = Map([])
      for p in meth.params {
        if p.pass_by_ref {
          fn_refs[p.name] = true
        }
        if p.ty != @ir.Infer {
          fn_vars[p.name] = p.ty
        }
      }
      let cur_fn_returns_option = match meth.ret_type {
        @ir.Option(_) => true
        _ => false
      }
      let cur_fn_has_errors = meth.errors.length() > 0
      let fn_ctx : EmitCtx = {
        ..ctx,
        ref_params: fn_refs,
        var_types: fn_vars,
        cur_fn_returns_option,
        cur_fn_ret_type: meth.ret_type,
        cur_fn_has_errors,
      }
      match meth.body {
        Some(blk) => emit_block_stmts(buf, blk, 1, fn_ctx)
        None => buf.write_string("  abort(\"unimplemented\")\n")
      }
      buf.write_string("}\n")
    }
  }
  // Consts / Statics
  for c in m.consts {
    buf.write_string("\n///|\n")
    let use_const = !c.is_mut &&
      starts_with_upper(c.name) &&
      (match c.value {
        Some(v) => is_const_literal(v)
        None => false
      }) &&
      (match c.ty {
        @ir.Slice(_) => false
        _ => true
      }) &&
      (match c.value {
        Some(@ir.BytesLit(_)) => false
        _ => true
      })
    if use_const {
      if c.is_pub {
        buf.write_string("pub ")
      }
      buf.write_string("const ")
      buf.write_string(c.name)
    } else {
      if c.is_pub && !c.is_mut {
        buf.write_string("pub ")
      }
      buf.write_string("let ")
      if c.is_mut {
        buf.write_string("mut ")
      }
      match ctx.renamed_consts.get(c.name) {
        Some(renamed) => buf.write_string(renamed)
        None => buf.write_string(escape_ident(c.name))
      }
    }
    if c.ty != @ir.Infer {
      buf.write_string(" : ")
      buf.write_string(emit_const_type(c.ty, c.value, pkg_imports))
    }
    buf.write_string(" = ")
    match c.value {
      Some(v) =>
        match c.ty {
          @ir.Slice(elem) if elem == @ir.U8 => {
            buf.write_string("@runtime.to_byte_view(")
            emit_expr(buf, v, 0, ctx)
            buf.write_char(')')
          }
          _ => emit_expr(buf, v, 0, ctx)
        }
      None => buf.write_string("abort(\"uninitialized\")")
    }
    buf.write_char('\n')
  }
  // Functions
  for f in m.functions {
    let fkey = match f.receiver {
      None => f.name
      Some(recv) => recv + "::" + f.name
    }
    let f_ref_flags : Array[Bool] = match ctx.fn_ref_params.get(fkey) {
      Some(fl) => fl
      None => []
    }
    let mut has_slice_param = false
    for p in f.params {
      match p.ty {
        @ir.Slice(_) | @ir.Named("MutArrayView", _) => has_slice_param = true
        _ => ()
      }
    }
    let can_wrap = match f.receiver {
      Some(r) => !(ctx.enum_defs.contains(r) || ctx.error_types.contains(r))
      None => true
    }
    let wrap_api = f.is_pub && has_slice_param && can_wrap
    if wrap_api {
      emit_slice_api_wrapper(buf, f, pkg_imports, f_ref_flags)
    }
    buf.write_string("\n///|\n")
    let view_suffix = if wrap_api { "__bmoon_view" } else { "" }
    emit_func_sig(buf, f, false, pkg_imports, f_ref_flags, false, view_suffix)
    buf.write_string(" {\n")
    let fn_refs : Map[String, Bool] = Map([])
    let fn_vars : Map[String, @ir.TypeRef] = Map([])
    let fn_tps : Map[String, Bool] = Map([])
    for tp in f.type_params {
      fn_tps[tp] = true
    }
    for idx = 0; idx < f.params.length(); idx = idx + 1 {
      let p = f.params[idx]
      let by_ref = if idx < f_ref_flags.length() {
        f_ref_flags[idx]
      } else {
        p.pass_by_ref
      }
      if by_ref {
        fn_refs[p.name] = true
      }
      if p.ty != @ir.Infer {
        fn_vars[p.name] = p.ty
      }
    }
    let cur_fn_returns_option = match f.ret_type {
      @ir.Option(_) => true
      _ => false
    }
    let cur_fn_has_errors = f.errors.length() > 0
    let fn_ctx : EmitCtx = {
      ..ctx,
      ref_params: fn_refs,
      var_types: fn_vars,
      type_params: fn_tps,
      cur_fn_returns_option,
      cur_fn_ret_type: f.ret_type,
      cur_fn_has_errors,
    }
    if emit_unverified_wrapper {
      match f.budget_max_heap_allocs {
        Some(n) => {
          ctx.uses_runtime.val = true
          buf.write_string("  @runtime.perf_budget_unverified(\"")
          buf.write_string(f.name)
          buf.write_string("\", ")
          buf.write_string(n.to_string())
          buf.write_string(")\n")
        }
        None => ()
      }
    }
    match f.body {
      Some(blk) => {
        for idx = 0; idx < f.params.length(); idx = idx + 1 {
          let p = f.params[idx]
          let by_ref = if idx < f_ref_flags.length() {
            f_ref_flags[idx]
          } else {
            p.pass_by_ref
          }
          if !by_ref && block_directly_mutates_var(blk, p.name, fn_ctx) {
            let pname = escape_ident(p.name)
            buf.write_string("  let mut ")
            buf.write_string(pname)
            buf.write_string(" = ")
            buf.write_string(pname)
            buf.write_char('\n')
          }
        }
        if f.ret_type == @ir.Unit || f.ret_type == @ir.Never {
          emit_unit_block_stmts(buf, blk, 1, fn_ctx)
        } else if (match f.ret_type {
            @ir.Slice(_) => true
            @ir.Named(n, _) => ctx.enum_defs.contains(n)
            _ => false
          }) {
          emit_block_stmts_with_hint(buf, blk, f.ret_type, 1, fn_ctx)
        } else {
          emit_block_stmts(buf, blk, 1, fn_ctx)
        }
      }
      None => buf.write_string("  abort(\"unimplemented\")\n")
    }
    buf.write_string("}\n")
  }
  // Tests
  let mut emitted_tests = 0
  let skipped_tests : Array[SkippedTest] = []
  for t in m.tests {
    buf.write_string("\n///|\n")
    if t.params.length() == 0 {
      if block_uses_root_js(t.body) && !ctx.pkg_imports.contains("js") {
        buf.write_string(
          "// skipped integration test requiring root module 'js': ",
        )
        buf.write_string(t.name)
        buf.write_char('\n')
        skipped_tests.push({
          module_name: m.name,
          name: t.name,
          reason: "requires_root_js",
        })
      } else {
        buf.write_string("test \"")
        buf.write_string(t.name)
        buf.write_string("\" {\n")
        if emit_unverified_wrapper {
          buf.write_string("  @runtime.perf_unverified_reset()\n")
        }
        if emit_unverified_wrapper {
          match t.budget_max_heap_allocs {
            Some(n) => {
              buf.write_string("  @runtime.perf_budget_unverified(\"")
              buf.write_string(sanitize_mbt_str_lit(t.name))
              buf.write_string("\", ")
              buf.write_string(n.to_string())
              buf.write_string(")\n")
            }
            None => ()
          }
        }
        emit_unit_block_stmts(buf, t.body, 1, ctx)
        if emit_unverified_wrapper {
          buf.write_string("  @runtime.perf_unverified_check()\n")
        }
        buf.write_string("}\n")
        emitted_tests = emitted_tests + 1
      }
    } else {
      let maybe_seeds = if t.params.length() == 1 {
        deterministic_test_seeds(t.params[0].ty)
      } else {
        None
      }
      match maybe_seeds {
        Some(seeds) => {
          let p = t.params[0]
          let pname = escape_ident(p.name)
          let pty_str = emit_type_with_imports(p.ty, pkg_imports)
          let test_vars : Map[String, @ir.TypeRef] = Map([])
          if p.ty != @ir.Infer {
            test_vars[p.name] = p.ty
          }
          let test_ctx : EmitCtx = { ..ctx, var_types: test_vars, }
          buf.write_string("test \"")
          buf.write_string(t.name)
          buf.write_string("\" {\n")
          if emit_unverified_wrapper {
            buf.write_string("  @runtime.perf_unverified_reset()\n")
            match t.budget_max_heap_allocs {
              Some(n) => {
                buf.write_string("  @runtime.perf_budget_unverified(\"")
                buf.write_string(sanitize_mbt_str_lit(t.name))
                buf.write_string("\", ")
                buf.write_string(n.to_string())
                buf.write_string(")\n")
              }
              None => ()
            }
          }
          buf.write_string("  let _bmoon_run = fn(")
          buf.write_string(pname)
          buf.write_string(" : ")
          buf.write_string(pty_str)
          buf.write_string(") -> Unit raise {\n")
          if p.is_mut || block_directly_mutates_var(t.body, p.name, test_ctx) {
            buf.write_string("    let mut ")
            buf.write_string(pname)
            buf.write_string(" = ")
            buf.write_string(pname)
            buf.write_char('\n')
          }
          emit_unit_block_stmts(buf, t.body, 2, test_ctx)
          buf.write_string("  }\n  let _bmoon_seeds : Array[")
          buf.write_string(pty_str)
          buf.write_string("] = [")
          for i = 0; i < seeds.length(); i = i + 1 {
            if i > 0 {
              buf.write_string(", ")
            }
            buf.write_string(seeds[i])
          }
          buf.write_string(
            "]\n  for _bmoon_seed in _bmoon_seeds {\n    _bmoon_run(_bmoon_seed)\n  }\n" + (if emit_unverified_wrapper { "  @runtime.perf_unverified_check()\n" } else { "" }) + "}\n",
          )
          emitted_tests = emitted_tests + 1
        }
        None => {
          let pbuf = StringBuilder()
          for i = 0; i < t.params.length(); i = i + 1 {
            if i > 0 {
              pbuf.write_string(", ")
            }
            pbuf.write_string(t.params[i].name)
            pbuf.write_string(": ")
            pbuf.write_string(
              emit_type_with_imports(t.params[i].ty, pkg_imports),
            )
          }
          let reason = "parameterized(" + pbuf.to_string() + ")"
          buf.write_string("// parameterized test: ")
          buf.write_string(t.name)
          buf.write_string(" [")
          buf.write_string(reason)
          buf.write_string("]\n")
          skipped_tests.push({ module_name: m.name, name: t.name, reason, })
        }
      }
    }
  }
  let code = buf.to_string()
  let uses_runtime = ctx.uses_runtime.val || code.contains("@runtime.")
  { code, uses_runtime, emitted_tests, skipped_tests, }
}

///|
/// Emit a `moon.pkg` file for a generated MoonBit package.
pub fn emit_moon_pkg(m : @ir.Module, runtime_pkg : String) -> String {
  emit_moon_pkg_with_deps(m, runtime_pkg, [])
}

///|
/// Emit a `moon.pkg` file with explicit sibling package dependencies.
pub fn emit_moon_pkg_with_deps(
  m : @ir.Module,
  runtime_pkg : String,
  dep_pkgs : Array[String],
) -> String {
  emit_moon_pkg_with_deps_and_runtime(m, runtime_pkg, dep_pkgs, false)
}

///|
/// Emit a `moon.pkg` file with explicit sibling dependencies and codegen-discovered runtime requirement.
pub fn emit_moon_pkg_with_deps_and_runtime(
  m : @ir.Module,
  runtime_pkg : String,
  dep_pkgs : Array[String],
  force_runtime : Bool,
) -> String {
  let mut needs_runtime = force_runtime
  for imp in m.imports {
    if imp == "std" ||
      imp == "base" ||
      imp == "web" ||
      imp == "unorm" ||
      imp == "core" {
      needs_runtime = true
    }
  }
  let buf = StringBuilder()
  if needs_runtime || dep_pkgs.length() > 0 {
    buf.write_string("import {\n")
    if needs_runtime {
      buf.write_string("  \"")
      buf.write_string(runtime_pkg)
      buf.write_string("\",\n")
    }
    for dp in dep_pkgs {
      buf.write_string("  \"")
      buf.write_string(dp)
      buf.write_string("\",\n")
    }
    buf.write_string("}\n")
  } else {
    buf.write_string("// Generated by bmoon (no external imports)\n")
  }
  buf.to_string()
}

///|
fn vfs_hex_digit(n : Int32) -> Char {
  if n < 10 {
    Int32::unsafe_to_char(48 + n)
  } else {
    Int32::unsafe_to_char(87 + n)
  }
}

///|
fn write_vfs_unicode_escape(sb : StringBuilder, cp : Int32) -> Unit {
  sb.write_string("\\u{")
  if cp <= 0xff {
    sb.write_char(vfs_hex_digit((cp >> 4) & 0xf))
    sb.write_char(vfs_hex_digit(cp & 0xf))
  } else if cp <= 0xffff {
    sb.write_char(vfs_hex_digit((cp >> 12) & 0xf))
    sb.write_char(vfs_hex_digit((cp >> 8) & 0xf))
    sb.write_char(vfs_hex_digit((cp >> 4) & 0xf))
    sb.write_char(vfs_hex_digit(cp & 0xf))
  } else {
    sb.write_char(vfs_hex_digit((cp >> 20) & 0xf))
    sb.write_char(vfs_hex_digit((cp >> 16) & 0xf))
    sb.write_char(vfs_hex_digit((cp >> 12) & 0xf))
    sb.write_char(vfs_hex_digit((cp >> 8) & 0xf))
    sb.write_char(vfs_hex_digit((cp >> 4) & 0xf))
    sb.write_char(vfs_hex_digit(cp & 0xf))
  }
  sb.write_char('}')
}

///|
fn write_mbt_string_lit(sb : StringBuilder, s : String) -> Unit {
  sb.write_char('"')
  for ch in s {
    if ch == '\\' {
      sb.write_string("\\\\")
    } else if ch == '"' {
      sb.write_string("\\\"")
    } else if ch == '\n' {
      sb.write_string("\\n")
    } else if ch == '\r' {
      sb.write_string("\\r")
    } else if ch == '\t' {
      sb.write_string("\\t")
    } else {
      let cp = ch.to_int()
      if cp < 0x20 || cp == 0x7f || cp == 0x2028 || cp == 0x2029 {
        write_vfs_unicode_escape(sb, cp)
      } else {
        sb.write_char(ch)
      }
    }
  }
  sb.write_char('"')
}

///|
/// Emit a `vfs_init.mbt` file registering read-only virtual FS entries in `fn init`.
pub fn emit_vfs_init(entries : Array[(String, String)]) -> String {
  let sb = StringBuilder()
  sb.write_string("///|\nfn init {\n")
  for entry in entries {
    sb.write_string("  @runtime.fs_register_text(")
    write_mbt_string_lit(sb, entry.0)
    sb.write_string(", ")
    write_mbt_string_lit(sb, entry.1)
    sb.write_string(")\n")
  }
  sb.write_string("}\n")
  sb.to_string()
}
