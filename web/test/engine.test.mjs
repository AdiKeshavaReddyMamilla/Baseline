import test from 'node:test';
import assert from 'node:assert/strict';
import { Strain, Sleep, SleepCoach, Recovery, scoreDays, buildDay, asleepOf, inBedOf, defaultProfile } from '../js/engine.js';

const H = 3_600_000, M = 60_000;
const start = 1_700_000_000_000;
const male = { ...defaultProfile(), sex: 'male', age: 30 };
const series = (bpm, minutes, every) => Array.from({ length: Math.ceil(minutes * 60 / every) }, (_, i) => ({ t: start + i * every * 1000, bpm }));
const at = (d, h, m = 0) => new Date(2026, 11, d, h, m).getTime();

test('resting day has almost no strain', () => {
  const l = Strain.load(series(65, 16 * 60, 300), start, start + 24 * H, male, 55);
  assert.ok(Strain.fromTRIMP(l.trimp) < 0.01);
});

test('hard hour is high strain below the ceiling', () => {
  const l = Strain.load(series(165, 60, 5), start, start + H, male, 55);
  const s = Strain.fromTRIMP(l.trimp);
  assert.ok(s > 12 && s < 21, `strain ${s}`);
  assert.ok(Math.abs(l.zoneMinutes.reduce((a, b) => a + b) - 60) < 0.1);
});

test('gaps do not stretch samples', () => {
  const l = Strain.load([{ t: start, bpm: 170 }, { t: start + 3 * H, bpm: 170 }], start, start + 4 * H, male, 55);
  assert.ok(Math.abs(l.zoneMinutes.reduce((a, b) => a + b) - 20) < 0.01);
});

test('overlapping sources are not double counted', () => {
  const watch = [
    { start: at(14, 23), end: at(15, 2), stage: 'core', source: 'watch' },
    { start: at(15, 2), end: at(15, 3), stage: 'deep', source: 'watch' },
    { start: at(15, 3), end: at(15, 3, 10), stage: 'awake', source: 'watch' },
    { start: at(15, 3, 10), end: at(15, 6), stage: 'rem', source: 'watch' },
  ];
  const phone = [{ start: at(14, 22), end: at(15, 7), stage: 'inBed', source: 'phone' }];
  const n = Sleep.analyze([...watch, ...phone], at(15, 0)).main;
  assert.equal(n.source, 'watch');
  assert.equal(asleepOf(n), 6 * H + 50 * M);
  assert.equal(n.deep, H);
  assert.equal(n.disturbances, 1);
});

test('in bed does not hide stages, naps are separate', () => {
  const segs = [
    { start: at(14, 22), end: at(15, 7), stage: 'inBed', source: 'w' },
    { start: at(14, 23), end: at(15, 6), stage: 'core', source: 'w' },
    { start: at(15, 14), end: at(15, 14, 40), stage: 'core', source: 'w' },
  ];
  const r = Sleep.analyze(segs, at(15, 0));
  assert.equal(r.main.core, 7 * H);
  assert.equal(inBedOf(r.main), 9 * H);
  assert.equal(r.napDuration, 40 * M);
});

test('need grows with strain and debt', () => {
  const p = { ...defaultProfile(), baseSleepNeed: 8 * H };
  const rested = SleepCoach.need(p, 6, 0, []);
  const tired = SleepCoach.need(p, 18, 0, [{ need: 8 * H, asleep: 5 * H }]);
  assert.equal(rested.total, 8 * H);
  assert.ok(tired.total > rested.total + H);
});

const hist = { hrv: [48, 52, 50, 55, 47, 51, 49, 53, 50, 52, 46, 54, 50, 51], restingHR: [54, 55, 53, 56, 55, 54, 55, 53, 54, 56, 55, 54, 53, 55], respiratoryRate: Array(14).fill(14.5) };

test('recovery bands', () => {
  const mid = Recovery.calculate({ overnightHRV: 50.5, restingHR: 54.5, respiratoryRate: 14.5 }, hist, 0.85);
  assert.ok(mid.score > 45 && mid.score < 75);
  assert.equal(Recovery.calculate({ overnightHRV: 62, restingHR: 51, respiratoryRate: 14.5 }, hist, 1).band, 'high');
  assert.equal(Recovery.calculate({ overnightHRV: 36, restingHR: 61, respiratoryRate: 16.5 }, hist, 0.55).band, 'low');
  assert.equal(Recovery.calculate({ overnightHRV: 50, restingHR: 55 }, { hrv: [], restingHR: [], respiratoryRate: [] }, null), null);
});

test('scores a month from raw samples', () => {
  const days = Array.from({ length: 30 }, (_, i) => {
    const day = new Date(2026, 10, 1 + i).getTime();
    const raw = {
      hr: series(150, 40, 5).map((s) => ({ t: s.t - start + day + 7 * H, bpm: s.bpm })),
      hrv: [{ t: day + 3 * H, v: 50 + (i % 5) }],
      rhr: [{ t: day + 8 * H, v: 55 - (i % 3) }],
      resp: [{ t: day + 3 * H, v: 14.5 }],
      sleep: [{ start: day - H, end: day + 7 * H, stage: 'core', source: 'w' }],
    };
    return buildDay(day, raw, defaultProfile());
  });
  const scores = scoreDays(days, defaultProfile());
  const last = [...scores.values()].at(-1);
  assert.equal(scores.size, 30);
  assert.equal([...scores.values()][0].recovery, null);
  assert.ok(last.recovery && last.sleep.consistency != null && last.strainTarget && last.strain > 5);
});
