///|
#derive(Eq, Debug)
pub(all) struct Block {
  stmts : Array[Stmt]
}

///|
#derive(Eq, Debug)
pub(all) enum Stmt {
  Let(Pattern, Bool, TypeRef, Expr?, Block?)
  TryFinally(Bool, Block, Array[Expr]) // error-only, protected body, LIFO cleanups
  Assign(String, Expr, Expr)
  Return(Expr?)
  Break(String?, Expr?)
  Continue(String?)
  While(String?, Expr, Block)
  WhileLet(String?, Pattern, Expr, Block)
  For(String?, Pattern, Expr, Block)
  Loop(String?, Block)
  ExprStmt(Expr)
}

///|
#derive(Eq, Debug)
pub(all) enum InterpPart {
  InterpLit(String)
  InterpExpr(Expr)
}

///|
#derive(Eq, Debug)
pub(all) struct CallArg {
  is_mut : Bool
  by_ref : Bool
  label : String?
  value : Expr
}

///|
#derive(Eq, Debug)
pub(all) struct MatchArm {
  pat : Pattern
  guard_expr : Expr?
  body : Expr
}

///|
#derive(Eq, Debug)
pub(all) struct CatchArm {
  pat : Pattern?
  body : Expr
}

///|
#derive(Eq, Debug)
pub(all) enum Expr {
  IntLit(String)
  FloatLit(String)
  StringLit(String)
  StringInterp(Array[InterpPart])
  BytesLit(String)
  CharLit(String)
  BoolLit(Bool)
  UnitLit
  Var(String)
  EnumCtor(String, String)
  Unary(String, Expr)
  Binary(String, Expr, Expr)
  Call(Expr, Array[TypeRef], Array[CallArg])
  Field(Expr, String)
  Index(Expr, Expr)
  Cast(Expr, TypeRef)
  IsPattern(Expr, Pattern)
  TupleExpr(Array[Expr])
  ArrayLit(Array[Expr])
  ArrayRepeat(Expr, Expr)
  ListComp(Expr, Pattern, Expr, Expr?)
  StructLit(String, Array[(String, Expr?)], Expr?)
  BlockExpr(Block)
  If(Expr, Block, Expr?)
  IfLet(Pattern, Expr, Block, Expr?)
  Match(Expr, Array[MatchArm])
  TryCatch(Block, Array[CatchArm])
  TryResult(Expr)
  Raise(Expr)
  Propagate(Expr)
  Assert(Expr)
  WithContext(Array[Expr], Block)
  Perform(Expr)
  Resume(Expr?)
  Closure(Array[Param], TypeRef, Expr)
  Range(Expr?, Expr?, Bool)
  ReturnExpr(Expr?)
  BreakExpr(String?, Expr?)
  ContinueExpr(String?)
  WhileExpr(String?, Expr, Block)
  ForExpr(String?, Pattern, Expr, Block, Block?)
  LoopExpr(String?, Block)
}

///|
#derive(Eq, Debug)
pub(all) enum Pattern {
  PatWildcard
  PatRest
  PatIdent(String, Bool)
  PatLiteral(Expr)
  PatVariant(String, String, Array[Pattern], Array[(String, Pattern)], Bool)
  PatTuple(Array[Pattern])
  PatArray(Array[Pattern])
  PatRange(Expr?, Expr?, Bool)
  PatOr(Array[Pattern])
}
