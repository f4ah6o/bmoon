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
  line : Int32
  col : Int32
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
  module_name~ : String = "bmoon/generated",
  pkg_prefix~ : String = "",
  runtime_pkg~ : String = "f4ah6o/bmoon/runtime",
  runtime_dep_path~ : String = "",
  prod_mode~ : Bool = false,
  emit_moon_mod~ : Bool = true,
  dialect~ : @blood.BloodDialect = @blood.BloodDialect::latest(),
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
  structs : Int32
  enums : Int32
  fns : Int32
  tests : Int32
  emitted_tests : Int32
  skipped_tests : Int32
  gen_lines : Int32
  imports : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) struct PipelineStats {
  files_count : Int32
  lex_ok : Int32
  parse_ok : Int32
  total_items : Int32
  total_fns : Int32
  total_stmts : Int32
  total_exprs : Int32
  parse_errors : Int32
  external_refs_count : Int32
  lower_stats : @lower.LowerStats
  lower_errors : Int32
  total_gen_lines : Int32
  total_gen_chars : Int32
  written_modules : Int32
  emitted_tests : Int32
  skipped_tests : Int32
  vfs_files_written : Int32
  prod_violations : Int32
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
