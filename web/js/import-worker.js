// Reads Apple Health's "Export All Health Data" file (export.zip or export.xml) in a
// background thread, streaming, so a multi-gigabyte history never sits in memory whole.
// Posts {type:'progress', done, total}, then {type:'done', days, profile} or {type:'error'}.

import { Unzip, UnzipInflate } from '../vendor/fflate.js';
import { buildDay, dayFromKey } from './engine.js';

const QUANTITY = {
  HKQuantityTypeIdentifierHeartRate: 'hr',
  HKQuantityTypeIdentifierRestingHeartRate: 'rhr',
  HKQuantityTypeIdentifierHeartRateVariabilitySDNN: 'hrv',
  HKQuantityTypeIdentifierRespiratoryRate: 'resp',
  HKQuantityTypeIdentifierOxygenSaturation: 'spo2',
  HKQuantityTypeIdentifierAppleSleepingWristTemperature: 'temp',
  HKQuantityTypeIdentifierActiveEnergyBurned: 'energy',
  HKQuantityTypeIdentifierStepCount: 'steps',
};
const SLEEP = 'HKCategoryTypeIdentifierSleepAnalysis';
const STAGE = {
  HKCategoryValueSleepAnalysisInBed: 'inBed',
  HKCategoryValueSleepAnalysisAwake: 'awake',
  HKCategoryValueSleepAnalysisAsleepCore: 'core',
  HKCategoryValueSleepAnalysisAsleepDeep: 'deep',
  HKCategoryValueSleepAnalysisAsleepREM: 'rem',
  HKCategoryValueSleepAnalysisAsleepUnspecified: 'asleep',
  HKCategoryValueSleepAnalysisAsleep: 'asleep',
};

// --- State, grouped by local calendar day ("2026-12-14") ---
const hrByDay = new Map();            // key → {buf: Uint32Array, n}; each entry = seconds-of-day << 8 | bpm
const pointsByDay = { rhr: new Map(), hrv: new Map(), resp: new Map(), spo2: new Map(), temp: new Map() };
const sumsByDay = { energy: new Map(), steps: new Map() };   // key → Map(source → sum)
const sleepByEndDay = new Map();      // key → [segment]
const workoutsByDay = new Map();      // key → [workout]
let me = null;
let currentWorkout = null;
/** Local day key; records before it are skipped. */
let sinceKey = null;

/** "2026-12-14 07:42:10 -0700" → epoch ms. */
function toEpoch(s) {
  const y = +s.slice(0, 4), mo = +s.slice(5, 7) - 1, d = +s.slice(8, 10);
  const h = +s.slice(11, 13), mi = +s.slice(14, 16), se = +s.slice(17, 19);
  const sign = s[20] === '-' ? -1 : 1;
  const off = sign * (+s.slice(21, 23) * 60 + +s.slice(23, 25));
  return Date.UTC(y, mo, d, h, mi, se) - off * 60_000;
}
const localKey = (s) => s.slice(0, 10);
const localSeconds = (s) => +s.slice(11, 13) * 3600 + +s.slice(14, 16) * 60 + +s.slice(17, 19);

function attr(tag, name) {
  const i = tag.indexOf(` ${name}="`);
  if (i < 0) return null;
  const start = i + name.length + 3;
  return tag.slice(start, tag.indexOf('"', start));
}

function push(map, key, value) {
  let list = map.get(key);
  if (!list) map.set(key, (list = []));
  list.push(value);
}

function addHR(key, seconds, bpm) {
  let e = hrByDay.get(key);
  if (!e) hrByDay.set(key, (e = { buf: new Uint32Array(512), n: 0 }));
  if (e.n === e.buf.length) {
    const grown = new Uint32Array(e.buf.length * 2);
    grown.set(e.buf);
    e.buf = grown;
  }
  e.buf[e.n++] = (seconds << 8) | Math.min(255, Math.max(0, Math.round(bpm)));
}

