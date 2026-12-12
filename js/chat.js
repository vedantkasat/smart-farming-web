/* Ask an expert: the offline answer engine and the Gemini prompt.
   The same engine is in flutter_app/lib/chat/engine.dart; i18n/chat_cases.json and
   i18n/chat_golden.json keep the two word for word the same (see i18n/README.md).

   Pure functions over a snapshot of the farm, so it can be tested without a page:
   snap = {lang, now, soil, temp, hum, ts, dry, stop, fc, wp, p, sens, crop, stage, soilLine, loc,
           pump, mode:'auto'|'manual', runMin, maxRun, fault:{ok,code,msg}, conn,
           runs:[{t,dur,mode:'Auto'|'Manual',why,sm:number|null}] (newest first), alerts:[{type,title,message,time,ack}],
           hist:[{m,p}] (the last 13 history points, oldest first, 5 min apart),
           scan:null|{crop,disease,adv,confidence,accepted,time}}
   crop, stage, soilLine, conn, scan.crop/disease/adv are string keys; fault.msg, runs and alerts
   are the English records Firebase keeps. I = {tl, word, title, msg, kcc, chat} supplies the
   translations (tl(lang,key,vars); word/title/msg(lang,text)) and the CHAT tables. */
'use strict';
const CHAT_TOPICS=['fault','pumpLog','irrigate','pump','alerts','weather','dryLimit','moisture','disease','crop','device','status'];
const CHAT_STALE_MS=15*60000;
// why a pump run stopped, as Firebase keeps it (pump/runs/why) -> the sentence that says so
const CHAT_STOP={'field capacity reached':'cStopFc','maximum run time':'cStopMax','sensor fault':'cStopFault','returned to Auto':'cStopAuto'};

function chatFmt(v){return String(Math.round(v*10)/10)}

/** Which question is it? The first pattern that matches, or null. */
function chatIntent(q,I){q=String(q).toLowerCase().trim();
  for(const [name,re] of I.chat.intents)if(new RegExp(re).test(q))return name;
  return null}

/** Reply language. A question in Devanagari: Hindi or Marathi by its words. Hindi or Marathi in Latin
    letters: that language, if its words say which. Otherwise the app's language.
    A marker that starts with - is a word ending (Marathi -च्या, -तील ...). */
function chatHits(w,list){return w.filter(x=>list.some(m=>m[0]==='-'?x.length>m.length&&x.endsWith(m.slice(1)):x===m)).length}
function chatLang(q,appLang,I){const M=I.chat.markers,w=String(q).toLowerCase().split(/[\s?.!,।]+/).filter(Boolean);
  if(/[ऀ-ॿ]/.test(q)){const mr=chatHits(w,M.mr),hi=chatHits(w,M.hi);return mr>hi?'mr':hi>mr?'hi':appLang==='en'?'hi':appLang}
  const mr=chatHits(w,M.mrLatin||[]),hi=chatHits(w,M.hiLatin||[]);return mr>hi?'mr':hi>mr?'hi':appLang}

function chatAgo(L,t,now,I){const m=Math.round((now-t)/60000);
  return m<1?I.tl(L,'cAgoNow'):m<60?I.tl(L,'cAgoMin',{n:m}):m<1440?I.tl(L,'cAgoH',{n:Math.round(m/60)}):I.tl(L,'cAgoD')}

/** Moisture change over the history window: {d, m, pumped} or null with under 3 points. */
function chatTrend(s){const h=(s.hist||[]).slice(-13);if(h.length<3)return null;
  return {d:Math.round((h[h.length-1].m-h[0].m)*10)/10,m:(h.length-1)*5,pumped:s.pump||h.some(x=>x.p)}}

