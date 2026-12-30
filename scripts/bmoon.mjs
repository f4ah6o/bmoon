#!/usr/bin/env node
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');
const VALID_TARGETS = ['native', 'js', 'wasm', 'wasm-gc'];

function usage() {
  console.log(`bmoon - Pure MoonBit Blood transpiler CLI

Usage:
  bmoon check <dir|file> [--module <name>] [--compat generic|blood-browser-js]
              [--targets native,js,wasm,wasm-gc] [--json]
  bmoon transpile <dir|file> -o <out_dir> [--module <name>] [--pkg-prefix <p>]
                  [--runtime-pkg <pkg>] [--runtime-path <path>] [--compat generic|blood-browser-js]
                  [--prod] [--force] [--json]
  bmoon report <dir|file> --format json [--module <name>] [--compat generic|blood-browser-js]
  bmoon compat-report [--json]
  bmoon test <dir|file> [--targets native,js,wasm,wasm-gc] [--module <name>]
             [--compat generic|blood-browser-js] [--json]
  bmoon test --differential <dir|file> [--blood-bin <path>] [--targets native,js,wasm,wasm-gc] [--json]
`);
}

function emitCliError(cmd, message, wantJson) {
  if (wantJson) {
    console.log(JSON.stringify({
      schema_version: '1.0.0',
      command: cmd || '',
      status: 'error',
      diagnostics: [{
        code: 'BM4001',
        severity: 'error',
        stage: 'cli',
        file: '',
        line: 0,
        col: 0,
        message,
      }],
    }));
  } else {
    console.error(`[BM4001] error(cli): ${message}`);
  }
  process.exit(2);
}

function parseTargets(raw, cmd, wantJson) {
  const list = String(raw || '')
    .split(',')
    .map((x) => x.trim())
    .filter(Boolean);
  if (list.length === 0) {
    emitCliError(cmd, 'option \'--targets\' requires at least one target (native, js, wasm, wasm-gc)', wantJson);
  }
  const seen = new Set();
  const deduped = [];
  for (const t of list) {
    if (!VALID_TARGETS.includes(t)) {
      emitCliError(cmd, `unsupported target '${t}' (expected one of ${VALID_TARGETS.join(', ')})`, wantJson);
    }
    if (!seen.has(t)) {
      seen.add(t);
      deduped.push(t);
    }
  }
  return deduped;
}

function parseArgs(argv) {
  const args = argv.slice(2);
  if (args.length === 0 || args[0] === '-h' || args[0] === '--help') {
    usage();
    process.exit(0);
  }
  const cmd = args[0];
  const wantJsonEarly = args.includes('--json') || cmd === 'report';
  const takeVal = (flag, idx) => {
    const v = args[idx + 1];
    if (v === undefined || v.startsWith('-')) {
      emitCliError(cmd, `option '${flag}' requires a value`, wantJsonEarly);
    }
    return v;
  };
  const opts = {
    cmd,
    input: '',
    out: '',
    format: '',
    module: '',
    pkgPrefix: '',
    runtimePkg: '',
    runtimePath: REPO_ROOT,
    compat: 'generic',
    prod: false,
    force: false,
    differential: false,
    bloodBin: process.env.BMOON_BLOOD_BIN || process.env.BLOOD_BIN || '',
    targets: 'native,js,wasm,wasm-gc',
    targetsExplicit: false,
  };
  for (let i = 1; i < args.length; i++) {
    const a = args[i];
    if (a === '-o' || a === '--out') { opts.out = takeVal(a, i); i++; }
    else if (a === '--format') { opts.format = takeVal(a, i); i++; }
    else if (a === '--json') opts.format = 'json';
    else if (a === '--module') { opts.module = takeVal(a, i); i++; }
    else if (a === '--pkg-prefix') { opts.pkgPrefix = takeVal(a, i); i++; }
    else if (a === '--runtime-pkg') { opts.runtimePkg = takeVal(a, i); i++; }
    else if (a === '--runtime-path') { opts.runtimePath = takeVal(a, i); i++; }
    else if (a === '--compat') { opts.compat = takeVal(a, i); i++; }
    else if (a === '--prod') opts.prod = true;
    else if (a === '--force') opts.force = true;
    else if (a === '--differential') opts.differential = true;
    else if (a === '--blood-bin') { opts.bloodBin = takeVal(a, i); i++; }
    else if (a === '--targets') { opts.targets = takeVal(a, i); opts.targetsExplicit = true; i++; }
    else if (a === '-h' || a === '--help') { usage(); process.exit(0); }
    else if (!a.startsWith('-') && !opts.input) opts.input = a;
    else {
      emitCliError(cmd, `unknown argument '${a}'`, wantJsonEarly);
    }
  }
  return opts;
}

