// Ninety days of plausible Apple Watch data, so the app can be explored before
// any real data is connected. Built from raw samples through the same engine.

import { addDays, addHours, buildDay, startOfDay } from './engine.js';

export function demoDays(profile, now = Date.now()) {
  let seed = 11;
  const rnd = () => (seed = (seed * 9301 + 49297) % 233280) / 233280;
  const today = startOfDay(now);
  const days = [];
  for (let i = 89; i >= 0; i--) {
    const day = addDays(today, -i);
    const fitness = Math.sin(i / 9) * 4;
    const trained = rnd() < 0.62;
    const hr = [];
    const end = i === 0 ? Math.min(now, addDays(day, 1)) : addDays(day, 1);
    for (let t = addHours(day, 7); t < Math.min(end, addHours(day, 23)); t += 5 * 60_000) {
      hr.push({ t, bpm: 62 + rnd() * 18 + (rnd() < 0.08 ? 30 : 0) });
    }
    const workouts = [];
    if (trained && (i > 0 || new Date(now).getHours() > 18)) {
      const start = addHours(day, 17 + Math.floor(rnd() * 2));
      const minutes = 30 + Math.floor(rnd() * 50);
      const effort = 135 + rnd() * 35;
      for (let s = 0; s < minutes * 60; s += 5) hr.push({ t: start + s * 1000, bpm: effort + Math.sin(s / 200) * 8 });
      const kinds = ['Running', 'Cycling', 'Strength Training', 'HIIT'];
      workouts.push({ name: kinds[Math.floor(rnd() * kinds.length)], start, end: start + minutes * 60_000, kcal: minutes * (7 + rnd() * 5) });
    }
    const bed = addHours(day, -1) + Math.floor((rnd() - 0.5) * 70) * 60_000;
    const length = (6.3 + rnd() * 2.1) * 60;
    const sleep = [];
    let t = bed;
    const cycle = ['core', 'deep', 'core', 'rem'];
    let k = 0;
    while (t < bed + length * 60_000) {
      const stage = rnd() < 0.05 ? 'awake' : cycle[k++ % 4];
      const mins = stage === 'awake' ? 3 + rnd() * 6 : stage === 'deep' ? 15 + rnd() * 30 : stage === 'rem' ? 12 + rnd() * 25 : 20 + rnd() * 40;
      sleep.push({ start: t, end: t + mins * 60_000, stage, source: 'Apple Watch' });
      t += mins * 60_000;
    }
    const hrv = 52 + fitness + (rnd() - 0.5) * 12 - (length < 420 ? 4 : 0);
    days.push(buildDay(day, {
      hr, workouts, sleep,
      hrv: [{ t: bed + 3 * 3_600_000, v: hrv }],
      rhr: [{ t: addHours(day, 9), v: 54 - fitness / 2 + (rnd() - 0.5) * 3 }],
      resp: [{ t: bed + 2 * 3_600_000, v: 14.4 + (rnd() - 0.5) * 0.8 }],
      spo2: [{ t: bed + 2 * 3_600_000, v: 0.96 + rnd() * 0.03 }],
      energy: 350 + rnd() * 500 + (workouts[0]?.kcal || 0),
      steps: 5000 + Math.floor(rnd() * 9000),
    }, profile));
  }
  return days;
}
