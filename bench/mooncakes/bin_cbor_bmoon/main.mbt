///|
/// Benchmark: official Blood pkg/cbor (generated, unmodified) — decode every CBOR
/// case then re-encode deterministically (RFC 8949 Section 4.2), printing the hex.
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
fn hex_val(c : Int) -> Int {
  if c >= 48 && c <= 57 {
    c - 48
  } else if c >= 97 && c <= 102 {
    c - 87
  } else if c >= 65 && c <= 70 {
    c - 55
  } else {
    -1
  }
}

///|
fn parse_hex(s : String) -> Array[Byte] {
  let out : Array[Byte] = []
  let mut i = 0
  while i + 1 < s.length() {
    let hi = hex_val(s.code_unit_at(i).to_int())
    let lo = hex_val(s.code_unit_at(i + 1).to_int())
    out.push(((hi * 16 + lo).to_byte()))
    i = i + 2
  }
  out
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
  let raw = @corpus_cbor.cbor_cases()
  let n = raw.length()
  let names : Array[String] = []
  let payloads : Array[Array[Byte]] = []
  let mut total_bytes = 0
  for i = 0; i < n; i = i + 1 {
    let (name, hex) = raw[i]
    names.push(name)
    let bytes = parse_hex(hex)
    total_bytes = total_bytes + bytes.length()
    payloads.push(bytes)
  }

  let first_hex : Array[String] = Array::make(n, "")
  let first_hash : Array[UInt64] = Array::make(n, 0UL)
  let mut checksum : UInt64 = 14695981039346656037UL

  for iter = 0; iter < iters; iter = iter + 1 {
    for i = 0; i < n; i = i + 1 {
      let value = try @cbor.decode(payloads[i]) catch { _ => abort("cbor decode failed: " + names[i]) } noraise { v => v }
      let encoded = try @cbor.encode_deterministic(value) catch { _ => abort("cbor encode failed: " + names[i]) } noraise { v => v }
      let hex_out = @hex.encode(Bytes::from_array(encoded.exact_view()))
      let h = fnv1a32(hex_out)
      if iter == 0 {
        first_hex[i] = hex_out
        first_hash[i] = h
      }
      let packed = (i * 1000003).to_uint64() + h
      checksum = (checksum ^ packed) * 1099511628211UL
    }
  }

  for i = 0; i < n; i = i + 1 {
    println("CASE " + names[i] + " HEX=hex:" + first_hex[i])
  }
  println(
    "SUMMARY ops=" + (iters * n).to_string() +
    " cases=" + n.to_string() +
    " iters=" + iters.to_string() +
    " input_bytes=" + total_bytes.to_string() +
    " checksum=" + checksum.to_string(),
  )
}
