///|
/// Idiomatic hand-written MoonBit counterparts (C) for PR B execution benchmarks.
/// Algorithms, integer widths (UInt64), boundary conditions, and iteration counts
/// match `bench/perf/exec/blood/workloads.blood` (B) 1-to-1 with zero shortcuts.

///|
pub(all) struct Point {
  x : UInt64
  y : UInt64
  tag : UInt64
}

///|
pub(all) enum StepOp {
  Add(UInt64)
  Mul(UInt64)
  Shift(UInt64)
  Flip
}

///|
pub fn run_int_agg(seed : UInt64, n : UInt64) -> UInt64 {
  let mut state = seed ^ 0x9e3779b97f4a7c15UL
  let mut acc = 0UL
  let mut i = 0UL
  while i < n {
    state = state * 6364136223846793005UL + 1442695040888963407UL
    let mixed = (state ^ (state >> 17)) ^ (i * 0x517cc1b727220a95UL)
    acc = acc + ((mixed << 5) ^ (mixed >> 11))
    i = i + 1UL
  }
  acc ^ state
}

///|
pub fn run_array_scan(seed : UInt64, len : UInt64, rounds : UInt64) -> UInt64 {
  if len == 0UL {
    return seed
  }
  let n = len.to_int()
  let buf = Array::make(n, 0UL)
  let mut st = seed ^ 0xa0761d6478bd642fUL
  for i = 0; i < n; i = i + 1 {
    st = st * 6364136223846793005UL + 1UL
    buf[i] = st ^ i.to_uint64()
  }
  let mut r = 0UL
  while r < rounds {
    let mut prev = buf[n - 1] ^ r
    for j = 0; j < n; j = j + 1 {
      let cur = buf[j]
      let nxt = (cur ^ prev) + (j.to_uint64() * 1315423911UL) + r
      buf[j] = nxt
      prev = nxt >> 3
    }
    r = r + 1UL
  }
  let mut sum = 0UL
  for k = 0; k < n; k = k + 1 {
    sum = (sum * 31UL) ^ buf[k]
  }
  sum
}

///|
fn step_a(x : UInt64, k : UInt64) -> UInt64 {
  ((x ^ (k * 0x9e3779b97f4a7c15UL)) + 0xbf58476d1ce4e5b9UL) ^ (x >> 13)
}

///|
fn step_b(x : UInt64, k : UInt64) -> UInt64 {
  let t = (x * 0x94d049bb133111ebUL) ^ k
  t ^ (t >> 19)
}

///|
fn step_c(x : UInt64, k : UInt64) -> UInt64 {
  let t = x + (k << 7) + 17UL
  (t << 3) ^ (t >> 9)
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
pub fn run_branch_call(seed : UInt64, n : UInt64) -> UInt64 {
  let mut x = seed ^ 0x123456789abcdef0UL
  let mut acc = 0UL
  let mut i = 0UL
  while i < n {
    x = dispatch_step(x, i)
    if (x & 1UL) == 0UL {
      acc = acc + (x ^ i)
    } else {
      acc = acc ^ (x + i)
    }
    i = i + 1UL
  }
  acc ^ x
}

///|
fn apply_op(p : Point, op : StepOp) -> Point {
  match op {
    Add(v) => { x: p.x + v, y: p.y ^ v, tag: p.tag + 1UL }
    Mul(v) => { x: p.x * v + 1UL, y: p.y + (v >> 2), tag: p.tag + 2UL }
    Shift(v) => { x: (p.x << 3) ^ (p.y >> 5), y: p.y + v, tag: p.tag + 3UL }
    Flip => {
      x: p.y ^ 0x5555555555555555UL,
      y: p.x ^ 0xaaaaaaaaaaaaaaaaUL,
      tag: p.tag + 4UL,
    }
  }
}

///|
pub fn run_struct_enum(seed : UInt64, n : UInt64) -> UInt64 {
  let mut p : Point = {
    x: seed ^ 0x9e3779b97f4a7c15UL,
    y: seed + 0xbf58476d1ce4e5b9UL,
    tag: 0UL,
  }
  let mut acc = 0UL
  let mut i = 0UL
  while i < n {
    let sel = (p.x ^ i) & 3UL
    let op = if sel == 0UL {
      StepOp::Add(i + 7UL)
    } else if sel == 1UL {
      StepOp::Mul((i & 15UL) + 3UL)
    } else if sel == 2UL {
      StepOp::Shift(p.tag ^ i)
    } else {
      StepOp::Flip
    }
    let prev = p
    p = apply_op(prev, op)
    acc = acc ^ (p.x + p.y + p.tag)
    i = i + 1UL
  }
  acc ^ p.x ^ p.y ^ p.tag
}

///|
pub fn run_high_alloc(seed : UInt64, rounds : UInt64, chunk : UInt64) -> UInt64 {
  if chunk == 0UL {
    return seed
  }
  let n = chunk.to_int()
  let mut acc = seed ^ 0xcbf29ce484222325UL
  let mut r = 0UL
  while r < rounds {
    let src = Array::make(n, 0UL)
    for i = 0; i < n; i = i + 1 {
      acc = acc * 6364136223846793005UL + 1442695040888963407UL
      src[i] = acc ^ i.to_uint64()
    }
    let dst = Array::new(capacity=n)
    for j = 0; j < n; j = j + 1 {
      dst.push((src[j] >> 5) ^ (src[n - 1 - j] << 3))
    }
    for k = 0; k < n; k = k + 1 {
      acc = (acc + dst[k]) ^ (r + k.to_uint64())
    }
    r = r + 1UL
  }
  acc
}

///|
pub fn run_string_proc(seed : UInt64, rounds : UInt64) -> UInt64 {
  let s = "alpha0123456789_BETA_gamma_9876543210_delta_EPSILON_zeta_0123456789_eta_THETA"
  let slen = s.length()
  let mut hash = 14695981039346656037UL ^ seed
  let mut digits = 0UL
  let mut uppers = 0UL
  let mut r = 0UL
  while r < rounds {
    for i = 0; i < slen; i = i + 1 {
      let b = s.code_unit_at(i).to_uint64()
      hash = (hash ^ (b + r)) * 1099511628211UL
      if b >= 48UL && b <= 57UL {
        digits = digits + 1UL
      } else if b >= 65UL && b <= 90UL {
        uppers = uppers + 1UL
      }
    }
    r = r + 1UL
  }
  hash ^ (digits << 16) ^ uppers
}
