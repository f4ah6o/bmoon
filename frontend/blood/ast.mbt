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
  args_token_count : Int32
  arg_names : Array[String]
  ///| Literal value text for each `name: value` argument, aligned with `arg_names`.
  arg_values : Array[String]
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) enum TypeExpr {
  Named(Array[String], Array[TypeExpr])
  Array(TypeExpr, Expr)
  Slice(TypeExpr)
  Tuple(Array[TypeExpr])
  FnType(Array[TypeExpr], TypeExpr?, Array[TypeExpr], Array[TypeExpr])
  Ref(Bool, TypeExpr)
  Optional(TypeExpr)
  Unit
  Infer
}

///|
#derive(Eq, Debug)
pub(all) struct TypeParam {
  name : String
  bounds : Array[TypeExpr]
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) struct Param {
  name : String
  is_mut : Bool
  is_move : Bool
  is_self : Bool
  ty : TypeExpr?
  default_val : Expr?
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) struct CallArg {
  is_mut : Bool
  is_move : Bool
  label : String?
  value : Expr
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) struct StructFieldInit {
  name : String
  value : Expr?
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) enum Pattern {
  Wildcard
  Rest
  Ident(String, Bool)
  Literal(Expr)
  Variant(Array[String], Bool, Array[Pattern], Array[(String, Pattern)], Bool)
  Tuple(Array[Pattern])
  Array(Array[Pattern])
  Range(Expr?, Expr?, Bool)
  Or(Array[Pattern])
}

///|
#derive(Eq, Debug)
pub(all) struct MatchArm {
  pat : Pattern
  guard_expr : Expr?
  body : Expr
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) struct CatchClause {
  pat : Pattern?
  body : Expr
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) struct Block {
  stmts : Array[Stmt]
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) enum Stmt {
  Let(Pattern, Bool, TypeExpr?, Expr?, Block?, Span)
  Defer(Expr, Span)
  ErrDefer(Expr, Span)
  Return(Expr?, Span)
  Break(String?, Expr?, Span)
  Continue(String?, Array[Expr], Span)
  While(String?, Expr, Block, Span)
  WhileLet(String?, Pattern, Expr, Block, Span)
  For(String?, Pattern, Expr, Block, Span)
  Loop(String?, Array[LoopBinding], Block, Span)
  ExprStmt(Expr, Bool, Span)
  ItemStmt(Item)
}

///|
#derive(Eq, Debug)
pub(all) enum Expr {
  IntLit(String, Span)
  FloatLit(String, Span)
  StringLit(String, Span)
  ByteStringLit(String, Span)
  CharLit(String, Span)
  BoolLit(Bool, Span)
  Ident(String, Span)
  ShorthandVariant(String, Span)
  Unary(String, Expr, Span)
  Binary(String, Expr, Expr, Span)
  Call(Expr, Array[TypeExpr], Array[CallArg], Span)
  Field(Expr, String, Span)
  Index(Expr, Expr, Span)
  TryPostfix(Expr, Span)
  Cast(Expr, TypeExpr, Span)
  IsPattern(Expr, Pattern, Span)
  CatchExpr(Expr, Array[CatchClause], Span)
  Tuple(Array[Expr], Span)
  ArrayLit(Array[Expr], Span)
  ArrayRepeat(Expr, Expr, Span)
  ListComp(Expr, Pattern, Expr, Expr?, Span)
  StructLit(Array[String], Bool, Array[StructFieldInit], Expr?, Span)
  BlockExpr(Block)
  If(Expr, Block, Expr?, Span)
  IfLet(Pattern, Expr, Block, Expr?, Span)
  Match(Expr, Array[MatchArm], Span)
  TryCatch(Block, Array[CatchClause], Span)
  WithExpr(Array[Expr], Block, Span)
  Provide(Expr, Block?, Span)
  Perform(Expr, Span)
  Resume(Expr?, Span)
  Closure(Array[Param], TypeExpr?, Expr, Span)
  ReturnExpr(Expr?, Span)
  FailExpr(Expr, Span)
  AssertExpr(Expr, Span)
  BreakExpr(String?, Expr?, Span)
  ContinueExpr(String?, Array[Expr], Span)
  WhileExpr(String?, Expr, Block, Span)
  ForExpr(String?, Pattern, Expr, Block, Block?, Span)
  LoopExpr(String?, Array[LoopBinding], Block, Span)
  RangeExpr(Expr?, Expr?, Bool, Span)
}

