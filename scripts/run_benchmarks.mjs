#!/usr/bin/env node
/**
 * Stage 4C PR E benchmark orchestrator.
 *
 * Runs matched release workloads across:
 *   - bmoon-js native CLI (cold startup + Peak RSS)
 *   - bmoon_bench native release binary (in-process engine workloads + Peak RSS)
 *   - pinned Node.js (cold startup + vm.runInNewContext workloads + Peak RSS)
 *   - QuickJS (`qjs`) if installed on the runner (otherwise recorded as NOT_INSTALLED)
 */
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import { performance } from "node:perf_hooks";
import vm from "node:vm";

function parseArgs(argv) {
  const args = {};
  for (let i = 2; i < argv.length; i++) {
    const k = argv[i];
    if (k.startsWith("--") && i + 1 < argv.length) {
      args[k.slice(2)] = argv[++i];
    }
  }
  return args;
}

function statsMs(samples) {
  const sorted = [...samples].sort((a, b) => a - b);
  const n = sorted.length;
  const median = sorted[Math.floor(n / 2)];
  const p95Idx = Math.min(n - 1, Math.max(0, Math.ceil(n * 0.95) - 1));
  return {
    median_ms: Number(median.toFixed(3)),
    p95_ms: Number(sorted[p95Idx].toFixed(3)),
    min_ms: Number(sorted[0].toFixed(3)),
  };
}

function measureColdStartup(cmd, args, expectedTrimmed, warmup = 2, runs = 7) {
  for (let w = 0; w < warmup; w++) {
    const r = spawnSync(cmd, args, { encoding: "utf8" });
    if (r.status !== 0 || r.stdout.trim() !== expectedTrimmed) {
      throw new Error(
        `Cold startup warmup failed for ${cmd}: rc=${r.status} stdout=${JSON.stringify(r.stdout)} stderr=${JSON.stringify(r.stderr)}`
      );
    }
  }
  const samples = [];
  for (let i = 0; i < runs; i++) {
    const t0 = performance.now();
    const r = spawnSync(cmd, args, { encoding: "utf8" });
    const t1 = performance.now();
    if (r.status !== 0 || r.stdout.trim() !== expectedTrimmed) {
      throw new Error(
        `Cold startup run failed for ${cmd}: rc=${r.status} stdout=${JSON.stringify(r.stdout)}`
      );
    }
    samples.push(t1 - t0);
  }
  let maxRssKb = null;
  if (fs.existsSync("/usr/bin/time")) {
    const tr = spawnSync("/usr/bin/time", ["-f", "RSS=%M", cmd, ...args], {
      encoding: "utf8",
    });
    const m = (tr.stderr || "").match(/RSS=(\d+)/);
    if (m) maxRssKb = Number(m[1]);
  }
  return { warmup, runs, ...statsMs(samples), max_rss_kb: maxRssKb };
}

function buildParseHeavySrc() {
  let s = "";
  for (let i = 0; i < 120; i++) {
    s += `function f${i}(x) { return x + ${i + 1}; }\n`;
  }
  s += "f0(1) + f119(1);";
  return s;
}

const NODE_WORKLOADS = [
  {
    name: "first_eval",
    code: "1 + 2",
    expected: 3,
  },
  {
    name: "repeated_eval_x200",
    fn: () => {
      const ctx = vm.createContext({});
      let last = 0;
      for (let i = 0; i < 200; i++) {
        last = vm.runInContext("1 + 2", ctx);
      }
      return last;
    },
    expected: 3,
  },
  {
    name: "parse_heavy_120fn",
    code: buildParseHeavySrc(),
    expected: 123,
  },
  {
    name: "int_loop_20k",
    code: "let s = 0; for (let i = 0; i < 20000; i++) { s = (s + i) | 0; } s;",
    expected: 199990000,
  },
  {
    name: "float_loop_20k",
    code: "let s = 0.0; for (let i = 1; i <= 20000; i++) { s += 1.0 / i; } Math.round(s * 1000000);",
    expected: 10480728,
  },
  {
    name: "fn_calls_fib18",
    code: "function fib(n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); } fib(18);",
    expected: 2584,
  },
  {
    name: "closures_2k",
    code: "function makeAdder(a) { return function(b) { return a + b; }; } let s = 0; for (let i = 0; i < 2000; i++) { const f = makeAdder(i); s += f(1); } s;",
    expected: 2001000,
  },
  {
    name: "obj_array_500",
    code: "const arr = []; for (let i = 0; i < 500; i++) arr.push({ k: i, v: i * 2 }); arr.filter(x => (x.k & 1) === 0).map(x => x.v + 1).reduce((a, b) => a + b, 0);",
    expected: 124750,
  },
  {
    name: "json_roundtrip_50x5",
    code: "const obj = { items: [] }; for (let i = 0; i < 50; i++) obj.items.push({ id: i, name: 'item_' + i, ok: (i % 2) === 0 }); let acc = 0; for (let r = 0; r < 5; r++) { const s = JSON.stringify(obj); const p = JSON.parse(s); acc += p.items[49].id; } acc;",
    expected: 245,
  },
  {
    name: "regexp_match_100",
    code: "const re = /([a-z]+)=([0-9]+)/g; const line = 'foo=12 bar=34 baz=56 qux=78'; let acc = 0; for (let i = 0; i < 100; i++) { re.lastIndex = 0; let m; while ((m = re.exec(line)) !== null) { acc += Number(m[2]); } } acc;",
    expected: 18000,
  },
  {
    name: "gc_pressure_5k",
    code: "let last = 0; for (let b = 0; b < 25; b++) { const tmp = []; for (let i = 0; i < 200; i++) tmp.push({ a: i, b: 's' + i }); last = tmp.length; } last;",
    expected: 200,
  },
];

