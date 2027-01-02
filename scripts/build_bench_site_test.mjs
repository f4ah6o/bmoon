#!/usr/bin/env node
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { buildBenchSite } from './build_bench_site.mjs';
import {
  buildHistorySegments,
  computeSpeedRatioPct,
  computeTimeRatio,
  evaluateOfficialBloodWorkload,
  hasOptimizationOnOffData,
  isHistoryComparable,
  summarizeOfficialBlood,
  summarizeMooncakes,
  evaluateMooncakesPairRow,
} from '../bench/site/metrics.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');

function makeSampleResult(sha, ts, ratio = 112.5, cpuModel = 'Test CPU') {
  return {
    schema_version: '1.0.0',
    suite: 'blood_vs_bmoon_overflow_safe',
    mode: 'smoke',
    overall_status: 'PASS',
    environment: {
      git_sha: sha,
      timestamp_utc: ts,
      cpu_model: cpuModel,
      moon_version: 'moon 0.1.20261218',
    },
    inputs: {
      blood_workloads_sha256: '27f0004195974d161659fa0abea4cd611adfc21dc422d44dd80f2e0d0dac97f0',
    },
    summary: {
      workloads_total: 6,
      workloads_passed: 6,
      geomean_blood_over_bmoon_native_pct: ratio,
      geomean_handwritten_over_bmoon_native_pct: 98.4,
      geomean_wasm_gc_over_bmoon_native_x: 1.85,
      geomean_js_over_bmoon_native_x: 2.35,
    },
    targets: {
      blood_native: { version: 'blood 0.0.28' },
    },
    workloads: {},
  };
}

test('Zero-CDN invariant: static site files contain no external HTTP/HTTPS asset URLs', () => {
  const siteDir = path.join(REPO_ROOT, 'bench', 'site');
  for (const name of ['index.html', 'styles.css', 'app.js', 'metrics.mjs']) {
    const content = fs.readFileSync(path.join(siteDir, name), 'utf8');
    // Allow only the standard W3C SVG XML namespace URI (not a network/CDN request)
    const withoutSvgNs = content.replaceAll('http://www.w3.org/2000/svg', '');
    assert.equal(
      /https?:\/\//i.test(withoutSvgNs),
      false,
      `${name} must not reference external http(s):// CDN URLs`,
    );
  }
});

test('ratio direction: speed ratio (%) is baseline/bmoon*100 and time ratio (x) is inverse bmoon/baseline', () => {
  // Blood takes 10 ms, bmoon takes 5 ms -> bmoon is 200% speed (2x faster), time ratio 0.5x
  assert.equal(computeSpeedRatioPct(10, 5), 200);
  assert.equal(computeTimeRatio(5, 10), 0.5);
  // Blood takes 4 ms, bmoon takes 8 ms -> bmoon is 50% speed, time ratio 2.0x
  assert.equal(computeSpeedRatioPct(4, 8), 50);
  assert.equal(computeTimeRatio(8, 4), 2);
  // Invalid / zero / negative inputs return null (never NaN/Infinity/0)
  assert.equal(computeSpeedRatioPct(10, 0), null);
  assert.equal(computeSpeedRatioPct(null, 5), null);
  assert.equal(computeTimeRatio(5, 0), null);
});

test('paired denominator: Official Blood uses abba_blood_vs_bmoon.bmoon_native_paired_median_ms before rounding', () => {
  const workload = {
    status: 'PASS',
    verification: {
      seed1_all_match: true,
      seed42_all_match: true,
      boundary_all_match: true,
      negative_control_seed1_ne_seed42: true,
    },
    abba_blood_vs_bmoon: {
      order: ['A', 'B', 'B', 'A'],
      blood_median_ms: 2.9469015,
      bmoon_native_paired_median_ms: 3.5777039999999998,
    },
    targets: {
      blood_native: { median_ms: 2.9469015 },
      // Deliberately different unpaired median; must NOT be used as denominator
      bmoon_native: { median_ms: 3.288563 },
    },
    ratios: {
      blood_over_bmoon_native_pct: 99.9,
    },
  };

  const res = evaluateOfficialBloodWorkload('array_stencil', workload);
  assert.equal(res.verified, true);
  assert.equal(res.paired, true);
  assert.equal(res.ratio_source, 'abba_paired');
  assert.equal(res.bmoon_paired_ms, 3.5777039999999998);
  const expectedPct = (2.9469015 / 3.5777039999999998) * 100;
  assert.ok(Math.abs(res.speed_ratio_pct - expectedPct) < 1e-12);
  assert.ok(Math.abs(res.time_ratio_x - (3.5777039999999998 / 2.9469015)) < 1e-12);
});

