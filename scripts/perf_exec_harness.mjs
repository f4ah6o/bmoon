#!/usr/bin/env node
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import {
  captureEnvironment,
  computeStats,
  hasUsrBinTime,
  runTimedCommand,
  validateRunResult,
} from './perf_lib.mjs';

function runAbbaObjects(fnA, fnB, { warmup = 1, blocks = 2 } = {}) {
  for (let w = 0; w < warmup; w++) {
    fnA();
    fnB();
  }
  const samplesA = [];
  const samplesB = [];
  const order = [];
  for (let b = 0; b < blocks; b++) {
    for (const side of ['A', 'B', 'B', 'A']) {
      order.push(side);
      if (side === 'A') samplesA.push(fnA());
      else samplesB.push(fnB());
    }
  }
  return { order, samplesA, samplesB };
}

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');

const WORKLOADS = [
  {
    id: 0,
    name: 'int_agg',
    category: 'integer_aggregation',
    smoke: { p1: 400000, p2: 0 },
    full: { p1: 4000000, p2: 0 },
    boundary: { p1: 1, p2: 0 },
  },
  {
    id: 1,
    name: 'array_scan',
    category: 'array_scan_update',
    smoke: { p1: 2048, p2: 20 },
    full: { p1: 8192, p2: 120 },
    boundary: { p1: 1, p2: 1 },
  },
  {
    id: 2,
    name: 'branch_call',
    category: 'branch_function_call',
    smoke: { p1: 300000, p2: 0 },
    full: { p1: 3000000, p2: 0 },
    boundary: { p1: 1, p2: 0 },
  },
  {
    id: 3,
    name: 'struct_enum',
    category: 'struct_enum_dispatch',
    smoke: { p1: 250000, p2: 0 },
    full: { p1: 2500000, p2: 0 },
    boundary: { p1: 1, p2: 0 },
  },
  {
    id: 4,
    name: 'high_alloc',
    category: 'high_allocation',
    smoke: { p1: 80, p2: 256 },
    full: { p1: 800, p2: 512 },
    boundary: { p1: 1, p2: 1 },
  },
  {
    id: 5,
    name: 'string_proc',
    category: 'string_processing',
    smoke: { p1: 2000, p2: 0 },
    full: { p1: 30000, p2: 0 },
    boundary: { p1: 1, p2: 0 },
  },
];

const ENV_STUB_C = `#include <stdint.h>
#include <stdlib.h>

uint64_t bmoon_exec_env_u64(int32_t which) {
  const char *name = NULL;
  if (which == 0) name = "BMOON_EXEC_WID";
  else if (which == 1) name = "BMOON_EXEC_SEED";
  else if (which == 2) name = "BMOON_EXEC_P1";
  else if (which == 3) name = "BMOON_EXEC_P2";
  if (name == NULL) return 0ULL;
  const char *val = getenv(name);
  if (val == NULL || val[0] == '\\0') return 0ULL;
  return (uint64_t)strtoull(val, NULL, 10);
}
`;

const DRIVER_MAIN_MBT = `///|
extern "C" fn bmoon_exec_env_u64(which : Int) -> UInt64 = "bmoon_exec_env_u64"

///|
fn main {
  let wid = bmoon_exec_env_u64(0)
  let seed = bmoon_exec_env_u64(1)
  let p1 = bmoon_exec_env_u64(2)
  let p2 = bmoon_exec_env_u64(3)
  let ans : UInt64 = if wid == 0UL {
    @workloads.run_int_agg(seed, p1)
  } else if wid == 1UL {
    @workloads.run_array_scan(seed, p1, p2)
  } else if wid == 2UL {
    @workloads.run_branch_call(seed, p1)
  } else if wid == 3UL {
    @workloads.run_struct_enum(seed, p1)
  } else if wid == 4UL {
    @workloads.run_high_alloc(seed, p1, p2)
  } else if wid == 5UL {
    @workloads.run_string_proc(seed, p1)
  } else {
    abort("unknown workload id")
  }
  println("RESULT wid=" + wid.to_string() + " seed=" + seed.to_string() + " answer=" + ans.to_string())
}
`;

