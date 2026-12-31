#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  evaluateHandwrittenReference,
  evaluateTargetBreakdown,
  normalizeMoonVersion,
  summarizeOfficialBlood,
} from '../bench/site/metrics.mjs';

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

function buildConditionFromPayload(raw, modeFallback = null) {
  const env = raw?.environment || {};
  const moonVer = normalizeMoonVersion(env.moon_version);
  const bloodVer = raw?.targets?.blood_native?.version || null;
  const toolchainVersion = [moonVer, bloodVer].filter(Boolean).join(' | ') || null;
  const inputHash = raw?.inputs?.blood_workloads_sha256 || null;
  const hasAbba = Object.values(raw?.workloads || {}).some(
    (w) => w?.abba_blood_vs_bmoon && typeof w.abba_blood_vs_bmoon.bmoon_native_paired_median_ms === 'number',
  );
  return {
    comparison_target: 'official_blood_v0_0_28',
    input_hash: inputHash,
    target: 'bmoon_native',
    mode: raw?.mode || modeFallback || 'unknown',
    method: hasAbba ? 'abba_paired' : 'unpaired_legacy',
    cpu_model: env.cpu_model || null,
    toolchain_version: toolchainVersion,
  };
}

function enrichHistoryEntry(item, existingDir) {
  if (!item || typeof item !== 'object') return item;
  const c = item.condition;
  if (
    c &&
    c.comparison_target &&
    c.input_hash &&
    c.target &&
    c.mode &&
    c.method &&
    c.cpu_model &&
    c.toolchain_version
  ) {
    return item;
  }
  const sha = sanitizeSha(item.git_sha);
  const snapPath = existingDir ? path.join(existingDir, 'data', 'runs', `${sha}.json`) : null;
  const snap = safeReadJson(snapPath, null);
  if (snap) {
    return {
      ...item,
      condition: buildConditionFromPayload(snap, item.mode),
    };
  }
  return {
    ...item,
    condition: item.condition || {
      comparison_target: 'official_blood_v0_0_28',
      input_hash: null,
      target: 'bmoon_native',
      mode: item.mode || 'unknown',
      method: null,
      cpu_model: null,
      toolchain_version: null,
    },
  };
}

function isTimestampNewer(a, b) {
  const sa = String(a || '');
  const sb = String(b || '');
  if (!sa || !sb) return false;
  const ta = Date.parse(sa);
  const tb = Date.parse(sb);
  if (Number.isFinite(ta) && Number.isFinite(tb)) {
    return ta > tb;
  }
  return sa > sb;
}

