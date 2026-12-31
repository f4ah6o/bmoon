#!/usr/bin/env node
/**
 * Isolated end-to-end verifier for unmodified real-world Blood projects.
 *
 * Guarantees:
 * - External repositories are strictly read-only; every input file SHA256 is
 *   verified before AND after transpilation.
 * - Transpiles twice into fresh out-of-checkout directories to prove
 *   byte-identical deterministic output.
 * - Compares official Blood v0.0.28 (`blood test --engine vm`) test execution
 *   against bmoon-generated Pure MoonBit across 4 targets (native, js, wasm, wasm-gc).
 * - Compile-only, 0-test, or unreferenceable projects are NEVER counted as semantic match.
 */

import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawnSync } from "node:child_process";

const REPO_ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname), "..");
const DEFAULT_MANIFEST = path.join(REPO_ROOT, "tests", "real_corpus", "manifest.json");
const ALL_TARGETS = ["native", "js", "wasm", "wasm-gc"];

function sha256File(filePath) {
  const h = crypto.createHash("sha256");
  h.update(fs.readFileSync(filePath));
  return h.digest("hex");
}

function sha256DirTree(dirPath) {
  const entries = [];
  function walk(cur) {
    for (const ent of fs.readdirSync(cur, { withFileTypes: true })) {
      if (ent.name === "_build" || ent.name === ".mooncakes") continue;
      const full = path.join(cur, ent.name);
      const rel = path.relative(dirPath, full).replace(/\\/g, "/");
      if (ent.isDirectory()) {
        entries.push(`D:${rel}`);
        walk(full);
      } else if (ent.isFile()) {
        entries.push(`F:${rel}:${sha256File(full)}`);
      }
    }
  }
  walk(dirPath);
  entries.sort();
  return crypto.createHash("sha256").update(entries.join("\n")).digest("hex");
}

function runCmd(cmd, args, opts = {}) {
  const res = spawnSync(cmd, args, {
    encoding: "utf8",
    timeout: opts.timeoutMs ?? 120_000,
    maxBuffer: 32 * 1024 * 1024,
    cwd: opts.cwd,
    env: opts.env ?? process.env,
  });
  return {
    status: res.status ?? (res.error ? 127 : 124),
    stdout: res.stdout ?? "",
    stderr: res.stderr ?? "",
    timedOut: Boolean(res.error && res.error.code === "ETIMEDOUT"),
    error: res.error ? String(res.error.message || res.error) : null,
  };
}

function parseBloodTestOutput(text) {
  // Format: `... listed=0 picked=3 executed=3 passed=3 failed=0 skipped=0 refused=0`
  const m = text.match(
    /listed=(\d+)\s+picked=(\d+)\s+executed=(\d+)\s+passed=(\d+)\s+failed=(\d+)\s+skipped=(\d+)\s+refused=(\d+)/
  );
  if (!m) return null;
  return {
    listed: Number(m[1]),
    picked: Number(m[2]),
    executed: Number(m[3]),
    passed: Number(m[4]),
    failed: Number(m[5]),
    skipped: Number(m[6]),
    refused: Number(m[7]),
  };
}

function parseMoonTestOutput(text) {
  let executed = 0;
  let passed = 0;
  let failed = 0;
  let matched = 0;
  for (const line of text.split(/\r?\n/)) {
    const m = line.match(/Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)/);
    if (m) {
      matched += 1;
      executed += Number(m[1]);
      passed += Number(m[2]);
      failed += Number(m[3]);
    }
  }
  if (matched === 0) return null;
  return { executed, passed, failed };
}

export function verifyInputHashes(baseDir, expectedFiles) {
  const mismatches = [];
  for (const f of expectedFiles) {
    const full = path.join(baseDir, f.path);
    if (!fs.existsSync(full)) {
      mismatches.push({ path: f.path, reason: "MISSING" });
      continue;
    }
    const actual = sha256File(full);
    if (actual !== f.sha256) {
      mismatches.push({ path: f.path, reason: "SHA256_MISMATCH", expected: f.sha256, actual });
    }
  }
  return { ok: mismatches.length === 0, mismatches };
}

