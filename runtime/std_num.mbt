///|
/// Pure MoonBit runtime shims for Blood `std.num`, `std.f64`, `std.f32`, and `base.*`.
pub fn[T : Compare] num_min(a : T, b : T) -> T {
  if a <= b { a } else { b }
}

///|
pub fn[T : Compare] num_max(a : T, b : T) -> T {
  if a >= b { a } else { b }
}

///|
pub fn[T : Compare] num_clamp(x : T, lo : T, hi : T) -> T {
  if x < lo {
    lo
  } else if x > hi {
    hi
  } else {
    x
  }
}

///|
pub fn num_parse_i64(s : String) -> Int64? {
  let chars = s.to_array()
  let n = chars.length()
  if n == 0 {
    return None
  }
  let mut i = 0
  let mut neg = false
  if chars[0] == '-' {
    neg = true
    i = 1
  } else if chars[0] == '+' {
    i = 1
  }
  if i >= n {
    return None
  }
  let mut acc : Int64 = 0L
  while i < n {
    let c = chars[i]
    if c < '0' || c > '9' {
      return None
    }
    let d = (c.to_int() - '0'.to_int()).to_int64()
    acc = acc * 10L + d
    i = i + 1
  }
  Some(if neg { -acc } else { acc })
}

///|
pub fn num_parse_u64(s : String) -> UInt64? {
  let chars = s.to_array()
  let n = chars.length()
  if n == 0 {
    return None
  }
  let mut acc : UInt64 = 0UL
  for i = 0; i < n; i = i + 1 {
    let c = chars[i]
    if c < '0' || c > '9' {
      return None
    }
    let d = (c.to_int() - '0'.to_int()).to_uint64()
    acc = acc * 10UL + d
  }
  Some(acc)
}

///|
pub fn num_parse_u32(s : String) -> UInt? {
  match num_parse_u64(s) {
    Some(v) =>
      if v <= 0xffff_ffffUL {
        Some(v.to_uint())
      } else {
        None
      }
    None => None
  }
}

///|
pub fn f64_from_bits(bits : UInt64) -> Double {
  bits.reinterpret_as_double()
}

///|
pub fn f64_to_bits(x : Double) -> UInt64 {
  x.reinterpret_as_uint64()
}

///|
pub fn f32_from_bits(bits : UInt) -> Float {
  Float::reinterpret_from_uint(bits)
}

///|
pub let f64_infinity : Double = 0x7ff0_0000_0000_0000UL.reinterpret_as_double()

///|
pub let f64_neg_infinity : Double = 0xfff0_0000_0000_0000UL.reinterpret_as_double()

///|
pub let f64_nan : Double = 0x7ff8_0000_0000_0000UL.reinterpret_as_double()

///|
pub let u64_max : UInt64 = 0xffff_ffff_ffff_ffffUL

///|
pub let u32_max : UInt = 0xffff_ffffU

///|
pub let i64_max : Int64 = 9223372036854775807L

///|
pub let i64_min : Int64 = -9223372036854775808L

///|
pub let i32_max : Int = 2147483647

///|
pub let i32_min : Int = -2147483648

///|
pub fn base_to_u32(x : Int) -> UInt {
  x.reinterpret_as_uint()
}

///|
pub fn base_to_u64(x : Int) -> UInt64 {
  x.to_int64().reinterpret_as_uint64()
}
