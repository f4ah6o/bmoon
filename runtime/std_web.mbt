///|
/// Pure MoonBit stub types for Blood `web.Host` and `web.Cause` host interfaces.
pub(all) struct WebHost {
  mut id : Int
}

///|
pub(all) struct WebCause {
  mut epoch : UInt64
  mut action : UInt
  mut response : UInt64
}

///|
pub(all) struct WebSyncHook {
  mut id : Int
}
