///|
fn is_interp_ident_start(ch : Char) -> Bool {
  (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch == '_'
}

///|
fn is_interp_ident_cont(ch : Char) -> Bool {
  is_interp_ident_start(ch) || (ch >= '0' && ch <= '9')
}

///|
/// Desugar Blood interpolated string literals (`"val=${expr}!"` and `"$ident"`) into `@ir.StringInterp`.
/// Returns `(expr, did_desugar)`.
fn desugar_string_interp(
  raw : String,
  lower_expr : (@blood.Expr) -> @ir.Expr,
) -> (@ir.Expr, Bool) {
  let chars = raw.to_array()
  let n = chars.length()
  let parts : Array[@ir.InterpPart] = []
  let lit_buf = StringBuilder()
  let mut has_interp = false
  let mut i = 0
  while i < n {
    let ch = chars[i]
    if ch == '\\' && i + 1 < n {
      lit_buf.write_char(ch)
      lit_buf.write_char(chars[i + 1])
      i = i + 2
      continue
    }
    if ch == '$' && i + 1 < n && chars[i + 1] == '$' {
      lit_buf.write_char('$')
      i = i + 2
      continue
    }
    if ch == '$' && i + 1 < n && chars[i + 1] == '{' {
      let expr_start = i + 2
      let mut j = expr_start
      let mut depth = 1
      while j < n && depth > 0 {
        let ic = chars[j]
        if ic == '"' {
          j = j + 1
          while j < n && chars[j] != '"' {
            if chars[j] == '\\' && j + 1 < n {
              j = j + 2
            } else {
              j = j + 1
            }
          }
          if j < n {
            j = j + 1
          }
        } else if ic == '\'' {
          j = j + 1
          while j < n && chars[j] != '\'' {
            if chars[j] == '\\' && j + 1 < n {
              j = j + 2
            } else {
              j = j + 1
            }
          }
          if j < n {
            j = j + 1
          }
        } else {
          if ic == '{' {
            depth = depth + 1
          } else if ic == '}' {
            depth = depth - 1
          }
          if depth > 0 {
            j = j + 1
          }
        }
      }
      if depth == 0 {
        let expr_buf = StringBuilder()
        for k = expr_start; k < j; k = k + 1 {
          expr_buf.write_char(chars[k])
        }
        let expr_src = expr_buf.to_string()
        let (parsed_expr, parse_errs) = @blood.parse_expr_str(expr_src)
        if parse_errs.length() == 0 {
          let lit_str = lit_buf.to_string()
          if lit_str.length() > 0 {
            parts.push(@ir.InterpLit(lit_str))
            lit_buf.reset()
          }
          parts.push(@ir.InterpExpr(lower_expr(parsed_expr)))
          has_interp = true
          i = j + 1
          continue
        }
      }
    }
    if ch == '$' && i + 1 < n && is_interp_ident_start(chars[i + 1]) {
      let mut j = i + 2
      while j < n && is_interp_ident_cont(chars[j]) {
        j = j + 1
      }
      let ident_buf = StringBuilder()
      for k = i + 1; k < j; k = k + 1 {
        ident_buf.write_char(chars[k])
      }
      let ident_str = ident_buf.to_string()
      if ident_str == "_" {
        lit_buf.write_string("$_")
        i = j
        continue
      }
      let lit_str = lit_buf.to_string()
      if lit_str.length() > 0 {
        parts.push(@ir.InterpLit(lit_str))
        lit_buf.reset()
      }
      parts.push(@ir.InterpExpr(@ir.Var(ident_str)))
      has_interp = true
      i = j
      continue
    }
    lit_buf.write_char(ch)
    i = i + 1
  }
  if !has_interp {
    (@ir.StringLit(lit_buf.to_string()), false)
  } else {
    let tail = lit_buf.to_string()
    if tail.length() > 0 {
      parts.push(@ir.InterpLit(tail))
    }
    (@ir.StringInterp(parts), true)
  }
}
