#!/usr/bin/env node
import fs from "node:fs";

const logPath = process.argv[2];
const baselinePath = process.argv[3];
const label = process.argv[4] || "generated";

const log = fs.readFileSync(logPath, "utf8");
const baseline = JSON.parse(fs.readFileSync(baselinePath, "utf8"));

const counts = {};
let total = 0;
const re = /Warning:\s*\[(\d+)\]/g;
let m;
while ((m = re.exec(log)) !== null) {
  const code = m[1];
  counts[code] = (counts[code] || 0) + 1;
  total++;
}

const allowed = baseline.warnings || {};
let failed = false;
const regressions = [];
const improvements = [];

for (const [code, count] of Object.entries(counts).sort()) {
  const maxAllowed = allowed[code] ?? 0;
  if (count > maxAllowed) {
    failed = true;
    regressions.push(`[${code}]: ${count} > baseline ${maxAllowed}`);
  } else if (count < maxAllowed) {
    improvements.push(`[${code}]: ${count} < baseline ${maxAllowed}`);
  }
}
if (total > (baseline.total ?? 0)) {
  failed = true;
  regressions.push(`total: ${total} > baseline ${baseline.total ?? 0}`);
}

console.log(`WARNING_RATCHET label=${label} total=${total} baseline_total=${baseline.total ?? 0} codes=${JSON.stringify(counts)}`);
if (improvements.length > 0) {
  console.log(`WARNING_IMPROVEMENTS ${improvements.join(", ")}`);
}
if (failed) {
  console.error(`WARNING_RATCHET_FAIL label=${label} regressions=${regressions.join("; ")}`);
  process.exit(1);
}
console.log(`WARNING_RATCHET_PASS label=${label}`);
