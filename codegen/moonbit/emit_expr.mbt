///|
fn emit_indent(buf : StringBuilder, indent : Int32) -> Unit {
  for i = 0; i < indent; i = i + 1 {
    buf.write_string("  ")
  }
}

///|
fn char_lit_to_int_str(s : String) -> String? {
  if s.length() == 1 {
    let cp = s.code_unit_at(0).to_int()
    if cp >= 0 && cp < 128 {
      return Some(cp.to_string())
    }
    return None
  }
  match s {
    "\\n" => Some("10")
    "\\r" => Some("13")
    "\\t" => Some("9")
    "\\\\" => Some("92")
    "\\\"" => Some("34")
    "\\'" => Some("39")
    "\\0" => Some("0")
    _ => None
  }
}

///|
fn ir_expr_chain_parts(e : @ir.Expr) -> Array[String]? {
  match e {
    Var(name) => Some([name])
    Field(recv, name) =>
      match ir_expr_chain_parts(recv) {
        Some(parts) => {
          parts.push(name)
          Some(parts)
        }
        None => None
      }
    _ => None
  }
}

///|
fn split_last_dot(s : String) -> (String, String)? {
  let mut last = -1
  for i = 0; i < s.length(); i = i + 1 {
    if s.code_unit_at(i).to_int() == '.'.to_int() {
      last = i
    }
  }
  if last <= 0 || last + 1 >= s.length() {
    None
  } else {
    let a = StringBuilder()
    let b = StringBuilder()
    for i = 0; i < last; i = i + 1 {
      a.write_char(s.code_unit_at(i).to_int().unsafe_to_char())
    }
    for i = last + 1; i < s.length(); i = i + 1 {
      b.write_char(s.code_unit_at(i).to_int().unsafe_to_char())
    }
    Some((a.to_string(), b.to_string()))
  }
}

///|
fn join_dot(parts : Array[String]) -> String {
  let buf = StringBuilder()
  for i = 0; i < parts.length(); i = i + 1 {
    if i > 0 {
      buf.write_char('.')
    }
    buf.write_string(parts[i])
  }
  buf.to_string()
}

///|
fn rewrite_std_value(path : String) -> String? {
  match path {
    "std.f64.INFINITY" => Some("@runtime.f64_infinity")
    "std.f64.NEG_INFINITY" => Some("@runtime.f64_neg_infinity")
    "std.f64.NAN" => Some("@runtime.f64_nan")
    "std.f64.E" => Some("@runtime.f64_e")
    "std.f32.MAX" => Some("@runtime.f32_max")
    "std.f32.MIN" => Some("@runtime.f32_min")
    "std.hash.FNV_BASIS" => Some("@runtime.FNV_BASIS")
    "std.hash.FNV_PRIME" => Some("@runtime.FNV_PRIME")
    "std.hash.FNV32_BASIS" => Some("@runtime.FNV32_BASIS")
    "std.hash.FNV32_PRIME" => Some("@runtime.FNV32_PRIME")
    "std.u64.MAX" => Some("@runtime.u64_max")
    "std.u32.MAX" => Some("@runtime.u32_max")
    "std.i64.MAX" => Some("@runtime.i64_max")
    "std.i64.MIN" => Some("@runtime.i64_min")
    "std.i32.MAX" => Some("@runtime.i32_max")
    "std.i32.MIN" => Some("@runtime.i32_min")
    "std.u64.MIN" => Some("@runtime.u64_min")
    "std.u32.MIN" => Some("@runtime.u32_min")
    "std.u16.MIN" => Some("@runtime.u16_min")
    "std.u16.MAX" => Some("@runtime.u16_max")
    "std.u8.MIN" => Some("@runtime.u8_min")
    "std.u8.MAX" => Some("@runtime.u8_max")
    "std.i16.MIN" => Some("@runtime.i16_min")
    "std.i16.MAX" => Some("@runtime.i16_max")
    "std.i8.MIN" => Some("@runtime.i8_min")
    "std.i8.MAX" => Some("@runtime.i8_max")
    "web.CLS_DOM_EXCEPTION" => Some("@runtime.web_cls_dom_exception")
    "std.enc.Base64.Standard" => Some("@runtime.Base64Mode::Standard")
    "std.enc.Base64.Url" => Some("@runtime.Base64Mode::Url")
    "std.enc.Base64.StandardNoPad" => Some("@runtime.Base64Mode::StandardNoPad")
    "std.enc.Base64.UrlNoPad" => Some("@runtime.Base64Mode::UrlNoPad")
    _ => None
  }
}

///|

///|
/// Blood `std.bytes` functions take `[u8]`; literal array arguments need the
/// byte element hint because the MoonBit runtime helpers are generic.
fn is_byte_slice_std_arg(dotted : String, arg_index : Int32) -> Bool {
  match dotted {
    "std.bytes.eq" | "std.bytes.cmp" | "std.bytes.common_prefix_len" => true
    "std.bytes.starts_with" => arg_index >= 1
    "std.bytes.find_byte" | "std.bytes.rfind_byte" => arg_index == 0
    "std.bytes.validate_utf8" | "std.bytes.is_valid_utf8" => arg_index == 0
    "std.bytes.to_str" | "std.bytes.utf8_step" | "std.bytes.decode_utf8_at" =>
      arg_index == 0
    _ => false
  }
}

///|
fn rewrite_std_callee(path : String) -> String? {
  match path {
    "std.bytes.Bytes.new" => Some("@runtime.BytesBuf::new")
    "std.bytes.Bytes.with_capacity" => Some("@runtime.BytesBuf::with_capacity")
    "std.bytes.of_str" => Some("@runtime.bytes_of_str")
    "std.bytes.utf8_step" => Some("@runtime.bytes_utf8_step")
    "std.bytes.decode_utf8_at" => Some("@runtime.bytes_decode_utf8_at")
    "std.bytes.load_u16_le" => Some("@runtime.bytes_load_u16_le")
    "std.bytes.load_u32_le" => Some("@runtime.bytes_load_u32_le")
    "std.bytes.load_u64_le" => Some("@runtime.bytes_load_u64_le")
    "std.bytes.load_u16_be" => Some("@runtime.bytes_load_u16_be")
    "std.bytes.load_u32_be" => Some("@runtime.bytes_load_u32_be")
    "std.bytes.load_u64_be" => Some("@runtime.bytes_load_u64_be")
    "std.text.from_utf8_slice" => Some("@runtime.text_from_utf8_slice")
    "std.text.from_utf8" => Some("@runtime.text_from_utf8_slice")
    "std.text.from_utf8_lossy" => Some("@runtime.text_from_utf8_lossy")
    "std.text.repeat" => Some("@runtime.text_repeat_num")
    "std.text.join" => Some("@runtime.text_join")
    "std.text.ascii_lower_str" => Some("@runtime.text_ascii_lower")
    "std.text.decode_char" => Some("@runtime.text_decode_char")
    "std.text.lines" => Some("@runtime.str_lines")
    "std.text.trim" => Some("@runtime.text_trim")
    "std.text.trim_start" => Some("@runtime.text_trim_start")
    "std.text.trim_end" => Some("@runtime.text_trim_end")
    "std.text.split" => Some("@runtime.str_split")
    "std.text.from_scalar" => Some("@runtime.text_from_scalar_from_u32")
    "std.text.strip_prefix" => Some("@runtime.str_strip_prefix")
    "std.text.strip_suffix" => Some("@runtime.str_strip_suffix")
    "std.bytes.starts_with" => Some("@runtime.bytes_starts_with_any")
    "std.bytes.is_valid_utf8" => Some("@runtime.bytes_is_valid_utf8")
    "std.bytes.find_byte" => Some("@runtime.bytes_find_byte_range")
    "std.bytes.filter_str" => Some("@runtime.bytes_filter_str")
    "std.bytes.each_line" => Some("@runtime.bytes_each_line")
    "std.os.filter" => Some("@runtime.os_filter")
    "std.bytes.rfind_byte" => Some("@runtime.bytes_rfind_byte_u64")
    "std.bytes.encode_utf8_at" => Some("@runtime.bytes_encode_utf8_at")
    "std.bytes.store_u32_le_slice" => Some("@runtime.bytes_store_u32_le_slice")
    "std.bytes.store_u16_le_slice" => Some("@runtime.bytes_store_u16_le_slice")
    "std.bytes.store_u64_le_slice" => Some("@runtime.bytes_store_u64_le_slice")
    "std.bytes.store_u16_be_slice" => Some("@runtime.bytes_store_u16_be_slice")
    "std.bytes.store_u32_be_slice" => Some("@runtime.bytes_store_u32_be_slice")
    "std.bytes.store_u64_be_slice" => Some("@runtime.bytes_store_u64_be_slice")
    "std.bytes.to_str" => Some("@runtime.text_from_utf8_slice")
    "std.bytes.validate_utf8" => Some("@runtime.bytes_validate_utf8")
    "std.bytes.eq" => Some("@runtime.bytes_eq")
    "std.bytes.cmp" => Some("@runtime.bytes_cmp")
    "std.bytes.Bytes.from_vec" => Some("@runtime.BytesBuf::from_vec")
    "std.bytes.Bytes.into_str" => Some("@runtime.bytes_into_str")
    "std.bytes.ByteSet.from_bitmap" => Some("@runtime.ByteSet::from_bitmap")
    "std.json.bytes_encoded_len" => Some("@runtime.json_encoded_len")
    "std.json.find_escape" => Some("@runtime.json_find_escape")
    "std.json.try_push_str_bytes_spare" =>
      Some("@runtime.json_try_push_str_bytes_spare")
    "std.json.push_str_bytes" => Some("@runtime.json_push_str_bytes")
    "std.json.push_str" => Some("@runtime.json_push_str")
    "std.hash.wymix" => Some("@runtime.hash_wymix")
    "std.hash.fnv1a" => Some("@runtime.fnv1a")
    "std.hash.fnv1a_from" => Some("@runtime.fnv1a_from")
    "std.bytes.common_prefix_len" => Some("@runtime.bytes_common_prefix_len")
    "std.test.assert_msg" => Some("@runtime.test_assert_msg")
    "std.test.fail_msg" => Some("@runtime.test_fail_msg")
    "std.rand.seeded" => Some("@runtime.rand_seeded")
    "std.rand.stream_bytes" => Some("@runtime.rand_stream_bytes")
    "std.rand.splitmix_mix" => Some("@runtime.rand_splitmix_mix")
    "std.rand.splitmix_word" => Some("@runtime.rand_splitmix_word")
    "std.tape.fresh_biased" => Some("@runtime.tape_fresh_biased")
    "std.tape.fresh" => Some("@runtime.tape_fresh")
    "Vec.from_fn" => Some("@runtime.vec_from_fn")
    "std.enc.hex_digit_lower" => Some("@runtime.enc_hex_digit_lower")
    "std.enc.hex_digit_upper" => Some("@runtime.enc_hex_digit_upper")
    "std.enc.hex_nibble" => Some("@runtime.enc_hex_nibble")
    "std.text.cmp" => Some("@runtime.text_cmp_ordering")
    "std.text.fmt_quoted" => Some("@runtime.text_fmt_quoted")
    "std.text.write_i64" => Some("@runtime.text_write_i64")
    "std.simd.u8x16.wrapping_sub" => Some("@runtime.simd_u8x16_wrapping_sub")
    "std.crypto.sha256" => Some("@runtime.crypto_sha256")
    "std.enc.base64_decode_vec" => Some("@runtime.enc_base64_decode_vec")
    "std.enc.base64_str" => Some("@runtime.enc_base64_str")
    "std.enc.hex_str" => Some("@runtime.enc_hex_str")
    "std.compress.deflate.inflate_raw" => Some("@runtime.deflate_inflate_raw")
    "std.url.parse" => Some("@runtime.url_parse")
    "std.mem.trim_heap" => Some("@runtime.mem_trim_heap")
    "std.slice.new" => Some("@runtime.slice_new")
    "std.sys.Stdio.write_out" => Some("@runtime.stdio_write_out")
    "std.sys.Stdio.eprintln" => Some("@runtime.stdio_eprintln")
    "std.sys.Stdio.println" => Some("@runtime.stdio_println")
    "std.sys.Stdio.print" => Some("@runtime.stdio_print")
    "std.sys.Stdio.eprint" => Some("@runtime.stdio_eprint")
    "std.num.parse_u32" => Some("@runtime.num_parse_u32_bytes")
    "std.num.parse_u64" => Some("@runtime.num_parse_u64_bytes")
    "std.num.parse_i64" => Some("@runtime.num_parse_i64_bytes")
    "web.Host.offline" => Some("@runtime.WebHost::offline")
    "web.unwrap" => Some("@runtime.web_unwrap")
    "web.world_settle" => Some("@runtime.web_world_settle")
    "web.function_code" => Some("@runtime.web_function_code")
    "web.drop_wrappers" => Some("@runtime.web_drop_wrappers")
    "web.eval_code" => Some("@runtime.web_eval_code")
    "web.csp_eval" => Some("@runtime.web_csp_eval")
    "web.muted_script" => Some("@runtime.web_muted_script")
    "web.home_or" => Some("@runtime.web_home_or")
    "web.node_projection" => Some("@runtime.web_node_projection")
    "web.mark_trees" => Some("@runtime.web_mark_trees")
    "web.is_trusted_script" => Some("@runtime.web_is_trusted_script")
    "web.handled_rejection" => Some("@runtime.web_handled_rejection")
    "web.all_call" => Some("@runtime.web_all_call")
    "web.DOMException_name" => Some("@runtime.web_dom_exception_name")
    "web.DOMException_message" => Some("@runtime.web_dom_exception_message")
    "web.made_since" => Some("@runtime.web_made_since")
    "web.crosses" => Some("@runtime.web_crosses")
    "web.lazy_global" => Some("@runtime.web_lazy_global")
    "web.free_binding" => Some("@runtime.web_free_binding")
    "web.world_call" => Some("@runtime.web_world_call")
    "web.trace_binding" => Some("@runtime.web_trace_binding")
    "web.into_world" => Some("@runtime.web_into_world")
    "std.text.Char" => Some("@runtime.to_u32")
    "std.perf.now_ns" => Some("@runtime.perf_now_ns")
    "std.perf.rss_bytes" => Some("@runtime.perf_rss_bytes")
    "std.perf.heap_bytes" => Some("@runtime.perf_heap_bytes")
    "std.perf.heap_allocs" => Some("@runtime.perf_heap_allocs")
    "std.slice.sort_u64" => Some("@runtime.slice_sort_u64")
    "std.slice.sort_unstable_by" => Some("@runtime.slice_sort_unstable_by")
    "std.slice.copy_bytes" => Some("@runtime.slice_copy_bytes")
    "std.buf.copy_within" => Some("@runtime.buf_copy_within")
    "std.buf.copy_from_slice" => Some("@runtime.buf_copy_from_slice")
    "std.url.resolve" => Some("@runtime.url_resolve")
    "html.encoding_name" => Some("@runtime.html_encoding_name")
    "html.decode" => Some("@runtime.html_decode")
    "std.sys.Fs.read_text" => Some("@runtime.fs_read_text")
    "unorm.id_start" => Some("@runtime.unorm_id_start")
    "unorm.id_continue" => Some("@runtime.unorm_id_continue")
    "unorm.lower" => Some("@runtime.unorm_lower")
    "unorm.lower_locale" => Some("@runtime.unorm_lower_locale")
    "unorm.upper" => Some("@runtime.unorm_upper")
    "unorm.upper_locale" => Some("@runtime.unorm_upper_locale")
    "unorm.nfc" => Some("@runtime.unorm_nfc")
    "unorm.nfd" => Some("@runtime.unorm_nfd")
    "unorm.nfkc" => Some("@runtime.unorm_nfkc")
    "unorm.nfkd" => Some("@runtime.unorm_nfkd")
    "unorm.is_letter_or_number" => Some("@runtime.unorm_is_letter_or_number")
    "unorm.combining_class" => Some("@runtime.unorm_combining_class")
    "unorm.title" => Some("@runtime.unorm_title")
    "fonts.intl_word_breaks" => Some("@runtime.fonts_intl_word_breaks")
    "fonts.sentence_breaks" => Some("@runtime.fonts_sentence_breaks")
    "fonts.grapheme_breaks" => Some("@runtime.fonts_grapheme_breaks")
    "std.text.decimal_len" => Some("@runtime.text_decimal_len")
    "std.utf16.is_high_surrogate" => Some("@runtime.utf16_is_high_surrogate")
    "std.utf16.is_low_surrogate" => Some("@runtime.utf16_is_low_surrogate")
    "std.utf16.surrogate_scalar" => Some("@runtime.utf16_surrogate_scalar")
    "std.utf16.utf16_to_wtf8" => Some("@runtime.utf16_to_wtf8")
    "std.utf16.utf8_to_utf16" => Some("@runtime.utf16_utf8_to_utf16")
    "std.utf16.utf8_to_utf16_into" => Some("@runtime.utf16_utf8_to_utf16_into")
    "std.slice.cmp" => Some("@runtime.slice_cmp")
    "std.f64.from_bits" => Some("@runtime.f64_from_bits")
    "std.f64.to_bits" => Some("@runtime.f64_to_bits")
    "std.f64.fma" => Some("@runtime.f64_fma")
    "std.f32.from_bits" => Some("@runtime.f32_from_bits")
    "std.u64.mul_wide" => Some("@runtime.u64_mul_wide")
    "std.num.min" => Some("@runtime.num_min")
    "std.num.max" => Some("@runtime.num_max")
    "std.num.clamp" => Some("@runtime.num_clamp")
    "std.num.parse_f64_bytes" => Some("@runtime.num_parse_f64_bytes")
    "std.num.parse_f64" => Some("@runtime.num_parse_f64_bytes")
    "std.num.parse_u64_radix" => Some("@runtime.num_parse_u64_radix_bytes")
    "std.mem.swap" => Some("@runtime.mem_swap")
    "std.mem.replace" => Some("@runtime.mem_replace")
    "std.u64.saturating_add" => Some("@runtime.saturating_add")
    "std.u64.saturating_mul" => Some("@runtime.u64_saturating_mul")
    "std.time.days_from_civil" => Some("@runtime.time_date_days_from_civil")
    "std.time.civil_from_days" => Some("@runtime.time_date_civil_from_days")
    "std.time.is_leap" => Some("@runtime.time_is_leap_num")
    "std.time.days_in_month" => Some("@runtime.time_days_in_month_num")
    "std.time.month_short" => Some("@runtime.time_month_short")
    "std.time.Month" => Some("@runtime.to_u8")
    "std.bigint.BigInt.zero" => Some("@runtime.bigint_zero")
    "std.bigint.BigInt.one" => Some("@runtime.bigint_one")
    "std.bigint.BigInt.from_u64" => Some("@runtime.bigint_from_u64")
    "std.bigint.BigInt.from_i64" => Some("@runtime.bigint_from_i64")
    "std.bigint.BigInt.parse_radix" => Some("@runtime.bigint_parse_radix")
    "std.simd.u8x16.load" => Some("@runtime.simd_u8x16_load")
    "std.simd.u8x16.load_slice" => Some("@runtime.simd_u8x16_load")
    "std.simd.u8x16.from_array" => Some("@runtime.simd_u8x16_from_array")
    "std.simd.u8x16.splat" => Some("@runtime.simd_u8x16_splat")
    "std.simd.u8x16.swizzle" => Some("@runtime.simd_u8x16_swizzle")
    "std.simd.u8x16.select" => Some("@runtime.simd_u8x16_select")
    "std.simd.u8x16.store" => Some("@runtime.simd_u8x16_store")
    "std.simd.boolx16.bitmask" => Some("@runtime.simd_boolx16_bitmask")
    "std.simd.boolx32.bitmask" => Some("@runtime.simd_boolx32_bitmask")
    "std.simd.u8x32.load" => Some("@runtime.simd_u8x32_load_slice")
    "std.simd.u8x32.load_slice" => Some("@runtime.simd_u8x32_load_slice")
    "std.simd.u8x32.from_array" => Some("@runtime.simd_u8x32_from_array")
    "std.simd.u8x32.splat" => Some("@runtime.simd_u8x32_splat")
    "std.simd.u8x32.swizzle" => Some("@runtime.simd_u8x32_swizzle")
    "std.simd.u8x32.select" => Some("@runtime.simd_u8x32_select")
    "std.simd.u8x32.store" => Some("@runtime.simd_u8x32_store")
    "std.simd.u16x16.load_slice" => Some("@runtime.simd_u16x16_load_slice")
    "std.simd.u16x16.from_array" => Some("@runtime.simd_u16x16_from_array")
    "std.simd.u16x16.splat" => Some("@runtime.simd_u16x16_splat")
    "std.simd.u16x16.select" => Some("@runtime.simd_u16x16_select")
    _ => None
  }
}

///|
fn sanitize_mbt_str_lit(s : String) -> String {
  let chars = s.to_array()
  let n = chars.length()
  let buf = StringBuilder()
  let mut i = 0
  while i < n {
    if chars[i] == '\\' && i + 1 < n {
      let next = chars[i + 1]
      if next == '0' {
        buf.write_string("\\u{00}")
      } else if next == '$' {
        buf.write_char('$')
      } else {
        buf.write_char('\\')
        buf.write_char(next)
      }
      i = i + 2
    } else if chars[i] == '\n' {
      buf.write_string("\\n")
      i = i + 1
    } else if chars[i] == '\r' {
      buf.write_string("\\r")
      i = i + 1
    } else if chars[i] == '\t' {
      buf.write_string("\\t")
      i = i + 1
    } else if chars[i].to_int() == 0x2028 {
      buf.write_string("\\u{2028}")
      i = i + 1
    } else if chars[i].to_int() == 0x2029 {
      buf.write_string("\\u{2029}")
      i = i + 1
    } else {
      buf.write_char(chars[i])
      i = i + 1
    }
  }
  buf.to_string()
}

///|
fn collect_pat_bound_vars(pat : @ir.Pattern, out : Array[String]) -> Unit {
  match pat {
    PatIdent(name, _) => out.push(name)
    PatVariant(_, _, args, fields, _) => {
      for a in args {
        collect_pat_bound_vars(a, out)
      }
      for f in fields {
        collect_pat_bound_vars(f.1, out)
      }
    }
    PatTuple(ps) | PatArray(ps) =>
      for p in ps {
        collect_pat_bound_vars(p, out)
      }
    _ => ()
  }
}

///|
fn has_int_suffix(s : String) -> Bool {
  s.has_suffix("u64") ||
  s.has_suffix("i64") ||
  s.has_suffix("u32") ||
  s.has_suffix("i32") ||
  s.has_suffix("u16") ||
  s.has_suffix("i16") ||
  s.has_suffix("u8") ||
  s.has_suffix("i8")
}

///|
fn emit_typed_int_lit(s : String, hint : @ir.TypeRef) -> String {
  if hint == @ir.U8 {
    if s.has_suffix("u8") {
      return "(" + str_slice(s, 0, s.length() - 2) + " : Byte)"
    }
    if s.has_suffix("i8") {
      return str_slice(s, 0, s.length() - 2)
    }
    return "(" + s + " : Byte)"
  }
  if has_int_suffix(s) {
    return emit_int_lit(s)
  }
  match hint {
    U64 => s + "UL"
    I64 => s + "L"
    U32 => s + "U"
    U16 => "(" + s + " : UInt16)"
    U8 => "(" + s + " : Byte)"
    _ => s
  }
}

///|
fn qualify_ext_type(
  ty : @ir.TypeRef,
  pkg_prefix : String,
  ctx : EmitCtx,
) -> @ir.TypeRef {
  if pkg_prefix.length() == 0 {
    return ty
  }
  match ty {
    @ir.Named(n, args) =>
      if !n.contains(".") &&
        (
          ctx.struct_defs.contains(pkg_prefix + n) ||
          ctx.enum_defs.contains(pkg_prefix + n)
        ) {
        @ir.Named(pkg_prefix + n, args)
      } else {
        ty
      }
    @ir.Array(elem) => @ir.Array(qualify_ext_type(elem, pkg_prefix, ctx))
    @ir.FixedArray(elem, len) =>
      @ir.FixedArray(qualify_ext_type(elem, pkg_prefix, ctx), len)
    @ir.Option(elem) => @ir.Option(qualify_ext_type(elem, pkg_prefix, ctx))
    _ => ty
  }
}

///|
fn scoped_var_set(
  var_types : Map[String, @ir.TypeRef],
  undo : Array[(String, @ir.TypeRef?)],
  k : String,
  v : @ir.TypeRef,
) -> Unit {
  undo.push((k, var_types.get(k)))
  var_types[k] = v
}

///|
fn restore_var_scope(
  var_types : Map[String, @ir.TypeRef],
  undo : Array[(String, @ir.TypeRef?)],
) -> Unit {
  let mut i = undo.length() - 1
  while i >= 0 {
    let (k, prev) = undo[i]
    match prev {
      Some(v) => var_types[k] = v
      None => var_types.remove(k)
    }
    i = i - 1
  }
}

///|
fn scoped_sb_set(
  sb : Map[String, String],
  undo : Array[(String, String?)],
  k : String,
  v : String,
) -> Unit {
  undo.push((k, sb.get(k)))
  sb[k] = v
}

///|
fn scoped_sb_remove(
  sb : Map[String, String],
  undo : Array[(String, String?)],
  k : String,
) -> Unit {
  match sb.get(k) {
    Some(prev) => {
      undo.push((k, Some(prev)))
      sb.remove(k)
    }
    None => ()
  }
}

///|
fn restore_sb_scope(
  sb : Map[String, String],
  undo : Array[(String, String?)],
) -> Unit {
  let mut i = undo.length() - 1
  while i >= 0 {
    let (k, prev) = undo[i]
    match prev {
      Some(v) => sb[k] = v
      None => sb.remove(k)
    }
    i = i - 1
  }
}

///|
fn collect_cond_is_patterns(
  cond : @ir.Expr,
  ctx : EmitCtx,
  out : Array[(@ir.Pattern, @ir.TypeRef)],
) -> Unit {
  match cond {
    IsPattern(scrut, pat) => out.push((pat, infer_expr_type(scrut, ctx)))
    Binary("&&", lhs, rhs) => {
      collect_cond_is_patterns(lhs, ctx, out)
      collect_cond_is_patterns(rhs, ctx, out)
    }
    _ => ()
  }
}

///|
fn bind_cond_is_pattern_scoped(
  cond : @ir.Expr,
  ctx : EmitCtx,
  undo : Array[(String, @ir.TypeRef?)],
) -> Unit {
  let pairs : Array[(@ir.Pattern, @ir.TypeRef)] = []
  collect_cond_is_patterns(cond, ctx, pairs)
  for pair in pairs {
    bind_pat_var_types_scoped(pair.0, pair.1, ctx, undo)
  }
}

///|
fn resolve_alias_type(ty : @ir.TypeRef, ctx : EmitCtx) -> @ir.TypeRef {
  match ty {
    @ir.Named(n, args) if args.length() == 0 => {
      let q = rewrite_pkg_qualified(n, ctx.pkg_imports, Map([]))
      match ctx.type_aliases.get(q) {
        Some(t) => t
        None => ty
      }
    }
    _ => ty
  }
}

///|
fn array_like_elem(ty : @ir.TypeRef) -> @ir.TypeRef? {
  match ty {
    @ir.Array(e) | @ir.Slice(e) | @ir.FixedArray(e, _) => Some(e)
    @ir.Named(n, [e]) if n == "Array" ||
      n.has_suffix(".Array") ||
      n == "MutArrayView" ||
      n.has_suffix(".MutArrayView") => Some(e)
    _ => None
  }
}

///|
fn rewrite_view_callee(callee : @ir.Expr, ctx : EmitCtx) -> @ir.Expr {
  match callee {
    @ir.Var(n) =>
      match ctx.fn_view_aliases.get(n) {
        Some(vk) => @ir.Var(vk)
        None => callee
      }
    @ir.Field(recv, meth) => {
      let dotted_alias : String? = match ir_expr_chain_parts(callee) {
        Some(parts) => {
          let dotted = join_dot(parts)
          let q = rewrite_pkg_qualified(dotted, ctx.pkg_imports, Map([]))
          match ctx.fn_view_aliases.get(dotted) {
            Some(_) => Some("hit")
            None =>
              match ctx.fn_view_aliases.get(q) {
                Some(_) => Some("hit")
                None => None
              }
          }
        }
        None => None
      }
      match dotted_alias {
        Some(_) => return @ir.Field(recv, meth + "__bmoon_view")
        None => ()
      }
      let key : String? = match recv {
        @ir.Field(@ir.Var(en), vn) if ctx.enum_defs.contains(en) =>
          match ctx.enum_variants.get(en) {
            Some(vs) if vs.contains(vn) => Some(en + "::" + meth)
            _ => None
          }
        @ir.EnumCtor(en, vn) => {
          let mut owner = en
          if owner.length() == 0 {
            ctx.enum_variants.each(fn(k, vs) {
              if owner.length() == 0 && vs.contains(vn) {
                owner = k
              }
            })
          }
          if owner.length() > 0 {
            Some(owner + "::" + meth)
          } else {
            None
          }
        }
        @ir.Var(tname) if ctx.struct_defs.contains(tname) ||
          ctx.enum_defs.contains(tname) => Some(tname + "::" + meth)
        _ =>
          match infer_expr_type(recv, ctx) {
            @ir.Named(tname, _) => {
              let local_t = rewrite_pkg_qualified(
                tname,
                ctx.pkg_imports,
                Map([]),
              )
              Some(local_t + "::" + meth)
            }
            _ => None
          }
      }
      match key {
        Some(k) =>
          match ctx.fn_view_aliases.get(k) {
            Some(_) => @ir.Field(recv, meth + "__bmoon_view")
            None => callee
          }
        None => callee
      }
    }
    _ => callee
  }
}

///|
fn flatten_and(e : @ir.Expr, out : Array[@ir.Expr]) -> Unit {
  match e {
    @ir.Binary("&&", a, b) => {
      flatten_and(a, out)
      flatten_and(b, out)
    }
    _ => out.push(e)
  }
}

///|
fn parse_tuple_index(fname : String) -> Int32? {
  if fname.length() == 0 {
    return None
  }
  let mut val = 0
  for ch in fname {
    if ch < '0' || ch > '9' {
      return None
    }
    val = val * 10 + (ch.to_int() - '0'.to_int())
  }
  Some(val)
}

///|
fn unwrap_tuple_field_chain(e : @ir.Expr) -> (@ir.Expr, Array[Int32])? {
  match e {
    Field(base, fname) =>
      match parse_tuple_index(fname) {
        Some(idx) =>
          match unwrap_tuple_field_chain(base) {
            Some((root, idxs)) => {
              idxs.push(idx)
              Some((root, idxs))
            }
            None => Some((base, [idx]))
          }
        None => None
      }
    _ => None
  }
}

///|
fn resolve_tuple_elem_type(
  ty : @ir.TypeRef,
  indices : Array[Int32],
  ctx : EmitCtx,
) -> @ir.TypeRef? {
  let mut cur = resolve_alias_type(ty, ctx)
  for idx in indices {
    match cur {
      @ir.Tuple(elems) if idx >= 0 && idx < elems.length() =>
        cur = resolve_alias_type(elems[idx], ctx)
      _ => return None
    }
  }
  Some(cur)
}

///|
fn emit_tuple_rebuild(
  buf : StringBuilder,
  old_expr : String,
  ty : @ir.TypeRef,
  indices : Array[Int32],
  depth : Int32,
  rhs : @ir.Expr,
  indent : Int32,
  ctx : EmitCtx,
) -> Unit {
  let rty = resolve_alias_type(ty, ctx)
  if depth >= indices.length() {
    if needs_value_copy(rhs, ctx) {
      buf.write_char('(')
      emit_expr(buf, rhs, indent, ctx)
      buf.write_string(")._bmoon_copy()")
    } else {
      emit_expr_with_hint(buf, rhs, rty, indent, ctx, false)
    }
    return
  }
  match rty {
    @ir.Tuple(elems) => {
      let target_i = indices[depth]
      buf.write_char('(')
      for k = 0; k < elems.length(); k = k + 1 {
        if k > 0 {
          buf.write_string(", ")
        }
        if k == target_i {
          if depth + 1 == indices.length() {
            if needs_value_copy(rhs, ctx) {
              buf.write_char('(')
              emit_expr(buf, rhs, indent, ctx)
              buf.write_string(")._bmoon_copy()")
            } else {
              emit_expr_with_hint(buf, rhs, elems[k], indent, ctx, false)
            }
          } else {
            emit_tuple_rebuild(
              buf,
              "(" + old_expr + "." + k.to_string() + ")",
              elems[k],
              indices,
              depth + 1,
              rhs,
              indent,
              ctx,
            )
          }
        } else {
          buf.write_string(old_expr)
          buf.write_char('.')
          buf.write_string(k.to_string())
        }
      }
      buf.write_char(')')
    }
    _ => emit_expr_with_hint(buf, rhs, rty, indent, ctx, false)
  }
}

///|
fn is_plain_struct_type(ty : @ir.TypeRef, ctx : EmitCtx) -> Bool {
  match resolve_alias_type(ty, ctx) {
    @ir.Named(sname, args) if args.length() == 0 => {
      let q = rewrite_pkg_qualified(sname, ctx.pkg_imports, Map([]))
      ctx.plain_structs.contains(q)
    }
    _ => false
  }
}

///|
fn is_immutable_plain_struct_type(ty : @ir.TypeRef, ctx : EmitCtx) -> Bool {
  match resolve_alias_type(ty, ctx) {
    @ir.Named(sname, args) if args.length() == 0 => {
      let q = rewrite_pkg_qualified(sname, ctx.pkg_imports, Map([]))
      ctx.immutable_plain_structs.contains(q)
    }
    _ => false
  }
}

///|
fn needs_value_copy(e : @ir.Expr, ctx : EmitCtx) -> Bool {
  match e {
    StructLit(_, _, _)
    | Call(_, _, _)
    | Propagate(_)
    | Unary("&mut", _)
    | Unary("mut", _)
    | Unary("&", _) => false
    _ => {
      let ty = infer_expr_type(e, ctx)
      is_plain_struct_type(ty, ctx) && !is_immutable_plain_struct_type(ty, ctx)
    }
  }
}

///|
fn call_can_raise(callee : @ir.Expr, ctx : EmitCtx) -> Bool {
  match ir_expr_chain_parts(callee) {
    Some(parts) =>
      match join_dot(parts) {
        "std.text.from_utf8_slice"
        | "std.text.from_utf8"
        | "std.bytes.utf8_step"
        | "std.bytes.decode_utf8_at"
        | "std.enc.base64_decode_vec"
        | "std.compress.deflate.inflate_raw"
        | "std.url.parse"
        | "std.url.resolve"
        | "std.sys.Fs.read_text"
        | "std.num.parse_u32"
        | "std.num.parse_u64"
        | "std.num.parse_i64"
        | "std.num.parse_f64_bytes"
        | "std.bigint.BigInt.parse_radix" => return true
        other => {
          let q = rewrite_pkg_qualified(other, ctx.pkg_imports, Map([]))
          if ctx.fn_has_errors.get(q) == Some(true) {
            return true
          }
        }
      }
    None => ()
  }
  match callee {
    Var(fn_name) => ctx.fn_has_errors.get(fn_name) == Some(true)
    Field(recv, meth) => {
      match recv {
        Var(tname) =>
          if ctx.fn_has_errors.get(tname + "::" + meth) == Some(true) {
            return true
          }
        _ => ()
      }
      match infer_expr_type(recv, ctx) {
        Named(tname, _) => {
          let local_t = rewrite_pkg_qualified(tname, ctx.pkg_imports, Map([]))
          ctx.fn_has_errors.get(local_t + "::" + meth) == Some(true)
        }
        _ => false
      }
    }
    _ => false
  }
}

///|
fn expr_can_raise(e : @ir.Expr, ctx : EmitCtx) -> Bool {
  match e {
    Raise(_) | Perform(_) => true
    Propagate(inner) => expr_can_raise(inner, ctx)
    TryResult(_) => false
    Call(callee, _, args) => {
      if call_can_raise(callee, ctx) || expr_can_raise(callee, ctx) {
        return true
      }
      for a in args {
        if expr_can_raise(a.value, ctx) {
          return true
        }
      }
      false
    }
    Unary(_, inner)
    | Field(inner, _)
    | Cast(inner, _)
    | IsPattern(inner, _)
    | Assert(inner) => expr_can_raise(inner, ctx)
    Binary(_, a, b) | Index(a, b) | ArrayRepeat(a, b) =>
      expr_can_raise(a, ctx) || expr_can_raise(b, ctx)
    TupleExpr(es) | ArrayLit(es) => {
      for x in es {
        if expr_can_raise(x, ctx) {
          return true
        }
      }
      false
    }
    ListComp(body, _, iter, g) => {
      if expr_can_raise(body, ctx) || expr_can_raise(iter, ctx) {
        return true
      }
      match g {
        Some(x) => expr_can_raise(x, ctx)
        None => false
      }
    }
    StructLit(_, fields, spread) => {
      for f in fields {
        match f.1 {
          Some(v) => if expr_can_raise(v, ctx) { return true }
          None => ()
        }
      }
      match spread {
        Some(s) => expr_can_raise(s, ctx)
        None => false
      }
    }
    BlockExpr(blk) | LoopExpr(_, blk) | WithContext(_, blk) =>
      block_can_raise(blk, ctx)
    If(c, tb, eb) | IfLet(_, c, tb, eb) => {
      if expr_can_raise(c, ctx) || block_can_raise(tb, ctx) {
        return true
      }
      match eb {
        Some(x) => expr_can_raise(x, ctx)
        None => false
      }
    }
    Match(scrut, arms) => {
      if expr_can_raise(scrut, ctx) {
        return true
      }
      for arm in arms {
        match arm.guard_expr {
          Some(g) => if expr_can_raise(g, ctx) { return true }
          None => ()
        }
        if expr_can_raise(arm.body, ctx) {
          return true
        }
      }
      false
    }
    TryCatch(_, arms) => {
      for arm in arms {
        if expr_can_raise(arm.body, ctx) {
          return true
        }
      }
      false
    }
    WhileExpr(_, c, blk) => expr_can_raise(c, ctx) || block_can_raise(blk, ctx)
    ForExpr(_, _, c, blk, eb) =>
      expr_can_raise(c, ctx) ||
      block_can_raise(blk, ctx) ||
      (match eb {
        Some(b) => block_can_raise(b, ctx)
        None => false
      })
    Resume(e_opt) | ReturnExpr(e_opt) | BreakExpr(_, e_opt) =>
      match e_opt {
        Some(x) => expr_can_raise(x, ctx)
        None => false
      }
    Range(s, e_opt, _) =>
      (match s {
        Some(x) => expr_can_raise(x, ctx)
        None => false
      }) ||
      (match e_opt {
        Some(x) => expr_can_raise(x, ctx)
        None => false
      })
    _ => false
  }
}

///|
fn block_can_raise(blk : @ir.Block, ctx : EmitCtx) -> Bool {
  for stmt in blk.stmts {
    if stmt_can_raise(stmt, ctx) {
      return true
    }
  }
  false
}

///|
fn stmt_can_raise(stmt : @ir.Stmt, ctx : EmitCtx) -> Bool {
  match stmt {
    Let(_, _, _, init_opt, else_opt) => {
      match init_opt {
        Some(e) => if expr_can_raise(e, ctx) { return true }
        None => ()
      }
      match else_opt {
        Some(b) => block_can_raise(b, ctx)
        None => false
      }
    }
    TryFinally(_, body, defers) => {
      if block_can_raise(body, ctx) {
        return true
      }
      for d in defers {
        if expr_can_raise(d, ctx) {
          return true
        }
      }
      false
    }
    Assign(_, lhs, rhs) => expr_can_raise(lhs, ctx) || expr_can_raise(rhs, ctx)
    Return(e_opt) | Break(_, e_opt) =>
      match e_opt {
        Some(e) => expr_can_raise(e, ctx)
        None => false
      }
    Continue(_) => false
    While(_, c, b) | WhileLet(_, _, c, b) | For(_, _, c, b) =>
      expr_can_raise(c, ctx) || block_can_raise(b, ctx)
    Loop(_, b) => block_can_raise(b, ctx)
    ExprStmt(e) => expr_can_raise(e, ctx)
  }
}

///|
fn is_option_expr(e : @ir.Expr, ctx : EmitCtx) -> Bool {
  match infer_expr_type(e, ctx) {
    @ir.Option(_) => return true
    _ => ()
  }
  match e {
    @ir.EnumCtor(_, "None") | @ir.Var("None") => true
    @ir.Call(@ir.Var("Some"), _, _) | @ir.Call(@ir.EnumCtor(_, "Some"), _, _) =>
      true
    @ir.BlockExpr(blk) =>
      if blk.stmts.length() > 0 {
        match blk.stmts[blk.stmts.length() - 1] {
          @ir.ExprStmt(last) => is_option_expr(last, ctx)
          _ => false
        }
      } else {
        false
      }
    @ir.If(_, tb, Some(eb)) => {
      let t_opt = if tb.stmts.length() > 0 {
        match tb.stmts[tb.stmts.length() - 1] {
          @ir.ExprStmt(last) => is_option_expr(last, ctx)
          _ => false
        }
      } else {
        false
      }
      t_opt || is_option_expr(eb, ctx)
    }
    _ => false
  }
}

///|
fn enum_hint_from_type(ty : @ir.TypeRef, ctx : EmitCtx) -> String {
  match resolve_alias_type(ty, ctx) {
    @ir.Named(n, _) => {
      let q = rewrite_pkg_qualified(n, ctx.pkg_imports, Map([]))
      if ctx.enum_defs.contains(q) {
        q
      } else {
        ""
      }
    }
    _ => ""
  }
}

///|
fn infer_expr_type(e : @ir.Expr, ctx : EmitCtx) -> @ir.TypeRef {
  match e {
    IntLit(s) =>
      if s.has_suffix("u64") {
        @ir.U64
      } else if s.has_suffix("i64") {
        @ir.I64
      } else if s.has_suffix("u32") {
        @ir.U32
      } else if s.has_suffix("i32") {
        @ir.I32
      } else if s.has_suffix("u16") {
        @ir.U16
      } else if s.has_suffix("u8") {
        @ir.U8
      } else {
        @ir.Infer
      }
    FloatLit(s) => if s.has_suffix("f32") { @ir.F32 } else { @ir.F64 }
    StringLit(_) | StringInterp(_) => @ir.Str
    BoolLit(_) => @ir.Bool
    StructLit(name, _, _) => @ir.Named(name, [])
    Var(name) =>
      match lookup_var_type(ctx, name) {
        Some(ty) => ty
        None => @ir.Infer
      }
    EnumCtor(en, vn) => {
      let mut owner = en
      if owner.length() == 0 {
        ctx.enum_variants.each(fn(k, vs) {
          if owner.length() == 0 && vs.contains(vn) {
            owner = k
          }
        })
      }
      if owner.length() > 0 {
        @ir.Named(owner, [])
      } else {
        @ir.Infer
      }
    }
    Field(Var(en), vn) if ctx.enum_defs.contains(en) =>
      match ctx.enum_variants.get(en) {
        Some(vs) if vs.contains(vn) => @ir.Named(en, [])
        _ => @ir.Infer
      }
    Cast(_, ty) => ty
    Unary(op, inner) =>
      if op == "!" {
        match infer_expr_type(inner, ctx) {
          @ir.Bool | @ir.Infer => @ir.Bool
          other => other
        }
      } else {
        infer_expr_type(inner, ctx)
      }
    Binary(op, a, b) =>
      if op == "==" ||
        op == "!=" ||
        op == "<" ||
        op == "<=" ||
        op == ">" ||
        op == ">=" ||
        op == "&&" ||
        op == "||" {
        @ir.Bool
      } else {
        let ta = infer_expr_type(a, ctx)
        if ta != @ir.Infer {
          ta
        } else {
          infer_expr_type(b, ctx)
        }
      }
    Field(recv, fname) => {
      if fname == "len" {
        match infer_expr_type(recv, ctx) {
          @ir.Array(_)
          | @ir.Slice(_)
          | @ir.FixedArray(_, _)
          | @ir.Str
          | @ir.Named("std.bytes.Bytes", _)
          | @ir.Named("std.bytes.BytesBuf", _) => return @ir.U64
          _ => ()
        }
      }
      match ir_expr_chain_parts(e) {
        Some(parts) => {
          let dotted = join_dot(parts)
          match dotted {
            "std.u64.MAX" => return @ir.U64
            "std.u32.MAX" => return @ir.U32
            "std.i64.MAX" | "std.i64.MIN" => return @ir.I64
            "std.i32.MAX" | "std.i32.MIN" => return @ir.I32
            "std.f64.INFINITY"
            | "std.f64.NEG_INFINITY"
            | "std.f64.NAN"
            | "std.f64.E" => return @ir.F64
            _ => ()
          }
          let q = rewrite_pkg_qualified(dotted, ctx.pkg_imports, Map([]))
          if q != dotted {
            match lookup_var_type(ctx, q) {
              Some(ty) => return ty
              None => ()
            }
          }
        }
        None => ()
      }
      if fname == "programs" && ctx.pkg_imports.contains("js.parse") {
        return @ir.Array(@ir.Named("js.parse.Program", []))
      }
      match infer_expr_type(recv, ctx) {
        Named("U64Wide", _) =>
          if fname == "hi" || fname == "lo" {
            return @ir.U64
          }
        Named(sname, _) => {
          let local_name = rewrite_pkg_qualified(
            sname,
            ctx.pkg_imports,
            Map([]),
          )
          match ctx.struct_defs.get(local_name) {
            Some(sd) => {
              let pkg_prefix = if local_name.has_prefix("@") {
                match local_name.find(".") {
                  Some(dot) => str_slice(local_name, 0, dot + 1)
                  None => ""
                }
              } else {
                ""
              }
              for fd in sd.fields {
                if fd.name == fname {
                  return qualify_ext_type(fd.ty, pkg_prefix, ctx)
                }
              }
            }
            None => ()
          }
        }
        _ => ()
      }
      @ir.Infer
    }
    Call(callee, type_args, args) => {
      match callee {
        @ir.EnumCtor(en, vn) =>
          match (en, vn) {
            ("Option", "Some") | ("", "Some") =>
              if args.length() == 1 {
                return @ir.Option(infer_expr_type(args[0].value, ctx))
              }
            ("Option", "None") | ("", "None") => return @ir.Option(@ir.Infer)
            _ => if en.length() > 0 { return @ir.Named(en, []) }
          }
        @ir.Var("Some") =>
          if args.length() == 1 {
            return @ir.Option(infer_expr_type(args[0].value, ctx))
          }
        @ir.Var("None") => return @ir.Option(@ir.Infer)
        _ => ()
      }
      match callee {
        @ir.Field(recv, meth) =>
          match meth {
            "try_pop" =>
              if args.length() == 0 {
                match infer_expr_type(recv, ctx) {
                  @ir.Array(e) | @ir.Slice(e) | @ir.FixedArray(e, _) =>
                    return @ir.Option(e)
                  _ => ()
                }
              }
            "view_of" =>
              if args.length() == 0 {
                match infer_expr_type(recv, ctx) {
                  @ir.Array(e) | @ir.Slice(e) | @ir.FixedArray(e, _) =>
                    return @ir.Array(e)
                  @ir.Named("std.bytes.Bytes", _) => return @ir.Array(@ir.U8)
                  _ => ()
                }
              }
            _ => ()
          }
        _ => ()
      }
      match ir_expr_chain_parts(callee) {
        Some(parts) =>
          match join_dot(parts) {
            "Vec.new"
            | "Vec.new_linear"
            | "Vec.with_capacity"
            | "Vec.with_capacity_u8"
            | "Vec.zeroed_u8"
            | "std.buf.new" => {
              if type_args.length() == 1 {
                return @ir.Array(type_args[0])
              }
              if join_dot(parts) == "Vec.zeroed_u8" ||
                join_dot(parts) == "Vec.with_capacity_u8" {
                return @ir.Array(@ir.U8)
              }
            }
            "std.buf.filled" =>
              if type_args.length() == 1 {
                return @ir.Array(type_args[0])
              }
            _ => ()
          }
        None => ()
      }
      match ir_expr_chain_parts(callee) {
        Some(parts) =>
          match join_dot(parts) {
            "std.text.decimal_len"
            | "std.f64.to_bits"
            | "std.num.parse_u64"
            | "std.perf.now_ns"
            | "std.perf.rss_bytes"
            | "std.perf.heap_bytes" => return @ir.U64
            "std.num.parse_u32" => return @ir.U32
            "std.num.parse_i64" => return @ir.I64
            "std.bytes.find_byte" => return @ir.U64
            "std.bytes.rfind_byte" => return @ir.Option(@ir.U64)
            "html.encoding_name" => return @ir.Option(@ir.Str)
            "std.bytes.encode_utf8_at" => return @ir.U64
            "std.crypto.sha256"
            | "std.enc.base64_decode_vec"
            | "std.compress.deflate.inflate_raw" => return @ir.Array(@ir.U8)
            "fonts.intl_word_breaks"
            | "fonts.sentence_breaks"
            | "fonts.grapheme_breaks" => return @ir.Array(@ir.U64)
            "Vec.filled" =>
              if type_args.length() == 1 {
                return @ir.Array(type_args[0])
              } else if args.length() == 2 {
                let et = infer_expr_type(args[1].value, ctx)
                if et != @ir.Infer {
                  return @ir.Array(et)
                }
              }
            "unorm.combining_class" => return @ir.U8
            "std.u64.mul_wide" => return @ir.Named("U64Wide", [])
            "std.text.from_utf8_slice"
            | "std.text.from_utf8"
            | "std.text.from_utf8_lossy"
            | "std.text.show"
            | "std.text.repeat"
            | "std.text.join"
            | "std.text.ascii_lower_str"
            | "html.decode"
            | "std.sys.Fs.read_text"
            | "unorm.lower"
            | "unorm.upper"
            | "unorm.nfc"
            | "unorm.nfd"
            | "unorm.nfkc"
            | "unorm.nfkd"
            | "unorm.title"
            | "std.enc.hex_str"
            | "std.enc.base64_str"
            | "web.function_code"
            | "web.DOMException_name"
            | "web.DOMException_message"
            | "std.time.month_short" => return @ir.Str
            "std.bytes.load_u16_le" => return @ir.U16
            "std.bytes.load_u32_le" => return @ir.U32
            "std.bytes.load_u64_le" => return @ir.U64
            "std.bytes.load_u16_be" => return @ir.U16
            "std.bytes.load_u32_be" => return @ir.U32
            "std.bytes.load_u64_be" => return @ir.U64
            "std.rand.seeded" => return @ir.Named("Rng", [])
            "std.tape.fresh_biased" | "std.tape.fresh" =>
              return @ir.Named("Tape", [])
            "std.rand.stream_bytes" => return @ir.Array(@ir.U8)
            "std.rand.splitmix_mix" | "std.rand.splitmix_word" => return @ir.U64
            "std.bytes.cmp" => return @ir.Named("Ordering", [])
            "std.bytes.eq" => return @ir.Bool
            "Vec.try_pop" | "std.Vec.try_pop" =>
              if args.length() == 1 {
                match infer_expr_type(args[0].value, ctx) {
                  @ir.Array(e) | @ir.Slice(e) | @ir.FixedArray(e, _) =>
                    return @ir.Option(e)
                  _ => ()
                }
              }
            "unorm.id_start"
            | "unorm.id_continue"
            | "unorm.is_letter_or_number"
            | "std.bytes.starts_with"
            | "std.bytes.is_valid_utf8" => return @ir.Bool
            "std.time.days_from_civil" => return @ir.I64
            "std.time.civil_from_days" => return @ir.Named("std.time.Date", [])
            "std.time.is_leap" => return @ir.Bool
            "std.time.days_in_month" => return @ir.I32
            "std.time.Month" => return @ir.U8
            "std.bigint.BigInt.zero"
            | "std.bigint.BigInt.one"
            | "std.bigint.BigInt.from_u64"
            | "std.bigint.BigInt.from_i64"
            | "std.bigint.BigInt.parse_radix" =>
              return @ir.Named("std.bigint.BigInt", [])
            "base.own" =>
              if args.length() == 1 {
                return infer_expr_type(args[0].value, ctx)
              }
            "std.mem.take" =>
              if args.length() == 1 {
                return infer_expr_type(args[0].value, ctx)
              }
            "std.num.min" | "std.num.max" | "std.num.clamp" =>
              if args.length() >= 1 {
                return infer_expr_type(args[0].value, ctx)
              }
            "std.f64.from_bits" | "std.f64.fma" | "std.num.parse_f64_bytes" =>
              return @ir.F64
            "std.f32.from_bits" => return @ir.F32
            "std.bytes.Bytes.new" | "std.bytes.Bytes.with_capacity" =>
              return @ir.Named("std.bytes.Bytes", [])
            "std.utf16.utf8_to_utf16" => return @ir.Array(@ir.U16)
            "std.slice.cmp" => return @ir.Named("Ordering", [])
            "std.slice.to_vec" =>
              if args.length() == 1 {
                match
                  resolve_alias_type(infer_expr_type(args[0].value, ctx), ctx) {
                  @ir.Array(elem) | @ir.FixedArray(elem, _) =>
                    return @ir.Array(elem)
                  _ => return @ir.Array(@ir.U8)
                }
              }
            "std.simd.u8x16.load"
            | "std.simd.u8x16.load_slice"
            | "std.simd.u8x16.from_array"
            | "std.simd.u8x16.splat"
            | "std.simd.u8x16.swizzle"
            | "std.simd.u8x16.select"
            | "std.simd.u8x16.wrapping_sub" =>
              return @ir.Named("simd", [@ir.U8, @ir.Named("16", [])])
            "std.simd.boolx16.bitmask" | "std.simd.boolx32.bitmask" =>
              return @ir.U32
            "std.simd.u8x32.load"
            | "std.simd.u8x32.load_slice"
            | "std.simd.u8x32.from_array"
            | "std.simd.u8x32.splat"
            | "std.simd.u8x32.swizzle"
            | "std.simd.u8x32.select" =>
              return @ir.Named("simd", [@ir.U8, @ir.Named("32", [])])
            "std.simd.u16x16.load_slice"
            | "std.simd.u16x16.from_array"
            | "std.simd.u16x16.splat"
            | "std.simd.u16x16.select" =>
              return @ir.Named("simd", [@ir.U16, @ir.Named("16", [])])
            other => {
              let q = rewrite_pkg_qualified(other, ctx.pkg_imports, Map([]))
              match ctx.fn_ret_types.get(q) {
                Some(rt) => return rt
                None => ()
              }
            }
          }
        None => ()
      }
      match callee {
        Field(recv, meth) => {
          match recv {
            Var(tname) =>
              match ctx.fn_ret_types.get(tname + "::" + meth) {
                Some(rt) => return rt
                None => ()
              }
            _ => ()
          }
          match infer_expr_type(recv, ctx) {
            Named(tname, _) => {
              let local_t = rewrite_pkg_qualified(
                tname,
                ctx.pkg_imports,
                Map([]),
              )
              match ctx.fn_ret_types.get(local_t + "::" + meth) {
                Some(rt) => return rt
                None => ()
              }
            }
            _ => ()
          }
          match (recv, meth) {
            (_, "pick") | (_, "uint_span") =>
              match infer_expr_type(recv, ctx) {
                @ir.Named("Tape", _) | @ir.Named("std.Tape", _) => return @ir.U64
                _ => ()
              }
            (_, "int_span") =>
              match infer_expr_type(recv, ctx) {
                @ir.Named("Tape", _) | @ir.Named("std.Tape", _) => return @ir.I64
                _ => ()
              }
            (_, "bool") =>
              match infer_expr_type(recv, ctx) {
                @ir.Named("Tape", _) | @ir.Named("std.Tape", _) => return @ir.Bool
                _ => ()
              }
            (_, "below") | (_, "next") | (_, "range_u64") =>
              match infer_expr_type(recv, ctx) {
                @ir.Named("Rng", _) | @ir.Named("std.rand.Rng", _) => return @ir.U64
                _ => ()
              }
            (_, "unit") | (_, "range_f64") =>
              match infer_expr_type(recv, ctx) {
                @ir.Named("Rng", _) | @ir.Named("std.rand.Rng", _) => return @ir.F64
                _ => ()
              }
            (_, "unit_f32") | (_, "range_f32") =>
              match infer_expr_type(recv, ctx) {
                @ir.Named("Rng", _) | @ir.Named("std.rand.Rng", _) => return @ir.F32
                _ => ()
              }
            (_, "range_i64") =>
              match infer_expr_type(recv, ctx) {
                @ir.Named("Rng", _) | @ir.Named("std.rand.Rng", _) => return @ir.I64
                _ => ()
              }
            (_, "range_i32") =>
              match infer_expr_type(recv, ctx) {
                @ir.Named("Rng", _) | @ir.Named("std.rand.Rng", _) => return @ir.I32
                _ => ()
              }
            (Field(Var("std"), "slice"), "new") =>
              if type_args.length() == 1 {
                return @ir.Array(type_args[0])
              } else if args.length() == 2 {
                let et = infer_expr_type(args[1].value, ctx)
                if et != @ir.Infer {
                  return @ir.Array(et)
                }
              }
            (_, "get_cloned") =>
              match infer_expr_type(recv, ctx) {
                @ir.Array(et) | @ir.FixedArray(et, _) => return @ir.Option(et)
                _ => ()
              }
            _ => ()
          }
          match meth {
            "mut_view" | "slice_mut" =>
              match
                array_like_elem(
                  resolve_alias_type(infer_expr_type(recv, ctx), ctx),
                ) {
                Some(e) => @ir.Slice(e)
                None => @ir.Infer
              }
            "slice" =>
              match resolve_alias_type(infer_expr_type(recv, ctx), ctx) {
                @ir.Array(e) => @ir.Array(e)
                @ir.Slice(e) => @ir.Slice(e)
                @ir.FixedArray(e, _) => @ir.FixedArray(e, "")
                @ir.Str => @ir.Str
                other =>
                  match array_like_elem(other) {
                    Some(e) => @ir.Slice(e)
                    None => @ir.Infer
                  }
              }
            "to_owned" | "to_vec" =>
              match
                array_like_elem(
                  resolve_alias_type(infer_expr_type(recv, ctx), ctx),
                ) {
                Some(e) => @ir.Array(e)
                None => @ir.Infer
              }
            "len" | "cap" | "to_u64" | "to_u64_wrapping" | "bit_len" => @ir.U64
            "leading_zeros" | "trailing_zeros" | "count_ones" | "popcount" =>
              if infer_expr_type(recv, ctx) == @ir.U32 {
                @ir.U32
              } else {
                @ir.U64
              }
            "split" | "lines" => @ir.Array(@ir.Str)
            "chars" => @ir.Array(@ir.U32)
            "trim" | "trim_start" | "trim_end" | "replace" | "replace_all" =>
              @ir.Str
            "strip_prefix" | "strip_suffix" => @ir.Option(@ir.Str)
            "to_bits" =>
              if infer_expr_type(recv, ctx) == @ir.F32 {
                @ir.U32
              } else {
                @ir.U64
              }
            "find" | "find_from" | "rfind" => @ir.Option(@ir.U64)
            "pop" | "last" if args.length() == 0 =>
              match resolve_alias_type(infer_expr_type(recv, ctx), ctx) {
                @ir.Array(elem) => @ir.Option(elem)
                _ => @ir.Infer
              }
            "get" | "lookup" if args.length() == 1 =>
              match resolve_alias_type(infer_expr_type(recv, ctx), ctx) {
                @ir.Named("Map", [_, v]) => @ir.Option(v)
                @ir.Array(elem) => elem
                @ir.FixedArray(elem, _) | @ir.Slice(elem) => @ir.Option(elem)
                _ => @ir.Infer
              }
            "str" if args.length() == 1 => @ir.Array(@ir.U8)
            "to_i64" | "to_i64_wrapping" => @ir.I64
            "to_u32" => @ir.U32
            "to_i32" | "to_i16" | "to_i8" => @ir.I32
            "to_u16" => @ir.U16
            "to_u8" | "byte" => @ir.U8
            "to_f64" => @ir.F64
            "to_f32" => @ir.F32
            "to_str" | "to_str_radix" => @ir.Str
            "is_neg" | "is_zero" => @ir.Bool
            "cmp" => @ir.Named("Ordering", [])
            "shl"
            | "shr"
            | "add"
            | "sub"
            | "mul"
            | "div"
            | "rem"
            | "pow"
            | "neg"
            | "abs"
            | "bit_and"
            | "bit_or"
            | "bit_xor"
            | "bit_not"
            | "saturating_sub"
            | "saturating_add"
            | "wrapping_add"
            | "wrapping_sub"
            | "wrapping_mul"
            | "wrapping_neg"
            | "checked_add"
            | "checked_sub"
            | "checked_mul"
            | "checked_div"
            | "checked_rem"
            | "checked_neg"
            | "clone" =>
              match recv {
                @ir.Field(@ir.Var("std"), tname) =>
                  match tname {
                    "u8" => @ir.U8
                    "u16" => @ir.U16
                    "u32" => @ir.U32
                    "u64" => @ir.U64
                    "i8" => @ir.I8
                    "i16" => @ir.I16
                    "i32" => @ir.I32
                    "i64" => @ir.I64
                    _ => infer_expr_type(recv, ctx)
                  }
                _ => infer_expr_type(recv, ctx)
              }
            _ => @ir.Infer
          }
        }
        Var(fn_name) =>
          match ctx.fn_ret_types.get(fn_name) {
            Some(rt) => rt
            None => @ir.Infer
          }
        _ => @ir.Infer
      }
    }
    Index(recv, idx) =>
      match idx {
        Range(_, _, _) => {
          let rt = resolve_alias_type(infer_expr_type(recv, ctx), ctx)
          match array_like_elem(rt) {
            Some(e) => @ir.Slice(e)
            None => rt
          }
        }
        _ =>
          match infer_expr_type(recv, ctx) {
            @ir.Array(elem) | @ir.Slice(elem) | @ir.FixedArray(elem, _) => elem
            @ir.Named("MutArrayView", [elem]) => elem
            _ => @ir.Infer
          }
      }
    ArrayLit(es) => {
      let mut et = @ir.Infer
      for e in es {
        let t = infer_expr_type(e, ctx)
        if t != @ir.Infer {
          et = t
          break
        }
      }
      if et != @ir.Infer {
        @ir.Array(et)
      } else {
        @ir.Infer
      }
    }
    ArrayRepeat(val, _) => {
      let et = infer_expr_type(val, ctx)
      if et != @ir.Infer {
        @ir.FixedArray(et, "")
      } else {
        @ir.Infer
      }
    }
    Closure(params, ret, _) => {
      let ps : Array[@ir.TypeRef] = []
      for p in params {
        ps.push(p.ty)
      }
      @ir.Fn(ps, ret, [], [])
    }
    TryResult(inner) => {
      let errs = error_list_expr(inner, ctx)
      let err_ty = if errs.length() == 1 && ctx.error_types.contains(errs[0]) {
        @ir.Named(errs[0], [])
      } else {
        @ir.Named("Error", [])
      }
      if !expr_can_raise(inner, ctx) {
        match infer_expr_type(inner, ctx) {
          @ir.Option(t) => @ir.Named("Result", [t, @ir.Unit])
          other => @ir.Named("Result", [other, err_ty])
        }
      } else {
        @ir.Named("Result", [infer_expr_type(inner, ctx), err_ty])
      }
    }
    Propagate(inner) =>
      if expr_can_raise(inner, ctx) {
        infer_expr_type(inner, ctx)
      } else {
        match infer_expr_type(inner, ctx) {
          @ir.Option(t) => t
          @ir.Named("Result", [t, _]) => t
          other => other
        }
      }
    BlockExpr(blk) =>
      if blk.stmts.length() > 0 {
        match blk.stmts[blk.stmts.length() - 1] {
          ExprStmt(last) => infer_expr_type(last, ctx)
          _ => @ir.Infer
        }
      } else {
        @ir.Infer
      }
    TryCatch(blk, arms) => {
      let inner_ty = if blk.stmts.length() > 0 {
        match blk.stmts[blk.stmts.length() - 1] {
          ExprStmt(last) => infer_expr_type(last, ctx)
          _ => @ir.Infer
        }
      } else {
        @ir.Infer
      }
      if arms.length() == 0 {
        @ir.Named("Result", [inner_ty, @ir.Named("Error", [])])
      } else if arms.length() == 1 && blk.stmts.length() == 1 {
        let arm_uses_err = match arms[0].pat {
          Some(@ir.PatIdent(ename, _)) =>
            if starts_with_upper(ename) {
              ename != "NotFound"
            } else {
              expr_uses_var(arms[0].body, ename)
            }
          Some(@ir.PatVariant(_, vname, _, _, _)) => vname != "NotFound"
          _ => false
        }
        if !arm_uses_err {
          match (blk.stmts[0], inner_ty) {
            (ExprStmt(last), @ir.Option(elem_ty)) =>
              if !expr_can_raise(last, ctx) {
                elem_ty
              } else if is_option_expr(arms[0].body, ctx) ||
                infer_expr_type(arms[0].body, ctx) == @ir.Never {
                inner_ty
              } else {
                elem_ty
              }
            _ => inner_ty
          }
        } else {
          inner_ty
        }
      } else {
        inner_ty
      }
    }
    Match(scrut, arms) => {
      let scrut_ty = infer_expr_type(scrut, ctx)
      for arm in arms {
        let undo : Array[(String, @ir.TypeRef?)] = []
        bind_pat_var_types_scoped(arm.pat, scrut_ty, ctx, undo)
        let at = infer_expr_type(arm.body, ctx)
        restore_var_scope(ctx.var_types, undo)
        if at != @ir.Infer && at != @ir.Unit && at != @ir.Never {
          return at
        }
      }
      @ir.Infer
    }
    If(_, tb, eb_opt) =>
      match eb_opt {
        None => @ir.Unit
        Some(eb) => {
          let tt = if tb.stmts.length() > 0 {
            match tb.stmts[tb.stmts.length() - 1] {
              ExprStmt(last) => infer_expr_type(last, ctx)
              _ => @ir.Infer
            }
          } else {
            @ir.Infer
          }
          if tt != @ir.Infer {
            tt
          } else {
            infer_expr_type(eb, ctx)
          }
        }
      }
    TupleExpr(es) => {
      let out : Array[@ir.TypeRef] = []
      for x in es {
        out.push(infer_expr_type(x, ctx))
      }
      @ir.Tuple(out)
    }
    _ => @ir.Infer
  }
}

///|
fn needs_operand_parens(e : @ir.Expr) -> Bool {
  match e {
    If(_)
    | IfLet(_)
    | Match(_)
    | TryCatch(_)
    | BlockExpr(_)
    | WhileExpr(_)
    | ForExpr(_, _, _, _, _)
    | LoopExpr(_)
    | WithContext(_)
    | Closure(_) => true
    _ => false
  }
}

///|
fn emit_operand_expr(
  buf : StringBuilder,
  e : @ir.Expr,
  indent : Int32,
  ctx : EmitCtx,
) -> Unit {
  match e {
    WhileExpr(_) | ForExpr(_, _, _, _, _) | LoopExpr(_) => {
      buf.write_string("{ ")
      emit_expr(buf, e, indent, ctx)
      buf.write_string(" }")
    }
    _ =>
      if needs_operand_parens(e) {
        buf.write_char('(')
        emit_expr(buf, e, indent, ctx)
        buf.write_char(')')
      } else {
        emit_expr(buf, e, indent, ctx)
      }
  }
}

///|
fn emit_expr_with_hint_impl(
  buf : StringBuilder,
  e : @ir.Expr,
  hint : @ir.TypeRef,
  indent : Int32,
  ctx : EmitCtx,
  as_operand : Bool,
) -> Unit {
  if hint == @ir.Infer {
    if as_operand {
      emit_operand_expr(buf, e, indent, ctx)
    } else {
      emit_expr(buf, e, indent, ctx)
    }
    return
  }
  match e {
    IntLit(s) => buf.write_string(emit_typed_int_lit(s, hint))
    CharLit(s) =>
      match char_lit_to_int_str(s) {
        Some(num) => buf.write_string(emit_typed_int_lit(num, hint))
        None => emit_expr(buf, e, indent, ctx)
      }
    Unary("-", IntLit(s)) => {
      buf.write_char('-')
      buf.write_string(emit_typed_int_lit(s, hint))
    }
    ArrayRepeat(val, len) => {
      let elem_hint = match hint {
        @ir.FixedArray(e, _) | @ir.Array(e) | @ir.Slice(e) => e
        @ir.Named("MutArrayView", [e]) => e
        _ => @ir.Infer
      }
      buf.write_string("FixedArray::make((")
      emit_expr(buf, len, indent, ctx)
      buf.write_string(").to_int(), ")
      if elem_hint != @ir.Infer {
        emit_expr_with_hint(buf, val, elem_hint, indent, ctx, false)
      } else {
        emit_expr(buf, val, indent, ctx)
      }
      buf.write_char(')')
    }
    ArrayLit(es) =>
      match hint {
        @ir.Slice(elem) | @ir.Named("MutArrayView", [elem]) =>
          if es.length() == 0 {
            buf.write_string("(([] : Array[")
            buf.write_string(emit_type_with_imports(elem, ctx.pkg_imports))
            buf.write_string("]).mut_view())")
          } else {
            let annot = match elem {
              @ir.U8 | @ir.U16 | @ir.I8 | @ir.I16 => true
              _ => false
            }
            if annot {
              buf.write_char('(')
            }
            buf.write_char('[')
            for i = 0; i < es.length(); i = i + 1 {
              if i > 0 {
                buf.write_string(", ")
              }
              emit_expr_with_hint(buf, es[i], elem, indent, ctx, false)
            }
            buf.write_char(']')
            if annot {
              buf.write_string(" : Array[")
              buf.write_string(emit_type_with_imports(elem, ctx.pkg_imports))
              buf.write_string("])")
            }
            buf.write_string(".mut_view()")
          }
        @ir.FixedArray(elem, _) => {
          buf.write_char('[')
          for i = 0; i < es.length(); i = i + 1 {
            if i > 0 {
              buf.write_string(", ")
            }
            emit_expr_with_hint(buf, es[i], elem, indent, ctx, false)
          }
          buf.write_char(']')
        }
        @ir.Array(elem) => {
          let annot = match elem {
            @ir.U8 | @ir.U16 | @ir.I8 | @ir.I16 => true
            _ => false
          }
          if annot {
            buf.write_char('(')
          }
          buf.write_char('[')
          for i = 0; i < es.length(); i = i + 1 {
            if i > 0 {
              buf.write_string(", ")
            }
            emit_expr_with_hint(buf, es[i], elem, indent, ctx, false)
          }
          buf.write_char(']')
          if annot {
            buf.write_string(" : Array[")
            buf.write_string(emit_type_with_imports(elem, ctx.pkg_imports))
            buf.write_string("])")
          }
        }
        _ => emit_expr(buf, e, indent, ctx)
      }
    Binary(op, lhs, rhs) =>
      if op == "<<" || op == ">>" {
        buf.write_char('(')
        emit_expr_with_hint(buf, lhs, hint, indent, ctx, true)
        buf.write_char(' ')
        buf.write_string(op)
        buf.write_char(' ')
        buf.write_string("@runtime.to_i32(")
        emit_expr(buf, rhs, indent, ctx)
        buf.write_char(')')
        buf.write_char(')')
      } else if op == "+" ||
        op == "-" ||
        op == "*" ||
        op == "/" ||
        op == "%" ||
        op == "&" ||
        op == "|" ||
        op == "^" {
        let lt = infer_expr_type(lhs, ctx)
        let rt = infer_expr_type(rhs, ctx)
        let lhint = if rt != @ir.Infer && lt == @ir.Infer { rt } else { hint }
        let rhint = if lt != @ir.Infer && rt == @ir.Infer { lt } else { hint }
        buf.write_char('(')
        emit_expr_with_hint(buf, lhs, lhint, indent, ctx, true)
        buf.write_char(' ')
        buf.write_string(op)
        buf.write_char(' ')
        emit_expr_with_hint(buf, rhs, rhint, indent, ctx, true)
        buf.write_char(')')
      } else if as_operand {
        emit_operand_expr(buf, e, indent, ctx)
      } else {
        emit_expr(buf, e, indent, ctx)
      }
    BlockExpr(blk) => {
      if as_operand {
        buf.write_char('(')
      }
      buf.write_string("{\n")
      emit_block_stmts_with_hint(buf, blk, hint, indent + 1, ctx)
      emit_indent(buf, indent)
      buf.write_char('}')
      if as_operand {
        buf.write_char(')')
      }
    }
    _ => ()
  }
  match e {
    IntLit(_)
    | CharLit(_)
    | Unary("-", IntLit(_))
    | ArrayRepeat(_, _)
    | ArrayLit(_)
    | BlockExpr(_)
    | Binary(_, _, _) => return
    _ => ()
  }
  if (match hint {
      @ir.Slice(_) | @ir.Named("MutArrayView", _) => true
      _ => false
    }) &&
    (match e {
      @ir.If(_, _, _) => false
      @ir.Match(_, _) => false
      @ir.Raise(_)
      | @ir.Propagate(_)
      | @ir.ReturnExpr(_)
      | @ir.BreakExpr(_, _)
      | @ir.ContinueExpr(_)
      | @ir.Resume(_) => false
      _ => true
    }) {
    match hint {
      @ir.Slice(elem) if elem == @ir.U8 => {
        buf.write_string("@runtime.to_byte_view(")
        emit_expr(buf, e, indent, ctx)
        buf.write_char(')')
        return
      }
      @ir.Named("MutArrayView", [@ir.U8]) => {
        buf.write_string("@runtime.to_byte_view(")
        emit_expr(buf, e, indent, ctx)
        buf.write_char(')')
        return
      }
      _ => ()
    }
    let vt = infer_expr_type(e, ctx)
    match vt {
      @ir.Array(_) | @ir.FixedArray(_, _) => {
        emit_expr(buf, e, indent, ctx)
        buf.write_string(".mut_view()")
        return
      }
      @ir.Str => {
        buf.write_string("@runtime.to_byte_array(")
        emit_expr(buf, e, indent, ctx)
        buf.write_string(").mut_view()")
        return
      }
      _ => ()
    }
  }
  match e {
    If(cond, tb, eb_opt) => {
      if as_operand {
        buf.write_char('(')
      }
      buf.write_string("if ")
      emit_operand_expr(buf, cond, indent, ctx)
      buf.write_string(" {\n")
      match eb_opt {
        None => emit_unit_block_stmts(buf, tb, indent + 1, ctx)
        Some(_) => emit_block_stmts_with_hint(buf, tb, hint, indent + 1, ctx)
      }
      emit_indent(buf, indent)
      buf.write_char('}')
      match eb_opt {
        Some(eb) => {
          buf.write_string(" else ")
          emit_expr_with_hint(buf, eb, hint, indent, ctx, false)
        }
        None => ()
      }
      if as_operand {
        buf.write_char(')')
      }
    }
    Match(scrut, arms) => {
      let scrut_ty = infer_expr_type(scrut, ctx)
      let prev_pat_hint = ctx.pat_enum_hint.val
      let ph = enum_hint_from_type(scrut_ty, ctx)
      buf.write_string("match ")
      emit_operand_expr(buf, scrut, indent, ctx)
      buf.write_string(" {\n")
      for arm in arms {
        emit_indent(buf, indent + 1)
        ctx.pat_enum_hint.val = ph
        emit_pattern(buf, arm.pat, ctx)
        ctx.pat_enum_hint.val = prev_pat_hint
        let arm_undo : Array[(String, @ir.TypeRef?)] = []
        bind_pat_var_types_scoped(arm.pat, scrut_ty, ctx, arm_undo)
        match arm.guard_expr {
          Some(g) => {
            buf.write_string(" if ")
            emit_expr(buf, g, indent + 1, ctx)
          }
          None => ()
        }
        buf.write_string(" => ")
        emit_expr_with_hint(buf, arm.body, hint, indent + 1, ctx, false)
        restore_var_scope(ctx.var_types, arm_undo)
        buf.write_char('\n')
      }
      emit_indent(buf, indent)
      buf.write_char('}')
      ctx.pat_enum_hint.val = prev_pat_hint
    }
    _ =>
      if as_operand {
        emit_operand_expr(buf, e, indent, ctx)
      } else {
        emit_expr(buf, e, indent, ctx)
      }
  }
}

///|
fn emit_expr_with_hint(
  buf : StringBuilder,
  e : @ir.Expr,
  hint : @ir.TypeRef,
  indent : Int32,
  ctx : EmitCtx,
  as_operand : Bool,
) -> Unit {
  let prev = ctx.expr_enum_hint.val
  let en = enum_hint_from_type(hint, ctx)
  if en.length() > 0 {
    ctx.expr_enum_hint.val = en
  }
  emit_expr_with_hint_impl(buf, e, hint, indent, ctx, as_operand)
  ctx.expr_enum_hint.val = prev
}

///|
fn str_slice(s : String, start : Int32, end : Int32) -> String {
  s.clamped_view(start~, end~).to_owned()
}

///|
fn emit_int_lit(s : String) -> String {
  if s.has_suffix("u64") {
    return str_slice(s, 0, s.length() - 3) + "UL"
  }
  if s.has_suffix("i64") {
    return str_slice(s, 0, s.length() - 3) + "L"
  }
  if s.has_suffix("u32") {
    return str_slice(s, 0, s.length() - 3) + "U"
  }
  if s.has_suffix("i32") || s.has_suffix("u16") || s.has_suffix("i16") {
    return str_slice(s, 0, s.length() - 3)
  }
  if s.has_suffix("u8") {
    return "(" + str_slice(s, 0, s.length() - 2) + " : Byte)"
  }
  if s.has_suffix("i8") {
    return str_slice(s, 0, s.length() - 2)
  }
  s
}

///|
fn emit_float_lit(s : String) -> String {
  let mut core = s
  let mut is_f32 = false
  if core.has_suffix("f64") {
    core = str_slice(core, 0, core.length() - 3)
  } else if core.has_suffix("f32") {
    core = str_slice(core, 0, core.length() - 3)
    is_f32 = true
  }
  let has_dot = core.contains(".")
  let mut exp_idx = -1
  let chars = core.to_array()
  for i = 0; i < chars.length(); i = i + 1 {
    if chars[i] == 'e' || chars[i] == 'E' {
      exp_idx = i
      break
    }
  }
  let normalized = if !has_dot && exp_idx > 0 {
    str_slice(core, 0, exp_idx) + ".0" + str_slice(core, exp_idx, core.length())
  } else if !has_dot {
    core + ".0"
  } else {
    core
  }
  if is_f32 {
    "Float::from_double(" + normalized + ")"
  } else {
    normalized
  }
}

///|
fn escape_diag_str(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    match ch {
      '\\' => buf.write_string("\\\\")
      '"' => buf.write_string("\\\"")
      '\n' => buf.write_string("\\n")
      '\r' => buf.write_string("\\r")
      '\t' => buf.write_string("\\t")
      _ => buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
fn unwrap_ref_var(e : @ir.Expr) -> String? {
  match e {
    Var(name) => Some(name)
    Unary(op, inner) =>
      if op == "mut" || op == "&mut" || op == "&" {
        unwrap_ref_var(inner)
      } else {
        None
      }
    _ => None
  }
}

///|
fn unwrap_ref_lvalue(e : @ir.Expr) -> @ir.Expr? {
  match e {
    Var(_) | Field(_, _) | Index(_, _) => Some(e)
    Unary(op, inner) =>
      if op == "mut" || op == "&mut" || op == "&" {
        unwrap_ref_lvalue(inner)
      } else {
        None
      }
    _ => None
  }
}

///|
fn expr_uses_var(e : @ir.Expr, name : String) -> Bool {
  match e {
    Var(v) => v == name
    Call(callee, _, args) => {
      if expr_uses_var(callee, name) {
        return true
      }
      for a in args {
        if expr_uses_var(a.value, name) {
          return true
        }
      }
      false
    }
    Unary(_, inner)
    | Field(inner, _)
    | Cast(inner, _)
    | IsPattern(inner, _)
    | TryResult(inner)
    | Raise(inner)
    | Propagate(inner)
    | Assert(inner)
    | Perform(inner) => expr_uses_var(inner, name)
    Binary(_, a, b) | Index(a, b) | ArrayRepeat(a, b) =>
      expr_uses_var(a, name) || expr_uses_var(b, name)
    TupleExpr(es) | ArrayLit(es) => {
      for x in es {
        if expr_uses_var(x, name) {
          return true
        }
      }
      false
    }
    StringInterp(parts) => {
      for p in parts {
        match p {
          InterpExpr(x) => if expr_uses_var(x, name) { return true }
          InterpLit(_) => ()
        }
      }
      false
    }
    ListComp(body, _, iter, g) =>
      expr_uses_var(body, name) ||
      expr_uses_var(iter, name) ||
      (match g {
        Some(x) => expr_uses_var(x, name)
        None => false
      })
    StructLit(_, fields, spread) => {
      for f in fields {
        match f.1 {
          Some(v) => if expr_uses_var(v, name) { return true }
          None => if f.0 == name { return true }
        }
      }
      match spread {
        Some(s) => expr_uses_var(s, name)
        None => false
      }
    }
    BlockExpr(blk) | LoopExpr(_, blk) | WithContext(_, blk) =>
      block_uses_var(blk, name)
    If(c, tb, eb) | IfLet(_, c, tb, eb) =>
      expr_uses_var(c, name) ||
      block_uses_var(tb, name) ||
      (match eb {
        Some(x) => expr_uses_var(x, name)
        None => false
      })
    Match(scrut, arms) => {
      if expr_uses_var(scrut, name) {
        return true
      }
      for arm in arms {
        match arm.guard_expr {
          Some(g) => if expr_uses_var(g, name) { return true }
          None => ()
        }
        if expr_uses_var(arm.body, name) {
          return true
        }
      }
      false
    }
    TryCatch(blk, arms) => {
      if block_uses_var(blk, name) {
        return true
      }
      for arm in arms {
        if expr_uses_var(arm.body, name) {
          return true
        }
      }
      false
    }
    Closure(_, _, body) => expr_uses_var(body, name)
    WhileExpr(_, c, blk) => expr_uses_var(c, name) || block_uses_var(blk, name)
    ForExpr(_, _, c, blk, eb) =>
      expr_uses_var(c, name) ||
      block_uses_var(blk, name) ||
      (match eb {
        Some(b) => block_uses_var(b, name)
        None => false
      })
    Range(s, e, _) =>
      (match s {
        Some(x) => expr_uses_var(x, name)
        None => false
      }) ||
      (match e {
        Some(x) => expr_uses_var(x, name)
        None => false
      })
    Resume(e_opt) | ReturnExpr(e_opt) | BreakExpr(_, e_opt) =>
      match e_opt {
        Some(x) => expr_uses_var(x, name)
        None => false
      }
    _ => false
  }
}

///|
fn stmt_uses_var(stmt : @ir.Stmt, name : String) -> Bool {
  match stmt {
    Assign(_, lhs, rhs) => expr_uses_var(lhs, name) || expr_uses_var(rhs, name)
    Let(_, _, _, init_opt, else_opt) =>
      (match init_opt {
        Some(e) => expr_uses_var(e, name)
        None => false
      }) ||
      (match else_opt {
        Some(b) => block_uses_var(b, name)
        None => false
      })
    TryFinally(_, body, defers) => {
      if block_uses_var(body, name) {
        return true
      }
      for d in defers {
        if expr_uses_var(d, name) {
          return true
        }
      }
      false
    }
    Return(e_opt) | Break(_, e_opt) =>
      match e_opt {
        Some(e) => expr_uses_var(e, name)
        None => false
      }
    Continue(_) => false
    While(_, c, b) | WhileLet(_, _, c, b) | For(_, _, c, b) =>
      expr_uses_var(c, name) || block_uses_var(b, name)
    Loop(_, b) => block_uses_var(b, name)
    ExprStmt(e) => expr_uses_var(e, name)
  }
}

///|
fn expr_uses_root_js(e : @ir.Expr) -> Bool {
  match e {
    Field(Var("js"), sub) =>
      sub != "ast" &&
      sub != "parse" &&
      sub != "num" &&
      sub != "big" &&
      sub != "date" &&
      sub != "json" &&
      sub != "regexp"
    Call(callee, _, args) => {
      if expr_uses_root_js(callee) {
        return true
      }
      for a in args {
        if expr_uses_root_js(a.value) {
          return true
        }
      }
      false
    }
    Unary(_, inner)
    | Field(inner, _)
    | Cast(inner, _)
    | IsPattern(inner, _)
    | TryResult(inner)
    | Raise(inner)
    | Propagate(inner)
    | Assert(inner)
    | Perform(inner) => expr_uses_root_js(inner)
    Binary(_, a, b) | Index(a, b) | ArrayRepeat(a, b) =>
      expr_uses_root_js(a) || expr_uses_root_js(b)
    TupleExpr(es) | ArrayLit(es) => {
      for x in es {
        if expr_uses_root_js(x) {
          return true
        }
      }
      false
    }
    BlockExpr(blk) | LoopExpr(_, blk) | WithContext(_, blk) =>
      block_uses_root_js(blk)
    If(c, tb, eb) | IfLet(_, c, tb, eb) =>
      expr_uses_root_js(c) ||
      block_uses_root_js(tb) ||
      (match eb {
        Some(x) => expr_uses_root_js(x)
        None => false
      })
    Match(scrut, arms) => {
      if expr_uses_root_js(scrut) {
        return true
      }
      for arm in arms {
        if expr_uses_root_js(arm.body) {
          return true
        }
      }
      false
    }
    TryCatch(blk, arms) => {
      if block_uses_root_js(blk) {
        return true
      }
      for arm in arms {
        if expr_uses_root_js(arm.body) {
          return true
        }
      }
      false
    }
    Closure(_, _, body) => expr_uses_root_js(body)
    WhileExpr(_, c, blk) => expr_uses_root_js(c) || block_uses_root_js(blk)
    ForExpr(_, _, c, blk, eb) =>
      expr_uses_root_js(c) ||
      block_uses_root_js(blk) ||
      (match eb {
        Some(b) => block_uses_root_js(b)
        None => false
      })
    _ => false
  }
}

///|
fn block_uses_root_js(blk : @ir.Block) -> Bool {
  for stmt in blk.stmts {
    let hit = match stmt {
      Assign(_, lhs, rhs) => expr_uses_root_js(lhs) || expr_uses_root_js(rhs)
      Let(_, _, _, init_opt, else_opt) =>
        (match init_opt {
          Some(e) => expr_uses_root_js(e)
          None => false
        }) ||
        (match else_opt {
          Some(b) => block_uses_root_js(b)
          None => false
        })
      TryFinally(_, body, defers) => {
        let mut dhit = block_uses_root_js(body)
        for d in defers {
          if expr_uses_root_js(d) {
            dhit = true
          }
        }
        dhit
      }
      Return(e_opt) | Break(_, e_opt) =>
        match e_opt {
          Some(e) => expr_uses_root_js(e)
          None => false
        }
      Continue(_) => false
      While(_, c, b) | WhileLet(_, _, c, b) | For(_, _, c, b) =>
        expr_uses_root_js(c) || block_uses_root_js(b)
      Loop(_, b) => block_uses_root_js(b)
      ExprStmt(e) => expr_uses_root_js(e)
    }
    if hit {
      return true
    }
  }
  false
}

///|
fn block_uses_var(blk : @ir.Block, name : String) -> Bool {
  for stmt in blk.stmts {
    if stmt_uses_var(stmt, name) {
      return true
    }
  }
  false
}

///|
fn expr_directly_mutates_var(
  e : @ir.Expr,
  name : String,
  ctx : EmitCtx,
) -> Bool {
  match e {
    Call(callee, _, args) => {
      // Check std.text.push_* mutations
      match ir_expr_chain_parts(callee) {
        Some(parts) => {
          let dotted = join_dot(parts)
          if (
              dotted == "std.text.push_u64" ||
              dotted == "std.text.push_i64" ||
              dotted == "std.text.push_scalar" ||
              dotted == "std.text.push_f64_shortest_compact" ||
              dotted == "std.mem.take" ||
              dotted == "std.mem.replace" ||
              dotted == "std.mem.swap"
            ) &&
            args.length() >= 1 {
            match unwrap_ref_var(args[0].value) {
              Some(v) => if v == name { return true }
              None => ()
            }
            if dotted == "std.mem.swap" && args.length() >= 2 {
              match unwrap_ref_var(args[1].value) {
                Some(v) => if v == name { return true }
                None => ()
              }
            }
          }
        }
        None => ()
      }
      // Check String.push(x) and String.push_scalar(x)
      match callee {
        Field(Var(v), "push") | Field(Var(v), "push_scalar") =>
          if v == name && lookup_var_type(ctx, v) == Some(@ir.Str) {
            return true
          }
        _ => ()
      }
      if expr_directly_mutates_var(callee, name, ctx) {
        return true
      }
      let ref_flags : Array[Bool]? = match callee {
        Var(fn_name) => ctx.fn_ref_params.get(fn_name)
        _ => None
      }
      for i = 0; i < args.length(); i = i + 1 {
        match ref_flags {
          Some(flags) =>
            if i < flags.length() && flags[i] {
              match unwrap_ref_var(args[i].value) {
                Some(v) => if v == name { return true }
                None => ()
              }
            }
          None => ()
        }
        if expr_directly_mutates_var(args[i].value, name, ctx) {
          return true
        }
      }
      false
    }
    Unary(_, inner)
    | Field(inner, _)
    | Cast(inner, _)
    | IsPattern(inner, _)
    | TryResult(inner)
    | Raise(inner)
    | Propagate(inner)
    | Assert(inner)
    | Perform(inner) => expr_directly_mutates_var(inner, name, ctx)
    Binary(_, a, b) | Index(a, b) | ArrayRepeat(a, b) =>
      expr_directly_mutates_var(a, name, ctx) ||
      expr_directly_mutates_var(b, name, ctx)
    TupleExpr(es) | ArrayLit(es) => {
      for x in es {
        if expr_directly_mutates_var(x, name, ctx) {
          return true
        }
      }
      false
    }
    ListComp(body, _, iter, g) =>
      expr_directly_mutates_var(body, name, ctx) ||
      expr_directly_mutates_var(iter, name, ctx) ||
      (match g {
        Some(x) => expr_directly_mutates_var(x, name, ctx)
        None => false
      })
    StructLit(_, fields, spread) => {
      for f in fields {
        match f.1 {
          Some(v) => if expr_directly_mutates_var(v, name, ctx) { return true }
          None => ()
        }
      }
      match spread {
        Some(s) => expr_directly_mutates_var(s, name, ctx)
        None => false
      }
    }
    BlockExpr(blk) | LoopExpr(_, blk) | WithContext(_, blk) =>
      block_directly_mutates_var(blk, name, ctx)
    If(c, tb, eb) | IfLet(_, c, tb, eb) =>
      expr_directly_mutates_var(c, name, ctx) ||
      block_directly_mutates_var(tb, name, ctx) ||
      (match eb {
        Some(x) => expr_directly_mutates_var(x, name, ctx)
        None => false
      })
    Match(scrut, arms) => {
      if expr_directly_mutates_var(scrut, name, ctx) {
        return true
      }
      for arm in arms {
        match arm.guard_expr {
          Some(g) => if expr_directly_mutates_var(g, name, ctx) { return true }
          None => ()
        }
        if expr_directly_mutates_var(arm.body, name, ctx) {
          return true
        }
      }
      false
    }
    TryCatch(blk, arms) => {
      if block_directly_mutates_var(blk, name, ctx) {
        return true
      }
      for arm in arms {
        if expr_directly_mutates_var(arm.body, name, ctx) {
          return true
        }
      }
      false
    }
    Closure(_, _, body) => expr_directly_mutates_var(body, name, ctx)
    WhileExpr(_, c, blk) =>
      expr_directly_mutates_var(c, name, ctx) ||
      block_directly_mutates_var(blk, name, ctx)
    ForExpr(_, _, c, blk, eb) =>
      expr_directly_mutates_var(c, name, ctx) ||
      block_directly_mutates_var(blk, name, ctx) ||
      (match eb {
        Some(b) => block_directly_mutates_var(b, name, ctx)
        None => false
      })
    Range(s, e, _) =>
      (match s {
        Some(x) => expr_directly_mutates_var(x, name, ctx)
        None => false
      }) ||
      (match e {
        Some(x) => expr_directly_mutates_var(x, name, ctx)
        None => false
      })
    Resume(e_opt) | ReturnExpr(e_opt) | BreakExpr(_, e_opt) =>
      match e_opt {
        Some(x) => expr_directly_mutates_var(x, name, ctx)
        None => false
      }
    _ => false
  }
}

///|
fn lvalue_root_var(e : @ir.Expr) -> String? {
  match e {
    Var(v) => Some(v)
    Field(inner, _) | Index(inner, _) => lvalue_root_var(inner)
    Unary(op, inner) if op == "*" || op == "&" || op == "&mut" =>
      lvalue_root_var(inner)
    _ => None
  }
}

///|
fn block_mutates_field_root(blk : @ir.Block, name : String) -> Bool {
  for stmt in blk.stmts {
    if stmt_mutates_field_root(stmt, name) {
      return true
    }
  }
  false
}

///|
fn stmt_mutates_field_root(stmt : @ir.Stmt, name : String) -> Bool {
  match stmt {
    Assign(_, lhs, rhs) =>
      (match lhs {
        Field(_, _) => lvalue_root_var(lhs) == Some(name)
        _ => false
      }) ||
      expr_mutates_field_root(lhs, name) ||
      expr_mutates_field_root(rhs, name)
    Let(_, _, _, init_opt, else_opt) =>
      (match init_opt {
        Some(e) => expr_mutates_field_root(e, name)
        None => false
      }) ||
      (match else_opt {
        Some(b) => block_mutates_field_root(b, name)
        None => false
      })
    TryFinally(_, body, defers) => {
      if block_mutates_field_root(body, name) {
        return true
      }
      for d in defers {
        if expr_mutates_field_root(d, name) {
          return true
        }
      }
      false
    }
    Return(e_opt) | Break(_, e_opt) =>
      match e_opt {
        Some(e) => expr_mutates_field_root(e, name)
        None => false
      }
    Continue(_) => false
    While(_, c, b) | WhileLet(_, _, c, b) | For(_, _, c, b) =>
      expr_mutates_field_root(c, name) || block_mutates_field_root(b, name)
    Loop(_, b) => block_mutates_field_root(b, name)
    ExprStmt(e) => expr_mutates_field_root(e, name)
  }
}

///|
fn expr_mutates_field_root(e : @ir.Expr, name : String) -> Bool {
  match e {
    @ir.BlockExpr(b) | @ir.LoopExpr(_, b) => block_mutates_field_root(b, name)
    @ir.If(c, tb, eb) | @ir.IfLet(_, c, tb, eb) =>
      expr_mutates_field_root(c, name) ||
      block_mutates_field_root(tb, name) ||
      (match eb {
        Some(x) => expr_mutates_field_root(x, name)
        None => false
      })
    @ir.Match(s, arms) => {
      if expr_mutates_field_root(s, name) {
        return true
      }
      for arm in arms {
        match arm.guard_expr {
          Some(g) => if expr_mutates_field_root(g, name) { return true }
          None => ()
        }
        if expr_mutates_field_root(arm.body, name) {
          return true
        }
      }
      false
    }
    @ir.TryCatch(b, arms) => {
      if block_mutates_field_root(b, name) {
        return true
      }
      for arm in arms {
        if expr_mutates_field_root(arm.body, name) {
          return true
        }
      }
      false
    }
    @ir.Closure(_, _, body) => expr_mutates_field_root(body, name)
    @ir.WithContext(es, b) => {
      for x in es {
        if expr_mutates_field_root(x, name) {
          return true
        }
      }
      block_mutates_field_root(b, name)
    }
    @ir.WhileExpr(_, c, b) =>
      expr_mutates_field_root(c, name) || block_mutates_field_root(b, name)
    @ir.ForExpr(_, _, c, b, eb) =>
      expr_mutates_field_root(c, name) ||
      block_mutates_field_root(b, name) ||
      (match eb {
        Some(blk) => block_mutates_field_root(blk, name)
        None => false
      })
    @ir.Binary(_, a, b) | @ir.Index(a, b) | @ir.ArrayRepeat(a, b) =>
      expr_mutates_field_root(a, name) || expr_mutates_field_root(b, name)
    @ir.Call(callee, _, args) => {
      if expr_mutates_field_root(callee, name) {
        return true
      }
      for a in args {
        if expr_mutates_field_root(a.value, name) {
          return true
        }
      }
      false
    }
    @ir.TupleExpr(es) | @ir.ArrayLit(es) =>
      es.iter().any(fn(x) { expr_mutates_field_root(x, name) })
    @ir.Unary(_, x)
    | @ir.Cast(x, _)
    | @ir.IsPattern(x, _)
    | @ir.TryResult(x)
    | @ir.Raise(x)
    | @ir.Propagate(x)
    | @ir.Assert(x)
    | @ir.Perform(x) => expr_mutates_field_root(x, name)
    @ir.Field(x, _) => expr_mutates_field_root(x, name)
    @ir.ReturnExpr(Some(x)) | @ir.BreakExpr(_, Some(x)) | @ir.Resume(Some(x)) =>
      expr_mutates_field_root(x, name)
    @ir.Range(s, e, _) =>
      (match s {
        Some(x) => expr_mutates_field_root(x, name)
        None => false
      }) ||
      (match e {
        Some(x) => expr_mutates_field_root(x, name)
        None => false
      })
    _ => false
  }
}

///|
fn stmt_directly_mutates_var(
  stmt : @ir.Stmt,
  name : String,
  ctx : EmitCtx,
) -> Bool {
  match stmt {
    Assign(op, lhs, rhs) =>
      (match lhs {
        Var(v) => v == name
        _ if op == "=" =>
          match unwrap_tuple_field_chain(lhs) {
            Some((@ir.Var(v), indices)) =>
              v == name &&
              resolve_tuple_elem_type(
                infer_expr_type(@ir.Var(v), ctx),
                indices,
                ctx,
              )
              is Some(_)
            _ => false
          }
        _ => false
      }) ||
      expr_directly_mutates_var(lhs, name, ctx) ||
      expr_directly_mutates_var(rhs, name, ctx)
    Let(_, _, _, init_opt, else_opt) =>
      (match init_opt {
        Some(e) => expr_directly_mutates_var(e, name, ctx)
        None => false
      }) ||
      (match else_opt {
        Some(b) => block_directly_mutates_var(b, name, ctx)
        None => false
      })
    TryFinally(_, body, defers) => {
      if block_directly_mutates_var(body, name, ctx) {
        return true
      }
      for d in defers {
        if expr_directly_mutates_var(d, name, ctx) {
          return true
        }
      }
      false
    }
    Return(e_opt) | Break(_, e_opt) =>
      match e_opt {
        Some(e) => expr_directly_mutates_var(e, name, ctx)
        None => false
      }
    Continue(_) => false
    While(_, c, b) | WhileLet(_, _, c, b) | For(_, _, c, b) =>
      expr_directly_mutates_var(c, name, ctx) ||
      block_directly_mutates_var(b, name, ctx)
    Loop(_, b) => block_directly_mutates_var(b, name, ctx)
    ExprStmt(e) => expr_directly_mutates_var(e, name, ctx)
  }
}

///|
fn block_directly_mutates_var(
  blk : @ir.Block,
  name : String,
  ctx : EmitCtx,
) -> Bool {
  for stmt in blk.stmts {
    if stmt_directly_mutates_var(stmt, name, ctx) {
      return true
    }
  }
  false
}

///|
fn infer_loop_var_type_expr(
  e : @ir.Expr,
  vname : String,
  ctx : EmitCtx,
) -> @ir.TypeRef {
  match e {
    Binary(op, a, b) => {
      // A typed operand fixes the binary expression type, so a loop
      // variable mentioned on the untyped side has that type too
      // (e.g. `stripe * 16 + lane * 4` with `stripe: u64`).
      let ta0 = infer_expr_type(a, ctx)
      let tb0 = infer_expr_type(b, ctx)
      match ta0 {
        U64 | I64 | U32 =>
          if expr_mentions_var(b, vname) {
            return ta0
          }
        _ => ()
      }
      match tb0 {
        U64 | I64 | U32 =>
          if expr_mentions_var(a, vname) {
            return tb0
          }
        _ => ()
      }
      match a {
        Var(v) =>
          if v == vname {
            let t = infer_expr_type(b, ctx)
            match t {
              U64 | I64 | U32 => return t
              _ => ()
            }
          }
        Binary("<<", Var(v), _) | Binary(">>", Var(v), _) if op != "<<" &&
          op != ">>" =>
          if v == vname {
            let t = infer_expr_type(b, ctx)
            match t {
              U64 | I64 | U32 => return t
              _ => ()
            }
          }
        _ => ()
      }
      match b {
        Var(v) =>
          if v == vname {
            let t = infer_expr_type(a, ctx)
            match t {
              U64 | I64 | U32 => return t
              _ => ()
            }
          }
        Binary("<<", Var(v), _) | Binary(">>", Var(v), _) if op != "<<" &&
          op != ">>" =>
          if v == vname {
            let t = infer_expr_type(a, ctx)
            match t {
              U64 | I64 | U32 => return t
              _ => ()
            }
          }
        _ => ()
      }
      let ta = infer_loop_var_type_expr(a, vname, ctx)
      if ta != @ir.Infer {
        ta
      } else {
        infer_loop_var_type_expr(b, vname, ctx)
      }
    }
    Index(a, b) => {
      // Blood slice indices and ranges are `u64`, so a loop variable used as
      // a slice bound has the `UInt64` type.
      match b {
        @ir.Range(lo, hi, _) => {
          let mut hit = false
          match lo {
            Some(x) =>
              if expr_mentions_var(x, vname) {
                hit = true
              }
            None => ()
          }
          match hi {
            Some(x) =>
              if expr_mentions_var(x, vname) {
                hit = true
              }
            None => ()
          }
          if hit {
            return @ir.U64
          }
        }
        _ => ()
      }
      let ta = infer_loop_var_type_expr(a, vname, ctx)
      if ta != @ir.Infer {
        ta
      } else {
        infer_loop_var_type_expr(b, vname, ctx)
      }
    }
    ArrayRepeat(a, b) => {
      let ta = infer_loop_var_type_expr(a, vname, ctx)
      if ta != @ir.Infer {
        ta
      } else {
        infer_loop_var_type_expr(b, vname, ctx)
      }
    }
    Call(callee, _, args) => {
      let mut saw_self = false
      let mut other_ty = @ir.Infer
      for a in args {
        match a.value {
          @ir.Var(an) if an == vname => saw_self = true
          _ => {
            let t = infer_expr_type(a.value, ctx)
            if t != @ir.Infer && other_ty == @ir.Infer {
              other_ty = t
            }
          }
        }
      }
      // Only free functions and `std.*` numeric helpers carry enough
      // information for this guess: for method calls like
      // `rt.get_own(this.ix(), k)` an unrelated numeric argument must not
      // retype the variable (it may be a Key and not UInt).
      let numeric_callee = match ir_expr_chain_parts(callee) {
        Some(parts) => {
          let dot = join_dot(parts)
          callee is @ir.Var(_) ||
          dot.has_prefix("std.num.") ||
          dot.has_prefix("std.mem.") ||
          dot.has_prefix("std.bytes.") ||
          dot.has_prefix("std.simd.") ||
          dot.has_prefix("std.u64.") ||
          dot.has_prefix("std.i64.") ||
          dot.has_prefix("std.u32.") ||
          dot.has_prefix("std.text.") ||
          dot.has_prefix("std.f64.")
        }
        None => false
      }
      if saw_self && other_ty != @ir.Infer && numeric_callee {
        match other_ty {
          U64 | I64 | U32 => return other_ty
          _ => ()
        }
      }
      match callee {
        @ir.Var(fn_name) =>
          match ctx.fn_param_types.get(fn_name) {
            Some(ptys) =>
              for i = 0; i < args.length() && i < ptys.length(); i = i + 1 {
                match args[i].value {
                  @ir.Var(an) if an == vname && ptys[i] != @ir.Infer =>
                    return ptys[i]
                  _ => ()
                }
              }
            None => ()
          }
        _ => ()
      }
      let tc = infer_loop_var_type_expr(callee, vname, ctx)
      if tc != @ir.Infer {
        return tc
      }
      for a in args {
        let ta = infer_loop_var_type_expr(a.value, vname, ctx)
        if ta != @ir.Infer {
          return ta
        }
      }
      @ir.Infer
    }
    Unary(_, inner) | Field(inner, _) | Cast(inner, _) =>
      infer_loop_var_type_expr(inner, vname, ctx)
    If(c, tb, eb_opt) | IfLet(_, c, tb, eb_opt) => {
      let tc = infer_loop_var_type_expr(c, vname, ctx)
      if tc != @ir.Infer {
        return tc
      }
      let tt = infer_loop_var_type_block(tb, vname, ctx)
      if tt != @ir.Infer {
        return tt
      }
      match eb_opt {
        Some(eb) => infer_loop_var_type_expr(eb, vname, ctx)
        None => @ir.Infer
      }
    }
    Match(scrut, arms) => {
      let ts = infer_loop_var_type_expr(scrut, vname, ctx)
      if ts != @ir.Infer {
        return ts
      }
      for arm in arms {
        let ta = infer_loop_var_type_expr(arm.body, vname, ctx)
        if ta != @ir.Infer {
          return ta
        }
      }
      @ir.Infer
    }
    BlockExpr(blk) => infer_loop_var_type_block(blk, vname, ctx)
    Assert(inner) | Propagate(inner) | TryResult(inner) =>
      infer_loop_var_type_expr(inner, vname, ctx)
    Range(a, b, _) => {
      // If one bound is a typed numeric literal/expression, the other bound
      // (and thus any loop variable it mentions) has that same integer type.
      let ta = match a {
        Some(x) => infer_expr_type(x, ctx)
        None => @ir.Infer
      }
      let tb = match b {
        Some(x) => infer_expr_type(x, ctx)
        None => @ir.Infer
      }
      let known = match (ta, tb) {
        (@ir.U64, _) | (_, @ir.U64) => @ir.U64
        (@ir.I64, _) | (_, @ir.I64) => @ir.I64
        (@ir.U32, _) | (_, @ir.U32) => @ir.U32
        _ => @ir.Infer
      }
      if known != @ir.Infer {
        let mut hit = false
        match a {
          Some(x) =>
            if expr_mentions_var(x, vname) {
              hit = true
            }
          None => ()
        }
        match b {
          Some(x) =>
            if expr_mentions_var(x, vname) {
              hit = true
            }
          None => ()
        }
        if hit {
          return known
        }
      }
      let ta2 = match a {
        Some(x) => infer_loop_var_type_expr(x, vname, ctx)
        None => @ir.Infer
      }
      if ta2 != @ir.Infer {
        ta2
      } else {
        match b {
          Some(x) => infer_loop_var_type_expr(x, vname, ctx)
          None => @ir.Infer
        }
      }
    }
    TupleExpr(es) | ArrayLit(es) => {
      for x in es {
        let t = infer_loop_var_type_expr(x, vname, ctx)
        if t != @ir.Infer {
          return t
        }
      }
      @ir.Infer
    }
    _ => @ir.Infer
  }
}

///|
fn infer_loop_var_type_block_from(
  blk : @ir.Block,
  start_idx : Int32,
  vname : String,
  ctx : EmitCtx,
) -> @ir.TypeRef {
  for j = start_idx; j < blk.stmts.length(); j = j + 1 {
    let stmt = blk.stmts[j]
    let t = match stmt {
      Assign(_, lhs, rhs) => {
        match lhs {
          @ir.Var(n) if n == vname => {
            let rt = infer_expr_type(rhs, ctx)
            if rt != @ir.Infer {
              return rt
            }
          }
          _ => ()
        }
        let tl = infer_loop_var_type_expr(lhs, vname, ctx)
        if tl != @ir.Infer {
          tl
        } else {
          infer_loop_var_type_expr(rhs, vname, ctx)
        }
      }
      Let(_, _, ty, Some(e), _) => {
        if ty != @ir.Infer && expr_mentions_var(e, vname) {
          let ft = match ty {
            @ir.U64 | @ir.I64 | @ir.U32 => ty
            _ => @ir.Infer
          }
          if ft != @ir.Infer {
            ft
          } else {
            infer_loop_var_type_expr(e, vname, ctx)
          }
        } else {
          infer_loop_var_type_expr(e, vname, ctx)
        }
      }
      Return(Some(e)) | Break(_, Some(e)) | ExprStmt(e) =>
        infer_loop_var_type_expr(e, vname, ctx)
      While(_, c, b) => {
        let tc = infer_loop_var_type_expr(c, vname, ctx)
        if tc != @ir.Infer {
          tc
        } else {
          infer_loop_var_type_block(b, vname, ctx)
        }
      }
      For(_, fpat, fiter, b) => {
        let tc = infer_loop_var_type_expr(fiter, vname, ctx)
        if tc != @ir.Infer {
          tc
        } else {
          let elem_ty = match fiter {
            @ir.Range(lo, hi, _) => {
              let t_lo = match lo {
                Some(e) => infer_expr_type(e, ctx)
                None => @ir.Infer
              }
              if t_lo != @ir.Infer {
                t_lo
              } else {
                match hi {
                  Some(e) => infer_expr_type(e, ctx)
                  None => @ir.Infer
                }
              }
            }
            _ =>
              match infer_expr_type(fiter, ctx) {
                @ir.Array(et) | @ir.FixedArray(et, _) => et
                _ => @ir.Infer
              }
          }
          let undo : Array[(String, @ir.TypeRef?)] = []
          if elem_ty != @ir.Infer {
            bind_pat_var_types_scoped(fpat, elem_ty, ctx, undo)
          }
          let tb = infer_loop_var_type_block(b, vname, ctx)
          restore_var_scope(ctx.var_types, undo)
          tb
        }
      }
      Loop(_, b) => infer_loop_var_type_block(b, vname, ctx)
      _ => @ir.Infer
    }
    if t != @ir.Infer {
      return t
    }
  }
  @ir.Infer
}

///|
fn infer_loop_var_type_block(
  blk : @ir.Block,
  vname : String,
  ctx : EmitCtx,
) -> @ir.TypeRef {
  infer_loop_var_type_block_from(blk, 0, vname, ctx)
}

///|
fn emit_block_stmts_with_hint(
  buf : StringBuilder,
  blk : @ir.Block,
  hint : @ir.TypeRef,
  indent : Int32,
  ctx : EmitCtx,
) -> Unit {
  emit_block_stmts_impl(buf, blk, indent, ctx, false, last_hint=hint)
}

///|
fn context_field_type(
  enum_key : String,
  vname : String,
  fname : String,
  ctx : EmitCtx,
) -> @ir.TypeRef {
  match
    ctx.enum_variant_record_field_types.get(
      enum_key + "::" + vname + "." + fname,
    ) {
    Some(ft) => ft
    None =>
      match ctx.error_field_types.get(vname + "." + fname) {
        Some(ft) => ft
        None => @ir.Infer
      }
  }
}

///|
fn bind_pat_var_types_scoped(
  pat : @ir.Pattern,
  scrut_ty : @ir.TypeRef,
  ctx : EmitCtx,
  undo : Array[(String, @ir.TypeRef?)],
) -> Unit {
  let rscrut = resolve_alias_type(scrut_ty, ctx)
  match pat {
    PatIdent(vname, _) =>
      if rscrut != @ir.Infer {
        scoped_var_set(ctx.var_types, undo, vname, rscrut)
      }
    PatVariant(ename, vname, args, fields, _) => {
      if vname == "Err" && args.length() == 1 {
        match args[0] {
          PatIdent(err_name, _) => {
            let known_err = match rscrut {
              @ir.Named("Result", [_, err_t]) =>
                match err_t {
                  @ir.Named(n, _) if n != "Error" && ctx.error_types.contains(n) =>
                    Some(err_t)
                  _ => None
                }
              _ => None
            }
            scoped_var_set(
              ctx.var_types,
              undo,
              err_name,
              match known_err {
                Some(t) => t
                None => @ir.Named("__bmoon_catch_err__", [])
              },
            )
            return
          }
          other =>
            match rscrut {
              @ir.Named("Result", [_, err_t]) if err_t != @ir.Infer => {
                bind_pat_var_types_scoped(other, err_t, ctx, undo)
                return
              }
              _ => ()
            }
        }
      }
      if vname == "Some" && args.length() == 1 {
        match rscrut {
          @ir.Option(inner) => {
            bind_pat_var_types_scoped(args[0], inner, ctx, undo)
            return
          }
          @ir.Named("Option", [inner]) => {
            bind_pat_var_types_scoped(args[0], inner, ctx, undo)
            return
          }
          _ => ()
        }
      }
      if vname == "Ok" && args.length() == 1 {
        match rscrut {
          @ir.Named("Result", [ok_t, _]) => {
            bind_pat_var_types_scoped(args[0], ok_t, ctx, undo)
            return
          }
          _ => ()
        }
      }
      let enum_key = if ename.length() > 0 {
        rewrite_pkg_qualified(ename, ctx.pkg_imports, Map([]))
      } else {
        match rscrut {
          @ir.Named(sname, _) =>
            rewrite_pkg_qualified(sname, ctx.pkg_imports, Map([]))
          _ => ""
        }
      }
      let vtys : Array[@ir.TypeRef]? = if enum_key.length() > 0 {
        ctx.enum_variant_types.get(enum_key + "::" + vname)
      } else {
        None
      }
      let rfield_names : Array[String]? = if enum_key.length() > 0 {
        ctx.enum_variant_record_fields.get(enum_key + "::" + vname)
      } else {
        None
      }
      for i = 0; i < args.length(); i = i + 1 {
        let aty = match vtys {
          Some(ts) => if i < ts.length() { ts[i] } else { @ir.Infer }
          None =>
            match rfield_names {
              Some(rfs) =>
                if i < rfs.length() {
                  match
                    ctx.enum_variant_record_field_types.get(
                      enum_key + "::" + vname + "." + rfs[i],
                    ) {
                    Some(ft) => ft
                    None => @ir.Infer
                  }
                } else {
                  @ir.Infer
                }
              None => @ir.Infer
            }
        }
        bind_pat_var_types_scoped(args[i], aty, ctx, undo)
      }
      for fpair in fields {
        match fpair.1 {
          PatIdent(bname, _) =>
            match ctx.error_field_types.get(vname + "." + fpair.0) {
              Some(ft) => scoped_var_set(ctx.var_types, undo, bname, ft)
              None =>
                match
                  ctx.enum_variant_record_field_types.get(
                    enum_key + "::" + vname + "." + fpair.0,
                  ) {
                  Some(ft) => scoped_var_set(ctx.var_types, undo, bname, ft)
                  None =>
                    match ctx.struct_defs.get(vname) {
                      Some(sd) =>
                        for fd in sd.fields {
                          if fd.name == fpair.0 {
                            scoped_var_set(ctx.var_types, undo, bname, fd.ty)
                            break
                          }
                        }
                      None => ()
                    }
                }
            }
          other => {
            let fty = context_field_type(enum_key, vname, fpair.0, ctx)
            bind_pat_var_types_scoped(other, fty, ctx, undo)
          }
        }
      }
    }
    PatTuple(ps) =>
      match rscrut {
        @ir.Tuple(etys) =>
          for i = 0; i < ps.length(); i = i + 1 {
            let et = if i < etys.length() { etys[i] } else { @ir.Infer }
            bind_pat_var_types_scoped(ps[i], et, ctx, undo)
          }
        _ =>
          for p in ps {
            bind_pat_var_types_scoped(p, @ir.Infer, ctx, undo)
          }
      }
    PatArray(ps) =>
      match rscrut {
        @ir.Array(et) | @ir.FixedArray(et, _) =>
          for p in ps {
            bind_pat_var_types_scoped(p, et, ctx, undo)
          }
        _ =>
          for p in ps {
            bind_pat_var_types_scoped(p, @ir.Infer, ctx, undo)
          }
      }
    PatOr(ps) =>
      for p in ps {
        bind_pat_var_types_scoped(p, rscrut, ctx, undo)
      }
    _ => ()
  }
}

///|
fn emit_unit_expr(
  buf : StringBuilder,
  e : @ir.Expr,
  indent : Int32,
  ctx : EmitCtx,
) -> Unit {
  match e {
    Call(_, _, _) => {
      let rt = infer_expr_type(e, ctx)
      if rt != @ir.Infer && rt != @ir.Unit && rt != @ir.Never {
        buf.write_string("ignore(")
        emit_expr(buf, e, indent, ctx)
        buf.write_char(')')
      } else {
        emit_expr(buf, e, indent, ctx)
      }
    }
    Propagate(inner) => {
      let rt = infer_expr_type(e, ctx)
      if rt != @ir.Infer && rt != @ir.Unit && rt != @ir.Never {
        buf.write_string("ignore(")
        emit_expr(buf, e, indent, ctx)
        buf.write_char(')')
      } else {
        emit_expr(buf, inner, indent, ctx)
      }
    }
    BlockExpr(blk) => {
      buf.write_string("{\n")
      emit_unit_block_stmts(buf, blk, indent + 1, ctx)
      emit_indent(buf, indent)
      buf.write_char('}')
    }
    If(cond, tb, eb_opt) => {
      buf.write_string("if ")
      emit_operand_expr(buf, cond, indent, ctx)
      buf.write_string(" {\n")
      let tb_undo : Array[(String, @ir.TypeRef?)] = []
      bind_cond_is_pattern_scoped(cond, ctx, tb_undo)
      emit_unit_block_stmts(buf, tb, indent + 1, ctx)
      restore_var_scope(ctx.var_types, tb_undo)
      emit_indent(buf, indent)
      buf.write_char('}')
      match eb_opt {
        Some(eb) => {
          buf.write_string(" else ")
          emit_unit_expr(buf, eb, indent, ctx)
        }
        None => ()
      }
    }
    IfLet(pat, scrut, tb, eb_opt) => {
      buf.write_string("match ")
      emit_operand_expr(buf, scrut, indent, ctx)
      buf.write_string(" {\n")
      emit_indent(buf, indent + 1)
      let prev_pat_hint = ctx.pat_enum_hint.val
      let scrut_ty = infer_expr_type(scrut, ctx)
      let ph = enum_hint_from_type(scrut_ty, ctx)
      ctx.pat_enum_hint.val = ph
      emit_pattern(buf, pat, ctx)
      ctx.pat_enum_hint.val = prev_pat_hint
      let arm_undo : Array[(String, @ir.TypeRef?)] = []
      bind_pat_var_types_scoped(pat, scrut_ty, ctx, arm_undo)
      buf.write_string(" => {\n")
      emit_unit_block_stmts(buf, tb, indent + 2, ctx)
      restore_var_scope(ctx.var_types, arm_undo)
      emit_indent(buf, indent + 1)
      buf.write_string("}\n")
      emit_indent(buf, indent + 1)
      buf.write_string("_ => ")
      match eb_opt {
        Some(eb) => emit_unit_expr(buf, eb, indent + 1, ctx)
        None => buf.write_string("()")
      }
      buf.write_char('\n')
      emit_indent(buf, indent)
      buf.write_char('}')
    }
    Match(scrut, arms) => {
      let scrut_ty = infer_expr_type(scrut, ctx)
      buf.write_string("match ")
      emit_operand_expr(buf, scrut, indent, ctx)
      buf.write_string(" {\n")
      let prev_pat_hint = ctx.pat_enum_hint.val
      let ph = enum_hint_from_type(scrut_ty, ctx)
      for arm in arms {
        emit_indent(buf, indent + 1)
        ctx.pat_enum_hint.val = ph
        emit_pattern(buf, arm.pat, ctx)
        ctx.pat_enum_hint.val = prev_pat_hint
        let arm_undo : Array[(String, @ir.TypeRef?)] = []
        bind_pat_var_types_scoped(arm.pat, scrut_ty, ctx, arm_undo)
        match arm.guard_expr {
          Some(g) => {
            buf.write_string(" if ")
            emit_expr(buf, g, indent + 1, ctx)
          }
          None => ()
        }
        buf.write_string(" => ")
        emit_unit_expr(buf, arm.body, indent + 1, ctx)
        restore_var_scope(ctx.var_types, arm_undo)
        buf.write_char('\n')
      }
      ctx.pat_enum_hint.val = prev_pat_hint
      emit_indent(buf, indent)
      buf.write_char('}')
    }
    _ => emit_expr(buf, e, indent, ctx)
  }
}

///|
fn emit_unit_block_stmts(
  buf : StringBuilder,
  blk : @ir.Block,
  indent : Int32,
  ctx : EmitCtx,
) -> Unit {
  emit_block_stmts_impl(buf, blk, indent, ctx, true)
}

///|
fn emit_block_stmts(
  buf : StringBuilder,
  blk : @ir.Block,
  indent : Int32,
  ctx : EmitCtx,
) -> Unit {
  emit_block_stmts_impl(buf, blk, indent, ctx, false)
}

///|
fn collect_expr_mutations(
  e : @ir.Expr,
  stmt_idx : Int32,
  ctx : EmitCtx,
  last_uncond : Map[String, Int32],
  last_str_push : Map[String, Int32],
  tuple_muts : Map[String, Array[(Int32, Array[Int32])]],
) -> Unit {
  match e {
    Call(callee, _, args) => {
      match ir_expr_chain_parts(callee) {
        Some(parts) => {
          let dotted = join_dot(parts)
          if (
              dotted == "std.text.push_u64" ||
              dotted == "std.text.push_i64" ||
              dotted == "std.text.push_scalar" ||
              dotted == "std.text.push_f64_shortest_compact" ||
              dotted == "std.mem.take" ||
              dotted == "std.mem.replace" ||
              dotted == "std.mem.swap"
            ) &&
            args.length() >= 1 {
            match unwrap_ref_var(args[0].value) {
              Some(v) => last_uncond[v] = stmt_idx
              None => ()
            }
            if dotted == "std.mem.swap" && args.length() >= 2 {
              match unwrap_ref_var(args[1].value) {
                Some(v) => last_uncond[v] = stmt_idx
                None => ()
              }
            }
          }
        }
        None => ()
      }
      match callee {
        Field(Var(v), meth) if meth.has_prefix("push") =>
          last_str_push[v] = stmt_idx
        _ => ()
      }
      collect_expr_mutations(
        callee, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
      let ref_flags : Array[Bool]? = match callee {
        Var(fn_name) => ctx.fn_ref_params.get(fn_name)
        _ => None
      }
      for i = 0; i < args.length(); i = i + 1 {
        match ref_flags {
          Some(flags) =>
            if i < flags.length() && flags[i] {
              match unwrap_ref_var(args[i].value) {
                Some(v) => last_uncond[v] = stmt_idx
                None => ()
              }
            }
          None => ()
        }
        collect_expr_mutations(
          args[i].value,
          stmt_idx,
          ctx,
          last_uncond,
          last_str_push,
          tuple_muts,
        )
      }
    }
    Unary(_, inner)
    | Field(inner, _)
    | Cast(inner, _)
    | IsPattern(inner, _)
    | TryResult(inner)
    | Raise(inner)
    | Propagate(inner)
    | Assert(inner)
    | Perform(inner) =>
      collect_expr_mutations(
        inner, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
    Binary(op, a, b) => {
      if (op == "+=" || op == "-=" || op == "*=" || op == "/=" ||
          op == "%=" || op == "=") &&
        (match a {
          Var(v) => {
            last_uncond[v] = stmt_idx
            true
          }
          _ => false
        }) {
        ()
      }
      collect_expr_mutations(
        a, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
      collect_expr_mutations(
        b, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
    }
    Index(a, b) | ArrayRepeat(a, b) => {
      collect_expr_mutations(
        a, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
      collect_expr_mutations(
        b, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
    }
    TupleExpr(es) | ArrayLit(es) =>
      for x in es {
        collect_expr_mutations(
          x, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
        )
      }
    ListComp(body, _, iter, g) => {
      collect_expr_mutations(
        body, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
      collect_expr_mutations(
        iter, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
      match g {
        Some(x) =>
          collect_expr_mutations(
            x, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
          )
        None => ()
      }
    }
    StructLit(_, fields, spread) => {
      for f in fields {
        match f.1 {
          Some(v) =>
            collect_expr_mutations(
              v, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
            )
          None => ()
        }
      }
      match spread {
        Some(s) =>
          collect_expr_mutations(
            s, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
          )
        None => ()
      }
    }
    BlockExpr(blk) | LoopExpr(_, blk) | WithContext(_, blk) =>
      collect_block_mutations(
        blk, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
    If(c, tb, eb) | IfLet(_, c, tb, eb) => {
      collect_expr_mutations(
        c, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
      collect_block_mutations(
        tb, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
      match eb {
        Some(x) =>
          collect_expr_mutations(
            x, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
          )
        None => ()
      }
    }
    Match(scrut, arms) => {
      collect_expr_mutations(
        scrut, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
      for arm in arms {
        match arm.guard_expr {
          Some(g) =>
            collect_expr_mutations(
              g, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
            )
          None => ()
        }
        collect_expr_mutations(
          arm.body,
          stmt_idx,
          ctx,
          last_uncond,
          last_str_push,
          tuple_muts,
        )
      }
    }
    TryCatch(blk, arms) => {
      collect_block_mutations(
        blk, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
      for arm in arms {
        collect_expr_mutations(
          arm.body,
          stmt_idx,
          ctx,
          last_uncond,
          last_str_push,
          tuple_muts,
        )
      }
    }
    Closure(_, _, body) =>
      collect_expr_mutations(
        body, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
    WhileExpr(_, c, blk) => {
      collect_expr_mutations(
        c, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
      collect_block_mutations(
        blk, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
    }
    ForExpr(_, _, c, blk, eb) => {
      collect_expr_mutations(
        c, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
      collect_block_mutations(
        blk, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
      match eb {
        Some(b) =>
          collect_block_mutations(
            b, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
          )
        None => ()
      }
    }
    Range(s, e, _) => {
      match s {
        Some(x) =>
          collect_expr_mutations(
            x, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
          )
        None => ()
      }
      match e {
        Some(x) =>
          collect_expr_mutations(
            x, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
          )
        None => ()
      }
    }
    Resume(e_opt) | ReturnExpr(e_opt) | BreakExpr(_, e_opt) =>
      match e_opt {
        Some(x) =>
          collect_expr_mutations(
            x, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
          )
        None => ()
      }
    _ => ()
  }
}

///|
fn collect_stmt_mutations(
  stmt : @ir.Stmt,
  stmt_idx : Int32,
  ctx : EmitCtx,
  last_uncond : Map[String, Int32],
  last_str_push : Map[String, Int32],
  tuple_muts : Map[String, Array[(Int32, Array[Int32])]],
) -> Unit {
  match stmt {
    Assign(op, lhs, rhs) => {
      match lhs {
        Var(v) => last_uncond[v] = stmt_idx
        Field(Var(v), _) =>
          match unwrap_tuple_field_chain(lhs) {
            Some((@ir.Var(v2), indices)) =>
              if op == "=" {
                match tuple_muts.get(v2) {
                  Some(arr) => arr.push((stmt_idx, indices))
                  None => tuple_muts[v2] = [(stmt_idx, indices)]
                }
              }
            Some(_) => ()
            None =>
              match infer_expr_type(@ir.Var(v), ctx) {
                @ir.Named(t, _) =>
                  if ctx.error_types.contains(
                      rewrite_pkg_qualified(t, ctx.pkg_imports, Map([])),
                    ) {
                    last_uncond[v] = stmt_idx
                  }
                _ => ()
              }
          }
        _ if op == "=" =>
          match unwrap_tuple_field_chain(lhs) {
            Some((@ir.Var(v), indices)) =>
              match tuple_muts.get(v) {
                Some(arr) => arr.push((stmt_idx, indices))
                None => tuple_muts[v] = [(stmt_idx, indices)]
              }
            _ => ()
          }
        _ => ()
      }
      collect_expr_mutations(
        lhs, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
      collect_expr_mutations(
        rhs, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
    }
    Let(_, _, _, init_opt, else_opt) => {
      match init_opt {
        Some(e) =>
          collect_expr_mutations(
            e, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
          )
        None => ()
      }
      match else_opt {
        Some(b) =>
          collect_block_mutations(
            b, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
          )
        None => ()
      }
    }
    TryFinally(_, body, defers) => {
      collect_block_mutations(
        body, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
      for d in defers {
        collect_expr_mutations(
          d, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
        )
      }
    }
    Return(e_opt) | Break(_, e_opt) =>
      match e_opt {
        Some(e) =>
          collect_expr_mutations(
            e, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
          )
        None => ()
      }
    Continue(_) => ()
    While(_, c, b) | WhileLet(_, _, c, b) | For(_, _, c, b) => {
      collect_expr_mutations(
        c, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
      collect_block_mutations(
        b, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
    }
    Loop(_, b) =>
      collect_block_mutations(
        b, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
    ExprStmt(e) =>
      collect_expr_mutations(
        e, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
      )
  }
}

///|
fn collect_block_mutations(
  blk : @ir.Block,
  stmt_idx : Int32,
  ctx : EmitCtx,
  last_uncond : Map[String, Int32],
  last_str_push : Map[String, Int32],
  tuple_muts : Map[String, Array[(Int32, Array[Int32])]],
) -> Unit {
  for stmt in blk.stmts {
    collect_stmt_mutations(
      stmt, stmt_idx, ctx, last_uncond, last_str_push, tuple_muts,
    )
  }
}

///|
fn collect_str_byte_in_loop_expr(
  e : @ir.Expr,
  in_loop : Bool,
  shadowed : Map[String, Bool],
  out : Map[String, Bool],
) -> Unit {
  match e {
    Call(Field(Var(v), "byte"), _, args) => {
      if in_loop && args.length() == 1 && !shadowed.contains(v) {
        out[v] = true
      }
      for a in args {
        collect_str_byte_in_loop_expr(a.value, in_loop, shadowed, out)
      }
    }
    Call(callee, _, args) => {
      collect_str_byte_in_loop_expr(callee, in_loop, shadowed, out)
      for a in args {
        collect_str_byte_in_loop_expr(a.value, in_loop, shadowed, out)
      }
    }
    Unary(_, inner)
    | Field(inner, _)
    | Cast(inner, _)
    | IsPattern(inner, _)
    | TryResult(inner)
    | Raise(inner)
    | Propagate(inner)
    | Assert(inner)
    | Perform(inner) =>
      collect_str_byte_in_loop_expr(inner, in_loop, shadowed, out)
    Binary(_, a, b) | Index(a, b) | ArrayRepeat(a, b) => {
      collect_str_byte_in_loop_expr(a, in_loop, shadowed, out)
      collect_str_byte_in_loop_expr(b, in_loop, shadowed, out)
    }
    TupleExpr(es) | ArrayLit(es) =>
      for x in es {
        collect_str_byte_in_loop_expr(x, in_loop, shadowed, out)
      }
    BlockExpr(blk) | WithContext(_, blk) =>
      collect_str_byte_in_loop_block(blk, in_loop, shadowed, out)
    LoopExpr(_, blk) => collect_str_byte_in_loop_block(blk, true, shadowed, out)
    If(c, tb, eb) | IfLet(_, c, tb, eb) => {
      collect_str_byte_in_loop_expr(c, in_loop, shadowed, out)
      collect_str_byte_in_loop_block(tb, in_loop, shadowed, out)
      match eb {
        Some(x) => collect_str_byte_in_loop_expr(x, in_loop, shadowed, out)
        None => ()
      }
    }
    Match(scrut, arms) => {
      collect_str_byte_in_loop_expr(scrut, in_loop, shadowed, out)
      for arm in arms {
        collect_str_byte_in_loop_expr(arm.body, in_loop, shadowed, out)
      }
    }
    TryCatch(blk, arms) => {
      collect_str_byte_in_loop_block(blk, in_loop, shadowed, out)
      for arm in arms {
        collect_str_byte_in_loop_expr(arm.body, in_loop, shadowed, out)
      }
    }
    Closure(_, _, body) =>
      collect_str_byte_in_loop_expr(body, false, shadowed, out)
    WhileExpr(_, c, blk) => {
      collect_str_byte_in_loop_expr(c, true, shadowed, out)
      collect_str_byte_in_loop_block(blk, true, shadowed, out)
    }
    ForExpr(_, _, c, blk, eb) => {
      collect_str_byte_in_loop_expr(c, true, shadowed, out)
      collect_str_byte_in_loop_block(blk, true, shadowed, out)
      match eb {
        Some(b) => collect_str_byte_in_loop_block(b, true, shadowed, out)
        None => ()
      }
    }
    _ => ()
  }
}

///|
fn collect_str_byte_in_loop_block(
  blk : @ir.Block,
  in_loop : Bool,
  shadowed : Map[String, Bool],
  out : Map[String, Bool],
) -> Unit {
  let added_shadows : Array[String] = []
  for stmt in blk.stmts {
    match stmt {
      Assign(_, lhs, rhs) => {
        collect_str_byte_in_loop_expr(lhs, in_loop, shadowed, out)
        collect_str_byte_in_loop_expr(rhs, in_loop, shadowed, out)
      }
      Let(PatIdent(bname, _), _, _, init_opt, else_opt) => {
        match init_opt {
          Some(e) => collect_str_byte_in_loop_expr(e, in_loop, shadowed, out)
          None => ()
        }
        match else_opt {
          Some(b) => collect_str_byte_in_loop_block(b, in_loop, shadowed, out)
          None => ()
        }
        if !shadowed.contains(bname) {
          shadowed[bname] = true
          added_shadows.push(bname)
        }
      }
      Let(_, _, _, init_opt, else_opt) => {
        match init_opt {
          Some(e) => collect_str_byte_in_loop_expr(e, in_loop, shadowed, out)
          None => ()
        }
        match else_opt {
          Some(b) => collect_str_byte_in_loop_block(b, in_loop, shadowed, out)
          None => ()
        }
      }
      TryFinally(_, body, defers) => {
        collect_str_byte_in_loop_block(body, in_loop, shadowed, out)
        for d in defers {
          collect_str_byte_in_loop_expr(d, in_loop, shadowed, out)
        }
      }
      Return(e_opt) | Break(_, e_opt) =>
        match e_opt {
          Some(e) => collect_str_byte_in_loop_expr(e, in_loop, shadowed, out)
          None => ()
        }
      Continue(_) => ()
      While(_, c, b) | WhileLet(_, _, c, b) | For(_, _, c, b) => {
        collect_str_byte_in_loop_expr(c, true, shadowed, out)
        collect_str_byte_in_loop_block(b, true, shadowed, out)
      }
      Loop(_, b) => collect_str_byte_in_loop_block(b, true, shadowed, out)
      ExprStmt(e) => collect_str_byte_in_loop_expr(e, in_loop, shadowed, out)
    }
  }
  for s in added_shadows {
    shadowed.remove(s)
  }
}

///|
fn is_mutated_after(
  vname : String,
  idx : Int32,
  ctx : EmitCtx,
  last_uncond : Map[String, Int32],
  last_str_push : Map[String, Int32],
  tuple_muts : Map[String, Array[(Int32, Array[Int32])]],
) -> Bool {
  match last_uncond.get(vname) {
    Some(last_j) if last_j > idx => return true
    _ => ()
  }
  match last_str_push.get(vname) {
    Some(last_j) if last_j > idx && lookup_var_type(ctx, vname) == Some(@ir.Str) =>
      return true
    _ => ()
  }
  match tuple_muts.get(vname) {
    Some(entries) => {
      let vty = infer_expr_type(@ir.Var(vname), ctx)
      for pair in entries {
        if pair.0 > idx && resolve_tuple_elem_type(vty, pair.1, ctx) is Some(_) {
          return true
        }
      }
    }
    None => ()
  }
  false
}

///|
fn emit_block_stmts_impl(
  buf : StringBuilder,
  blk : @ir.Block,
  indent : Int32,
  ctx : EmitCtx,
  is_unit : Bool,
  last_hint~ : @ir.TypeRef = @ir.Infer,
) -> Unit {
  if blk.stmts.length() == 0 {
    emit_indent(buf, indent)
    buf.write_string("()\n")
    return
  }
  let n = blk.stmts.length()
  let last_uncond_mut : Map[String, Int32] = Map([])
  let last_str_push_mut : Map[String, Int32] = Map([])
  let tuple_assign_muts : Map[String, Array[(Int32, Array[Int32])]] = Map([])
  let let_uses_byte : Array[Bool] = Array::make(n, false)
  let pre_undo : Array[(String, @ir.TypeRef?)] = []
  for stmt in blk.stmts {
    match stmt {
      Let(PatIdent(name, _), _, ty, Some(init), _) => {
        let t = if ty != @ir.Infer { ty } else { infer_expr_type(init, ctx) }
        if t != @ir.Infer && !ctx.var_types.contains(name) {
          scoped_var_set(ctx.var_types, pre_undo, name, t)
        }
      }
      Let(pat, _, ty, Some(init), Some(_)) => {
        let t = if ty != @ir.Infer { ty } else { infer_expr_type(init, ctx) }
        bind_pat_var_types_scoped(pat, t, ctx, pre_undo)
      }
      _ => ()
    }
  }
  if n > 1 {
    for j = 0; j < n; j = j + 1 {
      collect_stmt_mutations(
        blk.stmts[j],
        j,
        ctx,
        last_uncond_mut,
        last_str_push_mut,
        tuple_assign_muts,
      )
    }
    let live_byte_use : Map[String, Bool] = Map([])
    let empty_shadow : Map[String, Bool] = Map([])
    let mut j = n - 1
    while j >= 0 {
      match blk.stmts[j] {
        Let(PatIdent(bname, _), _, _, init_opt, else_opt) => {
          let_uses_byte[j] = live_byte_use.contains(bname)
          live_byte_use.remove(bname)
          match init_opt {
            Some(e) =>
              collect_str_byte_in_loop_expr(
                e, false, empty_shadow, live_byte_use,
              )
            None => ()
          }
          match else_opt {
            Some(b) =>
              collect_str_byte_in_loop_block(
                b, false, empty_shadow, live_byte_use,
              )
            None => ()
          }
        }
        other =>
          match other {
            Assign(_, lhs, rhs) => {
              collect_str_byte_in_loop_expr(
                lhs, false, empty_shadow, live_byte_use,
              )
              collect_str_byte_in_loop_expr(
                rhs, false, empty_shadow, live_byte_use,
              )
            }
            Let(_, _, _, init_opt, else_opt) => {
              match init_opt {
                Some(e) =>
                  collect_str_byte_in_loop_expr(
                    e, false, empty_shadow, live_byte_use,
                  )
                None => ()
              }
              match else_opt {
                Some(b) =>
                  collect_str_byte_in_loop_block(
                    b, false, empty_shadow, live_byte_use,
                  )
                None => ()
              }
            }
            TryFinally(_, body, defers) => {
              collect_str_byte_in_loop_block(
                body, false, empty_shadow, live_byte_use,
              )
              for d in defers {
                collect_str_byte_in_loop_expr(
                  d, false, empty_shadow, live_byte_use,
                )
              }
            }
            Return(e_opt) | Break(_, e_opt) =>
              match e_opt {
                Some(e) =>
                  collect_str_byte_in_loop_expr(
                    e, false, empty_shadow, live_byte_use,
                  )
                None => ()
              }
            Continue(_) => ()
            While(_, c, b) | WhileLet(_, _, c, b) | For(_, _, c, b) => {
              collect_str_byte_in_loop_expr(
                c, true, empty_shadow, live_byte_use,
              )
              collect_str_byte_in_loop_block(
                b, true, empty_shadow, live_byte_use,
              )
            }
            Loop(_, b) =>
              collect_str_byte_in_loop_block(
                b, true, empty_shadow, live_byte_use,
              )
            ExprStmt(e) =>
              collect_str_byte_in_loop_expr(
                e, false, empty_shadow, live_byte_use,
              )
          }
      }
      j = j - 1
    }
  }
  let var_undo : Array[(String, @ir.TypeRef?)] = []
  let sb_undo : Array[(String, String?)] = []
  for stmt in blk.stmts {
    match stmt {
      Let(PatIdent(name, _), _, ty, Some(init), _) => {
        let t = if ty != @ir.Infer { ty } else { infer_expr_type(init, ctx) }
        if t != @ir.Infer && !ctx.var_types.contains(name) {
          scoped_var_set(ctx.var_types, var_undo, name, t)
        }
      }
      _ => ()
    }
  }
  for _pass = 0; _pass < 3; _pass = _pass + 1 {
    for idx = 0; idx < n; idx = idx + 1 {
      match blk.stmts[idx] {
        Let(PatIdent(name, _), _, ty, Some(IntLit(s)), None) =>
          if ty == @ir.Infer && !has_int_suffix(s) {
            if !ctx.var_types.contains(name) {
              let t = infer_loop_var_type_block_from(blk, idx + 1, name, ctx)
              if t != @ir.Infer {
                scoped_var_set(ctx.var_types, var_undo, name, t)
              }
            }
          }
        _ => ()
      }
    }
  }
  for idx = 0; idx < n; idx = idx + 1 {
    let stmt = blk.stmts[idx]
    match stmt {
      Let(
        PatVariant(enum_name, variant_name, args, fields, _),
        _,
        _,
        Some(init),
        None,
      ) if args.length() == 0 && fields.length() > 0 => {
        let sname = if enum_name.length() > 0 {
          rewrite_pkg_qualified(
            enum_name + "." + variant_name,
            ctx.pkg_imports,
            Map([]),
          )
        } else {
          rewrite_pkg_qualified(variant_name, ctx.pkg_imports, Map([]))
        }
        match ctx.struct_defs.get(sname) {
          Some(sd) => {
            emit_indent(buf, indent)
            buf.write_string("let _ds_")
            buf.write_string(idx.to_string())
            buf.write_string(" = ")
            emit_expr(buf, init, indent, ctx)
            buf.write_char('\n')
            for fpair in fields {
              let fname = fpair.0
              let bname = match fpair.1 {
                PatIdent(vn, _) => vn
                _ => fname
              }
              for fd in sd.fields {
                if fd.name == fname {
                  scoped_var_set(ctx.var_types, var_undo, bname, fd.ty)
                  break
                }
              }
              let need_mut = is_mutated_after(
                bname, idx, ctx, last_uncond_mut, last_str_push_mut, tuple_assign_muts,
              )
              emit_indent(buf, indent)
              buf.write_string("let ")
              if need_mut {
                buf.write_string("mut ")
              }
              buf.write_string(escape_ident(bname))
              buf.write_string(" = _ds_")
              buf.write_string(idx.to_string())
              buf.write_char('.')
              buf.write_string(escape_ident(fname))
              buf.write_char('\n')
            }
          }
          None => emit_stmt(buf, stmt, indent, ctx)
        }
      }
      Let(PatTuple(ps), is_mut, ty, Some(init), None) => {
        let init_ty = if ty != @ir.Infer {
          ty
        } else {
          infer_expr_type(init, ctx)
        }
        bind_pat_var_types_scoped(PatTuple(ps), init_ty, ctx, var_undo)
        let mut any_mut = is_mut
        let mut_flags : Array[Bool] = []
        for p in ps {
          let m = match p {
            PatIdent(vname, _) => {
              let fm = is_mutated_after(
                vname, idx, ctx, last_uncond_mut, last_str_push_mut, tuple_assign_muts,
              )
              if fm {
                any_mut = true
              }
              fm
            }
            _ => false
          }
          mut_flags.push(m)
        }
        if any_mut {
          emit_indent(buf, indent)
          buf.write_string("let (")
          for k = 0; k < ps.length(); k = k + 1 {
            if k > 0 {
              buf.write_string(", ")
            }
            match ps[k] {
              PatIdent(_, _) => {
                buf.write_string("_tup_")
                buf.write_string(idx.to_string())
                buf.write_char('_')
                buf.write_string(k.to_string())
              }
              _ => emit_pattern(buf, ps[k], ctx)
            }
          }
          buf.write_string(") = ")
          match (ty, init) {
            (@ir.Tuple(tys), @ir.TupleExpr(es)) if tys.length() == es.length() => {
              buf.write_char('(')
              for k = 0; k < es.length(); k = k + 1 {
                if k > 0 {
                  buf.write_string(", ")
                }
                emit_expr_with_hint(buf, es[k], tys[k], indent, ctx, false)
              }
              buf.write_char(')')
            }
            _ => emit_expr(buf, init, indent, ctx)
          }
          buf.write_char('\n')
          for k = 0; k < ps.length(); k = k + 1 {
            match ps[k] {
              PatIdent(vname, _) => {
                emit_indent(buf, indent)
                buf.write_string("let ")
                if mut_flags[k] {
                  buf.write_string("mut ")
                }
                buf.write_string(escape_ident(vname))
                buf.write_string(" = _tup_")
                buf.write_string(idx.to_string())
                buf.write_char('_')
                buf.write_string(k.to_string())
                buf.write_char('\n')
              }
              _ => ()
            }
          }
        } else {
          emit_indent(buf, indent)
          buf.write_string("let (")
          for k = 0; k < ps.length(); k = k + 1 {
            if k > 0 {
              buf.write_string(", ")
            }
            emit_pattern(buf, ps[k], ctx)
          }
          buf.write_string(") = ")
          match (ty, init) {
            (@ir.Tuple(tys), @ir.TupleExpr(es)) if tys.length() == es.length() => {
              buf.write_char('(')
              for k = 0; k < es.length(); k = k + 1 {
                if k > 0 {
                  buf.write_string(", ")
                }
                emit_expr_with_hint(buf, es[k], tys[k], indent, ctx, false)
              }
              buf.write_char(')')
            }
            _ => emit_expr(buf, init, indent, ctx)
          }
          buf.write_char('\n')
        }
      }
      Let(PatIdent(name, _), _is_mut, ty, init_opt, else_opt) => {
        let mut inferred_ty = if ty != @ir.Infer {
          ty
        } else {
          match init_opt {
            Some(init) => infer_expr_type(init, ctx)
            None => @ir.Infer
          }
        }
        let mut hint_ty = ty
        let is_untyped_float = match init_opt {
          Some(FloatLit(fs)) =>
            ty == @ir.Infer && !fs.has_suffix("f32") && !fs.has_suffix("f64")
          _ => false
        }
        if inferred_ty == @ir.Infer || is_untyped_float {
          match init_opt {
            Some(IntLit(_))
            | Some(FloatLit(_))
            | Some(Binary(_, _, _))
            | Some(If(_, _, _)) => {
              let used_ty = infer_loop_var_type_block_from(
                blk,
                idx + 1,
                name,
                ctx,
              )
              if used_ty != @ir.Infer {
                inferred_ty = used_ty
                hint_ty = used_ty
              }
            }
            _ => ()
          }
        }
        if ty == @ir.Infer && hint_ty == @ir.Infer {
          match inferred_ty {
            @ir.Slice(_) => hint_ty = inferred_ty
            _ => ()
          }
        }
        if inferred_ty != @ir.Infer {
          scoped_var_set(ctx.var_types, var_undo, name, inferred_ty)
        }
        let need_mut = is_mutated_after(
          name, idx, ctx, last_uncond_mut, last_str_push_mut, tuple_assign_muts,
        )
        scoped_sb_remove(ctx.str_byte_locals, sb_undo, name)
        emit_stmt(
          buf,
          @ir.Let(
            @ir.PatIdent(name, need_mut),
            need_mut,
            hint_ty,
            init_opt,
            else_opt,
          ),
          indent,
          ctx,
        )
        if !need_mut &&
          inferred_ty == @ir.Str &&
          init_opt is Some(_) &&
          let_uses_byte[idx] {
          let esc = escape_ident(name)
          let sb_name = "_bmoon_sb_" + esc + "_" + idx.to_string()
          emit_indent(buf, indent)
          buf.write_string("let ")
          buf.write_string(sb_name)
          buf.write_string(" : Array[Byte] = {\n")
          emit_indent(buf, indent + 2)
          buf.write_string("let mut _bmoon_asc = true\n")
          emit_indent(buf, indent + 2)
          buf.write_string("let _bmoon_sn = ")
          buf.write_string(esc)
          buf.write_string(".length()\n")
          emit_indent(buf, indent + 2)
          buf.write_string(
            "for _bmoon_u = 0; _bmoon_u < _bmoon_sn; _bmoon_u = _bmoon_u + 1 {\n",
          )
          emit_indent(buf, indent + 4)
          buf.write_string("if ")
          buf.write_string(esc)
          buf.write_string(".code_unit_at(_bmoon_u).to_int() > 0x7f {\n")
          emit_indent(buf, indent + 6)
          buf.write_string("_bmoon_asc = false\n")
          emit_indent(buf, indent + 6)
          buf.write_string("break\n")
          emit_indent(buf, indent + 4)
          buf.write_string("}\n")
          emit_indent(buf, indent + 2)
          buf.write_string("}\n")
          emit_indent(buf, indent + 2)
          buf.write_string("if _bmoon_asc { [] } else { @runtime.bytes_of_str(")
          buf.write_string(esc)
          buf.write_string(") }\n")
          emit_indent(buf, indent)
          buf.write_string("}\n")
          scoped_sb_set(ctx.str_byte_locals, sb_undo, name, sb_name)
        }
      }
      Let(
        PatVariant(_, "Some", [PatIdent(vname, _)], _, _),
        _,
        _,
        Some(init),
        Some(_),
      ) => {
        match infer_expr_type(init, ctx) {
          @ir.Option(inner) =>
            scoped_var_set(ctx.var_types, var_undo, vname, inner)
          _ => ()
        }
        emit_stmt(buf, stmt, indent, ctx)
      }
      Let(
        PatVariant(_, "Err", [PatIdent(vname, _)], _, _),
        _,
        _,
        Some(_),
        Some(_),
      ) => {
        scoped_var_set(
          ctx.var_types,
          var_undo,
          vname,
          @ir.Named("__bmoon_catch_err__", []),
        )
        emit_stmt(buf, stmt, indent, ctx)
      }
      ExprStmt(e) =>
        if idx < n - 1 || is_unit {
          emit_indent(buf, indent)
          emit_unit_expr(buf, e, indent, ctx)
          buf.write_char('\n')
        } else if last_hint != @ir.Infer {
          emit_indent(buf, indent)
          emit_expr_with_hint(buf, e, last_hint, indent, ctx, false)
          buf.write_char('\n')
        } else if needs_value_copy(e, ctx) {
          emit_indent(buf, indent)
          buf.write_char('(')
          emit_expr(buf, e, indent, ctx)
          buf.write_string(")._bmoon_copy()\n")
        } else {
          emit_stmt(buf, stmt, indent, ctx)
        }
      Loop(_, body) =>
        if idx == n - 1 {
          emit_indent(buf, indent)
          buf.write_string("while true {\n")
          emit_block_stmts(buf, body, indent + 1, ctx)
          emit_indent(buf, indent)
          buf.write_string("} nobreak { abort(\"unreachable\") }\n")
        } else {
          emit_stmt(buf, stmt, indent, ctx)
        }
      _ => emit_stmt(buf, stmt, indent, ctx)
    }
  }
  restore_sb_scope(ctx.str_byte_locals, sb_undo)
  restore_var_scope(ctx.var_types, var_undo)
  restore_var_scope(ctx.var_types, pre_undo)
}

///|
fn emit_early_return(
  buf : StringBuilder,
  e_opt : @ir.Expr?,
  indent : Int32,
  ctx : EmitCtx,
) -> Unit {
  if ctx.active_defers.length() > 0 {
    let defer_ctx : EmitCtx = { ..ctx, active_defers: [], }
    match e_opt {
      Some(e) => {
        buf.write_string("{ let _ret_val = ")
        if needs_value_copy(e, ctx) {
          buf.write_char('(')
          emit_expr(buf, e, indent, ctx)
          buf.write_string(")._bmoon_copy()")
        } else if (match ctx.cur_fn_ret_type {
            @ir.Slice(_) => true
            @ir.Named(n, _) => ctx.enum_defs.contains(n)
            _ => false
          }) {
          emit_expr_with_hint(buf, e, ctx.cur_fn_ret_type, indent, ctx, false)
        } else {
          emit_expr(buf, e, indent, ctx)
        }
        buf.write_string("; ")
        let mut di = ctx.active_defers.length() - 1
        while di >= 0 {
          emit_unit_expr(buf, ctx.active_defers[di], indent, defer_ctx)
          buf.write_string("; ")
          di = di - 1
        }
        buf.write_string("return _ret_val }")
      }
      None => {
        buf.write_string("{ ")
        let mut di = ctx.active_defers.length() - 1
        while di >= 0 {
          emit_unit_expr(buf, ctx.active_defers[di], indent, defer_ctx)
          buf.write_string("; ")
          di = di - 1
        }
        buf.write_string("return }")
      }
    }
    return
  }
  buf.write_string("return")
  match e_opt {
    Some(e) => {
      buf.write_char(' ')
      if needs_value_copy(e, ctx) {
        buf.write_char('(')
        emit_expr(buf, e, indent, ctx)
        buf.write_string(")._bmoon_copy()")
      } else if (match ctx.cur_fn_ret_type {
          @ir.Slice(_) => true
          @ir.Named(n, _) => ctx.enum_defs.contains(n)
          _ => false
        }) {
        emit_expr_with_hint(buf, e, ctx.cur_fn_ret_type, indent, ctx, false)
      } else {
        emit_expr(buf, e, indent, ctx)
      }
    }
    None => ()
  }
}

///|
fn emit_stmt(
  buf : StringBuilder,
  stmt : @ir.Stmt,
  indent : Int32,
  ctx : EmitCtx,
) -> Unit {
  match stmt {
    Let(pat, is_mut, ty, init_opt, else_opt) => {
      match (init_opt, else_opt) {
        (Some(@ir.ForExpr(_, fpat, fiter, fbody, None)), Some(eb)) => {
          emit_indent(buf, indent)
          buf.write_string("let ")
          if is_mut {
            buf.write_string("mut ")
          }
          emit_pattern(buf, pat, ctx)
          buf.write_string(" = for ")
          emit_pattern(buf, fpat, ctx)
          buf.write_string(" in ")
          emit_expr(buf, fiter, indent, ctx)
          buf.write_string(" {\n")
          emit_unit_block_stmts(buf, fbody, indent + 1, ctx)
          emit_indent(buf, indent)
          buf.write_string("} nobreak {\n")
          emit_block_stmts(buf, eb, indent + 1, ctx)
          emit_indent(buf, indent)
          buf.write_string("}\n")
          return
        }
        (Some(init), Some(eb)) => {
          let bound : Array[String] = []
          collect_pat_bound_vars(pat, bound)
          emit_indent(buf, indent)
          let let_assert_else = fn(eb : @ir.Block) -> Bool {
            match eb.stmts {
              [@ir.ExprStmt(@ir.Assert(@ir.BoolLit(false)))] => true
              _ => false
            }
          }(eb)
          if bound.length() == 0 {
            buf.write_string("match ")
            emit_operand_expr(buf, init, indent, ctx)
            buf.write_string(" {\n")
            emit_indent(buf, indent + 1)
            emit_pattern(buf, pat, ctx)
            buf.write_string(" => ()\n")
            emit_indent(buf, indent + 1)
            if let_assert_else {
              buf.write_string("_ => abort(\"let assert failed\")\n")
            } else {
              buf.write_string("_ => {\n")
              emit_block_stmts(buf, eb, indent + 2, ctx)
              emit_indent(buf, indent + 1)
              buf.write_string("}\n")
            }
            emit_indent(buf, indent)
            buf.write_string("}\n")
            return
          }
          buf.write_string("let ")
          if is_mut && bound.length() == 1 {
            buf.write_string("mut ")
          }
          if bound.length() == 1 {
            buf.write_string(escape_ident(bound[0]))
          } else {
            buf.write_char('(')
            for i = 0; i < bound.length(); i = i + 1 {
              if i > 0 {
                buf.write_string(", ")
              }
              buf.write_string(escape_ident(bound[i]))
            }
            buf.write_char(')')
          }
          buf.write_string(" = match ")
          emit_operand_expr(buf, init, indent, ctx)
          buf.write_string(" {\n")
          emit_indent(buf, indent + 1)
          emit_pattern(buf, pat, ctx)
          buf.write_string(" => ")
          if bound.length() == 1 {
            buf.write_string(escape_ident(bound[0]))
          } else {
            buf.write_char('(')
            for i = 0; i < bound.length(); i = i + 1 {
              if i > 0 {
                buf.write_string(", ")
              }
              buf.write_string(escape_ident(bound[i]))
            }
            buf.write_char(')')
          }
          buf.write_char('\n')
          emit_indent(buf, indent + 1)
          if let_assert_else {
            buf.write_string("_ => abort(\"let assert failed\")\n")
          } else {
            buf.write_string("_ => {\n")
            emit_block_stmts(buf, eb, indent + 2, ctx)
            emit_indent(buf, indent + 1)
            buf.write_string("}\n")
          }
          emit_indent(buf, indent)
          buf.write_string("}\n")
          return
        }
        _ => ()
      }
      emit_indent(buf, indent)
      buf.write_string("let ")
      if is_mut {
        buf.write_string("mut ")
      }
      emit_pattern(buf, pat, ctx)
      if ty != @ir.Infer {
        buf.write_string(" : ")
        buf.write_string(emit_const_type(ty, init_opt, ctx.pkg_imports))
      } else if (match init_opt {
          Some(@ir.Call(_, _, _)) => true
          _ => false
        }) &&
        (match init_opt {
          Some(init) => infer_expr_type(init, ctx) == @ir.Array(@ir.U8)
          None => false
        }) {
        // Generic byte-buffer constructors (`Vec.with_capacity_u8(..)`) return an
        // unannotated `Array::new`, which MoonBit would resolve to `Array[Unit]`.
        buf.write_string(" : Array[Byte]")
      }
      match init_opt {
        Some(init) => {
          buf.write_string(" = ")
          match (ty, init) {
            (_, @ir.BytesLit(_)) if ty == @ir.Infer => {
              // A byte-string bound to an untyped local is a Blood `[u8]`
              // slice; keep it an `Array[Byte]` so slicing/views work.
              buf.write_string("@runtime.bytes_to_array(")
              emit_expr(buf, init, indent, ctx)
              buf.write_string(")\n")
              return
            }
            (@ir.Named("Set", _), @ir.ArrayLit(es)) if es.length() == 0 => {
              buf.write_string("Set::new()\n")
              return
            }
            (@ir.Named("Map", _), @ir.ArrayLit(es)) if es.length() == 0 => {
              buf.write_string("Map::new()\n")
              return
            }
            _ => ()
          }
          let init_ty = infer_expr_type(init, ctx)
          let is_ext_bytes = match ir_expr_chain_parts(init) {
            Some(parts) => join_dot(parts).has_prefix("js.regexp.data.")
            None => false
          }
          if (match ty {
              @ir.Slice(_) => true
              _ => false
            }) {
            match ty {
              @ir.Slice(elem) if elem == @ir.U8 => {
                buf.write_string("@runtime.to_byte_view(")
                emit_expr_with_hint(buf, init, ty, indent, ctx, false)
                buf.write_char(')')
              }
              _ =>
                match (init, init_ty) {
                  (@ir.BytesLit(_), _) | (_, @ir.Str) => {
                    buf.write_string("@runtime.to_byte_array(")
                    emit_expr(buf, init, indent, ctx)
                    buf.write_string(").mut_view()")
                  }
                  _ => {
                    buf.write_char('(')
                    emit_expr_with_hint(buf, init, ty, indent, ctx, false)
                    buf.write_string(").mut_view()")
                  }
                }
            }
          } else if ty == @ir.Array(@ir.U8) &&
            (
              is_ext_bytes ||
              init_ty == @ir.Str ||
              init_ty == @ir.Named("std.bytes.Bytes", []) ||
              (match init_ty {
                @ir.FixedArray(@ir.U8, _) => true
                _ => false
              })
            ) {
            buf.write_string("@runtime.to_byte_array(")
            emit_expr(buf, init, indent, ctx)
            buf.write_char(')')
          } else if needs_value_copy(init, ctx) {
            buf.write_char('(')
            emit_expr(buf, init, indent, ctx)
            buf.write_string(")._bmoon_copy()")
          } else {
            emit_expr_with_hint(buf, init, ty, indent, ctx, false)
          }
        }
        None => ()
      }
      buf.write_char('\n')
    }
    TryFinally(on_error, body, defers) => {
      // Error-only actions must stay off the return/break/continue stack.
      let body_defers : Array[@ir.Expr] = ctx.active_defers.copy()
      let mut push_i = if on_error { -1 } else { defers.length() - 1 }
      while push_i >= 0 {
        body_defers.push(defers[push_i])
        push_i = push_i - 1
      }
      let body_ctx : EmitCtx = { ..ctx, active_defers: body_defers, }
      if !ctx.cur_fn_has_errors && !ctx.in_try_catch {
        if on_error {
          emit_block_stmts(buf, body, indent, ctx)
          return
        }
        emit_indent(buf, indent)
        buf.write_string("let _defer_res = {\n")
        emit_block_stmts(buf, body, indent + 1, body_ctx)
        emit_indent(buf, indent)
        buf.write_string("}\n")
        for d in defers {
          emit_indent(buf, indent)
          emit_unit_expr(buf, d, indent, ctx)
          buf.write_char('\n')
        }
        emit_indent(buf, indent)
        buf.write_string("_defer_res\n")
        return
      }
      emit_indent(buf, indent)
      buf.write_string("try {\n")
      emit_block_stmts(buf, body, indent + 1, body_ctx)
      emit_indent(buf, indent)
      buf.write_string("} catch {\n")
      emit_indent(buf, indent + 1)
      buf.write_string("_err => {\n")
      for d in defers {
        emit_indent(buf, indent + 2)
        emit_unit_expr(buf, d, indent + 2, ctx)
        buf.write_char('\n')
      }
      emit_indent(buf, indent + 2)
      buf.write_string("raise _err\n")
      emit_indent(buf, indent + 1)
      buf.write_string("}\n")
      emit_indent(buf, indent)
      if on_error {
        buf.write_string("}\n")
        return
      }
      buf.write_string("} noraise {\n")
      emit_indent(buf, indent + 1)
      buf.write_string("_defer_res => {\n")
      for d in defers {
        emit_indent(buf, indent + 2)
        emit_unit_expr(buf, d, indent + 2, ctx)
        buf.write_char('\n')
      }
      emit_indent(buf, indent + 2)
      buf.write_string("_defer_res\n")
      emit_indent(buf, indent + 1)
      buf.write_string("}\n")
      emit_indent(buf, indent)
      buf.write_string("}\n")
    }
    Assign(op, lhs, rhs) => {
      // Desugar mutable arbitrary-arity and nested tuple element assignment:
      // `t.i.j = v` -> `{ let _tup_old = t; t = (...rebuild...) }`
      if op == "=" {
        match unwrap_tuple_field_chain(lhs) {
          Some((root, indices)) => {
            let root_ty = resolve_alias_type(infer_expr_type(root, ctx), ctx)
            if resolve_tuple_elem_type(root_ty, indices, ctx) is Some(_) {
              emit_indent(buf, indent)
              buf.write_string("{ let _tup_old = ")
              emit_expr(buf, root, indent, ctx)
              buf.write_string("; ")
              emit_expr(buf, root, indent, ctx)
              buf.write_string(" = ")
              emit_tuple_rebuild(
                buf, "_tup_old", root_ty, indices, 0, rhs, indent, ctx,
              )
              buf.write_string(" }\n")
              return
            }
          }
          None => ()
        }
        match lhs {
          @ir.Field(recv, fname) =>
            match infer_expr_type(recv, ctx) {
              @ir.Named(tname, _) => {
                let local_t = rewrite_pkg_qualified(
                  tname,
                  ctx.pkg_imports,
                  Map([]),
                )
                if ctx.error_types.contains(local_t) {
                  match ctx.struct_defs.get(local_t) {
                    Some(sd) =>
                      if sd.fields.length() > 0 {
                        let en = escape_type_name(local_t)
                        buf.write_string("{\n")
                        emit_indent(buf, indent + 1)
                        buf.write_string("let _err_old = ")
                        emit_expr(buf, recv, indent + 1, ctx)
                        buf.write_string("\n")
                        emit_indent(buf, indent + 1)
                        buf.write_string("match _err_old {\n")
                        emit_indent(buf, indent + 2)
                        // Bind pattern fields to fresh names so they cannot shadow
                        // variables referenced by the assigned expression
                        // (e.g. `err_at(err, at)` doing `out.at = at`).
                        buf.write_string(en + "::" + en + "(")
                        for i = 0; i < sd.fields.length(); i = i + 1 {
                          if i > 0 {
                            buf.write_string(", ")
                          }
                          buf.write_string(escape_ident(sd.fields[i].name))
                          buf.write_string("=_err_f_")
                          buf.write_string(escape_ident(sd.fields[i].name))
                        }
                        buf.write_string(", ..) => {\n")
                        emit_indent(buf, indent + 3)
                        emit_expr(buf, recv, indent + 3, ctx)
                        buf.write_string(" = " + en + "::" + en + "(")
                        for i = 0; i < sd.fields.length(); i = i + 1 {
                          if i > 0 {
                            buf.write_string(", ")
                          }
                          let field_name = sd.fields[i].name
                          buf.write_string(escape_ident(field_name))
                          buf.write_string("=")
                          if field_name == fname {
                            emit_expr(buf, rhs, indent + 3, ctx)
                          } else {
                            buf.write_string("_err_f_")
                            buf.write_string(escape_ident(field_name))
                          }
                        }
                        buf.write_string(")\n")
                        emit_indent(buf, indent + 2)
                        buf.write_string("}\n")
                        emit_indent(buf, indent + 1)
                        buf.write_string("}\n")
                        emit_indent(buf, indent)
                        buf.write_string("}\n")
                        return
                      }
                    None => ()
                  }
                }
              }
              _ => ()
            }
          _ => ()
        }
      }
      emit_indent(buf, indent)
      let desugar_binop : String? = match op {
        "|=" => Some("|")
        "&=" => Some("&")
        "^=" => Some("^")
        "<<=" => Some("<<")
        ">>=" => Some(">>")
        _ => None
      }
      match desugar_binop {
        Some(bop) => {
          let mut handled_single_eval = false
          match lhs {
            Index(arr_expr, idx_expr) =>
              if expr_may_have_side_effect(arr_expr) ||
                expr_may_have_side_effect(idx_expr) {
                handled_single_eval = true
                buf.write_string("{\n")
                emit_indent(buf, indent + 1)
                buf.write_string("let _bmoon_lhs_arr = ")
                emit_expr(buf, arr_expr, indent + 1, ctx)
                buf.write_char('\n')
                emit_indent(buf, indent + 1)
                buf.write_string("let _bmoon_lhs_idx = (")
                emit_expr(buf, idx_expr, indent + 1, ctx)
                buf.write_string(").to_int()\n")
                emit_indent(buf, indent + 1)
                buf.write_string(
                  "_bmoon_lhs_arr[_bmoon_lhs_idx] = (_bmoon_lhs_arr[_bmoon_lhs_idx] ",
                )
                buf.write_string(bop)
                buf.write_char(' ')
                if bop == "<<" || bop == ">>" {
                  match rhs {
                    IntLit(_) => emit_expr(buf, rhs, indent + 1, ctx)
                    _ => {
                      ctx.uses_runtime.val = true
                      buf.write_string("@runtime.to_i32(")
                      emit_expr(buf, rhs, indent + 1, ctx)
                      buf.write_char(')')
                    }
                  }
                } else {
                  let lt = infer_expr_type(lhs, ctx)
                  emit_expr_with_hint(buf, rhs, lt, indent + 1, ctx, true)
                }
                buf.write_string(")\n")
                emit_indent(buf, indent)
                buf.write_string("}\n")
              }
            _ => ()
          }
          if !handled_single_eval {
            emit_expr(buf, lhs, indent, ctx)
            buf.write_string(" = (")
            emit_operand_expr(buf, lhs, indent, ctx)
            buf.write_char(' ')
            buf.write_string(bop)
            buf.write_char(' ')
            if bop == "<<" || bop == ">>" {
              match rhs {
                IntLit(_) => emit_expr(buf, rhs, indent, ctx)
                _ => {
                  buf.write_string("@runtime.to_i32(")
                  emit_expr(buf, rhs, indent, ctx)
                  buf.write_char(')')
                }
              }
            } else {
              let lt = infer_expr_type(lhs, ctx)
              emit_expr_with_hint(buf, rhs, lt, indent, ctx, true)
            }
            buf.write_string(")\n")
          }
        }
        None => {
          emit_expr(buf, lhs, indent, ctx)
          buf.write_char(' ')
          buf.write_string(op)
          buf.write_char(' ')
          if op == "=" && needs_value_copy(rhs, ctx) {
            buf.write_char('(')
            emit_expr(buf, rhs, indent, ctx)
            buf.write_string(")._bmoon_copy()")
          } else {
            let lt = infer_expr_type(lhs, ctx)
            emit_expr_with_hint(buf, rhs, lt, indent, ctx, false)
          }
          buf.write_char('\n')
        }
      }
    }
    Return(e_opt) => {
      emit_indent(buf, indent)
      emit_early_return(buf, e_opt, indent, ctx)
      buf.write_char('\n')
    }
    Break(_, e_opt) =>
      match e_opt {
        Some(e) if ctx.active_defers.length() > ctx.loop_defer_depth => {
          emit_indent(buf, indent)
          buf.write_string("let _bmoon_break_val = ")
          if needs_value_copy(e, ctx) {
            buf.write_char('(')
            emit_expr(buf, e, indent, ctx)
            buf.write_string(")._bmoon_copy()")
          } else {
            emit_expr(buf, e, indent, ctx)
          }
          buf.write_char('\n')
          emit_loop_defers(buf, indent, ctx)
          emit_indent(buf, indent)
          buf.write_string("break _bmoon_break_val\n")
        }
        _ => {
          emit_loop_defers(buf, indent, ctx)
          emit_indent(buf, indent)
          buf.write_string("break")
          match e_opt {
            Some(e) => {
              buf.write_char(' ')
              if needs_value_copy(e, ctx) {
                buf.write_char('(')
                emit_expr(buf, e, indent, ctx)
                buf.write_string(")._bmoon_copy()")
              } else {
                emit_expr(buf, e, indent, ctx)
              }
            }
            None => ()
          }
          buf.write_char('\n')
        }
      }
    Continue(_) => {
      emit_loop_defers(buf, indent, ctx)
      emit_indent(buf, indent)
      buf.write_string("continue\n")
    }
    While(_, cond, body) => {
      emit_indent(buf, indent)
      buf.write_string("while ")
      emit_operand_expr(buf, cond, indent, ctx)
      buf.write_string(" {\n")
      let w_ctx : EmitCtx = {
        ..ctx,
        loop_defer_depth: ctx.active_defers.length(),
      }
      emit_unit_block_stmts(buf, body, indent + 1, w_ctx)
      emit_indent(buf, indent)
      buf.write_string("}\n")
    }
    WhileLet(_, pat, expr, body) => {
      emit_indent(buf, indent)
      buf.write_string("while true {\n")
      emit_indent(buf, indent + 1)
      buf.write_string("match ")
      emit_operand_expr(buf, expr, indent + 1, ctx)
      buf.write_string(" {\n")
      emit_indent(buf, indent + 2)
      emit_pattern(buf, pat, ctx)
      buf.write_string(" => {\n")
      let expr_ty = infer_expr_type(expr, ctx)
      let wl_undo : Array[(String, @ir.TypeRef?)] = []
      bind_pat_var_types_scoped(pat, expr_ty, ctx, wl_undo)
      let wl_ctx : EmitCtx = {
        ..ctx,
        loop_defer_depth: ctx.active_defers.length(),
      }
      emit_unit_block_stmts(buf, body, indent + 3, wl_ctx)
      restore_var_scope(ctx.var_types, wl_undo)
      emit_indent(buf, indent + 2)
      buf.write_string("}\n")
      emit_indent(buf, indent + 2)
      buf.write_string("_ => break\n")
      emit_indent(buf, indent + 1)
      buf.write_string("}\n")
      emit_indent(buf, indent)
      buf.write_string("}\n")
    }
    For(_, pat, iter, body) => {
      match pat {
        PatIdent(vname, true) => {
          let iter_ty = resolve_alias_type(infer_expr_type(iter, ctx), ctx)
          let elem_ty = match iter_ty {
            @ir.Array(e) | @ir.Slice(e) | @ir.FixedArray(e, _) => e
            _ => @ir.Infer
          }
          if elem_ty != @ir.Infer || iter_ty == @ir.Infer {
            emit_indent(buf, indent)
            buf.write_string("{\n")
            emit_indent(buf, indent + 1)
            buf.write_string("let _bmoon_iter = ")
            emit_expr(buf, iter, indent + 1, ctx)
            buf.write_string("\n")
            emit_indent(buf, indent + 1)
            buf.write_string(
              "for _bmoon_i in 0..<@runtime.len(_bmoon_iter).to_int() {\n",
            )
            emit_indent(buf, indent + 2)
            buf.write_string("let ")
            if block_directly_mutates_var(body, vname, ctx) {
              buf.write_string("mut ")
            }
            buf.write_string(escape_ident(vname))
            buf.write_string(" = _bmoon_iter[_bmoon_i]\n")
            let undo : Array[(String, @ir.TypeRef?)] = []
            if elem_ty != @ir.Infer {
              scoped_var_set(ctx.var_types, undo, vname, elem_ty)
            }
            emit_block_stmts(buf, body, indent + 2, ctx)
            restore_var_scope(ctx.var_types, undo)
            if block_directly_mutates_var(body, vname, ctx) ||
              block_mutates_field_root(body, vname) {
              emit_indent(buf, indent + 2)
              buf.write_string("_bmoon_iter[_bmoon_i] = ")
              buf.write_string(escape_ident(vname))
              buf.write_string("\n")
            }
            emit_indent(buf, indent + 1)
            buf.write_string("}\n")
            emit_indent(buf, indent)
            buf.write_string("}\n")
            return
          }
        }
        _ => ()
      }
      emit_indent(buf, indent)
      buf.write_string("for ")
      let mut range_hint : @ir.TypeRef = @ir.Infer
      let mut iter_elem_ty : @ir.TypeRef? = None
      match iter {
        Range(s_opt, e_opt, _) => {
          let rt = match e_opt {
            Some(e) => infer_expr_type(e, ctx)
            None => @ir.Infer
          }
          let st = match s_opt {
            Some(s) => infer_expr_type(s, ctx)
            None => @ir.Infer
          }
          if rt != @ir.Infer {
            range_hint = rt
          } else if st != @ir.Infer {
            range_hint = st
          }
        }
        _ =>
          match resolve_alias_type(infer_expr_type(iter, ctx), ctx) {
            @ir.Array(elem) | @ir.Slice(elem) | @ir.FixedArray(elem, _) =>
              iter_elem_ty = Some(elem)
            @ir.Named("MutArrayView", [elem]) => iter_elem_ty = Some(elem)
            _ => ()
          }
      }
      let mut byte_loop_var : String? = None
      match pat {
        PatIdent(vname, _) => {
          if range_hint == @ir.Infer {
            match iter {
              Range(_, _, _) =>
                range_hint = infer_loop_var_type_block(body, vname, ctx)
              _ => ()
            }
          }
          if range_hint == @ir.U8 {
            // MoonBit has no `Byte` ranges: iterate `Int` and rebind the
            // Blood `u8` loop variable inside the body.
            byte_loop_var = Some(vname)
            buf.write_string("_bmoon_b")
          } else if block_uses_var(body, vname) {
            emit_pattern(buf, pat, ctx)
          } else {
            buf.write_char('_')
          }
        }
        _ => emit_pattern(buf, pat, ctx)
      }
      buf.write_string(" in ")
      match iter {
        Range(s_opt, e_opt, inc) =>
          if range_hint != @ir.Infer {
            if byte_loop_var is Some(_) {
              match s_opt {
                Some(x) => {
                  buf.write_char('(')
                  emit_expr_with_hint(buf, x, range_hint, indent, ctx, true)
                  buf.write_string(").to_int()")
                }
                None => buf.write_string("0")
              }
            } else {
              match s_opt {
                Some(x) =>
                  emit_expr_with_hint(buf, x, range_hint, indent, ctx, true)
                None => buf.write_string(emit_typed_int_lit("0", range_hint))
              }
            }
            if inc {
              buf.write_string("..=")
            } else {
              buf.write_string("..<")
            }
            match e_opt {
              Some(x) =>
                if byte_loop_var is Some(_) {
                  buf.write_char('(')
                  emit_expr_with_hint(buf, x, range_hint, indent, ctx, true)
                  buf.write_string(").to_int()")
                } else {
                  emit_expr_with_hint(buf, x, range_hint, indent, ctx, true)
                }
              None => ()
            }
          } else {
            emit_expr(buf, iter, indent, ctx)
          }
        _ => emit_expr(buf, iter, indent, ctx)
      }
      buf.write_string(" {\n")
      match byte_loop_var {
        Some(vname) => {
          emit_indent(buf, indent + 1)
          buf.write_string("let ")
          buf.write_string(escape_ident(vname))
          buf.write_string(" : Byte = @runtime.to_u8(_bmoon_b)\n")
        }
        None => ()
      }
      let loop_undo : Array[(String, @ir.TypeRef?)] = []
      match iter_elem_ty {
        Some(elem) => bind_pat_var_types_scoped(pat, elem, ctx, loop_undo)
        None => ()
      }
      match pat {
        PatIdent(vname, _) if range_hint != @ir.Infer =>
          scoped_var_set(ctx.var_types, loop_undo, vname, range_hint)
        _ => ()
      }
      let loop_ctx : EmitCtx = {
        ..ctx,
        loop_defer_depth: ctx.active_defers.length(),
      }
      emit_unit_block_stmts(buf, body, indent + 1, loop_ctx)
      restore_var_scope(ctx.var_types, loop_undo)
      emit_indent(buf, indent)
      buf.write_string("}\n")
    }
    Loop(_, body) => {
      emit_indent(buf, indent)
      buf.write_string("while true {\n")
      let lp_ctx : EmitCtx = {
        ..ctx,
        loop_defer_depth: ctx.active_defers.length(),
      }
      emit_block_stmts(buf, body, indent + 1, lp_ctx)
      emit_indent(buf, indent)
      buf.write_string("}\n")
    }
    ExprStmt(e) => {
      emit_indent(buf, indent)
      emit_expr(buf, e, indent, ctx)
      buf.write_char('\n')
    }
  }
}

///|
fn pattern_enum_hint_for_type(ty : @ir.TypeRef, ctx : EmitCtx) -> String {
  match resolve_alias_type(ty, ctx) {
    @ir.Option(inner) => pattern_enum_hint_for_type(inner, ctx)
    other => enum_hint_from_type(other, ctx)
  }
}

///|
fn variant_field_type(
  owner : String,
  variant : String,
  idx : Int32,
  fname : String?,
  ctx : EmitCtx,
) -> @ir.TypeRef {
  if owner.length() == 0 {
    return @ir.Infer
  }
  match fname {
    Some(f) =>
      match
        ctx.enum_variant_record_field_types.get(
          owner + "::" + variant + "." + f,
        ) {
        Some(t) => t
        None =>
          match ctx.error_field_types.get(variant + "." + f) {
            Some(t) => t
            None => @ir.Infer
          }
      }
    None =>
      match ctx.enum_variant_types.get(owner + "::" + variant) {
        Some(ts) => if idx < ts.length() { ts[idx] } else { @ir.Infer }
        None =>
          match ctx.enum_variant_record_fields.get(owner + "::" + variant) {
            Some(rfs) =>
              if idx < rfs.length() {
                match
                  ctx.enum_variant_record_field_types.get(
                    owner + "::" + variant + "." + rfs[idx],
                  ) {
                  Some(t) => t
                  None => @ir.Infer
                }
              } else {
                @ir.Infer
              }
            None => @ir.Infer
          }
      }
  }
}

///|
fn emit_pattern_scoped(
  buf : StringBuilder,
  pat : @ir.Pattern,
  ty : @ir.TypeRef,
  ctx : EmitCtx,
) -> Unit {
  let prev = ctx.pat_enum_hint.val
  let h = pattern_enum_hint_for_type(ty, ctx)
  if h.length() > 0 {
    ctx.pat_enum_hint.val = h
  }
  emit_pattern(buf, pat, ctx)
  ctx.pat_enum_hint.val = prev
}

///|
fn emit_pattern(buf : StringBuilder, pat : @ir.Pattern, ctx : EmitCtx) -> Unit {
  match pat {
    PatWildcard => buf.write_char('_')
    PatRest => buf.write_string("..")
    PatIdent(name, _) =>
      if name == "NotFound" && !ctx.struct_defs.contains("NotFound") {
        ctx.uses_runtime.val = true
        buf.write_string("@runtime.NotFound")
      } else if starts_with_upper(name) && ctx.error_types.contains(name) {
        let en = escape_type_name(name)
        buf.write_string(en + "::" + en)
      } else {
        buf.write_string(escape_ident(name))
      }
    PatLiteral(e) => emit_expr(buf, e, 0, ctx)
    PatVariant(enum_name, variant_name, args, fields, has_rest) => {
      let is_unit_runtime_err = (
          enum_name == "std" || enum_name.has_prefix("std.")
        ) &&
        variant_name == "DivByZero"
      if enum_name == "std" || enum_name.has_prefix("std.") {
        buf.write_string("@runtime.")
      } else if enum_name.length() == 0 &&
        variant_name == "NotFound" &&
        !ctx.struct_defs.contains("NotFound") {
        buf.write_string("@runtime.NotFound")
        return
      } else if enum_name == "Ordering" || enum_name == "std.cmp.Ordering" {
        buf.write_string("@runtime.Ordering::")
      } else if enum_name.length() > 0 {
        match ctx.pkg_imports.get(enum_name) {
          Some(alias_name) => {
            if alias_name.length() > 0 {
              buf.write_string(alias_name)
              buf.write_char('.')
            }
            buf.write_string(escape_type_name(variant_name))
            if is_unit_runtime_err {
              return
            }
            if args.length() > 0 {
              buf.write_char('(')
              for i = 0; i < args.length(); i = i + 1 {
                if i > 0 {
                  buf.write_string(", ")
                }
                let fty = variant_field_type(
                  enum_name,
                  variant_name,
                  i,
                  None,
                  ctx,
                )
                emit_pattern_scoped(buf, args[i], fty, ctx)
              }
              buf.write_char(')')
            } else if fields.length() > 0 || has_rest {
              buf.write_char('(')
              for i = 0; i < fields.length(); i = i + 1 {
                if i > 0 {
                  buf.write_string(", ")
                }
                buf.write_string(escape_ident(fields[i].0))
                buf.write_string("=")
                let fty = variant_field_type(
                  enum_name,
                  variant_name,
                  i,
                  Some(fields[i].0),
                  ctx,
                )
                emit_pattern_scoped(buf, fields[i].1, fty, ctx)
              }
              if has_rest {
                if fields.length() > 0 {
                  buf.write_string(", ")
                }
                buf.write_string("..")
              }
              buf.write_char(')')
            }
            return
          }
          None => {
            buf.write_string(
              escape_type_name(
                rewrite_pkg_qualified(enum_name, ctx.pkg_imports, Map([])),
              ),
            )
            buf.write_string("::")
          }
        }
      }
      let mut owner = enum_name
      if owner.length() == 0 && args.length() > 0 {
        match resolve_variant_owner(variant_name, args.length(), ctx) {
          Some(o) => owner = o
          None => ()
        }
      }
      if owner.length() == 0 && ctx.pat_enum_hint.val.length() > 0 {
        match ctx.enum_variants.get(ctx.pat_enum_hint.val) {
          Some(vs) =>
            if vs.contains(variant_name) {
              owner = ctx.pat_enum_hint.val
            }
          None => ()
        }
      }
      if owner.length() == 0 && args.length() > 0 {
        let found = Ref("")
        let count = Ref(0)
        ctx.enum_variants.each(fn(en, vs) {
          if vs.contains(variant_name) {
            match ctx.enum_variant_record_fields.get(en + "::" + variant_name) {
              Some(rfs) =>
                if rfs.length() == args.length() {
                  let mut ok = true
                  for i = 0; i < args.length(); i = i + 1 {
                    match args[i] {
                      @ir.PatIdent(n, _) => if n != rfs[i] { ok = false }
                      _ => ok = false
                    }
                  }
                  if ok {
                    found.val = en
                    count.val = count.val + 1
                  }
                }
              None => ()
            }
          }
        })
        if count.val == 1 {
          owner = found.val
        }
      }
      if enum_name.length() == 0 && owner.length() > 0 {
        buf.write_string(escape_type_name(owner))
        buf.write_string("::")
      }
      buf.write_string(
        if enum_name.length() == 0 &&
          owner.length() == 0 &&
          ctx.error_types.contains(variant_name) {
          let en = escape_type_name(variant_name)
          en + "::" + en
        } else if owner.length() > 0 || enum_name.length() > 0 {
          variant_name
        } else if ctx.error_types.contains(variant_name) {
          escape_type_name(variant_name)
        } else {
          variant_name
        },
      )
      if is_unit_runtime_err {
        return
      }
      if args.length() > 0 {
        let rfs = if owner.length() > 0 {
          ctx.enum_variant_record_fields.get(owner + "::" + variant_name)
        } else {
          None
        }
        let single_fld = if args.length() == 1 && owner.length() > 0 {
          ctx.enum_variant_single_field.get(owner + "::" + variant_name)
        } else {
          None
        }
        buf.write_char('(')
        match rfs {
          Some(fs) if fs.length() == args.length() =>
            for i = 0; i < args.length(); i = i + 1 {
              if i > 0 {
                buf.write_string(", ")
              }
              buf.write_string(escape_ident(fs[i]))
              buf.write_string("=")
              emit_pattern_scoped(
                buf,
                args[i],
                variant_field_type(owner, variant_name, i, Some(fs[i]), ctx),
                ctx,
              )
            }
          _ =>
            match single_fld {
              Some(fname) => {
                buf.write_string(escape_ident(fname))
                buf.write_char('=')
                emit_pattern_scoped(
                  buf,
                  args[0],
                  variant_field_type(owner, variant_name, 0, Some(fname), ctx),
                  ctx,
                )
              }
              None =>
                for i = 0; i < args.length(); i = i + 1 {
                  if i > 0 {
                    buf.write_string(", ")
                  }
                  emit_pattern_scoped(
                    buf,
                    args[i],
                    variant_field_type(owner, variant_name, i, None, ctx),
                    ctx,
                  )
                }
            }
        }
        buf.write_char(')')
      } else if args.length() == 0 &&
        fields.length() == 0 &&
        (
          (owner == "Option" && variant_name == "Some") ||
          (owner == "Result" && (variant_name == "Ok" || variant_name == "Err")) ||
          (
            owner.length() > 0 &&
            ctx.enum_variant_types.contains(owner + "::" + variant_name)
          )
        ) {
        buf.write_string("(_)")
      } else if fields.length() > 0 || has_rest {
        buf.write_char('(')
        for i = 0; i < fields.length(); i = i + 1 {
          if i > 0 {
            buf.write_string(", ")
          }
          buf.write_string(escape_ident(fields[i].0))
          buf.write_string("=")
          emit_pattern_scoped(
            buf,
            fields[i].1,
            variant_field_type(owner, variant_name, i, Some(fields[i].0), ctx),
            ctx,
          )
        }
        if has_rest {
          if fields.length() > 0 {
            buf.write_string(", ")
          }
          buf.write_string("..")
        }
        buf.write_char(')')
      }
    }
    PatTuple(ps) => {
      buf.write_char('(')
      for i = 0; i < ps.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        emit_pattern(buf, ps[i], ctx)
      }
      buf.write_char(')')
    }
    PatArray(ps) => {
      buf.write_char('[')
      for i = 0; i < ps.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        emit_pattern(buf, ps[i], ctx)
      }
      buf.write_char(']')
    }
    PatRange(s, e, inc) => {
      match s {
        Some(x) => emit_expr(buf, x, 0, ctx)
        None => ()
      }
      if inc {
        buf.write_string("..=")
      } else {
        buf.write_string("..<")
      }
      match e {
        Some(x) => emit_expr(buf, x, 0, ctx)
        None => ()
      }
    }
    PatOr(ps) =>
      for i = 0; i < ps.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(" | ")
        }
        emit_pattern(buf, ps[i], ctx)
      }
  }
}

///|
fn blood_type_size_align(ty : @ir.TypeRef, ctx : EmitCtx) -> (Int32, Int32) {
  match ty {
    Unit | Never => (0, 1)
    Bool | U8 | I8 => (1, 1)
    U16 | I16 => (2, 2)
    U32 | I32 | F32 | Char => (4, 4)
    U64 | I64 | F64 => (8, 8)
    Str | Array(_) | Fn(_, _, _, _) => (16, 8)
    Ref(_) => (8, 8)
    FixedArray(elem, n_str) => {
      let (es, ea) = blood_type_size_align(elem, ctx)
      let mut n = 0
      for ch in n_str {
        if ch >= '0' && ch <= '9' {
          n = n * 10 + (ch.to_int() - '0'.to_int())
        }
      }
      (es * n, ea)
    }
    Named(sname, _) => {
      let local_name = rewrite_pkg_qualified(sname, ctx.pkg_imports, Map([]))
      if ctx.enum_defs.contains(local_name) {
        return (1, 1)
      }
      match ctx.struct_defs.get(local_name) {
        Some(sd) => {
          let mut off = 0
          let mut max_a = 1
          for fd in sd.fields {
            let (fs, fa) = blood_type_size_align(fd.ty, ctx)
            if fa > max_a {
              max_a = fa
            }
            if fa > 1 {
              let rem = off % fa
              if rem != 0 {
                off = off + (fa - rem)
              }
            }
            off = off + fs
          }
          if max_a > 1 {
            let rem = off % max_a
            if rem != 0 {
              off = off + (max_a - rem)
            }
          }
          (off, max_a)
        }
        None => (8, 8)
      }
    }
    _ => (8, 8)
  }
}

///|
fn emit_buf_copy_source(
  buf : StringBuilder,
  e : @ir.Expr,
  indent : Int32,
  ctx : EmitCtx,
) -> Unit {
  let ty = resolve_alias_type(infer_expr_type(e, ctx), ctx)
  match (e, ty) {
    (@ir.BytesLit(_), _) => {
      buf.write_string("@runtime.to_byte_array(")
      emit_expr(buf, e, indent, ctx)
      buf.write_char(')')
    }
    (_, @ir.Slice(_)) => {
      buf.write_char('(')
      emit_expr(buf, e, indent, ctx)
      buf.write_string(").to_owned()")
    }
    (_, @ir.FixedArray(_, _)) => {
      buf.write_string("Array::from_fixed_array(")
      emit_expr(buf, e, indent, ctx)
      buf.write_char(')')
    }
    (_, @ir.Str)
    | (_, @ir.Named("std.bytes.Bytes", _))
    | (_, @ir.Named("std.bytes.BytesBuf", _)) => {
      buf.write_string("@runtime.to_byte_array(")
      emit_expr(buf, e, indent, ctx)
      buf.write_char(')')
    }
    _ => emit_expr(buf, e, indent, ctx)
  }
}

///|
fn emit_call_arg(
  buf : StringBuilder,
  a : @ir.CallArg,
  needs_byte_array : Bool,
  expected_ty : @ir.TypeRef,
  indent : Int32,
  ctx : EmitCtx,
) -> Unit {
  let prev_hint = ctx.expr_enum_hint.val
  let hint_en = enum_hint_from_type(expected_ty, ctx)
  if hint_en.length() > 0 {
    ctx.expr_enum_hint.val = hint_en
  }
  match a.label {
    Some(lbl) => {
      buf.write_string(escape_ident(lbl))
      buf.write_char('=')
    }
    None => ()
  }
  if needs_byte_array {
    match a.value {
      @ir.ArrayLit(es) if es.length() == 0 => {
        buf.write_string("([] : Array[Byte])")
        ctx.expr_enum_hint.val = prev_hint
        return
      }
      _ => ()
    }
    buf.write_string("@runtime.to_byte_array(")
    match a.value {
      @ir.If(_, _, _) | @ir.Match(_, _) =>
        emit_expr_with_hint(buf, a.value, @ir.Slice(@ir.U8), indent, ctx, false)
      _ => emit_expr(buf, a.value, indent, ctx)
    }
    buf.write_char(')')
  } else {
    let val_ty = infer_expr_type(a.value, ctx)
    match expected_ty {
      @ir.Slice(elem) | @ir.Named("MutArrayView", [elem]) =>
        if elem == @ir.U8 {
          buf.write_string("@runtime.to_byte_view(")
          emit_expr_with_hint(buf, a.value, expected_ty, indent, ctx, false)
          buf.write_char(')')
        } else {
          match (a.value, val_ty) {
            (@ir.BytesLit(_), _) | (_, @ir.Str) => {
              buf.write_string("@runtime.to_byte_array(")
              emit_expr(buf, a.value, indent, ctx)
              buf.write_string(").mut_view()")
            }
            (@ir.ArrayLit(_), _)
            | (@ir.If(_, _, _), _)
            | (@ir.Match(_, _), _) =>
              emit_expr_with_hint(buf, a.value, expected_ty, indent, ctx, false)
            _ =>
              match resolve_alias_type(val_ty, ctx) {
                @ir.Slice(_) | @ir.Named("MutArrayView", _) =>
                  emit_expr(buf, a.value, indent, ctx)
                _ => {
                  buf.write_char('(')
                  emit_expr(buf, a.value, indent, ctx)
                  buf.write_string(").mut_view()")
                }
              }
          }
        }
      @ir.Array(elem) =>
        match (a.value, val_ty) {
          (@ir.BytesLit(_), _) | (_, @ir.Str) => {
            buf.write_string("@runtime.to_byte_array(")
            emit_expr(buf, a.value, indent, ctx)
            buf.write_char(')')
          }
          (@ir.If(_, _, _), _) | (@ir.Match(_, _), _) => {
            buf.write_char('(')
            emit_expr_with_hint(
              buf,
              a.value,
              @ir.Slice(elem),
              indent,
              ctx,
              false,
            )
            buf.write_string(").to_owned()")
          }
          (_, @ir.FixedArray(_, _)) => {
            buf.write_string("Array::from_fixed_array(")
            emit_expr(buf, a.value, indent, ctx)
            buf.write_char(')')
          }
          (_, @ir.Slice(_)) | (_, @ir.Named("MutArrayView", _)) => {
            buf.write_char('(')
            emit_expr(buf, a.value, indent, ctx)
            buf.write_string(").to_owned()")
          }
          _ =>
            emit_expr_with_hint(buf, a.value, expected_ty, indent, ctx, false)
        }
      _ => emit_expr_with_hint(buf, a.value, expected_ty, indent, ctx, false)
    }
  }
  ctx.expr_enum_hint.val = prev_hint
}

///|
fn infer_error_from_call(callee : @ir.Expr, ctx : EmitCtx) -> String? {
  let key : String? = match callee {
    @ir.Var(n) => Some(n)
    @ir.Field(@ir.Var(t), m) => {
      // `Type.method(...)`: `t` names a type. Otherwise `t` is a local variable
      // and the receiver type must be inferred to find the method's errors.
      let type_key = t + "::" + m
      if ctx.fn_error_types.contains(type_key) {
        Some(type_key)
      } else {
        match infer_expr_type(@ir.Var(t), ctx) {
          @ir.Named(rty, _) =>
            Some(
              rewrite_pkg_qualified(rty, ctx.pkg_imports, Map([])) + "::" + m,
            )
          _ => Some(type_key)
        }
      }
    }
    @ir.Field(recv, m) =>
      match infer_expr_type(recv, ctx) {
        @ir.Named(t, _) =>
          Some(rewrite_pkg_qualified(t, ctx.pkg_imports, Map([])) + "::" + m)
        _ => None
      }
    _ => None
  }
  match key {
    Some(k) =>
      match ctx.fn_error_types.get(k) {
        Some(errs) =>
          if errs.length() == 1 && ctx.error_types.contains(errs[0]) {
            Some(errs[0])
          } else {
            None
          }
        None => None
      }
    None => None
  }
}

///|
fn infer_error_from_expr(e : @ir.Expr, ctx : EmitCtx) -> String? {
  match e {
    @ir.Call(callee, _, args) =>
      match infer_error_from_call(callee, ctx) {
        Some(en) => Some(en)
        None => {
          let mut found : String? = infer_error_from_expr(callee, ctx)
          if found is None {
            for a in args {
              match infer_error_from_expr(a.value, ctx) {
                Some(en) => {
                  found = Some(en)
                  break
                }
                None => ()
              }
            }
          }
          found
        }
      }
    @ir.Propagate(inner) | @ir.Unary(_, inner) | @ir.Cast(inner, _) =>
      infer_error_from_expr(inner, ctx)
    @ir.Binary(_, a, b) =>
      match infer_error_from_expr(a, ctx) {
        Some(en) => Some(en)
        None => infer_error_from_expr(b, ctx)
      }
    @ir.Index(a, b) =>
      match infer_error_from_expr(a, ctx) {
        Some(en) => Some(en)
        None => infer_error_from_expr(b, ctx)
      }
    @ir.BlockExpr(b) => infer_error_from_block(b, ctx)
    @ir.If(c, tb, eb) =>
      match infer_error_from_expr(c, ctx) {
        Some(en) => Some(en)
        None =>
          match infer_error_from_block(tb, ctx) {
            Some(en) => Some(en)
            None =>
              match eb {
                Some(x) => infer_error_from_expr(x, ctx)
                None => None
              }
          }
      }
    @ir.Match(s, arms) =>
      match infer_error_from_expr(s, ctx) {
        Some(en) => Some(en)
        None => {
          let mut found : String? = None
          for arm in arms {
            match infer_error_from_expr(arm.body, ctx) {
              Some(en) => {
                found = Some(en)
                break
              }
              None => ()
            }
          }
          found
        }
      }
    @ir.TryCatch(b, arms) =>
      match infer_error_from_block(b, ctx) {
        Some(en) => Some(en)
        None => {
          let mut found : String? = None
          for arm in arms {
            match infer_error_from_expr(arm.body, ctx) {
              Some(en) => {
                found = Some(en)
                break
              }
              None => ()
            }
          }
          found
        }
      }
    _ => None
  }
}

///|
fn infer_error_from_block(blk : @ir.Block, ctx : EmitCtx) -> String? {
  for stmt in blk.stmts {
    let e_opt : @ir.Expr? = match stmt {
      @ir.ExprStmt(e) => Some(e)
      @ir.Assign(_, _, rhs) => Some(rhs)
      @ir.Let(_, _, _, init, _) => init
      @ir.Return(e) => e
      @ir.TryFinally(_, b, _) =>
        match infer_error_from_block(b, ctx) {
          Some(en) => return Some(en)
          None => None
        }
      _ => None
    }
    match e_opt {
      Some(e) =>
        match infer_error_from_expr(e, ctx) {
          Some(en) => return Some(en)
          None => ()
        }
      None => ()
    }
  }
  None
}

///|
fn add_call_errors(
  callee : @ir.Expr,
  ctx : EmitCtx,
  out : Map[String, Bool],
) -> Unit {
  let key : String? = match callee {
    @ir.Var(n) => Some(n)
    @ir.Field(@ir.Var(t), m) => {
      let type_key = t + "::" + m
      if ctx.fn_error_types.contains(type_key) {
        Some(type_key)
      } else {
        match infer_expr_type(@ir.Var(t), ctx) {
          @ir.Named(rty, _) =>
            Some(
              rewrite_pkg_qualified(rty, ctx.pkg_imports, Map([])) + "::" + m,
            )
          _ => Some(type_key)
        }
      }
    }
    @ir.Field(recv, m) =>
      match infer_expr_type(recv, ctx) {
        @ir.Named(t, _) =>
          Some(rewrite_pkg_qualified(t, ctx.pkg_imports, Map([])) + "::" + m)
        _ => None
      }
    _ => None
  }
  match key {
    Some(k) =>
      match ctx.fn_error_types.get(k) {
        Some(errs) =>
          for er in errs {
            if ctx.error_types.contains(er) {
              out[er] = true
            }
          }
        None => ()
      }
    None => ()
  }
}

///|
fn collect_errors_expr(
  e : @ir.Expr,
  ctx : EmitCtx,
  out : Map[String, Bool],
) -> Unit {
  match e {
    @ir.Call(callee, _, args) => {
      add_call_errors(callee, ctx, out)
      collect_errors_expr(callee, ctx, out)
      for a in args {
        collect_errors_expr(a.value, ctx, out)
      }
    }
    @ir.Propagate(inner) | @ir.Unary(_, inner) | @ir.Cast(inner, _) =>
      collect_errors_expr(inner, ctx, out)
    @ir.IsPattern(inner, _) => collect_errors_expr(inner, ctx, out)
    @ir.Field(inner, _) | @ir.Assert(inner) | @ir.TryResult(inner) =>
      collect_errors_expr(inner, ctx, out)
    @ir.Raise(inner) | @ir.Perform(inner) => {
      out["__unknown_error__"] = true
      collect_errors_expr(inner, ctx, out)
    }
    @ir.ArrayLit(es) | @ir.TupleExpr(es) =>
      for x in es {
        collect_errors_expr(x, ctx, out)
      }
    @ir.ArrayRepeat(a, b) => {
      collect_errors_expr(a, ctx, out)
      collect_errors_expr(b, ctx, out)
    }
    @ir.Binary(_, a, b) | @ir.Index(a, b) => {
      collect_errors_expr(a, ctx, out)
      collect_errors_expr(b, ctx, out)
    }
    @ir.BlockExpr(b) => collect_errors_block(b, ctx, out)
    @ir.If(c, tb, eb) => {
      collect_errors_expr(c, ctx, out)
      collect_errors_block(tb, ctx, out)
      match eb {
        Some(x) => collect_errors_expr(x, ctx, out)
        None => ()
      }
    }
    @ir.Match(s, arms) => {
      collect_errors_expr(s, ctx, out)
      for arm in arms {
        collect_errors_expr(arm.body, ctx, out)
      }
    }
    @ir.TryCatch(b, arms) => {
      collect_errors_block(b, ctx, out)
      for arm in arms {
        collect_errors_expr(arm.body, ctx, out)
      }
    }
    _ => ()
  }
}

///|
fn collect_errors_block(
  blk : @ir.Block,
  ctx : EmitCtx,
  out : Map[String, Bool],
) -> Unit {
  for stmt in blk.stmts {
    match stmt {
      @ir.ExprStmt(e) | @ir.Assign(_, _, e) => collect_errors_expr(e, ctx, out)
      @ir.Let(_, _, _, init, _) =>
        match init {
          Some(e) => collect_errors_expr(e, ctx, out)
          None => ()
        }
      @ir.Return(e) | @ir.Break(_, e) =>
        match e {
          Some(x) => collect_errors_expr(x, ctx, out)
          None => ()
        }
      @ir.TryFinally(_, b, _) => collect_errors_block(b, ctx, out)
      _ => ()
    }
  }
}

///|
fn error_list_block(blk : @ir.Block, ctx : EmitCtx) -> Array[String] {
  let set : Map[String, Bool] = Map([])
  collect_errors_block(blk, ctx, set)
  let out : Array[String] = []
  set.each(fn(k, _) { out.push(k) })
  out
}

///|
fn error_list_expr(e : @ir.Expr, ctx : EmitCtx) -> Array[String] {
  let set : Map[String, Bool] = Map([])
  collect_errors_expr(e, ctx, set)
  let out : Array[String] = []
  set.each(fn(k, _) { out.push(k) })
  out
}

///|
fn emit_custom_result_catch(
  buf : StringBuilder,
  indent : Int32,
  ctx : EmitCtx,
  preferred : String?,
) -> Bool {
  let custom : Array[String] = []
  match preferred {
    Some(err) =>
      if ctx.error_types.contains(err) &&
        (ctx.enum_variants.contains(err) || ctx.struct_defs.contains(err)) {
        custom.push(err)
      }
    None => ()
  }
  if custom.length() != 1 {
    return false
  }
  let en = custom[0]
  let esc = escape_type_name(en)
  match ctx.enum_variants.get(en) {
    Some(variants) =>
      for v in variants {
        emit_indent(buf, indent)
        buf.write_string(esc + "::" + v)
        if ctx.enum_variant_has_payload.contains(en + "::" + v) {
          buf.write_string("(..)")
        }
        buf.write_string(" as _e => Result::Err(_e)\n")
      }
    None => {
      emit_indent(buf, indent)
      buf.write_string(esc + "::" + esc)
      if ctx.error_has_payload.contains(en) {
        buf.write_string("(..)")
      }
      buf.write_string(" as _e => Result::Err(_e)\n")
    }
  }
  emit_indent(buf, indent)
  if ctx.in_try_catch {
    buf.write_string("_bmoon_err => raise _bmoon_err\n")
  } else {
    buf.write_string("_ => abort(\"uncaught error\")\n")
  }
  true
}

///|
///|
/// Type-directed fallback for ambiguous positional shorthand enum constructors
/// (e.g. `.Table(out)` where two enums both have a single-field `Table`).
fn resolve_variant_owner_by_arg_types(
  vn : String,
  args : Array[@ir.CallArg],
  ctx : EmitCtx,
) -> String? {
  let found : Ref[String] = Ref("")
  let count : Ref[Int32] = Ref(0)
  ctx.enum_variants.each(fn(en, vs) {
    if vs.contains(vn) {
      match ctx.enum_variant_record_fields.get(en + "::" + vn) {
        Some(rfs) =>
          if rfs.length() == args.length() {
            let mut ok = true
            for i = 0; i < args.length(); i = i + 1 {
              let at = infer_expr_type(args[i].value, ctx)
              if at == @ir.Infer {
                continue
              }
              match
                ctx.enum_variant_record_field_types.get(
                  en + "::" + vn + "." + rfs[i],
                ) {
                Some(ft) =>
                  if ft != @ir.Infer && ft != at {
                    ok = false
                  }
                None => ok = false
              }
            }
            if ok {
              found.val = en
              count.val = count.val + 1
            }
          }
        None => ()
      }
    }
  })
  if count.val == 1 {
    Some(found.val)
  } else {
    None
  }
}

///|
fn resolve_variant_owner(vn : String, argc : Int32, ctx : EmitCtx) -> String? {
  let found : Ref[String] = Ref("")
  let count : Ref[Int32] = Ref(0)
  ctx.enum_variants.each(fn(en, vs) {
    if vs.contains(vn) {
      match ctx.enum_variant_record_fields.get(en + "::" + vn) {
        Some(rfs) =>
          if rfs.length() == argc {
            found.val = en
            count.val = count.val + 1
          }
        None => ()
      }
    }
  })
  if count.val == 1 {
    Some(found.val)
  } else {
    None
  }
}

///|
///|
/// Heuristic for Blood's bidirectional integer literal typing: `for i in 0..n`
/// gives `i` the type its body uses it as. When the range bounds are untyped
/// numeric literals the loop variable defaults to MoonBit `Int`; if the body
/// uses it where a `UInt64` is required, emit the range with `UInt64` bounds.
fn loop_var_used_as_u64_block(blk : @ir.Block, name : String, ctx : EmitCtx) -> Bool {
  for stmt in blk.stmts {
    match stmt {
      @ir.ExprStmt(e) =>
        if loop_var_used_as_u64_expr(e, name, ctx) {
          return true
        }
      @ir.Assign(_, _, e) =>
        if loop_var_used_as_u64_expr(e, name, ctx) {
          return true
        }
      @ir.Let(_, _, ty, init, _) => {
        match init {
          Some(init) => {
            if ty == @ir.U64 && expr_mentions_var(init, name) {
              return true
            }
            if loop_var_used_as_u64_expr(init, name, ctx) {
              return true
            }
          }
          None => ()
        }
      }
      @ir.Return(Some(e)) =>
        if loop_var_used_as_u64_expr(e, name, ctx) {
          return true
        }
      @ir.While(_, c, b) =>
        if loop_var_used_as_u64_expr(c, name, ctx) ||
          loop_var_used_as_u64_block(b, name, ctx) {
          return true
        }
      @ir.WhileLet(_, _, c, b) =>
        if loop_var_used_as_u64_expr(c, name, ctx) ||
          loop_var_used_as_u64_block(b, name, ctx) {
          return true
        }
      @ir.For(_, _, it, b) =>
        if loop_var_used_as_u64_expr(it, name, ctx) ||
          loop_var_used_as_u64_block(b, name, ctx) {
          return true
        }
      @ir.Loop(_, b) =>
        if loop_var_used_as_u64_block(b, name, ctx) {
          return true
        }
      @ir.TryFinally(_, b, _) =>
        if loop_var_used_as_u64_block(b, name, ctx) {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
fn expr_mentions_var(e : @ir.Expr, name : String) -> Bool {
  match e {
    Var(v) => v == name
    Binary(_, a, b) | Index(a, b) | ArrayRepeat(a, b) =>
      expr_mentions_var(a, name) || expr_mentions_var(b, name)
    Unary(_, x) | Field(x, _) | Cast(x, _) | IsPattern(x, _) | TryResult(x) =>
      expr_mentions_var(x, name)
    Call(callee, _, args) => {
      let mut hit = expr_mentions_var(callee, name)
      for a in args {
        if expr_mentions_var(a.value, name) {
          hit = true
        }
      }
      hit
    }
    _ => false
  }
}

///|
fn loop_var_used_as_u64_expr(e : @ir.Expr, name : String, ctx : EmitCtx) -> Bool {
  match e {
    Binary(_, a, b) => {
      let ta = infer_expr_type(a, ctx)
      let tb = infer_expr_type(b, ctx)
      if (a is @ir.Var(v) && v == name && tb == @ir.U64) ||
        (b is @ir.Var(v) && v == name && ta == @ir.U64) {
        return true
      }
      loop_var_used_as_u64_expr(a, name, ctx) ||
      loop_var_used_as_u64_expr(b, name, ctx)
    }
    Call(callee, _, args) => {
      let ptypes : Array[@ir.TypeRef]? = match callee {
        @ir.Var(fname) => ctx.fn_param_types.get(fname)
        @ir.Field(@ir.Var(recv), m) => ctx.fn_param_types.get(recv + "::" + m)
        _ => None
      }
      for i = 0; i < args.length(); i = i + 1 {
        if expr_mentions_var(args[i].value, name) {
          match ptypes {
            Some(pt) =>
              if i < pt.length() && pt[i] == @ir.U64 {
                return true
              }
            None => ()
          }
        }
      }
      for a in args {
        if loop_var_used_as_u64_expr(a.value, name, ctx) {
          return true
        }
      }
      false
    }
    Unary(_, x) | Field(x, _) => loop_var_used_as_u64_expr(x, name, ctx)
    Range(a, b, _) =>
      (match a {
        Some(x) => loop_var_used_as_u64_expr(x, name, ctx)
        None => false
      }) ||
      (match b {
        Some(x) => loop_var_used_as_u64_expr(x, name, ctx)
        None => false
      })
    BlockExpr(b) => loop_var_used_as_u64_block(b, name, ctx)
    _ => false
  }
}

///|
fn emit_expr(
  buf : StringBuilder,
  expr : @ir.Expr,
  indent : Int32,
  ctx : EmitCtx,
) -> Unit {
  match expr {
    IntLit(s) => buf.write_string(emit_int_lit(s))
    FloatLit(s) => buf.write_string(emit_float_lit(s))
    StringLit(s) => {
      buf.write_char('"')
      buf.write_string(sanitize_mbt_str_lit(s))
      buf.write_char('"')
    }
    StringInterp(parts) => {
      buf.write_string("{ let _sb = StringBuilder(); ")
      for p in parts {
        match p {
          InterpLit(s) => {
            buf.write_string("_sb.write_string(\"")
            buf.write_string(sanitize_mbt_str_lit(s))
            buf.write_string("\"); ")
          }
          InterpExpr(e) => {
            buf.write_string("_sb.write_string(Show::to_string(")
            emit_expr(buf, e, indent, ctx)
            buf.write_string(")); ")
          }
        }
      }
      buf.write_string("_sb.to_string() }")
    }
    BytesLit(s) => {
      buf.write_string("b\"")
      buf.write_string(s)
      buf.write_char('"')
    }
    CharLit(s) =>
      match char_lit_to_int_str(s) {
        Some(num) => buf.write_string(num)
        None => {
          buf.write_char('\'')
          buf.write_string(s)
          buf.write_char('\'')
        }
      }
    BoolLit(b) => buf.write_string(if b { "true" } else { "false" })
    UnitLit => buf.write_string("()")
    Var(name) => {
      let emitted_name = if ctx.var_types.contains(name) {
        name
      } else {
        match ctx.fn_view_aliases.get(name) {
          Some(vk) => vk
          None => name
        }
      }
      match ctx.renamed_consts.get(emitted_name) {
        Some(renamed) => buf.write_string(renamed)
        None => buf.write_string(escape_ident(emitted_name))
      }
      if ctx.ref_params.contains(name) {
        buf.write_string(".val")
      }
    }
    EnumCtor(enum_name, variant_name) => {
      if enum_name == "Ordering" || enum_name == "std.cmp.Ordering" {
        buf.write_string("@runtime.Ordering::")
      } else if enum_name.length() > 0 {
        buf.write_string(
          escape_type_name(
            rewrite_pkg_qualified(enum_name, ctx.pkg_imports, Map([])),
          ),
        )
        buf.write_string("::")
      }
      buf.write_string(
        if enum_name.length() == 0 && ctx.error_types.contains(variant_name) {
          let en = escape_type_name(variant_name)
          en + "::" + en
        } else if ctx.error_types.contains(variant_name) {
          escape_type_name(variant_name)
        } else {
          variant_name
        },
      )
    }
    Unary(op, inner) =>
      if op == "mut" || op == "&" || op == "&mut" || op == "*" {
        emit_expr(buf, inner, indent, ctx)
      } else if op == "~" {
        buf.write_string("@runtime.bit_not(")
        emit_expr(buf, inner, indent, ctx)
        buf.write_char(')')
      } else if op == "!" &&
        (match infer_expr_type(inner, ctx) {
          @ir.U8
          | @ir.U16
          | @ir.U32
          | @ir.U64
          | @ir.I8
          | @ir.I16
          | @ir.I32
          | @ir.I64
          | @ir.Named("simd", _) => true
          _ => false
        }) {
        match infer_expr_type(inner, ctx) {
          @ir.Named("simd", [@ir.Bool, _]) => {
            buf.write_string("@runtime.simd_mask_not(")
            emit_expr(buf, inner, indent, ctx)
            buf.write_char(')')
          }
          _ => {
            buf.write_string("@runtime.bit_not(")
            emit_expr(buf, inner, indent, ctx)
            buf.write_char(')')
          }
        }
      } else {
        buf.write_string(op)
        match inner {
          Var(_)
          | IntLit(_)
          | FloatLit(_)
          | BoolLit(_)
          | Field(_, _)
          | Call(_, _, _)
          | Index(_, _) => emit_expr(buf, inner, indent, ctx)
          _ => {
            buf.write_char('(')
            emit_expr(buf, inner, indent, ctx)
            buf.write_char(')')
          }
        }
      }
    Binary(op, lhs, rhs) => {
      if op == "=" ||
        op == "+=" ||
        op == "-=" ||
        op == "*=" ||
        op == "/=" ||
        op == "%=" {
        buf.write_string("{ ")
        emit_expr(buf, lhs, indent, ctx)
        buf.write_char(' ')
        buf.write_string(op)
        buf.write_char(' ')
        emit_expr(buf, rhs, indent, ctx)
        buf.write_string(" }")
        return
      }
      let lt_pre = infer_expr_type(lhs, ctx)
      let rt_pre = infer_expr_type(rhs, ctx)
      if op == "==" || op == "!=" {
        let lta = resolve_alias_type(lt_pre, ctx)
        let rta = resolve_alias_type(rt_pre, ctx)
        let lslice = match lta {
          @ir.Slice(_) | @ir.Named("MutArrayView", _) => true
          _ => false
        }
        let rslice = match rta {
          @ir.Slice(_) | @ir.Named("MutArrayView", _) => true
          _ => false
        }
        let larr = match lta {
          @ir.Array(_) | @ir.Named("Array", _) => true
          _ => false
        }
        let rarr = match rta {
          @ir.Array(_) | @ir.Named("Array", _) => true
          _ => false
        }
        if larr && rslice {
          buf.write_char('(')
          emit_operand_expr(buf, lhs, indent, ctx)
          buf.write_string(").mut_view() ")
          buf.write_string(op)
          buf.write_char(' ')
          emit_operand_expr(buf, rhs, indent, ctx)
          return
        }
        if lslice && rarr {
          emit_operand_expr(buf, lhs, indent, ctx)
          buf.write_string(" ")
          buf.write_string(op)
          buf.write_string(" (")
          emit_operand_expr(buf, rhs, indent, ctx)
          buf.write_string(").mut_view()")
          return
        }
      }
      let simd_splat : String? = match lt_pre {
        @ir.Named("simd", [@ir.U8, @ir.Named("16", _)]) =>
          Some("@runtime.simd_u8x16_splat")
        @ir.Named("simd", [@ir.U8, @ir.Named("32", _)]) =>
          Some("@runtime.simd_u8x32_splat")
        @ir.Named("simd", [@ir.U16, @ir.Named("16", _)]) =>
          Some("@runtime.simd_u16x16_splat")
        _ =>
          match rt_pre {
            @ir.Named("simd", [@ir.U8, @ir.Named("16", _)]) =>
              Some("@runtime.simd_u8x16_splat")
            @ir.Named("simd", [@ir.U8, @ir.Named("32", _)]) =>
              Some("@runtime.simd_u8x32_splat")
            @ir.Named("simd", [@ir.U16, @ir.Named("16", _)]) =>
              Some("@runtime.simd_u16x16_splat")
            _ => None
          }
      }
      match simd_splat {
        Some(splat_fn) => {
          let lhs_is_simd = match lt_pre {
            @ir.Named("simd", _) => true
            _ => false
          }
          let rhs_is_simd = match rt_pre {
            @ir.Named("simd", _) => true
            _ => false
          }
          let simd_fn : String? = match op {
            "==" => Some("@runtime.simd_eq")
            "!=" => Some("@runtime.simd_ne")
            "<" => Some("@runtime.simd_lt")
            "<=" => Some("@runtime.simd_le")
            ">" => Some("@runtime.simd_gt")
            ">=" => Some("@runtime.simd_ge")
            ">>" => Some("@runtime.simd_shr")
            "<<" => Some("@runtime.simd_shl")
            _ => None
          }
          match simd_fn {
            Some(sf) => {
              buf.write_string(sf)
              buf.write_char('(')
              if lhs_is_simd {
                emit_expr(buf, lhs, indent, ctx)
              } else {
                buf.write_string(splat_fn)
                buf.write_char('(')
                emit_expr(buf, lhs, indent, ctx)
                buf.write_char(')')
              }
              buf.write_string(", ")
              if rhs_is_simd {
                emit_expr(buf, rhs, indent, ctx)
              } else {
                buf.write_string(splat_fn)
                buf.write_char('(')
                emit_expr(buf, rhs, indent, ctx)
                buf.write_char(')')
              }
              buf.write_char(')')
              return
            }
            None =>
              if op == "&" || op == "|" || op == "^" {
                buf.write_char('(')
                if lhs_is_simd {
                  emit_operand_expr(buf, lhs, indent, ctx)
                } else {
                  buf.write_string(splat_fn)
                  buf.write_char('(')
                  emit_expr(buf, lhs, indent, ctx)
                  buf.write_char(')')
                }
                buf.write_char(' ')
                buf.write_string(op)
                buf.write_char(' ')
                if rhs_is_simd {
                  emit_operand_expr(buf, rhs, indent, ctx)
                } else {
                  buf.write_string(splat_fn)
                  buf.write_char('(')
                  emit_expr(buf, rhs, indent, ctx)
                  buf.write_char(')')
                }
                buf.write_char(')')
                return
              }
          }
        }
        None => ()
      }
      buf.write_char('(')
      let lt_b = infer_expr_type(lhs, ctx)
      let rt_b = infer_expr_type(rhs, ctx)
      if (op == "&" || op == "|" || op == "^") &&
        (lt_b == @ir.U8 || rt_b == @ir.U8 || lt_b == @ir.U16 || rt_b == @ir.U16) {
        let use_u16 = lt_b == @ir.U16 || rt_b == @ir.U16
        buf.write_string(
          if use_u16 {
            "@runtime.to_u16("
          } else {
            "@runtime.to_u8("
          },
        )
        buf.write_string("@runtime.to_i32(")
        emit_expr(buf, lhs, indent, ctx)
        buf.write_string(") ")
        buf.write_string(op)
        buf.write_string(" @runtime.to_i32(")
        emit_expr(buf, rhs, indent, ctx)
        buf.write_string("))")
        buf.write_char(')')
        return
      }
      if op == "<<" || op == ">>" {
        emit_operand_expr(buf, lhs, indent, ctx)
        buf.write_char(' ')
        buf.write_string(op)
        buf.write_char(' ')
        buf.write_string("@runtime.to_i32(")
        emit_expr(buf, rhs, indent, ctx)
        buf.write_char(')')
      } else if op == "&&" {
        let ops : Array[@ir.Expr] = []
        flatten_and(@ir.Binary("&&", lhs, rhs), ops)
        let chain_undo : Array[(String, @ir.TypeRef?)] = []
        for i = 0; i < ops.length(); i = i + 1 {
          if i > 0 {
            buf.write_string(" && ")
          }
          let operand = ops[i]
          emit_operand_expr(buf, operand, indent, ctx)
          match operand {
            IsPattern(scrut, pat) =>
              bind_pat_var_types_scoped(
                pat,
                infer_expr_type(scrut, ctx),
                ctx,
                chain_undo,
              )
            _ => ()
          }
        }
        restore_var_scope(ctx.var_types, chain_undo)
      } else if op == "||" {
        emit_operand_expr(buf, lhs, indent, ctx)
        buf.write_string(" || ")
        emit_operand_expr(buf, rhs, indent, ctx)
      } else {
        let lt = resolve_alias_type(infer_expr_type(lhs, ctx), ctx)
        let rt = resolve_alias_type(infer_expr_type(rhs, ctx), ctx)
        let is_u8view = fn(t : @ir.TypeRef) -> Bool {
          match t {
            @ir.Slice(@ir.U8) | @ir.Named("MutArrayView", [@ir.U8]) => true
            _ => false
          }
        }
        let lhs_str = lt == @ir.Str ||
          (match lhs {
            @ir.BytesLit(_) => true
            _ => false
          })
        let rhs_str = rt == @ir.Str ||
          (match rhs {
            @ir.BytesLit(_) => true
            _ => false
          })
        if (op == "==" || op == "!=") &&
          ((is_u8view(lt) && rhs_str) || (lhs_str && is_u8view(rt))) {
          if op == "!=" {
            buf.write_string("!(")
          }
          buf.write_string("@runtime.bytes_eq(")
          emit_expr(buf, lhs, indent, ctx)
          buf.write_string(", ")
          emit_expr(buf, rhs, indent, ctx)
          buf.write_char(')')
          if op == "!=" {
            buf.write_char(')')
          }
          buf.write_char(')')
          return
        }
        if (op == "<" || op == "<=" || op == ">" || op == ">=") &&
          (lt == @ir.Str || rt == @ir.Str) {
          let cmp_fn = match op {
            "<" => "@runtime.str_lt("
            "<=" => "@runtime.str_le("
            ">" => "@runtime.str_gt("
            _ => "@runtime.str_ge("
          }
          buf.write_string(cmp_fn)
          emit_expr(buf, lhs, indent, ctx)
          buf.write_string(", ")
          emit_expr(buf, rhs, indent, ctx)
          buf.write_string("))")
          return
        }
        let is_cmp = op == "==" ||
          op == "!=" ||
          op == "<" ||
          op == "<=" ||
          op == ">" ||
          op == ">="
        if is_cmp &&
          (lt == @ir.U8 || lt == @ir.U16 || lt == @ir.U32) &&
          rt == @ir.U64 {
          buf.write_string("@runtime.to_u64(")
          emit_expr(buf, lhs, indent, ctx)
          buf.write_char(')')
        } else if is_cmp && (lt == @ir.U8 || lt == @ir.U16) && rt == @ir.U32 {
          buf.write_string("@runtime.to_u32(")
          emit_expr(buf, lhs, indent, ctx)
          buf.write_char(')')
        } else if is_cmp && lt == @ir.U8 && rt == @ir.U16 {
          buf.write_string("@runtime.to_u16(")
          emit_expr(buf, lhs, indent, ctx)
          buf.write_char(')')
        } else if (op == "==" || op == "!=") &&
          rt == @ir.Array(@ir.U8) &&
          (
            lt == @ir.Str ||
            (match lhs {
              @ir.BytesLit(_) => true
              _ => false
            })
          ) {
          buf.write_string("@runtime.to_byte_array(")
          emit_expr(buf, lhs, indent, ctx)
          buf.write_char(')')
        } else if lt == @ir.Infer && rt != @ir.Infer {
          emit_expr_with_hint(buf, lhs, rt, indent, ctx, true)
        } else {
          emit_operand_expr(buf, lhs, indent, ctx)
        }
        buf.write_char(' ')
        buf.write_string(op)
        buf.write_char(' ')
        if is_cmp &&
          lt == @ir.U64 &&
          (rt == @ir.U8 || rt == @ir.U16 || rt == @ir.U32) {
          buf.write_string("@runtime.to_u64(")
          emit_expr(buf, rhs, indent, ctx)
          buf.write_char(')')
        } else if is_cmp && lt == @ir.U32 && (rt == @ir.U8 || rt == @ir.U16) {
          buf.write_string("@runtime.to_u32(")
          emit_expr(buf, rhs, indent, ctx)
          buf.write_char(')')
        } else if is_cmp && lt == @ir.U16 && rt == @ir.U8 {
          buf.write_string("@runtime.to_u16(")
          emit_expr(buf, rhs, indent, ctx)
          buf.write_char(')')
        } else if (op == "==" || op == "!=") &&
          lt == @ir.Array(@ir.U8) &&
          (
            rt == @ir.Str ||
            (match rhs {
              @ir.BytesLit(_) => true
              _ => false
            })
          ) {
          buf.write_string("@runtime.to_byte_array(")
          emit_expr(buf, rhs, indent, ctx)
          buf.write_char(')')
        } else if rt == @ir.Infer && lt != @ir.Infer {
          emit_expr_with_hint(buf, rhs, lt, indent, ctx, true)
        } else {
          emit_operand_expr(buf, rhs, indent, ctx)
        }
      }
      buf.write_char(')')
    }
    Call(callee, type_args, args) => {
      let callee = rewrite_view_callee(callee, ctx)
      match callee {
        EnumCtor(en, vn) if en.length() > 0 &&
          args.length() == 1 &&
          args[0].label is None =>
          match ctx.enum_variant_single_field.get(en + "::" + vn) {
            Some(fname) => {
              buf.write_string(escape_type_name(en))
              buf.write_string("::")
              buf.write_string(vn)
              buf.write_char('(')
              buf.write_string(escape_ident(fname))
              buf.write_char('=')
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            None => ()
          }
        EnumCtor(en, vn) =>
          if args.length() > 0 {
            let owner = if en.length() > 0 && ctx.enum_defs.contains(en) {
              Some(en)
            } else {
              match resolve_variant_owner(vn, args.length(), ctx) {
                Some(o) => Some(o)
                None =>
                  match resolve_variant_owner_by_arg_types(vn, args, ctx) {
                    Some(o) => Some(o)
                    None =>
                      if ctx.expr_enum_hint.val.length() > 0 &&
                        ctx.enum_variants.get(ctx.expr_enum_hint.val)
                        is Some(vs) &&
                        vs.contains(vn) {
                        Some(ctx.expr_enum_hint.val)
                      } else {
                        None
                      }
                  }
              }
            }
            match owner {
              Some(o) =>
                match ctx.enum_variant_record_fields.get(o + "::" + vn) {
                  Some(rfs) =>
                    if rfs.length() == args.length() {
                      buf.write_string(escape_type_name(o))
                      buf.write_string("::")
                      buf.write_string(vn)
                      buf.write_char('(')
                      for i = 0; i < args.length(); i = i + 1 {
                        if i > 0 {
                          buf.write_string(", ")
                        }
                        buf.write_string(escape_ident(rfs[i]))
                        buf.write_string("=")
                        emit_expr(buf, args[i].value, indent, ctx)
                      }
                      buf.write_char(')')
                      return
                    }
                  None => ()
                }
              None => ()
            }
          }
        Var(vn) =>
          if args.length() > 0 && !ctx.fn_param_types.contains(vn) {
            let owner = match resolve_variant_owner(vn, args.length(), ctx) {
              Some(o) => Some(o)
              None =>
                match resolve_variant_owner_by_arg_types(vn, args, ctx) {
                  Some(o) => Some(o)
                  None =>
                    if ctx.expr_enum_hint.val.length() > 0 &&
                      ctx.enum_variants.get(ctx.expr_enum_hint.val)
                      is Some(vs) &&
                      vs.contains(vn) {
                      Some(ctx.expr_enum_hint.val)
                    } else {
                      None
                    }
                }
            }
            match owner {
              Some(o) =>
                match ctx.enum_variant_record_fields.get(o + "::" + vn) {
                  Some(rfs) =>
                    if rfs.length() == args.length() {
                      buf.write_string(escape_type_name(o))
                      buf.write_string("::")
                      buf.write_string(vn)
                      buf.write_char('(')
                      for i = 0; i < args.length(); i = i + 1 {
                        if i > 0 {
                          buf.write_string(", ")
                        }
                        buf.write_string(escape_ident(rfs[i]))
                        buf.write_string("=")
                        emit_expr(buf, args[i].value, indent, ctx)
                      }
                      buf.write_char(')')
                      return
                    }
                  None => ()
                }
              None => ()
            }
          }
        Field(Var(en), vn) if ctx.enum_defs.contains(en) =>
          match ctx.enum_variant_record_fields.get(en + "::" + vn) {
            Some(rfs) =>
              if rfs.length() == args.length() {
                buf.write_string(escape_type_name(en))
                buf.write_string("::")
                buf.write_string(vn)
                buf.write_char('(')
                for i = 0; i < args.length(); i = i + 1 {
                  if i > 0 {
                    buf.write_string(", ")
                  }
                  buf.write_string(escape_ident(rfs[i]))
                  buf.write_string("=")
                  emit_expr(buf, args[i].value, indent, ctx)
                }
                buf.write_char(')')
                return
              }
            None => ()
          }
        Field(Field(Var("std"), "slice"), "new") if args.length() == 2 => {
          ctx.uses_runtime.val = true
          buf.write_string("@runtime.slice_new(")
          emit_expr(buf, args[0].value, indent, ctx)
          buf.write_string(", ")
          if type_args.length() == 1 {
            emit_expr_with_hint(
              buf,
              args[1].value,
              type_args[0],
              indent,
              ctx,
              false,
            )
          } else {
            emit_expr(buf, args[1].value, indent, ctx)
          }
          buf.write_char(')')
          return
        }
        _ => ()
      }
      // Check std.* and Vec.* qualified calls
      match ir_expr_chain_parts(callee) {
        Some(parts) => {
          let dotted = join_dot(parts)
          if dotted == "std.json.decode" && args.length() == 1 {
            // Only std.json.decode<std.json.Value> is supported (validated in the
            // pipeline); decode to the real runtime JsonValue tree.
            ctx.uses_runtime.val = true
            buf.write_string("@runtime.json_decode_value(")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if dotted == "std.mem.size_of" && args.length() == 0 {
            let sz = if type_args.length() == 1 {
              blood_type_size_align(type_args[0], ctx).0
            } else {
              8
            }
            buf.write_string(sz.to_string() + "UL")
            return
          }
          if dotted == "std.slice.to_vec" && args.length() == 1 {
            match resolve_alias_type(infer_expr_type(args[0].value, ctx), ctx) {
              @ir.Array(_) => {
                emit_operand_expr(buf, args[0].value, indent, ctx)
                buf.write_string(".copy()")
              }
              @ir.FixedArray(elem, _) if resolve_alias_type(elem, ctx) != @ir.U8 => {
                buf.write_string("Array::from_fixed_array(")
                emit_expr(buf, args[0].value, indent, ctx)
                buf.write_char(')')
              }
              _ => {
                buf.write_string("@runtime.to_byte_array(")
                emit_expr(buf, args[0].value, indent, ctx)
                buf.write_char(')')
              }
            }
            return
          }
          if (dotted == "std.text.push_u64" || dotted == "std.text.push_i64") &&
            args.length() == 2 {
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(" = ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(" + (")
            emit_expr(buf, args[1].value, indent, ctx)
            buf.write_string(").to_string()")
            return
          }
          if dotted == "std.text.push_scalar" && args.length() == 2 {
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(" = ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(" + @runtime.text_from_scalar(")
            emit_expr(buf, args[1].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if dotted == "std.text.push_f64_shortest_compact" &&
            args.length() == 2 {
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(" = ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(" + @runtime.f64_to_shortest_compact(")
            emit_expr(buf, args[1].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if dotted == "std.mem.take" && args.length() == 1 {
            let empty_val = match infer_expr_type(args[0].value, ctx) {
              @ir.Array(_) => "[]"
              @ir.Str => "\"\""
              @ir.Named("std.bytes.Bytes", _) => "@runtime.BytesBuf::new()"
              _ => "[]"
            }
            buf.write_string("{ let _old = ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string("; ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(" = ")
            buf.write_string(empty_val)
            buf.write_string("; _old }")
            return
          }
          if dotted == "std.buf.slice_u8_mut" && args.length() == 3 {
            emit_operand_expr(buf, args[0].value, indent, ctx)
            buf.write_string(".mut_view(start=@runtime.to_i32(")
            emit_expr(buf, args[1].value, indent, ctx)
            buf.write_string("), end=@runtime.to_i32(")
            emit_expr(buf, args[2].value, indent, ctx)
            buf.write_string("))")
            return
          }
          if dotted == "std.mem.replace" && args.length() == 2 {
            buf.write_string("{ let _old = ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string("; ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(" = ")
            emit_expr(buf, args[1].value, indent, ctx)
            buf.write_string("; _old }")
            return
          }
          if dotted == "std.mem.swap" && args.length() == 2 {
            buf.write_string("{ let _tmp = ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string("; ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(" = ")
            emit_expr(buf, args[1].value, indent, ctx)
            buf.write_string("; ")
            emit_expr(buf, args[1].value, indent, ctx)
            buf.write_string(" = _tmp }")
            return
          }
          if dotted == "std.text.show" && args.length() == 1 {
            buf.write_string("Show::to_string(")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if dotted == "base.own" && args.length() == 1 {
            emit_expr(buf, args[0].value, indent, ctx)
            return
          }
          if dotted == "web.all_call" &&
            args.length() == 3 &&
            ctx.struct_defs.contains("Value") {
            let null_name = match ctx.renamed_consts.get("NULL") {
              Some(rn) => rn
              None => "c_NULL"
            }
            buf.write_string("@runtime.web_all_call(")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[1].value, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[2].value, indent, ctx)
            buf.write_string(", ")
            buf.write_string(null_name)
            buf.write_char(')')
            return
          }
          if dotted == "web.node_projection" &&
            args.length() == 3 &&
            ctx.struct_defs.contains("Value") {
            buf.write_string("(@runtime.web_node_projection(")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[1].value, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[2].value, indent, ctx)
            buf.write_string(") : Value)")
            return
          }
          if dotted == "dbg" &&
            args.length() == 1 &&
            !ctx.fn_param_types.contains("dbg") {
            buf.write_string("@runtime.dbg(")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if (dotted == "Vec.filled" || dotted == "std.buf.filled") &&
            args.length() == 2 {
            let elem_hint = if type_args.length() == 1 {
              type_args[0]
            } else {
              @ir.Infer
            }
            let val_ty = if elem_hint != @ir.Infer {
              elem_hint
            } else {
              infer_expr_type(args[1].value, ctx)
            }
            if is_plain_struct_type(val_ty, ctx) {
              buf.write_string("Array::makei((")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_string(").to_int(), fn(_) { (")
              emit_expr_with_hint(
                buf,
                args[1].value,
                elem_hint,
                indent,
                ctx,
                false,
              )
              buf.write_string(")._bmoon_copy() })")
            } else {
              buf.write_string("Array::make((")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_string(").to_int(), ")
              emit_expr_with_hint(
                buf,
                args[1].value,
                elem_hint,
                indent,
                ctx,
                false,
              )
              buf.write_char(')')
            }
            return
          }
          if (dotted == "Vec.new" || dotted == "Vec.new_linear") &&
            args.length() == 0 {
            buf.write_string("[]")
            return
          }
          if dotted == "Vec.with_capacity" && args.length() == 1 {
            buf.write_string("Array::new(capacity=(")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(").to_int())")
            return
          }
          if dotted == "std.buf.new" && args.length() == 0 {
            buf.write_string("[]")
            return
          }
          if dotted == "Vec.zeroed_u8" && args.length() == 1 {
            buf.write_string("Array::make((")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(").to_int(), b'\\x00')")
            return
          }
          if dotted == "Vec.with_capacity_u8" && args.length() == 1 {
            buf.write_string("Array::new(capacity=(")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(").to_int())")
            return
          }
          if dotted == "Map.new" && args.length() == 0 {
            buf.write_string("Map::new()")
            return
          }
          if dotted == "Box.new" && args.length() == 1 {
            buf.write_string("Ref(")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if dotted == "Map.with_capacity" && args.length() == 1 {
            buf.write_string("Map::new(capacity=(")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(").to_int())")
            return
          }
          if dotted == "Set.new" && args.length() == 0 {
            buf.write_string("Set::new()")
            return
          }
          if dotted == "Set.with_capacity" && args.length() == 1 {
            buf.write_string("Set::new(capacity=(")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(").to_int())")
            return
          }
          if dotted == "std.slice.copy_bytes" && args.length() == 2 {
            match args[0].value {
              @ir.Index(recv, @ir.Range(s_opt, e_opt, _)) => {
                buf.write_string("@runtime.slice_copy_bytes_range(")
                emit_expr(buf, recv, indent, ctx)
                buf.write_string(", ")
                match s_opt {
                  Some(s) => emit_expr(buf, s, indent, ctx)
                  None => buf.write_string("0UL")
                }
                buf.write_string(", ")
                match e_opt {
                  Some(e) => emit_expr(buf, e, indent, ctx)
                  None => {
                    buf.write_string("@runtime.len(")
                    emit_expr(buf, recv, indent, ctx)
                    buf.write_char(')')
                  }
                }
                buf.write_string(", ")
                emit_expr(buf, args[1].value, indent, ctx)
                buf.write_char(')')
                return
              }
              _ => {
                buf.write_string("@runtime.slice_copy_bytes(")
                emit_expr(buf, args[0].value, indent, ctx)
                buf.write_string(", ")
                emit_expr(buf, args[1].value, indent, ctx)
                buf.write_char(')')
                return
              }
            }
          }
          if dotted == "std.slice.sort_unstable_by" && args.length() == 2 {
            emit_operand_expr(buf, args[0].value, indent, ctx)
            buf.write_string(".sort_by(fn(_a, _b) { let _o = (")
            emit_expr(buf, args[1].value, indent, ctx)
            buf.write_string(
              ")(_a, _b); match _o { @runtime.Ordering::Less => -1; @runtime.Ordering::Greater => 1; _ => 0 } })",
            )
            return
          }
          match rewrite_std_callee(dotted) {
            Some(target) => {
              let num_hint : @ir.TypeRef = if dotted == "std.num.min" ||
                dotted == "std.num.max" ||
                dotted == "std.num.clamp" {
                let mut h = @ir.Infer
                for a in args {
                  let t = infer_expr_type(a.value, ctx)
                  if t != @ir.Infer {
                    h = t
                    break
                  }
                }
                h
              } else {
                @ir.Infer
              }
              let load_ann : String = match dotted {
                "std.bytes.load_u16_le" | "std.bytes.load_u16_be" => "(:"
                "std.bytes.load_u32_le" | "std.bytes.load_u32_be" => "(:"
                "std.bytes.load_u64_le" | "std.bytes.load_u64_be" => "(:"
                _ => ""
              }
              let _ = load_ann
              let load_ty : String = match dotted {
                "std.bytes.load_u16_le" | "std.bytes.load_u16_be" => "UInt16"
                "std.bytes.load_u32_le" | "std.bytes.load_u32_be" => "UInt"
                "std.bytes.load_u64_le" | "std.bytes.load_u64_be" => "UInt64"
                _ => ""
              }
              if load_ty.length() > 0 {
                buf.write_char('(')
              }
              buf.write_string(target)
              buf.write_char('(')
              for i = 0; i < args.length(); i = i + 1 {
                if i > 0 {
                  buf.write_string(", ")
                }
                if dotted == "std.buf.copy_from_slice" && i == 2 {
                  emit_buf_copy_source(buf, args[i].value, indent, ctx)
                } else if (
                    dotted == "std.enc.base64_decode_vec" ||
                    dotted == "std.enc.base64_str"
                  ) &&
                  i == 1 {
                  match args[i].value {
                    @ir.Var("Standard") | @ir.EnumCtor("", "Standard") =>
                      buf.write_string("@runtime.Base64Mode::Standard")
                    @ir.Var("Url") | @ir.EnumCtor("", "Url") =>
                      buf.write_string("@runtime.Base64Mode::Url")
                    @ir.Var("StandardNoPad")
                    | @ir.EnumCtor("", "StandardNoPad") =>
                      buf.write_string("@runtime.Base64Mode::StandardNoPad")
                    @ir.Var("UrlNoPad") | @ir.EnumCtor("", "UrlNoPad") =>
                      buf.write_string("@runtime.Base64Mode::UrlNoPad")
                    _ => emit_expr(buf, args[i].value, indent, ctx)
                  }
                } else if num_hint != @ir.Infer {
                  emit_expr_with_hint(
                    buf,
                    args[i].value,
                    num_hint,
                    indent,
                    ctx,
                    false,
                  )
                } else if is_byte_slice_std_arg(dotted, i) {
                  emit_expr_with_hint(
                    buf,
                    args[i].value,
                    @ir.Slice(@ir.U8),
                    indent,
                    ctx,
                    false,
                  )
                } else {
                  emit_expr(buf, args[i].value, indent, ctx)
                }
              }
              buf.write_char(')')
              if load_ty.length() > 0 {
                buf.write_string(" : ")
                buf.write_string(load_ty)
                buf.write_char(')')
              }
              return
            }
            None => ()
          }
        }
        None => ()
      }
      // Check method-call rewrites
      match callee {
        Field(recv, meth) => {
          let recv_ty0 = resolve_alias_type(infer_expr_type(recv, ctx), ctx)
          if meth == "copy" && args.length() == 0 {
            let recv_is_mut_view = match recv {
              @ir.Call(callee, _, _) =>
                match ir_expr_chain_parts(callee) {
                  Some(parts) => join_dot(parts).has_suffix("mut_view")
                  None => false
                }
              _ => false
            }
            if recv_is_mut_view {
              emit_operand_expr(buf, recv, indent, ctx)
              buf.write_string(".to_owned()")
              return
            }
            match recv_ty0 {
              @ir.Slice(_) | @ir.Named("MutArrayView", _) => {
                emit_operand_expr(buf, recv, indent, ctx)
                buf.write_string(".to_owned()")
                return
              }
              @ir.Infer => {
                let is_view = match recv {
                  @ir.Call(callee, _, _) =>
                    match ir_expr_chain_parts(callee) {
                      Some(parts) => join_dot(parts).has_suffix("mut_view")
                      None => false
                    }
                  _ => false
                }
                emit_operand_expr(buf, recv, indent, ctx)
                if is_view {
                  buf.write_string(".to_owned()")
                } else {
                  buf.write_string(".copy()")
                }
                return
              }
              _ => ()
            }
          }
          if meth == "view_of" && args.length() == 0 {
            match recv_ty0 {
              @ir.Slice(_) | @ir.Named("MutArrayView", _) => {
                emit_operand_expr(buf, recv, indent, ctx)
                return
              }
              _ => ()
            }
          }
          if meth == "push" && args.length() == 1 {
            match recv_ty0 {
              @ir.Array(elem) =>
                if enum_hint_from_type(elem, ctx).length() > 0 {
                  emit_operand_expr(buf, recv, indent, ctx)
                  buf.write_string(".push(")
                  emit_expr_with_hint(
                    buf,
                    args[0].value,
                    elem,
                    indent,
                    ctx,
                    false,
                  )
                  buf.write_char(')')
                  return
                }
              _ => ()
            }
          }
          if meth == "contains_str" && args.length() == 1 {
            emit_operand_expr(buf, recv, indent, ctx)
            buf.write_string(".contains(")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if recv_ty0 == @ir.Str && args.length() == 1 {
            if meth == "push_f64_shortest" {
              emit_operand_expr(buf, recv, indent, ctx)
              buf.write_string(" = ")
              emit_operand_expr(buf, recv, indent, ctx)
              buf.write_string(" + @runtime.f64_to_shortest_point_zero(")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "push_u64" || meth == "push_i64" {
              emit_operand_expr(buf, recv, indent, ctx)
              buf.write_string(" = ")
              emit_operand_expr(buf, recv, indent, ctx)
              buf.write_string(" + (")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_string(").to_string()")
              return
            }
            if meth == "push_byte" {
              emit_operand_expr(buf, recv, indent, ctx)
              buf.write_string(" = @runtime.str_push_byte(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr_with_hint(
                buf,
                args[0].value,
                @ir.U8,
                indent,
                ctx,
                false,
              )
              buf.write_char(')')
              return
            }
            if meth == "push_scalar" {
              emit_operand_expr(buf, recv, indent, ctx)
              buf.write_string(" = @runtime.text_append_scalar(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
          }
          if recv_ty0 == @ir.Array(@ir.U8) {
            if meth == "push_byte" && args.length() == 1 {
              buf.write_string("@runtime.bytes_push_byte(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "push_u16_le" && args.length() == 1 {
              buf.write_string("@runtime.bytes_push_u16_le(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "push_u16_be" && args.length() == 1 {
              buf.write_string("@runtime.bytes_push_u16_be(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "push_u32_le" && args.length() == 1 {
              buf.write_string("@runtime.bytes_push_u32_le(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "push_u24_be" && args.length() == 1 {
              buf.write_string("@runtime.bytes_push_u24_be(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "push_u32_be" && args.length() == 1 {
              buf.write_string("@runtime.bytes_push_u32_be(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "push_u64_le" && args.length() == 1 {
              buf.write_string("@runtime.bytes_push_u64_le(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "push_u64_be" && args.length() == 1 {
              buf.write_string("@runtime.bytes_push_u64_be(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "push_str" && args.length() == 1 {
              buf.write_string("@runtime.bytes_push_str(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "push_hex_decoded" && args.length() == 1 {
              buf.write_string("@runtime.bytes_push_hex_decoded(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "slice_u8" && args.length() == 2 {
              buf.write_string("@runtime.slice(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", @runtime.to_i32(")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_string("), @runtime.to_i32(")
              emit_expr(buf, args[1].value, indent, ctx)
              buf.write_string("))")
              return
            }
            if meth == "slice_u8_mut" && args.length() == 2 {
              emit_operand_expr(buf, recv, indent, ctx)
              buf.write_string(".mut_view(start=@runtime.to_i32(")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_string("), end=@runtime.to_i32(")
              emit_expr(buf, args[1].value, indent, ctx)
              buf.write_string("))")
              return
            }
            if meth == "view_of_mut" && args.length() == 0 {
              emit_expr(buf, recv, indent, ctx)
              return
            }
            if meth == "write_spare_u8" && args.length() == 2 {
              buf.write_string("@runtime.write_spare_u8(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[1].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "write_zeroed_u8" && args.length() == 2 {
              buf.write_string("@runtime.write_zeroed_u8(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[1].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "into_str" && args.length() == 0 {
              buf.write_string("@runtime.text_from_utf8_slice(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "into_str_lossy" && args.length() == 0 {
              buf.write_string("@runtime.text_from_utf8_lossy(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "consume" && args.length() == 1 {
              buf.write_string("@runtime.array_consume(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
          }
          if meth == "try_pop" && args.length() == 0 {
            buf.write_string("@runtime.vec_try_pop(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "view" && args.length() == 0 {
            let is_ref = match infer_expr_type(recv, ctx) {
              @ir.Ref(_) => true
              @ir.Infer => {
                let mut has_user_view = false
                ctx.fn_param_types.each(fn(k, _) {
                  if k.has_suffix("::view") {
                    has_user_view = true
                  }
                })
                !has_user_view
              }
              _ => false
            }
            if is_ref {
              emit_operand_expr(buf, recv, indent, ctx)
              buf.write_string(".val")
              return
            }
          }
          if meth == "ok" && args.length() == 0 {
            emit_operand_expr(buf, recv, indent, ctx)
            buf.write_string(".to_option()")
            return
          }
          if (meth == "len" || meth == "cap") && args.length() == 0 {
            let has_user_method = match infer_expr_type(recv, ctx) {
              @ir.Named(tname, _) => {
                let local_t = rewrite_pkg_qualified(
                  tname,
                  ctx.pkg_imports,
                  Map([]),
                )
                ctx.fn_param_types.contains(local_t + "::" + meth)
              }
              _ => false
            }
            if !has_user_method {
              buf.write_string("@runtime.")
              buf.write_string(if meth == "cap" { "cap(" } else { "len(" })
              emit_expr(buf, recv, indent, ctx)
              buf.write_char(')')
              return
            }
          }
          if meth == "chars" && args.length() == 0 {
            buf.write_string("@runtime.str_chars(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "append_copy" && args.length() == 1 {
            buf.write_string("@runtime.array_append_copy(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "append_move" && args.length() == 1 {
            buf.write_string("@runtime.array_append_move(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "is_valid_utf8" && args.length() == 0 {
            buf.write_string("@runtime.bytes_is_valid_utf8(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "insert" && args.length() == 1 {
            buf.write_string("@runtime.set_insert(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "insert" && args.length() == 2 {
            emit_operand_expr(buf, recv, indent, ctx)
            match resolve_alias_type(infer_expr_type(recv, ctx), ctx) {
              @ir.Array(_) | @ir.FixedArray(_, _) | @ir.Slice(_) => {
                buf.write_string(".set(@runtime.to_i32(")
                emit_expr(buf, args[0].value, indent, ctx)
                buf.write_string("), ")
                emit_expr(buf, args[1].value, indent, ctx)
                buf.write_char(')')
              }
              _ => {
                buf.write_string(".set(")
                emit_expr(buf, args[0].value, indent, ctx)
                buf.write_string(", ")
                emit_expr(buf, args[1].value, indent, ctx)
                buf.write_char(')')
              }
            }
            return
          }
          if meth == "lookup" && args.length() == 1 {
            emit_operand_expr(buf, recv, indent, ctx)
            buf.write_string(".get(")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "cmp" && args.length() == 1 {
            buf.write_string("@runtime.blood_cmp(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "to_u8" && args.length() == 0 {
            buf.write_string("@runtime.to_u8(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "to_u16" && args.length() == 0 {
            buf.write_string("@runtime.to_u16(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "to_u32" && args.length() == 0 {
            buf.write_string("@runtime.to_u32(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "to_u64" && args.length() == 0 {
            buf.write_string("@runtime.to_u64(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "to_i32" && args.length() == 0 {
            buf.write_string("@runtime.to_i32(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "to_i16" && args.length() == 0 {
            buf.write_string("@runtime.to_i16(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "to_i8" && args.length() == 0 {
            buf.write_string("@runtime.to_i8(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "to_i64" && args.length() == 0 {
            buf.write_string("@runtime.to_i64(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "to_f32" && args.length() == 0 {
            buf.write_string("@runtime.to_f32(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "to_f64" && args.length() == 0 {
            buf.write_string("@runtime.to_f64(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "to_bits" && args.length() == 0 {
            match infer_expr_type(recv, ctx) {
              @ir.F32 => {
                emit_operand_expr(buf, recv, indent, ctx)
                buf.write_string(".reinterpret_as_uint()")
              }
              _ => {
                emit_operand_expr(buf, recv, indent, ctx)
                buf.write_string(".reinterpret_as_uint64()")
              }
            }
            return
          }
          if meth == "copysign" && args.length() == 1 {
            buf.write_string("@runtime.f64_copysign(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "is_infinite" && args.length() == 0 {
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(".is_inf()")
            return
          }
          if meth == "is_finite" && args.length() == 0 {
            buf.write_string("@runtime.f64_is_finite(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "leading_zeros" && args.length() == 0 {
            emit_expr(buf, recv, indent, ctx)
            if infer_expr_type(recv, ctx) == @ir.U32 {
              buf.write_string(".clz().reinterpret_as_uint()")
            } else {
              buf.write_string(".clz().to_uint64()")
            }
            return
          }
          if meth == "trailing_zeros" && args.length() == 0 {
            emit_expr(buf, recv, indent, ctx)
            if infer_expr_type(recv, ctx) == @ir.U32 {
              buf.write_string(".ctz().reinterpret_as_uint()")
            } else {
              buf.write_string(".ctz().to_uint64()")
            }
            return
          }
          if (meth == "count_ones" || meth == "popcount") && args.length() == 0 {
            emit_expr(buf, recv, indent, ctx)
            if infer_expr_type(recv, ctx) == @ir.U32 {
              buf.write_string(".popcnt().reinterpret_as_uint()")
            } else {
              buf.write_string(".popcnt().to_uint64()")
            }
            return
          }
          if meth == "reverse" && args.length() == 0 {
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(".rev_in_place()")
            return
          }
          if meth == "to_vec" && args.length() == 0 {
            match infer_expr_type(recv, ctx) {
              @ir.Array(elem) if is_plain_struct_type(elem, ctx) => {
                emit_operand_expr(buf, recv, indent, ctx)
                buf.write_string(".map(fn(_x) { _x._bmoon_copy() })")
                return
              }
              @ir.Slice(_) => {
                emit_operand_expr(buf, recv, indent, ctx)
                buf.write_string(".to_owned()")
                return
              }
              _ => ()
            }
            let recv_is_view = match recv {
              @ir.Call(callee, _, _) =>
                match ir_expr_chain_parts(callee) {
                  Some(parts) => {
                    let d = join_dot(parts)
                    d.has_suffix("mut_view") || d.has_suffix("slice_mut")
                  }
                  None => false
                }
              @ir.Index(_, @ir.Range(_, _, _)) => true
              _ => false
            }
            if recv_is_view {
              emit_operand_expr(buf, recv, indent, ctx)
              buf.write_string(".to_owned()")
              return
            }
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(".copy()")
            return
          }
          if (meth == "reserve" || meth == "reserve_u8") && args.length() == 1 {
            let has_user_reserve = match infer_expr_type(recv, ctx) {
              @ir.Named(tname, _) => {
                let local_t = rewrite_pkg_qualified(
                  tname,
                  ctx.pkg_imports,
                  Map([]),
                )
                ctx.fn_param_types.contains(local_t + "::" + meth)
              }
              _ => false
            }
            if !has_user_reserve {
              match infer_expr_type(recv, ctx) {
                @ir.Array(_) => {
                  emit_operand_expr(buf, recv, indent, ctx)
                  buf.write_string(".reserve_capacity(@runtime.to_i32(")
                  emit_expr(buf, args[0].value, indent, ctx)
                  buf.write_string("))")
                  return
                }
                _ => {
                  buf.write_string("()")
                  return
                }
              }
            }
          }
          if meth == "rotate_left" && args.length() == 1 {
            buf.write_string("@runtime.rotate_left(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "rotate_right" && args.length() == 1 {
            buf.write_string("@runtime.rotate_right(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "round_ties_even" && args.length() == 0 {
            buf.write_string("@runtime.round_ties_even(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "get_view" && args.length() == 1 {
            emit_operand_expr(buf, recv, indent, ctx)
            buf.write_string(".get(")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "get_cloned" && args.length() == 1 {
            ctx.uses_runtime.val = true
            match infer_expr_type(recv, ctx) {
              @ir.Array(_) | @ir.FixedArray(_, _) =>
                buf.write_string("@runtime.vec_get_cloned(")
              _ => buf.write_string("@runtime.map_get_cloned(")
            }
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "push_entry" && args.length() == 2 {
            buf.write_string("@runtime.map_push_entry(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[1].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "sort" && args.length() == 0 {
            let has_user_sort = match infer_expr_type(recv, ctx) {
              @ir.Named(tname, _) => {
                let local_t = rewrite_pkg_qualified(
                  tname,
                  ctx.pkg_imports,
                  Map([]),
                )
                ctx.fn_param_types.contains(local_t + "::sort")
              }
              _ => false
            }
            if !has_user_sort {
              buf.write_string("@runtime.array_sort(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_char(')')
              return
            }
          }
          if meth == "sort_by" && args.length() == 1 {
            buf.write_string("@runtime.array_sort_by(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "partition_point" && args.length() == 1 {
            buf.write_string("@runtime.array_partition_point(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "split" && args.length() == 1 {
            buf.write_string("@runtime.str_split(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "trim" && args.length() == 0 {
            buf.write_string("@runtime.str_trim(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "trim_start" && args.length() == 0 {
            buf.write_string("@runtime.str_trim_start(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "trim_end" && args.length() == 0 {
            buf.write_string("@runtime.str_trim_end(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "strip_prefix" && args.length() == 1 {
            buf.write_string("@runtime.str_strip_prefix(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "strip_suffix" && args.length() == 1 {
            buf.write_string("@runtime.str_strip_suffix(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "get" && args.length() == 1 {
            match resolve_alias_type(infer_expr_type(recv, ctx), ctx) {
              @ir.Array(_) => {
                emit_operand_expr(buf, recv, indent, ctx)
                buf.write_string("[@runtime.to_i32(")
                emit_expr(buf, args[0].value, indent, ctx)
                buf.write_string(")]")
                return
              }
              @ir.Slice(_) => {
                buf.write_string("@runtime.slice_get_opt(")
                emit_operand_expr(buf, recv, indent, ctx)
                buf.write_string(", @runtime.to_i32(")
                emit_expr(buf, args[0].value, indent, ctx)
                buf.write_string("))")
                return
              }
              @ir.FixedArray(_, _) => {
                buf.write_string("@runtime.slice_get_opt((")
                emit_operand_expr(buf, recv, indent, ctx)
                buf.write_string(").mut_view(), @runtime.to_i32(")
                emit_expr(buf, args[0].value, indent, ctx)
                buf.write_string("))")
                return
              }
              _ => ()
            }
          }
          if meth == "set" && args.length() == 2 {
            match resolve_alias_type(infer_expr_type(recv, ctx), ctx) {
              @ir.Array(_) | @ir.FixedArray(_, _) => {
                buf.write_string("{ ")
                emit_operand_expr(buf, recv, indent, ctx)
                buf.write_string("[@runtime.to_i32(")
                emit_expr(buf, args[0].value, indent, ctx)
                buf.write_string(")] = ")
                emit_expr(buf, args[1].value, indent, ctx)
                buf.write_string(" }")
                return
              }
              _ => ()
            }
          }
          if meth == "replace" && args.length() == 2 {
            emit_operand_expr(buf, recv, indent, ctx)
            buf.write_string(".replace_all(old=")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(", new=")
            emit_expr(buf, args[1].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "saturating_sub" && args.length() == 1 {
            buf.write_string("@runtime.saturating_sub(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "saturating_add" && args.length() == 1 {
            buf.write_string("@runtime.saturating_add(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "swap_remove" && args.length() == 1 {
            buf.write_string("@runtime.array_swap_remove(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "swap" && args.length() == 2 {
            match resolve_alias_type(infer_expr_type(recv, ctx), ctx) {
              @ir.Array(_) | @ir.FixedArray(_, _) => {
                emit_operand_expr(buf, recv, indent, ctx)
                buf.write_string(".swap(@runtime.to_i32(")
                emit_expr(buf, args[0].value, indent, ctx)
                buf.write_string("), @runtime.to_i32(")
                emit_expr(buf, args[1].value, indent, ctx)
                buf.write_string("))")
                return
              }
              _ => ()
            }
          }
          if meth == "lines" && args.length() == 0 {
            buf.write_string("@runtime.str_lines(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "is_empty_linear" && args.length() == 0 {
            emit_operand_expr(buf, recv, indent, ctx)
            buf.write_string(".is_empty()")
            return
          }
          if meth == "push_linear" && args.length() == 1 {
            emit_operand_expr(buf, recv, indent, ctx)
            buf.write_string(".push(")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "keys_view" && args.length() == 0 {
            emit_operand_expr(buf, recv, indent, ctx)
            buf.write_string(".keys().collect()")
            return
          }
          if meth == "items_view" && args.length() == 0 {
            emit_operand_expr(buf, recv, indent, ctx)
            buf.write_string(".to_array()")
            return
          }
          if meth == "push_scalar" && args.length() == 1 {
            if infer_expr_type(recv, ctx) == @ir.Str {
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(" = ")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(" + @runtime.text_from_scalar(")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            buf.write_string("@runtime.bytes_push_scalar(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "shift_remove" && args.length() == 1 {
            buf.write_string("@runtime.map_shift_remove(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "is_char_boundary" && args.length() == 1 {
            buf.write_string("@runtime.str_is_char_boundary(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "floor_char_boundary" && args.length() == 1 {
            buf.write_string("@runtime.str_floor_char_boundary(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "rfind" && args.length() == 1 {
            buf.write_string("@runtime.str_rfind(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "to_u64_wrapping" && args.length() == 0 {
            buf.write_string("@runtime.bigint_to_u64_wrapping(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "to_i64_wrapping" && args.length() == 0 {
            buf.write_string("@runtime.bigint_to_i64_wrapping(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "wrapping_add" ||
            meth == "wrapping_sub" ||
            meth == "wrapping_mul" {
            match recv {
              @ir.Field(@ir.Var("std"), tname) if args.length() == 2 => {
                let hint_t = match tname {
                  "u8" => @ir.U8
                  "u16" => @ir.U16
                  "u32" => @ir.U32
                  "u64" => @ir.U64
                  "i8" => @ir.I8
                  "i16" => @ir.I16
                  "i32" => @ir.I32
                  "i64" => @ir.I64
                  _ => @ir.Infer
                }
                if hint_t != @ir.Infer {
                  if tname == "i8" || tname == "i16" {
                    ctx.uses_runtime.val = true
                    buf.write_string("@runtime." + tname + "_" + meth + "(")
                    emit_expr_with_hint(
                      buf,
                      args[0].value,
                      hint_t,
                      indent,
                      ctx,
                      false,
                    )
                    buf.write_string(", ")
                    emit_expr_with_hint(
                      buf,
                      args[1].value,
                      hint_t,
                      indent,
                      ctx,
                      false,
                    )
                    buf.write_char(')')
                  } else {
                    let op_s = match meth {
                      "wrapping_add" => " + "
                      "wrapping_sub" => " - "
                      _ => " * "
                    }
                    buf.write_char('(')
                    emit_expr_with_hint(
                      buf,
                      args[0].value,
                      hint_t,
                      indent,
                      ctx,
                      false,
                    )
                    buf.write_string(op_s)
                    emit_expr_with_hint(
                      buf,
                      args[1].value,
                      hint_t,
                      indent,
                      ctx,
                      false,
                    )
                    buf.write_char(')')
                  }
                  return
                }
              }
              _ if args.length() == 1 => {
                let rty = infer_expr_type(recv, ctx)
                if rty == @ir.I8 || rty == @ir.I16 {
                  ctx.uses_runtime.val = true
                  let pfx = if rty == @ir.I8 { "i8_" } else { "i16_" }
                  buf.write_string("@runtime." + pfx + meth + "(")
                  emit_expr(buf, recv, indent, ctx)
                  buf.write_string(", ")
                  emit_expr_with_hint(
                    buf,
                    args[0].value,
                    rty,
                    indent,
                    ctx,
                    false,
                  )
                  buf.write_char(')')
                  return
                }
                let op_s = match meth {
                  "wrapping_add" => " + "
                  "wrapping_sub" => " - "
                  _ => " * "
                }
                buf.write_char('(')
                emit_expr(buf, recv, indent, ctx)
                buf.write_string(op_s)
                if rty != @ir.Infer {
                  emit_expr_with_hint(
                    buf,
                    args[0].value,
                    rty,
                    indent,
                    ctx,
                    false,
                  )
                } else {
                  emit_expr(buf, args[0].value, indent, ctx)
                }
                buf.write_char(')')
                return
              }
              _ => ()
            }
          }
          if meth == "wrapping_neg" {
            match recv {
              @ir.Field(@ir.Var("std"), tname) if args.length() == 1 => {
                let hint_t = match tname {
                  "u8" => @ir.U8
                  "u16" => @ir.U16
                  "u32" => @ir.U32
                  "u64" => @ir.U64
                  "i8" => @ir.I8
                  "i16" => @ir.I16
                  "i32" => @ir.I32
                  "i64" => @ir.I64
                  _ => @ir.Infer
                }
                if hint_t != @ir.Infer {
                  ctx.uses_runtime.val = true
                  let fn_name = if tname == "i8" || tname == "i16" {
                    tname + "_wrapping_neg"
                  } else {
                    "wrapping_neg"
                  }
                  buf.write_string("@runtime." + fn_name + "(")
                  emit_expr_with_hint(
                    buf,
                    args[0].value,
                    hint_t,
                    indent,
                    ctx,
                    false,
                  )
                  buf.write_char(')')
                  return
                }
              }
              _ if args.length() == 0 => {
                ctx.uses_runtime.val = true
                let rty = infer_expr_type(recv, ctx)
                let fn_name = match rty {
                  @ir.I8 => "i8_wrapping_neg"
                  @ir.I16 => "i16_wrapping_neg"
                  _ => "wrapping_neg"
                }
                buf.write_string("@runtime." + fn_name + "(")
                emit_expr(buf, recv, indent, ctx)
                buf.write_char(')')
                return
              }
              _ => ()
            }
          }
          if meth == "checked_add" ||
            meth == "checked_sub" ||
            meth == "checked_mul" ||
            meth == "checked_div" ||
            meth == "checked_rem" ||
            meth == "checked_neg" {
            match recv {
              @ir.Field(@ir.Var("std"), tname) => {
                let hint_t = match tname {
                  "u8" => @ir.U8
                  "u16" => @ir.U16
                  "u32" => @ir.U32
                  "u64" => @ir.U64
                  "i8" => @ir.I8
                  "i16" => @ir.I16
                  "i32" => @ir.I32
                  "i64" => @ir.I64
                  _ => @ir.Infer
                }
                if hint_t != @ir.Infer {
                  ctx.uses_runtime.val = true
                  let fn_name = if tname == "i8" || tname == "i16" {
                    tname + "_" + meth
                  } else {
                    meth
                  }
                  buf.write_string("@runtime." + fn_name + "(")
                  for ai = 0; ai < args.length(); ai = ai + 1 {
                    if ai > 0 {
                      buf.write_string(", ")
                    }
                    emit_expr_with_hint(
                      buf,
                      args[ai].value,
                      hint_t,
                      indent,
                      ctx,
                      false,
                    )
                  }
                  buf.write_char(')')
                  return
                }
              }
              _ => {
                let rty = infer_expr_type(recv, ctx)
                let fn_name = match rty {
                  @ir.I8 => "i8_" + meth
                  @ir.I16 => "i16_" + meth
                  _ => meth
                }
                if meth == "checked_neg" && args.length() == 0 {
                  ctx.uses_runtime.val = true
                  buf.write_string("@runtime." + fn_name + "(")
                  emit_expr(buf, recv, indent, ctx)
                  buf.write_char(')')
                  return
                }
                if meth != "checked_neg" && args.length() == 1 {
                  ctx.uses_runtime.val = true
                  buf.write_string("@runtime." + fn_name + "(")
                  emit_expr(buf, recv, indent, ctx)
                  buf.write_string(", ")
                  if rty != @ir.Infer {
                    emit_expr_with_hint(
                      buf,
                      args[0].value,
                      rty,
                      indent,
                      ctx,
                      false,
                    )
                  } else {
                    emit_expr(buf, args[0].value, indent, ctx)
                  }
                  buf.write_char(')')
                  return
                }
              }
            }
          }
          if meth == "push_bytes" && args.length() == 1 {
            buf.write_string("@runtime.push_bytes(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr_with_hint(buf, args[0].value, @ir.Slice(@ir.U8), indent, ctx, false)
            buf.write_char(')')
            return
          }
          if meth == "push" && args.length() == 1 {
            if infer_expr_type(recv, ctx) == @ir.Str {
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(" = ")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(" + ")
              emit_operand_expr(buf, args[0].value, indent, ctx)
              return
            }
            if needs_value_copy(args[0].value, ctx) {
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(".push((")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_string(")._bmoon_copy())")
              return
            }
          }
          if meth == "byte" && args.length() == 1 {
            match recv {
              @ir.Var(vname) =>
                match ctx.str_byte_locals.get(vname) {
                  Some(sb_name) => {
                    let esc_v = escape_ident(vname)
                    buf.write_string("(if ")
                    buf.write_string(sb_name)
                    buf.write_string(".length() == 0 { ")
                    buf.write_string(esc_v)
                    buf.write_string(".code_unit_at((")
                    emit_expr(buf, args[0].value, indent, ctx)
                    buf.write_string(").to_int()).to_byte() } else { ")
                    buf.write_string(sb_name)
                    buf.write_string("[(")
                    emit_expr(buf, args[0].value, indent, ctx)
                    buf.write_string(").to_int()] })")
                    return
                  }
                  None => ()
                }
              _ => ()
            }
            buf.write_string("@runtime.str_byte(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", (")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(").to_int())")
            return
          }
          if meth == "truncate" && args.length() == 1 {
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(".truncate((")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(").to_int())")
            return
          }
          if meth == "remove" && args.length() == 1 {
            match resolve_alias_type(infer_expr_type(recv, ctx), ctx) {
              @ir.Array(_) => {
                emit_operand_expr(buf, recv, indent, ctx)
                buf.write_string(".remove((")
                emit_expr(buf, args[0].value, indent, ctx)
                buf.write_string(").to_int())")
                return
              }
              @ir.Named("Map", _) => {
                buf.write_string("@runtime.map_shift_remove(")
                emit_expr(buf, recv, indent, ctx)
                buf.write_string(", ")
                emit_expr(buf, args[0].value, indent, ctx)
                buf.write_char(')')
                return
              }
              _ => ()
            }
          }
          if meth == "is_err" && args.length() == 0 {
            buf.write_char('(')
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(" is Err(_))")
            return
          }
          if meth == "resize_u8" && args.length() == 2 {
            buf.write_string("@runtime.vec_resize_u8(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr_with_hint(buf, args[0].value, @ir.U64, indent, ctx, false)
            buf.write_string(", ")
            emit_expr_with_hint(buf, args[1].value, @ir.U8, indent, ctx, false)
            buf.write_char(')')
            return
          }
          if meth == "err" && args.length() == 0 {
            buf.write_string("@runtime.result_err_val(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "is_ok" && args.length() == 0 {
            buf.write_char('(')
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(" is Ok(_))")
            return
          }
          if meth == "is_none" && args.length() == 0 {
            buf.write_char('(')
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(" is None)")
            return
          }
          if meth == "is_some" && args.length() == 0 {
            buf.write_char('(')
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(" is Some(_))")
            return
          }
          if meth == "view_of" && args.length() == 0 {
            let rt = infer_expr_type(recv, ctx)
            match rt {
              @ir.Array(_) => {
                emit_expr(buf, recv, indent, ctx)
                return
              }
              @ir.FixedArray(_, _) => {
                buf.write_string("Array::from_fixed_array(")
                emit_expr(buf, recv, indent, ctx)
                buf.write_char(')')
                return
              }
              @ir.Str => {
                buf.write_string("@runtime.bytes_of_str(")
                emit_expr(buf, recv, indent, ctx)
                buf.write_char(')')
                return
              }
              @ir.Infer => {
                emit_operand_expr(buf, recv, indent, ctx)
                return
              }
              _ => ()
            }
          }
          if meth == "clone" && args.length() == 0 {
            let rt = infer_expr_type(recv, ctx)
            if rt == @ir.Str || rt == @ir.Named("std.bigint.BigInt", []) {
              emit_expr(buf, recv, indent, ctx)
              return
            }
            if is_plain_struct_type(rt, ctx) {
              buf.write_char('(')
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(")._bmoon_copy()")
              return
            }
            match rt {
              @ir.Array(elem) => {
                emit_operand_expr(buf, recv, indent, ctx)
                if is_plain_struct_type(elem, ctx) {
                  buf.write_string(".map(fn(_x) { _x._bmoon_copy() })")
                } else {
                  buf.write_string(".copy()")
                }
                return
              }
              @ir.Option(_) | @ir.Tuple(_) => {
                emit_expr(buf, recv, indent, ctx)
                return
              }
              @ir.Named("Map", _) | @ir.Named("Set", _) => {
                emit_operand_expr(buf, recv, indent, ctx)
                buf.write_string(".copy()")
                return
              }
              @ir.U64
              | @ir.I64
              | @ir.U32
              | @ir.I32
              | @ir.U16
              | @ir.U8
              | @ir.Bool
              | @ir.F32
              | @ir.F64
              | @ir.Char => {
                emit_expr(buf, recv, indent, ctx)
                return
              }
              @ir.Infer => {
                emit_expr(buf, recv, indent, ctx)
                return
              }
              @ir.Named(n, _) if ctx.enum_defs.contains(n) => {
                if !ctx.error_types.contains(n) &&
                  !ctx.fn_param_types.contains(n + "::clone") {
                  emit_operand_expr(buf, recv, indent, ctx)
                  buf.write_string(".clone()")
                } else {
                  emit_expr(buf, recv, indent, ctx)
                }
                return
              }
              _ => ()
            }
          }
          if meth == "find" && args.length() == 1 {
            if infer_expr_type(recv, ctx) == @ir.Str {
              buf.write_string("@runtime.str_find(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
          }
          if meth == "find_from" && args.length() == 2 {
            buf.write_string("@runtime.str_find_from(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[1].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "copy_within" && args.length() == 3 {
            buf.write_string("@runtime.buf_copy_within(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[1].value, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[2].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "copy_from_slice" && args.length() == 4 {
            buf.write_string("@runtime.buf_copy_from_slice(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string(", ")
            emit_buf_copy_source(buf, args[1].value, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[2].value, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[3].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "view_range" && args.length() == 2 {
            buf.write_string("@runtime.slice(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", @runtime.to_i32(")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string("), @runtime.to_i32(")
            emit_expr(buf, args[1].value, indent, ctx)
            buf.write_string("))")
            return
          }
          if meth == "slice_mut" && args.length() == 2 {
            emit_operand_expr(buf, recv, indent, ctx)
            buf.write_string(".mut_view(start=@runtime.to_i32(")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_string("), end=@runtime.to_i32(")
            emit_expr(buf, args[1].value, indent, ctx)
            buf.write_string("))")
            return
          }
          if meth == "drain_with" && args.length() == 1 {
            buf.write_string("@runtime.array_drain_with(")
            emit_expr(buf, recv, indent, ctx)
            buf.write_string(", ")
            emit_expr(buf, args[0].value, indent, ctx)
            buf.write_char(')')
            return
          }
          if meth == "slice" && args.length() == 2 {
            let has_user_slice = match infer_expr_type(recv, ctx) {
              @ir.Named(tname, _) => {
                let local_t = rewrite_pkg_qualified(
                  tname,
                  ctx.pkg_imports,
                  Map([]),
                )
                ctx.fn_param_types.contains(local_t + "::slice")
              }
              _ => false
            }
            if !has_user_slice {
              buf.write_string("@runtime.slice(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", @runtime.to_i32(")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_string("), @runtime.to_i32(")
              emit_expr(buf, args[1].value, indent, ctx)
              buf.write_string("))")
              return
            }
          }
          if infer_expr_type(recv, ctx) == @ir.Named("std.bigint.BigInt", []) {
            if meth == "to_str" && args.length() == 0 {
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(".to_string()")
              return
            }
            if meth == "to_str_radix" && args.length() == 1 {
              buf.write_string("@runtime.bigint_to_str_radix(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "bit_len" && args.length() == 0 {
              buf.write_string("@runtime.bigint_bit_len(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "is_neg" && args.length() == 0 {
              buf.write_string("@runtime.bigint_is_neg(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "is_zero" && args.length() == 0 {
              buf.write_string("@runtime.bigint_is_zero(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "to_u64_wrapping" && args.length() == 0 {
              buf.write_string("@runtime.bigint_to_u64_wrapping(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "to_i64_wrapping" && args.length() == 0 {
              buf.write_string("@runtime.bigint_to_i64_wrapping(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "shl" && args.length() == 1 {
              buf.write_char('(')
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(" << @runtime.to_i32(")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_string("))")
              return
            }
            if meth == "shr" && args.length() == 1 {
              buf.write_char('(')
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(" >> @runtime.to_i32(")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_string("))")
              return
            }
            if meth == "div" && args.length() == 1 {
              buf.write_string("@runtime.bigint_div(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "rem" && args.length() == 1 {
              buf.write_string("@runtime.bigint_rem(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "pow" && args.length() == 1 {
              buf.write_string("@runtime.bigint_pow(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "bit_and" && args.length() == 1 {
              buf.write_string("@runtime.bigint_bit_and(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "bit_or" && args.length() == 1 {
              buf.write_string("@runtime.bigint_bit_or(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "bit_xor" && args.length() == 1 {
              buf.write_string("@runtime.bigint_bit_xor(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "bit_not" && args.length() == 0 {
              buf.write_string("@runtime.bigint_bit_not(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_char(')')
              return
            }
            if meth == "cmp" && args.length() == 1 {
              buf.write_string("@runtime.bigint_cmp(")
              emit_expr(buf, recv, indent, ctx)
              buf.write_string(", ")
              emit_expr(buf, args[0].value, indent, ctx)
              buf.write_char(')')
              return
            }
          }
          if meth == "eq" && args.length() == 1 {
            match args[0].value {
              BytesLit(_) => {
                buf.write_string("@runtime.bytes_eq(")
                emit_expr(buf, recv, indent, ctx)
                buf.write_string(", ")
                emit_expr(buf, args[0].value, indent, ctx)
                buf.write_char(')')
                return
              }
              _ => {
                let rty = resolve_alias_type(infer_expr_type(recv, ctx), ctx)
                let aty = resolve_alias_type(
                  infer_expr_type(args[0].value, ctx),
                  ctx,
                )
                let rslice = match rty {
                  @ir.Slice(_) | @ir.Named("MutArrayView", _) => true
                  _ => false
                }
                let aslice = match aty {
                  @ir.Slice(_) | @ir.Named("MutArrayView", _) => true
                  _ => false
                }
                let rarr = match rty {
                  @ir.Array(_) | @ir.Named("Array", _) => true
                  _ => false
                }
                let aarr = match aty {
                  @ir.Array(_) | @ir.Named("Array", _) => true
                  _ => false
                }
                let r_u8view = match rty {
                  @ir.Slice(@ir.U8) | @ir.Named("MutArrayView", [@ir.U8]) =>
                    true
                  _ => false
                }
                let a_u8view = match aty {
                  @ir.Slice(@ir.U8) | @ir.Named("MutArrayView", [@ir.U8]) =>
                    true
                  _ => false
                }
                let r_str = rty == @ir.Str
                let a_str = aty == @ir.Str ||
                  (match args[0].value {
                    @ir.BytesLit(_) => true
                    _ => false
                  })
                if (r_u8view && a_str) || (r_str && a_u8view) {
                  buf.write_string("@runtime.bytes_eq(")
                  emit_expr(buf, recv, indent, ctx)
                  buf.write_string(", ")
                  emit_expr(buf, args[0].value, indent, ctx)
                  buf.write_char(')')
                  return
                }
                buf.write_char('(')
                if rarr && aslice {
                  buf.write_char('(')
                  emit_operand_expr(buf, recv, indent, ctx)
                  buf.write_string(").mut_view() == ")
                  emit_operand_expr(buf, args[0].value, indent, ctx)
                } else if rslice && aarr {
                  emit_operand_expr(buf, recv, indent, ctx)
                  buf.write_string(" == (")
                  emit_operand_expr(buf, args[0].value, indent, ctx)
                  buf.write_string(").mut_view()")
                } else if rty == @ir.Array(@ir.U8) && aty == @ir.Str {
                  emit_operand_expr(buf, recv, indent, ctx)
                  buf.write_string(" == @runtime.to_byte_array(")
                  emit_expr(buf, args[0].value, indent, ctx)
                  buf.write_char(')')
                } else {
                  emit_operand_expr(buf, recv, indent, ctx)
                  buf.write_string(" == ")
                  emit_operand_expr(buf, args[0].value, indent, ctx)
                }
                buf.write_char(')')
                return
              }
            }
          }
        }
        _ => ()
      }
      // Check local & cross-package function byte-slice and pass-by-ref parameters
      let (callee_key, arg_offset) : (String?, Int32) = match
        ir_expr_chain_parts(callee) {
        Some(parts) => {
          let dotted = join_dot(parts)
          let q = rewrite_pkg_qualified(dotted, ctx.pkg_imports, Map([]))
          if ctx.fn_param_types.contains(q) {
            (Some(q), 0)
          } else if ctx.fn_param_types.contains(dotted) {
            (Some(dotted), 0)
          } else {
            match callee {
              Var(fn_name) => (Some(fn_name), 0)
              Field(recv, meth) =>
                match recv {
                  Var(tname) if ctx.struct_defs.contains(tname) ||
                    ctx.enum_defs.contains(tname) =>
                    (Some(tname + "::" + meth), 0)
                  Field(Var(en), vn) if ctx.enum_defs.contains(en) =>
                    match ctx.enum_variants.get(en) {
                      Some(vs) if vs.contains(vn) => (Some(en + "::" + meth), 1)
                      _ => (None, 0)
                    }
                  _ =>
                    match infer_expr_type(recv, ctx) {
                      @ir.Named(tname, _) => {
                        let local_t = rewrite_pkg_qualified(
                          tname,
                          ctx.pkg_imports,
                          Map([]),
                        )
                        (Some(local_t + "::" + meth), 1)
                      }
                      _ => (None, 0)
                    }
                }
              _ => (None, 0)
            }
          }
        }
        None =>
          match callee {
            Field(recv, meth) =>
              match recv {
                @ir.Field(@ir.Var(en), vn) if ctx.enum_defs.contains(en) =>
                  match ctx.enum_variants.get(en) {
                    Some(vs) if vs.contains(vn) => (Some(en + "::" + meth), 1)
                    _ => (None, 0)
                  }
                _ =>
                  match infer_expr_type(recv, ctx) {
                    @ir.Named(tname, _) => {
                      let local_t = rewrite_pkg_qualified(
                        tname,
                        ctx.pkg_imports,
                        Map([]),
                      )
                      (Some(local_t + "::" + meth), 1)
                    }
                    _ => (None, 0)
                  }
              }
            _ => (None, 0)
          }
      }
      let bs_flags : Array[Bool]? = match callee_key {
        Some(k) => ctx.fn_byte_slice_params.get(k)
        None => None
      }
      let ref_flags : Array[Bool]? = match callee_key {
        Some(k) => ctx.fn_ref_params.get(k)
        None => None
      }
      let param_tys : Array[@ir.TypeRef]? = match callee_key {
        Some(k) => ctx.fn_param_types.get(k)
        None => None
      }
      let param_tys : Array[@ir.TypeRef]? = match param_tys {
        Some(_) => param_tys
        None =>
          match callee {
            Var(vn) =>
              match lookup_var_type(ctx, vn) {
                Some(@ir.Fn(ps, _, _, _)) => Some(ps)
                _ => None
              }
            _ => None
          }
      }
      let param_defs : Array[@ir.Expr?]? = match callee_key {
        Some(k) => ctx.fn_param_defaults.get(k)
        None => None
      }
      // Collect copy-back ref wrappers for local mut vars / lvalues passed by ref
      let ref_binds : Array[(Int32, @ir.Expr)] = []
      match ref_flags {
        Some(flags) =>
          for i = 0; i < args.length(); i = i + 1 {
            let pidx = i + arg_offset
            if pidx < flags.length() && flags[pidx] {
              match unwrap_ref_lvalue(args[i].value) {
                Some(@ir.Var(vname)) =>
                  if !ctx.ref_params.contains(vname) {
                    ref_binds.push((i, @ir.Var(vname)))
                  }
                Some(lv) => ref_binds.push((i, lv))
                None => ()
              }
            }
          }
        None => ()
      }
      if ref_binds.length() > 0 {
        buf.write_string("{ ")
        for pair in ref_binds {
          buf.write_string("let _ref_")
          buf.write_string(pair.0.to_string())
          buf.write_string(" = Ref(")
          emit_expr(buf, pair.1, indent, ctx)
          buf.write_string("); ")
        }
        buf.write_string("let _res = ")
        emit_expr(buf, callee, indent, ctx)
        buf.write_char('(')
        for i = 0; i < args.length(); i = i + 1 {
          if i > 0 {
            buf.write_string(", ")
          }
          let mut handled = false
          for pair in ref_binds {
            if pair.0 == i {
              buf.write_string("_ref_")
              buf.write_string(i.to_string())
              handled = true
              break
            }
          }
          if !handled {
            let pidx = i + arg_offset
            let is_ref_param = match ref_flags {
              Some(fl) => pidx < fl.length() && fl[pidx]
              None => false
            }
            if is_ref_param {
              match unwrap_ref_var(args[i].value) {
                Some(vname) =>
                  if ctx.ref_params.contains(vname) {
                    buf.write_string(escape_ident(vname))
                    continue
                  }
                None => ()
              }
              buf.write_string("Ref(")
              emit_expr(buf, args[i].value, indent, ctx)
              buf.write_char(')')
              continue
            }
            let needs_bs = match bs_flags {
              Some(fl) => pidx < fl.length() && fl[pidx]
              None => false
            }
            let expected_ty = match param_tys {
              Some(pt) => if pidx < pt.length() { pt[pidx] } else { @ir.Infer }
              None => @ir.Infer
            }
            emit_call_arg(buf, args[i], needs_bs, expected_ty, indent, ctx)
          }
        }
        match param_defs {
          Some(defs) => {
            let mut emitted_n = args.length()
            for pidx = args.length() + arg_offset
                pidx < defs.length()
                pidx = pidx + 1 {
              match defs[pidx] {
                Some(dv) => {
                  if emitted_n > 0 {
                    buf.write_string(", ")
                  }
                  let expected_ty = match param_tys {
                    Some(pt) =>
                      if pidx < pt.length() {
                        pt[pidx]
                      } else {
                        @ir.Infer
                      }
                    None => @ir.Infer
                  }
                  emit_expr_with_hint(buf, dv, expected_ty, indent, ctx, false)
                  emitted_n = emitted_n + 1
                }
                None => ()
              }
            }
          }
          None => ()
        }
        buf.write_string("); ")
        for pair in ref_binds {
          emit_expr(buf, pair.1, indent, ctx)
          buf.write_string(" = _ref_")
          buf.write_string(pair.0.to_string())
          buf.write_string(".val; ")
        }
        buf.write_string("_res }")
        return
      }
      emit_expr(buf, callee, indent, ctx)
      buf.write_char('(')
      for i = 0; i < args.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        let pidx = i + arg_offset
        let is_ref_param = match ref_flags {
          Some(fl) => pidx < fl.length() && fl[pidx]
          None => false
        }
        if is_ref_param {
          match unwrap_ref_var(args[i].value) {
            Some(vname) =>
              if ctx.ref_params.contains(vname) {
                buf.write_string(escape_ident(vname))
                continue
              }
            None => ()
          }
          buf.write_string("Ref(")
          emit_expr(buf, args[i].value, indent, ctx)
          buf.write_char(')')
          continue
        }
        let needs_bs = match bs_flags {
          Some(fl) => pidx < fl.length() && fl[pidx]
          None => false
        }
        let expected_ty = match param_tys {
          Some(pt) => if pidx < pt.length() { pt[pidx] } else { @ir.Infer }
          None => @ir.Infer
        }
        emit_call_arg(buf, args[i], needs_bs, expected_ty, indent, ctx)
      }
      match param_defs {
        Some(defs) => {
          let mut emitted_n = args.length()
          for pidx = args.length() + arg_offset
              pidx < defs.length()
              pidx = pidx + 1 {
            match defs[pidx] {
              Some(dv) => {
                if emitted_n > 0 {
                  buf.write_string(", ")
                }
                let expected_ty = match param_tys {
                  Some(pt) =>
                    if pidx < pt.length() {
                      pt[pidx]
                    } else {
                      @ir.Infer
                    }
                  None => @ir.Infer
                }
                emit_expr_with_hint(buf, dv, expected_ty, indent, ctx, false)
                emitted_n = emitted_n + 1
              }
              None => ()
            }
          }
        }
        None => ()
      }
      buf.write_char(')')
    }
    Field(recv, name) => {
      match ir_expr_chain_parts(expr) {
        Some(parts) => {
          let dotted = join_dot(parts)
          match rewrite_std_value(dotted) {
            Some(target) => {
              buf.write_string(target)
              return
            }
            None => ()
          }
          if dotted.has_prefix("js.sym.") && ctx.pkg_imports.contains("js.sym") {
            let rest = str_slice(dotted, 7, dotted.length())
            buf.write_string("sym_")
            buf.write_string(escape_ident(rest))
            return
          }
          let q = rewrite_pkg_qualified(
            dotted,
            ctx.pkg_imports,
            ctx.pkg_renamed_consts,
          )
          if q != dotted {
            buf.write_string(q)
            return
          }
        }
        None => ()
      }
      match recv {
        Var("sym") if ctx.pkg_imports.contains("js.sym") &&
          (starts_with_upper(name) || !has_var_type(ctx, "sym")) => {
          buf.write_string("sym_")
          buf.write_string(escape_ident(name))
          return
        }
        Var(tname) =>
          if tname == "Option" ||
            tname == "Result" ||
            ctx.type_params.contains(tname) ||
            (
              starts_with_upper(tname) &&
              (ctx.struct_defs.contains(tname) || ctx.enum_defs.contains(tname))
            ) {
            buf.write_string(escape_type_name(tname))
            buf.write_string("::")
            buf.write_string(escape_ident(name))
            return
          }
        _ => ()
      }
      if name == "len" {
        let rt = resolve_alias_type(infer_expr_type(recv, ctx), ctx)
        let is_builtin_len = match rt {
          @ir.Array(_) | @ir.Slice(_) | @ir.FixedArray(_, _) | @ir.Str => true
          @ir.Named("std.bytes.Bytes", _)
          | @ir.Named("std.bytes.BytesBuf", _) => true
          _ => false
        }
        if is_builtin_len || rt == @ir.Infer {
          buf.write_string("@runtime.len(")
          emit_expr(buf, recv, indent, ctx)
          buf.write_char(')')
          return
        }
      }
      if name == "items" {
        match resolve_alias_type(infer_expr_type(recv, ctx), ctx) {
          @ir.Array(_) => {
            emit_operand_expr(buf, recv, indent, ctx)
            return
          }
          _ => ()
        }
      }
      // Suberror field access: e.g. Throw.v or catch-bound Error.v
      match infer_expr_type(recv, ctx) {
        @ir.Named(tname, _) => {
          let local_t = rewrite_pkg_qualified(tname, ctx.pkg_imports, Map([]))
          if ctx.error_types.contains(local_t) &&
            ctx.error_field_types.contains(local_t + "." + name) {
            let en = escape_type_name(local_t)
            let fn_esc = escape_ident(name)
            buf.write_string("(match ")
            emit_operand_expr(buf, recv, indent, ctx)
            buf.write_string(" { ")
            buf.write_string(en)
            buf.write_string("::")
            buf.write_string(en)
            buf.write_char('(')
            buf.write_string(fn_esc)
            buf.write_string("~, ..) => ")
            buf.write_string(fn_esc)
            buf.write_string(" })")
            return
          }
          if local_t == "__bmoon_catch_err__" {
            let mut matched_err = ""
            ctx.error_field_types.each(fn(k, _v) {
              if k.has_suffix("." + name) && matched_err.length() == 0 {
                matched_err = str_slice(k, 0, k.length() - name.length() - 1)
              }
            })
            if matched_err.length() > 0 {
              let en = escape_type_name(matched_err)
              let fn_esc = escape_ident(name)
              let mut field_count = 0
              let prefix = matched_err + "."
              ctx.error_field_types.each(fn(k, _v) {
                if k.has_prefix(prefix) {
                  field_count = field_count + 1
                }
              })
              buf.write_string("(if ")
              emit_operand_expr(buf, recv, indent, ctx)
              buf.write_string(" is ")
              buf.write_string(en)
              buf.write_string("::")
              buf.write_string(en)
              buf.write_char('(')
              buf.write_string(fn_esc)
              buf.write_string("~")
              if field_count != 1 {
                buf.write_string(", ..")
              }
              buf.write_string(") { ")
              buf.write_string(fn_esc)
              buf.write_string(" } else { abort(\"unexpected error\") })")
              return
            }
          }
        }
        _ => ()
      }
      match recv {
        Field(_, prev_name) if parse_tuple_index(prev_name) is Some(_) &&
          parse_tuple_index(name) is Some(_) => {
          buf.write_char('(')
          emit_expr(buf, recv, indent, ctx)
          buf.write_char(')')
        }
        _ => emit_operand_expr(buf, recv, indent, ctx)
      }
      buf.write_char('.')
      buf.write_string(escape_ident(name))
    }
    Index(recv, idx) =>
      match idx {
        Range(s_opt, e_opt, inc) => {
          let rt = resolve_alias_type(infer_expr_type(recv, ctx), ctx)
          let use_view = match rt {
            @ir.Str
            | @ir.Named("std.bytes.Bytes", _)
            | @ir.Named("std.bytes.BytesBuf", _) => false
            _ => true
          }
          if use_view {
            emit_operand_expr(buf, recv, indent, ctx)
            buf.write_string(".mut_view(start=@runtime.to_i32(")
            match s_opt {
              Some(s) => emit_expr(buf, s, indent, ctx)
              None => buf.write_char('0')
            }
            buf.write_string(")")
            match e_opt {
              Some(e) => {
                buf.write_string(", end=@runtime.to_i32(")
                emit_expr(buf, e, indent, ctx)
                if inc {
                  buf.write_string(" + 1")
                }
                buf.write_string(")")
              }
              None => ()
            }
            buf.write_char(')')
          } else {
            match e_opt {
              Some(e) => {
                buf.write_string("@runtime.slice(")
                emit_expr(buf, recv, indent, ctx)
                buf.write_string(", (")
                match s_opt {
                  Some(s) => emit_expr(buf, s, indent, ctx)
                  None => buf.write_char('0')
                }
                buf.write_string(").to_int(), (")
                emit_expr(buf, e, indent, ctx)
                buf.write_string(").to_int()")
                if inc {
                  buf.write_string(" + 1")
                }
                buf.write_char(')')
              }
              None => {
                buf.write_string("@runtime.slice_from(")
                emit_expr(buf, recv, indent, ctx)
                buf.write_string(", (")
                match s_opt {
                  Some(s) => emit_expr(buf, s, indent, ctx)
                  None => buf.write_char('0')
                }
                buf.write_string(").to_int())")
              }
            }
          }
        }
        IntLit(s) => {
          emit_operand_expr(buf, recv, indent, ctx)
          if has_int_suffix(s) && !s.has_suffix("i32") {
            buf.write_string("[(")
            emit_expr(buf, idx, indent, ctx)
            buf.write_string(").to_int()]")
          } else {
            buf.write_char('[')
            emit_expr(buf, idx, indent, ctx)
            buf.write_char(']')
          }
        }
        _ => {
          emit_operand_expr(buf, recv, indent, ctx)
          buf.write_string("[(")
          emit_expr(buf, idx, indent, ctx)
          buf.write_string(").to_int()]")
        }
      }
    Cast(inner, ty) => {
      buf.write_char('(')
      emit_expr(buf, inner, indent, ctx)
      buf.write_string(" : ")
      buf.write_string(emit_type_with_imports(ty, ctx.pkg_imports))
      buf.write_char(')')
    }
    IsPattern(inner, pat) => {
      buf.write_char('(')
      emit_expr(buf, inner, indent, ctx)
      buf.write_string(" is ")
      let prev_pat_hint = ctx.pat_enum_hint.val
      let ph = pattern_enum_hint_for_type(infer_expr_type(inner, ctx), ctx)
      ctx.pat_enum_hint.val = ph
      match pat {
        PatOr(_) => {
          buf.write_char('(')
          emit_pattern(buf, pat, ctx)
          buf.write_char(')')
        }
        _ => emit_pattern(buf, pat, ctx)
      }
      ctx.pat_enum_hint.val = prev_pat_hint
      buf.write_char(')')
    }
    TupleExpr(es) => {
      buf.write_char('(')
      for i = 0; i < es.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        emit_expr(buf, es[i], indent, ctx)
      }
      buf.write_char(')')
    }
    ArrayLit(es) => {
      let mut elem_ty = @ir.Infer
      for e in es {
        let t = infer_expr_type(e, ctx)
        if t != @ir.Infer {
          elem_ty = t
          break
        }
      }
      buf.write_char('[')
      for i = 0; i < es.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        if elem_ty != @ir.Infer {
          emit_expr_with_hint(buf, es[i], elem_ty, indent, ctx, false)
        } else {
          emit_expr(buf, es[i], indent, ctx)
        }
      }
      buf.write_char(']')
    }
    ArrayRepeat(val, len) =>
      if is_plain_struct_type(infer_expr_type(val, ctx), ctx) {
        buf.write_string("FixedArray::makei((")
        emit_expr(buf, len, indent, ctx)
        buf.write_string(").to_int(), fn(_) { (")
        emit_expr(buf, val, indent, ctx)
        buf.write_string(")._bmoon_copy() })")
      } else {
        let elem_ty = infer_expr_type(val, ctx)
        buf.write_string("FixedArray::make((")
        emit_expr(buf, len, indent, ctx)
        buf.write_string(").to_int(), ")
        if elem_ty != @ir.Infer {
          emit_expr_with_hint(buf, val, elem_ty, indent, ctx, false)
        } else {
          emit_expr(buf, val, indent, ctx)
        }
        buf.write_char(')')
      }
    ListComp(body, pat, iter, guard_opt) => {
      let elem_ty = match resolve_alias_type(infer_expr_type(iter, ctx), ctx) {
        @ir.Array(e) | @ir.Slice(e) | @ir.FixedArray(e, _) => e
        @ir.Named("MutArrayView", [e]) => e
        _ => @ir.Infer
      }
      let comp_undo : Array[(String, @ir.TypeRef?)] = []
      if elem_ty != @ir.Infer {
        bind_pat_var_types_scoped(pat, elem_ty, ctx, comp_undo)
      }
      buf.write_string("{ let _out = []; for ")
      emit_pattern(buf, pat, ctx)
      buf.write_string(" in ")
      emit_expr(buf, iter, indent, ctx)
      buf.write_string(" { ")
      match guard_opt {
        Some(g) => {
          buf.write_string("if ")
          emit_expr(buf, g, indent, ctx)
          buf.write_string(" { _out.push(")
          emit_expr(buf, body, indent, ctx)
          buf.write_string(") }")
        }
        None => {
          buf.write_string("_out.push(")
          emit_expr(buf, body, indent, ctx)
          buf.write_char(')')
        }
      }
      buf.write_string(" }; _out }")
      restore_var_scope(ctx.var_types, comp_undo)
    }
    StructLit(name, fields, spread) => {
      let local_struct_name = rewrite_pkg_qualified(
        name,
        ctx.pkg_imports,
        Map([]),
      )
      if ctx.error_types.contains(name) ||
        ctx.error_types.contains(local_struct_name) {
        let ename = escape_type_name(local_struct_name)
        if !ename.contains(".") && !ename.contains("::") {
          buf.write_string(ename)
          buf.write_string("::")
          buf.write_string(ename)
        } else {
          buf.write_string(ename)
        }
        if fields.length() > 0 {
          buf.write_char('(')
          for i = 0; i < fields.length(); i = i + 1 {
            if i > 0 {
              buf.write_string(", ")
            }
            let fname = fields[i].0
            buf.write_string(escape_ident(fname))
            buf.write_char('=')
            match fields[i].1 {
              Some(v) => emit_expr(buf, v, indent, ctx)
              None => {
                buf.write_string(escape_ident(fname))
                if ctx.ref_params.contains(fname) {
                  buf.write_string(".val")
                }
              }
            }
          }
          buf.write_char(')')
        }
        return
      }
      match split_last_dot(local_struct_name) {
        Some((en, vn)) if ctx.enum_defs.contains(en) => {
          buf.write_string(escape_type_name(en))
          buf.write_string("::")
          buf.write_string(vn)
          if fields.length() > 0 {
            buf.write_char('(')
            for i = 0; i < fields.length(); i = i + 1 {
              if i > 0 {
                buf.write_string(", ")
              }
              let fname = fields[i].0
              buf.write_string(escape_ident(fname))
              buf.write_char('=')
              match fields[i].1 {
                Some(v) => emit_expr(buf, v, indent, ctx)
                None => {
                  buf.write_string(escape_ident(fname))
                  if ctx.ref_params.contains(fname) {
                    buf.write_string(".val")
                  }
                }
              }
            }
            buf.write_char(')')
          }
          return
        }
        _ => ()
      }
      if name.has_prefix(".") && spread is None {
        let mut variant = name
        while variant.has_prefix(".") {
          variant = str_slice(variant, 1, variant.length())
        }
        let found_en : Ref[String] = Ref("")
        let match_count : Ref[Int32] = Ref(0)
        ctx.enum_variants.each(fn(en, vs) {
          if vs.contains(variant) {
            match ctx.enum_variant_record_fields.get(en + "::" + variant) {
              Some(rfs) =>
                if rfs.length() == fields.length() {
                  let mut all_ok = true
                  for f in fields {
                    if !rfs.contains(f.0) {
                      all_ok = false
                    }
                  }
                  if all_ok {
                    found_en.val = en
                    match_count.val = match_count.val + 1
                  }
                }
              None => ()
            }
          }
        })
        let hint = ctx.expr_enum_hint.val
        if hint.length() > 0 {
          match ctx.enum_variants.get(hint) {
            Some(vs) =>
              if vs.contains(variant) {
                match
                  ctx.enum_variant_record_fields.get(hint + "::" + variant) {
                  Some(rfs) =>
                    if rfs.length() == fields.length() {
                      let mut all_ok = true
                      for f in fields {
                        if !rfs.contains(f.0) {
                          all_ok = false
                        }
                      }
                      if all_ok {
                        found_en.val = hint
                        match_count.val = 1
                      }
                    }
                  None => ()
                }
              }
            None => ()
          }
        }
        if match_count.val == 1 {
          buf.write_string(escape_type_name(found_en.val))
          buf.write_string("::")
          buf.write_string(variant)
          if fields.length() > 0 {
            buf.write_char('(')
            for i = 0; i < fields.length(); i = i + 1 {
              if i > 0 {
                buf.write_string(", ")
              }
              let fname = fields[i].0
              buf.write_string(escape_ident(fname))
              buf.write_char('=')
              match fields[i].1 {
                Some(v) => emit_expr(buf, v, indent, ctx)
                None => {
                  buf.write_string(escape_ident(fname))
                  if ctx.ref_params.contains(fname) {
                    buf.write_string(".val")
                  }
                }
              }
            }
            buf.write_char(')')
          }
          return
        }
      }
      let struct_qname = if name == "std.time.Date" {
        "@runtime.TimeDate"
      } else if name == "std.text.Decoded" {
        "@runtime.Utf8Decoded"
      } else if name == "web.Cause" {
        "@runtime.WebCause"
      } else if name == "web.Host" {
        "@runtime.WebHost"
      } else if name == "web.SyncHook" {
        "@runtime.WebSyncHook"
      } else if name == "web.Handle" {
        "@runtime.WebHandle"
      } else {
        escape_type_name(rewrite_pkg_qualified(name, ctx.pkg_imports, Map([])))
      }
      let is_ext_pkg_struct = spread is None &&
        struct_qname.has_prefix("@") &&
        !struct_qname.has_prefix("@runtime.")
      if is_ext_pkg_struct && fields.length() == 0 {
        buf.write_string(struct_qname)
        buf.write_string("::_bmoon_default()")
        return
      }
      buf.write_string(struct_qname)
      buf.write_string("::{ ")
      let mut emitted_count = 0
      if is_ext_pkg_struct {
        buf.write_string("..")
        buf.write_string(struct_qname)
        buf.write_string("::_bmoon_default()")
        emitted_count = 1
      }
      match spread {
        Some(s) => {
          buf.write_string("..")
          emit_expr(buf, s, indent, ctx)
          emitted_count = emitted_count + 1
        }
        None => ()
      }
      let provided : Map[String, Bool] = Map([])
      for i = 0; i < fields.length(); i = i + 1 {
        let fname = fields[i].0
        provided[fname] = true
        if emitted_count > 0 {
          buf.write_string(", ")
        }
        buf.write_string(escape_ident(fname))
        match fields[i].1 {
          Some(v) => {
            buf.write_string(": ")
            let field_ty : @ir.TypeRef = match
              ctx.struct_defs.get(local_struct_name) {
              Some(sd) => {
                let mut ft = @ir.Infer
                for fd in sd.fields {
                  if fd.name == fname {
                    ft = fd.ty
                    break
                  }
                }
                ft
              }
              None => @ir.Infer
            }
            let vty = infer_expr_type(v, ctx)
            if (match field_ty {
                @ir.Slice(_) => true
                _ => false
              }) {
              match field_ty {
                @ir.Slice(elem) if elem == @ir.U8 => {
                  buf.write_string("@runtime.to_byte_view(")
                  emit_expr(buf, v, indent, ctx)
                  buf.write_char(')')
                }
                _ =>
                  match (v, vty) {
                    (@ir.BytesLit(_), _) | (_, @ir.Str) => {
                      buf.write_string("@runtime.to_byte_array(")
                      emit_expr(buf, v, indent, ctx)
                      buf.write_string(").mut_view()")
                    }
                    _ => {
                      emit_expr_with_hint(buf, v, field_ty, indent, ctx, false)
                      buf.write_string(".mut_view()")
                    }
                  }
              }
            } else if field_ty == @ir.Array(@ir.U8) &&
              (
                vty == @ir.Str ||
                (match v {
                  @ir.BytesLit(_) => true
                  _ => false
                })
              ) {
              buf.write_string("@runtime.to_byte_array(")
              emit_expr(buf, v, indent, ctx)
              buf.write_char(')')
            } else if needs_value_copy(v, ctx) {
              buf.write_char('(')
              emit_expr(buf, v, indent, ctx)
              buf.write_string(")._bmoon_copy()")
            } else {
              emit_expr_with_hint(buf, v, field_ty, indent, ctx, false)
            }
          }
          None =>
            if ctx.ref_params.contains(fname) {
              buf.write_string(": ")
              buf.write_string(escape_ident(fname))
              buf.write_string(".val")
            } else if needs_value_copy(@ir.Var(fname), ctx) {
              buf.write_string(": ")
              buf.write_string(escape_ident(fname))
              buf.write_string("._bmoon_copy()")
            }
        }
        emitted_count = emitted_count + 1
      }
      match spread {
        None =>
          if name == "web.Cause" {
            let defaults : Array[(String, String)] = [
              ("epoch", "0U"),
              ("action", "0U"),
              ("response", "0UL"),
            ]
            for dp in defaults {
              if !provided.contains(dp.0) {
                if emitted_count > 0 {
                  buf.write_string(", ")
                }
                buf.write_string(dp.0)
                buf.write_string(": ")
                buf.write_string(dp.1)
                emitted_count = emitted_count + 1
              }
            }
          } else if !is_ext_pkg_struct {
            match ctx.struct_defs.get(local_struct_name) {
              Some(sd) =>
                for fd in sd.fields {
                  if !provided.contains(fd.name) {
                    match fd.default_val {
                      Some(dv) => {
                        if emitted_count > 0 {
                          buf.write_string(", ")
                        }
                        buf.write_string(escape_ident(fd.name))
                        buf.write_string(": ")
                        match fd.ty {
                          @ir.Slice(elem) if elem == @ir.U8 => {
                            buf.write_string("@runtime.to_byte_view(")
                            match dv {
                              @ir.ArrayLit(es) if es.length() == 0 =>
                                buf.write_string("([] : Array[Byte])")
                              _ => emit_expr(buf, dv, indent, ctx)
                            }
                            buf.write_char(')')
                          }
                          @ir.Array(elem) if elem == @ir.U8 => {
                            buf.write_string("@runtime.to_byte_array(")
                            match dv {
                              @ir.ArrayLit(es) if es.length() == 0 =>
                                buf.write_string("([] : Array[Byte])")
                              _ => emit_expr(buf, dv, indent, ctx)
                            }
                            buf.write_char(')')
                          }
                          _ =>
                            emit_expr_with_hint(
                              buf,
                              dv,
                              fd.ty,
                              indent,
                              ctx,
                              false,
                            )
                        }
                        emitted_count = emitted_count + 1
                      }
                      None => ()
                    }
                  }
                }
              None => ()
            }
          }
        Some(_) => ()
      }
      buf.write_string(" }")
    }
    BlockExpr(blk) => {
      buf.write_string("{\n")
      emit_block_stmts(buf, blk, indent + 1, ctx)
      emit_indent(buf, indent)
      buf.write_char('}')
    }
    If(cond, tb, eb_opt) => {
      let et = match eb_opt {
        Some(eb) => infer_expr_type(eb, ctx)
        None => @ir.Infer
      }
      buf.write_string("if ")
      emit_operand_expr(buf, cond, indent, ctx)
      buf.write_string(" {\n")
      let tb_undo : Array[(String, @ir.TypeRef?)] = []
      bind_cond_is_pattern_scoped(cond, ctx, tb_undo)
      let tt = if tb.stmts.length() > 0 {
        match tb.stmts[tb.stmts.length() - 1] {
          ExprStmt(last) => infer_expr_type(last, ctx)
          _ => @ir.Infer
        }
      } else {
        @ir.Infer
      }
      match eb_opt {
        None => emit_unit_block_stmts(buf, tb, indent + 1, ctx)
        Some(_) =>
          if tt == @ir.Infer && et != @ir.Infer {
            emit_block_stmts_with_hint(buf, tb, et, indent + 1, ctx)
          } else {
            emit_block_stmts(buf, tb, indent + 1, ctx)
          }
      }
      restore_var_scope(ctx.var_types, tb_undo)
      emit_indent(buf, indent)
      buf.write_char('}')
      match eb_opt {
        Some(eb) => {
          buf.write_string(" else ")
          if et == @ir.Infer && tt != @ir.Infer {
            match eb {
              BlockExpr(eblk) => {
                buf.write_string("{\n")
                emit_block_stmts_with_hint(buf, eblk, tt, indent + 1, ctx)
                emit_indent(buf, indent)
                buf.write_char('}')
              }
              _ => emit_expr_with_hint(buf, eb, tt, indent, ctx, false)
            }
          } else {
            emit_expr(buf, eb, indent, ctx)
          }
        }
        None => ()
      }
    }
    IfLet(pat, scrut, tb, eb_opt) => {
      buf.write_string("match ")
      emit_operand_expr(buf, scrut, indent, ctx)
      buf.write_string(" {\n")
      emit_indent(buf, indent + 1)
      emit_pattern(buf, pat, ctx)
      let scrut_ty = infer_expr_type(scrut, ctx)
      let arm_undo : Array[(String, @ir.TypeRef?)] = []
      bind_pat_var_types_scoped(pat, scrut_ty, ctx, arm_undo)
      buf.write_string(" => {\n")
      emit_block_stmts(buf, tb, indent + 2, ctx)
      restore_var_scope(ctx.var_types, arm_undo)
      emit_indent(buf, indent + 1)
      buf.write_string("}\n")
      emit_indent(buf, indent + 1)
      buf.write_string("_ => ")
      match eb_opt {
        Some(eb) => emit_expr(buf, eb, indent + 1, ctx)
        None => buf.write_string("()")
      }
      buf.write_char('\n')
      emit_indent(buf, indent)
      buf.write_char('}')
    }
    Match(scrut, arms) => {
      let scrut_ty = infer_expr_type(scrut, ctx)
      let prev_pat_hint = ctx.pat_enum_hint.val
      let ph = enum_hint_from_type(scrut_ty, ctx)
      let mut arm_hint : @ir.TypeRef = @ir.Infer
      for arm in arms {
        let undo : Array[(String, @ir.TypeRef?)] = []
        bind_pat_var_types_scoped(arm.pat, scrut_ty, ctx, undo)
        let at = infer_expr_type(arm.body, ctx)
        restore_var_scope(ctx.var_types, undo)
        if at != @ir.Infer && at != @ir.Unit && at != @ir.Never {
          arm_hint = at
          break
        }
      }
      buf.write_string("match ")
      emit_operand_expr(buf, scrut, indent, ctx)
      buf.write_string(" {\n")
      for arm in arms {
        emit_indent(buf, indent + 1)
        ctx.pat_enum_hint.val = ph
        emit_pattern(buf, arm.pat, ctx)
        ctx.pat_enum_hint.val = prev_pat_hint
        let arm_undo : Array[(String, @ir.TypeRef?)] = []
        bind_pat_var_types_scoped(arm.pat, scrut_ty, ctx, arm_undo)
        match arm.guard_expr {
          Some(g) => {
            buf.write_string(" if ")
            emit_expr(buf, g, indent + 1, ctx)
          }
          None => ()
        }
        buf.write_string(" => ")
        if arm_hint != @ir.Infer && infer_expr_type(arm.body, ctx) == @ir.Infer {
          emit_expr_with_hint(buf, arm.body, arm_hint, indent + 1, ctx, false)
        } else {
          emit_expr(buf, arm.body, indent + 1, ctx)
        }
        restore_var_scope(ctx.var_types, arm_undo)
        buf.write_char('\n')
      }
      emit_indent(buf, indent)
      buf.write_char('}')
      ctx.pat_enum_hint.val = prev_pat_hint
    }
    TryCatch(body, arms) => {
      if arms.length() == 0 {
        buf.write_string("try {\n")
        emit_indent(buf, indent + 1)
        buf.write_string("Result::Ok({\n")
        emit_block_stmts(buf, body, indent + 2, ctx)
        emit_indent(buf, indent + 1)
        buf.write_string("})\n")
        emit_indent(buf, indent)
        buf.write_string("} catch {\n")
        match ctx.cur_fn_ret_type {
          @ir.Named("Result", [_, @ir.Named(err_name, _)]) if ctx.error_types.contains(
              err_name,
            ) => {
            let ename = escape_type_name(err_name)
            emit_indent(buf, indent + 1)
            if ctx.error_has_payload.contains(err_name) {
              buf.write_string(
                ename + "::" + ename + "(..) as _e => Result::Err(_e)\n",
              )
            } else {
              buf.write_string(
                ename + "::" + ename + " as _e => Result::Err(_e)\n",
              )
            }
            emit_indent(buf, indent + 1)
            buf.write_string("_ => abort(\"uncaught error\")\n")
          }
          _ => {
            // Infer a single user error enum from the try body when the
            // enclosing return type is not a Result carrying that error.
            let errs = error_list_block(body, ctx)
            let mut custom_err : String? = None
            if errs.length() == 1 &&
              ctx.error_types.contains(errs[0]) &&
              (
                ctx.enum_variants.contains(errs[0]) ||
                ctx.struct_defs.contains(errs[0])
              ) {
              custom_err = Some(errs[0])
            }
            match custom_err {
              Some(err_name) => {
                let ename = escape_type_name(err_name)
                emit_indent(buf, indent + 1)
                if ctx.error_has_payload.contains(err_name) {
                  buf.write_string(
                    ename + "::" + ename + "(..) as _e => Result::Err(_e)\n",
                  )
                } else {
                  buf.write_string(
                    ename + "::" + ename + " as _e => Result::Err(_e)\n",
                  )
                }
                emit_indent(buf, indent + 1)
                buf.write_string("_ => abort(\"uncaught error\")\n")
              }
              None => {
                emit_indent(buf, indent + 1)
                buf.write_string("_e => Result::Err(_e)\n")
              }
            }
          }
        }
        emit_indent(buf, indent)
        buf.write_char('}')
        return
      }
      // Option unwrap: `try { opt_expr } catch { _ | NotFound => default }` -> `match opt_expr { Some(_v) => _v; None => default }`
      if body.stmts.length() == 1 && arms.length() == 1 {
        let arm_uses_err = match arms[0].pat {
          Some(@ir.PatIdent(ename, _)) =>
            if starts_with_upper(ename) {
              ename != "NotFound"
            } else {
              expr_uses_var(arms[0].body, ename)
            }
          Some(@ir.PatVariant(_, vname, _, _, _)) => vname != "NotFound"
          _ => false
        }
        if !arm_uses_err {
          match body.stmts[0] {
            ExprStmt(inner) =>
              match infer_expr_type(inner, ctx) {
                Option(elem_ty) =>
                  if !expr_can_raise(inner, ctx) {
                    buf.write_string("match ")
                    emit_expr(buf, inner, indent, ctx)
                    buf.write_string(" {\n")
                    emit_indent(buf, indent + 1)
                    buf.write_string("Some(_v) => _v\n")
                    emit_indent(buf, indent + 1)
                    buf.write_string("None => ")
                    emit_expr_with_hint(
                      buf,
                      arms[0].body,
                      elem_ty,
                      indent + 1,
                      ctx,
                      false,
                    )
                    buf.write_char('\n')
                    emit_indent(buf, indent)
                    buf.write_char('}')
                    return
                  } else {
                    let arm_is_opt = is_option_expr(arms[0].body, ctx) ||
                      infer_expr_type(arms[0].body, ctx) == @ir.Never
                    if !arm_is_opt {
                      buf.write_string("match (try { ")
                      emit_expr(buf, inner, indent, ctx)
                      buf.write_string(" } catch { ")
                      match arms[0].pat {
                        None | Some(@ir.PatWildcard) =>
                          buf.write_string("_ => None")
                        Some(@ir.PatIdent(ename, _)) if !starts_with_upper(
                            ename,
                          ) => buf.write_string("_ => None")
                        Some(p) => {
                          emit_pattern(buf, p, ctx)
                          buf.write_string(" => None; _err => raise _err")
                        }
                      }
                      buf.write_string(" }) {\n")
                      emit_indent(buf, indent + 1)
                      buf.write_string("Some(_v) => _v\n")
                      emit_indent(buf, indent + 1)
                      buf.write_string("None => ")
                      emit_expr_with_hint(
                        buf,
                        arms[0].body,
                        elem_ty,
                        indent + 1,
                        ctx,
                        false,
                      )
                      buf.write_char('\n')
                      emit_indent(buf, indent)
                      buf.write_char('}')
                      return
                    }
                  }
                _ => {
                  let catchall = match arms[0].pat {
                    None | Some(@ir.PatWildcard) => true
                    _ => false
                  }
                  if catchall {
                    match inner {
                      @ir.Call(callee, _, args) =>
                        match callee {
                          @ir.Field(recv, "get") =>
                            if args.length() == 1 &&
                              !expr_can_raise(recv, ctx) &&
                              !expr_can_raise(args[0].value, ctx) {
                              match
                                resolve_alias_type(
                                  infer_expr_type(recv, ctx),
                                  ctx,
                                ) {
                                @ir.Array(_) => {
                                  let elem_ty = infer_expr_type(inner, ctx)
                                  buf.write_string("{ let __bmoon_g_recv = ")
                                  emit_expr(buf, recv, indent, ctx)
                                  buf.write_string(
                                    "; let __bmoon_g_idx = @runtime.to_i32(",
                                  )
                                  emit_expr(buf, args[0].value, indent, ctx)
                                  buf.write_string(
                                    "); if __bmoon_g_idx >= 0 && __bmoon_g_idx < @runtime.len(__bmoon_g_recv).to_int() { __bmoon_g_recv[__bmoon_g_idx] } else { ",
                                  )
                                  emit_expr_with_hint(
                                    buf,
                                    arms[0].body,
                                    elem_ty,
                                    indent,
                                    ctx,
                                    false,
                                  )
                                  buf.write_string(" } }")
                                  return
                                }
                                _ => ()
                              }
                            }
                          _ => ()
                        }
                      _ => ()
                    }
                    if !expr_can_raise(inner, ctx) &&
                      (match inner {
                        @ir.Call(_, _, _) => false
                        _ => true
                      }) {
                      emit_expr(buf, inner, indent, ctx)
                      return
                    }
                  }
                }
              }
            _ => ()
          }
        }
      }
      buf.write_string("try {\n")
      if body.stmts.length() == 1 {
        match body.stmts[0] {
          ExprStmt(Var(_) as v) => {
            emit_indent(buf, indent + 1)
            buf.write_char('(')
            emit_expr(buf, v, indent + 1, ctx)
            buf.write_string(")\n")
          }
          _ => {
            let tc_body_ctx : EmitCtx = { ..ctx, in_try_catch: true, }
            emit_block_stmts(buf, body, indent + 1, tc_body_ctx)
          }
        }
      } else {
        let tc_body_ctx : EmitCtx = { ..ctx, in_try_catch: true, }
        emit_block_stmts(buf, body, indent + 1, tc_body_ctx)
      }
      emit_indent(buf, indent)
      buf.write_string("} catch {\n")
      let mut has_catch_all = false
      let caught_errors = error_list_block(body, ctx)
      for arm in arms {
        emit_indent(buf, indent + 1)
        let is_reraise = match arm.body {
          Raise(Var("__bmoon_reraise__")) => true
          _ => false
        }
        if is_reraise {
          match arm.pat {
            Some(PatWildcard) | None => {
              has_catch_all = true
              buf.write_string("_bmoon_err => raise _bmoon_err\n")
            }
            Some(PatIdent(ename, _)) if !starts_with_upper(ename) => {
              has_catch_all = true
              let safe_e = escape_ident(ename)
              buf.write_string(safe_e + " => raise " + safe_e + "\n")
            }
            Some(p) => {
              emit_pattern(buf, p, ctx)
              buf.write_string(" as _bmoon_err => raise _bmoon_err\n")
            }
          }
        } else {
          let arm_undo : Array[(String, @ir.TypeRef?)] = []
          let custom_en : String? = match arm.pat {
            Some(PatIdent(ename, _)) if !starts_with_upper(ename) => {
              let custom : Array[String] = []
              if caught_errors.length() == 1 {
                let err = caught_errors[0]
                if ctx.error_types.contains(err) &&
                  (
                    ctx.enum_variants.contains(err) ||
                    ctx.struct_defs.contains(err)
                  ) {
                  custom.push(err)
                }
              }
              if custom.length() == 1 {
                Some(custom[0])
              } else {
                None
              }
            }
            _ => None
          }
          match custom_en {
            Some(en) => {
              let ename = match arm.pat {
                Some(PatIdent(n, _)) => n
                _ => "_"
              }
              let variants = match ctx.enum_variants.get(en) {
                Some(vs) => vs
                None => [en]
              }
              let esc_en = escape_type_name(en)
              for i = 0; i < variants.length(); i = i + 1 {
                if i > 0 {
                  emit_indent(buf, indent + 1)
                }
                let vn = variants[i]
                buf.write_string(esc_en)
                buf.write_string("::")
                buf.write_string(
                  if ctx.enum_variants.contains(en) {
                    vn
                  } else {
                    esc_en
                  },
                )
                if ctx.enum_variant_has_payload.contains(en + "::" + vn) ||
                  (vn == en && ctx.error_has_payload.contains(en)) {
                  buf.write_string("(..)")
                }
                buf.write_string(" as ")
                buf.write_string(escape_ident(ename))
                buf.write_string(" => ")
                let ce_undo : Array[(String, @ir.TypeRef?)] = []
                scoped_var_set(
                  ctx.var_types,
                  ce_undo,
                  ename,
                  @ir.Named(en, []),
                )
                emit_expr(buf, arm.body, indent + 1, ctx)
                restore_var_scope(ctx.var_types, ce_undo)
                buf.write_char('\n')
              }
              has_catch_all = false
              continue
            }
            None => ()
          }
          match arm.pat {
            Some(PatWildcard) => {
              has_catch_all = true
              emit_pattern(buf, arm.pat.unwrap(), ctx)
            }
            Some(PatIdent(ename, _)) => {
              if !starts_with_upper(ename) {
                has_catch_all = true
                let catch_ty = if caught_errors.length() == 1 &&
                  ctx.error_types.contains(caught_errors[0]) {
                  @ir.Named(caught_errors[0], [])
                } else {
                  @ir.Named("__bmoon_catch_err__", [])
                }
                scoped_var_set(ctx.var_types, arm_undo, ename, catch_ty)
              }
              emit_pattern(buf, arm.pat.unwrap(), ctx)
            }
            Some(p) => {
              emit_pattern(buf, p, ctx)
              bind_pat_var_types_scoped(p, @ir.Infer, ctx, arm_undo)
            }
            None => {
              has_catch_all = true
              buf.write_char('_')
            }
          }
          buf.write_string(" => ")
          emit_expr(buf, arm.body, indent + 1, ctx)
          restore_var_scope(ctx.var_types, arm_undo)
          buf.write_char('\n')
        }
      }
      if !has_catch_all {
        emit_indent(buf, indent + 1)
        if ctx.in_try_catch {
          buf.write_string("_bmoon_err => raise _bmoon_err\n")
        } else {
          buf.write_string("_ => abort(\"uncaught error\")\n")
        }
      }
      emit_indent(buf, indent)
      buf.write_char('}')
    }
    TryResult(inner) =>
      if !expr_can_raise(inner, ctx) &&
        (match infer_expr_type(inner, ctx) {
          @ir.Option(_) => true
          _ => false
        }) {
        buf.write_string("(match ")
        emit_expr(buf, inner, indent, ctx)
        buf.write_string(
          " { Some(_v) => Result::Ok(_v); None => Result::Err(()) })",
        )
      } else {
        buf.write_string("(try { Ok(")
        emit_expr(buf, inner, indent, ctx)
        buf.write_string(") } catch {\n")
        let errs = error_list_expr(inner, ctx)
        let err_en = if errs.length() == 1 { Some(errs[0]) } else { None }
        if !emit_custom_result_catch(buf, indent + 1, ctx, err_en) {
          emit_indent(buf, indent + 1)
          buf.write_string("_e => Result::Err(_e)\n")
        }
        emit_indent(buf, indent)
        buf.write_string("})")
      }
    Raise(inner) => {
      buf.write_string("raise ")
      match inner {
        Var(vname) if ctx.error_types.contains(vname) &&
          !has_var_type(ctx, vname) => {
          let en = escape_type_name(vname)
          buf.write_string(en)
          buf.write_string("::")
          buf.write_string(en)
        }
        _ => emit_expr(buf, inner, indent, ctx)
      }
    }
    Propagate(inner) =>
      if expr_can_raise(inner, ctx) {
        emit_expr(buf, inner, indent, ctx)
      } else {
        match infer_expr_type(inner, ctx) {
          @ir.Named("Result", _) => {
            buf.write_string("(match ")
            emit_expr(buf, inner, indent, ctx)
            buf.write_string(" { Ok(_v) => _v; Err(_e) => raise _e })")
          }
          @ir.Option(_) | @ir.Infer if ctx.cur_fn_returns_option => {
            buf.write_string("(match ")
            emit_expr(buf, inner, indent, ctx)
            buf.write_string(" { Some(_v) => _v; None => ")
            emit_early_return(buf, Some(@ir.EnumCtor("", "None")), indent, ctx)
            buf.write_string(" })")
          }
          @ir.Option(_) => {
            buf.write_string("(match ")
            emit_expr(buf, inner, indent, ctx)
            buf.write_string(
              " { Some(_v) => _v; None => raise @runtime.not_found_err() })",
            )
          }
          _ => emit_expr(buf, inner, indent, ctx)
        }
      }
    Assert(inner) => {
      match inner {
        Binary("==", lhs, rhs) => {
          let lt = resolve_alias_type(infer_expr_type(lhs, ctx), ctx)
          let rt = resolve_alias_type(infer_expr_type(rhs, ctx), ctx)
          let same_or_infer = lt == rt || lt == @ir.Infer || rt == @ir.Infer
          let showable = same_or_infer &&
            (match lt {
              @ir.Str
              | @ir.Bool
              | @ir.I32
              | @ir.I64
              | @ir.U32
              | @ir.U64
              | @ir.U16
              | @ir.U8
              | @ir.F64
              | @ir.F32 => true
              _ =>
                match rt {
                  @ir.Str
                  | @ir.Bool
                  | @ir.I32
                  | @ir.I64
                  | @ir.U32
                  | @ir.U64
                  | @ir.U16
                  | @ir.U8
                  | @ir.F64
                  | @ir.F32 => true
                  _ => false
                }
            })
          if showable {
            let cond_buf = StringBuilder()
            emit_expr(cond_buf, inner, indent, ctx)
            let cond_str = cond_buf.to_string()
            let byte_annot = if lt == @ir.U8 || rt == @ir.U8 {
              " : Byte"
            } else {
              ""
            }
            buf.write_string("{ let _a" + byte_annot + " = ")
            if lt == @ir.Infer && rt != @ir.Infer {
              emit_expr_with_hint(buf, lhs, rt, indent, ctx, false)
            } else {
              emit_expr(buf, lhs, indent, ctx)
            }
            buf.write_string("; let _b" + byte_annot + " = ")
            if rt == @ir.Infer && lt != @ir.Infer {
              emit_expr_with_hint(buf, rhs, lt, indent, ctx, false)
            } else {
              emit_expr(buf, rhs, indent, ctx)
            }
            buf.write_string("; if !(_a == _b) { abort(\"assertion failed: ")
            buf.write_string(escape_diag_str(cond_str))
            buf.write_string(" | lhs=\\{_a} rhs=\\{_b}\") } }")
            return
          }
        }
        _ => ()
      }
      let cond_buf = StringBuilder()
      emit_expr(cond_buf, inner, indent, ctx)
      let cond_str = cond_buf.to_string()
      buf.write_string("if !(")
      buf.write_string(cond_str)
      buf.write_string(") { abort(\"assertion failed: ")
      buf.write_string(escape_diag_str(cond_str))
      buf.write_string("\") }")
    }
    WithContext(_, body) => {
      buf.write_string("{\n")
      emit_block_stmts(buf, body, indent + 1, ctx)
      emit_indent(buf, indent)
      buf.write_char('}')
    }
    Perform(inner) => emit_expr(buf, inner, indent, ctx)
    Resume(inner_opt) =>
      match inner_opt {
        Some(e) => emit_expr(buf, e, indent, ctx)
        None =>
          if has_var_type(ctx, "resume") {
            buf.write_string("resume")
          } else {
            buf.write_string("()")
          }
      }
    Closure(params, ret, body) => {
      buf.write_string("fn(")
      for i = 0; i < params.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        buf.write_string(escape_ident(params[i].name))
        if params[i].ty != @ir.Infer {
          buf.write_string(" : ")
          buf.write_string(
            emit_type_with_imports(params[i].ty, ctx.pkg_imports),
          )
        }
      }
      buf.write_char(')')
      if ret != @ir.Infer {
        buf.write_string(" -> ")
        buf.write_string(emit_type_with_imports(ret, ctx.pkg_imports))
      }
      let c_undo : Array[(String, @ir.TypeRef?)] = []
      for p in params {
        if p.ty != @ir.Infer {
          scoped_var_set(ctx.var_types, c_undo, p.name, p.ty)
        }
      }
      let closure_ctx : EmitCtx = {
        ..ctx,
        in_try_catch: false,
        loop_defer_depth: 0,
        active_defers: [],
      }
      if expr_can_raise(body, closure_ctx) {
        buf.write_string(" raise")
      }
      match body {
        BlockExpr(blk) => {
          buf.write_string(" {\n")
          emit_block_stmts(buf, blk, indent + 1, closure_ctx)
          emit_indent(buf, indent)
          buf.write_char('}')
        }
        _ => {
          buf.write_string(" { ")
          emit_expr(buf, body, indent, closure_ctx)
          buf.write_string(" }")
        }
      }
      restore_var_scope(ctx.var_types, c_undo)
    }
    Range(s, e, inc) => {
      let et = match e {
        Some(x) => infer_expr_type(x, ctx)
        None => @ir.Infer
      }
      let st = match s {
        Some(x) => infer_expr_type(x, ctx)
        None => @ir.Infer
      }
      match s {
        Some(x) => emit_expr_with_hint(buf, x, et, indent, ctx, true)
        None => buf.write_string(emit_typed_int_lit("0", et))
      }
      if inc {
        buf.write_string("..=")
      } else {
        buf.write_string("..<")
      }
      match e {
        Some(x) => emit_expr_with_hint(buf, x, st, indent, ctx, true)
        None => ()
      }
    }
    ReturnExpr(e_opt) => emit_early_return(buf, e_opt, indent, ctx)
    BreakExpr(_, e_opt) =>
      if ctx.active_defers.length() > ctx.loop_defer_depth {
        buf.write_string("{\n")
        match e_opt {
          Some(e) => {
            emit_indent(buf, indent + 1)
            buf.write_string("let _bmoon_break_val = ")
            if needs_value_copy(e, ctx) {
              buf.write_char('(')
              emit_expr(buf, e, indent + 1, ctx)
              buf.write_string(")._bmoon_copy()")
            } else {
              emit_expr(buf, e, indent + 1, ctx)
            }
            buf.write_char('\n')
            emit_loop_defers(buf, indent + 1, ctx)
            emit_indent(buf, indent + 1)
            buf.write_string("break _bmoon_break_val\n")
          }
          None => {
            emit_loop_defers(buf, indent + 1, ctx)
            emit_indent(buf, indent + 1)
            buf.write_string("break\n")
          }
        }
        emit_indent(buf, indent)
        buf.write_char('}')
      } else {
        buf.write_string("break")
        match e_opt {
          Some(e) => {
            buf.write_char(' ')
            if needs_value_copy(e, ctx) {
              buf.write_char('(')
              emit_expr(buf, e, indent, ctx)
              buf.write_string(")._bmoon_copy()")
            } else {
              emit_expr(buf, e, indent, ctx)
            }
          }
          None => ()
        }
      }
    ContinueExpr(_) =>
      if ctx.active_defers.length() > ctx.loop_defer_depth {
        buf.write_string("{\n")
        emit_loop_defers(buf, indent + 1, ctx)
        emit_indent(buf, indent + 1)
        buf.write_string("continue\n")
        emit_indent(buf, indent)
        buf.write_char('}')
      } else {
        buf.write_string("continue")
      }
    WhileExpr(_, cond, body) => {
      buf.write_string("while ")
      emit_expr(buf, cond, indent, ctx)
      buf.write_string(" {\n")
      let we_ctx : EmitCtx = {
        ..ctx,
        loop_defer_depth: ctx.active_defers.length(),
      }
      emit_block_stmts(buf, body, indent + 1, we_ctx)
      emit_indent(buf, indent)
      buf.write_char('}')
    }
    ForExpr(_, pat, iter, body, else_body) => {
      buf.write_string("for ")
      emit_pattern(buf, pat, ctx)
      buf.write_string(" in ")
      let loop_var_u64 = match (pat, iter, infer_expr_type(iter, ctx)) {
        (PatIdent(x, _), @ir.Range(Some(_), Some(_), _), @ir.Infer) =>
          loop_var_used_as_u64_block(body, x, ctx)
        _ => false
      }
      if loop_var_u64 {
        match iter {
          @ir.Range(lo, hi, inc) => {
            match lo {
              Some(x) =>
                emit_expr_with_hint(buf, x, @ir.U64, indent, ctx, true)
              None => ()
            }
            buf.write_string(if inc { "..=" } else { "..<" })
            match hi {
              Some(x) =>
                emit_expr_with_hint(buf, x, @ir.U64, indent, ctx, true)
              None => ()
            }
          }
          _ => emit_expr(buf, iter, indent, ctx)
        }
      } else {
        emit_expr(buf, iter, indent, ctx)
      }
      buf.write_string(" {\n")
      let fe_ctx : EmitCtx = {
        ..ctx,
        loop_defer_depth: ctx.active_defers.length(),
      }
      emit_block_stmts(buf, body, indent + 1, fe_ctx)
      emit_indent(buf, indent)
      buf.write_char('}')
      match else_body {
        Some(eb) => {
          // Blood `for ... { .. } else { .. }` is MoonBit's `nobreak` clause.
          buf.write_string(" nobreak {\n")
          emit_block_stmts(buf, eb, indent + 1, ctx)
          emit_indent(buf, indent)
          buf.write_char('}')
        }
        None => ()
      }
    }
    LoopExpr(_, body) => {
      buf.write_string("while true {\n")
      let le_ctx : EmitCtx = {
        ..ctx,
        loop_defer_depth: ctx.active_defers.length(),
      }
      emit_block_stmts(buf, body, indent + 1, le_ctx)
      emit_indent(buf, indent)
      buf.write_string("} nobreak { abort(\"unreachable\") }")
    }
  }
}

///|
fn expr_may_have_side_effect(e : @ir.Expr) -> Bool {
  match e {
    IntLit(_)
    | FloatLit(_)
    | BoolLit(_)
    | CharLit(_)
    | StringLit(_)
    | BytesLit(_)
    | UnitLit
    | Var(_)
    | EnumCtor(_, _) => false
    Field(recv, _) => expr_may_have_side_effect(recv)
    Unary(_, x) | Cast(x, _) => expr_may_have_side_effect(x)
    Binary(_, a, b) =>
      expr_may_have_side_effect(a) || expr_may_have_side_effect(b)
    _ => true
  }
}

///|
fn emit_loop_defers(buf : StringBuilder, indent : Int32, ctx : EmitCtx) -> Unit {
  if ctx.active_defers.length() > ctx.loop_defer_depth {
    let defer_ctx : EmitCtx = { ..ctx, active_defers: [], loop_defer_depth: 0, }
    let mut di = ctx.active_defers.length() - 1
    while di >= ctx.loop_defer_depth {
      emit_indent(buf, indent)
      emit_unit_expr(buf, ctx.active_defers[di], indent, defer_ctx)
      buf.write_char('\n')
      di = di - 1
    }
  }
}
