///|
/// Independent TOML corpus for the official Blood pkg/toml vs moonbit-community/toml pair.
/// Documents cover tables, nested tables, arrays of tables, inline arrays, dotted keys,
/// quoted string escapes, booleans and 64-bit integers; floats and date-times are excluded
/// so the canonical normalized form is unambiguous across implementations.
pub fn toml_cases() -> Array[(String, String)] {
  [
    ("simple_kv", "a = 1\nb = \"x\"\n"),
    ("table", "title = \"demo\"\n[server]\nhost = \"0.0.0.0\"\nport = 8443\n"),
    ("nested_tables", "[a]\nx = 1\n[a.b]\ny = 2\n"),
    ("array_of_tables", "[[srv]]\nname = \"a\"\n[[srv]]\nname = \"b\"\n"),
    ("inline_array", "nums = [1, 2, 3]\nnames = [\"a\", \"b\"]\n"),
    ("quoted_escapes", "path = \"a\\\\b\"\nquote = \"he said \\\"hi\\\"\"\nmulti = \"line1\\nline2\"\n"),
    ("dotted_keys", "a.b.c = 1\na.b.d = 2\n"),
    ("bools_neg", "yes = true\nno = false\nneg = -42\nbig = 9007199254740991\n"),
  ]
}
