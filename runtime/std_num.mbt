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
  let mut acc : UInt64 = 0UL
  while i < n {
    let c = chars[i]
    if c < '0' || c > '9' {
      return None
    }
    let d = (c.to_int() - '0'.to_int()).to_uint64()
    if acc > (18446744073709551615UL - d) / 10UL {
      return None
    }
    acc = acc * 10UL + d
    i = i + 1
  }
  if neg {
    if acc > 9223372036854775808UL {
      return None
    }
    Some(0L - acc.reinterpret_as_int64())
  } else {
    if acc > 9223372036854775807UL {
      return None
    }
    Some(acc.reinterpret_as_int64())
  }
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
    if acc > (0xffff_ffff_ffff_ffffUL - d) / 10UL {
      return None
    }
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
pub(all) struct U64Wide {
  hi : UInt64
  lo : UInt64
}

///|
pub fn u64_mul_wide(a : UInt64, b : UInt64) -> U64Wide {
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
  { hi, lo }
}

///|
pub fn f64_to_shortest_compact(x : Double) -> String {
  f64_format_blood_shortest(x, false)
}

///|
/// Blood `push_f64_shortest`: shortest decimal keeping a trailing `.0` for
/// integral values (`PointZero` layout); `-0.0` prints `-0.0`.
pub fn f64_to_shortest_point_zero(x : Double) -> String {
  f64_format_blood_shortest(x, true)
}

///|
/// Re-layout MoonBit's shortest decimal for `x` in Blood's ryu layout: plain
/// decimal when the decimal point is in `1..=16` digits or up to 3 leading
/// fractional zeros, otherwise scientific `d.ddde[-]N` without a `+` sign or
/// zero-padded exponent. `point_zero` keeps `.0` for integral values.
fn f64_format_blood_shortest(x : Double, point_zero : Bool) -> String {
  let bits = x.reinterpret_as_uint64()
  if bits == 0x8000_0000_0000_0000UL {
    return if point_zero { "-0.0" } else { "-0" }
  }
  let neg = (bits >> 63) != 0UL
  let s = x.to_string()
  if s == "inf" || s == "-inf" || s == "NaN" || s == "nan" {
    return s
  }
  let chars = s.to_array()
  let digits = StringBuilder()
  let mut frac_digits = 0
  let mut seen_dot = false
  let mut exp_part = 0
  let mut i = 0
  if i < chars.length() && (chars[i] == '-' || chars[i] == '+') {
    i = i + 1
  }
  let mut evaluating_exp = false
  let mut exp_neg = false
  while i < chars.length() {
    let c = chars[i]
    if evaluating_exp {
      if c == '-' {
        exp_neg = true
      } else if c == '+' {
        ()
      } else {
        exp_part = exp_part * 10 + (c.to_int() - 48)
      }
    } else if c == 'e' || c == 'E' {
      evaluating_exp = true
    } else if c == '.' {
      seen_dot = true
    } else {
      digits.write_char(c)
      if seen_dot {
        frac_digits = frac_digits + 1
      }
    }
    i = i + 1
  }
  let exp10 = if exp_neg { -exp_part } else { exp_part }
  let mut dg = digits.to_string()
  let mut lead = 0
  while lead + 1 < dg.length() && dg.code_unit_at(lead) == '0'.to_int().to_uint16() {
    lead = lead + 1
  }
  dg = dg[lead:].to_owned()
  let point = dg.length() - frac_digits + exp10
  let mut klen = dg.length()
  while klen > 1 && dg.code_unit_at(klen - 1) == '0'.to_int().to_uint16() {
    klen = klen - 1
  }
  let sig = dg[:klen].to_owned()
  let out = StringBuilder()
  if neg {
    out.write_char('-')
  }
  let n = sig.length()
  if point >= 1 && point <= 16 {
    if n <= point {
      out.write_string(sig)
      let mut z = n
      while z < point {
        out.write_char('0')
        z = z + 1
      }
      if point_zero {
        out.write_string(".0")
      }
    } else {
      out.write_string(sig[:point].to_owned())
      out.write_char('.')
      out.write_string(sig[point:].to_owned())
    }
  } else if point <= 0 && -point <= 3 {
    out.write_string("0.")
    let mut z = 0
    while z < -point {
      out.write_char('0')
      z = z + 1
    }
    out.write_string(sig)
  } else {
    out.write_char(sig.code_unit_at(0).unsafe_to_char())
    if n > 1 {
      out.write_char('.')
      out.write_string(sig[1:].to_owned())
    }
    out.write_char('e')
    let e = point - 1
    if e < 0 {
      out.write_char('-')
      out.write_string((-e).to_string())
    } else {
      out.write_string(e.to_string())
    }
  }
  out.to_string()
}


