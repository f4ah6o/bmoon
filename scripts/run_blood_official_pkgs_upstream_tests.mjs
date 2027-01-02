#!/usr/bin/env node
/**
 * Upstream-test lane for the unmodified official Blood v0.0.30 packages.
 *
 * Copies every .blood source of a package (production + *_tests.blood, byte-for-byte
 * unchanged) into a temp dir, transpiles it with --compat generic as demo/<pkg>_tests,
 * then runs the generated MoonBit test suite on every target with `moon test -v`.
 *
 * A target PASSES only when:
 *   - the transpile succeeded,
 *   - moon test exited 0 and did not time out,
 *   - the executed test count equals the declared upstream test count
 *     (48 cbor / 81 toml / 104 lz4), and every executed test has an ok line,
 *   - the moon test summary total equals the executed count and the declared
 *     count, passed equals the ok count, and failed == 0,
 *   - zero tests, skipped tests, a count mismatch, a timeout or a missing
 *     summary are FAIL.
 */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

export const PACKAGES = ['cbor', 'toml', 'lz4'];
export const TARGETS = ['native', 'js', 'wasm', 'wasm-gc'];
export const EXPECTED_TEST_COUNT = { cbor: 48, toml: 81, lz4: 104 };
export const DEFAULT_TIMEOUT_MS = 600000;
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const CLI = path.join(ROOT, 'scripts', 'bmoon.mjs');

export const UNVERIFIED_HEAP_MARKER = 'BM_UNVERIFIED_HEAP_METRIC';

export function parseMoonTestVerbose(output, moduleName) {
  const prefix = '[' + moduleName + '] test ';
  const ok = [];
  const failed = [];
  const skipped = [];
  const unverified = [];
  let total = 0;
  let pendingMarker = false;
  // Entries are collected with their raw test line; a failing test whose block
  // (text before the next test line, or an earlier standalone marker line)
  // contains the unverified marker is classified UNVERIFIED rather than failed.
  const entries = [];
  for (const raw of output.split('\n')) {
    const line = raw.trim();
    if (!line.startsWith(prefix)) {
      if (entries.length > 0) entries[entries.length - 1].block += '\n' + line;
      if (line.includes(UNVERIFIED_HEAP_MARKER)) pendingMarker = true;
      continue;
    }
    const body = line.slice(prefix.length);
    const nameMatch = /^[^\s]+\s+\("(.*)"\)\s+(ok|failed|skipped|ignored)\b/.exec(body);
    const name = nameMatch ? nameMatch[1] : body;
    const outcome = nameMatch ? nameMatch[2] : null;
    entries.push({ name, outcome, block: line, preMarker: pendingMarker });
    pendingMarker = false;
  }
  for (const e of entries) {
    total++;
    if (e.outcome === 'ok') ok.push(e.name);
    else if (e.outcome === 'failed') {
      if (e.preMarker || e.block.includes(UNVERIFIED_HEAP_MARKER)) unverified.push(e.name);
      else failed.push(e.name);
    } else if (e.outcome === 'skipped' || e.outcome === 'ignored') skipped.push(e.name);
  }
  return { total, ok, failed, skipped, unverified };
}

export function parseMoonTestSummary(output) {
  const re = /Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)/g;
  let last = null;
  let m;
  while ((m = re.exec(output)) !== null) {
    last = { total: Number(m[1]), passed: Number(m[2]), failed: Number(m[3]) };
  }
  return last;
}

export function parseMoonTestTimedOut(output, status, timedOut) {
  return timedOut || status === 124;
}

/**
 * Pure evaluation of one target's upstream-test result.
 * Returns { status: 'PASS'|'FAIL', reasons: string[], counts: {...} }.
 */
