// Checks the web app (index.html) in jsdom, the way a browser runs it, against a made-up
// Firebase: offline demo, a team member, an account that is not on the members list, the
// profile page in all three languages, failed writes, a dropped connection, the field
// setup limits and keyboard use of the tabs.
//
//   npm ci --prefix tests && node tests/web_test.mjs
//
// CI runs it on every pull request (.github/workflows/checks.yml).
import { JSDOM, VirtualConsole } from 'jsdom';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import assert from 'node:assert/strict';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = (p) => readFileSync(path.join(ROOT, p), 'utf8');
const STR = JSON.parse(read('i18n/strings.json')).strings;
const tr = (lang, k, v = {}) => STR[k][lang].replace(/\{(\w+)\}/g, (m, n) => (n in v ? v[n] : m));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

let failed = 0, passed = 0;
async function check(name, f) {
  try { await f(); passed++; console.log(`ok   ${name}`); }
  catch (e) { failed++; console.log(`FAIL ${name}\n     ${e && e.stack ? e.stack.split('\n').slice(0, 4).join('\n     ') : e}`); }
}

/** A Firebase compat SDK stand-in, enough for js/app.js. */
function fakeFirebase({ user = null, denied = false, writeError = null } = {}) {
  const calls = [], listeners = {};
  const snap = (v) => ({ val: () => v, exists: () => v != null });
  const deny = () => Object.assign(new Error('PERMISSION_DENIED: Permission denied'), { code: 'PERMISSION_DENIED' });
  const write = (kind, p, v) => { calls.push([kind, p, v]); return writeError ? Promise.reject(writeError()) : Promise.resolve(); };
  const ref = (p = '/') => ({
    once: () => (denied ? Promise.reject(deny()) : Promise.resolve(snap(p === 'device' ? {} : null))),
    on: (ev, cb) => { (listeners[p] = listeners[p] || []).push(cb); cb(snap(p === '.info/connected' ? true : null)); },
    set: (v) => write('set', p, v),
    update: (v) => write('update', p, v),
    remove: () => write('remove', p),
    push: (v) => write('push', p, v),
    orderByKey: () => ({ limitToLast: () => ({ on: (ev, cb) => cb(snap(null)) }) }),
  });
  const authState = { currentUser: user };
  const auth = {
    get currentUser() { return authState.currentUser; },
    onAuthStateChanged: (cb) => { setTimeout(() => cb(authState.currentUser)); return () => {}; },
    signInAnonymously: async () => { authState.currentUser = { uid: 'anon', isAnonymous: true, providerData: [] }; },
    signOut: async () => { calls.push(['signOut']); authState.currentUser = null; },
    sendPasswordResetEmail: async (e) => { calls.push(['reset', e]); },
    signInWithEmailAndPassword: async () => {}, createUserWithEmailAndPassword: async () => {}, signInWithPopup: async () => {},
  };
  const fb = {
    apps: [],
    initializeApp() { fb.apps.push({}); },
    auth: Object.assign(() => auth, { GoogleAuthProvider: function () {} }),
    database: () => ({ ref }),
  };
  return { fb, calls, listeners };
}

function memberUser(over = {}) {
  const calls = [];
  return Object.assign({
    uid: 'uid-vedant', email: 'vedant@example.com', displayName: '', isAnonymous: false, emailVerified: false,
    providerData: [{ providerId: 'password' }],
    metadata: { creationTime: 'Tue, 01 Dec 2026 10:00:00 GMT', lastSignInTime: 'Wed, 23 Dec 2026 09:00:00 GMT' },
    calls,
    async updateProfile(p) { calls.push(['name', p.displayName]); this.displayName = p.displayName; },
    async sendEmailVerification() { calls.push(['verify']); },
    async delete() { calls.push(['delete']); },
  }, over);
}