export function evaluateSemanticMatch(refResult, targetResults, inputIntegrityOk, determinismOk, transpileOk = true) {
  if (!inputIntegrityOk) {
    return { status: "FAIL", reason: "INPUT_HASH_MISMATCH", full_4_target_match: false, partial_targets: [] };
  }
  if (!refResult || refResult.status !== "PASS") {
    return { status: "BLOCKED", reason: "REFERENCE_NOT_PASS", full_4_target_match: false, partial_targets: [] };
  }
  if (refResult.executed <= 0 || refResult.passed !== refResult.executed || refResult.failed !== 0) {
    return { status: "FAIL", reason: "ZERO_TESTS_NOT_SEMANTIC_MATCH", full_4_target_match: false, partial_targets: [] };
  }
  const matchedTargets = [];
  for (const [t, r] of Object.entries(targetResults)) {
    if (
      r &&
      r.status === "PASS" &&
      r.executed > 0 &&
      r.executed === refResult.executed &&
      r.passed === refResult.passed &&
      r.failed === 0
    ) {
      matchedTargets.push(t);
    }
  }
  const allTargets = Object.keys(targetResults);
  const full = determinismOk && allTargets.length > 0 && matchedTargets.length === allTargets.length;
  return {
    status: full ? "PASS" : "FAIL",
    reason: full ? "ALL_TARGETS_SEMANTIC_MATCH" : (!transpileOk ? "TRANSPILE_FAILED" : (!determinismOk ? "NONDETERMINISTIC_OUTPUT" : "TARGET_MISMATCH_OR_FAIL")),
    full_4_target_match: full,
    partial_targets: matchedTargets,
  };
}

function ensureRepoCheckout(repoInfo, cacheDir, workRoot) {
  const shortName = repoInfo.repo.split("/")[1];
  if (cacheDir) {
    const candidate = path.join(cacheDir, shortName);
    if (fs.existsSync(path.join(candidate, ".git"))) {
      const rev = runCmd("git", ["-C", candidate, "rev-parse", "HEAD"]);
      if (rev.status === 0 && rev.stdout.trim() === repoInfo.commit_sha) {
        return candidate;
      }
    }
  }
  const dest = path.join(workRoot, "repos", shortName);
  if (fs.existsSync(path.join(dest, ".git"))) {
    const rev = runCmd("git", ["-C", dest, "rev-parse", "HEAD"]);
    if (rev.status === 0 && rev.stdout.trim() === repoInfo.commit_sha) {
      return dest;
    }
    fs.rmSync(dest, { recursive: true, force: true });
  }
  fs.mkdirSync(dest, { recursive: true });
  const init = runCmd("git", ["init", "-q", dest]);
  if (init.status !== 0) throw new Error(`git init failed for ${repoInfo.repo}: ${init.stderr}`);
  const add = runCmd("git", ["-C", dest, "remote", "add", "origin", `${repoInfo.url}.git`]);
  if (add.status !== 0) throw new Error(`git remote add failed: ${add.stderr}`);
  const fetch = runCmd("git", ["-C", dest, "fetch", "-q", "--depth", "1", "origin", repoInfo.commit_sha], { timeoutMs: 120_000 });
  if (fetch.status !== 0) throw new Error(`git fetch ${repoInfo.repo}@${repoInfo.commit_sha} failed: ${fetch.stderr}`);
  const co = runCmd("git", ["-C", dest, "checkout", "-q", "FETCH_HEAD"]);
  if (co.status !== 0) throw new Error(`git checkout failed: ${co.stderr}`);
  const head = runCmd("git", ["-C", dest, "rev-parse", "HEAD"]).stdout.trim();
  if (head !== repoInfo.commit_sha) {
    throw new Error(`SHA mismatch for ${repoInfo.repo}: expected ${repoInfo.commit_sha}, got ${head}`);
  }
  return dest;
}

