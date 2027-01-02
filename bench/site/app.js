import {
  buildHistorySegments,
  evaluateHandwrittenReference,
  evaluateTargetBreakdown,
  hasOptimizationOnOffData,
  isPosNum,
  summarizeOfficialBlood,
  summarizeMooncakes,
} from './metrics.mjs';

const SVG_NS = 'http://www.w3.org/2000/svg';
const VALID_VIEWS = ['blood', 'mooncakes', 'targets', 'history'];
const VALID_METRICS = ['median_ms', 'p95_ms', 'peak_rss_mib'];

const I18N = {
  en: {
    skip_to_content: 'Skip to main content',
    eyebrow: 'f4ah6o/bmoon · Zero-CDN Static Benchmark Dashboard',
    title: 'bmoon Performance Benchmarks',
    tab_blood: 'Official Blood',
    tab_mooncakes: 'Mooncakes',
    tab_targets: 'By Target',
    tab_history: 'History',
    label_snapshot: 'Run Snapshot',
    label_metric: 'Metric',
    metric_median: 'Execution Median (ms)',
    metric_p95: 'Execution p95 (ms)',
    metric_rss: 'Peak RSS (MiB)',
    theme_dark: 'Dark',
    theme_light: 'Light',
    blood_plot_title: 'Official Blood vs bmoon native — Speed Ratio (ABBA Paired)',
    blood_plot_hint: 'Speed Ratio (%) = Blood paired median ÷ bmoon paired median × 100. Dashed line = 100% parity; right of 100% = bmoon faster.',
    blood_table_title: 'Official Blood ABBA Paired Details',
    blood_table_hint: 'Correctness verification is shown separately from speed ratios. Mismatched workloads are excluded from speed ranking.',
    col_workload: 'Workload',
    col_correctness: 'Correctness',
    col_neg_ctrl: 'Seed 1≠42',
    col_blood_ms: 'Blood paired (ms)',
    col_bmoon_ms: 'bmoon paired (ms)',
    col_speed_pct: 'Speed Ratio (%)',
    col_time_x: 'Time Ratio (×)',
    col_source: 'Ratio Source',
    opt_title: 'Optimization ON vs OFF (Paired)',
    opt_hint: 'Shown only when both optimization-on and optimization-off measurements exist in the selected run.',
    col_opt_off: 'Opt OFF (ms)',
    col_opt_on: 'Opt ON (ms)',
    ref_handwritten_title: 'Reference · Bundled Sample (#46-derived, non-independent) — Handwritten MoonBit',
    ref_handwritten_note: 'Handwritten MoonBit implementations bundled in PR #46 are authored in this repository and are not an independent third-party baseline. Shown for reference only.',
    col_hw_ms: 'Handwritten (ms)',
    col_bmoon_native_ms: 'bmoon native (ms)',
    targets_plot_title: 'bmoon Targets Relative to bmoon native (Time / Resource Ratio)',
    targets_plot_hint: 'Time/Resource Ratio (×) = target ÷ bmoon native. Dashed line = 1.00× (bmoon native); smaller is lower latency / lower memory.',
    targets_table_title: 'Per-Workload Target Measurements',
    col_wasm_ratio: 'wasm-gc ÷ native (×)',
    col_js_ratio: 'js ÷ native (×)',
    build_table_title: 'Build Time & Artifact Size',
    build_table_hint: 'Single unified binary / module containing all workloads',
    col_target: 'Target',
    col_status: 'Status',
    col_transpile_ms: 'Transpile (ms)',
    col_build_ms: 'Compile/Build (ms)',
    col_size_kib: 'Artifact Size (KiB)',
    col_flags: 'Flags',
    history_chart_title: 'Official Blood Speed Ratio Trend (%)',
    history_table_title: 'Recorded Runs',
    col_timestamp: 'Measured (UTC)',
    col_commit: 'Commit',
    col_mode: 'Mode',
    col_cpu: 'CPU',
    col_run: 'Run',
    methodology_title: 'Methodology, ABBA Definition, Sources & Raw JSON',
    kpi_blood_speed: 'Official Blood Speed Ratio (Geomean)',
    kpi_blood_speed_sub: 'Blood ÷ bmoon × 100 (>100% = bmoon faster)',
    kpi_blood_time: 'Official Blood Time Ratio (Geomean)',
    kpi_blood_time_sub: 'bmoon ÷ Blood (<1.00× = bmoon faster)',
    kpi_correctness: 'Correctness Verification',
    kpi_correctness_sub: 'Separated from speed ranking (seed=1, 42, boundary, 1≠42)',
    kpi_paired: 'ABBA Paired Workloads',
    kpi_paired_sub: 'Same-pair Blood & bmoon medians',
    kpi_wasm_ratio: 'wasm-gc ÷ native (Geomean)',
    kpi_wasm_ratio_sub: 'Time/resource ratio (lower is better)',
    kpi_js_ratio: 'js ÷ native (Geomean)',
    kpi_js_ratio_sub: 'Time/resource ratio (lower is better)',
    stale_snapshot_badge: 'HISTORICAL SNAPSHOT',
    stale_snapshot_msg: (selSha, selDate, latestSha, latestDate) =>
      `Viewing historical snapshot ${selSha} (${selDate}). Latest published main run is ${latestSha} (${latestDate}).`,
    stale_age_msg: (sha, date) =>
      `Latest published measurement is from ${date} (commit ${sha}). Verify against current main before citing.`,
    summary_blood: (s, sha, date) => {
      const gm = isPosNum(s.geomean_speed_ratio_pct) ? `${s.geomean_speed_ratio_pct.toFixed(1)}%` : 'N/A';
      const min = isPosNum(s.min_speed_ratio_pct) ? `${s.min_speed_ratio_pct.toFixed(1)}%` : 'N/A';
      const max = isPosNum(s.max_speed_ratio_pct) ? `${s.max_speed_ratio_pct.toFixed(1)}%` : 'N/A';
      return `Commit ${sha} (${date}): bmoon native verified ${s.verified_count}/${s.total_count} workloads. Geomean speed vs Official Blood v0.0.28 is ${gm} (range ${min}–${max}; faster on ${s.faster_count}, slower on ${s.slower_count}).`;
    },
    subtitle_text: (sha, mode) =>
      `Auto-generated from measured run ${sha} (${mode}). Speed ratio = baseline ÷ bmoon × 100; correctness is reported separately.`,
    source_abba_paired: 'ABBA paired',
    source_stored_legacy_ratio: 'Stored legacy ratio (pair missing)',
    source_excluded_mismatch: 'Excluded (mismatch)',
    source_missing: 'Missing',
    legend_faster: 'bmoon faster (>100%)',
    legend_slower: 'bmoon slower (<100%)',
    legend_legacy: 'Legacy stored ratio',
    legend_parity: '100% parity',
    history_hint: 'Lines connect consecutive runs ONLY when comparison target, input hash, target, mode, method, CPU, and toolchain all match. Missing values are never plotted as 0.',
    history_count: (n) => `${n} run(s) recorded (max 200)`,
    history_breaks: (n) => `${n} condition break(s) detected (lines disconnected where CPU, mode, input hash, or toolchain changed).`,
    mooncakes_empty_title: 'Mooncakes Practical Benchmarks',
    mooncakes_empty_body: 'No Mooncakes dataset (data/mooncakes/latest.json) is published in this snapshot yet. Pairwise comparisons (blood-browser generated modules vs Mooncakes libraries) will appear here automatically once measured.',
    mooncakes_summary: (nPairs, nExcluded, sha, date) =>
      `Commit ${sha} (${date}): ${nPairs} independent pairwise comparison(s) measured (blood-browser-js compat mode vs Mooncakes libraries, Native release). ${nExcluded} candidate(s) excluded or deferred with reason. No aggregate score is computed across domains.`,
    mooncakes_excluded_title: 'Excluded / Deferred Candidates (Not Measured)',
    mooncakes_col_candidate: 'Candidate Pair',
    mooncakes_col_status: 'Decision',
    mooncakes_col_reason: 'Reason',
    mooncakes_col_case: 'Case',
    mooncakes_col_ops: 'Ops / Batch',
    mooncakes_col_mc_ms: 'Mooncakes (ms)',
    mooncakes_col_bm_ms: 'bmoon (ms)',
    mooncakes_col_mc_ns: 'Mooncakes ns/op',
    mooncakes_col_bm_ns: 'bmoon ns/op',
    mooncakes_col_samples: 'Samples',
    empty_plot_msg: 'No verified measurements to plot.',
    empty_hist_msg: 'No historical Official Blood speed ratio points yet.',
    latest_prefix: 'Latest',
    mooncakes_no_aggregate_note: 'Each domain pair is evaluated independently. No overall or composite Mooncakes score is computed.',
    mc_overview_title: 'Mooncakes vs bmoon — Speed Ratio (ABBA Paired)',
    mc_overview_hint: 'Speed Ratio (%) = Mooncakes median ÷ bmoon median × 100. Dashed line = 100% parity; right of 100% = bmoon faster. Verified PASS pairs only.',
    mc_bars_title: 'Execution Median ms (shorter = faster)',
    mc_bars_hint: 'Per-domain median batch time for each implementation (native, release, interleaved ABBA).',
    mc_table_title: 'Overview — All Measured Pairs',
    mc_table_hint: 'Correctness is verified separately; MISMATCH rows are never ranked.',
    mc_detail_title: 'Per-Pair Details',
    mc_col_bmoon_ms: 'bmoon (ms)',
    mc_col_mooncakes_ms: 'Mooncakes (ms)',
    mc_col_workload_case: 'Workload',
    mc_bmoon_label: 'bmoon',
    mc_mooncakes_label: 'Mooncakes',
    mc_kpi_speed: 'Mooncakes Speed Ratio (Geomean)',
    mc_kpi_speed_sub: 'Mooncakes ÷ bmoon × 100 (>100% = bmoon faster)',
    mc_kpi_time: 'Mooncakes Time Ratio (Geomean)',
    mc_kpi_time_sub: 'bmoon ÷ Mooncakes (<1.00× = bmoon faster)',
    mc_kpi_faster: 'bmoon Faster Workloads',
    mc_kpi_faster_sub: 'of verified pairs',
    mc_kpi_verified: 'Correctness Verified',
    mc_kpi_verified_sub: 'PASS / measured pairs',
    mc_col_workload: 'Domain',
    footer: 'Generated automatically by scripts/build_bench_site.mjs in f4ah6o/bmoon. Zero external CDN dependencies.',
    method_formulas_h: 'Formulas & Metrics',
    method_abba_h: 'ABBA Interleaved Measurement',
    method_env_h: 'Selected Run Environment',
    method_data_h: 'Sources & Raw JSON',
    na: '—',
  },
  ja: {
    skip_to_content: 'メインコンテンツへ移動',
    eyebrow: 'f4ah6o/bmoon · ゼロCDN 静的ベンチマークダッシュボード',
    title: 'bmoon パフォーマンスベンチマーク',
    tab_blood: '公式 Blood',
    tab_mooncakes: 'Mooncakes',
    tab_targets: 'ターゲット別',
    tab_history: '履歴',
    label_snapshot: '測定スナップショット',
    label_metric: '指標',
    metric_median: '実行中央値 (ms)',
    metric_p95: '実行 p95 (ms)',
    metric_rss: 'ピーク RSS (MiB)',
    theme_dark: 'ダーク',
    theme_light: 'ライト',
    blood_plot_title: '公式 Blood vs bmoon native — 速度比（ABBA ペア実測）',
    blood_plot_hint: '速度比 (%) = 公式 Blood ペア中央値 ÷ bmoon ペア中央値 × 100。破線 = 100%（同等）、右側ほど bmoon が高速。',
    blood_table_title: '公式 Blood ABBA ペア詳細',
    blood_table_hint: '実行結果の一致検証は速度勝敗と分離して表示します。不一致ワークロードには速度比・勝敗を付けません。',
    col_workload: 'ワークロード',
    col_correctness: '結果一致',
    col_neg_ctrl: 'Seed 1≠42',
    col_blood_ms: 'Blood ペア (ms)',
    col_bmoon_ms: 'bmoon ペア (ms)',
    col_speed_pct: '速度比 (%)',
    col_time_x: '時間比 (×)',
    col_source: '比率出典',
    opt_title: '最適化 ON / OFF 比較（ペア実測）',
    opt_hint: '最適化 ON と OFF の両実測が存在するスナップショットでのみ表示します。',
    col_opt_off: '最適化 OFF (ms)',
    col_opt_on: '最適化 ON (ms)',
    ref_handwritten_title: '参考・同梱サンプル（#46 由来・非独立）— 手書き MoonBit',
    ref_handwritten_note: 'PR #46 で本リポジトリ内に同梱された手書き MoonBit 実装との比較です。独立した第三者比較ではないため参考値として分離しています。',
    col_hw_ms: '手書き (ms)',
    col_bmoon_native_ms: 'bmoon native (ms)',
    targets_plot_title: 'bmoon ターゲット別比較（bmoon native 比の時間・メモリ倍率）',
    targets_plot_hint: '時間/メモリ比 (×) = 各ターゲット ÷ bmoon native。破線 = 1.00×（native 基準）、小さいほど低遅延・省メモリ。',
    targets_table_title: 'ワークロード別ターゲット実測値',
    col_wasm_ratio: 'wasm-gc ÷ native (×)',
    col_js_ratio: 'js ÷ native (×)',
    build_table_title: 'ビルド時間・生成物サイズ',
    build_table_hint: '全ワークロードを含む単一バイナリ / モジュール',
    col_target: 'ターゲット',
    col_status: '状態',
    col_transpile_ms: '変換時間 (ms)',
    col_build_ms: 'ビルド時間 (ms)',
    col_size_kib: 'サイズ (KiB)',
    col_flags: 'フラグ',
    history_chart_title: '公式 Blood 速度比の推移 (%)',
    history_table_title: '測定履歴一覧',
    col_timestamp: '測定日時 (UTC)',
    col_commit: 'コミット',
    col_mode: 'モード',
    col_cpu: 'CPU',
    col_run: 'Run',
    methodology_title: '測定方法・ABBA 定義・ソース・生 JSON',
    kpi_blood_speed: '公式 Blood 速度比（幾何平均）',
    kpi_blood_speed_sub: 'Blood ÷ bmoon × 100（100%超で bmoon 高速）',
    kpi_blood_time: '公式 Blood 時間比（幾何平均）',
    kpi_blood_time_sub: 'bmoon ÷ Blood（1.00×未満で bmoon 高速）',
    kpi_correctness: '実行結果一致検証',
    kpi_correctness_sub: '速度勝敗と分離（seed=1, 42, 境界, 1≠42）',
    kpi_paired: 'ABBA ペア実測件数',
    kpi_paired_sub: '同一 ABBA ペアの Blood / bmoon 中央値',
    kpi_wasm_ratio: 'wasm-gc ÷ native（幾何平均）',
    kpi_wasm_ratio_sub: '時間/リソース比（小さいほど良好）',
    kpi_js_ratio: 'js ÷ native（幾何平均）',
    kpi_js_ratio_sub: '時間/リソース比（小さいほど良好）',
    stale_snapshot_badge: '過去スナップショット',
    stale_snapshot_msg: (selSha, selDate, latestSha, latestDate) =>
      `過去スナップショット ${selSha}（${selDate}）を表示中です。最新の公開実測は ${latestSha}（${latestDate}）です。`,
    stale_age_msg: (sha, date) =>
      `最新の公開実測は ${date}（コミット ${sha}）時点のデータです。最新 main と一致しているか確認してください。`,
    summary_blood: (s, sha, date) => {
      const gm = isPosNum(s.geomean_speed_ratio_pct) ? `${s.geomean_speed_ratio_pct.toFixed(1)}%` : 'N/A';
      const min = isPosNum(s.min_speed_ratio_pct) ? `${s.min_speed_ratio_pct.toFixed(1)}%` : 'N/A';
      const max = isPosNum(s.max_speed_ratio_pct) ? `${s.max_speed_ratio_pct.toFixed(1)}%` : 'N/A';
      return `コミット ${sha}（${date}）: 結果一致 ${s.verified_count}/${s.total_count} 件。公式 Blood v0.0.28 比の幾何平均速度比は ${gm}（範囲 ${min}〜${max}、bmoon 高速 ${s.faster_count} 件・低速 ${s.slower_count} 件）。`;
    },
    subtitle_text: (sha, mode) =>
      `選択実測 ${sha}（${mode}）から自動生成。速度比 = 比較先時間 ÷ bmoon時間 × 100。結果一致は速度勝敗と分離して表示。`,
    source_abba_paired: 'ABBA ペア実測',
    source_stored_legacy_ratio: '保存比率のみ（ペア欠損）',
    source_excluded_mismatch: '除外（結果不一致）',
    source_missing: '欠測',
    legend_faster: 'bmoon 高速 (>100%)',
    legend_slower: 'bmoon 低速 (<100%)',
    legend_legacy: '旧データ保存比率',
    legend_parity: '100% 基準線',
    history_hint: '比較対象・入力ハッシュ・ターゲット・モード・手法・CPU・ツールチェーンがすべて一致する連続点のみ線で接続します。欠測は 0 として描画しません。',
    history_count: (n) => `${n} 件記録（上限 200 件）`,
    history_breaks: (n) => `条件変更による切断箇所: ${n} 箇所（CPU・モード・入力ハッシュ・ツールチェーン変更時は線を非接続）。`,
    mooncakes_empty_title: 'Mooncakes 実用比較',
    mooncakes_empty_body: 'このスナップショットには Mooncakes 実用比較データ（data/mooncakes/latest.json）がまだ公開されていません。blood-browser 生成物 vs Mooncakes の用途別対比較が完了すると自動的に表示されます。',
    mooncakes_summary: (nPairs, nExcluded, sha, date) =>
      `コミット ${sha}（${date}）: 独立2実装の用途別対比較 ${nPairs} 組を実測（blood-browser-js 互換モード vs Mooncakes、Native release）。除外・保留候補 ${nExcluded} 件（理由明記）。用途横断の総合点は算出しません。`,
    mooncakes_excluded_title: '不成立・除外・保留候補（数値補完なし）',
    mooncakes_col_candidate: '候補ペア',
    mooncakes_col_status: '判定',
    mooncakes_col_reason: '除外・保留理由',
    mooncakes_col_case: 'ケース',
    mooncakes_col_ops: '操作数 / バッチ',
    mooncakes_col_mc_ms: 'Mooncakes (ms)',
    mooncakes_col_bm_ms: 'bmoon (ms)',
    mooncakes_col_mc_ns: 'Mooncakes ns/op',
    mooncakes_col_bm_ns: 'bmoon ns/op',
    mooncakes_col_samples: 'サンプル数',
    empty_plot_msg: 'プロット可能な検証済み測定値がありません。',
    empty_hist_msg: '公式 Blood 速度比の履歴ポイントがまだありません。',
    latest_prefix: '最新',
    mooncakes_no_aggregate_note: '各用途ペアを個別に比較します。Mooncakes 全体比や総合点は作成しません。',
    mc_overview_title: 'Mooncakes vs bmoon — 速度比 (ABBA 交互測定)',
    mc_overview_hint: '速度比 (%) = Mooncakes 中央値 ÷ bmoon 中央値 × 100。破線 = 100%（同速）、右が bmoon 高速。検証済み PASS ペアのみ。',
    mc_bars_title: '実行中央値 (ms) — 短いほど高速',
    mc_bars_hint: '各ドメインの中央値バッチ時間（native・release・ABBA 交互測定）。',
    mc_table_title: '概況 — 計測済み全ペア',
    mc_table_hint: '正しさは別途検証。MISMATCH 行は順位付けしません。',
    mc_detail_title: 'ペアごとの詳細',
    mc_col_bmoon_ms: 'bmoon (ms)',
    mc_col_mooncakes_ms: 'Mooncakes (ms)',
    mc_col_workload_case: 'ワークロード',
    mc_bmoon_label: 'bmoon',
    mc_mooncakes_label: 'Mooncakes',
    mc_kpi_speed: 'Mooncakes 速度比（幾何平均）',
    mc_kpi_speed_sub: 'Mooncakes ÷ bmoon × 100（>100% で bmoon 高速）',
    mc_kpi_time: 'Mooncakes 時間比（幾何平均）',
    mc_kpi_time_sub: 'bmoon ÷ Mooncakes（<1.00× で bmoon 高速）',
    mc_kpi_faster: 'bmoon が高速なワークロード',
    mc_kpi_faster_sub: '検証済みペアのうち',
    mc_kpi_verified: '正しさの検証',
    mc_kpi_verified_sub: 'PASS / 計測ペア数',
    mc_col_workload: 'ドメイン',
    footer: 'f4ah6o/bmoon の scripts/build_bench_site.mjs により自動生成。外部 CDN 依存なし。',
    method_formulas_h: '計算式と単位の分離',
    method_abba_h: 'ABBA 交互測定の定義',
    method_env_h: '選択スナップショットの実行環境',
    method_data_h: 'ソースと生 JSON',
    na: '—',
  },
};