/** Loads index.html with its own scripts (CDN scripts left out), optionally with a fake Firebase. */
async function open({ firebase = null, lang = null, hash = '' } = {}) {
  let html = read('index.html')
    .replace(/<script src="https:[^"]+"><\/script>\n?/g, '')
    .replace(/<link [^>]*fonts[^>]*>\n?/g, '')
    .replace(/<script src="(js\/[^"]+)"><\/script>/g, (m, p) => `<script>${read(p)}</script>`);
  const errors = [];
  const vc = new VirtualConsole();
  vc.on('jsdomError', (e) => errors.push(String(e && e.message || e)));
  const dom = new JSDOM(html, {
    url: 'https://vedantkasat.github.io/smart-farming-web/' + hash, runScripts: 'dangerously', pretendToBeVisual: true, virtualConsole: vc,
    beforeParse(w) {
      if (lang) w.localStorage.setItem('sf-lang', lang);
      if (firebase) w.firebase = firebase;
      // jsdom has no canvas, dialogs, clipboard or fetch of local files: just enough of each.
      w.HTMLCanvasElement.prototype.getContext = () => new Proxy({}, { get: (t, k) => (k === 'measureText' ? () => ({ width: 10 }) : () => {}) });
      w.HTMLDialogElement.prototype.showModal = function () { this.open = true; };
      w.HTMLDialogElement.prototype.close = function (v) { if (v !== undefined) this.returnValue = v; this.open = false; this.dispatchEvent(new w.Event('close')); };
      w.fetch = async (u) => {
        const p = String(u);
        if (/^model\//.test(p)) return { json: async () => JSON.parse(read(p)) };
        throw new Error('no network in tests: ' + p);
      };
      w.matchMedia = () => ({ matches: false, addListener() {}, removeListener() {} });
    },
  });
  const w = dom.window;
  await sleep(150); // boot: Cloud.init and Login.setup
  return { w, d: w.document, $: (id) => w.document.getElementById(id), errors, run: (code) => w.eval(code) };
}

const visibleText = (el) => {
  let out = '';
  const walk = (n) => {
    if (n.nodeType === 3) { out += n.textContent + ' '; return; }
    if (n.nodeType !== 1 || n.hidden || n.tagName === 'SCRIPT') return;
    for (const c of n.childNodes) walk(c);
  };
  walk(el);
  return out;
};

const pubspecVersion = read('flutter_app/pubspec.yaml').match(/^version:\s*([\d.]+)\+/m)[1];

await check('offline demo: boots without Firebase, no errors, profile asks to sign in', async () => {
  const { $, d, errors, w } = await open();
  assert.deepEqual(errors, []);
  assert.equal($('conn').textContent, tr('en', 'connOffline'));
  assert.equal($('signin').hidden, true, 'no sign-in without Firebase');
  w.location.hash = 'profile'; await sleep(20);
  assert.equal($('v-profile').hidden, false);
  assert.equal($('pout').hidden, false);
  assert.equal($('pin').hidden, true);
  assert.equal(d.querySelectorAll('.tab[aria-selected="true"]').length, 0, 'the profile is not a tab');
});

await check('version: the web app and the Flutter app show the same version', async () => {
  const { $, w } = await open({ firebase: fakeFirebase({ user: memberUser() }).fb, hash: '#profile' });
  assert.equal($('pversion').textContent, pubspecVersion);
});

await check('team member: top bar badge, profile with access, provider, dates and ID', async () => {
  const { $, errors } = await open({ firebase: fakeFirebase({ user: memberUser({ displayName: 'Vedant Kasat' }) }).fb, hash: '#profile' });
  assert.deepEqual(errors, []);
  assert.equal($('signin').hidden, false);
  assert.match($('signin').textContent, /VK/);
  assert.match($('signin').textContent, /Vedant Kasat/);
  assert.equal($('signin').getAttribute('aria-label'), tr('en', 'profile'));
  assert.equal($('pname-h').textContent, 'Vedant Kasat');
  assert.equal($('pemail').textContent, 'vedant@example.com');
  assert.equal($('paccess').textContent, tr('en', 'accessMember'));
  assert.equal($('paccessd').textContent, tr('en', 'memberBody'));
  assert.equal($('pidnote').hidden, true);
  assert.equal($('puid').textContent, 'uid-vedant');
  assert.equal($('pprov').textContent, tr('en', 'provEmail'));
  assert.equal($('pver').textContent, tr('en', 'emailNotVerified'));
  assert.equal($('pcreated').textContent, '01/12/2026');
  assert.equal($('plast').textContent, '23/12/2026');
  assert.equal($('ppwbtns').hidden, false);
});

await check('not on the members list: says so and shows the ID to send to the team', async () => {
  const { $ } = await open({ firebase: fakeFirebase({ user: memberUser(), denied: true }).fb, hash: '#profile' });
  assert.equal($('conn').textContent, tr('en', 'connOffline'));
  assert.equal($('paccess').textContent, tr('en', 'accessNotMember'));
  assert.equal($('pidnote').hidden, false);
  assert.match($('paccessd').textContent, /vedant@example\.com/);
});

