///|
test "UTF-8 scalar endpoints use the exact bytes and width at a nonzero offset" {
  // Expected encodings include the unused bytes before and after the write.
  for
    row in [
      (0x7f, 1UL, "aa7faaaaaaaa"),
      (0x80, 2UL, "aac280aaaaaa"),
      (0x7ff, 2UL, "aadfbfaaaaaa"),
      (0x800, 3UL, "aae0a080aaaa"),
      (0xd7ff, 3UL, "aaed9fbfaaaa"),
      (0xe000, 3UL, "aaee8080aaaa"),
      (0xffff, 3UL, "aaefbfbfaaaa"),
      (0x10000, 4UL, "aaf0908080aa"),
      (0x10ffff, 4UL, "aaf48fbfbfaa"),
    ] {
    let buf = Array::make(6, b'\xaa')
    assert_eq(@runtime.bytes_encode_utf8_at(buf, 1, row.0), row.1)
    assert_eq(@runtime.enc_hex_str(buf), row.2)
    let decoded = @runtime.bytes_decode_utf8_at(buf, 1UL)
    assert_eq((decoded.c, decoded.len), (row.0.reinterpret_as_uint(), row.1))
  }
}

///|
test "string searches and character boundaries use UTF-8 byte indices" {
  // Boundaries in bytes are 0, 1, 3, 7, 8 and 10.
  let text = "aé😀aé"
  let floors = [0UL, 1UL, 1UL, 3UL, 3UL, 3UL, 3UL, 7UL, 8UL, 8UL, 10UL]
  for i, floor in floors {
    assert_eq(@runtime.str_floor_char_boundary(text, i), floor)
    assert_eq(@runtime.str_is_char_boundary(text, i), i.to_uint64() == floor)
  }
  assert_false(@runtime.str_is_char_boundary(text, 11))
  assert_eq(@runtime.str_floor_char_boundary(text, 11), 10UL)
  assert_eq(@runtime.str_find(text, "aé"), Some(0UL))
  assert_eq(@runtime.str_find_from(text, "aé", 1), Some(7UL))
  assert_eq(@runtime.str_find_from(text, "aé", 7), Some(7UL))
  assert_eq(@runtime.str_find_from(text, "aé", 8), None)
  assert_eq(@runtime.str_find_from(text, "", 10), Some(10UL))
  assert_eq(@runtime.str_find_from(text, "", 11), None)
  assert_eq(@runtime.str_rfind(text, text), Some(0UL))
  assert_eq(@runtime.str_rfind(text, "é"), Some(8UL))
  assert_eq(@runtime.str_rfind(text, "aé😀"), Some(0UL))
  assert_eq(@runtime.str_rfind(text, "aé😁"), None)
  assert_eq(@runtime.str_rfind(text, ""), Some(10UL))
}

///|
test "little endian loads and stores preserve neighbors and range ends" {
  let bytes = @runtime.bytes_of_str("x01234567x")
  assert_eq(@runtime.bytes_load_u64_le(bytes, 1), 0x3736353433323130UL)
  @runtime.bytes_store_u32_le_slice(bytes, 2, 0x1234_5678U)
  assert_eq(@runtime.enc_hex_str(bytes), "78307856341235363778")
  assert_eq(@runtime.bytes_find_byte_range(bytes, 0, 2, b'x'), 0UL)
  assert_eq(@runtime.bytes_find_byte_range(bytes, 1, 2, b'x'), 2UL)
  assert_eq(@runtime.bytes_find_byte_range(bytes, 1, 3, b'x'), 2UL)
  assert_eq(@runtime.bytes_find_byte_range(bytes, 3, 10, b'x'), 9UL)
  assert_eq(@runtime.bytes_find_byte_range(bytes, 3, 8, b'x'), 8UL)
  assert_eq(@runtime.bytes_find_byte_range(bytes, 0, 10, b'!'), 10UL)
}

///|
test "URL references replace the correct components of a base URL" {
  let base = "https://a.example/dir/file?old#here"
  for
    row in [
      ("#next", "https://a.example/dir/file?old#next"),
      ("?new#next", "https://a.example/dir/file?new#next"),
      ("//b.example/root", "https://b.example/root"),
      ("/r/./s/../t", "https://a.example/r/t"),
      ("../../top", "https://a.example/top"),
      ("http://b.example/path", "http://b.example/path"),
    ] {
    assert_eq(@runtime.url_resolve(base, row.0).text, row.1)
  }
}