test('missing paired ABBA data (legacy): keeps stored ratio with provenance and leaves paired times null', () => {
  const legacyWorkload = {
    status: 'PASS',
    verification: {
      seed1_all_match: true,
      seed42_all_match: true,
      negative_control_seed1_ne_seed42: true,
    },
    targets: {
      blood_native: { median_ms: 5.0 },
      bmoon_native: { median_ms: 4.0 },
    },
    ratios: {
      blood_over_bmoon_native_pct: 94.5,
    },
  };

  const res = evaluateOfficialBloodWorkload('legacy_case', legacyWorkload);
  assert.equal(res.verified, true);
  assert.equal(res.paired, false);
  assert.equal(res.ratio_source, 'stored_legacy_ratio');
  assert.equal(res.blood_ms, null);
  assert.equal(res.bmoon_paired_ms, null);
  assert.equal(res.time_ratio_x, null);
  assert.equal(res.speed_ratio_pct, 94.5);
});

test('mismatch exclusion: workloads with non-PASS or verification failure get no speed ratio or geomean weight', () => {
  const run = {
    workloads: {
      good: {
        status: 'PASS',
        verification: { seed1_all_match: true, seed42_all_match: true, negative_control_seed1_ne_seed42: true },
        abba_blood_vs_bmoon: { blood_median_ms: 10, bmoon_native_paired_median_ms: 10 },
      },
      bad_seed: {
        status: 'PASS',
        verification: { seed1_all_match: false, seed42_all_match: true, negative_control_seed1_ne_seed42: true },
        abba_blood_vs_bmoon: { blood_median_ms: 100, bmoon_native_paired_median_ms: 1 },
      },
      bad_status: {
        status: 'FAIL',
        verification: { seed1_all_match: true, seed42_all_match: true, negative_control_seed1_ne_seed42: true },
        abba_blood_vs_bmoon: { blood_median_ms: 100, bmoon_native_paired_median_ms: 1 },
      },
    },
  };

  const sum = summarizeOfficialBlood(run);
  assert.equal(sum.total_count, 3);
  assert.equal(sum.verified_count, 1);
  assert.equal(sum.excluded_count, 2);
  // Geomean must be exactly 100% (only 'good' included; 10000% mismatched cases excluded)
  assert.ok(Math.abs(sum.geomean_speed_ratio_pct - 100) < 1e-12);
  const badSeedRow = sum.rows.find((r) => r.name === 'bad_seed');
  assert.equal(badSeedRow.verified, false);
  assert.equal(badSeedRow.speed_ratio_pct, null);
  assert.equal(badSeedRow.ratio_source, 'excluded_mismatch');
});

test('history compatibility: disconnects lines across condition changes and never plots missing values as 0', () => {
  const baseCond = {
    comparison_target: 'official_blood_v0_0_28',
    input_hash: 'hashA',
    target: 'bmoon_native',
    mode: 'full',
    method: 'abba_paired',
    cpu_model: 'AMD EPYC 7763',
    toolchain_version: 'moon 0.1 | blood 0.0.28',
  };
  const history = [
    { run_id: '1', geomean_blood_over_bmoon_native_pct: 90, condition: { ...baseCond } },
    { run_id: '2', geomean_blood_over_bmoon_native_pct: 95, condition: { ...baseCond } },
    // Missing value -> must NOT become 0, must split segment
    { run_id: '3', geomean_blood_over_bmoon_native_pct: null, condition: { ...baseCond } },
    { run_id: '4', geomean_blood_over_bmoon_native_pct: 98, condition: { ...baseCond } },
    // Different CPU -> must NOT connect to run 4
    { run_id: '5', geomean_blood_over_bmoon_native_pct: 102, condition: { ...baseCond, cpu_model: 'Intel Xeon 6973P-C' } },
    // Different mode -> must NOT connect to run 5
    { run_id: '6', geomean_blood_over_bmoon_native_pct: 105, condition: { ...baseCond, cpu_model: 'Intel Xeon 6973P-C', mode: 'smoke' } },
  ];

  assert.equal(isHistoryComparable(history[0], history[1]), true);
  assert.equal(isHistoryComparable(history[3], history[4]), false);

  const built = buildHistorySegments(history, (h) => h.geomean_blood_over_bmoon_native_pct);
  assert.equal(built.points[2].valid, false);
  assert.equal(built.points[2].value, null);
  assert.equal(built.segments.length, 4);
  assert.deepEqual(built.segments.map((s) => s.map((p) => p.entry.run_id)), [
    ['1', '2'],
    ['4'],
    ['5'],
    ['6'],
  ]);
  assert.equal(built.breaks.length, 2);
  assert.deepEqual(built.breaks[0].reasons, ['cpu_model']);
  assert.deepEqual(built.breaks[1].reasons, ['mode']);
});