await check('Google account: no password panel buttons, Google named', async () => {
  const { $ } = await open({ firebase: fakeFirebase({ user: memberUser({ providerData: [{ providerId: 'google.com' }], emailVerified: true }) }).fb, hash: '#profile' });
  assert.equal($('pprov').textContent, 'Google');
  assert.equal($('ppwbtns').hidden, true);
  assert.equal($('ppwnote').textContent, tr('en', 'googlePasswordNote'));
  assert.equal($('pverrow').hidden, true);
});

await check('name: a bad name is explained and not saved; a good one is saved, trimmed', async () => {
  const u = memberUser();
  const { $, w } = await open({ firebase: fakeFirebase({ user: u }).fb, hash: '#profile' });
  assert.equal($('pname-h').textContent, 'vedant', 'no name yet: the part of the email before @');
  $('pname').value = 'V';
  $('pnameform').dispatchEvent(new w.Event('submit', { cancelable: true }));
  await sleep(10);
  assert.equal($('pnameerr').textContent, tr('en', 'nameInvalid'));
  assert.deepEqual(u.calls, []);
  $('pname').value = '<b>x</b>';
  $('pnameform').dispatchEvent(new w.Event('submit', { cancelable: true }));
  await sleep(10);
  assert.deepEqual(u.calls, [], 'no markup in names');
  $('pname').value = '  Vedant    Kasat ';
  $('pnameform').dispatchEvent(new w.Event('submit', { cancelable: true }));
  await sleep(20);
  assert.deepEqual(u.calls, [['name', 'Vedant Kasat']]);
  assert.equal($('pnameerr').textContent, '');
  assert.equal($('pname-h').textContent, 'Vedant Kasat');
  assert.match($('signin').textContent, /VK/);
  assert.equal($('toast').textContent, tr('en', 'nameSaved'));
});

await check('password reset and verification emails', async () => {
  const u = memberUser(), f = fakeFirebase({ user: u });
  const { $ } = await open({ firebase: f.fb, hash: '#profile' });
  $('preset').click(); await sleep(20);
  assert.deepEqual(f.calls.filter((c) => c[0] === 'reset'), [['reset', 'vedant@example.com']]);
  assert.equal($('ppwmsg').textContent, tr('en', 'resetSent', { email: 'vedant@example.com' }));
  $('pverify').click(); await sleep(20);
  assert.deepEqual(u.calls, [['verify']]);
  assert.equal($('ppwmsg').textContent, tr('en', 'verifySent', { email: 'vedant@example.com' }));
});

await check('Forgot password in the sign-in box needs an email, then sends the link', async () => {
  const f = fakeFirebase({ user: null });
  const { $ } = await open({ firebase: f.fb });
  assert.equal($('signin').textContent, tr('en', 'signIn'));
  $('signin').click();
  assert.equal($('logindlg').open, true);
  $('lforgot').click(); await sleep(10);
  assert.equal($('lerr').textContent, tr('en', 'resetNeedEmail'));
  $('lemail').value = ' farmer@example.com ';
  $('lforgot').click(); await sleep(20);
  assert.deepEqual(f.calls.filter((c) => c[0] === 'reset'), [['reset', 'farmer@example.com']]);
  assert.equal($('linfo').textContent, tr('en', 'resetSent', { email: 'farmer@example.com' }));
});

await check('delete account asks first; Cancel deletes nothing', async () => {
  const u = memberUser();
  const { $, d } = await open({ firebase: fakeFirebase({ user: u }).fb, hash: '#profile' });
  $('pdel').click(); await sleep(10);
  assert.equal($('confirmdlg').open, true);
  assert.equal($('cmsg').textContent, tr('en', 'deleteConfirm', { email: 'vedant@example.com' }));
  $('confirmdlg').close('no'); await sleep(10);
  assert.deepEqual(u.calls, []);
});

for (const lang of ['hi', 'mr']) {
  await check(`the profile has no English words in ${lang}`, async () => {
    const { $ } = await open({ firebase: fakeFirebase({ user: memberUser({ displayName: 'Vedant Kasat' }) }).fb, lang, hash: '#profile' });
    const allowed = new Set(['Vedant', 'Kasat', 'VK', 'vedant', 'example', 'com', 'uid', 'Google', 'ID', 'Firebase', 'members', 'English', 'Smart', 'Farming']);
    const words = (s) => (s.match(/[A-Za-z]+/g) || []).filter((x) => !allowed.has(x));
    assert.deepEqual(words(visibleText($('v-profile'))), []);
    assert.equal($('paccess').textContent, tr(lang, 'accessMember'));
  });
}