///|
test "SIMD byte masks keep lane order and swizzles zero out-of-range indices" {
  let bytes = @runtime.bytes_of_str("x0123456789ABCDEF")
  let table = @runtime.simd_u8x16_load(bytes, 1)
  let hit = @runtime.simd_ge(table, @runtime.simd_u8x16_splat(65))
  assert_eq(@runtime.simd_boolx16_bitmask(hit), 0xfc00U)
  let selected = @runtime.simd_u8x16_select(
    hit,
    table,
    @runtime.simd_u8x16_splat(0),
  )
  assert_eq(selected.lanes[9], b'\x00')
  assert_eq(selected.lanes[10], b'A')
  assert_eq(selected.lanes[15], b'F')
  let idx = @runtime.simd_u8x16_load([b'\x0f', b'\x10', b'\xff'], 0)
  let result = @runtime.simd_u8x16_swizzle(table, idx)
  assert_eq(result.lanes[0], b'F')
  assert_eq(result.lanes[1], b'\x00')
  assert_eq(result.lanes[2], b'\x00')
  assert_eq(result.lanes[15], b'0')
}

///|
test "Base64 tails use the selected alphabet and reject data after padding" {
  for
    row in [
      (b"\xfb", "+w==", "-w"),
      (b"\xfb\xff", "+/8=", "-_8"),
      (b"\xfb\xff\xff", "+///", "-___"),
      (b"\x00\x01\x02\xfa\xff", "AAEC+v8=", "AAEC-v8"),
    ] {
    assert_eq(@runtime.enc_base64_str(row.0, Standard), row.1)
    assert_eq(@runtime.enc_base64_str(row.0, UrlNoPad), row.2)
    assert_eq(
      @runtime.enc_base64_decode_vec(row.1, Standard),
      @runtime.bytes_to_array(row.0),
    )
    assert_eq(
      @runtime.enc_base64_decode_vec(row.2, UrlNoPad),
      @runtime.bytes_to_array(row.0),
    )
  }
  assert_eq(@runtime.enc_base64_decode_vec(" \t+w\r\n==", Standard), [b'\xfb'])
  for item in [("A", 1UL), ("AA=A", 3UL), ("AA===", 4UL), ("-_8=", 0UL)] {
    let at = try {
      ignore(@runtime.enc_base64_decode_vec(item.0, Standard))
      None
    } catch {
      @runtime.Malformed(at~) => Some(at)
    }
    assert_eq(at, Some(item.1))
  }
}

///|
test "raw DEFLATE enforces output limits for dynamic and overlapping fixed blocks" {
  // zlib dynamic Huffman literals and a fixed Huffman back-reference, respectively.
  let dynamic = b"\x05\xc1\x81\x00\x00\x00\x00\x00\x90\x56\xff\x13\x00\x00\x80"
  let fixed = b"\x4b\x4c\x4a\x4e\x44\x42\x00"
  for row in [(dynamic, "aaaaaaaaaaaaaaaaaaaa"), (fixed, "abcabcabcabcabc")] {
    let size = row.1.length()
    let decoded = @runtime.deflate_inflate_raw(row.0, size)
    assert_eq(decoded, @runtime.bytes_of_str(row.1))
    let rejected = try {
      ignore(@runtime.deflate_inflate_raw(row.0, size - 1))
      false
    } catch {
      @runtime.Malformed(_) => true
    }
    assert_true(rejected)
  }
}

///|
test "HTML decoders distinguish UTF-16 byte order, unpaired units and Windows-1252" {
  let le = b"\x41\x00\x00\xd8\x00\xdc\xff\xdb\xff\xdf"
  let be = b"\x00\x41\xd8\x00\xdc\x00\xdb\xff\xdf\xff"
  for row in [(le, " UTF-16LE "), (be, "utf-16be")] {
    assert_eq(@runtime.html_decode(row.0, row.1), "A\u{10000}\u{10ffff}")
  }
  assert_eq(
    @runtime.html_decode(b"\x00\xdc\x00\xd8A\x00", "utf-16le"),
    "��A",
  )
  assert_eq(
    @runtime.html_decode(b"\x7f\x80\x9f\xa0", "latin1"),
    "\u{7f}€Ÿ\u{a0}",
  )
}
