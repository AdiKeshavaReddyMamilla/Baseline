// Scoring engine. A line-for-line port of Packages/BaselineCore (Swift), so the web
// app and the iPhone app give the same numbers. Times are milliseconds since epoch.

const MIN = 60_000;
const HOUR = 3_600_000;

export const clamp = (v, lo, hi) => Math.min(Math.max(v, lo), hi);
export const mean = (a) => (a.length ? a.reduce((s, x) => s + x, 0) / a.length : null);
export function sd(a) {
  if (a.length < 2) return null;
  const m = mean(a);
  return Math.sqrt(a.reduce((s, x) => s + (x - m) ** 2, 0) / (a.length - 1));
}

// ---------- Profile ----------

export const defaultProfile = () => ({ age: 30, sex: 'other', maxHROverride: null, baseSleepNeed: 7.75 * HOUR });
export const maxHR = (p) => p.maxHROverride || 208 - 0.7 * p.age;

// ---------- Strain ----------

export const Strain = {
  reserveFloor: 0.3,
  scaleConstant: 120,
  max: 21,
  maxGap: 10 * MIN,
  zoneBounds: [0.5, 0.6, 0.7, 0.8, 0.9],

  coefficients(sex) {
    return sex === 'male' ? [0.64, 1.92] : sex === 'female' ? [0.86, 1.67] : [0.75, 1.8];
  },

  /** samples: [{t, bpm}] in any order. */
  load(samples, start, end, profile, restingHR) {
    const s = samples.filter((x) => x.t >= start && x.t < end && x.bpm > 20 && x.bpm < 250).sort((a, b) => a.t - b.t);
    const [a, b] = this.coefficients(profile.sex);
    const mx = maxHR(profile);
    const reserve = Math.max(1, mx - restingHR);
    let trimp = 0, weighted = 0, total = 0, peak = null;
    const zones = [0, 0, 0, 0, 0];
    for (let i = 0; i < s.length; i++) {
      const next = i + 1 < s.length ? s[i + 1].t : end;
      const ms = Math.min(next - s[i].t, this.maxGap, end - s[i].t);
      if (ms <= 0) continue;
      const minutes = ms / MIN;
      weighted += s[i].bpm * ms;
      total += ms;
      peak = peak == null ? s[i].bpm : Math.max(peak, s[i].bpm);
      const f = clamp((s[i].bpm - restingHR) / reserve, 0, 1);
      if (f >= this.reserveFloor) trimp += minutes * f * a * Math.exp(b * f);
      const ofMax = s[i].bpm / mx;
      for (let z = this.zoneBounds.length - 1; z >= 0; z--) {
        if (ofMax >= this.zoneBounds[z]) { zones[z] += minutes; break; }
      }
    }
    return { trimp, zoneMinutes: zones, averageHR: total ? weighted / total : null, maxHR: peak };
  },

  fromTRIMP(trimp) {
    return trimp > 0 ? this.max * (1 - Math.exp(-trimp / this.scaleConstant)) : 0;
  },

  target(recovery) {
    const c = 6 + clamp(recovery, 0, 100) / 100 * 11;
    return [Math.max(0, c - 1.5), Math.min(this.max, c + 1.5)];
  },

  level(strain) {
    return strain < 10 ? 'Light' : strain < 14 ? 'Moderate' : strain < 18 ? 'High' : 'All out';
  },
};

// ---------- Sleep ----------

export const STAGES = ['inBed', 'awake', 'core', 'deep', 'rem', 'asleep'];
const isAsleep = (st) => st === 'core' || st === 'deep' || st === 'rem' || st === 'asleep';
const priority = { deep: 6, rem: 5, core: 4, asleep: 3, awake: 2, inBed: 1 };

