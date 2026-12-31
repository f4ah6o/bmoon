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
} from './perf_lib.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');

const WORKLOADS = [
  {
    id: 0,
    name: 'int_bitmix',
    fn: 'run_int_bitmix',
    category: 'integer_bitmix',
    smoke: { p1: 400000, p2: 0 },
    full: { p1: 3000000, p2: 0 },
    boundary: { p1: 1, p2: 0 },
  },
  {
    id: 1,
    name: 'array_stencil',
    fn: 'run_array_stencil',
    category: 'array_stencil',
    smoke: { p1: 1024, p2: 20 },
    full: { p1: 4096, p2: 100 },
    boundary: { p1: 1, p2: 1 },
  },
  {
    id: 2,
    name: 'branch_dispatch',
    fn: 'run_branch_dispatch',
    category: 'branch_dispatch',
    smoke: { p1: 250000, p2: 0 },
    full: { p1: 2000000, p2: 0 },
    boundary: { p1: 1, p2: 0 },
  },
  {
    id: 3,
    name: 'adt_pattern',
    fn: 'run_adt_pattern',
    category: 'adt_pattern',
    smoke: { p1: 200000, p2: 0 },
    full: { p1: 1500000, p2: 0 },
    boundary: { p1: 1, p2: 0 },
  },
  {
    id: 4,
    name: 'alloc_churn',
    fn: 'run_alloc_churn',
    category: 'alloc_churn',
    smoke: { p1: 60, p2: 256 },
    full: { p1: 400, p2: 512 },
    boundary: { p1: 1, p2: 1 },
  },
  {
    id: 5,
    name: 'ascii_scan',
    fn: 'run_ascii_scan',
    category: 'ascii_scan',
    smoke: { p1: 2000, p2: 0 },
    full: { p1: 20000, p2: 0 },
    boundary: { p1: 1, p2: 0 },
  },
];

const TARGET_ORDER = [
  'blood_native',
  'bmoon_native',
  'bmoon_wasm_gc',
  'bmoon_js',
  'handwritten_native',
];

const ENV_STUB_C = `#include <stdint.h>
#include <stdlib.h>

uint64_t bmoon_bvb_env_u64(int32_t which) {
  const char *name = NULL;
  if (which == 0) name = "BMOON_BENCH_WID";
  else if (which == 1) name = "BMOON_BENCH_SEED";
  else if (which == 2) name = "BMOON_BENCH_P1";
  else if (which == 3) name = "BMOON_BENCH_P2";
  if (name == NULL) return 0ULL;
  const char *val = getenv(name);
  if (val == NULL || val[0] == '\\0') return 0ULL;
  return (uint64_t)strtoull(val, NULL, 10);
}
`;

const NATIVE_DRIVER_MBT = `///|
extern "C" fn bmoon_bvb_env_u64(which : Int) -> UInt64 = "bmoon_bvb_env_u64"

///|
fn main {
  let wid = bmoon_bvb_env_u64(0)
  let seed = bmoon_bvb_env_u64(1)
  let p1 = bmoon_bvb_env_u64(2)
  let p2 = bmoon_bvb_env_u64(3)
  let ans : UInt64 = if wid == 0UL {
    @workloads.run_int_bitmix(seed, p1)
  } else if wid == 1UL {
    @workloads.run_array_stencil(seed, p1, p2)
  } else if wid == 2UL {
    @workloads.run_branch_dispatch(seed, p1)
  } else if wid == 3UL {
    @workloads.run_adt_pattern(seed, p1)
  } else if wid == 4UL {
    @workloads.run_alloc_churn(seed, p1, p2)
  } else if wid == 5UL {
    @workloads.run_ascii_scan(seed, p1)
  } else {
    abort("unknown workload id")
  }
  println("RESULT wid=" + wid.to_string() + " seed=" + seed.to_string() + " answer=" + ans.to_string())
}
`;

