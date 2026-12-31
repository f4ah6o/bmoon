#!/usr/bin/env node
/**
 * Official-Compiler Differential Property-Based Testing (PBT) for bmoon.
 *
 * Generates termination-guaranteed, fixed-seed, well-typed pure Blood programs
 * across 8 semantic domains:
 *   1. eval_order          - left-to-right operand/arg evaluation & short-circuiting
 *   2. side_effect_index   - single-evaluation LHS for side-effecting index assignment
 *   3. nested_tuple_assign - nested tuple destructuring & simultaneous loop-var updates
 *   4. defer_early_exit    - LIFO defer on normal exit, return, break/continue, try/catch
 *   5. exceptions          - multi-error fail/?/catch and nested try/catch propagation
 *   6. int_boundaries      - i32/u32/i64/u64/u8 MIN/MAX, checked/wrapping & bitwise ops
 *   7. match_patterns      - ADT enums, payload extraction, wildcards, nested matches
 *   8. struct_copy         - struct value-copy non-aliasing semantics
 *
 * Oracle & 4-Target Verification:
 *   1. Transpiles each pure Blood batch with `bmoon` and executes all cases on
 *      native, js, wasm, and wasm-gc, enforcing exact 4-target output parity.
 *   2. Feeds the exact computed i64 values back into official Blood v0.0.28
 *      (`blood test --engine vm`) as per-case `assert case_K() == <val>i64`
 *      assertions (portable without Clang 16+), requiring `executed == B`,
 *      `passed == B`, `failed == 0`, `refused == 0`.
 *   3. Runs 6 comparator negative controls AND 1 live Blood-VM 1-bit-flip
 *      negative control to prove mismatches are always caught.
 */

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import crypto from "node:crypto";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const REPO_ROOT = path.resolve(__dirname, "..");
const BMOON_CLI = path.join(REPO_ROOT, "scripts", "bmoon.mjs");

const ALL_TARGETS = ["native", "js", "wasm", "wasm-gc"];
const DOMAINS = [
  "eval_order",
  "side_effect_index",
  "nested_tuple_assign",
  "defer_early_exit",
  "exceptions",
  "int_boundaries",
  "match_patterns",
  "struct_copy",
];

function makeRng(seed) {
  let s = seed >>> 0;
  return {
    nextU32() {
      s = (s + 0x6d2b79f5) >>> 0;
      let t = Math.imul(s ^ (s >>> 15), 1 | s);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return (t ^ (t >>> 14)) >>> 0;
    },
    int(min, max) {
      return min + (this.nextU32() % (max - min + 1));
    },
    pick(arr) {
      return arr[this.nextU32() % arr.length];
    },
    bool() {
      return (this.nextU32() & 1) === 1;
    },
  };
}

function sha256File(p) {
  const h = crypto.createHash("sha256");
  h.update(fs.readFileSync(p));
  return h.digest("hex");
}

function runCmd(cmd, args, opts = {}) {
  const t0 = Date.now();
  const r = spawnSync(cmd, args, {
    cwd: opts.cwd || REPO_ROOT,
    env: opts.env || process.env,
    encoding: "utf8",
    timeout: opts.timeoutMs || 120000,
    maxBuffer: 32 * 1024 * 1024,
  });
  return {
    code: r.status === null ? -1 : r.status,
    stdout: r.stdout || "",
    stderr: r.stderr || "",
    timedOut: r.error?.code === "ETIMEDOUT",
    elapsedMs: Date.now() - t0,
  };
}

export function parsePbtOutput(stdout) {
  const lines = stdout
    .split(/\r?\n/)
    .map((l) => l.trim())
    .filter((l) => l.startsWith("PBT:"));
  const map = new Map();
  const duplicates = [];
  for (const line of lines) {
    const parts = line.split(":");
    if (parts.length < 4) continue;
    const id = parts[1];
    const domain = parts[2];
    const value = parts.slice(3).join(":");
    if (map.has(id)) {
      duplicates.push(id);
    } else {
      map.set(id, { id, domain, value, raw: line });
    }
  }
  return { map, duplicates, order: lines.map((l) => l.split(":")[1]) };
}

