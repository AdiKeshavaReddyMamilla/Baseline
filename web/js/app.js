import { scoreDays, dayKey, dayFromKey, startOfDay, addDays, asleepOf, hasStages, inBedOf, Strain, maxHR, hasAnyData } from './engine.js';
import { loadDays, saveDays, clearDays, settings, persist } from './store.js';
import { parseSync, daysFromSync, looksLikeSync, SHORTCUT_NAME } from './sync.js';
import { chart, bindCharts } from './charts.js';
import { demoDays } from './demo.js';

// ---------- State ----------

const state = { inputs: new Map(), scores: new Map(), keys: [] };

async function reload() {
  const days = await loadDays();
  state.inputs = new Map(days.map((d) => [dayKey(d.day), d]));
  rescore();
}
function rescore() {
  state.scores = scoreDays([...state.inputs.values()], settings.profile);
  state.keys = [...state.inputs.keys()].sort().reverse();
}
const todayKey = () => dayKey(Date.now());
const shift = (key, n) => dayKey(addDays(dayFromKey(key), n));

function series(endKey, count) {
  const out = [];
  for (let i = count - 1; i >= 0; i--) {
    const k = shift(endKey, -i);
    const inputs = state.inputs.get(k), scores = state.scores.get(k);
    if (inputs && scores) out.push({ k, d: inputs.day, inputs, scores });
  }
  return out;
}

// ---------- Format ----------

const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const F = {
  pct: (v) => `${Math.round(v)}%`,
  strain: (v) => v.toFixed(1),
  hours(ms) { const m = Math.round(ms / 60000); return `${Math.floor(m / 60)}:${String(m % 60).padStart(2, '0')}`; },
  dur(ms) { const m = Math.round(ms / 60000); return m < 60 ? `${m} min` : m % 60 ? `${Math.floor(m / 60)} h ${m % 60} min` : `${m / 60} h`; },
  time: (t) => new Date(t).toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' }),
  num: (v, d = 0) => v.toLocaleString(undefined, { minimumFractionDigits: d, maximumFractionDigits: d }),
  change(c, d = 0, unit = '') {
    const sign = c.delta > 0.05 ? '+' : c.delta < -0.05 ? '−' : '±';
    return `${sign}${F.num(Math.abs(c.delta), d)}${unit} vs 30-day avg`;
  },
  dayTitle(key) {
    if (key === todayKey()) return 'Today';
    if (key === shift(todayKey(), -1)) return 'Yesterday';
    return new Date(dayFromKey(key)).toLocaleDateString(undefined, { weekday: 'long', month: 'short', day: 'numeric' });
  },
  ago(t) {
    const s = (Date.now() - t) / 1000;
    if (s < 60) return 'just now';
    if (s < 3600) return `${Math.floor(s / 60)} min ago`;
    if (s < 86400) return `${Math.floor(s / 3600)} h ago`;
    return new Date(t).toLocaleDateString(undefined, { month: 'short', day: 'numeric' });
  },
};
const bandColor = (b) => (b === 'high' ? 'var(--green)' : b === 'moderate' ? 'var(--yellow)' : b === 'low' ? 'var(--red)' : 'var(--muted)');
const bandLabel = (b) => (b === 'high' ? 'Ready for load' : b === 'moderate' ? 'Maintaining' : 'Recover today');
const tone = (c, higherBetter) => {
  const z = higherBetter ? c.z : -c.z;
  return z > 0.75 ? 'var(--green)' : z < -0.75 ? 'var(--red)' : 'var(--muted)';
};

function insight(r) {
  const parts = [];
  if (r.hrv) {
    const pct = Math.round(Math.abs(r.hrv.delta / r.hrv.mean) * 100);
    parts.push(pct < 3 ? 'HRV is at your normal' : `HRV is ${pct}% ${r.hrv.delta > 0 ? 'above' : 'below'} your 30-day average`);
  }
  if (r.restingHR) {
    const d = Math.round(Math.abs(r.restingHR.delta));
    parts.push(d === 0 ? 'resting heart rate is unchanged' : `resting heart rate is ${d} bpm ${r.restingHR.delta > 0 ? 'higher' : 'lower'}`);
  }
  let s = parts.join(' and ');
  if (s) s = s[0].toUpperCase() + s.slice(1) + '. ';
  return s + (r.band === 'high' ? 'Your body is ready for a hard session.'
    : r.band === 'moderate' ? 'A steady day fits. Keep intensity in the target range.'
      : 'Keep it light and prioritise sleep tonight.');
}

// ---------- Pieces ----------

const ICON = {
  overview: '<circle cx="12" cy="12" r="9" stroke-dasharray="2 2.6"/><circle cx="12" cy="12" r="4"/>',
  trends: '<path d="M3 3v18h18"/><path d="M7 15l4-5 4 3 5-7"/>',
  history: '<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/>',
  settings: '<path d="M4 6h10M18 6h2M4 12h4M12 12h8M4 18h12M20 18h0"/><circle cx="16" cy="6" r="2"/><circle cx="10" cy="12" r="2"/><circle cx="18" cy="18" r="2"/>',
  sync: '<path d="M20 11a8 8 0 0 0-14.3-4.9L4 8M4 4v4h4M4 13a8 8 0 0 0 14.3 4.9L20 16M20 20v-4h-4"/>',
  back: '<path d="M15 5l-7 7 7 7"/>',
  left: '<path d="M15 6l-6 6 6 6"/>',
  right: '<path d="M9 6l6 6-6 6"/>',
  workout: '<circle cx="14" cy="4" r="2"/><path d="M8 21l3-6 3 2v5M6 12l3-3 4 1 3 3 3 1M11 15l-1-5"/>',
};
const icon = (k, size = 24) => `<svg class="ico" viewBox="0 0 24 24" style="width:${size}px;height:${size}px">${ICON[k]}</svg>`;

function ring(frac, color, lw, inner) {
  const r = (100 - lw) / 2, c = 2 * Math.PI * r;
  const f = frac == null ? 0 : Math.max(0, Math.min(1, frac));
  return `<div class="ring"><svg viewBox="0 0 100 100"><circle cx="50" cy="50" r="${r}" fill="none" stroke="var(--raised)" stroke-width="${lw}"/>` +
    `<circle class="arc" cx="50" cy="50" r="${r}" fill="none" stroke="${color}" stroke-width="${lw}" stroke-linecap="round" stroke-dasharray="${frac == null ? 0 : Math.max(0.01, c * f)} ${c}"/></svg>` +
    `<div class="in">${inner}</div></div>`;
}
const fig = (n, unit, size) => `<span><span style="font-size:${size}px;font-weight:500">${n}</span>${unit ? `<span class="unit" style="margin-left:1px;color:var(--sec)">${unit}</span>` : ''}</span>`;

