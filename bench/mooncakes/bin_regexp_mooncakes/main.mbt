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
  let pats = @corpus_regexp.regexp_patterns()
  let compiled : Array[@regexp.Regexp] = []
  for i = 0; i < pats.length(); i = i + 1 {
    let (_, pat) = pats[i]
    let r = try @regexp.compile(pat) catch {
      _ => abort("compile failed: " + pat)
    } noraise {
      re => re
    }
    compiled.push(r)
  }

  let raw_inputs = @corpus_regexp.regexp_inputs()
  let n = raw_inputs.length()
  let names : Array[String] = []
  let pat_idxs : Array[Int] = []
  let inputs : Array[String] = []
  let mut total_bytes = 0
  for i = 0; i < n; i = i + 1 {
    let (name, pidx, text) = raw_inputs[i]
    names.push(name)
    pat_idxs.push(pidx)
    total_bytes = total_bytes + text.length()
    inputs.push(text)
  }

  let first_matched : Array[Int] = Array::make(n, 0)
  let first_lens : Array[Int] = Array::make(n, -1)
  let mut match_count = 0
  let mut miss_count = 0
  let mut checksum : UInt64 = 14695981039346656037UL

  for iter = 0; iter < iters; iter = iter + 1 {
    for i = 0; i < n; i = i + 1 {
      let r = compiled[pat_idxs[i]]
      let res = r.execute(inputs[i])
      let (matched, mlen) = if res.matched() {
        match res.get(0) {
          Some(sv) => (1, sv.length())
          None => (1, 0)
        }
      } else {
        (0, -1)
      }
      if iter == 0 {
        first_matched[i] = matched
        first_lens[i] = mlen
      }
      if matched == 1 {
        match_count = match_count + 1
      } else {
        miss_count = miss_count + 1
      }
      checksum = (checksum ^ ((i * 64 + matched * 32 + mlen + 2).to_uint64())) * 1099511628211UL
    }
  }

  for i = 0; i < n; i = i + 1 {
    println(
      "CASE " + names[i] +
      " MATCH=" + first_matched[i].to_string() +
      " LEN=" + first_lens[i].to_string(),
    )
  }
  println(
    "SUMMARY ops=" + (iters * n).to_string() +
    " cases=" + n.to_string() +
    " iters=" + iters.to_string() +
    " input_bytes=" + total_bytes.to_string() +
    " match_count=" + match_count.to_string() +
    " miss_count=" + miss_count.to_string() +
    " checksum=" + checksum.to_string(),
  )
}