///|
pub trait BloodInt {
  blood_wrapping_neg(Self) -> Self
  blood_bit_not(Self) -> Self
}

///|
pub impl BloodInt for Byte with blood_wrapping_neg(self) {
  (0 - self.to_int()).to_byte()
}

///|
pub impl BloodInt for Byte with blood_bit_not(self) {
  (self.to_int() ^ 0xff).to_byte()
}

///|
pub impl BloodInt for UInt16 with blood_wrapping_neg(self) {
  (0 - self.to_int()).to_uint16()
}

///|
pub impl BloodInt for UInt16 with blood_bit_not(self) {
  (self.to_int() ^ 0xffff).to_uint16()
}

///|
pub impl BloodInt for UInt with blood_wrapping_neg(self) {
  0U - self
}

///|
pub impl BloodInt for UInt with blood_bit_not(self) {
  self.lnot()
}

///|
pub impl BloodInt for UInt64 with blood_wrapping_neg(self) {
  0UL - self
}

///|
pub impl BloodInt for UInt64 with blood_bit_not(self) {
  self.lnot()
}

///|
pub impl BloodInt for Int with blood_wrapping_neg(self) {
  -self
}

///|
pub impl BloodInt for Int with blood_bit_not(self) {
  self.lnot()
}

///|
pub impl BloodInt for Int64 with blood_wrapping_neg(self) {
  -self
}

///|
pub impl BloodInt for Int64 with blood_bit_not(self) {
  self.lnot()
}

///|
pub fn[T : BloodInt] wrapping_neg(x : T) -> T {
  x.blood_wrapping_neg()
}

