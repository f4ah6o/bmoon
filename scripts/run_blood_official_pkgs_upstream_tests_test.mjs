import assert from 'node:assert/strict';
import test from 'node:test';
import {
  EXPECTED_TEST_COUNT,
  TARGETS,
  evaluateTargetResult,
  parseMoonTestSummary,
  parseMoonTestVerbose,
} from './run_blood_official_pkgs_upstream_tests.mjs';

function makeVerbose(moduleName, n, outcome = 'ok') {
  const lines = [];
  for (let i = 0; i < n; i++) {
    lines.push('[' + moduleName + '] test module.mbt:' + (7000 + i) + ' ("case ' + i + '") ' + outcome);
  }
  return lines.join('\n') + '\nTotal tests: ' + n + ', passed: ' + n + ', failed: 0.\n';
}

test('expected upstream test counts are pinned to 48/81/104', () => {
  assert.deepEqual(EXPECTED_TEST_COUNT, { cbor: 48, toml: 81, lz4: 104 });
  assert.deepEqual(TARGETS, ['native', 'js', 'wasm', 'wasm-gc']);
});

test('parseMoonTestVerbose counts only the generated module lines', () => {
  const output = [
    './_build/native/debug/test/demo/cbor_tests/cbor/cbor.internal_test.exe module.mbt:0-2',
    '[demo/cbor_tests] test cbor/module.mbt:1 ("a") ok',
    '[demo/cbor_tests] test cbor/module.mbt:2 ("b") ok',
    '[other_module] test x.mbt:1 ("other") ok',
  ].join('\n');
  const v = parseMoonTestVerbose(output, 'demo/cbor_tests');
  assert.equal(v.total, 2);
  assert.deepEqual(v.ok, ['a', 'b']);
  assert.equal(v.failed.length, 0);
  assert.equal(v.skipped.length, 0);
});

test('parseMoonTestVerbose separates failed and skipped outcomes', () => {
  const output = [
    '[demo/toml_tests] test t.mbt:1 ("a") ok',
    '[demo/toml_tests] test t.mbt:2 ("b") failed',
    '[demo/toml_tests] test t.mbt:3 ("c") skipped',
  ].join('\n');
  const v = parseMoonTestVerbose(output, 'demo/toml_tests');
  assert.equal(v.total, 3);
  assert.deepEqual(v.ok, ['a']);
  assert.deepEqual(v.failed, ['b']);
  assert.deepEqual(v.skipped, ['c']);
});

test('parseMoonTestSummary returns the last Total tests line', () => {
  const s = parseMoonTestSummary('Total tests: 5, passed: 4, failed: 1.\nTotal tests: 48, passed: 48, failed: 0.\n');
  assert.deepEqual(s, { total: 48, passed: 48, failed: 0 });
});

test('all ok and exact declared count passes', () => {
  const verbose = parseMoonTestVerbose(makeVerbose('demo/lz4_tests', 104), 'demo/lz4_tests');
  const summary = parseMoonTestSummary(makeVerbose('demo/lz4_tests', 104));
  const ev = evaluateTargetResult({ declared: 104, verbose, summary, exitCode: 0, timedOut: false, transpileOk: true });
  assert.equal(ev.status, 'PASS');
  assert.deepEqual(ev.counts, { declared: 104, executed: 104, ok: 104, failed: 0, skipped: 0, unverified: 0 });
});

test('zero tests executed is FAIL', () => {
  const ev = evaluateTargetResult({ declared: 48, verbose: { total: 0, ok: [], failed: [], skipped: [] }, summary: { total: 0, passed: 0, failed: 0 }, exitCode: 0, timedOut: false, transpileOk: true });
  assert.equal(ev.status, 'FAIL');
  assert.ok(ev.reasons.includes('zero-tests-executed'));
});

