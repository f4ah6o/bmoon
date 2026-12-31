///|
/// Idiomatic hand-written MoonBit counterparts for the overflow-safe
/// Blood v0.0.28 vs bmoon multi-target benchmark suite.
/// Algorithms, integer widths (UInt64), masks, and iteration counts match
/// `bench/perf/blood_vs_bmoon/blood/workloads.blood` 1-to-1 with zero shortcuts.

///|
pub(all) struct Vec3 {
  x : UInt64
  y : UInt64
  tag : UInt64
}

///|
pub(all) enum Action {
  Bias(UInt64)
  Scale(UInt64)
  Mix(UInt64)
  Swap
}

///|
pub fn run_int_bitmix(seed : UInt64, n : UInt64) -> UInt64 {
  let mut state = (seed & 0x7FFF_FFFFUL) ^ 0x1357_9BDFUL
  let mut acc = 0UL
  let mut i = 0UL
  while i < n {
    state = ((state & 0x7FFF_FFFFUL) * 1103515245UL + 12345UL) & 0x7FFF_FFFFUL
    let imix = ((i & 0x7FFF_FFFFUL) * 48271UL) & 0x7FFF_FFFFUL
    let mixed = (state ^ (state >> 13)) ^ imix
    let term = (((mixed & 0x03FF_FFFFUL) << 5) ^ (mixed >> 7)) & 0x7FFF_FFFFUL
    acc = (acc + term) & 0x00FF_FFFF_FFFF_FFFFUL
    i = i + 1UL
  }
  acc ^ state
}

///|
pub fn run_array_stencil(seed : UInt64, len : UInt64, rounds : UInt64) -> UInt64 {
  let s0 = seed & 0x7FFF_FFFFUL
  if len == 0UL {
    return s0
  }
  let n = len.to_int()
  let buf = Array::make(n, 0UL)
  let mut st = s0 ^ 0x2468_ACE1UL
  for i = 0; i < n; i = i + 1 {
    st = ((st & 0x7FFF_FFFFUL) * 1103515245UL + 12345UL) & 0x7FFF_FFFFUL
    buf[i] = st ^ (i.to_uint64() & 0x7FFF_FFFFUL)
  }
  let mut r = 0UL
  while r < rounds {
    let mut prev = buf[n - 1] ^ (r & 0x7FFF_FFFFUL)
    for j = 0; j < n; j = j + 1 {
      let cur = buf[j]
      let next = if j + 1 < n { buf[j + 1] } else { buf[0] }
      let jmix = ((j.to_uint64() & 0x000F_FFFFUL) * 2654435761UL) & 0x7FFF_FFFFUL
      let nxt = ((cur ^ prev) + (next >> 2) + jmix + (r & 0xFFFFUL)) & 0x7FFF_FFFFUL
      buf[j] = nxt
      prev = nxt >> 3
    }
    r = r + 1UL
  }
  let mut sum = 0UL
  for k = 0; k < n; k = k + 1 {
    sum = (((sum & 0x00FF_FFFF_FFFFUL) * 31UL) ^ buf[k]) & 0x00FF_FFFF_FFFF_FFFFUL
  }
  sum
}

///|
fn step_a(x : UInt64, k : UInt64) -> UInt64 {
  let km = ((k & 0x000F_FFFFUL) * 48271UL) & 0x7FFF_FFFFUL
  (((x & 0x7FFF_FFFFUL) ^ km) + 0x1B87_3593UL) ^ (x >> 11)
}

///|
fn step_b(x : UInt64, k : UInt64) -> UInt64 {
  let t = (((x & 0x7FFF_FFFFUL) * 1664525UL + 1013904223UL) & 0x7FFF_FFFFUL) ^ (k & 0x7FFF_FFFFUL)
  t ^ (t >> 15)
}

///|
fn step_c(x : UInt64, k : UInt64) -> UInt64 {
  let t = ((x & 0x7FFF_FFFFUL) + ((k & 0x00FF_FFFFUL) << 5) + 17UL) & 0x7FFF_FFFFUL
  (((t & 0x0FFF_FFFFUL) << 3) ^ (t >> 9)) & 0x7FFF_FFFFUL
}

///|
fn dispatch_step(x : UInt64, i : UInt64) -> UInt64 {
  let sel = (x ^ i) & 3UL
  if sel == 0UL {
    step_a(x, i)
  } else if sel == 1UL {
    step_b(x, i)
  } else if sel == 2UL {
    step_c(x, i)
  } else {
    step_a(step_c(x, i), i + 1UL)
  }
}

///|
pub fn run_branch_dispatch(seed : UInt64, n : UInt64) -> UInt64 {
  let mut x = (seed & 0x7FFF_FFFFUL) ^ 0x1234_5678UL
  let mut acc = 0UL
  let mut i = 0UL
  while i < n {
    x = dispatch_step(x, i) & 0x7FFF_FFFFUL
    if (x & 1UL) == 0UL {
      acc = (acc + (x ^ (i & 0x7FFF_FFFFUL))) & 0x00FF_FFFF_FFFF_FFFFUL
    } else {
      acc = (acc ^ ((x + (i & 0x7FFF_FFFFUL)) & 0x7FFF_FFFFUL)) & 0x00FF_FFFF_FFFF_FFFFUL
    }
    i = i + 1UL
  }
  acc ^ x
}

