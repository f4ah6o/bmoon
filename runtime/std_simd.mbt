///|
/// Pure MoonBit portable SIMD emulation for Blood `std.simd.u8x32` and `std.simd.u16x16`.
pub(all) struct SimdMask {
  lanes : FixedArray[Bool]
}

///|
pub fn SimdMask::bitmask(self : SimdMask) -> UInt {
  let mut mask : UInt = 0U
  for i = 0; i < self.lanes.length(); i = i + 1 {
    if self.lanes[i] {
      mask = mask | (1U << i)
    }
  }
  mask
}

///|
pub impl BitAnd for SimdMask with land(self, other) {
  let n = self.lanes.length()
  { lanes: FixedArray::makei(n, fn(i) { self.lanes[i] && other.lanes[i] }) }
}

///|
pub impl BitOr for SimdMask with lor(self, other) {
  let n = self.lanes.length()
  { lanes: FixedArray::makei(n, fn(i) { self.lanes[i] || other.lanes[i] }) }
}

///|
pub impl BitXor for SimdMask with lxor(self, other) {
  let n = self.lanes.length()
  { lanes: FixedArray::makei(n, fn(i) { self.lanes[i] != other.lanes[i] }) }
}

///|
pub(all) struct SimdU8x32 {
  lanes : FixedArray[Byte]
}

///|
pub fn[T : BloodNum] simd_u8x32_splat(v : T) -> SimdU8x32 {
  { lanes: FixedArray::make(32, v.blood_to_u8()) }
}

///|
pub fn simd_u8x32_from_array(arr : FixedArray[Int]) -> SimdU8x32 {
  { lanes: FixedArray::makei(32, fn(i) { arr[i].to_byte() }) }
}

///|
pub fn simd_u8x32_load_slice(xs : Array[Byte], offset : UInt64) -> SimdU8x32 {
  let base = offset.to_int()
  { lanes: FixedArray::makei(32, fn(i) { xs[base + i] }) }
}

///|
pub fn simd_u8x32_swizzle(table : SimdU8x32, idx : SimdU8x32) -> SimdU8x32 {
  {
    lanes: FixedArray::makei(32, fn(i) {
      let k = idx.lanes[i].to_int()
      if k < 32 {
        table.lanes[k]
      } else {
        b'\x00'
      }
    }),
  }
}

///|
pub fn simd_u8x32_select(
  mask : SimdMask,
  a : SimdU8x32,
  b : SimdU8x32,
) -> SimdU8x32 {
  {
    lanes: FixedArray::makei(32, fn(i) {
      if mask.lanes[i] {
        a.lanes[i]
      } else {
        b.lanes[i]
      }
    }),
  }
}

///|
pub impl BitAnd for SimdU8x32 with land(self, other) {
  {
    lanes: FixedArray::makei(32, fn(i) {
      (self.lanes[i].to_int() & other.lanes[i].to_int()).to_byte()
    }),
  }
}

///|
pub impl BitOr for SimdU8x32 with lor(self, other) {
  {
    lanes: FixedArray::makei(32, fn(i) {
      (self.lanes[i].to_int() | other.lanes[i].to_int()).to_byte()
    }),
  }
}

///|
pub impl BitXor for SimdU8x32 with lxor(self, other) {
  {
    lanes: FixedArray::makei(32, fn(i) {
      (self.lanes[i].to_int() ^ other.lanes[i].to_int()).to_byte()
    }),
  }
}

///|
pub(all) struct SimdU16x16 {
  lanes : FixedArray[UInt16]
}

///|
pub fn[T : BloodNum] simd_u16x16_splat(v : T) -> SimdU16x16 {
  { lanes: FixedArray::make(16, v.blood_to_u16()) }
}

///|
pub fn simd_u16x16_from_array(arr : FixedArray[Int]) -> SimdU16x16 {
  { lanes: FixedArray::makei(16, fn(i) { arr[i].to_uint16() }) }
}

///|
pub fn simd_u16x16_load_slice(
  xs : Array[UInt16],
  offset : UInt64,
) -> SimdU16x16 {
  let base = offset.to_int()
  { lanes: FixedArray::makei(16, fn(i) { xs[base + i] }) }
}

///|
pub fn simd_u16x16_select(
  mask : SimdMask,
  a : SimdU16x16,
  b : SimdU16x16,
) -> SimdU16x16 {
  {
    lanes: FixedArray::makei(16, fn(i) {
      if mask.lanes[i] {
        a.lanes[i]
      } else {
        b.lanes[i]
      }
    }),
  }
}

///|
pub impl BitAnd for SimdU16x16 with land(self, other) {
  {
    lanes: FixedArray::makei(16, fn(i) {
      (self.lanes[i].to_int() & other.lanes[i].to_int()).to_uint16()
    }),
  }
}

///|
pub impl BitOr for SimdU16x16 with lor(self, other) {
  {
    lanes: FixedArray::makei(16, fn(i) {
      (self.lanes[i].to_int() | other.lanes[i].to_int()).to_uint16()
    }),
  }
}

///|
pub impl BitXor for SimdU16x16 with lxor(self, other) {
  {
    lanes: FixedArray::makei(16, fn(i) {
      (self.lanes[i].to_int() ^ other.lanes[i].to_int()).to_uint16()
    }),
  }
}