test('timeout is FAIL even with partial output', () => {
  const verbose = parseMoonTestVerbose(makeVerbose('demo/cbor_tests', 10), 'demo/cbor_tests');
  const ev = evaluateTargetResult({ declared: 48, verbose, summary: { total: 10, passed: 10, failed: 0 }, exitCode: 124, timedOut: true, transpileOk: true });
  assert.equal(ev.status, 'FAIL');
  assert.ok(ev.reasons.includes('timeout'));
});

test('count mismatch, failed tests, skipped tests and failed transpile are FAIL', () => {
  const v = parseMoonTestVerbose(makeVerbose('demo/cbor_tests', 48), 'demo/cbor_tests');
  const s = { total: 48, passed: 48, failed: 0 };
  assert.equal(evaluateTargetResult({ declared: 48, verbose: v, summary: s, exitCode: 0, timedOut: false, transpileOk: false }).reasons.includes('transpile-failed'), true);
  assert.equal(evaluateTargetResult({ declared: 47, verbose: v, summary: s, exitCode: 0, timedOut: false, transpileOk: true }).status, 'FAIL');
  const failedVerbose = parseMoonTestVerbose(makeVerbose('demo/cbor_tests', 48, 'failed'), 'demo/cbor_tests');
  assert.equal(evaluateTargetResult({ declared: 48, verbose: failedVerbose, summary: s, exitCode: 1, timedOut: false, transpileOk: true }).status, 'FAIL');
  const skippedVerbose = parseMoonTestVerbose(makeVerbose('demo/cbor_tests', 48, 'skipped'), 'demo/cbor_tests');
  assert.equal(evaluateTargetResult({ declared: 48, verbose: skippedVerbose, summary: s, exitCode: 0, timedOut: false, transpileOk: true }).status, 'FAIL');
});

test('missing summary is FAIL', () => {
  const v = parseMoonTestVerbose(makeVerbose('demo/cbor_tests', 48), 'demo/cbor_tests');
  const ev = evaluateTargetResult({ declared: 48, verbose: v, summary: null, exitCode: 0, timedOut: false, transpileOk: true });
  assert.equal(ev.status, 'FAIL');
  assert.ok(ev.reasons.includes('missing-total-tests-summary'));
});

test('heap-metric abort marker reclassifies a failing test as UNVERIFIED, not failed', () => {
  const output = [
    'BM_UNVERIFIED_HEAP_METRIC: std.perf.heap_allocs is not measurable on this target',
    '[demo/cbor_tests] test t.mbt:1 ("heap allocs") failed: Error',
    '[demo/cbor_tests] test t.mbt:2 ("plain") ok',
  ].join('\n');
  const v = parseMoonTestVerbose(output, 'demo/cbor_tests');
  assert.deepEqual(v.unverified, ['heap allocs']);
  assert.deepEqual(v.failed, []);
  assert.deepEqual(v.ok, ['plain']);
  const ev = evaluateTargetResult({ declared: 2, verbose: v, summary: { total: 2, passed: 1, failed: 1 }, exitCode: 1, timedOut: false, transpileOk: true });
  assert.equal(ev.status, 'PASS');
  assert.equal(ev.counts.unverified, 1);
  assert.equal(ev.counts.ok, 1);
  assert.equal(ev.counts.failed, 0);
});

test('a real failure alongside an unverified test still FAILS', () => {
  const output = [
    'BM_UNVERIFIED_HEAP_METRIC: x',
    '[demo/cbor_tests] test t.mbt:1 ("heap allocs") failed: Error',
    '[demo/cbor_tests] test t.mbt:2 ("real") failed: Error',
  ].join('\n');
  const v = parseMoonTestVerbose(output, 'demo/cbor_tests');
  assert.deepEqual(v.unverified, ['heap allocs']);
  assert.deepEqual(v.failed, ['real']);
  const ev = evaluateTargetResult({ declared: 2, verbose: v, summary: { total: 2, passed: 0, failed: 2 }, exitCode: 1, timedOut: false, transpileOk: true });
  assert.equal(ev.status, 'FAIL');
  assert.ok(ev.reasons.includes('failed-tests:1'));
});
