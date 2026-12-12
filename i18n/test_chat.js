// Runs every question in i18n/chat_cases.json through js/chat.js and compares the answers with
// i18n/chat_golden.json. The Flutter test test/chat_engine_test.dart checks the Dart engine against
// the same file, so the two apps give the same answers.
//   node i18n/test_chat.js           check
//   node i18n/test_chat.js --update  write the golden file after reading the new answers
'use strict';
const fs = require('fs'), path = require('path'), vm = require('vm');
const root = path.join(__dirname, '..');
const ctx = { localStorage: { getItem: () => null }, console };
vm.createContext(ctx);
for (const f of ['js/strings.js', 'js/lang.js', 'js/chat.js'])
  vm.runInContext(fs.readFileSync(path.join(root, f), 'utf8').replace(/^const |^let /gm, 'var '), ctx, { filename: f });
const I = vm.runInContext("({tl,word:(L,w)=>trWord(w,L),title:(L,x)=>trTitle(x,L),msg:(L,m)=>trMsg(m,L),kcc:'1800-180-1551',chat:CHAT})", ctx);
const { snaps, cases } = JSON.parse(fs.readFileSync(path.join(__dirname, 'chat_cases.json'), 'utf8'));
// The full Gemini prompt for the first question on these farms, so the Dart prompt is checked too
const PROMPT_SNAPS = ['normal', 'dry_manual_hot', 'pump_on', 'fault_stuck', 'wet', 'no_history'];
const prompts = PROMPT_SNAPS.map(n => { const c = cases.find(x => x.snap === n); return { snap: n, q: c.q, prev: c.prev, text: ctx.chatPrompt(snaps[n], c.q, c.prev, I) }; });
const answers = cases.map(c => {
  const s = snaps[c.snap], r = ctx.chatAnswer(s, c.q, c.prev, I);
  if (/\{\w+\}/.test(r.text)) throw new Error(`unfilled placeholder: ${c.q} -> ${r.text}`);
  // the Gemini prompt must build too, for every case
  if (!ctx.chatPrompt(s, c.q, c.prev, I).includes(ctx.chatAnswer(s, c.q, c.prev, I, 'en').text)) throw new Error('prompt lacks the guide answer');
  return { snap: c.snap, q: c.q, prev: c.prev, intent: r.intent, topic: r.topic, lang: r.lang, text: r.text };
});
const gold = path.join(__dirname, 'chat_golden.json');
if (process.argv.includes('--update')) {
  fs.writeFileSync(gold, JSON.stringify({ answers, prompts }, null, 1) + '\n');
  console.log(`wrote ${answers.length} answers and ${prompts.length} prompts`);
} else if (process.argv.includes('--print')) {
  for (const o of answers) console.log(`[${o.snap}${o.prev ? ' after ' + o.prev : ''}] ${o.q}\n  ${o.intent}/${o.lang}: ${o.text}\n`);
} else {
  const want = JSON.parse(fs.readFileSync(gold, 'utf8'));
  let bad = 0;
  const cmp = (got, exp, what) => got.forEach((o, i) => {
    if (JSON.stringify(o) !== JSON.stringify(exp[i])) { bad++; console.log(`DIFF ${what} ${o.q}\n  got  ${JSON.stringify(o)}\n  want ${JSON.stringify(exp[i])}`); }
  });
  cmp(answers, want.answers, 'answer'); cmp(prompts, want.prompts, 'prompt');
  if (want.answers.length !== answers.length) { bad++; console.log(`golden has ${want.answers.length} answers, engine gave ${answers.length}`); }
  if (bad) { console.log(`${bad} differ: read the new answers with --print, then run --update`); process.exit(1); }
  console.log(`OK: ${answers.length} chat answers and ${prompts.length} prompts match i18n/chat_golden.json`);
}
