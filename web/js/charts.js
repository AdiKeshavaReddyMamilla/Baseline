// SVG charts: one smooth line or bars over muted gridlines, an optional normal-range band,
// and a tap-to-read tooltip.

const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);
let uid = 0;
const registry = new Map();

/**
 * points: [{d (ms), y, c?}]; opt: {color, bars, lo, hi, band:[lo,hi], ticks, fmt, height}
 * Returns an HTML string; call bindCharts(root) after inserting it.
 */
export function chart(points, opt = {}) {
  if (points.length < 2) return '';
  const id = `c${++uid}`;
  const w = 600, h = opt.height || 180;
  const pad = { l: 4, r: 40, t: 14, b: 22 };
  const fmt = opt.fmt || ((v) => Math.round(v));
  const vals = points.map((p) => p.y).concat(opt.band || []);
  let lo = opt.lo, hi = opt.hi;
  if (lo == null || hi == null) {
    const mn = Math.min(...vals), mx = Math.max(...vals);
    const p = Math.max((mx - mn) * 0.15, 1);
    lo = lo ?? (opt.bars ? 0 : mn - p);
    hi = hi ?? mx + p;
  }
  const n = points.length;
  const X = (i) => pad.l + (w - pad.l - pad.r) * (i + 0.5) / n;
  const Y = (v) => pad.t + (h - pad.t - pad.b) * (1 - (v - lo) / (hi - lo));
  let s = `<svg viewBox="0 0 ${w} ${h}" preserveAspectRatio="none" style="height:${h}px">`;
  const ticks = opt.ticks || [lo + (hi - lo) * 0.2, lo + (hi - lo) * 0.5, lo + (hi - lo) * 0.8];
  for (const t of ticks) {
    s += `<line x1="${pad.l}" x2="${w - pad.r}" y1="${Y(t)}" y2="${Y(t)}" stroke="rgba(255,255,255,.08)" vector-effect="non-scaling-stroke"/>`;
  }
  if (opt.band) {
    s += `<rect x="${X(0)}" width="${X(n - 1) - X(0)}" y="${Y(opt.band[1])}" height="${Math.max(0, Y(opt.band[0]) - Y(opt.band[1]))}" fill="#222224"/>`;
  }
  if (opt.bars) {
    const bw = Math.max(1, (w - pad.l - pad.r) / n * 0.6);
    points.forEach((p, i) => {
      s += `<rect x="${X(i) - bw / 2}" y="${Y(p.y)}" width="${bw}" height="${Math.max(0, Y(lo) - Y(p.y))}" rx="${Math.min(2, bw / 2)}" fill="${p.c || opt.color}"/>`;
    });
  } else {
    let d = '';
    points.forEach((p, i) => {
      const x = X(i), y = Y(p.y);
      if (!i) d = `M${x},${y}`;
      else {
        const px = X(i - 1), py = Y(points[i - 1].y), cx = (px + x) / 2;
        d += ` C${cx},${py} ${cx},${y} ${x},${y}`;
      }
    });
    s += `<path d="${d}" fill="none" stroke="${opt.color}" stroke-width="2" stroke-linecap="round" vector-effect="non-scaling-stroke"/>`;
  }
  s += `<line class="rule" x1="0" x2="0" y1="${pad.t}" y2="${h - pad.b}" stroke="#7c7c82" vector-effect="non-scaling-stroke" visibility="hidden"/>`;
  s += '</svg>';

  // Labels are HTML so they do not stretch with the SVG.
  let labels = '';
  for (const t of ticks) labels += `<span class="cap" style="position:absolute;right:0;top:${Y(t) - 8}px">${esc(fmt(t))}</span>`;
  const idx = [...new Set([0, Math.floor(n / 3), Math.floor(2 * n / 3), n - 1])];
  for (const i of idx) {
    const left = X(i) / w * 100;
    const align = i === 0 ? 'translateX(0)' : i === n - 1 ? 'translateX(-100%)' : 'translateX(-50%)';
    labels += `<span class="cap" style="position:absolute;left:${left}%;bottom:0;transform:${align}">${esc(dateLabel(points[i].d, opt.span))}</span>`;
  }
  const dot = opt.bars ? '' : `<i style="position:absolute;width:7px;height:7px;border-radius:50%;background:${opt.color};left:calc(${X(n - 1) / w * 100}% - 3.5px);top:${Y(points[n - 1].y) - 3.5}px"></i>`;

  registry.set(id, { points, X, w, fmt, dateFmt: (d) => dateLabel(d, 'day') });
  return `<div class="chart" data-chart="${id}" style="height:${h}px">${s}${labels}${dot}</div>`;
}

function dateLabel(d, span) {
  const date = new Date(d);
  if (span === 'year') return date.toLocaleDateString(undefined, { month: 'short', year: '2-digit' });
  return date.toLocaleDateString(undefined, { month: 'short', day: 'numeric' });
}

export function bindCharts(root) {
  root.querySelectorAll('[data-chart]').forEach((el) => {
    const c = registry.get(el.dataset.chart);
    if (!c) return;
    const rule = el.querySelector('.rule');
    let tip = null;
    const show = (e) => {
      const rect = el.getBoundingClientRect();
      const x = (e.clientX - rect.left) / rect.width * c.w;
      let best = 0;
      c.points.forEach((p, i) => { if (Math.abs(c.X(i) - x) < Math.abs(c.X(best) - x)) best = i; });
      const p = c.points[best];
      rule.setAttribute('x1', c.X(best));
      rule.setAttribute('x2', c.X(best));
      rule.setAttribute('visibility', 'visible');
      if (!tip) { tip = document.createElement('div'); tip.className = 'tip'; el.appendChild(tip); }
      const left = Math.min(Math.max(c.X(best) / c.w * rect.width, 40), rect.width - 40);
      tip.style.left = `${left}px`;
      tip.innerHTML = `<b>${esc(c.fmt(p.y))}</b><span class="cap">${esc(c.dateFmt(p.d))}</span>`;
    };
    const hide = () => { rule.setAttribute('visibility', 'hidden'); tip?.remove(); tip = null; };
    el.addEventListener('pointerdown', show);
    el.addEventListener('pointermove', (e) => { if (e.buttons || e.pointerType === 'mouse') show(e); });
    el.addEventListener('pointerleave', hide);
    el.addEventListener('pointerup', (e) => { if (e.pointerType !== 'mouse') setTimeout(hide, 1600); });
  });
}
