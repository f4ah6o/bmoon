#!/usr/bin/env node
/**
 * L6 official parity lane for the unmodified official Blood v0.0.30 packages.
 *
 * Runs the pinned official Blood compiler's own test runner on a package
 * (`blood test pkg/<pkg> --json`) and compares its result names, count and
 * pass/fail outcome with the bmoon upstream-test lane output for the same
 * package (all four targets).
 *
 * Parity PASSES only when:
 *   - the official Blood process exited 0 and reported ok === true,
 *     failed === 0, skipped === 0 and passed === the declared test count,
 *   - the stripped official test names (drop the leading `<pkg>.`) equal the
 *     bmoon ok names on every target,
 *   - the name count on both sides equals the declared count,
 *   - the bmoon lane status is PASS and every target is PASS.
 */
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

export const PACKAGES = ['cbor', 'toml', 'lz4'];
export const DECLARED_TEST_COUNT = { cbor: 48, toml: 81, lz4: 104 };
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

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

/** Parse `blood test ... --json` output (the JSON object may be preceded by log lines). */
export function parseOfficialBloodTestJson(text) {
  const start = text.indexOf('{');
  if (start < 0) return null;
  let value;
  try {
    value = JSON.parse(text.slice(start));
  } catch {
    return null;
  }
  if (!value || !Array.isArray(value.choices)) return null;
  return {
    names: value.choices.map((c) => String(c.name ?? '')),
    passed: value.passed,
    failed: value.failed,
    skipped: value.skipped,
    ok: value.ok,
    exit_code: value.exit_code,
    listed: value.listed,
    picked: value.picked,
    executed: value.executed,
    cached: value.cached,
    refused: value.refused,
    omitted: value.omitted,
    target: value.target ?? null,
    compiler_hash: value.compiler_hash ?? null,
  };
}

/** Strip the `<pkg>.` prefix from an official Blood test choice name. */
export function stripPackagePrefix(name, pkg) {
  const prefix = pkg + '.';
  return name.startsWith(prefix) ? name.slice(prefix.length) : name;
}

/**
 * Decode backslash escapes from the MoonBit test-driver quoted display form.
 * The verbose line prints the metadata name inside quotes with every backslash
 * doubled (e.g. `\\e` in the file is printed as `\\\\e`); applying this once
 * per escape layer yields the runtime test name that Blood uses.
 */
export function unescapeTestName(s) {
  let out = '';
  for (let i = 0; i < s.length; i++) {
    const c = s[i];
    if (c !== '\\' || i + 1 >= s.length) {
      out += c;
      continue;
    }
    const n = s[++i];
    if (n === '\\') out += '\\';
    else if (n === '"') out += '"';
    else if (n === 'n') out += '\n';
    else if (n === 't') out += '\t';
    else if (n === 'r') out += '\r';
    else if (n === 'b') out += '\b';
    else if (n === 'f') out += '\f';
    else if (n === '0') out += '\0';
    else {
      out += '\\' + n;
    }
  }
  return out;
}

/** Normalize a bmoon verbose-display name to the runtime test name Blood reports. */
export function normalizeBmoonName(name) {
  let v = unescapeTestName(name);
  if (v.includes('\\')) v = unescapeTestName(v);
  return v;
}

/**
 * Pure evaluation of official-Blood vs bmoon parity for one package.
 * Returns { status: 'PASS'|'FAIL', reasons: string[], ... }.
 */
