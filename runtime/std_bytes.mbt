///|
/// Pure MoonBit runtime shims for Blood `std.bytes` and `std.text`.
pub fn bytes_of_str(s : String) -> Array[Byte] {
  let out : Array[Byte] = []
  for ch in s {
    let cp = ch.to_int()
    if cp <= 0x7f {
      out.push(cp.to_byte())
    } else if cp <= 0x7ff {
      out.push((0xc0 | (cp >> 6)).to_byte())
      out.push((0x80 | (cp & 0x3f)).to_byte())
    } else if cp <= 0xffff {
      out.push((0xe0 | (cp >> 12)).to_byte())
      out.push((0x80 | ((cp >> 6) & 0x3f)).to_byte())
      out.push((0x80 | (cp & 0x3f)).to_byte())
    } else {
      out.push((0xf0 | (cp >> 18)).to_byte())
      out.push((0x80 | ((cp >> 12) & 0x3f)).to_byte())
      out.push((0x80 | ((cp >> 6) & 0x3f)).to_byte())
      out.push((0x80 | (cp & 0x3f)).to_byte())
    }
  }
  out
}

///|
pub fn bytes_load_u16_le(buf : Array[Byte], offset : Int) -> UInt16 {
  let b0 = buf[offset].to_int()
  let b1 = buf[offset + 1].to_int()
  (b0 | (b1 << 8)).to_uint16()
}

///|
pub fn bytes_load_u32_le(buf : Array[Byte], offset : Int) -> UInt {
  let b0 = buf[offset].to_uint()
  let b1 = buf[offset + 1].to_uint()
  let b2 = buf[offset + 2].to_uint()
  let b3 = buf[offset + 3].to_uint()
  b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
}

///|
pub fn bytes_load_u64_le(buf : Array[Byte], offset : Int) -> UInt64 {
  let lo = bytes_load_u32_le(buf, offset).to_uint64()
  let hi = bytes_load_u32_le(buf, offset + 4).to_uint64()
  lo | (hi << 32)
}

///|
pub fn bytes_store_u32_le(buf : Array[Byte], offset : Int, val : UInt) -> Unit {
  buf[offset] = (val & 0xffU).to_byte()
  buf[offset + 1] = ((val >> 8) & 0xffU).to_byte()
  buf[offset + 2] = ((val >> 16) & 0xffU).to_byte()
  buf[offset + 3] = ((val >> 24) & 0xffU).to_byte()
}

///|
pub fn bytes_find_byte(buf : Array[Byte], target : Byte) -> Int? {
  for i = 0; i < buf.length(); i = i + 1 {
    if buf[i] == target {
      return Some(i)
    }
  }
  None
}

///|
pub fn bytes_rfind_byte(buf : Array[Byte], target : Byte) -> Int? {
  let mut i = buf.length() - 1
  while i >= 0 {
    if buf[i] == target {
      return Some(i)
    }
    i = i - 1
  }
  None
}

///|
pub fn bytes_starts_with(buf : Array[Byte], prefix : Array[Byte]) -> Bool {
  if prefix.length() > buf.length() {
    return false
  }
  for i = 0; i < prefix.length(); i = i + 1 {
    if buf[i] != prefix[i] {
      return false
    }
  }
  true
}

///|
pub fn text_repeat(s : String, count : Int) -> String {
  let buf = StringBuilder()
  for i = 0; i < count; i = i + 1 {
    buf.write_string(s)
  }
  buf.to_string()
}

///|
pub fn text_join(parts : Array[String], sep : String) -> String {
  let buf = StringBuilder()
  for i = 0; i < parts.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(sep)
    }
    buf.write_string(parts[i])
  }
  buf.to_string()
}

///|
pub fn text_ascii_lower(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    if ch >= 'A' && ch <= 'Z' {
      buf.write_char(Int::unsafe_to_char(ch.to_int() + 32))
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}
