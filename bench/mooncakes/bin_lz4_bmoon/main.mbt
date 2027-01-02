///|
/// Benchmark: official Blood pkg/lz4 (generated, unmodified) — frame compress, then
/// decompress and verify round-trip. `decode` mode decodes frames produced by the other
/// implementation to check mutual compatibility.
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
  let args = @env.args()
  if args.length() >= 2 && args[1] == "decode" {
    let mut checksum : UInt64 = 14695981039346656037UL
    let mut count = 0
    for i = 2; i < args.length(); i = i + 1 {
      let arg = args[i]
      let mut eq = -1
      for j = 0; j < arg.length(); j = j + 1 {
        if arg.code_unit_at(j).to_int() == 61 {
          eq = j
        }
      }
      if eq < 0 {
        abort("bad decode arg: " + arg)
      }
      let name = arg.substring(start=0, end=eq)
      let frame = parse_hex(arg.substring(start=eq + 1, end=arg.length()))
      let out = try @lz4.decompress_frame(frame, 16777216UL) catch { _ => abort("lz4 decode failed: " + name) } noraise { b => b }
      let out_hex = @hex.encode(Bytes::from_array(out.exact_view()))
      let h = fnv1a32(out_hex)
      println("DECODE " + name + " ROUNDTRIP_HASH=" + h.to_string())
      checksum = (checksum ^ h) * 1099511628211UL
      count = count + 1
    }
    println("DECODE_SUMMARY decoded=" + count.to_string() + " checksum=" + checksum.to_string())
    return
  }
  let iters = parse_iters()
  let raw = @corpus_lz4.lz4_cases()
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

  let first_hash : Array[UInt64] = Array::make(n, 0UL)
  let first_frame : Array[String] = Array::make(n, "")
  let mut checksum : UInt64 = 14695981039346656037UL

  for iter = 0; iter < iters; iter = iter + 1 {
    for i = 0; i < n; i = i + 1 {
      let src = payloads[i]
      let packed = @lz4.compress_frame(src, @lz4.FrameOptions::_bmoon_default())
      let unpacked = try @lz4.decompress_frame(packed, 16777216UL) catch { _ => abort("lz4 decode failed: " + names[i]) } noraise { b => b }
      if unpacked != src {
        abort("lz4 roundtrip mismatch: " + names[i])
      }
      let out_hex = @hex.encode(Bytes::from_array(unpacked.exact_view()))
      let h = fnv1a32(out_hex)
      if iter == 0 {
        first_hash[i] = h
        first_frame[i] = @hex.encode(Bytes::from_array(packed.exact_view()))
      }
      let packed_mix = (i * 1000003).to_uint64() + h
      checksum = (checksum ^ packed_mix) * 1099511628211UL
    }
  }

  for i = 0; i < n; i = i + 1 {
    println("CASE " + names[i] + " ROUNDTRIP_HASH=" + first_hash[i].to_string() + " FRAME=hex:" + first_frame[i])
  }
  println(
    "SUMMARY ops=" + (iters * n).to_string() +
    " cases=" + n.to_string() +
    " iters=" + iters.to_string() +
    " input_bytes=" + total_bytes.to_string() +
    " checksum=" + checksum.to_string(),
  )
}
