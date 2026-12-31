#!/usr/bin/env node
/**
 * Reproducible ABBA Benchmark Harness for PR #51 and PR #52 (+ main & post-PR2).
 *
 * Part A (#51: 6a18f7ec vs parent e639f961, plus main f3ed5354 vs current HEAD/working tree):
 *   - Workloads: single_file, many_files, dep_dag at 10,000 and 100,000 lines
 *   - Same generated corpus (seed 20261231), same machine, fixed MoonBit/Node toolchain
 *   - Warmup (2) + ABBA order (20 samples per commit = 10 ABBA blocks)
 *   - Metrics: median ms, IQR/min/max/stddev, lines/sec, peak RSS (MiB), 10x scaling ratio,
 *     speedup ratio, and output SHA256 equivalence.
 *
 * Part B (#52: 07b394c5 vs parent 6a18f7ec, plus main f3ed5354 vs current working tree):
 *   - Workloads: bench/perf/blood_vs_bmoon/blood/workloads.blood (6 workloads:
 *     int_bitmix, array_stencil, branch_dispatch, adt_pattern, alloc_churn, ascii_scan)
 *   - Build-separated native --release execution (compile once, measure binary execution only)
 *   - Warmup (2) + ABBA order (20 samples per commit = 10 ABBA blocks)
 *   - Metrics: optimization trigger / codegen diff stats, median exec ms, IQR/min/max,
 *     speedup ratio, binary size (bytes), and exact semantic answer match.
 */

import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { generateCorpus } from "../bench/perf/gen_corpus.mjs";
import { captureEnvironment, computeStats, runTimedCommand } from "./perf_lib.mjs";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const REPO_ROOT = path.resolve(__dirname, "..");

const BVB_WORKLOADS = [
  { id: 0, name: "int_bitmix", fn: "run_int_bitmix", p1: 400000n, p2: 0n },
  { id: 1, name: "array_stencil", fn: "run_array_stencil", p1: 1024n, p2: 20n },
  { id: 2, name: "branch_dispatch", fn: "run_branch_dispatch", p1: 300000n, p2: 0n },
  { id: 3, name: "adt_pattern", fn: "run_adt_pattern", p1: 200000n, p2: 0n },
  { id: 4, name: "alloc_churn", fn: "run_alloc_churn", p1: 512n, p2: 80n },
  { id: 5, name: "ascii_scan", fn: "run_ascii_scan", p1: 256000n, p2: 0n },
];

function runAbba(blocks, warmup, fnA, fnB) {
  for (let w = 0; w < warmup; w++) {
    fnA();
    fnB();
  }
  const samplesA = [];
  const samplesB = [];
  const order = [];
  for (let b = 0; b < blocks; b++) {
    for (const side of ["A", "B", "B", "A"]) {
      order.push(side);
      if (side === "A") samplesA.push(fnA());
      else samplesB.push(fnB());
    }
  }
  return { order, samplesA, samplesB };
}

function summarizeMs(samples) {
  const vals = samples.map((s) => s.elapsed_ms);
  const st = computeStats(vals);
  const rssVals = samples.map((s) => s.peak_rss_mib).filter((x) => typeof x === "number");
  const rssMedian = rssVals.length > 0 ? computeStats(rssVals).median : null;
  return {
    n: vals.length,
    median_ms: Number(st.median.toFixed(3)),
    mean_ms: Number(st.mean.toFixed(3)),
    iqr_ms: Number((st.iqr ?? (st.p75 - st.p25) ?? 0).toFixed(3)),
    min_ms: Number(st.min.toFixed(3)),
    max_ms: Number(st.max.toFixed(3)),
    stddev_ms: Number(st.stddev.toFixed(3)),
    peak_rss_mib_median: rssMedian !== null ? Number(rssMedian.toFixed(2)) : null,
    raw_ms: vals.map((v) => Number(v.toFixed(3))),
  };
}

function addWorktree(workRoot, name, ref) {
  const dir = path.join(workRoot, `wt_${name}`);
  const r = spawnSync("git", ["worktree", "add", "--detach", dir, ref], {
    cwd: REPO_ROOT,
    encoding: "utf8",
  });
  if (r.status !== 0) {
    throw new Error(`git worktree add ${ref} failed: ${r.stderr}`);
  }
  return dir;
}

