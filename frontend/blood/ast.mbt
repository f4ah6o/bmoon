///|
#derive(Eq, Debug)
pub(all) enum Visibility {
  Default
  Pub
  Priv
}

///|
#derive(Eq, Debug)
pub(all) struct Attribute {
  name : String
  args_token_count : Int
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) enum ItemKind {
  FnItem(String)
  StructItem(String)
  EnumItem(String)
  ConstItem(String)
  StaticItem(String)
  TypeItem(String)
  TraitItem(String)
  ImplItem(String)
  EffectItem(String)
  HandlerItem(String)
  ErrorItem(String)
  ServiceItem(String)
  TestItem(String)
  UseItem(String)
  ModItem(String)
  PackageItem
}

///|
#derive(Eq, Debug)
pub(all) struct Item {
  attrs : Array[Attribute]
  vis : Visibility
  kind : ItemKind
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) struct ParseError {
  message : String
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) struct SourceFile {
  namespace_path : Array[String]
  items : Array[Item]
  errors : Array[ParseError]
}