/** When the soil reaches the dry limit at the recent rate, as a sentence, or ''. */
function chatEta(s,L,I){const tr=chatTrend(s);
  if(!tr||tr.pumped||tr.d>-0.3||!s.fault.ok||s.soil<=s.dry)return '';
  const min=(s.soil-s.dry)/(-tr.d/tr.m);
  if(min<60)return I.tl(L,'cEtaMin',{n:Math.max(5,Math.round(min/5)*5)});
  if(min<=48*60)return I.tl(L,'cEtaH',{n:Math.round(min/60)});
  return ''}

function chatResolve(intent,prev,s){
  if(intent==='more')return prev||'status';
  if(intent==='why')return prev==='pump'||prev==='pumpLog'?'pump':prev==='fault'?'fault':prev==='disease'?'whyScan':
    prev==='irrigate'||prev==='moisture'||prev==='dryLimit'?'dryLimit':'default';
  // "what should I do?": about the topic just discussed; with none, the most pressing thing
  if(intent==='todo'){const sick=s.scan&&s.scan.accepted&&s.scan.disease!=='disHealthy';
    if(prev==='disease')return 'todoDisease';
    if(!s.fault.ok)return 'fault';
    if(['irrigate','moisture','dryLimit','pump','pumpLog'].includes(prev))return 'irrigate';
    if(sick)return 'todoDisease';
    return 'status'}
  return intent||'default'}