test('optimization ON/OFF visibility: only enabled when both sides have measured data', () => {
  assert.equal(hasOptimizationOnOffData({}), false);
  assert.equal(hasOptimizationOnOffData({ optimization_comparison: { opt_on: { a: { median_ms: 5 } }, opt_off: {} } }), false);
  assert.equal(
    hasOptimizationOnOffData({
      optimization_comparison: {
        opt_on: { a: { median_ms: 5 } },
        opt_off: { a: { median_ms: 8 } },
      },
    }),
    true,
  );
});

test('fresh build writes static assets including metrics.mjs, .nojekyll, latest.json, history.json, and runs/<sha>.json', () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-site-test-'));
  try {
    const inPath = path.join(tmp, 'results.json');
    const outDir = path.join(tmp, 'site');
    const sha = 'a1b2c3d4e5f60718293a4b5c6d7e8f9012345678';
    fs.writeFileSync(inPath, JSON.stringify(makeSampleResult(sha, '2026-12-31T01:00:00Z')), 'utf8');

    const res = buildBenchSite({ inputPath: inPath, outDir, runId: 'run-1001', branch: 'main' });
    assert.equal(res.history_count, 1);
    for (const rel of ['index.html', 'styles.css', 'app.js', 'metrics.mjs', '.nojekyll', 'data/latest.json', 'data/history.json', `data/runs/${sha}.json`]) {
      assert.equal(fs.existsSync(path.join(outDir, rel)), true, `expected ${rel} to exist`);
    }
    const latest = JSON.parse(fs.readFileSync(path.join(outDir, 'data', 'latest.json'), 'utf8'));
    assert.equal(latest.run_id, 'run-1001');
    assert.equal(latest.git_sha, sha);
    const hist = JSON.parse(fs.readFileSync(path.join(outDir, 'data', 'history.json'), 'utf8'));
    assert.equal(hist[0].condition.cpu_model, 'Test CPU');
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

test('run_id idempotency: rebuilding with the same run_id does not duplicate history entries', () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-site-idem-'));
  try {
    const inPath = path.join(tmp, 'results.json');
    const out1 = path.join(tmp, 'site1');
    const out2 = path.join(tmp, 'site2');
    const sha = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    fs.writeFileSync(inPath, JSON.stringify(makeSampleResult(sha, '2026-12-31T02:00:00Z', 105.0)), 'utf8');

    buildBenchSite({ inputPath: inPath, outDir: out1, runId: 'run-dup', branch: 'main' });
    fs.writeFileSync(inPath, JSON.stringify(makeSampleResult(sha, '2026-12-31T02:00:00Z', 110.0)), 'utf8');
    const res2 = buildBenchSite({ inputPath: inPath, outDir: out2, existingDir: out1, runId: 'run-dup', branch: 'main' });

    assert.equal(res2.history_count, 1);
    const hist = JSON.parse(fs.readFileSync(path.join(out2, 'data', 'history.json'), 'utf8'));
    assert.equal(hist.length, 1);
    assert.equal(hist[0].geomean_blood_over_bmoon_native_pct, 110.0);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

test('late-arriving older run appends to history without overwriting newer latest.json', () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-site-late-'));
  try {
    const inNew = path.join(tmp, 'new.json');
    const inOld = path.join(tmp, 'old.json');
    const out1 = path.join(tmp, 'site1');
    const out2 = path.join(tmp, 'site2');
    const newSha = '2222222222222222222222222222222222222222';
    const oldSha = '1111111111111111111111111111111111111111';
    fs.writeFileSync(inNew, JSON.stringify(makeSampleResult(newSha, '2026-12-31T10:00:00Z', 115.0)), 'utf8');
    fs.writeFileSync(inOld, JSON.stringify(makeSampleResult(oldSha, '2026-12-31T08:00:00Z', 95.0)), 'utf8');

    buildBenchSite({ inputPath: inNew, outDir: out1, runId: 'run-new', branch: 'main' });
    const res2 = buildBenchSite({ inputPath: inOld, outDir: out2, existingDir: out1, runId: 'run-old', branch: 'main' });

    assert.equal(res2.history_count, 2);
    assert.equal(res2.latest_preserved_newer, true);
    const latest = JSON.parse(fs.readFileSync(path.join(out2, 'data', 'latest.json'), 'utf8'));
    assert.equal(latest.git_sha, newSha);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

test('history cap: trims oldest entries beyond maxHistory (200) and prunes old run snapshots', () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-site-cap-'));
  try {
    const existing = path.join(tmp, 'existing');
    const runsDir = path.join(existing, 'data', 'runs');
    fs.mkdirSync(runsDir, { recursive: true });
    const seeded = [];
    for (let i = 0; i < 204; i++) {
      const sha = String(i).padStart(40, '0');
      const ts = new Date(Date.UTC(2026, 0, 1, 0, i, 0)).toISOString();
      seeded.push({
        run_id: `seed-${i}`,
        git_sha: sha,
        short_sha: sha.slice(0, 8),
        timestamp_utc: ts,
        mode: 'full',
        overall_status: 'PASS',
      });
      fs.writeFileSync(path.join(runsDir, `${sha}.json`), '{}', 'utf8');
    }
    fs.writeFileSync(path.join(existing, 'data', 'history.json'), JSON.stringify(seeded), 'utf8');

    const inPath = path.join(tmp, 'results.json');
    const newSha = 'ffffffffffffffffffffffffffffffffffffffff';
    fs.writeFileSync(
      inPath,
      JSON.stringify(makeSampleResult(newSha, '2026-12-31T23:59:59Z', 120.0)),
      'utf8',
    );
    const outDir = path.join(tmp, 'out');
    const res = buildBenchSite({
      inputPath: inPath,
      outDir,
      existingDir: existing,
      runId: 'run-205',
      maxHistory: 200,
    });

    assert.equal(res.history_count, 200);
    const hist = JSON.parse(fs.readFileSync(path.join(outDir, 'data', 'history.json'), 'utf8'));
    assert.equal(hist.length, 200);
    assert.equal(hist[0].run_id, 'seed-5');
    assert.equal(hist[199].run_id, 'run-205');
    assert.equal(fs.existsSync(path.join(outDir, 'data', 'runs', `${'0'.padStart(40, '0')}.json`)), false);
    assert.equal(fs.existsSync(path.join(outDir, 'data', 'runs', `${newSha}.json`)), true);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

test('corrupt existing history.json recovers cleanly without crashing', () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-site-corrupt-'));
  try {
    const existing = path.join(tmp, 'existing');
    fs.mkdirSync(path.join(existing, 'data'), { recursive: true });
    fs.writeFileSync(path.join(existing, 'data', 'history.json'), '{not valid json', 'utf8');

    const inPath = path.join(tmp, 'results.json');
    const sha = 'cccccccccccccccccccccccccccccccccccccccc';
    fs.writeFileSync(inPath, JSON.stringify(makeSampleResult(sha, '2026-12-31T03:00:00Z')), 'utf8');
    const outDir = path.join(tmp, 'out');
    const res = buildBenchSite({ inputPath: inPath, outDir, existingDir: existing, runId: 'run-clean' });
    assert.equal(res.history_count, 1);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

test('partial failure preserves last-known-good Mooncakes & Official Blood data and distinguishes failure vs success timestamps', () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-site-partial-'));
  try {
    const bloodPath = path.join(tmp, 'blood.json');
    const mcPath = path.join(tmp, 'mc.json');
    fs.writeFileSync(bloodPath, JSON.stringify(makeSampleResult('aaaa1111aaaa1111aaaa1111aaaa1111aaaa1111', '2026-12-31T10:00:00.000Z')));
    fs.writeFileSync(mcPath, JSON.stringify({
      schema_version: 1,
      timestamp_utc: '2026-12-31T10:00:00.000Z',
      generator_sha: 'aaaa1111aaaa1111aaaa1111aaaa1111aaaa1111',
      pairs: [{ id: 'js_json_vs_core_json', verified: true, speed_ratio_pct: 86.2 }],
      excluded_candidates: [],
    }));

    const out1 = path.join(tmp, 'site1');
    buildBenchSite({ inputPath: bloodPath, mooncakesInputPath: mcPath, outDir: out1, runId: 'run-1' });

    // Simulate Mooncakes failing on run-2 while Official Blood succeeds
    const bloodPath2 = path.join(tmp, 'blood2.json');
    fs.writeFileSync(bloodPath2, JSON.stringify(makeSampleResult('bbbb2222bbbb2222bbbb2222bbbb2222bbbb2222', '2026-12-31T11:00:00Z')));
    const out2 = path.join(tmp, 'site2');
    const r2 = buildBenchSite({
      inputPath: bloodPath2,
      existingDir: out1,
      outDir: out2,
      mooncakesFailed: true,
      failureUtc: '2026-12-31T11:05:00Z',
      runId: 'run-2',
    });

    const mcPreserved = JSON.parse(fs.readFileSync(path.join(out2, 'data', 'mooncakes', 'latest.json'), 'utf8'));
    assert.equal(mcPreserved.pairs[0].id, 'js_json_vs_core_json');
    assert.equal(r2.publish_status.mooncakes.status, 'FAILED_PRESERVED_LAST_GOOD');
    assert.equal(r2.publish_status.mooncakes.last_success_utc, '2026-12-31T10:00:00.000Z');
    assert.equal(r2.publish_status.mooncakes.last_failure_utc, '2026-12-31T11:05:00Z');
    assert.equal(r2.publish_status.official_blood.status, 'OK');
    assert.equal(r2.publish_status.official_blood.last_success_utc, '2026-12-31T11:00:00Z');
    assert.equal(r2.publish_status.official_blood.last_failure_utc, null);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

test('late-arrival guard compares timestamps chronologically even with mixed fractional seconds', () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-site-ts-'));
  try {
    const newerPath = path.join(tmp, 'newer.json');
    const olderPath = path.join(tmp, 'older.json');
    fs.writeFileSync(newerPath, JSON.stringify(makeSampleResult('cccc3333cccc3333cccc3333cccc3333cccc3333', '2026-12-31T12:00:00.500Z')));
    fs.writeFileSync(olderPath, JSON.stringify(makeSampleResult('dddd4444dddd4444dddd4444dddd4444dddd4444', '2026-12-31T12:00:00Z')));

    const out1 = path.join(tmp, 'site1');
    buildBenchSite({ inputPath: newerPath, outDir: out1, runId: 'run-newer' });

    const out2 = path.join(tmp, 'site2');
    const r2 = buildBenchSite({ inputPath: olderPath, existingDir: out1, outDir: out2, runId: 'run-older' });
    assert.equal(r2.latest_preserved_newer, true);
    const latest = JSON.parse(fs.readFileSync(path.join(out2, 'data', 'latest.json'), 'utf8'));
    assert.equal(latest.git_sha, 'cccc3333cccc3333cccc3333cccc3333cccc3333');
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

test('bloodFailed preserves existing latest.json without inserting a phantom duplicate into history.json', () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-site-blood-fail-'));
  try {
    const bloodPath = path.join(tmp, 'blood.json');
    const mcPath = path.join(tmp, 'mc.json');
    fs.writeFileSync(bloodPath, JSON.stringify(makeSampleResult('aaaa1111aaaa1111aaaa1111aaaa1111aaaa1111', '2026-12-31T10:00:00.000Z')));
    fs.writeFileSync(mcPath, JSON.stringify({
      schema_version: 1,
      timestamp_utc: '2026-12-31T10:00:00.000Z',
      generator_sha: 'aaaa1111aaaa1111aaaa1111aaaa1111aaaa1111',
      pairs: [{ id: 'js_json_vs_core_json', verified: true, speed_ratio_pct: 86.2 }],
      excluded_candidates: [],
    }));
    const out1 = path.join(tmp, 'site1');
    buildBenchSite({ inputPath: bloodPath, mooncakesInputPath: mcPath, outDir: out1, runId: 'run-1' });

    const out2 = path.join(tmp, 'site2');
    const r2 = buildBenchSite({
      existingDir: out1,
      mooncakesInputPath: mcPath,
      outDir: out2,
      bloodFailed: true,
      failureUtc: '2026-12-31T11:00:00.000Z',
      runId: 'run-2-failed',
    });
    const hist = JSON.parse(fs.readFileSync(path.join(out2, 'data', 'history.json'), 'utf8'));
    assert.equal(hist.length, 1);
    assert.equal(hist[0].run_id, 'run-1');
    assert.equal(r2.publish_status.official_blood.status, 'FAILED_PRESERVED_LAST_GOOD');
    assert.equal(r2.publish_status.official_blood.last_success_utc, '2026-12-31T10:00:00.000Z');
    assert.equal(r2.publish_status.official_blood.last_failure_utc, '2026-12-31T11:00:00.000Z');
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

test('Pair 3 date comparison publishes through the site builder and renders in the Mooncakes dashboard view', async () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-site-pair3-'));
  try {
    const bloodPath = path.join(tmp, 'blood.json');
    const mcPath = path.join(tmp, 'mc.json');
    const sha = 'eeee5555eeee5555eeee5555eeee5555eeee5555';
    fs.writeFileSync(bloodPath, JSON.stringify(makeSampleResult(sha, '2026-12-31T10:00:00.000Z')));
    fs.writeFileSync(mcPath, JSON.stringify({
      schema_version: 1,
      timestamp_utc: '2026-12-31T10:00:00.000Z',
      generator_sha: sha,
      pairs: [
        { id: 'js_json_vs_core_json', domain: 'json', verified: true, status: 'PASS', speed_ratio_pct: 86.2, bmoon_module: 'js_json', mooncakes_package: 'moonbitlang/core/json', cases: [] },
        { id: 'js_regexp_vs_mooncakes_regexp', domain: 'regexp', verified: true, status: 'PASS', speed_ratio_pct: 104.5, bmoon_module: 'js_regexp', mooncakes_package: 'moonbitlang/regexp', cases: [] },
        {
          id: 'js_date_vs_x_time',
          domain: 'date',
          status: 'PASS',
          verified: true,
          bmoon_module: 'js_date',
          mooncakes_package: 'moonbitlang/x/time',
          mooncakes_version: '0.5.10',
          workload_label: 'ISO-8601 Parse & Format (18 cases: 10 valid, 8 invalid)',
          binary_sizes_bytes: { bmoon: 409600, mooncakes: 512000 },
          peak_rss_mib: { bmoon: 12.5, mooncakes: 13.25 },
          cases: [{
            name: 'ISO-8601 Parse & Format (18 cases: 10 valid, 8 invalid)',
            verified: true,
            batch_ops: 5400,
            mooncakes_median_ms: 11.0,
            bmoon_median_ms: 10.0,
            mooncakes_ns_per_op: 2037.0,
            bmoon_ns_per_op: 1851.9,
            speed_ratio_pct: 110.0,
            time_ratio_x: 0.91,
            samples_per_side: 6,
          }],
        },
      ],
      excluded_candidates: [],
      deferred_candidates: [
        {
          id: 'blood_pkg_cbor_vs_moonjson_cbor',
          bmoon_module: 'blood/pkg/cbor',
          mooncakes_package: 'moonbitstack/moonjson/cbor',
          status: 'DEFERRED',
          reason: 'generated MoonBit fails moon check with 391 errors',
          speed_ratio_pct: null,
          time_ratio_x: null,
        },
      ],
    }));
    const outDir = path.join(tmp, 'out');
    buildBenchSite({ inputPath: bloodPath, mooncakesInputPath: mcPath, outDir, runId: 'run-pair3' });
    const latest = JSON.parse(fs.readFileSync(path.join(outDir, 'data', 'mooncakes', 'latest.json'), 'utf8'));
    assert.equal(latest.pairs.length, 3);
    assert.equal(latest.pairs[2].id, 'js_date_vs_x_time');
    assert.equal(latest.pairs[2].verified, true);
    assert.equal(latest.deferred_candidates.length, 1);
    assert.equal(latest.deferred_candidates[0].id, 'blood_pkg_cbor_vs_moonjson_cbor');

    class FakeNode {
      constructor(tag) {
        this.tag = tag;
        this.attrs = {};
        this.children = [];
        this._text = '';
      }
      setAttribute(k, v) { this.attrs[k] = String(v); }
      append(...nodes) { this.children.push(...nodes); }
      replaceChildren(...nodes) { this.children = [...nodes]; this._text = ''; }
      set textContent(v) { this._text = String(v); this.children = []; }
      get textContent() {
        return [this._text, ...this.children.map((c) => c.textContent)].filter(Boolean).join(' ');
      }
    }
    const nodes = {
      'mooncakes-summary-strip': new FakeNode('div'),
      'mooncakes-content': new FakeNode('div'),
    };
    globalThis.document = {
      createElement: (tag) => new FakeNode(tag),
      createElementNS: (_ns, tag) => new FakeNode(tag),
      getElementById: (id) => nodes[id],
    };
    try {
      const app = await import(`../bench/site/app.js?pair3-test=${Date.now()}`);
      app.setMooncakesData(latest);
      app.renderMooncakesView();
    } finally {
      delete globalThis.document;
    }
    const text = nodes['mooncakes-content'].textContent;
    assert.match(nodes['mooncakes-summary-strip'].textContent, /3 independent pairwise comparison\(s\)/);
    assert.match(nodes['mooncakes-summary-strip'].textContent, /1 candidate\(s\) excluded or deferred/);
    assert.ok(text.includes('js_date_vs_x_time: js_date vs moonbitlang/x/time'));
    assert.ok(text.includes('ISO-8601 Parse & Format (18 cases: 10 valid, 8 invalid)'));
    assert.ok(text.includes('110.0%'));
    assert.ok(text.includes('Mooncakes 11.000 ms'));
    assert.ok(text.includes('PASS'));
    assert.ok(text.includes('blood/pkg/cbor vs moonbitstack/moonjson/cbor'));
    assert.ok(text.includes('DEFERRED'));
    assert.ok(text.includes('generated MoonBit fails moon check with 391 errors'));
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

test('summarizeMooncakes computes geomean speed/time ratios and counts only verified PASS pairs', () => {
  const mc = {
    pairs: [
      { id: 'a', domain: 'json', status: 'PASS', verified: true, speed_ratio_pct: 80, time_ratio_x: 1.25, iters: 300, cases: [{ name: 'json work', verified: true, bmoon_median_ms: 20, mooncakes_median_ms: 16, speed_ratio_pct: 80, time_ratio_x: 1.25, samples_per_side: 6 }] },
      { id: 'b', domain: 'cbor', status: 'PASS', verified: true, speed_ratio_pct: 200, time_ratio_x: 0.5, iters: 300, cases: [{ name: 'cbor work', verified: true, bmoon_median_ms: 10, mooncakes_median_ms: 20, speed_ratio_pct: 200, time_ratio_x: 0.5, samples_per_side: 6 }] },
      { id: 'c', domain: 'toml', status: 'MISMATCH', verified: false, speed_ratio_pct: 999, time_ratio_x: 999, cases: [{ name: 'toml work', verified: false, bmoon_median_ms: 5, mooncakes_median_ms: 1 }] },
    ],
  };
  const s = summarizeMooncakes(mc);
  assert.equal(s.total_count, 3);
  assert.equal(s.verified_count, 2);
  assert.equal(s.bmoon_faster_count, 1);
  assert.equal(s.bmoon_slower_count, 1);
  assert.ok(Math.abs(s.geomean_speed_ratio_pct - Math.sqrt(80 * 200)) < 1e-9);
  assert.ok(Math.abs(s.geomean_time_ratio_x - Math.sqrt(1.25 * 0.5)) < 1e-9);
  assert.equal(s.rows[2].verified, false);
  assert.equal(evaluateMooncakesPairRow(mc.pairs[2]).speed_ratio_pct, null);
});
