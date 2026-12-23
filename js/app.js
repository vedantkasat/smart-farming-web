/* ---------- reference data: report tables 6.2 and 6.3. Names are keys into STR ---------- */
const SOILS={sandy:{n:'soilSandy',line:'soilLineSandy',fc:12,wp:5},loam:{n:'soilLoam',line:'soilLineLoam',fc:25,wp:12},clay:{n:'soilClay',line:'soilLineClay',fc:36,wp:22}};
const CROPS={
  tomato:{n:'cropTomato',p:.40,stages:[['seedling','stageSeedling',0],['transplanting','stageTransplanting',1],['vegetative','stageVegetative',0],['flowering','stageFlowering',1],['fruitset','stageFruitset',1],['ripening','stageRipening',0]]},
  onion:{n:'cropOnion',p:.30,stages:[['establishment','stageEstablishment',0],['vegetative','stageVegetative',0],['bulb','stageBulb',1],['maturity','stageMaturity',0]]},
  maize:{n:'cropMaize',p:.55,stages:[['seedling','stageSeedling',0],['vegetative','stageVegetative',0],['tasseling','stageTasseling',1],['silking','stageSilking',1],['maturity','stageMaturity',0]]}};
const KCC='1800-180-1551';
// The app's version, the same as flutter_app/pubspec.yaml (tests/web_test.mjs checks it).
const APP_VERSION='1.0.0';

/* ---------- languages: English, Hindi, Marathi ---------- */

const faultText=f=>f.ok?t('faultNone'):trMsg(f.msg);
const cropName=()=>t(CROPS[cfg.crop].n);
const stageName=(lower)=>{const st=stageOf(),n=t(st[1]);return LANG==='en'&&lower?n.toLowerCase():n};
const $=id=>document.getElementById(id);
const esc=x=>String(x).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'})[c]);
const css=n=>getComputedStyle(document.documentElement).getPropertyValue(n).trim();
// A short message at the bottom of the screen (screen readers hear it too).
let toastT=null;
function toast(msg){const e=$('toast');e.textContent=msg;e.hidden=false;clearTimeout(toastT);toastT=setTimeout(()=>{e.hidden=true},5000)}
const cfg={crop:'tomato',stage:'vegetative',soil:'loam',loc:'',maxRunMin:30};
try{Object.assign(cfg,JSON.parse(localStorage.getItem('sf-cfg2')||'{}'))}catch(e){}
function stageOf(){const st=CROPS[cfg.crop].stages;return st.find(x=>x[0]===cfg.stage)||st[0]}
function thresholds(){const s=SOILS[cfg.soil]||SOILS.loam,c=CROPS[cfg.crop]||CROPS.tomato,sens=!!stageOf()[2];
  const p=+(c.p*(sens?.75:1)).toFixed(3);return{fc:s.fc,wp:s.wp,p,sens,dry:+(s.fc-p*(s.fc-s.wp)).toFixed(1),stop:s.fc}}

/* ---------- simulated ESP32: same rules as report 6.2 to 6.4 ---------- */
const CYCLE=60; // one ESP32 cycle = 60 s of simulated time
const DataSource={
  state:{soil:22,temp:29,hum:58,ts:Date.now(),pump:false,mode:'auto',runStart:null,faults:{stuck:false,range:false,off:false},stuckVal:null,missed:0,flat:{v:null,since:0}},
  hist:[],runs:[],alerts:[],listeners:[],simT:0,
  on(f){this.listeners.push(f)},
  emit(){this.listeners.forEach(f=>f())},
  pump(on,why){const s=this.state;if(on===s.pump)return;s.pump=on;
    if(on){s.runStart={t:Date.now(),m:s.mode,sm:s.soil,simStart:this.simT}}
    else if(s.runStart){this.runs.unshift({t:s.runStart.t,dur:Math.max(1,Math.round((this.simT-s.runStart.simStart)/60)),m:s.runStart.m==='auto'?'Auto':'Manual',why:why||'',sm:s.runStart.sm});s.runStart=null;Cloud.out('r',this.runs[0],20,'pump/runs')}
    this.alert('pump',on?'Pump ON':'Pump OFF',(on?`${s.mode==='auto'?'Auto':'Manual'}, moisture ${(+s.soil).toFixed(1)}%`:`Moisture ${(+s.soil).toFixed(1)}%`)+(why?`, ${why}`:''));
    this.emit()},
  command(c){const s=this.state;
    if(c==='AUTO'){s.mode='auto';if(s.pump)this.pump(false,'returned to Auto')}
    else if(c==='ON'){s.mode='manual';if(this.fault.code!=='nodata')this.pump(true)}
    else if(c==='OFF'){s.mode='manual';this.pump(false)}
    this.emit()},
  alert(type,title,message){this.alerts.unshift({type,title,message,time:Date.now(),ack:false});if(this.alerts.length>50)this.alerts.pop();Cloud.out('a',this.alerts[0],50,'alerts')},
  tick(speed){
    const s=this.state,T=thresholds();
    const steps=Math.max(1,Math.round(speed*2*30/CYCLE));
    for(let k=0;k<steps;k++)this.cycle(T);
    this.emit()},
  cycle(T){
    const s=this.state;this.simT+=CYCLE;
    s.trueSoil=(s.trueSoil??s.soil);
    const evap=.012*(1+(s.temp-25)/20);
    s.trueSoil=Math.max(2,Math.min(T.fc+6,s.trueSoil-evap+(s.pump&&!s.faults.stuck?0.55:0)));
    s.temp=+(29+4*Math.sin(this.simT/5400)+(Math.random()-.5)*.3).toFixed(1);
    s.hum=Math.round(58-8*Math.sin(this.simT/5400)+(Math.random()-.5)*2);
    let fresh=false;
    if(s.faults.off){s.missed++}
    else{s.missed=0;fresh=true;
      let v=s.trueSoil+(Math.random()-.5)*.2;
      if(s.faults.stuck){s.stuckVal=s.stuckVal??s.soil;v=s.stuckVal}
      if(s.faults.range)v=-3+Math.random();
      s.soil=+v.toFixed(1);s.ts=Cloud.now()}
    const f=this.detect(fresh);
    if(!f.ok&&f.code!=='range'){if(s.pump)this.pump(false,'sensor fault')}
    else if(f.ok&&s.mode==='auto'){
      if(!s.pump&&s.soil<=T.dry){this.alert('dry','Dry soil',`Moisture ${s.soil}% reached the dry limit of ${T.dry}%.`);this.pump(true)}
      else if(s.pump&&s.soil>=T.stop)this.pump(false,'field capacity reached')}
    if(s.pump&&s.runStart&&(this.simT-s.runStart.simStart)/60>=cfg.maxRunMin){this.alert('fault','Maximum run time',`Pump stopped after ${cfg.maxRunMin} min.`);this.pump(false,'maximum run time')}
    if(!this.lastH||this.simT-this.lastH>=300){this.lastH=this.simT;this.hist.push({t:this.simT,moisture:s.soil,temperature:s.temp,humidity:s.hum,pump:s.pump,ok:f.ok,timestamp:Cloud.now()});if(this.hist.length>400)this.hist.shift();Cloud.out('h',this.hist[this.hist.length-1],400,'sensors/history')}
    this.fault=f},
  detect(fresh){const s=this.state,was=this.fault&&this.fault.code;let code=null,msg='All readings normal';
    // Table 6.4
    if(s.missed>=3){code='nodata';msg='No valid reading for 3 cycles'}
    else if(fresh&&(s.soil<0||s.soil>100)){code='range';msg=`Reading out of range (${s.soil}%), rejected`}
    else if(s.pump){if(s.flat.v===null||Math.abs(s.soil-s.flat.v)>=.5){s.flat={v:s.soil,since:this.simT}}
      else if(this.simT-s.flat.since>=1800){code='stuck';msg='Moisture flat for 30 min with the pump ON: sensor or pump fault'}}
    else s.flat={v:null,since:0};
    if(code&&was!==code)this.alert('fault','Sensor fault',msg);
    return code?{ok:false,code,msg}:{ok:true,msg}}
};
DataSource.fault={ok:true,msg:'All readings normal'}; // English, like every record in Firebase; faultText() translates it

