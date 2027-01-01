///|
/// A single in-memory Blood source file passed across the I/O boundary.
#derive(Eq, Debug)
pub(all) struct SourceInput {
  path : String
  content : String
}

///|
/// Compatibility mode controlling whether blood-browser JS-specific module
/// merging and test hoisting are enabled. Generic mode NEVER auto-enables them.
#derive(Eq, Debug)
pub(all) enum CompatMode {
  Generic
  BloodBrowserJs
}

///|
#derive(Eq, Debug)
pub(all) enum DiagnosticSeverity {
  Error
  Warning
  Info
}

///|
/// Stable structured diagnostic with code, stage, and 1-based source location.
#derive(Eq, Debug)
pub(all) struct Diagnostic {
  code : String
  severity : DiagnosticSeverity
  stage : String
  file : String
  line : Int
  col : Int
  message : String
}

///|
pub(all) struct CompileOptions {
  dialect : @blood.BloodDialect
  compat_mode : CompatMode
  prod_mode : Bool
  module_name : String
  pkg_prefix : String
  runtime_pkg : String
  runtime_dep_path : String
  emit_modules : Array[String]
  emit_moon_mod : Bool
  vfs_entries : Array[(String, String)]
}

///|
pub fn CompileOptions::generic(
  module_name? : String = "bmoon/generated",
  pkg_prefix? : String = "",
  runtime_pkg? : String = "f4ah6o/bmoon/runtime",
  runtime_dep_path? : String = "",
  prod_mode? : Bool = false,
  emit_moon_mod? : Bool = true,
  dialect? : @blood.BloodDialect = @blood.BloodDialect::latest(),
) -> CompileOptions {
  let effective_prefix = if pkg_prefix.length() > 0 {
    pkg_prefix
  } else {
    module_name
  }
  {
    dialect,
    compat_mode: Generic,
    prod_mode,
    module_name,
    pkg_prefix: effective_prefix,
    runtime_pkg,
    runtime_dep_path,
    emit_modules: [],
    emit_moon_mod,
    vfs_entries: [],
  }
}

///|
#derive(Eq, Debug)
pub(all) struct DepGraph {
  nodes : Array[String]
  edges : Map[String, Array[String]]
  sccs : Array[Array[String]]
  cycles : Array[Array[String]]
}

///|
#derive(Eq, Debug)
pub(all) struct PackagePlan {
  module_name : String
  dir_name : String
  merged_members : Array[String]
  dep_pkgs : Array[String]
  imports : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) struct EmittedFile {
  rel_path : String
  content : String
}

///|
#derive(Eq, Debug)
pub(all) struct ModuleReport {
  name : String
  dir_name : String
  structs : Int
  enums : Int
  fns : Int
  tests : Int
  emitted_tests : Int
  skipped_tests : Int
  gen_lines : Int
  imports : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) struct PipelineStats {
  files_count : Int
  lex_ok : Int
  parse_ok : Int
  total_items : Int
  total_fns : Int
  total_stmts : Int
  total_exprs : Int
  parse_errors : Int
  external_refs_count : Int
  lower_stats : @lower.LowerStats
  lower_errors : Int
  total_gen_lines : Int
  total_gen_chars : Int
  written_modules : Int
  emitted_tests : Int
  skipped_tests : Int
  vfs_files_written : Int
  prod_violations : Int
}

///|
pub(all) struct CompileResult {
  files : Array[EmittedFile]
  diagnostics : Array[Diagnostic]
  dep_graph : DepGraph
  plans : Array[PackagePlan]
  module_reports : Array[ModuleReport]
  skipped_tests : Array[@moonbit.SkippedTest]
  stats : PipelineStats
}

///|
pub fn CompileResult::has_errors(self : CompileResult) -> Bool {
  for d in self.diagnostics {
    if d.severity == Error {
      return true
    }
  }
  false
}
