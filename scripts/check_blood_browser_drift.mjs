#!/usr/bin/env node
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";

const DEFAULT_REPO = "https://github.com/context-dot-dev/blood-browser.git";
const DEFAULT_PINNED = "b19ecb0e0e1c3501ef0f910569a9e6e826faf8fb";
const DEFAULT_TARGET = "f0302b6f00984a7d9acc06bffe0abf56ca9d5ffa";
const EMIT_MODULES =
  "js.regexp.data,js.json,js.num,js.big,js.date,js.regexp,js.parse,js";

const CHECK_PACKAGES = [
  "js_regexp_data",
  "js_json",
  "js_num",
  "js_big",
  "js_date",
  "js_regexp",
  "js_parse",
  "js",
];

const TEST_MATRIX = [
  { pkg: "js_json", args: ["--target", "js"] },
  { pkg: "js_num", args: ["--target", "js"] },
  { pkg: "js_big", args: ["--target", "js"] },
  { pkg: "js_date", args: ["--target", "js"] },
  { pkg: "js_regexp", args: ["--target", "native"] },
  { pkg: "js_parse", args: ["--target", "native"] },
  { pkg: "js", args: ["--target", "native", "--release"] },
];

function parseArgs(argv) {
  const opts = {
    bloodRepo: DEFAULT_REPO,
    pinned: DEFAULT_PINNED,
    target: DEFAULT_TARGET,
    workDir: "/tmp/blood-browser-drift",
    outJson: "/tmp/blood_browser_drift_report.json",
    test262Dir: null,
    test262OutDir: "/tmp/blood-browser-drift-test262",
    allowExternalBlocker: false,
    maxNonExternalJsErrors: 0,
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--blood-repo") opts.bloodRepo = argv[++i];
    else if (a === "--pinned") opts.pinned = argv[++i];
    else if (a === "--target") opts.target = argv[++i];
    else if (a === "--work-dir") opts.workDir = argv[++i];
    else if (a === "--out-json") opts.outJson = argv[++i];
    else if (a === "--test262-dir") opts.test262Dir = argv[++i];
    else if (a === "--test262-out-dir") opts.test262OutDir = argv[++i];
    else if (a === "--allow-external-blocker") opts.allowExternalBlocker = true;
    else if (a === "--max-non-external-js-errors") {
      const n = Number(argv[++i]);
      if (!Number.isInteger(n) || n < 0) {
        console.error(
          `Invalid --max-non-external-js-errors value (expected non-negative integer): ${argv[i]}`,
        );
        process.exit(64);
      }
      opts.maxNonExternalJsErrors = n;
    } else {
      console.error(`Unknown argument: ${a}`);
      process.exit(64);
    }
  }
  return opts;
}

function run(cmd, args, { cwd = process.cwd(), env = process.env, timeoutMs = 600_000 } = {}) {
  const res = spawnSync(cmd, args, {
    cwd,
    env,
    encoding: "utf8",
    maxBuffer: 64 * 1024 * 1024,
    timeout: timeoutMs,
  });
  return {
    status: res.status ?? (res.error ? 127 : 1),
    signal: res.signal ?? null,
    stdout: res.stdout ?? "",
    stderr: res.stderr ?? "",
    error: res.error ? String(res.error) : null,
  };
}

function extractErrors(text, maxLines = 120) {
  const lines = text.split("\n");
  const out = [];
  let inErr = false;
  for (const line of lines) {
    if (/^Error:/.test(line)) inErr = true;
    else if (/^Warning:/.test(line)) inErr = false;
    if (inErr) {
      out.push(line);
      if (out.length >= maxLines) break;
    }
  }
  return out;
}