/* ---------- tabs, kept in the URL hash ---------- */
const TABS=[['dash','dashboard','dash'],['hist','history','hist'],['dis','leaf-check','leaf'],['alerts','alerts','alerts'],['ask','ask-expert','ask'],['set','field-setup','setup']];
let cur='dash';
// Pages the hash can open: the tabs, and the profile, which the account button opens.
const PAGES=[...TABS,['profile','profile','profile']];
// Only the selected tab is in the Tab order; the arrow keys move between tabs (WAI-ARIA tabs pattern).
function buildTabs(){$('tabs').innerHTML=TABS.map(x=>`<button class="tab" role="tab" data-v="${x[0]}" aria-selected="${x[0]===cur}" tabindex="${x[0]===cur||(cur==='profile'&&x[0]==='dash')?0:-1}" aria-controls="v-${x[0]}">${t(x[2])}</button>`).join('')}
function show(v){cur=v;document.querySelectorAll('main>section').forEach(s=>s.hidden=s.id!=='v-'+v);
  const kb=$('tabs').contains(document.activeElement);buildTabs(); // keep the keyboard focus on the tab row
  if(kb){const b=$('tabs').querySelector('[aria-selected="true"]');if(b)b.focus()}
  if(v==='profile')renderProfile();render();}
function goTab(v){const h=PAGES.find(t=>t[0]===v)[1];if(location.hash==='#'+h)show(v);else location.hash=h}
$('tabs').onclick=e=>{const b=e.target.closest('button');if(b)goTab(b.dataset.v)};
$('tabs').onkeydown=e=>{const i=TABS.findIndex(x=>x[0]===cur),n=TABS.length;
  const j=e.key==='ArrowRight'?(i+1)%n:e.key==='ArrowLeft'?(i-1+n)%n:e.key==='Home'?0:e.key==='End'?n-1:null;
  if(j===null)return;e.preventDefault();goTab(TABS[j][0])};
function fromHash(){const h=location.hash.slice(1);const t=PAGES.find(x=>x[1]===h);show(t?t[0]:'dash')}
window.addEventListener('hashchange',fromHash);
// Strings that hold markup: the {name} parts are filled with these pieces of HTML.
const HTML_VARS={pumpNote:()=>({n:'<span class="num" id="maxrun">--</span>'}),histNote:()=>({path:'<code>sensors/history</code>'}),
  leafNote:()=>({model:esc(mname),n:`<span class="num">${leafLabels?leafLabels.length:38}</span>`,crops:esc(cropList(leafCrops)),where:t('whereBrowser'),acc:`<span class="num">${maccText}</span>`,field:`<span class="num">${mfieldText}</span>`}),alertsNote:()=>({path:'<code>alerts/</code>'}),configNote:()=>({path:'<code>config</code>'})};
// Filled from model/metrics_web.json: the web app runs its own MobileNetV2 (TF.js can't run the Android model's MobileNetV3).
let maccText='--',mfieldText='--',mname='MobileNet';
function applyLang(){
  document.documentElement.lang=LANG;document.title=t('docTitle');$('lang').value=LANG;
  document.querySelectorAll('[data-armed]').forEach(disarm);
  document.querySelectorAll('[data-t]').forEach(e=>e.textContent=t(e.dataset.t));
  document.querySelectorAll('[data-t-html]').forEach(e=>e.innerHTML=t(e.dataset.tHtml,HTML_VARS[e.dataset.tHtml]()));
  document.querySelectorAll('[data-t-ph]').forEach(e=>e.placeholder=t(e.dataset.tPh));
  document.querySelectorAll('[data-t-aria]').forEach(e=>e.setAttribute('aria-label',t(e.dataset.tAria)));
  if($('leafimg'))$('leafimg').alt=t('leafAlt');
  fillOptions();buildTabs();Login.label();renderLeaf();updateWa();renderProfile();render()}
$('lang').onchange=()=>{LANG=$('lang').value;try{localStorage.setItem('sf-lang',LANG)}catch(e){}applyLang()};

/* ---------- field setup: writes config ---------- */
function fill(sel,pairs){sel.innerHTML=pairs.map(([k,n])=>`<option value="${k}">${n}</option>`).join('')}
function fillOptions(){fill($('crop'),Object.entries(CROPS).map(([k,v])=>[k,t(v.n)]));fill($('soilt'),Object.entries(SOILS).map(([k,v])=>[k,t(v.n)]));fill($('dcrop'),leafCrops.map(c=>[c,t(c)]));$('dcrop').value=leafCrop;fillCfgInputs()}
function fillStages(){fill($('stage'),CROPS[cfg.crop].stages.map(([k,n,sv])=>[k,t(n)+(sv?' '+t('sensitiveTag'):'')]));if(!CROPS[cfg.crop].stages.some(x=>x[0]===cfg.stage))cfg.stage=CROPS[cfg.crop].stages[0][0];$('stage').value=cfg.stage}
function fillCfgInputs(){if(!CROPS[cfg.crop])cfg.crop='tomato';if(!SOILS[cfg.soil])cfg.soil='loam';$('crop').value=cfg.crop;fillStages();$('soilt').value=cfg.soil;$('loc').value=cfg.loc||'';$('maxrunin').value=cfg.maxRunMin}
function configDoc(){const T=thresholds();return{crop:cfg.crop,stage:cfg.stage,soil:cfg.soil,fc:T.fc,wp:T.wp,p:T.p,dryLimit:T.dry,maxRunMin:cfg.maxRunMin,loc:cfg.loc||'',updatedAt:Cloud.now()}}
// The longest pump run is a whole number of minutes, 1 to 120 (the Flutter app's rule); the location at most 80 characters.
const clampRun=v=>{const n=Math.round(+v);return Number.isFinite(n)&&n>=1?Math.min(120,n):30};
function saveCfg(){cfg.crop=$('crop').value;fillStages();cfg.stage=$('stage').value;cfg.soil=$('soilt').value;cfg.loc=$('loc').value.trim().slice(0,80);cfg.maxRunMin=clampRun($('maxrunin').value);
  $('maxrunin').value=cfg.maxRunMin;$('loc').value=cfg.loc;
  try{localStorage.setItem('sf-cfg2',JSON.stringify(cfg))}catch(e){};if(Cloud.ok)Cloud.write(Cloud.ref('config').set(configDoc()));render()}
['crop','stage','soilt','loc','maxrunin'].forEach(i=>$(i).onchange=saveCfg);

/* ---------- commands: pump/command (report table 7.1) ---------- */
function applyFault(k){const s=DataSource.state;
  if(k==='stuck'){s.faults.stuck=true;s.stuckVal=null}
  else if(k==='range')s.faults.range=true;
  else if(k==='off')s.faults.off=true;
  else if(k==='dry')s.trueSoil=thresholds().dry-.3;
  else if(k==='clear'){s.faults={stuck:false,range:false,off:false};s.stuckVal=null;s.missed=0;s.flat={v:null,since:0};DataSource.fault={ok:true,msg:'All readings normal'}}}
const Act={
  cmd(c){if(Cloud.ok&&!Cloud.owner)Cloud.write(Cloud.ref('pump/command').set({command:c,requestedAt:Cloud.now()}));else DataSource.command(c);render()},
  fault(k){if(Cloud.ok&&!Cloud.owner)Cloud.write(Cloud.ref('device/simFaults').set({k,ts:Cloud.now()}));else applyFault(k)}};
