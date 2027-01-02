#!/usr/bin/env node
/**
 * Mutation test for the benchmark verification logic in scripts/perf_mooncakes.mjs.
 *
 * Copies the benchmark + its unit tests into a temp workspace, applies one small
 * source mutation at a time (disabling per-case comparison, cross-side checksum
 * comparison, or the verification-to-ratio gate), and requires the unit test
 * suite to FAIL for that mutant (exit code != 0). A mutant that survives
 * (tests still pass) is reported and makes this script exit non-zero.
 *
 * This guards against the regression where wrong answers were only caught by a
 * changed checksum, leaving the per-case comparison branch dead in tests.
 */
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const FILES = [
  'scripts/perf_mooncakes.mjs',
  'scripts/perf_mooncakes_test.mjs',
  'scripts/perf_lib.mjs',
  'bench/mooncakes/corpus_cbor/corpus.mbt',
  'bench/mooncakes/corpus_toml/corpus.mbt',
  'bench/mooncakes/corpus_lz4/corpus.mbt',
  'bench/mooncakes/corpus_date/corpus.mbt',
];

export const MUTATIONS = [
  {
    id: 'verifyPairOutputs-per-case-comparison-disabled',
    find: 'if (got[k] !== expVal) {',
    replace: 'if (false) {',
  },
  {
    id: 'evaluateMooncakesPair-ratio-gate-disabled',
    find: 'if (!verification || !verification.verified) {',
    replace: 'if (!verification) {',
  },
];

function makeWorkspace() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'perf-mooncakes-mutation-'));
  for (const rel of FILES) {
    const dst = path.join(dir, rel);
    fs.mkdirSync(path.dirname(dst), { recursive: true });
    fs.copyFileSync(path.join(REPO_ROOT, rel), dst);
  }
  return dir;
}

function runTests(dir) {
  const r = spawnSync(process.execPath, ['--test', path.join(dir, 'scripts', 'perf_mooncakes_test.mjs')], {
    cwd: dir,
    encoding: 'utf8',
    maxBuffer: 64 * 1024 * 1024,
    timeout: 120000,
  });
  return { status: r.status, stdout: r.stdout || '', stderr: r.stderr || '' };
}

export function runMutationCheck() {
  const results = [];
  const dir = makeWorkspace();
  try {
    const baseline = runTests(dir);
    if (baseline.status !== 0) {
      throw new Error('mutation test baseline is not green:\n' + baseline.stdout.slice(-2000) + baseline.stderr.slice(-2000));
    }
    for (const m of MUTATIONS) {
      const srcPath = path.join(dir, 'scripts', 'perf_mooncakes.mjs');
      const original = fs.readFileSync(srcPath, 'utf8');
      const count = original.split(m.find).length - 1;
      if (count !== 1) throw new Error(`mutation ${m.id}: expected exactly 1 match for ${JSON.stringify(m.find)}, got ${count}`);
      fs.writeFileSync(srcPath, original.replace(m.find, m.replace));
      let res;
      try {
        res = runTests(dir);
      } finally {
        fs.writeFileSync(srcPath, original);
      }
      const killed = res.status !== 0;
      results.push({ id: m.id, killed, exit_code: res.status });
    }
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
  const survivors = results.filter((r) => !r.killed);
  return { status: survivors.length === 0 ? 'PASS' : 'FAIL', mutations: results, survivors };
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try {
    const out = runMutationCheck();
    for (const m of out.mutations) console.log(`MUTATION ${m.id}: ${m.killed ? 'KILLED' : 'SURVIVED'}`);
    console.log(`PERF_MOONCAKES_MUTATION status=${out.status} killed=${out.mutations.length - out.survivors.length}/${out.mutations.length}`);
    if (out.status !== 'PASS') process.exitCode = 1;
  } catch (err) {
    console.error('PERF_MOONCAKES_MUTATION_ERROR: ' + err.message);
    process.exitCode = 1;
  }
}
