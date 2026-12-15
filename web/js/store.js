// On-device storage. Days live in IndexedDB; small settings in localStorage.
// Nothing is sent anywhere.

import { dayKey, defaultProfile } from './engine.js';

const DB = 'baseline';
const DAYS = 'days';
let dbPromise = null;

function db() {
  dbPromise ||= new Promise((resolve, reject) => {
    const req = indexedDB.open(DB, 1);
    req.onupgradeneeded = () => req.result.createObjectStore(DAYS, { keyPath: 'key' });
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
  return dbPromise;
}

function tx(mode, fn) {
  return db().then((d) => new Promise((resolve, reject) => {
    const t = d.transaction(DAYS, mode);
    const out = fn(t.objectStore(DAYS));
    t.oncomplete = () => resolve(out?.result ?? out);
    t.onerror = () => reject(t.error);
  }));
}

export async function loadDays() {
  const rows = await tx('readonly', (s) => s.getAll());
  return rows.map((r) => r.inputs);
}

export function saveDays(days, { demo = false } = {}) {
  return tx('readwrite', (s) => {
    for (const inputs of days) s.put({ key: dayKey(inputs.day), inputs, demo, updatedAt: Date.now() });
  });
}

export function clearDays() {
  return tx('readwrite', (s) => s.clear());
}

// --- Settings ---

const read = (k, fallback) => {
  try { return JSON.parse(localStorage.getItem(k)) ?? fallback; } catch { return fallback; }
};
const write = (k, v) => localStorage.setItem(k, JSON.stringify(v));

export const settings = {
  get profile() { return { ...defaultProfile(), ...read('profile', {}) }; },
  set profile(p) { write('profile', p); },
  get lastSync() { return read('lastSync', null); },
  set lastSync(v) { write('lastSync', v); },
  get demo() { return read('demo', false); },
  set demo(v) { write('demo', v); },
  get syncPending() { return read('syncPending', null); },
  set syncPending(v) { write('syncPending', v); },
};

/** Asks the browser not to evict data under storage pressure. */
export async function persist() {
  try { return await navigator.storage?.persist?.(); } catch { return false; }
}
