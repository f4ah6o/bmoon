#!/usr/bin/env node
import fs from "node:fs";

const summaryPath = process.argv[2];
const baselinePath = process.argv[3];

if (!summaryPath || !baselinePath) {
  console.error("Usage: check_test262_ratchet.mjs <summary.json> <baseline.json>");
  process.exit(64);
}

const summary = JSON.parse(fs.readFileSync(summaryPath, "utf8"));
const baseline = JSON.parse(fs.readFileSync(baselinePath, "utf8"));

const failures = [];
const improvements = [];

if (summary.test262_commit !== baseline.test262_commit) {
  failures.push(
    `test262_commit mismatch: got ${summary.test262_commit}, expected ${baseline.test262_commit}`,
  );
}

if (summary.totals.not_run !== 0) {
  failures.push(`not_run=${summary.totals.not_run} (must be 0)`);
}

if (summary.totals.total < baseline.min_total) {
  failures.push(`total=${summary.totals.total} < min_total=${baseline.min_total}`);
}

if (summary.totals.pass < baseline.min_pass) {
  failures.push(`pass=${summary.totals.pass} < min_pass=${baseline.min_pass}`);
} else if (summary.totals.pass > baseline.min_pass) {
  improvements.push(`pass +${summary.totals.pass - baseline.min_pass} (${baseline.min_pass} -> ${summary.totals.pass})`);
}

if (baseline.max_fail !== undefined && summary.totals.fail > baseline.max_fail) {
  failures.push(`fail=${summary.totals.fail} > max_fail=${baseline.max_fail}`);
}

if (summary.totals.timeout > baseline.max_timeout) {
  failures.push(`timeout=${summary.totals.timeout} > max_timeout=${baseline.max_timeout}`);
}

const observedShim = summary.by_cause?.transpiler_shim ?? 0;
if (observedShim > baseline.max_transpiler_shim) {
  failures.push(`transpiler_shim=${observedShim} > max_transpiler_shim=${baseline.max_transpiler_shim}`);
}

for (const [cat, minPass] of Object.entries(baseline.category_min_pass || {}).sort()) {
  const actual = summary.by_category?.[cat]?.pass ?? 0;
  if (actual < minPass) {
    failures.push(`category ${cat}: pass=${actual} < min_pass=${minPass}`);
  } else if (actual > minPass) {
    improvements.push(`${cat}: +${actual - minPass}`);
  }
}

console.log(
  `TEST262_RATCHET commit=${summary.test262_commit} pass=${summary.totals.pass}/${summary.totals.total} (min_pass=${baseline.min_pass}) fail=${summary.totals.fail} (max=${baseline.max_fail ?? "unbounded"}) timeout=${summary.totals.timeout} (max=${baseline.max_timeout}) transpiler_shim=${observedShim} (max=${baseline.max_transpiler_shim})`,
);

if (improvements.length > 0) {
  console.log(`TEST262_RATCHET_IMPROVEMENTS ${improvements.slice(0, 20).join(", ")}`);
}

if (failures.length > 0) {
  console.error(`TEST262_RATCHET_FAIL count=${failures.length}`);
  for (const f of failures) {
    console.error(`  - ${f}`);
  }
  process.exit(1);
}

console.log("TEST262_RATCHET_PASS");
