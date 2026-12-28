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
fn chars_to_string(chars : Array[Char], start : Int, end : Int) -> String {
  let buf = StringBuilder::new()
  for i = start; i < end; i = i + 1 {
    buf.write_char(chars[i])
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
    // Line comment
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
    // String literal
    if c == '"' {
      i = i + 1
      col = col + 1
      let buf = StringBuilder::new()
      while i < n && chars[i] != '"' {
        if chars[i] == '\\' && i + 1 < n {
          buf.write_char(chars[i])
          buf.write_char(chars[i + 1])
          i = i + 2
          col = col + 2
        } else {
          if chars[i] == '\n' {
            line = line + 1
            col = 1
          } else {
            col = col + 1
          }
          buf.write_char(chars[i])
          i = i + 1
        }
      }
      if i < n && chars[i] == '"' {
        i = i + 1
        col = col + 1
      }
      tokens.push({
        kind: StringLit(buf.to_string()),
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
    // Number literal
    if is_digit(c) {
      let mut is_float = false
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
      let text = chars_to_string(chars, start, i)
      let kind = if is_float { FloatLit(text) } else { IntLit(text) }
      tokens.push({
        kind,
        span: { start, end: i, line: start_line, col: start_col },
      })
      continue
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
      '<' => Lt
      '>' => Gt
      '+' => Plus
      '-' => Minus
      '*' => Star
      '/' => Slash
      '%' => Percent
      '?' => Question
      '@' => At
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