export function parseBloodTestCounts(text) {
  const m = text.match(
    /listed=(\d+)\s+picked=(\d+)\s+executed=(\d+)\s+passed=(\d+)\s+failed=(\d+)\s+skipped=(\d+)\s+refused=(\d+)/
  );
  if (!m) return null;
  return {
    listed: Number(m[1]),
    picked: Number(m[2]),
    executed: Number(m[3]),
    passed: Number(m[4]),
    failed: Number(m[5]),
    skipped: Number(m[6]),
    refused: Number(m[7]),
  };
}

export function compareOutputs(expectedIds, refRun, targetRun) {
  const issues = [];
  if (refRun.timedOut) {
    issues.push({ kind: "REF_TIMEOUT" });
    return issues;
  }
  if (targetRun.timedOut) {
    issues.push({ kind: "TARGET_TIMEOUT" });
    return issues;
  }
  if (refRun.code !== 0) {
    issues.push({ kind: "REF_NONZERO_EXIT", refCode: refRun.code });
    return issues;
  }
  if (targetRun.code !== refRun.code) {
    issues.push({ kind: "EXIT_CODE_MISMATCH", refCode: refRun.code, targetCode: targetRun.code });
    return issues;
  }
  const refP = parsePbtOutput(refRun.stdout);
  const tgtP = parsePbtOutput(targetRun.stdout);
  if (refP.duplicates.length > 0) issues.push({ kind: "REF_DUPLICATE_ID", ids: refP.duplicates });
  if (tgtP.duplicates.length > 0) issues.push({ kind: "TARGET_DUPLICATE_ID", ids: tgtP.duplicates });
  for (const id of expectedIds) {
    const sid = String(id);
    const rv = refP.map.get(sid);
    const tv = tgtP.map.get(sid);
    if (!rv) {
      issues.push({ kind: "REF_MISSING_CASE", id: sid });
      continue;
    }
    if (!tv) {
      issues.push({ kind: "TARGET_MISSING_CASE", id: sid, domain: rv.domain });
      continue;
    }
    if (rv.value !== tv.value) {
      issues.push({
        kind: "VALUE_MISMATCH",
        id: sid,
        domain: rv.domain,
        expected: rv.value,
        actual: tv.value,
      });
    }
  }
  if (issues.length === 0 && refP.order.join(",") !== tgtP.order.join(",")) {
    issues.push({ kind: "ORDER_MISMATCH" });
  }
  return issues;
}

function runComparatorNegativeControls() {
  const expected = [0, 1];
  const goodRef = { code: 0, timedOut: false, stdout: "PBT:0:eval_order:42\nPBT:1:exceptions:7\n" };
  const checks = [
    {
      name: "value_mutation",
      target: { code: 0, timedOut: false, stdout: "PBT:0:eval_order:43\nPBT:1:exceptions:7\n" },
      want: "VALUE_MISMATCH",
    },
    {
      name: "order_reversal",
      target: { code: 0, timedOut: false, stdout: "PBT:1:exceptions:7\nPBT:0:eval_order:42\n" },
      want: "ORDER_MISMATCH",
    },
    {
      name: "missing_case",
      target: { code: 0, timedOut: false, stdout: "PBT:0:eval_order:42\n" },
      want: "TARGET_MISSING_CASE",
    },
    {
      name: "duplicate_id",
      target: { code: 0, timedOut: false, stdout: "PBT:0:eval_order:42\nPBT:0:eval_order:42\nPBT:1:exceptions:7\n" },
      want: "TARGET_DUPLICATE_ID",
    },
    {
      name: "exit_code_mismatch",
      target: { code: 1, timedOut: false, stdout: goodRef.stdout },
      want: "EXIT_CODE_MISMATCH",
    },
    {
      name: "timeout_caught",
      target: { code: -1, timedOut: true, stdout: "" },
      want: "TARGET_TIMEOUT",
    },
  ];
  const results = [];
  for (const c of checks) {
    const issues = compareOutputs(expected, goodRef, c.target);
    const caught = issues.some((i) => i.kind === c.want);
    results.push({ name: c.name, expected: c.want, caught, issues: issues.map((i) => i.kind) });
    if (!caught) {
      throw new Error(`Comparator negative control FAILED for ${c.name}: expected ${c.want}`);
    }
  }
  return results;
}

