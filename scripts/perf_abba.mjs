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
  runTimedCommand,
} from './perf_lib.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');

function parseArgs(argv) {
  const opts = {
    baseRef: 'origin/main',
    outDir: path.join(os.tmpdir(), 'bmoon-perf-abba-out'),
    seed: 20261230,
  };
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--base-ref') opts.baseRef = argv[++i];
    else if (a === '--out') opts.outDir = path.resolve(argv[++i]);
    else if (a === '--seed') opts.seed = parseInt(argv[++i], 10);
    else throw new Error(`Unknown option: ${a}`);
  }
  return opts;
}

function runAbbaObjects(fnA, fnB, { warmup = 2, blocks = 10 } = {}) {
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

function findBuiltPipeJs(repoDir) {
  const base = path.join(repoDir, '_build', 'js', 'release', 'build', 'bench', 'perf', 'pipeline_bench');
  if (!fs.existsSync(base)) return null;
  const js = fs.readdirSync(base).find((e) => e.endsWith('.js'));
  return js ? path.join(base, js) : null;
}

function buildPipeBench(repoDir) {
  const r = runTimedCommand('moon', ['build', 'bench/perf/pipeline_bench', '--target', 'js', '--release'], { cwd: repoDir });
  if (r.exit_code !== 0) {
    throw new Error(`moon build pipeline_bench failed in ${repoDir}:\n${r.stdout}\n${r.stderr}`);
  }
  const pipeJs = findBuiltPipeJs(repoDir);
  if (!pipeJs) throw new Error(`pipeline_bench js artifact not found in ${repoDir}`);
  return pipeJs;
}

function runPipeSample(pipeJs, repoDir, srcDir, { warmup = 1, iters = 1, mode = 'normal' } = {}) {
  const env = {
    ...process.env,
    BMOON_PERF_INPUT: srcDir,
    BMOON_PERF_MODE: mode,
    BMOON_PERF_COMPAT: 'generic',
    BMOON_PERF_WARMUP: String(warmup),
    BMOON_PERF_ITERS: String(iters),
  };
  const r = runTimedCommand(process.execPath, [pipeJs], { cwd: repoDir, env });
  if (r.exit_code !== 0) {
    throw new Error(`pipeline_bench failed (${pipeJs}): ${r.stderr.slice(-500)}`);
  }
  const parsed = JSON.parse(r.stdout.trim().split('\n').pop());
  return {
    elapsed_ms: mode === 'normal' ? parsed.samples_ms[0] : null,
    samples_ms: parsed.samples_ms || null,
    stages: parsed.stages || null,
    peak_rss_mib: r.peak_rss_mib ?? parsed.peak_rss_mib ?? null,
    input_lines: parsed.input_lines ?? null,
    input_bytes: parsed.input_bytes ?? null,
    input_sha256: parsed.input_sha256 ?? null,
    output_sha256: parsed.output_sha256 ?? null,
    output_bytes: parsed.output_bytes ?? null,
    deterministic: parsed.deterministic ?? null,
  };
}

function gitSha(repoDir, ref = 'HEAD') {
  const r = spawnSync('git', ['rev-parse', ref], { cwd: repoDir, encoding: 'utf8' });
  if (r.status !== 0) throw new Error(`git rev-parse ${ref} failed: ${r.stderr}`);
  return r.stdout.trim();
}

function main() {
  const opts = parseArgs(process.argv);
  fs.mkdirSync(opts.outDir, { recursive: true });
  const envInfo = captureEnvironment(REPO_ROOT);
  const candSha = gitSha(REPO_ROOT, 'HEAD');
  const baseSha = gitSha(REPO_ROOT, opts.baseRef);

  const workDir = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-abba-work-'));
  const baseWorktree = path.join(workDir, 'base_wt');
  const fixturesDir = path.join(workDir, 'fixtures');

  const wtAdd = spawnSync('git', ['worktree', 'add', '--detach', baseWorktree, baseSha], {
    cwd: REPO_ROOT,
    encoding: 'utf8',
  });
  if (wtAdd.status !== 0) {
    throw new Error(`git worktree add failed: ${wtAdd.stderr}`);
  }

  try {
    const basePipeJs = buildPipeBench(baseWorktree);
    const candPipeJs = buildPipeBench(REPO_ROOT);

    const cases = [
      { key: 'single_file_1000', topo: 'single_file', lines: 1000, blocks: 10, warmup: 2, procWarmup: 1 },
      { key: 'single_file_10000', topo: 'single_file', lines: 10000, blocks: 10, warmup: 2, procWarmup: 1 },
      { key: 'many_files_10000', topo: 'many_files', lines: 10000, blocks: 10, warmup: 2, procWarmup: 1 },
      { key: 'dep_dag_10000', topo: 'dep_dag', lines: 10000, blocks: 10, warmup: 2, procWarmup: 1 },
      { key: 'single_file_100000', topo: 'single_file', lines: 100000, blocks: 2, warmup: 1, procWarmup: 0 },
    ];

    const corpusMeta = {};
    for (const c of cases) {
      const dir = path.join(fixturesDir, c.key);
      corpusMeta[c.key] = generateCorpus({ outDir: dir, lines: c.lines, topology: c.topo, seed: opts.seed });
    }
    // Also generate 100k many_files and dep_dag for candidate 20-sample full evaluation
    for (const extra of [
      { key: 'many_files_100000', topo: 'many_files', lines: 100000 },
      { key: 'dep_dag_100000', topo: 'dep_dag', lines: 100000 },
    ]) {
      const dir = path.join(fixturesDir, extra.key);
      corpusMeta[extra.key] = generateCorpus({ outDir: dir, lines: extra.lines, topology: extra.topo, seed: opts.seed });
    }

    // 1. A/A Noise Floor Check on single_file_10000 (base vs base)
    const aaSrc = path.join(fixturesDir, 'single_file_10000');
    const aaRaw = runAbbaObjects(
      () => runPipeSample(basePipeJs, baseWorktree, aaSrc, { warmup: 1, iters: 1 }),
      () => runPipeSample(basePipeJs, baseWorktree, aaSrc, { warmup: 1, iters: 1 }),
      { warmup: 2, blocks: 10 },
    );
    const aaA = computeStats(aaRaw.samplesA.map((s) => s.elapsed_ms));
    const aaB = computeStats(aaRaw.samplesB.map((s) => s.elapsed_ms));
    const aaNoiseDeltaPct = Math.abs(((aaB.median - aaA.median) / aaA.median) * 100);
    const aaNoiseFloor = {
      case_key: 'single_file_10000',
      order: aaRaw.order,
      a1_median_ms: aaA.median,
      a2_median_ms: aaB.median,
      a1_cv_pct: aaA.cv_pct,
      a2_cv_pct: aaB.cv_pct,
      noise_delta_pct: aaNoiseDeltaPct,
      raw_a1_ms: aaRaw.samplesA.map((s) => s.elapsed_ms),
      raw_a2_ms: aaRaw.samplesB.map((s) => s.elapsed_ms),
    };

    // 2. A/B ABBA Interleaved Comparisons (base vs candidate)
    const abResults = {};
    const failures = [];
    for (const c of cases) {
      const srcDir = path.join(fixturesDir, c.key);
      const abba = runAbbaObjects(
        () => runPipeSample(basePipeJs, baseWorktree, srcDir, { warmup: c.procWarmup, iters: 1 }),
        () => runPipeSample(candPipeJs, REPO_ROOT, srcDir, { warmup: c.procWarmup, iters: 1 }),
        { warmup: c.warmup, blocks: c.blocks },
      );
      const baseMs = abba.samplesA.map((s) => s.elapsed_ms);
      const candMs = abba.samplesB.map((s) => s.elapsed_ms);
      const baseRss = abba.samplesA.map((s) => s.peak_rss_mib).filter((x) => x !== null);
      const candRss = abba.samplesB.map((s) => s.peak_rss_mib).filter((x) => x !== null);
      const stBase = computeStats(baseMs);
      const stCand = computeStats(candMs);
      const stBaseRss = computeStats(baseRss);
      const stCandRss = computeStats(candRss);

      const baseHashes = new Set(abba.samplesA.map((s) => s.output_sha256));
      const candHashes = new Set(abba.samplesB.map((s) => s.output_sha256));
      const bitIdentical =
        baseHashes.size === 1 && candHashes.size === 1 && [...baseHashes][0] === [...candHashes][0];
      if (!bitIdentical) failures.push(`hash_mismatch:${c.key}`);

      const speedupX = stBase.median / stCand.median;
      const deltaPct = ((stCand.median - stBase.median) / stBase.median) * 100;
      const exceedsNoise = Math.abs(deltaPct) > aaNoiseDeltaPct;

      abResults[c.key] = {
        input_lines: corpusMeta[c.key].actual_lines,
        input_sha256: corpusMeta[c.key].input_sha256,
        bit_identical_output: bitIdentical,
        output_sha256: [...candHashes][0] ?? null,
        order: abba.order,
        base: {
          count: stBase.count,
          median_ms: stBase.median,
          p95_ms: stBase.p95,
          cv_pct: stBase.cv_pct,
          lines_per_sec: corpusMeta[c.key].actual_lines / (stBase.median / 1000),
          peak_rss_mib: stBaseRss ? stBaseRss.median : null,
          raw_samples_ms: baseMs,
        },
        candidate: {
          count: stCand.count,
          median_ms: stCand.median,
          p95_ms: stCand.p95,
          cv_pct: stCand.cv_pct,
          lines_per_sec: corpusMeta[c.key].actual_lines / (stCand.median / 1000),
          peak_rss_mib: stCandRss ? stCandRss.median : null,
          raw_samples_ms: candMs,
        },
        speedup_x: speedupX,
        delta_pct: deltaPct,
        exceeds_aa_noise: exceedsNoise,
      };
    }

    // 3. Candidate 20-sample full measurements (100k x 3 topologies + 10k/1k scale ratios)
    const candFull20 = {};
    for (const k of ['single_file_1000', 'single_file_10000', 'single_file_100000', 'many_files_10000', 'many_files_100000', 'dep_dag_10000', 'dep_dag_100000']) {
      const srcDir = path.join(fixturesDir, k);
      const r = runPipeSample(candPipeJs, REPO_ROOT, srcDir, { warmup: 3, iters: 20, mode: 'normal' });
      const st = computeStats(r.samples_ms);
      candFull20[k] = {
        input_lines: r.input_lines,
        count: st.count,
        median_ms: st.median,
        p95_ms: st.p95,
        cv_pct: st.cv_pct,
        lines_per_sec: r.input_lines / (st.median / 1000),
        mib_per_sec: (r.input_bytes / (1024 * 1024)) / (st.median / 1000),
        peak_rss_mib: r.peak_rss_mib,
        output_sha256: r.output_sha256,
        deterministic: r.deterministic,
        raw_samples_ms: r.samples_ms,
      };
    }
    const candScaleRatios = {
      single_file_10k_over_1k: candFull20.single_file_10000.median_ms / candFull20.single_file_1000.median_ms,
      single_file_100k_over_10k: candFull20.single_file_100000.median_ms / candFull20.single_file_10000.median_ms,
      many_files_100k_over_10k: candFull20.many_files_100000.median_ms / candFull20.many_files_10000.median_ms,
      dep_dag_100k_over_10k: candFull20.dep_dag_100000.median_ms / candFull20.dep_dag_10000.median_ms,
    };

    // 4. Separate stage profile on candidate single_file_10000 and single_file_100000
    const candStageProfiles = {};
    for (const k of ['single_file_10000', 'single_file_100000']) {
      const srcDir = path.join(fixturesDir, k);
      const sp = runPipeSample(candPipeJs, REPO_ROOT, srcDir, { warmup: 2, iters: 5, mode: 'stage_profile' });
      const medians = {};
      let sum = 0;
      for (const s of ['lex_ms', 'parse_ms', 'analyze_ms', 'lower_ms', 'emit_ms']) {
        const st = computeStats(sp.stages[s]);
        medians[s] = st.median;
        sum += st.median;
      }
      const shares = {};
      for (const [s, v] of Object.entries(medians)) {
        shares[s.replace('_ms', '_pct')] = sum > 0 ? (v / sum) * 100 : null;
      }
      candStageProfiles[k] = { stage_medians_ms: medians, stage_shares_pct: shares };
    }

    const report = {
      schema_version: 1,
      status: failures.length === 0 ? 'PASS' : 'FAIL',
      failures,
      environment: envInfo,
      base_sha: baseSha,
      candidate_sha: candSha,
      aa_noise_floor: aaNoiseFloor,
      abba_comparisons: abResults,
      candidate_full_20: candFull20,
      candidate_scale_ratios: candScaleRatios,
      candidate_stage_profiles: candStageProfiles,
    };

    const jsonPath = path.join(opts.outDir, 'abba_results.json');
    fs.writeFileSync(jsonPath, JSON.stringify(report, null, 2) + '\n', 'utf8');

    const md = [];
    md.push('# bmoon Same-Runner ABBA Optimization Report');
    md.push('');
    md.push(`- Base SHA: \`${baseSha}\``);
    md.push(`- Candidate SHA: \`${candSha}\``);
    md.push(`- CPU: \`${envInfo.cpu_model}\` (${envInfo.cpu_cores} cores), OS: \`${envInfo.os_platform} ${envInfo.os_release}\``);
    md.push(`- A/A Noise Floor (\`single_file_10000\`, n=20+20): A1=${aaA.median.toFixed(2)}ms (CV ${aaA.cv_pct.toFixed(2)}%), A2=${aaB.median.toFixed(2)}ms (CV ${aaB.cv_pct.toFixed(2)}%), **|delta| = ${aaNoiseDeltaPct.toFixed(2)}%**`);
    md.push('');
    md.push('## ABBA Interleaved Comparison (Same Runner, Fresh Process)');
    md.push('');
    md.push('| Case | n | Base Median (ms) | Cand Median (ms) | Speedup | Delta (%) | Exceeds A/A Noise | Base RSS (MiB) | Cand RSS (MiB) | Bit-Identical |');
    md.push('|---|---:|---:|---:|---:|---:|---|---:|---:|---|');
    for (const [k, r] of Object.entries(abResults)) {
      md.push(
        `| ${k} | ${r.base.count} | ${r.base.median_ms.toFixed(2)} | ${r.candidate.median_ms.toFixed(2)} | **${r.speedup_x.toFixed(2)}x** | ${r.delta_pct.toFixed(1)}% | ${r.exceeds_aa_noise ? 'YES' : 'NO'} | ${r.base.peak_rss_mib?.toFixed(1) ?? 'N/A'} | ${r.candidate.peak_rss_mib?.toFixed(1) ?? 'N/A'} | ${r.bit_identical_output ? 'YES' : 'NO'} |`,
      );
    }
    md.push('');
    md.push('## Candidate Full 20-Sample Measurements (Warmup=3, Iters=20)');
    md.push('');
    md.push('| Case | Lines | Median (ms) | p95 (ms) | Lines/s | MiB/s | RSS (MiB) | Det |');
    md.push('|---|---:|---:|---:|---:|---:|---:|---|');
    for (const [k, r] of Object.entries(candFull20)) {
      md.push(
        `| ${k} | ${r.input_lines} | ${r.median_ms.toFixed(2)} | ${r.p95_ms.toFixed(2)} | **${Math.round(r.lines_per_sec)}** | ${r.mib_per_sec.toFixed(2)} | ${r.peak_rss_mib?.toFixed(1) ?? 'N/A'} | ${r.deterministic ? 'YES' : 'NO'} |`,
      );
    }
    md.push('');
    md.push('## Candidate 10x Scale Time Ratios');
    md.push('');
    for (const [k, v] of Object.entries(candScaleRatios)) {
      md.push(`- \`${k}\`: **${v.toFixed(2)}x**`);
    }
    md.push('');
    md.push('## Candidate Separate Stage Profiles');
    md.push('');
    for (const [k, sp] of Object.entries(candStageProfiles)) {
      const parts = Object.entries(sp.stage_medians_ms).map(
        ([st, ms]) => `${st.replace('_ms', '')}=${ms.toFixed(2)}ms (${sp.stage_shares_pct[st.replace('_ms', '_pct')].toFixed(1)}%)`,
      );
      md.push(`- \`${k}\`: ${parts.join(', ')}`);
    }
    const mdPath = path.join(opts.outDir, 'abba_summary.md');
    fs.writeFileSync(mdPath, md.join('\n') + '\n', 'utf8');
    console.log(md.join('\n'));
    console.log(`PERF_ABBA status=${report.status} out=${jsonPath}`);
    if (failures.length > 0) {
      console.error(`PERF_ABBA_FAILURES: ${failures.join(', ')}`);
      process.exit(1);
    }
  } finally {
    spawnSync('git', ['worktree', 'remove', '--force', baseWorktree], { cwd: REPO_ROOT, encoding: 'utf8' });
    fs.rmSync(workDir, { recursive: true, force: true });
  }
}

main();