function runBloodReference(bloodBin, proj, inputPath, workRoot) {
  const isoDir = path.join(workRoot, "ref_iso", proj.id);
  fs.rmSync(isoDir, { recursive: true, force: true });
  fs.mkdirSync(isoDir, { recursive: true });
  if (proj.entry_mode === "single_file") {
    const baseName = path.basename(inputPath);
    fs.copyFileSync(inputPath, path.join(isoDir, baseName));
    if (proj.reference_exec.needs_temp_package_wrapper) {
      const pkgName = proj.id.replace(/[^a-zA-Z0-9_]/g, "_");
      fs.writeFileSync(
        path.join(isoDir, "package.blood"),
        `Package {\n    name: "${pkgName}"\n    src: "."\n    caps: []\n}\n`,
        "utf8"
      );
    }
  } else {
    fs.cpSync(inputPath, isoDir, { recursive: true });
  }
  const cacheHome = path.join(workRoot, "blood_cache");
  fs.mkdirSync(cacheHome, { recursive: true });
  const env = { ...process.env, XDG_CACHE_HOME: cacheHome };
  const res = runCmd(bloodBin, ["test", "--engine", "vm"], { cwd: isoDir, env, timeoutMs: 60_000 });
  const combined = `${res.stdout}\n${res.stderr}`;
  const counts = parseBloodTestOutput(combined);
  const ok =
    res.status === 0 &&
    counts !== null &&
    counts.executed > 0 &&
    counts.passed === counts.executed &&
    counts.failed === 0 &&
    counts.refused === 0;
  return {
    status: ok ? "PASS" : "FAIL",
    exit_code: res.status,
    executed: counts ? counts.executed : 0,
    passed: counts ? counts.passed : 0,
    failed: counts ? counts.failed : 0,
    refused: counts ? counts.refused : 0,
    expected_tests: proj.reference_exec.expected_tests,
    tail: combined.trim().split(/\r?\n/).slice(-5),
  };
}

