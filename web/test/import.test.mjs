import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { asleepOf, scoreDays, defaultProfile } from '../js/engine.js';

test('imports an Apple Health export.zip', async () => {
  const messages = [];
  globalThis.postMessage = (m) => messages.push(m);
  await import('../js/import-worker.js');
  const bytes = readFileSync(process.env.EXPORT_ZIP);
  const file = Object.assign(new Blob([bytes]), { name: 'export.zip' });
  await globalThis.onmessage({ data: { file, profile: defaultProfile() } });

  const done = messages.find((m) => m.type === 'done');
  assert.ok(done, JSON.stringify(messages.at(-1)));
  assert.equal(done.days.length, 20);
  assert.equal(done.profile.sex, 'male');
  const d = done.days.find((x) => new Date(x.day).getDate() === 10);
  assert.equal(d.sleep.source, 'Apple Watch');
  assert.equal(asleepOf(d.sleep), (480 - 5) * 60_000);
  assert.equal(d.sleep.disturbances, 1);
  assert.equal(d.steps, 9000, 'steps use the larger source, not the sum');
  assert.equal(d.workouts.length, 1);
  assert.equal(d.workouts[0].name, 'Running');
  assert.equal(Math.round(d.workouts[0].kcal), 480);
  assert.ok(d.workouts[0].strain > 8, `workout strain ${d.workouts[0].strain}`);
  assert.ok(d.overnightHRV >= 48 && d.restingHR > 50 && d.respiratoryRate === 14.5);
  const scores = scoreDays(done.days, done.profile);
  assert.ok([...scores.values()].at(-2).recovery, 'recovery after a few days');
});