function buildMoonCliEnv(opts, overrides = {}) {
  const resolvedInput = opts.input ? path.resolve(opts.input) : '';
  const resolvedOut = opts.out ? path.resolve(opts.out) : '';
  const resolvedRuntime = opts.runtimePath ? path.resolve(opts.runtimePath) : '';
  return {
    ...process.env,
    BMOON_CLI_CMD: overrides.cmd ?? opts.cmd,
    BMOON_CLI_INPUT: overrides.input ?? resolvedInput,
    BMOON_CLI_OUT: overrides.out ?? resolvedOut,
    BMOON_CLI_FORMAT: overrides.format ?? (opts.format || (opts.cmd === 'report' ? 'json' : 'text')),
    BMOON_CLI_MODULE: opts.module,
    BMOON_CLI_PKG_PREFIX: opts.pkgPrefix,
    BMOON_CLI_RUNTIME_PKG: opts.runtimePkg,
    BMOON_CLI_RUNTIME_PATH: resolvedRuntime,
    BMOON_CLI_COMPAT: opts.compat,
    BMOON_CLI_PROD: opts.prod ? '1' : '0',
    BMOON_CLI_FORCE: overrides.force ?? (opts.force ? '1' : '0'),
    BMOON_CLI_TARGETS: overrides.targets ?? (opts.targetsExplicit ? opts.targets : ''),
  };
}

const opts = parseArgs(process.argv);
const wantJson = opts.format === 'json' || opts.cmd === 'report';

if (!['check', 'transpile', 'report', 'compat-report', 'test'].includes(opts.cmd)) {
  if (!wantJson) usage();
  emitCliError(opts.cmd, `unknown subcommand '${opts.cmd}'`, wantJson);
}

const parsedTargets = parseTargets(opts.targets, opts.cmd, wantJson);
opts.targets = parsedTargets.join(',');

if (opts.cmd === 'compat-report') {
  const matrixPath = path.join(REPO_ROOT, 'docs', 'compatibility', 'blood-compat-matrix.json');
  if (!fs.existsSync(matrixPath)) {
    emitCliError('compat-report', `compatibility matrix not found: ${matrixPath}`, wantJson);
  }
  let matrix;
  try {
    matrix = JSON.parse(fs.readFileSync(matrixPath, 'utf8'));
  } catch (err) {
    emitCliError('compat-report', `failed to parse compatibility matrix: ${err.message}`, wantJson);
  }
  if (wantJson) {
    console.log(JSON.stringify(matrix));
  } else {
    const c = matrix.summary || {};
    console.log(
      `BMOON_COMPAT_MATRIX schema=${matrix.schema_version || 'unknown'} total=${c.total_cases ?? 0} supported=${c.supported ?? 0} diagnostic_rejected=${c.diagnostic_rejected ?? 0} unsupported=${c.unsupported ?? 0} unclassified=${c.unclassified ?? 0}`,
    );
  }
  process.exit(0);
}

