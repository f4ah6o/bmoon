///|
test "decimal parsers distinguish a sign, invalid digits and the u32 limit" {
  for input in ["", "+", "-", "1/", "1:", " 0", "1 "] {
    assert_eq(@runtime.num_parse_i64(input), None)
  }
  assert_eq(@runtime.num_parse_i64("+09"), Some(9L))
  assert_eq(@runtime.num_parse_i64("-90"), Some(-90L))
  assert_eq(@runtime.num_parse_u32("4294967295"), Some(0xffff_ffffU))
  assert_eq(@runtime.num_parse_u32("4294967296"), None)
  for input in ["", "-1", "9/", ":0"] {
    assert_eq(@runtime.num_parse_u64(input), None)
  }
}

///|
test "radix bounds accept 2 and 36 and report the first invalid digit" {
  assert_eq(
    @runtime.bigint_parse_radix("+101", 2),
    @runtime.bigint_from_i64(5L),
  )
  assert_eq(
    @runtime.bigint_parse_radix("-Z", 36),
    @runtime.bigint_from_i64(-35L),
  )
  assert_eq(
    @runtime.bigint_parse_radix("Az", 36),
    @runtime.bigint_from_i64(395L),
  )
  assert_eq(
    @runtime.bigint_to_str_radix(@runtime.bigint_from_i64(-35L), 36),
    "-z",
  )
  for
    pair in [
      ("1", 1, 0UL),
      ("z", 37, 0UL),
      ("", 10, 0UL),
      ("-", 10, 1UL),
      ("+12", 2, 2UL),
      ("fG", 16, 1UL),
      ("9:", 10, 1UL),
    ] {
    let at = try {
      ignore(@runtime.bigint_parse_radix(pair.0, pair.1))
      None
    } catch {
      @runtime.Malformed(at~) => Some(at)
    }
    assert_eq(at, Some(pair.2))
  }
}

///|
test "wide multiplication carries across words and wrapping preserves low bits" {
  // Exact product computed with arbitrary-precision integers.
  let wide = @runtime.u64_mul_wide(0x123456789abcdef0UL, 0xfedcba9876543210UL)
  assert_eq((wide.hi, wide.lo), (0x121fa00ad77d7422UL, 0x236d88fe5618cf00UL))
  assert_eq(
    @runtime.bigint_to_u64_wrapping(@runtime.bigint_from_i64(-1L)),
    0xffffffffffffffffUL,
  )
  let n = @runtime.bigint_from_u64(0x8000000000000000UL)
  assert_eq(@runtime.bigint_to_i64_wrapping(n), -9223372036854775808L)
  assert_eq(@runtime.bigint_bit_len(n), 64UL)
  assert_eq(@runtime.bigint_bit_len(@runtime.bigint_zero()), 0UL)
}

///|
test "UTF-16 scalar endpoints and isolated surrogates have distinct WTF-8 bytes" {
  let units : Array[UInt16] = [
    0x7f, 0x80, 0x7ff, 0x800, 0xd800, 0xdc00, 0xdbff, 0xdfff,
  ]
  let encoded = @runtime.utf16_to_wtf8(units)
  assert_eq(@runtime.enc_hex_str(encoded), "7fc280dfbfe0a080f0908080f48fbfbf")
  assert_eq(@runtime.utf16_utf8_to_utf16(encoded), units)
  assert_eq(
    @runtime.enc_hex_str(@runtime.utf16_to_wtf8([0xdc00, 0xd800])),
    "edb080eda080",
  )
  assert_false(@runtime.utf16_is_high_surrogate(0xd7ff))
  assert_false(@runtime.utf16_is_high_surrogate(0xdc00))
  assert_false(@runtime.utf16_is_low_surrogate(0xdbff))
  assert_false(@runtime.utf16_is_low_surrogate(0xe000))
}