function el(tag, attrs = {}, text = null) {
  const node = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) {
    if (v != null) node.setAttribute(k, String(v));
  }
  if (text != null) node.textContent = String(text);
  return node;
}

function svgEl(tag, attrs = {}, text = null) {
  const node = document.createElementNS(SVG_NS, tag);
  for (const [k, v] of Object.entries(attrs)) {
    if (v != null) node.setAttribute(k, String(v));
  }
  if (text != null) node.textContent = String(text);
  return node;
}

function fmtNum(v, digits = 2, suffix = '') {
  if (typeof v !== 'number' || !Number.isFinite(v)) return '—';
  return `${v.toFixed(digits)}${suffix}`;
}

function fmtDateUtc(ts) {
  if (!ts || typeof ts !== 'string') return '—';
  return ts.replace('T', ' ').replace(/\.\d+Z$/, ' UTC').replace(/Z$/, ' UTC');
}

function statusBadge(status) {
  const s = String(status || 'UNKNOWN').toUpperCase();
  const cls =
    s === 'PASS' || s === 'READY' || s === 'MATCH' || s === 'OK'
      ? 'badge pass'
      : s === 'BLOCKED' || s === 'EXCLUDED' || s === 'DEFERRED' || s === 'NOT_RUN' || s === 'WARN' || s === 'LEGACY'
        ? 'badge warn'
        : 'badge fail';
  return el('span', { class: cls }, s);
}

