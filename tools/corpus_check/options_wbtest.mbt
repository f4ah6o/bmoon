///|
test "runtime package names require a complete runtime segment and safe path components" {
  for name in ["runtime", "aAzZ09_-/runtime", "org/pkg/runtime"] {
    assert_true(is_valid_runtime_pkg_path(name))
  }
  for
    name in [
      "", "/runtime", "org//runtime", "org/runtime/", "org/notruntime", "org/../runtime",
      "org:pkg/runtime", "org pkg/runtime",
    ] {
    assert_false(is_valid_runtime_pkg_path(name))
  }
}

///|
test "test count thresholds are nonempty decimal digits" {
  assert_eq(parse_nonneg_int("0"), Some(0))
  assert_eq(parse_nonneg_int("0391"), Some(391))
  for invalid in ["", "-1", "+1", " 1", "1 ", "1.0", "/", ":"] {
    assert_eq(parse_nonneg_int(invalid), None)
  }
}

///|
test "module selection skips empty entries while source diagnostics preserve lines" {
  assert_eq(split_csv(" ,js.json,, js.parse ,js"), ["js.json", "js.parse", "js"])
  assert_eq(split_csv("a,b, "), ["a", "b"])
  assert_eq(split_csv(""), [])
  assert_eq(split_lines(""), [])
  assert_eq(@pipeline.module_dir_name("js.regexp.data"), "js_regexp_data")
  assert_eq(@pipeline.module_dir_name(""), "root")
  assert_eq(split_lines("a.blood\n\nb.blood\n"), ["a.blood", "b.blood"])
  assert_eq(split_lines("a.blood"), ["a.blood"])
  assert_eq(split_lines_raw("a\r\n\r\nb\n"), ["a", "", "b", ""])
}

///|
test "VFS paths use a complete root prefix with the package tree as fallback" {
  let path = "/src/lib/pkg/engine/js/runtime.blood"
  for root in ["/src", "/src/"] {
    assert_eq(
      rel_vfs_path(path, root, "/src/lib/pkg/engine/js"),
      "lib/pkg/engine/js/runtime.blood",
    )
  }
  assert_eq(rel_vfs_path(path, "/wrong", ""), "pkg/engine/js/runtime.blood")
  assert_eq(rel_vfs_path("/src2/main.blood", "/src", "/src2"), "main.blood")
  assert_eq(rel_vfs_path("/src2/main.blood", "", "/src2/"), "main.blood")
}