function extractErrorBlocks(text) {
  const lines = text.split("\n");
  const blocks = [];
  let cur = null;
  for (const line of lines) {
    if (/^Error:/.test(line)) {
      if (cur) blocks.push(cur.join("\n"));
      cur = [line];
    } else if (/^Warning:/.test(line)) {
      if (cur) {
        blocks.push(cur.join("\n"));
        cur = null;
      }
    } else if (cur) {
      cur.push(line);
      if (/^─+╯$/.test(line.trim())) {
        blocks.push(cur.join("\n"));
        cur = null;
      }
    }
  }
  if (cur) blocks.push(cur.join("\n"));
  return blocks;
}

function isExternalBlockerBlock(block) {
  return (
    /The value identifier jsjit is unbound/.test(block) ||
    (/Parse error/.test(block) && /\bjsjit\./.test(block)) ||
    /WebHost[^\n]*has no field jit/.test(block) ||
    /The value identifier web is unbound/.test(block)
  );
}

function detectExternalNonJsBlockers(pkg, text) {
  if (pkg !== "js") return [];
  const blockers = [];
  if (/The value identifier jsjit is unbound/.test(text)) {
    blockers.push({
      kind: "external_package",
      symbol: "jsjit",
      upstream_package: "pkg/engine/jsjit",
      reason: "pkg/engine/js references native JIT package jsjit outside pkg/engine/js",
    });
  }
  if (/WebHost[^\n]*has no field jit/.test(text)) {
    blockers.push({
      kind: "external_host_field",
      symbol: "WebHost.jit",
      upstream_package: "pkg/engine/web",
      reason: "pkg/engine/js accesses WebHost.jit not present in pinned runtime WebHost",
    });
  }
  if (/The value identifier web is unbound/.test(text)) {
    blockers.push({
      kind: "external_package",
      symbol: "web",
      upstream_package: "pkg/engine/web",
      reason: "pkg/engine/js calls external DOM host fast-path hooks in pkg/engine/web",
    });
  }
  return blockers;
}

function findExecutable(dir, names) {
  if (!fs.existsSync(dir)) return null;
  const stack = [dir];
  while (stack.length > 0) {
    const cur = stack.pop();
    for (const ent of fs.readdirSync(cur, { withFileTypes: true })) {
      const full = path.join(cur, ent.name);
      if (ent.isDirectory()) {
        stack.push(full);
      } else if (ent.isFile() && names.includes(ent.name)) {
        try {
          fs.accessSync(full, fs.constants.X_OK);
          return full;
        } catch {
          // ignore non-executable
        }
      }
    }
  }
  return null;
}