export function buildBenchSite({
  inputPath = null,
  outDir,
  existingDir = null,
  siteSrcDir = path.join(REPO_ROOT, 'bench', 'site'),
  mooncakesInputPath = null,
  bloodFailed = false,
  mooncakesFailed = false,
  failureUtc = null,
  maxHistory = 200,
  runId = null,
  runUrl = null,
  branch = 'main',
}) {
  const nowUtc = failureUtc || new Date().toISOString();
  const hasBloodInput = Boolean(inputPath && fs.existsSync(inputPath) && !bloodFailed);
  const existingLatestPre = existingDir ? safeReadJson(path.join(existingDir, 'data', 'latest.json'), null) : null;
  if (!hasBloodInput && !existingLatestPre) {
    throw new Error(`Input benchmark JSON not found and no existing last-known-good data: ${inputPath}`);
  }
  const raw = hasBloodInput ? JSON.parse(fs.readFileSync(inputPath, 'utf8')) : existingLatestPre;
  const gitSha = sanitizeSha(raw.environment?.git_sha || raw.git_sha || 'unknown');
  const timestampUtc = raw.environment?.timestamp_utc || raw.timestamp_utc || nowUtc;
  const effectiveRunId = String(runId || process.env.GITHUB_RUN_ID || `${gitSha}-${timestampUtc}`);

  const officialSummary = summarizeOfficialBlood(raw);
  const hwSummary = evaluateHandwrittenReference(raw);
  const targetsSummary = evaluateTargetBreakdown(raw, 'median_ms');

  const computedGeomeanBlood =
    officialSummary.total_count > 0
      ? officialSummary.geomean_speed_ratio_pct
      : (raw.summary?.geomean_blood_over_bmoon_native_pct ?? null);
  const computedGeomeanHw =
    officialSummary.total_count > 0
      ? hwSummary.geomean_speed_ratio_pct
      : (raw.summary?.geomean_handwritten_over_bmoon_native_pct ?? null);
  const computedWasmX =
    officialSummary.total_count > 0
      ? targetsSummary.geomean_wasm_gc_time_ratio_x
      : (raw.summary?.geomean_wasm_gc_over_bmoon_native_x ?? null);
  const computedJsX =
    officialSummary.total_count > 0
      ? targetsSummary.geomean_js_time_ratio_x
      : (raw.summary?.geomean_js_over_bmoon_native_x ?? null);

  const latestPayload = {
    ...raw,
    run_id: effectiveRunId,
    run_url: runUrl || null,
    branch: branch || 'main',
    git_sha: gitSha,
    short_sha: gitSha.slice(0, 8),
    timestamp_utc: timestampUtc,
  };

  const condition = buildConditionFromPayload(raw, raw.mode);
  const historyEntry = {
    run_id: effectiveRunId,
    run_url: runUrl || null,
    branch: branch || 'main',
    git_sha: gitSha,
    short_sha: gitSha.slice(0, 8),
    timestamp_utc: timestampUtc,
    mode: raw.mode || 'unknown',
    overall_status: raw.overall_status || 'UNKNOWN',
    workloads_passed: officialSummary.total_count > 0 ? officialSummary.verified_count : (raw.summary?.workloads_passed ?? 0),
    workloads_total: officialSummary.total_count > 0 ? officialSummary.total_count : (raw.summary?.workloads_total ?? 0),
    geomean_blood_over_bmoon_native_pct: computedGeomeanBlood,
    geomean_handwritten_over_bmoon_native_pct: computedGeomeanHw,
    geomean_wasm_gc_over_bmoon_native_x: computedWasmX,
    geomean_js_over_bmoon_native_x: computedJsX,
    condition,
  };

  // Load existing history (gracefully handle missing or corrupt history.json)
  const existingHistoryPath = existingDir ? path.join(existingDir, 'data', 'history.json') : null;
  const loadedHistory = safeReadJson(existingHistoryPath, []);
  const prevHistory = Array.isArray(loadedHistory) ? loadedHistory : [];

  // Idempotent upsert by run_id + backfill condition metadata for legacy entries
  const byRunId = new Map();
  for (const item of prevHistory) {
    if (item && typeof item === 'object' && item.run_id) {
      byRunId.set(String(item.run_id), enrichHistoryEntry(item, existingDir));
    }
  }
  if (hasBloodInput) {
    byRunId.set(effectiveRunId, historyEntry);
  }

  const mergedHistory = [...byRunId.values()].sort((a, b) => {
    const ta = String(a.timestamp_utc || '');
    const tb = String(b.timestamp_utc || '');
    const pa = Date.parse(ta);
    const pb = Date.parse(tb);
    if (Number.isFinite(pa) && Number.isFinite(pb) && pa !== pb) {
      return pa - pb;
    }
    if (ta !== tb) return ta.localeCompare(tb);
    return String(a.run_id || '').localeCompare(String(b.run_id || ''));
  });
  const cappedHistory = mergedHistory.length > maxHistory
    ? mergedHistory.slice(mergedHistory.length - maxHistory)
    : mergedHistory;

  // Materialize static site output
  const dataDir = path.join(outDir, 'data');
  const runsDir = path.join(dataDir, 'runs');
  fs.mkdirSync(runsDir, { recursive: true });

  // Copy static assets (Zero-CDN)
  for (const asset of ['index.html', 'styles.css', 'app.js', 'metrics.mjs']) {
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
  if (hasBloodInput) {
    fs.writeFileSync(path.join(runsDir, `${gitSha}.json`), JSON.stringify(latestPayload, null, 2) + '\n', 'utf8');
  }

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

  // Preserve or update Mooncakes dataset (versioned separately from Official Blood)
  const existingMcDir = existingDir ? path.join(existingDir, 'data', 'mooncakes') : null;
  const outMcDir = path.join(dataDir, 'mooncakes');
  if (existingMcDir && fs.existsSync(existingMcDir)) {
    copyDirFilesIfExists(existingMcDir, outMcDir);
  }
  // Mooncakes dataset: update on fresh valid input (with late-arrival guard), preserve last-known-good on failure
  const existingMcLatest = existingDir ? safeReadJson(path.join(existingDir, 'data', 'mooncakes', 'latest.json'), null) : null;
  const hasMcInput = Boolean(mooncakesInputPath && fs.existsSync(mooncakesInputPath) && !mooncakesFailed);
  let mcUpdated = false;
  let mcPreservedNewer = false;
  let mcSuccessUtc = existingMcLatest?.timestamp_utc || null;
  if (hasMcInput) {
    const mcRaw = safeReadJson(mooncakesInputPath, null);
    if (mcRaw && typeof mcRaw === 'object') {
      const mcTs = String(mcRaw.timestamp_utc || timestampUtc);
      const isMcOlderLateArrival =
        existingMcLatest &&
        existingMcLatest.timestamp_utc &&
        isTimestampNewer(existingMcLatest.timestamp_utc, mcTs) &&
        String(existingMcLatest.run_id || '') !== effectiveRunId;
      fs.mkdirSync(outMcDir, { recursive: true });
      if (isMcOlderLateArrival) {
        mcPreservedNewer = true;
        fs.writeFileSync(path.join(outMcDir, 'latest.json'), JSON.stringify(existingMcLatest, null, 2) + '\n', 'utf8');
      } else {
        const mcPayload = {
          ...mcRaw,
          run_id: effectiveRunId,
          run_url: runUrl || null,
          branch: branch || 'main',
          git_sha: mcRaw.generator_sha || gitSha,
          short_sha: String(mcRaw.generator_sha || gitSha).slice(0, 8),
          timestamp_utc: mcTs,
        };
        fs.writeFileSync(path.join(outMcDir, 'latest.json'), JSON.stringify(mcPayload, null, 2) + '\n', 'utf8');
        mcUpdated = true;
        mcSuccessUtc = mcTs;
      }
    }
  }

  // Guard against late-arriving older runs overwriting newer latest.json (Date.parse chronological comparison)
  const existingLatest = existingLatestPre;
  const existingTs = String(existingLatest?.timestamp_utc || '');
  const isOlderLateArrival =
    !hasBloodInput ||
    Boolean(
      existingLatest &&
      existingTs &&
      isTimestampNewer(existingTs, timestampUtc) &&
      String(existingLatest.run_id || '') !== effectiveRunId
    );

  const finalLatest = isOlderLateArrival && existingLatest ? existingLatest : latestPayload;

  // Publish status tracking: distinguish last_success_utc vs last_failure_utc per dataset
  const prevStatus = existingDir ? safeReadJson(path.join(existingDir, 'data', 'publish_status.json'), null) : null;
  const publishStatus = {
    schema_version: 1,
    updated_utc: nowUtc,
    publish_run_id: effectiveRunId,
    publish_run_url: runUrl || null,
    publish_branch: branch || 'main',
    official_blood: {
      status: bloodFailed ? 'FAILED_PRESERVED_LAST_GOOD' : 'OK',
      last_success_utc: hasBloodInput ? String(finalLatest.timestamp_utc || timestampUtc) : (prevStatus?.official_blood?.last_success_utc || existingTs || null),
      last_failure_utc: bloodFailed ? nowUtc : (prevStatus?.official_blood?.last_failure_utc || null),
      preserved_last_good: Boolean(bloodFailed && existingLatest),
    },
    mooncakes: {
      status: mooncakesFailed
        ? 'FAILED_PRESERVED_LAST_GOOD'
        : mcPreservedNewer
          ? 'PRESERVED_NEWER'
          : hasMcInput
            ? 'OK'
            : existingMcLatest
              ? 'PRESERVED_EXISTING'
              : 'NOT_MEASURED',
      last_success_utc: mcUpdated
        ? mcSuccessUtc
        : (prevStatus?.mooncakes?.last_success_utc || existingMcLatest?.timestamp_utc || null),
      last_failure_utc: mooncakesFailed ? nowUtc : (prevStatus?.mooncakes?.last_failure_utc || null),
      preserved_last_good: Boolean(mooncakesFailed && existingMcLatest),
    },
  };

  fs.writeFileSync(path.join(dataDir, 'latest.json'), JSON.stringify(finalLatest, null, 2) + '\n', 'utf8');
  fs.writeFileSync(path.join(dataDir, 'history.json'), JSON.stringify(cappedHistory, null, 2) + '\n', 'utf8');
  fs.writeFileSync(path.join(dataDir, 'publish_status.json'), JSON.stringify(publishStatus, null, 2) + '\n', 'utf8');

  return {
    outDir,
    run_id: effectiveRunId,
    git_sha: gitSha,
    history_count: cappedHistory.length,
    latest_preserved_newer: Boolean(isOlderLateArrival),
    mooncakes_updated: mcUpdated,
    mooncakes_preserved_newer: mcPreservedNewer,
    publish_status: publishStatus,
    latest_path: path.join(dataDir, 'latest.json'),
    history_path: path.join(dataDir, 'history.json'),
    publish_status_path: path.join(dataDir, 'publish_status.json'),
    run_snapshot_path: path.join(runsDir, `${gitSha}.json`),
  };
}

function parseCliArgs(argv) {
  const opts = {
    inputPath: '',
    outDir: '',
    existingDir: null,
    siteSrcDir: path.join(REPO_ROOT, 'bench', 'site'),
    mooncakesInputPath: null,
    bloodFailed: false,
    mooncakesFailed: false,
    failureUtc: null,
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
    else if (a === '--mooncakes-input') opts.mooncakesInputPath = path.resolve(argv[++i]);
    else if (a === '--blood-failed') opts.bloodFailed = true;
    else if (a === '--mooncakes-failed') opts.mooncakesFailed = true;
    else if (a === '--failure-utc') opts.failureUtc = argv[++i];
    else if (a === '--max-history') opts.maxHistory = Number(argv[++i]);
    else if (a === '--run-id') opts.runId = argv[++i];
    else if (a === '--run-url') opts.runUrl = argv[++i];
    else if (a === '--branch') opts.branch = argv[++i];
    else throw new Error(`Unknown option: ${a}`);
  }
  if ((!opts.inputPath && !opts.existingDir) || !opts.outDir) {
    throw new Error('Usage: build_bench_site.mjs --input <results.json> --out <site_dir> [--existing-dir <dir>] [--mooncakes-input <mc.json>] [--run-id <id>] [--run-url <url>] [--branch <name>] [--max-history 200]');
  }
  return opts;
}

const isDirect = process.argv[1] && path.resolve(process.argv[1]) === path.resolve(fileURLToPath(import.meta.url));
if (isDirect) {
  const opts = parseCliArgs(process.argv);
  const res = buildBenchSite(opts);
  console.log(`BUILD_BENCH_SITE status=PASS run_id=${res.run_id} sha=${res.git_sha.slice(0, 8)} history=${res.history_count} out=${res.outDir}`);
}