function runProject(proj, repoDir, bloodBin, targets, workRoot) {
  const inputPath = path.join(repoDir, proj.subpath);
  const hashBaseDir = proj.entry_mode === "single_file" ? path.dirname(inputPath) : inputPath;
  const hashBefore = verifyInputHashes(hashBaseDir, proj.files);

  const refResult = runBloodReference(bloodBin, proj, inputPath, workRoot);

  const out1 = path.join(workRoot, "gen1", proj.id);
  const out2 = path.join(workRoot, "gen2", proj.id);
  fs.rmSync(out1, { recursive: true, force: true });
  fs.rmSync(out2, { recursive: true, force: true });

  const t1 = runCmd(process.execPath, [
    path.join(REPO_ROOT, "scripts", "bmoon.mjs"),
    "transpile",
    inputPath,
    "--out",
    out1,
    "--json",
  ]);
  let t1Json = null;
  try {
    t1Json = JSON.parse(t1.stdout);
  } catch {
    t1Json = null;
  }

  let determinismOk = false;
  let out1Hash = null;
  let out2Hash = null;
  if (t1.status === 0) {
    const t2 = runCmd(process.execPath, [
      path.join(REPO_ROOT, "scripts", "bmoon.mjs"),
      "transpile",
      inputPath,
      "--out",
      out2,
      "--json",
    ]);
    if (t2.status === 0) {
      out1Hash = sha256DirTree(out1);
      out2Hash = sha256DirTree(out2);
      determinismOk = out1Hash === out2Hash;
    }
  }

  const hashAfter = verifyInputHashes(hashBaseDir, proj.files);
  const inputIntegrityOk = hashBefore.ok && hashAfter.ok;

  const targetResults = {};
  for (const target of targets) {
    if (t1.status !== 0) {
      targetResults[target] = {
        status: "NOT_RUN",
        reason: "TRANSPILE_FAILED",
        check_rc: null,
        test_rc: null,
        executed: 0,
        passed: 0,
        failed: 0,
      };
      continue;
    }
    const chk = runCmd("moon", ["check", "--target", target], { cwd: out1, timeoutMs: 120_000 });
    if (chk.status !== 0) {
      const errLines = `${chk.stdout}\n${chk.stderr}`
        .split(/\r?\n/)
        .filter((l) => l.includes("Error:") || l.includes("╰"))
        .slice(0, 8);
      targetResults[target] = {
        status: "FAIL",
        stage: "moon_check",
        check_rc: chk.status,
        test_rc: null,
        executed: 0,
        passed: 0,
        failed: 0,
        errors_sample: errLines,
      };
      continue;
    }
    const genPkgs = fs.readdirSync(out1, { withFileTypes: true })
      .filter((e) => e.isDirectory() && e.name !== "runtime" && e.name !== "_build" && !e.name.startsWith(".") && fs.existsSync(path.join(out1, e.name, "moon.pkg")))
      .map((e) => e.name)
      .sort();
    let totalExec = 0;
    let totalPass = 0;
    let totalFail = 0;
    let testRc = 0;
    let anyNull = false;
    let lastCombined = "";
    for (const pkg of genPkgs) {
      const tst = runCmd("moon", ["test", pkg, "--target", target], { cwd: out1, timeoutMs: 120_000 });
      const combined = `${tst.stdout}\n${tst.stderr}`;
      lastCombined = combined;
      const counts = parseMoonTestOutput(combined);
      if (tst.status !== 0) testRc = tst.status;
      if (counts === null) {
        if (!combined.includes("Total tests: 0")) anyNull = true;
      } else {
        totalExec += counts.executed;
        totalPass += counts.passed;
        totalFail += counts.failed;
      }
    }
    const ok =
      genPkgs.length > 0 &&
      testRc === 0 &&
      !anyNull &&
      totalExec > 0 &&
      totalPass === totalExec &&
      totalFail === 0;
    targetResults[target] = {
      status: ok ? "PASS" : "FAIL",
      stage: ok ? "moon_test" : "moon_test_fail",
      check_rc: 0,
      test_rc: testRc,
      executed: totalExec,
      passed: totalPass,
      failed: totalFail,
      tail: ok ? undefined : lastCombined.trim().split(/\r?\n/).slice(-8),
    };
  }

  const evalRes = evaluateSemanticMatch(refResult, targetResults, inputIntegrityOk, determinismOk, t1.status === 0);
  // Clean per-project scratch directories immediately to keep disk usage bounded
  fs.rmSync(out1, { recursive: true, force: true });
  fs.rmSync(out2, { recursive: true, force: true });
  fs.rmSync(path.join(workRoot, "ref_iso", proj.id), { recursive: true, force: true });
  fs.rmSync(path.join(workRoot, "blood_cache"), { recursive: true, force: true });

  const firstDiag =
    t1Json && Array.isArray(t1Json.diagnostics) && t1Json.diagnostics.length > 0
      ? t1Json.diagnostics.slice(0, 3)
      : [];

  return {
    id: proj.id,
    name: proj.name,
    origin: proj.origin,
    repo: proj.repo,
    commit_sha: proj.commit_sha,
    license: proj.license,
    subpath: proj.subpath,
    multi_file: proj.multi_file,
    has_internal_deps: proj.has_internal_deps,
    input_files: proj.files.length,
    input_hash_before_ok: hashBefore.ok,
    input_hash_after_ok: hashAfter.ok,
    reference_blood: refResult,
    transpile: {
      status: t1.status === 0 ? "PASS" : "FAIL",
      exit_code: t1.status,
      determinism_ok: determinismOk,
      output_sha256: out1Hash,
      diagnostics_count: t1Json && t1Json.diagnostics ? t1Json.diagnostics.length : 0,
      diagnostics_sample: firstDiag,
    },
    targets: targetResults,
    verdict: evalRes,
  };
}

