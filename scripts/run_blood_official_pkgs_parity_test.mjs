import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {
  DECLARED_TEST_COUNT,
  evaluateOfficialParity,
  runOfficialParityForPackage,
  normalizeBmoonName,
  parseOfficialBloodTestJson,
  stripPackagePrefix,
  unescapeTestName,
} from './run_blood_official_pkgs_parity.mjs';

function officialJson(names, extra = {}) {
  return JSON.stringify({
    choices: names.map((name) => ({ name })),
    ok: true,
    passed: names.length,
    failed: 0,
    skipped: 0,
    exit_code: 0,
    target: 'x86_64-unknown-linux-gnu',
    compiler_hash: 'abc',
    ...extra,
  });
}

function laneFor(pkg, names, targets = ['native', 'js', 'wasm', 'wasm-gc']) {
  const per_target = {};
  for (const t of targets) {
    per_target[t] = { status: 'PASS', tests: { ok: names, failed: [], skipped: [] }, counts: { declared: names.length, executed: names.length, ok: names.length, failed: 0, skipped: 0 } };
  }
  return { status: 'PASS', declared_tests: names.length, targets, per_target };
}

test('declared counts are pinned to 48/81/104', () => {
  assert.deepEqual(DECLARED_TEST_COUNT, { cbor: 48, toml: 81, lz4: 104 });
});

test('parseOfficialBloodTestJson accepts prefixed log lines and reads counts', () => {
  const p = parseOfficialBloodTestJson('blood: ignoring cache directory\n' + officialJson(['cbor.a', 'cbor.b']));
  assert.equal(p.names.length, 2);
  assert.equal(p.ok, true);
  assert.equal(p.passed, 2);
  assert.equal(p.failed, 0);
  assert.equal(p.skipped, 0);
  assert.equal(p.exit_code, 0);
});

test('parseOfficialBloodTestJson returns null for unusable output', () => {
  assert.equal(parseOfficialBloodTestJson('not json'), null);
  assert.equal(parseOfficialBloodTestJson('{"ok":true}'), null);
});

test('stripPackagePrefix removes only the package prefix', () => {
  assert.equal(stripPackagePrefix('cbor.some test', 'cbor'), 'some test');
  assert.equal(stripPackagePrefix('other test', 'cbor'), 'other test');
});

test('unescapeTestName decodes backslash-escaped moon test display names', () => {
  assert.equal(unescapeTestName('TOML 1.1 \\\\e and \\\\xHH'), 'TOML 1.1 \\e and \\xHH');
  assert.equal(normalizeBmoonName('TOML 1.1 \\\\\\\\e and \\\\\\\\xHH'), 'TOML 1.1 \\e and \\xHH');
  assert.equal(normalizeBmoonName('plain name'), 'plain name');
});

test('matching names and counts across all targets PASS', () => {
  const names = ['a', 'b'];
  const official = parseOfficialBloodTestJson(officialJson(['cbor.a', 'cbor.b']));
  const ev = evaluateOfficialParity({ pkg: 'cbor', declared: 2, official, lane: laneFor('cbor', names) });
  assert.equal(ev.status, 'PASS');
  assert.deepEqual(ev.reasons, []);
});

test('name mismatch on a target FAILS', () => {
  const official = parseOfficialBloodTestJson(officialJson(['cbor.a', 'cbor.b']));
  const ev = evaluateOfficialParity({ pkg: 'cbor', declared: 2, official, lane: laneFor('cbor', ['a', 'c']) });
  assert.equal(ev.status, 'FAIL');
  assert.ok(ev.reasons.some((r) => r.startsWith('bmoon-missing-names:')));
  assert.ok(ev.reasons.some((r) => r.startsWith('bmoon-extra-names:')));
});

test('official failed/skipped or non-ok results FAIL', () => {
  const badFailed = parseOfficialBloodTestJson(officialJson(['cbor.a'], { failed: 1, passed: 0, ok: false }));
  assert.equal(evaluateOfficialParity({ pkg: 'cbor', declared: 1, official: badFailed, lane: laneFor('cbor', ['a']) }).status, 'FAIL');
  const badSkipped = parseOfficialBloodTestJson(officialJson(['cbor.a'], { skipped: 1 }));
  assert.equal(evaluateOfficialParity({ pkg: 'cbor', declared: 1, official: badSkipped, lane: laneFor('cbor', ['a']) }).status, 'FAIL');
  const badExit = parseOfficialBloodTestJson(officialJson(['cbor.a'], { exit_code: 1 }));
  assert.equal(evaluateOfficialParity({ pkg: 'cbor', declared: 1, official: badExit, lane: laneFor('cbor', ['a']) }).status, 'FAIL');
});

test('declared count mismatch and bmoon lane failure FAIL', () => {
  const official = parseOfficialBloodTestJson(officialJson(['cbor.a', 'cbor.b']));
  assert.equal(evaluateOfficialParity({ pkg: 'cbor', declared: 3, official, lane: laneFor('cbor', ['a', 'b']) }).status, 'FAIL');
  const lane = laneFor('cbor', ['a', 'b']);
  lane.status = 'FAIL';
  assert.equal(evaluateOfficialParity({ pkg: 'cbor', declared: 2, official, lane }).status, 'FAIL');
  const laneT = laneFor('cbor', ['a', 'b']);
  laneT.per_target.js.status = 'FAIL';
  assert.ok(evaluateOfficialParity({ pkg: 'cbor', declared: 2, official, lane: laneT }).reasons.includes('bmoon-target-not-pass:js'));
});

test('missing official output is FAIL', () => {
  const ev = evaluateOfficialParity({ pkg: 'cbor', declared: 2, official: null, lane: laneFor('cbor', ['a', 'b']) });
  assert.equal(ev.status, 'FAIL');
  assert.ok(ev.reasons.includes('official-json-unparsable'));
});
test('official process exiting nonzero FAILS even when the JSON payload claims success', () => {
  const official = parseOfficialBloodTestJson(officialJson(['cbor.a', 'cbor.b']));
  const ev = evaluateOfficialParity({ pkg: 'cbor', declared: 2, official, lane: laneFor('cbor', ['a', 'b']), processExitCode: 1 });
  assert.equal(ev.status, 'FAIL');
  assert.ok(ev.reasons.includes('official-process-exit-nonzero:1'));
  assert.equal(ev.official.exit_code, 0);
});

test('runOfficialParityForPackage records process exit status and fails on nonzero exit', () => {
  const names = ['a', 'b'];
  const fakeRun = () => ({ status: 1, timed_out: false, stdout: officialJson(['cbor.a', 'cbor.b']), stderr: '' });
  const source = fs.mkdtempSync(path.join(os.tmpdir(), 'parity-exit-'));
  try {
    fs.mkdirSync(path.join(source, 'pkg', 'cbor'), { recursive: true });
    const res = runOfficialParityForPackage({
      bloodSrc: source,
      bloodBin: process.execPath,
      pkg: 'cbor',
      lane: laneFor('cbor', names),
      targets: ['native', 'js', 'wasm', 'wasm-gc'],
      run: fakeRun,
    });
    assert.equal(res.status, 'FAIL');
    assert.ok(res.reasons.includes('official-process-exit-nonzero:1'));
    assert.equal(res.official.process_exit_code, 1);
    assert.equal(res.official.exit_code, 0);
  } finally {
    fs.rmSync(source, { recursive: true, force: true });
  }
});