export const Sleep = {
  sessionGap: HOUR,
  disturbanceThreshold: 2 * MIN,

  /** segments: [{start, end, stage, source}]. day: local midnight (ms). */
  analyze(segments, day) {
    const windowEnd = addHours(day, 18);
    const windowStart = windowEnd - 24 * HOUR;
    const source = this.preferredSource(segments);
    if (source == null) return { main: null, napDuration: 0 };
    const own = segments.filter((s) => s.source === source);
    const nights = this.sessions(own).map((g) => this.night(g, source))
      .filter((n) => n.end > windowStart && n.end <= windowEnd && asleepOf(n) > 0);
    if (!nights.length) return { main: null, napDuration: 0 };
    const main = nights.reduce((m, n) => (asleepOf(n) > asleepOf(m) ? n : m));
    const naps = nights.filter((n) => n !== main && n.start >= main.end).reduce((s, n) => s + asleepOf(n), 0);
    return { main, napDuration: naps };
  },

  preferredSource(segments) {
    const by = new Map();
    for (const s of segments) {
      if (!by.has(s.source)) by.set(s.source, []);
      by.get(s.source).push(s);
    }
    let best = null, rank = null;
    for (const [src, list] of by) {
      const staged = list.some((s) => s.stage === 'core' || s.stage === 'deep' || s.stage === 'rem') ? 1 : 0;
      const asleep = list.filter((s) => isAsleep(s.stage)).reduce((a, s) => a + (s.end - s.start), 0);
      if (!rank || staged > rank[0] || (staged === rank[0] && asleep > rank[1])) { best = src; rank = [staged, asleep]; }
    }
    return best;
  },

  sessions(segments) {
    const sorted = [...segments].sort((a, b) => a.start - b.start);
    const out = [];
    let cur = [], curEnd = -Infinity;
    for (const s of sorted) {
      if (cur.length && s.start - curEnd > this.sessionGap) { out.push(cur); cur = []; }
      cur.push(s);
      curEnd = Math.max(curEnd, s.end);
    }
    if (cur.length) out.push(cur);
    return out;
  },

  night(segments, source) {
    const bounds = [...new Set(segments.flatMap((s) => [s.start, s.end]))].sort((a, b) => a - b);
    const flat = [];
    for (let i = 0; i + 1 < bounds.length; i++) {
      const lo = bounds[i], hi = bounds[i + 1];
      let stage = null;
      for (const s of segments) {
        if (s.start <= lo && s.end >= hi && (stage == null || priority[s.stage] > priority[stage])) stage = s.stage;
      }
      if (stage == null) continue;
      const last = flat[flat.length - 1];
      if (last && last.stage === stage && last.end === lo) last.end = hi;
      else flat.push({ start: lo, end: hi, stage });
    }
    const totals = { inBed: 0, awake: 0, core: 0, deep: 0, rem: 0, asleep: 0 };
    for (const s of flat) totals[s.stage] += s.end - s.start;
    const first = flat.findIndex((s) => isAsleep(s.stage));
    let lastI = -1;
    for (let i = flat.length - 1; i >= 0; i--) if (isAsleep(flat[i].stage)) { lastI = i; break; }
    let disturbances = 0;
    if (first >= 0 && lastI > first) {
      for (let i = first; i <= lastI; i++) {
        if (flat[i].stage === 'awake' && flat[i].end - flat[i].start >= this.disturbanceThreshold) disturbances++;
      }
    }
    return {
      start: flat.length ? flat[0].start : segments[0].start,
      end: flat.length ? flat[flat.length - 1].end : segments[segments.length - 1].end,
      source,
      awake: totals.awake, core: totals.core, deep: totals.deep, rem: totals.rem, unspecified: totals.asleep,
      disturbances,
      segments: flat,
    };
  },
};

export const asleepOf = (n) => n.core + n.deep + n.rem + n.unspecified;
export const inBedOf = (n) => Math.max(n.end - n.start, asleepOf(n) + n.awake);
export const hasStages = (n) => n.core + n.deep + n.rem > 0;

export const SleepCoach = {
  strainThreshold: 8,
  needPerStrainPoint: 0.06 * HOUR,
  debtCarry: 0.3,
  debtNights: 3,
  maxNapCredit: 1.5 * HOUR,

  need(profile, yesterdayStrain, yesterdayNaps, previous) {
    const fromStrain = Math.max(0, (yesterdayStrain || 0) - this.strainThreshold) * this.needPerStrainPoint;
    const shortfalls = previous.slice(-this.debtNights).filter((n) => n.asleep != null).map((n) => Math.max(0, n.need - n.asleep));
    const fromDebt = (mean(shortfalls) || 0) * this.debtCarry;
    const napCredit = Math.min(yesterdayNaps, this.maxNapCredit);
    const base = profile.baseSleepNeed;
    return { base, fromStrain, fromDebt, napCredit, total: Math.max(0, base + fromStrain + fromDebt - napCredit) };
  },

  performance(asleep, need) {
    return need.total > 0 ? clamp(asleep / need.total, 0, 1) : 1;
  },

  consistency(nights) {
    if (nights.length < 2) return null;
    const minutes = (t) => {
      const d = new Date(t);
      const m = d.getHours() * 60 + d.getMinutes() + d.getSeconds() / 60;
      return m < 720 ? m + 720 : m - 720;
    };
    const a = sd(nights.map((n) => minutes(n.start)));
    const b = sd(nights.map((n) => minutes(n.end)));
    if (a == null || b == null) return null;
    return clamp(1 - (a + b) / 2 / 90, 0, 1);
  },
};

