///|
fn string_to_ascii_bytes(s : String) -> Array[Byte] {
  let out : Array[Byte] = Array(capacity=s.length())
  for i = 0; i < s.length(); i = i + 1 {
    out.push(s.code_unit_at(i).to_int().to_byte())
  }
  out
}

///|
fn parse_iters() -> Int {
  let args = @env.args()
  if args.length() < 2 {
    return 200
  }
  let s = args[1]
  let mut acc = 0
  let mut ok = s.length() > 0
  for i = 0; i < s.length(); i = i + 1 {
    let c = s.code_unit_at(i).to_int()
    if c >= 48 && c <= 57 {
      acc = acc * 10 + (c - 48)
    } else {
      ok = false
    }
  }
  if ok && acc > 0 { acc } else { 200 }
}

///|
fn fnv1a32(s : String) -> UInt64 {
  let mut h : UInt64 = 2166136261UL
  for i = 0; i < s.length(); i = i + 1 {
    h = (h ^ s.code_unit_at(i).to_int().to_uint64()) * 16777619UL
    h = h & 4294967295UL
  }
  h
}

///|
fn main {
  let iters = parse_iters()
  let raw_cases = @corpus_date.date_cases()
  let n = raw_cases.length()
  let names : Array[String] = []
  let payloads : Array[Array[Byte]] = []
  let mut total_bytes = 0
  for i = 0; i < n; i = i + 1 {
    let (name, text) = raw_cases[i]
    names.push(name)
    let b = string_to_ascii_bytes(text)
    total_bytes = total_bytes + b.length()
    payloads.push(b)
  }

  let first_valid : Array[Int] = Array::make(n, 0)
  let first_epoch : Array[Int64] = Array::make(n, -1L)
  let first_hash : Array[UInt64] = Array::make(n, 0UL)
  let mut valid_count = 0
  let mut invalid_count = 0
  let mut checksum : UInt64 = 14695981039346656037UL
  let zone = @js_date.Zone::utc()

  for iter = 0; iter < iters; iter = iter + 1 {
    for i = 0; i < n; i = i + 1 {
      let t = @js_date.parse_in(payloads[i], zone)
      let mut valid = if t.is_nan() { 0 } else { 1 }
      let mut epoch_ms : Int64 = if valid == 1 { t.to_int64() } else { -1L }
      let mut fmt_hash : UInt64 = 0UL
      if valid == 1 {
        match @js_date.iso_string(t) {
          Some(s) => fmt_hash = fnv1a32(s)
          None => {
            valid = 0
            epoch_ms = -1L
          }
        }
      }
      if iter == 0 {
        first_valid[i] = valid
        first_epoch[i] = epoch_ms
        first_hash[i] = fmt_hash
      }
      if valid == 1 {
        valid_count = valid_count + 1
      } else {
        invalid_count = invalid_count + 1
      }
      let packed = (i * 1000003 + valid * 7).to_uint64() + fmt_hash + epoch_ms.reinterpret_as_uint64()
      checksum = (checksum ^ packed) * 1099511628211UL
    }
  }

  for i = 0; i < n; i = i + 1 {
    println(
      "CASE " + names[i] +
      " VALID=" + first_valid[i].to_string() +
      " EPOCH_MS=" + first_epoch[i].to_string() +
      " FMT_HASH=" + first_hash[i].to_string(),
    )
  }
  println(
    "SUMMARY ops=" + (iters * n).to_string() +
    " cases=" + n.to_string() +
    " iters=" + iters.to_string() +
    " input_bytes=" + total_bytes.to_string() +
    " valid_count=" + valid_count.to_string() +
    " invalid_count=" + invalid_count.to_string() +
    " checksum=" + checksum.to_string(),
  )
}
