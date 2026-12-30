#!/usr/bin/env node
import {
  isBalancedAbbaOrder,
  isValidSha256,
  validateRunResult,
  validateStageProfile,
  verifyAbbaCaseIntegrity,
} from './perf_lib.mjs';

const VALID_IN_HASH = 'a'.repeat(64);
const VALID_OUT_HASH = 'b'.repeat(64);
const OTHER_OUT_HASH = 'c'.repeat(64);

const validBase = {
  exit_code: 0,
  median_ms: 25.0,
  peak_rss_mib: 64.5,
  input_sha256: VALID_IN_HASH,
  output_sha256: VALID_OUT_HASH,
  emitted_files: 4,
  output_bytes: 2048,
  input_lines: 1000,
  lines_per_sec: 40000,
  deterministic: true,
  answer: '42',
};

const expectedBase = {
  input_sha256: VALID_IN_HASH,
  requireInputHash: true,
  requireOutputHash: true,
  min_emitted_files: 4,
  expected_answer: '42',
};

const cases = [
  {
    name: 'positive_control_valid',
    rec: { ...validBase },
    exp: expectedBase,
    wantStatus: 'PASS',
  },
  {
    name: 'neg_wrong_answer',
    rec: { ...validBase, answer: '99' },
    exp: expectedBase,
    wantStatus: 'FAIL',
  },
  {
    name: 'neg_empty_output_bytes',
    rec: { ...validBase, output_bytes: 0 },
    exp: expectedBase,
    wantStatus: 'FAIL',
  },
  {
    name: 'neg_partial_output_files',
    rec: { ...validBase, emitted_files: 2 },
    exp: expectedBase,
    wantStatus: 'FAIL',
  },
  {
    name: 'neg_input_hash_mismatch',
    rec: { ...validBase, input_sha256: 'deadbeef' },
    exp: expectedBase,
    wantStatus: 'FAIL',
  },
  {
    name: 'neg_missing_rss_metric',
    rec: { ...validBase, peak_rss_mib: null },
    exp: expectedBase,
    wantStatus: 'FAIL',
  },
  {
    name: 'neg_nan_metric',
    rec: { ...validBase, median_ms: Number.NaN },
    exp: expectedBase,
    wantStatus: 'FAIL',
  },
  {
    name: 'neg_unit_error_lines_per_sec',
    rec: { ...validBase, lines_per_sec: 40 }, // off by 1000x (sec vs ms)
    exp: expectedBase,
    wantStatus: 'FAIL',
  },
  {
    name: 'neg_zero_elapsed_time',
    rec: { ...validBase, median_ms: 0 },
    exp: expectedBase,
    wantStatus: 'FAIL',
  },
  {
    name: 'neg_command_failure',
    rec: { ...validBase, exit_code: 1 },
    exp: expectedBase,
    wantStatus: 'FAIL',
  },
  {
    name: 'neg_nondeterministic',
    rec: { ...validBase, deterministic: false },
    exp: expectedBase,
    wantStatus: 'FAIL',
  },
  {
    name: 'neg_undefined_deterministic',
    rec: { ...validBase, deterministic: undefined },
    exp: expectedBase,
    wantStatus: 'FAIL',
  },
  {
    name: 'neg_missing_lines_per_sec',
    rec: { ...validBase, lines_per_sec: null },
    exp: expectedBase,
    wantStatus: 'FAIL',
  },
  {
    name: 'neg_compile_errors_nonzero',
    rec: { ...validBase, errors: 2 },
    exp: expectedBase,
    wantStatus: 'FAIL',
  },
  {
    name: 'neg_null_output_sha256',
    rec: { ...validBase, output_sha256: null },
    exp: expectedBase,
    wantStatus: 'FAIL',
  },
  {
    name: 'neg_short_output_sha256',
    rec: { ...validBase, output_sha256: 'abcd1234' },
    exp: expectedBase,
    wantStatus: 'FAIL',
  },
  {
    name: 'neg_nonhex_output_sha256',
    rec: { ...validBase, output_sha256: 'z'.repeat(64) },
    exp: expectedBase,
    wantStatus: 'FAIL',
  },
];

let failed = 0;
for (const tc of cases) {
  const got = validateRunResult(tc.rec, tc.exp);
  if (got.status !== tc.wantStatus) {
    console.error(`NEG_SELF_TEST FAIL case=${tc.name} want=${tc.wantStatus} got=${got.status} errors=${JSON.stringify(got.errors)}`);
    failed += 1;
  } else {
    console.log(`NEG_SELF_TEST PASS case=${tc.name} status=${got.status}`);
  }
}

const stageCases = [
  {
    name: 'pos_stage_profile_valid',
    prof: { stage_medians_ms: { lex_ms: 1, parse_ms: 2, analyze_ms: 0.5, lower_ms: 1.5, emit_ms: 5 } },
    wantStatus: 'PASS',
  },
  {
    name: 'neg_stage_profile_zero',
    prof: { stage_medians_ms: { lex_ms: 0, parse_ms: 2, analyze_ms: 0.5, lower_ms: 1.5, emit_ms: 5 } },
    wantStatus: 'FAIL',
  },
  {
    name: 'neg_stage_profile_nan',
    prof: { stage_medians_ms: { lex_ms: 1, parse_ms: Number.NaN, analyze_ms: 0.5, lower_ms: 1.5, emit_ms: 5 } },
    wantStatus: 'FAIL',
  },
];