///|
pub trait BloodSimd {
  blood_simd_eq(Self, Self) -> SimdMask
  blood_simd_ne(Self, Self) -> SimdMask
  blood_simd_lt(Self, Self) -> SimdMask
  blood_simd_le(Self, Self) -> SimdMask
  blood_simd_gt(Self, Self) -> SimdMask
  blood_simd_ge(Self, Self) -> SimdMask
  blood_simd_shr(Self, Self) -> Self
  blood_simd_shl(Self, Self) -> Self
}

///|
pub impl BloodSimd for SimdU8x32 with blood_simd_eq(self, other) {
  { lanes: FixedArray::makei(32, fn(i) { self.lanes[i] == other.lanes[i] }) }
}

///|
pub impl BloodSimd for SimdU8x32 with blood_simd_ne(self, other) {
  { lanes: FixedArray::makei(32, fn(i) { self.lanes[i] != other.lanes[i] }) }
}

///|
pub impl BloodSimd for SimdU8x32 with blood_simd_lt(self, other) {
  {
    lanes: FixedArray::makei(32, fn(i) {
      self.lanes[i].to_int() < other.lanes[i].to_int()
    }),
  }
}

///|
pub impl BloodSimd for SimdU8x32 with blood_simd_le(self, other) {
  {
    lanes: FixedArray::makei(32, fn(i) {
      self.lanes[i].to_int() <= other.lanes[i].to_int()
    }),
  }
}

///|
pub impl BloodSimd for SimdU8x32 with blood_simd_gt(self, other) {
  {
    lanes: FixedArray::makei(32, fn(i) {
      self.lanes[i].to_int() > other.lanes[i].to_int()
    }),
  }
}

///|
pub impl BloodSimd for SimdU8x32 with blood_simd_ge(self, other) {
  {
    lanes: FixedArray::makei(32, fn(i) {
      self.lanes[i].to_int() >= other.lanes[i].to_int()
    }),
  }
}

///|
pub impl BloodSimd for SimdU8x32 with blood_simd_shr(self, other) {
  {
    lanes: FixedArray::makei(32, fn(i) {
      (self.lanes[i].to_int() >> other.lanes[i].to_int()).to_byte()
    }),
  }
}

///|
pub impl BloodSimd for SimdU8x32 with blood_simd_shl(self, other) {
  {
    lanes: FixedArray::makei(32, fn(i) {
      (self.lanes[i].to_int() << other.lanes[i].to_int()).to_byte()
    }),
  }
}

///|
pub impl BloodSimd for SimdU16x16 with blood_simd_eq(self, other) {
  { lanes: FixedArray::makei(16, fn(i) { self.lanes[i] == other.lanes[i] }) }
}

///|
pub impl BloodSimd for SimdU16x16 with blood_simd_ne(self, other) {
  { lanes: FixedArray::makei(16, fn(i) { self.lanes[i] != other.lanes[i] }) }
}

///|
pub impl BloodSimd for SimdU16x16 with blood_simd_lt(self, other) {
  {
    lanes: FixedArray::makei(16, fn(i) {
      self.lanes[i].to_int() < other.lanes[i].to_int()
    }),
  }
}

///|
pub impl BloodSimd for SimdU16x16 with blood_simd_le(self, other) {
  {
    lanes: FixedArray::makei(16, fn(i) {
      self.lanes[i].to_int() <= other.lanes[i].to_int()
    }),
  }
}

///|
pub impl BloodSimd for SimdU16x16 with blood_simd_gt(self, other) {
  {
    lanes: FixedArray::makei(16, fn(i) {
      self.lanes[i].to_int() > other.lanes[i].to_int()
    }),
  }
}

///|
pub impl BloodSimd for SimdU16x16 with blood_simd_ge(self, other) {
  {
    lanes: FixedArray::makei(16, fn(i) {
      self.lanes[i].to_int() >= other.lanes[i].to_int()
    }),
  }
}

///|
pub impl BloodSimd for SimdU16x16 with blood_simd_shr(self, other) {
  {
    lanes: FixedArray::makei(16, fn(i) {
      (self.lanes[i].to_int() >> other.lanes[i].to_int()).to_uint16()
    }),
  }
}

///|
pub impl BloodSimd for SimdU16x16 with blood_simd_shl(self, other) {
  {
    lanes: FixedArray::makei(16, fn(i) {
      (self.lanes[i].to_int() << other.lanes[i].to_int()).to_uint16()
    }),
  }
}

///|
pub fn[T : BloodSimd] simd_eq(a : T, b : T) -> SimdMask {
  a.blood_simd_eq(b)
}

///|
pub fn[T : BloodSimd] simd_ne(a : T, b : T) -> SimdMask {
  a.blood_simd_ne(b)
}

///|
pub fn[T : BloodSimd] simd_lt(a : T, b : T) -> SimdMask {
  a.blood_simd_lt(b)
}

///|
pub fn[T : BloodSimd] simd_le(a : T, b : T) -> SimdMask {
  a.blood_simd_le(b)
}

///|
pub fn[T : BloodSimd] simd_gt(a : T, b : T) -> SimdMask {
  a.blood_simd_gt(b)
}

///|
pub fn[T : BloodSimd] simd_ge(a : T, b : T) -> SimdMask {
  a.blood_simd_ge(b)
}

///|
pub fn[T : BloodSimd] simd_shr(a : T, b : T) -> T {
  a.blood_simd_shr(b)
}

///|
pub fn[T : BloodSimd] simd_shl(a : T, b : T) -> T {
  a.blood_simd_shl(b)
}