function removeWorktree(dir) {
  spawnSync("git", ["worktree", "remove", "--force", dir], { cwd: REPO_ROOT, encoding: "utf8" });
  fs.rmSync(dir, { recursive: true, force: true });
}

function buildPipeBench(repoDir) {
  const r = runTimedCommand("moon", ["build", "bench/perf/pipeline_bench", "--target", "js", "--release"], {
    cwd: repoDir,
  });
  if (r.exit_code !== 0) {
    throw new Error(`moon build pipeline_bench failed in ${repoDir}:\n${r.stderr.slice(-600)}`);
  }
  const base = path.join(repoDir, "_build", "js", "release", "build", "bench", "perf", "pipeline_bench");
  const js = fs.readdirSync(base).find((e) => e.endsWith(".js"));
  if (!js) throw new Error(`pipeline_bench js not found in ${base}`);
  return path.join(base, js);
}

function runPipeOnce(pipeJs, repoDir, srcDir) {
  const env = {
    ...process.env,
    BMOON_PERF_INPUT: srcDir,
    BMOON_PERF_MODE: "normal",
    BMOON_PERF_COMPAT: "generic",
    BMOON_PERF_WARMUP: "0",
    BMOON_PERF_ITERS: "1",
  };
  const r = runTimedCommand(process.execPath, [pipeJs], { cwd: repoDir, env });
  if (r.exit_code !== 0) {
    throw new Error(`pipeline_bench failed (${pipeJs}): ${r.stderr.slice(-500)}`);
  }
  const parsed = JSON.parse(r.stdout.trim().split("\n").pop());
  return {
    elapsed_ms: parsed.samples_ms[0],
    peak_rss_mib: r.peak_rss_mib ?? parsed.peak_rss_mib ?? null,
    input_lines: parsed.input_lines,
    output_sha256: parsed.output_sha256,
    output_bytes: parsed.output_bytes,
    errors: parsed.errors,
  };
}

function runPart51(labelA, dirA, labelB, dirB, fixtures, blocks, warmup, blocks100k = blocks) {
  process.stderr.write(`[perf#51] Building pipeline_bench for ${labelA} vs ${labelB}...\n`);
  const jsA = buildPipeBench(dirA);
  const jsB = buildPipeBench(dirB);
  const results = {};

  for (const fx of fixtures) {
    const bCount = fx.lines >= 100000 ? blocks100k : blocks;
    process.stderr.write(`[perf#51] ABBA (${bCount * 2} samples/side): ${fx.key} (${fx.lines} lines)...\n`);
    const abba = runAbba(
      bCount,
      warmup,
      () => runPipeOnce(jsA, dirA, fx.dir),
      () => runPipeOnce(jsB, dirB, fx.dir)
    );
    const stA = summarizeMs(abba.samplesA);
    const stB = summarizeMs(abba.samplesB);
    const lines = abba.samplesA[0].input_lines;
    const hashA = abba.samplesA[0].output_sha256;
    const hashB = abba.samplesB[0].output_sha256;
    results[fx.key] = {
      shape: fx.shape,
      target_lines: fx.lines,
      actual_lines: lines,
      output_sha256_A: hashA,
      output_sha256_B: hashB,
      output_hash_match: hashA === hashB,
      [labelA]: {
        ...stA,
        lines_per_sec: Math.round((lines * 1000) / stA.median_ms),
      },
      [labelB]: {
        ...stB,
        lines_per_sec: Math.round((lines * 1000) / stB.median_ms),
      },
      speedup_B_over_A: Number((stA.median_ms / stB.median_ms).toFixed(3)),
    };
  }

  // Compute 10x scaling ratios (100k / 10k)
  const scaling = {};
  for (const shape of ["single_file", "many_files", "dep_dag"]) {
    const r10 = results[`${shape}_10k`];
    const r100 = results[`${shape}_100k`];
    scaling[shape] = {
      [`${labelA}_10x_ratio`]: Number((r100[labelA].median_ms / r10[labelA].median_ms).toFixed(3)),
      [`${labelB}_10x_ratio`]: Number((r100[labelB].median_ms / r10[labelB].median_ms).toFixed(3)),
    };
  }
  return { pair: `${labelA}_vs_${labelB}`, samples_per_side: blocks * 2, warmup, results, scaling };
}