function row(label, value, unit, note, noteColor, href) {
  const tag = href ? `a class="row" href="${href}"` : 'div class="row"';
  return `<${tag}><span class="l">${esc(label)}</span><div class="v"><span class="fig">${value}</span>${unit ? `<span class="unit">${unit}</span>` : ''}` +
    `${note ? `<div class="note" style="color:${noteColor || 'var(--muted)'}">${esc(note)}</div>` : ''}</div>${href ? '' : ''}</${href ? 'a' : 'div'}>`;
}
const section = (title, detail = '') => `<div class="sec"><b>${esc(title)}</b>${detail ? `<span class="cap">${esc(detail)}</span>` : ''}</div>`;

function strainBar(strain, target) {
  // The target band sits on top as an outline, so it stays visible once strain passes it.
  const band = target ? `<i style="left:${target[0] / 21 * 100}%;width:${(target[1] - target[0]) / 21 * 100}%;border:1px solid rgba(237,237,237,.55);background:rgba(77,147,240,.14)"></i>` : '';
  return `<div><div class="bar"><i style="left:0;width:${Math.max(2, Math.min(strain, 21) / 21 * 100)}%;background:var(--strain)"></i>${band}</div>` +
    `<div style="display:flex;justify-content:space-between;margin-top:8px" class="cap"><span>0</span>${target ? `<span style="color:var(--sec)">Target ${F.strain(target[0])}–${F.strain(target[1])}</span>` : ''}<span>21</span></div></div>`;
}

function workoutRow(w, key) {
  return `<a class="row" href="#/strain/${key}" style="justify-content:flex-start">${icon('workout', 22)}` +
    `<div style="flex:1"><div>${esc(w.name)}</div><div class="cap">${F.time(w.start)} · ${F.dur(w.end - w.start)}</div></div>` +
    `<div class="v"><div class="fig" style="color:var(--strain)">${F.strain(w.strain)}</div>${w.averageHR ? `<div class="note">${Math.round(w.averageHR)} bpm avg</div>` : ''}</div></a>`;
}

function syncStatus() {
  const last = settings.lastSync;
  if (settings.demo) return `<div class="sync"><span class="dot" style="background:var(--yellow)"></span>Sample data · <a class="link" href="#/setup">connect Apple Health</a></div>`;
  if (!last) return `<div class="sync"><span class="dot" style="background:var(--muted)"></span>Not synced yet</div>`;
  const fresh = Date.now() - last < 3 * 3600_000;
  return `<div class="sync"><span class="dot" style="background:${fresh ? 'var(--green)' : 'var(--muted)'}"></span>Synced ${F.ago(last)}</div>`;
}

// ---------- Screens ----------

function overview(key, pinned) {
  const inputs = state.inputs.get(key), s = state.scores.get(key);
  if (!state.inputs.size) return welcome();
  const r = s?.recovery;
  const canNext = key < todayKey();
  let h = '';
  if (pinned) h += backBar(F.dayTitle(key));
  else {
    h += `<div class="head"><span class="h1">${esc(F.dayTitle(key))}</span>` +
      `<a class="btn-round" href="#/day/${shift(key, -1)}" aria-label="Previous day">${icon('left', 16)}</a>` +
      (canNext ? `<a class="btn-round" href="#/day/${shift(key, 1)}" aria-label="Next day">${icon('right', 16)}</a>` : `<button class="btn-round" disabled aria-label="Next day">${icon('right', 16)}</button>`) +
      `<button class="btn small" data-action="sync" style="margin-left:4px">${icon('sync', 15)}Sync</button></div>${syncStatus()}`;
  }
  h += `<div class="dials">` +
    `<a class="dial" href="#/sleep/${key}">${ring(s?.sleep?.performance, 'var(--sleep)', 8, s?.sleep ? fig(Math.round(s.sleep.performance * 100), '%', 20) : fig('–', '', 20))}Sleep</a>` +
    `<a class="dial main" href="#/recovery/${key}">${ring(r ? r.score / 100 : null, bandColor(r?.band), 9, r ? fig(Math.round(r.score), '%', 30) : fig('–', '', 28))}Recovery</a>` +
    `<a class="dial" href="#/strain/${key}">${ring(s ? s.strain / 21 : null, 'var(--strain)', 8, fig(s ? F.strain(s.strain) : '–', '', 20))}Strain</a></div>`;

  let verdict;
  if (r) {
    verdict = `<div style="display:flex;align-items:center;gap:8px"><span class="dot" style="width:8px;height:8px;background:${bandColor(r.band)}"></span>` +
      `<b style="font-size:17px;font-weight:500">${bandLabel(r.band)}</b>${r.isCalibrating ? '<span class="cap">Calibrating</span>' : ''}</div>` +
      `<p class="p" style="margin:12px 0 20px">${esc(insight(r))}</p>`;
  } else {
    verdict = `<b style="font-size:17px;font-weight:500">${inputs ? 'Recovery needs four mornings of data' : 'No data for this day'}</b>` +
      `<p class="p" style="margin:8px 0 ${s ? 20 : 0}px">${inputs ? 'Baseline compares each morning with your recent normal, so it needs a few nights of HRV and resting heart rate first.' : 'Tap Sync after wearing your Apple Watch, or import your history in Settings.'}</p>`;
  }
  const summary = `<div class="card">${verdict}${s ? strainBar(s.strain, s.strainTarget) : ''}</div>`;

  let body = '', day = '', acts = '';
  if (inputs) {
    const rows = [];
    if (inputs.overnightHRV != null) rows.push(row('Heart rate variability', Math.round(inputs.overnightHRV), 'ms', r?.hrv && F.change(r.hrv, 0, ' ms'), r?.hrv && tone(r.hrv, true), `#/recovery/${key}`));
    if (inputs.restingHR != null) rows.push(row('Resting heart rate', Math.round(inputs.restingHR), 'bpm', r?.restingHR && F.change(r.restingHR, 0, ' bpm'), r?.restingHR && tone(r.restingHR, false), `#/recovery/${key}`));
    if (inputs.respiratoryRate != null) rows.push(row('Respiratory rate', F.num(inputs.respiratoryRate, 1), 'rpm', r?.respiratoryRate && F.change(r.respiratoryRate, 1)));
    if (inputs.oxygenSaturation != null) rows.push(row('Blood oxygen', Math.round(inputs.oxygenSaturation * 100), '%'));
    if (inputs.wristTemperature != null) rows.push(row('Wrist temperature', F.num(inputs.wristTemperature, 1), '°C'));
    if (rows.length) body = section('Body') + `<div class="rows">${rows.join('')}</div>`;
    const drows = [];
    if (inputs.sleep && s?.sleep) drows.push(row('Hours of sleep', F.hours(asleepOf(inputs.sleep)), '', `Needed ${F.hours(s.sleep.need.total)}`, null, `#/sleep/${key}`));
    if (inputs.activeEnergyKcal != null) drows.push(row('Active calories', F.num(inputs.activeEnergyKcal), 'kcal'));
    if (inputs.steps != null) drows.push(row('Steps', F.num(inputs.steps)));
    if (drows.length) day = section('Day') + `<div class="rows">${drows.join('')}</div>`;
    if (inputs.workouts?.length) acts = section('Activities', String(inputs.workouts.length)) + `<div class="rows">${inputs.workouts.map((w) => workoutRow(w, key)).join('')}</div>`;
  }
  h += `<div class="split"><div><div style="margin-top:24px"></div>${summary}${acts}</div><div>${body}${day}</div></div>`;
  return h;
}

