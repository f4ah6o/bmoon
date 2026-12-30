#!/usr/bin/env node
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { pathToFileURL } from "node:url";
import { spawnSync } from "node:child_process";

const HEX40 = /^[0-9a-f]{40}$/;

function sha256File(filePath) {
  return crypto.createHash("sha256").update(fs.readFileSync(filePath)).digest("hex");
}

function collectTreeHashes(rootDir) {
  const entries = {};
  if (!fs.existsSync(rootDir)) {
    throw new Error(`Directory does not exist: ${rootDir}`);
  }
  function walk(dir) {
    const items = fs.readdirSync(dir, { withFileTypes: true }).sort((a, b) =>
      a.name < b.name ? -1 : a.name > b.name ? 1 : 0
    );
    for (const ent of items) {
      const full = path.join(dir, ent.name);
      if (ent.isSymbolicLink()) {
        throw new Error(`Symlink not permitted: ${full}`);
      } else if (ent.isDirectory()) {
        walk(full);
      } else if (ent.isFile()) {
        const rel = path.relative(rootDir, full).split(path.sep).join("/");
        entries[rel] = {
          sha256: sha256File(full),
          bytes: fs.statSync(full).size,
        };
      }
    }
  }
  walk(rootDir);
  return entries;
}

export function compareTrees(dirA, dirB, label) {
  const a = collectTreeHashes(dirA);
  const b = collectTreeHashes(dirB);
  const keysA = Object.keys(a).sort();
  const keysB = Object.keys(b).sort();
  const setA = new Set(keysA);
  const setB = new Set(keysB);

  const missingInB = keysA.filter((k) => !setB.has(k));
  const extraInB = keysB.filter((k) => !setA.has(k));
  const contentDiffs = [];
  for (const k of keysA) {
    if (setB.has(k) && a[k].sha256 !== b[k].sha256) {
      contentDiffs.push({
        file: k,
        shaA: a[k].sha256,
        shaB: b[k].sha256,
        bytesA: a[k].bytes,
        bytesB: b[k].bytes,
      });
    }
  }
  const ok = missingInB.length === 0 && extraInB.length === 0 && contentDiffs.length === 0;
  return {
    label,
    ok,
    filesA: keysA.length,
    filesB: keysB.length,
    missingInB,
    extraInB,
    contentDiffs,
  };
}

export function runComparatorSelfTest() {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "bmoon-compat-selftest-"));
  try {
    const base = path.join(tmp, "base");
    const same = path.join(tmp, "same");
    const mutated = path.join(tmp, "mutated");
    const extra = path.join(tmp, "extra");
    const missing = path.join(tmp, "missing");
    const symlinked = path.join(tmp, "symlinked");

    for (const d of [base, same, mutated, extra, missing, symlinked]) {
      fs.mkdirSync(path.join(d, "sub"), { recursive: true });
      fs.writeFileSync(path.join(d, "a.mbt"), "pub fn f() -> Int { 1 }\n");
      fs.writeFileSync(path.join(d, "sub", "b.mbt"), "pub fn g() -> Int { 2 }\n");
    }

    // 1. Identical trees must PASS
    const rSame = compareTrees(base, same, "self-test-identical");
    if (!rSame.ok || rSame.filesA !== 2) {
      throw new Error(`Self-test failed: identical trees did not pass: ${JSON.stringify(rSame)}`);
    }

    // 2. 1-byte mutation must FAIL
    fs.writeFileSync(path.join(mutated, "sub", "b.mbt"), "pub fn g() -> Int { 3 }\n");
    const rMut = compareTrees(base, mutated, "self-test-mutation");
    if (rMut.ok || rMut.contentDiffs.length !== 1 || rMut.contentDiffs[0].file !== "sub/b.mbt") {
      throw new Error(`Self-test failed: 1-byte mutation was not caught: ${JSON.stringify(rMut)}`);
    }

    // 3. Extra file must FAIL
    fs.writeFileSync(path.join(extra, "extra.mbt"), "// extra\n");
    const rExtra = compareTrees(base, extra, "self-test-extra");
    if (rExtra.ok || rExtra.extraInB.length !== 1 || rExtra.extraInB[0] !== "extra.mbt") {
      throw new Error(`Self-test failed: extra file was not caught: ${JSON.stringify(rExtra)}`);
    }

    // 4. Missing file must FAIL
    fs.unlinkSync(path.join(missing, "a.mbt"));
    const rMissing = compareTrees(base, missing, "self-test-missing");
    if (rMissing.ok || rMissing.missingInB.length !== 1 || rMissing.missingInB[0] !== "a.mbt") {
      throw new Error(`Self-test failed: missing file was not caught: ${JSON.stringify(rMissing)}`);
    }

    // 5. Symlink must throw
    fs.symlinkSync(path.join(symlinked, "a.mbt"), path.join(symlinked, "link.mbt"));
    let symlinkCaught = false;
    try {
      compareTrees(base, symlinked, "self-test-symlink");
    } catch (e) {
      if (String(e.message).includes("Symlink not permitted")) {
        symlinkCaught = true;
      }
    }
    if (!symlinkCaught) {
      throw new Error("Self-test failed: symlink was not rejected");
    }

    return {
      ok: true,
      cases: 5,
      details: ["identical=PASS", "byte_mutation=CAUGHT", "extra_file=CAUGHT", "missing_file=CAUGHT", "symlink=CAUGHT"],
    };
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
}

