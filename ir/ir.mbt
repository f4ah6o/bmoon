///|
/// Syntax-independent Core IR for Blood -> MoonBit lowering.
#derive(Eq, Debug)
pub(all) struct Module {
  name : String
  imports : Array[String]
  structs : Array[StructDef]
  enums : Array[EnumDef]
  errors : Array[ErrorDef]
  services : Array[ServiceDef]
  traits : Array[TraitDef]
  impls : Array[ImplDef]
  consts : Array[ConstDef]
  type_aliases : Array[TypeAliasDef]
  functions : Array[Func]
  tests : Array[TestDef]
}

///|
#derive(Eq, Debug)
pub(all) struct FieldDef {
  name : String
  ty : TypeRef
  is_pub : Bool
  default_val : Expr?
}

///|
#derive(Eq, Debug)
pub(all) struct StructDef {
  name : String
  is_pub : Bool
  is_linear : Bool
  type_params : Array[String]
  fields : Array[FieldDef]
  tuple_fields : Array[TypeRef]
  derives : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) struct VariantDef {
  name : String
  tuple_fields : Array[TypeRef]
  record_fields : Array[FieldDef]
}

///|
#derive(Eq, Debug)
pub(all) struct EnumDef {
  name : String
  is_pub : Bool
  type_params : Array[String]
  variants : Array[VariantDef]
  derives : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) struct ErrorDef {
  name : String
  is_pub : Bool
  fields : Array[FieldDef]
  tuple_fields : Array[TypeRef]
}

///|
#derive(Eq, Debug)
pub(all) struct ServiceDef {
  name : String
  is_pub : Bool
  methods : Array[Func]
}

///|
#derive(Eq, Debug)
pub(all) struct TraitDef {
  name : String
  is_pub : Bool
  methods : Array[Func]
}

///|
#derive(Eq, Debug)
pub(all) struct ImplDef {
  trait_name : String
  target_ty : TypeRef
  methods : Array[Func]
}

///|
#derive(Eq, Debug)
pub(all) struct ConstDef {
  name : String
  is_pub : Bool
  is_mut : Bool
  ty : TypeRef
  value : Expr?
}

///|
#derive(Eq, Debug)
pub(all) struct TypeAliasDef {
  name : String
  is_pub : Bool
  type_params : Array[String]
  target : TypeRef
}

///|
#derive(Eq, Debug)
pub(all) struct Func {
  name : String
  receiver : String?
  is_pub : Bool
  type_params : Array[String]
  type_param_bounds : Array[(String, Array[String])]
  params : Array[Param]
  ret_type : TypeRef
  effects : Array[String]
  errors : Array[String]
  body : Block?
  ///| Blood `@budget(max_heap_allocs: N)` annotation on this function, when present.
  budget_max_heap_allocs : Int?
}

///|
#derive(Eq, Debug)
pub(all) struct TestDef {
  name : String
  params : Array[Param]
  body : Block
  ///| Blood `@budget(max_heap_allocs: N)` annotation on this test declaration, if present.
  budget_max_heap_allocs : Int?
}

///|
#derive(Eq, Debug)
pub(all) struct Param {
  name : String
  ty : TypeRef
  is_mut : Bool
  pass_by_ref : Bool
  default_val : Expr?
}

///|
#derive(Eq, Debug)
pub(all) enum TypeRef {
  Unit
  Bool
  U8
  U16
  U32
  U64
  I8
  I16
  I32
  I64
  F32
  F64
  Char
  Str
  Never
  Array(TypeRef)
  Slice(TypeRef)
  FixedArray(TypeRef, String)
  Tuple(Array[TypeRef])
  Option(TypeRef)
  Ref(TypeRef)
  Fn(Array[TypeRef], TypeRef, Array[String], Array[String])
  Named(String, Array[TypeRef])
  TypeParam(String)
  Infer
}

///|
/// Return true if a type is a value primitive that requires `Ref[T]` when passed `mut`.
pub fn TypeRef::is_value_primitive(self : TypeRef) -> Bool {
  match self {
    Bool | U8 | U16 | U32 | U64 | I8 | I16 | I32 | I64 | F32 | F64 | Char | Str =>
      true
    _ => false
  }
}