function buildBvbNativeBinary(bmoonRepoDir, outDir, bloodSrc) {
  fs.rmSync(outDir, { recursive: true, force: true });
  const tr = runTimedCommand(
    process.execPath,
    [path.join(bmoonRepoDir, "scripts", "bmoon.mjs"), "transpile", bloodSrc, "--out", outDir, "--force"],
    { cwd: bmoonRepoDir }
  );
  if (tr.exit_code !== 0) {
    throw new Error(`bmoon transpile workloads.blood failed in ${bmoonRepoDir}: ${tr.stderr.slice(-500)}`);
  }
  // Measure generated module.mbt size & hash
  const genPkg = fs
    .readdirSync(outDir, { withFileTypes: true })
    .find((e) => e.isDirectory() && e.name !== "runtime" && fs.existsSync(path.join(outDir, e.name, "module.mbt")));
  const genMbtPath = path.join(outDir, genPkg.name, "module.mbt");
  const genMbt = fs.readFileSync(genMbtPath, "utf8");
  const genLines = genMbt.split("\n").length;
  const genSha = crypto.createHash("sha256").update(genMbt).digest("hex");

  // Build standalone native runner that accepts workload id via argv or runs all 6 via env
  const runnerDir = path.join(outDir, "cmd", "bvb_runner");
  fs.mkdirSync(runnerDir, { recursive: true });
  fs.writeFileSync(
    path.join(runnerDir, "bvb_env.c"),
    `#include <stdlib.h>\n#include <stdint.h>\nuint64_t bmoon_bvb_env_u64(int32_t which) {\n  const char* names[] = {"BMOON_WID","BMOON_SEED","BMOON_P1","BMOON_P2"};\n  if (which < 0 || which > 3) return 0;\n  const char* v = getenv(names[which]);\n  return v ? (uint64_t)strtoull(v, NULL, 10) : 0;\n}\n`,
    "utf8"
  );
  fs.writeFileSync(
    path.join(runnerDir, "moon.pkg"),
    `import {\n  "bmoon/generated/${genPkg.name}",\n}\noptions(\n  "is-main": true,\n  "native-stub": ["bvb_env.c"],\n)\n`,
    "utf8"
  );
  fs.writeFileSync(
    path.join(runnerDir, "main.mbt"),
    `extern "C" fn bmoon_bvb_env_u64(which : Int) -> UInt64 = "bmoon_bvb_env_u64"\nfn main {\n  let wid = bmoon_bvb_env_u64(0)\n  let seed = bmoon_bvb_env_u64(1)\n  let p1 = bmoon_bvb_env_u64(2)\n  let p2 = bmoon_bvb_env_u64(3)\n  let ans : UInt64 = if wid == 0UL {\n    @${genPkg.name}.run_int_bitmix(seed, p1)\n  } else if wid == 1UL {\n    @${genPkg.name}.run_array_stencil(seed, p1, p2)\n  } else if wid == 2UL {\n    @${genPkg.name}.run_branch_dispatch(seed, p1)\n  } else if wid == 3UL {\n    @${genPkg.name}.run_adt_pattern(seed, p1)\n  } else if wid == 4UL {\n    @${genPkg.name}.run_alloc_churn(seed, p1, p2)\n  } else if wid == 5UL {\n    @${genPkg.name}.run_ascii_scan(seed, p1)\n  } else {\n    abort("bad wid")\n  }\n  println("ANS=" + ans.to_string())\n}\n`,
    "utf8"
  );

  const bld = runTimedCommand("moon", ["build", "cmd/bvb_runner", "--target", "native", "--release"], {
    cwd: outDir,
  });
  if (bld.exit_code !== 0) {
    throw new Error(`moon build native bvb_runner failed: ${bld.stderr.slice(-600)}`);
  }
  function findExe(dir) {
    for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, ent.name);
      if (ent.isDirectory()) {
        const hit = findExe(full);
        if (hit) return hit;
      } else if (ent.isFile() && ent.name === "bvb_runner.exe") {
        return full;
      }
    }
    return null;
  }
  const binPath = findExe(path.join(outDir, "_build", "native", "release", "build"));
  if (!binPath) throw new Error(`bvb_runner.exe not found under ${outDir}/_build`);
  const binBytes = fs.statSync(binPath).size;
  return {
    binPath,
    binBytes,
    transpile_ms: Number(tr.elapsed_ms.toFixed(2)),
    build_ms: Number(bld.elapsed_ms.toFixed(2)),
    gen_mbt_lines: genLines,
    gen_mbt_bytes: Buffer.byteLength(genMbt, "utf8"),
    gen_mbt_sha256: genSha,
  };
}

