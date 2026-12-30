#!/usr/bin/env node
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');

function usage() {
  console.log(`bmoon - Pure MoonBit Blood transpiler CLI

Usage:
  bmoon check <dir|file> [--module <name>] [--compat generic|blood-browser-js] [--json]
  bmoon transpile <dir|file> -o <out_dir> [--module <name>] [--pkg-prefix <p>]
                  [--runtime-pkg <pkg>] [--runtime-path <path>] [--compat generic|blood-browser-js]
                  [--prod] [--force] [--json]
  bmoon report <dir|file> --format json [--module <name>] [--compat generic|blood-browser-js]
  bmoon test --differential <dir|file> [--blood-bin <path>] [--targets native,js,wasm,wasm-gc] [--json]
`);
}

function parseArgs(argv) {
  const args = argv.slice(2);
  if (args.length === 0 || args[0] === '-h' || args[0] === '--help') {
    usage();
    process.exit(0);
  }
  const cmd = args[0];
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
    bloodBin: process.env.BMOON_BLOOD_BIN || '',
    targets: 'native,js,wasm,wasm-gc',
  };
  for (let i = 1; i < args.length; i++) {
    const a = args[i];
    if (a === '-o' || a === '--out') opts.out = args[++i] || '';
    else if (a === '--format') opts.format = args[++i] || '';
    else if (a === '--json') opts.format = 'json';
    else if (a === '--module') opts.module = args[++i] || '';
    else if (a === '--pkg-prefix') opts.pkgPrefix = args[++i] || '';
    else if (a === '--runtime-pkg') opts.runtimePkg = args[++i] || '';
    else if (a === '--runtime-path') opts.runtimePath = args[++i] || '';
    else if (a === '--compat') opts.compat = args[++i] || 'generic';
    else if (a === '--prod') opts.prod = true;
    else if (a === '--force') opts.force = true;
    else if (a === '--differential') opts.differential = true;
    else if (a === '--blood-bin') opts.bloodBin = args[++i] || '';
    else if (a === '--targets') opts.targets = args[++i] || '';
    else if (a === '-h' || a === '--help') { usage(); process.exit(0); }
    else if (!a.startsWith('-') && !opts.input) opts.input = a;
    else {
      console.error(`[BM4001] error(cli): unknown argument '${a}'`);
      process.exit(2);
    }
  }
  return opts;
}

const opts = parseArgs(process.argv);

if (!['check', 'transpile', 'report', 'test'].includes(opts.cmd)) {
  console.error(`[BM4001] error(cli): unknown subcommand '${opts.cmd}'`);
  usage();
  process.exit(2);
}

if (opts.cmd === 'test') {
  if (!opts.differential) {
    console.error('[BM4001] error(cli): bmoon test currently requires --differential <dir>');
    process.exit(2);
  }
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
    targets: opts.targets.split(',').filter(Boolean),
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

const resolvedInput = opts.input ? path.resolve(opts.input) : '';
const resolvedOut = opts.out ? path.resolve(opts.out) : '';
const resolvedRuntime = opts.runtimePath ? path.resolve(opts.runtimePath) : '';

const env = {
  ...process.env,
  BMOON_CLI_CMD: opts.cmd,
  BMOON_CLI_INPUT: resolvedInput,
  BMOON_CLI_OUT: resolvedOut,
  BMOON_CLI_FORMAT: opts.format || (opts.cmd === 'report' ? 'json' : 'text'),
  BMOON_CLI_MODULE: opts.module,
  BMOON_CLI_PKG_PREFIX: opts.pkgPrefix,
  BMOON_CLI_RUNTIME_PKG: opts.runtimePkg,
  BMOON_CLI_RUNTIME_PATH: resolvedRuntime,
  BMOON_CLI_COMPAT: opts.compat,
  BMOON_CLI_PROD: opts.prod ? '1' : '0',
  BMOON_CLI_FORCE: opts.force ? '1' : '0',
};

const res = spawnSync('moon', ['run', 'tools/bmoon_cli', '--target', 'js'], {
  cwd: REPO_ROOT,
  env,
  stdio: 'inherit',
});

process.exit(res.status ?? 1);