function parseArgs(argv) {
  const mode = argv[2] || 'smoke';
  const opts = { mode, outDir: path.join(os.tmpdir(), 'bmoon-perf-exec-out') };
  for (let i = 3; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--out') opts.outDir = path.resolve(argv[++i]);
    else throw new Error(`Unknown option: ${a}`);
  }
  return opts;
}

function sha256File(p) {
  return crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex');
}

function findFileRecursive(root, predicate) {
  const entries = fs.readdirSync(root, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name));
  for (const e of entries) {
    const full = path.join(root, e.name);
    if (e.isDirectory()) {
      const hit = findFileRecursive(full, predicate);
      if (hit) return hit;
    } else if (e.isFile() && predicate(full, e.name)) {
      return full;
    }
  }
  return null;
}

function detectOfficialBloodCompiler() {
  const candidates = [];
  if (process.env.BLOOD_NATIVE_BIN) candidates.push(process.env.BLOOD_NATIVE_BIN);
  if (process.env.BLOOD_BIN) candidates.push(process.env.BLOOD_BIN);
  candidates.push('blood', 'bloodc');
  for (const c of candidates) {
    const res = spawnSync(c, ['--version'], { encoding: 'utf8' });
    if (res.status === 0) {
      const helpRes = spawnSync(c, ['--help'], { encoding: 'utf8' });
      const buildHelpRes = spawnSync(c, ['build', '--help'], { encoding: 'utf8' });
      return {
        status: 'AVAILABLE',
        bin: c,
        version: (res.stdout || res.stderr || '').trim().split('\n')[0],
        help_excerpt: ((helpRes.stdout || '') + (helpRes.stderr || '')).trim().slice(0, 1200),
        build_help_status: buildHelpRes.status,
        build_help_excerpt: ((buildHelpRes.stdout || '') + (buildHelpRes.stderr || '')).trim().slice(0, 1200),
      };
    }
  }
  return {
    status: 'BLOCKED',
    reason:
      'Official Blood native compiler (`blood` / `bloodc` or `BLOOD_NATIVE_BIN`) is not installed on this runner; interpreter is never substituted for native A.',
    repro_command:
      'BLOOD_NATIVE_BIN=/path/to/blood node scripts/perf_exec_harness.mjs full --out /tmp/perf-exec-out',
  };
}