function welcome() {
  return `<div class="fade-in" style="padding-top:24px">
    <div style="display:flex;align-items:center;gap:12px;margin-bottom:24px"><div style="width:40px">${ring(0.72, 'var(--green)', 12, '')}</div><span class="h1">Baseline</span></div>
    <div style="font-size:30px;font-weight:500;line-height:1.2;margin-bottom:12px">Recovery, strain and sleep from your Apple Watch</div>
    <p class="p">Baseline turns Apple Health data into a daily recovery score, strain and sleep need, compared with your own last 30 days. Your data stays on this iPhone.</p>
    ${section('Get started')}
    <div class="rows">
      <a class="row" href="#/setup"><span><b style="font-weight:500">Set up Apple Health sync</b><div class="cap">Build the Baseline Sync shortcut, about 10 minutes once</div></span><span class="chev">›</span></a>
      <button class="row" data-action="import" style="width:100%;text-align:left"><span><b style="font-weight:500">Import your history</b><div class="cap">Every past day from Apple Health's export</div></span><span class="chev">›</span></button>
      <button class="row" data-action="demo" style="width:100%;text-align:left"><span><b style="font-weight:500">Look around with sample data</b><div class="cap">Ninety days of made-up data, removed when you connect</div></span><span class="chev">›</span></button>
    </div></div>`;
}

const backBar = (title) => `<div class="head" style="margin-bottom:8px"><button class="btn-round" data-action="back" aria-label="Back">${icon('back', 16)}</button><span class="h1" style="font-size:17px;text-align:center">${esc(title)}</span><span style="width:36px"></span></div>`;

function recoveryView(key) {
  const s = state.scores.get(key), r = s?.recovery;
  const month = series(key, 30);
  let h = backBar(`Recovery · ${F.dayTitle(key)}`);
  h += `<div style="display:flex;align-items:center;gap:24px;padding-top:8px"><div style="width:132px;flex:none">${ring(r ? r.score / 100 : null, bandColor(r?.band), 9, r ? fig(Math.round(r.score), '%', 28) : fig('–', '', 28))}</div>` +
    `<div><b style="font-size:17px;font-weight:500">${r ? bandLabel(r.band) : 'Not enough data'}</b>${r ? `<p class="lbl" style="margin-top:8px;line-height:1.45">${esc(insight(r))}</p>` : ''}</div></div>`;
  if (r) {
    const names = { hrv: 'Heart rate variability', restingHR: 'Resting heart rate', sleep: 'Sleep performance', respiratoryRate: 'Respiratory rate' };
    const scale = Math.max(0.6, ...r.contributions.map((c) => Math.abs(c.weightedZ)));
    h += section('What moved it') + `<div class="card" style="display:grid;gap:12px">` + r.contributions.map((c) => {
      const w = Math.max(0.5, Math.min(1, Math.abs(c.weightedZ) / scale) * 50);
      const pos = c.weightedZ >= 0;
      return `<div><div style="display:flex;justify-content:space-between;margin-bottom:6px"><span class="lbl">${names[c.metric]}</span><span class="cap">${c.weightedZ >= 0.05 ? 'Raised' : c.weightedZ <= -0.05 ? 'Lowered' : 'Neutral'}</span></div>` +
        `<div class="thin"><i style="left:50%;width:1px;background:var(--muted);top:-1px;bottom:-1px"></i><i style="${pos ? 'left:50%' : `left:${50 - w}%`};width:${w}%;background:${pos ? 'var(--green)' : 'var(--red)'}"></i></div></div>`;
    }).join('') + '</div>';
  }
  const hrv = month.filter((x) => x.inputs.overnightHRV != null).map((x) => ({ d: x.d, y: x.inputs.overnightHRV }));
  if (hrv.length > 1) h += section('Heart rate variability', '30 days · ms') + `<div class="card">${chart(hrv, { color: bandColor(r?.band), band: r?.hrv ? [r.hrv.mean - r.hrv.sd, r.hrv.mean + r.hrv.sd] : null, height: 200 })}</div>`;
  const rhr = month.filter((x) => x.inputs.restingHR != null).map((x) => ({ d: x.d, y: x.inputs.restingHR }));
  if (rhr.length > 1) h += section('Resting heart rate', '30 days · bpm') + `<div class="card">${chart(rhr, { color: 'rgba(237,237,237,.8)', band: r?.restingHR ? [r.restingHR.mean - r.restingHR.sd, r.restingHR.mean + r.restingHR.sd] : null, height: 150 })}</div>`;
  const rec = month.filter((x) => x.scores.recovery).map((x) => ({ d: x.d, y: x.scores.recovery.score, c: bandColor(x.scores.recovery.band) }));
  if (rec.length > 1) h += section('Recovery', '30 days · %') + `<div class="card">${chart(rec, { bars: true, lo: 0, hi: 100, ticks: [0, 50, 100], fmt: F.pct, height: 150 })}</div>`;
  return h;
}

