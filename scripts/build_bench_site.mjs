#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');

function safeReadJson(filePath, fallback) {
  if (!filePath || !fs.existsSync(filePath)) return fallback;
  try {
    return JSON.parse(fs.readFileSync(filePath, 'utf8'));
  } catch {
    return fallback;
  }
}

function copyDirFilesIfExists(srcDir, dstDir) {
  if (!srcDir || !fs.existsSync(srcDir)) return;
  fs.mkdirSync(dstDir, { recursive: true });
  for (const entry of fs.readdirSync(srcDir, { withFileTypes: true })) {
    if (entry.isFile() && entry.name.endsWith('.json')) {
      fs.copyFileSync(path.join(srcDir, entry.name), path.join(dstDir, entry.name));
    }
  }
}

function sanitizeSha(sha) {
  const s = String(sha || 'unknown').replace(/[^a-zA-Z0-9_-]/g, '');
  return s || 'unknown';
}

export function buildBenchSite({
  inputPath,
  outDir,
  existingDir = null,
  siteSrcDir = path.join(REPO_ROOT, 'bench', 'site'),
  maxHistory = 200,
  runId = null,
  runUrl = null,
  branch = 'main',
}) {
  if (!inputPath || !fs.existsSync(inputPath)) {
    throw new Error(`Input benchmark JSON not found: ${inputPath}`);
  }
  const raw = JSON.parse(fs.readFileSync(inputPath, 'utf8'));
  const gitSha = sanitizeSha(raw.environment?.git_sha || raw.git_sha || 'unknown');
  const timestampUtc = raw.environment?.timestamp_utc || raw.timestamp_utc || new Date().toISOString();
  const effectiveRunId = String(runId || process.env.GITHUB_RUN_ID || `${gitSha}-${timestampUtc}`);

  const latestPayload = {
    ...raw,
    run_id: effectiveRunId,
    run_url: runUrl || null,
    branch: branch || 'main',
    git_sha: gitSha,
    short_sha: gitSha.slice(0, 8),
    timestamp_utc: timestampUtc,
  };

  const historyEntry = {
    run_id: effectiveRunId,
    run_url: runUrl || null,
    branch: branch || 'main',
    git_sha: gitSha,
    short_sha: gitSha.slice(0, 8),
    timestamp_utc: timestampUtc,
    mode: raw.mode || 'unknown',
    overall_status: raw.overall_status || 'UNKNOWN',
    workloads_passed: raw.summary?.workloads_passed ?? 0,
    workloads_total: raw.summary?.workloads_total ?? 0,
    geomean_blood_over_bmoon_native_pct: raw.summary?.geomean_blood_over_bmoon_native_pct ?? null,
    geomean_handwritten_over_bmoon_native_pct: raw.summary?.geomean_handwritten_over_bmoon_native_pct ?? null,
    geomean_wasm_gc_over_bmoon_native_x: raw.summary?.geomean_wasm_gc_over_bmoon_native_x ?? null,
    geomean_js_over_bmoon_native_x: raw.summary?.geomean_js_over_bmoon_native_x ?? null,
  };

  // Load existing history (gracefully handle missing or corrupt history.json)
  const existingHistoryPath = existingDir ? path.join(existingDir, 'data', 'history.json') : null;
  const loadedHistory = safeReadJson(existingHistoryPath, []);
  const prevHistory = Array.isArray(loadedHistory) ? loadedHistory : [];

  // Idempotent upsert by run_id
  const byRunId = new Map();
  for (const item of prevHistory) {
    if (item && typeof item === 'object' && item.run_id) {
      byRunId.set(String(item.run_id), item);
    }
  }
  byRunId.set(effectiveRunId, historyEntry);

  const mergedHistory = [...byRunId.values()].sort((a, b) =>
    String(a.timestamp_utc || '').localeCompare(String(b.timestamp_utc || '')),
  );
  const cappedHistory = mergedHistory.length > maxHistory
    ? mergedHistory.slice(mergedHistory.length - maxHistory)
    : mergedHistory;

  // Materialize static site output
  const dataDir = path.join(outDir, 'data');
  const runsDir = path.join(dataDir, 'runs');
  fs.mkdirSync(runsDir, { recursive: true });

  // Copy static assets (Zero-CDN)
  for (const asset of ['index.html', 'styles.css', 'app.js']) {
    const src = path.join(siteSrcDir, asset);
    if (!fs.existsSync(src)) {
      throw new Error(`Missing static site asset: ${src}`);
    }
    fs.copyFileSync(src, path.join(outDir, asset));
  }
  fs.writeFileSync(path.join(outDir, '.nojekyll'), '\n', 'utf8');

  // Preserve existing per-run snapshots and prune snapshots outside retained history
  if (existingDir) {
    copyDirFilesIfExists(path.join(existingDir, 'data', 'runs'), runsDir);
  }
  fs.writeFileSync(path.join(runsDir, `${gitSha}.json`), JSON.stringify(latestPayload, null, 2) + '\n', 'utf8');

  const retainedShas = new Set(cappedHistory.map((h) => sanitizeSha(h.git_sha)));
  retainedShas.add(gitSha);
  for (const entry of fs.readdirSync(runsDir, { withFileTypes: true })) {
    if (entry.isFile() && entry.name.endsWith('.json')) {
      const base = entry.name.slice(0, -5);
      if (!retainedShas.has(base)) {
        fs.rmSync(path.join(runsDir, entry.name), { force: true });
      }
    }
  }

  fs.writeFileSync(path.join(dataDir, 'latest.json'), JSON.stringify(latestPayload, null, 2) + '\n', 'utf8');
  fs.writeFileSync(path.join(dataDir, 'history.json'), JSON.stringify(cappedHistory, null, 2) + '\n', 'utf8');

  return {
    outDir,
    run_id: effectiveRunId,
    git_sha: gitSha,
    history_count: cappedHistory.length,
    latest_path: path.join(dataDir, 'latest.json'),
    history_path: path.join(dataDir, 'history.json'),
    run_snapshot_path: path.join(runsDir, `${gitSha}.json`),
  };
}