await check('the language switch on the profile changes the whole app and is remembered', async () => {
  const { $, d, w } = await open({ firebase: fakeFirebase({ user: memberUser() }).fb, hash: '#profile' });
  d.querySelector('#plang [data-l="mr"]').click(); await sleep(10);
  assert.equal(d.documentElement.lang, 'mr');
  assert.equal($('h-prof').textContent, tr('mr', 'profile'));
  assert.equal(w.localStorage.getItem('sf-lang'), 'mr');
  assert.equal(d.querySelector('#plang [data-l="mr"]').getAttribute('aria-checked'), 'true');
  assert.equal($('lang').value, 'mr');
  // arrow keys move the choice, like any radio group
  d.querySelector('#plang [data-l="mr"]').dispatchEvent(new w.KeyboardEvent('keydown', { key: 'ArrowLeft', bubbles: true }));
  await sleep(10);
  assert.equal(d.documentElement.lang, 'hi');
});

await check('a refused write is shown, not lost silently', async () => {
  const deny = () => Object.assign(new Error('PERMISSION_DENIED: Permission denied'), { code: 'PERMISSION_DENIED' });
  const f = fakeFirebase({ user: memberUser(), writeError: deny });
  const { $, w } = await open({ firebase: f.fb, hash: '#field-setup' });
  $('crop').value = 'onion'; $('crop').onchange(); await sleep(20);
  assert.ok(f.calls.some((c) => c[1] === 'config'), 'config written');
  assert.equal($('toast').hidden, false);
  assert.equal($('toast').textContent, tr('en', 'writeDenied'));
});

await check('field setup: longest pump run kept to 1 to 120 whole minutes, location to 80 characters', async () => {
  const f = fakeFirebase({ user: memberUser() });
  const { $, run } = await open({ firebase: f.fb, hash: '#field-setup' });
  for (const [typed, kept] of [['500', 120], ['0', 30], ['-4', 30], ['abc', 30], ['12.6', 13], ['45', 45]]) {
    $('maxrunin').value = typed; $('maxrunin').onchange();
    assert.equal(run('cfg.maxRunMin'), kept, typed);
    assert.equal($('maxrunin').value, String(kept));
  }
  $('loc').value = '  ' + 'x'.repeat(100); $('loc').onchange();
  assert.equal(run('cfg.loc').length, 80);
  const last = f.calls.filter((c) => c[1] === 'config').pop()[2];
  assert.equal(last.maxRunMin, 45);
  assert.equal(last.loc.length, 80);
});

await check('a dropped connection shows Reconnecting after 4 s and clears when back', async () => {
  const f = fakeFirebase({ user: memberUser() });
  const { $ } = await open({ firebase: f.fb });
  assert.notEqual($('conn').textContent, tr('en', 'connReconnecting'));
  const fire = (v) => f.listeners['.info/connected'].forEach((cb) => cb({ val: () => v }));
  fire(false); await sleep(1000);
  assert.notEqual($('conn').textContent, tr('en', 'connReconnecting'), 'a short drop is not shown');
  fire(true); fire(false); await sleep(4200);
  assert.equal($('conn').textContent, tr('en', 'connReconnecting'));
  assert.equal($('conn').title, tr('en', 'reconnectBody'));
  assert.equal($('toast').textContent, tr('en', 'reconnectBody'));
  fire(true); await sleep(20);
  assert.notEqual($('conn').textContent, tr('en', 'connReconnecting'));
});

await check('tabs: one Tab stop, arrow keys move between tabs', async () => {
  const { d, w } = await open();
  const tabs = () => [...d.querySelectorAll('#tabs .tab')];
  assert.deepEqual(tabs().map((b) => b.tabIndex), [0, -1, -1, -1, -1, -1]);
  tabs()[0].focus();
  tabs()[0].dispatchEvent(new w.KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true })); await sleep(20);
  assert.equal(w.location.hash, '#history');
  assert.equal(d.activeElement.dataset.v, 'hist');
  d.activeElement.dispatchEvent(new w.KeyboardEvent('keydown', { key: 'End', bubbles: true })); await sleep(20);
  assert.equal(w.location.hash, '#field-setup');
  d.activeElement.dispatchEvent(new w.KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true })); await sleep(20);
  assert.equal(w.location.hash, '#dashboard', 'wraps round');
});

console.log(`\n${passed} passed, ${failed} failed`);
process.exit(failed ? 1 : 0);