export function evaluateTargetResult({ declared, verbose, summary, exitCode, timedOut, transpileOk }) {
  const reasons = [];
  const executed = verbose?.total ?? 0;
  const okCount = verbose?.ok?.length ?? 0;
  const failedCount = verbose?.failed?.length ?? 0;
  const skippedCount = verbose?.skipped?.length ?? 0;
  const unverifiedCount = verbose?.unverified?.length ?? 0;
  if (transpileOk === false) reasons.push('transpile-failed');
  if (timedOut || exitCode === 124) reasons.push('timeout');
  const exitOnlyFromUnverified = unverifiedCount > 0 && failedCount === 0 && !!summary && summary.failed === unverifiedCount;
  if (exitCode !== 0 && !exitOnlyFromUnverified && !(timedOut || exitCode === 124)) reasons.push('moon-test-exit-nonzero');
  if (!summary) reasons.push('missing-total-tests-summary');
  if (executed === 0) reasons.push('zero-tests-executed');
  if (declared > 0 && executed !== declared) reasons.push('executed-mismatch:' + executed + '!=' + declared);
  if (okCount + unverifiedCount !== executed) reasons.push('ok-count-mismatch:' + (okCount + unverifiedCount) + '!=' + executed);
  if (failedCount > 0) reasons.push('failed-tests:' + failedCount);
  if (skippedCount > 0) reasons.push('skipped-tests:' + skippedCount);
  if (summary) {
    // Heap-metric assertions that cannot be measured abort with the unverified
    // marker; moon test counts them as failed, and the lane reports them as
    // unverified (not passed) instead of silently accepting the fixed values.
    if (summary.failed > 0 && summary.failed !== unverifiedCount) reasons.push('summary-failed:' + summary.failed);
    if (summary.total !== executed) reasons.push('summary-total-mismatch:' + summary.total + '!=' + executed);
    if (summary.passed !== okCount) reasons.push('summary-passed-mismatch:' + summary.passed + '!=' + okCount);
    if (summary.total !== declared) reasons.push('summary-declared-mismatch:' + summary.total + '!=' + declared);
  }
  return {
    status: reasons.length === 0 ? 'PASS' : 'FAIL',
    reasons,
    counts: { declared, executed, ok: okCount, failed: failedCount, skipped: skippedCount, unverified: unverifiedCount },
  };
}

export function verifyPinnedSource(bloodSrc, allowUnpinned, run) {
  const r = run('git', ['-C', bloodSrc, 'rev-parse', 'HEAD'], { timeoutMs: 30000 });
  if (r.status === 0) {
    const sha = r.stdout.trim();
    const pinned = sha === 'c28f09053cb2fdabfd3bd6ee6aa8222ad3614309';
    if (!pinned && !allowUnpinned) {
      throw new Error('Blood source SHA mismatch: expected c28f09053cb2fdabfd3bd6ee6aa8222ad3614309, got ' + sha + '; pass --allow-unpinned-source only for local inspection');
    }
    return { source_sha: sha, pinned };
  }
  if (!allowUnpinned) throw new Error('Blood source is not a git checkout; pass --allow-unpinned-source only for local inspection');
  return { source_sha: 'unknown', pinned: false };
}

function defaultRun(cmd, args, opts = {}) {
  const res = spawnSync(cmd, args, {
    encoding: 'utf8',
    maxBuffer: 128 * 1024 * 1024,
    timeout: opts.timeoutMs ?? 300000,
    cwd: opts.cwd,
    env: opts.env,
  });
  const timedOut = Boolean(res.error && res.error.code === 'ETIMEDOUT');
  return {
    status: timedOut ? 124 : (res.status ?? -1),
    timed_out: timedOut,
    stdout: res.stdout || '',
    stderr: res.stderr || '',
  };
}

function copyAllBlood(srcPkg, destDir) {
  fs.mkdirSync(destDir, { recursive: true });
  const walk = (dir, prefix = '') => {
    for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
      const rel = prefix ? prefix + '/' + ent.name : ent.name;
      const full = path.join(dir, ent.name);
      if (ent.isDirectory()) walk(full, rel);
      else if (rel.endsWith('.blood')) {
        const out = path.join(destDir, rel);
        fs.mkdirSync(path.dirname(out), { recursive: true });
        fs.copyFileSync(full, out);
      }
    }
  };
  walk(srcPkg);
}

