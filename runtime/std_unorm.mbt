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
fn unorm_locale_lang(locale : String) -> String {
  let lo = text_ascii_lower(locale)
  match lo.find("-") {
    Some(i) => lo.clamped_view(start=0, end=i).to_owned()
    None =>
      match lo.find("_") {
        Some(i) => lo.clamped_view(start=0, end=i).to_owned()
        None => lo
      }
  }
}

///|
fn unorm_lower_char(cp : Int) -> String {
  if cp >= 0x41 && cp <= 0x5A {
    return Int::unsafe_to_char(cp + 32).to_string()
  }
  if (cp >= 0x00C0 && cp <= 0x00D6) || (cp >= 0x00D8 && cp <= 0x00DE) {
    return Int::unsafe_to_char(cp + 32).to_string()
  }
  if cp == 0x0130 {
    return "i\u{0307}"
  }
  if cp == 0x0178 {
    return "\u{00FF}"
  }
  if (cp >= 0x0100 && cp <= 0x012E && cp % 2 == 0) ||
    (cp >= 0x0132 && cp <= 0x0136 && cp % 2 == 0) ||
    (cp >= 0x014A && cp <= 0x0176 && cp % 2 == 0) {
    return Int::unsafe_to_char(cp + 1).to_string()
  }
  if (cp >= 0x0139 && cp <= 0x0147 && cp % 2 == 1) ||
    (cp >= 0x0179 && cp <= 0x017D && cp % 2 == 1) {
    return Int::unsafe_to_char(cp + 1).to_string()
  }
  if (cp >= 0x0391 && cp <= 0x03A1) || (cp >= 0x03A3 && cp <= 0x03AB) {
    return Int::unsafe_to_char(cp + 32).to_string()
  }
  if cp >= 0x0400 && cp <= 0x040F {
    return Int::unsafe_to_char(cp + 80).to_string()
  }
  if cp >= 0x0410 && cp <= 0x042F {
    return Int::unsafe_to_char(cp + 32).to_string()
  }
  Int::unsafe_to_char(cp).to_string()
}

///|
fn unorm_upper_char(cp : Int) -> String {
  if cp >= 0x61 && cp <= 0x7A {
    return Int::unsafe_to_char(cp - 32).to_string()
  }
  if cp == 0x00DF {
    return "SS"
  }
  if (cp >= 0x00E0 && cp <= 0x00F6) || (cp >= 0x00F8 && cp <= 0x00FE) {
    return Int::unsafe_to_char(cp - 32).to_string()
  }
  if cp == 0x00FF {
    return "\u{0178}"
  }
  if cp == 0x0131 {
    return "I"
  }
  if (cp >= 0x0101 && cp <= 0x012F && cp % 2 == 1) ||
    (cp >= 0x0133 && cp <= 0x0137 && cp % 2 == 1) ||
    (cp >= 0x014B && cp <= 0x0177 && cp % 2 == 1) {
    return Int::unsafe_to_char(cp - 1).to_string()
  }
  if (cp >= 0x013A && cp <= 0x0148 && cp % 2 == 0) ||
    (cp >= 0x017A && cp <= 0x017E && cp % 2 == 0) {
    return Int::unsafe_to_char(cp - 1).to_string()
  }
  if cp == 0x03C2 {
    return "\u{03A3}"
  }
  if (cp >= 0x03B1 && cp <= 0x03C1) || (cp >= 0x03C3 && cp <= 0x03CB) {
    return Int::unsafe_to_char(cp - 32).to_string()
  }
  if cp >= 0x0450 && cp <= 0x045F {
    return Int::unsafe_to_char(cp - 80).to_string()
  }
  if cp >= 0x0430 && cp <= 0x044F {
    return Int::unsafe_to_char(cp - 32).to_string()
  }
  Int::unsafe_to_char(cp).to_string()
}

///|
pub fn unorm_lower(s : String) -> String {
  unorm_lower_locale(s, "")
}

///|
pub fn unorm_upper(s : String) -> String {
  unorm_upper_locale(s, "")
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
pub fn unorm_lower_locale(s : String, locale : String) -> String {
  let lang = unorm_locale_lang(locale)
  let is_turkic = lang == "tr" || lang == "az"
  let is_lt = lang == "lt"
  let chars = s.to_array()
  let n = chars.length()
  let buf = StringBuilder()
  let mut i = 0
  while i < n {
    let cp = chars[i].to_int()
    if is_turkic {
      if cp == 0x0130 {
        buf.write_char('i')
        i = i + 1
        continue
      }
      if cp == 0x0049 {
        if i + 1 < n && chars[i + 1].to_int() == 0x0307 {
          buf.write_char('i')
          i = i + 2
          continue
        }
        buf.write_char(Int::unsafe_to_char(0x0131))
        i = i + 1
        continue
      }
    }
    if is_lt {
      if cp == 0x00CC {
        buf.write_string("i\u{0307}\u{0300}")
        i = i + 1
        continue
      }
      if cp == 0x00CD {
        buf.write_string("i\u{0307}\u{0301}")
        i = i + 1
        continue
      }
      if cp == 0x0128 {
        buf.write_string("i\u{0307}\u{0303}")
        i = i + 1
        continue
      }
    }
    if cp == 0x03A3 {
      // Greek final sigma: preceded by cased letter and not followed by cased letter
      let prev_cased = i > 0 && unorm_id_start(chars[i - 1].to_int())
      let next_cased = i + 1 < n && unorm_id_start(chars[i + 1].to_int())
      if prev_cased && !next_cased {
        buf.write_char(Int::unsafe_to_char(0x03C2))
      } else {
        buf.write_char(Int::unsafe_to_char(0x03C3))
      }
      i = i + 1
      continue
    }
    buf.write_string(unorm_lower_char(cp))
    i = i + 1
  }
  buf.to_string()
}

///|
pub fn unorm_upper_locale(s : String, locale : String) -> String {
  let lang = unorm_locale_lang(locale)
  let is_turkic = lang == "tr" || lang == "az"
  let is_lt = lang == "lt"
  let chars = s.to_array()
  let n = chars.length()
  let buf = StringBuilder()
  let mut i = 0
  while i < n {
    let cp = chars[i].to_int()
    if is_turkic && cp == 0x0069 {
      buf.write_char(Int::unsafe_to_char(0x0130))
      i = i + 1
      continue
    }
    if is_lt &&
      (cp == 0x0069 || cp == 0x006A) &&
      i + 1 < n &&
      chars[i + 1].to_int() == 0x0307 {
      buf.write_string(unorm_upper_char(cp))
      i = i + 2
      continue
    }
    buf.write_string(unorm_upper_char(cp))
    i = i + 1
  }
  buf.to_string()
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
