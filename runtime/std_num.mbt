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
pub let f64_e : Double = 2.718281828459045

///|
pub fn u64_mul_wide(a : UInt64, b : UInt64) -> (UInt64, UInt64) {
  let mask = 0xffff_ffffUL
  let a_lo = a & mask
  let a_hi = a >> 32
  let b_lo = b & mask
  let b_hi = b >> 32
  let p0 = a_lo * b_lo
  let p1 = a_lo * b_hi
  let p2 = a_hi * b_lo
  let p3 = a_hi * b_hi
  let mid = (p0 >> 32) + (p1 & mask) + (p2 & mask)
  let lo = (p0 & mask) | (mid << 32)
  let hi = p3 + (p1 >> 32) + (p2 >> 32) + (mid >> 32)
  (hi, lo)
}

///|
fn f64_split(x : Double) -> (Double, Double) {
  let c = 134217729.0 * x
  let hi = c - (c - x)
  let lo = x - hi
  (hi, lo)
}

///|
pub fn f64_fma(a : Double, b : Double, c : Double) -> Double {
  if !f64_is_finite(a) || !f64_is_finite(b) || !f64_is_finite(c) {
    return a * b + c
  }
  if a == 0.0 || b == 0.0 {
    return a * b + c
  }
  let p = a * b
  if !f64_is_finite(p) || p == 0.0 {
    return p + c
  }
  let (a_hi, a_lo) = f64_split(a)
  let (b_hi, b_lo) = f64_split(b)
  let err = ((a_hi * b_hi - p) + a_hi * b_lo + a_lo * b_hi) + a_lo * b_lo
  if !f64_is_finite(err) {
    return p + c
  }
  let s = p + c
  let v = s - p
  let d = (p - (s - v)) + (c - v)
  s + (d + err)
}

///|
pub fn[T : ToByteArray] num_parse_f64_bytes(b : T) -> Double raise Malformed {
  let s = text_from_utf8_slice(b)
  try {
    @strconv.parse_double(s)
  } catch {
    _ => raise Malformed(at=0UL)
  }
}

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
pub fn f64_copysign(mag : Double, sgn : Double) -> Double {
  let m = mag.reinterpret_as_uint64() & 0x7fff_ffff_ffff_ffffUL
  let s = sgn.reinterpret_as_uint64() & 0x8000_0000_0000_0000UL
  (m | s).reinterpret_as_double()
}

///|
pub fn f64_is_finite(x : Double) -> Bool {
  !x.is_nan() && !x.is_inf()
}

///|
pub trait BloodNum {
  blood_to_u8(Self) -> Byte
  blood_to_u16(Self) -> UInt16
  blood_to_u32(Self) -> UInt
  blood_to_u64(Self) -> UInt64
  blood_to_i32(Self) -> Int
  blood_to_i64(Self) -> Int64
  blood_to_f32(Self) -> Float
  blood_to_f64(Self) -> Double
}

///|
pub impl BloodNum for Byte with blood_to_u8(self) {
  self
}

///|
pub impl BloodNum for Byte with blood_to_u16(self) {
  self.to_int().to_uint16()
}

///|
pub impl BloodNum for Byte with blood_to_u32(self) {
  self.to_uint()
}

///|
pub impl BloodNum for Byte with blood_to_u64(self) {
  self.to_uint64()
}

///|
pub impl BloodNum for Byte with blood_to_i32(self) {
  self.to_int()
}

///|
pub impl BloodNum for Byte with blood_to_i64(self) {
  self.to_int64()
}

///|
pub impl BloodNum for Byte with blood_to_f32(self) {
  Float::from_double(self.to_double())
}

///|
pub impl BloodNum for Byte with blood_to_f64(self) {
  self.to_double()
}

///|
pub impl BloodNum for UInt16 with blood_to_u8(self) {
  self.to_int().to_byte()
}

///|
pub impl BloodNum for UInt16 with blood_to_u16(self) {
  self
}

///|
pub impl BloodNum for UInt16 with blood_to_u32(self) {
  self.to_int().reinterpret_as_uint()
}

///|
pub impl BloodNum for UInt16 with blood_to_u64(self) {
  self.to_int().to_uint64()
}

///|
pub impl BloodNum for UInt16 with blood_to_i32(self) {
  self.to_int()
}

///|
pub impl BloodNum for UInt16 with blood_to_i64(self) {
  self.to_int().to_int64()
}

///|
pub impl BloodNum for UInt16 with blood_to_f32(self) {
  Float::from_int(self.to_int())
}

///|
pub impl BloodNum for UInt16 with blood_to_f64(self) {
  self.to_int().to_double()
}

///|
pub impl BloodNum for UInt with blood_to_u8(self) {
  self.reinterpret_as_int().to_byte()
}

///|
pub impl BloodNum for UInt with blood_to_u16(self) {
  self.reinterpret_as_int().to_uint16()
}

///|
pub impl BloodNum for UInt with blood_to_u32(self) {
  self
}

///|
pub impl BloodNum for UInt with blood_to_u64(self) {
  self.to_uint64()
}

///|
pub impl BloodNum for UInt with blood_to_i32(self) {
  self.reinterpret_as_int()
}

///|
pub impl BloodNum for UInt with blood_to_i64(self) {
  self.to_uint64().reinterpret_as_int64()
}

///|
pub impl BloodNum for UInt with blood_to_f32(self) {
  Float::from_double(self.to_double())
}