function runCmd(cmd, args, opts = {}) {
  const res = spawnSync(cmd, args, {
    encoding: "utf8",
    maxBuffer: 64 * 1024 * 1024,
    ...opts,
  });
  return {
    status: res.status ?? -1,
    stdout: res.stdout || "",
    stderr: res.stderr || "",
    error: res.error ? String(res.error) : null,
  };
}

function runCorpusCodegen(bmoonDir, bloodCorpusDir, outDir, lockOptions) {
  fs.mkdirSync(outDir, { recursive: true });
  const env = {
    ...process.env,
    BMOON_CORPUS_DIR: bloodCorpusDir,
    BMOON_CORPUS_STRICT: lockOptions.corpus_strict ? "1" : "0",
    BMOON_PROD_MODE: lockOptions.prod_mode ? "1" : "0",
    BMOON_PKG_PREFIX: lockOptions.pkg_prefix,
    BMOON_RUNTIME_PKG: lockOptions.runtime_pkg,
    BMOON_OUT_DIR: outDir,
    BMOON_EMIT_MODULES: lockOptions.emit_modules,
  };
  const res = runCmd("moon", ["run", "tools/corpus_check", "--target", "js"], {
    cwd: bmoonDir,
    env,
  });
  if (res.status !== 0) {
    throw new Error(
      `corpus_check failed in ${bmoonDir} (rc=${res.status}):\n${res.stdout.slice(-2000)}\n${res.stderr.slice(-2000)}`
    );
  }
  const expectedCount = lockOptions.emit_modules.split(",").filter((s) => s.trim().length > 0).length;
  const auditRe = new RegExp(
    `^PROD_MODE_AUDIT enabled=1 written_modules=${expectedCount} emitted_tests=0 vfs_files=0 prod_violations=0$`,
    "m"
  );
  if (!auditRe.test(res.stdout)) {
    throw new Error(
      `Missing or invalid PROD_MODE_AUDIT line in ${bmoonDir} output:\n${res.stdout.slice(-1500)}`
    );
  }
  const tree = collectTreeHashes(outDir);
  for (const rel of Object.keys(tree)) {
    if (rel.endsWith(".blood") || rel.endsWith("_test.mbt") || rel.includes("vfs")) {
      throw new Error(`Prohibited file in generated output: ${rel}`);
    }
    const content = fs.readFileSync(path.join(outDir, rel), "utf8");
    if (content.includes("f4ah6o/bmoon")) {
      throw new Error(`Leftover f4ah6o/bmoon import in generated output: ${rel}`);
    }
  }
  return { fileCount: Object.keys(tree).length, expectedModules: expectedCount };
}

