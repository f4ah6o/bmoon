///|
test "case conversion includes Latin, Greek and Cyrillic endpoints but skips punctuation" {
  // Pairs cross the multiplication sign, Latin parity changes and Cyrillic blocks.
  let upper = "@AZ[ÀÖ×ØÞĀĮĲĶĹŇŊŶŹŽŸΑΡΣΫЀЏАЯ"
  let lower = "@az[àö×øþāįĳķĺňŋŷźžÿαρσϋѐџая"
  assert_eq(@runtime.unorm_lower(upper), lower)
  assert_eq(@runtime.unorm_upper(lower), upper)
  assert_eq(@runtime.unorm_upper("ßςı"), "SSΣI")
  assert_eq(@runtime.unorm_lower("İ"), "i\u{0307}")
}

///|
test "Turkic and Lithuanian dots and Greek final sigma depend on context" {
  for locale in ["tr-TR", "az"] {
    assert_eq(@runtime.unorm_lower_locale("IİI\u{0307}I", locale), "ıiiı")
    assert_eq(@runtime.unorm_upper_locale("iı", locale), "İI")
  }
  assert_eq(@runtime.unorm_lower_locale("Iİ", "en"), "ii\u{0307}")
  assert_eq(
    @runtime.unorm_lower_locale("ÌÍĨ", "lt"),
    "i\u{0307}\u{0300}i\u{0307}\u{0301}i\u{0307}\u{0303}",
  )
  assert_eq(@runtime.unorm_upper_locale("i\u{0307}j\u{0307}", "lt"), "IJ")
  assert_eq(
    @runtime.unorm_lower_locale("Σ ΟΣ ΣΑ ΑΣΑ", "el"),
    "σ ος σα ασα",
  )
}

///|
test "canonical normalization reorders marks within each starter and keeps ties stable" {
  let decomposed = "A\u{030a}e\u{0301}N\u{0303}KΩ"
  assert_eq(@runtime.unorm_nfd("ÅéÑKΩ"), decomposed)
  assert_eq(@runtime.unorm_nfc(decomposed), "ÅéÑKΩ")
  assert_eq(
    @runtime.unorm_nfd("Q\u{0300}\u{0301}\u{0323}X\u{0300}\u{0323}"),
    "Q\u{0323}\u{0300}\u{0301}X\u{0323}\u{0300}",
  )
}

///|
test "grapheme boundaries preserve combining marks, CRLF, flag pairs and joined emoji" {
  // Blood slices UTF-8 at these offsets, before converting the JS indices to UTF-16.
  // Intl.Segmenter indices were converted to the byte lengths of the prefixes.
  assert_eq(@runtime.fonts_grapheme_breaks(""), [0UL])
  assert_eq(
    @runtime.fonts_grapheme_breaks("e\u{0301}\r\n🇦🇿🇿👍🏿"),
    [0UL, 3UL, 5UL, 13UL, 17UL, 25UL],
  )
  assert_eq(
    @runtime.fonts_grapheme_breaks("👩🏽\u{200d}💻✈\u{fe0f}x"),
    [0UL, 15UL, 21UL, 22UL],
  )
  assert_eq(
    @runtime.fonts_grapheme_breaks(
      "a\u{0300}b\u{036f}c\u{1ab0}d\u{1dc0}e\u{20d0}f\u{fe20}g\u{e0100}",
    ),
    [0UL, 3UL, 6UL, 10UL, 14UL, 18UL, 22UL, 27UL],
  )
}

///|
test "word and sentence boundaries distinguish internal apostrophes and closing punctuation" {
  assert_eq(@runtime.fonts_intl_word_breaks(""), [0UL])
  assert_eq(@runtime.fonts_sentence_breaks(""), [0UL])
  assert_eq(@runtime.fonts_intl_word_breaks("don't  stop!"), [
    0UL, 5UL, 7UL, 11UL, 12UL,
  ])
  assert_eq(@runtime.fonts_intl_word_breaks("cafe\u{0301}’s x’"), [
    0UL, 10UL, 11UL, 12UL, 15UL,
  ])
  assert_eq(@runtime.fonts_intl_word_breaks("co-op AB\u{2000}\u{200a}CD"), [
    0UL, 2UL, 3UL, 5UL, 6UL, 8UL, 14UL, 16UL,
  ])
  assert_eq(@runtime.fonts_sentence_breaks("Done!”  Next?\u{3000}終。"), [
    0UL, 10UL, 18UL, 24UL,
  ])
  assert_eq(@runtime.fonts_sentence_breaks("A?!')  Hello. OK"), [
    0UL, 7UL, 14UL, 16UL,
  ])
}

