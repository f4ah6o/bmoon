#!/usr/bin/env node
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawnSync } from "node:child_process";

function sha256(content) {
  return crypto.createHash("sha256").update(content).digest("hex");
}

function parseArgs(argv) {
  const opts = {
    catalog: "",
    repoDir: process.cwd(),
    outJson: "",
    id: "",
    runAll: false,
    resume: false,
    verifyOnly: false,
    suite: "main", // "cp01" or "main"
    timeoutSec: 120,
    label: "",
  };
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--catalog") opts.catalog = path.resolve(argv[++i]);
    else if (a === "--repo-dir") opts.repoDir = path.resolve(argv[++i]);
    else if (a === "--out") opts.outJson = path.resolve(argv[++i]);
    else if (a === "--id") opts.id = argv[++i];
    else if (a === "--all") opts.runAll = true;
    else if (a === "--resume") opts.resume = true;
    else if (a === "--verify-only") opts.verifyOnly = true;
    else if (a === "--suite") opts.suite = argv[++i];
    else if (a === "--timeout-sec") opts.timeoutSec = Number(argv[++i]);
    else if (a === "--label") opts.label = argv[++i];
    else throw new Error(`Unknown argument: ${a}`);
  }
  if (!opts.catalog) {
    throw new Error(
      "Usage: mutation_bench.mjs --catalog <json> [--repo-dir <dir>] [--suite main|cp01] [--id <ID> | --all] [--resume] [--verify-only] [--out <path>]"
    );
  }
  return opts;
}

function runCmd(cmd, args, cwd, timeoutMs, extraEnv = {}) {
  const t0 = Date.now();
  const res = spawnSync(cmd, args, {
    cwd,
    encoding: "utf8",
    timeout: timeoutMs,
    maxBuffer: 32 * 1024 * 1024,
    env: { ...process.env, ...extraEnv },
  });
  const elapsedMs = Date.now() - t0;
  const timedOut = Boolean(res.error && res.error.code === "ETIMEDOUT") || res.signal === "SIGTERM";
  return {
    status: res.status ?? -1,
    signal: res.signal || null,
    timedOut,
    elapsedMs,
    stdout: res.stdout || "",
    stderr: res.stderr || "",
    error: res.error ? String(res.error) : null,
  };
}

function countOccurrences(haystack, needle) {
  if (!needle) return 0;
  let count = 0;
  let pos = 0;
  while (true) {
    const idx = haystack.indexOf(needle, pos);
    if (idx === -1) break;
    count++;
    pos = idx + 1;
  }
  return count;
}

