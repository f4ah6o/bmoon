///|
pub fn join_path(parts : Array[String]) -> String {
  let buf = StringBuilder()
  for i = 0; i < parts.length(); i = i + 1 {
    if i > 0 {
      buf.write_char('.')
    }
    buf.write_string(parts[i])
  }
  buf.to_string()
}

///|
/// Global symbol table built across all Blood source files in a compilation unit.
pub struct SymbolTable {
  namespaces : Map[String, Bool]
  enums_by_ns : Map[String, Map[String, Array[String]]]
  variant_owners : Map[String, Array[(String, String)]]
  structs_by_ns : Map[String, Map[String, Bool]]
  errors_by_ns : Map[String, Map[String, Bool]]
  fn_ref_params : Map[String, Array[Bool]]
  fn_last_param_struct : Map[String, String]
  field_enum_hints : Map[String, String]
}

///|
fn SymbolTable::register_builtin_enum(
  self : SymbolTable,
  enum_name : String,
  variants : Array[String],
) -> Unit {
  for v in variants {
    let owners = match self.variant_owners.get(v) {
      Some(arr) => arr
      None => {
        let arr : Array[(String, String)] = []
        self.variant_owners[v] = arr
        arr
      }
    }
    owners.push(("", enum_name))
  }
}

///|
fn SymbolTable::new() -> SymbolTable {
  let st : SymbolTable = {
    namespaces: Map([]),
    enums_by_ns: Map([]),
    variant_owners: Map([]),
    structs_by_ns: Map([]),
    errors_by_ns: Map([]),
    fn_ref_params: Map([]),
    fn_last_param_struct: Map([]),
    field_enum_hints: Map([]),
  }
  // Register Blood prelude built-in enums for shorthand `.Variant` resolution
  st.register_builtin_enum("Option", ["Some", "None"])
  st.register_builtin_enum("Result", ["Ok", "Err"])
  st.register_builtin_enum("Ordering", ["Less", "Equal", "Greater"])
  st
}

///|
fn is_primitive_type_name(name : String) -> Bool {
  match name {
    "bool"
    | "u8"
    | "u16"
    | "u32"
    | "u64"
    | "usize"
    | "i8"
    | "i16"
    | "i32"
    | "i64"
    | "isize"
    | "f32"
    | "f64"
    | "char"
    | "str" => true
    _ => false
  }
}

///|
fn type_expr_is_value_primitive(ty : @blood.TypeExpr?) -> Bool {
  match ty {
    Some(Named(parts, args)) =>
      parts.length() == 1 &&
      args.length() == 0 &&
      is_primitive_type_name(parts[0])
    Some(Ref(_, inner)) => type_expr_is_value_primitive(Some(inner))
    _ => false
  }
}

///|
fn SymbolTable::is_struct_name(
  self : SymbolTable,
  ns : String,
  name : String,
) -> Bool {
  match self.structs_by_ns.get(ns) {
    Some(m) => if m.contains(name) { true } else { false }
    None => false
  }
}

///|
fn SymbolTable::register_enum(
  self : SymbolTable,
  ns : String,
  decl : @blood.EnumDecl,
) -> Unit {
  let ns_enums = match self.enums_by_ns.get(ns) {
    Some(m) => m
    None => {
      let m : Map[String, Array[String]] = Map([])
      self.enums_by_ns[ns] = m
      m
    }
  }
  let vnames : Array[String] = []
  for v in decl.variants {
    vnames.push(v.name)
    let owners = match self.variant_owners.get(v.name) {
      Some(arr) => arr
      None => {
        let arr : Array[(String, String)] = []
        self.variant_owners[v.name] = arr
        arr
      }
    }
    let mut exists = false
    for pair in owners {
      if pair.0 == ns && pair.1 == decl.name {
        exists = true
        break
      }
    }
    if !exists {
      owners.push((ns, decl.name))
    }
  }
  ns_enums[decl.name] = vnames
}

///|
fn enum_hint_of_type_expr(ty : @blood.TypeExpr) -> String? {
  match ty {
    Named(parts, args) if parts.length() == 1 && args.length() == 0 => {
      let n = parts[0]
      if is_primitive_type_name(n) ||
        n == "Vec" ||
        n == "Option" ||
        n == "Result" {
        None
      } else {
        Some(n)
      }
    }
    _ => None
  }
}