function tryBuildOfficialBloodNative(bloodInfo, bloodSrc, workDir, isFull) {
  if (bloodInfo.status !== 'AVAILABLE') {
    return { status: 'BLOCKED', reason: bloodInfo.reason, bins: {} };
  }
  const wsA = path.join(workDir, 'ws_a_official');
  fs.mkdirSync(wsA, { recursive: true });
  const bloodText = fs.readFileSync(bloodSrc, 'utf8');
  // Put package.blood (Blood v0.0.28 manifest format verified in tests/fixtures/phase6/eval_order/package.blood)
  fs.writeFileSync(path.join(wsA, 'package.blood'), 'Package {\n    name: "perf_exec_a"\n    version: "0.1.0"\n}\n');
  const bEnv = {
    ...process.env,
    XDG_CACHE_HOME: path.join(workDir, 'blood_cache'),
    HOME: path.join(workDir, 'blood_home'),
  };
  fs.mkdirSync(bEnv.XDG_CACHE_HOME, { recursive: true });
  fs.mkdirSync(bEnv.HOME, { recursive: true });

  const wlCalls = {
    int_agg: (s, p1) => `run_int_agg(${s}u64, ${p1}u64)`,
    array_scan: (s, p1, p2) => `run_array_scan(${s}u64, ${p1}u64, ${p2}u64)`,
    branch_call: (s, p1) => `run_branch_call(${s}u64, ${p1}u64)`,
    struct_enum: (s, p1) => `run_struct_enum(${s}u64, ${p1}u64)`,
    high_alloc: (s, p1, p2) => `run_high_alloc(${s}u64, ${p1}u64, ${p2}u64)`,
    string_proc: (s, p1) => `run_string_proc(${s}u64, ${p1}u64)`,
  };

  // Strip `namespace perf.exec` and migrate removed `let mut` syntax to `let` in the temp Blood v0.0.28 copy only.
  // Each workload is placed in its own isolated package directory so Blood v0.0.28 does not compile siblings together.
  const bodyNoNs = bloodText
    .replace(/^namespace\s+[^\n]+\n+/m, '')
    .replace(/\blet\s+mut\s+/g, 'let ');
  const bins = {};
  const attempts = [];
  for (const wl of WORKLOADS) {
    const cfg = isFull ? wl.full : wl.smoke;
    const callExpr = wlCalls[wl.name](42, cfg.p1, cfg.p2);
    const wlDir = path.join(wsA, wl.name);
    fs.mkdirSync(wlDir, { recursive: true });
    fs.writeFileSync(
      path.join(wlDir, 'package.blood'),
      `Package {\n    name: "perf_exec_a_${wl.name}"\n    version: "0.1.0"\n}\n`,
    );
    const outBin = path.join(wlDir, `a_${wl.name}`);
    const entryPath = path.join(wlDir, `main.blood`);
    const entrySrc = `${bodyNoNs}\nfn main() needs { std.sys.Stdio } {\n    let ans: u64 = ${callExpr}\n    try {\n        let _ = std.sys.Stdio.write_out("RESULT wid=${wl.id} seed=42 answer=$ans\\n")?\n    } catch {\n        _ => ()\n    }\n}\n`;
    fs.writeFileSync(entryPath, entrySrc);
    const args = ['build', '--release', '-o', outBin, entryPath];
    const r = spawnSync(bloodInfo.bin, args, { cwd: wlDir, env: bEnv, encoding: 'utf8', timeout: 60000 });
    attempts.push({
      workload: wl.name,
      cmd: `${bloodInfo.bin} ${args.join(' ')}`,
      exit_code: r.status,
      stdout: (r.stdout || '').trim().slice(0, 400),
      stderr: (r.stderr || '').trim().slice(0, 400),
    });
    if (r.status === 0 && fs.existsSync(outBin)) {
      bins[wl.name] = { path: outBin, bytes: fs.statSync(outBin).size };
    }
  }

  const builtCount = Object.keys(bins).length;
  if (builtCount > 0) {
    return {
      status: builtCount === WORKLOADS.length ? 'BUILT' : 'PARTIAL',
      version: bloodInfo.version,
      built_count: builtCount,
      total_workloads: WORKLOADS.length,
      build_cmd_template: `${bloodInfo.bin} build --release -o <out> <entry.blood>`,
      bins,
      attempts,
    };
  }
  return {
    status: 'BLOCKED',
    reason:
      'Official Blood v0.0.28 binary is present and supports `blood build --release`, but native AOT compilation failed for all workloads (interpreter/VM is never substituted for native A).',
    version: bloodInfo.version,
    bins: {},
    attempts,
  };
}

function parseAnswer(stdout) {
  const m = /RESULT wid=\d+ seed=\d+ answer=(\d+)/.exec(stdout || '');
  return m ? m[1] : null;
}

function inspectGeneratedCode(mbtPath) {
  const code = fs.readFileSync(mbtPath, 'utf8');
  const count = (re) => (code.match(re) || []).length;
  return {
    path: mbtPath,
    sha256: sha256File(mbtPath),
    bytes: Buffer.byteLength(code, 'utf8'),
    lines: code.split('\n').length,
    bmoon_copy_calls: count(/\._bmoon_copy\(\)/g),
    runtime_calls: count(/@runtime\./g),
    to_int_casts: count(/\.to_int\(\)/g),
    mut_struct_fields: count(/^\s+mut\s+[a-zA-Z0-9_]+\s*:/gm),
  };
}

