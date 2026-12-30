#!/usr/bin/env node
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawnSync } from "node:child_process";

const ROOT = process.cwd();
const CLI = path.join(ROOT, "scripts", "bmoon.mjs");
const TARGETS = ["native", "js", "wasm", "wasm-gc"];
const PROBE_SENTINEL = "__BMOON_DIFF_PROBE__";

export const PINNED_BLOOD = {
  version: "0.0.28",
  commit: "de7e0ab5",
  tarball_sha256: "6722f48ec0407017595c0539682077132385607710f1657e3766884a6483365b",
  binary_sha256: "988ce52183d0709b86602a9cc49d8a83282b25a636c196c384806868568cba10",
};

function sha256File(filePath) {
  return crypto.createHash("sha256").update(fs.readFileSync(filePath)).digest("hex");
}

function runCmd(cmd, args, opts = {}) {
  const timeoutMs = opts.timeoutMs ?? 60000;
  const res = spawnSync(cmd, args, {
    encoding: "utf8",
    maxBuffer: 32 * 1024 * 1024,
    timeout: timeoutMs,
    cwd: opts.cwd,
    env: opts.env,
  });
  const timedOut = Boolean(res.error && res.error.code === "ETIMEDOUT");
  return {
    status: timedOut ? 124 : (res.status ?? -1),
    signal: res.signal || null,
    stdout: res.stdout || "",
    stderr: res.stderr || "",
    timed_out: timedOut,
  };
}

function parseTraceLine(line) {
  const trimmed = line.trim();
  const m = /^RET=(.*);ERR=([^;]*);LOG=(.*)$/.exec(trimmed);
  if (!m) {
    return { ok: false, raw: trimmed };
  }
  return {
    ok: true,
    value: m[1],
    error_kind: m[2],
    trace: m[3] ? m[3].split(",") : [],
  };
}

const COMPILE_ERR_RE = /\bError:\s*\[\d+\]|failed (?:to|when) (?:build|check|compile|checking)|syntax error|parse error|type mismatch/i;
const TRAP_ERR_RE = /panic|abort|unreachable|assertion|RuntimeError|RangeError|Error:/i;

export function classifyBloodTestResult(id, br) {
  if (br.timed_out) {
    return { id, status: "timeout", exit_code: 124, value: "", error_kind: "TIMEOUT", trace: [], timed_out: true };
  }
  if (br.signal) {
    return { id, status: "abnormal_exit", exit_code: br.status, value: "", error_kind: "ABNORMAL_EXIT", trace: [], timed_out: false };
  }
  let bj = null;
  try {
    bj = JSON.parse(br.stdout);
  } catch {
    const combined = `${br.stdout}\n${br.stderr}`;
    if (COMPILE_ERR_RE.test(combined)) {
      return { id, status: "compile_error", exit_code: br.status || 1, value: "", error_kind: "BUILD_ERROR", trace: [], timed_out: false };
    }
    return { id, status: "abnormal_exit", exit_code: br.status || 1, value: "", error_kind: "ABNORMAL_EXIT", trace: [], timed_out: false };
  }
  const executed = Number(bj.executed ?? 0);
  const passed = Number(bj.passed ?? 0);
  const failed = Number(bj.failed ?? 0);
  const val = `executed=${executed},passed=${passed},failed=${failed}`;
  if (bj.ok) {
    return { id, status: "ok", exit_code: bj.exit_code ?? 0, value: val, error_kind: "NONE", trace: [], timed_out: false };
  }
  if (failed > 0) {
    return { id, status: "test_fail", exit_code: bj.exit_code || 1, value: val, error_kind: "TEST_FAIL", trace: [], timed_out: false };
  }
  if (executed === 0) {
    return { id, status: "compile_error", exit_code: bj.exit_code || 1, value: val, error_kind: "BUILD_ERROR", trace: [], timed_out: false };
  }
  return { id, status: "abnormal_exit", exit_code: bj.exit_code || 1, value: val, error_kind: "ABNORMAL_EXIT", trace: [], timed_out: false };
}

export function classifyMoonTestResult(id, mt) {
  if (mt.timed_out) {
    return { id, status: "timeout", exit_code: 124, value: "", error_kind: "TIMEOUT", trace: [], timed_out: true };
  }
  if (mt.signal) {
    return { id, status: "abnormal_exit", exit_code: mt.status, value: "", error_kind: "ABNORMAL_EXIT", trace: [], timed_out: false };
  }
  const m = /Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)/.exec(mt.stdout);
  if (m) {
    const executed = Number(m[1]);
    const passed = Number(m[2]);
    const failed = Number(m[3]);
    const val = `executed=${executed},passed=${passed},failed=${failed}`;
    if (mt.status === 0 && failed === 0) {
      return { id, status: "ok", exit_code: 0, value: val, error_kind: "NONE", trace: [], timed_out: false };
    }
    return { id, status: "test_fail", exit_code: mt.status || 1, value: val, error_kind: "TEST_FAIL", trace: [], timed_out: false };
  }
  const combined = `${mt.stdout}\n${mt.stderr}`;
  if (COMPILE_ERR_RE.test(combined)) {
    return { id, status: "compile_error", exit_code: mt.status || 1, value: "", error_kind: "BUILD_ERROR", trace: [], timed_out: false };
  }
  return { id, status: "abnormal_exit", exit_code: mt.status || 1, value: "", error_kind: "ABNORMAL_EXIT", trace: [], timed_out: false };
}

export function classifyMoonRunFailure(id, r) {
  if (r.timed_out) {
    return { id, status: "timeout", exit_code: 124, value: "", error_kind: "TIMEOUT", trace: [], timed_out: true };
  }
  if (r.signal) {
    return { id, status: "abnormal_exit", exit_code: r.status, value: "", error_kind: "ABNORMAL_EXIT", trace: [], timed_out: false };
  }
  const combined = `${r.stdout}\n${r.stderr}`;
  if (COMPILE_ERR_RE.test(combined)) {
    return { id, status: "compile_error", exit_code: r.status || 1, value: "", error_kind: "BUILD_ERROR", trace: [], timed_out: false };
  }
  if (TRAP_ERR_RE.test(combined)) {
    return { id, status: "trap", exit_code: r.status || 1, value: "", error_kind: "TRAP", trace: [], timed_out: false };
  }
  return { id, status: "abnormal_exit", exit_code: r.status || 1, value: "", error_kind: "ABNORMAL_EXIT", trace: [], timed_out: false };
}