function runSelfTest() {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "bmoon-real-corpus-selftest-"));
  try {
    // 1. Input hash tampering detection
    const f = path.join(tmp, "a.blood");
    fs.writeFileSync(f, "namespace a\n", "utf8");
    const goodHash = sha256File(f);
    const okCheck = verifyInputHashes(tmp, [{ path: "a.blood", sha256: goodHash }]);
    if (!okCheck.ok) throw new Error("self-test failed: valid hash rejected");
    fs.writeFileSync(f, "namespace a\n// tampered\n", "utf8");
    const badCheck = verifyInputHashes(tmp, [{ path: "a.blood", sha256: goodHash }]);
    if (badCheck.ok) throw new Error("self-test failed: tampered hash not caught");

    // 2. Compile-only / 0-test must NOT count as semantic match
    const zeroEval = evaluateSemanticMatch(
      { status: "PASS", executed: 0, passed: 0, failed: 0 },
      { native: { status: "PASS", executed: 0, passed: 0, failed: 0 } },
      true,
      true
    );
    if (zeroEval.full_4_target_match || zeroEval.reason !== "ZERO_TESTS_NOT_SEMANTIC_MATCH") {
      throw new Error(`self-test failed: zero-test case not rejected (${JSON.stringify(zeroEval)})`);
    }

    // 3. Test count mismatch must NOT count as semantic match
    const mismatchEval = evaluateSemanticMatch(
      { status: "PASS", executed: 5, passed: 5, failed: 0 },
      {
        native: { status: "PASS", executed: 4, passed: 4, failed: 0 },
        js: { status: "PASS", executed: 5, passed: 5, failed: 0 },
        wasm: { status: "PASS", executed: 5, passed: 5, failed: 0 },
        "wasm-gc": { status: "PASS", executed: 5, passed: 5, failed: 0 },
      },
      true,
      true
    );
    if (mismatchEval.full_4_target_match || mismatchEval.partial_targets.length !== 3) {
      throw new Error(`self-test failed: test count mismatch not caught (${JSON.stringify(mismatchEval)})`);
    }

    // 4. Nondeterminism must NOT pass
    const nondetEval = evaluateSemanticMatch(
      { status: "PASS", executed: 3, passed: 3, failed: 0 },
      {
        native: { status: "PASS", executed: 3, passed: 3, failed: 0 },
        js: { status: "PASS", executed: 3, passed: 3, failed: 0 },
        wasm: { status: "PASS", executed: 3, passed: 3, failed: 0 },
        "wasm-gc": { status: "PASS", executed: 3, passed: 3, failed: 0 },
      },
      true,
      false
    );
    if (nondetEval.full_4_target_match || nondetEval.reason !== "NONDETERMINISTIC_OUTPUT") {
      throw new Error(`self-test failed: nondeterminism not caught (${JSON.stringify(nondetEval)})`);
    }

    // 5. Manifest structural integrity check
    const manifest = JSON.parse(fs.readFileSync(DEFAULT_MANIFEST, "utf8"));
    if (manifest.fixed_denominator !== manifest.projects.length || manifest.projects.length < 3) {
      throw new Error("self-test failed: manifest fixed_denominator mismatch");
    }
    const repos = new Set(manifest.projects.map((p) => p.repo));
    if (repos.size < 2) {
      throw new Error("self-test failed: manifest requires >= 2 repositories");
    }
    for (const p of manifest.projects) {
      if (!/^[0-9a-f]{40}$/.test(p.commit_sha)) {
        throw new Error(`self-test failed: ${p.id} missing full 40-char commit_sha`);
      }
      if (!p.files || p.files.length === 0) {
        throw new Error(`self-test failed: ${p.id} missing files list`);
      }
      for (const fl of p.files) {
        if (!/^[0-9a-f]{64}$/.test(fl.sha256)) {
          throw new Error(`self-test failed: ${p.id}/${fl.path} missing 64-char sha256`);
        }
      }
    }

    console.log(
      JSON.stringify({
        self_test: "PASS",
        checks: [
          "input_hash_tampering=CAUGHT",
          "zero_test_compile_only=REJECTED",
          "test_count_mismatch=CAUGHT",
          "nondeterminism=CAUGHT",
          `manifest_valid=PASS(projects=${manifest.projects.length},repos=${repos.size})`,
        ],
      })
    );
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
}