function handleTag(tag) {
  if (tag.startsWith('<Record ')) {
    const type = attr(tag, 'type');
    const start = attr(tag, 'startDate');
    if (!type || !start) return;
    if (sinceKey && type !== SLEEP && localKey(start) < sinceKey) return;
    const q = QUANTITY[type];
    if (q) {
      let v = parseFloat(attr(tag, 'value'));
      if (!Number.isFinite(v)) return;
      if (q === 'hr') return addHR(localKey(start), localSeconds(start), v);
      if (q === 'energy' || q === 'steps') {
        if (q === 'energy' && attr(tag, 'unit') === 'kJ') v /= 4.184;
        const key = localKey(start), src = attr(tag, 'sourceName') || '';
        let bySource = sumsByDay[q].get(key);
        if (!bySource) sumsByDay[q].set(key, (bySource = new Map()));
        bySource.set(src, (bySource.get(src) || 0) + v);
        return;
      }
      if (q === 'temp' && attr(tag, 'unit') === 'degF') v = (v - 32) * 5 / 9;
      push(pointsByDay[q], localKey(start), { t: toEpoch(start), v });
      return;
    }
    if (type === SLEEP) {
      const stage = STAGE[attr(tag, 'value')];
      const end = attr(tag, 'endDate');
      if (!stage || !end) return;
      if (sinceKey && localKey(end) < sinceKey) return;
      push(sleepByEndDay, localKey(end), {
        start: toEpoch(start), end: toEpoch(end), stage, source: attr(tag, 'sourceName') || 'Apple Health',
      });
    }
    return;
  }
  if (tag.startsWith('<Workout ')) {
    const start = attr(tag, 'startDate'), end = attr(tag, 'endDate');
    if (!start || !end) return;
    if (sinceKey && localKey(start) < sinceKey) { currentWorkout = null; return; }
    let kcal = parseFloat(attr(tag, 'totalEnergyBurned'));
    let distance = parseFloat(attr(tag, 'totalDistance'));
    if (attr(tag, 'totalDistanceUnit') === 'mi') distance *= 1609.344;
    else if (attr(tag, 'totalDistanceUnit') === 'km') distance *= 1000;
    currentWorkout = {
      name: (attr(tag, 'workoutActivityType') || 'Workout').replace('HKWorkoutActivityType', '').replace(/([a-z])([A-Z])/g, '$1 $2'),
      start: toEpoch(start), end: toEpoch(end),
      kcal: Number.isFinite(kcal) ? kcal : null,
      distance: Number.isFinite(distance) ? distance : null,
    };
    push(workoutsByDay, localKey(start), currentWorkout);
    if (tag.endsWith('/>')) currentWorkout = null;
    return;
  }
  if (tag.startsWith('<WorkoutStatistics ') && currentWorkout) {
    const type = attr(tag, 'type'), sum = parseFloat(attr(tag, 'sum'));
    if (!Number.isFinite(sum)) return;
    if (type === 'HKQuantityTypeIdentifierActiveEnergyBurned') currentWorkout.kcal = attr(tag, 'unit') === 'kJ' ? sum / 4.184 : sum;
    if (/Distance/.test(type || '')) {
      const unit = attr(tag, 'unit');
      currentWorkout.distance = unit === 'mi' ? sum * 1609.344 : unit === 'km' ? sum * 1000 : sum;
    }
    return;
  }
  if (tag.startsWith('</Workout>')) { currentWorkout = null; return; }
  if (tag.startsWith('<Me ')) me = tag;
}

// --- Streaming tag scanner ---
const decoder = new TextDecoder();
let carry = '';
export function feed(bytes, final) {
  const text = carry + decoder.decode(bytes, { stream: !final });
  let pos = 0;
  for (;;) {
    const open = text.indexOf('<', pos);
    if (open < 0) { pos = text.length; break; }
    const close = text.indexOf('>', open);
    if (close < 0) { pos = open; break; }
    const c = text.charCodeAt(open + 1);
    // Only R(ecord), W(orkout…), /W, M(e) matter.
    if (c === 82 || c === 87 || c === 77 || (c === 47 && text.charCodeAt(open + 2) === 87)) {
      handleTag(text.slice(open, close + 1));
    }
    pos = close + 1;
  }
  carry = text.slice(pos);
}

