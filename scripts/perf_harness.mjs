#!/usr/bin/env node
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { generateCorpus } from '../bench/perf/gen_corpus.mjs';
import {
  captureEnvironment,
  computeStats,
  hashDirectory,
  hasUsrBinTime,
  runTimedCommand,
  validateRunResult,
  validateStageProfile,
} from './perf_lib.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');

function parseArgs(argv) {
  const args = argv.slice(2);
  const mode = args[0] || 'smoke';
  const opts = {
    mode,
    outDir: path.join(os.tmpdir(), 'bmoon-perf-out'),
    seed: 20261230,
    bloodDir: '',
    hemeDir: '',
    pinnedBmoonDir: '',
    baseJson: '',
    candJson: '',
  };
  for (let i = 1; i < args.length; i++) {
    const a = args[i];
    if (a === '--out') opts.outDir = path.resolve(args[++i]);
    else if (a === '--seed') opts.seed = parseInt(args[++i], 10);
    else if (a === '--blood-dir') opts.bloodDir = path.resolve(args[++i]);
    else if (a === '--heme-dir') opts.hemeDir = path.resolve(args[++i]);
    else if (a === '--pinned-bmoon-dir') opts.pinnedBmoonDir = path.resolve(args[++i]);
    else if (a === '--base') opts.baseJson = path.resolve(args[++i]);
    else if (a === '--cand') opts.candJson = path.resolve(args[++i]);
  }
  return opts;
}

function findBuiltJs(pkgRelPath) {
  const base = path.join(REPO_ROOT, '_build', 'js', 'release', 'build', pkgRelPath);
  if (!fs.existsSync(base)) return null;
  const entries = fs.readdirSync(base);
  const js = entries.find((e) => e.endsWith('.js'));
  return js ? path.join(base, js) : null;
}

function buildReleaseTools() {
  const b1 = runTimedCommand('moon', ['build', 'tools/bmoon_cli', '--target', 'js', '--release'], { cwd: REPO_ROOT });
  const b2 = runTimedCommand('moon', ['build', 'bench/perf/pipeline_bench', '--target', 'js', '--release'], { cwd: REPO_ROOT });
  if (b1.exit_code !== 0) throw new Error(`build tools/bmoon_cli failed: ${b1.stderr}`);
  if (b2.exit_code !== 0) throw new Error(`build bench/perf/pipeline_bench failed: ${b2.stderr}`);
  const cliJs = findBuiltJs('tools/bmoon_cli');
  const pipeJs = findBuiltJs('bench/perf/pipeline_bench');
  if (!cliJs || !pipeJs) {
    throw new Error(`could not locate built JS artifacts: cli=${cliJs} pipe=${pipeJs}`);
  }
  return { cliJs, pipeJs, buildCliMs: b1.elapsed_ms, buildPipeMs: b2.elapsed_ms };
}

function runMinimalBaseline(cliJs, workDir) {
  const srcDir = path.join(REPO_ROOT, 'tests', 'fixtures', 'general', 'single_file');
  const outDir = path.join(workDir, 'minimal_single_file');
  fs.rmSync(outDir, { recursive: true, force: true });
  const env = {
    ...process.env,
    BMOON_CLI_CMD: 'transpile',
    BMOON_CLI_INPUT: srcDir,
    BMOON_CLI_OUT: outDir,
    BMOON_CLI_FORMAT: 'json',
    BMOON_CLI_MODULE: 'demo/minimal',
    BMOON_CLI_RUNTIME_PATH: REPO_ROOT,
    BMOON_CLI_COMPAT: 'generic',
    BMOON_CLI_PROD: '0',
    BMOON_CLI_FORCE: '1',
  };
  const tr = runTimedCommand(process.execPath, [cliJs], { cwd: REPO_ROOT, env });
  const chk = runTimedCommand('moon', ['check', '--target', 'native'], { cwd: outDir });
  const bld = runTimedCommand('moon', ['build', '--target', 'native', '--release'], { cwd: outDir });
  const tst = runTimedCommand('moon', ['test', '-v', '--target', 'native', '--release'], { cwd: outDir });
  const passed = tr.exit_code === 0 && chk.exit_code === 0 && bld.exit_code === 0 && tst.exit_code === 0;
  return {
    name: 'minimal_general_blood_single_file',
    status: passed ? 'PASS' : 'FAIL',
    input: 'tests/fixtures/general/single_file/main.blood',
    expected: 'sum_pair(19, 23) == 42, factorial(5) == 120 (1/1 native release test PASS)',
    commands: {
      transpile: `node ${path.relative(REPO_ROOT, cliJs)} (BMOON_CLI_CMD=transpile)`,
      check: 'moon check --target native',
      build: 'moon build --target native --release',
      test: 'moon test -v --target native --release',
    },
    transpile_ms: tr.elapsed_ms,
    check_ms: chk.elapsed_ms,
    build_ms: bld.elapsed_ms,
    test_ms: tst.elapsed_ms,
    test_stdout_tail: tst.stdout.trim().split('\n').slice(-4).join(' | '),
  };
}

