import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { defaultProfile } from '../js/engine.js';

test('an import can start at a chosen day', async () => {
  const messages = [];
  globalThis.postMessage = (m) => messages.push(m);
  await import('../js/import-worker.js');
  const file = Object.assign(new Blob([readFileSync(process.env.EXPORT_ZIP)]), { name: 'export.zip' });
  await globalThis.onmessage({ data: { file, profile: defaultProfile(), since: '2026-11-15' } });
  const done = messages.find((m) => m.type === 'done');
  assert.ok(done, JSON.stringify(messages.at(-1)));
  const days = done.days.map((d) => new Date(d.day).getDate()).sort((a, b) => a - b);
  assert.deepEqual(days, [15, 16, 17, 18, 19, 20]);
  const first = done.days.find((d) => new Date(d.day).getDate() === 15);
  assert.ok(first.sleep && first.overnightHRV && first.workouts.length === 1, 'the first day is complete');
});