function hypnogram(n) {
  const lanes = { awake: 0, inBed: 0, rem: 1, core: 2, asleep: 2, deep: 3 };
  const total = n.end - n.start;
  let bars = '';
  for (let i = 0; i < 4; i++) bars += `<i style="position:absolute;left:0;right:0;top:${i * 28 + 14}px;height:1px;background:var(--hair)"></i>`;
  for (const seg of n.segments) {
    const color = seg.stage === 'awake' || seg.stage === 'inBed' ? 'var(--awake)' : seg.stage === 'asleep' ? 'var(--core)' : `var(--${seg.stage})`;
    bars += `<i style="position:absolute;left:${(seg.start - n.start) / total * 100}%;width:max(1.5px,${(seg.end - seg.start) / total * 100}%);top:${lanes[seg.stage] * 28 + 5}px;height:18px;border-radius:3px;background:${color}"></i>`;
  }
  return `<div style="display:flex;gap:12px"><div>${['Awake', 'REM', 'Core', 'Deep'].map((l) => `<div class="cap" style="height:28px;display:flex;align-items:center;width:40px">${l}</div>`).join('')}</div>` +
    `<div style="position:relative;flex:1;height:112px">${bars}</div></div>` +
    `<div class="cap" style="display:flex;justify-content:space-between;padding-left:52px;margin-top:8px"><span>${F.time(n.start)}</span><span>${F.time(n.end)}</span></div>`;
}

function sleepView(key) {
  const inputs = state.inputs.get(key), sl = state.scores.get(key)?.sleep, n = inputs?.sleep;
  let h = backBar(`Sleep · ${F.dayTitle(key)}`);
  if (n && sl) {
    const gap = sl.need.total - asleepOf(n);
    h += `<div style="display:flex;align-items:baseline;gap:8px;padding-top:8px"><span class="hero">${F.hours(asleepOf(n))}</span><span class="p">of ${F.hours(sl.need.total)} needed</span></div>` +
      `<div class="p" style="color:var(--muted)">${gap <= 600_000 ? 'You met your sleep need.' : `${F.dur(gap)} short of what you needed.`}</div>`;
    const parts = hasStages(n)
      ? [['awake', 'Awake', n.awake], ['rem', 'REM', n.rem], ['core', 'Core', n.core + n.unspecified], ['deep', 'Deep', n.deep]]
      : [['awake', 'Awake', n.awake], ['core', 'Asleep', asleepOf(n)]];
    const tot = parts.reduce((a, p) => a + p[2], 0) || 1;
    h += section('Stages', `${F.time(n.start)}–${F.time(n.end)}`) + `<div class="card">${hasStages(n) ? hypnogram(n) + '<div style="height:24px"></div>' : ''}` +
      `<div style="display:flex;gap:2px;height:8px;border-radius:4px;overflow:hidden">${parts.map(([k, , v]) => `<i style="flex:${v};background:var(--${k})"></i>`).join('')}</div>` +
      `<div style="display:flex;margin-top:12px">${parts.map(([k, l, v]) => `<div style="flex:1"><div style="display:flex;align-items:center;gap:6px"><span class="dot" style="background:var(--${k})"></span><span class="cap">${l}</span></div><div class="fig" style="margin-top:2px">${F.hours(v)}</div><div class="cap">${Math.round(v / tot * 100)}%</div></div>`).join('')}</div></div>`;
    h += section('Quality') + '<div class="rows">' + row('Sleep performance', F.pct(sl.performance * 100)) +
      (sl.consistency != null ? row('Consistency', F.pct(sl.consistency * 100), '', 'Bed and wake times, last 4 nights') : '') +
      row('Efficiency', F.pct(asleepOf(n) / inBedOf(n) * 100), '', 'Asleep share of time in bed') + row('Disturbances', n.disturbances) + '</div>';
    h += section(`Why you needed ${F.hours(sl.need.total)}`) + '<div class="rows">' + row('Baseline need', F.hours(sl.need.base)) +
      row("From yesterday's strain", `+${F.hours(sl.need.fromStrain)}`) + row('From recent sleep debt', `+${F.hours(sl.need.fromDebt)}`) +
      (sl.need.napCredit > 0 ? row('Naps', `−${F.hours(sl.need.napCredit)}`) : '') + '</div>';
  } else {
    h += `<b style="font-size:17px;font-weight:500;display:block;padding-top:16px">No sleep recorded for this night</b><p class="p">Wear your Apple Watch to bed with a sleep schedule on, and stages appear here.</p>`;
  }
  const pts = series(key, 30).filter((x) => x.inputs.sleep).map((x) => ({ d: x.d, y: asleepOf(x.inputs.sleep) / 3600_000 }));
  if (pts.length > 1) h += section('Hours of sleep', '30 days') + `<div class="card">${chart(pts, { color: 'var(--sleep)', bars: true, fmt: (v) => F.hours(v * 3600_000), height: 160 })}</div>`;
  return h;
}

function strainView(key) {
  const inputs = state.inputs.get(key), s = state.scores.get(key);
  const strain = s?.strain || 0;
  let h = backBar(`Strain · ${F.dayTitle(key)}`);
  h += `<div style="display:flex;align-items:baseline;gap:8px;padding-top:8px"><span class="hero">${F.strain(strain)}</span><span class="p">${Strain.level(strain)}</span></div><div style="margin-top:12px">${strainBar(strain, s?.strainTarget)}</div>`;
  if (inputs?.workouts?.length) h += section('Activities') + `<div class="rows">${inputs.workouts.map((w) => workoutRow(w, key)).join('')}</div>`;
  const z = inputs?.zoneMinutes || [];
  if (z.reduce((a, b) => a + b, 0) > 0) {
    const top = Math.max(...z, 1);
    const names = ['Zone 1 · 50–60%', 'Zone 2 · 60–70%', 'Zone 3 · 70–80%', 'Zone 4 · 80–90%', 'Zone 5 · 90–100%'];
    h += section('Heart rate zones', `max ${Math.round(maxHR(settings.profile))} bpm`) + '<div class="card" style="display:grid;gap:12px">' +
      z.map((m, i) => [m, i]).reverse().map(([m, i]) => `<div><div style="display:flex;justify-content:space-between;margin-bottom:6px"><span class="lbl">${names[i]}</span><span class="cap" style="color:var(--text)">${F.dur(m * 60000)}</span></div>` +
        `<div class="thin"><i style="left:0;width:${m / top * 100}%;background:rgba(77,147,240,${0.35 + 0.13 * i})"></i></div></div>`).join('') + '</div>';
  }
  const pts = series(key, 30).map((x) => ({ d: x.d, y: x.scores.strain, c: x.k === key ? 'var(--strain)' : 'rgba(77,147,240,.45)' }));
  if (pts.length > 1) h += section('Strain', '30 days') + `<div class="card">${chart(pts, { bars: true, lo: 0, hi: 21, ticks: [0, 10, 21], fmt: (v) => v.toFixed(0), height: 160 })}</div>`;
  return h;
}