// ---------- Recovery ----------

function baseline(values, minimumCount, relFloor) {
  if (values.length < minimumCount) return null;
  const m = mean(values);
  const s = sd(values) || 0;
  return { mean: m, sd: Math.max(s, Math.abs(m) * relFloor), n: values.length };
}
const compare = (b, value) => ({ value, mean: b.mean, sd: b.sd, delta: value - b.mean, z: b.sd > 0 ? (value - b.mean) / b.sd : 0 });

export const Recovery = {
  baselineDays: 30,
  minimumDays: 4,
  settledDays: 14,
  weights: { hrv: 0.5, restingHR: 0.2, sleep: 0.2, respiratoryRate: 0.1 },

  band(score) {
    return score < 34 ? 'low' : score < 67 ? 'moderate' : 'high';
  },

  calculate(today, history, sleepPerformance) {
    const hrvLog = baseline(history.hrv.filter((x) => x > 0).map(Math.log), this.minimumDays, 0.03);
    const hrvLin = baseline(history.hrv, this.minimumDays, 0.05);
    const rhr = baseline(history.restingHR, this.minimumDays, 0.03);
    const resp = baseline(history.respiratoryRate, this.minimumDays, 0.03);
    const parts = [];
    const out = { hrv: null, restingHR: null, respiratoryRate: null };

    if (today.overnightHRV > 0 && hrvLog && hrvLin) {
      parts.push(['hrv', compare(hrvLog, Math.log(today.overnightHRV)).z]);
      out.hrv = compare(hrvLin, today.overnightHRV);
    }
    if (today.restingHR != null && rhr) {
      const c = compare(rhr, today.restingHR);
      parts.push(['restingHR', -c.z]);
      out.restingHR = c;
    }
    if (!parts.length) return null;
    if (sleepPerformance != null) parts.push(['sleep', clamp((sleepPerformance - 0.85) / 0.1, -3, 1.5)]);
    if (today.respiratoryRate != null && resp) {
      const c = compare(resp, today.respiratoryRate);
      parts.push(['respiratoryRate', -Math.max(0, Math.abs(c.z) - 0.5)]);
      out.respiratoryRate = c;
    }
    const totalW = parts.reduce((s, [m]) => s + this.weights[m], 0);
    const contributions = parts.map(([metric, z]) => ({ metric, weightedZ: clamp(z, -3, 3) * this.weights[metric] / totalW }));
    const composite = contributions.reduce((s, c) => s + c.weightedZ, 0);
    const score = clamp(100 / (1 + Math.exp(-1.7 * (composite + 0.3))), 1, 99);
    return {
      score, band: this.band(score), ...out, sleepPerformance, contributions,
      isCalibrating: history.hrv.length < this.settledDays,
    };
  },
};

// ---------- Days ----------

export function addHours(t, h) {
  const d = new Date(t);
  d.setHours(d.getHours() + h);
  return d.getTime();
}
export function addDays(t, n) {
  const d = new Date(t);
  d.setDate(d.getDate() + n);
  return d.getTime();
}
export function startOfDay(t) {
  const d = new Date(t);
  d.setHours(0, 0, 0, 0);
  return d.getTime();
}
export function dayKey(t) {
  const d = new Date(t);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}
export function dayFromKey(k) {
  const [y, m, d] = k.split('-').map(Number);
  return new Date(y, m - 1, d).getTime();
}