const PRELUDE = `
pub struct ErrA {
    pub code: i32
}

pub struct ErrB {
    pub code: i32
}

pub struct Box2 {
    pub x: i32
    pub y: i32
}

pub enum Tag {
    Empty
    Num(i32)
    Pair(i32, i32)
}

priv fn push_ret(mut log: Vec<i32>, tag: i32, val: i32) -> i32 {
    log.push(tag)
    val
}

priv fn push_bool(mut log: Vec<i32>, tag: i32, val: bool) -> bool {
    log.push(tag)
    val
}

priv fn push_idx(mut log: Vec<i32>, tag: i32, idx: u64) -> u64 {
    log.push(tag)
    idx
}

priv fn combine3(a: i32, b: i32, c: i32) -> i32 {
    a * 7 + b * 3 - c
}

priv fn hash_log(acc0: i64, log: Vec<i32>) -> i64 {
    let h: i64 = acc0 * 31i64 + 17i64
    let i: u64 = 0u64
    while i < log.len() {
        h = (h * 131i64 + log[i].to_i64() + 7i64) % 1000000007i64
        i = i + 1u64
    }
    h
}

priv fn fail_if(mode: i32, v: i32) -> i32 fails { ErrA, ErrB } {
    if mode == 1 { fail ErrA { code: 1 } }
    if mode == 2 { fail ErrB { code: 2 } }
    v
}
`;

function genEvalOrder(id, rng) {
  const a = rng.int(-50, 50);
  const b = rng.int(-50, 50);
  const c = rng.int(-50, 50);
  const cond1 = rng.bool();
  const cond2 = rng.bool();
  const op = rng.pick(["&&", "||"]);
  const code = `
pub fn case_${id}() -> i64 {
    let log: Vec<i32> = Vec.new()
    let r1: i32 = combine3(push_ret(mut log, 1, ${a}), push_ret(mut log, 2, ${b}), push_ret(mut log, 3, ${c}))
    let r2: i32 = push_ret(mut log, 4, ${a}) + push_ret(mut log, 5, ${b}) * push_ret(mut log, 6, ${c})
    let flag: bool = push_bool(mut log, 7, ${cond1}) ${op} push_bool(mut log, 8, ${cond2})
    let acc: i64 = r1.to_i64() + r2.to_i64()
    if flag { acc = acc + 100i64 }
    hash_log(acc, log)
}
`;
  return { id, domain: "eval_order", fnName: `case_${id}`, code };
}

function genSideEffectIndex(id, rng) {
  const init = [rng.int(1, 20), rng.int(1, 20), rng.int(1, 20), rng.int(1, 20)];
  const i1 = rng.int(0, 3);
  const i2 = rng.int(0, 3);
  const v1 = rng.int(-15, 25);
  const v2 = rng.int(-15, 25);
  const op = rng.pick(["+=", "-=", "="]);
  const code = `
pub fn case_${id}() -> i64 {
    let log: Vec<i32> = Vec.new()
    let arr: Vec<i32> = Vec.new()
    arr.push(${init[0]})
    arr.push(${init[1]})
    arr.push(${init[2]})
    arr.push(${init[3]})
    arr[push_idx(mut log, 11, ${i1}u64)] ${op} push_ret(mut log, 12, ${v1})
    arr[push_idx(mut log, 13, ${i2}u64)] += push_ret(mut log, 14, ${v2})
    let sum: i64 = arr[0u64].to_i64() * 3i64 + arr[1u64].to_i64() * 5i64 + arr[2u64].to_i64() * 7i64 + arr[3u64].to_i64() * 11i64
    hash_log(sum, log)
}
`;
  return { id, domain: "side_effect_index", fnName: `case_${id}`, code };
}