// two-step confirmation on pump buttons
function disarm(b){delete b.dataset.armed;clearTimeout(b._t);b.textContent=t(b.dataset.t)}
function confirmBtn(id,key,cmd){const b=$(id);b.dataset.t=key;b.onclick=()=>{if(b.dataset.armed){disarm(b);Act.cmd(cmd)}else{b.dataset.armed=1;b.textContent=t('confirmBtn',{action:t(key)});b._t=setTimeout(()=>disarm(b),4000)}}}
confirmBtn('pon','pumpOn','ON');confirmBtn('poff','pumpOff','OFF');confirmBtn('pauto','auto','AUTO');
['stuck','range','off','dry','clear'].forEach(k=>$('f-'+k).onclick=()=>Act.fault(k));
$('clearal').onclick=()=>{DataSource.alerts=[];if(Cloud.ok)Cloud.write(Cloud.ref('alerts').remove());render()};
$('ackall').onclick=()=>{DataSource.alerts.forEach(a=>a.ack=true);if(Cloud.ok){const up={};DataSource.alerts.forEach(a=>{if(a.key)up[`alerts/${a.key}/ack`]=true});Cloud.write(Cloud.ref('/').update(up))}render()};
$('allist').onclick=e=>{const b=e.target.closest('button[data-i]');if(!b)return;const a=DataSource.alerts[+b.dataset.i];if(!a)return;a.ack=true;if(Cloud.ok&&a.key)Cloud.write(Cloud.ref(`alerts/${a.key}/ack`).set(true));render()};

/* ---------- Firebase: the meeting point for the ESP32 and every open app ---------- */
const FB={apiKey:"AIzaSyAxRyRRtE_yOjZwiE1h_g_R7CIfpfrz1gg",authDomain:"smart-farming-app-49954.firebaseapp.com",databaseURL:"https://smart-farming-app-49954-default-rtdb.asia-southeast1.firebasedatabase.app",projectId:"smart-farming-app-49954",storageBucket:"smart-farming-app-49954.firebasestorage.app",messagingSenderId:"359391759402",appId:"1:359391759402:web:f350519c40068711f50753"};
const timeout=(p,ms)=>Promise.race([p,new Promise((_,r)=>setTimeout(()=>r(new Error('timeout')),ms))]);
const Cloud={ok:false,owner:false,denied:false,online:true,offT:null,me:Math.random().toString(36).slice(2,10),dev:{},offset:0,seq:{h:0,a:0,r:0,d:0},q:{},
  now(){return Date.now()+this.offset},
  ref(p){return this.db.ref(p)},
  // A write the person asked for: if Firebase refuses it or it fails, say so instead of failing
  // silently. While the connection is down a write just waits; Firebase sends it once it is back.
  write(p){if(p&&p.catch)p.catch(e=>{console.warn('Firebase write failed',e);toast(t(/permission.denied/i.test(String(e&&(e.code||e.message)))?'writeDenied':'writeFailed'))});return p},
  // .info/connected: a drop longer than 4 s shows "Reconnecting", since the readings may be old.
  connected(v){if(v){clearTimeout(this.offT);this.offT=null;if(!this.online){this.online=true;render()}}
    else if(!this.offT)this.offT=setTimeout(()=>{this.offT=null;this.online=false;toast(t('reconnectBody'));render()},4000)},
  out(k,obj,ring,path){if(!this.ok||!this.owner)return;obj.seq=this.seq[k]++;obj.key=String(obj.seq%ring);this.q[`${path}/${obj.key}`]=obj},
  async init(){
    if(!window.firebase)return false;
    try{firebase.initializeApp(FB);
      // A team account stays signed in between visits. Anyone else gets an anonymous session, which the
      // database rules (firebase/database.rules.json) turn away, so the app falls back to the offline demo.
      const auth=firebase.auth();
      await timeout(new Promise(r=>{const u=auth.onAuthStateChanged(x=>{u();r(x)})}),8000);
      if(!auth.currentUser)await timeout(auth.signInAnonymously(),8000);
      this.db=firebase.database();
      await timeout(this.ref('device').once('value').then(s=>{this.dev=s.val()||{};if(this.dev.seq)this.seq=Object.assign(this.seq,this.dev.seq)}),8000);
      this.ok=true;this.listen();return true}
    catch(e){
      // A signed-in account that the rules turn away is not on the members list: say so and show its ID.
      const u=firebase.apps.length&&firebase.auth().currentUser,c=String(e&&(e.code||e.message)||'').toLowerCase();
      this.denied=!!(u&&!u.isAnonymous&&/permission.denied/.test(c));
      console.warn('Firebase not reachable, running the offline demo.',e);return false}},
  listen(){const S=DataSource;
    this.ref('.info/serverTimeOffset').on('value',s=>this.offset=s.val()||0);
    this.ref('.info/connected').on('value',s=>this.connected(s.val()===true));
    this.ref('device').on('value',s=>{this.dev=s.val()||{};if(!this.owner){if(this.dev.seq)this.seq=Object.assign(this.seq,this.dev.seq);if(this.dev.fault)S.fault=this.dev.fault;if(this.dev.simT)S.simT=this.dev.simT}render()});
    this.ref('sensors/latest').on('value',s=>{const v=s.val();if(this.owner||!v)return;Object.assign(S.state,{soil:v.moisture,temp:v.temperature,hum:v.humidity,ts:v.timestamp});render()});
    this.ref('pump/status').on('value',s=>{const v=s.val();if(this.owner||!v)return;Object.assign(S.state,{pump:v.state==='ON',mode:v.mode==='MANUAL'?'manual':'auto',runMin:v.runMin||0});render()});
    const ring=(p,key,desc)=>this.ref(p).on('value',s=>{if(this.owner)return;S[key]=Object.values(s.val()||{}).sort((a,b)=>desc?b.seq-a.seq:a.seq-b.seq);render()});
    ring('sensors/history','hist',false);ring('pump/runs','runs',true);
    this.ref('alerts').on('value',s=>{S.alerts=Object.entries(s.val()||{}).map(([k,x])=>Object.assign(x,{key:k})).sort((x,y)=>y.time-x.time);render()});
    // The latest leaf check from any phone or browser, so the chat everywhere knows it. Push keys
    // sort by time, so this reads one record however long the list grows.
    this.ref('disease').orderByKey().limitToLast(1).on('value',s=>{const v=Object.values(s.val()||{})[0];if(!v||!v.class)return;
      const time=+v.time||0;if(lastScan&&lastScan.time>=time)return;const d=dis(String(v.class));
      lastScan={crop:d[0],disease:d[1],adv:d[2]||'',confidence:+v.confidence||0,accepted:v.accepted===true,time};updateWa()});
    this.ref('config').on('value',s=>{const v=s.val();if(!v)return;Object.assign(cfg,{crop:v.crop,stage:v.stage,soil:v.soil,maxRunMin:Math.max(1,Math.round(+v.maxRunMin)||30),loc:String(v.loc||'')});fillCfgInputs();render()});
    this.ref('pump/command').on('value',s=>{const c=s.val();if(!c||!this.owner)return;this.ref('pump/command').remove();S.command(c.command)});
    this.ref('device/simFaults').on('value',s=>{const c=s.val();if(!c||!this.owner)return;this.ref('device/simFaults').remove();applyFault(c.k)});
  },
  step(speed){const d=this.dev,now=this.now(),S=DataSource;
    const free=!d.owner||d.owner===this.me||now-(d.heartbeat||0)>10000;
    const was=this.owner;this.owner=$('simon').checked&&d.source!=='esp32'&&free;
    if(this.owner&&!was){
      S.state.trueSoil=S.state.soil;
      if(!S.hist.length){for(let i=0;i<8;i++)S.tick(8)}
      if(!this.dev.owner)this.ref('config').once('value',x=>{if(!x.exists())this.ref('config').set(configDoc())});
      ['pump/command','device/simFaults'].forEach(p=>this.ref(p).once('value',x=>{const c=x.val();if(!c)return;this.ref(p).remove();p==='pump/command'?S.command(c.command):applyFault(c.k)}));
    }
    if(this.owner){S.tick(speed);this.publish()}
    else{if(now-(d.heartbeat||0)>3*CYCLE*1000/((+$('speed').value)||1)&&now-(d.heartbeat||0)>15000)S.fault={ok:false,code:'nodata',msg:'No heartbeat from the ESP32'};render()}},
  publish(){const S=DataSource,s=S.state,now=this.now(),up=this.q;this.q={};
    if(!s.faults.off)up['sensors/latest']={moisture:s.soil,temperature:s.temp,humidity:s.hum,timestamp:now};
    up['pump/status']={state:s.pump?'ON':'OFF',mode:s.mode==='auto'?'AUTO':'MANUAL',startTime:s.pump&&s.runStart?s.runStart.t:null,runMin:s.pump&&s.runStart?Math.round((S.simT-s.runStart.simStart)/60):0};
    Object.assign(up,{'device/owner':this.me,'device/heartbeat':now,'device/source':'simulator','device/firmware':'web-sim-1.0','device/rssi':null,'device/simT':S.simT,'device/fault':S.fault,'device/seq':this.seq});
    this.ref('/').update(up).catch(e=>console.warn('Firebase write failed',e))}
};