///|
test "Gregorian leap centuries and negative days relative to the Unix epoch" {
  assert_eq(@runtime.time_days_in_month(1900L, 2), 28)
  assert_eq(@runtime.time_days_in_month(2000L, 2), 29)
  // Independent UTC day numbers, including the March-based era boundary.
  for
    date in [
      (-400L, 2, 29, -865566L),
      (-1L, 12, 31, -719529L),
      (0L, 2, 29, -719469L),
      (0L, 3, 1, -719468L),
      (1900L, 3, 1, -25508L),
      (1969L, 12, 31, -1L),
      (2000L, 2, 29, 11016L),
    ] {
    let (y, m, d, days) = date
    assert_eq(@runtime.time_days_from_civil(y, m, d), days)
    assert_eq(@runtime.time_civil_from_days(days), (y, m, d))
  }
}

///|
test "slice comparison uses the first difference then the length of equal prefixes" {
  assert_true(@runtime.slice_cmp([2], [1, 3]) == @runtime.Ordering::Greater)
  assert_true(@runtime.slice_cmp([1, 2], [1]) == @runtime.Ordering::Greater)
  assert_true(@runtime.slice_cmp([1], [1, 2]) == @runtime.Ordering::Less)
  assert_true(@runtime.slice_cmp([1, 2], [1, 2]) == @runtime.Ordering::Equal)
  assert_true(@runtime.slice_cmp([], [0]) == @runtime.Ordering::Less)
}

///|
test "JavaScript identifiers separate start characters, continuation marks and separators" {
  for
    cp in [
      0x24, 0x41, 0x5a, 0x5f, 0x61, 0x7a, 0xaa, 0xb5, 0xc0, 0xd6, 0xd8, 0xf6, 0xf8,
      0x391, 0x3a1, 0x3a3, 0x410, 0x4e00, 0x9fff, 0xac00, 0xd7a3, 0xff21, 0xff3a,
      0xff41, 0xff5a,
      // Armenian, Hebrew, Arabic, Devanagari, Thai, kana and CJK letters.
       0x531, 0x556, 0x5d0, 0x5ea, 0x620, 0x64a, 0x904, 0x939, 0xe01, 0xe30, 0x3041,
      0x3096, 0x30a1, 0x30fa, 0x3400, 0x4dbf, 0xff66, 0xffbe,
    ] {
    assert_true(@runtime.unorm_id_start(cp))
    assert_true(@runtime.unorm_id_continue(cp))
  }
  for
    cp in [
      0x30, 0x39, 0xb7, 0x300, 0x36f, 0x660, 0x669, 0x966, 0x96f, 0x200c, 0x200d,
      0x203f, 0x2040,
    ] {
    assert_false(@runtime.unorm_id_start(cp))
    assert_true(@runtime.unorm_id_continue(cp))
  }
  for
    cp in [
      0x20, 0x2f, 0x3a, 0x40, 0x5b, 0x60, 0x7b, 0xd7, 0xf7, 0x2028, 0x2029, 0x55a,
      0x5be, 0x60c, 0x964, 0xe3f, 0x3001, 0xff0e,
    ] {
    assert_false(@runtime.unorm_id_start(cp))
    assert_false(@runtime.unorm_id_continue(cp))
  }
}

///|
test "decimal exponents require digits and preserve the sign on underflow" {
  for
    pair in [
      ("1e", 2UL),
      ("1e+", 3UL),
      ("-1E-", 4UL),
      ("1.2.3", 3UL),
      ("0e:", 2UL),
      ("1e9x", 3UL),
    ] {
    let at = try {
      ignore(@runtime.num_parse_f64_bytes(pair.0))
      None
    } catch {
      @runtime.Malformed(at~) => Some(at)
    }
    assert_eq(at, Some(pair.1))
  }
  assert_eq(@runtime.num_parse_f64_bytes("+.90E+02"), 90.0)
  assert_eq(@runtime.num_parse_f64_bytes("-1e310"), @runtime.f64_neg_infinity)
  for input in ["-0E+999999", "-1e-351"] {
    assert_eq(
      @runtime.f64_to_bits(@runtime.num_parse_f64_bytes(input)),
      0x8000_0000_0000_0000UL,
    )
  }
}

