#!/usr/bin/env node
import fs from "node:fs";
import path from "node:path";

const corpusPath = process.argv[2] || "tests/differential/corpus.json";
const outPath = process.argv[3] || "packages/bmoon_js/diff_runner/cases_gen.mbt";

const cases = JSON.parse(fs.readFileSync(corpusPath, "utf8"));
if (!Array.isArray(cases) || cases.length < 200) {
  console.error(`Expected >= 200 differential cases, got ${Array.isArray(cases) ? cases.length : "non-array"}`);
  process.exit(1);
}

function mbtEscape(s) {
  let out = '"';
  for (const ch of s) {
    const cp = ch.codePointAt(0);
    if (ch === "\\") out += "\\\\";
    else if (ch === '"') out += '\\"';
    else if (ch === "\n") out += "\\n";
    else if (ch === "\r") out += "\\r";
    else if (ch === "\t") out += "\\t";
    else if (cp < 0x20 || cp >= 0x7f) out += `\\u{${cp.toString(16)}}`;
    else out += ch;
  }
  out += '"';
  return out;
}

const lines = [];
lines.push("///|");
lines.push("/// Auto-generated from tests/differential/corpus.json by scripts/gen_diff_corpus.mjs.");
lines.push("/// Do not edit manually.");
lines.push("fn diff_cases() -> Array[(String, String, String)] {");
lines.push("  [");
for (const c of cases) {
  lines.push(`    (${mbtEscape(c.id)}, ${mbtEscape(c.category)}, ${mbtEscape(c.code)}),`);
}
lines.push("  ]");
lines.push("}");
lines.push("");

fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, lines.join("\n"), "utf8");
console.log(`Generated ${outPath} with ${cases.length} cases`);
