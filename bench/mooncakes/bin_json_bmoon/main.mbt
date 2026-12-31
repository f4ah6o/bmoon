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
fn main {
  let iters = parse_iters()
  let raw_cases = @corpus_json.json_cases()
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

  let first_results : Array[Int] = Array::make(n, 0)
  let mut valid_count = 0
  let mut invalid_count = 0
  let mut checksum : UInt64 = 14695981039346656037UL

  for iter = 0; iter < iters; iter = iter + 1 {
    for i = 0; i < n; i = i + 1 {
      let ok = try {
        @js_json.validate(payloads[i])
        true
      } catch {
        _ => false
      }
      let bit = if ok { 1 } else { 0 }
      if iter == 0 {
        first_results[i] = bit
      }
      if ok {
        valid_count = valid_count + 1
      } else {
        invalid_count = invalid_count + 1
      }
      checksum = (checksum ^ ((i * 2 + bit + 1).to_uint64())) * 1099511628211UL
    }
  }

  for i = 0; i < n; i = i + 1 {
    println("CASE " + names[i] + " VALID=" + first_results[i].to_string())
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