/**
 * Pure semantic comparator across blood_ref and all 4 MoonBit targets.
 * Enforces: zero missing cases, zero duplicate IDs, zero timeouts,
 * exact match on status, exit_code, value, error_kind, and side-effect trace order.
 */
export function compareDifferentialResults(refRecords, targetRecordsMap, targets = TARGETS) {
  const issues = [];
  const refById = new Map();
  for (const r of refRecords) {
    if (!r.id) {
      issues.push({ kind: "INVALID_ID", target: "blood_ref", detail: "empty case id" });
      continue;
    }
    if (refById.has(r.id)) {
      issues.push({ kind: "DUPLICATE_ID", target: "blood_ref", id: r.id });
      continue;
    }
    if (r.timed_out) {
      issues.push({ kind: "TIMEOUT", target: "blood_ref", id: r.id });
    }
    refById.set(r.id, r);
  }

  for (const target of targets) {
    const recs = targetRecordsMap[target];
    if (!Array.isArray(recs)) {
      issues.push({ kind: "MISSING_TARGET", target, detail: "no records for target" });
      continue;
    }
    const seen = new Map();
    for (const t of recs) {
      if (seen.has(t.id)) {
        issues.push({ kind: "DUPLICATE_ID", target, id: t.id });
        continue;
      }
      seen.set(t.id, t);
      if (t.timed_out) {
        issues.push({ kind: "TIMEOUT", target, id: t.id });
        continue;
      }
      const ref = refById.get(t.id);
      if (!ref) {
        issues.push({ kind: "EXTRA_CASE", target, id: t.id });
        continue;
      }
      if (t.status !== ref.status) {
        let kind = "STATUS_MISMATCH";
        if (ref.status !== "ok" && t.status === "ok") {
          kind = "ERROR_SWALLOWED";
        } else if (ref.status !== "ok" && t.status !== "ok") {
          kind = "FAILURE_CLASS_MISMATCH";
        } else if (ref.error_kind !== "NONE" && t.error_kind === "NONE") {
          kind = "ERROR_SWALLOWED";
        }
        issues.push({ kind, target, id: t.id, expected: ref.status, actual: t.status });
        continue;
      }
      if (ref.status !== "ok") {
        if (t.exit_code === 0) {
          issues.push({ kind: "ERROR_SWALLOWED", target, id: t.id, expected: "non-zero", actual: 0 });
        }
        if (t.error_kind !== ref.error_kind) {
          const kind = ref.error_kind !== "NONE" && t.error_kind === "NONE" ? "ERROR_SWALLOWED" : "ERROR_KIND_MISMATCH";
          issues.push({ kind, target, id: t.id, expected: ref.error_kind, actual: t.error_kind });
        }
        if (ref.status === "test_fail" && t.value !== ref.value) {
          issues.push({ kind: "VALUE_MISMATCH", target, id: t.id, expected: ref.value, actual: t.value });
        }
        continue;
      }
      if (t.exit_code !== ref.exit_code) {
        issues.push({ kind: "EXIT_CODE_MISMATCH", target, id: t.id, expected: ref.exit_code, actual: t.exit_code });
      }
      if (t.error_kind !== ref.error_kind) {
        const kind = ref.error_kind !== "NONE" && t.error_kind === "NONE" ? "ERROR_SWALLOWED" : "ERROR_KIND_MISMATCH";
        issues.push({ kind, target, id: t.id, expected: ref.error_kind, actual: t.error_kind });
      }
      if (t.value !== ref.value) {
        issues.push({ kind: "VALUE_MISMATCH", target, id: t.id, expected: ref.value, actual: t.value });
      }
      const refTrace = JSON.stringify(ref.trace || []);
      const tgtTrace = JSON.stringify(t.trace || []);
      if (refTrace !== tgtTrace) {
        issues.push({ kind: "TRACE_ORDER_MISMATCH", target, id: t.id, expected: ref.trace, actual: t.trace });
      }
    }
    for (const id of refById.keys()) {
      if (!seen.has(id)) {
        issues.push({ kind: "MISSING_CASE", target, id });
      }
    }
  }

  return {
    ok: issues.length === 0,
    cases_checked: refById.size,
    targets_checked: targets.length,
    issues,
  };
}

/**
 * 6 mandatory fault-injection self-tests on the differential comparator:
 * 1. value_mutation
 * 2. order_reversal
 * 3. error_swallowing
 * 4. missing_case
 * 5. duplicate_id
 * 6. timeout
 */