if (opts.cmd === 'test') {
  if (opts.differential) {
    const diffScript = path.join(REPO_ROOT, 'scripts', 'run_blood_differential.mjs');
    if (fs.existsSync(diffScript) && opts.bloodBin && fs.existsSync(opts.bloodBin)) {
      const res = spawnSync(
        process.execPath,
        [
          diffScript,
          '--input', path.resolve(opts.input || '.'),
          '--blood-bin', path.resolve(opts.bloodBin),
          '--targets', opts.targets,
          ...(opts.format === 'json' ? ['--json'] : []),
        ],
        { cwd: REPO_ROOT, stdio: 'inherit' },
      );
      process.exit(res.status ?? 1);
    }
    const payload = {
      schema_version: '1.0.0',
      command: 'test --differential',
      status: 'BLOCKED',
      reason: !opts.bloodBin
        ? 'no pinned official Blood reference compiler provided (set --blood-bin or BMOON_BLOOD_BIN)'
        : !fs.existsSync(opts.bloodBin)
          ? `Blood reference binary not found: ${opts.bloodBin}`
          : 'differential runner not installed yet',
      input: opts.input ? path.resolve(opts.input) : '',
      targets: parsedTargets,
      diagnostics: [
        {
          code: 'BM5001',
          severity: 'error',
          stage: 'differential',
          file: opts.bloodBin || '',
          line: 0,
          col: 0,
          message: 'BLOCKED: real Blood reference compiler required for differential verification',
        },
      ],
    };
    if (opts.format === 'json') {
      console.log(JSON.stringify(payload));
    } else {
      console.error(`[BM5001] BLOCKED(differential): ${payload.reason}`);
    }
    process.exit(3);
  }

  // Non-differential `bmoon test <dir|file> [--targets ...]`
  if (!opts.input) {
    emitCliError('test', 'missing input Blood source path', wantJson);
  }
  const resolvedInput = path.resolve(opts.input);
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-cli-test-'));
  try {
    const trRes = spawnSync('moon', ['run', 'tools/bmoon_cli', '--target', 'js'], {
      cwd: REPO_ROOT,
      env: buildMoonCliEnv(opts, {
        cmd: 'transpile',
        input: resolvedInput,
        out: tmpDir,
        format: 'json',
        force: '1',
        targets: opts.targets,
      }),
      encoding: 'utf8',
    });
    if (trRes.status !== 0) {
      if (wantJson) {
        console.log((trRes.stdout || '').trim() || JSON.stringify({
          schema_version: '1.0.0',
          command: 'test',
          status: 'error',
          input: resolvedInput,
          targets: parsedTargets,
          stderr: (trRes.stderr || '').trim(),
        }));
      } else {
        if (trRes.stdout) process.stdout.write(trRes.stdout);
        if (trRes.stderr) process.stderr.write(trRes.stderr);
      }
      process.exit(trRes.status ?? 1);
    }

    const results = {};
    let allOk = true;
    for (const target of parsedTargets) {
      const mt = spawnSync('moon', ['test', '--target', target], {
        cwd: tmpDir,
        encoding: 'utf8',
      });
      const m = /Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)/.exec(mt.stdout || '');
      const executed = m ? Number(m[1]) : 0;
      const passed = m ? Number(m[2]) : 0;
      const failed = m ? Number(m[3]) : 0;
      const ok = mt.status === 0 && failed === 0;
      if (!ok) allOk = false;
      results[target] = {
        status: ok ? 'ok' : 'error',
        exit_code: mt.status ?? 1,
        executed,
        passed,
        failed,
        ...(ok ? {} : { output: `${mt.stdout || ''}${mt.stderr || ''}`.trim() }),
      };
    }

    if (wantJson) {
      console.log(JSON.stringify({
        schema_version: '1.0.0',
        command: 'test',
        status: allOk ? 'ok' : 'error',
        input: resolvedInput,
        targets: parsedTargets,
        results,
      }));
    } else {
      for (const target of parsedTargets) {
        const r = results[target];
        console.log(
          `${r.status === 'ok' ? 'OK' : 'FAIL'} test (${target}): executed=${r.executed} passed=${r.passed} failed=${r.failed}`,
        );
        if (r.output) console.error(r.output);
      }
    }
    process.exit(allOk ? 0 : 1);
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
}

if (opts.cmd === 'check' && opts.targetsExplicit) {
  if (!opts.input) {
    emitCliError('check', 'missing input Blood source path', wantJson);
  }
  const resolvedInput = path.resolve(opts.input);
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-cli-check-'));
  try {
    const trRes = spawnSync('moon', ['run', 'tools/bmoon_cli', '--target', 'js'], {
      cwd: REPO_ROOT,
      env: buildMoonCliEnv(opts, {
        cmd: 'transpile',
        input: resolvedInput,
        out: tmpDir,
        format: 'json',
        force: '1',
        targets: opts.targets,
      }),
      encoding: 'utf8',
    });
    if (trRes.status !== 0) {
      if (wantJson) {
        console.log((trRes.stdout || '').trim() || JSON.stringify({
          schema_version: '1.0.0',
          command: 'check',
          status: 'error',
          input: resolvedInput,
          targets: parsedTargets,
          stderr: (trRes.stderr || '').trim(),
        }));
      } else {
        if (trRes.stdout) process.stdout.write(trRes.stdout);
        if (trRes.stderr) process.stderr.write(trRes.stderr);
      }
      process.exit(trRes.status ?? 1);
    }
    const baseReport = JSON.parse(trRes.stdout.trim());
    const targetChecks = {};
    let allOk = true;
    for (const target of parsedTargets) {
      const mc = spawnSync('moon', ['check', '--target', target], {
        cwd: tmpDir,
        encoding: 'utf8',
      });
      const ok = mc.status === 0;
      if (!ok) allOk = false;
      targetChecks[target] = {
        status: ok ? 'ok' : 'error',
        exit_code: mc.status ?? 1,
        ...(ok ? {} : { output: `${mc.stdout || ''}${mc.stderr || ''}`.trim() }),
      };
    }
    if (wantJson) {
      console.log(JSON.stringify({
        ...baseReport,
        command: 'check',
        status: allOk ? 'ok' : 'error',
        output: '',
        targets: parsedTargets,
        target_checks: targetChecks,
      }));
    } else {
      console.log(
        `${allOk ? 'OK' : 'FAIL'} check: files=${baseReport.summary.files} modules=${baseReport.summary.modules} targets=${parsedTargets.join(',')}`,
      );
      for (const target of parsedTargets) {
        if (targetChecks[target].output) {
          console.error(`[${target}]
${targetChecks[target].output}`);
        }
      }
    }
    process.exit(allOk ? 0 : 1);
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
}

const res = spawnSync('moon', ['run', 'tools/bmoon_cli', '--target', 'js'], {
  cwd: REPO_ROOT,
  env: buildMoonCliEnv(opts),
  stdio: 'inherit',
});

process.exit(res.status ?? 1);