function deriveRepoUrlFromRunUrl(runUrl) {
  if (typeof runUrl !== 'string') return null;
  const idx = runUrl.indexOf('/actions/runs/');
  if (idx > 0) return runUrl.slice(0, idx);
  return null;
}

function detectInitialLang() {
  const params = new URLSearchParams(window.location.search);
  const qLang = params.get('lang');
  if (qLang === 'ja' || qLang === 'en') return qLang;
  try {
    const saved = window.localStorage.getItem('bmoon_bench_lang');
    if (saved === 'ja' || saved === 'en') return saved;
  } catch {
    // ignore storage errors
  }
  const navLangs = Array.isArray(navigator.languages) && navigator.languages.length > 0
    ? navigator.languages
    : [navigator.language || 'en'];
  for (const l of navLangs) {
    if (String(l).toLowerCase().startsWith('ja')) return 'ja';
  }
  return 'en';
}

function detectInitialTheme() {
  try {
    const saved = window.localStorage.getItem('bmoon_bench_theme');
    if (saved === 'dark' || saved === 'light') return saved;
  } catch {
    // ignore
  }
  return window.matchMedia && window.matchMedia('(prefers-color-scheme: light)').matches
    ? 'light'
    : 'dark';
}

function readInitialUrlState() {
  const params = new URLSearchParams(window.location.search);
  const view = VALID_VIEWS.includes(params.get('view')) ? params.get('view') : 'blood';
  const metric = VALID_METRICS.includes(params.get('metric')) ? params.get('metric') : 'median_ms';
  const run = params.get('run') || '__latest__';
  return { view, metric, run };
}

const state = {
  lang: 'en',
  theme: 'dark',
  view: 'blood',
  metric: 'median_ms',
  selectedRunKey: '__latest__',
  latest: null,
  current: null,
  history: [],
  mooncakes: null,
  publishStatus: null,
};

export function setMooncakesData(mc) {
  state.mooncakes = mc;
}

function t(key, ...args) {
  const dict = I18N[state.lang] || I18N.en;
  const val = dict[key] ?? I18N.en[key] ?? key;
  return typeof val === 'function' ? val(...args) : val;
}

function syncUrl() {
  const params = new URLSearchParams();
  params.set('view', state.view);
  params.set('lang', state.lang);
  if (state.selectedRunKey && state.selectedRunKey !== '__latest__') {
    params.set('run', state.selectedRunKey);
  }
  if (state.metric !== 'median_ms') {
    params.set('metric', state.metric);
  }
  const next = `${window.location.pathname}?${params.toString()}${window.location.hash || ''}`;
  window.history.replaceState(null, '', next);
}

function applyStaticI18n() {
  document.documentElement.lang = state.lang;
  for (const node of document.querySelectorAll('[data-i18n]')) {
    const key = node.getAttribute('data-i18n');
    const txt = t(key);
    if (typeof txt === 'string') node.textContent = txt;
  }
  document.getElementById('lang-en').setAttribute('aria-pressed', String(state.lang === 'en'));
  document.getElementById('lang-ja').setAttribute('aria-pressed', String(state.lang === 'ja'));
  document.getElementById('theme-toggle').textContent = state.theme === 'dark' ? t('theme_light') : t('theme_dark');
  document.getElementById('footer-text').textContent = t('footer');
}

function applyTheme() {
  document.documentElement.setAttribute('data-theme', state.theme);
  const btn = document.getElementById('theme-toggle');
  if (btn) btn.textContent = state.theme === 'dark' ? t('theme_light') : t('theme_dark');
}

function activateView(view, { focusTab = false } = {}) {
  if (!VALID_VIEWS.includes(view)) return;
  state.view = view;
  for (const v of VALID_VIEWS) {
    const tab = document.getElementById(`tab-${v}`);
    const panel = document.getElementById(`panel-${v}`);
    const active = v === view;
    if (tab) {
      tab.setAttribute('aria-selected', String(active));
      tab.setAttribute('tabindex', active ? '0' : '-1');
      if (active && focusTab) tab.focus();
    }
    if (panel) { panel.classList.toggle('hidden', !active); panel.hidden = !active; }
  }
  syncUrl();
}