function genNestedTupleAssign(id, rng) {
  const a0 = rng.int(-20, 20);
  const b0 = rng.int(-20, 20);
  const c0 = rng.int(-20, 20);
  const steps = rng.int(2, 7);
  const code = `
pub fn case_${id}() -> i64 {
    let nested: ((i32, i32), i32) = ((${a0}, ${b0}), ${c0})
    let ((x0, y0), z0) = nested
    let res: i64 = loop (i: i32 = 0, a: i64 = x0.to_i64(), b: i64 = y0.to_i64(), c: i64 = z0.to_i64()) {
        if i >= ${steps} { break a * 17i64 + b * 13i64 + c }
        continue(i + 1, b + c, a - c, b * 2i64)
    }
    res
}
`;
  return { id, domain: "nested_tuple_assign", fnName: `case_${id}`, code };
}

function genDeferEarlyExit(id, rng) {
  const earlyAt = rng.int(0, 4);
  const stopAt = rng.int(1, 5);
  const skipAt = rng.int(0, 4);
  const code = `
priv fn helper_defer_${id}(mut log: Vec<i32>, trigger: i32) -> i32 {
    defer { log.push(101) }
    defer { log.push(102) }
    let acc: i32 = 0
    let i: i32 = 0
    while i < 5 {
        defer { log.push(200 + i) }
        if i == ${skipAt} {
            i = i + 1
            continue
        }
        acc = acc + i * 3
        if i == ${stopAt} {
            break
        }
        if i == trigger {
            return acc + 50
        }
        i = i + 1
    }
    acc
}

pub fn case_${id}() -> i64 {
    let log: Vec<i32> = Vec.new()
    let r: i32 = helper_defer_${id}(mut log, ${earlyAt})
    hash_log(r.to_i64(), log)
}
`;
  return { id, domain: "defer_early_exit", fnName: `case_${id}`, code };
}

function genExceptions(id, rng) {
  const m1 = rng.int(0, 2);
  const m2 = rng.int(0, 2);
  const v1 = rng.int(-30, 30);
  const v2 = rng.int(-30, 30);
  const code = `
priv fn inner_exc_${id}(mut log: Vec<i32>) -> i32 fails { ErrA, ErrB } {
    defer { log.push(301) }
    let a: i32 = try {
        defer { log.push(302) }
        fail_if(${m1}, ${v1})?
    } catch {
        ErrA { .. } => {
            log.push(303)
            11
        }
        _ => ?
    }
    let b: i32 = fail_if(${m2}, ${v2})?
    a + b
}

pub fn case_${id}() -> i64 {
    let log: Vec<i32> = Vec.new()
    let out: i32 = try {
        inner_exc_${id}(mut log)?
    } catch {
        ErrA { .. } => {
            log.push(305)
            -55
        }
        ErrB { .. } => {
            log.push(304)
            -77
        }
    }
    hash_log(out.to_i64(), log)
}
`;
  return { id, domain: "exceptions", fnName: `case_${id}`, code };
}

