#!/usr/bin/env node
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { generateCorpus } from '../bench/perf/gen_corpus.mjs';
import {
  captureEnvironment,
  computeCorpusDigest,
  computeStats,
  runTimedCommand,
  validateRunResult,
  verifyAbbaCaseIntegrity,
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
    exit_code: r.exit_code,
    elapsed_ms: mode === 'normal' ? parsed.samples_ms[0] : null,
    samples_ms: parsed.samples_ms || null,
    stages: parsed.stages || null,
    peak_rss_mib: r.peak_rss_mib ?? parsed.peak_rss_mib ?? null,
    input_lines: parsed.input_lines ?? null,
    input_bytes: parsed.input_bytes ?? null,
    input_sha256: parsed.input_sha256 ?? null,
    output_sha256: parsed.output_sha256 ?? null,
    output_bytes: parsed.output_bytes ?? null,
    emitted_files: parsed.emitted_files ?? null,
    deterministic: parsed.deterministic ?? null,
    errors: parsed.errors ?? null,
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
      { key: 'single_file_1000', topo: 'single_file', lines: 1000, blocks: 10, aaBlocks: 5, warmup: 2, procWarmup: 1 },
      { key: 'single_file_10000', topo: 'single_file', lines: 10000, blocks: 10, aaBlocks: 10, warmup: 2, procWarmup: 1 },
      { key: 'many_files_10000', topo: 'many_files', lines: 10000, blocks: 10, aaBlocks: 5, warmup: 2, procWarmup: 1 },
      { key: 'dep_dag_10000', topo: 'dep_dag', lines: 10000, blocks: 10, aaBlocks: 5, warmup: 2, procWarmup: 1 },
      { key: 'single_file_100000', topo: 'single_file', lines: 100000, blocks: 2, aaBlocks: 2, warmup: 1, procWarmup: 0 },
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
    const corpusSha256 = computeCorpusDigest(corpusMeta, opts.seed);
    const failures = [];

    // 1. Per-case A/A Noise Floor Check (base vs base, balanced ABBA)
    const aaNoiseFloorByCase = {};
    for (const c of cases) {
      const aaSrc = path.join(fixturesDir, c.key);
      const aaRaw = runAbbaObjects(
        () => runPipeSample(basePipeJs, baseWorktree, aaSrc, { warmup: c.procWarmup, iters: 1 }),
        () => runPipeSample(basePipeJs, baseWorktree, aaSrc, { warmup: c.procWarmup, iters: 1 }),
        { warmup: c.warmup, blocks: c.aaBlocks },
      );
      const aaIntegrity = verifyAbbaCaseIntegrity(
        `aa:${c.key}`,
        corpusMeta[c.key].input_sha256,
        aaRaw.samplesA,
        aaRaw.samplesB,
        aaRaw.order,
      );
      if (!aaIntegrity.ok) {
        failures.push(...aaIntegrity.errors);
      }
      const aaA = computeStats(aaRaw.samplesA.map((s) => s.elapsed_ms));
      const aaB = computeStats(aaRaw.samplesB.map((s) => s.elapsed_ms));
      const noiseDeltaPct =
        aaA && aaB && aaA.median > 0 ? Math.abs(((aaB.median - aaA.median) / aaA.median) * 100) : null;
      aaNoiseFloorByCase[c.key] = {
        case_key: c.key,
        integrity_ok: aaIntegrity.ok,
        bit_identical_output: aaIntegrity.bit_identical_output,
        output_sha256: aaIntegrity.output_sha256,
        order: aaRaw.order,
        a1_median_ms: aaA ? aaA.median : null,
        a2_median_ms: aaB ? aaB.median : null,
        a1_cv_pct: aaA ? aaA.cv_pct : null,
        a2_cv_pct: aaB ? aaB.cv_pct : null,
        noise_delta_pct: noiseDeltaPct,
        raw_a1_ms: aaRaw.samplesA.map((s) => s.elapsed_ms),
        raw_a2_ms: aaRaw.samplesB.map((s) => s.elapsed_ms),
      };
    }
    const aaNoiseFloor = aaNoiseFloorByCase.single_file_10000;

    // 2. A/B ABBA Interleaved Comparisons (base vs candidate)
    const abResults = {};
    for (const c of cases) {
      const srcDir = path.join(fixturesDir, c.key);
      const abba = runAbbaObjects(
        () => runPipeSample(basePipeJs, baseWorktree, srcDir, { warmup: c.procWarmup, iters: 1 }),
        () => runPipeSample(candPipeJs, REPO_ROOT, srcDir, { warmup: c.procWarmup, iters: 1 }),
        { warmup: c.warmup, blocks: c.blocks },
      );
      const integrity = verifyAbbaCaseIntegrity(
        c.key,
        corpusMeta[c.key].input_sha256,
        abba.samplesA,
        abba.samplesB,
        abba.order,
      );
      if (!integrity.ok) {
        failures.push(...integrity.errors);
      }

      const baseMs = abba.samplesA.map((s) => s.elapsed_ms);
      const candMs = abba.samplesB.map((s) => s.elapsed_ms);
      const baseRss = abba.samplesA.map((s) => s.peak_rss_mib).filter((x) => x !== null);
      const candRss = abba.samplesB.map((s) => s.peak_rss_mib).filter((x) => x !== null);
      const stBase = computeStats(baseMs);
      const stCand = computeStats(candMs);
      const stBaseRss = computeStats(baseRss);
      const stCandRss = computeStats(candRss);

      const caseNoisePct = aaNoiseFloorByCase[c.key]?.noise_delta_pct ?? aaNoiseFloor?.noise_delta_pct ?? null;
      const speedupX = stBase && stCand && stCand.median > 0 ? stBase.median / stCand.median : null;
      const deltaPct = stBase && stCand && stBase.median > 0 ? ((stCand.median - stBase.median) / stBase.median) * 100 : null;
      const exceedsNoise = deltaPct !== null && caseNoisePct !== null ? Math.abs(deltaPct) > caseNoisePct : false;

      abResults[c.key] = {
        input_lines: corpusMeta[c.key].actual_lines,
        input_sha256: corpusMeta[c.key].input_sha256,
        integrity_ok: integrity.ok,
        integrity_errors: integrity.errors,
        bit_identical_output: integrity.bit_identical_output,
        output_sha256: integrity.output_sha256,
        base_output_sha256: integrity.base_output_sha256,
        cand_output_sha256: integrity.cand_output_sha256,
        case_aa_noise_pct: caseNoisePct,
        order: abba.order,
        base: {
          count: stBase ? stBase.count : 0,
          median_ms: stBase ? stBase.median : null,
          p95_ms: stBase ? stBase.p95 : null,
          cv_pct: stBase ? stBase.cv_pct : null,
          lines_per_sec: stBase ? corpusMeta[c.key].actual_lines / (stBase.median / 1000) : null,
          peak_rss_mib: stBaseRss ? stBaseRss.median : null,
          raw_samples_ms: baseMs,
        },
        candidate: {
          count: stCand ? stCand.count : 0,
          median_ms: stCand ? stCand.median : null,
          p95_ms: stCand ? stCand.p95 : null,
          cv_pct: stCand ? stCand.cv_pct : null,
          lines_per_sec: stCand ? corpusMeta[c.key].actual_lines / (stCand.median / 1000) : null,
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
      const rec = {
        exit_code: r.exit_code,
        input_lines: r.input_lines,
        input_sha256: r.input_sha256,
        emitted_files: r.emitted_files,
        output_bytes: r.output_bytes,
        output_sha256: r.output_sha256,
        errors: r.errors,
        count: st ? st.count : 0,
        median_ms: st ? st.median : null,
        p95_ms: st ? st.p95 : null,
        cv_pct: st ? st.cv_pct : null,
        lines_per_sec: st ? r.input_lines / (st.median / 1000) : null,
        mib_per_sec: st ? (r.input_bytes / (1024 * 1024)) / (st.median / 1000) : null,
        peak_rss_mib: r.peak_rss_mib,
        deterministic: r.deterministic,
        raw_samples_ms: r.samples_ms,
      };
      const v = validateRunResult(rec, {
        input_sha256: corpusMeta[k].input_sha256,
        requireInputHash: true,
        requireOutputHash: true,
        requireRss: true,
        requireNonEmptyOutput: true,
        requireDeterministic: true,
        min_emitted_files: 1,
      });
      if (v.status !== 'PASS') {
        failures.push(`cand_full20:${k}:${v.errors.join(';')}`);
      }
      candFull20[k] = { ...rec, validation_status: v.status, validation_errors: v.errors };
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
      schema_version: 2,
      status: failures.length === 0 ? 'PASS' : 'FAIL',
      failures,
      environment: envInfo,
      toolchain: {
        node_version: envInfo.node_version,
        moon_version: envInfo.moon_version,
        os_platform: envInfo.os_platform,
        os_release: envInfo.os_release,
        arch: envInfo.arch,
        cpu_model: envInfo.cpu_model,
        cpu_cores: envInfo.cpu_cores,
        total_mem_mib: envInfo.total_mem_mib,
        ci_runner: envInfo.ci_runner,
      },
      base_sha: baseSha,
      candidate_sha: candSha,
      seed: opts.seed,
      corpus_sha256: corpusSha256,
      aa_noise_floor: aaNoiseFloor,
      aa_noise_floor_by_case: aaNoiseFloorByCase,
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
    md.push(`- Corpus SHA-256: \`${corpusSha256}\` (seed=${opts.seed})`);
    md.push(`- CPU: \`${envInfo.cpu_model}\` (${envInfo.cpu_cores} cores), OS: \`${envInfo.os_platform} ${envInfo.os_release}\`, Node: \`${envInfo.node_version}\``);
    md.push(`- A/A Noise Floor (\`single_file_10000\`, n=20+20): A1=${aaNoiseFloor.a1_median_ms?.toFixed(2) ?? 'N/A'}ms (CV ${aaNoiseFloor.a1_cv_pct?.toFixed(2) ?? 'N/A'}%), A2=${aaNoiseFloor.a2_median_ms?.toFixed(2) ?? 'N/A'}ms (CV ${aaNoiseFloor.a2_cv_pct?.toFixed(2) ?? 'N/A'}%), **|delta| = ${aaNoiseFloor.noise_delta_pct?.toFixed(2) ?? 'N/A'}%**`);
    md.push('');
    md.push('## ABBA Interleaved Comparison (Same Runner, Fresh Process)');
    md.push('');
    md.push('| Case | n | Base Median (ms) | Cand Median (ms) | Speedup | Delta (%) | Case A/A (%) | Exceeds Noise | Base RSS (MiB) | Cand RSS (MiB) | Bit-Identical |');
    md.push('|---|---:|---:|---:|---:|---:|---:|---|---:|---:|---|');
    for (const [k, r] of Object.entries(abResults)) {
      md.push(
        `| ${k} | ${r.base.count} | ${r.base.median_ms?.toFixed(2) ?? 'N/A'} | ${r.candidate.median_ms?.toFixed(2) ?? 'N/A'} | **${r.speedup_x?.toFixed(2) ?? 'N/A'}x** | ${r.delta_pct?.toFixed(1) ?? 'N/A'}% | ${r.case_aa_noise_pct?.toFixed(2) ?? 'N/A'}% | ${r.exceeds_aa_noise ? 'YES' : 'NO'} | ${r.base.peak_rss_mib?.toFixed(1) ?? 'N/A'} | ${r.candidate.peak_rss_mib?.toFixed(1) ?? 'N/A'} | ${r.bit_identical_output ? 'YES' : 'NO'} |`,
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