function parseCliArgs(argv) {
  const opts = {
    inputPath: '',
    outDir: '',
    existingDir: null,
    siteSrcDir: path.join(REPO_ROOT, 'bench', 'site'),
    maxHistory: 200,
    runId: null,
    runUrl: null,
    branch: 'main',
  };
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--input') opts.inputPath = path.resolve(argv[++i]);
    else if (a === '--out') opts.outDir = path.resolve(argv[++i]);
    else if (a === '--existing-dir') opts.existingDir = path.resolve(argv[++i]);
    else if (a === '--site-src') opts.siteSrcDir = path.resolve(argv[++i]);
    else if (a === '--max-history') opts.maxHistory = Number(argv[++i]);
    else if (a === '--run-id') opts.runId = argv[++i];
    else if (a === '--run-url') opts.runUrl = argv[++i];
    else if (a === '--branch') opts.branch = argv[++i];
    else throw new Error(`Unknown option: ${a}`);
  }
  if (!opts.inputPath || !opts.outDir) {
    throw new Error('Usage: build_bench_site.mjs --input <results.json> --out <site_dir> [--existing-dir <dir>] [--run-id <id>] [--run-url <url>] [--branch <name>] [--max-history 200]');
  }
  return opts;
}

const isDirect = process.argv[1] && path.resolve(process.argv[1]) === path.resolve(fileURLToPath(import.meta.url));
if (isDirect) {
  const opts = parseCliArgs(process.argv);
  const res = buildBenchSite(opts);
  console.log(`BUILD_BENCH_SITE status=PASS run_id=${res.run_id} sha=${res.git_sha.slice(0, 8)} history=${res.history_count} out=${res.outDir}`);
}