///|
pub fn[T : BloodInt] bit_not(x : T) -> T {
  x.blood_bit_not()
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
  let bs = b.to_byte_array()
  let n = bs.length()
  if n == 0 {
    raise Malformed(at=0UL)
  }
  let mut i = 0
  let mut neg = false
  if bs[i] == b'-' {
    neg = true
    i = i + 1
  } else if bs[i] == b'+' {
    i = i + 1
  }
  if i >= n {
    raise Malformed(at=i.to_uint64())
  }
  let s = text_from_utf8_slice(bs)
  if s == "Infinity" || s == "+Infinity" || s == "inf" || s == "+inf" {
    return f64_infinity
  }
  if s == "-Infinity" || s == "-inf" {
    return f64_neg_infinity
  }
  if s == "NaN" || s == "nan" || s == "+NaN" || s == "-NaN" {
    return f64_nan
  }
  let mut mant_nonzero = false
  let mut exp10 = 0
  let mut sig_digits = 0
  let mut has_digits = false
  let mut seen_dot = false
  while i < n {
    let ch = bs[i]
    if ch >= b'0' && ch <= b'9' {
      has_digits = true
      let d = ch.to_int() - 48
      if sig_digits == 0 && d == 0 {
        if seen_dot {
          exp10 = exp10 - 1
        }
      } else {
        mant_nonzero = true
        if sig_digits < 19 {
          sig_digits = sig_digits + 1
          if seen_dot {
            exp10 = exp10 - 1
          }
        } else if !seen_dot {
          exp10 = exp10 + 1
        }
      }
      i = i + 1
    } else if ch == b'.' && !seen_dot {
      seen_dot = true
      i = i + 1
    } else {
      break
    }
  }
  if !has_digits {
    raise Malformed(at=i.to_uint64())
  }
  if i < n && (bs[i] == b'e' || bs[i] == b'E') {
    i = i + 1
    let mut exp_neg = false
    if i < n && bs[i] == b'-' {
      exp_neg = true
      i = i + 1
    } else if i < n && bs[i] == b'+' {
      i = i + 1
    }
    if i >= n || bs[i] < b'0' || bs[i] > b'9' {
      raise Malformed(at=i.to_uint64())
    }
    let mut e_val = 0
    while i < n && bs[i] >= b'0' && bs[i] <= b'9' {
      if e_val < 100000 {
        e_val = e_val * 10 + (bs[i].to_int() - 48)
      }
      i = i + 1
    }
    if exp_neg {
      exp10 = exp10 - e_val
    } else {
      exp10 = exp10 + e_val
    }
  }
  if i != n {
    raise Malformed(at=i.to_uint64())
  }
  if !mant_nonzero {
    return if neg { -0.0 } else { 0.0 }
  }
  if exp10 > 309 {
    return if neg { f64_neg_infinity } else { f64_infinity }
  }
  if exp10 < -350 {
    return if neg { -0.0 } else { 0.0 }
  }
  let s_clean = if bs[0] == b'+' {
    let rest : Array[Byte] = Array(capacity=n - 1)
    for j = 1; j < n; j = j + 1 {
      rest.push(bs[j])
    }
    text_from_utf8_slice(rest)
  } else {
    s
  }
  try {
    @string.parse_double(s_clean)
  } catch {
    _ => {
    // Fall back to a canonical scientific spelling: MoonBit's parser rejects
    // some bare mantissas that still fit binary64 (e.g. 17976931348623157e+308).
    let sb = StringBuilder()
    let mut j = 0
    if bs[j] == b'-' || bs[j] == b'+' {
      if bs[j] == b'-' {
        sb.write_char('-')
      }
      j = j + 1
    }
    let mut first = true
    let mut written = false
    while j < n && bs[j] != b'e' && bs[j] != b'E' {
      if bs[j] != b'.' {
        if first {
          sb.write_char(bs[j].to_char())
          first = false
        } else {
          if !written {
            sb.write_char('.')
            written = true
          }
          sb.write_char(bs[j].to_char())
        }
      }
      j = j + 1
    }
    let norm = sb.to_string() + "e" + exp10.to_string()
    try {
      @string.parse_double(norm)
    } catch {
      _ => raise Malformed(at=0UL)
    }
    }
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
pub let u64_min : UInt64 = 0UL

///|
pub let u32_min : UInt = 0U

///|
pub let u16_min : UInt16 = (0 : UInt16)

///|
pub let u16_max : UInt16 = (65535 : UInt16)

///|
pub let u8_min : Byte = (0 : Byte)

///|
pub let u8_max : Byte = (255 : Byte)

///|
pub let i16_min : Int = -32768

///|
pub let i16_max : Int = 32767

///|
pub let i8_min : Int = -128

///|
pub let i8_max : Int = 127

///|
pub suberror Overflow {
  Overflow
}

///|
pub trait BloodChecked {
  blood_checked_add(Self, Self) -> Self raise
  blood_checked_sub(Self, Self) -> Self raise
  blood_checked_mul(Self, Self) -> Self raise
  blood_checked_div(Self, Self) -> Self raise
  blood_checked_rem(Self, Self) -> Self raise
  blood_checked_neg(Self) -> Self raise
}

///|
pub impl BloodChecked for Int64 with blood_checked_add(self, b) {
  let r = self + b
  if (b > 0L && r < self) || (b < 0L && r > self) {
    raise Overflow
  }
  r
}

///|
pub impl BloodChecked for Int64 with blood_checked_sub(self, b) {
  let r = self - b
  if (b < 0L && r < self) || (b > 0L && r > self) {
    raise Overflow
  }
  r
}

///|
pub impl BloodChecked for Int64 with blood_checked_mul(self, b) {
  if self == 0L || b == 0L {
    return 0L
  }
  if (self == -1L && b == i64_min) || (b == -1L && self == i64_min) {
    raise Overflow
  }
  let r = self * b
  if r / self != b {
    raise Overflow
  }
  r
}

///|
pub impl BloodChecked for Int64 with blood_checked_div(self, b) {
  if b == 0L {
    raise DivByZero
  }
  if self == i64_min && b == -1L {
    raise Overflow
  }
  self / b
}

///|
pub impl BloodChecked for Int64 with blood_checked_rem(self, b) {
  if b == 0L {
    raise DivByZero
  }
  if self == i64_min && b == -1L {
    raise Overflow
  }
  self % b
}

///|
pub impl BloodChecked for Int64 with blood_checked_neg(self) {
  if self == i64_min {
    raise Overflow
  }
  -self
}

///|
pub impl BloodChecked for Int with blood_checked_add(self, b) {
  let r = self.to_int64() + b.to_int64()
  if r < -2147483648L || r > 2147483647L {
    raise Overflow
  }
  r.to_int()
}

///|
pub impl BloodChecked for Int with blood_checked_sub(self, b) {
  let r = self.to_int64() - b.to_int64()
  if r < -2147483648L || r > 2147483647L {
    raise Overflow
  }
  r.to_int()
}

///|
pub impl BloodChecked for Int with blood_checked_mul(self, b) {
  let r = self.to_int64() * b.to_int64()
  if r < -2147483648L || r > 2147483647L {
    raise Overflow
  }
  r.to_int()
}

///|
pub impl BloodChecked for Int with blood_checked_div(self, b) {
  if b == 0 {
    raise DivByZero
  }
  if self == i32_min && b == -1 {
    raise Overflow
  }
  self / b
}

///|
pub impl BloodChecked for Int with blood_checked_rem(self, b) {
  if b == 0 {
    raise DivByZero
  }
  if self == i32_min && b == -1 {
    raise Overflow
  }
  self % b
}

///|
pub impl BloodChecked for Int with blood_checked_neg(self) {
  if self == i32_min {
    raise Overflow
  }
  -self
}

///|
pub impl BloodChecked for UInt64 with blood_checked_add(self, b) {
  let r = self + b
  if r < self {
    raise Overflow
  }
  r
}

///|
pub impl BloodChecked for UInt64 with blood_checked_sub(self, b) {
  if self < b {
    raise Overflow
  }
  self - b
}

///|
pub impl BloodChecked for UInt64 with blood_checked_mul(self, b) {
  if self == 0UL || b == 0UL {
    return 0UL
  }
  let r = self * b
  if r / self != b {
    raise Overflow
  }
  r
}

///|
pub impl BloodChecked for UInt64 with blood_checked_div(self, b) {
  if b == 0UL {
    raise DivByZero
  }
  self / b
}

///|
pub impl BloodChecked for UInt64 with blood_checked_rem(self, b) {
  if b == 0UL {
    raise DivByZero
  }
  self % b
}

///|
pub impl BloodChecked for UInt64 with blood_checked_neg(self) {
  if self != 0UL {
    raise Overflow
  }
  0UL
}

///|
pub impl BloodChecked for UInt with blood_checked_add(self, b) {
  let r = self.to_uint64() + b.to_uint64()
  if r > 0xffff_ffffUL {
    raise Overflow
  }
  r.to_uint()
}

///|
pub impl BloodChecked for UInt with blood_checked_sub(self, b) {
  if self < b {
    raise Overflow
  }
  self - b
}

///|
pub impl BloodChecked for UInt with blood_checked_mul(self, b) {
  let r = self.to_uint64() * b.to_uint64()
  if r > 0xffff_ffffUL {
    raise Overflow
  }
  r.to_uint()
}

///|
pub impl BloodChecked for UInt with blood_checked_div(self, b) {
  if b == 0U {
    raise DivByZero
  }
  self / b
}

///|
pub impl BloodChecked for UInt with blood_checked_rem(self, b) {
  if b == 0U {
    raise DivByZero
  }
  self % b
}

///|
pub impl BloodChecked for UInt with blood_checked_neg(self) {
  if self != 0U {
    raise Overflow
  }
  0U
}

///|
pub impl BloodChecked for Byte with blood_checked_add(self, b) {
  let r = self.to_int() + b.to_int()
  if r > 255 {
    raise Overflow
  }
  r.to_byte()
}

///|
pub impl BloodChecked for Byte with blood_checked_sub(self, b) {
  if self.to_int() < b.to_int() {
    raise Overflow
  }
  (self.to_int() - b.to_int()).to_byte()
}

///|
pub impl BloodChecked for Byte with blood_checked_mul(self, b) {
  let r = self.to_int() * b.to_int()
  if r > 255 {
    raise Overflow
  }
  r.to_byte()
}

///|
pub impl BloodChecked for Byte with blood_checked_div(self, b) {
  if b == (0 : Byte) {
    raise DivByZero
  }
  (self.to_int() / b.to_int()).to_byte()
}

///|
pub impl BloodChecked for Byte with blood_checked_rem(self, b) {
  if b == (0 : Byte) {
    raise DivByZero
  }
  (self.to_int() % b.to_int()).to_byte()
}

///|
pub impl BloodChecked for Byte with blood_checked_neg(self) {
  if self != (0 : Byte) {
    raise Overflow
  }
  (0 : Byte)
}

///|
pub impl BloodChecked for UInt16 with blood_checked_add(self, b) {
  let r = self.to_int() + b.to_int()
  if r > 65535 {
    raise Overflow
  }
  r.to_uint16()
}

///|
pub impl BloodChecked for UInt16 with blood_checked_sub(self, b) {
  if self.to_int() < b.to_int() {
    raise Overflow
  }
  (self.to_int() - b.to_int()).to_uint16()
}

///|
pub impl BloodChecked for UInt16 with blood_checked_mul(self, b) {
  let r = self.to_int() * b.to_int()
  if r > 65535 {
    raise Overflow
  }
  r.to_uint16()
}

///|
pub impl BloodChecked for UInt16 with blood_checked_div(self, b) {
  if b == (0 : UInt16) {
    raise DivByZero
  }
  (self.to_int() / b.to_int()).to_uint16()
}

///|
pub impl BloodChecked for UInt16 with blood_checked_rem(self, b) {
  if b == (0 : UInt16) {
    raise DivByZero
  }
  (self.to_int() % b.to_int()).to_uint16()
}

///|
pub impl BloodChecked for UInt16 with blood_checked_neg(self) {
  if self != (0 : UInt16) {
    raise Overflow
  }
  (0 : UInt16)
}

///|
pub fn i8_checked_add(a : Int, b : Int) -> Int raise {
  let r = a + b
  if r < -128 || r > 127 {
    raise Overflow
  }
  r
}

///|
pub fn i8_checked_sub(a : Int, b : Int) -> Int raise {
  let r = a - b
  if r < -128 || r > 127 {
    raise Overflow
  }
  r
}

///|
pub fn i8_checked_mul(a : Int, b : Int) -> Int raise {
  let r = a * b
  if r < -128 || r > 127 {
    raise Overflow
  }
  r
}

///|
pub fn i8_checked_div(a : Int, b : Int) -> Int raise {
  if b == 0 {
    raise DivByZero
  }
  if a == -128 && b == -1 {
    raise Overflow
  }
  a / b
}

///|
pub fn i8_checked_rem(a : Int, b : Int) -> Int raise {
  if b == 0 {
    raise DivByZero
  }
  if a == -128 && b == -1 {
    raise Overflow
  }
  a % b
}

///|
pub fn i8_checked_neg(a : Int) -> Int raise {
  if a == -128 {
    raise Overflow
  }
  -a
}

///|
pub fn i8_wrapping_add(a : Int, b : Int) -> Int {
  let r = (a + b) & 0xff
  if r >= 128 { r - 256 } else { r }
}

///|
pub fn i8_wrapping_sub(a : Int, b : Int) -> Int {
  let r = (a - b) & 0xff
  if r >= 128 { r - 256 } else { r }
}

///|
pub fn i8_wrapping_mul(a : Int, b : Int) -> Int {
  let r = (a * b) & 0xff
  if r >= 128 { r - 256 } else { r }
}

///|
pub fn i8_wrapping_neg(a : Int) -> Int {
  let r = (0 - a) & 0xff
  if r >= 128 { r - 256 } else { r }
}

///|
pub fn i16_checked_add(a : Int, b : Int) -> Int raise {
  let r = a + b
  if r < -32768 || r > 32767 {
    raise Overflow
  }
  r
}

///|
pub fn i16_checked_sub(a : Int, b : Int) -> Int raise {
  let r = a - b
  if r < -32768 || r > 32767 {
    raise Overflow
  }
  r
}

///|
pub fn i16_checked_mul(a : Int, b : Int) -> Int raise {
  let r = a * b
  if r < -32768 || r > 32767 {
    raise Overflow
  }
  r
}

///|
pub fn i16_checked_div(a : Int, b : Int) -> Int raise {
  if b == 0 {
    raise DivByZero
  }
  if a == -32768 && b == -1 {
    raise Overflow
  }
  a / b
}

///|
pub fn i16_checked_rem(a : Int, b : Int) -> Int raise {
  if b == 0 {
    raise DivByZero
  }
  if a == -32768 && b == -1 {
    raise Overflow
  }
  a % b
}

///|
pub fn i16_checked_neg(a : Int) -> Int raise {
  if a == -32768 {
    raise Overflow
  }
  -a
}

///|
pub fn i16_wrapping_add(a : Int, b : Int) -> Int {
  let r = (a + b) & 0xffff
  if r >= 32768 { r - 65536 } else { r }
}

///|
pub fn i16_wrapping_sub(a : Int, b : Int) -> Int {
  let r = (a - b) & 0xffff
  if r >= 32768 { r - 65536 } else { r }
}

///|
pub fn i16_wrapping_mul(a : Int, b : Int) -> Int {
  let r = (a * b) & 0xffff
  if r >= 32768 { r - 65536 } else { r }
}

///|
pub fn i16_wrapping_neg(a : Int) -> Int {
  let r = (0 - a) & 0xffff
  if r >= 32768 { r - 65536 } else { r }
}

///|
pub fn[T : BloodChecked] checked_add(a : T, b : T) -> T raise {
  a.blood_checked_add(b)
}

///|
pub fn[T : BloodChecked] checked_sub(a : T, b : T) -> T raise {
  a.blood_checked_sub(b)
}

///|
pub fn[T : BloodChecked] checked_mul(a : T, b : T) -> T raise {
  a.blood_checked_mul(b)
}

///|
pub fn[T : BloodChecked] checked_div(a : T, b : T) -> T raise {
  a.blood_checked_div(b)
}

///|
pub fn[T : BloodChecked] checked_rem(a : T, b : T) -> T raise {
  a.blood_checked_rem(b)
}

///|
pub fn[T : BloodChecked] checked_neg(a : T) -> T raise {
  a.blood_checked_neg()
}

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
pub fn[T : BloodNum] to_i16(x : T) -> Int {
  (x.blood_to_i32() << 16) >> 16
}

///|
pub fn[T : BloodNum] to_i8(x : T) -> Int {
  (x.blood_to_i32() << 24) >> 24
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
#derive(Eq)
pub(all) enum Ordering {
  Less
  Equal
  Greater
}

///|
pub fn[T : ToByteArray] num_parse_u32_bytes(b : T) -> UInt raise Malformed {
  let s = text_from_utf8_slice(b)
  match num_parse_u32(s) {
    Some(v) => v
    None => raise Malformed(at=0UL)
  }
}

///|
pub fn[T : ToByteArray] num_parse_u64_bytes(b : T) -> UInt64 raise Malformed {
  let s = text_from_utf8_slice(b)
  match num_parse_u64(s) {
    Some(v) => v
    None => raise Malformed(at=0UL)
  }
}

///|
pub fn[T : ToByteArray] num_parse_i64_bytes(b : T) -> Int64 raise Malformed {
  let s = text_from_utf8_slice(b)
  match num_parse_i64(s) {
    Some(v) => v
    None => raise Malformed(at=0UL)
  }
}

///|
pub fn base_to_u32(x : Int) -> UInt {
  x.reinterpret_as_uint()
}

///|
pub fn base_to_u64(x : Int) -> UInt64 {
  x.to_int64().reinterpret_as_uint64()
}

///|
pub trait BloodRotate {
  blood_rotate_left(Self, Int) -> Self
  blood_rotate_right(Self, Int) -> Self
}

///|
pub impl BloodRotate for UInt with blood_rotate_left(self, n) {
  let s = n & 31
  if s == 0 {
    self
  } else {
    (self << s) | (self >> (32 - s))
  }
}

///|
pub impl BloodRotate for UInt with blood_rotate_right(self, n) {
  let s = n & 31
  if s == 0 {
    self
  } else {
    (self >> s) | (self << (32 - s))
  }
}

///|
pub impl BloodRotate for UInt64 with blood_rotate_left(self, n) {
  let s = n & 63
  if s == 0 {
    self
  } else {
    (self << s) | (self >> (64 - s))
  }
}

///|
pub impl BloodRotate for UInt64 with blood_rotate_right(self, n) {
  let s = n & 63
  if s == 0 {
    self
  } else {
    (self >> s) | (self << (64 - s))
  }
}

///|
pub fn[T : BloodRotate, N : BloodNum] rotate_left(x : T, n : N) -> T {
  x.blood_rotate_left(n.blood_to_i32())
}

///|
pub fn[T : BloodRotate, N : BloodNum] rotate_right(x : T, n : N) -> T {
  x.blood_rotate_right(n.blood_to_i32())
}

///|
pub trait BloodRoundTiesEven {
  blood_round_ties_even(Self) -> Self
}

///|
pub impl BloodRoundTiesEven for Double with blood_round_ties_even(self) {
  if !f64_is_finite(self) || self == 0.0 {
    return self
  }
  let r = self.round()
  let diff = (r - self).abs()
  if diff == 0.5 && (r % 2.0) != 0.0 {
    if r > self {
      r - 1.0
    } else {
      r + 1.0
    }
  } else {
    r
  }
}

///|
pub impl BloodRoundTiesEven for Float with blood_round_ties_even(self) {
  Float::from_double(BloodRoundTiesEven::blood_round_ties_even(self.to_double()))
}

///|
pub fn[T : BloodRoundTiesEven] round_ties_even(x : T) -> T {
  x.blood_round_ties_even()
}

///|
pub fn[T] dbg(x : T) -> T {
  x
}
