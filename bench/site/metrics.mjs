// Pure benchmark metric, verification, and history-compatibility functions.
// Shared between bench/site/app.js, scripts/build_bench_site.mjs, and unit tests.

export function isPosNum(v) {
  return typeof v === 'number' && Number.isFinite(v) && v > 0;
}

export function isNonNegNum(v) {
  return typeof v === 'number' && Number.isFinite(v) && v >= 0;
}

/**
 * Speed ratio (%): baseline_ms / bmoon_ms * 100.
 * > 100% means bmoon is faster than baseline.
 */
export function computeSpeedRatioPct(baselineMs, bmoonMs) {
  if (!isPosNum(baselineMs) || !isPosNum(bmoonMs)) return null;
  return (baselineMs / bmoonMs) * 100;
}

/**
 * Time ratio (x): subject_ms / reference_ms.
 * Inverse of speed ratio; > 1.0x means subject took longer than reference.
 * Kept strictly separate from speed ratio (%) to prevent unit mixing.
 */
export function computeTimeRatio(subjectMs, referenceMs) {
  if (!isPosNum(subjectMs) || !isPosNum(referenceMs)) return null;
  return subjectMs / referenceMs;
}

export function geomean(values) {
  const valid = (values || []).filter(isPosNum);
  if (valid.length === 0) return null;
  let logSum = 0;
  for (const v of valid) {
    logSum += Math.log(v);
  }
  return Math.exp(logSum / valid.length);
}

/**
 * Separates semantic correctness from speed comparison.
 * Any non-PASS status or verification mismatch disqualifies speed ranking.
 */
export function checkWorkloadVerification(workload) {
  if (!workload || typeof workload !== 'object') {
    return { verified: false, reason: 'missing_workload' };
  }
  const status = String(workload.status || 'UNKNOWN').toUpperCase();
  if (status !== 'PASS') {
    return { verified: false, reason: `status_${status.toLowerCase()}` };
  }
  const v = workload.verification;
  if (v && typeof v === 'object') {
    if (v.seed1_all_match === false) {
      return { verified: false, reason: 'seed1_mismatch' };
    }
    if (v.seed42_all_match === false) {
      return { verified: false, reason: 'seed42_mismatch' };
    }
    if (v.boundary_all_match === false) {
      return { verified: false, reason: 'boundary_mismatch' };
    }
    if (v.negative_control_seed1_ne_seed42 === false) {
      return { verified: false, reason: 'negative_control_failed' };
    }
    if (v.outputs_match === false || v.all_match === false) {
      return { verified: false, reason: 'output_mismatch' };
    }
  }
  return { verified: true, reason: null };
}

/**
 * Official Blood v0.0.28 vs bmoon native comparison.
 * Uses abba_blood_vs_bmoon.bmoon_native_paired_median_ms (never targets.bmoon_native.median_ms)
 * and computes ratio before rounding.
 * If paired ABBA data is missing (legacy data), falls back only to stored ratio with
 * ratio_source='stored_legacy_ratio' and leaves paired timings as null.
 */
export function evaluateOfficialBloodWorkload(name, workload) {
  const ver = checkWorkloadVerification(workload);
  if (!ver.verified) {
    return {
      name,
      category: workload?.category || name,
      verified: false,
      verification_reason: ver.reason,
      paired: false,
      blood_ms: null,
      bmoon_paired_ms: null,
      speed_ratio_pct: null,
      time_ratio_x: null,
      ratio_source: 'excluded_mismatch',
      samples_per_side: null,
      negative_control_ok: workload?.verification?.negative_control_seed1_ne_seed42 === undefined ? null : Boolean(workload.verification.negative_control_seed1_ne_seed42),
    };
  }

  const abba = workload.abba_blood_vs_bmoon;
  const hasPaired =
    abba &&
    typeof abba === 'object' &&
    isPosNum(abba.blood_median_ms) &&
    isPosNum(abba.bmoon_native_paired_median_ms);

  if (hasPaired) {
    const bloodMs = abba.blood_median_ms;
    const bmoonPairedMs = abba.bmoon_native_paired_median_ms;
    const samplesPerSide = Array.isArray(abba.order)
      ? Math.floor(abba.order.length / 2)
      : (workload.targets?.blood_native?.count ?? null);
    return {
      name,
      category: workload.category || name,
      verified: true,
      verification_reason: null,
      paired: true,
      blood_ms: bloodMs,
      bmoon_paired_ms: bmoonPairedMs,
      speed_ratio_pct: computeSpeedRatioPct(bloodMs, bmoonPairedMs),
      time_ratio_x: computeTimeRatio(bmoonPairedMs, bloodMs),
      ratio_source: 'abba_paired',
      samples_per_side: samplesPerSide,
      negative_control_ok: Boolean(workload.verification?.negative_control_seed1_ne_seed42),
    };
  }

  // Legacy fallback: do NOT substitute targets.bmoon_native.median_ms
  const storedPct = workload.ratios?.blood_over_bmoon_native_pct;
  const hasStored = isPosNum(storedPct);
  return {
    name,
    category: workload.category || name,
    verified: true,
    verification_reason: null,
    paired: false,
    blood_ms: null,
    bmoon_paired_ms: null,
    speed_ratio_pct: hasStored ? storedPct : null,
    time_ratio_x: null,
    ratio_source: hasStored ? 'stored_legacy_ratio' : 'missing',
    samples_per_side: null,
    negative_control_ok: Boolean(workload.verification?.negative_control_seed1_ne_seed42),
  };
}