///|
fn apply_action(p : Vec3, act : Action) -> Vec3 {
  match act {
    Bias(v) =>
      {
        x: (p.x + v) & 0x7FFF_FFFFUL,
        y: (p.y ^ v) & 0x7FFF_FFFFUL,
        tag: (p.tag + 1UL) & 0x7FFF_FFFFUL,
      }
    Scale(v) =>
      {
        x: ((p.x & 0x00FF_FFFFUL) * (v & 0xFFUL) + 1UL) & 0x7FFF_FFFFUL,
        y: (p.y + (v >> 2)) & 0x7FFF_FFFFUL,
        tag: (p.tag + 2UL) & 0x7FFF_FFFFUL,
      }
    Mix(v) =>
      {
        x: (((p.x & 0x0FFF_FFFFUL) << 3) ^ (p.y >> 5)) & 0x7FFF_FFFFUL,
        y: (p.y + v) & 0x7FFF_FFFFUL,
        tag: (p.tag + 3UL) & 0x7FFF_FFFFUL,
      }
    Swap =>
      {
        x: (p.y ^ 0x5555_5555UL) & 0x7FFF_FFFFUL,
        y: (p.x ^ 0x2AAA_AAAAUL) & 0x7FFF_FFFFUL,
        tag: (p.tag + 4UL) & 0x7FFF_FFFFUL,
      }
  }
}

///|
pub fn run_adt_pattern(seed : UInt64, n : UInt64) -> UInt64 {
  let s0 = seed & 0x7FFF_FFFFUL
  let mut p : Vec3 = {
    x: s0 ^ 0x1E37_79B9UL,
    y: (s0 + 0x0F58_476DUL) & 0x7FFF_FFFFUL,
    tag: 0UL,
  }
  let mut acc = 0UL
  let mut i = 0UL
  while i < n {
    let sel = (p.x ^ i) & 3UL
    let act = if sel == 0UL {
      Action::Bias((i & 0xFFFFUL) + 7UL)
    } else if sel == 1UL {
      Action::Scale((i & 15UL) + 3UL)
    } else if sel == 2UL {
      Action::Mix((p.tag ^ i) & 0xFFFFUL)
    } else {
      Action::Swap
    }
    let prev = p
    p = apply_action(prev, act)
    acc = (acc ^ ((p.x + p.y + p.tag) & 0x7FFF_FFFFUL)) & 0x00FF_FFFF_FFFF_FFFFUL
    i = i + 1UL
  }
  acc ^ p.x ^ p.y ^ p.tag
}

///|
pub fn run_alloc_churn(seed : UInt64, rounds : UInt64, chunk : UInt64) -> UInt64 {
  let s0 = seed & 0x7FFF_FFFFUL
  if chunk == 0UL {
    return s0
  }
  let n = chunk.to_int()
  let mut acc = s0 ^ 0x0BF2_9CE4UL
  let mut r = 0UL
  while r < rounds {
    let src = Array::make(n, 0UL)
    for i = 0; i < n; i = i + 1 {
      acc = ((acc & 0x7FFF_FFFFUL) * 1103515245UL + 12345UL) & 0x7FFF_FFFFUL
      src[i] = acc ^ (i.to_uint64() & 0x7FFF_FFFFUL)
    }
    let dst = Array::new(capacity=n)
    for j = 0; j < n; j = j + 1 {
      let rev = src[n - 1 - j]
      dst.push(((src[j] >> 5) ^ ((rev & 0x0FFF_FFFFUL) << 3)) & 0x7FFF_FFFFUL)
    }
    for k = 0; k < n; k = k + 1 {
      acc = ((acc + dst[k]) ^ ((r + k.to_uint64()) & 0x7FFF_FFFFUL)) & 0x00FF_FFFF_FFFF_FFFFUL
    }
    r = r + 1UL
  }
  acc
}

///|
pub fn run_ascii_scan(seed : UInt64, rounds : UInt64) -> UInt64 {
  let s = "alpha0123456789_BETA_gamma_9876543210_delta_EPSILON_zeta_0123456789_eta_THETA"
  let slen = s.length()
  let mut hash = (seed & 0x7FFF_FFFFUL) ^ 0x0100_0193UL
  let mut digits = 0UL
  let mut uppers = 0UL
  let mut lowers = 0UL
  let mut r = 0UL
  while r < rounds {
    for i = 0; i < slen; i = i + 1 {
      let b = s.code_unit_at(i).to_uint64()
      let mixed = (hash ^ ((b + (r & 0xFFFFUL)) & 0x7FFF_FFFFUL)) & 0x00FF_FFFF_FFFFUL
      hash = (mixed * 131UL + 17UL) & 0x00FF_FFFF_FFFF_FFFFUL
      if b >= 48UL && b <= 57UL {
        digits = (digits + 1UL) & 0x7FFF_FFFFUL
      } else if b >= 65UL && b <= 90UL {
        uppers = (uppers + 1UL) & 0x7FFF_FFFFUL
      } else if b >= 97UL && b <= 122UL {
        lowers = (lowers + 1UL) & 0x7FFF_FFFFUL
      }
    }
    r = r + 1UL
  }
  hash ^ ((digits & 0xFFFFUL) << 16) ^ ((uppers & 0xFFFFUL) << 8) ^ (lowers & 0xFFFFUL)
}