/** The answer to one question: {intent, topic, lang, text}. topic is what a follow-up ("why?", "now?") refers to. */
function chatAnswer(s,q,prev,I,force){
  const L=force||chatLang(q,s.lang,I),T=(k,v)=>I.tl(L,k,v),f=s.fault,n=chatFmt,ago=t=>chatAgo(L,t,s.now,I);
  const intent=chatResolve(chatIntent(q,I),prev,s);
  const fmsg=()=>I.msg(L,f.msg),stale=!!s.ts&&s.now-s.ts>CHAT_STALE_MS;
  const soilLine=()=>T(s.soil<=s.dry?'cSoilDry':s.soil>=s.fc?'cSoilWet':'cSoilOk',{soil:n(s.soil),dry:n(s.dry),fc:n(s.fc)});
  const stage=()=>{const x=T(s.stage);return L==='en'?x.toLowerCase():x};
  const scanP=()=>Math.round(s.scan.confidence*100);
  const out=[];
  switch(intent){
    case 'dose':out.push(T('ansDose',{kcc:I.kcc}));break;
    case 'greet':out.push(T('cHello'));break;
    case 'thanks':out.push(T('cThanks'));break;
    case 'help':case 'default':out.push(T('cDefault',{kcc:I.kcc}));break;
    case 'forecast':out.push(T('cNoForecast'),T('cWeather',{t:n(s.temp),h:n(s.hum)}));break;
    case 'weather':out.push(T('cWeather',{t:n(s.temp),h:n(s.hum)}));
      if(s.temp>=35)out.push(T('cHot'));
      if(s.hum>=80)out.push(T('cHumid'));
      if(/rain|forecast|kal|tomorrow|कल|उद्या|पाऊस|बारिश/.test(String(q).toLowerCase()))out.push(T('cNoForecast'));
      break;
    case 'irrigate':
      if(!f.ok)out.push(T('cIrrFault',{msg:fmsg()}));
      else if(stale)out.push(T('cIrrStale',{ago:ago(s.ts)}));
      else if(s.pump)out.push(T(s.mode==='auto'?'cIrrRunAuto':'cIrrRunManual',{n:s.runMin,soil:n(s.soil),stop:n(s.stop),max:s.maxRun}));
      else if(s.soil<=s.dry){out.push(T(s.mode==='auto'?'cIrrYesAuto':'cIrrYesManual',{soil:n(s.soil),dry:n(s.dry)}));
        if(s.mode!=='auto'&&s.temp>=35)out.push(T('cHotTip',{t:n(s.temp)}))}
      else if(s.soil>=s.fc)out.push(T('cIrrWet',{soil:n(s.soil),fc:n(s.fc)}));
      else{out.push(s.soil-s.dry<=3?T('cIrrSoon',{soil:n(s.soil),dry:n(s.dry)}):T('cIrrNo',{soil:n(s.soil),dry:n(s.dry),crop:T(s.crop),stage:stage()}));
        const e=chatEta(s,L,I);if(e)out.push(e);
        out.push(s.mode==='auto'?T('cAutoNext',{dry:n(s.dry)}):T('cManualNext'))}
      break;
    case 'moisture':{if(!f.ok){out.push(T('cSoilLast',{soil:n(s.soil)}),T('cFaultNote',{msg:fmsg()}));break}
      out.push(soilLine());const tr=chatTrend(s);
      if(tr)out.push(Math.abs(tr.d)<0.3?T('cTrendFlat',{m:tr.m}):T(tr.d<0?'cTrendDown':'cTrendUp',{d:n(Math.abs(tr.d)),m:tr.m}));
      const e=chatEta(s,L,I);if(e)out.push(e);
      if(stale)out.push(T('cStale',{ago:ago(s.ts)}));
      break}
    case 'dryLimit':out.push(T('ansDry',{soil:n(s.soil),crop:T(s.crop),stage:stage(),soilType:T(s.soilLine),p:n(s.p),fc:n(s.fc),wp:n(s.wp),dry:n(s.dry)}));
      if(s.sens)out.push(T('cSensitive'));
      out.push(s.mode==='auto'?T('cAutoNext',{dry:n(s.dry)}):T('cManualNext'));break;
    case 'pump':
      if(s.pump)out.push(T(s.mode==='auto'?'cPumpOnAuto':'cPumpOnManual',{dry:n(s.dry),n:s.runMin,soil:n(s.soil),stop:n(s.stop),max:s.maxRun}));
      else{const r=(s.runs||[])[0];
        if(!r)out.push(T('cPumpOffNone'));
        else{out.push(T('cPumpOffLast',{ago:ago(r.t),dur:r.dur}));
          if(r.mode==='Auto'&&Number.isFinite(r.sm))out.push(T(r.sm>s.dry+0.05?'cRunStartEarly':'cRunStartAuto',{sm:n(r.sm)}));
          else if(r.mode==='Manual')out.push(T('cRunStartManual'));
          const stop=CHAT_STOP[r.why]||(r.why?'':'cStopHand');if(stop)out.push(T(stop))}
        if(!f.ok)out.push(T('cPumpBlocked',{msg:fmsg()}));
        else if(s.mode==='auto')out.push(T('cPumpAutoNext',{dry:n(s.dry),soil:n(s.soil)}));
        else out.push(T('cManualNext'))}
      break;
    case 'pumpLog':{const day=(s.runs||[]).filter(r=>s.now-r.t<=864e5),tot=day.reduce((a,r)=>a+(+r.dur||0),0);
      out.push(!day.length?T('cRunsNone'):day.length===1?T('cRunsOne',{ago:ago(day[0].t),m:tot}):T('cRuns',{n:day.length,m:tot,ago:ago(day[0].t),dur:day[0].dur}));
      if(s.pump)out.push(T('cRunsNow',{n:s.runMin}));break}
    case 'fault':
      if(f.ok)out.push(T('cFaultOk'));
      else out.push(T(f.code==='range'?'cFaultRange':f.code==='stuck'?'cFaultStuck':'cFaultNodata',{msg:fmsg()}));
      break;
    case 'alerts':{const a=s.alerts||[],un=a.filter(x=>!x.ack);
      if(!a.length)out.push(T('cAlertsNone'));
      else{const x=un[0]||a[0],v={ago:ago(x.time),title:I.title(L,x.title),msg:I.msg(L,x.message)};
        out.push(un.length?T('cAlertsUnread',Object.assign({n:un.length},v)):T('cAlertsRead',v))}
      break}
    case 'disease':case 'todoDisease':case 'whyScan':{const x=s.scan;
      if(!x){out.push(T('cScanNone'));break}
      if(!x.accepted){out.push(T('ansScanLow'));break}
      if(intent==='whyScan'){out.push(T('cWhyScan',{p:scanP()}));break}
      if(x.disease==='disHealthy'){out.push(T('cScanHealthy',{ago:ago(x.time),crop:T(x.crop),p:scanP()}));break}
      if(intent==='disease')out.push(T('cScanFound',{ago:ago(x.time),disease:T(x.disease),crop:T(x.crop),p:scanP()}));
      if(x.adv)out.push(T(x.adv));
      out.push(T('cScanConfirm'));
      if(intent==='todoDisease')out.push(T('cScanKcc',{kcc:I.kcc}));break}
    case 'crop':out.push(T('cCrop',{crop:T(s.crop),stage:stage(),soilType:T(s.soilLine),dry:n(s.dry),stop:n(s.stop),max:s.maxRun}));
      if(s.sens)out.push(T('cSensitive'));break;
    case 'device':out.push(T('cDevice',{conn:T(s.conn),ago:ago(s.ts)}));
      if(s.conn!=='connOffline'&&(stale||s.conn==='connEspOff'))out.push(T('cDeviceOld'));
      if(s.conn==='connOffline')out.push(T('cDemo'));
      else if(s.conn==='connSim'||s.conn==='connSimHere')out.push(T('cSimNote'));
      break;
    case 'status':default:{
      if(!f.ok)out.push(T('cSensorsBad',{msg:fmsg()}),T('cSoilLast',{soil:n(s.soil)}));
      else out.push(soilLine());
      out.push(s.pump?T('cPumpOnShort',{n:s.runMin,mode:T(s.mode==='auto'?'modeAuto':'modeManual')}):T('cPumpOffShort',{mode:T(s.mode==='auto'?'modeAuto':'modeManual')}));
      if(f.ok)out.push(T('cSensorsOk'));
      const un=(s.alerts||[]).filter(x=>!x.ack).length;out.push(un?T('cAlertsShort',{n:un}):T('cAlertsNoneShort'));
      if(stale)out.push(T('cStale',{ago:ago(s.ts)}));
      if(s.conn==='connOffline')out.push(T('cDemo'));
      break}}
  const topical=CHAT_TOPICS.includes(intent)?intent:intent==='todoDisease'||intent==='whyScan'?'disease':null;
  return {intent,topic:topical||prev||null,lang:L,text:out.join(' ')}}