///|
#derive(Eq, Debug)
pub(all) struct FieldDecl {
  attrs : Array[Attribute]
  vis : Visibility
  name : String
  ty : TypeExpr
  default_val : Expr?
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) struct VariantDecl {
  attrs : Array[Attribute]
  name : String
  tuple_fields : Array[TypeExpr]
  record_fields : Array[FieldDecl]
  discriminant : Expr?
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) struct FnDecl {
  name : String
  type_params : Array[TypeParam]
  params : Array[Param]
  ret_type : TypeExpr?
  needs : Array[TypeExpr]
  fails : Array[TypeExpr]
  body : Block?
}

///|
#derive(Eq, Debug)
pub(all) struct StructDecl {
  name : String
  is_linear : Bool
  is_affine : Bool
  type_params : Array[TypeParam]
  fields : Array[FieldDecl]
  tuple_fields : Array[TypeExpr]
}

///|
#derive(Eq, Debug)
pub(all) struct EnumDecl {
  name : String
  type_params : Array[TypeParam]
  variants : Array[VariantDecl]
}

///|
#derive(Eq, Debug)
pub(all) struct ConstDecl {
  name : String
  ty : TypeExpr?
  value : Expr?
}

///|
#derive(Eq, Debug)
pub(all) struct StaticDecl {
  name : String
  is_mut : Bool
  ty : TypeExpr?
  value : Expr?
}

///|
#derive(Eq, Debug)
pub(all) struct TypeAliasDecl {
  name : String
  type_params : Array[TypeParam]
  target : TypeExpr?
}

///|
#derive(Eq, Debug)
pub(all) struct TraitDecl {
  name : String
  type_params : Array[TypeParam]
  members : Array[Item]
}

///|
#derive(Eq, Debug)
pub(all) struct ImplDecl {
  type_params : Array[TypeParam]
  trait_ref : TypeExpr?
  target : TypeExpr
  members : Array[Item]
}

///|
#derive(Eq, Debug)
pub(all) struct EffectDecl {
  name : String
  type_params : Array[TypeParam]
  members : Array[Item]
}

///|
#derive(Eq, Debug)
pub(all) struct HandlerDecl {
  name : String
  type_params : Array[TypeParam]
  target : TypeExpr?
  members : Array[Item]
}

///|
#derive(Eq, Debug)
pub(all) struct ErrorDecl {
  name : String
  type_params : Array[TypeParam]
  fields : Array[FieldDecl]
  tuple_fields : Array[TypeExpr]
}

///|
#derive(Eq, Debug)
pub(all) struct ServiceDecl {
  name : String
  type_params : Array[TypeParam]
  members : Array[Item]
}

///|
#derive(Eq, Debug)
pub(all) struct TestDecl {
  name : String
  params : Array[Param]
  body : Block
}

///|
#derive(Eq, Debug)
pub(all) struct UseDecl {
  path : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) enum ItemKind {
  FnItem(FnDecl)
  StructItem(StructDecl)
  EnumItem(EnumDecl)
  ConstItem(ConstDecl)
  StaticItem(StaticDecl)
  TypeItem(TypeAliasDecl)
  TraitItem(TraitDecl)
  ImplItem(ImplDecl)
  EffectItem(EffectDecl)
  HandlerItem(HandlerDecl)
  ErrorItem(ErrorDecl)
  ServiceItem(ServiceDecl)
  TestItem(TestDecl)
  UseItem(UseDecl)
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

///|
pub fn Item::name(self : Item) -> String {
  match self.kind {
    FnItem(d) => d.name
    StructItem(d) => d.name
    EnumItem(d) => d.name
    ConstItem(d) => d.name
    StaticItem(d) => d.name
    TypeItem(d) => d.name
    TraitItem(d) => d.name
    ImplItem(d) =>
      match d.target {
        Named(parts, _) =>
          if parts.length() > 0 {
            parts[parts.length() - 1]
          } else {
            "<impl>"
          }
        _ => "<impl>"
      }
    EffectItem(d) => d.name
    HandlerItem(d) => d.name
    ErrorItem(d) => d.name
    ServiceItem(d) => d.name
    TestItem(d) => d.name
    UseItem(d) => {
      let buf = StringBuilder()
      for i = 0; i < d.path.length(); i = i + 1 {
        if i > 0 {
          buf.write_char('.')
        }
        buf.write_string(d.path[i])
      }
      buf.to_string()
    }
    ModItem(name) => name
    PackageItem => "Package"
  }
}

///|
#derive(Eq, Debug)
pub(all) struct LoopBinding {
  name : String
  ty : TypeExpr?
  init : Expr
  span : Span
}