function renderHeader(run) {
  const badge = document.getElementById('status-badge');
  const s = String(run.overall_status || 'UNKNOWN').toUpperCase();
  badge.className = s === 'PASS' ? 'badge pass' : 'badge fail';
  badge.textContent = `${s} (${run.mode || 'unknown'})`;

  const sha = run.git_sha || run.environment?.git_sha || 'unknown';
  const shortSha = sha.slice(0, 8);
  const ts = run.timestamp_utc || run.environment?.timestamp_utc || '';
  const dateText = fmtDateUtc(ts);
  const repoUrl = deriveRepoUrlFromRunUrl(run.run_url);

  document.getElementById('header-subtitle').textContent = t('subtitle_text', shortSha, run.mode || 'unknown');

  const metaCommit = document.getElementById('meta-commit');
  metaCommit.replaceChildren(document.createTextNode(`${t('col_commit')}: `));
  if (repoUrl && sha !== 'unknown') {
    metaCommit.append(el('a', { href: `${repoUrl}/commit/${encodeURIComponent(sha)}`, target: '_blank', rel: 'noopener noreferrer' }, shortSha));
  } else {
    metaCommit.append(el('code', {}, shortSha));
  }
  metaCommit.append(document.createTextNode(` · ${run.branch || 'main'}`));

  const metaRun = document.getElementById('meta-run');
  metaRun.replaceChildren(document.createTextNode(`${t('col_run')}: `));
  if (run.run_url) {
    metaRun.append(el('a', { href: run.run_url, target: '_blank', rel: 'noopener noreferrer' }, `#${run.run_id || 'link'}`));
  } else {
    metaRun.append(document.createTextNode(run.run_id ? `#${run.run_id}` : '—'));
  }

  document.getElementById('meta-updated').textContent = `${t('col_timestamp')}: ${dateText}`;
  const cpu = run.environment?.cpu_model || 'unknown CPU';
  document.getElementById('meta-env').textContent = `${t('col_cpu')}: ${cpu}`;

  // Stale / historical snapshot indicator
  const staleBadge = document.getElementById('stale-badge');
  const staleBanner = document.getElementById('stale-banner');
  const latestSha = state.latest?.git_sha || state.latest?.environment?.git_sha || '';
  const latestDate = fmtDateUtc(state.latest?.timestamp_utc || state.latest?.environment?.timestamp_utc || '');
  const isHistorical = Boolean(latestSha && sha && sha !== latestSha);

  if (isHistorical) {
    staleBadge.textContent = t('stale_snapshot_badge');
    staleBadge.classList.remove('hidden');
    staleBanner.textContent = t('stale_snapshot_msg', shortSha, dateText, latestSha.slice(0, 8), latestDate);
    staleBanner.classList.remove('hidden');
  } else {
    staleBadge.classList.add('hidden');
    staleBanner.classList.add('hidden');
  }
}

/**
 * Horizontal Dot Plot with a 100% (or 1.00x) vertical reference line.
 */
function renderHorizontalDotPlot(container, srContainer, {
  rows,
  referenceValue,
  formatValue,
  ariaLabel,
  getLabel,
  getValue,
  getColor,
  getTooltip,
}) {
  container.replaceChildren();
  if (srContainer) srContainer.replaceChildren();

  const validRows = rows.filter((r) => isPosNum(getValue(r)));
  if (validRows.length === 0) {
    container.append(el('p', { class: 'hint' }, t('empty_plot_msg')));
    return;
  }

  const values = validRows.map(getValue);
  const minRaw = Math.min(referenceValue * 0.65, ...values) - referenceValue * 0.14;
  const maxRaw = Math.max(referenceValue * 1.25, ...values);
  const minX = Math.max(0, Math.floor(minRaw / 10) * 10);
  const maxX = Math.ceil((maxRaw * 1.08) / 10) * 10;
  const span = Math.max(1, maxX - minX);

  const width = 920;
  const rowH = 38;
  const pad = { top: 24, right: 86, bottom: 38, left: 168 };
  const height = pad.top + pad.bottom + validRows.length * rowH;
  const plotW = width - pad.left - pad.right;
  const toX = (v) => pad.left + ((v - minX) / span) * plotW;

  const svg = svgEl('svg', {
    viewBox: `0 0 ${width} ${height}`,
    role: 'img',
    'aria-label': ariaLabel,
  });

  // Vertical grid ticks
  const tickCount = 5;
  for (let i = 0; i <= tickCount; i++) {
    const v = minX + (span * i) / tickCount;
    const x = toX(v);
    svg.append(svgEl('line', {
      x1: x, y1: pad.top, x2: x, y2: height - pad.bottom,
      stroke: 'var(--grid-line)', 'stroke-width': 1,
    }));
    svg.append(svgEl('text', {
      x, y: height - pad.bottom + 18,
      'text-anchor': 'middle', fill: 'var(--muted)', 'font-size': 11,
    }, formatValue(v)));
  }

  // Reference vertical line (100% or 1.00x)
  const refX = toX(referenceValue);
  svg.append(svgEl('line', {
    x1: refX, y1: pad.top - 6, x2: refX, y2: height - pad.bottom,
    stroke: 'var(--ref-line)', 'stroke-width': 2, 'stroke-dasharray': '5 4',
  }));
  svg.append(svgEl('text', {
    x: refX, y: pad.top - 10,
    'text-anchor': 'middle', fill: 'var(--text)', 'font-size': 11, 'font-weight': '700',
  }, formatValue(referenceValue)));

  // Rows
  validRows.forEach((r, idx) => {
    const y = pad.top + idx * rowH + rowH / 2;
    const val = getValue(r);
    const x = toX(val);
    const color = getColor(r);

    // Row guide line
    svg.append(svgEl('line', {
      x1: pad.left, y1: y, x2: width - pad.right, y2: y,
      stroke: 'var(--grid-line)', 'stroke-width': 1,
    }));
    // Stem from reference line to dot
    svg.append(svgEl('line', {
      x1: refX, y1: y, x2: x, y2: y,
      stroke: color, 'stroke-width': 3, opacity: 0.7,
    }));
    // Row label
    svg.append(svgEl('text', {
      x: pad.left - 12, y: y + 4,
      'text-anchor': 'end', fill: 'var(--text)', 'font-size': 12.5, 'font-weight': '600',
    }, getLabel(r)));
    // Dot
    const dot = svgEl('circle', {
      cx: x, cy: y, r: 6.5, fill: color, stroke: 'var(--surface)', 'stroke-width': 1.5,
    });
    dot.append(svgEl('title', {}, getTooltip(r)));
    svg.append(dot);
    // Value label
    const labelRight = x >= refX;
    svg.append(svgEl('text', {
      x: labelRight ? x + 10 : x - 10,
      y: y + 4,
      'text-anchor': labelRight ? 'start' : 'end',
      fill: 'var(--text)', 'font-size': 12, 'font-weight': '600',
    }, formatValue(val)));
  });

  container.append(svg);

  // Screen-reader accessible summary list
  if (srContainer) {
    const ul = el('ul');
    for (const r of validRows) {
      ul.append(el('li', {}, getTooltip(r)));
    }
    srContainer.append(ul);
  }
}

function renderOfficialBloodView(run) {
  const sum = summarizeOfficialBlood(run);
  const sha = (run.git_sha || run.environment?.git_sha || 'unknown').slice(0, 8);
  const date = fmtDateUtc(run.timestamp_utc || run.environment?.timestamp_utc || '');

  // Auto-generated summary strip
  document.getElementById('blood-summary-strip').textContent = t('summary_blood', sum, sha, date);

  // KPIs
  const grid = document.getElementById('blood-kpi-grid');
  grid.replaceChildren();
  const kpis = [
    {
      label: t('kpi_blood_speed'),
      value: fmtNum(sum.geomean_speed_ratio_pct, 1, '%'),
      sub: t('kpi_blood_speed_sub'),
    },
    {
      label: t('kpi_blood_time'),
      value: fmtNum(sum.geomean_time_ratio_x, 2, '×'),
      sub: t('kpi_blood_time_sub'),
    },
    {
      label: t('kpi_correctness'),
      value: `${sum.verified_count} / ${sum.total_count}`,
      sub: t('kpi_correctness_sub'),
    },
    {
      label: t('kpi_paired'),
      value: `${sum.paired_count} / ${sum.total_count}`,
      sub: t('kpi_paired_sub'),
    },
  ];
  for (const c of kpis) {
    const card = el('div', { class: 'kpi' });
    card.append(
      el('div', { class: 'kpi-label' }, c.label),
      el('div', { class: 'kpi-value' }, c.value),
      el('div', { class: 'kpi-sub' }, c.sub),
    );
    grid.append(card);
  }

  // Legend
  const legend = document.getElementById('blood-plot-legend');
  legend.replaceChildren();
  for (const item of [
    { color: 'var(--ok)', label: t('legend_faster') },
    { color: 'var(--c-blood)', label: t('legend_slower') },
    { color: 'var(--warn)', label: t('legend_legacy') },
  ]) {
    const span = el('span', { class: 'legend-item' });
    span.append(el('span', { class: 'legend-dot', style: `background:${item.color}` }), document.createTextNode(item.label));
    legend.append(span);
  }

  // Dot plot (100% reference vertical line)
  renderHorizontalDotPlot(
    document.getElementById('blood-dot-plot'),
    document.getElementById('blood-dot-plot-sr'),
    {
      rows: sum.rows.filter((r) => r.verified && isPosNum(r.speed_ratio_pct)),
      referenceValue: 100,
      formatValue: (v) => `${v.toFixed(1)}%`,
      ariaLabel: t('blood_plot_title'),
      getLabel: (r) => r.name,
      getValue: (r) => r.speed_ratio_pct,
      getColor: (r) =>
        r.ratio_source === 'stored_legacy_ratio'
          ? 'var(--warn)'
          : r.speed_ratio_pct >= 100
            ? 'var(--ok)'
            : 'var(--c-blood)',
      getTooltip: (r) =>
        `${r.name}: ${r.speed_ratio_pct.toFixed(1)}% (${r.paired ? `Blood ${r.blood_ms.toFixed(2)} ms / bmoon ${r.bmoon_paired_ms.toFixed(2)} ms` : t('source_stored_legacy_ratio')})`,
    },
  );

  // Detailed table
  const tbody = document.querySelector('#blood-table tbody');
  tbody.replaceChildren();
  for (const r of sum.rows) {
    const tr = el('tr');
    const tdVer = el('td');
    tdVer.append(statusBadge(r.verified ? 'PASS' : 'MISMATCH'));
    const tdNeg = el('td');
    tdNeg.append(r.negative_control_ok === null ? statusBadge('N/A') : statusBadge(r.negative_control_ok ? 'PASS' : 'FAIL'));
    const srcKey = `source_${r.ratio_source}`;
    tr.append(
      el('td', {}, r.name),
      tdVer,
      tdNeg,
      el('td', { class: 'num' }, fmtNum(r.blood_ms, 2)),
      el('td', { class: 'num' }, fmtNum(r.bmoon_paired_ms, 2)),
      el('td', { class: 'num' }, fmtNum(r.speed_ratio_pct, 1, '%')),
      el('td', { class: 'num' }, fmtNum(r.time_ratio_x, 2, '×')),
      el('td', {}, t(srcKey)),
    );
    tbody.append(tr);
  }

  // Conditional Opt ON vs OFF card
  const optCard = document.getElementById('opt-comparison-card');
  if (hasOptimizationOnOffData(run)) {
    optCard.classList.remove('hidden');
    const optTbody = document.querySelector('#opt-table tbody');
    optTbody.replaceChildren();
    const { opt_on, opt_off } = run.optimization_comparison;
    for (const name of Object.keys(opt_on)) {
      const onMs = opt_on[name]?.median_ms;
      const offMs = opt_off[name]?.median_ms;
      if (!isPosNum(onMs) || !isPosNum(offMs)) continue;
      const spd = (offMs / onMs) * 100;
      const tr = el('tr');
      tr.append(
        el('td', {}, name),
        el('td', { class: 'num' }, fmtNum(offMs, 2)),
        el('td', { class: 'num' }, fmtNum(onMs, 2)),
        el('td', { class: 'num' }, fmtNum(spd, 1, '%')),
        el('td', { class: 'num' }, fmtNum(onMs / offMs, 2, '×')),
      );
      optTbody.append(tr);
    }
  } else {
    optCard.classList.add('hidden');
  }

  // Reference handwritten MoonBit (#46 bundled sample, non-independent)
  const hw = evaluateHandwrittenReference(run);
  document.getElementById('ref-handwritten-badge').textContent =
    isPosNum(hw.geomean_speed_ratio_pct) ? `Geomean ${hw.geomean_speed_ratio_pct.toFixed(1)}%` : 'N/A';
  const hwTbody = document.querySelector('#handwritten-table tbody');
  hwTbody.replaceChildren();
  for (const r of hw.rows) {
    const tr = el('tr');
    const tdVer = el('td');
    tdVer.append(statusBadge(r.verified ? 'PASS' : 'MISMATCH'));
    tr.append(
      el('td', {}, r.name),
      tdVer,
      el('td', { class: 'num' }, fmtNum(r.handwritten_ms, 2)),
      el('td', { class: 'num' }, fmtNum(r.bmoon_native_ms, 2)),
      el('td', { class: 'num' }, fmtNum(r.speed_ratio_pct, 1, '%')),
      el('td', { class: 'num' }, fmtNum(r.time_ratio_x, 2, '×')),
    );
    hwTbody.append(tr);
  }
}