function parseArgs(argv) {
  const opts = {
    manifest: DEFAULT_MANIFEST,
    bloodBin: process.env.BMOON_BLOOD_BIN || process.env.BLOOD_BIN || "",
    cacheDir: "",
    outJson: "",
    only: null,
    targets: ALL_TARGETS.slice(),
    selfTest: false,
    requireMinPass: 0,
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--manifest") opts.manifest = path.resolve(argv[++i]);
    else if (a === "--blood-bin") opts.bloodBin = argv[++i];
    else if (a === "--cache-dir") opts.cacheDir = path.resolve(argv[++i]);
    else if (a === "--out-json") opts.outJson = path.resolve(argv[++i]);
    else if (a === "--only") opts.only = new Set(argv[++i].split(",").filter(Boolean));
    else if (a === "--targets") opts.targets = argv[++i].split(",").filter(Boolean);
    else if (a === "--self-test") opts.selfTest = true;
    else if (a === "--require-min-pass") opts.requireMinPass = Number(argv[++i]);
    else throw new Error(`Unknown argument: ${a}`);
  }
  return opts;
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (opts.selfTest) {
    runSelfTest();
    return;
  }
  if (!opts.bloodBin || !fs.existsSync(opts.bloodBin)) {
    const blocked = {
      schema_version: "1.0.0",
      status: "BLOCKED",
      code: "BM5001",
      reason: "Blood v0.0.28 reference compiler binary not found (pass --blood-bin or set BMOON_BLOOD_BIN)",
    };
    console.log(JSON.stringify(blocked, null, 2));
    process.exit(3);
  }

  const manifest = JSON.parse(fs.readFileSync(opts.manifest, "utf8"));
  const bmoonSha = runCmd("git", ["-C", REPO_ROOT, "rev-parse", "HEAD"]).stdout.trim();
  const bloodVer = runCmd(opts.bloodBin, ["--version"]).stdout.trim();
  const moonVer = runCmd("moon", ["version"]).stdout.trim();
  const nodeVer = process.version;

  const workRoot = fs.mkdtempSync(path.join(os.tmpdir(), "bmoon-real-corpus-run-"));
  const repoMap = new Map();
  for (const r of manifest.repositories) {
    repoMap.set(r.repo, r);
  }

  const results = [];
  try {
    const checkedOut = new Map();
    for (const proj of manifest.projects) {
      if (opts.only && !opts.only.has(proj.id)) continue;
      if (!checkedOut.has(proj.repo)) {
        checkedOut.set(proj.repo, ensureRepoCheckout(repoMap.get(proj.repo), opts.cacheDir, workRoot));
      }
      const repoDir = checkedOut.get(proj.repo);
      const r = runProject(proj, repoDir, opts.bloodBin, opts.targets, workRoot);
      results.push(r);
      const tStr = opts.targets
        .map((t) => `${t}=${r.targets[t]?.status ?? "NOT_RUN"}`)
        .join(",");
      console.error(
        `[real-corpus] ${proj.id}: ref=${r.reference_blood.status}(${r.reference_blood.passed}/${r.reference_blood.executed}) transpile=${r.transpile.status} det=${r.transpile.determinism_ok} ${tStr} => ${r.verdict.status}`
      );
    }
  } finally {
    fs.rmSync(workRoot, { recursive: true, force: true });
  }

  const fullMatchCount = results.filter((r) => r.verdict.full_4_target_match).length;
  const partialOnlyCount = results.filter(
    (r) => !r.verdict.full_4_target_match && r.verdict.partial_targets.length > 0
  ).length;
  const refPassCount = results.filter((r) => r.reference_blood.status === "PASS").length;
  const allHashesIntact = results.every((r) => r.input_hash_before_ok && r.input_hash_after_ok);

  const report = {
    schema_version: "1.0.0",
    corpus_version: manifest.corpus_version,
    timestamp_utc: new Date().toISOString(),
    bmoon_commit: bmoonSha,
    toolchain: {
      blood_version: bloodVer,
      blood_bin_sha256: sha256File(opts.bloodBin),
      moon_version: moonVer,
      node_version: nodeVer,
      platform: `${os.platform()}-${os.arch()}`,
    },
    targets: opts.targets,
    summary: {
      fixed_denominator: manifest.fixed_denominator,
      evaluated: results.length,
      reference_blood_pass: refPassCount,
      all_input_hashes_intact: allHashesIntact,
      full_4_target_semantic_match: fullMatchCount,
      partial_target_semantic_match: partialOnlyCount,
      failed_or_unmatched: results.length - fullMatchCount,
    },
    projects: results,
  };

  const jsonText = JSON.stringify(report, null, 2) + "\n";
  if (opts.outJson) {
    fs.mkdirSync(path.dirname(opts.outJson), { recursive: true });
    fs.writeFileSync(opts.outJson, jsonText, "utf8");
  }
  console.log(jsonText);

  if (!allHashesIntact) process.exit(2);
  if (opts.requireMinPass > 0 && fullMatchCount < opts.requireMinPass) process.exit(1);
}

main();
