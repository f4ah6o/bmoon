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
pub(all) struct WebBridge[P] {
  mut programs : Array[P]
  mut publishing_heap : UInt
  mut publishing_unit : UInt
}

///|
pub(all) struct WebHtmlApi[P] {
  mut bridge : WebBridge[P]
}

///|
pub(all) struct WebOptions {
  mut scripts : Bool
  mut memory_limit : UInt64
  mut timings : Bool
  mut random_seed : String
}

///|
pub(all) struct WebScriptCache {
  mut enabled : Bool
  mut trees : Array[UInt]
}

///|
pub(all) struct WebView {
  mut debug_evals : Bool
}

///|
pub(all) struct WebTools {
  mut recording_coverage : Bool
  mut coverage_epoch : UInt64
  mut language : String
  mut zone_name : String
}

///|
pub(all) struct WebBindings {
  mut realm : UInt
}

///|
pub impl BloodClone for WebBindings with blood_clone(self) {
  { realm: self.realm }
}

///|
pub(all) struct WebIo {
  mut waker : Int?
  mut seed : Array[Byte]
}

///|
pub impl BloodClone for WebIo with blood_clone(self) {
  { waker: self.waker, seed: self.seed.copy() }
}

///|
pub fn WebIo::now_ms(self : WebIo) -> Double {
  let _ = self
  0.0
}

///|
pub(all) struct WebClock {
  mut total : UInt64
}

///|
pub fn[T : BloodNum] WebClock::add(
  self : WebClock,
  _label : String,
  us : T,
) -> Unit {
  self.total = self.total + us.blood_to_u64()
}

///|
pub(open) trait WebDefault {
  web_default() -> Self
}

///|
pub impl WebDefault for Unit with web_default() {
  ()
}

///|
pub(all) struct WebChanges {
  mut truncated : Bool
}

///|
pub(all) struct WebHost[P, S] {
  mut id : Int
  mut html_api : WebHtmlApi[P]
  mut script_cache : S
  mut o : WebOptions
  mut cause : WebCause
  mut tools : WebTools
  mut observation : UInt
  mut observe : Bool
  mut view : WebView
  mut bindings : WebBindings
  mut slots : Array[UInt]
  mut dom : Array[UInt]
  mut io : WebIo
  mut events : Array[UInt]
  mut clock : WebClock
  mut at : UInt64
  mut changes : WebChanges
}

///|
pub fn[P, S : WebDefault] WebHost::offline() -> WebHost[P, S] {
  {
    id: 0,
    html_api: {
      bridge: { programs: [], publishing_heap: 0U, publishing_unit: 0U },
    },
    script_cache: WebDefault::web_default(),
    o: {
      scripts: false,
      memory_limit: 805_306_368UL,
      timings: false,
      random_seed: "",
    },
    cause: { epoch: 0U, action: 0U, response: 0UL },
    tools: {
      recording_coverage: false,
      coverage_epoch: 0UL,
      language: "",
      zone_name: "",
    },
    observation: 0U,
    observe: false,
    view: { debug_evals: false },
    bindings: { realm: 0U },
    slots: [],
    dom: [],
    io: { waker: None, seed: [] },
    events: [],
    clock: { total: 0UL },
    at: 0UL,
    changes: { truncated: false },
  }
}

///|
pub fn[P, S] WebHost::page_time_ms(self : WebHost[P, S]) -> Double {
  let _ = self
  0.0
}

///|
pub fn[P, S] WebHost::live_cause(
  self : WebHost[P, S],
  cause : WebCause,
) -> WebCause {
  let _ = self
  cause
}

///|
pub fn[P, S] WebHost::close(self : WebHost[P, S]) -> Unit {
  let _ = self
}

///|
pub fn html_encoding_name(label : String) -> String? {
  let s = text_ascii_lower(label)
  if s == "utf-8" || s == "utf8" {
    Some("utf-8")
  } else if s.length() > 0 {
    Some(s)
  } else {
    None
  }
}

///|
pub fn[B : ToByteArray] html_decode(bytes : B, _label : String) -> String {
  text_from_utf8_lossy(bytes)
}

///|
pub let web_cls_dom_exception : UInt = 1U

///|
pub fn[R, V] web_unwrap(_rt : R, _v : V) -> WebUnwrap {
  { cls: 0U, ix: 0U }
}

///|
pub fn[R, P, V] web_world_settle(_rt : R, _p : P, v : V) -> V {
  v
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
pub fn[R, F, A, T] web_all_call(_rt : R, _f : F, _a : A, fallback : T) -> T {
  fallback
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
pub fn[R, I, K, D] web_lazy_global(_rt : R, _ix : I, _k : K, d : D) -> D {
  d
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