export function renderMooncakesView() {
  const strip = document.getElementById('mooncakes-summary-strip');
  const container = document.getElementById('mooncakes-content');
  container.replaceChildren();

  const mc = state.mooncakes;
  if (!mc || !Array.isArray(mc.pairs) || mc.pairs.length === 0) {
    strip.textContent = t('mooncakes_no_aggregate_note');
    const card = el('section', { class: 'card' });
    card.append(
      el('h2', {}, t('mooncakes_empty_title')),
      el('p', { class: 'hint' }, t('mooncakes_empty_body')),
    );
    container.append(card);
    return;
  }

  const sha = (mc.git_sha || mc.environment?.git_sha || 'unknown').slice(0, 8);
  const date = fmtDateUtc(mc.timestamp_utc || mc.environment?.timestamp_utc || '');
  const excluded = [...(Array.isArray(mc.excluded_candidates) ? mc.excluded_candidates : []), ...(Array.isArray(mc.deferred_candidates) ? mc.deferred_candidates : [])];
  strip.textContent = t('mooncakes_summary', mc.pairs.length, excluded.length, sha, date);

  const sum = summarizeMooncakes(mc);
  const verifiedRows = sum.rows
    .filter((r) => r.verified && isPosNum(r.speed_ratio_pct))
    .sort((a, b) => b.speed_ratio_pct - a.speed_ratio_pct);

  // 1. KPI strip (lmoon-style overview)
  const kpiGrid = el('section', { class: 'kpi-grid', 'aria-label': t('mc_overview_title') });
  const kpis = [
    {
      label: t('mc_kpi_speed'),
      value: fmtNum(sum.geomean_speed_ratio_pct, 1, '%'),
      sub: t('mc_kpi_speed_sub'),
    },
    {
      label: t('mc_kpi_time'),
      value: fmtNum(sum.geomean_time_ratio_x, 2, '×'),
      sub: t('mc_kpi_time_sub'),
    },
    {
      label: t('mc_kpi_faster'),
      value: `${sum.bmoon_faster_count} / ${sum.verified_count}`,
      sub: t('mc_kpi_faster_sub'),
    },
    {
      label: t('mc_kpi_verified'),
      value: `${sum.verified_count} / ${sum.total_count}`,
      sub: t('mc_kpi_verified_sub'),
    },
  ];
  for (const c of kpis) {
    const card = el('div', { class: 'kpi' });
    card.append(
      el('div', { class: 'kpi-label' }, c.label),
      el('div', { class: 'kpi-value' }, c.value),
      el('div', { class: 'kpi-sub' }, c.sub),
    );
    kpiGrid.append(card);
  }
  container.append(kpiGrid);

  // 2. Unified Speed Ratio dot plot across all verified pairs
  if (verifiedRows.length > 0) {
    const plotCard = el('section', { class: 'card' });
    const plotHead = el('div', { class: 'card-head' });
    const plotTitle = el('div', {});
    plotTitle.append(
      el('h2', {}, t('mc_overview_title')),
      el('p', { class: 'hint' }, t('mc_overview_hint')),
    );
    plotHead.append(plotTitle);
    const legend = el('div', { class: 'legend' });
    for (const item of [
      { color: 'var(--ok)', label: t('legend_faster') },
      { color: 'var(--c-blood)', label: t('legend_slower') },
    ]) {
      const span = el('span', { class: 'legend-item' });
      span.append(el('span', { class: 'legend-dot', style: `background:${item.color}` }), el('span', {}, item.label));
      legend.append(span);
    }
    plotHead.append(legend);
    plotCard.append(plotHead);

    const plotDiv = el('div', { class: 'chart-wrap' });
    const srDiv = el('div', { class: 'sr-only' });
    renderHorizontalDotPlot(plotDiv, srDiv, {
      rows: verifiedRows,
      referenceValue: 100,
      formatValue: (v) => `${v.toFixed(1)}%`,
      ariaLabel: t('mc_overview_title'),
      getLabel: (r) => r.label,
      getValue: (r) => r.speed_ratio_pct,
      getColor: (r) => (r.speed_ratio_pct >= 100 ? 'var(--ok)' : 'var(--c-blood)'),
      getTooltip: (r) =>
        `${r.label}: ${r.speed_ratio_pct.toFixed(1)}% (Mooncakes ${fmtNum(r.mooncakes_ms, 3)} ms / bmoon ${fmtNum(r.bmoon_ms, 3)} ms)`,
    });
    plotCard.append(plotDiv, srDiv);
    container.append(plotCard);

    // 3. Per-workload horizontal comparison bars (shorter bar = faster)
    const barsCard = el('section', { class: 'card' });
    barsCard.append(
      el('h2', {}, t('mc_bars_title')),
      el('p', { class: 'hint' }, t('mc_bars_hint')),
    );
    const barsWrap = el('div', { class: 'mc-bars' });
    for (const r of sum.rows.filter((row) => row.verified)) {
      const rowEl = el('div', { class: 'mc-bar-row' });
      rowEl.append(el('div', { class: 'mc-bar-name' }, `${r.label} ${r.workload}`));
      const maxMs = Math.max(r.bmoon_ms || 0, r.mooncakes_ms || 0, 1);
      for (const [label, val, color, cls] of [
        [t('mc_bmoon_label'), r.bmoon_ms, 'var(--c-bmoon-native)', 'bmoon'],
        [t('mc_mooncakes_label'), r.mooncakes_ms, 'var(--ok)', 'mooncakes'],
      ]) {
        const row = el('div', { class: 'mc-bar-line' });
        const track = el('div', { class: 'mc-bar-track' });
        track.append(el('div', { class: `mc-bar-fill ${cls}`, style: `width:${Math.max(2, ((val || 0) / maxMs) * 100).toFixed(1)}%;background:${color}` }));
        row.append(
          el('span', { class: 'mc-bar-label' }, label),
          track,
          el('span', { class: 'mc-bar-val' }, fmtNum(val, 3, ' ms')),
        );
        rowEl.append(row);
      }
      barsWrap.append(rowEl);
    }
    barsCard.append(barsWrap);
    container.append(barsCard);

    // 4. Combined overview table
    const tableCard = el('section', { class: 'card' });
    tableCard.append(
      el('h2', {}, t('mc_table_title')),
      el('p', { class: 'hint' }, t('mc_table_hint')),
    );
    const tw = el('div', { class: 'table-wrap' });
    const table = el('table');
    const thead = el('thead');
    const htr = el('tr');
    for (const [label, isNum] of [
      [t('mc_col_workload'), false],
      [t('col_correctness'), false],
      [t('mc_col_bmoon_ms'), true],
      [t('mc_col_mooncakes_ms'), true],
      [t('col_speed_pct'), true],
      [t('col_time_x'), true],
      [t('mooncakes_col_samples'), true],
      [t('mc_col_workload_case'), false],
    ]) {
      htr.append(el('th', isNum ? { class: 'num' } : {}, label));
    }
    thead.append(htr);
    const tbody = el('tbody');
    for (const r of sum.rows) {
      const tr = el('tr');
      const tdVer = el('td');
      tdVer.append(statusBadge(r.status || (r.verified ? 'PASS' : 'MISMATCH')));
      tr.append(
        el('td', {}, r.label),
        tdVer,
        el('td', { class: 'num' }, r.verified ? fmtNum(r.bmoon_ms, 3) : '—'),
        el('td', { class: 'num' }, r.verified ? fmtNum(r.mooncakes_ms, 3) : '—'),
        el('td', { class: 'num', style: r.verified ? `color:${r.speed_ratio_pct >= 100 ? 'var(--ok)' : 'var(--c-blood)'};font-weight:600` : '' }, r.verified ? fmtNum(r.speed_ratio_pct, 1, '%') : '—'),
        el('td', { class: 'num' }, r.verified ? fmtNum(r.time_ratio_x, 2, '×') : '—'),
        el('td', { class: 'num' }, r.samples_per_side != null ? `${r.samples_per_side}/side` : '—'),
        el('td', {}, r.workload),
      );
      tbody.append(tr);
    }
    table.append(thead, tbody);
    tw.append(table);
    tableCard.append(tw);
    container.append(tableCard);
  }

  // 5. Detailed per-pair cards
  const detailHead = el('h2', { class: 'mc-section-head' }, t('mc_detail_title'));
  container.append(detailHead);
  for (const pair of mc.pairs) {
    const card = el('section', { class: 'card mc-pair-card' });
    const head = el('div', { class: 'card-head' });
    const titleBox = el('div');
    titleBox.append(
      el('h2', {}, `${pair.domain_label || pair.id}: ${pair.bmoon_module} vs ${pair.mooncakes_package}`),
      el('p', { class: 'hint' }, [`Compat mode: ${pair.compat_mode || 'blood-browser-js'}`, `Target: ${pair.target || 'native --release'}`, pair.description || pair.workload_label || ''].filter(Boolean).join(' · ')),
    );
    head.append(titleBox, statusBadge(pair.status || 'PASS'));
    card.append(head);

    const meta = el('div', { class: 'mc-meta-list' });
    if (pair.mooncakes_version) meta.append(el('span', {}, `Mooncakes: ${pair.mooncakes_package}@${pair.mooncakes_version}`));
    if (pair.blood_browser_sha) meta.append(el('span', {}, `blood-browser: ${String(pair.blood_browser_sha).slice(0, 8)}`));
    if (pair.input_sha256) meta.append(el('span', {}, `Input SHA-256: ${String(pair.input_sha256).slice(0, 12)}`));
    if (pair.binary_sizes_bytes) {
      meta.append(
        el('span', {}, `Binary (separate): bmoon ${fmtNum(pair.binary_sizes_bytes.bmoon / 1024, 1, ' KiB')} / Mooncakes ${fmtNum(pair.binary_sizes_bytes.mooncakes / 1024, 1, ' KiB')}`),
      );
    }
    if (pair.peak_rss_mib && (pair.peak_rss_mib.bmoon != null || pair.peak_rss_mib.mooncakes != null)) {
      meta.append(
        el('span', {}, `Peak RSS (separate): bmoon ${fmtNum(pair.peak_rss_mib.bmoon, 1, ' MiB')} / Mooncakes ${fmtNum(pair.peak_rss_mib.mooncakes, 1, ' MiB')}`),
      );
    }
    card.append(meta);

    const cases = Array.isArray(pair.cases) ? pair.cases : [];
    const plotDiv = el('div', { class: 'chart-wrap' });
    const srDiv = el('div', { class: 'sr-only' });
    renderHorizontalDotPlot(plotDiv, srDiv, {
      rows: cases.filter((c) => c.verified && isPosNum(c.speed_ratio_pct)),
      referenceValue: 100,
      formatValue: (v) => `${v.toFixed(1)}%`,
      ariaLabel: `${pair.id} speed ratio`,
      getLabel: (c) => c.name,
      getValue: (c) => c.speed_ratio_pct,
      getColor: (c) => (c.speed_ratio_pct >= 100 ? 'var(--ok)' : 'var(--c-blood)'),
      getTooltip: (c) =>
        `${c.name}: ${c.speed_ratio_pct.toFixed(1)}% (Mooncakes ${fmtNum(c.mooncakes_median_ms, 3)} ms / bmoon ${fmtNum(c.bmoon_median_ms, 3)} ms)`,
    });
    card.append(plotDiv, srDiv);

    const tableWrap = el('div', { class: 'table-wrap' });
    const table = el('table');
    const thead = el('thead');
    const htr = el('tr');
    for (const [label, isNum] of [
      [t('mooncakes_col_case'), false],
      [t('col_correctness'), false],
      [t('mooncakes_col_ops'), true],
      [t('mooncakes_col_mc_ms'), true],
      [t('mooncakes_col_bm_ms'), true],
      [t('mooncakes_col_mc_ns'), true],
      [t('mooncakes_col_bm_ns'), true],
      [t('col_speed_pct'), true],
      [t('col_time_x'), true],
      [t('mooncakes_col_samples'), true],
    ]) {
      htr.append(el('th', isNum ? { class: 'num' } : {}, label));
    }
    thead.append(htr);
    const tbody = el('tbody');
    for (const c of cases) {
      const tr = el('tr');
      const tdVer = el('td');
      tdVer.append(statusBadge(c.verified ? 'PASS' : 'MISMATCH'));
      const spd = c.verified ? c.speed_ratio_pct : null;
      const tratio = c.verified ? c.time_ratio_x : null;
      tr.append(
        el('td', {}, c.name),
        tdVer,
        el('td', { class: 'num' }, c.batch_ops != null ? String(c.batch_ops) : '—'),
        el('td', { class: 'num' }, c.verified ? fmtNum(c.mooncakes_median_ms, 3) : '—'),
        el('td', { class: 'num' }, c.verified ? fmtNum(c.bmoon_median_ms, 3) : '—'),
        el('td', { class: 'num' }, c.verified ? fmtNum(c.mooncakes_ns_per_op, 1) : '—'),
        el('td', { class: 'num' }, c.verified ? fmtNum(c.bmoon_ns_per_op, 1) : '—'),
        el('td', { class: 'num' }, fmtNum(spd, 1, '%')),
        el('td', { class: 'num' }, fmtNum(tratio, 2, '×')),
        el('td', { class: 'num' }, c.samples_per_side != null ? `${c.samples_per_side}/side` : '—'),
      );
      tbody.append(tr);
    }
    table.append(thead, tbody);
    tableWrap.append(table);
    card.append(tableWrap);
    container.append(card);
  }

  if (excluded.length > 0) {
    const exCard = el('section', { class: 'card' });
    exCard.append(el('h2', {}, t('mooncakes_excluded_title')));
    const wrap = el('div', { class: 'table-wrap' });
    const table = el('table');
    const thead = el('thead');
    const htr = el('tr');
    htr.append(
      el('th', {}, t('mooncakes_col_candidate')),
      el('th', {}, t('mooncakes_col_status')),
      el('th', {}, t('mooncakes_col_reason')),
    );
    thead.append(htr);
    const tbody = el('tbody');
    for (const ex of excluded) {
      const tr = el('tr');
      const tdS = el('td');
      tdS.append(statusBadge(ex.status || 'EXCLUDED'));
      tr.append(
        el('td', {}, `${ex.bmoon_module} vs ${ex.mooncakes_package}`),
        tdS,
        el('td', { style: 'white-space: normal; min-width: 260px;' }, ex.reason || '—'),
      );
      tbody.append(tr);
    }
    table.append(thead, tbody);
    wrap.append(table);
    exCard.append(wrap);
    container.append(exCard);
  }
}

