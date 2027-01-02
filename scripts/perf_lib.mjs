import { spawnSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

let usrBinTimeSupport = null;

export function hasUsrBinTime() {
  if (usrBinTimeSupport !== null) return usrBinTimeSupport;
  if (!fs.existsSync('/usr/bin/time')) {
    usrBinTimeSupport = false;
    return usrBinTimeSupport;
  }
  // /usr/bin/time exists on macOS/BSD too, but only GNU time supports `-v`
  // (the output parsed for peak RSS). Probe it once so non-Linux hosts fall
  // back to plain wall-clock timing instead of failing every child process.
  const probe = spawnSync('/usr/bin/time', ['-v', process.execPath, '-e', '0'], { encoding: 'utf8' });
  usrBinTimeSupport = probe.status === 0;
  return usrBinTimeSupport;
}

export function runTimedCommand(cmd, args, opts = {}) {
  const cwd = opts.cwd || process.cwd();
  const env = opts.env || process.env;
  const useTime = opts.measureRss !== false && hasUsrBinTime();
  const actualCmd = useTime ? '/usr/bin/time' : cmd;
  const actualArgs = useTime ? ['-v', cmd, ...args] : args;

  const t0 = process.hrtime.bigint();
  const res = spawnSync(actualCmd, actualArgs, {
    cwd,
    env,
    encoding: 'utf8',
    maxBuffer: 64 * 1024 * 1024,
    timeout: opts.timeoutMs || 600000,
  });
  const t1 = process.hrtime.bigint();
  const elapsedMs = Number(t1 - t0) / 1e6;

  let peakRssMib = null;
  let userSec = null;
  let sysSec = null;
  let cleanStderr = res.stderr || '';
  if (useTime && cleanStderr) {
    const mRss = cleanStderr.match(/Maximum resident set size \(kbytes\):\s*(\d+)/);
    if (mRss) peakRssMib = parseInt(mRss[1], 10) / 1024;
    const mUser = cleanStderr.match(/User time \(seconds\):\s*([0-9.]+)/);
    if (mUser) userSec = parseFloat(mUser[1]);
    const mSys = cleanStderr.match(/System time \(seconds\):\s*([0-9.]+)/);
    if (mSys) sysSec = parseFloat(mSys[1]);
  }

  return {
    command: [cmd, ...args].join(' '),
    exit_code: res.status,
    signal: res.signal || null,
    elapsed_ms: elapsedMs,
    peak_rss_mib: peakRssMib,
    user_sec: userSec,
    sys_sec: sysSec,
    stdout: res.stdout || '',
    stderr: cleanStderr,
    error: res.error ? String(res.error) : null,
  };
}

export function computeStats(samples) {
  if (!Array.isArray(samples) || samples.length === 0) {
    return null;
  }
  for (const x of samples) {
    if (typeof x !== 'number' || !Number.isFinite(x)) {
      return null;
    }
  }
  const sorted = [...samples].sort((a, b) => a - b);
  const n = sorted.length;
  const median = n % 2 === 1 ? sorted[(n - 1) / 2] : (sorted[n / 2 - 1] + sorted[n / 2]) / 2;
  const p95Idx = Math.min(n - 1, Math.ceil(n * 0.95) - 1);
  const p95 = sorted[p95Idx];
  const p25 = sorted[Math.floor(n * 0.25)];
  const p75 = sorted[Math.floor(n * 0.75)];
  const mean = sorted.reduce((a, b) => a + b, 0) / n;
  const variance = sorted.reduce((acc, v) => acc + (v - mean) ** 2, 0) / n;
  const stddev = Math.sqrt(variance);
  const cvPct = mean > 0 ? (stddev / mean) * 100 : null;
  return {
    count: n,
    median,
    p95,
    min: sorted[0],
    max: sorted[n - 1],
    mean,
    stddev,
    iqr: p75 - p25,
    cv_pct: cvPct,
    raw: samples,
  };
}

export function hashDirectory(dir, filterFn = null) {
  if (!fs.existsSync(dir)) {
    return { sha256: null, file_count: 0, total_bytes: 0, total_lines: 0, files: [] };
  }
  const files = [];
  function walk(d) {
    const entries = fs.readdirSync(d, { withFileTypes: true }).sort((a, b) => (a.name < b.name ? -1 : a.name > b.name ? 1 : 0));
    for (const e of entries) {
      if (e.name === '_build' || e.name === 'target' || e.name === '.git' || e.name === '.bmoon-generated') continue;
      const full = path.join(d, e.name);
      if (e.isDirectory()) walk(full);
      else if (e.isFile()) {
        const rel = path.relative(dir, full).split(path.sep).join('/');
        if (!filterFn || filterFn(rel)) files.push({ rel, full });
      }
    }
  }
  walk(dir);
  files.sort((a, b) => (a.rel < b.rel ? -1 : a.rel > b.rel ? 1 : 0));
  const h = crypto.createHash('sha256');
  let totalBytes = 0;
  let totalLines = 0;
  for (const f of files) {
    const content = fs.readFileSync(f.full);
    h.update(f.rel, 'utf8');
    h.update('\0');
    h.update(content);
    h.update('\0');
    totalBytes += content.length;
    const txt = content.toString('utf8');
    totalLines += txt.length === 0 ? 0 : txt.split('\n').length - (txt.endsWith('\n') ? 1 : 0);
  }
  return {
    sha256: h.digest('hex'),
    file_count: files.length,
    total_bytes: totalBytes,
    total_lines: totalLines,
    files: files.map((f) => f.rel),
  };
}

export function captureEnvironment(repoRoot) {
  const gitSha = spawnSync('git', ['rev-parse', 'HEAD'], { cwd: repoRoot, encoding: 'utf8' });
  const moonVer = spawnSync('moon', ['version', '--all'], { cwd: repoRoot, encoding: 'utf8' });
  const cpus = os.cpus() || [];
  return {
    timestamp_utc: new Date().toISOString(),
    git_sha: gitSha.status === 0 ? gitSha.stdout.trim() : null,
    os_platform: os.platform(),
    os_release: os.release(),
    arch: os.arch(),
    cpu_model: cpus.length > 0 ? cpus[0].model : 'unknown',
    cpu_cores: cpus.length,
    total_mem_mib: Math.round(os.totalmem() / (1024 * 1024)),
    node_version: process.version,
    moon_version: moonVer.status === 0 ? moonVer.stdout.trim() : null,
    has_usr_bin_time: hasUsrBinTime(),
    ci_runner: process.env.RUNNER_NAME || process.env.GITHUB_ACTIONS || 'local',
  };
}

export const SHA256_HEX_RE = /^[0-9a-f]{64}$/;

export function isValidSha256(val) {
  return typeof val === 'string' && SHA256_HEX_RE.test(val);
}

export function isBalancedAbbaOrder(order) {
  if (!Array.isArray(order) || order.length === 0 || order.length % 4 !== 0) {
    return false;
  }
  for (let i = 0; i < order.length; i += 4) {
    const blk = order.slice(i, i + 4).join('');
    if (blk !== 'ABBA' && blk !== 'BAAB') {
      return false;
    }
  }
  return true;
}

export function computeCorpusDigest(corpusMeta, seed) {
  const h = crypto.createHash('sha256');
  h.update(`seed=${seed}\0`, 'utf8');
  for (const key of Object.keys(corpusMeta || {}).sort()) {
    const m = corpusMeta[key] || {};
    h.update(`${key}:${m.actual_lines ?? ''}:${m.actual_bytes ?? ''}:${m.input_sha256 ?? ''}\0`, 'utf8');
  }
  return h.digest('hex');
}

export function verifyAbbaCaseIntegrity(caseKey, expectedInputSha256, samplesA, samplesB, order) {
  const errors = [];
  if (!isValidSha256(expectedInputSha256)) {
    errors.push(`invalid_expected_input_sha256:${caseKey}`);
  }
  if (!Array.isArray(samplesA) || !Array.isArray(samplesB) || samplesA.length === 0 || samplesB.length === 0) {
    errors.push(`empty_samples:${caseKey}`);
    return {
      ok: false,
      bit_identical_output: false,
      output_sha256: null,
      base_output_sha256: null,
      cand_output_sha256: null,
      errors,
    };
  }
  if (samplesA.length !== samplesB.length) {
    errors.push(`sample_count_mismatch:${caseKey}:${samplesA.length}!=${samplesB.length}`);
  }
  if (!isBalancedAbbaOrder(order) || order.length !== samplesA.length + samplesB.length) {
    errors.push(`unbalanced_abba_order:${caseKey}`);
  }
  const checkSide = (side, samples) => {
    const outHashes = new Set();
    for (let i = 0; i < samples.length; i++) {
      const s = samples[i];
      if (!s || typeof s !== 'object') {
        errors.push(`invalid_sample:${caseKey}:${side}[${i}]`);
        continue;
      }
      if (s.exit_code !== undefined && s.exit_code !== 0) {
        errors.push(`nonzero_exit:${caseKey}:${side}[${i}]=${s.exit_code}`);
      }
      if (typeof s.elapsed_ms !== 'number' || !Number.isFinite(s.elapsed_ms) || s.elapsed_ms <= 0) {
        errors.push(`invalid_elapsed_ms:${caseKey}:${side}[${i}]=${s.elapsed_ms}`);
      }
      if (!isValidSha256(s.input_sha256)) {
        errors.push(`invalid_input_sha256:${caseKey}:${side}[${i}]=${String(s.input_sha256)}`);
      } else if (isValidSha256(expectedInputSha256) && s.input_sha256 !== expectedInputSha256) {
        errors.push(`input_sha256_mismatch:${caseKey}:${side}[${i}]`);
      }
      if (!isValidSha256(s.output_sha256)) {
        errors.push(`invalid_output_sha256:${caseKey}:${side}[${i}]=${String(s.output_sha256)}`);
      } else {
        outHashes.add(s.output_sha256);
      }
      if (typeof s.output_bytes !== 'number' || !Number.isFinite(s.output_bytes) || s.output_bytes <= 0) {
        errors.push(`empty_output_bytes:${caseKey}:${side}[${i}]=${s.output_bytes}`);
      }
      if (s.deterministic !== true) {
        errors.push(`nondeterministic:${caseKey}:${side}[${i}]=${String(s.deterministic)}`);
      }
    }
    if (outHashes.size > 1) {
      errors.push(`unstable_output_sha256:${caseKey}:${side}`);
    }
    return outHashes.size === 1 ? [...outHashes][0] : null;
  };
  const baseHash = checkSide('base', samplesA);
  const candHash = checkSide('cand', samplesB);
  const hashesValid = isValidSha256(baseHash) && isValidSha256(candHash);
  const bitIdentical = hashesValid && baseHash === candHash && errors.length === 0;
  if (hashesValid && baseHash !== candHash) {
    errors.push(`output_sha256_mismatch:${caseKey}:${baseHash}!=${candHash}`);
  }
  return {
    ok: errors.length === 0,
    bit_identical_output: bitIdentical,
    output_sha256: bitIdentical ? candHash : null,
    base_output_sha256: baseHash,
    cand_output_sha256: candHash,
    errors,
  };
}

/**
 * Strict validator for benchmark records. Never coerces missing/invalid fields to PASS.
 */
export function validateRunResult(rec, expected = {}) {
  const errors = [];
  if (!rec || typeof rec !== 'object') {
    return { status: 'FAIL', errors: ['record is null or non-object'] };
  }
  if (rec.exit_code !== 0) {
    errors.push(`non-zero exit_code=${rec.exit_code}`);
  }
  if (typeof rec.errors === 'number' && rec.errors !== 0) {
    errors.push(`non-zero compilation errors=${rec.errors}`);
  }
  if (typeof rec.median_ms !== 'number' || !Number.isFinite(rec.median_ms) || rec.median_ms <= 0) {
    errors.push(`invalid or zero median_ms=${rec.median_ms}`);
  }
  if (expected.requireRss !== false) {
    if (typeof rec.peak_rss_mib !== 'number' || !Number.isFinite(rec.peak_rss_mib) || rec.peak_rss_mib <= 0) {
      errors.push(`missing or invalid peak_rss_mib=${rec.peak_rss_mib}`);
    }
  }
  if (expected.requireInputHash === true && !isValidSha256(rec.input_sha256)) {
    errors.push(`missing or invalid input_sha256=${String(rec.input_sha256)}`);
  }
  if (expected.input_sha256 && rec.input_sha256 !== expected.input_sha256) {
    errors.push(`input_sha256 mismatch: got=${rec.input_sha256} expected=${expected.input_sha256}`);
  }
  if (expected.requireOutputHash === true && !isValidSha256(rec.output_sha256)) {
    errors.push(`missing or invalid output_sha256=${String(rec.output_sha256)}`);
  } else if (rec.output_sha256 !== undefined && expected.validateOutputHash !== false && !isValidSha256(rec.output_sha256)) {
    errors.push(`invalid output_sha256=${String(rec.output_sha256)}`);
  }
  if (expected.min_emitted_files !== undefined) {
    if (typeof rec.emitted_files !== 'number' || rec.emitted_files < expected.min_emitted_files) {
      errors.push(`empty or partial output: emitted_files=${rec.emitted_files} < ${expected.min_emitted_files}`);
    }
  }
  if (expected.requireNonEmptyOutput !== false) {
    if (typeof rec.output_bytes !== 'number' || rec.output_bytes <= 0) {
      errors.push(`empty output: output_bytes=${rec.output_bytes}`);
    }
  }
  if (expected.expected_answer !== undefined && rec.answer !== expected.expected_answer) {
    errors.push(`wrong answer: got=${rec.answer} expected=${expected.expected_answer}`);
  }
  if (typeof rec.input_lines === 'number' && rec.input_lines > 0) {
    if (typeof rec.lines_per_sec !== 'number' || !Number.isFinite(rec.lines_per_sec) || rec.lines_per_sec <= 0) {
      errors.push(`missing or invalid lines_per_sec=${rec.lines_per_sec}`);
    } else if (typeof rec.median_ms === 'number' && rec.median_ms > 0) {
      const recomputed = rec.input_lines / (rec.median_ms / 1000);
      const relErr = Math.abs(rec.lines_per_sec - recomputed) / recomputed;
      if (!Number.isFinite(relErr) || relErr > 0.05) {
        errors.push(`unit mismatch: lines_per_sec=${rec.lines_per_sec} vs recomputed=${recomputed.toFixed(2)}`);
      }
    }
  }
  if (expected.requireDeterministic !== false && rec.deterministic !== true) {
    errors.push(`determinism not verified: deterministic=${rec.deterministic}`);
  }
  return {
    status: errors.length === 0 ? 'PASS' : 'FAIL',
    errors,
  };
}

export function validateStageProfile(prof) {
  const errors = [];
  if (!prof || typeof prof !== 'object' || !prof.stage_medians_ms) {
    return { status: 'FAIL', errors: ['missing stage_medians_ms'] };
  }
  const reqStages = ['lex_ms', 'parse_ms', 'analyze_ms', 'lower_ms', 'emit_ms'];
  for (const k of reqStages) {
    const v = prof.stage_medians_ms[k];
    if (typeof v !== 'number' || !Number.isFinite(v) || v <= 0) {
      errors.push(`invalid stage median ${k}=${v}`);
    }
  }
  return { status: errors.length === 0 ? 'PASS' : 'FAIL', errors };
}

/**
 * Interleaved ABBA runner: runs A, B, B, A per block so drift/noise hits both sides equally.
 */
export function runAbbaInterleaved(fnA, fnB, { warmup = 3, blocks = 5 } = {}) {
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
      const val = side === 'A' ? fnA() : fnB();
      if (side === 'A') samplesA.push(val);
      else samplesB.push(val);
    }
  }
  const statsA = computeStats(samplesA);
  const statsB = computeStats(samplesB);
  const speedupPct = statsA && statsB && statsA.median > 0
    ? ((statsA.median - statsB.median) / statsA.median) * 100
    : null;
  const ratio = statsA && statsB && statsB.median > 0 ? statsA.median / statsB.median : null;
  return {
    order,
    a: statsA,
    b: statsB,
    speedup_pct: speedupPct,
    ratio_a_over_b: ratio,
  };
}
