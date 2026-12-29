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
fn chars_to_string(chars : Array[Char], start : Int, end : Int) -> String {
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
  n : Int,
  i_ref : Ref[Int],
  line_ref : Ref[Int],
  col_ref : Ref[Int],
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
          let sub_i : Ref[Int] = { val: i }
          let sub_line : Ref[Int] = { val: line }
          let sub_col : Ref[Int] = { val: col }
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
  if start < end && raw[start] == '\r' && start + 1 < end && raw[start + 1] == '\n' {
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
/// Tokenize Blood source text under the given dialect.
pub fn tokenize(
  source : String,
  dialect? : BloodDialect = BloodDialect::latest(),
) -> Array[Token] {
  let _ = dialect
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
      tokens.push({
        kind: Newline,
        span: { start: i, end: i + 1, line, col },
      })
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
      let i_ref : Ref[Int] = { val: i + 2 }
      let line_ref : Ref[Int] = { val: line }
      let col_ref : Ref[Int] = { val: col + 2 }
      let content = scan_quoted_string(
        chars, n, i_ref, line_ref, col_ref, false,
      )
      i = i_ref.val
      line = line_ref.val
      col = col_ref.val
      tokens.push({
        kind: ByteStringLit(content),
        span: { start, end: i, line: start_line, col: start_col },
      })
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
          span: { start, end: i, line: start_line, col: start_col },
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
        span: { start, end: i, line: start_line, col: start_col },
      })
      continue
    }
    // Regular string literal (with ${...} interpolation support)
    if c == '"' {
      let i_ref : Ref[Int] = { val: i + 1 }
      let line_ref : Ref[Int] = { val: line }
      let col_ref : Ref[Int] = { val: col + 1 }
      let content = scan_quoted_string(chars, n, i_ref, line_ref, col_ref, true)
      i = i_ref.val
      line = line_ref.val
      col = col_ref.val
      tokens.push({
        kind: StringLit(content),
        span: { start, end: i, line: start_line, col: start_col },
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
        span: { start, end: i, line: start_line, col: start_col },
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
        span: { start, end: i, line: start_line, col: start_col },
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
      let kind : TokenKind = if is_float { FloatLit(text) } else { IntLit(text) }
      tokens.push({
        kind,
        span: { start, end: i, line: start_line, col: start_col },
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
            span: { start, end: i, line: start_line, col: start_col },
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
            span: { start, end: i, line: start_line, col: start_col },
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
      span: { start, end: i, line: start_line, col: start_col },
    })
  }
  tokens.push({
    kind: Eof,
    span: { start: n, end: n, line, col },
  })
  tokens
}
