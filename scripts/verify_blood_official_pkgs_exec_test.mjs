import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import {
  CONSUMER_EXPECTED_TESTS,
  CONSUMER_TEST_SOURCE,
  PACKAGES,
  consumerMoonMod,
  consumerMoonPkg,
  consumerMoonWork,
  consumerStatus,
  consumerTestSource,
  parseArgs,
  parseMoonTestTotals,
  verifyPackageOutput,
} from './verify_blood_official_pkgs_exec.mjs';

test('official package execution scope covers cbor, toml and lz4', () => {
  assert.deepEqual(PACKAGES, ['cbor', 'toml', 'lz4']);
  assert.equal(CONSUMER_EXPECTED_TESTS, 3);
});

test('parseMoonTestTotals reads MoonBit test summary', () => {
  assert.deepEqual(parseMoonTestTotals('noise\nTotal tests: 3, passed: 3, failed: 0.\n'), {
    total: 3,
    passed: 3,
    failed: 0,
    found: true,
  });
  assert.deepEqual(parseMoonTestTotals('no summary'), { total: 0, passed: 0, failed: 0, found: false });
});

test('consumerStatus rejects zero executed tests and requires exact expected counts', () => {
  const pass = { status: 'PASS' };
  const zero = { total: 0, passed: 0, failed: 0, found: true };
  assert.equal(consumerStatus(pass, zero, 3), 'FAIL');
  assert.equal(consumerStatus(pass, { total: 3, passed: 3, failed: 0, found: true }, 3), 'PASS');
  assert.equal(consumerStatus(pass, { total: 2, passed: 2, failed: 0, found: true }, 3), 'FAIL');
  assert.equal(consumerStatus(pass, { total: 3, passed: 2, failed: 1, found: true }, 3), 'FAIL');
  assert.equal(consumerStatus({ status: 'FAIL' }, { total: 3, passed: 3, failed: 0, found: true }, 3), 'FAIL');
  assert.equal(consumerStatus(pass, { total: 0, passed: 0, failed: 0, found: false }, 3), 'FAIL');
  assert.equal(consumerStatus(pass, zero, 0), 'FAIL');
});

test('external consumer manifests import only the selected generated packages', () => {
  const mod = consumerMoonMod();
  assert.ok(mod.includes('name = "demo/official_consumer"'));
  for (const pkg of PACKAGES) assert.ok(mod.includes('"demo/' + pkg + '@0.1.0"'));
  const pkg = consumerMoonPkg();
  for (const name of PACKAGES) assert.ok(pkg.includes('"demo/' + name + '/' + name + '"'));
  const work = consumerMoonWork('/tmp/official-out', '/repo');
  for (const expected of ['/tmp/official-out/cbor', '/tmp/official-out/toml', '/tmp/official-out/lz4', '/repo']) {
    assert.ok(work.includes(JSON.stringify(expected)));
  }
  assert.ok(CONSUMER_TEST_SOURCE.includes('cbor external consumer'));
  assert.ok(CONSUMER_TEST_SOURCE.includes('toml external consumer'));
  assert.ok(CONSUMER_TEST_SOURCE.includes('lz4 external consumer'));
  const subset = ['cbor'];
  const subMod = consumerMoonMod(subset);
  assert.ok(subMod.includes('"demo/cbor@0.1.0"'));
  assert.ok(!subMod.includes('demo/toml'));
  assert.ok(!consumerMoonPkg(subset).includes('demo/lz4'));
  assert.ok(!consumerTestSource(subset).includes('toml external consumer'));
  assert.equal(consumerTestSource(subset).split(/\n/).filter((l) => l.startsWith('test "')).length, 1);
});

test('parseArgs rejects empty targets and packages and accepts subsets and timeouts', () => {
  assert.throws(() => parseArgs(['--out-dir', '/tmp/x', '--targets', '']), /targets must not be empty/);
  assert.throws(() => parseArgs(['--out-dir', '/tmp/x', '--packages', '']), /packages must not be empty/);
  assert.throws(() => parseArgs(['--out-dir', '/tmp/x', '--packages', 'bogus']), /unknown package/);
  assert.throws(() => parseArgs(['--out-dir', '/tmp/x', '--targets', 'bogus']), /unknown target/);
  const opts = parseArgs(['--out-dir', '/tmp/x', '--packages', 'cbor', '--targets', 'native', '--timeout-ms', '1234']);
  assert.deepEqual(opts.packages, ['cbor']);
  assert.deepEqual(opts.targets, ['native']);
  assert.equal(opts.timeoutMs, 1234);
});

test('verifyPackageOutput reports missing generated module files', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'official-exec-missing-'));
  try {
    assert.equal(verifyPackageOutput(dir, ['cbor']).ok, false);
    const pkgDir = path.join(dir, 'cbor', 'cbor');
    fs.mkdirSync(pkgDir, { recursive: true });
    fs.writeFileSync(path.join(dir, 'cbor', 'moon.mod'), '');
    fs.writeFileSync(path.join(pkgDir, 'moon.pkg'), '');
    fs.writeFileSync(path.join(pkgDir, 'module.mbt'), '');
    assert.equal(verifyPackageOutput(dir, ['cbor']).ok, true);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
