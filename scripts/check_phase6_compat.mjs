#!/usr/bin/env node
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawnSync } from "node:child_process";

const ROOT = process.cwd();
const CLI = path.join(ROOT, "scripts", "bmoon.mjs");
const MATRIX_JSON = path.join(ROOT, "docs", "compatibility", "blood-compat-matrix.json");
const MATRIX_MD = path.join(ROOT, "docs", "compatibility", "blood-compat-matrix.md");

function run(cmd, args, opts = {}) {
  const res = spawnSync(cmd, args, {
    encoding: "utf8",
    maxBuffer: 32 * 1024 * 1024,
    ...opts,
  });
  return {
    status: res.status ?? -1,
    stdout: res.stdout || "",
    stderr: res.stderr || "",
  };
}

function assert(cond, msg) {
  if (!cond) {
    throw new Error(msg);
  }
}

function verifyMatrix() {
  const matrix = JSON.parse(fs.readFileSync(MATRIX_JSON, "utf8"));
  const md = fs.readFileSync(MATRIX_MD, "utf8");
  assert(matrix.schema_version === "1.0.0", `Unexpected schema_version: ${matrix.schema_version}`);
  assert(Array.isArray(matrix.cases), "matrix.cases must be an array");
  assert(
    matrix.cases.length === matrix.fixed_denominator,
    `Fixed denominator mismatch: cases=${matrix.cases.length} fixed_denominator=${matrix.fixed_denominator}`
  );
  assert(matrix.summary.total_cases === matrix.fixed_denominator, "summary.total_cases mismatch");
  assert(matrix.summary.unclassified === 0, "summary.unclassified must be 0");
  assert(Array.isArray(matrix.phase6_fixed_groups) && matrix.phase6_fixed_groups.length >= 3, "Need >= 3 fixed groups");

  let supported = 0;
  let rejected = 0;
  let unsupported = 0;
  const seenIds = new Set();
  for (const c of matrix.cases) {
    assert(c.case_id && !seenIds.has(c.case_id), `Duplicate or empty case_id: ${c.case_id}`);
    seenIds.add(c.case_id);
    assert(md.includes(`\`${c.case_id}\``), `Matrix Markdown missing case_id ${c.case_id}`);
    if (c.status === "SUPPORTED") supported++;
    else if (c.status === "DIAGNOSTIC_REJECTED") rejected++;
    else if (c.status === "UNSUPPORTED") {
      unsupported++;
      assert(typeof c.unsupported_reason === "string" && c.unsupported_reason.length > 0, `Missing unsupported_reason for ${c.case_id}`);
    } else {
      throw new Error(`Unclassified status for ${c.case_id}: ${c.status}`);
    }
  }
  assert(supported === matrix.summary.supported, `supported count mismatch: ${supported} vs ${matrix.summary.supported}`);
  assert(rejected === matrix.summary.diagnostic_rejected, `rejected count mismatch`);
  assert(unsupported === matrix.summary.unsupported, `unsupported count mismatch`);
  console.log(
    `PHASE6_MATRIX status=PASS denominator=${matrix.fixed_denominator} supported=${supported} rejected=${rejected} unsupported=${unsupported} unclassified=0`
  );
  return matrix;
}

function main() {
  verifyMatrix();

  const fixtures = [
    { name: "eval_order", expectedTests: 3 },
    { name: "defer_control", expectedTests: 4 },
    { name: "effects_catch", expectedTests: 2 },
    { name: "adt_generics_num", expectedTests: 2 },
  ];
  const targets = ["native", "js", "wasm", "wasm-gc"];
  const bloodBin = process.env.BLOOD_BIN || "";
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "bmoon-phase6-"));
  let bloodRefExecuted = 0;

  try {
    for (const fx of fixtures) {
      const srcDir = path.join(ROOT, "tests", "fixtures", "phase6", fx.name);
      const outDir = path.join(tmp, fx.name);

      if (bloodBin) {
        const bEnv = {
          ...process.env,
          XDG_CACHE_HOME: path.join(tmp, "blood_cache"),
          HOME: path.join(tmp, "blood_home"),
        };
        const br = run(bloodBin, ["test", "--engine", "vm"], { cwd: srcDir, env: bEnv });
        assert(br.status === 0, `blood ref failed on ${fx.name}:\n${br.stdout}\n${br.stderr}`);
        assert(
          br.stdout.includes(`passed=${fx.expectedTests} failed=0 skipped=0 refused=0`),
          `blood ref unexpected count on ${fx.name}:\n${br.stdout}`
        );
        bloodRefExecuted++;
      }

      const tr = run("node", [CLI, "transpile", srcDir, "--out", outDir, "--module", `phase6/${fx.name}`, "--json"], {
        cwd: ROOT,
      });
      assert(tr.status === 0, `bmoon transpile failed on ${fx.name}:\n${tr.stdout}\n${tr.stderr}`);
      const rep = JSON.parse(tr.stdout);
      assert(rep.status === "ok" && rep.diagnostics.length === 0, `Unexpected diagnostics on ${fx.name}: ${tr.stdout}`);

      const chk = run("moon", ["check"], { cwd: outDir });
      assert(chk.status === 0, `moon check failed on ${fx.name}:\n${chk.stdout}\n${chk.stderr}`);

      for (const t of targets) {
        const mt = run("moon", ["test", fx.name, "--target", t], { cwd: outDir });
        assert(mt.status === 0, `moon test --target ${t} failed on ${fx.name}:\n${mt.stdout}\n${mt.stderr}`);
        assert(
          mt.stdout.includes(`Total tests: ${fx.expectedTests}, passed: ${fx.expectedTests}, failed: 0.`),
          `Unexpected test count on ${fx.name} (${t}):\n${mt.stdout}`
        );
      }
      console.log(
        `PHASE6_FIXTURE name=${fx.name} tests=${fx.expectedTests} targets=4/4 blood_ref=${bloodBin ? "PASS" : "NOT_RUN"}`
      );
    }

    console.log(
      `PHASE6_COMPAT_SUMMARY status=PASS fixtures=${fixtures.length} targets_verified=${fixtures.length * targets.length} blood_ref_verified=${bloodRefExecuted}`
    );
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
}

try {
  main();
} catch (err) {
  console.error(`PHASE6_COMPAT_ERROR: ${err.message}`);
  process.exit(1);
}