/* ---------- charts ---------- */
// round gridline step (1, 2, 2.5 or 5 x 10^k) for about n lines
function niceStep(range,n=4){if(range<=0)return 1;const raw=range/n,mag=10**Math.floor(Math.log10(raw));for(const m of [1,2,2.5,5,10])if(raw<=m*mag)return m*mag;return 10*mag}
// marks back from the newest point ("Now"): [point index, minutes ago]; history holds one point every 5 minutes
function timeTicks(n,per=5,most=4){const total=(n-1)*per;if(total<=0)return [];const step=[5,10,15,30,60,120,180,360,720,1440].find(s=>total/s<=most)||1440,out=[];
  for(let m=step;m<=total;m+=step)out.push([n-1-m/per,m]);return out}
function agoLabel(m){const h=Math.floor(m/60),r=m%60;return !h?t('chartAgoMin',{n:r}):r?t('chartAgoHM',{h,m:r}):t('chartAgoH',{n:h})}
function draw(cv,key,colorVar,opts={}){
  const dpr=devicePixelRatio||1,w=cv.clientWidth,h=cv.clientHeight;if(!w)return;cv.width=w*dpr;cv.height=h*dpr;const c=cv.getContext('2d');c.scale(dpr,dpr);
  const mute=css('--color-muted'),line=css('--color-rule');
  let d=DataSource.hist;if(opts.last)d=d.slice(-opts.last);
  const MONO='12px "Red Hat Mono", "Noto Sans Devanagari", monospace',TEXT='"Red Hat Text", "Noto Sans Devanagari", sans-serif';
  c.font=MONO;
  if(d.length<2){c.fillStyle=mute;c.font='12px '+TEXT;c.fillText(t('chartCollecting'),8,24);return}
  const vals=d.map(x=>x[key]);let mn=Math.min(...vals),mx=Math.max(...vals);if(opts.ref!=null){mn=Math.min(mn,opts.ref);mx=Math.max(mx,opts.ref)}const pad=(mx-mn)*.15||1;mn-=pad;mx+=pad;
  const L=40,R=8,Tp=10,B=22,X=i=>L+(w-L-R)*i/(d.length-1),Y=v=>Tp+(h-Tp-B)*(1-(v-mn)/(mx-mn));
  c.strokeStyle=line;c.fillStyle=mute;c.lineWidth=1;
  const step=niceStep(mx-mn),dec=step>=1&&step%1===0?0:step>=.1?1:2;
  for(let v=Math.ceil(mn/step)*step;v<=mx+step*1e-9;v+=step){const y=Y(v);c.beginPath();c.moveTo(L,y);c.lineTo(w-R,y);c.stroke();c.fillText(v.toFixed(dec),4,y+4)}
  if(opts.pump){c.fillStyle=css('--color-water');c.globalAlpha=.14;d.forEach((p,i)=>{if(p.pump&&i<d.length-1)c.fillRect(X(i),Tp,X(i+1)-X(i),h-Tp-B)});c.globalAlpha=1}
  if(opts.ref!=null){c.strokeStyle=css('--color-accent');c.lineWidth=2;c.setLineDash([6,4]);c.beginPath();c.moveTo(L,Y(opts.ref));c.lineTo(w-R,Y(opts.ref));c.stroke();c.setLineDash([]);c.fillStyle=css('--color-ink-2');c.font='500 12px '+TEXT;c.fillText(t('chartDry',{v:opts.ref}),L+6,Y(opts.ref)-6)}
  c.strokeStyle=css(colorVar);c.lineWidth=2;c.beginPath();d.forEach((p,i)=>i?c.lineTo(X(i),Y(p[key])):c.moveTo(X(i),Y(p[key])));c.stroke();
  c.fillStyle=mute;c.font='12px '+TEXT;const now=t('chartNow');c.fillText(now,w-R-c.measureText(now).width,h-4);
  c.strokeStyle=mute;c.lineWidth=1;
  for(const [i,m] of timeTicks(d.length)){const x=X(i);if(x>w-R-70||x<L)continue; // keep clear of "Now" and the axis labels
    c.beginPath();c.moveTo(x,h-B);c.lineTo(x,h-B+4);c.stroke();c.fillText(agoLabel(m),x-14,h-4)}}

/* ---------- render ---------- */
// 12-hour clock in every language: "2:05 pm", Hindi "दोपहर 2:05", Marathi "दुपारी 2:05". Same as the Flutter app.
function fmtT(ts){if(!ts)return '--:--';const d=new Date(ts),h=d.getHours(),m=String(d.getMinutes()).padStart(2,'0'),h12=h%12||12;
  if(LANG==='en')return `${h12}:${m} ${h<12?'am':'pm'}`;
  return `${t(h>=4&&h<12?'dpMorning':h>=12&&h<16?'dpAfternoon':h>=16&&h<20?'dpEvening':'dpNight')} ${h12}:${m}`}
let scaleMax=50;const pos=v=>Math.max(0,Math.min(100,v/scaleMax*100));
const ALERT_LABEL={dry:['kindDry','chip--warn'],pump:['kindPump','chip--plain'],fault:['kindFault','chip--bad'],disease:['kindDisease','chip--warn']};
// Connection state: offline demo, live simulator, live ESP32 or a fault (the chip and the chat both use it)
function connKey(){const f=DataSource.fault;
  return !Cloud.ok?(booted?'connOffline':'connConnecting'):f.code==='nodata'?'connEspOff':!f.ok?'connFault':Cloud.owner?'connSimHere':(Cloud.dev.source==='esp32'?'connEsp':'connSim')}
