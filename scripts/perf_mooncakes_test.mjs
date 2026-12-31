import assert from 'node:assert/strict';
import test from 'node:test';
import {
  EXCLUDED_CANDIDATES,
  computeExpectedJsonAnswers,
  computeExpectedRegexpAnswers,
  evaluateMooncakesPair,
  parseBenchmarkOutput,
  runComparatorNegativeControl,
  verifyPairOutputs,
} from './perf_mooncakes.mjs';

test('negative control catches injected wrong JSON and RegExp answers and suppresses speed ratios', () => {
  const res = runComparatorNegativeControl();
  assert.equal(res.status, 'PASS');
  assert.equal(res.cases_tested, 4);
});

test('independent JSON oracle distinguishes 12 valid and 4 invalid RFC 8259 documents', () => {
  const exp = computeExpectedJsonAnswers(5);
  assert.equal(exp.summary.cases, 16);
  assert.equal(exp.summary.valid_count, 60);
  assert.equal(exp.summary.invalid_count, 20);
  assert.equal(exp.cases.api_user_profile.VALID, 1);
  assert.equal(exp.cases.invalid_trailing_comma.VALID, 0);
  assert.equal(exp.cases.invalid_leading_zero.VALID, 0);
});

test('independent RegExp oracle distinguishes 12 matches and 12 non-matches with exact lengths', () => {
  const exp = computeExpectedRegexpAnswers(4);
  assert.equal(exp.summary.cases, 24);
  assert.equal(exp.summary.match_count, 48);
  assert.equal(exp.summary.miss_count, 48);
  assert.equal(exp.cases.email_hit_1.MATCH, 1);
  assert.ok(exp.cases.email_hit_1.LEN > 10);
  assert.equal(exp.cases.kv_miss_1.MATCH, 0);
  assert.equal(exp.cases.kv_miss_1.LEN, -1);
});

test('parseBenchmarkOutput parses CASE and SUMMARY lines faithfully', () => {
  const sample = [
    'CASE api_user_profile VALID=1',
    'CASE invalid_leading_zero VALID=0',
    'SUMMARY ops=32 cases=2 iters=16 input_bytes=120 valid_count=16 invalid_count=16 checksum=123456',
  ].join('\n');
  const parsed = parseBenchmarkOutput(sample);
  assert.equal(parsed.cases.api_user_profile.VALID, 1);
  assert.equal(parsed.cases.invalid_leading_zero.VALID, 0);
  assert.equal(parsed.summary.ops, 32);
  assert.equal(parsed.summary.checksum, '123456');
});

test('evaluateMooncakesPair computes speed_ratio_pct = mooncakes / bmoon * 100 and inverse time_ratio_x', () => {
  const ev = evaluateMooncakesPair({
    bmoonStats: { median: 10 },
    mooncakesStats: { median: 15 },
    verification: { verified: true, errors: [] },
    opsPerBatch: 1000,
  });
  assert.equal(ev.status, 'PASS');
  assert.equal(ev.speed_ratio_pct, 150);
  assert.ok(Math.abs(ev.time_ratio_x - (10 / 15)) < 1e-9);
  assert.equal(ev.bmoon_per_op_us, 10);
  assert.equal(ev.mooncakes_per_op_us, 15);
});

test('verifyPairOutputs rejects cross-side mismatch and evaluateMooncakesPair assigns null ratios', () => {
  const exp = computeExpectedJsonAnswers(2);
  const bad = {
    cases: { ...structuredClone(exp.cases), nested_config: { VALID: 0 } },
    summary: { ...exp.summary, checksum: '0' },
  };
  const ver = verifyPairOutputs(bad, exp, exp);
  assert.equal(ver.verified, false);
  const ev = evaluateMooncakesPair({
    bmoonStats: { median: 5 },
    mooncakesStats: { median: 10 },
    verification: ver,
    opsPerBatch: 32,
  });
  assert.equal(ev.status, 'MISMATCH');
  assert.equal(ev.speed_ratio_pct, null);
  assert.equal(ev.time_ratio_x, null);
});

test('js_big is explicitly excluded for internal delegation with null ratios', () => {
  const big = EXCLUDED_CANDIDATES.find((c) => c.bmoon_module === 'js_big');
  assert.ok(big);
  assert.equal(big.status, 'EXCLUDED');
  assert.equal(big.independent, false);
  assert.equal(big.speed_ratio_pct, null);
  assert.equal(big.time_ratio_x, null);
});
