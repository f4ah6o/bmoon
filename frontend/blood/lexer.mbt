///|
fn is_ident_start(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_'
}

///|
fn is_ident_continue(c : Char) -> Bool {
  is_ident_start(c) || (c >= '0' && c <= '9')
}

///|
fn is_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
fn is_hex_digit(c : Char) -> Bool {
  is_digit(c) || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
}

///|
fn is_bin_digit(c : Char) -> Bool {
  c == '0' || c == '1'
}

///|
fn is_oct_digit(c : Char) -> Bool {
  c >= '0' && c <= '7'
}

///|
fn chars_to_string(chars : Array[Char], start : Int32, end : Int32) -> String {
  let buf = StringBuilder()
  for i = start; i < end; i = i + 1 {
    buf.write_char(chars[i])
  }
  buf.to_string()
}

///|
/// Scan a double-quoted string body starting right after the opening `"`.
/// Handles escapes and nested `${...}` interpolation blocks (including nested
/// strings and braces inside `${...}`).
fn scan_quoted_string(
  chars : Array[Char],
  n : Int32,
  i_ref : Ref[Int32],
  line_ref : Ref[Int32],
  col_ref : Ref[Int32],
  allow_interp : Bool,
) -> String {
  let buf = StringBuilder()
  let mut i = i_ref.val
  let mut line = line_ref.val
  let mut col = col_ref.val
  while i < n && chars[i] != '"' {
    let ch = chars[i]
    if ch == '\\' && i + 1 < n {
      buf.write_char(ch)
      buf.write_char(chars[i + 1])
      if chars[i + 1] == '\n' {
        line = line + 1
        col = 1
      } else {
        col = col + 2
      }
      i = i + 2
    } else if allow_interp && ch == '$' && i + 1 < n && chars[i + 1] == '{' {
      buf.write_char('$')
      buf.write_char('{')
      i = i + 2
      col = col + 2
      let mut depth = 1
      while i < n && depth > 0 {
        let ic = chars[i]
        if ic == '"' {
          buf.write_char('"')
          i = i + 1
          col = col + 1
          let sub_i : Ref[Int32] = { val: i, }
          let sub_line : Ref[Int32] = { val: line, }
          let sub_col : Ref[Int32] = { val: col, }
          let inner = scan_quoted_string(
            chars, n, sub_i, sub_line, sub_col, true,
          )
          buf.write_string(inner)
          buf.write_char('"')
          i = sub_i.val
          line = sub_line.val
          col = sub_col.val
        } else if ic == '\'' {
          buf.write_char('\'')
          i = i + 1
          col = col + 1
          while i < n && chars[i] != '\'' {
            if chars[i] == '\\' && i + 1 < n {
              buf.write_char(chars[i])
              buf.write_char(chars[i + 1])
              i = i + 2
              col = col + 2
            } else {
              buf.write_char(chars[i])
              i = i + 1
              col = col + 1
            }
          }
          if i < n && chars[i] == '\'' {
            buf.write_char('\'')
            i = i + 1
            col = col + 1
          }
        } else {
          if ic == '{' {
            depth = depth + 1
          } else if ic == '}' {
            depth = depth - 1
          }
          if ic == '\n' {
            line = line + 1
            col = 1
          } else {
            col = col + 1
          }
          buf.write_char(ic)
          i = i + 1
        }
      }
    } else {
      if ch == '\n' {
        line = line + 1
        col = 1
      } else {
        col = col + 1
      }
      buf.write_char(ch)
      i = i + 1
    }
  }
  if i < n && chars[i] == '"' {
    i = i + 1
    col = col + 1
  }
  i_ref.val = i
  line_ref.val = line
  col_ref.val = col
  buf.to_string()
}