function runPipelineBench(pipeJs, inputDir, { compat = 'generic', warmup, iters, expectedMeta }) {
  const env = {
    ...process.env,
    BMOON_PERF_INPUT: inputDir,
    BMOON_PERF_MODE: 'normal',
    BMOON_PERF_COMPAT: compat,
    BMOON_PERF_WARMUP: String(warmup),
    BMOON_PERF_ITERS: String(iters),
  };
  const res = runTimedCommand(process.execPath, ['--expose-gc', pipeJs], { cwd: REPO_ROOT, env });
  if (res.exit_code !== 0) {
    return {
      status: 'FAIL',
      exit_code: res.exit_code,
      stderr: res.stderr.slice(-500),
    };
  }
  let parsed;
  try {
    const line = res.stdout.trim().split('\n').pop();
    parsed = JSON.parse(line);
  } catch (e) {
    return { status: 'FAIL', exit_code: res.exit_code, error: `malformed JSON stdout: ${String(e)}` };
  }
  const st = computeStats(parsed.samples_ms);
  const rssMib = res.peak_rss_mib ?? parsed.peak_rss_mib;
  const linesPerSec = st ? parsed.input_lines / (st.median / 1000) : null;
  const mibPerSec = st ? (parsed.input_bytes / (1024 * 1024)) / (st.median / 1000) : null;
  const outInRatio = parsed.input_bytes > 0 ? parsed.output_bytes / parsed.input_bytes : null;

  const rec = {
    exit_code: res.exit_code,
    input_files: parsed.input_files,
    input_lines: parsed.input_lines,
    input_bytes: parsed.input_bytes,
    input_sha256: parsed.input_sha256,
    emitted_files: parsed.emitted_files,
    output_lines: parsed.output_lines,
    output_bytes: parsed.output_bytes,
    output_sha256: parsed.output_sha256,
    output_input_ratio: outInRatio,
    deterministic: parsed.deterministic,
    errors: parsed.errors,
    warmup,
    iters,
    median_ms: st ? st.median : null,
    p95_ms: st ? st.p95 : null,
    min_ms: st ? st.min : null,
    max_ms: st ? st.max : null,
    stddev_ms: st ? st.stddev : null,
    cv_pct: st ? st.cv_pct : null,
    lines_per_sec: linesPerSec,
    mib_per_sec: mibPerSec,
    peak_rss_mib: rssMib,
    memory: parsed.memory || null,
    raw_samples_ms: parsed.samples_ms,
  };
  const v = validateRunResult(rec, {
    input_sha256: expectedMeta?.input_sha256,
    min_emitted_files: 1,
    requireRss: true,
    requireNonEmptyOutput: true,
  });
  return {
    ...rec,
    status: v.status,
    validation_errors: v.errors,
    corpus_meta: expectedMeta || null,
  };
}

