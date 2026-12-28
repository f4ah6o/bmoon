///|
/// Blood language dialect / revision selector to isolate breaking syntax changes
/// in upstream Blood from the rest of the compiler pipeline.
#derive(Eq, Debug)
pub(all) struct BloodDialect {
  name : String
  allow_semicolon_elision : Bool
  default_mutable_let : Bool
}

///|
pub fn BloodDialect::latest() -> BloodDialect {
  {
    name: "blood-2026-12",
    allow_semicolon_elision: true,
    default_mutable_let: true,
  }
}