let trendRange = '1M';
function trendsView() {
  const ranges = { '1W': 7, '1M': 30, '3M': 90, '1Y': 365, All: null };
  const count = ranges[trendRange] || Math.max(2, state.keys.length ? Math.round((Date.now() - dayFromKey(state.keys.at(-1))) / 86_400_000) + 1 : 2);
  const data = series(todayKey(), count);
  const weekly = count > 120;
  const span = count > 120 ? 'year' : 'day';
  const avg = (a) => (a.length ? a.reduce((x, y) => x + y, 0) / a.length : null);
  const ar = avg(data.filter((x) => x.scores.recovery).map((x) => x.scores.recovery.score));
  const as = avg(data.map((x) => x.scores.strain));
  const asl = avg(data.filter((x) => x.inputs.sleep).map((x) => asleepOf(x.inputs.sleep)));
  const pts = (fn) => {
    const raw = data.map((x) => ({ d: x.d, y: fn(x) })).filter((p) => p.y != null);
    if (!weekly) return raw;
    const g = new Map();
    for (const p of raw) {
      const dt = new Date(p.d);
      const wk = startOfDay(addDays(p.d, -((dt.getDay() + 6) % 7)));
      if (!g.has(wk)) g.set(wk, []);
      g.get(wk).push(p.y);
    }
    return [...g].map(([d, ys]) => ({ d, y: avg(ys) })).sort((a, b) => a.d - b.d);
  };
  const block = (title, unit, p, opt) => (p.length > 1 ? section(title, unit) + `<div class="card">${chart(p, { height: 160, span, ...opt })}</div>` : '');
  return `<div class="h1">Trends</div>
    <div class="seg" style="margin-top:16px">${Object.keys(ranges).map((k) => `<button class="${k === trendRange ? 'on' : ''}" data-action="range" data-range="${k}">${k}</button>`).join('')}</div>
    <div style="display:grid;grid-template-columns:repeat(3,1fr);gap:12px;margin-top:16px">
      ${[['Avg recovery', ar != null ? F.pct(ar) : '–'], ['Avg strain', as != null ? F.strain(as) : '–'], ['Avg sleep', asl != null ? F.hours(asl) : '–']].map(([l, v]) => `<div class="card" style="padding:14px"><div class="lbl">${l}</div><div class="fig-l" style="margin-top:4px">${v}</div></div>`).join('')}
    </div>
    ${block('Recovery', '%', pts((x) => x.scores.recovery?.score ?? null), { color: 'var(--green)', lo: 0, hi: 100, ticks: [0, 50, 100], fmt: F.pct })}
    ${block('Heart rate variability', 'ms', pts((x) => x.inputs.overnightHRV), { color: 'var(--green)' })}
    ${block('Resting heart rate', 'bpm', pts((x) => x.inputs.restingHR), { color: 'rgba(237,237,237,.8)' })}
    ${block('Strain', '0–21', pts((x) => x.scores.strain), { color: 'var(--strain)', lo: 0, hi: 21, ticks: [0, 10, 21], fmt: (v) => v.toFixed(0) })}
    ${block('Hours of sleep', 'h', pts((x) => (x.inputs.sleep ? asleepOf(x.inputs.sleep) / 3600_000 : null)), { color: 'var(--sleep)', fmt: (v) => F.hours(v * 3600_000) })}
    ${block('Respiratory rate', 'rpm', pts((x) => x.inputs.respiratoryRate), { color: 'var(--sec)', fmt: (v) => v.toFixed(1) })}`;
}

let historyShown = 60;
function historyView() {
  if (!state.keys.length) return `<div class="h1">History</div><p class="p" style="margin-top:16px">Your days appear here after a sync or an import.</p>`;
  let h = '<div class="h1">History</div>';
  let month = null;
  let open = false;
  for (const k of state.keys.slice(0, historyShown)) {
    const m = k.slice(0, 7);
    if (m !== month) {
      if (open) h += '</div>';
      month = m;
      h += section(new Date(dayFromKey(k)).toLocaleDateString(undefined, { month: 'long', year: 'numeric' })) + '<div class="rows">';
      open = true;
    }
    const s = state.scores.get(k), i = state.inputs.get(k), d = new Date(dayFromKey(k));
    const col = (v, l, c) => `<div style="flex:1"><div style="display:flex;align-items:center;gap:6px"><span class="dot" style="background:${v == null ? 'var(--raised)' : c}"></span><span>${v ?? '–'}</span></div><div class="cap">${l}</div></div>`;
    h += `<a class="row" href="#/day/${k}" style="justify-content:flex-start"><div style="width:40px"><div class="cap">${d.toLocaleDateString(undefined, { weekday: 'short' })}</div><div class="fig">${d.getDate()}</div></div>` +
      col(s?.recovery ? F.pct(s.recovery.score) : null, 'Recovery', bandColor(s?.recovery?.band)) +
      col(s ? F.strain(s.strain) : null, 'Strain', 'var(--strain)') +
      col(i?.sleep ? F.hours(asleepOf(i.sleep)) : null, 'Sleep', 'var(--sleep)') + '<span class="chev">›</span></a>';
  }
  if (open) h += '</div>';
  if (state.keys.length > historyShown) h += `<button class="btn block" style="margin-top:16px" data-action="more">Show older days</button>`;
  return h;
}

function settingsView() {
  const p = settings.profile;
  const first = state.keys.at(-1);
  return `<div class="h1">Settings</div>
    ${section('Apple Health')}
    <div class="rows">
      <a class="row" href="#/setup"><span>Sync shortcut setup</span><span class="chev">›</span></a>
      <button class="row" data-action="import" style="width:100%;text-align:left"><span>Import history from Apple Health</span><span class="chev">›</span></button>
      <button class="row" data-action="paste" style="width:100%;text-align:left"><span>Paste synced data</span><span class="chev">›</span></button>
      <div class="row"><span class="l">Days stored</span><span>${state.keys.length}${first ? `<span class="cap"> since ${new Date(dayFromKey(first)).toLocaleDateString(undefined, { month: 'short', year: 'numeric' })}</span>` : ''}</span></div>
    </div>
    ${section('Profile')}
    <div class="rows">
      <label class="row"><span class="l">Age</span><input type="number" inputmode="numeric" min="13" max="100" value="${p.age}" data-field="age"></label>
      <label class="row"><span class="l">Sex</span><select data-field="sex"><option value="female" ${p.sex === 'female' ? 'selected' : ''}>Female</option><option value="male" ${p.sex === 'male' ? 'selected' : ''}>Male</option><option value="other" ${p.sex === 'other' ? 'selected' : ''}>Not set</option></select></label>
      <label class="row"><span class="l">Max heart rate</span><input type="number" inputmode="numeric" placeholder="${Math.round(208 - 0.7 * p.age)}" value="${p.maxHROverride || ''}" data-field="maxHROverride"></label>
      <label class="row"><span class="l">Baseline sleep need</span><input type="number" inputmode="decimal" step="0.25" min="6" max="10" value="${p.baseSleepNeed / 3600_000}" data-field="baseSleepNeed"></label>
    </div>
    <p class="cap" style="padding:8px 4px 0">Age, sex and max heart rate set your heart-rate zones. Sleep need is in hours. Changes apply to strain on days synced or imported afterwards.</p>
    ${section('Data')}
    <div class="rows">
      <button class="row" data-action="backup" style="width:100%;text-align:left"><span>Save a backup file</span><span class="chev">›</span></button>
      <button class="row" data-action="restore" style="width:100%;text-align:left"><span>Restore from a backup file</span><span class="chev">›</span></button>
      <button class="row" data-action="clear" style="width:100%;text-align:left;color:var(--red)"><span>Delete all data on this device</span></button>
    </div>
    ${section('About')}
    <div class="rows"><a class="row" href="#/method"><span>How scores work</span><span class="chev">›</span></a></div>
    <p class="cap" style="padding:12px 4px">Not a medical device. Design method after unslop by Damir Sokolovsky, CC BY 4.0.</p>`;
}