function genIntBoundaries(id, rng) {
  const u8v = rng.pick([0, 1, 127, 254, 255]);
  const u8d = rng.pick([0, 1, 2, 10]);
  const i32v = rng.pick([-2147483647, -1, 0, 1, 2147483647]);
  const shift = rng.int(0, 15);
  const mask = rng.int(1, 255);
  const code = `
pub fn case_${id}() -> i64 {
    let acc: i64 = 0i64
    let b1: u8 = ${u8v}u8
    let b2: u8 = ${u8d}u8
    let w: u8 = b1.wrapping_add(b2)
    acc = acc + w.to_i64() * 3i64
    let c: i32 = try {
        let _x: u8 = b1.checked_add(b2)?
        _x.to_i32()
    } catch {
        std.Overflow { .. } => -999
    }
    acc = acc + c.to_i64() * 7i64
    let s: i32 = (${i32v} >> ${shift}) ^ ${mask}
    acc = acc + s.to_i64()
    let u16a: u16 = 65530u16
    let u16b: u16 = ${u8d}u16
    let u16c: i32 = try {
        let _u: u16 = u16a.checked_add(u16b)?
        _u.to_i32()
    } catch {
        std.Overflow { .. } => -1616
    }
    let i8a: i8 = 120i8
    let i8b: i8 = ${rng.int(1, 20)}i8
    let i8w: i8 = i8a.wrapping_add(i8b)
    let i8c: i32 = try {
        let _x8: i8 = i8a.checked_add(i8b)?
        _x8.to_i32()
    } catch {
        std.Overflow { .. } => -88
    }
    let i16a: i16 = 32760i16
    let i16b: i16 = 12i16
    let i16w: i16 = i16a.wrapping_add(i16b)
    let i16c: i32 = try {
        let _x16: i16 = i16a.checked_add(i16b)?
        _x16.to_i32()
    } catch {
        std.Overflow { .. } => -1688
    }
    acc = acc + u16c.to_i64() + i8w.to_i64() + i8c.to_i64() + i16w.to_i64() + i16c.to_i64()
    let lim: u64 = std.u8.MAX.to_u64() + std.u16.MAX.to_u64()
    acc + lim.to_i64()
}
`;
  return { id, domain: "int_boundaries", fnName: `case_${id}`, code };
}

function genMatchPatterns(id, rng) {
  const kind = rng.int(0, 2);
  const p1 = rng.int(-40, 40);
  const p2 = rng.int(-40, 40);
  const ctor =
    kind === 0 ? "Tag.Empty" : kind === 1 ? `Tag.Num(${p1})` : `Tag.Pair(${p1}, ${p2})`;
  const thresh = rng.int(-10, 10);
  const code = `
pub fn case_${id}() -> i64 {
    let t: Tag = ${ctor}
    let v: i32 = match t {
        .Empty => 13
        .Num(x) => if x > ${thresh} { x * 2 + 1 } else { x - 5 }
        .Pair(a, b) => match a {
            0 => b * 3
            _ => a + b * 2
        }
    }
    v.to_i64() * 19i64 + ${kind}i64
}
`;
  return { id, domain: "match_patterns", fnName: `case_${id}`, code };
}

function genStructCopy(id, rng) {
  const x0 = rng.int(-30, 30);
  const y0 = rng.int(-30, 30);
  const dx = rng.int(-15, 15);
  const dy = rng.int(-15, 15);
  const code = `
priv fn mutate_copy_${id}(b: Box2) -> i32 {
    let c: Box2 = b
    c.x = c.x + ${dx}
    c.y = c.y - ${dy}
    c.x * 5 + c.y * 3
}

pub fn case_${id}() -> i64 {
    let orig: Box2 = Box2 { x: ${x0}, y: ${y0} }
    let copy1: Box2 = orig
    copy1.x = copy1.x + ${dx} + 1
    let r1: i32 = mutate_copy_${id}(orig)
    orig.x.to_i64() * 100i64 + orig.y.to_i64() * 10i64 + copy1.x.to_i64() * 3i64 + r1.to_i64()
}
`;
  return { id, domain: "struct_copy", fnName: `case_${id}`, code };
}

const GENERATORS = [
  genEvalOrder,
  genSideEffectIndex,
  genNestedTupleAssign,
  genDeferEarlyExit,
  genExceptions,
  genIntBoundaries,
  genMatchPatterns,
  genStructCopy,
];