function runBvbOnce(binPath, w) {
  const env = {
    ...process.env,
    BMOON_WID: String(w.id),
    BMOON_SEED: "42",
    BMOON_P1: w.p1.toString(),
    BMOON_P2: w.p2.toString(),
  };
  const r = runTimedCommand(binPath, [], { env });
  if (r.exit_code !== 0) {
    throw new Error(`bvb_runner failed (${w.name}): ${r.stderr}`);
  }
  const m = r.stdout.match(/ANS=(\d+)/);
  return {
    elapsed_ms: r.elapsed_ms,
    peak_rss_mib: r.peak_rss_mib,
    answer: m ? m[1] : null,
  };
}

function runPart52(labelA, dirA, labelB, dirB, bloodSrc, workRoot, blocks, warmup) {
  process.stderr.write(`[perf#52] Building native release binaries for ${labelA} vs ${labelB}...\n`);
  const artA = buildBvbNativeBinary(dirA, path.join(workRoot, `bvb_${labelA}`), bloodSrc);
  const artB = buildBvbNativeBinary(dirB, path.join(workRoot, `bvb_${labelB}`), bloodSrc);

  const workloads = {};
  for (const w of BVB_WORKLOADS) {
    process.stderr.write(`[perf#52] ABBA (${blocks * 2} samples/side): ${w.name}...\n`);
    const abba = runAbba(
      blocks,
      warmup,
      () => runBvbOnce(artA.binPath, w),
      () => runBvbOnce(artB.binPath, w)
    );
    const stA = summarizeMs(abba.samplesA);
    const stB = summarizeMs(abba.samplesB);
    const ansA = abba.samplesA[0].answer;
    const ansB = abba.samplesB[0].answer;
    workloads[w.name] = {
      answer_A: ansA,
      answer_B: ansB,
      semantic_match: ansA !== null && ansA === ansB,
      [labelA]: stA,
      [labelB]: stB,
      speedup_B_over_A: Number((stA.median_ms / stB.median_ms).toFixed(3)),
    };
  }

  return {
    pair: `${labelA}_vs_${labelB}`,
    samples_per_side: blocks * 2,
    warmup,
    codegen_and_build: {
      [labelA]: {
        transpile_ms: artA.transpile_ms,
        build_ms: artA.build_ms,
        binary_bytes: artA.binBytes,
        gen_mbt_lines: artA.gen_mbt_lines,
        gen_mbt_bytes: artA.gen_mbt_bytes,
        gen_mbt_sha256: artA.gen_mbt_sha256,
      },
      [labelB]: {
        transpile_ms: artB.transpile_ms,
        build_ms: artB.build_ms,
        binary_bytes: artB.binBytes,
        gen_mbt_lines: artB.gen_mbt_lines,
        gen_mbt_bytes: artB.gen_mbt_bytes,
        gen_mbt_sha256: artB.gen_mbt_sha256,
      },
      ir_opt_changed_output: artA.gen_mbt_sha256 !== artB.gen_mbt_sha256,
      gen_mbt_line_delta: artB.gen_mbt_lines - artA.gen_mbt_lines,
      binary_byte_delta: artB.binBytes - artA.binBytes,
    },
    workloads,
  };
}

