///|
/// Return the default Blood dialect used by bmoon.
pub fn default_dialect() -> @blood.BloodDialect {
  @blood.BloodDialect::latest()
}

///|
/// Tokenize Blood source text using the active frontend dialect.
pub fn tokenize_blood(
  source : String,
  dialect? : @blood.BloodDialect = default_dialect(),
) -> Array[@blood.Token] {
  @blood.tokenize(source, dialect~)
}

///|
/// Emit MoonBit source code from Core IR.
pub fn emit_moonbit(m : @ir.Module) -> String {
  @moonbit.emit_module(m)
}