///|
test "fused multiply-add retains the low product bit after cancellation" {
  // (1 + 2^-27)(1 - 2^-27) - 1 is exactly -2^-54.
  let u = 1.0 / 134217728.0
  assert_eq(@runtime.f64_fma(1.0 + u, 1.0 - u, -1.0), -(u * u))
  assert_eq(@runtime.f64_fma(0.0, 7.0, -3.0), -3.0)
  assert_false(@runtime.f64_is_finite(@runtime.f64_infinity))
  assert_false(
    @runtime.f64_is_finite(@runtime.f64_from_bits(0x7ff8000000000000UL)),
  )
  assert_true(
    @runtime.f64_is_finite(@runtime.f64_from_bits(0x7fefffffffffffffUL)),
  )
  assert_eq(
    @runtime.f64_to_bits(@runtime.f64_copysign(0.0, -1.0)),
    0x8000000000000000UL,
  )
}

///|
test "BigInt to binary64 rounds to nearest even across mantissa and exponent boundaries" {
  for
    (n, rounded) in [
      (-1L, -1.0),
      (9007199254740991L, 9007199254740991.0),
      (9007199254740992L, 9007199254740992.0),
      (9007199254740993L, 9007199254740992.0),
      (9007199254740995L, 9007199254740996.0),
      (-9007199254740995L, -9007199254740996.0),
      (18014398509481983L, 18014398509481984.0),
      (18014398509481985L, 18014398509481984.0),
      (18014398509481987L, 18014398509481988.0),
    ] {
    assert_eq(@runtime.bigint_to_f64(@runtime.bigint_from_i64(n)), rounded)
  }
  assert_eq(
    @runtime.f64_to_bits(@runtime.bigint_to_f64(@runtime.bigint_zero())),
    0UL,
  )
  // At the top of the exponent range, half a binary64 step is 2^970.
  let one = @runtime.bigint_from_i64(1L)
  let limit = one << 1024
  let midpoint = limit - (one << 970)
  let last = @runtime.bigint_to_f64(midpoint - one)
  assert_eq(@runtime.f64_to_bits(last), 0x7fef_ffff_ffff_ffffUL)
  for x in [midpoint, limit] {
    assert_eq(
      @runtime.f64_to_bits(@runtime.bigint_to_f64(x)),
      0x7ff0_0000_0000_0000UL,
    )
    assert_eq(
      @runtime.f64_to_bits(@runtime.bigint_to_f64(-x)),
      0xfff0_0000_0000_0000UL,
    )
  }
}

///|
test "p1_regression: u16 i16 i8 checked and wrapping runtime bounds" {
  assert_eq(
    try! @runtime.checked_add((65530 : UInt16), (5 : UInt16)),
    (65535 : UInt16),
  )
  let mut u16_ov = false
  try {
    let _ = @runtime.checked_add((65535 : UInt16), (1 : UInt16))
  } catch {
    _ => u16_ov = true
  }
  assert_true(u16_ov)
  assert_eq(try! @runtime.i8_checked_add(120, 7), 127)
  let mut i8_ov = false
  try {
    let _ = @runtime.i8_checked_add(127, 1)
  } catch {
    _ => i8_ov = true
  }
  assert_true(i8_ov)
  assert_eq(@runtime.i8_wrapping_add(127, 1), -128)
  assert_eq(@runtime.i8_wrapping_sub(-128, 1), 127)
  assert_eq(try! @runtime.i16_checked_add(32760, 7), 32767)
  let mut i16_ov = false
  try {
    let _ = @runtime.i16_checked_add(32767, 1)
  } catch {
    _ => i16_ov = true
  }
  assert_true(i16_ov)
  assert_eq(@runtime.i16_wrapping_add(32767, 1), -32768)
  assert_eq(@runtime.i16_wrapping_sub(-32768, 1), 32767)
}