function render(){
  const s=DataSource.state,T=thresholds(),f=DataSource.fault,st=stageOf();scaleMax=Math.ceil((T.fc+8)/5)*5;
  $('cropline').textContent=(cfg.loc?cfg.loc+' · ':'')+t('cropLine',{crop:cropName(),stage:stageName(true)+(st[2]?' '+t('sensitiveTag'):''),soil:t(SOILS[cfg.soil].line)});
  $('soil').textContent=(+s.soil).toFixed(1);$('temp').textContent=s.temp;$('hum').textContent=s.hum;$('stamp').textContent=fmtT(s.ts);
  $('soilbar').style.transform=`scaleX(${pos(s.soil)/100})`;$('needle').style.transform=`translateX(${pos(s.soil)}%)`;
  $('mwp').style.left=pos(T.wp)+'%';$('drymark').style.left=pos(T.dry)+'%';$('mstop').style.left=pos(T.stop)+'%';$('mfc').style.left=pos(T.fc)+'%';
  $('dryv').textContent=T.dry;$('fcv').textContent=T.fc;$('wpv').textContent=T.wp;$('stopv').textContent=T.stop;$('maxrun').textContent=cfg.maxRunMin;
  const ss=$('soilstate');
  const chip=(el,key,cls)=>{el.dataset.t=key;el.textContent=t(key);el.className=cls};
  if(!f.ok)chip(ss,'soilNotTrusted','chip chip--bad');
  else if(s.soil<=T.dry)chip(ss,'soilAtDry','chip chip--warn');
  else if(s.soil>=T.fc)chip(ss,'soilAtFc','chip');
  else chip(ss,'soilInRange','chip');
  chip($('health'),f.ok?'healthOk':'healthFault',f.ok?'chip':'chip chip--bad');$('healthd').removeAttribute('data-t');$('healthd').textContent=faultText(f);
  const ck=Cloud.ok&&!Cloud.online?'connReconnecting':connKey();chip($('conn'),ck,ck==='connOffline'||ck==='connConnecting'?'chip chip--plain':ck==='connEspOff'?'chip chip--bad':ck==='connFault'||ck==='connReconnecting'?'chip chip--warn':'chip');
  $('conn').title=ck==='connReconnecting'?t('reconnectBody'):'';
  $('ptxt').textContent=t(s.pump?'running':'off');$('ptxt').removeAttribute('data-t');
  const run=s.pump?(s.runStart?Math.round((DataSource.simT-s.runStart.simStart)/60):(s.runMin||0)):0;
  $('pdot').removeAttribute('data-t');$('pdot').textContent=s.pump?t('minutes',{n:run}):t('idle');$('pdot').className=s.pump?'chip chip--on num':'chip chip--plain';
  chip($('pmode'),s.mode==='auto'?'modeAuto':'modeManual',s.mode==='auto'?'chip chip--plain':'chip chip--warn');
  $('pinfo').textContent=s.mode==='auto'?(f.ok?t('pinfoAuto',{dry:T.dry,fc:T.fc}):t('pinfoBlocked')):t('pinfoManual');
  $('pon').disabled=s.pump||f.code==='nodata';$('poff').disabled=!s.pump&&s.mode==='manual';$('pauto').disabled=s.mode==='auto';
  const unack=DataSource.alerts.filter(a=>!a.ack).length;const at=[...document.querySelectorAll('.tab')].find(b=>b.dataset.v==='alerts');if(at)at.textContent=t('alerts')+(unack?` (${unack})`:'');
  if(cur==='dash'){draw($('c1'),'moisture','--color-water',{ref:T.dry,pump:true,last:6})}
  if(cur==='hist'){draw($('c2'),'moisture','--color-water',{ref:T.dry,pump:true});draw($('c3'),'temperature','--color-contour');draw($('c4'),'humidity','--color-green');
    $('runs').innerHTML=DataSource.runs.length?DataSource.runs.slice(0,10).map(r=>`<tr><td class="num">${fmtT(r.t)}</td><td class="num">${t('minutes',{n:+r.dur||0})}</td><td>${esc(trWord(r.m))}${r.why?', '+esc(trWord(r.why)):''}</td><td class="num">${Number.isFinite(+r.sm)?(+r.sm).toFixed(1):'--'} %</td></tr>`).join(''):`<tr><td colspan="4" class="empty">${t('runsEmpty')}</td></tr>`}
  if(cur==='alerts')$('allist').innerHTML=DataSource.alerts.length?DataSource.alerts.map((a,i)=>{const L=ALERT_LABEL[a.type]||['kindInfo','chip--plain'];return `<div class="alert${a.ack?' ack':''}"><span class="chip ${L[1]}">${t(L[0])}</span><div><b>${esc(trTitle(a.title))}</b><p class="small muted">${esc(trMsg(a.message))}</p></div><span class="num small muted">${fmtT(a.time)}</span>${a.ack?`<span class="small muted">${t('seen')}</span>`:`<button class="btn btn--sm" data-i="${i}">${t('ack')}</button>`}</div>`}).join(''):`<p class="empty">${t('alertsEmpty')}</p>`;
  if(cur==='set')$('calc').innerHTML=`<tbody><tr><th>${t('crop')}</th><td>${cropName()}, p <span class="num">${CROPS[cfg.crop].p}</span></td></tr><tr><th>${t('rowStage')}</th><td>${stageName()}${st[2]?', '+t('sensitiveP'):''}</td></tr><tr><th>${t('rowP')}</th><td class="num">${T.p}</td></tr><tr><th>${t('rowFc')}</th><td class="num">${T.fc} %</td></tr><tr><th>${t('rowWp')}</th><td class="num">${T.wp} %</td></tr><tr class="total"><th>${t('rowDry')}</th><td class="num"><b>${T.dry} %</b></td></tr><tr><th>${t('stops')}</th><td class="num"><b>${T.stop} %</b> (FC)</td></tr><tr><th>${t('rowMax')}</th><td class="num">${t('minutes',{n:cfg.maxRunMin})}</td></tr></tbody>`;
}
DataSource.on(render);

/* ---------- leaf check: MobileNetV2 (38 classes) in the browser ---------- */
// DIS (built from i18n/strings.json): model label -> [crop key, disease name key, advice key].
// Advice is general guidance only; no products or doses (report 7.4: never invent treatments or doses).
// Field crops, listed first. Before model/labels.json has loaded these are the only crops; after
// that the crops and the class count come from the labels, so a retrained model needs no code change.
const LEAF_CROPS=['cropTomato','cropPotato','cropMaize','cropGrape','cropBellPepper'];
let leafCrops=LEAF_CROPS,leafCrop=LEAF_CROPS[0];
$('dcrop').onchange=()=>{leafCrop=$('dcrop').value};
let leafModel=null,leafLabels=null,lastScan=null;
// [crop key, name key, advice key]. A class added by retraining that has no keys yet gets
// its own words from the label, which t() shows as they are. Same as describe() in the Flutter app.
function dis(label){if(DIS[label])return DIS[label];const [c,n]=String(label).split('___');const name=(n||label).replace(/_/g,' ').trim();
  return [c.replace(/_/g,' ').trim(),name.toLowerCase()==='healthy'?'disHealthy':name,'']}
const bare=c=>c.startsWith('crop')?c.slice(4):c;
// field crops first, then the rest A to Z
function leafCropsOf(labels){const all=new Set(labels.map(l=>dis(l)[0]));
  return [...LEAF_CROPS.filter(c=>all.has(c)),...[...all].filter(c=>!LEAF_CROPS.includes(c)).sort((a,b)=>bare(a)<bare(b)?-1:bare(a)>bare(b)?1:0)]}
const cropList=cs=>cs.map(c=>LANG==='en'?t(c).toLowerCase():t(c)).join(', ');
const labelsReady=fetch('model/labels.json').then(r=>r.json()).then(l=>{if(!Array.isArray(l)||!l.length)return;leafLabels=l;
  const cs=leafCropsOf(l);if(cs.length)leafCrops=cs;if(!leafCrops.includes(leafCrop))leafCrop=leafCrops[0];
  fillOptions();renderLeafNote()}).catch(()=>{});
// TF.js (about 1.4 MB) loads only when a leaf is checked, not with the page
const TFJS='https://cdn.jsdelivr.net/npm/@tensorflow/tfjs@4.22.0/dist/tf.min.js';let tfReady=null;
function loadTf(){if(window.tf)return Promise.resolve();
  return tfReady=tfReady||new Promise((ok,no)=>{const x=document.createElement('script');x.src=TFJS;x.onload=ok;
    x.onerror=()=>{tfReady=null;x.remove();no(new Error('TensorFlow.js did not load'))};document.head.appendChild(x)})}
async function loadLeafModel(){
  if(leafModel)return leafModel;
  await loadTf();
  setMstat('mstatLoading','chip chip--plain');
  await labelsReady;if(!leafLabels)leafLabels=await (await fetch('model/labels.json')).json();
  const meta=await (await fetch('model/metrics_web.json')).json().catch(()=>null);
  if(meta)setAcc(meta);
  const mj=await (await fetch('model/model.json')).json(),wj=await (await fetch('model/weights.json')).json();
  const bin=Uint8Array.from(atob(wj.b64),ch=>ch.charCodeAt(0)).buffer;
  leafModel=await tf.loadLayersModel(tf.io.fromMemory({modelTopology:mj.modelTopology,weightSpecs:mj.weightsManifest.flatMap(g=>g.weights),weightData:bin}));
  setMstat('mstatReady','chip');return leafModel}