function parseArgs(argv) {
  const opts = {
    selfTestOnly: false,
    candidateDir: process.cwd(),
    pinnedBmoonDir: "",
    hemeDir: "",
    bloodDir: "",
    outJson: "",
    skipHemeTests: false,
  };
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--self-test") opts.selfTestOnly = true;
    else if (a === "--candidate-dir") opts.candidateDir = path.resolve(argv[++i]);
    else if (a === "--pinned-bmoon-dir") opts.pinnedBmoonDir = path.resolve(argv[++i]);
    else if (a === "--heme-dir") opts.hemeDir = path.resolve(argv[++i]);
    else if (a === "--blood-dir") opts.bloodDir = path.resolve(argv[++i]);
    else if (a === "--out-json") opts.outJson = path.resolve(argv[++i]);
    else if (a === "--skip-heme-tests") opts.skipHemeTests = true;
    else throw new Error(`Unknown argument: ${a}`);
  }
  return opts;
}

function main() {
  const opts = parseArgs(process.argv);

  // Always run comparator negative-control self-test first.
  const selfTest = runComparatorSelfTest();
  console.log(`COMPARATOR_SELF_TEST status=PASS cases=${selfTest.cases} details=${selfTest.details.join(",")}`);
  if (opts.selfTestOnly) {
    return;
  }

  if (!opts.hemeDir || !opts.bloodDir || !opts.pinnedBmoonDir) {
    console.error(
      "Usage: check_heme_compat.mjs [--self-test] --candidate-dir <dir> --pinned-bmoon-dir <dir> --heme-dir <dir> --blood-dir <dir> [--out-json <path>]"
    );
    process.exit(2);
  }

  const lockPath = path.join(opts.hemeDir, "upstream.lock");
  const lock = JSON.parse(fs.readFileSync(lockPath, "utf8"));
  if (!HEX40.test(lock.upstream?.bmoon?.commit || "") || !HEX40.test(lock.upstream?.blood_browser?.commit || "")) {
    throw new Error("Invalid upstream.lock SHA format");
  }
  const corpusRel = lock.upstream.blood_browser.corpus_dir || "pkg/engine/js";
  const bloodCorpusDir = path.join(opts.bloodDir, corpusRel);
  const lockOptions = lock.options;

  const workDir = fs.mkdtempSync(path.join(os.tmpdir(), "bmoon-heme-compat-"));
  const report = {
    schema_version: 1,
    self_test: selfTest,
    pinned_bmoon_commit: lock.upstream.bmoon.commit,
    pinned_blood_commit: lock.upstream.blood_browser.commit,
    options: lockOptions,
    checks: {},
    status: "FAIL",
  };

  try {
    const candA = path.join(workDir, "cand_a");
    const candB = path.join(workDir, "cand_b");
    const pinnedGen = path.join(workDir, "pinned_gen");

    console.log("=== 1. Candidate double-generation determinism ===");
    const cA = runCorpusCodegen(opts.candidateDir, bloodCorpusDir, candA, lockOptions);
    const cB = runCorpusCodegen(opts.candidateDir, bloodCorpusDir, candB, lockOptions);
    const detDiff = compareTrees(candA, candB, "candidate_determinism");
    report.checks.candidate_determinism = detDiff;
    if (!detDiff.ok) {
      throw new Error(`Candidate non-deterministic generation: ${JSON.stringify(detDiff)}`);
    }
    console.log(`DETERMINISM_CHECK status=PASS modules=${cA.expectedModules} files=${cA.fileCount}`);

    console.log("=== 2. Pinned bmoon vs Candidate bmoon (generated/ & runtime/) ===");
    runCorpusCodegen(opts.pinnedBmoonDir, bloodCorpusDir, pinnedGen, lockOptions);
    const genDiff = compareTrees(pinnedGen, candA, "pinned_vs_candidate_generated");
    const rtDiff = compareTrees(
      path.join(opts.pinnedBmoonDir, "runtime"),
      path.join(opts.candidateDir, "runtime"),
      "pinned_vs_candidate_runtime"
    );
    const hemeGenDiff = compareTrees(path.join(opts.hemeDir, "generated"), candA, "heme_vs_candidate_generated");
    const hemeRtDiff = compareTrees(
      path.join(opts.hemeDir, "runtime"),
      path.join(opts.candidateDir, "runtime"),
      "heme_vs_candidate_runtime"
    );
    report.checks.pinned_vs_candidate_generated = genDiff;
    report.checks.pinned_vs_candidate_runtime = rtDiff;
    report.checks.heme_vs_candidate_generated = hemeGenDiff;
    report.checks.heme_vs_candidate_runtime = hemeRtDiff;

    for (const d of [genDiff, rtDiff, hemeGenDiff, hemeRtDiff]) {
      console.log(
        `TREE_COMPARE label=${d.label} status=${d.ok ? "PASS" : "FAIL"} files=${d.filesA}/${d.filesB} diff=${d.contentDiffs.length} missing=${d.missingInB.length} extra=${d.extraInB.length}`
      );
      if (!d.ok) {
        throw new Error(`Tree mismatch for ${d.label}: ${JSON.stringify(d, null, 2)}`);
      }
    }

    console.log("=== 3. Temporary copy heme build & test ===");
    if (!opts.skipHemeTests) {
      const hemeCopy = path.join(workDir, "heme_copy");
      fs.cpSync(opts.hemeDir, hemeCopy, {
        recursive: true,
        filter: (src) => !src.includes(`${path.sep}.git`),
      });
      fs.rmSync(path.join(hemeCopy, "runtime"), { recursive: true, force: true });
      fs.rmSync(path.join(hemeCopy, "generated"), { recursive: true, force: true });
      fs.cpSync(path.join(opts.candidateDir, "runtime"), path.join(hemeCopy, "runtime"), { recursive: true });
      fs.cpSync(candA, path.join(hemeCopy, "generated"), { recursive: true });

      const steps = [
        { name: "heme_runtime_check", cwd: hemeCopy, args: ["check", "runtime", "--deny-warn"] },
        { name: "heme_runtime_test_native", cwd: hemeCopy, args: ["test", "runtime", "--target", "native"] },
        { name: "heme_engine_test_native", cwd: hemeCopy, args: ["test", "-v", "engine", "--target", "native", "--release"] },
        {
          name: "heme_consumer_test_native",
          cwd: path.join(hemeCopy, "examples", "consumer_check"),
          args: ["test", "-v", ".", "--target", "native", "--release"],
        },
      ];
      report.checks.heme_temp_copy = [];
      for (const st of steps) {
        const r = runCmd("moon", st.args, { cwd: st.cwd });
        const summaryLine =
          r.stdout
            .split("\n")
            .filter((l) => l.includes("Total tests:") || l.includes("Finished."))
            .slice(-1)[0] || "";
        report.checks.heme_temp_copy.push({
          name: st.name,
          status: r.status === 0 ? "PASS" : "FAIL",
          exit_code: r.status,
          summary: summaryLine.trim(),
        });
        console.log(`HEME_COPY_STEP name=${st.name} status=${r.status === 0 ? "PASS" : "FAIL"} ${summaryLine.trim()}`);
        if (r.status !== 0) {
          throw new Error(
            `heme temp copy step ${st.name} failed (rc=${r.status}):\n${r.stdout.slice(-2000)}\n${r.stderr.slice(-2000)}`
          );
        }
      }
    }

    report.status = "PASS";
    console.log(
      `HEME_COMPAT_SUMMARY status=PASS generated_files=${genDiff.filesA} runtime_files=${rtDiff.filesA} diffs=0`
    );
  } finally {
    if (opts.outJson) {
      fs.mkdirSync(path.dirname(opts.outJson), { recursive: true });
      fs.writeFileSync(opts.outJson, JSON.stringify(report, null, 2) + "\n");
    }
    fs.rmSync(workDir, { recursive: true, force: true });
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  try {
    main();
  } catch (err) {
    console.error(`HEME_COMPAT_ERROR: ${err.message}`);
    process.exit(1);
  }
}
