// Checks firebase/database.rules.json against the Realtime Database emulator: who may read and
// write, and that every write the two apps, the simulator and the ESP32 make still passes the
// validation, while bad or oversized data is refused.
//
//   npm ci --prefix tests
//   npx firebase-tools@13 emulators:exec --only database --project demo-smart-farming "node tests/rules_test.mjs"
//
// CI runs it on every pull request (.github/workflows/checks.yml). Needs Java 11 or later.
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { ref, get, set, update, push, remove } from 'firebase/database';
import { setLogLevel } from 'firebase/app';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

setLogLevel('silent'); // refused writes are expected here; the checks below say which
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const [host, port] = (process.env.FIREBASE_DATABASE_EMULATOR_HOST || '127.0.0.1:9000').split(':');

const env = await initializeTestEnvironment({
  projectId: 'demo-smart-farming',
  database: { host, port: +port, rules: readFileSync(path.join(ROOT, 'firebase/database.rules.json'), 'utf8') },
});

let failed = 0, passed = 0;
async function check(name, f) {
  try { await f(); passed++; console.log(`ok   ${name}`); }
  catch (e) { failed++; console.log(`FAIL ${name}\n     ${e && e.message}`); }
}

const now = Date.now();
const goodConfig = { crop: 'tomato', stage: 'vegetative', soil: 'loam', fc: 25, wp: 12, p: 0.4, dryLimit: 19.8, maxRunMin: 30, loc: 'Pune', updatedAt: now };

async function reset() {
  await env.clearDatabase();
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.database();
    await set(ref(db, 'members'), { member: true, esp32: true });
    await set(ref(db, 'config'), goodConfig);
    await set(ref(db, 'alerts/3'), { type: 'dry', title: 'Dry soil', message: 'Moisture 19.5% reached the dry limit of 19.8%.', time: now, ack: false, seq: 3 });
  });
}

const member = () => env.authenticatedContext('member', { firebase: { sign_in_provider: 'password' } }).database();
const esp32 = () => env.authenticatedContext('esp32', { firebase: { sign_in_provider: 'password' } }).database();
const stranger = () => env.authenticatedContext('stranger', { firebase: { sign_in_provider: 'google.com' } }).database();
const visitor = () => env.authenticatedContext('anon', { firebase: { sign_in_provider: 'anonymous' } }).database();
const nobody = () => env.unauthenticatedContext().database();

await reset();

await check('a member reads the farm; a stranger, a visitor and nobody cannot', async () => {
  await assertSucceeds(get(ref(member(), 'config')));
  for (const db of [stranger(), visitor(), nobody()]) {
    await assertFails(get(ref(db, 'config')));
    await assertFails(get(ref(db, 'sensors/latest')));
  }
});

await check('nobody can add themselves to the members list, not even a member', async () => {
  await assertFails(set(ref(stranger(), 'members/stranger'), true));
  await assertFails(set(ref(member(), 'members/stranger'), true));
  await assertFails(remove(ref(member(), 'members/esp32')));
});

await check('strangers cannot switch the pump or change the setup', async () => {
  await assertFails(set(ref(stranger(), 'pump/command'), { command: 'ON', requestedAt: now }));
  await assertFails(set(ref(visitor(), 'config'), goodConfig));
});

await check('pump commands: ON, OFF and AUTO only', async () => {
  for (const c of ['ON', 'OFF', 'AUTO']) await assertSucceeds(set(ref(member(), 'pump/command'), { command: c, requestedAt: now }));
  await assertFails(set(ref(member(), 'pump/command'), { command: 'BLAST', requestedAt: now }));
});

await check('config: what both apps write is accepted', async () => {
  await assertSucceeds(set(ref(member(), 'config'), goodConfig));
  await assertSucceeds(set(ref(member(), 'config'), { ...goodConfig, crop: 'maize', stage: 'tasseling', soil: 'clay', p: 0.413, dryLimit: 30.2, maxRunMin: 120, loc: '' }));
  await assertSucceeds(set(ref(member(), 'config'), { ...goodConfig, crop: 'onion', stage: 'bulb', soil: 'sandy', maxRunMin: 1 }));
});