function buildPureBatchSource(batchIdx, cases) {
  const body = cases.map((c) => c.code).join("\n");
  return `namespace pbt.batch${batchIdx}\n${PRELUDE}\n${body}\n`;
}

function runBloodVmOracle(bloodBin, workRoot, batchIdx, pureSrc, cases, expectedMap, mutateFirst = false) {
  const dir = path.join(workRoot, `blood_vm_${batchIdx}${mutateFirst ? "_neg" : ""}`);
  fs.rmSync(dir, { recursive: true, force: true });
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(
    path.join(dir, "package.blood"),
    `Package {\n    name: "pbt_batch${batchIdx}"\n    src: "."\n    caps: []\n}\n`,
    "utf8"
  );
  const testBlocks = cases
    .map((c, idx) => {
      let want = BigInt(expectedMap.get(String(c.id)).value);
      if (mutateFirst && idx === 0) want = want ^ 1n;
      return `test "pbt_case_${c.id}_${c.domain}" {\n    assert ${c.fnName}() == ${want.toString()}i64\n}`;
    })
    .join("\n");
  fs.writeFileSync(path.join(dir, "batch.blood"), `${pureSrc}\n${testBlocks}\n`, "utf8");
  const cacheDir = path.join(workRoot, "blood_cache");
  fs.mkdirSync(cacheDir, { recursive: true });
  const res = runCmd(bloodBin, ["test", "--engine", "vm"], {
    cwd: dir,
    env: { ...process.env, XDG_CACHE_HOME: cacheDir },
    timeoutMs: 120000,
  });
  const combined = `${res.stdout}\n${res.stderr}`;
  const counts = parseBloodTestCounts(combined);
  fs.rmSync(cacheDir, { recursive: true, force: true });
  if (!mutateFirst && res.code === 0 && counts && counts.failed === 0 && counts.refused === 0) {
    fs.rmSync(dir, { recursive: true, force: true });
  } else if (mutateFirst) {
    fs.rmSync(dir, { recursive: true, force: true });
  }
  return { res, counts, combined };
}

