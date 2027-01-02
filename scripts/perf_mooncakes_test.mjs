import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import {
  BLOOD_OFFICIAL_PKG_PIN,
  DATE_CORPUS,
  DEFERRED_CANDIDATES,
  EXCLUDED_CANDIDATES,
  GAATO_LZ4_VERSION,
  MOONBITSTACK_MOONJSON_VERSION,
  MOONBIT_COMMUNITY_TOML_VERSION,
  computeExpectedDateAnswers,
  computeExpectedJsonAnswers,
  computeExpectedRegexpAnswers,
  evaluateMooncakesPair,
  parseBenchmarkOutput,
  runComparatorNegativeControl,
  runOfficialPkgNegativeControl,
  verifyPairOutputs,
} from './perf_mooncakes.mjs';

test('negative control catches injected wrong JSON and RegExp answers and suppresses speed ratios', () => {
  const res = runComparatorNegativeControl();
  assert.equal(res.status, 'PASS');
  assert.equal(res.cases_tested, 6);
  assert.ok(res.details.includes('date_identical=PASS'));
  assert.ok(res.details.includes('date_injected_wrong_epoch_and_format=CAUGHT_AND_UNRANKED'));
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

test('independent Date oracle distinguishes 10 valid and 8 invalid ISO-8601 inputs with parse epoch and format hash', () => {
  const exp = computeExpectedDateAnswers(3);
  assert.equal(exp.summary.cases, DATE_CORPUS.length);
  assert.equal(exp.summary.valid_count, 30);
  assert.equal(exp.summary.invalid_count, 24);
  assert.deepEqual(exp.cases.epoch_utc, { VALID: 1, EPOCH_MS: 1, FMT_HASH: 2633243849 });
  assert.equal(exp.cases.leap_day.EPOCH_MS, Date.parse('2024-02-29T12:34:56.789Z'));
  assert.equal(exp.cases.leap_day.FMT_HASH, 3726426905);
  assert.equal(exp.cases.pre_epoch.EPOCH_MS, -1);
  assert.equal(exp.cases.zero_millis.FMT_HASH, 2631517342);
  assert.deepEqual(exp.cases.invalid_month, { VALID: 0, EPOCH_MS: -1, FMT_HASH: 0 });
  assert.deepEqual(exp.cases.invalid_text, { VALID: 0, EPOCH_MS: -1, FMT_HASH: 0 });
});

test('Date pair verification rejects wrong epoch or wrong format hash and suppresses speed ratio', () => {
  const exp = computeExpectedDateAnswers(2);
  const good = { cases: structuredClone(exp.cases), summary: { ...exp.summary } };
  const badEpoch = {
    cases: {
      ...structuredClone(exp.cases),
      pre_epoch: { ...exp.cases.pre_epoch, EPOCH_MS: 0 },
    },
    summary: { ...exp.summary, checksum: '1' },
  };
  const badFormat = {
    cases: {
      ...structuredClone(exp.cases),
      leap_day: { ...exp.cases.leap_day, FMT_HASH: exp.cases.leap_day.FMT_HASH + 1 },
    },
    summary: { ...exp.summary, checksum: '2' },
  };
  assert.equal(verifyPairOutputs(good, good, exp).verified, true);
  for (const bad of [badEpoch, badFormat]) {
    const ver = verifyPairOutputs(good, bad, exp);
    assert.equal(ver.verified, false);
    const ev = evaluateMooncakesPair({
      bmoonStats: { median: 4 },
      mooncakesStats: { median: 8 },
      verification: ver,
      opsPerBatch: 36,
    });
    assert.equal(ev.speed_ratio_pct, null);
    assert.equal(ev.time_ratio_x, null);
  }
});

test('js_date is promoted out of DEFERRED_CANDIDATES', () => {
  assert.equal(DEFERRED_CANDIDATES.some((c) => c.bmoon_module === 'js_date'), false);
  assert.deepEqual(
    DEFERRED_CANDIDATES.map((c) => c.bmoon_module),
    ['blood/pkg/cbor', 'blood/pkg/toml', 'blood/pkg/lz4'],
  );
});

test('official Blood packages are recorded as NOT_RUN with current L3-L6 evidence and null ratios', () => {
  assert.equal(DEFERRED_CANDIDATES.length, 3);
  const byModule = Object.fromEntries(DEFERRED_CANDIDATES.map((c) => [c.bmoon_module, c]));
  const cbor = byModule['blood/pkg/cbor'];
  const toml = byModule['blood/pkg/toml'];
  const lz4 = byModule['blood/pkg/lz4'];
  assert.equal(cbor.mooncakes_package, 'moonbitstack/moonjson/cbor');
  assert.equal(cbor.mooncakes_version, MOONBITSTACK_MOONJSON_VERSION);
  assert.equal(toml.mooncakes_package, 'moonbit-community/toml');
  assert.equal(toml.mooncakes_version, MOONBIT_COMMUNITY_TOML_VERSION);
  assert.equal(lz4.mooncakes_package, 'gaato/lz4');
  assert.equal(lz4.mooncakes_version, GAATO_LZ4_VERSION);
  for (const c of DEFERRED_CANDIDATES) {
    assert.equal(c.status, 'NOT_RUN');
    assert.equal(c.independent, true);
    assert.equal(c.compat_mode, 'generic');
    assert.equal(c.blood_official_sha, BLOOD_OFFICIAL_PKG_PIN);
    assert.equal(c.speed_ratio_pct, null);
    assert.equal(c.time_ratio_x, null);
    assert.equal(c.preflight.bmoon_check.status, 'ok');
    assert.equal(c.preflight.bmoon_check.errors, 0);
    assert.equal(c.preflight.generated_compile.status, 'ok');
    assert.equal(c.preflight.generated_compile.errors, 0);
    assert.deepEqual(c.preflight.generated_compile.codes, {});
    assert.equal(c.preflight.cross_target_exec.release_builds, 'PASS (12/12)');
    assert.equal(c.preflight.cross_target_exec.external_consumer, 'PASS (4/4 targets)');
    assert.match(c.preflight.cross_target_exec.upstream_tests, /^PASS/);
    assert.match(c.preflight.cross_target_exec.official_parity, /^PASS/);
    assert.equal(c.preflight.cross_target_exec.attainment, 'L6_OFFICIAL_PARITY');
    assert.equal(c.preflight.abba_status, 'NOT_RUN');
    assert.match(c.reason, /no speed ratio is emitted/);
    assert.ok(c.preflight.correctness_contract.length > 20);
    assert.ok(c.source_links.blood_source.includes(BLOOD_OFFICIAL_PKG_PIN));
  }
  assert.match(cbor.preflight.correctness_contract, /CBOR: RFC 8949 deterministic encoding byte-for-byte/);
  assert.match(toml.preflight.correctness_contract, /TOML: normalized output equality/);
  assert.match(lz4.preflight.correctness_contract, /LZ4: mutual encode\/decode equality/);
});

test('official-package negative control suppresses injected wrong CBOR/TOML/LZ4 answers and unranked deferred ratios', () => {
  const res = runOfficialPkgNegativeControl();
  assert.equal(res.status, 'PASS');
  assert.equal(res.cases_tested, 3);
  assert.deepEqual(res.details, [
    'cbor_cbor_byte_mismatch=CAUGHT_AND_UNRANKED',
    'toml_toml_normalized_mismatch=CAUGHT_AND_UNRANKED',
    'lz4_lz4_roundtrip_mismatch=CAUGHT_AND_UNRANKED',
  ]);
});

test('Date corpus in MoonBit matches the independent JS DATE_CORPUS definition', () => {
  const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
  const source = fs.readFileSync(path.join(repoRoot, 'bench', 'mooncakes', 'corpus_date', 'corpus.mbt'), 'utf8');
  const pairs = [];
  for (const m of source.matchAll(/\(\s*"([^"]+)",\s*"([^"]+)"\s*\)/g)) {
    pairs.push([m[1], m[2]]);
  }
  assert.deepEqual(pairs, DATE_CORPUS);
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
