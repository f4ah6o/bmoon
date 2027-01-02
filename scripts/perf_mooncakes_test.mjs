import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import {
  BLOOD_OFFICIAL_PKG_PIN,
  CBOR_CORPUS,
  DATE_CORPUS,
  DEFERRED_CANDIDATES,
  EXCLUDED_CANDIDATES,
  GAATO_LZ4_VERSION,
  LZ4_CORPUS,
  MOONBITSTACK_MOONJSON_VERSION,
  MOONBIT_COMMUNITY_TOML_VERSION,
  OFFICIAL_PACKAGE_CANDIDATES,
  TOML_CORPUS,
  computeExpectedCborAnswers,
  computeExpectedDateAnswers,
  computeExpectedJsonAnswers,
  computeExpectedLz4Answers,
  computeExpectedRegexpAnswers,
  computeExpectedTomlAnswers,
  evaluateMooncakesPair,
  fnv1a32,
  oracleCborCanonicalHex,
  oracleTomlCanonicalJson,
  parseBenchmarkOutput,
  parseDecodeOutput,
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

test('no candidate remains deferred: official Blood packages are promoted to MEASURED metadata', () => {
  assert.equal(DEFERRED_CANDIDATES.length, 0);
  assert.equal(DEFERRED_CANDIDATES.some((c) => c.bmoon_module === 'js_date'), false);
  assert.equal(OFFICIAL_PACKAGE_CANDIDATES.length, 3);
  assert.deepEqual(
    OFFICIAL_PACKAGE_CANDIDATES.map((c) => c.bmoon_module),
    ['blood/pkg/cbor', 'blood/pkg/toml', 'blood/pkg/lz4'],
  );
});

test('official Blood packages record MEASURED metadata with L3-L6 evidence and correctness contracts', () => {
  const byModule = Object.fromEntries(OFFICIAL_PACKAGE_CANDIDATES.map((c) => [c.bmoon_module, c]));
  const cbor = byModule['blood/pkg/cbor'];
  const toml = byModule['blood/pkg/toml'];
  const lz4 = byModule['blood/pkg/lz4'];
  assert.equal(cbor.mooncakes_package, 'moonbitstack/moonjson/cbor');
  assert.equal(cbor.mooncakes_version, MOONBITSTACK_MOONJSON_VERSION);
  assert.equal(toml.mooncakes_package, 'moonbit-community/toml');
  assert.equal(toml.mooncakes_version, MOONBIT_COMMUNITY_TOML_VERSION);
  assert.equal(lz4.mooncakes_package, 'gaato/lz4');
  assert.equal(lz4.mooncakes_version, GAATO_LZ4_VERSION);
  for (const c of OFFICIAL_PACKAGE_CANDIDATES) {
    assert.equal(c.status, 'MEASURED');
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
    assert.equal(c.preflight.abba_status, 'MEASURED');
    assert.match(c.reason, /implemented and measured/);
    assert.ok(c.preflight.correctness_contract.length > 20);
    assert.ok(c.source_links.blood_source.includes(BLOOD_OFFICIAL_PKG_PIN));
  }
  assert.match(cbor.preflight.correctness_contract, /CBOR: RFC 8949 deterministic encoding byte-for-byte/);
  assert.match(toml.preflight.correctness_contract, /TOML: normalized output equality/);
  assert.match(lz4.preflight.correctness_contract, /LZ4: mutual encode\/decode equality/);
});

test('independent CBOR oracle re-encodes RFC 8949 deterministic bytes and matches the corpus contract', () => {
  const exp = computeExpectedCborAnswers(2);
  assert.equal(exp.summary.cases, CBOR_CORPUS.length);
  assert.equal(exp.summary.iters, 2);
  assert.deepEqual(exp.cases.ints_small, { HEX: 'hex:83010203' });
  assert.deepEqual(exp.cases.map_unsorted_input, { HEX: 'hex:a2616102616201' });
  assert.deepEqual(exp.cases.text_and_bytes, { HEX: 'hex:82647465787444deadbeef' });
  assert.deepEqual(exp.cases.bools_null, { HEX: 'hex:84f5f4f6f5' });
  assert.equal(oracleCborCanonicalHex('a2616201616102'), 'a2616102616201');
  assert.equal(fnv1a32("83010203"), 1521951676);
});

test('independent TOML oracle normalizes parsed documents to canonical sorted-key JSON', () => {
  const exp = computeExpectedTomlAnswers(2);
  assert.equal(exp.summary.cases, TOML_CORPUS.length);
  assert.equal(oracleTomlCanonicalJson('a = 1\n[t]\nb = "x"\n'), '{"a":1,"t":{"b":"x"}}');
  assert.equal(exp.cases.simple_kv.NORM_HASH, fnv1a32('{"a":1,"b":"x"}'));
  assert.equal(exp.cases.table.NORM_HASH, fnv1a32('{"server":{"host":"0.0.0.0","port":8443},"title":"demo"}'));
  assert.equal(exp.cases.bools_neg.NORM_HASH, fnv1a32('{"big":9007199254740991,"neg":-42,"no":false,"yes":true}'));
});

test('independent LZ4 oracle uses FNV-1a 32 of the round-trip output hex', () => {
  const exp = computeExpectedLz4Answers(2);
  assert.equal(exp.summary.cases, LZ4_CORPUS.length);
  assert.equal(exp.cases.empty.ROUNDTRIP_HASH, fnv1a32(''));
  assert.equal(exp.cases.small.ROUNDTRIP_HASH, fnv1a32('0102030405060708'));
  assert.equal(exp.cases.log_lines.ROUNDTRIP_HASH, fnv1a32(LZ4_CORPUS.find((c) => c[0] === 'log_lines')[1]));
});

test('CBOR, TOML and LZ4 verification rejects wrong hashes and suppresses speed ratios', () => {
  const checks = [
    [computeExpectedCborAnswers(2), (exp) => ({ cases: { ...structuredClone(exp.cases), ints_small: { HEX: 'hex:83010204' } }, summary: { ...exp.summary, checksum: '1' } })],
    [computeExpectedTomlAnswers(2), (exp) => ({ cases: { ...structuredClone(exp.cases), table: { NORM_HASH: exp.cases.table.NORM_HASH + 1 } }, summary: { ...exp.summary, checksum: '1' } })],
    [computeExpectedLz4Answers(2), (exp) => ({ cases: { ...structuredClone(exp.cases), small: { ROUNDTRIP_HASH: exp.cases.small.ROUNDTRIP_HASH + 1 } }, summary: { ...exp.summary, checksum: '1' } })],
  ];
  for (const [exp, makeBad] of checks) {
    const good = { cases: structuredClone(exp.cases), summary: exp.summary };
    const bad = makeBad(exp);
    assert.equal(verifyPairOutputs(good, good, exp).verified, true);
    const ver = verifyPairOutputs(good, bad, exp);
    assert.equal(ver.verified, false);
    const ev = evaluateMooncakesPair({ bmoonStats: { median: 5 }, mooncakesStats: { median: 9 }, verification: ver, opsPerBatch: exp.summary.ops });
    assert.equal(ev.status, 'MISMATCH');
    assert.equal(ev.speed_ratio_pct, null);
    assert.equal(ev.time_ratio_x, null);
  }
});

test('CBOR, TOML and LZ4 corpus definitions in MoonBit match the independent JS corpus definitions', () => {
  const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
  const readSource = (name) => fs.readFileSync(path.join(repoRoot, 'bench', 'mooncakes', name, 'corpus.mbt'), 'utf8');
  const cborPairs = [];
  for (const m of readSource('corpus_cbor').matchAll(/\(\s*"([^"]+)",\s*"([^"]+)"\s*\)/g)) cborPairs.push([m[1], m[2]]);
  assert.deepEqual(cborPairs, CBOR_CORPUS);
  const lz4Pairs = [];
  for (const m of readSource('corpus_lz4').matchAll(/\(\s*"([^"]+)",\s*"([^"]*)"\s*\)/g)) lz4Pairs.push([m[1], m[2]]);
  assert.deepEqual(lz4Pairs, LZ4_CORPUS);
  const tomlSource = readSource('corpus_toml');
  // Decode each MoonBit string literal pair (name, document) in the corpus source and
  // compare the decoded text with the independent JS TOML corpus definition.
  const decodeMbtString = (lit) => {
    let out = '';
    for (let i = 0; i < lit.length; i++) {
      const c = lit[i];
      if (c !== '\\') {
        out += c;
        continue;
      }
      const n = lit[i + 1];
      if (n === 'n') { out += '\n'; i++; }
      else if (n === 't') { out += '\t'; i++; }
      else if (n === 'r') { out += '\r'; i++; }
      else if (n === '\"') { out += '\"'; i++; }
      else if (n === '\\') { out += '\\'; i++; }
      else { out += n; i++; }
    }
    return out;
  };
  // Tokenize MoonBit string literals (with escapes) inside the corpus source.
  const readMbtLiterals = (src) => {
    const out = [];
    for (let i = 0; i < src.length; i++) {
      if (src[i] !== '"') continue;
      let raw = '';
      let j = i + 1;
      while (j < src.length && src[j] !== '"') {
        if (src[j] === '\\') { raw += src[j] + src[j + 1]; j += 2; }
        else { raw += src[j]; j++; }
      }
      out.push(decodeMbtString(raw));
      i = j;
    }
    return out;
  };
  // Each corpus entry appears as ("name", "doc"), plus the doc comment text before it.
  const lits = readMbtLiterals(tomlSource);
  const tomlPairs = [];
  for (let k = 0; k + 1 < lits.length; k++) {
    const name = lits[k];
    if (TOML_CORPUS.some(([n]) => n === name) && lits[k + 1] !== undefined) {
      const doc = lits[k + 1];
      if (TOML_CORPUS.some(([n, text]) => n === name && text === doc)) tomlPairs.push([name, doc]);
    }
  }
  tomlPairs.sort((a, b) => a[0].localeCompare(b[0]));
  const expectedTomlPairs = [...TOML_CORPUS].sort((a, b) => a[0].localeCompare(b[0]));
  assert.deepEqual(tomlPairs, expectedTomlPairs);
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

test('parseDecodeOutput parses LZ4 mutual decode lines and summary', () => {
  const sample = [
    'DECODE empty ROUNDTRIP_HASH=2166136261',
    'DECODE small ROUNDTRIP_HASH=359942557',
    'DECODE_SUMMARY decoded=2 checksum=999',
  ].join('\n');
  const parsed = parseDecodeOutput(sample);
  assert.equal(parsed.cases.empty.ROUNDTRIP_HASH, 2166136261);
  assert.equal(parsed.cases.small.ROUNDTRIP_HASH, 359942557);
  assert.equal(parsed.summary.decoded, '2');
  assert.equal(parsed.summary.checksum, '999');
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

test('mutation kills: a single wrong per-case answer with the expected checksum unchanged is rejected', () => {
  const cases = [
    [computeExpectedJsonAnswers(3), 'api_user_profile', 'VALID', 0],
    [computeExpectedRegexpAnswers(3), 'email_hit_1', 'LEN', 999],
    [computeExpectedDateAnswers(3), 'epoch_utc', 'EPOCH_MS', 0],
    [computeExpectedCborAnswers(3), 'ints_small', 'HEX', 'hex:83010204'],
    [computeExpectedTomlAnswers(3), 'table', 'NORM_HASH', 0],
    [computeExpectedLz4Answers(3), 'small', 'ROUNDTRIP_HASH', 0],
  ];
  for (const [exp, caseName, field, wrong] of cases) {
    const good = { cases: structuredClone(exp.cases), summary: { ...exp.summary } };
    const mutated = {
      cases: { ...structuredClone(exp.cases), [caseName]: { ...exp.cases[caseName], [field]: wrong } },
      summary: { ...exp.summary },
    };
    // The mutation must NOT change any summary field (including checksum): the
    // per-case comparison alone has to catch it.
    assert.deepEqual(mutated.summary, exp.summary);
    assert.notEqual(mutated.cases[caseName][field], exp.cases[caseName][field]);
    assert.equal(mutated.summary.checksum, exp.summary.checksum);

    // both sides wrong identically: per-case comparison must still catch it
    const bothWrong = verifyPairOutputs(mutated, mutated, exp);
    assert.equal(bothWrong.verified, false, `${caseName}.${field} both sides`);
    // one side wrong with matching checksum: per-case comparison must catch it
    const oneSide = verifyPairOutputs(good, mutated, exp);
    assert.equal(oneSide.verified, false, `${caseName}.${field} one side`);
    const ev = evaluateMooncakesPair({ bmoonStats: { median: 5 }, mooncakesStats: { median: 9 }, verification: oneSide, opsPerBatch: exp.summary.ops });
    assert.equal(ev.status, 'MISMATCH');
    assert.equal(ev.speed_ratio_pct, null);
    assert.equal(ev.time_ratio_x, null);
  }
});

test('mutation kills: verifyPairOutputs per-case comparison is load-bearing', () => {
  // A hand-written valid pair with a deliberately different per-case field but identical
  // summary proves the per-field branch `got[k] !== expVal` is what rejects it.
  const exp = computeExpectedCborAnswers(1);
  const parsed = { cases: structuredClone(exp.cases), summary: { ...exp.summary } };
  assert.equal(verifyPairOutputs(parsed, parsed, exp).verified, true);
  parsed.cases.ints_small = { HEX: 'hex:83010204' };
  const res = verifyPairOutputs(parsed, parsed, exp);
  assert.equal(res.verified, false);
  assert.ok(res.errors.some((e) => e.includes('ints_small') && e.includes('HEX')));
});
