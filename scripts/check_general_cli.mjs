#!/usr/bin/env node
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');
const CLI = path.join(REPO_ROOT, 'scripts', 'bmoon.mjs');
const FIXTURES = path.join(REPO_ROOT, 'tests', 'fixtures', 'general');

function run(cmd, args, cwd = REPO_ROOT) {
  return spawnSync(cmd, args, { cwd, encoding: 'utf8' });
}

function assert(cond, msg) {
  if (!cond) {
    console.error(`FAIL: ${msg}`);
    process.exit(1);
  }
}

const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'bmoon-cli-e2e-'));
try {
  const positives = [
    { name: 'single_file', module: 'demo/single', expectedMods: ['solo.calc'] },
    { name: 'multi_package', module: 'demo/multi', expectedMods: ['acme.app', 'acme.math', 'acme.stats'] },
    { name: 'unrelated_js', module: 'demo/ujs', expectedMods: ['js', 'js.ast', 'js.parse'] },
    { name: 'with_runtime_pkg', module: 'demo/rtdemo', expectedMods: ['rt.demo'] },
  ];

  for (const pos of positives) {
    const srcDir = path.join(FIXTURES, pos.name);
    const outDir = path.join(tmpRoot, pos.name);

    const chk = run(process.execPath, [CLI, 'check', srcDir, '--module', pos.module]);
    assert(chk.status === 0, `check failed for ${pos.name}: ${chk.stdout}\n${chk.stderr}`);

    const rep = run(process.execPath, [CLI, 'report', srcDir, '--format', 'json', '--module', pos.module]);
    assert(rep.status === 0, `report failed for ${pos.name}: ${rep.stdout}\n${rep.stderr}`);
    const parsed = JSON.parse(rep.stdout.trim());
    assert(parsed.schema_version === '1.0.0', `bad schema_version for ${pos.name}`);
    assert(parsed.status === 'ok', `bad report status for ${pos.name}`);
    assert(parsed.compat_mode === 'generic', `bad compat_mode for ${pos.name}`);
    const modNames = parsed.modules.map((m) => m.name).sort();
    assert(
      JSON.stringify(modNames) === JSON.stringify(pos.expectedMods),
      `modules mismatch for ${pos.name}: got ${JSON.stringify(modNames)} expected ${JSON.stringify(pos.expectedMods)}`,
    );

    const tr = run(process.execPath, [CLI, 'transpile', srcDir, '-o', outDir, '--module', pos.module]);
    assert(tr.status === 0, `transpile failed for ${pos.name}: ${tr.stdout}\n${tr.stderr}`);
    assert(fs.existsSync(path.join(outDir, 'moon.mod')), `missing moon.mod for ${pos.name}`);
    assert(fs.existsSync(path.join(outDir, '.bmoon-generated')), `missing marker for ${pos.name}`);

    for (const target of ['native', 'js', 'wasm', 'wasm-gc']) {
      const mc = run('moon', ['check', '--target', target], outDir);
      assert(mc.status === 0, `moon check (${target}) failed for ${pos.name}:\n${mc.stdout}\n${mc.stderr}`);
      const mt = run('moon', ['test', '--target', target], outDir);
      assert(mt.status === 0, `moon test (${target}) failed for ${pos.name}:\n${mt.stdout}\n${mt.stderr}`);
    }
    console.log(`PASS positive=${pos.name} modules=${modNames.join(',')} targets=native,js,wasm,wasm-gc`);
  }

  const negatives = [
    { name: 'cycle_err', code: 'BM2003' },
    { name: 'collision_err', code: 'BM2004' },
    { name: 'parse_err', code: 'BM1002' },
    { name: 'tuple_oob_err', code: 'BM2005' },
  ];
  for (const neg of negatives) {
    const srcDir = path.join(FIXTURES, neg.name);
    const rep = run(process.execPath, [CLI, 'report', srcDir, '--format', 'json']);
    assert(rep.status !== 0, `negative ${neg.name} unexpectedly exited 0`);
    const parsed = JSON.parse(rep.stdout.trim());
    assert(parsed.status === 'error', `negative ${neg.name} status != error`);
    assert(
      parsed.diagnostics.some((d) => d.code === neg.code),
      `negative ${neg.name} missing diagnostic ${neg.code}: ${JSON.stringify(parsed.diagnostics)}`,
    );
    console.log(`PASS negative=${neg.name} code=${neg.code}`);
  }

  const foreignDir = path.join(tmpRoot, 'foreign_nonempty');
  fs.mkdirSync(foreignDir, { recursive: true });
  fs.writeFileSync(path.join(foreignDir, 'important.txt'), 'keep me\n');
  const blocked = run(process.execPath, [
    CLI, 'transpile', path.join(FIXTURES, 'single_file'), '-o', foreignDir, '--json',
  ]);
  assert(blocked.status === 2, `guard expected exit 2, got ${blocked.status}`);
  const blockedJson = JSON.parse(blocked.stdout.trim());
  assert(
    blockedJson.diagnostics.some((d) => d.code === 'BM4002'),
    `guard missing BM4002: ${JSON.stringify(blockedJson.diagnostics)}`,
  );
  assert(fs.readFileSync(path.join(foreignDir, 'important.txt'), 'utf8') === 'keep me\n', 'foreign file modified');
  console.log('PASS guard=BM4002');

  const diffRes = run(process.execPath, [
    CLI, 'test', '--differential', path.join(FIXTURES, 'single_file'), '--json',
  ]);
  assert(diffRes.status === 3, `differential without blood-bin expected exit 3, got ${diffRes.status}`);
  const diffJson = JSON.parse(diffRes.stdout.trim());
  assert(diffJson.status === 'BLOCKED', `differential status expected BLOCKED, got ${diffJson.status}`);
  console.log('PASS diff_blocked=BM5001');

  // P1-2: compat-report --json contract
  const compatRes = run(process.execPath, [CLI, 'compat-report', '--json']);
  assert(compatRes.status === 0, `compat-report --json failed: ${compatRes.stdout}\n${compatRes.stderr}`);
  const compatJson = JSON.parse(compatRes.stdout.trim());
  assert(compatJson.schema_version === '1.0.0', `compat-report bad schema_version: ${compatJson.schema_version}`);
  assert(compatJson.summary && compatJson.summary.total_cases === 24, `compat-report bad total: ${JSON.stringify(compatJson.summary)}`);
  assert(compatJson.summary.unclassified === 0, `compat-report unclassified != 0`);
  console.log(`PASS compat_report=1 total=${compatJson.summary.total_cases}`);

  // P1-2: check --targets propagation & MoonBit target check
  const chkTargets = run(process.execPath, [
    CLI, 'check', path.join(FIXTURES, 'multi_package'), '--module', 'demo/multi', '--targets', 'native,js', '--json',
  ]);
  assert(chkTargets.status === 0, `check --targets failed: ${chkTargets.stdout}\n${chkTargets.stderr}`);
  const chkTargetsJson = JSON.parse(chkTargets.stdout.trim());
  assert(chkTargetsJson.status === 'ok', `check --targets status != ok`);
  assert(
    JSON.stringify(chkTargetsJson.targets) === JSON.stringify(['native', 'js']),
    `check --targets mismatch: ${JSON.stringify(chkTargetsJson.targets)}`,
  );
  assert(
    chkTargetsJson.target_checks?.native?.status === 'ok' && chkTargetsJson.target_checks?.js?.status === 'ok',
    `check --targets target_checks failed: ${JSON.stringify(chkTargetsJson.target_checks)}`,
  );
  console.log('PASS check_targets=native,js');

  // P1-2: invalid --targets rejected with BM4001 exit 2
  const badTarget = run(process.execPath, [
    CLI, 'check', path.join(FIXTURES, 'single_file'), '--targets', 'invalid_backend', '--json',
  ]);
  assert(badTarget.status === 2, `invalid --targets expected exit 2, got ${badTarget.status}`);
  const badTargetJson = JSON.parse(badTarget.stdout.trim());
  assert(badTargetJson.diagnostics.some((d) => d.code === 'BM4001'), `invalid --targets missing BM4001`);
  console.log('PASS invalid_target_rejected=BM4001');

  // P1-2: `bmoon test . --targets native` from inside a Blood project directory
  const singleFixtureDir = path.join(FIXTURES, 'single_file');
  const testDot = run(process.execPath, [CLI, 'test', '.', '--targets', 'native', '--json'], singleFixtureDir);
  assert(testDot.status === 0, `test . --targets native failed: ${testDot.stdout}\n${testDot.stderr}`);
  const testDotJson = JSON.parse(testDot.stdout.trim());
  assert(testDotJson.status === 'ok', `test . status != ok`);
  assert(testDotJson.results?.native?.status === 'ok' && testDotJson.results.native.passed > 0, `test . native results invalid: ${JSON.stringify(testDotJson.results)}`);
  console.log(`PASS test_dot_native=1 passed=${testDotJson.results.native.passed}`);

  // P1-2: README Quick Start exact command smoke (test <fixture> --targets native)
  const readmeTest = run(process.execPath, [CLI, 'test', 'tests/fixtures/general/single_file', '--targets', 'native']);
  assert(readmeTest.status === 0, `README test command failed: ${readmeTest.stdout}\n${readmeTest.stderr}`);
  assert(readmeTest.stdout.includes('OK test (native):'), `README test output missing OK line: ${readmeTest.stdout}`);
  console.log('PASS readme_commands_e2e=1');

  console.log(`GENERAL_CLI_E2E status=PASS positive=${positives.length} negative=${negatives.length} guard=1 diff_blocked=1 cli_contract=5`);
} finally {
  fs.rmSync(tmpRoot, { recursive: true, force: true });
}
