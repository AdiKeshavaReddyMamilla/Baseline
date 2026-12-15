import test from 'node:test';
import assert from 'node:assert/strict';
import { parseSync, daysFromSync, looksLikeSync, parseNumber, parseStage } from '../js/sync.js';
import { defaultProfile, asleepOf } from '../js/engine.js';

const iso = (d) => {
  const p = (n) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}:00-07:00`;
};

test('parses numbers and stages the way Shortcuts writes them', () => {
  assert.equal(parseNumber('1,234.5'), 1234.5);
  assert.equal(parseNumber('14,5'), 14.5);
  assert.equal(parseNumber('72 count/min'), 72);
  assert.equal(parseStage('Asleep (Core)'), 'core');
  assert.equal(parseStage('Deep'), 'deep');
  assert.equal(parseStage('In Bed'), 'inBed');
});

test('turns synced text into today and yesterday', () => {
  const now = new Date(2026, 11, 15, 9, 0).getTime();
  const start = new Date(2026, 11, 12, 9, 0);
  const hrT = [], hrV = [];
  for (let m = 0; m < 3 * 24 * 60; m += 5) {
    const d = new Date(start.getTime() + m * 60_000);
    hrT.push(iso(d));
    hrV.push(d.getHours() === 18 ? '160' : '66');
  }
  const night = (d) => [new Date(2026, 11, d - 1, 23, 0), new Date(2026, 11, d, 7, 0)];
  const [s1, e1] = night(15), [s0, e0] = night(14);
  const text = [
    'BASELINE SYNC',
    '#hr_v', ...hrV, '#hr_t', ...hrT,
    '#hrv_v', '55', '49', '#hrv_t', iso(new Date(2026, 11, 14, 3)), iso(new Date(2026, 11, 15, 3)),
    '#rhr_v', '54', '55', '#rhr_t', iso(new Date(2026, 11, 14, 8)), iso(new Date(2026, 11, 15, 8)),
    '#sleep_v', 'Core', 'Asleep (Core)', '#sleep_s', iso(s0), iso(s1), '#sleep_e', iso(e0), iso(e1),
    '#sleep_src', "Adi's Apple Watch", "Adi's Apple Watch",
    '#wo_n', 'Running', '#wo_s', iso(new Date(2026, 11, 14, 18)), '#wo_e', iso(new Date(2026, 11, 14, 19)),
    '#steps_v', '8,120', '#steps_t', iso(new Date(2026, 11, 15, 0)),
  ].join('\n');

  assert.ok(looksLikeSync(text));
  const { raw, problems } = parseSync(text);
  assert.deepEqual(problems, []);
  const days = daysFromSync(raw, defaultProfile(), now);
  assert.equal(days.length, 3, 'today plus the two fully covered days');
  const [today, yesterday] = days;
  assert.equal(asleepOf(today.sleep), 8 * 3_600_000);
  assert.equal(today.overnightHRV, 49);
  assert.equal(today.steps, 8120);
  assert.equal(yesterday.workouts[0].name, 'Running');
  assert.ok(yesterday.workouts[0].strain > 5);
});

test('explains a sync without readable dates', () => {
  const { problems } = parseSync('BASELINE SYNC\n#hr_v\n70\n#hr_t\nyesterday');
  assert.match(problems[0], /ISO 8601/);
});
