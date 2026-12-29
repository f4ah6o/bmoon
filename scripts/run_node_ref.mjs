#!/usr/bin/env node
import fs from "node:fs";
import vm from "node:vm";

const corpusPath = process.argv[2] || "tests/differential/corpus.json";
const outPath = process.argv[3] || "/tmp/diff_node.jsonl";
const cases = JSON.parse(fs.readFileSync(corpusPath, "utf8"));

function formatNumber(d) {
  if (Number.isNaN(d)) return "NaN";
  if (d === Infinity) return "Infinity";
  if (d === -Infinity) return "-Infinity";
  if (Object.is(d, -0)) return "-0";
  return String(d);
}

function serializeValue(v, ancestors = new Set(), depth = 16) {
  if (v === undefined) return { type: "undefined" };
  if (v === null) return { type: "null", value: null };
  const t = typeof v;
  if (t === "boolean") return { type: "boolean", value: v };
  if (t === "number") {
    if (Number.isNaN(v) || !Number.isFinite(v) || Object.is(v, -0)) {
      return { type: "number", special: formatNumber(v) };
    }
    return { type: "number", value: v };
  }
  if (t === "string") return { type: "string", value: v };
  if (t === "bigint") return { type: "bigint", value: v.toString(10) };
  if (t === "symbol") return { type: "symbol", value: String(v) };
  if (t === "function") return { type: "function" };
  if (t === "object") {
    if (v instanceof Error || Object.prototype.toString.call(v) === "[object Error]") {
      const name = v.name || "Error";
      const msg = v.message || "";
      return { type: "exception", value: msg ? `${name}: ${msg}` : name };
    }
    if (ancestors.has(v)) return { type: "circular" };
    if (depth <= 0) return { type: "truncated" };
    ancestors.add(v);
    let out;
    if (Array.isArray(v)) {
      const arr = [];
      for (let i = 0; i < v.length; i++) {
        arr.push(serializeValue(v[i], ancestors, depth - 1));
      }
      out = { type: "array", value: arr };
    } else {
      const obj = {};
      for (const k of Object.keys(v)) {
        obj[k] = serializeValue(v[k], ancestors, depth - 1);
      }
      out = { type: "object", value: obj };
    }
    ancestors.delete(v);
    return out;
  }
  return { type: "undefined" };
}

function classifyErrorKind(err) {
  const name = (err && typeof err === "object" && err.name) ? String(err.name) : "Error";
  const known = new Set([
    "SyntaxError",
    "ReferenceError",
    "TypeError",
    "RangeError",
    "EvalError",
    "URIError",
    "AggregateError",
  ]);
  return known.has(name) ? name : "RuntimeError";
}

function formatConsoleArg(v) {
  if (v === undefined) return "undefined";
  if (v === null) return "null";
  const t = typeof v;
  if (t === "boolean") return v ? "true" : "false";
  if (t === "string") return v;
  if (t === "bigint") return `${v.toString(10)}n`;
  if (t === "number") return formatNumber(v);
  try {
    return String(v);
  } catch {
    return "[Object]";
  }
}

async function runOne(c) {
  const consoleEntries = [];
  const pushLog = (level) => (...args) => {
    consoleEntries.push({
      level,
      message: args.map(formatConsoleArg).join(" "),
    });
  };
  const sandbox = {
    console: {
      log: pushLog("Log"),
      info: pushLog("Info"),
      warn: pushLog("Warn"),
      error: pushLog("Error"),
    },
  };
  const ctx = vm.createContext(sandbox);
  try {
    const val = vm.runInContext(c.code, ctx, {
      filename: `${c.id}.js`,
      timeout: 2000,
    });
    for (let i = 0; i < 10; i++) {
      await new Promise((resolve) => setImmediate(resolve));
    }
    return {
      id: c.id,
      category: c.category,
      ok: true,
      result: serializeValue(val),
      console: consoleEntries,
    };
  } catch (err) {
    return {
      id: c.id,
      category: c.category,
      ok: false,
      error: {
        kind: classifyErrorKind(err),
        name: (err && typeof err === "object" && err.name) ? String(err.name) : "Error",
      },
      console: consoleEntries,
    };
  }
}

const lines = [];
for (const c of cases) {
  const rec = await runOne(c);
  lines.push(JSON.stringify(rec));
}
fs.writeFileSync(outPath, lines.join("\n") + "\n", "utf8");
const okCount = lines.filter((l) => JSON.parse(l).ok).length;
const errCount = lines.length - okCount;
console.log(`NODE_REF_SUMMARY node=${process.version} total=${lines.length} ok=${okCount} err=${errCount}`);