export function summarizeOfficialBlood(run) {
  const workloads = run?.workloads || {};
  const rows = Object.entries(workloads).map(([name, w]) =>
    evaluateOfficialBloodWorkload(name, w),
  );
  const verifiedRows = rows.filter((r) => r.verified);
  const ratioValues = verifiedRows.map((r) => r.speed_ratio_pct).filter(isPosNum);
  const timeValues = verifiedRows.map((r) => r.time_ratio_x).filter(isPosNum);

  const fasterCount = ratioValues.filter((v) => v > 100).length;
  const slowerCount = ratioValues.filter((v) => v < 100).length;
  const equalCount = ratioValues.filter((v) => v === 100).length;
  const pairedCount = verifiedRows.filter((r) => r.paired).length;
  const legacyRatioCount = verifiedRows.filter((r) => r.ratio_source === 'stored_legacy_ratio').length;
  const excludedCount = rows.filter((r) => !r.verified).length;

  const minRatio = ratioValues.length > 0 ? Math.min(...ratioValues) : null;
  const maxRatio = ratioValues.length > 0 ? Math.max(...ratioValues) : null;

  return {
    rows,
    total_count: rows.length,
    verified_count: verifiedRows.length,
    excluded_count: excludedCount,
    paired_count: pairedCount,
    legacy_ratio_count: legacyRatioCount,
    faster_count: fasterCount,
    slower_count: slowerCount,
    equal_count: equalCount,
    geomean_speed_ratio_pct: geomean(ratioValues),
    geomean_time_ratio_x: geomean(timeValues),
    min_speed_ratio_pct: minRatio,
    max_speed_ratio_pct: maxRatio,
  };
}

/**
 * Reference-only handwritten MoonBit comparison (#46 bundled sample, non-independent).
 */
export function evaluateHandwrittenReference(run) {
  const workloads = run?.workloads || {};
  const rows = Object.entries(workloads).map(([name, w]) => {
    const ver = checkWorkloadVerification(w);
    if (!ver.verified) {
      return {
        name,
        verified: false,
        verification_reason: ver.reason,
        handwritten_ms: null,
        bmoon_native_ms: null,
        speed_ratio_pct: null,
        time_ratio_x: null,
      };
    }
    const hwMs = w.targets?.handwritten_native?.median_ms;
    const bmMs = w.targets?.bmoon_native?.median_ms;
    return {
      name,
      verified: true,
      verification_reason: null,
      handwritten_ms: isPosNum(hwMs) ? hwMs : null,
      bmoon_native_ms: isPosNum(bmMs) ? bmMs : null,
      speed_ratio_pct: computeSpeedRatioPct(hwMs, bmMs),
      time_ratio_x: computeTimeRatio(bmMs, hwMs),
    };
  });
  const ratioValues = rows.filter((r) => r.verified).map((r) => r.speed_ratio_pct).filter(isPosNum);
  return {
    rows,
    geomean_speed_ratio_pct: geomean(ratioValues),
  };
}

/**
 * Multi-target breakdown (bmoon_native vs bmoon_wasm_gc vs bmoon_js).
 * Computes time ratio vs bmoon_native (x, lower is faster) separately from speed ratio (%).
 */
