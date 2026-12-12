import '../data/farm.dart';
import '../i18n_strings.dart';
import 'engine.dart';

/// Connection state, as a string key: offline demo, live simulator, live ESP32
/// or a fault. The connection chip and the chat both use it.
String connKey(Farm f) => !f.live
    ? (f.booted ? 'connOffline' : 'connConnecting')
    : f.fault.code == 'nodata'
    ? 'connEspOff'
    : !f.fault.ok
    ? 'connFault'
    : f.owner
    ? 'connSimHere'
    : (f.deviceSource == 'esp32' ? 'connEsp' : 'connSim');

/// Everything the app shows, read fresh for each question, so the chat never
/// answers from old data. The same fields as chatSnap() in the web app.
ChatSnap chatSnapOf(Farm f) {
  final t = f.t, c = f.cfg, s = f.lastScan;
  final h = f.hist.length > 13 ? f.hist.sublist(f.hist.length - 13) : f.hist;
  return ChatSnap(
    lang: f.lang,
    now: f.now(),
    soil: f.soil,
    temp: f.temp,
    hum: f.hum,
    ts: f.ts,
    dry: t.dry,
    stop: t.stop,
    fc: t.fc,
    wp: t.wp,
    p: t.p,
    sens: t.sensitive,
    crop: c.cropInfo.name,
    stage: c.stageInfo.name,
    soilLine: c.soilInfo.line,
    loc: c.loc,
    pump: f.pump,
    mode: f.mode,
    runMin: f.runMinutes,
    maxRun: c.maxRunMin,
    faultOk: f.fault.ok,
    faultCode: f.fault.code,
    faultMsg: f.fault.msg,
    conn: connKey(f),
    runs: [for (final r in f.runs) ChatRun(t: r.t, dur: r.dur, mode: r.mode, why: r.why, sm: r.moistureAtStart)],
    alerts: [for (final a in f.alerts) ChatAlert(type: a.type, title: a.title, message: a.message, time: a.time, ack: a.ack)],
    hist: [for (final x in h) (x.moisture, x.pump)],
    scan: s == null
        ? null
        : ChatScan(
            crop: s.crop,
            disease: s.disease,
            adv: kDiseaseKeys[s.label]?.$3 ?? '',
            confidence: s.confidence,
            accepted: s.accepted,
            time: s.time,
          ),
  );
}
