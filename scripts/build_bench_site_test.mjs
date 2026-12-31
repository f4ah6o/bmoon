#!/usr/bin/env node
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { buildBenchSite } from './build_bench_site.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');

function makeSampleResult(sha, ts, ratio = 112.5) {
  return {
    schema_version: '1.0.0',
    suite: 'blood_vs_bmoon_overflow_safe',
    mode: 'smoke',
    overall_status: 'PASS',
    environment: {
      git_sha: sha,
      timestamp_utc: ts,
      cpu_model: 'Test CPU',
    },
    summary: {
      workloads_total: 6,
      workloads_passed: 6,
      geomean_blood_over_bmoon_native_pct: ratio,
      geomean_handwritten_over_bmoon_native_pct: 98.4,
      geomean_wasm_gc_over_bmoon_native_x: 1.85,
      geomean_js_over_bmoon_native_x: 2.35,
    },
    targets: {},
    workloads: {},
  };
}

test('Zero-CDN invariant: static site files contain no external HTTP/HTTPS asset URLs', () => {
  const siteDir = path.join(REPO_ROOT, 'bench', 'site');
  for (const name of ['index.html', 'styles.css', 'app.js']) {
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

test('fresh build writes static assets, .nojekyll, latest.json, history.json, and runs/<sha>.json', () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-site-test-'));
  try {
    const inPath = path.join(tmp, 'results.json');
    const outDir = path.join(tmp, 'site');
    const sha = 'a1b2c3d4e5f60718293a4b5c6d7e8f9012345678';
    fs.writeFileSync(inPath, JSON.stringify(makeSampleResult(sha, '2026-12-31T01:00:00Z')), 'utf8');

    const res = buildBenchSite({ inputPath: inPath, outDir, runId: 'run-1001', branch: 'main' });
    assert.equal(res.history_count, 1);
    for (const rel of ['index.html', 'styles.css', 'app.js', '.nojekyll', 'data/latest.json', 'data/history.json', `data/runs/${sha}.json`]) {
      assert.equal(fs.existsSync(path.join(outDir, rel)), true, `expected ${rel} to exist`);
    }
    const latest = JSON.parse(fs.readFileSync(path.join(outDir, 'data', 'latest.json'), 'utf8'));
    assert.equal(latest.run_id, 'run-1001');
    assert.equal(latest.git_sha, sha);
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
    // Oldest pruned snapshot removed, newest preserved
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
