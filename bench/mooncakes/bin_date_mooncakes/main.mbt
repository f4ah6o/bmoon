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
/// Canonicalizes x/time's trimmed fractional seconds to JS ISO-8601 millisecond
/// form (YYYY-MM-DDTHH:MM:SS.sssZ) so both sides format the same contract.
fn canonical_iso(dt : @time.PlainDateTime) -> String {
  let raw = dt.to_string()
  let sb = StringBuilder(capacity=24)
  let mut dot_seen = false
  let mut frac_len = 0
  for i = 0; i < raw.length(); i = i + 1 {
    let c = raw.code_unit_at(i)
    if c == '.' {
      dot_seen = true
      sb.write_char('.')
    } else if dot_seen {
      if frac_len < 3 {
        sb.write_char(Int::unsafe_to_char(c.to_int()))
        frac_len = frac_len + 1
      }
    } else {
      sb.write_char(Int::unsafe_to_char(c.to_int()))
    }
  }
  if !dot_seen {
    sb.write_string(".000")
  } else {
    while frac_len < 3 {
      sb.write_char('0')
      frac_len = frac_len + 1
    }
  }
  sb.write_char('Z')
  sb.to_string()
}

///|
fn main {
  let iters = parse_iters()
  let raw_cases = @corpus_date.date_cases()
  let n = raw_cases.length()
  let names : Array[String] = []
  let inputs : Array[String] = []
  let mut total_bytes = 0
  for i = 0; i < n; i = i + 1 {
    let (name, text) = raw_cases[i]
    names.push(name)
    total_bytes = total_bytes + text.length()
    inputs.push(text)
  }

  let first_valid : Array[Int] = Array::make(n, 0)
  let first_epoch : Array[Int64] = Array::make(n, -1L)
  let first_hash : Array[UInt64] = Array::make(n, 0UL)
  let mut valid_count = 0
  let mut invalid_count = 0
  let mut checksum : UInt64 = 14695981039346656037UL

  for iter = 0; iter < iters; iter = iter + 1 {
    for i = 0; i < n; i = i + 1 {
      let parsed : @time.PlainDateTime? = try {
        Some(@string.FromStr::from_str(inputs[i]))
      } catch {
        _ => None
      }
      let mut valid = 0
      let mut epoch_ms : Int64 = -1L
      let mut fmt_hash : UInt64 = 0UL
      match parsed {
        Some(dt) => {
          valid = 1
          epoch_ms = dt.to_unix_second() * 1000L + (dt.nanosecond().to_int64() / 1000000L)
          fmt_hash = fnv1a32(canonical_iso(dt))
        }
        None => ()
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