function renderTargetsView(run) {
  const metric = state.metric;
  const unit = metric === 'peak_rss_mib' ? 'MiB' : 'ms';
  const tb = evaluateTargetBreakdown(run, metric);

  document.getElementById('th-t-native').textContent = `bmoon native (${unit})`;
  document.getElementById('th-t-wasm').textContent = `bmoon wasm-gc (${unit})`;
  document.getElementById('th-t-js').textContent = `bmoon js (${unit})`;

  const grid = document.getElementById('targets-kpi-grid');
  grid.replaceChildren();
  for (const c of [
    {
      label: t('kpi_wasm_ratio'),
      value: fmtNum(tb.geomean_wasm_gc_time_ratio_x, 2, '×'),
      sub: t('kpi_wasm_ratio_sub'),
    },
    {
      label: t('kpi_js_ratio'),
      value: fmtNum(tb.geomean_js_time_ratio_x, 2, '×'),
      sub: t('kpi_js_ratio_sub'),
    },
  ]) {
    const card = el('div', { class: 'kpi' });
    card.append(
      el('div', { class: 'kpi-label' }, c.label),
      el('div', { class: 'kpi-value' }, c.value),
      el('div', { class: 'kpi-sub' }, c.sub),
    );
    grid.append(card);
  }

  const legend = document.getElementById('targets-plot-legend');
  legend.replaceChildren();
  for (const item of [
    { color: 'var(--c-wasm)', label: 'bmoon wasm-gc ÷ native' },
    { color: 'var(--c-js)', label: 'bmoon js ÷ native' },
  ]) {
    const span = el('span', { class: 'legend-item' });
    span.append(el('span', { class: 'legend-dot', style: `background:${item.color}` }), document.createTextNode(item.label));
    legend.append(span);
  }

  const plotRows = [];
  for (const r of tb.rows) {
    if (!r.verified) continue;
    if (isPosNum(r.wasm_gc_time_ratio_x)) {
      plotRows.push({ label: `${r.name} (wasm-gc)`, value: r.wasm_gc_time_ratio_x, color: 'var(--c-wasm)' });
    }
    if (isPosNum(r.js_time_ratio_x)) {
      plotRows.push({ label: `${r.name} (js)`, value: r.js_time_ratio_x, color: 'var(--c-js)' });
    }
  }

  renderHorizontalDotPlot(
    document.getElementById('targets-dot-plot'),
    document.getElementById('targets-dot-plot-sr'),
    {
      rows: plotRows,
      referenceValue: 1,
      formatValue: (v) => `${v.toFixed(2)}×`,
      ariaLabel: t('targets_plot_title'),
      getLabel: (r) => r.label,
      getValue: (r) => r.value,
      getColor: (r) => r.color,
      getTooltip: (r) => `${r.label}: ${r.value.toFixed(2)}× bmoon native`,
    },
  );

  const tbody = document.querySelector('#targets-table tbody');
  tbody.replaceChildren();
  for (const r of tb.rows) {
    const tr = el('tr');
    const tdVer = el('td');
    tdVer.append(statusBadge(r.verified ? 'PASS' : 'MISMATCH'));
    tr.append(
      el('td', {}, r.name),
      tdVer,
      el('td', { class: 'num' }, fmtNum(r.bmoon_native, 2)),
      el('td', { class: 'num' }, fmtNum(r.bmoon_wasm_gc, 2)),
      el('td', { class: 'num' }, fmtNum(r.wasm_gc_time_ratio_x, 2, '×')),
      el('td', { class: 'num' }, fmtNum(r.bmoon_js, 2)),
      el('td', { class: 'num' }, fmtNum(r.js_time_ratio_x, 2, '×')),
    );
    tbody.append(tr);
  }

  const buildTbody = document.querySelector('#build-table tbody');
  buildTbody.replaceChildren();
  const buildTargets = [
    { key: 'blood_native', label: 'Blood v0.0.28 (native)' },
    { key: 'bmoon_native', label: 'bmoon (native)' },
    { key: 'bmoon_wasm_gc', label: 'bmoon (wasm-gc)' },
    { key: 'bmoon_js', label: 'bmoon (js)' },
  ];
  for (const bt of buildTargets) {
    const m = run.targets?.[bt.key] || {};
    const tr = el('tr');
    const tdS = el('td');
    tdS.append(statusBadge(m.status || 'N/A'));
    tr.append(
      el('td', {}, m.label || bt.label),
      tdS,
      el('td', { class: 'num' }, m.transpile_ms != null ? fmtNum(m.transpile_ms, 1) : '—'),
      el('td', { class: 'num' }, fmtNum(m.build_ms, 1)),
      el('td', { class: 'num' }, m.artifact_bytes != null ? fmtNum(m.artifact_bytes / 1024, 1) : '—'),
      el('td', {}, m.flags || '—'),
    );
    buildTbody.append(tr);
  }
}

