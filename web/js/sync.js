// Reads the text the "Baseline Sync" Shortcut copies to the clipboard.
//
// Format: a first line "BASELINE SYNC", then sections. A line starting with "#" names a
// section; the lines after it are its values, one per sample, in the same order in every
// section of one metric. Shortcuts writes a list as one item per line, so each section is
// just one variable dropped into a Text action.

import { addDays, buildDay, startOfDay } from './engine.js';

export const SHORTCUT_NAME = 'Baseline Sync';
export const MARKER = 'BASELINE SYNC';

export function looksLikeSync(text) {
  return typeof text === 'string' && text.trimStart().toUpperCase().startsWith(MARKER);
}

function sections(text) {
  const out = {};
  let key = null;
  for (const raw of text.split(/\r?\n/)) {
    const line = raw.trim();
    if (!line) continue;
    if (line.startsWith('#')) {
      key = line.slice(1).trim().toLowerCase();
      out[key] = out[key] || [];
    } else if (key) {
      out[key].push(line);
    }
  }
  return out;
}

/** "1,234.5" → 1234.5, "14,5" → 14.5, "72 count/min" → 72. */
export function parseNumber(s) {
  if (s == null) return null;
  let t = String(s).replace(/[^\d.,\-]/g, '');
  if (t.includes(',') && t.includes('.')) t = t.replace(/,/g, '');
  else if (/,\d{3}(\D|$)/.test(t)) t = t.replace(/,/g, '');
  else t = t.replace(',', '.');
  const v = parseFloat(t);
  return Number.isFinite(v) ? v : null;
}

/** ISO 8601 from Shortcuts, with a fallback for its default "Dec 15, 2026 at 7:42 AM". */
export function parseDate(s) {
  if (!s) return null;
  let t = Date.parse(s);
  if (Number.isFinite(t)) return t;
  t = Date.parse(s.replace(' at ', ' ').replace(/ /g, ' '));
  return Number.isFinite(t) ? t : null;
}

export function parseStage(s) {
  const v = String(s).toLowerCase();
  if (v.includes('deep')) return 'deep';
  if (v.includes('rem')) return 'rem';
  if (v.includes('core')) return 'core';
  if (v.includes('awake')) return 'awake';
  if (v.includes('bed')) return 'inBed';
  if (v.includes('asleep') || v.includes('unspecified') || v.includes('sleep')) return 'asleep';
  return null;
}

function pairs(sec, name) {
  const vs = sec[`${name}_v`] || [], ts = sec[`${name}_t`] || [];
  const out = [];
  for (let i = 0; i < Math.min(vs.length, ts.length); i++) {
    const v = parseNumber(vs[i]), t = parseDate(ts[i]);
    if (v != null && t != null) out.push({ t, v });
  }
  return out;
}

/**
 * Parses synced text into raw samples.
 * Returns { raw, counts, problems }.
 */
export function parseSync(text) {
  const sec = sections(text);
  const problems = [];
  const raw = {
    hr: pairs(sec, 'hr').map(({ t, v }) => ({ t, bpm: v })),
    hrv: pairs(sec, 'hrv'),
    rhr: pairs(sec, 'rhr'),
    resp: pairs(sec, 'resp'),
    spo2: pairs(sec, 'spo2'),
    temp: pairs(sec, 'temp'),
    energyDaily: pairs(sec, 'kcal'),
    stepsDaily: pairs(sec, 'steps'),
    sleep: [],
    workouts: [],
  };

  const sv = sec.sleep_v || [], ss = sec.sleep_s || [], se = sec.sleep_e || [], src = sec.sleep_src || [];
  for (let i = 0; i < Math.min(sv.length, ss.length, se.length); i++) {
    const stage = parseStage(sv[i]), start = parseDate(ss[i]), end = parseDate(se[i]);
    if (stage && start != null && end != null && end > start) {
      raw.sleep.push({ start, end, stage, source: src[i] || 'Apple Health' });
    }
  }

  const wn = sec.wo_n || [], ws = sec.wo_s || [], we = sec.wo_e || [];
  for (let i = 0; i < Math.min(ws.length, we.length); i++) {
    const start = parseDate(ws[i]), end = parseDate(we[i]);
    if (start != null && end != null) raw.workouts.push({ name: cleanWorkoutName(wn[i]), start, end });
  }

  if ((sec.hr_v || []).length && !raw.hr.length) {
    problems.push('Heart rate dates could not be read. In the Shortcut, set every Start Date to the ISO 8601 format.');
  }
  if (!raw.hr.length && !raw.hrv.length && !raw.sleep.length) {
    problems.push('No heart rate, HRV or sleep found in the copied text.');
  }
  const counts = {
    heartRate: raw.hr.length, hrv: raw.hrv.length, restingHR: raw.rhr.length, sleep: raw.sleep.length,
    workouts: raw.workouts.length, respiratory: raw.resp.length,
  };
  return { raw, counts, problems };
}

function cleanWorkoutName(s) {
  if (!s) return 'Workout';
  return String(s).replace(/^HKWorkoutActivityType/, '').replace(/([a-z])([A-Z])/g, '$1 $2').trim() || 'Workout';
}

/**
 * Turns parsed samples into DayInputs for the days the sync fully covers.
 * A day is rebuilt when heart-rate data reaches back to its start, or when it is today.
 */
export function daysFromSync(raw, profile, now = Date.now()) {
  const today = startOfDay(now);
  const earliest = raw.hr.length ? Math.min(...raw.hr.map((s) => s.t)) : today;
  const days = [];
  for (let d = today; d >= addDays(today, -6); d = addDays(d, -1)) {
    const covered = d === today || earliest <= d + 20 * 60_000;
    if (!covered) break;
    const energy = raw.energyDaily.filter((x) => startOfDay(x.t) === d).reduce((s, x) => s + x.v, 0);
    const steps = raw.stepsDaily.filter((x) => startOfDay(x.t) === d).reduce((s, x) => s + x.v, 0);
    days.push(buildDay(d, { ...raw, energy: raw.energyDaily.length ? energy : null, steps: raw.stepsDaily.length ? steps : null }, profile));
  }
  return days;
}