function runStageProfileSeparate(pipeJs, inputDir, iters, warmup = 1) {
  const env = {
    ...process.env,
    BMOON_PERF_INPUT: inputDir,
    BMOON_PERF_MODE: 'stage_profile',
    BMOON_PERF_WARMUP: String(warmup),
    BMOON_PERF_ITERS: String(iters),
  };
  const res = runTimedCommand(process.execPath, [pipeJs], { cwd: REPO_ROOT, env });
  if (res.exit_code !== 0) {
    return { status: 'FAIL', exit_code: res.exit_code, stderr: res.stderr.slice(-400) };
  }
  let parsed;
  try {
    parsed = JSON.parse(res.stdout.trim().split('\n').pop());
  } catch (e) {
    return { status: 'FAIL', exit_code: res.exit_code, error: `malformed stage_profile JSON: ${String(e)}` };
  }
  const stageNames = ['lex_ms', 'parse_ms', 'analyze_ms', 'lower_ms', 'emit_ms'];
  const medians = {};
  let sumMedians = 0;
  for (const k of stageNames) {
    const s = computeStats(parsed.stages?.[k]);
    medians[k] = s ? s.median : null;
    if (s && s.median > 0) sumMedians += s.median;
  }
  const v = validateStageProfile({ stage_medians_ms: medians });
  const shares = {};
  for (const k of stageNames) {
    shares[k.replace('_ms', '_pct')] =
      v.status === 'PASS' && sumMedians > 0 ? (medians[k] / sumMedians) * 100 : null;
  }
  return {
    status: v.status,
    validation_errors: v.errors,
    note: 'Measured in separate profiling process (parse_ms includes internal @blood.parse lexing); never mixed with normal total-time runs.',
    warmup: parsed.warmup,
    iters: parsed.iters,
    total_tokens: parsed.total_tokens,
    total_modules: parsed.total_modules,
    rss_mib: res.peak_rss_mib ?? parsed.rss_mib,
    stage_medians_ms: medians,
    stage_shares_pct: shares,
    raw_stages: parsed.stages,
  };
}

function runCliFreshProcessSeries(cmd, makeArgs, makeEnv, outDir, { warmup, iters, inputLines, inputBytes, inputSha256 }) {
  const samplesMs = [];
  const rssSamples = [];
  let firstHash = null;
  let deterministic = true;
  let outInfo = null;
  let failCount = 0;

  for (let w = 0; w < warmup; w++) {
    fs.rmSync(outDir, { recursive: true, force: true });
    const r = runTimedCommand(cmd, makeArgs(), { cwd: REPO_ROOT, env: makeEnv() });
    if (r.exit_code !== 0) {
      return { status: 'FAIL', exit_code: r.exit_code, stderr: r.stderr.slice(-500) };
    }
  }

  for (let i = 0; i < iters; i++) {
    fs.rmSync(outDir, { recursive: true, force: true });
    const r = runTimedCommand(cmd, makeArgs(), { cwd: REPO_ROOT, env: makeEnv() });
    if (r.exit_code !== 0) {
      failCount += 1;
      continue;
    }
    samplesMs.push(r.elapsed_ms);
    if (r.peak_rss_mib !== null) rssSamples.push(r.peak_rss_mib);
    const hd = hashDirectory(outDir);
    if (firstHash === null) {
      firstHash = hd.sha256;
      outInfo = hd;
    } else if (hd.sha256 !== firstHash) {
      deterministic = false;
    }
  }

  const st = computeStats(samplesMs);
  const rssSt = rssSamples.length > 0 ? computeStats(rssSamples) : null;
  const peakRss = rssSt ? rssSt.max : null;
  const linesPerSec = st ? inputLines / (st.median / 1000) : null;
  const mibPerSec = st ? (inputBytes / (1024 * 1024)) / (st.median / 1000) : null;

  const rec = {
    exit_code: failCount === 0 && samplesMs.length === iters ? 0 : 1,
    warmup,
    iters,
    fail_count: failCount,
    input_lines: inputLines,
    input_bytes: inputBytes,
    input_sha256: inputSha256 || null,
    emitted_files: outInfo ? outInfo.file_count : 0,
    output_lines: outInfo ? outInfo.total_lines : 0,
    output_bytes: outInfo ? outInfo.total_bytes : 0,
    output_sha256: firstHash,
    output_input_ratio: outInfo && inputBytes > 0 ? outInfo.total_bytes / inputBytes : null,
    deterministic,
    median_ms: st ? st.median : null,
    p95_ms: st ? st.p95 : null,
    min_ms: st ? st.min : null,
    max_ms: st ? st.max : null,
    stddev_ms: st ? st.stddev : null,
    cv_pct: st ? st.cv_pct : null,
    lines_per_sec: linesPerSec,
    mib_per_sec: mibPerSec,
    peak_rss_mib: peakRss,
    raw_samples_ms: samplesMs,
    raw_rss_mib: rssSamples,
  };
  const v = validateRunResult(rec, {
    input_sha256: inputSha256,
    min_emitted_files: 1,
    requireRss: hasUsrBinTime(),
  });
  return { ...rec, status: v.status, validation_errors: v.errors };
}

