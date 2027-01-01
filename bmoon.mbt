///|
/// Return the default Blood dialect used by bmoon.
pub fn default_dialect() -> @blood.BloodDialect {
  @blood.BloodDialect::latest()
}

///|
/// Tokenize Blood source text using the active frontend dialect.
pub fn tokenize_blood(
  source : String,
  dialect~ : @blood.BloodDialect = default_dialect(),
) -> Array[@blood.Token] {
  @blood.tokenize(source, dialect~)
}

///|
/// Emit MoonBit source code from Core IR.
pub fn emit_moonbit(m : @ir.Module) -> String {
  @moonbit.emit_module(m)
}

///|
/// Transpile a single Blood source string end-to-end into Pure MoonBit source code.
pub fn transpile_blood_single(
  source : String,
  dialect~ : @blood.BloodDialect = default_dialect(),
) -> (String, Int32, Int32) {
  let sf = @blood.parse(source, dialect~)
  let lowered = @lower.lower_single(sf)
  let buf = StringBuilder()
  for m in lowered.modules {
    buf.write_string(@moonbit.emit_module(m))
  }
  (buf.to_string(), sf.errors.length(), lowered.errors.length())
}