export function runComparatorFaultInjection() {
  const baseRef = [
    { id: "c1", status: "ok", exit_code: 0, value: "42", error_kind: "NONE", trace: ["1", "2", "3"], timed_out: false },
    { id: "c2", status: "ok", exit_code: 0, value: "0", error_kind: "ErrA", trace: ["10", "20"], timed_out: false },
    { id: "c3", status: "trap", exit_code: 1, value: "", error_kind: "TRAP", trace: [], timed_out: false },
  ];
  const cloneMap = () => {
    const m = {};
    for (const t of TARGETS) {
      m[t] = baseRef.map((r) => ({ ...r, trace: [...r.trace] }));
    }
    return m;
  };

  // Baseline identical must PASS
  const baseline = compareDifferentialResults(baseRef, cloneMap());
  if (!baseline.ok) {
    throw new Error(`Fault-injection baseline failed: ${JSON.stringify(baseline)}`);
  }

  const tests = [
    {
      name: "value_mutation",
      expectedKind: "VALUE_MISMATCH",
      mutate: (m) => {
        m.js[0].value = "43";
      },
    },
    {
      name: "order_reversal",
      expectedKind: "TRACE_ORDER_MISMATCH",
      mutate: (m) => {
        m.wasm[0].trace = ["2", "1", "3"];
      },
    },
    {
      name: "error_swallowing",
      expectedKind: "ERROR_SWALLOWED",
      mutate: (m) => {
        m["wasm-gc"][1].error_kind = "NONE";
      },
    },
    {
      name: "missing_case",
      expectedKind: "MISSING_CASE",
      mutate: (m) => {
        m.native.pop();
      },
    },
    {
      name: "duplicate_id",
      expectedKind: "DUPLICATE_ID",
      mutate: (m) => {
        m.js.push({ ...m.js[0] });
      },
    },
    {
      name: "timeout",
      expectedKind: "TIMEOUT",
      mutate: (m) => {
        m.wasm[0].timed_out = true;
      },
    },
  ];

  const details = [];
  for (const tc of tests) {
    const m = cloneMap();
    tc.mutate(m);
    const res = compareDifferentialResults(baseRef, m);
    const caught = !res.ok && res.issues.some((i) => i.kind === tc.expectedKind);
    if (!caught) {
      throw new Error(
        `Comparator fault-injection "${tc.name}" was NOT caught with ${tc.expectedKind}: ${JSON.stringify(res)}`
      );
    }
    details.push(`${tc.name}=CAUGHT(${tc.expectedKind})`);
  }

  // P1-1: heterogeneous failure class (TEST_FAIL vs BUILD_ERROR) MUST NOT return ok: true
  const hetClassRef = [
    { id: "hf1", status: "test_fail", exit_code: 1, value: "executed=1,passed=0,failed=1", error_kind: "TEST_FAIL", trace: [], timed_out: false },
  ];
  const hetClassMap = Object.fromEntries(
    TARGETS.map((t) => [
      t,
      [{ id: "hf1", status: "test_fail", exit_code: 1, value: "executed=1,passed=0,failed=1", error_kind: "TEST_FAIL", trace: [], timed_out: false }],
    ])
  );
  hetClassMap.native[0] = { id: "hf1", status: "compile_error", exit_code: 1, value: "", error_kind: "BUILD_ERROR", trace: [], timed_out: false };
  const hetClassRes = compareDifferentialResults(hetClassRef, hetClassMap);
  if (hetClassRes.ok || !hetClassRes.issues.some((i) => i.kind === "FAILURE_CLASS_MISMATCH")) {
    throw new Error(`Comparator fault-injection "heterogeneous_failure_class" was NOT caught: ${JSON.stringify(hetClassRes)}`);
  }
  details.push("heterogeneous_failure_class=CAUGHT(FAILURE_CLASS_MISMATCH)");

  // P1-1: heterogeneous error_kind under same non-ok status MUST NOT return ok: true
  const hetKindMap = cloneMap();
  hetKindMap.js[2].error_kind = "BUILD_ERROR";
  const hetKindRes = compareDifferentialResults(baseRef, hetKindMap);
  if (hetKindRes.ok || !hetKindRes.issues.some((i) => i.kind === "ERROR_KIND_MISMATCH")) {
    throw new Error(`Comparator fault-injection "heterogeneous_error_kind" was NOT caught: ${JSON.stringify(hetKindRes)}`);
  }
  details.push("heterogeneous_error_kind=CAUGHT(ERROR_KIND_MISMATCH)");

  // P1-3: missing regression directory & missing regression case MUST be detected
  const fiTmp = fs.mkdtempSync(path.join(os.tmpdir(), "bmoon-diff-fi-"));
  try {
    const fakeManifest = path.join(fiTmp, "manifest.json");
    fs.writeFileSync(fakeManifest, JSON.stringify({ schema_version: "1.0.0", expected_cases: ["r1", "r2"] }));

    const missingDirRes = loadShrunkRegressions(path.join(fiTmp, "does_not_exist"), fakeManifest);
    if (
      !missingDirRes.issues.some((i) => i.kind === "REGRESSION_DIR_MISSING") ||
      missingDirRes.missingIds.length !== 2
    ) {
      throw new Error(`Fault-injection "corpus_missing_dir" was NOT caught: ${JSON.stringify(missingDirRes)}`);
    }
    details.push("corpus_missing_dir=CAUGHT(REGRESSION_DIR_MISSING)");

    const partialDir = path.join(fiTmp, "partial_regressions");
    fs.mkdirSync(partialDir, { recursive: true });
    fs.writeFileSync(path.join(partialDir, "r1.blood"), "namespace r1\n");
    const missingCaseRes = loadShrunkRegressions(partialDir, fakeManifest);
    if (
      !missingCaseRes.issues.some((i) => i.kind === "MISSING_REGRESSION_CASE" && i.id === "r2") ||
      missingCaseRes.missingIds.length !== 1
    ) {
      throw new Error(`Fault-injection "corpus_missing_case" was NOT caught: ${JSON.stringify(missingCaseRes)}`);
    }
    details.push("corpus_missing_case=CAUGHT(MISSING_REGRESSION_CASE)");

    // P2-1: tampered Blood binary MUST fail SHA-256 verification BEFORE execution
    const markerPath = path.join(fiTmp, "should_not_execute.marker");
    const tamperedBin = path.join(fiTmp, "tampered_blood");
    fs.writeFileSync(tamperedBin, `#!/bin/sh\ntouch "${markerPath}"\necho "blood 0.0.28 (#de7e0ab5)"\n`, { mode: 0o755 });
    const shaRes = verifyBloodBinary(tamperedBin, false);
    if (shaRes.ok || !shaRes.reason.includes("SHA-256 mismatch") || fs.existsSync(markerPath)) {
      throw new Error(
        `Fault-injection "blood_sha256_preexec" failed: res=${JSON.stringify(shaRes)} marker_exists=${fs.existsSync(markerPath)}`
      );
    }
    details.push("blood_sha256_preexec=CAUGHT(SHA256_MISMATCH_NO_EXEC)");
  } finally {
    fs.rmSync(fiTmp, { recursive: true, force: true });
  }

  return { ok: true, cases: details.length, details };
}