///|
pub impl BloodNum for UInt with blood_to_f64(self) {
  self.to_double()
}

///|
pub impl BloodNum for UInt64 with blood_to_u8(self) {
  self.to_byte()
}

///|
pub impl BloodNum for UInt64 with blood_to_u16(self) {
  self.to_int().to_uint16()
}

///|
pub impl BloodNum for UInt64 with blood_to_u32(self) {
  self.to_uint()
}

///|
pub impl BloodNum for UInt64 with blood_to_u64(self) {
  self
}

///|
pub impl BloodNum for UInt64 with blood_to_i32(self) {
  self.to_int()
}

///|
pub impl BloodNum for UInt64 with blood_to_i64(self) {
  self.reinterpret_as_int64()
}

///|
pub impl BloodNum for UInt64 with blood_to_f32(self) {
  Float::from_double(self.to_double())
}

///|
pub impl BloodNum for UInt64 with blood_to_f64(self) {
  self.to_double()
}

///|
pub impl BloodNum for Int with blood_to_u8(self) {
  self.to_byte()
}

///|
pub impl BloodNum for Int with blood_to_u16(self) {
  self.to_uint16()
}

///|
pub impl BloodNum for Int with blood_to_u32(self) {
  self.reinterpret_as_uint()
}

///|
pub impl BloodNum for Int with blood_to_u64(self) {
  self.to_int64().reinterpret_as_uint64()
}

///|
pub impl BloodNum for Int with blood_to_i32(self) {
  self
}

///|
pub impl BloodNum for Int with blood_to_i64(self) {
  self.to_int64()
}

///|
pub impl BloodNum for Int with blood_to_f32(self) {
  Float::from_int(self)
}

///|
pub impl BloodNum for Int with blood_to_f64(self) {
  self.to_double()
}

///|
pub impl BloodNum for Int64 with blood_to_u8(self) {
  self.to_byte()
}

///|
pub impl BloodNum for Int64 with blood_to_u16(self) {
  self.to_int().to_uint16()
}

///|
pub impl BloodNum for Int64 with blood_to_u32(self) {
  self.to_int().reinterpret_as_uint()
}

///|
pub impl BloodNum for Int64 with blood_to_u64(self) {
  self.reinterpret_as_uint64()
}

///|
pub impl BloodNum for Int64 with blood_to_i32(self) {
  self.to_int()
}

///|
pub impl BloodNum for Int64 with blood_to_i64(self) {
  self
}

///|
pub impl BloodNum for Int64 with blood_to_f32(self) {
  Float::from_double(self.to_double())
}

///|
pub impl BloodNum for Int64 with blood_to_f64(self) {
  self.to_double()
}

///|
pub impl BloodNum for Float with blood_to_u8(self) {
  self.to_int().to_byte()
}

///|
pub impl BloodNum for Float with blood_to_u16(self) {
  self.to_int().to_uint16()
}

///|
pub impl BloodNum for Float with blood_to_u32(self) {
  self.to_uint()
}

///|
pub impl BloodNum for Float with blood_to_u64(self) {
  self.to_uint64()
}

///|
pub impl BloodNum for Float with blood_to_i32(self) {
  self.to_int()
}

///|
pub impl BloodNum for Float with blood_to_i64(self) {
  self.to_int64()
}

///|
pub impl BloodNum for Float with blood_to_f32(self) {
  self
}

///|
pub impl BloodNum for Float with blood_to_f64(self) {
  self.to_double()
}

///|
pub impl BloodNum for Double with blood_to_u8(self) {
  self.to_int().to_byte()
}

///|
pub impl BloodNum for Double with blood_to_u16(self) {
  self.to_int().to_uint16()
}

///|
pub impl BloodNum for Double with blood_to_u32(self) {
  self.to_uint()
}

///|
pub impl BloodNum for Double with blood_to_u64(self) {
  self.to_uint64()
}

///|
pub impl BloodNum for Double with blood_to_i32(self) {
  self.to_int()
}

///|
pub impl BloodNum for Double with blood_to_i64(self) {
  self.to_int64()
}

///|
pub impl BloodNum for Double with blood_to_f32(self) {
  Float::from_double(self)
}

///|
pub impl BloodNum for Double with blood_to_f64(self) {
  self
}

///|
pub fn[T : BloodNum] to_u8(x : T) -> Byte {
  x.blood_to_u8()
}

///|
pub fn[T : BloodNum] to_u16(x : T) -> UInt16 {
  x.blood_to_u16()
}

///|
pub fn[T : BloodNum] to_u32(x : T) -> UInt {
  x.blood_to_u32()
}

///|
pub fn[T : BloodNum] to_u64(x : T) -> UInt64 {
  x.blood_to_u64()
}

///|
pub fn[T : BloodNum] to_i32(x : T) -> Int {
  x.blood_to_i32()
}

///|
pub fn[T : BloodNum] to_i64(x : T) -> Int64 {
  x.blood_to_i64()
}

///|
pub fn[T : BloodNum] to_f32(x : T) -> Float {
  x.blood_to_f32()
}

///|
pub fn[T : BloodNum] to_f64(x : T) -> Double {
  x.blood_to_f64()
}

///|
pub fn base_to_u32(x : Int) -> UInt {
  x.reinterpret_as_uint()
}

///|
pub fn base_to_u64(x : Int) -> UInt64 {
  x.to_int64().reinterpret_as_uint64()
}