function setupView() {
  const step = (title, body) => `<div class="step"><div><b>${title}</b><div class="p" style="margin-top:4px">${body}</div></div></div>`;
  const find = (type, extra = '') => `Add <b>Find Health Samples</b>. Set <b>Type</b> to ${type}, add the filter <b>Start Date is in the last 3 days</b>, sort by <b>Start Date</b>, <b>Oldest First</b>, no limit.${extra}`;
  return backBar('Set up Apple Health sync') + `
    <p class="p" style="margin:8px 0 16px">Apple Health can only be read by a native app or a Shortcut. You build one Shortcut once, about 10 minutes. After that, tap <b style="color:var(--text);font-weight:500">Sync</b> on Overview whenever you want fresh data.</p>
    ${section('1 · Create the shortcut')}
    <div class="card steps">
      ${step('Open the Shortcuts app and tap +', `Name it exactly <code>${SHORTCUT_NAME}</code>. The Sync button opens it by this name.`)}
      ${step('Heart rate', find('Heart Rate'))}
      ${step('HRV', find('Heart Rate Variability'))}
      ${step('Resting heart rate', find('Resting Heart Rate'))}
      ${step('Sleep', find('Sleep Analysis'))}
      ${step('Respiratory rate', find('Respiratory Rate'))}
      ${step('Workouts (optional)', find('Workouts'))}
      ${step('Steps and calories (optional)', find('Steps', ' Also set <b>Group By</b> to <b>Day</b>.') + ' Then the same with <b>Active Energy</b>, also grouped by day.')}
    </div>
    ${section('2 · Put the samples into one text')}
    <div class="card">
      <p class="p">Add a <b style="color:var(--text);font-weight:500">Text</b> action and type the lines below. Where a line says <code>[Heart Rate › Value]</code>, insert the variable instead: tap where it goes, choose <b style="color:var(--text);font-weight:500">Select Variable</b>, tap that Find step, then tap the inserted token and pick the detail (Value, Start Date, End Date or Source).</p>
      <p class="p" style="margin-top:8px">For every <b style="color:var(--text);font-weight:500">Start Date</b> and <b style="color:var(--text);font-weight:500">End Date</b>, tap the token and set <b style="color:var(--text);font-weight:500">Date Format</b> to <b style="color:var(--text);font-weight:500">ISO 8601</b> with <b style="color:var(--text);font-weight:500">Include ISO 8601 Time</b> on.</p>
<pre class="code">BASELINE SYNC
#hr_v
[Heart Rate › Value]
#hr_t
[Heart Rate › Start Date]
#hrv_v
[HRV › Value]
#hrv_t
[HRV › Start Date]
#rhr_v
[Resting Heart Rate › Value]
#rhr_t
[Resting Heart Rate › Start Date]
#sleep_v
[Sleep Analysis › Value]
#sleep_s
[Sleep Analysis › Start Date]
#sleep_e
[Sleep Analysis › End Date]
#sleep_src
[Sleep Analysis › Source]
#resp_v
[Respiratory Rate › Value]
#resp_t
[Respiratory Rate › Start Date]</pre>
      <p class="p" style="margin-top:12px">Optional extras, added to the end of the same text:</p>
<pre class="code">#wo_n
[Workouts › Name]
#wo_s
[Workouts › Start Date]
#wo_e
[Workouts › End Date]
#steps_v
[Steps › Value]
#steps_t
[Steps › Start Date]
#kcal_v
[Active Energy › Value]
#kcal_t
[Active Energy › Start Date]</pre>
    </div>
    ${section('3 · Copy it')}
    <div class="card steps">
      ${step('Add Copy to Clipboard', 'Its input is the Text from step 2. That is the last action.')}
      ${step('Run it once from the Shortcuts app', 'Tap ▶ and allow Health access for every type it asks about.')}
    </div>
    ${section('4 · Sync')}
    <div class="card steps">
      ${step('Tap Sync on Overview', 'Baseline opens the shortcut. When it finishes, come back to Baseline (tap ◀ in the top-left corner).')}
      ${step('Tap Paste data', 'iPhone asks to paste; tap Paste. The last three days update and the rest of your history stays.')}
    </div>
    <p class="cap" style="padding:12px 4px">For every day before that, use Settings › Import history once.</p>`;
}

function methodView() {
  const b = (t, x) => `<div class="card" style="margin-top:12px"><b style="font-size:17px;font-weight:500">${t}</b><p class="p" style="margin-top:8px">${x}</p></div>`;
  return backBar('How scores work') +
    b('Recovery', "Each morning, overnight HRV, resting heart rate, respiratory rate and last night's sleep performance are compared with your own previous 30 days. Each becomes a z-score: how many of your usual day-to-day swings it sits from normal. HRV carries half the weight, resting heart rate and sleep a fifth each, breathing a tenth. The weighted sum goes through a logistic curve, so an ordinary morning lands near 60% and only clearly unusual mornings reach the ends. 67% and above is green, 34–66% yellow, 33% and below red. The score appears after four mornings and is marked calibrating until there are fourteen.") +
    b('Strain', "Every heart-rate sample is weighted by how far it sits into your heart-rate reserve (between resting and maximum), using Banister's training impulse, which counts hard minutes exponentially more than easy ones. Minutes under 30% of reserve are everyday life and do not count. The day's total maps onto 0–21 on a curve that flattens near the top. Light is under 10, moderate 10–14, high 14–18, all out 18 and above.") +
    b('Strain target', 'Recovery sets the range of strain that fits the day, from about 5–8 on a red morning to 15–18 on a high green one.') +
    b('Sleep need', "Your baseline need, plus about 4 minutes for every strain point above 8 yesterday, plus 30% of your average shortfall over the last three nights, minus yesterday's naps. Sleep performance is hours asleep divided by hours needed. Consistency compares bed and wake times over the last four nights.") +
    b('Data', 'Apple Watch measures HRV as SDNN, so values are lower than RMSSD-based devices show and are only comparable with your own history. When several apps record the same night, the one with sleep stages is used, so sleep is never counted twice. WHOOP\'s formulas are not public; these follow the same inputs, scales and bands with published methods.');
}