///|
/// Dedent and encode a triple-quoted multiline string literal (`"""..."""`).
/// Strips a single leading newline after the opening `"""`, dedents lines using
/// the indentation of the closing `"""` line (removing that trailing newline
/// and indentation), and preserves valid backslash escapes while escaping bare
/// quotes, newlines, tabs, and `$`.
fn format_triple_quoted_string(raw : Array[Char]) -> String {
  let mut start = 0
  let mut end = raw.length()
  // Strip single leading newline (\r\n or \n) immediately after opening `"""`
  if start < end &&
    raw[start] == '\r' &&
    start + 1 < end &&
    raw[start + 1] == '\n' {
    start = start + 2
  } else if start < end && raw[start] == '\n' {
    start = start + 1
  }
  // Check closing-line indentation (spaces/tabs after the last `\n`)
  let mut last_nl = -1
  for k = start; k < end; k = k + 1 {
    if raw[k] == '\n' {
      last_nl = k
    }
  }
  let indent : Array[Char] = []
  if last_nl >= start {
    let mut only_ws = true
    for k = last_nl + 1; k < end; k = k + 1 {
      if raw[k] != ' ' && raw[k] != '\t' {
        only_ws = false
        break
      }
    }
    if only_ws {
      for k = last_nl + 1; k < end; k = k + 1 {
        indent.push(raw[k])
      }
      end = last_nl
      if end > start && raw[end - 1] == '\r' {
        end = end - 1
      }
    }
  }
  // Dedent each line by stripping up to `indent` prefix
  let dedented : Array[Char] = []
  let indent_len = indent.length()
  let mut pos = start
  while pos < end {
    if indent_len > 0 {
      let mut m = 0
      while m < indent_len && pos + m < end && raw[pos + m] == indent[m] {
        m = m + 1
      }
      pos = pos + m
    }
    while pos < end && raw[pos] != '\n' {
      if raw[pos] == '\r' && pos + 1 < end && raw[pos + 1] == '\n' {
        pos = pos + 1
        break
      }
      dedented.push(raw[pos])
      pos = pos + 1
    }
    if pos < end && raw[pos] == '\n' {
      dedented.push('\n')
      pos = pos + 1
    }
  }
  // Encode into StringLit representation
  let buf = StringBuilder()
  let dlen = dedented.length()
  let mut k = 0
  while k < dlen {
    let tch = dedented[k]
    if tch == '\n' {
      buf.write_string("\\n")
      k = k + 1
    } else if tch == '\r' {
      buf.write_string("\\r")
      k = k + 1
    } else if tch == '\t' {
      buf.write_string("\\t")
      k = k + 1
    } else if tch == '"' {
      buf.write_string("\\\"")
      k = k + 1
    } else if tch == '\\' {
      if k + 1 < dlen {
        let next = dedented[k + 1]
        if next == '\\' ||
          next == 'n' ||
          next == 'r' ||
          next == 't' ||
          next == 'b' ||
          next == '"' ||
          next == '\'' ||
          next == '0' ||
          next == 'x' ||
          next == 'u' ||
          next == '$' {
          buf.write_char('\\')
          buf.write_char(next)
          k = k + 2
        } else {
          buf.write_string("\\\\")
          k = k + 1
        }
      } else {
        buf.write_string("\\\\")
        k = k + 1
      }
    } else if tch == '$' {
      if k + 1 < dlen && dedented[k + 1] == '$' {
        buf.write_string("\\$")
        k = k + 2
      } else {
        buf.write_string("\\$")
        k = k + 1
      }
    } else {
      buf.write_char(tch)
      k = k + 1
    }
  }
  buf.to_string()
}

///|
fn cu_is_ident_start(c : Int32) -> Bool {
  (c >= 97 && c <= 122) || (c >= 65 && c <= 90) || c == 95
}

///|
fn cu_is_digit(c : Int32) -> Bool {
  c >= 48 && c <= 57
}

///|
fn cu_is_ident_continue(c : Int32) -> Bool {
  cu_is_ident_start(c) || cu_is_digit(c)
}

///|
fn cu_is_hex_digit(c : Int32) -> Bool {
  cu_is_digit(c) || (c >= 97 && c <= 102) || (c >= 65 && c <= 70)
}

///|
fn cu_is_bin_digit(c : Int32) -> Bool {
  c == 48 || c == 49
}

///|
fn cu_is_oct_digit(c : Int32) -> Bool {
  c >= 48 && c <= 55
}

///|
fn scan_quoted_string_bmp(
  source : String,
  n : Int32,
  i_ref : Ref[Int32],
  line_ref : Ref[Int32],
  col_ref : Ref[Int32],
  allow_interp : Bool,
) -> String {
  let body_start = i_ref.val
  let mut i = body_start
  let mut line = line_ref.val
  let mut col = col_ref.val
  while i < n && source.code_unit_at(i).to_int() != 34 {
    let ch = source.code_unit_at(i).to_int()
    if ch == 92 && i + 1 < n {
      if source.code_unit_at(i + 1).to_int() == 10 {
        line = line + 1
        col = 1
      } else {
        col = col + 2
      }
      i = i + 2
    } else if allow_interp &&
      ch == 36 &&
      i + 1 < n &&
      source.code_unit_at(i + 1).to_int() == 123 {
      i = i + 2
      col = col + 2
      let mut depth = 1
      while i < n && depth > 0 {
        let ic = source.code_unit_at(i).to_int()
        if ic == 34 {
          i = i + 1
          col = col + 1
          let sub_i : Ref[Int32] = { val: i, }
          let sub_line : Ref[Int32] = { val: line, }
          let sub_col : Ref[Int32] = { val: col, }
          let _ = scan_quoted_string_bmp(
            source, n, sub_i, sub_line, sub_col, true,
          )
          i = sub_i.val
          line = sub_line.val
          col = sub_col.val
        } else if ic == 39 {
          i = i + 1
          col = col + 1
          while i < n && source.code_unit_at(i).to_int() != 39 {
            if source.code_unit_at(i).to_int() == 92 && i + 1 < n {
              i = i + 2
              col = col + 2
            } else {
              i = i + 1
              col = col + 1
            }
          }
          if i < n && source.code_unit_at(i).to_int() == 39 {
            i = i + 1
            col = col + 1
          }
        } else {
          if ic == 123 {
            depth = depth + 1
          } else if ic == 125 {
            depth = depth - 1
          }
          if ic == 10 {
            line = line + 1
            col = 1
          } else {
            col = col + 1
          }
          i = i + 1
        }
      }
    } else {
      if ch == 10 {
        line = line + 1
        col = 1
      } else {
        col = col + 1
      }
      i = i + 1
    }
  }
  let body_end = i
  if i < n && source.code_unit_at(i).to_int() == 34 {
    i = i + 1
    col = col + 1
  }
  i_ref.val = i
  line_ref.val = line
  col_ref.val = col
  source.unsafe_substring(start=body_start, end=body_end)
}