/** What Gemini is told: rules, how the app decides, the farm now (in English) and the engine's own answer. */
function chatPrompt(s,q,prev,I){
  const en=(k,v)=>I.tl('en',k,v),n=chatFmt,ago=t=>chatAgo('en',t,s.now,I),f=s.fault,L=chatLang(q,s.lang,I);
  const tr=chatTrend(s),eta=chatEta(s,'en',I),runs=(s.runs||[]).slice(0,3),al=(s.alerts||[]).slice(0,5),un=(s.alerts||[]).filter(a=>!a.ack).length,x=s.scan;
  const state=s.soil<=s.dry?'at or below the dry limit':s.soil>=s.fc?'at field capacity or wetter':'between the dry limit and field capacity';
  const lines=[
    `- Field: ${en(s.crop)}, ${en(s.stage)} stage${s.sens?' (water-sensitive)':''}, ${en(s.soilLine)}${s.loc?', location '+s.loc:''}.`,
    `- Soil moisture ${n(s.soil)}%, read ${s.ts?ago(s.ts):'at an unknown time'}${s.ts&&s.now-s.ts>CHAT_STALE_MS?' (old: the device may be offline)':''}. It is ${state}.`,
    tr?`- Moisture trend: ${Math.abs(tr.d)<0.3?'about the same':(tr.d<0?'fell ':'rose ')+n(Math.abs(tr.d))+' points'} over the last ${tr.m} min${tr.pumped?' (the pump ran in that time)':''}.${eta?' '+eta:''}`:'- Moisture trend: not enough history yet.',
    `- Dry limit ${n(s.dry)}% = FC ${n(s.fc)} - p ${n(s.p)} x (FC ${n(s.fc)} - WP ${n(s.wp)}). The pump stops at ${n(s.stop)}%. Maximum run ${s.maxRun} min.`,
    `- Pump ${s.pump?'ON for '+s.runMin+' min':'OFF'}, ${s.mode==='auto'?'Auto':'Manual'} mode.`,
    `- Sensors: ${f.ok?'normal':'FAULT: '+f.msg}.`,
    `- Air: ${n(s.temp)} °C, humidity ${n(s.hum)}%.`,
    `- Data source: ${en(s.conn)}.${s.conn==='connOffline'?' These are simulated demo readings, not the real field.':''}`,
    runs.length?'- Recent pump runs, newest first: '+runs.map(r=>`${ago(r.t)}, ${r.dur} min, ${r.mode}${r.why?', stopped: '+r.why:''}, moisture at start ${Number.isFinite(r.sm)?n(r.sm)+'%':'unknown'}`).join('; ')+'.':'- No pump runs recorded.',
    al.length?`- Alerts (${un} unread), newest first: `+al.map(a=>`${ago(a.time)}, ${a.title}: ${a.message}${a.ack?'':' (unread)'}`).join('; ')+'.':'- No alerts.',
    !x?'- No leaf check yet.':!x.accepted?`- Last leaf check ${ago(x.time)}: below the 70% confidence limit, so no result was given.`:
      `- Last leaf check ${ago(x.time)}: ${en(x.crop)}, ${en(x.disease)}, ${Math.round(x.confidence*100)}% confidence.${x.adv?' Advice: '+en(x.adv):''}`];
  return `You are "Ask an expert" in a smart irrigation app for a small farm in India (final-year project, AISSMS IOIT Pune). You talk to the farmer.
Reply in ${{en:'English',hi:'Hindi',mr:'Marathi'}[L]||'English'}. If the farmer writes Hindi or Marathi in Latin letters, reply the same way, in Latin letters.
Answer the question first, in plain words a farmer understands, in at most 3 short sentences (80 words). Use the numbers below. No greeting, no lists, no markdown.

Rules you must keep:
- Never name a pesticide, fungicide, insecticide, herbicide, fertiliser product or active ingredient, and never give a dose, quantity or mixing rate. For those, tell the farmer to call the Kisan Call Centre on ${I.kcc} (free) or ask their KVK.
- For anything about this field use only the farm data below. Do not invent readings, times or events. If the data does not answer the question, say so.
- The farm data below was read just now for this question. Earlier messages in this chat may quote older numbers; always use the numbers below.
- You cannot switch the pump or change settings. Say where the farmer can: the Dashboard has the pump buttons; Field setup has the crop, stage and soil.
- You have no weather forecast, only this field's sensor. For rain forecasts, suggest the IMD Meghdoot app or the KVK.
- General crop care (spacing, airflow, removing infected leaves, mulching, crop rotation, irrigation timing) is fine.
- A leaf check result is a model's guess: say to confirm it with the KVK before any treatment.

How the app decides (never contradict it):
- Auto starts the pump when soil moisture is at or below the dry limit and stops it at field capacity. Manual never starts the pump by itself. Every run stops after the maximum run time.
- Dry limit = FC - p x (FC - WP). p is smaller in water-sensitive stages, so the dry limit is higher there.
- Sensor faults: no reading for 3 cycles, a reading outside 0 to 100%, or moisture flat for 30 min while the pump runs. A fault other than an out-of-range reading switches the pump off and blocks Auto.

Farm data now:
${lines.join('\n')}

The app's own answer to this question, worked out from the same data. It is correct: keep its decision and its numbers, and add only what helps the farmer.
"${chatAnswer(s,q,prev,I,'en').text}"`}

if(typeof module!=='undefined')module.exports={chatIntent,chatLang,chatAnswer,chatPrompt,chatTrend,chatEta,chatAgo,chatFmt};
