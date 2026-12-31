const TARGETS = [
  { key: 'blood_native', label: 'Blood v0.0.28', color: '#f97316' },
  { key: 'bmoon_native', label: 'bmoon native', color: '#38bdf8' },
  { key: 'handwritten_native', label: 'Handwritten MoonBit', color: '#22c55e' },
  { key: 'bmoon_wasm_gc', label: 'bmoon wasm-gc', color: '#a78bfa' },
  { key: 'bmoon_js', label: 'bmoon js', color: '#eab308' },
];

const SVG_NS = 'http://www.w3.org/2000/svg';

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
  if (typeof v !== 'number' || !Number.isFinite(v)) return 'N/A';
  return `${v.toFixed(digits)}${suffix}`;
}

function statusBadge(status) {
  const s = String(status || 'UNKNOWN').toUpperCase();
  const cls = s === 'PASS' || s === 'READY' ? 'badge pass' : s === 'BLOCKED' ? 'badge warn' : 'badge fail';
  return el('span', { class: cls }, s);
}

let state = {
  latest: null,
  history: [],
  current: null,
  metric: 'median_ms',
};

function renderHeader(run) {
  const badge = document.getElementById('status-badge');
  const s = String(run.overall_status || 'UNKNOWN').toUpperCase();
  badge.className = s === 'PASS' ? 'badge pass' : 'badge fail';
  badge.textContent = `${s} (${run.mode || 'unknown'})`;

  const sha = run.git_sha || run.environment?.git_sha || 'unknown';
  document.getElementById('meta-commit').textContent = `Commit: ${sha.slice(0, 8)} · Branch: ${run.branch || 'main'}`;
  const cpu = run.environment?.cpu_model || 'unknown CPU';
  document.getElementById('meta-env').textContent = `Runner: ${cpu}`;
  document.getElementById('meta-updated').textContent = `Updated: ${run.timestamp_utc || run.environment?.timestamp_utc || '—'}`;
}

function renderKpis(run) {
  const grid = document.getElementById('kpi-grid');
  grid.replaceChildren();
  const sum = run.summary || {};
  const cards = [
    {
      label: 'Blood / bmoon native (Geomean)',
      value: fmtNum(sum.geomean_blood_over_bmoon_native_pct, 1, '%'),
      sub: '>100% = bmoon native faster than Blood',
    },
    {
      label: 'Handwritten / bmoon native (Geomean)',
      value: fmtNum(sum.geomean_handwritten_over_bmoon_native_pct, 1, '%'),
      sub: '100% = parity with hand-written MoonBit',
    },
    {
      label: 'bmoon wasm-gc vs native',
      value: fmtNum(sum.geomean_wasm_gc_over_bmoon_native_x, 2, '×'),
      sub: 'Fresh-process Node.js 24 WasmGC ratio',
    },
    {
      label: 'bmoon js vs native',
      value: fmtNum(sum.geomean_js_over_bmoon_native_x, 2, '×'),
      sub: 'Fresh-process Node.js 24 JS ratio',
    },
    {
      label: 'Workloads Verified',
      value: `${sum.workloads_passed ?? 0} / ${sum.workloads_total ?? 0}`,
      sub: 'seed=1, seed=42 match & answer(1) ≠ answer(42)',
    },
  ];
  for (const c of cards) {
    const kpi = el('div', { class: 'kpi' });
    kpi.append(
      el('div', { class: 'kpi-label' }, c.label),
      el('div', { class: 'kpi-value' }, c.value),
      el('div', { class: 'kpi-sub' }, c.sub),
    );
    grid.append(kpi);
  }
}

function renderLegend() {
  const legend = document.getElementById('chart-legend');
  legend.replaceChildren();
  for (const t of TARGETS) {
    const item = el('span', { class: 'legend-item' });
    const swatch = el('span', { class: 'legend-swatch', style: `background:${t.color}` });
    item.append(swatch, document.createTextNode(t.label));
    legend.append(item);
  }
}

