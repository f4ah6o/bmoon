#!/usr/bin/env node
/**
 * Reproducible official Blood v0.0.30 package verification.
 *
 * Production lane: all .blood files except package.blood and *_tests.blood.
 * Upstream-test lane: *_tests.blood files are collected separately and never
 * contribute to production function/error totals.
 */
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

export const BLOOD_OFFICIAL_PKG_PIN = 'c28f09053cb2fdabfd3bd6ee6aa8222ad3614309';
export const BLOOD_OFFICIAL_PKG_REF = 'v0.0.30';
export const PACKAGES = ['cbor', 'toml', 'lz4'];
export const DEFAULT_TARGETS = ['native', 'js', 'wasm', 'wasm-gc'];
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const CLI = path.join(ROOT, 'scripts', 'bmoon.mjs');

function run(cmd, args, opts = {}) {
  const res = spawnSync(cmd, args, {
    encoding: 'utf8',
    maxBuffer: 64 * 1024 * 1024,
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

function sha256File(file) {
  return crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
}

export function isProductionBlood(relPath) {
  const base = path.basename(relPath);
  return relPath.endsWith('.blood') && base !== 'package.blood' && !base.endsWith('_tests.blood');
}

export function isUpstreamTestBlood(relPath) {
  return relPath.endsWith('.blood') && path.basename(relPath).endsWith('_tests.blood');
}

export function collectPackageInputs(pkgDir) {
  const production = [];
  const tests = [];
  const walk = (dir, prefix = '') => {
    for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
      const rel = prefix ? prefix + '/' + ent.name : ent.name;
      const full = path.join(dir, ent.name);
      if (ent.isDirectory()) walk(full, rel);
      else if (isProductionBlood(rel)) production.push(rel);
      else if (isUpstreamTestBlood(rel)) tests.push(rel);
    }
  };
  walk(pkgDir);
  production.sort();
  tests.sort();
  return { production, tests };
}

export function countBloodTests(source) {
  return source.match(/^\s*test\s+"/gm)?.length ?? 0;
}

export function parseMoonCheckOutput(output) {
  const codes = {};
  let errors = 0;
  let warnings = 0;
  for (const line of output.split('\n')) {
    const em = /^Error: \[(\d+)\]/.exec(line);
    if (em) {
      errors++;
      codes[em[1]] = (codes[em[1]] || 0) + 1;
      continue;
    }
    if (/^Warning: \[\d+\]/.test(line)) warnings++;
  }
  return { errors, warnings, codes };
}

function copyBloodTree(srcDir, destDir, predicate) {
  fs.mkdirSync(destDir, { recursive: true });
  const walk = (dir, prefix = '') => {
    for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
      const rel = prefix ? prefix + '/' + ent.name : ent.name;
      const full = path.join(dir, ent.name);
      if (ent.isDirectory()) {
        walk(full, rel);
      } else if (rel.endsWith('.blood') && predicate(rel)) {
        const out = path.join(destDir, rel);
        fs.mkdirSync(path.dirname(out), { recursive: true });
        fs.copyFileSync(full, out);
      }
    }
  };
  walk(srcDir);
}

function packageVersion(bin) {
  if (!bin || !fs.existsSync(bin)) return null;
  const r = run(bin, ['--version'], { timeoutMs: 30000 });
  return (r.stdout + r.stderr).trim() || null;
}

function verifySourcePin(bloodSrc, allowUnpinned) {
  const r = run('git', ['-C', bloodSrc, 'rev-parse', 'HEAD'], { timeoutMs: 30000 });
  if (r.status === 0) {
    const sha = r.stdout.trim();
    const pinned = sha === BLOOD_OFFICIAL_PKG_PIN;
    if (!pinned && !allowUnpinned) {
      throw new Error('Blood source SHA mismatch: expected ' + BLOOD_OFFICIAL_PKG_PIN + ', got ' + sha + '; pass --allow-unpinned-source only for local inspection');
    }
    return { pin: BLOOD_OFFICIAL_PKG_PIN, ref: BLOOD_OFFICIAL_PKG_REF, source_sha: sha, pinned };
  }
  if (!allowUnpinned) {
    throw new Error('Blood source is not a git checkout; pass --allow-unpinned-source only for local baseline inspection');
  }
  return { pin: BLOOD_OFFICIAL_PKG_PIN, ref: BLOOD_OFFICIAL_PKG_REF, source_sha: 'unknown', pinned: false };
}

export function buildPlan({ bloodSrc, outDir, workRoot, packages = PACKAGES, targets = DEFAULT_TARGETS, keepWork = false, allowUnpinned = false }) {
  const pin = verifySourcePin(bloodSrc, allowUnpinned);
  const plan = {
    schema_version: '1.0.0',
    pin: BLOOD_OFFICIAL_PKG_PIN,
    ref: BLOOD_OFFICIAL_PKG_REF,
    source_sha: pin.source_sha,
    source_pinned: pin.pinned,
    scope: {
      production: 'all .blood except package.blood and *_tests.blood',
      upstream_tests: '*_tests.blood collected in a separate lane; excluded from production totals',
    },
    packages: {},
    totals: { production_files: 0, production_functions: 0, production_errors_sum_across_targets: 0, production_warnings_sum_across_targets: 0, by_target: {}, test_files: 0, tests: 0 },
  };
  for (const pkg of packages) {
    const srcPkg = path.join(bloodSrc, 'pkg', pkg);
    if (!fs.existsSync(srcPkg)) throw new Error('missing upstream package: ' + srcPkg);
    const inputs = collectPackageInputs(srcPkg);
    const prodSrc = path.join(workRoot, 'src', pkg);
    const testSrc = path.join(workRoot, 'tests-src', pkg);
    const genDir = path.join(outDir, pkg);
    copyBloodTree(srcPkg, prodSrc, isProductionBlood);
    copyBloodTree(srcPkg, testSrc, isUpstreamTestBlood);
    let testCount = 0;
    for (const rel of inputs.tests) testCount += countBloodTests(fs.readFileSync(path.join(srcPkg, rel), 'utf8'));
    const prodFiles = inputs.production.map((rel) => ({ path: rel, sha256: sha256File(path.join(srcPkg, rel)) }));

    const check = run(process.execPath, [CLI, 'check', prodSrc, '--compat', 'generic', '--json'], { cwd: ROOT, timeoutMs: 300000 });
    let checkJson = null;
    try { checkJson = JSON.parse(check.stdout); } catch {}
    const tr = run(process.execPath, [CLI, 'transpile', prodSrc, '--compat', 'generic', '--module', 'demo/' + pkg, '--out', genDir, '--json'], { cwd: ROOT, timeoutMs: 300000 });
    let transpileJson = null;
    try { transpileJson = JSON.parse(tr.stdout); } catch {}
    const rawLogDir = path.join(outDir, 'logs');
    fs.mkdirSync(rawLogDir, { recursive: true });
    fs.writeFileSync(path.join(rawLogDir, pkg + '-bmoon-check.log'), check.stdout + check.stderr);
    fs.writeFileSync(path.join(rawLogDir, pkg + '-bmoon-transpile.log'), tr.stdout + tr.stderr);

    const targetResults = {};
    if (tr.status === 0 && transpileJson?.status === 'ok') {
      for (const target of targets) {
        const mc = run('moon', ['check', '--target', target], { cwd: genDir, timeoutMs: 300000 });
        const parsed = parseMoonCheckOutput(mc.stdout + '\n' + mc.stderr);
        const logDir = path.join(outDir, 'logs');
        fs.mkdirSync(logDir, { recursive: true });
        const logPath = path.join(logDir, pkg + '-' + target + '.log');
        fs.writeFileSync(logPath, mc.stdout + mc.stderr);
        targetResults[target] = {
          command: 'moon check --target ' + target,
          status: mc.status === 0 && parsed.errors === 0 ? 'PASS' : 'FAIL',
          exit_code: mc.status,
          timed_out: mc.timed_out,
          errors: parsed.errors,
          warnings: parsed.warnings,
          codes: parsed.codes,
          log_path: logPath,
        };
      }
    }

    const rec = {
      production: {
        files: inputs.production.length,
        file_list: prodFiles,
        functions: checkJson?.summary?.functions ?? null,
        bmoon_check: {
          command: 'node scripts/bmoon.mjs check <prod-dir> --compat generic --json',
          status: check.status === 0 && checkJson?.status === 'ok' ? 'PASS' : 'FAIL',
          exit_code: check.status,
          timed_out: check.timed_out,
          summary: checkJson?.summary ?? null,
        },
        transpile: {
          command: 'node scripts/bmoon.mjs transpile <prod-dir> --compat generic --module demo/' + pkg + ' --out <gen> --json',
          status: tr.status === 0 && transpileJson?.status === 'ok' ? 'PASS' : 'FAIL',
          exit_code: tr.status,
          timed_out: tr.timed_out,
          summary: transpileJson?.summary ?? null,
        },
        generated_dir: genDir,
        moon_check: targetResults,
      },
      upstream_tests: {
        lane: 'upstream-tests',
        files: inputs.tests,
        test_count: testCount,
        status: 'COLLECTED_NOT_RUN',
        note: 'Collected separately from production totals; test execution is a separate lane.',
      },
    };
    plan.packages[pkg] = rec;
    plan.totals.production_files += inputs.production.length;
    plan.totals.production_functions += checkJson?.summary?.functions ?? 0;
    plan.totals.test_files += inputs.tests.length;
    plan.totals.tests += testCount;
    for (const target of targets) {
      const t = targetResults[target];
      if (!plan.totals.by_target[target]) plan.totals.by_target[target] = { errors: 0, warnings: 0 };
      if (t) {
        plan.totals.production_errors_sum_across_targets += t.errors;
        plan.totals.production_warnings_sum_across_targets += t.warnings;
        plan.totals.by_target[target].errors += t.errors;
        plan.totals.by_target[target].warnings += t.warnings;
      }
    }
  }
  plan.work_root_removed = false;
  return plan;
}

export function evaluateGate(plan, mode, packages = PACKAGES, targets = DEFAULT_TARGETS) {
  const failures = [];
  if (mode === 'report') return { ok: true, mode, failures };
  if (!['check', 'require'].includes(mode)) {
    failures.push('unknown-mode:' + mode);
    return { ok: false, mode, failures };
  }
  if (!plan.source_pinned) failures.push('source-unpinned');
  for (const pkg of packages) {
    const p = plan.packages[pkg];
    if (!p) {
      failures.push(pkg + ':missing');
      continue;
    }
    if (p.production.bmoon_check.status !== 'PASS') failures.push(pkg + ':bmoon-check');
    if (p.production.transpile.status !== 'PASS') failures.push(pkg + ':transpile');
    if (mode === 'require') {
      for (const t of targets) {
        if (p.production.moon_check[t]?.status !== 'PASS') failures.push(pkg + ':moon-check:' + t);
      }
    }
  }
  return { ok: failures.length === 0, mode, failures };
}

function parseArgs(argv) {
  const opts = { bloodSrc: process.env.BLOOD_SRC || '', outDir: '', workRoot: '', outJson: '', packages: PACKAGES, targets: DEFAULT_TARGETS, keepWork: false, allowUnpinned: false, mode: 'report', bloodBin: process.env.BLOOD_BIN || '' };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    const val = () => { const v = argv[++i]; if (v === undefined) throw new Error('missing value for ' + a); return v; };
    if (a === '--blood-src') opts.bloodSrc = val();
    else if (a === '--out-dir') opts.outDir = val();
    else if (a === '--work-root') opts.workRoot = val();
    else if (a === '--out-json') opts.outJson = val();
    else if (a === '--packages') opts.packages = val().split(',').map((s) => s.trim()).filter(Boolean);
    else if (a === '--targets') opts.targets = val().split(',').map((s) => s.trim()).filter(Boolean);
    else if (a === '--keep-work') opts.keepWork = true;
    else if (a === '--allow-unpinned-source') opts.allowUnpinned = true;
    else if (a === '--mode') opts.mode = val();
    else if (a === '--blood-bin') opts.bloodBin = val();
    else if (a === '-h' || a === '--help') { console.log('usage: node scripts/run_blood_official_pkgs.mjs --blood-src <checkout> [--out-dir <dir>] [--out-json <file>] [--packages cbor,toml,lz4] [--targets native,js,wasm,wasm-gc] [--mode report|check|require] [--blood-bin <blood>]'); process.exit(0); }
    else throw new Error('unknown argument: ' + a);
  }
  if (!opts.bloodSrc) throw new Error('--blood-src or BLOOD_SRC is required');
  opts.bloodSrc = path.resolve(opts.bloodSrc);
  return opts;
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  const temp = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-official-'));
  const outDir = path.resolve(opts.outDir || path.join(temp, 'generated'));
  const workRoot = path.resolve(opts.workRoot || temp);
  try {
    const plan = buildPlan({ bloodSrc: opts.bloodSrc, outDir, workRoot, packages: opts.packages, targets: opts.targets, keepWork: opts.keepWork, allowUnpinned: opts.allowUnpinned });
    plan.work_root_removed = !opts.keepWork && workRoot === temp;
    plan.moon_version = (run('moon', ['version', '--all'], { timeoutMs: 30000 }).stdout || '').trim();
    plan.blood_bin = opts.bloodBin || null;
    plan.blood_bin_sha256 = opts.bloodBin && fs.existsSync(opts.bloodBin) ? sha256File(opts.bloodBin) : null;
    plan.blood_bin_version = packageVersion(opts.bloodBin);
    plan.verification_commands = {
      check: 'node scripts/bmoon.mjs check <prod-dir> --compat generic --json',
      transpile: 'node scripts/bmoon.mjs transpile <prod-dir> --compat generic --module demo/<pkg> --out <gen> --json',
      moon_check: opts.targets.map((t) => 'moon check --target ' + t),
    };
    if (opts.outJson) {
      fs.mkdirSync(path.dirname(path.resolve(opts.outJson)), { recursive: true });
      fs.writeFileSync(path.resolve(opts.outJson), JSON.stringify(plan, null, 2) + '\n');
    }
    for (const pkg of opts.packages) {
      const p = plan.packages[pkg];
      const parts = Object.entries(p.production.moon_check).map(([t, r]) => t + '=' + r.status + '(' + r.errors + ' errors)').join(' ');
      console.log('OFFICIAL_PKG ' + pkg + ' files=' + p.production.files + ' functions=' + p.production.functions + ' check=' + p.production.bmoon_check.status + ' transpile=' + p.production.transpile.status + ' ' + parts + ' upstream_tests=' + p.upstream_tests.test_count + '(COLLECTED_NOT_RUN)');
    }
    console.log('OFFICIAL_TOTALS production_files=' + plan.totals.production_files + ' production_functions=' + plan.totals.production_functions + ' production_errors_sum_across_targets=' + plan.totals.production_errors_sum_across_targets + ' production_warnings_sum_across_targets=' + plan.totals.production_warnings_sum_across_targets + ' upstream_test_files=' + plan.totals.test_files + ' upstream_tests=' + plan.totals.tests);
    for (const target of opts.targets) {
      const t = plan.totals.by_target[target] || { errors: 0, warnings: 0 };
      console.log('OFFICIAL_TARGET ' + target + ' errors=' + t.errors + ' warnings=' + t.warnings);
    }
    const gate = evaluateGate(plan, opts.mode, opts.packages, opts.targets);
    if (!gate.ok) {
      console.error('OFFICIAL_GATE_FAIL mode=' + opts.mode + ' failures=' + gate.failures.join(','));
      process.exitCode = 1;
    } else if (opts.mode !== 'report') {
      console.log('OFFICIAL_GATE_PASS mode=' + opts.mode + ' packages=' + opts.packages.length + ' targets=' + opts.targets.length);
    }
  } finally {
    if (!opts.keepWork) fs.rmSync(temp, { recursive: true, force: true });
  }
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try { main(); } catch (err) { console.error('OFFICIAL_PKGS_ERROR: ' + err.message); process.exit(1); }
}