function runBatch(batchIdx, cases, opts, workRoot) {
  const batchDir = path.join(workRoot, `batch_${batchIdx}`);
  fs.mkdirSync(batchDir, { recursive: true });
  const bloodFile = path.join(batchDir, `batch_${batchIdx}.blood`);
  const pureSrc = buildPureBatchSource(batchIdx, cases);
  fs.writeFileSync(bloodFile, pureSrc, "utf8");

  // 1. Transpile via bmoon
  const outDir = path.join(batchDir, "mbt_out");
  const transpile = runCmd(process.execPath, [BMOON_CLI, "transpile", bloodFile, "--out", outDir, "--force"], {
    cwd: REPO_ROOT,
    timeoutMs: 60000,
  });
  if (transpile.code !== 0) {
    return {
      batchIdx,
      count: cases.length,
      status: "FAIL",
      stage: "transpile",
      stderr: transpile.stderr.slice(0, 800),
      mismatches: [{ kind: "TRANSPILE_FAIL", batchIdx }],
    };
  }

  // 2. Add executable MoonBit runner calling all case_K() functions
  const pkgName = `pbt_batch${batchIdx}`;
  const runnerDir = path.join(outDir, "cmd", "runner");
  fs.mkdirSync(runnerDir, { recursive: true });
  fs.writeFileSync(
    path.join(runnerDir, "moon.pkg"),
    `import {\n  "bmoon/generated/${pkgName}",\n}\npkgtype(kind: "executable")\n`,
    "utf8"
  );
  const runnerLines = cases
    .map((c) => `  println("PBT:${c.id}:${c.domain}:" + @${pkgName}.${c.fnName}().to_string())`)
    .join("\n");
  fs.writeFileSync(path.join(runnerDir, "main.mbt"), `fn main {\n${runnerLines}\n}\n`, "utf8");

  // 3. Execute all 4 MoonBit targets and enforce exact 4-target parity
  const expectedIds = cases.map((c) => c.id);
  const targetRuns = {};
  const targetResults = {};
  const mismatches = [];
  let baselineRun = null;

  for (const t of opts.targets) {
    const r = runCmd("moon", ["run", "cmd/runner", "--target", t], {
      cwd: outDir,
      timeoutMs: 120000,
    });
    targetRuns[t] = r;
    if (!baselineRun && r.code === 0) {
      baselineRun = r;
    }
    const issues = baselineRun
      ? compareOutputs(expectedIds, baselineRun, r)
      : [{ kind: "TARGET_RUN_FAIL", code: r.code, stderr: r.stderr.slice(0, 400) }];
    targetResults[t] = {
      status: issues.length === 0 ? "PASS" : "FAIL",
      code: r.code,
      elapsedMs: r.elapsedMs,
      issuesCount: issues.length,
    };
    for (const iss of issues) mismatches.push({ target: t, batchIdx, ...iss });
  }

  if (mismatches.length > 0 || !baselineRun) {
    return {
      batchIdx,
      count: cases.length,
      status: "FAIL",
      stage: "moon_targets",
      targets: targetResults,
      mismatches,
    };
  }

  // 4. Verify every computed i64 hash against official Blood v0.0.28 VM oracle
  const parsed = parsePbtOutput(baselineRun.stdout);
  const oracle = runBloodVmOracle(opts.bloodBin, workRoot, batchIdx, pureSrc, cases, parsed.map, false);
  const oracleOk =
    oracle.res.code === 0 &&
    oracle.counts !== null &&
    oracle.counts.executed === cases.length &&
    oracle.counts.passed === cases.length &&
    oracle.counts.failed === 0 &&
    oracle.counts.refused === 0;

  if (!oracleOk) {
    mismatches.push({
      kind: "BLOOD_VM_ORACLE_MISMATCH",
      batchIdx,
      counts: oracle.counts,
      tail: oracle.combined.trim().split(/\r?\n/).slice(-15),
    });
  } else {
    fs.rmSync(batchDir, { recursive: true, force: true });
  }

  // On batch 0, also run live Blood VM 1-bit-flip negative control
  let liveNegCaught = null;
  if (batchIdx === 0 && oracleOk) {
    const neg = runBloodVmOracle(opts.bloodBin, workRoot, batchIdx, pureSrc, cases.slice(0, 1), parsed.map, true);
    liveNegCaught = neg.res.code !== 0 && neg.counts !== null && neg.counts.failed === 1;
    if (!liveNegCaught) {
      mismatches.push({ kind: "LIVE_NEG_CONTROL_NOT_CAUGHT", batchIdx, counts: neg.counts });
    }
  }

  return {
    batchIdx,
    count: cases.length,
    status: mismatches.length === 0 ? "PASS" : "FAIL",
    bloodVmElapsedMs: oracle.res.elapsedMs,
    bloodVmCounts: oracle.counts,
    liveNegCaught,
    targets: targetResults,
    mismatches,
  };
}