function parseTestTotals(text) {
  let executed = 0;
  let passed = 0;
  let failed = 0;
  const re = /^Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)/gm;
  let m;
  while ((m = re.exec(text)) !== null) {
    executed += Number(m[1]);
    passed += Number(m[2]);
    failed += Number(m[3]);
  }
  return { executed, passed, failed };
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  const repoRoot = process.cwd();
  const report = {
    schema_version: 1,
    blood_repo: opts.bloodRepo,
    pinned_commit: opts.pinned,
    target_commit: opts.target,
    git_drift: null,
    stage1_4a: null,
    external_blockers: [],
    warning_ratchet: null,
    test262_ratchet: null,
    pin_promotion_eligible: false,
    status: "FAIL",
  };

  // 1. Fetch pinned & target commits and compute drift
  fs.rmSync(opts.workDir, { recursive: true, force: true });
  fs.mkdirSync(opts.workDir, { recursive: true });
  for (const args of [
    ["init", "-q", opts.workDir],
    ["-C", opts.workDir, "remote", "add", "origin", opts.bloodRepo],
    ["-C", opts.workDir, "fetch", "-q", "--depth", "1", "origin", opts.pinned],
    ["-C", opts.workDir, "fetch", "-q", "--depth", "1", "origin", opts.target],
    ["-C", opts.workDir, "checkout", "-q", opts.target],
  ]) {
    const r = run("git", args);
    if (r.status !== 0) {
      console.error(`git ${args.join(" ")} failed:\n${r.stderr}`);
      fs.writeFileSync(opts.outJson, JSON.stringify(report, null, 2));
      process.exit(1);
    }
  }

  const targetMeta = run("git", [
    "-C",
    opts.workDir,
    "log",
    "-1",
    "--format=%H %ci %s",
    opts.target,
  ]).stdout.trim();
  const jsNameStatus = run("git", [
    "-C",
    opts.workDir,
    "diff",
    "--name-status",
    opts.pinned,
    opts.target,
    "--",
    "pkg/engine/js",
  ]).stdout.trim();
  const jsDiffStat = run("git", [
    "-C",
    opts.workDir,
    "diff",
    "--stat",
    opts.pinned,
    opts.target,
    "--",
    "pkg/engine/js",
  ]).stdout.trim();
  const allNameStatus = run("git", [
    "-C",
    opts.workDir,
    "diff",
    "--name-status",
    opts.pinned,
    opts.target,
  ]).stdout.trim();
  const jsFiles = jsNameStatus ? jsNameStatus.split("\n") : [];
  const allFiles = allNameStatus ? allNameStatus.split("\n") : [];
  const nonJsCount = allFiles.length - jsFiles.length;

  report.git_drift = {
    target_meta: targetMeta,
    js_changed_files_count: jsFiles.length,
    non_js_changed_files_count: nonJsCount,
    js_changed_files: jsFiles,
    js_diff_stat: jsDiffStat,
  };
  console.log(`BLOOD_BROWSER_DRIFT target=${targetMeta}`);
  console.log(
    `BLOOD_BROWSER_DRIFT_SUMMARY js_files=${jsFiles.length} non_js_files=${nonJsCount}`,
  );
  if (jsNameStatus) {
    console.log("=== pkg/engine/js changed files ===");
    console.log(jsNameStatus);
  }
  if (jsDiffStat) {
    console.log("=== pkg/engine/js diff stat ===");
    console.log(jsDiffStat);
  }

  // 2. Stage 1+2+3A + Stage 4A (all 8 JS packages check & test, 0 skipped)
  fs.rmSync(path.join(repoRoot, "generated"), { recursive: true, force: true });
  const corpusEnv = {
    ...process.env,
    BMOON_CORPUS_DIR: path.join(opts.workDir, "pkg/engine/js"),
    BMOON_VFS_ROOT: opts.workDir,
    BMOON_CORPUS_STRICT: "1",
    BMOON_MAX_SKIPPED_TESTS: "0",
    BMOON_OUT_DIR: "generated",
    BMOON_EMIT_MODULES: EMIT_MODULES,
  };
  const corpusRes = run("moon", ["run", "tools/corpus_check", "--target", "js"], {
    cwd: repoRoot,
    env: corpusEnv,
  });
  const corpusOut = `${corpusRes.stdout}\n${corpusRes.stderr}`;
  const summaryLines = corpusOut
    .split("\n")
    .filter((l) =>
      /^(CORPUS_SUMMARY|LOWER_SUMMARY|SKIPPED_TEST|TEST_AUDIT|CODEGEN_SUMMARY)/.test(
        l,
      ),
    );
  console.log("=== Stage 1+2+3A corpus_check summary ===");
  for (const l of summaryLines) console.log(l);
  if (corpusRes.status !== 0) {
    console.error("=== corpus_check FAILED ===");
    console.error(corpusOut.slice(-8000));
  }

  const emittedMatch = corpusOut.match(/^TEST_AUDIT .*emitted=(\d+)/m);
  const skippedMatch = corpusOut.match(/^TEST_AUDIT .*skipped=(\d+)/m);
  const emitted = emittedMatch ? Number(emittedMatch[1]) : 0;
  const skipped = skippedMatch ? Number(skippedMatch[1]) : -1;

  const pkgChecks = [];
  const externalBlockers = [];
  let nonExternalJsErrors = [];
  let externalBlockerErrorCount = 0;
  let checksOk = corpusRes.status === 0;
  if (corpusRes.status === 0) {
    for (const pkg of CHECK_PACKAGES) {
      const r = run("moon", ["check", `generated/${pkg}`], { cwd: repoRoot });
      const combined = `${r.stdout}\n${r.stderr}`;
      const ok = r.status === 0;
      let errSample = [];
      let totalErrBlocks = 0;
      let nonExtCount = 0;
      if (!ok) {
        checksOk = false;
        console.error(`=== moon check generated/${pkg} FAILED ===`);
        const errs = extractErrors(combined, 120);
        errSample = errs.slice(0, 40);
        console.error(errs.length > 0 ? errs.join("\n") : combined.slice(-6000));
        const blocks = extractErrorBlocks(combined);
        totalErrBlocks = blocks.length;
        if (pkg === "js") {
          externalBlockers.push(...detectExternalNonJsBlockers(pkg, combined));
          for (const b of blocks) {
            if (isExternalBlockerBlock(b)) {
              externalBlockerErrorCount += 1;
            } else {
              nonExternalJsErrors.push(b);
            }
          }
          nonExtCount = nonExternalJsErrors.length;
        } else {
          nonExtCount = totalErrBlocks;
        }
      }
      pkgChecks.push({
        pkg,
        ok,
        status: r.status,
        ...(totalErrBlocks > 0
          ? {
              total_error_blocks: totalErrBlocks,
              external_blocker_error_blocks:
                pkg === "js" ? externalBlockerErrorCount : 0,
              non_external_error_blocks: nonExtCount,
            }
          : {}),
        ...(errSample.length > 0 ? { error_lines: errSample } : {}),
      });
    }
  }

  const checkOkByPkg = new Map(pkgChecks.map((p) => [p.pkg, p.ok]));
  const pkgTests = [];
  let testsOk = checksOk;
  let totalExecuted = 0;
  let totalPassed = 0;
  let totalFailed = 0;
  if (corpusRes.status === 0) {
    for (const t of TEST_MATRIX) {
      if (!checkOkByPkg.get(t.pkg)) {
        pkgTests.push({
          pkg: t.pkg,
          args: t.args,
          ok: false,
          skipped: true,
          executed: 0,
          passed: 0,
          failed: 0,
        });
        testsOk = false;
        continue;
      }
      const r = run("moon", ["test", "-v", `generated/${t.pkg}`, ...t.args], {
        cwd: repoRoot,
        timeoutMs: 300_000,
      });
      const combined = `${r.stdout}\n${r.stderr}`;
      const totals = parseTestTotals(combined);
      totalExecuted += totals.executed;
      totalPassed += totals.passed;
      totalFailed += totals.failed;
      const ok = r.status === 0 && totals.failed === 0;
      if (!ok) {
        testsOk = false;
        console.error(
          `=== moon test generated/${t.pkg} (${t.args.join(" ")}) FAILED ===`,
        );
        console.error(combined.slice(-6000));
      }
      pkgTests.push({
        pkg: t.pkg,
        args: t.args,
        ok,
        status: r.status,
        ...totals,
      });
    }
  }

  const nonJsChecksOk =
    pkgChecks.length === CHECK_PACKAGES.length &&
    pkgChecks.filter((p) => p.pkg !== "js").every((p) => p.ok);
  const nonJsTestsOk =
    pkgTests.length === TEST_MATRIX.length &&
    pkgTests.filter((t) => t.pkg !== "js").every((t) => t.ok);
  report.external_blockers = externalBlockers;

  const auditOk =
    testsOk &&
    skipped === 0 &&
    emitted > 0 &&
    totalFailed === 0 &&
    totalExecuted === emitted &&
    totalPassed === emitted;

  report.stage1_4a = {
    corpus_check_ok: corpusRes.status === 0,
    summary_lines: summaryLines,
    emitted,
    skipped,
    executed: totalExecuted,
    passed: totalPassed,
    failed: totalFailed,
    checks_ok: checksOk,
    tests_ok: testsOk,
    audit_ok: auditOk,
    pkg_checks: pkgChecks,
    pkg_tests: pkgTests,
  };
  console.log(
    `DRIFT_STAGE1_4A status=${auditOk ? "PASS" : "FAIL"} emitted=${emitted} skipped=${skipped} executed=${totalExecuted} passed=${totalPassed} failed=${totalFailed}`,
  );

  // 3. Production mode + Warning Ratchet
  let warnOk = false;
  let cliBin = null;
  if (checksOk) {
    const prodGenDir = path.join(repoRoot, "packages/bmoon_js/generated");
    fs.rmSync(prodGenDir, { recursive: true, force: true });
    const prodEnv = {
      ...process.env,
      BMOON_CORPUS_DIR: path.join(opts.workDir, "pkg/engine/js"),
      BMOON_CORPUS_STRICT: "1",
      BMOON_PROD_MODE: "1",
      BMOON_OUT_DIR: "packages/bmoon_js/generated",
      BMOON_PKG_PREFIX: "f4ah6o/bmoon_js/generated",
      BMOON_EMIT_MODULES: EMIT_MODULES,
    };
    const prodRes = run("moon", ["run", "tools/corpus_check", "--target", "js"], {
      cwd: repoRoot,
      env: prodEnv,
    });
    const bmoonJsDir = path.join(repoRoot, "packages/bmoon_js");
    const warnCheck = run("moon", ["check", "generated/js", "--target", "native"], {
      cwd: bmoonJsDir,
    });
    const warnLogPath = "/tmp/drift_warn_gen.log";
    fs.writeFileSync(warnLogPath, `${warnCheck.stdout}\n${warnCheck.stderr}`);
    const ratchetRes = run(
      "node",
      [
        "scripts/check_warning_ratchet.mjs",
        warnLogPath,
        "tests/differential/warning_baseline.json",
        "drift-generated/js",
      ],
      { cwd: repoRoot },
    );
    console.log(ratchetRes.stdout.trim());
    if (ratchetRes.stderr.trim()) console.error(ratchetRes.stderr.trim());
    warnOk = prodRes.status === 0 && warnCheck.status === 0 && ratchetRes.status === 0;
    report.warning_ratchet = {
      ok: warnOk,
      prod_gen_status: prodRes.status,
      moon_check_status: warnCheck.status,
      ratchet_status: ratchetRes.status,
      stdout: ratchetRes.stdout.trim(),
      stderr: ratchetRes.stderr.trim(),
    };

    // Build native CLI for optional test262 check
    if (opts.test262Dir && prodRes.status === 0 && warnCheck.status === 0) {
      const cliBuild = run(
        "moon",
        ["build", "cmd/bmoon_js", "--target", "native", "--release"],
        { cwd: bmoonJsDir },
      );
      if (cliBuild.status === 0) {
        cliBin = findExecutable(
          path.join(bmoonJsDir, "_build/native/release/build"),
          ["bmoon_js.exe", "bmoon_js"],
        );
      } else {
        console.error("=== CLI build FAILED ===");
        console.error(`${cliBuild.stdout}\n${cliBuild.stderr}`.slice(-4000));
      }
    }
  } else {
    report.warning_ratchet = { ok: false, skipped: true };
  }

  // 4. Optional Test262 ratchet check (pin promotion strictly requires test262 PASS)
  let test262Ok = false;
  if (opts.test262Dir) {
    test262Ok = false;
    if (cliBin) {
      fs.mkdirSync(opts.test262OutDir, { recursive: true });
      const summaryPath = path.join(opts.test262OutDir, "summary.json");
      const jsonlPath = path.join(opts.test262OutDir, "results.jsonl");
      const reverifyPath = path.join(opts.test262OutDir, "timeout_reverify.json");

      const runT262 = run(
        "node",
        [
          "scripts/run_test262.mjs",
          "--config",
          "docs/test262/config.json",
          "--test262-dir",
          opts.test262Dir,
          "--cli-bin",
          cliBin,
          "--retry-timeouts-serial",
          "--out",
          summaryPath,
          "--jsonl",
          jsonlPath,
        ],
        { cwd: repoRoot, timeoutMs: 1_500_000 },
      );
      console.log(runT262.stdout.trim().split("\n").slice(-20).join("\n"));
      if (runT262.stderr.trim()) {
        console.error(runT262.stderr.trim().split("\n").slice(-20).join("\n"));
      }

      if (fs.existsSync(jsonlPath)) {
        const rev = run(
          "node",
          [
            "scripts/reverify_test262_timeouts.mjs",
            "--config",
            "docs/test262/config.json",
            "--test262-dir",
            opts.test262Dir,
            "--cli-bin",
            cliBin,
            "--summary",
            summaryPath,
            "--jsonl",
            jsonlPath,
            "--out",
            reverifyPath,
          ],
          { cwd: repoRoot, timeoutMs: 300_000 },
        );
        console.log(rev.stdout.trim());
      }

      if (fs.existsSync(summaryPath)) {
        const t262Ratchet = run(
          "node",
          [
            "scripts/check_test262_ratchet.mjs",
            summaryPath,
            "docs/test262/baseline.json",
          ],
          { cwd: repoRoot },
        );
        console.log(t262Ratchet.stdout.trim());
        if (t262Ratchet.stderr.trim()) console.error(t262Ratchet.stderr.trim());
        const summary = JSON.parse(fs.readFileSync(summaryPath, "utf8"));
        test262Ok = runT262.status === 0 && t262Ratchet.status === 0;
        report.test262_ratchet = {
          ok: test262Ok,
          totals: summary.totals,
          by_cause: summary.by_cause,
          stdout: t262Ratchet.stdout.trim(),
          stderr: t262Ratchet.stderr.trim(),
        };
      }
    } else {
      report.test262_ratchet = { ok: false, error: "bmoon_js CLI binary unavailable" };
    }
  } else {
    report.test262_ratchet = { skipped: true };
  }

  const isExternallyBlocked =
    corpusRes.status === 0 &&
    skipped === 0 &&
    nonJsChecksOk &&
    nonJsTestsOk &&
    !checksOk &&
    externalBlockers.length > 0 &&
    externalBlockerErrorCount > 0 &&
    nonExternalJsErrors.length <= opts.maxNonExternalJsErrors;

  report.non_external_js_errors_count = nonExternalJsErrors.length;
  report.max_non_external_js_errors = opts.maxNonExternalJsErrors;
  report.pin_promotion_eligible = Boolean(auditOk && warnOk && test262Ok);
  report.status = report.pin_promotion_eligible
    ? "PASS"
    : isExternallyBlocked
      ? "BLOCKED"
      : "FAIL";
  fs.writeFileSync(opts.outJson, JSON.stringify(report, null, 2));
  console.log(
    `BLOOD_BROWSER_DRIFT_RESULT status=${report.status} pin_promotion_eligible=${report.pin_promotion_eligible} external_blockers=${externalBlockers.length} external_err_blocks=${externalBlockerErrorCount} non_external_js_errors=${nonExternalJsErrors.length}/${opts.maxNonExternalJsErrors}`,
  );
  if (report.status === "PASS") {
    process.exit(0);
  }
  if (report.status === "BLOCKED" && opts.allowExternalBlocker) {
    console.log(
      `BLOOD_BROWSER_DRIFT_BLOCKED_ACCEPTED pin=${opts.pinned} target=${opts.target} blockers=${externalBlockers.map((b) => b.symbol).join(",")}`,
    );
    process.exit(0);
  }
  process.exit(1);
}

main();