function measureDownstreamMoon(genDir, runTests) {
  const chk = runTimedCommand('moon', ['check', '--target', 'native'], { cwd: genDir });
  const bld = chk.exit_code === 0
    ? runTimedCommand('moon', ['build', '--target', 'native', '--release'], { cwd: genDir })
    : { exit_code: -1, elapsed_ms: null, peak_rss_mib: null };
  const tst = runTests && bld.exit_code === 0
    ? runTimedCommand('moon', ['test', '--target', 'native', '--release'], { cwd: genDir })
    : null;
  const ok = chk.exit_code === 0 && bld.exit_code === 0 && (!runTests || (tst && tst.exit_code === 0));
  return {
    status: ok ? 'PASS' : 'FAIL',
    moon_check_ms: chk.elapsed_ms,
    moon_check_rss_mib: chk.peak_rss_mib,
    moon_build_release_ms: bld.elapsed_ms,
    moon_build_release_rss_mib: bld.peak_rss_mib,
    moon_test_release_ms: tst ? tst.elapsed_ms : null,
    moon_test_release_rss_mib: tst ? tst.peak_rss_mib : null,
  };
}

function runFailureCases(cliJs) {
  const fixtures = [
    { name: 'parse_err', expectedCode: 'BM1002' },
    { name: 'cycle_err', expectedCode: 'BM2003' },
    { name: 'collision_err', expectedCode: 'BM2004' },
  ];
  const results = [];
  for (const fx of fixtures) {
    const src = path.join(REPO_ROOT, 'tests', 'fixtures', 'general', fx.name);
    const env = {
      ...process.env,
      BMOON_CLI_CMD: 'report',
      BMOON_CLI_INPUT: src,
      BMOON_CLI_FORMAT: 'json',
      BMOON_CLI_COMPAT: 'generic',
    };
    const r = runTimedCommand(process.execPath, [cliJs], { cwd: REPO_ROOT, env });
    let diagHit = false;
    try {
      const parsed = JSON.parse(r.stdout.trim());
      diagHit = parsed.status === 'error' && parsed.diagnostics.some((d) => d.code === fx.expectedCode);
    } catch {
      diagHit = false;
    }
    results.push({
      name: fx.name,
      expected_code: fx.expectedCode,
      exit_code: r.exit_code,
      elapsed_ms: r.elapsed_ms,
      status: r.exit_code !== 0 && diagHit ? 'PASS' : 'FAIL',
    });
  }
  return results;
}

function runCompareMode(basePath, candPath) {
  const base = JSON.parse(fs.readFileSync(basePath, 'utf8'));
  const cand = JSON.parse(fs.readFileSync(candPath, 'utf8'));
  const rows = [];
  for (const [k, bRec] of Object.entries(base.pipeline_in_memory || {})) {
    const cRec = (cand.pipeline_in_memory || {})[k];
    if (!bRec || !cRec || !bRec.median_ms || !cRec.median_ms) continue;
    const deltaPct = ((cRec.median_ms - bRec.median_ms) / bRec.median_ms) * 100;
    const speedup = bRec.median_ms / cRec.median_ms;
    rows.push({
      key: k,
      base_ms: bRec.median_ms,
      cand_ms: cRec.median_ms,
      delta_pct: deltaPct,
      speedup_x: speedup,
      hash_match: bRec.output_sha256 === cRec.output_sha256,
    });
  }
  console.log(JSON.stringify({ mode: 'compare', base_sha: base.env?.git_sha, cand_sha: cand.env?.git_sha, rows }, null, 2));
}