function renderBarChart(run) {
  const wrap = document.getElementById('bar-chart');
  wrap.replaceChildren();
  const entries = Object.entries(run.workloads || {});
  if (entries.length === 0) {
    wrap.append(el('p', { class: 'hint' }, 'No workload data available.'));
    return;
  }

  const metric = state.metric;
  let maxVal = 0;
  for (const [, w] of entries) {
    for (const t of TARGETS) {
      const v = w.targets?.[t.key]?.[metric];
      if (typeof v === 'number' && Number.isFinite(v) && v > maxVal) maxVal = v;
    }
  }
  if (maxVal <= 0) maxVal = 1;

  const width = 1040;
  const height = 310;
  const pad = { top: 20, right: 20, bottom: 56, left: 64 };
  const plotW = width - pad.left - pad.right;
  const plotH = height - pad.top - pad.bottom;

  const svg = svgEl('svg', { viewBox: `0 0 ${width} ${height}`, role: 'img', 'aria-label': 'Workload bar chart' });

  // Horizontal grid lines
  const ticks = 5;
  for (let i = 0; i <= ticks; i++) {
    const val = (maxVal * i) / ticks;
    const y = pad.top + plotH - (plotH * i) / ticks;
    svg.append(svgEl('line', { x1: pad.left, y1: y, x2: width - pad.right, y2: y, stroke: '#334155', 'stroke-width': 1, opacity: 0.45 }));
    svg.append(svgEl('text', { x: pad.left - 8, y: y + 4, 'text-anchor': 'end', fill: '#94a3b8', 'font-size': 11 }, val.toFixed(1)));
  }

  const groupW = plotW / entries.length;
  const barGap = 4;
  const innerW = groupW * 0.8;
  const barW = Math.max(8, (innerW - barGap * (TARGETS.length - 1)) / TARGETS.length);

  entries.forEach(([name, w], gIdx) => {
    const gx = pad.left + gIdx * groupW + (groupW - innerW) / 2;
    TARGETS.forEach((t, tIdx) => {
      const v = w.targets?.[t.key]?.[metric];
      if (typeof v === 'number' && Number.isFinite(v) && v >= 0) {
        const h = (v / maxVal) * plotH;
        const x = gx + tIdx * (barW + barGap);
        const y = pad.top + plotH - h;
        const rect = svgEl('rect', { x, y, width: barW, height: Math.max(1, h), rx: 3, fill: t.color });
        rect.append(svgEl('title', {}, `${name} · ${t.label}: ${v.toFixed(2)}`));
        svg.append(rect);
      }
    });
    svg.append(
      svgEl(
        'text',
        {
          x: pad.left + gIdx * groupW + groupW / 2,
          y: height - 22,
          'text-anchor': 'middle',
          fill: '#94a3b8',
          'font-size': 12,
        },
        name,
      ),
    );
  });

  wrap.append(svg);
}

function renderWorkloadTable(run) {
  const tbody = document.querySelector('#workload-table tbody');
  tbody.replaceChildren();
  for (const [name, w] of Object.entries(run.workloads || {})) {
    const t = w.targets || {};
    const tr = el('tr');
    const tdStatus = el('td');
    tdStatus.append(statusBadge(w.status));
    const tdNeg = el('td');
    tdNeg.append(statusBadge(w.verification?.negative_control_seed1_ne_seed42 ? 'PASS' : 'FAIL'));

    tr.append(
      el('td', {}, name),
      tdStatus,
      el('td', { class: 'num' }, fmtNum(t.blood_native?.median_ms)),
      el('td', { class: 'num' }, fmtNum(t.bmoon_native?.median_ms)),
      el('td', { class: 'num' }, fmtNum(w.ratios?.blood_over_bmoon_native_pct, 1, '%')),
      el('td', { class: 'num' }, fmtNum(t.handwritten_native?.median_ms)),
      el('td', { class: 'num' }, fmtNum(t.bmoon_wasm_gc?.median_ms)),
      el('td', { class: 'num' }, fmtNum(t.bmoon_js?.median_ms)),
      tdNeg,
    );
    tbody.append(tr);
  }
}

function renderBuildTable(run) {
  const tbody = document.querySelector('#build-table tbody');
  tbody.replaceChildren();
  for (const t of TARGETS) {
    const m = run.targets?.[t.key] || {};
    const tr = el('tr');
    const tdStatus = el('td');
    tdStatus.append(statusBadge(m.status || 'N/A'));
    tr.append(
      el('td', {}, m.label || t.label),
      tdStatus,
      el('td', { class: 'num' }, m.transpile_ms != null ? fmtNum(m.transpile_ms, 1) : '—'),
      el('td', { class: 'num' }, fmtNum(m.build_ms, 1)),
      el('td', { class: 'num' }, m.artifact_bytes != null ? fmtNum(m.artifact_bytes / 1024, 1) : 'N/A'),
      el('td', {}, m.flags || '—'),
    );
    tbody.append(tr);
  }
}