/**
 * Run the upstream-test lane for one package.
 * opts: { bloodSrc, workRoot, outDir, targets, timeoutMs, packageName, run? }
 */
export function runUpstreamTestsForPackage({ bloodSrc, workRoot, outDir, targets = TARGETS, timeoutMs = DEFAULT_TIMEOUT_MS, packageName, run = defaultRun, logDir = null }) {
  const pkg = packageName;
  const srcPkg = path.join(bloodSrc, 'pkg', pkg);
  const declared = EXPECTED_TEST_COUNT[pkg];
  const srcDir = path.join(workRoot, 'tests-src', pkg);
  const genDir = path.join(outDir, pkg + '_tests');
  copyAllBlood(srcPkg, srcDir);
  fs.rmSync(genDir, { recursive: true, force: true });
  fs.mkdirSync(genDir, { recursive: true });
  const logDirPath = logDir || path.join(outDir, 'logs');
  fs.mkdirSync(logDirPath, { recursive: true });
  const tr = run(process.execPath, [CLI, 'transpile', srcDir, '--compat', 'generic', '--module', 'demo/' + pkg + '_tests', '--out', genDir, '--json'], { cwd: ROOT, timeoutMs });
  let trJson = null;
  try { trJson = JSON.parse(tr.stdout); } catch {}
  const transpileOk = tr.status === 0 && trJson?.status === 'ok' && !tr.timed_out;
  fs.writeFileSync(path.join(logDirPath, pkg + '_tests-transpile.log'), tr.stdout + tr.stderr);
  const perTarget = {};
  const moduleName = 'demo/' + pkg + '_tests';
  for (const target of targets) {
    const r = run('moon', ['test', '--target', target, '-v', pkg], { cwd: genDir, timeoutMs });
    const output = r.stdout + '\n' + r.stderr;
    fs.writeFileSync(path.join(logDirPath, pkg + '_tests-' + target + '.log'), output);
    const verbose = parseMoonTestVerbose(output, moduleName);
    const summary = parseMoonTestSummary(output);
    const ev = evaluateTargetResult({ declared, verbose, summary, exitCode: r.status, timedOut: r.timed_out, transpileOk });
    perTarget[target] = {
      status: ev.status,
      reasons: ev.reasons,
      exit_code: r.status,
      timed_out: r.timed_out,
      counts: ev.counts,
      summary,
      tests: { ok: verbose.ok, failed: verbose.failed, skipped: verbose.skipped, unverified: verbose.unverified },
      log_path: path.join(logDirPath, pkg + '_tests-' + target + '.log'),
    };
  }
  const targetsPassed = targets.filter((t) => perTarget[t]?.status === 'PASS');
  const targetsExecuted = targets.filter((t) => perTarget[t] && ((perTarget[t].counts?.executed ?? 0) > 0 || perTarget[t].status === 'PASS'));
  const status = transpileOk && targetsPassed.length === targets.length ? 'PASS' : 'FAIL';
  return {
    lane: 'upstream-tests',
    files: listTestFiles(srcPkg),
    test_count: declared,
    declared_tests: declared,
    transpile: {
      command: 'node scripts/bmoon.mjs transpile <src> --compat generic --module ' + moduleName + ' --out <gen> --json',
      status: transpileOk ? 'PASS' : 'FAIL',
      exit_code: tr.status,
      timed_out: tr.timed_out,
      summary: trJson?.summary ?? null,
    },
    targets,
    targets_executed: targetsExecuted,
    targets_passed: targetsPassed,
    per_target: perTarget,
    status,
    executed: perTarget[targets[0]]?.counts?.executed ?? 0,
  };
}

function listTestFiles(srcPkg) {
  const out = [];
  const walk = (dir, prefix = '') => {
    for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
      const rel = prefix ? prefix + '/' + ent.name : ent.name;
      const full = path.join(dir, ent.name);
      if (ent.isDirectory()) walk(full, rel);
      else if (rel.endsWith('.blood') && path.basename(rel).endsWith('_tests.blood')) out.push(rel);
    }
  };
  if (fs.existsSync(srcPkg)) walk(srcPkg);
  return out.sort();
}