const JS_DRIVER_MBT = `///|
extern "js" fn bmoon_bvb_env_str(name : String) -> String =
  #| (name) => (globalThis.process && globalThis.process.env && globalThis.process.env[name]) || "0"

///|
fn parse_u64_str(s : String) -> UInt64 {
  let mut acc : UInt64 = 0UL
  let n = s.length()
  for i = 0; i < n; i = i + 1 {
    let c = s.code_unit_at(i).to_int()
    if c >= 48 && c <= 57 {
      acc = acc * 10UL + (c - 48).to_uint64()
    }
  }
  acc
}

///|
fn main {
  let wid = parse_u64_str(bmoon_bvb_env_str("BMOON_BENCH_WID"))
  let seed = parse_u64_str(bmoon_bvb_env_str("BMOON_BENCH_SEED"))
  let p1 = parse_u64_str(bmoon_bvb_env_str("BMOON_BENCH_P1"))
  let p2 = parse_u64_str(bmoon_bvb_env_str("BMOON_BENCH_P2"))
  let ans : UInt64 = if wid == 0UL {
    @workloads.run_int_bitmix(seed, p1)
  } else if wid == 1UL {
    @workloads.run_array_stencil(seed, p1, p2)
  } else if wid == 2UL {
    @workloads.run_branch_dispatch(seed, p1)
  } else if wid == 3UL {
    @workloads.run_adt_pattern(seed, p1)
  } else if wid == 4UL {
    @workloads.run_alloc_churn(seed, p1, p2)
  } else if wid == 5UL {
    @workloads.run_ascii_scan(seed, p1)
  } else {
    abort("unknown workload id")
  }
  println("RESULT wid=" + wid.to_string() + " seed=" + seed.to_string() + " answer=" + ans.to_string())
}
`;

const WASM_DRIVER_MBT = `///|
pub fn run_bench(wid : Int, seed : UInt64, p1 : UInt64, p2 : UInt64) -> UInt64 {
  if wid == 0 {
    @workloads.run_int_bitmix(seed, p1)
  } else if wid == 1 {
    @workloads.run_array_stencil(seed, p1, p2)
  } else if wid == 2 {
    @workloads.run_branch_dispatch(seed, p1)
  } else if wid == 3 {
    @workloads.run_adt_pattern(seed, p1)
  } else if wid == 4 {
    @workloads.run_alloc_churn(seed, p1, p2)
  } else if wid == 5 {
    @workloads.run_ascii_scan(seed, p1)
  } else {
    abort("unknown workload id")
  }
}
`;

const WASM_HOST_RUNNER_MJS = `import fs from 'node:fs';
const wasmPath = process.argv[2];
const wid = Number(process.env.BMOON_BENCH_WID || '0');
const seed = BigInt(process.env.BMOON_BENCH_SEED || '0');
const p1 = BigInt(process.env.BMOON_BENCH_P1 || '0');
const p2 = BigInt(process.env.BMOON_BENCH_P2 || '0');
const bytes = fs.readFileSync(wasmPath);
const imports = {
  spectest: {
    print_char: () => {},
  },
};
const { instance } = await WebAssembly.instantiate(bytes, imports, {
  importedStringConstants: '_',
});
const raw = instance.exports.run_bench(wid, seed, p1, p2);
const ans = BigInt.asUintN(64, BigInt(raw));
console.log(\`RESULT wid=\${wid} seed=\${seed} answer=\${ans.toString()}\`);
`;

const BLOOD_MAIN_DRIVER = `
fn parse_u64_ascii(s: str) -> u64 {
    let n: u64 = s.len()
    let acc: u64 = 0u64
    let i: u64 = 0u64
    while i < n {
        let b: u64 = s.byte(i).to_u64()
        if b >= 48u64 && b <= 57u64 {
            acc = acc * 10u64 + (b - 48u64)
        }
        i = i + 1u64
    }
    acc
}

fn env_u64(name: str, fallback: u64) -> u64 needs { std.sys.Env } {
    match std.sys.Env.var(name) {
        Some(v) => parse_u64_ascii(v),
        None => fallback,
    }
}

fn main() needs { std.sys.Env, std.sys.Stdio } {
    let wid: u64 = env_u64("BMOON_BENCH_WID", 0u64)
    let seed: u64 = env_u64("BMOON_BENCH_SEED", 42u64)
    let p1: u64 = env_u64("BMOON_BENCH_P1", 1u64)
    let p2: u64 = env_u64("BMOON_BENCH_P2", 0u64)
    let ans: u64 = if wid == 0u64 {
        run_int_bitmix(seed, p1)
    } else if wid == 1u64 {
        run_array_stencil(seed, p1, p2)
    } else if wid == 2u64 {
        run_branch_dispatch(seed, p1)
    } else if wid == 3u64 {
        run_adt_pattern(seed, p1)
    } else if wid == 4u64 {
        run_alloc_churn(seed, p1, p2)
    } else {
        run_ascii_scan(seed, p1)
    }
    try {
        let _ = std.sys.Stdio.write_out("RESULT wid=$wid seed=$seed answer=$ans\\n")?
    } catch {
        _ => ()
    }
}
`;

function parseArgs(argv) {
  const mode = argv[2] && !argv[2].startsWith('--') ? argv[2] : 'smoke';
  const opts = {
    mode,
    outDir: path.join(os.tmpdir(), 'bmoon-blood-vs-bmoon-out'),
    allowNoBlood: false,
  };
  for (let i = argv[2] && !argv[2].startsWith('--') ? 3 : 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--out') opts.outDir = path.resolve(argv[++i]);
    else if (a === '--allow-no-blood') opts.allowNoBlood = true;
    else throw new Error(`Unknown option: ${a}`);
  }
  return opts;
}

