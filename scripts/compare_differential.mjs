#!/usr/bin/env node
import fs from "node:fs";

const VALID_CATEGORIES = new Set([
  "transpiler defect",
  "runtime shim defect",
  "upstream engine behavior",
  "target-specific defect",
  "unsupported feature",
  "test harness defect",
]);

function parseArgs(argv) {
  const opts = {};
  for (let i = 2; i < argv.length; i++) {
    const k = argv[i];
    if (k.startsWith("--")) {
      opts[k.slice(2)] = argv[++i];
    }
  }
  return opts;
}

function loadJsonl(p) {
  const text = fs.readFileSync(p, "utf8");
  const map = new Map();
  const order = [];
  for (const raw of text.split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || !line.startsWith("{")) continue;
    const obj = JSON.parse(line);
    if (map.has(obj.id)) {
      console.error(`DUPLICATE_RESULT_ID file=${p} id=${obj.id}`);
      process.exit(1);
    }
    map.set(obj.id, obj);
    order.push(obj.id);
  }
  return { map, order };
}

function deepEqualValue(a, b) {
  if (a === b) return true;
  if (typeof a !== typeof b || a === null || b === null) return false;
  if (typeof a === "number" && typeof b === "number") {
    return Object.is(a, b);
  }
  if (Array.isArray(a) || Array.isArray(b)) {
    if (!Array.isArray(a) || !Array.isArray(b) || a.length !== b.length) return false;
    for (let i = 0; i < a.length; i++) {
      if (!deepEqualValue(a[i], b[i])) return false;
    }
    return true;
  }
  if (typeof a === "object") {
    const ka = Object.keys(a).sort();
    const kb = Object.keys(b).sort();
    if (ka.length !== kb.length) return false;
    for (let i = 0; i < ka.length; i++) {
      if (ka[i] !== kb[i]) return false;
      if (!deepEqualValue(a[ka[i]], b[kb[i]])) return false;
    }
    return true;
  }
  return false;
}

function recordsEqual(a, b) {
  if (!a || !b) return false;
  if (a.ok !== b.ok) return false;
  if (!deepEqualValue(a.console || [], b.console || [])) return false;
  if (a.ok) {
    return deepEqualValue(a.result, b.result);
  }
  return (a.error?.kind === b.error?.kind) && (a.error?.name === b.error?.name);
}

const opts = parseArgs(process.argv);
const nodeData = loadJsonl(opts.node);
const nativeData = loadJsonl(opts.native);
const jsData = loadJsonl(opts.js);
const wasmgcData = loadJsonl(opts.wasmgc);
const wasmData = opts.wasm && fs.existsSync(opts.wasm) ? loadJsonl(opts.wasm) : null;
const knownDiffs = JSON.parse(fs.readFileSync(opts.known, "utf8"));

for (const [id, meta] of Object.entries(knownDiffs)) {
  if (!VALID_CATEGORIES.has(meta.category)) {
    console.error(`INVALID_DIFF_CATEGORY id=${id} category=${JSON.stringify(meta.category)}`);
    process.exit(1);
  }
}

const total = nodeData.order.length;
if (total < 200) {
  console.error(`CORPUS_TOO_SMALL total=${total} (< 200)`);
  process.exit(1);
}
for (const [label, data] of [
  ["native", nativeData],
  ["js", jsData],
  ["wasm-gc", wasmgcData],
]) {
  if (data.map.size !== total) {
    console.error(`RESULT_COUNT_MISMATCH target=${label} got=${data.map.size} expected=${total}`);
    process.exit(1);
  }
}

let crossTargetDiffs = 0;
let wasmDiffs = 0;
let nodeMatch = 0;
let classifiedDiffs = 0;
let unclassifiedDiffs = 0;
const categoryCounts = {};
for (const cat of VALID_CATEGORIES) categoryCounts[cat] = 0;
const unclassifiedList = [];
const classifiedList = [];
const staleList = [];

for (const id of nodeData.order) {
  const rNode = nodeData.map.get(id);
  const rNat = nativeData.map.get(id);
  const rJs = jsData.map.get(id);
  const rWgc = wasmgcData.map.get(id);

  if (!rNat || !rJs || !rWgc) {
    console.error(`MISSING_RESULT id=${id} native=${!!rNat} js=${!!rJs} wasm-gc=${!!rWgc}`);
    crossTargetDiffs++;
    continue;
  }
  if (!recordsEqual(rNat, rJs) || !recordsEqual(rNat, rWgc)) {
    console.error(`CROSS_TARGET_DIFF id=${id}`);
    console.error(`  native : ${JSON.stringify(rNat)}`);
    console.error(`  js     : ${JSON.stringify(rJs)}`);
    console.error(`  wasm-gc: ${JSON.stringify(rWgc)}`);
    crossTargetDiffs++;
  }
  if (wasmData) {
    const rWasm = wasmData.map.get(id);
    if (!rWasm || !recordsEqual(rNat, rWasm)) {
      wasmDiffs++;
    }
  }

  if (recordsEqual(rNode, rNat)) {
    nodeMatch++;
    if (knownDiffs[id]) {
      staleList.push(id);
    }
  } else {
    const meta = knownDiffs[id];
    if (meta) {
      classifiedDiffs++;
      categoryCounts[meta.category]++;
      classifiedList.push({ id, category: meta.category, reason: meta.reason, node: rNode, bmoon: rNat });
    } else {
      unclassifiedDiffs++;
      unclassifiedList.push({ id, category: rNode.category, node: rNode, bmoon: rNat });
    }
  }
}

const pct = ((nodeMatch / total) * 100).toFixed(2);
console.log(`DIFF_SUMMARY total=${total} node_match=${nodeMatch}/${total} (${pct}%) cross_target_diffs=${crossTargetDiffs} wasm_diffs=${wasmData ? wasmDiffs : "N/A"} classified_diffs=${classifiedDiffs} unclassified_diffs=${unclassifiedDiffs} stale_known=${staleList.length}`);
console.log("DIFF_CATEGORIES " + JSON.stringify(categoryCounts));

if (classifiedList.length > 0) {
  console.log("=== Classified Node.js vs bmoon Diffs ===");
  for (const d of classifiedList) {
    console.log(`CLASSIFIED id=${d.id} cat="${d.category}" reason="${d.reason}"`);
  }
}
if (unclassifiedList.length > 0) {
  console.log("=== UNCLASSIFIED Node.js vs bmoon Diffs ===");
  for (const d of unclassifiedList) {
    console.log(`UNCLASSIFIED id=${d.id} corpus_cat=${d.category}`);
    console.log(`  node : ${JSON.stringify(d.node)}`);
    console.log(`  bmoon: ${JSON.stringify(d.bmoon)}`);
  }
}
if (staleList.length > 0) {
  console.log(`STALE_KNOWN_DIFFS ids=${staleList.join(",")}`);
}

if (crossTargetDiffs > 0 || unclassifiedDiffs > 0 || staleList.length > 0) {
  process.exit(1);
}