function formatSummaryMarkdown(report) {
  const lines = [];
  lines.push(`# bmoon Transpilation Performance Report (${report.mode})`);
  lines.push('');
  lines.push(`- Git SHA: \`${report.env.git_sha}\``);
  lines.push(`- CPU: \`${report.env.cpu_model}\` (${report.env.cpu_cores} cores), OS: \`${report.env.os_platform} ${report.env.os_release}\`, Node: \`${report.env.node_version}\``);
  lines.push(`- Negative self-tests: **${report.neg_tests.status}**`);
  lines.push(`- Minimal generic Blood baseline: **${report.minimal_baseline.status}** (transpile=${report.minimal_baseline.transpile_ms.toFixed(1)} ms, check=${report.minimal_baseline.check_ms.toFixed(1)} ms, build=${report.minimal_baseline.build_ms.toFixed(1)} ms, test=${report.minimal_baseline.test_ms.toFixed(1)} ms)`);
  lines.push('');
  lines.push('## In-Memory Pipeline (`@pipeline.compile_project`)');
  lines.push('');
  lines.push('| Case | Status | Lines | Median (ms) | p95 (ms) | Lines/s | MiB/s | RSS (MiB) | Out/In | Det |');
  lines.push('|---|---|---:|---:|---:|---:|---:|---:|---:|---|');
  for (const [k, r] of Object.entries(report.pipeline_in_memory)) {
    lines.push(
      `| ${k} | ${r.status} | ${r.input_lines ?? '-'} | ${r.median_ms ? r.median_ms.toFixed(2) : '-'} | ${r.p95_ms ? r.p95_ms.toFixed(2) : '-'} | ${r.lines_per_sec ? Math.round(r.lines_per_sec) : '-'} | ${r.mib_per_sec ? r.mib_per_sec.toFixed(2) : '-'} | ${r.peak_rss_mib ? r.peak_rss_mib.toFixed(1) : '-'} | ${r.output_input_ratio ? r.output_input_ratio.toFixed(2) : '-'} | ${r.deterministic ? 'YES' : 'NO'} |`,
    );
  }
  lines.push('');
  lines.push('## Memory / RSS & GC Diagnostics (`--expose-gc`)');
  lines.push('');
  lines.push('| Case | Before RSS | Peak RSS | After-GC RSS | Peak HeapUsed | After-GC HeapUsed | Peak HeapTotal | Peak External | GC |');
  lines.push('|---|---:|---:|---:|---:|---:|---:|---:|---|');
  for (const [k, r] of Object.entries(report.pipeline_in_memory)) {
    const m = r.memory;
    if (!m) continue;
    lines.push(
      `| ${k} | ${m.before_rss_mib.toFixed(1)} | ${m.peak_rss_mib.toFixed(1)} | ${m.after_gc_rss_mib.toFixed(1)} | ${m.peak_heap_used_mib.toFixed(1)} | ${m.after_gc_heap_used_mib.toFixed(1)} | ${m.peak_heap_total_mib.toFixed(1)} | ${m.peak_external_mib.toFixed(1)} | ${m.gc_exposed ? 'YES' : 'NO'} |`,
    );
  }
  if (report.memory_sweep && Object.keys(report.memory_sweep).length > 0) {
    lines.push('');
    lines.push('### Iteration Memory Sweep (`warmup=0`, Fresh Process per Sweep Point)');
    lines.push('');
    lines.push('| Sweep Point | Status | Peak RSS (MiB) | After-GC RSS (MiB) | Peak HeapUsed (MiB) | After-GC HeapUsed (MiB) | Median (ms) |');
    lines.push('|---|---|---:|---:|---:|---:|---:|');
    for (const [k, r] of Object.entries(report.memory_sweep)) {
      const m = r.memory;
      lines.push(
        `| ${k} | ${r.status} | ${m ? m.peak_rss_mib.toFixed(1) : '-'} | ${m ? m.after_gc_rss_mib.toFixed(1) : '-'} | ${m ? m.peak_heap_used_mib.toFixed(1) : '-'} | ${m ? m.after_gc_heap_used_mib.toFixed(1) : '-'} | ${r.median_ms ? r.median_ms.toFixed(2) : '-'} |`,
      );
    }
  }
  lines.push('');
  lines.push('## 10x Scale Time Ratios (In-Memory Pipeline)');
  lines.push('');
  for (const [k, v] of Object.entries(report.scale_ratios_10x || {})) {
    lines.push(`- \`${k}\`: **${v !== null ? v.toFixed(2) + 'x' : 'NOT_RUN'}**`);
  }
  lines.push('');
  lines.push('## Prebuilt CLI End-to-End (Fresh Process: Read -> Transpile -> Write)');
  lines.push('');
  lines.push('| Case | Status | Median (ms) | p95 (ms) | Lines/s | RSS (MiB) |');
  lines.push('|---|---|---:|---:|---:|---:|');
  for (const [k, r] of Object.entries(report.cli_prebuilt)) {
    lines.push(
      `| ${k} | ${r.status} | ${r.median_ms ? r.median_ms.toFixed(2) : '-'} | ${r.p95_ms ? r.p95_ms.toFixed(2) : '-'} | ${r.lines_per_sec ? Math.round(r.lines_per_sec) : '-'} | ${r.peak_rss_mib ? r.peak_rss_mib.toFixed(1) : '-'} |`,
    );
  }
  lines.push('');
  lines.push('## Wrapper CLI (`scripts/bmoon.mjs` via `moon run`)');
  lines.push('');
  for (const [k, r] of Object.entries(report.cli_wrapper || {})) {
    lines.push(`- \`${k}\`: status=${r.status}, median=${r.median_ms ? r.median_ms.toFixed(2) + ' ms' : '-'}, rss=${r.peak_rss_mib ? r.peak_rss_mib.toFixed(1) + ' MiB' : '-'}`);
  }
  lines.push('');
  lines.push('## Separate Stage-by-Stage Profile (Not Mixed With Normal Runs)');
  lines.push('');
  for (const [k, p] of Object.entries(report.stage_profiles || {})) {
    if (p.status !== 'PASS') {
      lines.push(`- \`${k}\`: ${p.status}`);
      continue;
    }
    const parts = Object.entries(p.stage_medians_ms).map(
      ([st, ms]) => `${st.replace('_ms', '')}=${ms.toFixed(2)}ms (${p.stage_shares_pct[st.replace('_ms', '_pct')].toFixed(1)}%)`,
    );
    lines.push(`- \`${k}\`: ${parts.join(', ')}`);
  }
  lines.push('');
  lines.push('## Downstream Generated Code (`moon check` / `build --release` / `test --release`)');
  lines.push('');
  for (const [k, d] of Object.entries(report.downstream_moon || {})) {
    lines.push(`- \`${k}\`: status=${d.status}, check=${d.moon_check_ms?.toFixed(1) ?? '-'}ms, build=${d.moon_build_release_ms?.toFixed(1) ?? '-'}ms, test=${d.moon_test_release_ms?.toFixed(1) ?? 'NOT_RUN'}ms`);
  }
  lines.push('');
  lines.push('## Provisional Target Evaluation (Informational — Not CI Gate)');
  lines.push('');
  lines.push('- Provisional targets: `>= 100,000 lines/s`, `RSS <= 256 MiB`, `10x scale ratio <= 15x`.');
  lines.push('- Long-term reference: `>= 1,000,000 lines/s`, `RSS <= 100 MiB`, `10x scale ratio <= 11x`.');
  return lines.join('\n') + '\n';
}

