import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import {
  BLOOD_OFFICIAL_PKG_PIN,
  collectPackageInputs,
  countBloodTests,
  evaluateGate,
  isProductionBlood,
  isUpstreamTestBlood,
  parseMoonCheckOutput,
} from './run_blood_official_pkgs.mjs';

test('official package pin is fixed to Blood v0.0.30', () => {
  assert.equal(BLOOD_OFFICIAL_PKG_PIN, 'c28f09053cb2fdabfd3bd6ee6aa8222ad3614309');
});

test('production scope excludes package.blood and *_tests.blood only', () => {
  assert.equal(isProductionBlood('encoder.blood'), true);
  assert.equal(isProductionBlood('parse/core.blood'), true);
  assert.equal(isProductionBlood('package.blood'), false);
  assert.equal(isProductionBlood('cbor_tests.blood'), false);
  assert.equal(isUpstreamTestBlood('cbor_tests.blood'), true);
  assert.equal(isUpstreamTestBlood('parse/value.blood'), false);
});

test('collectPackageInputs separates production files from upstream tests', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'official-inputs-'));
  try {
    fs.mkdirSync(path.join(dir, 'sub'), { recursive: true });
    for (const name of ['a.blood', 'package.blood', 'a_tests.blood', 'sub/b.blood', 'sub/b_tests.blood', 'README.md']) {
      fs.writeFileSync(path.join(dir, name), '');
    }
    const got = collectPackageInputs(dir);
    assert.deepEqual(got.production, ['a.blood', 'sub/b.blood']);
    assert.deepEqual(got.tests, ['a_tests.blood', 'sub/b_tests.blood']);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('countBloodTests counts only test declarations', () => {
  assert.equal(countBloodTests('test "one" {}\n  test "two" {}\nlet x = 1\n'), 2);
});

test('parseMoonCheckOutput separates errors, warnings and codes', () => {
  const parsed = parseMoonCheckOutput('Error: [4021]\nfoo\nWarning: [0002]\nError: [4014]\nError: [4021]\n');
  assert.equal(parsed.errors, 3);
  assert.equal(parsed.warnings, 1);
  assert.deepEqual(parsed.codes, { '4021': 2, '4014': 1 });
});

test('gate modes enforce pinned source and staged requirements', () => {
  const plan = {
    source_pinned: true,
    packages: {
      cbor: {
        production: {
          bmoon_check: { status: 'PASS' },
          transpile: { status: 'PASS' },
          moon_check: { native: { status: 'FAIL' } },
        },
      },
    },
  };
  assert.equal(evaluateGate(plan, 'report', ['cbor'], ['native']).ok, true);
  assert.equal(evaluateGate(plan, 'check', ['cbor'], ['native']).ok, true);
  assert.equal(evaluateGate(plan, 'require', ['cbor'], ['native']).ok, false);
  assert.deepEqual(evaluateGate(plan, 'require', ['cbor'], ['native']).failures, ['cbor:moon-check:native']);
  plan.source_pinned = false;
  assert.equal(evaluateGate(plan, 'check', ['cbor'], ['native']).ok, false);
  assert.deepEqual(evaluateGate(plan, 'check', ['cbor'], ['native']).failures, ['source-unpinned']);
});