///|
test "canonical order separates overlays, cedilla, lower and upper marks at a joiner" {
  // Representative endpoints in the Unicode 15 Combining Diacritical Marks block.
  for
    (cls, points) in [
      (0, [0x41, 0x034f, 0x3041]),
      (1, [0x0334, 0x0338]),
      (202, [0x0327, 0x0328]),
      (
        220,
        [
          0x0316, 0x0319, 0x031c, 0x0320, 0x0323, 0x0326, 0x0329, 0x0333, 0x0339,
          0x033c, 0x0347, 0x0349, 0x034d, 0x034e, 0x0353, 0x0356, 0x0359, 0x035a,
        ],
      ),
      (
        230,
        [
          0x0300, 0x0314, 0x033d, 0x0344, 0x0346, 0x034a, 0x034c, 0x0350, 0x0352,
          0x0357, 0x035b, 0x0363, 0x036f,
        ],
      ),
    ] {
    for cp in points {
      assert_eq(
        @runtime.unorm_combining_class(cp).to_int(),
        cls,
        msg=cp.to_string(),
      )
    }
  }
  assert_eq(
    @runtime.unorm_nfd(
      "Q\u{0300}\u{0323}\u{0327}\u{0334}\u{034f}\u{0301}\u{0328}",
    ),
    "Q\u{0334}\u{0327}\u{0323}\u{0300}\u{034f}\u{0328}\u{0301}",
  )
}

///|
test "letters and numbers exclude punctuation and join controls" {
  for
    cp in [
      0x30, 0x39, 0x41, 0x5a, 0x61, 0x7a, 0x0660, 0x0669, 0x06f0, 0x06f9, 0x0966,
      0x096f, 0xff10, 0xff19, 0x05d0, 0x3041,
    ] {
    assert_true(@runtime.unorm_is_letter_or_number(cp), msg=cp.to_string())
  }
  for cp in [0x2f, 0x3a, 0x40, 0x5b, 0x5f, 0x60, 0x7b, 0x7f, 0x0300, 0x200c] {
    assert_false(@runtime.unorm_is_letter_or_number(cp), msg=cp.to_string())
  }
}

///|
test "Unicode 16.0.0 ID_Start and ID_Continue tables cover Other_ID and new scripts" {
  // Other_ID_Start, table endpoints, & Unicode 16.0.0 additions (Todhri, Garay, Kirat Rai, Cyrillic Ext-C, Arabic Ext-C)
  for
    cp in [
      0x0024, 0x005F, 0x00AA, 0x1885, 0x1886, 0x2118, 0x212E, 0x309B, 0x309C,
      0xD7FB, 0x1C89, 0x105C0, 0x10D4A, 0x10EC2, 0x16D40, 0x31350, 0x33479,
    ] {
    assert_true(@runtime.unorm_id_start(cp), msg=cp.to_string())
    assert_true(@runtime.unorm_id_continue(cp), msg=cp.to_string())
  }
  // ID_Continue-only code points (Other_ID_Continue, ZWNJ/ZWJ, combining marks, Katakana middle dots, VS Supplement edges)
  for
    cp in [
      0x0030, 0x00B7, 0x0300, 0x0387, 0x1369, 0x19DA, 0x200C, 0x200D, 0x30FB,
      0xFF65, 0xE0100, 0xE01EF,
    ] {
    assert_false(@runtime.unorm_id_start(cp), msg=cp.to_string())
    assert_true(@runtime.unorm_id_continue(cp), msg=cp.to_string())
  }
  // Non-identifier punctuation, ASCII/non-ASCII boundary, table edges, UTF-16 surrogates, emoji, max/out-of-range
  for
    cp in [
      -1, 0x0000, 0x007F, 0x0080, 0x00A0, 0x00AB, 0x200B, 0x2100, 0xD7FC,
      0xD800, 0xDBFF, 0xDC00, 0xDFFF, 0x1F600, 0x3347A, 0xE01F0, 0x10FFFF,
      0x110000,
    ] {
    assert_false(@runtime.unorm_id_start(cp), msg=cp.to_string())
    assert_false(@runtime.unorm_id_continue(cp), msg=cp.to_string())
  }
}
