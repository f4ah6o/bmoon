// Fixture × target coverage, independent of the fixed Phase 6 matrix.
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { mkdtempSync, readFileSync, writeFileSync, rmSync } from 'node:fs';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const fixtures = ['trailing_closure', 'errdefer'];
const targets = ['native', 'js', 'wasm', 'wasm-gc'];
const binary = process.env.BLOOD_BIN;
if (!binary) {
  console.error('Set BLOOD_BIN to the pinned Blood compiler.');
  process.exit(3);
}

function check(name) {
  const dir = resolve(root, 'tests/fixtures/syntax', name);
  const source = readFileSync(resolve(dir, 'main.blood'), 'utf8');
  const count = source.match(/^\s*test\s+"/gm)?.length ?? 0;
  if (!count) throw new Error('no test declarations in main.blood');

  const run = spawnSync(process.execPath, [
    'scripts/bmoon.mjs', 'test', '--differential', dir,
    '--blood-bin', resolve(binary), '--targets', targets.join(','), '--json',
  ], { cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'] });
  if (run.error) throw run.error;
  const report = JSON.parse(run.stdout);
  // The differential comparator may consider two matching failures equivalent.
  const passed = rec => rec?.status === 'ok' && rec.exit_code === 0 &&
    rec.value === `executed=${count},passed=${count},failed=0`;
  const referenceOK = report.reference_blood?.pinned && passed(report.reference);
  const results = targets.map(t => referenceOK && passed(report.results?.[t]));
  if (run.status !== 0 || report.status !== 'PASS' || !results.every(Boolean)) {
    console.error(name, run.stdout);
    if (!referenceOK) {
      // Repeat in an isolated package because the comparator only returns counts.
      const cwd = mkdtempSync(resolve(tmpdir(), 'bmoon-syntax-'));
      try {
        writeFileSync(resolve(cwd, 'main.blood'), source);
        writeFileSync(resolve(cwd, 'package.blood'), `Package {
    name: "${name}"
    version: "0.1.0"
}
`);
        spawnSync(resolve(binary), ['test', '--engine', 'vm'], { cwd, stdio: 'inherit' });
      } finally {
        rmSync(cwd, { recursive: true, force: true });
      }
    }
    process.exitCode = 1;
  }
  return results;
}

let covered = 0;
for (const name of fixtures) {
  let results = [];
  try {
    results = check(name);
  } catch (err) {
    console.error(name, err.message);
  }
  covered += results.filter(Boolean).length;
  console.log(name, targets.map((t, i) => `${t}=${results[i] ? 'PASS' : 'FAIL'}`).join(' '));
}
const total = fixtures.length * targets.length;
console.log(`Syntax fixture × target coverage: ${covered}/${total} (${100 * covered / total}%)`);
if (covered !== total) process.exitCode = 1;