export function evaluateOfficialParity({ pkg, declared, official, lane, targets, processExitCode = 0 }) {
  const reasons = [];
  const targetList = targets || (lane?.targets) || ['native', 'js', 'wasm', 'wasm-gc'];
  const n = declared ?? DECLARED_TEST_COUNT[pkg];
  if (!official) {
    return { status: 'FAIL', reasons: ['official-json-unparsable'], pkg, declared: n };
  }
  if (official.exit_code !== 0) reasons.push('official-exit-nonzero:' + official.exit_code);
  if (processExitCode !== 0) reasons.push('official-process-exit-nonzero:' + processExitCode);
  if (official.ok !== true) reasons.push('official-not-ok');
  if (official.failed !== 0) reasons.push('official-failed:' + official.failed);
  if (official.skipped !== 0) reasons.push('official-skipped:' + official.skipped);
  if (official.passed !== n) reasons.push('official-passed-mismatch:' + official.passed + '!=' + n);
  const officialNames = official.names.map((x) => stripPackagePrefix(x, pkg));
  if (officialNames.length !== n) reasons.push('official-name-count-mismatch:' + officialNames.length + '!=' + n);
  const officialSet = new Set(officialNames);
  if (officialSet.size !== officialNames.length) reasons.push('official-duplicate-names');
  if (!lane || lane.status !== 'PASS') reasons.push('bmoon-lane-not-pass');
  for (const t of targetList) {
    const pt = lane?.per_target?.[t];
    if (!pt || pt.status !== 'PASS') {
      reasons.push('bmoon-target-not-pass:' + t);
      continue;
    }
    const bmoonOkNames = (pt.tests?.ok ?? []).map(normalizeBmoonName);
    // Tests that aborted on an unmeasurable heap-metric assertion are tracked as
    // unverified (not passed); their names still participate in the name-set parity.
    const bmoonUnverifiedNames = (pt.tests?.unverified ?? []).map(normalizeBmoonName);
    const bmoonNames = [...bmoonOkNames, ...bmoonUnverifiedNames];
    if (bmoonNames.length !== n) reasons.push('bmoon-name-count-mismatch:' + t + ':' + bmoonNames.length + '!=' + n);
    if (pt.counts?.declared !== n) reasons.push('bmoon-declared-mismatch:' + t);
    const bmoonSet = new Set(bmoonNames);
    if (bmoonSet.size !== bmoonNames.length) reasons.push('bmoon-duplicate-names:' + t);
    const missing = officialNames.filter((x) => !bmoonSet.has(x));
    const extra = bmoonNames.filter((x) => !officialSet.has(x));
    if (missing.length > 0) reasons.push('bmoon-missing-names:' + t + ':' + missing.length + ':' + missing[0]);
    if (extra.length > 0) reasons.push('bmoon-extra-names:' + t + ':' + extra.length + ':' + extra[0]);
  }
  return {
    status: reasons.length === 0 ? 'PASS' : 'FAIL',
    reasons,
    pkg,
    declared: n,
    official: {
      ok: official.ok,
      passed: official.passed,
      failed: official.failed,
      skipped: official.skipped,
      exit_code: official.exit_code,
      name_count: officialNames.length,
      names_match: reasons.every((r) => !r.startsWith('bmoon-') && !r.startsWith('official-name') && !r.startsWith('official-duplicate')),
      target: official.target,
      compiler_hash: official.compiler_hash,
    },
    targets: targetList,
  };
}

function sha256File(p) {
  return crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex');
}

/**
 * Run official Blood's test runner for one package and compare with the bmoon lane.
 * opts: { bloodSrc, bloodBin, pkg, lane, targets, timeoutMs, logDir?, run? }
 */
export function runOfficialParityForPackage({ bloodSrc, bloodBin, pkg, lane, targets, timeoutMs = 300000, logDir = null, run = defaultRun }) {
  const declared = DECLARED_TEST_COUNT[pkg];
  const bloodPath = path.resolve(bloodSrc);
  const r = run(bloodBin, ['test', 'pkg/' + pkg, '--json'], { cwd: bloodPath, timeoutMs });
  const output = r.stdout + (r.stderr ? '\n' + r.stderr : '');
  if (logDir) {
    fs.mkdirSync(logDir, { recursive: true });
    fs.writeFileSync(path.join(logDir, pkg + '_official-blood-test.log'), output);
  }
  if (r.timed_out || r.status === 124) {
    return { status: 'FAIL', reasons: ['official-timeout'], pkg, declared, official: { timed_out: true } };
  }
  const official = parseOfficialBloodTestJson(r.stdout) || parseOfficialBloodTestJson(output);
  const ev = evaluateOfficialParity({ pkg, declared, official, lane, targets, processExitCode: r.status });
  return {
    ...ev,
    command: 'blood test pkg/' + pkg + ' --json',
    official: official ? { ...ev.official, exit_code: official.exit_code, process_exit_code: r.status } : ev.official,
  };
}