function runNodeWorkloads(warmup = 2, runs = 7) {
  const results = {};
  for (const w of NODE_WORKLOADS) {
    const execOne = () => (w.fn ? w.fn() : vm.runInNewContext(w.code, {}));
    for (let i = 0; i < warmup; i++) {
      const actual = execOne();
      if (actual !== w.expected) {
        throw new Error(`Node warmup mismatch on ${w.name}: ${actual} !== ${w.expected}`);
      }
    }
    const samples = [];
    for (let i = 0; i < runs; i++) {
      const t0 = performance.now();
      const actual = execOne();
      const t1 = performance.now();
      if (actual !== w.expected) {
        throw new Error(`Node run mismatch on ${w.name}: ${actual} !== ${w.expected}`);
      }
      samples.push(t1 - t0);
    }
    results[w.name] = { warmup, runs, ...statsMs(samples), ok: true };
  }
  return results;
}

function main() {
  const args = parseArgs(process.argv);
  const cliBin = args["cli-bin"];
  const benchBin = args["bench-bin"];
  if (!cliBin || !benchBin) {
    console.error("Usage: run_benchmarks.mjs --cli-bin <path> --bench-bin <path>");
    process.exit(2);
  }

  // 1. Cold startup measurements
  const bmoonCold = measureColdStartup(cliBin, ["-e", "1+1"], "2");
  const nodeCold = measureColdStartup(process.execPath, ["-e", "console.log(1+1)"], "2");

  // 2. Check QuickJS availability
  const qjsCheck = spawnSync("which", ["qjs"], { encoding: "utf8" });
  const qjsInstalled = qjsCheck.status === 0 && qjsCheck.stdout.trim().length > 0;
  let qjsCold = null;
  if (qjsInstalled) {
    qjsCold = measureColdStartup(qjsCheck.stdout.trim(), ["-e", "console.log(1+1)"], "2");
  }

  // 3. Run bmoon_bench with /usr/bin/time for Peak RSS
  let bmoonBenchRes;
  let bmoonBenchRssKb = null;
  if (fs.existsSync("/usr/bin/time")) {
    bmoonBenchRes = spawnSync("/usr/bin/time", ["-f", "RSS=%M", benchBin], {
      encoding: "utf8",
      maxBuffer: 16 * 1024 * 1024,
    });
    const m = (bmoonBenchRes.stderr || "").match(/RSS=(\d+)/);
    if (m) bmoonBenchRssKb = Number(m[1]);
  } else {
    bmoonBenchRes = spawnSync(benchBin, [], {
      encoding: "utf8",
      maxBuffer: 16 * 1024 * 1024,
    });
  }
  if (bmoonBenchRes.status !== 0) {
    console.error("bmoon_bench failed:", bmoonBenchRes.stderr || bmoonBenchRes.stdout);
    process.exit(1);
  }

  const bmoonWorkloads = {};
  for (const line of bmoonBenchRes.stdout.trim().split("\n")) {
    if (!line.trim()) continue;
    const obj = JSON.parse(line);
    if (!obj.ok) {
      throw new Error(`bmoon_bench workload failed: ${line}`);
    }
    bmoonWorkloads[obj.workload] = obj;
  }

  // 4. Run matched Node.js workloads
  const nodeWorkloads = runNodeWorkloads();

  // 5. Emit concise summary
  console.log(`BENCH_ENV node=${process.version} quickjs=${qjsInstalled ? "INSTALLED" : "NOT_INSTALLED"}`);
  console.log(
    `COLD_STARTUP bmoon_median_ms=${bmoonCold.median_ms} bmoon_p95_ms=${bmoonCold.p95_ms} bmoon_rss_kb=${bmoonCold.max_rss_kb} node_median_ms=${nodeCold.median_ms} node_p95_ms=${nodeCold.p95_ms} node_rss_kb=${nodeCold.max_rss_kb}`
  );
  console.log(`BMOON_BENCH_PEAK_RSS_KB=${bmoonBenchRssKb}`);
  console.log("=== WORKLOAD COMPARISON (ms, median / p95) ===");
  for (const [name, bm] of Object.entries(bmoonWorkloads)) {
    const nd = nodeWorkloads[name];
    const ndStr = nd ? `node_med=${nd.median_ms} node_p95=${nd.p95_ms}` : "node=N/A";
    console.log(
      `WORKLOAD name=${name} bmoon_med=${bm.median_ms} bmoon_p95=${bm.p95_ms} ${ndStr}`
    );
  }
  const summary = {
    node_version: process.version,
    quickjs_status: qjsInstalled ? "INSTALLED" : "NOT_INSTALLED",
    cold_startup: {
      bmoon_native: bmoonCold,
      node: nodeCold,
      quickjs: qjsCold,
    },
    bmoon_bench_peak_rss_kb: bmoonBenchRssKb,
    bmoon_workloads: bmoonWorkloads,
    node_workloads: nodeWorkloads,
  };
  if (args["out"]) {
    fs.writeFileSync(args["out"], JSON.stringify(summary, null, 2));
  }
}

main();
