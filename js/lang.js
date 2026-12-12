/* Languages: English, Hindi, Marathi. STR, DIS, FROM_EN and CHAT come from js/strings.js,
   which i18n/build.py writes from i18n/strings.json and i18n/chat.json. */
const LANGS=['en','hi','mr'];
let LANG='en';
try{const l=localStorage.getItem('sf-lang');if(LANGS.includes(l))LANG=l}catch(e){}
function tl(lang,k,v){const e=STR[k];let s=e?(e[lang]||e.en):k;if(v)s=s.replace(/\{(\w+)\}/g,(m,n)=>n in v?v[n]:m);return s}
const t=(k,v)=>tl(LANG,k,v);
// Firebase keeps alerts, pump runs and fault messages in English (report Table 7.1), so every
// app and the ESP32 read the same record. These turn that English back into the chosen language.
const trWord=(w,L=LANG)=>FROM_EN.word[w]?tl(L,FROM_EN.word[w]):w;
const trTitle=(x,L=LANG)=>FROM_EN.title[x]?tl(L,FROM_EN.title[x]):x;
function trMsg(m,L=LANG){if(!m)return m;let r;const why=w=>w?', '+trWord(w,L):'',t=(k,v)=>tl(L,k,v);
  if(FROM_EN.fault[m])return t(FROM_EN.fault[m]);
  if(r=m.match(/^(Auto|Manual), moisture (-?[\d.]+)%(?:, (.+))?$/))return t('msgPumpOn',{mode:trWord(r[1],L),v:r[2]})+why(r[3]);
  if(r=m.match(/^Moisture (-?[\d.]+)% reached the dry limit of (-?[\d.]+)%\.$/))return t('msgDry',{v:r[1],d:r[2]});
  if(r=m.match(/^Moisture (-?[\d.]+)%(?:, (.+))?$/))return t('msgPumpOff',{v:r[1]})+why(r[2]);
  if(r=m.match(/^Pump stopped after (\d+) min\.$/))return t('msgMaxRun',{n:r[1]});
  if(r=m.match(/^Reading out of range \((-?[\d.]+)%\), rejected$/))return t('faultRange',{v:r[1]});
  if(r=m.match(/^(.+): (.+), (\d+)% confidence$/))return t('msgDisease',{crop:trWord(r[1],L),name:trWord(r[2],L),p:r[3]});
  return m}