function renderHistory(history) {
  document.getElementById('history-count').textContent = `${history.length} run(s) recorded (max 200)`;
  const tbody = document.querySelector('#history-table tbody');
  tbody.replaceChildren();
  const recent = [...history].reverse().slice(0, 30);
  for (const item of recent) {
    const tr = el('tr');
    const tdStatus = el('td');
    tdStatus.append(statusBadge(item.overall_status));
    tr.append(
      el('td', {}, item.timestamp_utc || '—'),
      el('td', {}, (item.git_sha || '').slice(0, 8) || '—'),
      el('td', {}, item.mode || '—'),
      tdStatus,
      el('td', { class: 'num' }, fmtNum(item.geomean_blood_over_bmoon_native_pct, 1, '%')),
      el('td', { class: 'num' }, fmtNum(item.geomean_handwritten_over_bmoon_native_pct, 1, '%')),
      el('td', { class: 'num' }, fmtNum(item.geomean_wasm_gc_over_bmoon_native_x, 2, '×')),
      el('td', { class: 'num' }, fmtNum(item.geomean_js_over_bmoon_native_x, 2, '×')),
    );
    tbody.append(tr);
  }

  const wrap = document.getElementById('trend-chart');
  wrap.replaceChildren();
  const pts = history.filter((h) => typeof h.geomean_blood_over_bmoon_native_pct === 'number');
  if (pts.length === 0) {
    wrap.append(el('p', { class: 'hint' }, 'No historical Blood/bmoon trend points yet.'));
    return;
  }

  const width = 1040;
  const height = 180;
  const pad = { top: 18, right: 20, bottom: 32, left: 56 };
  const plotW = width - pad.left - pad.right;
  const plotH = height - pad.top - pad.bottom;

  const vals = pts.map((p) => p.geomean_blood_over_bmoon_native_pct);
  const minV = Math.min(80, ...vals);
  const maxV = Math.max(120, ...vals);
  const span = Math.max(1, maxV - minV);

  const svg = svgEl('svg', { viewBox: `0 0 ${width} ${height}`, role: 'img', 'aria-label': 'Historical trend chart' });
  // 100% parity baseline
  const y100 = pad.top + plotH - ((100 - minV) / span) * plotH;
  svg.append(svgEl('line', { x1: pad.left, y1: y100, x2: width - pad.right, y2: y100, stroke: '#94a3b8', 'stroke-dasharray': '4 4', opacity: 0.6 }));
  svg.append(svgEl('text', { x: pad.left - 8, y: y100 + 4, 'text-anchor': 'end', fill: '#94a3b8', 'font-size': 11 }, '100%'));

  const coords = pts.map((p, idx) => {
    const x = pts.length === 1 ? pad.left + plotW / 2 : pad.left + (idx / (pts.length - 1)) * plotW;
    const y = pad.top + plotH - ((p.geomean_blood_over_bmoon_native_pct - minV) / span) * plotH;
    return { x, y, p };
  });

  if (coords.length > 1) {
    const d = coords.map((c, i) => `${i === 0 ? 'M' : 'L'}${c.x.toFixed(1)},${c.y.toFixed(1)}`).join(' ');
    svg.append(svgEl('path', { d, fill: 'none', stroke: '#38bdf8', 'stroke-width': 2.2 }));
  }
  for (const c of coords) {
    const dot = svgEl('circle', { cx: c.x, cy: c.y, r: 4, fill: '#38bdf8' });
    dot.append(svgEl('title', {}, `${(c.p.git_sha || '').slice(0, 8)}: ${c.p.geomean_blood_over_bmoon_native_pct.toFixed(1)}%`));
    svg.append(dot);
  }
  wrap.append(svg);
}

function renderAll() {
  if (!state.current) return;
  renderHeader(state.current);
  renderKpis(state.current);
  renderLegend();
  renderBarChart(state.current);
  renderWorkloadTable(state.current);
  renderBuildTable(state.current);
  renderHistory(state.history);
}

async function init() {
  const [latestRes, historyRes] = await Promise.all([
    fetch('./data/latest.json', { cache: 'no-store' }),
    fetch('./data/history.json', { cache: 'no-store' }),
  ]);
  if (!latestRes.ok) throw new Error(`Failed to load latest.json (${latestRes.status})`);
  state.latest = await latestRes.json();
  state.history = historyRes.ok ? await historyRes.json() : [];
  if (!Array.isArray(state.history)) state.history = [];
  state.current = state.latest;

  const selector = document.getElementById('run-selector');
  selector.replaceChildren();
  selector.append(el('option', { value: '__latest__' }, `Latest (${(state.latest.git_sha || '').slice(0, 8)})`));
  for (const item of [...state.history].reverse()) {
    const sha = item.git_sha || '';
    if (!sha) continue;
    selector.append(
      el('option', { value: sha }, `${item.timestamp_utc?.slice(0, 10) || ''} · ${sha.slice(0, 8)} (${item.mode || 'run'})`),
    );
  }
  selector.addEventListener('change', async () => {
    const val = selector.value;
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

  const metricSel = document.getElementById('metric-selector');
  metricSel.addEventListener('change', () => {
    state.metric = metricSel.value;
    renderBarChart(state.current);
  });

  renderAll();
}

init().catch((err) => {
  const badge = document.getElementById('status-badge');
  badge.className = 'badge fail';
  badge.textContent = 'LOAD ERROR';
  document.getElementById('meta-env').textContent = String(err.message || err);
});