// ---------- Shell, routing ----------

const app = document.getElementById('app');
const TABS = [['overview', 'Overview', '#/'], ['trends', 'Trends', '#/trends'], ['history', 'History', '#/history'], ['settings', 'Settings', '#/settings']];

function shell(content, tab) {
  const nav = TABS.map(([k, l, href]) => `<a class="${k === tab ? 'on' : ''}" href="${href}">${icon(k, 18)}${l}</a>`).join('');
  const tabs = TABS.map(([k, l, href]) => `<a class="tab ${k === tab ? 'on' : ''}" href="${href}">${icon(k)}${l}</a>`).join('');
  return `<div class="shell"><nav class="side"><div class="brand"><div style="width:22px">${ring(0.72, 'var(--green)', 14, '')}</div>Baseline</div>${nav}</nav>` +
    `<main><div class="page">${content}</div></main></div><nav class="tabs">${tabs}</nav>`;
}

function render() {
  const [, route = '', arg] = location.hash.split('/');
  const key = arg && /^\d{4}-\d{2}-\d{2}$/.test(arg) ? arg : todayKey();
  let content, tab = 'overview';
  switch (route) {
    case 'day': content = overview(key, false); break;
    case 'recovery': content = recoveryView(key); break;
    case 'sleep': content = sleepView(key); break;
    case 'strain': content = strainView(key); break;
    case 'trends': content = trendsView(); tab = 'trends'; break;
    case 'history': content = historyView(); tab = 'history'; break;
    case 'settings': content = settingsView(); tab = 'settings'; break;
    case 'setup': content = setupView(); tab = 'settings'; break;
    case 'method': content = methodView(); tab = 'settings'; break;
    default: {
      // Early in the day nothing is recorded yet, so open on the latest day that has data.
      const k = state.inputs.has(todayKey()) ? todayKey() : (state.keys[0] || todayKey());
      content = overview(k, false);
    }
  }
  app.innerHTML = shell(content, tab);
  bindCharts(app);
}

// ---------- Actions ----------

function toast(text) {
  document.querySelector('.toast')?.remove();
  const t = document.createElement('div');
  t.className = 'toast';
  t.textContent = text;
  document.body.appendChild(t);
  setTimeout(() => t.remove(), 3200);
}

function sheet(html) {
  closeSheet();
  const s = document.createElement('div');
  s.className = 'scrim';
  s.innerHTML = `<div class="sheet" role="dialog">${html}</div>`;
  s.addEventListener('click', (e) => { if (e.target === s) closeSheet(); });
  document.body.appendChild(s);
  return s;
}
const closeSheet = () => document.querySelector('.scrim')?.remove();

async function leaveDemo() {
  if (settings.demo) {
    await clearDays();
    settings.demo = false;
  }
}

async function applySyncText(text) {
  if (!looksLikeSync(text)) {
    return { ok: false, message: `That isn't data from ${SHORTCUT_NAME}. Run the shortcut, then try again.` };
  }
  const { raw, problems, counts } = parseSync(text);
  if (!counts.heartRate && !counts.hrv && !counts.sleep) return { ok: false, message: problems.join(' ') || 'No data found.' };
  await leaveDemo();
  const days = daysFromSync(raw, settings.profile).filter(hasAnyData);
  await saveDays(days);
  settings.lastSync = Date.now();
  settings.syncPending = null;
  await reload();
  persist();
  return { ok: true, message: `Updated ${days.length} ${days.length === 1 ? 'day' : 'days'} from Apple Health`, problems };
}

function pasteSheet(intro) {
  const s = sheet(`<h2>Load synced data</h2><p class="p">${intro}</p>
    <button class="btn primary block" data-sheet="paste" style="margin-top:16px">Paste data</button>
    <p class="cap" style="margin-top:12px">If pasting does not work, long-press the box below, tap Paste, then Load.</p>
    <textarea aria-label="Synced data"></textarea>
    <button class="btn block" data-sheet="load" style="margin-top:12px">Load</button>
    <p class="cap err" style="margin-top:12px;color:var(--red)"></p>`);
  const err = s.querySelector('.err');
  const done = async (text) => {
    const r = await applySyncText(text);
    if (!r.ok) { err.textContent = r.message; return; }
    closeSheet();
    location.hash = '#/';
    render();
    window.scrollTo(0, 0);
    toast(r.message);
  };
  s.querySelector('[data-sheet=paste]').onclick = async () => {
    try { await done(await navigator.clipboard.readText()); } catch { err.textContent = 'Paste was not allowed. Use the box below.'; }
  };
  s.querySelector('[data-sheet=load]').onclick = () => done(s.querySelector('textarea').value);
}

function startSync() {
  settings.syncPending = Date.now();
  location.href = `shortcuts://run-shortcut?name=${encodeURIComponent(SHORTCUT_NAME)}`;
}

function checkReturnFromSync() {
  const pending = settings.syncPending;
  if (document.visibilityState === 'visible' && pending && Date.now() - pending > 1500 && Date.now() - pending < 15 * 60_000) {
    if (!document.querySelector('.scrim')) pasteSheet(`${SHORTCUT_NAME} copied your latest Apple Health data. Tap below and choose Paste when your iPhone asks.`);
  }
}

// The input must live in the page while the picker is open. On iPhone a detached input
// can be garbage collected, and then the chosen file is silently lost.
function pickFile(accept) {
  return new Promise((resolve) => {
    const input = document.createElement('input');
    input.type = 'file';
    input.accept = accept;
    input.style.cssText = 'position:fixed;left:-9999px;top:0;opacity:0';
    document.body.appendChild(input);
    const done = (file) => { input.remove(); resolve(file); };
    input.addEventListener('change', () => done(input.files[0] || null));
    input.addEventListener('cancel', () => done(null));
    input.click();
  });
}