///|
/// Zero-copy BMP/ASCII lexer fast path (used whenever `source` contains no UTF-16 surrogates).
/// Produces bit-identical `Token` kinds and `Span` offsets as `tokenize_chars` without
/// allocating `Array[Char]` or per-token `StringBuilder`s.
fn tokenize_bmp(source : String) -> Array[Token] {
  let n = source.length()
  let tokens : Array[Token] = []
  let mut i = 0
  let mut line = 1
  let mut col = 1
  while i < n {
    let c = source.code_unit_at(i).to_int()
    if c == 32 || c == 9 || c == 13 {
      i = i + 1
      col = col + 1
      continue
    }
    if c == 10 {
      tokens.push({ kind: Newline, span: { start: i, end: i + 1, line, col, }, })
      i = i + 1
      line = line + 1
      col = 1
      continue
    }
    // Line comment (including /// doc comments)
    if c == 47 && i + 1 < n && source.code_unit_at(i + 1).to_int() == 47 {
      i = i + 2
      col = col + 2
      while i < n && source.code_unit_at(i).to_int() != 10 {
        i = i + 1
        col = col + 1
      }
      continue
    }
    // Block comment (nested)
    if c == 47 && i + 1 < n && source.code_unit_at(i + 1).to_int() == 42 {
      i = i + 2
      col = col + 2
      let mut depth = 1
      while i < n && depth > 0 {
        let bc = source.code_unit_at(i).to_int()
        if bc == 47 && i + 1 < n && source.code_unit_at(i + 1).to_int() == 42 {
          depth = depth + 1
          i = i + 2
          col = col + 2
        } else if bc == 42 &&
          i + 1 < n &&
          source.code_unit_at(i + 1).to_int() == 47 {
          depth = depth - 1
          i = i + 2
          col = col + 2
        } else if bc == 10 {
          i = i + 1
          line = line + 1
          col = 1
        } else {
          i = i + 1
          col = col + 1
        }
      }
      continue
    }
    let start = i
    let start_line = line
    let start_col = col
    // Byte string literal: b"..."
    if c == 98 && i + 1 < n && source.code_unit_at(i + 1).to_int() == 34 {
      let i_ref : Ref[Int32] = { val: i + 2, }
      let line_ref : Ref[Int32] = { val: line, }
      let col_ref : Ref[Int32] = { val: col + 2, }
      let content = scan_quoted_string_bmp(
        source, n, i_ref, line_ref, col_ref, false,
      )
      i = i_ref.val
      line = line_ref.val
      col = col_ref.val
      tokens.push({
        kind: ByteStringLit(content),
        span: { start, end: i, line: start_line, col: start_col, },
      })
      continue
    }
    // Raw identifier: `r#name` when `r#` is not followed by a string quote.
    // `r#"..."#` stays a raw string literal.
    if c == 114 &&
      i + 2 < n &&
      source.code_unit_at(i + 1).to_int() == 35 &&
      source.code_unit_at(i + 2).to_int() != 34 &&
      cu_is_ident_start(source.code_unit_at(i + 2).to_int()) {
      let mut j = i + 2
      while j < n && cu_is_ident_continue(source.code_unit_at(j).to_int()) {
        j = j + 1
      }
      let name = source.unsafe_substring(start=i + 2, end=j)
      tokens.push({
        kind: Ident(name),
        span: { start, end: j, line: start_line, col: start_col, },
      })
      col = col + (j - i)
      i = j
      continue
    }
    // Raw string literal: r"..." or r#"..."#
    if c == 114 &&
      i + 1 < n &&
      (
        source.code_unit_at(i + 1).to_int() == 34 ||
        source.code_unit_at(i + 1).to_int() == 35
      ) {
      let mut j = i + 1
      let mut hashes = 0
      while j < n && source.code_unit_at(j).to_int() == 35 {
        hashes = hashes + 1
        j = j + 1
      }
      if j < n && source.code_unit_at(j).to_int() == 34 {
        j = j + 1
        let buf = StringBuilder()
        let mut cur_line = line
        let mut cur_col = col + (j - i)
        while j < n {
          let rch = source.code_unit_at(j).to_int()
          if rch == 34 {
            let mut matched = 0
            while matched < hashes &&
                  j + 1 + matched < n &&
                  source.code_unit_at(j + 1 + matched).to_int() == 35 {
              matched = matched + 1
            }
            if matched == hashes {
              j = j + 1 + hashes
              cur_col = cur_col + 1 + hashes
              break
            }
          }
          if rch == 10 {
            cur_line = cur_line + 1
            cur_col = 1
            buf.write_string("\\n")
          } else {
            cur_col = cur_col + 1
            if rch == 92 {
              buf.write_string("\\\\")
            } else if rch == 34 {
              buf.write_string("\\\"")
            } else if rch == 13 {
              buf.write_string("\\r")
            } else if rch == 9 {
              buf.write_string("\\t")
            } else if rch == 36 {
              buf.write_string("\\$")
            } else {
              buf.write_char(rch.unsafe_to_char())
            }
          }
          j = j + 1
        }
        i = j
        line = cur_line
        col = cur_col
        tokens.push({
          kind: StringLit(buf.to_string()),
          span: { start, end: i, line: start_line, col: start_col, },
        })
        continue
      }
    }
    // Triple-quoted multiline string literal: """..."""
    if c == 34 &&
      i + 2 < n &&
      source.code_unit_at(i + 1).to_int() == 34 &&
      source.code_unit_at(i + 2).to_int() == 34 {
      i = i + 3
      col = col + 3
      let raw : Array[Char] = []
      while i < n {
        if source.code_unit_at(i).to_int() == 34 &&
          i + 2 < n &&
          source.code_unit_at(i + 1).to_int() == 34 &&
          source.code_unit_at(i + 2).to_int() == 34 {
          i = i + 3
          col = col + 3
          break
        }
        let tch = source.code_unit_at(i).to_int()
        if tch == 92 && i + 1 < n {
          raw.push(tch.unsafe_to_char())
          let next = source.code_unit_at(i + 1).to_int()
          raw.push(next.unsafe_to_char())
          if next == 10 {
            line = line + 1
            col = 1
          } else {
            col = col + 2
          }
          i = i + 2
        } else if tch == 10 {
          raw.push('\n')
          line = line + 1
          col = 1
          i = i + 1
        } else {
          raw.push(tch.unsafe_to_char())
          col = col + 1
          i = i + 1
        }
      }
      tokens.push({
        kind: StringLit(format_triple_quoted_string(raw)),
        span: { start, end: i, line: start_line, col: start_col, },
      })
      continue
    }
    // Regular string literal (with ${...} interpolation support)
    if c == 34 {
      let i_ref : Ref[Int32] = { val: i + 1, }
      let line_ref : Ref[Int32] = { val: line, }
      let col_ref : Ref[Int32] = { val: col + 1, }
      let content = scan_quoted_string_bmp(
        source, n, i_ref, line_ref, col_ref, true,
      )
      i = i_ref.val
      line = line_ref.val
      col = col_ref.val
      tokens.push({
        kind: StringLit(content),
        span: { start, end: i, line: start_line, col: start_col, },
      })
      continue
    }
    // Char literal: 'a', '\n', '\x00', '\u{1234}'
    if c == 39 {
      i = i + 1
      col = col + 1
      let body_start = i
      while i < n &&
            source.code_unit_at(i).to_int() != 39 &&
            source.code_unit_at(i).to_int() != 10 {
        if source.code_unit_at(i).to_int() == 92 && i + 1 < n {
          i = i + 2
          col = col + 2
        } else {
          i = i + 1
          col = col + 1
        }
      }
      let body_end = i
      if i < n && source.code_unit_at(i).to_int() == 39 {
        i = i + 1
        col = col + 1
      }
      tokens.push({
        kind: CharLit(source.unsafe_substring(start=body_start, end=body_end)),
        span: { start, end: i, line: start_line, col: start_col, },
      })
      continue
    }
    // Identifier / keyword
    if cu_is_ident_start(c) {
      i = i + 1
      col = col + 1
      while i < n && cu_is_ident_continue(source.code_unit_at(i).to_int()) {
        i = i + 1
        col = col + 1
      }
      let text = source.unsafe_substring(start~, end=i)
      tokens.push({
        kind: Ident(text),
        span: { start, end: i, line: start_line, col: start_col, },
      })
      continue
    }
    // Number literal
    if cu_is_digit(c) {
      let mut is_float = false
      if c == 48 &&
        i + 1 < n &&
        (
          source.code_unit_at(i + 1).to_int() == 120 ||
          source.code_unit_at(i + 1).to_int() == 88
        ) {
        i = i + 2
        col = col + 2
        while i < n &&
              (
                cu_is_hex_digit(source.code_unit_at(i).to_int()) ||
                source.code_unit_at(i).to_int() == 95
              ) {
          i = i + 1
          col = col + 1
        }
      } else if c == 48 &&
        i + 1 < n &&
        (
          source.code_unit_at(i + 1).to_int() == 98 ||
          source.code_unit_at(i + 1).to_int() == 66
        ) {
        i = i + 2
        col = col + 2
        while i < n &&
              (
                cu_is_bin_digit(source.code_unit_at(i).to_int()) ||
                source.code_unit_at(i).to_int() == 95
              ) {
          i = i + 1
          col = col + 1
        }
      } else if c == 48 &&
        i + 1 < n &&
        (
          source.code_unit_at(i + 1).to_int() == 111 ||
          source.code_unit_at(i + 1).to_int() == 79
        ) {
        i = i + 2
        col = col + 2
        while i < n &&
              (
                cu_is_oct_digit(source.code_unit_at(i).to_int()) ||
                source.code_unit_at(i).to_int() == 95
              ) {
          i = i + 1
          col = col + 1
        }
      } else {
        i = i + 1
        col = col + 1
        while i < n &&
              (
                cu_is_digit(source.code_unit_at(i).to_int()) ||
                source.code_unit_at(i).to_int() == 95
              ) {
          i = i + 1
          col = col + 1
        }
        if i + 1 < n &&
          source.code_unit_at(i).to_int() == 46 &&
          cu_is_digit(source.code_unit_at(i + 1).to_int()) {
          is_float = true
          i = i + 1
          col = col + 1
          while i < n &&
                (
                  cu_is_digit(source.code_unit_at(i).to_int()) ||
                  source.code_unit_at(i).to_int() == 95
                ) {
            i = i + 1
            col = col + 1
          }
        }
        if i < n &&
          (
            source.code_unit_at(i).to_int() == 101 ||
            source.code_unit_at(i).to_int() == 69
          ) {
          let mut exp_i = i + 1
          if exp_i < n &&
            (
              source.code_unit_at(exp_i).to_int() == 43 ||
              source.code_unit_at(exp_i).to_int() == 45
            ) {
            exp_i = exp_i + 1
          }
          if exp_i < n && cu_is_digit(source.code_unit_at(exp_i).to_int()) {
            is_float = true
            col = col + (exp_i - i)
            i = exp_i
            while i < n &&
                  (
                    cu_is_digit(source.code_unit_at(i).to_int()) ||
                    source.code_unit_at(i).to_int() == 95
                  ) {
              i = i + 1
              col = col + 1
            }
          }
        }
      }
      if i < n && cu_is_ident_start(source.code_unit_at(i).to_int()) {
        let suf_start = i
        while i < n && cu_is_ident_continue(source.code_unit_at(i).to_int()) {
          i = i + 1
          col = col + 1
        }
        let suf = source.unsafe_substring(start=suf_start, end=i)
        if suf == "f32" || suf == "f64" {
          is_float = true
        }
      }
      let text = source.unsafe_substring(start~, end=i)
      let kind : TokenKind = if is_float {
        FloatLit(text)
      } else {
        IntLit(text)
      }
      tokens.push({
        kind,
        span: { start, end: i, line: start_line, col: start_col, },
      })
      continue
    }
    // Three-character operators
    if i + 2 < n {
      let c1 = source.code_unit_at(i + 1).to_int()
      let c2 = source.code_unit_at(i + 2).to_int()
      let three : TokenKind? = match (c, c1, c2) {
        (46, 46, 61) => Some(DotDotEq)
        (46, 46, 46) => Some(DotDotDot)
        (60, 60, 61) => Some(ShlEq)
        (62, 62, 61) => Some(ShrEq)
        _ => None
      }
      match three {
        Some(kind) => {
          i = i + 3
          col = col + 3
          tokens.push({
            kind,
            span: { start, end: i, line: start_line, col: start_col, },
          })
          continue
        }
        None => ()
      }
    }
    // Two-character operators
    if i + 1 < n {
      let next = source.code_unit_at(i + 1).to_int()
      let two : TokenKind? = match (c, next) {
        (45, 62) => Some(Arrow)
        (61, 62) => Some(FatArrow)
        (61, 61) => Some(EqEq)
        (33, 61) => Some(BangEq)
        (60, 61) => Some(Le)
        (62, 61) => Some(Ge)
        (63, 63) => Some(QuestionQuestion)
        (38, 38) => Some(AmpAmp)
        (124, 124) => Some(PipePipe)
        (46, 46) => Some(DotDot)
        (58, 58) => Some(ColonColon)
        (60, 60) => Some(Shl)
        (62, 62) => Some(Shr)
        (43, 61) => Some(PlusEq)
        (45, 61) => Some(MinusEq)
        (42, 61) => Some(StarEq)
        (47, 61) => Some(SlashEq)
        (37, 61) => Some(PercentEq)
        (38, 61) => Some(AmpEq)
        (124, 61) => Some(PipeEq)
        (94, 61) => Some(CaretEq)
        _ => None
      }
      match two {
        Some(kind) => {
          i = i + 2
          col = col + 2
          tokens.push({
            kind,
            span: { start, end: i, line: start_line, col: start_col, },
          })
          continue
        }
        None => ()
      }
    }
    // Single-character punctuation / operators
    i = i + 1
    col = col + 1
    let kind : TokenKind = match c {
      40 => LParen
      41 => RParen
      123 => LBrace
      125 => RBrace
      91 => LBracket
      93 => RBracket
      44 => Comma
      58 => Colon
      59 => Semi
      46 => Dot
      61 => Eq
      33 => Bang
      60 => Lt
      62 => Gt
      43 => Plus
      45 => Minus
      42 => Star
      47 => Slash
      37 => Percent
      38 => Amp
      124 => Pipe
      94 => Caret
      126 => Tilde
      63 => Question
      64 => At
      35 => Hash
      36 => Dollar
      _ => Unknown(c.unsafe_to_char().to_string())
    }
    tokens.push({
      kind,
      span: { start, end: i, line: start_line, col: start_col, },
    })
  }
  tokens.push({ kind: Eof, span: { start: n, end: n, line, col, }, })
  tokens
}