function renderHistoryView(history) {
  document.getElementById('history-hint').textContent = t('history_hint');
  document.getElementById('history-count').textContent = t('history_count', history.length);

  const series = buildHistorySegments(history, (h) => h.geomean_blood_over_bmoon_native_pct);
  const wrap = document.getElementById('trend-chart');
  const srWrap = document.getElementById('trend-chart-sr');
  const breakNotes = document.getElementById('history-break-notes');
  wrap.replaceChildren();
  srWrap.replaceChildren();
  breakNotes.replaceChildren();

  const validPoints = series.points.filter((p) => p.valid);
  if (validPoints.length === 0) {
    wrap.append(el('p', { class: 'hint' }, t('empty_hist_msg')));
  } else {
    const width = 960;
    const height = 210;
    const pad = { top: 20, right: 24, bottom: 38, left: 58 };
    const plotW = width - pad.left - pad.right;
    const plotH = height - pad.top - pad.bottom;

    const vals = validPoints.map((p) => p.value);
    const minV = Math.min(70, Math.floor((Math.min(...vals) - 5) / 10) * 10);
    const maxV = Math.max(120, Math.ceil((Math.max(...vals) + 5) / 10) * 10);
    const span = Math.max(1, maxV - minV);
    const nTotal = Math.max(1, series.points.length);

    const toX = (idx) =>
      nTotal === 1 ? pad.left + plotW / 2 : pad.left + (idx / (nTotal - 1)) * plotW;
    const toY = (v) => pad.top + plotH - ((v - minV) / span) * plotH;

    const svg = svgEl('svg', {
      viewBox: `0 0 ${width} ${height}`,
      role: 'img',
      'aria-label': t('history_chart_title'),
    });

    // Horizontal ticks
    for (let i = 0; i <= 4; i++) {
      const v = minV + (span * i) / 4;
      const y = toY(v);
      svg.append(svgEl('line', { x1: pad.left, y1: y, x2: width - pad.right, y2: y, stroke: 'var(--grid-line)', 'stroke-width': 1 }));
      svg.append(svgEl('text', { x: pad.left - 8, y: y + 4, 'text-anchor': 'end', fill: 'var(--muted)', 'font-size': 11 }, `${v.toFixed(0)}%`));
    }

    // 100% parity reference line
    const y100 = toY(100);
    svg.append(svgEl('line', { x1: pad.left, y1: y100, x2: width - pad.right, y2: y100, stroke: 'var(--ref-line)', 'stroke-width': 1.5, 'stroke-dasharray': '5 4' }));

    // Break vertical markers
    for (const brk of series.breaks) {
      const bx = (toX(brk.from_index) + toX(brk.to_index)) / 2;
      svg.append(svgEl('line', {
        x1: bx, y1: pad.top, x2: bx, y2: height - pad.bottom,
        stroke: 'var(--warn)', 'stroke-width': 1, 'stroke-dasharray': '2 3', opacity: 0.7,
      }));
    }

    // Draw ONLY same-condition segments
    for (const seg of series.segments) {
      if (seg.length > 1) {
        const d = seg
          .map((pt, i) => `${i === 0 ? 'M' : 'L'}${toX(pt.index).toFixed(1)},${toY(pt.value).toFixed(1)}`)
          .join(' ');
        svg.append(svgEl('path', { d, fill: 'none', stroke: 'var(--accent)', 'stroke-width': 2.4 }));
      }
      for (const pt of seg) {
        const dot = svgEl('circle', {
          cx: toX(pt.index), cy: toY(pt.value), r: 4.5,
          fill: pt.value >= 100 ? 'var(--ok)' : 'var(--accent)',
          stroke: 'var(--surface)', 'stroke-width': 1.5,
        });
        const cpu = pt.entry.condition?.cpu_model || pt.entry.cpu_model || 'unknown';
        dot.append(svgEl('title', {}, `${(pt.entry.git_sha || '').slice(0, 8)} (${pt.entry.mode || '?'} · ${cpu}): ${pt.value.toFixed(1)}%`));
        svg.append(dot);
      }
    }

    wrap.append(svg);

    const srUl = el('ul');
    for (const pt of validPoints) {
      srUl.append(el('li', {}, `${fmtDateUtc(pt.entry.timestamp_utc)} ${(pt.entry.git_sha || '').slice(0, 8)}: ${pt.value.toFixed(1)}%`));
    }
    srWrap.append(srUl);

    if (series.breaks.length > 0) {
      breakNotes.textContent = t('history_breaks', series.breaks.length);
    }
  }

  const tbody = document.querySelector('#history-table tbody');
  tbody.replaceChildren();
  const recent = [...history].reverse().slice(0, 50);
  for (const item of recent) {
    const tr = el('tr');
    const tdStatus = el('td');
    tdStatus.append(statusBadge(item.overall_status));
    const tdRun = el('td');
    if (item.run_url) {
      tdRun.append(el('a', { href: item.run_url, target: '_blank', rel: 'noopener noreferrer' }, `#${item.run_id || 'run'}`));
    } else {
      tdRun.textContent = item.run_id ? `#${item.run_id}` : '—';
    }
    const cpu = item.condition?.cpu_model || item.cpu_model || '—';
    tr.append(
      el('td', {}, fmtDateUtc(item.timestamp_utc)),
      el('td', {}, (item.git_sha || '').slice(0, 8) || '—'),
      el('td', {}, item.mode || '—'),
      el('td', {}, cpu),
      tdStatus,
      el('td', { class: 'num' }, fmtNum(item.geomean_blood_over_bmoon_native_pct, 1, '%')),
      el('td', { class: 'num' }, fmtNum(item.geomean_wasm_gc_over_bmoon_native_x, 2, '×')),
      el('td', { class: 'num' }, fmtNum(item.geomean_js_over_bmoon_native_x, 2, '×')),
      tdRun,
    );
    tbody.append(tr);
  }
}