export function evaluateTargetBreakdown(run, metric = 'median_ms') {
  const workloads = run?.workloads || {};
  const rows = Object.entries(workloads).map(([name, w]) => {
    const ver = checkWorkloadVerification(w);
    const t = w.targets || {};
    const nativeVal = t.bmoon_native?.[metric];
    const wasmVal = t.bmoon_wasm_gc?.[metric];
    const jsVal = t.bmoon_js?.[metric];

    if (!ver.verified) {
      return {
        name,
        verified: false,
        verification_reason: ver.reason,
        bmoon_native: null,
        bmoon_wasm_gc: null,
        bmoon_js: null,
        wasm_gc_time_ratio_x: null,
        js_time_ratio_x: null,
      };
    }

    return {
      name,
      verified: true,
      verification_reason: null,
      bmoon_native: isNonNegNum(nativeVal) ? nativeVal : null,
      bmoon_wasm_gc: isNonNegNum(wasmVal) ? wasmVal : null,
      bmoon_js: isNonNegNum(jsVal) ? jsVal : null,
      wasm_gc_time_ratio_x: computeTimeRatio(wasmVal, nativeVal),
      js_time_ratio_x: computeTimeRatio(jsVal, nativeVal),
    };
  });

  const verified = rows.filter((r) => r.verified);
  return {
    rows,
    geomean_wasm_gc_time_ratio_x: geomean(verified.map((r) => r.wasm_gc_time_ratio_x).filter(isPosNum)),
    geomean_js_time_ratio_x: geomean(verified.map((r) => r.js_time_ratio_x).filter(isPosNum)),
  };
}

/**
 * Detects whether optimization ON vs OFF dual measurements are present.
 * Only returns true when both ON and OFF have valid measured workloads.
 */
export function hasOptimizationOnOffData(run) {
  const opt = run?.optimization_comparison;
  if (!opt || typeof opt !== 'object') return false;
  const on = opt.opt_on;
  const off = opt.opt_off;
  if (!on || !off || typeof on !== 'object' || typeof off !== 'object') return false;
  const onKeys = Object.keys(on).filter((k) => isPosNum(on[k]?.median_ms));
  const offKeys = Object.keys(off).filter((k) => isPosNum(off[k]?.median_ms));
  return onKeys.length > 0 && offKeys.length > 0 && onKeys.some((k) => offKeys.includes(k));
}

export function normalizeMoonVersion(raw) {
  if (!raw || typeof raw !== 'string') return null;
  const firstLine = raw.split(/\r?\n/)[0]?.trim() || '';
  return firstLine || null;
}

/**
 * Extracts the comparability signature for a history entry.
 * Two points may be connected by a line ONLY when all condition fields match.
 */
export function extractHistoryCondition(entry) {
  if (!entry || typeof entry !== 'object') {
    return {
      comparison_target: null,
      input_hash: null,
      target: null,
      mode: null,
      method: null,
      cpu_model: null,
      toolchain_version: null,
    };
  }
  const c = entry.condition && typeof entry.condition === 'object' ? entry.condition : entry;
  return {
    comparison_target: c.comparison_target || null,
    input_hash: c.input_hash || null,
    target: c.target || null,
    mode: c.mode || entry.mode || null,
    method: c.method || null,
    cpu_model: c.cpu_model || null,
    toolchain_version: c.toolchain_version || null,
  };
}

const CONDITION_FIELDS = [
  'comparison_target',
  'input_hash',
  'target',
  'mode',
  'method',
  'cpu_model',
  'toolchain_version',
];

export function diffHistoryConditions(a, b) {
  const ca = extractHistoryCondition(a);
  const cb = extractHistoryCondition(b);
  const diffs = [];
  for (const key of CONDITION_FIELDS) {
    const va = ca[key];
    const vb = cb[key];
    // Missing/null condition metadata is treated as non-comparable to avoid false continuity
    if (!va || !vb || va !== vb) {
      diffs.push(key);
    }
  }
  return diffs;
}

export function isHistoryComparable(a, b) {
  return diffHistoryConditions(a, b).length === 0;
}

/**
 * Builds chart segments for history trend lines.
 * - Never plots missing/null/NaN values as 0.
 * - Connects consecutive valid points ONLY when all condition fields match.
 * - Records condition break metadata between adjacent valid points.
 */
