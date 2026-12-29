///|
/// Pure MoonBit stub types and shims for Blood `web.*` host interfaces.
pub(all) struct WebCause {
  mut epoch : UInt
  mut action : UInt
  mut response : UInt64
}

///|
pub(all) struct WebSyncHook {
  mut id : Int
}

///|
pub(all) struct WebHandle {
  mut ix : UInt
}

///|
pub(all) struct WebUnwrap {
  mut cls : UInt
  mut ix : UInt
}

///|
pub(all) struct WebHost {
  mut id : Int
  mut html_api : Bool
  mut script_cache : Map[String, String]
  mut o : Array[UInt]
  mut cause : WebCause
  mut tools : Bool
  mut observation : UInt
  mut view : Bool
}

///|
pub fn WebHost::offline() -> WebHost {
  {
    id: 0,
    html_api: false,
    script_cache: Map([]),
    o: [],
    cause: { epoch: 0U, action: 0U, response: 0UL },
    tools: false,
    observation: 0U,
    view: false,
  }
}

///|
pub let web_cls_dom_exception : UInt = 1U

///|
pub fn[R, V] web_unwrap(_rt : R, _v : V) -> WebUnwrap {
  { cls: 0U, ix: 0U }
}

///|
pub fn[R, P, V] web_world_settle(_rt : R, _p : P, _v : V) -> Unit {
  ()
}

///|
pub fn[R, S] web_function_code(_rt : R, src : String, _safe : S) -> String {
  src
}

///|
pub fn[R] web_drop_wrappers(_rt : R) -> Unit {
  ()
}

///|
pub fn[R, T] web_eval_code(_rt : R, arg : T) -> T {
  arg
}

///|
pub fn[R] web_csp_eval(_rt : R) -> String? {
  None
}

///|
pub fn[R] web_muted_script(_rt : R) -> Bool {
  false
}

///|
pub fn[R, A, B] web_home_or(_rt : R, _x : A, fallback : B) -> B {
  fallback
}

///|
pub fn[R, O, I, T] web_node_projection(_rt : R, _o : O, _i : I) -> T {
  abort("web.node_projection")
}

///|
pub fn[R] web_mark_trees(_rt : R) -> Bool {
  false
}

///|
pub fn[R, V] web_is_trusted_script(_rt : R, _v : V) -> Bool {
  false
}

///|
pub fn[R, P] web_handled_rejection(_rt : R, _p : P) -> Unit {
  ()
}

///|
pub fn[R, F, A, T] web_all_call(_rt : R, _f : F, _a : A) -> T {
  abort("web.all_call")
}

///|
pub fn[R] web_dom_exception_name(_rt : R, _h : WebHandle) -> String {
  ""
}

///|
pub fn[R] web_dom_exception_message(_rt : R, _h : WebHandle) -> String {
  ""
}

///|
pub fn[R, A, C] web_made_since(_rt : R, _at : A, _clock : C) -> Bool {
  false
}

///|
pub fn[R, A] web_crosses(_rt : R, _realm : A) -> Bool {
  false
}

///|
pub fn[R, I, K, D] web_lazy_global(_rt : R, _ix : I, _k : K, _d : D) -> Unit {
  ()
}

///|
pub fn[R, A] web_free_binding(_rt : R, _at : A) -> Unit {
  ()
}

///|
pub fn[R, F, T, A, G, L, V] web_world_call(
  _rt : R,
  _f : F,
  _this : T,
  _args : A,
  _target : G,
  _realm : L,
) -> V {
  abort("web.world_call")
}

///|
pub fn[R, A] web_trace_binding(_rt : R, _at : A) -> Unit {
  ()
}

///|
pub fn[R, V, L] web_into_world(_rt : R, v : V, _realm : L) -> V {
  v
}