function sha256File(p) {
  return crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex');
}

function findFileRecursive(root, predicate) {
  if (!fs.existsSync(root)) return null;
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

function detectOfficialBlood() {
  const candidates = [];
  if (process.env.BLOOD_NATIVE_BIN) candidates.push(process.env.BLOOD_NATIVE_BIN);
  if (process.env.BLOOD_BIN) candidates.push(process.env.BLOOD_BIN);
  candidates.push('blood', 'bloodc');
  for (const c of candidates) {
    const res = spawnSync(c, ['--version'], { encoding: 'utf8' });
    if (res.status === 0) {
      return {
        status: 'AVAILABLE',
        bin: c,
        version: (res.stdout || res.stderr || '').trim().split('\n')[0],
      };
    }
  }
  return {
    status: 'BLOCKED',
    bin: null,
    version: null,
    reason: 'Official Blood compiler (`BLOOD_NATIVE_BIN` / `BLOOD_BIN` / `blood`) not found on runner.',
  };
}

function parseAnswer(stdout) {
  const m = /RESULT wid=\d+ seed=\d+ answer=(\d+)/.exec(stdout || '');
  return m ? m[1] : null;
}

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

function runTarget(runner, wid, seed, p1, p2) {
  const env = {
    ...process.env,
    BMOON_BENCH_WID: String(wid),
    BMOON_BENCH_SEED: String(seed),
    BMOON_BENCH_P1: String(p1),
    BMOON_BENCH_P2: String(p2),
  };
  const r = runTimedCommand(runner.cmd, runner.args, { env, timeoutMs: 120000 });
  return {
    ...r,
    answer: parseAnswer(r.stdout),
  };
}

function summarizeSamples(samples, expectedAnswer, artifactBytes) {
  const ms = samples.map((s) => s.elapsed_ms);
  const rss = samples.map((s) => s.peak_rss_mib).filter((x) => x !== null);
  const ansSet = new Set(samples.map((s) => s.answer));
  const exitOk = samples.every((s) => s.exit_code === 0);
  const st = computeStats(ms);
  const rssSt = computeStats(rss);
  const answer = ansSet.size === 1 ? [...ansSet][0] : null;
  const match = exitOk && answer !== null && (expectedAnswer == null || answer === expectedAnswer);
  return {
    status: match ? 'PASS' : 'FAIL',
    answer,
    deterministic: ansSet.size === 1 && answer !== null,
    count: st ? st.count : 0,
    median_ms: st ? st.median : null,
    p95_ms: st ? st.p95 : null,
    iqr_ms: st ? st.iqr : null,
    stddev_ms: st ? st.stddev : null,
    cv_pct: st ? st.cv_pct : null,
    peak_rss_mib: rssSt ? rssSt.median : null,
    artifact_bytes: artifactBytes,
    raw_samples_ms: ms,
    raw_rss_mib: rss,
    sample_exit_code: samples[0]?.exit_code ?? null,
    sample_stderr: exitOk ? '' : (samples[0]?.stderr || '').slice(0, 400),
  };
}

function main() {
  const opts = parseArgs(process.argv);
  const isFull = opts.mode === 'full';
  fs.mkdirSync(opts.outDir, { recursive: true });

  const envInfo = captureEnvironment(REPO_ROOT);
  const bloodInfo = detectOfficialBlood();
  const bloodSrc = path.join(REPO_ROOT, 'bench', 'perf', 'blood_vs_bmoon', 'blood', 'workloads.blood');
  const handSrc = path.join(REPO_ROOT, 'bench', 'perf', 'blood_vs_bmoon', 'handwritten', 'workloads.mbt');

  const workDir = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-bvb-'));
  const targetMeta = {};
  const runners = {};

  try {
    // 1. Official Blood v0.0.28 native binary
    if (bloodInfo.status === 'AVAILABLE') {
      const wsBlood = path.join(workDir, 'ws_blood');
      fs.mkdirSync(wsBlood, { recursive: true });
      fs.writeFileSync(
        path.join(wsBlood, 'package.blood'),
        'Package {\n    name: "perf_bvb_blood"\n    version: "0.1.0"\n}\n',
      );
      const bodyNoNs = fs
        .readFileSync(bloodSrc, 'utf8')
        .replace(/^namespace\s+[^\n]+\n+/m, '')
        .replace(/\blet\s+mut\s+/g, 'let ');
      const entryPath = path.join(wsBlood, 'main.blood');
      const outBin = path.join(wsBlood, 'bvb_blood');
      fs.writeFileSync(entryPath, `${bodyNoNs}\n${BLOOD_MAIN_DRIVER}`);
      const bEnv = {
        ...process.env,
        XDG_CACHE_HOME: path.join(workDir, 'blood_cache'),
        HOME: path.join(workDir, 'blood_home'),
      };
      fs.mkdirSync(bEnv.XDG_CACHE_HOME, { recursive: true });
      fs.mkdirSync(bEnv.HOME, { recursive: true });
      const bRes = runTimedCommand(bloodInfo.bin, ['build', '--release', '-o', outBin, entryPath], {
        cwd: wsBlood,
        env: bEnv,
        timeoutMs: 120000,
      });
      if (bRes.exit_code !== 0 || !fs.existsSync(outBin)) {
        targetMeta.blood_native = {
          status: 'FAIL',
          version: bloodInfo.version,
          build_ms: bRes.elapsed_ms,
          artifact_bytes: null,
          error: (bRes.stderr || bRes.stdout || '').slice(0, 800),
        };
      } else {
        const bytes = fs.statSync(outBin).size;
        targetMeta.blood_native = {
          status: 'READY',
          label: 'Blood v0.0.28 (native)',
          version: bloodInfo.version,
          build_ms: bRes.elapsed_ms,
          artifact_bytes: bytes,
          flags: 'blood build --release',
        };
        runners.blood_native = { cmd: outBin, args: [], artifactBytes: bytes };
      }
    } else {
      targetMeta.blood_native = {
        status: 'BLOCKED',
        label: 'Blood v0.0.28 (native)',
        version: null,
        build_ms: null,
        artifact_bytes: null,
        reason: bloodInfo.reason,
      };
    }

    // 2. Transpile Blood workloads via bmoon CLI (--compat generic)
    const wsBmoon = path.join(workDir, 'ws_bmoon');
    const transpileRes = runTimedCommand(
      process.execPath,
      [
        path.join(REPO_ROOT, 'scripts', 'bmoon.mjs'),
        'transpile',
        path.dirname(bloodSrc),
        '-o',
        wsBmoon,
        '--module',
        'perf/bvb_b',
        '--compat',
        'generic',
        '--force',
        '--json',
      ],
      { cwd: REPO_ROOT },
    );
    if (transpileRes.exit_code !== 0) {
      throw new Error(`bmoon transpile failed:\n${transpileRes.stdout}\n${transpileRes.stderr}`);
    }
    const emittedMbt = findFileRecursive(
      wsBmoon,
      (full, name) => name.endsWith('.mbt') && !name.endsWith('_test.mbt') && !full.includes('_build'),
    );
    if (!emittedMbt) throw new Error(`No emitted .mbt found in ${wsBmoon}`);
    const emittedPkgRel = path.relative(wsBmoon, path.dirname(emittedMbt)).split(path.sep).join('/');

    // 2a. bmoon native driver
    const cmdNative = path.join(wsBmoon, 'cmd_native');
    fs.mkdirSync(cmdNative, { recursive: true });
    fs.writeFileSync(
      path.join(cmdNative, 'moon.pkg'),
      `import {\n  "perf/bvb_b/${emittedPkgRel}" @workloads,\n}\n\npkgtype(kind: "executable")\n\nsupported_targets = "native"\n\noptions(\n  "native-stub": [ "env_stub.c" ],\n)\n`,
    );
    fs.writeFileSync(path.join(cmdNative, 'env_stub.c'), ENV_STUB_C);
    fs.writeFileSync(path.join(cmdNative, 'main.mbt'), NATIVE_DRIVER_MBT);

    // 2b. bmoon wasm-gc driver
    const cmdWasm = path.join(wsBmoon, 'cmd_wasm');
    fs.mkdirSync(cmdWasm, { recursive: true });
    fs.writeFileSync(
      path.join(cmdWasm, 'moon.pkg.json'),
      JSON.stringify(
        {
          import: [{ path: `perf/bvb_b/${emittedPkgRel}`, alias: 'workloads' }],
          'supported-targets': ['wasm-gc'],
          link: { 'wasm-gc': { exports: ['run_bench'] } },
        },
        null,
        2,
      ) + '\n',
    );
    fs.writeFileSync(path.join(cmdWasm, 'main.mbt'), WASM_DRIVER_MBT);
    const wasmHostRunnerPath = path.join(workDir, 'run_wasm_gc.mjs');
    fs.writeFileSync(wasmHostRunnerPath, WASM_HOST_RUNNER_MJS);

    // 2c. bmoon js driver
    const cmdJs = path.join(wsBmoon, 'cmd_js');
    fs.mkdirSync(cmdJs, { recursive: true });
    fs.writeFileSync(
      path.join(cmdJs, 'moon.pkg'),
      `import {\n  "perf/bvb_b/${emittedPkgRel}" @workloads,\n}\n\npkgtype(kind: "executable")\n\nsupported_targets = "js"\n`,
    );
    fs.writeFileSync(path.join(cmdJs, 'main.mbt'), JS_DRIVER_MBT);

    // Build bmoon native / wasm-gc / js
    const buildBmoonNative = runTimedCommand('moon', ['build', '--target', 'native', '--release'], { cwd: wsBmoon });
    if (buildBmoonNative.exit_code !== 0) {
      throw new Error(`bmoon_native build failed:\n${buildBmoonNative.stdout}\n${buildBmoonNative.stderr}`);
    }
    const binBmoonNative = findFileRecursive(
      path.join(wsBmoon, '_build', 'native', 'release'),
      (_f, n) => n === 'cmd_native.exe',
    );
    if (!binBmoonNative) throw new Error('bmoon_native binary not found');
    const sizeBmoonNative = fs.statSync(binBmoonNative).size;
    targetMeta.bmoon_native = {
      status: 'READY',
      label: 'bmoon (native)',
      transpile_ms: transpileRes.elapsed_ms,
      build_ms: buildBmoonNative.elapsed_ms,
      total_build_ms: transpileRes.elapsed_ms + buildBmoonNative.elapsed_ms,
      artifact_bytes: sizeBmoonNative,
      flags: 'moon build --target native --release',
    };
    runners.bmoon_native = { cmd: binBmoonNative, args: [], artifactBytes: sizeBmoonNative };

    const buildBmoonWasm = runTimedCommand('moon', ['build', '--target', 'wasm-gc', '--release'], { cwd: wsBmoon });
    if (buildBmoonWasm.exit_code !== 0) {
      throw new Error(`bmoon_wasm_gc build failed:\n${buildBmoonWasm.stdout}\n${buildBmoonWasm.stderr}`);
    }
    const binBmoonWasm = findFileRecursive(
      path.join(wsBmoon, '_build', 'wasm-gc', 'release'),
      (_f, n) => n === 'cmd_wasm.wasm',
    );
    if (!binBmoonWasm) throw new Error('bmoon_wasm_gc .wasm artifact not found');
    const sizeBmoonWasm = fs.statSync(binBmoonWasm).size;
    targetMeta.bmoon_wasm_gc = {
      status: 'READY',
      label: 'bmoon (wasm-gc)',
      transpile_ms: transpileRes.elapsed_ms,
      build_ms: buildBmoonWasm.elapsed_ms,
      total_build_ms: transpileRes.elapsed_ms + buildBmoonWasm.elapsed_ms,
      artifact_bytes: sizeBmoonWasm,
      flags: 'moon build --target wasm-gc --release',
    };
    runners.bmoon_wasm_gc = { cmd: process.execPath, args: [wasmHostRunnerPath, binBmoonWasm], artifactBytes: sizeBmoonWasm };

    const buildBmoonJs = runTimedCommand('moon', ['build', '--target', 'js', '--release'], { cwd: wsBmoon });
    if (buildBmoonJs.exit_code !== 0) {
      throw new Error(`bmoon_js build failed:\n${buildBmoonJs.stdout}\n${buildBmoonJs.stderr}`);
    }
    const binBmoonJs = findFileRecursive(
      path.join(wsBmoon, '_build', 'js', 'release'),
      (_f, n) => n === 'cmd_js.js',
    );
    if (!binBmoonJs) throw new Error('bmoon_js .js artifact not found');
    const sizeBmoonJs = fs.statSync(binBmoonJs).size;
    targetMeta.bmoon_js = {
      status: 'READY',
      label: 'bmoon (js)',
      transpile_ms: transpileRes.elapsed_ms,
      build_ms: buildBmoonJs.elapsed_ms,
      total_build_ms: transpileRes.elapsed_ms + buildBmoonJs.elapsed_ms,
      artifact_bytes: sizeBmoonJs,
      flags: 'moon build --target js --release',
    };
    runners.bmoon_js = { cmd: process.execPath, args: [binBmoonJs], artifactBytes: sizeBmoonJs };

    // 3. Hand-written MoonBit native
    const wsHand = path.join(workDir, 'ws_hand');
    fs.mkdirSync(path.join(wsHand, 'workloads'), { recursive: true });
    fs.mkdirSync(path.join(wsHand, 'cmd'), { recursive: true });
    fs.writeFileSync(path.join(wsHand, 'moon.mod'), 'name = "perf/bvb_hand"\n\nversion = "0.1.0"\n');
    fs.writeFileSync(path.join(wsHand, 'workloads', 'moon.pkg'), '// Hand-written MoonBit workloads\n');
    fs.copyFileSync(handSrc, path.join(wsHand, 'workloads', 'workloads.mbt'));
    fs.writeFileSync(
      path.join(wsHand, 'cmd', 'moon.pkg'),
      `import {\n  "perf/bvb_hand/workloads" @workloads,\n}\n\npkgtype(kind: "executable")\n\nsupported_targets = "native"\n\noptions(\n  "native-stub": [ "env_stub.c" ],\n)\n`,
    );
    fs.writeFileSync(path.join(wsHand, 'cmd', 'env_stub.c'), ENV_STUB_C);
    fs.writeFileSync(path.join(wsHand, 'cmd', 'main.mbt'), NATIVE_DRIVER_MBT);

    const buildHand = runTimedCommand('moon', ['build', '--target', 'native', '--release'], { cwd: wsHand });
    if (buildHand.exit_code !== 0) {
      throw new Error(`handwritten_native build failed:\n${buildHand.stdout}\n${buildHand.stderr}`);
    }
    const binHand = findFileRecursive(
      path.join(wsHand, '_build', 'native', 'release'),
      (_f, n) => n === 'cmd.exe',
    );
    if (!binHand) throw new Error('handwritten_native binary not found');
    const sizeHand = fs.statSync(binHand).size;
    targetMeta.handwritten_native = {
      status: 'READY',
      label: 'Handwritten MoonBit (native)',
      build_ms: buildHand.elapsed_ms,
      artifact_bytes: sizeHand,
      flags: 'moon build --target native --release',
    };
    runners.handwritten_native = { cmd: binHand, args: [], artifactBytes: sizeHand };

    const activeTargets = TARGET_ORDER.filter((t) => Boolean(runners[t]));
    const failures = [];
    if (!runners.blood_native && !opts.allowNoBlood) {
      failures.push('target:blood_native_unavailable');
    }

    const warmup = isFull ? 2 : 1;
    const abbaBlocks = isFull ? 6 : 2;
    const workloadsOut = {};

    for (const wl of WORKLOADS) {
      const cfg = isFull ? wl.full : wl.smoke;
      const checkP1 = Math.min(cfg.p1, 200);
      const checkP2 = Math.min(cfg.p2, 20);

      // Multi-seed (seed=1, seed=42) cross-target agreement + negative control answer(1) !== answer(42)
      const seedAnswers = { '1': {}, '42': {}, boundary: {} };
      let seed1AllMatch = true;
      let seed42AllMatch = true;
      let boundaryAllMatch = true;

      for (const t of activeTargets) {
        const r1 = runTarget(runners[t], wl.id, 1, checkP1, checkP2);
        const r42 = runTarget(runners[t], wl.id, 42, checkP1, checkP2);
        const rb = runTarget(runners[t], wl.id, 0, wl.boundary.p1, wl.boundary.p2);
        seedAnswers['1'][t] = r1.exit_code === 0 ? r1.answer : null;
        seedAnswers['42'][t] = r42.exit_code === 0 ? r42.answer : null;
        seedAnswers.boundary[t] = rb.exit_code === 0 ? rb.answer : null;
      }

      const ref1 = seedAnswers['1'].handwritten_native;
      const ref42 = seedAnswers['42'].handwritten_native;
      const refB = seedAnswers.boundary.handwritten_native;
      for (const t of activeTargets) {
        if (ref1 === null || seedAnswers['1'][t] !== ref1) seed1AllMatch = false;
        if (ref42 === null || seedAnswers['42'][t] !== ref42) seed42AllMatch = false;
        if (refB === null || seedAnswers.boundary[t] !== refB) boundaryAllMatch = false;
      }
      const negativeControlPass = ref1 !== null && ref42 !== null && ref1 !== ref42;

      // ABBA interleaved measurements (all pairs share fresh-process timing + Peak RSS)
      const targetResults = {};

      // Pair 1: bmoon_native vs handwritten_native
      const abbaBmoonHand = runAbbaObjects(
        () => runTarget(runners.bmoon_native, wl.id, 42, cfg.p1, cfg.p2),
        () => runTarget(runners.handwritten_native, wl.id, 42, cfg.p1, cfg.p2),
        { warmup, blocks: abbaBlocks },
      );
      const handSummary = summarizeSamples(abbaBmoonHand.samplesB, null, runners.handwritten_native.artifactBytes);
      const expectedTimedAnswer = handSummary.answer;
      targetResults.handwritten_native = handSummary;
      targetResults.bmoon_native = summarizeSamples(
        abbaBmoonHand.samplesA,
        expectedTimedAnswer,
        runners.bmoon_native.artifactBytes,
      );

      // Pair 2: blood_native vs bmoon_native (paired ABBA directly against bmoon_native)
      let bloodVsBmoonAbba = null;
      if (runners.blood_native) {
        const abbaBloodBmoon = runAbbaObjects(
          () => runTarget(runners.blood_native, wl.id, 42, cfg.p1, cfg.p2),
          () => runTarget(runners.bmoon_native, wl.id, 42, cfg.p1, cfg.p2),
          { warmup, blocks: abbaBlocks },
        );
        const bloodSum = summarizeSamples(
          abbaBloodBmoon.samplesA,
          expectedTimedAnswer,
          runners.blood_native.artifactBytes,
        );
        const bmoonPairedSum = summarizeSamples(
          abbaBloodBmoon.samplesB,
          expectedTimedAnswer,
          runners.bmoon_native.artifactBytes,
        );
        targetResults.blood_native = bloodSum;
        bloodVsBmoonAbba = {
          order: abbaBloodBmoon.order,
          blood_median_ms: bloodSum.median_ms,
          bmoon_native_paired_median_ms: bmoonPairedSum.median_ms,
          blood_over_bmoon_pct:
            bloodSum.median_ms != null && bmoonPairedSum.median_ms > 0
              ? (bloodSum.median_ms / bmoonPairedSum.median_ms) * 100
              : null,
        };
      } else {
        targetResults.blood_native = {
          status: targetMeta.blood_native.status,
          reason: targetMeta.blood_native.reason || targetMeta.blood_native.error || 'unavailable',
          median_ms: null,
          p95_ms: null,
          peak_rss_mib: null,
          artifact_bytes: null,
        };
      }

      // Pair 3: bmoon_wasm_gc vs bmoon_js
      const abbaWasmJs = runAbbaObjects(
        () => runTarget(runners.bmoon_wasm_gc, wl.id, 42, cfg.p1, cfg.p2),
        () => runTarget(runners.bmoon_js, wl.id, 42, cfg.p1, cfg.p2),
        { warmup, blocks: abbaBlocks },
      );
      targetResults.bmoon_wasm_gc = summarizeSamples(
        abbaWasmJs.samplesA,
        expectedTimedAnswer,
        runners.bmoon_wasm_gc.artifactBytes,
      );
      targetResults.bmoon_js = summarizeSamples(
        abbaWasmJs.samplesB,
        expectedTimedAnswer,
        runners.bmoon_js.artifactBytes,
      );

      const allTargetsPass = activeTargets.every((t) => targetResults[t]?.status === 'PASS');
      const wlPass = seed1AllMatch && seed42AllMatch && boundaryAllMatch && negativeControlPass && allTargetsPass;
      if (!wlPass) failures.push(`workload:${wl.name}`);

      const ratios = {
        blood_over_bmoon_native_pct:
          bloodVsBmoonAbba?.blood_over_bmoon_pct ?? null,
        handwritten_over_bmoon_native_pct:
          targetResults.handwritten_native.median_ms != null &&
          targetResults.bmoon_native.median_ms > 0
            ? (targetResults.handwritten_native.median_ms / targetResults.bmoon_native.median_ms) * 100
            : null,
        bmoon_wasm_gc_over_bmoon_native_x:
          targetResults.bmoon_wasm_gc.median_ms != null &&
          targetResults.bmoon_native.median_ms > 0
            ? targetResults.bmoon_wasm_gc.median_ms / targetResults.bmoon_native.median_ms
            : null,
        bmoon_js_over_bmoon_native_x:
          targetResults.bmoon_js.median_ms != null &&
          targetResults.bmoon_native.median_ms > 0
            ? targetResults.bmoon_js.median_ms / targetResults.bmoon_native.median_ms
            : null,
      };

      workloadsOut[wl.name] = {
        id: wl.id,
        fn: wl.fn,
        category: wl.category,
        status: wlPass ? 'PASS' : 'FAIL',
        params: { seed: 42, p1: cfg.p1, p2: cfg.p2 },
        verification: {
          seed1_all_match: seed1AllMatch,
          seed42_all_match: seed42AllMatch,
          boundary_all_match: boundaryAllMatch,
          negative_control_seed1_ne_seed42: negativeControlPass,
          answer_seed1: ref1,
          answer_seed42: ref42,
          timed_answer: expectedTimedAnswer,
          per_seed_answers: seedAnswers,
        },
        abba_blood_vs_bmoon: bloodVsBmoonAbba,
        ratios,
        targets: targetResults,
      };
    }

    // Geometric mean summary across workloads
    const geomean = (vals) => {
      const pos = vals.filter((v) => typeof v === 'number' && Number.isFinite(v) && v > 0);
      if (pos.length === 0) return null;
      return Math.exp(pos.reduce((acc, v) => acc + Math.log(v), 0) / pos.length);
    };
    const wlList = Object.values(workloadsOut);
    const summary = {
      workloads_total: wlList.length,
      workloads_passed: wlList.filter((w) => w.status === 'PASS').length,
      targets_active: activeTargets,
      geomean_blood_over_bmoon_native_pct: geomean(wlList.map((w) => w.ratios.blood_over_bmoon_native_pct)),
      geomean_handwritten_over_bmoon_native_pct: geomean(wlList.map((w) => w.ratios.handwritten_over_bmoon_native_pct)),
      geomean_wasm_gc_over_bmoon_native_x: geomean(wlList.map((w) => w.ratios.bmoon_wasm_gc_over_bmoon_native_x)),
      geomean_js_over_bmoon_native_x: geomean(wlList.map((w) => w.ratios.bmoon_js_over_bmoon_native_x)),
    };

    const report = {
      schema_version: '1.0.0',
      suite: 'blood_vs_bmoon_overflow_safe',
      mode: opts.mode,
      overall_status: failures.length === 0 ? 'PASS' : 'FAIL',
      failures,
      environment: envInfo,
      inputs: {
        blood_workloads_sha256: sha256File(bloodSrc),
        handwritten_workloads_sha256: sha256File(handSrc),
      },
      targets: targetMeta,
      summary,
      workloads: workloadsOut,
    };

    const jsonPath = path.join(opts.outDir, 'results.json');
    fs.writeFileSync(jsonPath, JSON.stringify(report, null, 2) + '\n', 'utf8');

    const md = [];
    md.push(`# Blood v0.0.28 vs bmoon Multi-Target Benchmark (${opts.mode})`);
    md.push('');
    md.push(`- Git SHA: \`${envInfo.git_sha}\``);
    md.push(`- CPU: \`${envInfo.cpu_model}\` (${envInfo.cpu_cores} cores), OS: \`${envInfo.os_platform} ${envInfo.os_release}\`, Node: \`${envInfo.node_version}\``);
    md.push(`- Official Blood: \`${bloodInfo.version || bloodInfo.status}\``);
    md.push(`- Overall Status: **${report.overall_status}** (${summary.workloads_passed}/${summary.workloads_total} workloads PASS)`);
    md.push('');
    md.push('## Build Time & Artifact Size');
    md.push('');
    md.push('| Target | Status | Build (ms) | Artifact Size (KiB) | Flags |');
    md.push('|---|---|---:|---:|---|');
    for (const t of TARGET_ORDER) {
      const m = targetMeta[t] || {};
      md.push(
        `| ${m.label || t} | ${m.status || 'N/A'} | ${m.build_ms != null ? m.build_ms.toFixed(1) : 'N/A'} | ${m.artifact_bytes != null ? (m.artifact_bytes / 1024).toFixed(1) : 'N/A'} | \`${m.flags || '-'}\` |`,
      );
    }
    md.push('');
    md.push('## Execution Median (ms, ABBA Interleaved, Fresh Process)');
    md.push('');
    md.push('| Workload | Status | Blood (ms) | bmoon native (ms) | Blood/bmoon (%) | Handwritten (ms) | bmoon wasm-gc (ms) | bmoon js (ms) | seed 1!=42 |');
    md.push('|---|---|---:|---:|---:|---:|---:|---:|---|');
    for (const [name, w] of Object.entries(workloadsOut)) {
      const t = w.targets;
      md.push(
        `| ${name} | ${w.status} | ${t.blood_native?.median_ms != null ? t.blood_native.median_ms.toFixed(2) : t.blood_native?.status || 'N/A'} | ${t.bmoon_native?.median_ms?.toFixed(2) ?? 'N/A'} | ${w.ratios.blood_over_bmoon_native_pct != null ? `**${w.ratios.blood_over_bmoon_native_pct.toFixed(1)}%**` : 'N/A'} | ${t.handwritten_native?.median_ms?.toFixed(2) ?? 'N/A'} | ${t.bmoon_wasm_gc?.median_ms?.toFixed(2) ?? 'N/A'} | ${t.bmoon_js?.median_ms?.toFixed(2) ?? 'N/A'} | ${w.verification.negative_control_seed1_ne_seed42 ? 'PASS' : 'FAIL'} |`,
      );
    }
    md.push('');
    const mdPath = path.join(opts.outDir, 'summary.md');
    fs.writeFileSync(mdPath, md.join('\n') + '\n', 'utf8');

    console.log(md.join('\n'));
    console.log(`PERF_BLOOD_VS_BMOON mode=${opts.mode} status=${report.overall_status} out=${jsonPath}`);
    if (failures.length > 0) {
      console.error(`PERF_BLOOD_VS_BMOON_FAILURES: ${failures.join(', ')}`);
      process.exit(1);
    }
  } finally {
    fs.rmSync(workDir, { recursive: true, force: true });
  }
}

main();