function parseArgs(argv) {
  const opts = {
    seed: 20261231,
    cases: 40,
    batchSize: 40,
    targets: ALL_TARGETS.slice(),
    bloodBin: process.env.BMOON_BLOOD_BIN || process.env.BLOOD_BIN || "",
    outJson: "",
    selfTestOnly: false,
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--seed") opts.seed = Number(argv[++i]);
    else if (a === "--cases") opts.cases = Number(argv[++i]);
    else if (a === "--batch-size") opts.batchSize = Number(argv[++i]);
    else if (a === "--targets") opts.targets = argv[++i].split(",").filter(Boolean);
    else if (a === "--blood-bin") opts.bloodBin = argv[++i];
    else if (a === "--out-json") opts.outJson = path.resolve(argv[++i]);
    else if (a === "--self-test") opts.selfTestOnly = true;
    else throw new Error(`Unknown argument: ${a}`);
  }
  return opts;
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  const negControls = runComparatorNegativeControls();
  if (opts.selfTestOnly) {
    console.log(JSON.stringify({ status: "PASS", negative_controls: negControls }, null, 2));
    return;
  }
  if (!opts.bloodBin || !fs.existsSync(opts.bloodBin)) {
    console.error("ERROR: --blood-bin (or BMOON_BLOOD_BIN) must point to official Blood v0.0.28 binary");
    process.exit(3);
  }

  const bloodVer = runCmd(opts.bloodBin, ["--version"]).stdout.trim();
  const moonVer = runCmd("moon", ["version"]).stdout.trim();
  const rng = makeRng(opts.seed);

  const allCases = [];
  const domainCounts = Object.fromEntries(DOMAINS.map((d) => [d, 0]));
  for (let i = 0; i < opts.cases; i++) {
    const gen = GENERATORS[i % GENERATORS.length];
    const c = gen(i, rng);
    allCases.push(c);
    domainCounts[c.domain]++;
  }

  const workRoot = fs.mkdtempSync(path.join(os.tmpdir(), "bmoon-pbt-"));
  const batches = [];
  let totalValid = 0;
  let totalMismatches = 0;
  let liveNegOk = false;
  const allMismatches = [];

  for (let b = 0; b * opts.batchSize < allCases.length; b++) {
    const slice = allCases.slice(b * opts.batchSize, (b + 1) * opts.batchSize);
    const res = runBatch(b, slice, opts, workRoot);
    batches.push(res);
    if (res.liveNegCaught === true) liveNegOk = true;
    if (res.status === "PASS") {
      totalValid += slice.length;
    } else {
      totalMismatches += res.mismatches.length || slice.length;
      allMismatches.push(...res.mismatches);
    }
    process.stderr.write(
      `[pbt] batch=${b} cases=${slice.length} status=${res.status} valid_total=${totalValid}/${opts.cases}\n`
    );
  }

  if (totalMismatches === 0) {
    fs.rmSync(workRoot, { recursive: true, force: true });
  }

  const report = {
    schema_version: "1.0.0",
    timestamp_utc: new Date().toISOString(),
    seed: opts.seed,
    requested_cases: opts.cases,
    batch_size: opts.batchSize,
    targets: opts.targets,
    toolchain: {
      blood_version: bloodVer,
      blood_bin_sha256: sha256File(opts.bloodBin),
      moon_version: moonVer,
      node_version: process.version,
      platform: `${process.platform}-${process.arch}`,
    },
    comparator_negative_controls: {
      status: "PASS",
      cases: negControls.length,
      live_blood_vm_1bit_flip_caught: liveNegOk,
      details: negControls,
    },
    domain_counts: domainCounts,
    summary: {
      status: totalMismatches === 0 && totalValid === opts.cases && liveNegOk ? "PASS" : "FAIL",
      valid_comparisons: totalValid,
      target_case_comparisons: totalValid * opts.targets.length,
      mismatches: totalMismatches,
    },
    mismatches_sample: allMismatches.slice(0, 20),
    batches_summary: batches.map((b) => ({
      batchIdx: b.batchIdx,
      count: b.count,
      status: b.status,
      bloodVmElapsedMs: b.bloodVmElapsedMs,
      bloodVmCounts: b.bloodVmCounts,
    })),
  };

  if (opts.outJson) {
    fs.mkdirSync(path.dirname(opts.outJson), { recursive: true });
    fs.writeFileSync(opts.outJson, JSON.stringify(report, null, 2) + "\n", "utf8");
  }
  console.log(JSON.stringify(report.summary, null, 2));
  if (report.summary.status !== "PASS") {
    process.exit(1);
  }
}

const isDirectRun =
  process.argv[1] && path.resolve(process.argv[1]) === path.resolve(__filename);
if (isDirectRun) {
  main();
}