function runSingleExec(binPath, wid, seed, p1, p2) {
  const env = {
    ...process.env,
    BMOON_EXEC_WID: String(wid),
    BMOON_EXEC_SEED: String(seed),
    BMOON_EXEC_P1: String(p1),
    BMOON_EXEC_P2: String(p2),
  };
  const r = runTimedCommand(binPath, [], { env });
  return {
    ...r,
    answer: parseAnswer(r.stdout),
  };
}

function main() {
  const opts = parseArgs(process.argv);
  const isFull = opts.mode === 'full';
  fs.mkdirSync(opts.outDir, { recursive: true });
  const envInfo = captureEnvironment(REPO_ROOT);
  const bloodNative = detectOfficialBloodCompiler();

  const bloodSrc = path.join(REPO_ROOT, 'bench', 'perf', 'exec', 'blood', 'workloads.blood');
  const handSrc = path.join(REPO_ROOT, 'bench', 'perf', 'exec', 'handwritten', 'workloads.mbt');
  const inputHashes = {
    blood_workloads_sha256: sha256File(bloodSrc),
    handwritten_workloads_sha256: sha256File(handSrc),
  };

  const workDir = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-exec-ws-'));
  const bloodNativeBuild = tryBuildOfficialBloodNative(bloodNative, bloodSrc, workDir, isFull);
  const wsB = path.join(workDir, 'ws_b');
  const wsC = path.join(workDir, 'ws_c');

  try {
    // 1. Transpile unmodified Blood (B) via bmoon CLI (--compat generic)
    const transpileRes = runTimedCommand(
      process.execPath,
      [
        path.join(REPO_ROOT, 'scripts', 'bmoon.mjs'),
        'transpile',
        path.dirname(bloodSrc),
        '-o',
        wsB,
        '--module',
        'perf/exec_b',
        '--compat',
        'generic',
        '--force',
        '--json',
      ],
      { cwd: REPO_ROOT },
    );
    if (transpileRes.exit_code !== 0) {
      throw new Error(`bmoon transpile failed: ${transpileRes.stdout}\n${transpileRes.stderr}`);
    }

    // Locate emitted workloads package directory inside wsB
    const emittedMbt = findFileRecursive(
      wsB,
      (full, name) => name.endsWith('.mbt') && !name.endsWith('_test.mbt') && !full.includes('_build'),
    );
    if (!emittedMbt) {
      throw new Error(`No emitted .mbt file found in ${wsB}`);
    }
    const emittedPkgRel = path.relative(wsB, path.dirname(emittedMbt)).split(path.sep).join('/');
    const codegenAudit = inspectGeneratedCode(emittedMbt);

    // Add identical native driver to wsB
    const cmdB = path.join(wsB, 'cmd');
    fs.mkdirSync(cmdB, { recursive: true });
    fs.writeFileSync(
      path.join(cmdB, 'moon.pkg'),
      `import {\n  "perf/exec_b/${emittedPkgRel}" @workloads,\n}\n\npkgtype(kind: "executable")\n\nsupported_targets = "native"\n\noptions(\n  "native-stub": [ "env_stub.c" ],\n)\n`,
    );
    fs.writeFileSync(path.join(cmdB, 'env_stub.c'), ENV_STUB_C);
    fs.writeFileSync(path.join(cmdB, 'main.mbt'), DRIVER_MAIN_MBT);

    // 2. Assemble hand-written MoonBit workspace (C)
    fs.mkdirSync(path.join(wsC, 'workloads'), { recursive: true });
    fs.mkdirSync(path.join(wsC, 'cmd'), { recursive: true });
    fs.writeFileSync(
      path.join(wsC, 'moon.mod'),
      'name = "perf/exec_c"\n\nversion = "0.1.0"\n',
    );
    fs.writeFileSync(path.join(wsC, 'workloads', 'moon.pkg'), '// Hand-written MoonBit benchmark workloads\n');
    fs.copyFileSync(handSrc, path.join(wsC, 'workloads', 'workloads.mbt'));
    fs.writeFileSync(
      path.join(wsC, 'cmd', 'moon.pkg'),
      `import {\n  "perf/exec_c/workloads" @workloads,\n}\n\npkgtype(kind: "executable")\n\nsupported_targets = "native"\n\noptions(\n  "native-stub": [ "env_stub.c" ],\n)\n`,
    );
    fs.writeFileSync(path.join(wsC, 'cmd', 'env_stub.c'), ENV_STUB_C);
    fs.writeFileSync(path.join(wsC, 'cmd', 'main.mbt'), DRIVER_MAIN_MBT);

    // 3. Build both B and C with identical native --release flags
    const buildB = runTimedCommand('moon', ['build', '--target', 'native', '--release'], { cwd: wsB });
    if (buildB.exit_code !== 0) {
      throw new Error(`ws_b native release build failed:\n${buildB.stdout}\n${buildB.stderr}`);
    }
    const buildC = runTimedCommand('moon', ['build', '--target', 'native', '--release'], { cwd: wsC });
    if (buildC.exit_code !== 0) {
      throw new Error(`ws_c native release build failed:\n${buildC.stdout}\n${buildC.stderr}`);
    }

    const binB = findFileRecursive(path.join(wsB, '_build', 'native', 'release'), (_f, n) => n === 'cmd.exe');
    const binC = findFileRecursive(path.join(wsC, '_build', 'native', 'release'), (_f, n) => n === 'cmd.exe');
    if (!binB || !binC) {
      throw new Error(`Could not locate native binaries: binB=${binB} binC=${binC}`);
    }
    const binSizeB = fs.statSync(binB).size;
    const binSizeC = fs.statSync(binC).size;

    // 4. Correctness, multi-seed, boundary & input-sensitivity checks + ABBA timing
    const warmup = isFull ? 3 : 1;
    const abbaBlocks = isFull ? 10 : 2; // 10 blocks => 20 B + 20 C samples
    const results = {};
    const failures = [];

    for (const wl of WORKLOADS) {
      const cfg = isFull ? wl.full : wl.smoke;
      const checkCases = [
        { label: 'boundary_min', seed: 0, p1: wl.boundary.p1, p2: wl.boundary.p2 },
        { label: 'seed_0', seed: 0, p1: Math.min(cfg.p1, 200), p2: Math.min(cfg.p2, 20) },
        { label: 'seed_1', seed: 1, p1: Math.min(cfg.p1, 200), p2: Math.min(cfg.p2, 20) },
        { label: 'seed_42', seed: 42, p1: Math.min(cfg.p1, 200), p2: Math.min(cfg.p2, 20) },
      ];
      const checks = [];
      let corrOk = true;
      let ansSeed1 = null;
      let ansSeed42 = null;
      for (const cc of checkCases) {
        const rb = runSingleExec(binB, wl.id, cc.seed, cc.p1, cc.p2);
        const rc = runSingleExec(binC, wl.id, cc.seed, cc.p1, cc.p2);
        const match = rb.exit_code === 0 && rc.exit_code === 0 && rb.answer !== null && rb.answer === rc.answer;
        if (!match) corrOk = false;
        if (cc.label === 'seed_1') ansSeed1 = rb.answer;
        if (cc.label === 'seed_42') ansSeed42 = rb.answer;
        checks.push({
          label: cc.label,
          seed: cc.seed,
          p1: cc.p1,
          p2: cc.p2,
          answer_b: rb.answer,
          answer_c: rc.answer,
          match,
        });
      }
      const inputSensitive = ansSeed1 !== null && ansSeed42 !== null && ansSeed1 !== ansSeed42;
      if (!inputSensitive) corrOk = false;

      // ABBA interleaved measurement (A=B_transpiled, B=C_handwritten)
      const abba = runAbbaObjects(
        () => runSingleExec(binB, wl.id, 42, cfg.p1, cfg.p2),
        () => runSingleExec(binC, wl.id, 42, cfg.p1, cfg.p2),
        { warmup, blocks: abbaBlocks },
      );

      const bMs = abba.samplesA.map((s) => s.elapsed_ms);
      const cMs = abba.samplesB.map((s) => s.elapsed_ms);
      const bRss = abba.samplesA.map((s) => s.peak_rss_mib).filter((x) => x !== null);
      const cRss = abba.samplesB.map((s) => s.peak_rss_mib).filter((x) => x !== null);
      const bAnsSet = new Set(abba.samplesA.map((s) => s.answer));
      const cAnsSet = new Set(abba.samplesB.map((s) => s.answer));
      const bExitOk = abba.samplesA.every((s) => s.exit_code === 0);
      const cExitOk = abba.samplesB.every((s) => s.exit_code === 0);
      const timedMatch = bAnsSet.size === 1 && cAnsSet.size === 1 && [...bAnsSet][0] !== null && [...bAnsSet][0] === [...cAnsSet][0];

      const stB = computeStats(bMs);
      const stC = computeStats(cMs);
      const rssB = computeStats(bRss);
      const rssC = computeStats(cRss);

      const vB = validateRunResult(
        {
          exit_code: bExitOk ? 0 : 1,
          median_ms: stB ? stB.median : 0,
          peak_rss_mib: rssB ? rssB.median : null,
          output_bytes: binSizeB,
          answer: [...bAnsSet][0] ?? null,
          deterministic: bAnsSet.size === 1,
        },
        { requireRss: hasUsrBinTime(), expected_answer: [...cAnsSet][0] ?? undefined },
      );
      const vC = validateRunResult(
        {
          exit_code: cExitOk ? 0 : 1,
          median_ms: stC ? stC.median : 0,
          peak_rss_mib: rssC ? rssC.median : null,
          output_bytes: binSizeC,
          answer: [...cAnsSet][0] ?? null,
          deterministic: cAnsSet.size === 1,
        },
        { requireRss: hasUsrBinTime() },
      );

      const binAInfo = bloodNativeBuild.bins ? bloodNativeBuild.bins[wl.name] : null;
      let officialA = {
        status: 'BLOCKED',
        reason: bloodNativeBuild.reason || 'Official Blood native binary unavailable for this workload',
      };
      let aOverBPct = null;
      if (binAInfo) {
        const abbaA = runAbbaObjects(
          () => runSingleExec(binAInfo.path, wl.id, 42, cfg.p1, cfg.p2),
          () => runSingleExec(binB, wl.id, 42, cfg.p1, cfg.p2),
          { warmup, blocks: abbaBlocks },
        );
        const aMs = abbaA.samplesA.map((s) => s.elapsed_ms);
        const aRss = abbaA.samplesA.map((s) => s.peak_rss_mib).filter((x) => x !== null);
        const aAnsSet = new Set(abbaA.samplesA.map((s) => s.answer));
        const aExitOk = abbaA.samplesA.every((s) => s.exit_code === 0);
        const stA = computeStats(aMs);
        const rssA = computeStats(aRss);
        const aMatch = aExitOk && aAnsSet.size === 1 && [...aAnsSet][0] !== null && [...aAnsSet][0] === [...bAnsSet][0];
        aOverBPct = aMatch && stA && stB && stB.median > 0 ? (stA.median / stB.median) * 100 : null;
        officialA = {
          status: aMatch ? 'PASS' : 'FAIL',
          answer: [...aAnsSet][0] ?? null,
          answer_match_b: aMatch,
          sample_stdout: (abbaA.samplesA[0]?.stdout || '').slice(0, 200),
          sample_stderr: (abbaA.samplesA[0]?.stderr || '').slice(0, 200),
          sample_exit_code: abbaA.samplesA[0]?.exit_code ?? null,
          count: stA ? stA.count : 0,
          median_ms: stA ? stA.median : null,
          p95_ms: stA ? stA.p95 : null,
          iqr_ms: stA ? stA.iqr : null,
          stddev_ms: stA ? stA.stddev : null,
          cv_pct: stA ? stA.cv_pct : null,
          peak_rss_mib: rssA ? rssA.median : null,
          binary_bytes: binAInfo.bytes,
          raw_samples_ms: aMs,
          raw_rss_mib: aRss,
        };
      }

      const cOverBPct = stB && stC && stB.median > 0 ? (stC.median / stB.median) * 100 : null;
      const status = corrOk && timedMatch && vB.status === 'PASS' && vC.status === 'PASS' ? 'PASS' : 'FAIL';
      if (status !== 'PASS') failures.push(`exec:${wl.name}`);

      results[wl.name] = {
        status,
        category: wl.category,
        params: { seed: 42, p1: cfg.p1, p2: cfg.p2 },
        correctness: {
          multi_seed_and_boundary_pass: corrOk,
          input_sensitive: inputSensitive,
          timed_answer_match: timedMatch,
          timed_answer: [...bAnsSet][0] ?? null,
          checks,
        },
        official_blood_native_A: officialA,
        bmoon_transpiled_B: {
          status: vB.status,
          validation_errors: vB.errors,
          count: stB ? stB.count : 0,
          median_ms: stB ? stB.median : null,
          p95_ms: stB ? stB.p95 : null,
          iqr_ms: stB ? stB.iqr : null,
          stddev_ms: stB ? stB.stddev : null,
          cv_pct: stB ? stB.cv_pct : null,
          peak_rss_mib: rssB ? rssB.median : null,
          binary_bytes: binSizeB,
          raw_samples_ms: bMs,
          raw_rss_mib: bRss,
        },
        handwritten_moonbit_C: {
          status: vC.status,
          validation_errors: vC.errors,
          count: stC ? stC.count : 0,
          median_ms: stC ? stC.median : null,
          p95_ms: stC ? stC.p95 : null,
          iqr_ms: stC ? stC.iqr : null,
          stddev_ms: stC ? stC.stddev : null,
          cv_pct: stC ? stC.cv_pct : null,
          peak_rss_mib: rssC ? rssC.median : null,
          binary_bytes: binSizeC,
          raw_samples_ms: cMs,
          raw_rss_mib: cRss,
        },
        relative_speed: {
          a_over_b_pct: aOverBPct,
          c_over_b_pct: cOverBPct,
          formula_note: 'C_median_ms / B_median_ms * 100% (100% = B matches hand-written C; higher is faster B). A_median_ms / B_median_ms * 100% (100% = B matches official Blood native A).',
        },
      };
    }

    const report = {
      schema_version: 1,
      mode: opts.mode,
      overall_status: failures.length === 0 ? 'PASS' : 'FAIL',
      failures,
      environment: envInfo,
      inputs: inputHashes,
      official_blood_native_A: {
        ...bloodNative,
        native_build: bloodNativeBuild,
      },
      build: {
        transpile_b_ms: transpileRes.elapsed_ms,
        build_b_release_ms: buildB.elapsed_ms,
        build_c_release_ms: buildC.elapsed_ms,
        binary_b_bytes: binSizeB,
        binary_c_bytes: binSizeC,
        binary_b_over_c_ratio: binSizeC > 0 ? binSizeB / binSizeC : null,
        flags: 'moon build --target native --release',
      },
      generated_code_audit: codegenAudit,
      unsupported_categories: [
        { category: 'multithreaded_concurrency', status: 'NOT_RUN', reason: 'Generic Blood thread/channel runtime not yet mapped to MoonBit native threads' },
        { category: 'resumable_effect_handlers', status: 'NOT_RUN', reason: 'Multi-shot/resumable algebraic effect continuations are out of current direct-lowering scope' },
        { category: 'raw_pointer_ffi', status: 'NOT_RUN', reason: 'Unsafe raw pointer arithmetic is outside safe Pure MoonBit codegen' },
      ],
      workloads: results,
    };

    const jsonPath = path.join(opts.outDir, 'exec_results.json');
    fs.writeFileSync(jsonPath, JSON.stringify(report, null, 2) + '\n', 'utf8');

    const md = [];
    md.push(`# bmoon Generated Native Execution Performance Report (${opts.mode})`);
    md.push('');
    md.push(`- Git SHA: \`${envInfo.git_sha}\``);
    md.push(`- CPU: \`${envInfo.cpu_model}\` (${envInfo.cpu_cores} cores), OS: \`${envInfo.os_platform} ${envInfo.os_release}\``);
    md.push(`- Build flags: \`moon build --target native --release\``);
    md.push(`- Binary size: B (bmoon transpiled) = **${(binSizeB / 1024).toFixed(1)} KiB**, C (hand-written) = **${(binSizeC / 1024).toFixed(1)} KiB** (B/C = ${(binSizeB / binSizeC).toFixed(2)}x)`);
    md.push(`- Official Blood native (A): **${bloodNativeBuild.status}** — ${bloodNativeBuild.reason || bloodNativeBuild.build_cmd || bloodNative.version}`);
    md.push(`- Generated B code audit: \`_bmoon_copy()\`=${codegenAudit.bmoon_copy_calls}, \`@runtime.\`=${codegenAudit.runtime_calls}, \`.to_int()\`=${codegenAudit.to_int_casts}, \`mut\` struct fields=${codegenAudit.mut_struct_fields}`);
    md.push('');
    md.push('## Execution Comparison (ABBA Interleaved, Fresh Process)');
    md.push('');
    md.push('| Workload | Category | Status | A Native (ms) | A/B (%) | B Median (ms) | C Median (ms) | C/B (%) | B p95 (ms) | C p95 (ms) | B RSS (MiB) | C RSS (MiB) | Sensitivity |');
    md.push('|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|');
    for (const [name, r] of Object.entries(results)) {
      const a = r.official_blood_native_A;
      const b = r.bmoon_transpiled_B;
      const c = r.handwritten_moonbit_C;
      md.push(
        `| ${name} | ${r.category} | ${r.status} | ${a.median_ms != null ? a.median_ms.toFixed(2) : a.status} | ${r.relative_speed.a_over_b_pct != null ? `**${r.relative_speed.a_over_b_pct.toFixed(1)}%**` : 'N/A'} | ${b.median_ms?.toFixed(2)} | ${c.median_ms?.toFixed(2)} | **${r.relative_speed.c_over_b_pct?.toFixed(1)}%** | ${b.p95_ms?.toFixed(2)} | ${c.p95_ms?.toFixed(2)} | ${b.peak_rss_mib?.toFixed(1) ?? 'N/A'} | ${c.peak_rss_mib?.toFixed(1) ?? 'N/A'} | ${r.correctness.input_sensitive ? 'PASS' : 'FAIL'} |`,
      );
    }
    md.push('');
    md.push('## Provisional vs Long-Term Targets (Informational — Not CI Gate)');
    md.push('');
    md.push('- Provisional: `B >= 50% of A`, `B >= 70% of C` (`C/B >= 70%`).');
    md.push('- Long-term reference: `B >= 90% of A`, `B >= 95% of C`.');
    md.push('');
    const mdPath = path.join(opts.outDir, 'exec_summary.md');
    fs.writeFileSync(mdPath, md.join('\n') + '\n', 'utf8');

    console.log(md.join('\n'));
    console.log(`PERF_EXEC_HARNESS mode=${opts.mode} status=${report.overall_status} out=${jsonPath}`);
    if (failures.length > 0) {
      console.error(`PERF_EXEC_FAILURES: ${failures.join(', ')}`);
      process.exit(1);
    }
  } finally {
    fs.rmSync(workDir, { recursive: true, force: true });
  }
}

main();