function setMstat(key,cls){const m=$('mstat');m.dataset.t=key;m.textContent=t(key);m.className=cls}
const pct=v=>typeof v==='number'?(v*100).toFixed(1)+' %':'--';
function setAcc(meta){if(!meta)return;maccText=pct(meta.test_accuracy);mfieldText=pct(meta.field_test_accuracy);mname=String(meta.base||'').split(' ')[0]||mname;renderLeafNote()}
function renderLeafNote(){document.querySelectorAll('[data-t-html="leafNote"]').forEach(e=>e.innerHTML=t('leafNote',HTML_VARS.leafNote()))}
async function classifyLeaf(imgEl,crop){
  const m=await loadLeafModel();
  const probs=tf.tidy(()=>{const x=tf.image.resizeBilinear(tf.browser.fromPixels(imgEl),[224,224]).expandDims(0);return m.predict(x).dataSync()});
  // keep only the chosen crop's classes, then renormalise
  const idx=leafLabels.map((l,i)=>[l,i]).filter(([l])=>dis(l)[0]===crop);
  if(!idx.length)throw Object.assign(new Error('no classes for '+crop),{crop});
  const sum=idx.reduce((a,[,i])=>a+probs[i],0)||1;
  return idx.map(([l,i])=>({label:l,p:probs[i]/sum,raw:probs[i]})).sort((a,b)=>b.p-a.p)}
$('file').onchange=e=>{const f=e.target.files[0];if(!f)return;const r=new FileReader();r.onload=()=>{$('dprev').innerHTML=`<img id="leafimg" src="${r.result}" alt="${esc(t('leafAlt'))}">`;$('analyze').disabled=false};r.readAsDataURL(f);loadLeafModel().catch(()=>{})};
const drop=$('drop');drop.ondragover=e=>e.preventDefault();drop.ondrop=e=>{e.preventDefault();const f=e.dataTransfer.files[0];if(f){const dt=new DataTransfer();dt.items.add(f);$('file').files=dt.files;$('file').onchange({target:$('file')})}};
// What the result card shows: null before any check, {err} when the model failed, or {res,time}.
let leafView=null;
function renderLeaf(){const v=leafView,box=$('dres');
  if(!v){box.innerHTML=`<div class="entry-head"><h3>${t('result')}</h3><span class="num">--</span></div><div class="notebook"><p class="muted">${t('resultEmpty',{btn:t('analyze')})}</p></div>`;return}
  if(v.err){box.innerHTML=`<div class="entry-head"><h3>${t('couldNotCheck')}</h3><span class="num">--</span></div><div class="notebook"><p>${esc(v.crop?t('cropNoClasses',{crop:t(v.crop)}):t('modelErr',{err:v.err}))}</p></div>`;return}
  // the names may come from a label (dis), so they are escaped like any other data
  const res=v.res,top=res[0],d=dis(top.label).map(k=>k&&esc(t(k))),ok=top.p>=.70,healthy=dis(top.label)[1]==='disHealthy';
  const bars=res.slice(0,3).map(r=>`<div><span class="lbl">${esc(t(dis(r.label)[1]))}</span><i style="transform:scaleX(${r.p.toFixed(3)})"></i><span class="num">${(r.p*100).toFixed(0)} %</span></div>`).join('');
  box.innerHTML=`<div class="entry-head"><h3>${ok?d[1]:t('notSure')}</h3><span class="num">${fmtT(v.time)}</span></div><div class="notebook">
    ${ok?`<p><span class="chip ${healthy?'':'chip--warn'}">${d[0]}</span> <span class="num">${(top.p*100).toFixed(1)} %</span> ${t('confidence')}</p>
    ${d[2]?`<p style="margin-top:var(--space-sm)">${d[2]}</p><p class="small muted" style="margin-top:var(--space-sm)">${t('sprayWarn',{kcc:KCC})}</p>`:`<p style="margin-top:var(--space-sm)">${t(healthy?'noDisease':'noCare')}</p>`}`
    :`<p>${t('lowConf')}</p>`}
    <div class="bars">${bars}</div>
    ${ok&&!healthy?`<div class="controls"><a class="btn" href="#ask-expert" style="display:inline-flex;align-items:center;text-decoration:none">${t('ask')}</a></div>`:''}</div>`}
function updateWa(){const s=lastScan;
  $('wa').href='https://wa.me/?text='+encodeURIComponent(!s?t('leaf'):s.accepted?t('waShare',{crop:t(s.crop),disease:t(s.disease),p:(s.confidence*100).toFixed(0)}):t('waNotSure'))}
$('analyze').onclick=async()=>{
  const b=$('analyze');b.disabled=true;b.textContent=t('checking');
  try{
    const img=$('leafimg');if(!img.complete)await new Promise(r=>img.onload=r);
    const res=await classifyLeaf(img,$('dcrop').value),top=res[0],d=dis(top.label),ok=top.p>=.70;
    // lastScan keeps keys, so the chat and WhatsApp text follow the chosen language
    lastScan={crop:d[0],disease:d[1],adv:d[2]||'',confidence:+top.p.toFixed(3),accepted:ok,time:Cloud.now()};
    leafView={res,time:Date.now()};renderLeaf();updateWa();
    // Firebase records stay in English (report Table 7.1)
    const en=k=>tl('en',k),sick=ok&&d[1]!=='disHealthy',msg=`${en(d[0])}: ${en(d[1])}, ${(top.p*100).toFixed(0)}% confidence`;
    if(Cloud.ok){Cloud.write(Cloud.ref('disease').push({class:top.label,crop:en(d[0]),name:en(d[1]),confidence:lastScan.confidence,accepted:ok,time:Cloud.now()}));
      if(sick)Cloud.write(Cloud.ref('alerts').push({type:'disease',title:'Disease detected',message:msg,time:Cloud.now(),ack:false}))}
    else if(sick){DataSource.alerts.unshift({type:'disease',title:'Disease detected',message:msg,time:Date.now(),ack:false})}
  }catch(err){console.warn(err);leafView={err:err.message,crop:err.crop};renderLeaf();if(!err.crop)setMstat('mstatFail','chip chip--bad')}
  b.disabled=false;b.textContent=t('analyze')};

/* ---------- ask an expert: Gemini with the farm's live data; js/chat.js answers when Gemini can't ---------- */
// The farmer may type in English, Hindi, Marathi or Hindi/Marathi in Latin letters.
const CHAT_I={tl,word:(L,w)=>trWord(w,L),title:(L,x)=>trTitle(x,L),msg:(L,m)=>trMsg(m,L),kcc:KCC,chat:CHAT};
// Everything the app shows, read fresh for each question, so the chat never answers from old data
function chatSnap(){const s=DataSource.state,T=thresholds(),st=stageOf(),f=DataSource.fault;
  return {lang:LANG,now:Cloud.now(),soil:+s.soil,temp:+s.temp,hum:+s.hum,ts:+s.ts||0,dry:T.dry,stop:T.stop,fc:T.fc,wp:T.wp,p:T.p,sens:T.sens,
    crop:CROPS[cfg.crop].n,stage:st[1],soilLine:SOILS[cfg.soil].line,loc:cfg.loc||'',pump:!!s.pump,mode:s.mode,maxRun:cfg.maxRunMin,
    runMin:s.pump?(s.runStart?Math.round((DataSource.simT-s.runStart.simStart)/60):(s.runMin||0)):0,
    fault:{ok:!!f.ok,code:f.code||null,msg:String(f.msg||'')},conn:connKey(),
    runs:DataSource.runs.map(r=>({t:+r.t||0,dur:+r.dur||0,mode:String(r.m||''),why:String(r.why||''),sm:r.sm==null||r.sm===''?null:+r.sm})),
    alerts:DataSource.alerts.map(a=>({type:String(a.type||''),title:String(a.title||''),message:String(a.message||''),time:+a.time||0,ack:!!a.ack})),
    hist:DataSource.hist.slice(-13).map(h=>({m:+h.moisture,p:!!h.pump})),
    scan:lastScan&&Object.assign({},lastScan)}}