function renderMethodology(run) {
  const body = document.getElementById('methodology-body');
  body.replaceChildren();

  const sha = run.git_sha || run.environment?.git_sha || 'unknown';
  const env = run.environment || {};
  const inputs = run.inputs || {};
  const repoUrl = deriveRepoUrlFromRunUrl(run.run_url);

  const b1 = el('div', { class: 'method-block' });
  b1.append(el('h3', {}, t('method_formulas_h')));
  const u1 = el('ul');
  u1.append(
    el('li', {}, 'Speed Ratio (%) = baseline_median_ms ÷ bmoon_median_ms × 100 (>100% = bmoon faster)'),
    el('li', {}, 'Time Ratio (×) = target_median_ms ÷ baseline_median_ms (<1.00× = target faster; inverse, never mixed with %)'),
    el('li', {}, 'Official Blood ratio uses abba_blood_vs_bmoon.bmoon_native_paired_median_ms computed before rounding.'),
    el('li', {}, 'Mismatched or non-PASS workloads are excluded from speed ratios and geomean.'),
  );
  b1.append(u1);

  const b2 = el('div', { class: 'method-block' });
  b2.append(el('h3', {}, t('method_abba_h')));
  const u2 = el('ul');
  u2.append(
    el('li', {}, 'ABBA interleaved order (A, B, B, A, ...) on the same CI runner to cancel linear thermal/host drift.'),
    el('li', {}, 'Dynamic runtime seed with cross-target output verification (seed=1, seed=42, boundary) + negative control answer(1) ≠ answer(42).'),
    el('li', {}, 'History lines connect consecutive points only when comparison target, input hash, target, mode, method, CPU, and toolchain all match.'),
  );
  b2.append(u2);

  const b3 = el('div', { class: 'method-block' });
  b3.append(el('h3', {}, t('method_env_h')));
  const u3 = el('ul');
  u3.append(
    el('li', {}, `CPU: ${env.cpu_model || '—'} (${env.cpu_cores || '—'} cores)`),
    el('li', {}, `OS: ${env.os_platform || '—'} ${env.os_release || ''} (${env.arch || '—'})`),
    el('li', {}, `MoonBit: ${(env.moon_version || '—').split(/\r?\n/)[0]}`),
    el('li', {}, `Blood: ${run.targets?.blood_native?.version || '—'}`),
    el('li', {}, `Node.js: ${env.node_version || '—'}`),
    el('li', {}, `Blood workloads SHA-256: ${inputs.blood_workloads_sha256 ? inputs.blood_workloads_sha256.slice(0, 16) + '…' : '—'}`),
  );
  b3.append(u3);

  const b4 = el('div', { class: 'method-block' });
  b4.append(el('h3', {}, t('method_data_h')));
  const u4 = el('ul');
  const addLink = (label, href) => {
    const li = el('li');
    li.append(el('a', { href, target: '_blank', rel: 'noopener noreferrer' }, label));
    u4.append(li);
  };
  addLink('data/latest.json', './data/latest.json');
  addLink('data/history.json', './data/history.json');
  if (sha !== 'unknown') addLink(`data/runs/${sha.slice(0, 8)}.json`, `./data/runs/${encodeURIComponent(sha)}.json`);
  if (state.mooncakes) addLink('data/mooncakes/latest.json', './data/mooncakes/latest.json');
  if (run.run_url) addLink(`GitHub Actions Run #${run.run_id || ''}`, run.run_url);
  if (repoUrl) {
    addLink('bench/perf/blood_vs_bmoon/blood/workloads.blood', `${repoUrl}/blob/${encodeURIComponent(sha)}/bench/perf/blood_vs_bmoon/blood/workloads.blood`);
    addLink('scripts/perf_blood_vs_bmoon.mjs', `${repoUrl}/blob/${encodeURIComponent(sha)}/scripts/perf_blood_vs_bmoon.mjs`);
  }
  b4.append(u4);

  body.append(b1, b2, b3, b4);
}

function renderAll() {
  applyStaticI18n();
  applyTheme();
  if (!state.current) return;
  renderHeader(state.current);
  renderOfficialBloodView(state.current);
  renderMooncakesView();
  renderTargetsView(state.current);
  renderHistoryView(state.history);
  renderMethodology(state.current);
}

function wireControls() {
  // Language toggles
  for (const lang of ['en', 'ja']) {
    document.getElementById(`lang-${lang}`).addEventListener('click', () => {
      state.lang = lang;
      try { window.localStorage.setItem('bmoon_bench_lang', lang); } catch { /* ignore */ }
      syncUrl();
      renderAll();
    });
  }

  // Theme toggle
  document.getElementById('theme-toggle').addEventListener('click', () => {
    state.theme = state.theme === 'dark' ? 'light' : 'dark';
    try { window.localStorage.setItem('bmoon_bench_theme', state.theme); } catch { /* ignore */ }
    applyTheme();
  });

  // Tab clicks + keyboard navigation
  const tablist = document.getElementById('view-tablist');
  for (const v of VALID_VIEWS) {
    document.getElementById(`tab-${v}`).addEventListener('click', () => activateView(v));
  }
  tablist.addEventListener('keydown', (e) => {
    const idx = VALID_VIEWS.indexOf(state.view);
    if (e.key === 'ArrowRight') {
      e.preventDefault();
      activateView(VALID_VIEWS[(idx + 1) % VALID_VIEWS.length], { focusTab: true });
    } else if (e.key === 'ArrowLeft') {
      e.preventDefault();
      activateView(VALID_VIEWS[(idx - 1 + VALID_VIEWS.length) % VALID_VIEWS.length], { focusTab: true });
    } else if (e.key === 'Home') {
      e.preventDefault();
      activateView(VALID_VIEWS[0], { focusTab: true });
    } else if (e.key === 'End') {
      e.preventDefault();
      activateView(VALID_VIEWS[VALID_VIEWS.length - 1], { focusTab: true });
    }
  });

  // Metric selector
  const metricSel = document.getElementById('metric-selector');
  metricSel.value = state.metric;
  metricSel.addEventListener('change', () => {
    state.metric = metricSel.value;
    syncUrl();
    if (state.current) renderTargetsView(state.current);
  });

  // Run selector
  const runSel = document.getElementById('run-selector');
  runSel.addEventListener('change', async () => {
    const val = runSel.value;
    state.selectedRunKey = val;
    syncUrl();
    if (val === '__latest__') {
      state.current = state.latest;
      renderAll();
      return;
    }
    const r = await fetch(`./data/runs/${encodeURIComponent(val)}.json`, { cache: 'no-store' });
    if (r.ok) {
      state.current = await r.json();
      renderAll();
    }
  });
}

async function init() {
  state.lang = detectInitialLang();
  state.theme = detectInitialTheme();
  const urlState = readInitialUrlState();
  state.view = urlState.view;
  state.metric = urlState.metric;
  state.selectedRunKey = urlState.run;

  applyStaticI18n();
  applyTheme();
  wireControls();
  activateView(state.view);

  const [latestRes, historyRes, mcRes] = await Promise.all([
    fetch('./data/latest.json', { cache: 'no-store' }),
    fetch('./data/history.json', { cache: 'no-store' }),
    fetch('./data/mooncakes/latest.json', { cache: 'no-store' }).catch(() => null),
  ]);

  if (!latestRes.ok) throw new Error(`Failed to load latest.json (${latestRes.status})`);
  state.latest = await latestRes.json();
  state.history = historyRes.ok ? await historyRes.json() : [];
  if (!Array.isArray(state.history)) state.history = [];
  if (mcRes && mcRes.ok) {
    try { state.mooncakes = await mcRes.json(); } catch { state.mooncakes = null; }
  }

  // Populate run selector
  const selector = document.getElementById('run-selector');
  selector.replaceChildren();
  const latestSha = state.latest.git_sha || state.latest.environment?.git_sha || '';
  selector.append(el('option', { value: '__latest__' }, `${t('latest_prefix')} (${latestSha.slice(0, 8)})`));
  const seenShas = new Set();
  for (const item of [...state.history].reverse()) {
    const sha = item.git_sha || '';
    if (!sha || seenShas.has(sha)) continue;
    seenShas.add(sha);
    selector.append(
      el('option', { value: sha }, `${(item.timestamp_utc || '').slice(0, 10)} · ${sha.slice(0, 8)} (${item.mode || 'run'})`),
    );
  }

  // Restore run from URL if requested
  if (state.selectedRunKey && state.selectedRunKey !== '__latest__' && seenShas.has(state.selectedRunKey)) {
    selector.value = state.selectedRunKey;
    const r = await fetch(`./data/runs/${encodeURIComponent(state.selectedRunKey)}.json`, { cache: 'no-store' });
    state.current = r.ok ? await r.json() : state.latest;
  } else {
    state.selectedRunKey = '__latest__';
    selector.value = '__latest__';
    state.current = state.latest;
  }

  syncUrl();
  renderAll();
}

if (typeof window !== 'undefined' && typeof document !== 'undefined') {
  init().catch((err) => {
    const badge = document.getElementById('status-badge');
    badge.className = 'badge fail';
    badge.textContent = 'LOAD ERROR';
    const errBanner = document.getElementById('error-banner');
    errBanner.textContent = String(err.message || err);
    errBanner.classList.remove('hidden');
  });
}