///|
/// Tokenize Blood source text under the given dialect.
pub fn tokenize(
  source : String,
  dialect~ : BloodDialect = BloodDialect::latest(),
) -> Array[Token] {
  let _ = dialect
  let slen = source.length()
  let mut has_surrogate = false
  for k = 0; k < slen; k = k + 1 {
    let cu = source.code_unit_at(k).to_int()
    if cu >= 0xD800 && cu <= 0xDFFF {
      has_surrogate = true
      break
    }
  }
  if !has_surrogate {
    return tokenize_bmp(source)
  }
  let chars = source.to_array()
  let n = chars.length()
  let tokens : Array[Token] = []
  let mut i = 0
  let mut line = 1
  let mut col = 1
  while i < n {
    let c = chars[i]
    if c == ' ' || c == '\t' || c == '\r' {
      i = i + 1
      col = col + 1
      continue
    }
    if c == '\n' {
      tokens.push({ kind: Newline, span: { start: i, end: i + 1, line, col, }, })
      i = i + 1
      line = line + 1
      col = 1
      continue
    }
    // Line comment (including /// doc comments)
    if c == '/' && i + 1 < n && chars[i + 1] == '/' {
      i = i + 2
      col = col + 2
      while i < n && chars[i] != '\n' {
        i = i + 1
        col = col + 1
      }
      continue
    }
    // Block comment (nested)
    if c == '/' && i + 1 < n && chars[i + 1] == '*' {
      i = i + 2
      col = col + 2
      let mut depth = 1
      while i < n && depth > 0 {
        if chars[i] == '/' && i + 1 < n && chars[i + 1] == '*' {
          depth = depth + 1
          i = i + 2
          col = col + 2
        } else if chars[i] == '*' && i + 1 < n && chars[i + 1] == '/' {
          depth = depth - 1
          i = i + 2
          col = col + 2
        } else if chars[i] == '\n' {
          i = i + 1
          line = line + 1
          col = 1
        } else {
          i = i + 1
          col = col + 1
        }
      }
      continue
    }
    let start = i
    let start_line = line
    let start_col = col
    // Byte string literal: b"..."
    if c == 'b' && i + 1 < n && chars[i + 1] == '"' {
      let i_ref : Ref[Int32] = { val: i + 2, }
      let line_ref : Ref[Int32] = { val: line, }
      let col_ref : Ref[Int32] = { val: col + 2, }
      let content = scan_quoted_string(
        chars, n, i_ref, line_ref, col_ref, false,
      )
      i = i_ref.val
      line = line_ref.val
      col = col_ref.val
      tokens.push({
        kind: ByteStringLit(content),
        span: { start, end: i, line: start_line, col: start_col, },
      })
      continue
    }
    // Raw identifier: `r#name` when `r#` is not followed by a string quote.
    if c == 'r' &&
      i + 2 < n &&
      chars[i + 1] == '#' &&
      is_ident_start(chars[i + 2]) {
      let mut j = i + 2
      while j < n && is_ident_continue(chars[j]) {
        j = j + 1
      }
      let name = chars_to_string(chars, i + 2, j)
      tokens.push({
        kind: Ident(name),
        span: { start, end: j, line: start_line, col: start_col, },
      })
      col = col + (j - i)
      i = j
      continue
    }
    // Raw string literal: r"..." or r#"..."#
    if c == 'r' && i + 1 < n && (chars[i + 1] == '"' || chars[i + 1] == '#') {
      let mut j = i + 1
      let mut hashes = 0
      while j < n && chars[j] == '#' {
        hashes = hashes + 1
        j = j + 1
      }
      if j < n && chars[j] == '"' {
        j = j + 1
        let buf = StringBuilder()
        let mut cur_line = line
        let mut cur_col = col + (j - i)
        while j < n {
          if chars[j] == '"' {
            let mut matched = 0
            while matched < hashes &&
                  j + 1 + matched < n &&
                  chars[j + 1 + matched] == '#' {
              matched = matched + 1
            }
            if matched == hashes {
              j = j + 1 + hashes
              cur_col = cur_col + 1 + hashes
              break
            }
          }
          let rch = chars[j]
          if rch == '\n' {
            cur_line = cur_line + 1
            cur_col = 1
            buf.write_string("\\n")
          } else {
            cur_col = cur_col + 1
            if rch == '\\' {
              buf.write_string("\\\\")
            } else if rch == '"' {
              buf.write_string("\\\"")
            } else if rch == '\r' {
              buf.write_string("\\r")
            } else if rch == '\t' {
              buf.write_string("\\t")
            } else if rch == '$' {
              buf.write_string("\\$")
            } else {
              buf.write_char(rch)
            }
          }
          j = j + 1
        }
        i = j
        line = cur_line
        col = cur_col
        tokens.push({
          kind: StringLit(buf.to_string()),
          span: { start, end: i, line: start_line, col: start_col, },
        })
        continue
      }
    }
    // Triple-quoted multiline string literal: """..."""
    if c == '"' && i + 2 < n && chars[i + 1] == '"' && chars[i + 2] == '"' {
      i = i + 3
      col = col + 3
      let raw : Array[Char] = []
      while i < n {
        if chars[i] == '"' &&
          i + 2 < n &&
          chars[i + 1] == '"' &&
          chars[i + 2] == '"' {
          i = i + 3
          col = col + 3
          break
        }
        let tch = chars[i]
        if tch == '\\' && i + 1 < n {
          raw.push(tch)
          let next = chars[i + 1]
          raw.push(next)
          if next == '\n' {
            line = line + 1
            col = 1
          } else {
            col = col + 2
          }
          i = i + 2
        } else if tch == '\n' {
          raw.push(tch)
          line = line + 1
          col = 1
          i = i + 1
        } else {
          raw.push(tch)
          col = col + 1
          i = i + 1
        }
      }
      tokens.push({
        kind: StringLit(format_triple_quoted_string(raw)),
        span: { start, end: i, line: start_line, col: start_col, },
      })
      continue
    }
    // Regular string literal (with ${...} interpolation support)
    if c == '"' {
      let i_ref : Ref[Int32] = { val: i + 1, }
      let line_ref : Ref[Int32] = { val: line, }
      let col_ref : Ref[Int32] = { val: col + 1, }
      let content = scan_quoted_string(chars, n, i_ref, line_ref, col_ref, true)
      i = i_ref.val
      line = line_ref.val
      col = col_ref.val
      tokens.push({
        kind: StringLit(content),
        span: { start, end: i, line: start_line, col: start_col, },
      })
      continue
    }
    // Char literal: 'a', '\n', '\x00', '\u{1234}'
    if c == '\'' {
      i = i + 1
      col = col + 1
      let buf = StringBuilder()
      while i < n && chars[i] != '\'' && chars[i] != '\n' {
        if chars[i] == '\\' && i + 1 < n {
          buf.write_char(chars[i])
          buf.write_char(chars[i + 1])
          i = i + 2
          col = col + 2
        } else {
          buf.write_char(chars[i])
          i = i + 1
          col = col + 1
        }
      }
      if i < n && chars[i] == '\'' {
        i = i + 1
        col = col + 1
      }
      tokens.push({
        kind: CharLit(buf.to_string()),
        span: { start, end: i, line: start_line, col: start_col, },
      })
      continue
    }
    // Identifier / keyword
    if is_ident_start(c) {
      i = i + 1
      col = col + 1
      while i < n && is_ident_continue(chars[i]) {
        i = i + 1
        col = col + 1
      }
      let text = chars_to_string(chars, start, i)
      tokens.push({
        kind: Ident(text),
        span: { start, end: i, line: start_line, col: start_col, },
      })
      continue
    }
    // Number literal (decimal, 0x, 0b, 0o, float with exponent, optional type suffix)
    if is_digit(c) {
      let mut is_float = false
      if c == '0' && i + 1 < n && (chars[i + 1] == 'x' || chars[i + 1] == 'X') {
        i = i + 2
        col = col + 2
        while i < n && (is_hex_digit(chars[i]) || chars[i] == '_') {
          i = i + 1
          col = col + 1
        }
      } else if c == '0' &&
        i + 1 < n &&
        (chars[i + 1] == 'b' || chars[i + 1] == 'B') {
        i = i + 2
        col = col + 2
        while i < n && (is_bin_digit(chars[i]) || chars[i] == '_') {
          i = i + 1
          col = col + 1
        }
      } else if c == '0' &&
        i + 1 < n &&
        (chars[i + 1] == 'o' || chars[i + 1] == 'O') {
        i = i + 2
        col = col + 2
        while i < n && (is_oct_digit(chars[i]) || chars[i] == '_') {
          i = i + 1
          col = col + 1
        }
      } else {
        i = i + 1
        col = col + 1
        while i < n && (is_digit(chars[i]) || chars[i] == '_') {
          i = i + 1
          col = col + 1
        }
        if i + 1 < n && chars[i] == '.' && is_digit(chars[i + 1]) {
          is_float = true
          i = i + 1
          col = col + 1
          while i < n && (is_digit(chars[i]) || chars[i] == '_') {
            i = i + 1
            col = col + 1
          }
        }
        if i < n && (chars[i] == 'e' || chars[i] == 'E') {
          let mut exp_i = i + 1
          if exp_i < n && (chars[exp_i] == '+' || chars[exp_i] == '-') {
            exp_i = exp_i + 1
          }
          if exp_i < n && is_digit(chars[exp_i]) {
            is_float = true
            col = col + (exp_i - i)
            i = exp_i
            while i < n && (is_digit(chars[i]) || chars[i] == '_') {
              i = i + 1
              col = col + 1
            }
          }
        }
      }
      // Optional numeric type suffix (e.g. u8, u64, i32, f64)
      if i < n && is_ident_start(chars[i]) {
        let suf_start = i
        while i < n && is_ident_continue(chars[i]) {
          i = i + 1
          col = col + 1
        }
        let suf = chars_to_string(chars, suf_start, i)
        if suf == "f32" || suf == "f64" {
          is_float = true
        }
      }
      let text = chars_to_string(chars, start, i)
      let kind : TokenKind = if is_float {
        FloatLit(text)
      } else {
        IntLit(text)
      }
      tokens.push({
        kind,
        span: { start, end: i, line: start_line, col: start_col, },
      })
      continue
    }
    // Three-character operators
    if i + 2 < n {
      let c1 = chars[i + 1]
      let c2 = chars[i + 2]
      let three : TokenKind? = match (c, c1, c2) {
        ('.', '.', '=') => Some(DotDotEq)
        ('.', '.', '.') => Some(DotDotDot)
        ('<', '<', '=') => Some(ShlEq)
        ('>', '>', '=') => Some(ShrEq)
        _ => None
      }
      match three {
        Some(kind) => {
          i = i + 3
          col = col + 3
          tokens.push({
            kind,
            span: { start, end: i, line: start_line, col: start_col, },
          })
          continue
        }
        None => ()
      }
    }
    // Two-character operators
    if i + 1 < n {
      let next = chars[i + 1]
      let two : TokenKind? = match (c, next) {
        ('-', '>') => Some(Arrow)
        ('=', '>') => Some(FatArrow)
        ('=', '=') => Some(EqEq)
        ('!', '=') => Some(BangEq)
        ('<', '=') => Some(Le)
        ('>', '=') => Some(Ge)
        ('?', '?') => Some(QuestionQuestion)
        ('&', '&') => Some(AmpAmp)
        ('|', '|') => Some(PipePipe)
        ('.', '.') => Some(DotDot)
        (':', ':') => Some(ColonColon)
        ('<', '<') => Some(Shl)
        ('>', '>') => Some(Shr)
        ('+', '=') => Some(PlusEq)
        ('-', '=') => Some(MinusEq)
        ('*', '=') => Some(StarEq)
        ('/', '=') => Some(SlashEq)
        ('%', '=') => Some(PercentEq)
        ('&', '=') => Some(AmpEq)
        ('|', '=') => Some(PipeEq)
        ('^', '=') => Some(CaretEq)
        _ => None
      }
      match two {
        Some(kind) => {
          i = i + 2
          col = col + 2
          tokens.push({
            kind,
            span: { start, end: i, line: start_line, col: start_col, },
          })
          continue
        }
        None => ()
      }
    }
    // Single-character punctuation / operators
    i = i + 1
    col = col + 1
    let kind : TokenKind = match c {
      '(' => LParen
      ')' => RParen
      '{' => LBrace
      '}' => RBrace
      '[' => LBracket
      ']' => RBracket
      ',' => Comma
      ':' => Colon
      ';' => Semi
      '.' => Dot
      '=' => Eq
      '!' => Bang
      '<' => Lt
      '>' => Gt
      '+' => Plus
      '-' => Minus
      '*' => Star
      '/' => Slash
      '%' => Percent
      '&' => Amp
      '|' => Pipe
      '^' => Caret
      '~' => Tilde
      '?' => Question
      '@' => At
      '#' => Hash
      '$' => Dollar
      _ => Unknown(c.to_string())
    }
    tokens.push({
      kind,
      span: { start, end: i, line: start_line, col: start_col, },
    })
  }
  tokens.push({ kind: Eof, span: { start: n, end: n, line, col, }, })
  tokens
}