export function buildHistorySegments(history, valueExtractor) {
  const items = Array.isArray(history) ? history : [];
  const points = [];
  const segments = [];
  const breaks = [];

  let currentSegment = [];
  let prevValidEntry = null;
  let prevValidIndex = -1;

  for (let i = 0; i < items.length; i++) {
    const entry = items[i];
    const val = valueExtractor(entry);
    const valid = typeof val === 'number' && Number.isFinite(val) && val > 0;
    const pt = { index: i, value: valid ? val : null, entry, valid };
    points.push(pt);

    if (!valid) {
      if (currentSegment.length > 0) {
        segments.push(currentSegment);
        currentSegment = [];
      }
      prevValidEntry = null;
      prevValidIndex = -1;
      continue;
    }

    if (prevValidEntry) {
      const diffs = diffHistoryConditions(prevValidEntry, entry);
      if (diffs.length > 0) {
        if (currentSegment.length > 0) {
          segments.push(currentSegment);
          currentSegment = [];
        }
        breaks.push({
          from_index: prevValidIndex,
          to_index: i,
          reasons: diffs,
        });
      }
    }

    currentSegment.push(pt);
    prevValidEntry = entry;
    prevValidIndex = i;
  }

  if (currentSegment.length > 0) {
    segments.push(currentSegment);
  }

  return { points, segments, breaks };
}

/**
 * One verified pair row for the Mooncakes overview table/plot.
 * Speed Ratio (%) = Mooncakes median / bmoon median * 100 (>100% = bmoon faster).
 * Time Ratio (x) = bmoon median / Mooncakes median (<1.00x = bmoon faster).
 */
export function evaluateMooncakesPairRow(pair) {
  const p = pair && typeof pair === 'object' ? pair : {};
  const c = Array.isArray(p.cases) && p.cases[0] ? p.cases[0] : null;
  const verified = Boolean(p.verified) && String(p.status || '').toUpperCase() === 'PASS' && c !== null && Boolean(c.verified);
  const bmoonMs = verified ? (isPosNum(c.bmoon_median_ms) ? c.bmoon_median_ms : null) : null;
  const mooncakesMs = verified ? (isPosNum(c.mooncakes_median_ms) ? c.mooncakes_median_ms : null) : null;
  const speed = verified && isPosNum(p.speed_ratio_pct) ? p.speed_ratio_pct : (verified && isPosNum(c.speed_ratio_pct) ? c.speed_ratio_pct : null);
  const time = verified && isPosNum(p.time_ratio_x) ? p.time_ratio_x : (verified && isPosNum(c.time_ratio_x) ? c.time_ratio_x : null);
  return {
    id: p.id || c?.name || 'unknown',
    domain: p.domain || '',
    label: p.domain || p.bmoon_module || p.id || 'unknown',
    bmoon_package: p.bmoon_module || '',
    mooncakes_package: p.mooncakes_package || '',
    version: p.mooncakes_version || '',
    status: String(p.status || (verified ? 'PASS' : 'MISMATCH')),
    verified,
    speed_ratio_pct: speed,
    time_ratio_x: time,
    bmoon_ms: bmoonMs,
    mooncakes_ms: mooncakesMs,
    samples_per_side: c?.samples_per_side ?? p.samples_per_side ?? null,
    iters: p.iters ?? null,
    workload: c?.name || p.workload_label || p.id || '',
  };
}

/**
 * Aggregate summary for the Mooncakes overview KPIs. Only verified PASS rows contribute
 * to geomean ratios; excluded/mismatched rows are counted separately and never ranked.
 */
export function summarizeMooncakes(mc) {
  const pairs = Array.isArray(mc?.pairs) ? mc.pairs : [];
  const rows = pairs.map(evaluateMooncakesPairRow);
  const verifiedRows = rows.filter((r) => r.verified && isPosNum(r.speed_ratio_pct));
  const speedValues = verifiedRows.map((r) => r.speed_ratio_pct);
  const timeValues = verifiedRows.map((r) => r.time_ratio_x).filter(isPosNum);
  const faster = speedValues.filter((v) => v > 100).length;
  const slower = speedValues.filter((v) => v < 100).length;
  const equal = speedValues.filter((v) => v === 100).length;
  return {
    rows,
    total_count: rows.length,
    verified_count: verifiedRows.length,
    excluded_count: rows.length - verifiedRows.length,
    bmoon_faster_count: faster,
    bmoon_slower_count: slower,
    equal_count: equal,
    geomean_speed_ratio_pct: geomean(speedValues),
    geomean_time_ratio_x: geomean(timeValues),
    min_speed_ratio_pct: speedValues.length ? Math.min(...speedValues) : null,
    max_speed_ratio_pct: speedValues.length ? Math.max(...speedValues) : null,
  };
}