/** inputs: array of DayInputs ({day, overnightHRV, restingHR, ...}). Returns Map dayKey → scores. */
export function scoreDays(inputs, profile) {
  const sorted = [...inputs].sort((a, b) => a.day - b.day);
  const byKey = new Map(sorted.map((d) => [dayKey(d.day), d]));
  const needs = new Map();
  const result = new Map();

  sorted.forEach((today, index) => {
    const windowStart = addDays(today.day, -Recovery.baselineDays);
    const window = [];
    for (let i = index - 1; i >= 0 && sorted[i].day >= windowStart; i--) window.unshift(sorted[i]);
    const yesterday = byKey.get(dayKey(addDays(today.day, -1)));

    let sleep = null;
    if (today.sleep) {
      const previous = [];
      for (let off = SleepCoach.debtNights; off >= 1; off--) {
        const k = dayKey(addDays(today.day, -off));
        if (needs.has(k)) previous.push({ need: needs.get(k), asleep: byKey.get(k)?.sleep ? asleepOf(byKey.get(k).sleep) : null });
      }
      const need = SleepCoach.need(profile, yesterday ? Strain.fromTRIMP(yesterday.trimp) : null,
        yesterday?.napDuration || 0, previous);
      needs.set(dayKey(today.day), need.total);
      const recent = window.slice(-3).map((d) => d.sleep).filter(Boolean).concat([today.sleep]);
      sleep = { need, performance: SleepCoach.performance(asleepOf(today.sleep), need), consistency: SleepCoach.consistency(recent) };
    } else {
      needs.set(dayKey(today.day), profile.baseSleepNeed);
    }

    const history = {
      hrv: window.map((d) => d.overnightHRV).filter((x) => x != null),
      restingHR: window.map((d) => d.restingHR).filter((x) => x != null),
      respiratoryRate: window.map((d) => d.respiratoryRate).filter((x) => x != null),
    };
    const recovery = Recovery.calculate(today, history, sleep?.performance ?? null);
    result.set(dayKey(today.day), {
      day: today.day,
      recovery,
      sleep,
      strain: Strain.fromTRIMP(today.trimp),
      strainTarget: recovery ? Strain.target(recovery.score) : null,
    });
  });
  return result;
}

// ---------- From raw samples to one day ----------

const avgIn = (list, a, b) => mean(list.filter((x) => x.t >= a && x.t < b).map((x) => x.v));

/**
 * Builds DayInputs for one day from raw samples.
 * raw: { hr:[{t,bpm}], hrv:[{t,v}], rhr:[{t,v}], resp:[{t,v}], spo2:[{t,v}], temp:[{t,v}],
 *        sleep:[{start,end,stage,source}], workouts:[{name,start,end,kcal,distance}],
 *        energy:number|null, steps:number|null }
 * The arrays may cover more than the day; only what belongs to it is used.
 */
export function buildDay(day, raw, profile) {
  const dayEnd = addDays(day, 1);
  const { main, napDuration } = Sleep.analyze(raw.sleep || [], day);
  const [ws, we] = main ? [main.start, main.end + 30 * MIN] : [day, addHours(day, 10)];

  const rhrVals = (raw.rhr || []).filter((x) => x.t >= day && x.t < dayEnd).map((x) => x.v);
  const restingHR = mean(rhrVals);
  const hr = raw.hr || [];
  const load = Strain.load(hr, day, dayEnd, profile, restingHR ?? 60);
  const workouts = (raw.workouts || []).filter((w) => w.start >= day && w.start < dayEnd).map((w) => {
    const l = Strain.load(hr, w.start, w.end, profile, restingHR ?? 60);
    return {
      id: `${w.start}`, name: w.name, start: w.start, end: w.end, strain: Strain.fromTRIMP(l.trimp),
      averageHR: l.averageHR, maxHR: l.maxHR, kcal: w.kcal ?? null, distance: w.distance ?? null, zoneMinutes: l.zoneMinutes,
    };
  });

  let temp = avgIn(raw.temp || [], ws, we);
  if (temp != null && temp > 45) temp = (temp - 32) * 5 / 9; // Fahrenheit
  let spo2 = avgIn(raw.spo2 || [], ws, we);
  if (spo2 != null && spo2 > 1.5) spo2 /= 100; // percent

  return {
    day,
    overnightHRV: avgIn(raw.hrv || [], ws, we),
    restingHR,
    respiratoryRate: avgIn(raw.resp || [], ws, we),
    oxygenSaturation: spo2,
    wristTemperature: temp,
    sleep: main,
    napDuration,
    trimp: load.trimp,
    zoneMinutes: load.zoneMinutes,
    activeEnergyKcal: raw.energy ?? null,
    steps: raw.steps ?? null,
    workouts,
  };
}

export const hasAnyData = (d) => d.overnightHRV != null || d.restingHR != null || d.sleep != null || d.trimp > 0 || (d.steps || 0) > 0;
