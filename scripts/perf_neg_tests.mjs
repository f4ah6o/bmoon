#!/usr/bin/env node
import { validateRunResult } from './perf_lib.mjs';

const validBase = {
  exit_code: 0,
  median_ms: 25.0,
  peak_rss_mib: 64.5,
  input_sha256: 'abc123',
  emitted_files: 4,
  output_bytes: 2048,
  input_lines: 1000,
  lines_per_sec: 40000,
  deterministic: true,
  answer: '42',
};

const expectedBase = {
  input_sha256: 'abc123',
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

if (failed > 0) {
  console.error(`PERF_NEG_TESTS status=FAIL failed=${failed}/${cases.length}`);
  process.exit(1);
}
console.log(`PERF_NEG_TESTS status=PASS total=${cases.length}`);
