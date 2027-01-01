import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import {
  CONSUMER_TEST_SOURCE,
  PACKAGES,
  consumerMoonPkg,
  consumerMoonMod,
  consumerMoonWork,
  parseMoonTestTotals,
  verifyPackageOutput,
} from './verify_blood_official_pkgs_exec.mjs';

test('official package execution scope covers cbor, toml and lz4', () => {
  assert.deepEqual(PACKAGES, ['cbor', 'toml', 'lz4']);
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

test('external consumer files import only the generated package APIs', () => {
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