// Gemini through Firebase AI Logic (Gemini Developer API). Until AI Logic is switched on in the
// Firebase console every call fails and js/chat.js answers. See README, "Gemini for Ask an expert".
const GEMINI_MODEL='gemini-3.8-flash',FBJS='https://www.gstatic.com/firebasejs/13.5.0/';
// A reply that names a dose or a common active ingredient is not shown
const productOrDose=x=>/\d+(\.\d+)?\s*((ml|g|gm|grams?|kg|l|litres?|liters?)\b|मिली|ग्राम|लीटर|लिटर|किलो)|(\bper|\/)\s*(litre|liter|acre|hectare|pump)\b|mancozeb|chlorothalonil|carbendazim|metalaxyl|copper oxychloride|imidacloprid|thiamethoxam|chlorpyrifos|cypermethrin|propiconazole|hexaconazole|azoxystrobin|tebuconazole|sulphur dust|streptocycline/i.test(x);
let aiSdk=null,chatTopic=null;const chatTurns=[];
async function askGemini(system,q){
  aiSdk=aiSdk||Promise.all([import(FBJS+'firebase-app.js'),import(FBJS+'firebase-ai.js')]).then(([a,ai])=>({ai,app:a.getApps().find(x=>x.name==='ai')||a.initializeApp(FB,'ai')}));
  aiSdk.catch(()=>{aiSdk=null}); // try loading again on the next question
  const {ai,app}=await aiSdk;
  const model=ai.getGenerativeModel(ai.getAI(app,{backend:new ai.GoogleAIBackend()}),{model:GEMINI_MODEL,systemInstruction:system,
    generationConfig:{temperature:.3,maxOutputTokens:1024,thinkingConfig:{thinkingLevel:(ai.ThinkingLevel&&ai.ThinkingLevel.LOW)||'LOW'}}});
  const contents=[...chatTurns.slice(-6),{role:'user',parts:[{text:q}]}];
  return (await model.generateContent({contents})).response.text().trim()}
// Small talk and spray or dose questions never go to Gemini; anything else does, with the
// engine's own answer as a guide. Any failure, or a reply that names a product or dose, gets the engine's answer.
const CHAT_LOCAL=['dose','greet','thanks'];
async function expertReply(q,snap,prev,local){
  if(CHAT_LOCAL.includes(local.intent))return {text:local.text,ai:false};
  try{const x=await timeout(askGemini(chatPrompt(snap,q,prev,CHAT_I),q),20000);if(!x)throw new Error('empty reply');
    return productOrDose(x)?{text:tl(local.lang,'ansDose',{kcc:KCC}),ai:false}:{text:x,ai:true}}
  catch(e){console.warn('Gemini not used:',e.message);return {text:local.text,ai:false}}}
let asking=false;
async function send(text){const v=String(text??$('q').value).trim();if(!v||asking)return;asking=true;$('send').disabled=true;if(text==null)$('q').value='';const ch=$('chat');
  const u=document.createElement('div');u.className='msg u';u.textContent=v;ch.appendChild(u);
  const b=document.createElement('div');b.className='msg b';b.textContent='…';ch.appendChild(b);ch.scrollTop=ch.scrollHeight;
  const snap=chatSnap(),prev=chatTopic,local=chatAnswer(snap,v,prev,CHAT_I);chatTopic=local.topic;
  const r=await expertReply(v,snap,prev,local);b.textContent=r.text;b.lang=local.lang;ch.scrollTop=ch.scrollHeight;
  chatTurns.push({role:'user',parts:[{text:v}]},{role:'model',parts:[{text:r.text}]});
  const c=$('askchip');c.dataset.t=r.ai?'askChipAi':'askChip';c.textContent=t(c.dataset.t);
  asking=false;$('send').disabled=false;if(text==null)$('q').focus()}
$('send').onclick=()=>send();$('q').onkeydown=e=>{if(e.key==='Enter')send()};
$('qchips').onclick=e=>{const b=e.target.closest('button[data-t]');if(b)send(t(b.dataset.t))};

/* ---------- team sign-in: the rules only let in accounts listed under members/ ----------
   Email and password, Google, or a new email account. Any account can sign in, but only accounts
   listed under members/ in Firebase get live data; the profile shows anyone else their account ID. */