await check('config: bad values, extra fields and long text are refused', async () => {
  const bad = [
    { ...goodConfig, crop: 'rice' }, { ...goodConfig, soil: 'rock' }, { ...goodConfig, stage: 'Flowering!' },
    { ...goodConfig, maxRunMin: 0 }, { ...goodConfig, maxRunMin: 500 }, { ...goodConfig, maxRunMin: '30' },
    { ...goodConfig, fc: 140 }, { ...goodConfig, p: 2 }, { ...goodConfig, loc: 'x'.repeat(81) },
    { ...goodConfig, admin: true }, { crop: 'tomato' },
  ];
  for (const c of bad) await assertFails(set(ref(member(), 'config'), c));
  await assertFails(set(ref(member(), 'config/maxRunMin'), 999));
  await assertSucceeds(set(ref(member(), 'config/maxRunMin'), 45));
});

await check('alerts: the apps, the simulator and the ESP32 can write theirs; acknowledge works', async () => {
  await assertSucceeds(push(ref(member(), 'alerts'), { type: 'disease', title: 'Disease detected', message: 'Tomato: Late blight, 91% confidence', time: now, ack: false }));
  await assertSucceeds(update(ref(member(), '/'), { 'alerts/4': { type: 'pump', title: 'Pump ON', message: 'Auto, moisture 19.5%', time: now, ack: false, seq: 4, key: '4' } }));
  await assertSucceeds(update(ref(esp32(), '/'), { 'alerts/5': { type: 'fault', title: 'Sensor fault', message: 'No valid reading for 3 cycles', time: now, ack: false, seq: 5 } }));
  await assertSucceeds(set(ref(member(), 'alerts/3/ack'), true));
  await assertSucceeds(update(ref(member(), '/'), { 'alerts/3/ack': true, 'alerts/4/ack': true }));
  await assertSucceeds(remove(ref(member(), 'alerts')));
});

await check('alerts: missing fields, wrong types and huge messages are refused', async () => {
  await assertFails(push(ref(member(), 'alerts'), { type: 'dry', title: 'x', time: now }));
  await assertFails(push(ref(member(), 'alerts'), { type: 'dry', title: 'x', message: 'y'.repeat(501), time: now }));
  await assertFails(push(ref(member(), 'alerts'), { type: 'dry', title: 'x', message: 'y', time: 'now' }));
  await assertFails(set(ref(member(), 'alerts/99/ack'), true), 'acknowledging an alert that is gone does not make a half alert');
});

await check('leaf checks: the apps\' record is accepted, anything else refused', async () => {
  const scan = { class: 'Tomato___Late_blight', crop: 'Tomato', name: 'Late blight', confidence: 0.912, accepted: true, time: now };
  await assertSucceeds(push(ref(member(), 'disease'), scan));
  await assertFails(push(ref(member(), 'disease'), { ...scan, confidence: 1.5 }));
  await assertFails(push(ref(member(), 'disease'), { ...scan, photo: 'data:image/png;base64,...' }));
  await assertFails(push(ref(stranger(), 'disease'), scan));
});

await check('the ESP32 account writes its readings, status, history and device record', async () => {
  await assertSucceeds(update(ref(esp32(), '/'), {
    'sensors/latest': { moisture: 22.4, temperature: 29.1, humidity: 58, timestamp: now },
    'sensors/history/7': { moisture: 22.4, temperature: 29.1, humidity: 58, pump: false, seq: 7, timestamp: now },
    'pump/status': { state: 'OFF', mode: 'AUTO', startTime: null, runMin: 0 },
    'pump/runs/2': { t: now, dur: 12, m: 'Auto', why: 'field capacity reached', sm: 19.6, seq: 2 },
    'device/heartbeat': now, 'device/source': 'esp32', 'device/firmware': '1.0.0', 'device/rssi': -61,
  }));
  await assertSucceeds(remove(ref(esp32(), 'pump/command')));
});

await check('"Report this answer": anyone signed in can add one, nobody can read or change one', async () => {
  const r = { question: 'Should I water?', answer: 'Not yet.', lang: 'en', model: 'gemini', time: now };
  const added = await assertSucceeds(push(ref(visitor(), 'aiReports'), r));
  await assertFails(get(ref(visitor(), `aiReports/${added.key}`)));
  await assertFails(set(ref(visitor(), `aiReports/${added.key}`), { ...r, answer: 'changed' }));
  await assertFails(push(ref(nobody(), 'aiReports'), r));
  await assertFails(push(ref(visitor(), 'aiReports'), { ...r, lang: 'fr' }));
  await assertFails(push(ref(visitor(), 'aiReports'), { ...r, extra: 1 }));
});

await env.cleanup();
console.log(`\n${passed} passed, ${failed} failed`);
process.exit(failed ? 1 : 0);