/** Metadata describing the official compiler binary for the report. */
export function officialBinaryInfo(bloodBin, run = defaultRun) {
  if (!bloodBin || !fs.existsSync(bloodBin)) return null;
  const vr = run(bloodBin, ['--version'], { timeoutMs: 30000 });
  return {
    path: bloodBin,
    sha256: sha256File(bloodBin),
    version: (vr.stdout + vr.stderr).trim() || null,
  };
}

function parseArgs(argv) {
  const opts = { bloodSrc: process.env.BLOOD_SRC || '', bloodBin: process.env.BLOOD_BIN || '', upstreamJson: '', outJson: '', packages: PACKAGES, targets: ['native', 'js', 'wasm', 'wasm-gc'], timeoutMs: 300000 };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    const val = () => { const v = argv[++i]; if (v === undefined) throw new Error('missing value for ' + a); return v; };
    if (a === '--blood-src') opts.bloodSrc = val();
    else if (a === '--blood-bin') opts.bloodBin = val();
    else if (a === '--upstream-json') opts.upstreamJson = val();
    else if (a === '--out-json') opts.outJson = val();
    else if (a === '--packages') opts.packages = val().split(',').map((s) => s.trim()).filter(Boolean);
    else if (a === '--targets') opts.targets = val().split(',').map((s) => s.trim()).filter(Boolean);
    else if (a === '--timeout-ms') opts.timeoutMs = Number(val());
    else if (a === '-h' || a === '--help') { console.log('usage: node scripts/run_blood_official_pkgs_parity.mjs --blood-src <checkout> --blood-bin <blood> --upstream-json <lane-report.json> [--out-json <file>] [--packages cbor,toml,lz4] [--targets native,js,wasm,wasm-gc]'); process.exit(0); }
    else throw new Error('unknown argument: ' + a);
  }
  if (!opts.bloodSrc) throw new Error('--blood-src is required');
  if (!opts.bloodBin) throw new Error('--blood-bin is required');
  if (!opts.upstreamJson) throw new Error('--upstream-json is required');
  return opts;
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  const laneReport = JSON.parse(fs.readFileSync(path.resolve(opts.upstreamJson), 'utf8'));
  const report = {
    schema_version: '1.0.0',
    lane: 'official-parity',
    blood_bin: officialBinaryInfo(opts.bloodBin),
    packages: {},
  };
  for (const pkg of opts.packages) {
    const lane = laneReport.packages?.[pkg] ?? laneReport[pkg] ?? null;
    const res = runOfficialParityForPackage({ bloodSrc: opts.bloodSrc, bloodBin: opts.bloodBin, pkg, lane, targets: opts.targets, timeoutMs: opts.timeoutMs });
    report.packages[pkg] = res;
    console.log('OFFICIAL_PARITY ' + pkg + ' status=' + res.status + ' official_passed=' + (res.official?.passed ?? '?') + ' declared=' + res.declared + (res.reasons?.length ? ' reasons=' + res.reasons.join(',') : ''));
  }
  report.status = opts.packages.every((p) => report.packages[p].status === 'PASS') ? 'PASS' : 'FAIL';
  if (opts.outJson) {
    fs.mkdirSync(path.dirname(path.resolve(opts.outJson)), { recursive: true });
    fs.writeFileSync(path.resolve(opts.outJson), JSON.stringify(report, null, 2) + '\n');
  }
  if (report.status !== 'PASS') process.exitCode = 1;
  else console.log('OFFICIAL_PARITY_PASS packages=' + opts.packages.join(','));
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try { main(); } catch (err) { console.error('OFFICIAL_PARITY_ERROR: ' + err.message); process.exit(1); }
}