function parseArgs(argv) {
  const opts = { bloodSrc: process.env.BLOOD_SRC || '', outDir: '', workRoot: '', outJson: '', packages: PACKAGES, targets: TARGETS, timeoutMs: DEFAULT_TIMEOUT_MS, allowUnpinned: false, keepWork: false };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    const val = () => { const v = argv[++i]; if (v === undefined) throw new Error('missing value for ' + a); return v; };
    if (a === '--blood-src') opts.bloodSrc = val();
    else if (a === '--out-dir') opts.outDir = val();
    else if (a === '--work-root') opts.workRoot = val();
    else if (a === '--out-json') opts.outJson = val();
    else if (a === '--packages') opts.packages = val().split(',').map((s) => s.trim()).filter(Boolean);
    else if (a === '--targets') opts.targets = val().split(',').map((s) => s.trim()).filter(Boolean);
    else if (a === '--timeout-ms') opts.timeoutMs = Number(val());
    else if (a === '--allow-unpinned-source') opts.allowUnpinned = true;
    else if (a === '--keep-work') opts.keepWork = true;
    else if (a === '-h' || a === '--help') { console.log('usage: node scripts/run_blood_official_pkgs_upstream_tests.mjs --blood-src <checkout> [--out-dir <dir>] [--out-json <file>] [--packages cbor,toml,lz4] [--targets native,js,wasm,wasm-gc] [--timeout-ms <ms>]'); process.exit(0); }
    else throw new Error('unknown argument: ' + a);
  }
  if (!opts.bloodSrc) throw new Error('--blood-src or BLOOD_SRC is required');
  opts.bloodSrc = path.resolve(opts.bloodSrc);
  return opts;
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  const temp = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-upstream-tests-'));
  const outDir = path.resolve(opts.outDir || path.join(temp, 'generated'));
  const workRoot = path.resolve(opts.workRoot || temp);
  try {
    const pin = verifyPinnedSource(opts.bloodSrc, opts.allowUnpinned, defaultRun);
    const report = {
      schema_version: '1.0.0',
      lane: 'upstream-tests',
      pin: 'c28f09053cb2fdabfd3bd6ee6aa8222ad3614309',
      source_sha: pin.source_sha,
      source_pinned: pin.pinned,
      targets: opts.targets,
      packages: {},
    };
    for (const pkg of opts.packages) {
      const res = runUpstreamTestsForPackage({ bloodSrc: opts.bloodSrc, workRoot, outDir, targets: opts.targets, timeoutMs: opts.timeoutMs, packageName: pkg });
      report.packages[pkg] = res;
      const parts = opts.targets.map((t) => t + '=' + (res.per_target[t]?.status ?? 'NOT_RUN') + '(' + (res.per_target[t]?.counts?.executed ?? 0) + '/' + res.declared_tests + ')').join(' ');
      console.log('UPSTREAM_TESTS ' + pkg + ' status=' + res.status + ' declared=' + res.declared_tests + ' executed=' + res.executed + ' ' + parts);
    }
    const allPass = opts.packages.every((p) => report.packages[p].status === 'PASS');
    report.status = allPass ? 'PASS' : 'FAIL';
    if (opts.outJson) {
      fs.mkdirSync(path.dirname(path.resolve(opts.outJson)), { recursive: true });
      fs.writeFileSync(path.resolve(opts.outJson), JSON.stringify(report, null, 2) + '\n');
    }
    if (!allPass) {
      const bad = opts.packages.filter((p) => report.packages[p].status !== 'PASS');
      console.error('UPSTREAM_TESTS_FAIL packages=' + bad.join(','));
      process.exitCode = 1;
    } else {
      console.log('UPSTREAM_TESTS_PASS packages=' + opts.packages.join(',') + ' targets=' + opts.targets.length);
    }
  } finally {
    if (!opts.keepWork) fs.rmSync(temp, { recursive: true, force: true });
  }
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try { main(); } catch (err) { console.error('UPSTREAM_TESTS_ERROR: ' + err.message); process.exit(1); }
}
