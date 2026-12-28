///|
/// Syntax-independent Core IR for Blood -> MoonBit lowering.
#derive(Eq, Debug)
pub(all) struct Module {
  name : String
  functions : Array[Func]
}

///|
#derive(Eq, Debug)
pub(all) struct Func {
  name : String
  params : Array[Param]
  ret_type : TypeRef
  effects : Array[String]
  errors : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) struct Param {
  name : String
  ty : TypeRef
  is_mut : Bool
}

///|
#derive(Eq, Debug)
pub(all) enum TypeRef {
  Unit
  Bool
  I32
  I64
  F64
  Str
  Named(String)
}
