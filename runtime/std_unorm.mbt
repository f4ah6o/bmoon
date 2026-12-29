///|
/// Pure MoonBit Unicode identifier classification for Blood `unorm.id_start` / `unorm.id_continue`.
pub fn[T : BloodNum] unorm_id_start(cp : T) -> Bool {
  let c = cp.blood_to_i32()
  if c < 0x80 {
    return (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x61 && c <= 0x7A) ||
      c == 0x24 ||
      c == 0x5F
  }
  // Common Unicode ID_Start ranges (Latin-1/Ext, Greek, Cyrillic, Armenian, Hebrew, Arabic,
  // Devanagari, Thai, CJK, Hiragana, Katakana, Hangul, Mathematical/Letterlike, SIP/TIP)
  c == 0x00AA ||
  c == 0x00B5 ||
  c == 0x00BA ||
  (c >= 0x00C0 && c <= 0x00D6) ||
  (c >= 0x00D8 && c <= 0x00F6) ||
  (c >= 0x00F8 && c <= 0x02C1) ||
  (c >= 0x02C6 && c <= 0x02D1) ||
  (c >= 0x02E0 && c <= 0x02E4) ||
  c == 0x02EC ||
  c == 0x02EE ||
  (c >= 0x0370 && c <= 0x0374) ||
  (c >= 0x0376 && c <= 0x0377) ||
  (c >= 0x037B && c <= 0x037D) ||
  c == 0x037F ||
  c == 0x0386 ||
  (c >= 0x0388 && c <= 0x038A) ||
  c == 0x038C ||
  (c >= 0x038E && c <= 0x03A1) ||
  (c >= 0x03A3 && c <= 0x03F5) ||
  (c >= 0x03F7 && c <= 0x0481) ||
  (c >= 0x048A && c <= 0x052F) ||
  (c >= 0x0531 && c <= 0x0556) ||
  (c >= 0x0560 && c <= 0x0588) ||
  (c >= 0x05D0 && c <= 0x05EA) ||
  (c >= 0x0620 && c <= 0x064A) ||
  (c >= 0x0904 && c <= 0x0939) ||
  (c >= 0x0E01 && c <= 0x0E30) ||
  (c >= 0x1E00 && c <= 0x1FFF) ||
  (c >= 0x2102 && c <= 0x2188) ||
  (c >= 0x3005 && c <= 0x3007) ||
  (c >= 0x3021 && c <= 0x3029) ||
  (c >= 0x3031 && c <= 0x3035) ||
  (c >= 0x3038 && c <= 0x303C) ||
  (c >= 0x3041 && c <= 0x3096) ||
  (c >= 0x309D && c <= 0x309F) ||
  (c >= 0x30A1 && c <= 0x30FA) ||
  (c >= 0x30FC && c <= 0x30FF) ||
  (c >= 0x3400 && c <= 0x4DBF) ||
  (c >= 0x4E00 && c <= 0x9FFF) ||
  (c >= 0xAC00 && c <= 0xD7A3) ||
  (c >= 0xF900 && c <= 0xFAFF) ||
  (c >= 0xFF21 && c <= 0xFF3A) ||
  (c >= 0xFF41 && c <= 0xFF5A) ||
  (c >= 0xFF66 && c <= 0xFFBE) ||
  (c >= 0x10000 && c <= 0x2FA1F)
}

///|
pub fn[T : BloodNum] unorm_id_continue(cp : T) -> Bool {
  let c = cp.blood_to_i32()
  if c < 0x80 {
    return (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x61 && c <= 0x7A) ||
      (c >= 0x30 && c <= 0x39) ||
      c == 0x24 ||
      c == 0x5F
  }
  unorm_id_start(c) ||
  c == 0x00B7 ||
  (c >= 0x0300 && c <= 0x036F) ||
  c == 0x0387 ||
  (c >= 0x0660 && c <= 0x0669) ||
  (c >= 0x0966 && c <= 0x096F) ||
  c == 0x1369 ||
  (c >= 0x1AB0 && c <= 0x1AFF) ||
  (c >= 0x1DC0 && c <= 0x1DFF) ||
  c == 0x200C ||
  c == 0x200D ||
  (c >= 0x203F && c <= 0x2040) ||
  (c >= 0x20D0 && c <= 0x20FF) ||
  (c >= 0x302A && c <= 0x302F) ||
  (c >= 0x3099 && c <= 0x309A) ||
  (c >= 0xFE00 && c <= 0xFE0F) ||
  (c >= 0xFE20 && c <= 0xFE2F) ||
  (c >= 0xFE33 && c <= 0xFE34) ||
  (c >= 0xFE4D && c <= 0xFE4F) ||
  (c >= 0xFF10 && c <= 0xFF19) ||
  c == 0xFF3F
}

///|
pub fn unorm_lower(s : String) -> String {
  text_ascii_lower(s)
}

///|
pub fn unorm_upper(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    if ch >= 'a' && ch <= 'z' {
      buf.write_char(Int::unsafe_to_char(ch.to_int() - 32))
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
pub fn unorm_nfc(s : String) -> String {
  s
}

///|
pub fn unorm_nfd(s : String) -> String {
  s
}

///|
pub fn unorm_nfkc(s : String) -> String {
  s
}

///|
pub fn unorm_nfkd(s : String) -> String {
  s
}

///|
pub fn[T : BloodNum] unorm_is_letter_or_number(cp : T) -> Bool {
  let c = cp.blood_to_i32()
  (c >= 0x30 && c <= 0x39) || unorm_id_start(c)
}

///|
pub fn unorm_lower_locale(s : String, _locale : String) -> String {
  unorm_lower(s)
}

///|
pub fn unorm_upper_locale(s : String, _locale : String) -> String {
  unorm_upper(s)
}

///|
pub fn[T : BloodNum] unorm_combining_class(cp : T) -> Byte {
  let _ = cp.blood_to_i32()
  b'\x00'
}

///|
pub fn unorm_title(s : String, _locale : String) -> String {
  unorm_upper(s)
}