function extractFailedTests(output) {
  const failed = [];
  const lines = output.split("\n");
  for (const line of lines) {
    const m = line.match(/test\s+([^\s]+)\s+\("([^"]+)"\)\s+failed/i);
    if (m) failed.push(`${m[1]} (${m[2]})`);
    else if (/FAILED|assertion failed|fail\(/i.test(line) && failed.length < 10) {
      const trimmed = line.trim();
      if (trimmed && !trimmed.startsWith("Total tests:")) failed.push(trimmed.slice(0, 200));
    }
  }
  return [...new Set(failed)].slice(0, 10);
}

function ensureNode18Shim(workDir) {
  const shimPath = path.join(workDir, ".node18_shim.cjs");
  fs.writeFileSync(
    shimPath,
    'if (typeof process.getBuiltinModule !== "function") {\n  process.getBuiltinModule = (id) => require(id);\n}\n',
    "utf8"
  );
  return shimPath;
}

function copyRepoIsolated(srcDir, dstDir) {
  fs.cpSync(srcDir, dstDir, {
    recursive: true,
    filter: (src) => {
      const rel = path.relative(srcDir, src);
      if (!rel) return true;
      const top = rel.split(path.sep)[0];
      if (top === ".git" || top === "_build" || top === "generated" || top === "target") {
        return false;
      }
      return true;
    },
  });
}

function executeSuite(workDir, suite, timeoutMs, shimPath) {
  const nodeEnv = {
    NODE_OPTIONS: `--require ${shimPath}`,
  };
  if (suite === "cp01") {
    const build = runCmd("moon", ["check", "frontend/blood"], workDir, timeoutMs);
    if (build.timedOut) return { status: "timeout", stage: "build", elapsedMs: build.elapsedMs, detail: "moon check timed out" };
    if (build.status !== 0) {
      return {
        status: "build_fail",
        stage: "build",
        elapsedMs: build.elapsedMs,
        detail: (build.stderr + "\n" + build.stdout).slice(-1200),
      };
    }
    const test = runCmd("moon", ["test", "-v", "frontend/blood", "--target", "native"], workDir, timeoutMs);
    if (test.timedOut) return { status: "timeout", stage: "test", elapsedMs: build.elapsedMs + test.elapsedMs, detail: "moon test timed out" };
    const combined = test.stdout + "\n" + test.stderr;
    if (test.status !== 0) {
      return {
        status: "killed",
        stage: "frontend/blood",
        elapsedMs: build.elapsedMs + test.elapsedMs,
        failed_tests: extractFailedTests(combined),
        detail: combined.slice(-1500),
      };
    }
    return {
      status: "survived",
      stage: "frontend/blood",
      elapsedMs: build.elapsedMs + test.elapsedMs,
      failed_tests: [],
      detail: combined.split("\n").filter((l) => l.includes("Total tests:")).slice(-1)[0] || "",
    };
  }

  // suite === "main":
  // 0. Always clean generated/ BEFORE unit check/test so stale generated artifacts never leak across runs
  // 1. Rebuild transpiler & run unit tests (moon test --target native)
  // 2. Re-transpile via tools/codegen_regression
  // 3. Compile-check generated/regress_dep & generated/regress_app
  // 4. Execute generated/regress_app natively (moon test -v generated/regress_app --target native)
  fs.rmSync(path.join(workDir, "generated"), { recursive: true, force: true });
  let totalMs = 0;
  const checkRes = runCmd("moon", ["check", "--target", "native"], workDir, timeoutMs);
  totalMs += checkRes.elapsedMs;
  if (checkRes.timedOut) return { status: "timeout", stage: "transpiler_check", elapsedMs: totalMs, detail: "moon check timed out" };
  if (checkRes.status !== 0) {
    return {
      status: "build_fail",
      stage: "transpiler_check",
      elapsedMs: totalMs,
      detail: (checkRes.stderr + "\n" + checkRes.stdout).slice(-1500),
    };
  }

  const unitRes = runCmd("moon", ["test", "-v", "--target", "native"], workDir, timeoutMs);
  totalMs += unitRes.elapsedMs;
  if (unitRes.timedOut) return { status: "timeout", stage: "unit_test", elapsedMs: totalMs, detail: "unit moon test timed out" };
  if (unitRes.status !== 0) {
    const combined = unitRes.stdout + "\n" + unitRes.stderr;
    return {
      status: "killed",
      stage: "unit_test",
      elapsedMs: totalMs,
      failed_tests: extractFailedTests(combined),
      detail: combined.slice(-1500),
    };
  }

  // Clean generated outputs to guarantee fresh re-transpilation on every mutation
  fs.rmSync(path.join(workDir, "generated"), { recursive: true, force: true });

  const genRes = runCmd("moon", ["run", "tools/codegen_regression", "--target", "js"], workDir, timeoutMs, nodeEnv);
  totalMs += genRes.elapsedMs;
  if (genRes.timedOut) return { status: "timeout", stage: "transpile", elapsedMs: totalMs, detail: "codegen_regression timed out" };
  if (genRes.status !== 0) {
    const combined = genRes.stdout + "\n" + genRes.stderr;
    if (/Error:|Syntax|Type Mismatch/i.test(combined) && !/REGRESS_/.test(combined)) {
      return { status: "build_fail", stage: "transpile", elapsedMs: totalMs, detail: combined.slice(-1500) };
    }
    return { status: "killed", stage: "transpile", elapsedMs: totalMs, failed_tests: ["codegen_regression"], detail: combined.slice(-1500) };
  }

  const depChk = runCmd("moon", ["check", "generated/regress_dep", "--target", "native"], workDir, timeoutMs);
  totalMs += depChk.elapsedMs;
  if (depChk.timedOut) return { status: "timeout", stage: "gen_check_dep", elapsedMs: totalMs, detail: "regress_dep check timed out" };
  if (depChk.status !== 0) {
    return {
      status: "gen_compile_fail",
      stage: "gen_check_dep",
      elapsedMs: totalMs,
      failed_tests: [],
      detail: (depChk.stderr + "\n" + depChk.stdout).slice(-1500),
    };
  }

  const appChk = runCmd("moon", ["check", "generated/regress_app", "--target", "native"], workDir, timeoutMs);
  totalMs += appChk.elapsedMs;
  if (appChk.timedOut) return { status: "timeout", stage: "gen_check_app", elapsedMs: totalMs, detail: "regress_app check timed out" };
  if (appChk.status !== 0) {
    return {
      status: "gen_compile_fail",
      stage: "gen_check_app",
      elapsedMs: totalMs,
      failed_tests: [],
      detail: (appChk.stderr + "\n" + appChk.stdout).slice(-1500),
    };
  }

  const appTest = runCmd("moon", ["test", "-v", "generated/regress_app", "--target", "native"], workDir, timeoutMs);
  totalMs += appTest.elapsedMs;
  if (appTest.timedOut) return { status: "timeout", stage: "gen_test_app", elapsedMs: totalMs, detail: "regress_app test timed out" };
  const combined = appTest.stdout + "\n" + appTest.stderr;
  if (appTest.status !== 0) {
    return {
      status: "killed",
      stage: "gen_test_app",
      elapsedMs: totalMs,
      failed_tests: extractFailedTests(combined),
      detail: combined.slice(-1500),
    };
  }

  return {
    status: "survived",
    stage: "gen_test_app",
    elapsedMs: totalMs,
    failed_tests: [],
    detail: combined.split("\n").filter((l) => l.includes("Total tests:")).slice(-1)[0] || "",
  };
}

function main() {
  const opts = parseArgs(process.argv);
  const catalog = JSON.parse(fs.readFileSync(opts.catalog, "utf8"));
  const mutations = catalog.mutations || [];
  const selected = opts.id
    ? mutations.filter((m) => m.id === opts.id)
    : opts.runAll || opts.verifyOnly
      ? mutations
      : [];

  if (selected.length === 0) {
    throw new Error("No mutations selected. Pass --id <ID>, --all, or --verify-only.");
  }

  // Verify uniqueness on repoDir before anything else
  const uniqueness = [];
  for (const m of selected) {
    const absPath = path.join(opts.repoDir, m.path);
    if (!fs.existsSync(absPath)) {
      throw new Error(`[${m.id}] File not found: ${absPath}`);
    }
    const content = fs.readFileSync(absPath, "utf8");
    const count = countOccurrences(content, m.old_text);
    uniqueness.push({ id: m.id, path: m.path, matches: count, ok: count === 1 });
    if (count !== 1) {
      throw new Error(`[${m.id}] old_text in ${m.path} matched ${count} times (expected 1)`);
    }
  }
  console.log(`UNIQUENESS_CHECK status=PASS count=${uniqueness.length}`);
  if (opts.verifyOnly) {
    return;
  }

  let existingResults = {};
  if (opts.resume && opts.outJson && fs.existsSync(opts.outJson)) {
    const prev = JSON.parse(fs.readFileSync(opts.outJson, "utf8"));
    for (const r of prev.results || []) {
      existingResults[r.id] = r;
    }
    console.log(`RESUME loaded=${Object.keys(existingResults).length} from ${opts.outJson}`);
  }

  const workDir = fs.mkdtempSync(path.join(os.tmpdir(), "bmoon-mut-"));
  let activeBackup = null;
  const restoreActive = () => {
    if (activeBackup) {
      fs.writeFileSync(activeBackup.filePath, activeBackup.origContent, "utf8");
      const restoredSha = sha256(fs.readFileSync(activeBackup.filePath, "utf8"));
      if (restoredSha !== activeBackup.origSha) {
        console.error(`RESTORE_VERIFY_FAIL file=${activeBackup.filePath}`);
      }
      activeBackup = null;
    }
  };
  const cleanupAll = () => {
    try {
      restoreActive();
    } finally {
      fs.rmSync(workDir, { recursive: true, force: true });
    }
  };
  process.on("SIGINT", () => {
    cleanupAll();
    process.exit(130);
  });
  process.on("SIGTERM", () => {
    cleanupAll();
    process.exit(143);
  });

  const tStart = Date.now();
  const timeoutMs = opts.timeoutSec * 1000;
  try {
    copyRepoIsolated(opts.repoDir, workDir);
    const shimPath = ensureNode18Shim(workDir);
    const moonVer = runCmd("moon", ["version"], workDir, 15000).stdout.trim();
    const headSha = runCmd("git", ["rev-parse", "HEAD"], opts.repoDir, 15000).stdout.trim();

    // Baseline unmutated check MUST pass
    const baseline = executeSuite(workDir, opts.suite, timeoutMs, shimPath);
    if (baseline.status !== "survived") {
      throw new Error(`Unmutated baseline FAILED (${baseline.status} @ ${baseline.stage}):\n${baseline.detail}`);
    }
    console.log(`BASELINE_PASS label=${opts.label || opts.suite} sha=${headSha} elapsed_ms=${baseline.elapsedMs}`);

    const results = [];
    for (const m of selected) {
      if (existingResults[m.id]) {
        results.push(existingResults[m.id]);
        console.log(`SKIP_RESUMED id=${m.id} status=${existingResults[m.id].status}`);
        continue;
      }
      const targetPath = path.join(workDir, m.path);
      const origContent = fs.readFileSync(targetPath, "utf8");
      const origSha = sha256(origContent);
      const matches = countOccurrences(origContent, m.old_text);
      if (matches !== 1) {
        throw new Error(`[${m.id}] expected 1 match in isolated copy, got ${matches}`);
      }
      const mutatedContent = origContent.replace(m.old_text, m.new_text);
      activeBackup = { filePath: targetPath, origContent, origSha };
      let outcome;
      let restoreVerified = false;
      try {
        fs.writeFileSync(targetPath, mutatedContent, "utf8");
        outcome = executeSuite(workDir, opts.suite, timeoutMs, shimPath);
      } finally {
        fs.writeFileSync(targetPath, origContent, "utf8");
        fs.rmSync(path.join(workDir, "generated"), { recursive: true, force: true });
        const afterSha = sha256(fs.readFileSync(targetPath, "utf8"));
        restoreVerified = afterSha === origSha;
        activeBackup = null;
        if (!restoreVerified) {
          throw new Error(`[${m.id}] Restore SHA-256 verification failed for ${m.path}`);
        }
      }
      const rec = {
        id: m.id,
        domain: m.domain,
        path: m.path,
        function: m.function,
        status: outcome.status,
        stage: outcome.stage,
        elapsed_ms: outcome.elapsedMs,
        restore_verified: restoreVerified,
        failed_tests: outcome.failed_tests || [],
        detail: outcome.detail || "",
      };
      results.push(rec);
      console.log(
        `MUTATION id=${m.id} domain=${m.domain} status=${rec.status} stage=${rec.stage} ms=${rec.elapsed_ms} restore=${restoreVerified}`
      );
      if (opts.outJson) {
        fs.mkdirSync(path.dirname(opts.outJson), { recursive: true });
        fs.writeFileSync(
          opts.outJson,
          JSON.stringify(
            {
              schema_version: 1,
              label: opts.label || opts.suite,
              suite: opts.suite,
              repo_sha: headSha,
              moon_version: moonVer,
              catalog: path.basename(opts.catalog),
              baseline_pass: true,
              baseline_elapsed_ms: baseline.elapsedMs,
              total_elapsed_ms: Date.now() - tStart,
              results,
            },
            null,
            2
          ) + "\n",
          "utf8"
        );
      }
    }

    // Final restore sanity check: unmutated baseline still passes
    const postCheck = executeSuite(workDir, opts.suite, timeoutMs, shimPath);
    if (postCheck.status !== "survived") {
      throw new Error(`Post-run unmutated verification FAILED: ${postCheck.detail}`);
    }
    console.log(`POST_RESTORE_PASS total_elapsed_ms=${Date.now() - tStart}`);
  } finally {
    cleanupAll();
  }
}

try {
  main();
} catch (err) {
  console.error(`MUTATION_BENCH_ERROR: ${err.message}`);
  process.exit(1);
}
