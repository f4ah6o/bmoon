import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import {
  BLOOD_OFFICIAL_PKG_PIN,
  PACKAGES,
  classifyAttainmentLevel,
  collectPackageInputs,
  countBloodTests,
  evaluateBaselineRatchet,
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

test('classifyAttainmentLevel distinguishes L0 through L6 without promoting unexecuted tests', () => {
  const targets = ['native', 'js', 'wasm', 'wasm-gc'];
  const l0 = classifyAttainmentLevel({
    production: { bmoon_check: { status: 'FAIL' }, transpile: { status: 'FAIL' }, moon_check: {} },
  }, targets);
  assert.equal(l0.level, 'L0_NONE');
  assert.equal(l0.blocking_level, 'L1_PARSE');

  const l1 = classifyAttainmentLevel({
    production: { bmoon_check: { status: 'PASS' }, transpile: { status: 'FAIL' }, moon_check: {} },
  }, targets);
  assert.equal(l1.level, 'L1_PARSE');
  assert.equal(l1.blocking_level, 'L2_TRANSPILE');

  const l2 = classifyAttainmentLevel({
    production: {
      bmoon_check: { status: 'PASS' },
      transpile: { status: 'PASS' },
      moon_check: { native: { status: 'FAIL', errors: 10 }, js: { status: 'FAIL', errors: 10 }, wasm: { status: 'FAIL', errors: 10 }, 'wasm-gc': { status: 'FAIL', errors: 10 } },
    },
    upstream_tests: { status: 'COLLECTED_NOT_RUN' },
  }, targets);
  assert.equal(l2.level, 'L2_TRANSPILE');
  assert.equal(l2.levels.L3_MOON_CHECK, 'FAIL');
  assert.equal(l2.levels.L4_MOON_TEST, 'NOT_RUN');
  assert.equal(l2.blocking_level, 'L3_MOON_CHECK');

  const l3NotRunTests = classifyAttainmentLevel({
    production: {
      bmoon_check: { status: 'PASS' },
      transpile: { status: 'PASS' },
      moon_check: { native: { status: 'PASS', errors: 0 }, js: { status: 'PASS', errors: 0 }, wasm: { status: 'PASS', errors: 0 }, 'wasm-gc': { status: 'PASS', errors: 0 } },
    },
    upstream_tests: { status: 'COLLECTED_NOT_RUN' },
  }, targets);
  assert.equal(l3NotRunTests.level, 'L3_MOON_CHECK');
  assert.equal(l3NotRunTests.levels.L4_MOON_TEST, 'NOT_RUN');

  const l4SingleTarget = classifyAttainmentLevel({
    production: {
      bmoon_check: { status: 'PASS' },
      transpile: { status: 'PASS' },
      moon_check: { native: { status: 'PASS', errors: 0 }, js: { status: 'PASS', errors: 0 }, wasm: { status: 'PASS', errors: 0 }, 'wasm-gc': { status: 'PASS', errors: 0 } },
    },
    upstream_tests: { status: 'PASS', targets_executed: ['native'], targets_passed: ['native'] },
  }, targets);
  assert.equal(l4SingleTarget.level, 'L4_MOON_TEST');
  assert.equal(l4SingleTarget.levels.L5_CROSS_TARGET_EXEC, 'FAIL');

  const l5NoParity = classifyAttainmentLevel({
    production: {
      bmoon_check: { status: 'PASS' },
      transpile: { status: 'PASS' },
      moon_check: { native: { status: 'PASS', errors: 0 }, js: { status: 'PASS', errors: 0 }, wasm: { status: 'PASS', errors: 0 }, 'wasm-gc': { status: 'PASS', errors: 0 } },
    },
    upstream_tests: { status: 'PASS', targets_executed: targets, targets_passed: targets },
    official_parity: { status: 'NOT_RUN' },
  }, targets);
  assert.equal(l5NoParity.level, 'L5_CROSS_TARGET_EXEC');
  assert.equal(l5NoParity.levels.L6_OFFICIAL_PARITY, 'NOT_RUN');

  const l6 = classifyAttainmentLevel({
    production: {
      bmoon_check: { status: 'PASS' },
      transpile: { status: 'PASS' },
      moon_check: { native: { status: 'PASS', errors: 0 }, js: { status: 'PASS', errors: 0 }, wasm: { status: 'PASS', errors: 0 }, 'wasm-gc': { status: 'PASS', errors: 0 } },
    },
    upstream_tests: { status: 'PASS', targets_executed: targets, targets_passed: targets },
    official_parity: { status: 'PASS' },
  }, targets);
  assert.equal(l6.level, 'L6_OFFICIAL_PARITY');
  assert.equal(l6.blocking_level, null);
});

test('L5/L6 attainment requires all four targets even when only a subset is requested', () => {
  const onlyNative = ['native'];
  const rec = {
    production: {
      bmoon_check: { status: 'PASS' },
      transpile: { status: 'PASS' },
      moon_check: { native: { status: 'PASS', errors: 0 }, js: { status: 'PASS', errors: 0 }, wasm: { status: 'PASS', errors: 0 }, 'wasm-gc': { status: 'PASS', errors: 0 } },
    },
    upstream_tests: { status: 'PASS', targets_executed: ['native'], targets_passed: ['native'] },
    official_parity: { status: 'PASS' },
  };
  const att = classifyAttainmentLevel(rec, onlyNative);
  assert.equal(att.level, 'L4_MOON_TEST');
  assert.notEqual(att.levels.L5_CROSS_TARGET_EXEC, 'PASS');
  assert.notEqual(att.levels.L6_OFFICIAL_PARITY, 'PASS');
  assert.equal(att.blocking_level, 'L5_CROSS_TARGET_EXEC');
  const threeOfFour = classifyAttainmentLevel(
    { ...rec, upstream_tests: { status: 'PASS', targets_executed: ['native', 'js', 'wasm'], targets_passed: ['native', 'js', 'wasm'] } },
    ['native', 'js', 'wasm'],
  );
  assert.equal(threeOfFour.level, 'L4_MOON_TEST');
  assert.equal(threeOfFour.levels.L5_CROSS_TARGET_EXEC, 'FAIL');
  const withTwo = classifyAttainmentLevel(
    { ...rec, upstream_tests: { status: 'PASS', targets_executed: ['native', 'js'], targets_passed: ['native', 'js'] } },
    ['native', 'js', 'wasm', 'wasm-gc'],
  );
  assert.equal(withTwo.level, 'L4_MOON_TEST');
});

test('evaluateBaselineRatchet blocks level, error-count, and function regressions while allowing improvements', () => {
  const baseline = {
    pin: BLOOD_OFFICIAL_PKG_PIN,
    packages: {
      cbor: {
        min_level: 'L2_TRANSPILE',
        min_production_files: 7,
        min_production_functions: 275,
        min_upstream_tests: 48,
        max_moon_check_errors: { native: 397, js: 397 },
      },
    },
  };
  const makePlan = (overrides = {}) => ({
    pin: BLOOD_OFFICIAL_PKG_PIN,
    source_pinned: true,
    packages: {
      cbor: {
        production: {
          files: 7,
          functions: 275,
          bmoon_check: { status: 'PASS' },
          transpile: { status: 'PASS' },
          moon_check: {
            native: { status: 'FAIL', errors: 397, timed_out: false },
            js: { status: 'FAIL', errors: 397, timed_out: false },
          },
        },
        upstream_tests: { test_count: 48, status: 'COLLECTED_NOT_RUN' },
        ...overrides,
      },
    },
  });

  const exact = evaluateGate(makePlan(), 'check', ['cbor'], ['native', 'js'], baseline);
  assert.equal(exact.ok, true);
  assert.deepEqual(exact.failures, []);

  const errReg = makePlan();
  errReg.packages.cbor.production.moon_check.native.errors = 398;
  const errRegRes = evaluateBaselineRatchet(errReg, baseline, ['cbor'], ['native', 'js']);
  assert.equal(errRegRes.ok, false);
  assert.ok(errRegRes.failures.includes('cbor:moon-check-errors:native:398>397'));

  const fnReg = makePlan();
  fnReg.packages.cbor.production.functions = 274;
  const fnRegRes = evaluateBaselineRatchet(fnReg, baseline, ['cbor'], ['native', 'js']);
  assert.equal(fnRegRes.ok, false);
  assert.ok(fnRegRes.failures.includes('cbor:production-functions:274<275'));

  const lvlReg = makePlan();
  lvlReg.packages.cbor.production.transpile.status = 'FAIL';
  const lvlRegRes = evaluateBaselineRatchet(lvlReg, baseline, ['cbor'], ['native', 'js']);
  assert.equal(lvlRegRes.ok, false);
  assert.ok(lvlRegRes.failures.includes('cbor:level-regression:L1_PARSE<L2_TRANSPILE'));

  const improved = makePlan();
  improved.packages.cbor.production.moon_check.native = { status: 'PASS', errors: 0, timed_out: false };
  improved.packages.cbor.production.moon_check.js = { status: 'PASS', errors: 0, timed_out: false };
  const impRes = evaluateBaselineRatchet(improved, baseline, ['cbor'], ['native', 'js']);
  assert.equal(impRes.ok, true);
  assert.ok(impRes.improvements.includes('cbor:level:L2_TRANSPILE->L3_MOON_CHECK'));
});

test('committed docs/blood-official-pkgs-baseline.json matches pinned v0.0.30 packages', () => {
  const baseline = JSON.parse(fs.readFileSync('docs/blood-official-pkgs-baseline.json', 'utf8'));
  assert.equal(baseline.pin, BLOOD_OFFICIAL_PKG_PIN);
  for (const pkg of PACKAGES) {
    assert.equal(baseline.packages[pkg].min_level, 'L6_OFFICIAL_PARITY');
    assert.equal(baseline.packages[pkg].max_moon_check_errors.native, 0);
    for (const target of ['native', 'js', 'wasm', 'wasm-gc']) {
      assert.equal(baseline.packages[pkg].max_moon_check_errors[target], 0);
    }
  }
});