///|
fn SymbolTable::register_item(
  self : SymbolTable,
  ns : String,
  item : @blood.Item,
) -> Unit {
  match item.kind {
    EnumItem(e) => {
      self.register_enum(ns, e)
      for v in e.variants {
        for rf in v.record_fields {
          match enum_hint_of_type_expr(rf.ty) {
            Some(en) =>
              self.field_enum_hints[e.name + "." + v.name + "." + rf.name] = en
            None => ()
          }
        }
      }
    }
    StructItem(s) => {
      let ns_structs = match self.structs_by_ns.get(ns) {
        Some(m) => m
        None => {
          let m : Map[String, Bool] = Map([])
          self.structs_by_ns[ns] = m
          m
        }
      }
      ns_structs[s.name] = true
      for fd in s.fields {
        match enum_hint_of_type_expr(fd.ty) {
          Some(en) => self.field_enum_hints[s.name + "." + fd.name] = en
          None => ()
        }
      }
    }
    ErrorItem(e) => {
      let ns_errs = match self.errors_by_ns.get(ns) {
        Some(m) => m
        None => {
          let m : Map[String, Bool] = Map([])
          self.errors_by_ns[ns] = m
          m
        }
      }
      ns_errs[e.name] = true
    }
    FnItem(f) => {
      let flags : Array[Bool] = []
      for p in f.params {
        flags.push(p.is_mut && !p.is_self && type_expr_is_value_primitive(p.ty))
      }
      let key = if ns.length() > 0 { ns + "." + f.name } else { f.name }
      self.fn_ref_params[key] = flags
      self.fn_ref_params[f.name] = flags
      // Blood: labels after positional arguments fill one struct parameter.
      // Record the trailing parameter's struct type name when it is a
      // user-declared struct (so `f(a, x: 1)` can become `f(a, S { x: 1 })`).
      let params = if f.params.length() > 0 && f.params[0].is_self {
        f.params[1:]
      } else {
        f.params
      }
      if params.length() > 0 {
        let last = params[params.length() - 1]
        match last.ty {
          Some(Named(path, args)) if args.length() == 0 && path.length() == 1 => {
            let pn = path[0]
            if self.is_struct_name(ns, pn) {
              self.fn_last_param_struct[key] = pn
              self.fn_last_param_struct[f.name] = pn
            }
          }
          _ => ()
        }
      }
    }
    ImplItem(imp) =>
      for m in imp.members {
        self.register_item(ns, m)
      }
    TraitItem(t) =>
      for m in t.members {
        self.register_item(ns, m)
      }
    ServiceItem(s) =>
      for m in s.members {
        self.register_item(ns, m)
      }
    _ => ()
  }
}

///|
pub fn SymbolTable::build(
  files : Array[(String, @blood.SourceFile)],
) -> SymbolTable {
  let symtab = SymbolTable::new()
  for pair in files {
    let sf = pair.1
    let ns = join_path(sf.namespace_path)
    symtab.namespaces[ns] = true
    for item in sf.items {
      symtab.register_item(ns, item)
    }
  }
  symtab
}

///|
/// Resolve a shorthand `.Variant` against the current namespace and global enum table.
pub fn SymbolTable::resolve_shorthand(
  self : SymbolTable,
  current_ns : String,
  variant : String,
  expected_enum : String?,
) -> String? {
  match expected_enum {
    Some(en) => {
      match self.enums_by_ns.get(current_ns) {
        Some(m) =>
          match m.get(en) {
            Some(vs) => if vs.contains(variant) { return Some(en) }
            None => ()
          }
        None => ()
      }
      let found : Ref[Bool] = Ref(false)
      self.enums_by_ns.each(fn(_, m) {
        match m.get(en) {
          Some(vs) => if vs.contains(variant) { found.val = true }
          None => ()
        }
      })
      if found.val {
        return Some(en)
      }
      ()
    }
    None => ()
  }
  match self.variant_owners.get(variant) {
    None => None
    Some(owners) => {
      if owners.length() == 1 {
        let pair = owners[0]
        if pair.0.length() > 0 && pair.0 != current_ns {
          return Some(pair.0 + "." + pair.1)
        } else {
          return Some(pair.1)
        }
      }
      None
    }
  }
}