for (const tc of stageCases) {
  const got = validateStageProfile(tc.prof);
  if (got.status !== tc.wantStatus) {
    console.error(`NEG_SELF_TEST FAIL case=${tc.name} want=${tc.wantStatus} got=${got.status} errors=${JSON.stringify(got.errors)}`);
    failed += 1;
  } else {
    console.log(`NEG_SELF_TEST PASS case=${tc.name} status=${got.status}`);
  }
}

const sampleOk = {
  exit_code: 0,
  elapsed_ms: 10.5,
  input_sha256: VALID_IN_HASH,
  output_sha256: VALID_OUT_HASH,
  output_bytes: 1024,
  deterministic: true,
};

const abbaCases = [
  {
    name: 'pos_abba_valid_integrity',
    a: [{ ...sampleOk }, { ...sampleOk }],
    b: [{ ...sampleOk }, { ...sampleOk }],
    order: ['A', 'B', 'B', 'A'],
    wantOk: true,
  },
  {
    name: 'neg_abba_both_output_sha256_null',
    a: [{ ...sampleOk, output_sha256: null }, { ...sampleOk, output_sha256: null }],
    b: [{ ...sampleOk, output_sha256: null }, { ...sampleOk, output_sha256: null }],
    order: ['A', 'B', 'B', 'A'],
    wantOk: false,
  },
  {
    name: 'neg_abba_one_output_sha256_null',
    a: [{ ...sampleOk }, { ...sampleOk }],
    b: [{ ...sampleOk, output_sha256: null }, { ...sampleOk }],
    order: ['A', 'B', 'B', 'A'],
    wantOk: false,
  },
  {
    name: 'neg_abba_short_output_sha256',
    a: [{ ...sampleOk, output_sha256: 'deadbeef' }, { ...sampleOk, output_sha256: 'deadbeef' }],
    b: [{ ...sampleOk, output_sha256: 'deadbeef' }, { ...sampleOk, output_sha256: 'deadbeef' }],
    order: ['A', 'B', 'B', 'A'],
    wantOk: false,
  },
  {
    name: 'neg_abba_nonhex_output_sha256',
    a: [{ ...sampleOk, output_sha256: 'G'.repeat(64) }, { ...sampleOk, output_sha256: 'G'.repeat(64) }],
    b: [{ ...sampleOk, output_sha256: 'G'.repeat(64) }, { ...sampleOk, output_sha256: 'G'.repeat(64) }],
    order: ['A', 'B', 'B', 'A'],
    wantOk: false,
  },
  {
    name: 'neg_abba_output_sha256_mismatch',
    a: [{ ...sampleOk }, { ...sampleOk }],
    b: [{ ...sampleOk, output_sha256: OTHER_OUT_HASH }, { ...sampleOk, output_sha256: OTHER_OUT_HASH }],
    order: ['A', 'B', 'B', 'A'],
    wantOk: false,
  },
  {
    name: 'neg_abba_input_sha256_mismatch',
    a: [{ ...sampleOk }, { ...sampleOk }],
    b: [{ ...sampleOk, input_sha256: OTHER_OUT_HASH }, { ...sampleOk }],
    order: ['A', 'B', 'B', 'A'],
    wantOk: false,
  },
  {
    name: 'neg_abba_unbalanced_order',
    a: [{ ...sampleOk }, { ...sampleOk }],
    b: [{ ...sampleOk }, { ...sampleOk }],
    order: ['A', 'A', 'B', 'B'],
    wantOk: false,
  },
  {
    name: 'neg_abba_nondeterministic_sample',
    a: [{ ...sampleOk }, { ...sampleOk }],
    b: [{ ...sampleOk, deterministic: false }, { ...sampleOk }],
    order: ['A', 'B', 'B', 'A'],
    wantOk: false,
  },
  {
    name: 'neg_abba_empty_output_bytes',
    a: [{ ...sampleOk, output_bytes: 0 }, { ...sampleOk }],
    b: [{ ...sampleOk }, { ...sampleOk }],
    order: ['A', 'B', 'B', 'A'],
    wantOk: false,
  },
  {
    name: 'neg_abba_sample_count_mismatch',
    a: [{ ...sampleOk }, { ...sampleOk }],
    b: [{ ...sampleOk }],
    order: ['A', 'B', 'B', 'A'],
    wantOk: false,
  },
];

for (const tc of abbaCases) {
  const got = verifyAbbaCaseIntegrity(tc.name, VALID_IN_HASH, tc.a, tc.b, tc.order);
  if (got.ok !== tc.wantOk || (tc.wantOk && !got.bit_identical_output) || (!tc.wantOk && got.bit_identical_output)) {
    console.error(`NEG_SELF_TEST FAIL case=${tc.name} wantOk=${tc.wantOk} got=${JSON.stringify(got)}`);
    failed += 1;
  } else {
    console.log(`NEG_SELF_TEST PASS case=${tc.name} ok=${got.ok}`);
  }
}

if (isValidSha256(null) || isValidSha256('') || !isValidSha256(VALID_IN_HASH) || isBalancedAbbaOrder(['A', 'B']) || !isBalancedAbbaOrder(['A', 'B', 'B', 'A'])) {
  console.error('NEG_SELF_TEST FAIL helper invariants');
  failed += 1;
}

const totalCases = cases.length + stageCases.length + abbaCases.length + 1;
if (failed > 0) {
  console.error(`PERF_NEG_TESTS status=FAIL failed=${failed}/${totalCases}`);
  process.exit(1);
}
console.log(`PERF_NEG_TESTS status=PASS total=${totalCases}`);