function main() {
  const args = process.argv.slice(2);
  let outJson = path.join(REPO_ROOT, "docs", "perf", "pr51-pr52-measurement.json");
  let blocks = 10; // 10 ABBA blocks = 20 samples per commit
  let blocks100k = 5; // 5 ABBA blocks = 10 samples/side (20 total ABBA runs) for 100k
  let warmup = 2;
  for (let i = 0; i < args.length; i++) {
    if (args[i] === "--out-json") outJson = path.resolve(args[++i]);
    else if (args[i] === "--blocks") blocks = Number(args[++i]);
    else if (args[i] === "--blocks-100k") blocks100k = Number(args[++i]);
    else if (args[i] === "--warmup") warmup = Number(args[++i]);
  }

  const envInfo = captureEnvironment(REPO_ROOT);
  const workRoot = fs.mkdtempSync(path.join(os.tmpdir(), "bmoon-pr51-52-"));
  const fixturesDir = path.join(workRoot, "fixtures");
  fs.mkdirSync(fixturesDir, { recursive: true });

  // Generate shared fixed-seed corpora (10k and 100k lines x 3 shapes)
  const fixtures = [];
  for (const shape of ["single_file", "many_files", "dep_dag"]) {
    for (const lines of [10000, 100000]) {
      const key = `${shape}_${lines / 1000}k`;
      const dir = path.join(fixturesDir, key);
      generateCorpus({ outDir: dir, lines, topology: shape, seed: 20261231 });
      fixtures.push({ key, shape, lines, dir });
    }
  }

  const bloodSrc = path.join(REPO_ROOT, "bench", "perf", "blood_vs_bmoon", "blood", "workloads.blood");

  let wtE639 = null;
  let wt6a18 = null;
  let wt07b3 = null;
  let wtF3ed = null;
  const report = {
    schema_version: "1.0.0",
    timestamp_utc: new Date().toISOString(),
    environment: envInfo,
    config: { abba_blocks: blocks, samples_per_side: blocks * 2, warmup, seed: 20261231 },
  };

  try {
    // 1. PR #51: 6a18f7ec vs parent e639f961
    wtE639 = addWorktree(workRoot, "e639f961", "e639f961");
    wt6a18 = addWorktree(workRoot, "6a18f7ec", "6a18f7ec");
    report.pr51_6a18f7ec_vs_e639f961 = runPart51("e639f961", wtE639, "6a18f7ec", wt6a18, fixtures, blocks, warmup, blocks100k);
    removeWorktree(wtE639);
    wtE639 = null;

    // 2. PR #52: 07b394c5 vs parent 6a18f7ec
    wt07b3 = addWorktree(workRoot, "07b394c5", "07b394c5");
    report.pr52_07b394c5_vs_6a18f7ec = runPart52("6a18f7ec", wt6a18, "07b394c5", wt07b3, bloodSrc, workRoot, blocks, warmup);
    removeWorktree(wt6a18);
    wt6a18 = null;
    removeWorktree(wt07b3);
    wt07b3 = null;

    // 3. Current main (f3ed5354) vs post-PR2 working tree (both transpile & exec)
    wtF3ed = addWorktree(workRoot, "f3ed5354", "f3ed5354");
    report.transpile_post_pr2_vs_main_f3ed5354 = runPart51("f3ed5354", wtF3ed, "post_pr2", REPO_ROOT, fixtures, blocks, warmup, blocks100k);
    report.exec_post_pr2_vs_main_f3ed5354 = runPart52("f3ed5354", wtF3ed, "post_pr2", REPO_ROOT, bloodSrc, workRoot, blocks, warmup);
    removeWorktree(wtF3ed);
    wtF3ed = null;
  } finally {
    if (wtE639) removeWorktree(wtE639);
    if (wt6a18) removeWorktree(wt6a18);
    if (wt07b3) removeWorktree(wt07b3);
    if (wtF3ed) removeWorktree(wtF3ed);
    fs.rmSync(workRoot, { recursive: true, force: true });
  }

  fs.mkdirSync(path.dirname(outJson), { recursive: true });
  fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + "\n", "utf8");
  console.log(JSON.stringify({ status: "PASS", outJson }, null, 2));
}

main();