// Deterministic Mulberry32 PRNG for fixed-seed typed Blood program generation
function mulberry32(seed) {
  let a = seed >>> 0;
  return function () {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function generateTypedBloodProgram(seed, idx) {
  const rng = mulberry32((seed ^ Math.imul(idx + 1, 2654435761)) >>> 0);
  const randInt = (lo, hi) => lo + Math.floor(rng() * (hi - lo + 1));
  const pkg = `gen_s${seed}_c${String(idx).padStart(2, "0")}`;
  const a0 = randInt(1, 50);
  const a1 = randInt(1, 50);
  const a2 = randInt(1, 50);
  const mask = randInt(1, 31);
  const shift = randInt(1, 4);
  const loopLimit = randInt(3, 6);
  const skipAt = randInt(1, loopLimit - 2);
  const breakAt = randInt(skipAt + 1, loopLimit - 1);
  const failMode = idx % 3;
  const scLeft = idx % 2 === 0 ? "false" : "true";
  const adtChoice = idx % 3;

  const source = `namespace ${pkg}

pub struct ErrA { pub code: i32 }
pub struct ErrB { pub code: i32 }

pub enum Op {
    Add(i32, i32)
    Mul(i32, i32)
    Xor(i32, i32)
}

fn eval_op(op: Op) -> i32 {
    match op {
        Op.Add(x, y) => x + y
        Op.Mul(x, y) => x * y
        Op.Xor(x, y) => x ^ y
    }
}

fn next_idx(mut i: u64, mut log: Vec<i32>) -> u64 {
    let cur = i
    i = i + 1
    log.push(cur.to_i32() + 100)
    cur
}

fn flag_step(mut log: Vec<i32>, tag: i32, ret: bool) -> bool {
    log.push(tag)
    ret
}

fn may_fail(mode: i32) -> i32 fails { ErrA, ErrB } {
    if mode == 1 { fail ErrA { code: ${a0} } }
    if mode == 2 { fail ErrB { code: ${a1} } }
    ${a2}
}

pub fn run_case() -> str {
    let log: Vec<i32> = []
    let arr = [${a0}u64, ${a1}, ${a2}].to_vec()
    let idx: u64 = 0
    arr[next_idx(mut idx, mut log)] |= ${mask}u64
    arr[next_idx(mut idx, mut log)] <<= ${shift}

    let _sc = flag_step(mut log, 201, ${scLeft}) && flag_step(mut log, 202, true)

    let acc: i32 = 0
    for i in 0..${loopLimit} {
        defer { acc = acc + 7 }
        if i == ${skipAt} {
            log.push(300 + i.to_i32())
            continue
        }
        if i == ${breakAt} {
            log.push(400 + i.to_i32())
            break
        }
        acc = acc + i.to_i32()
    }

    let op_val = ${
      adtChoice === 0
        ? `eval_op(Op.Add(${a0}, ${a1}))`
        : adtChoice === 1
          ? `eval_op(Op.Mul(${a0}, ${mask}))`
          : `eval_op(Op.Xor(${a1}, ${a2}))`
    }

    let err_tag = "NONE"
    let eff_val = try {
        let inner = try {
            defer { log.push(501) }
            may_fail(${failMode})?
        } catch {
            ErrB => {
                err_tag = "ErrB_caught"
                log.push(502)
                ${a1 + 10}
            }
            _ => ?
        }
        inner + op_val
    } catch {
        ErrA => {
            err_tag = "ErrA_outer"
            log.push(503)
            ${a0 + 20}
        }
    }

    let total = eff_val + acc + (arr[0] + arr[1] + idx).to_i32()
    let log_str = ""
    let k: u64 = 0
    while k < log.len() {
        let item = log[k]
        if k > 0 {
            log_str = "$log_str,$item"
        } else {
            log_str = "$item"
        }
        k = k + 1
    }
    "RET=$total;ERR=$err_tag;LOG=$log_str"
}

test "probe" {
    let actual = run_case()
    assert actual == "${PROBE_SENTINEL}"
}
`;
  return { id: pkg, name: pkg, kind: "generated", isTrap: false, source };
}

function mandatoryTraceCases() {
  return [
    {
      id: "diff_01_side_effects_order",
      name: "diff_01_side_effects_order",
      kind: "mandatory",
      isTrap: false,
      source: `namespace diff_01_side_effects_order

fn bump(mut log: Vec<i32>, tag: i32, ret: bool) -> bool {
    log.push(tag)
    ret
}

fn take_idx(mut i: u64, mut log: Vec<i32>) -> u64 {
    let c = i
    i = i + 1
    log.push(10 + c.to_i32())
    c
}

pub fn run_case() -> str {
    let log: Vec<i32> = []
    let arr = [4u64, 9].to_vec()
    let idx: u64 = 0
    arr[take_idx(mut idx, mut log)] |= 1
    let _ = bump(mut log, 20, false) && bump(mut log, 21, true)
    let _ = bump(mut log, 30, true) || bump(mut log, 31, false)
    let v: i32 = loop {
        defer { log.push(41) }
        log.push(40)
        break (arr[0] + idx).to_i32()
    }
    let log_str = ""
    let k: u64 = 0
    while k < log.len() {
        let item = log[k]
        if k > 0 { log_str = "$log_str,$item" } else { log_str = "$item" }
        k = k + 1
    }
    "RET=$v;ERR=NONE;LOG=$log_str"
}

test "probe" {
    let actual = run_case()
    assert actual == "${PROBE_SENTINEL}"
}
`,
    },
    {
      id: "diff_02_adt_numeric_utf8",
      name: "diff_02_adt_numeric_utf8",
      kind: "mandatory",
      isTrap: false,
      source: `namespace diff_02_adt_numeric_utf8

pub enum Val {
    Num(i64)
    Pair(i64, i64)
}

fn fold(v: Val) -> i64 {
    match v {
        Val.Num(n) => n
        Val.Pair(a, b) => (a << 3) ^ b
    }
}

pub fn run_case() -> str {
    let x = fold(Val.Pair(13, 7))
    let max32: u32 = 0xFFFF_FFFF
    let low = (max32 & 0xFF).to_i64()
    let s = "こんにちは"
    let slen = s.len()
    let ans = x + low + slen.to_i64()
    "RET=$ans;ERR=NONE;LOG=$slen,$low"
}

test "probe" {
    let actual = run_case()
    assert actual == "${PROBE_SENTINEL}"
}
`,
    },
    {
      id: "diff_03_trap_assert_false",
      name: "diff_03_trap_assert_false",
      kind: "mandatory",
      isTrap: true,
      source: `namespace diff_03_trap_assert_false

pub fn run_case() -> str {
    assert false
    "RET=0;ERR=NONE;LOG="
}

test "trap" {
    let _ = run_case()
}
`,
    },
  ];
}

export function verifyBloodBinary(bloodBin, allowUnpinnedBlood = false) {
  if (!bloodBin || !fs.existsSync(bloodBin)) {
    return {
      ok: false,
      reason: "Official pinned Blood reference compiler (--blood-bin / BLOOD_BIN) is not available; refusing to declare equivalence from self-generated expectations.",
    };
  }
  const actualSha = sha256File(bloodBin);
  if (!allowUnpinnedBlood && actualSha !== PINNED_BLOOD.binary_sha256) {
    return {
      ok: false,
      reason: `Blood binary SHA-256 mismatch: expected ${PINNED_BLOOD.binary_sha256}, got ${actualSha}`,
      actual_sha256: actualSha,
    };
  }
  const verRes = runCmd(bloodBin, ["--version"]);
  const versionStr = (verRes.stdout || verRes.stderr).trim();
  if (!allowUnpinnedBlood && !versionStr.includes(`blood ${PINNED_BLOOD.version} (#${PINNED_BLOOD.commit}`)) {
    return {
      ok: false,
      reason: `Blood version mismatch: expected blood ${PINNED_BLOOD.version} (#${PINNED_BLOOD.commit}), got ${versionStr}`,
      actual_sha256: actualSha,
      detected_version: versionStr,
    };
  }
  return {
    ok: true,
    actualSha,
    versionStr,
    pinned: actualSha === PINNED_BLOOD.binary_sha256,
  };
}

export function loadShrunkRegressions(
  regressionsDir = path.join(ROOT, "tests", "differential", "blood_regressions"),
  manifestPath = path.join(ROOT, "tests", "differential", "blood_regressions_manifest.json")
) {
  const issues = [];
  if (!fs.existsSync(manifestPath)) {
    issues.push({
      kind: "REGRESSION_MANIFEST_MISSING",
      target: "corpus",
      detail: `expected regression manifest not found: ${manifestPath}`,
    });
    return { cases: [], expectedIds: [], missingIds: [], unregisteredIds: [], issues };
  }
  let manifest;
  try {
    manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"));
  } catch (err) {
    issues.push({
      kind: "REGRESSION_MANIFEST_INVALID",
      target: "corpus",
      detail: `failed to parse regression manifest: ${err.message}`,
    });
    return { cases: [], expectedIds: [], missingIds: [], unregisteredIds: [], issues };
  }
  const expectedIds = Array.isArray(manifest.expected_cases) ? manifest.expected_cases : [];
  if (expectedIds.length === 0) {
    issues.push({
      kind: "REGRESSION_MANIFEST_INVALID",
      target: "corpus",
      detail: "regression manifest expected_cases must be a non-empty array",
    });
    return { cases: [], expectedIds: [], missingIds: [], unregisteredIds: [], issues };
  }
  if (!fs.existsSync(regressionsDir)) {
    issues.push({
      kind: "REGRESSION_DIR_MISSING",
      target: "corpus",
      detail: `regression corpus directory not found: ${regressionsDir}`,
    });
    for (const id of expectedIds) {
      issues.push({ kind: "MISSING_REGRESSION_CASE", target: "corpus", id });
    }
    return { cases: [], expectedIds, missingIds: [...expectedIds], unregisteredIds: [], issues };
  }

  const diskFiles = fs
    .readdirSync(regressionsDir)
    .filter((f) => f.endsWith(".blood"))
    .sort();
  const diskById = new Map();
  for (const f of diskFiles) {
    diskById.set(f.replace(/\.blood$/, ""), path.join(regressionsDir, f));
  }

  const expectedSet = new Set(expectedIds);
  const missingIds = [];
  const cases = [];
  for (const id of expectedIds) {
    const filePath = diskById.get(id);
    if (!filePath) {
      missingIds.push(id);
      issues.push({ kind: "MISSING_REGRESSION_CASE", target: "corpus", id });
      continue;
    }
    cases.push({
      id,
      name: id,
      kind: "shrunk_regression",
      isTrap: false,
      source: fs.readFileSync(filePath, "utf8"),
    });
  }

  const unregisteredIds = [];
  for (const id of diskById.keys()) {
    if (!expectedSet.has(id)) {
      unregisteredIds.push(id);
      issues.push({ kind: "UNREGISTERED_REGRESSION_CASE", target: "corpus", id });
    }
  }

  return { cases, expectedIds, missingIds, unregisteredIds, issues };
}

function runBloodOracleTrace(bloodBin, caseDef, workDir) {
  const srcDir = path.join(workDir, "src", caseDef.id);
  fs.mkdirSync(srcDir, { recursive: true });
  fs.writeFileSync(
    path.join(srcDir, "package.blood"),
    `Package {\n    name: "${caseDef.name}"\n    version: "0.1.0"\n}\n`
  );
  fs.writeFileSync(path.join(srcDir, "main.blood"), caseDef.source);

  const env = {
    ...process.env,
    BLOOD_NO_VERDICT_CACHE: "1",
    XDG_CACHE_HOME: path.join(workDir, "blood_cache"),
    HOME: path.join(workDir, "blood_home"),
  };
  const res = runCmd(bloodBin, ["test", "--engine", "vm", "--json"], { cwd: srcDir, env, timeoutMs: 60000 });
  if (res.timed_out) {
    return { id: caseDef.id, status: "timeout", exit_code: 124, value: "", error_kind: "TIMEOUT", trace: [], timed_out: true };
  }
  const parsedJson = JSON.parse(res.stdout);
  const choice = parsedJson.choices && parsedJson.choices[0];
  if (!choice || !choice.observation) {
    throw new Error(`Blood oracle returned no observation for ${caseDef.id}: ${res.stdout}`);
  }
  if (caseDef.isTrap) {
    const trapped = choice.observation.stop === "Failed" && parsedJson.exit_code !== 0;
    return {
      id: caseDef.id,
      status: trapped ? "trap" : "ok",
      exit_code: parsedJson.exit_code,
      value: "",
      error_kind: trapped ? "TRAP" : "NONE",
      trace: [],
      timed_out: false,
    };
  }
  const detail = choice.observation.detail || "";
  const m = /assertion_failed: "(.*)" != "__BMOON_DIFF_PROBE__"/.exec(detail);
  if (!m) {
    throw new Error(`Blood oracle did not produce expected probe failure for ${caseDef.id}: detail=${JSON.stringify(detail)}`);
  }
  const traceParsed = parseTraceLine(m[1]);
  if (!traceParsed.ok) {
    throw new Error(`Blood oracle trace format invalid for ${caseDef.id}: ${m[1]}`);
  }
  return {
    id: caseDef.id,
    status: "ok",
    exit_code: 0,
    value: traceParsed.value,
    error_kind: traceParsed.error_kind,
    trace: traceParsed.trace,
    timed_out: false,
  };
}

function runBmoonTargetsTrace(caseDef, workDir) {
  const srcDir = path.join(workDir, "src", caseDef.id);
  const outDir = path.join(workDir, "out", caseDef.id);
  const modName = `diff/${caseDef.name}`;

  const tr = runCmd("node", [CLI, "transpile", srcDir, "--out", outDir, "--module", modName, "--json"], { cwd: ROOT });
  if (tr.status !== 0) {
    throw new Error(`bmoon transpile failed for ${caseDef.id}:\n${tr.stdout}\n${tr.stderr}`);
  }

  const entryDir = path.join(outDir, "diff_entry");
  fs.mkdirSync(entryDir, { recursive: true });
  fs.writeFileSync(
    path.join(entryDir, "moon.pkg"),
    `import {\n  "${modName}/${caseDef.name}" @sut,\n}\n\npkgtype(kind: "executable")\n`
  );
  fs.writeFileSync(path.join(entryDir, "main.mbt"), `fn main {\n  println(@sut.run_case())\n}\n`);

  const chk = runCmd("moon", ["check"], { cwd: outDir });
  if (chk.status !== 0) {
    throw new Error(`moon check failed for ${caseDef.id}:\n${chk.stdout}\n${chk.stderr}`);
  }

  const perTarget = {};
  for (const target of TARGETS) {
    const r = runCmd("moon", ["run", "diff_entry", "--target", target], { cwd: outDir, timeoutMs: 60000 });
    if (r.timed_out) {
      perTarget[target] = {
        id: caseDef.id,
        status: "timeout",
        exit_code: 124,
        value: "",
        error_kind: "TIMEOUT",
        trace: [],
        timed_out: true,
      };
      continue;
    }
    if (r.status !== 0 || r.signal) {
      perTarget[target] = classifyMoonRunFailure(caseDef.id, r);
      continue;
    }
    const lines = r.stdout
      .split(/\r?\n/)
      .map((l) => l.trim())
      .filter((l) => l.startsWith("RET="));
    const last = lines[lines.length - 1] || "";
    const traceParsed = parseTraceLine(last);
    if (!traceParsed.ok) {
      perTarget[target] = {
        id: caseDef.id,
        status: "parse_error",
        exit_code: r.status,
        value: r.stdout.trim(),
        error_kind: "INVALID_TRACE",
        trace: [],
        timed_out: false,
      };
      continue;
    }
    perTarget[target] = {
      id: caseDef.id,
      status: "ok",
      exit_code: 0,
      value: traceParsed.value,
      error_kind: traceParsed.error_kind,
      trace: traceParsed.trace,
      timed_out: false,
    };
  }
  return perTarget;
}

function copyDirSync(src, dst) {
  fs.mkdirSync(dst, { recursive: true });
  for (const entry of fs.readdirSync(src, { withFileTypes: true })) {
    const s = path.join(src, entry.name);
    const d = path.join(dst, entry.name);
    if (entry.isDirectory()) copyDirSync(s, d);
    else fs.copyFileSync(s, d);
  }
}

function runFixtureSuiteDifferential(bloodBin, workDir) {
  const fixtures = [
    { rel: "tests/fixtures/general/single_file", manifestName: "solo_calc", pkg: "calc" },
    { rel: "tests/fixtures/general/unrelated_js", manifestName: "unrelated_js", pkg: "js" },
    { rel: "tests/fixtures/phase6/eval_order", manifestName: null, pkg: "eval_order" },
    { rel: "tests/fixtures/phase6/defer_control", manifestName: null, pkg: "defer_control" },
    { rel: "tests/fixtures/phase6/effects_catch", manifestName: null, pkg: "effects_catch" },
    { rel: "tests/fixtures/phase6/adt_generics_num", manifestName: null, pkg: "adt_generics_num" },
  ];

  const refRecords = [];
  const targetMap = Object.fromEntries(TARGETS.map((t) => [t, []]));
  const env = {
    ...process.env,
    BLOOD_NO_VERDICT_CACHE: "1",
    XDG_CACHE_HOME: path.join(workDir, "blood_cache"),
    HOME: path.join(workDir, "blood_home"),
  };

  for (const fx of fixtures) {
    const base = path.basename(fx.rel);
    const id = `fixture:${base}`;
    const origSrcDir = path.join(ROOT, fx.rel);
    let bloodSrcDir = origSrcDir;
    if (fx.manifestName) {
      bloodSrcDir = path.join(workDir, "fixtures_blood_src", base);
      copyDirSync(origSrcDir, bloodSrcDir);
      fs.writeFileSync(
        path.join(bloodSrcDir, "package.blood"),
        `Package {\n    name: "${fx.manifestName}"\n    version: "0.1.0"\n}\n`
      );
    }
    const srcDir = origSrcDir;
    const outDir = path.join(workDir, "fixtures_out", base);

    const br = runCmd(bloodBin, ["test", "--engine", "vm", "--json"], { cwd: bloodSrcDir, env });
    refRecords.push(classifyBloodTestResult(id, br));

    const tr = runCmd("node", [CLI, "transpile", srcDir, "--out", outDir, "--module", `diff_fx/${base}`, "--json"], {
      cwd: ROOT,
    });
    if (tr.status !== 0) {
      throw new Error(`bmoon transpile failed on ${fx.rel}:\n${tr.stdout}\n${tr.stderr}`);
    }

    for (const target of TARGETS) {
      const mt = runCmd("moon", ["test", "-p", fx.pkg, "--target", target], { cwd: outDir });
      targetMap[target].push(classifyMoonTestResult(id, mt));
    }
  }

  return { refRecords, targetMap, fixtureCount: fixtures.length };
}

function parseArgs(argv) {
  const opts = {
    bloodBin: process.env.BLOOD_BIN || process.env.BMOON_BLOOD_BIN || "",
    inputDir: "",
    targets: [...TARGETS],
    seed: 20261230,
    generatedCases: 12,
    outJson: "",
    jsonStdout: false,
    selfTestOnly: false,
    allowUnpinnedBlood: false,
  };
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--blood-bin") opts.bloodBin = argv[++i] || "";
    else if (a === "--input") opts.inputDir = path.resolve(argv[++i] || "");
    else if (a === "--targets") {
      const raw = (argv[++i] || "").split(",").map((x) => x.trim()).filter(Boolean);
      if (raw.length === 0) throw new Error("--targets requires at least one target");
      for (const t of raw) {
        if (!TARGETS.includes(t)) throw new Error(`Unsupported target: ${t}`);
      }
      opts.targets = raw;
    }
    else if (a === "--seed") opts.seed = Number(argv[++i]);
    else if (a === "--generated-cases") opts.generatedCases = Number(argv[++i]);
    else if (a === "--out-json") opts.outJson = path.resolve(argv[++i]);
    else if (a === "--json") opts.jsonStdout = true;
    else if (a === "--self-test") opts.selfTestOnly = true;
    else if (a === "--allow-unpinned-blood") opts.allowUnpinnedBlood = true;
    else throw new Error(`Unknown argument: ${a}`);
  }
  return opts;
}

function emitBlocked(reason, extra = {}) {
  const payload = {
    schema_version: "1.0.0",
    status: "BLOCKED",
    code: "BM5001",
    reason,
    pinned_blood: PINNED_BLOOD,
    ...extra,
  };
  console.log(JSON.stringify(payload, null, 2));
  process.exit(3);
}

function main() {
  const opts = parseArgs(process.argv);

  // 1. Always run the 6 fault-injection self-tests first
  const faultTest = runComparatorFaultInjection();
  if (!opts.jsonStdout) {
    console.log(`DIFF_FAULT_INJECTION status=PASS cases=${faultTest.cases} details=${faultTest.details.join(",")}`);
  }
  if (opts.selfTestOnly) {
    process.exit(0);
  }

  // 2. Verify pinned Blood reference compiler BEFORE executing it (strict BLOCKED if unavailable or SHA-256 mismatched)
  const bloodCheck = verifyBloodBinary(opts.bloodBin, opts.allowUnpinnedBlood);
  if (!bloodCheck.ok) {
    emitBlocked(bloodCheck.reason, {
      fault_injection: faultTest,
      ...(bloodCheck.actual_sha256 ? { actual_sha256: bloodCheck.actual_sha256 } : {}),
      ...(bloodCheck.detected_version ? { detected_version: bloodCheck.detected_version } : {}),
    });
  }
  const actualSha = bloodCheck.actualSha;
  const versionStr = bloodCheck.versionStr;

  const workDir = fs.mkdtempSync(path.join(os.tmpdir(), "bmoon-phase7-diff-"));
  if (opts.inputDir) {
    try {
      const base = path.basename(opts.inputDir);
      let bloodSrcDir = opts.inputDir;
      if (!fs.existsSync(path.join(opts.inputDir, "package.blood"))) {
        bloodSrcDir = path.join(workDir, "input_blood_src", base);
        copyDirSync(opts.inputDir, bloodSrcDir);
        fs.writeFileSync(
          path.join(bloodSrcDir, "package.blood"),
          `Package {\n    name: "${base.replace(/[^a-zA-Z0-9_]/g, "_")}"\n    version: "0.1.0"\n}\n`
        );
      }
      const env = {
        ...process.env,
        BLOOD_NO_VERDICT_CACHE: "1",
        XDG_CACHE_HOME: path.join(workDir, "blood_cache"),
        HOME: path.join(workDir, "blood_home"),
      };
      const br = runCmd(opts.bloodBin, ["test", "--engine", "vm", "--json"], { cwd: bloodSrcDir, env });
      const refRec = classifyBloodTestResult(`input:${base}`, br);

      const outDir = path.join(workDir, "input_out", base);
      const tr = runCmd("node", [CLI, "transpile", opts.inputDir, "--out", outDir, "--module", `diff_in/${base}`, "--json"], {
        cwd: ROOT,
      });
      if (tr.status !== 0) {
        throw new Error(`bmoon transpile failed on ${opts.inputDir}:\n${tr.stdout}\n${tr.stderr}`);
      }
      const trReport = JSON.parse(tr.stdout);
      const pkgs = (trReport.modules || []).map((m) => m.dir_name).filter(Boolean);
      if (pkgs.length === 0) {
        throw new Error(`bmoon transpile emitted 0 modules for ${opts.inputDir}`);
      }
      const targetResults = {};
      for (const target of opts.targets) {
        let totalExec = 0, totalPass = 0, totalFail = 0;
        let nonOkRec = null;
        for (const pkg of pkgs) {
          const mt = runCmd("moon", ["test", "-p", pkg, "--target", target], { cwd: outDir });
          const classified = classifyMoonTestResult(`input:${base}`, mt);
          const m = /executed=(\d+),passed=(\d+),failed=(\d+)/.exec(classified.value);
          if (m) {
            totalExec += Number(m[1]);
            totalPass += Number(m[2]);
            totalFail += Number(m[3]);
          }
          if (classified.status !== "ok" && !nonOkRec) {
            nonOkRec = classified;
          }
        }
        targetResults[target] = nonOkRec
          ? {
              ...nonOkRec,
              value: nonOkRec.status === "test_fail" ? `executed=${totalExec},passed=${totalPass},failed=${totalFail}` : nonOkRec.value,
            }
          : {
              id: `input:${base}`,
              status: "ok",
              exit_code: 0,
              value: `executed=${totalExec},passed=${totalPass},failed=${totalFail}`,
              error_kind: "NONE",
              trace: [],
              timed_out: false,
            };
      }
      const targetMap = Object.fromEntries(opts.targets.map((t) => [t, [targetResults[t]]]));
      const cmp = compareDifferentialResults([refRec], targetMap, opts.targets);
      const issues = cmp.issues;
      const report = {
        schema_version: "1.0.0",
        command: "test --differential",
        status: issues.length === 0 ? "PASS" : "FAIL",
        input: opts.inputDir,
        reference_blood: { version: versionStr, binary_sha256: actualSha, pinned: actualSha === PINNED_BLOOD.binary_sha256 },
        fault_injection: faultTest,
        targets: opts.targets,
        reference: refRec,
        results: targetResults,
        unexplained_diffs: issues.length,
        issues,
      };
      if (opts.outJson) {
        fs.mkdirSync(path.dirname(opts.outJson), { recursive: true });
        fs.writeFileSync(opts.outJson, JSON.stringify(report, null, 2) + "\n");
      }
      if (opts.jsonStdout) {
        console.log(JSON.stringify(report));
      } else {
        console.log(`BMOON_DIFFERENTIAL status=${report.status} input=${base} targets=${opts.targets.join(",")} unexplained_diffs=${issues.length}`);
      }
      process.exit(issues.length === 0 ? 0 : 1);
    } finally {
      fs.rmSync(workDir, { recursive: true, force: true });
    }
  }
  try {
    // 3. Suite A: Mandatory unmodified fixtures (Phase 5C + Phase 6)
    const fxSuite = runFixtureSuiteDifferential(opts.bloodBin, workDir);
    const fxCmp = compareDifferentialResults(fxSuite.refRecords, fxSuite.targetMap);

    // 4. Suite B: Mandatory trace cases + manifest-verified shrunk regressions + fixed-seed generated typed Blood programs
    const mandatoryCases = mandatoryTraceCases();
    const regLoaded = loadShrunkRegressions();
    const generatedList = [];
    for (let i = 0; i < opts.generatedCases; i++) {
      generatedList.push(generateTypedBloodProgram(opts.seed, i));
    }
    const traceCases = [...mandatoryCases, ...regLoaded.cases, ...generatedList];

    const traceRefRecords = [];
    const traceTargetMap = Object.fromEntries(TARGETS.map((t) => [t, []]));
    for (const c of traceCases) {
      const refRec = runBloodOracleTrace(opts.bloodBin, c, workDir);
      traceRefRecords.push(refRec);
      const tgtRecs = runBmoonTargetsTrace(c, workDir);
      for (const t of TARGETS) {
        traceTargetMap[t].push(tgtRecs[t]);
      }
    }
    const traceCmp = compareDifferentialResults(traceRefRecords, traceTargetMap);

    const expectedCaseIds = new Set([
      ...fxSuite.refRecords.map((r) => r.id),
      ...mandatoryCases.map((c) => c.id),
      ...regLoaded.expectedIds,
      ...generatedList.map((c) => c.id),
    ]);
    const executedCaseIds = new Set([
      ...fxSuite.refRecords.map((r) => r.id),
      ...traceRefRecords.map((r) => r.id),
    ]);
    let unexecutedCount = 0;
    for (const id of expectedCaseIds) {
      if (!executedCaseIds.has(id)) unexecutedCount++;
    }
    const targetMissingIssues = [...fxCmp.issues, ...traceCmp.issues].filter((i) => i.kind === "MISSING_CASE");
    const silentExclusionsCount = regLoaded.missingIds.length + targetMissingIssues.length;

    const totalCases = fxSuite.refRecords.length + traceCases.length;
    const allIssues = [...regLoaded.issues, ...fxCmp.issues, ...traceCmp.issues];
    const ok =
      fxCmp.ok &&
      traceCmp.ok &&
      regLoaded.issues.length === 0 &&
      unexecutedCount === 0 &&
      silentExclusionsCount === 0;

    const summary = {
      schema_version: "1.0.0",
      status: ok ? "PASS" : "FAIL",
      reference_blood: {
        version: versionStr,
        binary_sha256: actualSha,
        pinned: actualSha === PINNED_BLOOD.binary_sha256,
      },
      seed: opts.seed,
      targets: TARGETS,
      fault_injection: faultTest,
      counts: {
        fixture_cases: fxSuite.fixtureCount,
        mandatory_trace_cases: mandatoryCases.length,
        shrunk_regression_expected: regLoaded.expectedIds.length,
        shrunk_regression_cases: regLoaded.cases.length,
        generated_cases: opts.generatedCases,
        total_cases: totalCases,
        total_target_executions: totalCases * TARGETS.length,
        matched_cases: ok ? totalCases : Math.max(0, totalCases - new Set(allIssues.filter((i) => i.id).map((i) => i.id)).size),
        unexplained_diffs: allIssues.length,
        unexecuted: unexecutedCount,
        silent_exclusions: silentExclusionsCount,
      },
      issues: allIssues,
    };

    if (opts.outJson) {
      fs.mkdirSync(path.dirname(opts.outJson), { recursive: true });
      fs.writeFileSync(opts.outJson, JSON.stringify(summary, null, 2) + "\n");
    }

    if (opts.jsonStdout) {
      console.log(JSON.stringify(summary));
    } else {
      console.log(
        `PHASE7_DIFF_SUMMARY status=${summary.status} seed=${opts.seed} total_cases=${totalCases} targets=4/4 target_runs=${totalCases * TARGETS.length} unexplained_diffs=${allIssues.length} unexecuted=${unexecutedCount} silent_exclusions=${silentExclusionsCount}`
      );
    }
    if (!ok) {
      if (!opts.jsonStdout) console.error(JSON.stringify(allIssues, null, 2));
      process.exit(1);
    }
  } finally {
    fs.rmSync(workDir, { recursive: true, force: true });
  }
}

const isDirect = process.argv[1] && path.resolve(process.argv[1]) === path.resolve(new URL(import.meta.url).pathname);
if (isDirect) {
  try {
    main();
  } catch (err) {
    console.error(`PHASE7_DIFF_ERROR: ${err.message}`);
    process.exit(1);
  }
}