function main() {
  const opts = parseArgs(process.argv);
  if (opts.mode === 'compare') {
    if (!opts.baseJson || !opts.candJson) {
      console.error('Usage: perf_harness.mjs compare --base <base.json> --cand <cand.json>');
      process.exit(2);
    }
    runCompareMode(opts.baseJson, opts.candJson);
    return;
  }

  fs.mkdirSync(opts.outDir, { recursive: true });
  const envInfo = captureEnvironment(REPO_ROOT);

  // 1. Run negative control self-tests
  const negRes = spawnSync(process.execPath, [path.join(REPO_ROOT, 'scripts', 'perf_neg_tests.mjs')], {
    cwd: REPO_ROOT,
    encoding: 'utf8',
  });
  if (negRes.status !== 0) {
    console.error(negRes.stdout);
    console.error(negRes.stderr);
    process.exit(1);
  }

  // 2. Build release tools
  const tools = buildReleaseTools();

  const workDir = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-perf-work-'));
  try {
    const isFull = opts.mode === 'full';
    const scales = isFull ? [1000, 10000, 100000] : [1000, 10000];
    const topologies = ['single_file', 'many_files', 'dep_dag'];
    const pipeWarmup = isFull ? 3 : 1;
    const pipeIters = isFull ? 20 : 3;
    const cliWarmup = isFull ? 3 : 1;
    const cliIters = isFull ? 20 : 3;

    const minimalBaseline = runMinimalBaseline(tools.cliJs, workDir);
    const failureCases = runFailureCases(tools.cliJs);

    const corpusMeta = {};
    const pipelineResults = {};
    const cliPrebuiltResults = {};
    const cliWrapperResults = {};
    const stageProfiles = {};
    const downstreamMoon = {};

    for (const lines of scales) {
      for (const topo of topologies) {
        const key = `${topo}_${lines}`;
        const srcDir = path.join(workDir, 'corpus', key);
        const meta = generateCorpus({ outDir: srcDir, lines, topology: topo, seed: opts.seed });
        corpusMeta[key] = meta;

        // In-memory pipeline benchmark
        pipelineResults[key] = runPipelineBench(tools.pipeJs, srcDir, {
          compat: 'generic',
          warmup: pipeWarmup,
          iters: pipeIters,
          expectedMeta: meta,
        });

        // Prebuilt CLI end-to-end fresh process benchmark
        const cliOut = path.join(workDir, 'out_cli', key);
        const actualCliIters = lines >= 100000 && !isFull ? 1 : cliIters;
        cliPrebuiltResults[key] = runCliFreshProcessSeries(
          process.execPath,
          () => [tools.cliJs],
          () => ({
            ...process.env,
            BMOON_CLI_CMD: 'transpile',
            BMOON_CLI_INPUT: srcDir,
            BMOON_CLI_OUT: cliOut,
            BMOON_CLI_FORMAT: 'json',
            BMOON_CLI_MODULE: `perf/${key}`,
            BMOON_CLI_RUNTIME_PATH: REPO_ROOT,
            BMOON_CLI_COMPAT: 'generic',
            BMOON_CLI_PROD: '0',
            BMOON_CLI_FORCE: '1',
          }),
          cliOut,
          { warmup: cliWarmup, iters: actualCliIters, inputLines: meta.actual_lines, inputBytes: meta.actual_bytes, inputSha256: meta.input_sha256 },
        );

        // Wrapper CLI (`scripts/bmoon.mjs`) on 1k single_file (and 10k single_file in full)
        if (topo === 'single_file' && (lines === 1000 || (isFull && lines === 10000))) {
          const wrapOut = path.join(workDir, 'out_wrap', key);
          cliWrapperResults[key] = runCliFreshProcessSeries(
            process.execPath,
            () => [path.join(REPO_ROOT, 'scripts', 'bmoon.mjs'), 'transpile', srcDir, '-o', wrapOut, '--module', `perf/${key}`, '--force', '--json'],
            () => ({ ...process.env }),
            wrapOut,
            { warmup: 1, iters: isFull ? 5 : 2, inputLines: meta.actual_lines, inputBytes: meta.actual_bytes, inputSha256: meta.input_sha256 },
          );
        }

        // Separate stage profile (never mixed with normal total-time)
        if (lines === 10000 || (isFull && lines === 100000 && topo === 'single_file')) {
          stageProfiles[key] = runStageProfileSeparate(tools.pipeJs, srcDir, isFull ? 5 : 2, isFull ? 2 : 1);
        }

        // Downstream moon check / build --release / test --release (on 1k and 10k single_file/dep_dag)
        if (lines <= 10000 && (topo === 'single_file' || topo === 'dep_dag')) {
          downstreamMoon[key] = measureDownstreamMoon(cliOut, lines === 1000);
        }
      }
    }

    // Compute 10x scale time ratios
    const scaleRatios = {};
    for (const topo of topologies) {
      const r1k = pipelineResults[`${topo}_1000`];
      const r10k = pipelineResults[`${topo}_10000`];
      const r100k = pipelineResults[`${topo}_100000`];
      scaleRatios[`${topo}_10k_over_1k`] = r1k?.median_ms && r10k?.median_ms ? r10k.median_ms / r1k.median_ms : null;
      scaleRatios[`${topo}_100k_over_10k`] = r10k?.median_ms && r100k?.median_ms ? r100k.median_ms / r10k.median_ms : null;
    }

    // Iteration memory sweep (warmup=0, separate fresh processes) to separate live heap vs V8 RSS retention
    const memorySweep = {};
    const sweepScale = isFull ? 100000 : 10000;
    const sweepKey = `single_file_${sweepScale}`;
    const sweepSrc = path.join(workDir, 'corpus', sweepKey);
    const sweepMeta = corpusMeta[sweepKey];
    for (const n of isFull ? [1, 5, 20, 50] : [1, 5, 20]) {
      memorySweep[`${sweepKey}_iters_${n}`] = runPipelineBench(tools.pipeJs, sweepSrc, {
        compat: 'generic',
        warmup: 0,
        iters: n,
        expectedMeta: sweepMeta,
      });
    }

    // Optional blood-browser-js compat series + check_heme_compat.mjs
    let compatSeries = { status: 'NOT_RUN', reason: '--blood-dir not provided' };
    if (opts.bloodDir && !fs.existsSync(opts.bloodDir)) {
      compatSeries = { status: 'FAIL', reason: `--blood-dir does not exist: ${opts.bloodDir}` };
    } else if (opts.bloodDir && fs.existsSync(opts.bloodDir)) {
      const jsSrc = path.join(opts.bloodDir, 'pkg', 'engine', 'js');
      const pipeCompat = runPipelineBench(tools.pipeJs, jsSrc, {
        compat: 'blood-browser-js',
        warmup: pipeWarmup,
        iters: isFull ? 10 : 2,
      });
      let hemeCheck = { status: 'NOT_RUN', reason: '--heme-dir or --pinned-bmoon-dir not provided' };
      if (opts.hemeDir && opts.pinnedBmoonDir) {
        const hcOut = path.join(opts.outDir, 'heme_compat_report.json');
        const hc = runTimedCommand(
          process.execPath,
          [
            path.join(REPO_ROOT, 'scripts', 'check_heme_compat.mjs'),
            '--candidate-dir', REPO_ROOT,
            '--pinned-bmoon-dir', opts.pinnedBmoonDir,
            '--heme-dir', opts.hemeDir,
            '--blood-dir', opts.bloodDir,
            '--out-json', hcOut,
          ],
          { cwd: REPO_ROOT },
        );
        hemeCheck = {
          status: hc.exit_code === 0 ? 'PASS' : 'FAIL',
          exit_code: hc.exit_code,
          elapsed_ms: hc.elapsed_ms,
        };
      }
      compatSeries = {
        status: pipeCompat.status === 'PASS' && hemeCheck.status !== 'FAIL' ? 'PASS' : 'FAIL',
        pipeline_in_memory: pipeCompat,
        heme_compat_check: hemeCheck,
      };
    }

    const report = {
      schema_version: '1.0.0',
      mode: opts.mode,
      env: envInfo,
      tools_build_ms: { cli: tools.buildCliMs, pipeline_bench: tools.buildPipeMs },
      neg_tests: { status: 'PASS', stdout: negRes.stdout.trim() },
      minimal_baseline: minimalBaseline,
      failure_cases: failureCases,
      corpus_meta: corpusMeta,
      pipeline_in_memory: pipelineResults,
      memory_sweep: memorySweep,
      scale_ratios_10x: scaleRatios,
      cli_prebuilt: cliPrebuiltResults,
      cli_wrapper: cliWrapperResults,
      stage_profiles: stageProfiles,
      downstream_moon: downstreamMoon,
      blood_browser_compat: compatSeries,
    };

    const rawPath = path.join(opts.outDir, 'raw_results.json');
    const mdPath = path.join(opts.outDir, 'summary.md');
    fs.writeFileSync(rawPath, JSON.stringify(report, null, 2) + '\n', 'utf8');
    fs.writeFileSync(mdPath, formatSummaryMarkdown(report), 'utf8');
    console.log(fs.readFileSync(mdPath, 'utf8'));

    // Enforce correctness gates (never provisional perf targets)
    const failures = [];
    if (minimalBaseline.status !== 'PASS') failures.push('minimal_baseline');
    for (const fc of failureCases) if (fc.status !== 'PASS') failures.push(`failure_case:${fc.name}`);
    for (const [k, r] of Object.entries(pipelineResults)) if (r.status !== 'PASS') failures.push(`pipeline:${k}`);
    for (const [k, r] of Object.entries(cliPrebuiltResults)) if (r.status !== 'PASS') failures.push(`cli_prebuilt:${k}`);
    for (const [k, r] of Object.entries(cliWrapperResults)) if (r.status !== 'PASS') failures.push(`cli_wrapper:${k}`);
    for (const [k, p] of Object.entries(stageProfiles)) if (p.status !== 'PASS') failures.push(`stage_profile:${k}`);
    for (const [k, d] of Object.entries(downstreamMoon)) if (d.status !== 'PASS') failures.push(`downstream:${k}`);
    if (compatSeries.status === 'FAIL') failures.push('blood_browser_compat');

    if (failures.length > 0) {
      console.error(`PERF_HARNESS status=FAIL failures=${failures.join(',')}`);
      process.exit(1);
    }
    console.log(`PERF_HARNESS status=PASS mode=${opts.mode} raw=${rawPath}`);
  } finally {
    fs.rmSync(workDir, { recursive: true, force: true });
  }
}

main();