async function importHistory() {
  const s = sheet(`<h2>Import history</h2>
    <p class="p">In the <b style="color:var(--text);font-weight:500">Health</b> app, tap your picture (top right) › <b style="color:var(--text);font-weight:500">Export All Health Data</b> › Export. It can take a few minutes. Save the file to Files, then choose it here.</p>
    <div class="lbl" style="margin-top:16px">How far back</div>
    <div class="seg" style="margin-top:8px">
      <button data-since="3">3 months</button><button data-since="6" class="on">6 months</button><button data-since="12">1 year</button><button data-since="0">All</button>
    </div>
    <p class="cap" style="margin-top:8px">Recovery needs at least 4 earlier days. A longer range takes longer to read.</p>
    <button class="btn primary block" data-sheet="choose" style="margin-top:16px">Choose export.zip</button>
    <p class="cap status" style="margin-top:12px"></p><div class="progress" hidden><i style="width:0"></i></div>`);
  let months = 6;
  s.querySelectorAll('[data-since]').forEach((b) => {
    b.onclick = () => {
      months = Number(b.dataset.since);
      s.querySelectorAll('[data-since]').forEach((x) => x.classList.toggle('on', x === b));
    };
  });
  s.querySelector('[data-sheet=choose]').onclick = async () => {
    const status = s.querySelector('.status'), bar = s.querySelector('.progress'), fill = bar.querySelector('i');
    status.textContent = 'Waiting for the file…';
    // No type filter: iOS sometimes greys out .zip files when a filter is set.
    const file = await pickFile('');
    if (!file) { status.textContent = 'No file was chosen.'; return; }
    s.querySelector('[data-sheet=choose]').disabled = true;
    bar.hidden = false;
    status.textContent = `Opening ${file.name} (${Math.round(file.size / 1e6)} MB)…`;
    const worker = new Worker(new URL('./import-worker.js', import.meta.url), { type: 'module' });
    const fail = (message) => {
      worker.terminate();
      status.style.color = 'var(--red)';
      status.textContent = message;
      s.querySelector('[data-sheet=choose]').disabled = false;
    };
    worker.onerror = (e) => fail(`Could not read the file: ${e.message || 'the reader failed to start'}`);
    worker.onmessageerror = () => fail('Could not read the file.');
    worker.onmessage = async ({ data }) => {
      if (data.type === 'progress') {
        fill.style.width = `${(data.done / data.total) * 90}%`;
        status.textContent = `Reading… ${Math.round(data.done / 1e6)} of ${Math.round(data.total / 1e6)} MB`;
      } else if (data.type === 'building') {
        fill.style.width = `${90 + (data.done / data.total) * 10}%`;
        status.textContent = `Scoring ${data.done} of ${data.total} days…`;
      } else if (data.type === 'done') {
        worker.terminate();
        await leaveDemo();
        if (data.profile) settings.profile = { ...settings.profile, ...data.profile };
        const days = data.days.filter(hasAnyData);
        await saveDays(days);
        await reload();
        persist();
        closeSheet();
        location.hash = '#/';
        render();
        toast(`Imported ${days.length} days`);
      } else if (data.type === 'error') {
        worker.terminate();
        status.style.color = 'var(--red)';
        status.textContent = data.message;
        s.querySelector('[data-sheet=choose]').disabled = false;
      }
    };
    // One extra day back, because last night's sleep belongs to the first day.
    let since = null;
    if (months) {
      const d = new Date();
      d.setMonth(d.getMonth() - months);
      d.setDate(d.getDate() - 1);
      since = dayKey(d.getTime());
    }
    worker.postMessage({ file, profile: settings.profile, since });
  };
}

async function backup() {
  const blob = new Blob([JSON.stringify({ app: 'baseline', version: 1, profile: settings.profile, days: [...state.inputs.values()] })], { type: 'application/json' });
  const file = new File([blob], `baseline-backup-${todayKey()}.json`, { type: 'application/json' });
  if (navigator.canShare?.({ files: [file] })) {
    try { await navigator.share({ files: [file] }); return; } catch { /* cancelled */ }
  }
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = file.name;
  a.click();
}

async function restore() {
  const file = await pickFile('.json,application/json');
  if (!file) return;
  try {
    const data = JSON.parse(await file.text());
    if (data.app !== 'baseline' || !Array.isArray(data.days)) throw new Error();
    await leaveDemo();
    if (data.profile) settings.profile = data.profile;
    await saveDays(data.days);
    await reload();
    render();
    toast(`Restored ${data.days.length} days`);
  } catch {
    toast('That file is not a Baseline backup');
  }
}

document.addEventListener('click', async (e) => {
  const el = e.target.closest('[data-action]');
  if (!el) return;
  const a = el.dataset.action;
  if (a === 'back') history.length > 1 ? history.back() : (location.hash = '#/');
  else if (a === 'sync') startSync();
  else if (a === 'paste') pasteSheet('Paste the text that the Baseline Sync shortcut copied.');
  else if (a === 'import') importHistory();
  else if (a === 'range') { trendRange = el.dataset.range; render(); }
  else if (a === 'more') { historyShown += 90; render(); }
  else if (a === 'backup') backup();
  else if (a === 'restore') restore();
  else if (a === 'demo') {
    await saveDays(demoDays(settings.profile), { demo: true });
    settings.demo = true;
    await reload();
    render();
    window.scrollTo(0, 0);
  } else if (a === 'clear') {
    if (confirm('Delete every stored day from this device? Apple Health itself is not touched.')) {
      await clearDays();
      settings.demo = false;
      settings.lastSync = null;
      await reload();
      render();
    }
  }
});

document.addEventListener('change', (e) => {
  const f = e.target.dataset?.field;
  if (!f) return;
  const p = settings.profile;
  const v = e.target.value;
  if (f === 'sex') p.sex = v;
  else if (f === 'age') p.age = Math.min(100, Math.max(13, parseInt(v, 10) || p.age));
  else if (f === 'maxHROverride') p.maxHROverride = parseInt(v, 10) || null;
  else if (f === 'baseSleepNeed') p.baseSleepNeed = Math.min(10, Math.max(6, parseFloat(v) || 7.75)) * 3600_000;
  settings.profile = p;
  rescore();
  toast('Saved');
});

window.addEventListener('hashchange', () => { render(); window.scrollTo(0, 0); });
document.addEventListener('visibilitychange', checkReturnFromSync);
window.addEventListener('focus', checkReturnFromSync);
setInterval(() => { if (document.visibilityState === 'visible' && !location.hash.startsWith('#/setup')) document.querySelectorAll('.sync').forEach((el) => { el.outerHTML = syncStatus(); }); }, 30_000);

if ('serviceWorker' in navigator) navigator.serviceWorker.register('./sw.js').catch(() => {});

await reload();
render();
checkReturnFromSync();