/** Age and sex from the export's <Me> element, only where they are filled in. */
export function profileFromMe() {
  const p = {};
  if (!me) return p;
  const dob = attr(me, 'HKCharacteristicTypeIdentifierDateOfBirth');
  if (dob) {
    const age = Math.floor((Date.now() - new Date(dob).getTime()) / (365.25 * 86_400_000));
    if (age > 10 && age < 110) p.age = age;
  }
  const sex = attr(me, 'HKCharacteristicTypeIdentifierBiologicalSex');
  if (sex === 'HKBiologicalSexMale') p.sex = 'male';
  else if (sex === 'HKBiologicalSexFemale') p.sex = 'female';
  return p;
}

const prevKey = (key) => {
  const d = new Date(dayFromKey(key));
  d.setDate(d.getDate() - 1);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};

export function finish(profile) {
  const keys = new Set([...hrByDay.keys(), ...sleepByEndDay.keys(), ...pointsByDay.rhr.keys(), ...pointsByDay.hrv.keys()]);
  const sorted = [...keys].sort();
  const days = [];
  sorted.forEach((key, i) => {
    const day = dayFromKey(key);
    const prev = prevKey(key);
    const hrEntry = hrByDay.get(key);
    const hr = [];
    if (hrEntry) {
      for (let j = 0; j < hrEntry.n; j++) hr.push({ t: day + (hrEntry.buf[j] >>> 8) * 1000, bpm: hrEntry.buf[j] & 255 });
    }
    const pts = (m) => [...(m.get(prev) || []), ...(m.get(key) || [])];
    const maxBySource = (m) => {
      const bySource = m.get(key);
      return bySource ? Math.max(...bySource.values()) : null;
    };
    const d = buildDay(day, {
      hr,
      rhr: pointsByDay.rhr.get(key) || [],
      hrv: pts(pointsByDay.hrv), resp: pts(pointsByDay.resp), spo2: pts(pointsByDay.spo2), temp: pts(pointsByDay.temp),
      sleep: [...(sleepByEndDay.get(prev) || []), ...(sleepByEndDay.get(key) || [])],
      workouts: workoutsByDay.get(key) || [],
      energy: maxBySource(sumsByDay.energy),
      steps: maxBySource(sumsByDay.steps),
    }, profile);
    days.push(d);
    if (i % 50 === 0) post({ type: 'building', done: i, total: sorted.length });
  });
  return days;
}

const post = (m) => (typeof globalThis.postMessage === 'function' && typeof window === 'undefined' ? globalThis.postMessage(m) : undefined);

globalThis.onmessage = async ({ data }) => {
  try {
    const { file, profile: given, since } = data;
    sinceKey = since || null;
    const total = file.size;
    let done = 0;
    const reader = file.stream().getReader();
    const report = () => post({ type: 'progress', done, total });

    if (/\.xml$/i.test(file.name)) {
      for (;;) {
        const { done: end, value } = await reader.read();
        if (end) { feed(new Uint8Array(0), true); break; }
        feed(value, false);
        done += value.length;
        report();
      }
    } else {
      let found = false;
      const unzip = new Unzip();
      unzip.register(UnzipInflate);
      unzip.onfile = (f) => {
        if (/(^|\/)export\.xml$/.test(f.name)) {
          found = true;
          f.ondata = (err, chunk, final) => {
            if (err) throw err;
            feed(chunk, final);
          };
          f.start();
        }
      };
      for (;;) {
        const { done: end, value } = await reader.read();
        if (end) { unzip.push(new Uint8Array(0), true); break; }
        unzip.push(value);
        done += value.length;
        report();
      }
      if (!found) throw new Error('No export.xml inside this file. Choose the export.zip from Apple Health.');
    }

    const fromHealth = profileFromMe();
    const profile = { ...given, ...fromHealth };
    const days = finish(profile);
    post({ type: 'done', days, profile: Object.keys(fromHealth).length ? profile : null });
  } catch (e) {
    post({ type: 'error', message: e.message || String(e) });
  }
};