const Login={
  user(){return window.firebase&&firebase.apps.length?firebase.auth().currentUser:null},
  signedIn(){const u=this.user();return !!(u&&!u.isAnonymous)},
  // The top-bar button: "Team sign-in" when signed out, the person's initials and name when signed in.
  label(){const b=$('signin');if(b.hidden)return;
    if(this.signedIn()){const u=this.user();b.innerHTML=`<span class="badge badge--sm" aria-hidden="true">${esc(initialsOf(u.displayName,u.email))}</span><span class="acct-name">${esc(shownName(u))}</span>`;
      b.setAttribute('aria-label',t('profile'));b.title=t('profile')}
    else{b.textContent=t('signIn');b.removeAttribute('aria-label');b.title=''}},
  setup(){if(!window.firebase||!firebase.apps.length)return;const b=$('signin');
    b.hidden=false;this.label();b.onclick=()=>this.signedIn()?goTab('profile'):this.open();
    // Right after a sign-in the page reloads; open the profile, which says whether this account got live data.
    if(sessionStorage.getItem('sf-signed-in')){sessionStorage.removeItem('sf-signed-in');if(this.signedIn())goTab('profile')}
    renderProfile()},
  open(){$('lerr').textContent='';$('linfo').textContent='';$('logindlg').showModal();$('lgoogle').focus()},
  err(c){c=String(c||'').replace(/^auth\//,'');
    return ['invalid-credential','wrong-password','user-not-found','invalid-email','invalid-login-credentials'].includes(c)?'loginBadCreds'
      :c==='email-already-in-use'?'loginInUse':c==='weak-password'?'loginWeak'
      :c==='account-exists-with-different-credential'?'loginOtherWay':c==='unauthorized-domain'?'loginDomain'
      :c==='popup-blocked'?'loginPopup':c==='operation-not-allowed'?'loginNotOn':c==='too-many-requests'?'loginTooMany':'loginFailed'},
  async run(btn,f,google){const all=[$('lgo'),$('lnew'),$('lgoogle'),$('lforgot')];all.forEach(x=>x.disabled=true);$('lerr').textContent='';$('linfo').textContent='';
    try{await f();sessionStorage.setItem('sf-signed-in','1');location.reload()}
    catch(e){const c=String(e&&e.code||'').replace(/^auth\//,'');
      if(c==='popup-closed-by-user'||c==='cancelled-popup-request')return;
      $('lerr').textContent=t(google&&c==='operation-not-allowed'?'loginGoogleNotOn':this.err(c))}
    finally{all.forEach(x=>x.disabled=false)}}};
$('lcancel').onclick=()=>$('logindlg').close();
$('loginform').onsubmit=e=>{e.preventDefault();Login.run($('lgo'),()=>firebase.auth().signInWithEmailAndPassword($('lemail').value.trim(),$('lpass').value))};
$('lnew').onclick=()=>{const f=$('loginform');if(!f.reportValidity())return;
  if($('lpass').value.length<6){$('lerr').textContent=t('loginWeak');return}
  Login.run($('lnew'),()=>firebase.auth().createUserWithEmailAndPassword($('lemail').value.trim(),$('lpass').value))};
$('lgoogle').onclick=()=>Login.run($('lgoogle'),()=>firebase.auth().signInWithPopup(new firebase.auth.GoogleAuthProvider()),true);
// "Forgot password?": emails a reset link to the address typed above. An unknown address gets the
// same answer, so the app never tells anyone which emails have accounts.
$('lforgot').onclick=async()=>{const email=$('lemail').value.trim(),b=$('lforgot');$('lerr').textContent='';$('linfo').textContent='';
  if(!email||!email.includes('@')){$('lerr').textContent=t('resetNeedEmail');$('lemail').focus();return}
  b.disabled=true;const err=await sendReset(email);b.disabled=false;
  if(err)$('lerr').textContent=t(err);else $('linfo').textContent=t('resetSent',{email})};

/* ---------- profile: who is signed in, their access, name, language, password, sign out, delete ---------- */
// The same rules as the Flutter app (Farm.cleanName, initialsOf, fmtDate).
function cleanName(raw){const n=String(raw||'').trim().replace(/\s+/g,' '),len=[...n].length;
  return len<2||len>40||/[<>\u0000-\u001f\u007f]/.test(n)?null:n}
const firstChar=w=>{try{return [...new Intl.Segmenter(undefined,{granularity:'grapheme'}).segment(w)][0].segment}catch(e){return [...w][0]}};
function initialsOf(name,email){const words=String(name||'').trim().split(/\s+/).filter(Boolean);
  if(words.length)return words.slice(0,2).map(w=>firstChar(w).toUpperCase()).join('');
  const e=String(email||'').trim();return e?firstChar(e).toUpperCase():'?'}
const shownName=u=>(u.displayName||'').trim()||String(u.email||u.uid).split('@')[0];
function fmtDate(d){if(!d||isNaN(d))return '--';const p=v=>String(v).padStart(2,'0');return `${p(d.getDate())}/${p(d.getMonth()+1)}/${d.getFullYear()}`}
const providerOf=u=>(u.providerData||[]).some(p=>p&&p.providerId==='google.com')?'google.com':(u.providerData||[]).some(p=>p&&p.providerId==='password')?'password':null;
const authKey=e=>/too-many-requests/.test(String(e&&e.code||''))?'loginTooMany':'loginFailed';
async function sendReset(email){try{await timeout(firebase.auth().sendPasswordResetEmail(email),15000);return null}
  catch(e){const c=String(e&&e.code||'');if(/user-not-found/.test(c))return null;if(/invalid-email|missing-email/.test(c))return 'resetNeedEmail';console.warn(e);return authKey(e)}}
function renderProfile(){if(!$('v-profile'))return;const u=Login.user(),inn=!!(u&&!u.isAnonymous);
  $('pout').hidden=inn;$('pin').hidden=!inn;$('pversion').textContent=APP_VERSION;
  [...document.querySelectorAll('#plang [role=radio]')].forEach(b=>{const on=b.dataset.l===LANG;b.setAttribute('aria-checked',on);b.tabIndex=on?0:-1});
  if(!inn)return;
  $('pbadge').textContent=initialsOf(u.displayName,u.email);$('pname-h').textContent=shownName(u);$('pemail').textContent=u.email||'';
  const acc=!booted?['accessChecking','chip chip--plain']:Cloud.ok?['accessMember','chip']:Cloud.denied?['accessNotMember','chip chip--warn']:['accessUnknown','chip chip--plain'];
  $('paccess').textContent=t(acc[0]);$('paccess').className=acc[1];
  $('paccessd').textContent=Cloud.ok?t('memberBody'):Cloud.denied?t('errNotMember',{email:u.email||u.uid}):'';
  $('pidnote').hidden=!Cloud.denied;$('puid').textContent=u.uid;
  const prov=providerOf(u);$('pprov').textContent=prov==='google.com'?t('provGoogle'):prov==='password'?t('provEmail'):'--';
  $('pverrow').hidden=prov!=='password';$('pver').textContent=t(u.emailVerified?'emailVerified':'emailNotVerified');$('pver').className=u.emailVerified?'chip':'chip chip--plain';
  const m=u.metadata||{};$('pcreated').textContent=fmtDate(m.creationTime&&new Date(m.creationTime));$('plast').textContent=fmtDate(m.lastSignInTime&&new Date(m.lastSignInTime));
  if(document.activeElement!==$('pname'))$('pname').value=(u.displayName||'').trim();
  $('ppwnote').textContent=prov==='password'?t('resetNote',{email:u.email}):prov==='google.com'?t('googlePasswordNote'):'';
  $('ppwbtns').hidden=prov!=='password';$('pverify').hidden=u.emailVerified}
$('psignin').onclick=()=>Login.open();
$('pcopy').onclick=async()=>{try{await navigator.clipboard.writeText($('puid').textContent);$('pcopy').textContent=t('copied')}catch(e){getSelection().selectAllChildren($('puid'))}};
$('plang').onclick=e=>{const b=e.target.closest('[data-l]');if(!b)return;$('lang').value=b.dataset.l;$('lang').onchange();const n=$('plang').querySelector(`[data-l="${b.dataset.l}"]`);if(n)n.focus()};
$('plang').onkeydown=e=>{const ls=LANGS,i=ls.indexOf(LANG),j=e.key==='ArrowRight'||e.key==='ArrowDown'?(i+1)%ls.length:e.key==='ArrowLeft'||e.key==='ArrowUp'?(i-1+ls.length)%ls.length:null;
  if(j===null)return;e.preventDefault();$('plang').querySelector(`[data-l="${ls[j]}"]`).click()};
$('pnameform').onsubmit=async e=>{e.preventDefault();const u=Login.user(),n=cleanName($('pname').value),b=$('pnamesave');$('pnameerr').textContent='';
  if(!n){$('pnameerr').textContent=t('nameInvalid');$('pname').focus();return}
  if(!u||u.isAnonymous)return;b.disabled=true;
  try{await timeout(u.updateProfile({displayName:n}),15000);$('pname').value=n;toast(t('nameSaved'));Login.label();renderProfile()}
  catch(err){console.warn(err);$('pnameerr').textContent=t(authKey(err))}
  b.disabled=false};
async function pwAction(f,okKey){const u=Login.user(),m=$('ppwmsg');m.className='small';m.textContent='';[$('preset'),$('pverify')].forEach(x=>x.disabled=true);
  const err=await f();[$('preset'),$('pverify')].forEach(x=>x.disabled=false);m.className=err?'small err':'small ok';m.textContent=t(err||okKey,{email:u&&u.email||''})}
$('preset').onclick=()=>pwAction(()=>sendReset(Login.user().email),'resetSent');
$('pverify').onclick=()=>pwAction(async()=>{try{await timeout(Login.user().sendEmailVerification(),15000);return null}catch(e){console.warn(e);return authKey(e)}},'verifySent');
$('psignout').onclick=async()=>{$('psignout').disabled=true;try{await firebase.auth().signOut()}catch(e){console.warn(e)}location.hash='dashboard';location.reload()};
// Anyone who made an account here can delete it (Google Play asks for this). Their farm data stays.
function confirmDelete(email){return new Promise(r=>{const d=$('confirmdlg');$('cmsg').textContent=t('deleteConfirm',{email});
  d.returnValue='';d.onclose=()=>r(d.returnValue==='yes');d.showModal();d.querySelector('[value=no]').focus()})}
$('pdel').onclick=async()=>{const u=Login.user();$('pdelerr').textContent='';if(!u||u.isAnonymous||!await confirmDelete(u.email||u.uid))return;
  $('pdel').disabled=true;
  try{await timeout(u.delete(),15000);sessionStorage.setItem('sf-deleted','1');location.hash='dashboard';location.reload()}
  catch(e){$('pdelerr').textContent=t(/requires-recent-login$/.test(String(e&&e.code||''))?'deleteRecent':'loginFailed');$('pdel').disabled=false}};

/* ---------- boot ---------- */
let booted=false;
window.addEventListener('resize',()=>{render()});
applyLang();
fromHash();
if(document.fonts)document.fonts.ready.then(()=>{render()});
fetch('model/metrics_web.json').then(r=>r.json()).then(setAcc).catch(()=>{});
(async()=>{
  const live=await Cloud.init();booted=true;Login.setup();
  if(sessionStorage.getItem('sf-deleted')){sessionStorage.removeItem('sf-deleted');toast(t('accountDeleted'))}
  if(live){Cloud.step(+$('speed').value);setInterval(()=>Cloud.step(+$('speed').value),2000)}
  else{for(let i=0;i<8;i++){DataSource.state.trueSoil=(DataSource.state.trueSoil??22);DataSource.tick(8)}setInterval(()=>DataSource.tick(+$('speed').value),2000)}
  render()})();
