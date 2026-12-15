/// Ask an expert: the offline answer engine and the Gemini prompt.
///
/// The same engine as js/chat.js in the web app, line for line, so both apps
/// give the same answer to the same question. test/chat_engine_test.dart and
/// `node i18n/test_chat.js` both check the answers in i18n/chat_golden.json.
/// The question patterns and language words come from i18n/chat.json.
library;

import '../i18n.dart';
import '../i18n_strings.dart';
import '../data/rules.dart' show kccNumber;

/// One pump run, as Firebase keeps it (pump/runs). [mode] is 'Auto' or 'Manual';
/// [why] is the English reason it stopped; [sm] is the moisture when it started.
class ChatRun {
  final int t;
  final num dur;
  final String mode, why;
  final double? sm;
  const ChatRun({required this.t, required this.dur, required this.mode, required this.why, this.sm});
}

/// One alert, as Firebase keeps it (alerts), in English.
class ChatAlert {
  final String type, title, message;
  final int time;
  final bool ack;
  const ChatAlert({required this.type, required this.title, required this.message, required this.time, required this.ack});
}

/// The last leaf check. [crop], [disease] and [adv] are string keys.
class ChatScan {
  final String crop, disease, adv;
  final double confidence;
  final bool accepted;
  final int time;
  const ChatScan({
    required this.crop,
    required this.disease,
    required this.adv,
    required this.confidence,
    required this.accepted,
    required this.time,
  });
}

/// Everything the app shows, read at the moment of the question. Times are ms.
/// [crop], [stage], [soilLine] and [conn] are string keys. [fault] messages,
/// [runs] (newest first) and [alerts] (newest first) are the English records.
/// [hist] is the last 13 history points (moisture, pump), oldest first, 5 min apart.
class ChatSnap {
  final String lang, crop, stage, soilLine, loc, mode, conn;
  final int now, ts, runMin, maxRun;
  final double soil, temp, hum, dry, stop, fc, wp, p;
  final bool sens, pump, faultOk;
  final String? faultCode;
  final String faultMsg;
  final List<ChatRun> runs;
  final List<ChatAlert> alerts;
  final List<(double, bool)> hist;
  final ChatScan? scan;
  const ChatSnap({
    required this.lang,
    required this.now,
    required this.soil,
    required this.temp,
    required this.hum,
    required this.ts,
    required this.dry,
    required this.stop,
    required this.fc,
    required this.wp,
    required this.p,
    required this.sens,
    required this.crop,
    required this.stage,
    required this.soilLine,
    required this.loc,
    required this.pump,
    required this.mode,
    required this.runMin,
    required this.maxRun,
    required this.faultOk,
    required this.faultCode,
    required this.faultMsg,
    required this.conn,
    required this.runs,
    required this.alerts,
    required this.hist,
    required this.scan,
  });

  /// From the JSON in i18n/chat_cases.json (the web app's snapshot shape).
  factory ChatSnap.fromJson(Map<String, dynamic> j) {
    double d(Object? v) => (v as num).toDouble();
    final f = j['fault'] as Map<String, dynamic>, sc = j['scan'] as Map<String, dynamic>?;
    return ChatSnap(
      lang: j['lang'],
      now: j['now'],
      soil: d(j['soil']),
      temp: d(j['temp']),
      hum: d(j['hum']),
      ts: j['ts'],
      dry: d(j['dry']),
      stop: d(j['stop']),
      fc: d(j['fc']),
      wp: d(j['wp']),
      p: d(j['p']),
      sens: j['sens'],
      crop: j['crop'],
      stage: j['stage'],
      soilLine: j['soilLine'],
      loc: j['loc'],
      pump: j['pump'],
      mode: j['mode'],
      runMin: j['runMin'],
      maxRun: j['maxRun'],
      faultOk: f['ok'],
      faultCode: f['code'],
      faultMsg: f['msg'],
      conn: j['conn'],
      runs: [
        for (final r in j['runs'] as List)
          ChatRun(t: r['t'], dur: r['dur'], mode: r['mode'], why: r['why'], sm: r['sm'] == null ? null : d(r['sm'])),
      ],
      alerts: [
        for (final a in j['alerts'] as List)
          ChatAlert(type: a['type'], title: a['title'], message: a['message'], time: a['time'], ack: a['ack']),
      ],
      hist: [for (final h in j['hist'] as List) (d(h['m']), h['p'] as bool)],
      scan: sc == null
          ? null
          : ChatScan(
              crop: sc['crop'],
              disease: sc['disease'],
              adv: sc['adv'],
              confidence: d(sc['confidence']),
              accepted: sc['accepted'],
              time: sc['time'],
            ),
    );
  }
}

/// The answer to one question. [topic] is what a follow-up ("why?", "and now?") refers to.
class ChatAnswer {
  final String intent, lang, text;
  final String? topic;
  const ChatAnswer({required this.intent, required this.topic, required this.lang, required this.text});
}

const _topics = [
  'fault',
  'pumpLog',
  'irrigate',
  'pump',
  'alerts',
  'weather',
  'dryLimit',
  'moisture',
  'disease',
  'crop',
  'device',
  'status',
];
const chatStaleMs = 15 * 60000;

/// Why a pump run stopped, as Firebase keeps it -> the sentence that says so.
const _stop = {
  'field capacity reached': 'cStopFc',
  'maximum run time': 'cStopMax',
  'sensor fault': 'cStopFault',
  'returned to Auto': 'cStopAuto',
};

/// JavaScript's Math.round, so both apps round halves the same way.
int _round(num v) => (v + 0.5).floor();

/// A number as the web app shows it: one decimal at most, no trailing ".0".
String chatFmt(num v) {
  final r = _round(v * 10) / 10;
  return r == r.roundToDouble() ? r.toInt().toString() : r.toString();
}

final _intents = [for (final (name, re) in kChatIntents) (name, RegExp(re))];

/// Which question is it? The first pattern that matches, or null.
String? chatIntent(String q) {
  final s = q.toLowerCase().trim();
  for (final (name, re) in _intents) {
    if (re.hasMatch(s)) return name;
  }
  return null;
}

final _deva = RegExp('[ऀ-ॿ]'), _split = RegExp(r'[\s?.!,।]+');

int _hits(List<String> w, List<String> list) =>
    w.where((x) => list.any((m) => m.startsWith('-') ? x.length > m.length && x.endsWith(m.substring(1)) : x == m)).length;

/// Reply language. A question in Devanagari: Hindi or Marathi by its words.
/// Hindi or Marathi in Latin letters: that language, if its words say which.
/// Otherwise the app's language.
String chatLang(String q, String appLang) {
  final m = kChatMarkers, w = q.toLowerCase().split(_split).where((x) => x.isNotEmpty).toList();
  final deva = _deva.hasMatch(q);
  final mr = _hits(w, (deva ? m['mr'] : m['mrLatin']) ?? const []), hi = _hits(w, (deva ? m['hi'] : m['hiLatin']) ?? const []);
  if (mr > hi) return 'mr';
  if (hi > mr) return 'hi';
  return deva && appLang == 'en' ? 'hi' : appLang;
}

String chatAgo(String lang, int t, int now) {
  final m = _round((now - t) / 60000);
  return m < 1
      ? tr(lang, 'cAgoNow')
      : m < 60
      ? tr(lang, 'cAgoMin', {'n': m})
      : m < 1440
      ? tr(lang, 'cAgoH', {'n': _round(m / 60)})
      : tr(lang, 'cAgoD');
}

/// Moisture change over the history window, or null with under 3 points.
({double d, int m, bool pumped})? chatTrend(ChatSnap s) {
  final h = s.hist.length > 13 ? s.hist.sublist(s.hist.length - 13) : s.hist;
  if (h.length < 3) return null;
  return (d: _round((h.last.$1 - h.first.$1) * 10) / 10, m: (h.length - 1) * 5, pumped: s.pump || h.any((x) => x.$2));
}

/// When the soil reaches the dry limit at the recent rate, as a sentence, or ''.
String chatEta(ChatSnap s, String lang) {
  final t = chatTrend(s);
  if (t == null || t.pumped || t.d > -0.3 || !s.faultOk || s.soil <= s.dry) return '';
  final min = (s.soil - s.dry) / (-t.d / t.m);
  if (min < 60) return tr(lang, 'cEtaMin', {'n': _max(5, _round(min / 5) * 5)});
  if (min <= 48 * 60) return tr(lang, 'cEtaH', {'n': _round(min / 60)});
  return '';
}

int _max(int a, int b) => a > b ? a : b;

String _resolve(String? intent, String? prev, ChatSnap s) {
  if (intent == 'more') return prev ?? 'status';
  if (intent == 'why') {
    return prev == 'pump' || prev == 'pumpLog'
        ? 'pump'
        : prev == 'fault'
        ? 'fault'
        : prev == 'disease'
        ? 'whyScan'
        : prev == 'irrigate' || prev == 'moisture' || prev == 'dryLimit'
        ? 'dryLimit'
        : 'default';
  }
  // "what should I do?": about the topic just discussed; with none, the most pressing thing
  if (intent == 'todo') {
    final x = s.scan, sick = x != null && x.accepted && x.disease != 'disHealthy';
    if (prev == 'disease') return 'todoDisease';
    if (!s.faultOk) return 'fault';
    if (const ['irrigate', 'moisture', 'dryLimit', 'pump', 'pumpLog'].contains(prev)) return 'irrigate';
    if (sick) return 'todoDisease';
    return 'status';
  }
  return intent ?? 'default';
}

/// The answer to one question, from the farm data alone. [force] sets the
/// reply language (the Gemini prompt asks for the English answer).
ChatAnswer chatAnswer(ChatSnap s, String q, String? prev, {String? force}) {
  final L = force ?? chatLang(q, s.lang);
  String T(String k, [Map<String, Object?> v = const {}]) => tr(L, k, v);
  final n = chatFmt;
  String ago(int t) => chatAgo(L, t, s.now);
  final intent = _resolve(chatIntent(q), prev, s);
  String fmsg() => trMsg(L, s.faultMsg);
  final stale = s.ts != 0 && s.now - s.ts > chatStaleMs;
  String soilLine() => T(
    s.soil <= s.dry
        ? 'cSoilDry'
        : s.soil >= s.fc
        ? 'cSoilWet'
        : 'cSoilOk',
    {'soil': n(s.soil), 'dry': n(s.dry), 'fc': n(s.fc)},
  );
  String stage() {
    final x = T(s.stage);
    return L == 'en' ? x.toLowerCase() : x;
  }

  final auto = s.mode == 'auto';
  final out = <String>[];
  void eta() {
    final e = chatEta(s, L);
    if (e.isNotEmpty) out.add(e);
  }

  switch (intent) {
    case 'dose':
      out.add(T('ansDose', {'kcc': kccNumber}));
    case 'greet':
      out.add(T('cHello'));
    case 'thanks':
      out.add(T('cThanks'));
    case 'help' || 'default':
      out.add(T('cDefault', {'kcc': kccNumber}));
    case 'forecast':
      out.addAll([
        T('cNoForecast'),
        T('cWeather', {'t': n(s.temp), 'h': n(s.hum)}),
      ]);
    case 'weather':
      out.add(T('cWeather', {'t': n(s.temp), 'h': n(s.hum)}));
      if (s.temp >= 35) out.add(T('cHot'));
      if (s.hum >= 80) out.add(T('cHumid'));
      if (RegExp('rain|forecast|kal|tomorrow|कल|उद्या|पाऊस|बारिश').hasMatch(q.toLowerCase())) out.add(T('cNoForecast'));
    case 'irrigate':
      if (!s.faultOk) {
        out.add(T('cIrrFault', {'msg': fmsg()}));
      } else if (stale) {
        out.add(T('cIrrStale', {'ago': ago(s.ts)}));
      } else if (s.pump) {
        out.add(T(auto ? 'cIrrRunAuto' : 'cIrrRunManual', {'n': s.runMin, 'soil': n(s.soil), 'stop': n(s.stop), 'max': s.maxRun}));
      } else if (s.soil <= s.dry) {
        out.add(T(auto ? 'cIrrYesAuto' : 'cIrrYesManual', {'soil': n(s.soil), 'dry': n(s.dry)}));
        if (!auto && s.temp >= 35) out.add(T('cHotTip', {'t': n(s.temp)}));
      } else if (s.soil >= s.fc) {
        out.add(T('cIrrWet', {'soil': n(s.soil), 'fc': n(s.fc)}));
      } else {
        out.add(
          s.soil - s.dry <= 3
              ? T('cIrrSoon', {'soil': n(s.soil), 'dry': n(s.dry)})
              : T('cIrrNo', {'soil': n(s.soil), 'dry': n(s.dry), 'crop': T(s.crop), 'stage': stage()}),
        );
        eta();
        out.add(auto ? T('cAutoNext', {'dry': n(s.dry)}) : T('cManualNext'));
      }
    case 'moisture':
      if (!s.faultOk) {
        out.addAll([
          T('cSoilLast', {'soil': n(s.soil)}),
          T('cFaultNote', {'msg': fmsg()}),
        ]);
        break;
      }
      out.add(soilLine());
      final t = chatTrend(s);
      if (t != null) {
        out.add(t.d.abs() < 0.3 ? T('cTrendFlat', {'m': t.m}) : T(t.d < 0 ? 'cTrendDown' : 'cTrendUp', {'d': n(t.d.abs()), 'm': t.m}));
      }
      eta();
      if (stale) out.add(T('cStale', {'ago': ago(s.ts)}));
    case 'dryLimit':
      out.add(
        T('ansDry', {
          'soil': n(s.soil),
          'crop': T(s.crop),
          'stage': stage(),
          'soilType': T(s.soilLine),
          'p': n(s.p),
          'fc': n(s.fc),
          'wp': n(s.wp),
          'dry': n(s.dry),
        }),
      );
      if (s.sens) out.add(T('cSensitive'));
      out.add(auto ? T('cAutoNext', {'dry': n(s.dry)}) : T('cManualNext'));
    case 'pump':
      if (s.pump) {
        out.add(
          T(auto ? 'cPumpOnAuto' : 'cPumpOnManual', {
            'dry': n(s.dry),
            'n': s.runMin,
            'soil': n(s.soil),
            'stop': n(s.stop),
            'max': s.maxRun,
          }),
        );
      } else {
        final r = s.runs.isEmpty ? null : s.runs.first;
        if (r == null) {
          out.add(T('cPumpOffNone'));
        } else {
          out.add(T('cPumpOffLast', {'ago': ago(r.t), 'dur': n(r.dur)}));
          if (r.mode == 'Auto' && r.sm != null) {
            // The ESP32 starts early when the soil is drying fast, so the run began above the dry limit.
            out.add(T(r.sm! > s.dry + 0.05 ? 'cRunStartEarly' : 'cRunStartAuto', {'sm': n(r.sm!)}));
          } else if (r.mode == 'Manual') {
            out.add(T('cRunStartManual'));
          }
          final stop = _stop[r.why] ?? (r.why.isEmpty ? 'cStopHand' : null);
          if (stop != null) out.add(T(stop));
        }
        if (!s.faultOk) {
          out.add(T('cPumpBlocked', {'msg': fmsg()}));
        } else if (auto) {
          out.add(T('cPumpAutoNext', {'dry': n(s.dry), 'soil': n(s.soil)}));
        } else {
          out.add(T('cManualNext'));
        }
      }
    case 'pumpLog':
      final day = s.runs.where((r) => s.now - r.t <= 86400000).toList();
      final tot = day.fold<num>(0, (a, r) => a + r.dur);
      out.add(
        day.isEmpty
            ? T('cRunsNone')
            : day.length == 1
            ? T('cRunsOne', {'ago': ago(day.first.t), 'm': n(tot)})
            : T('cRuns', {'n': day.length, 'm': n(tot), 'ago': ago(day.first.t), 'dur': n(day.first.dur)}),
      );
      if (s.pump) out.add(T('cRunsNow', {'n': s.runMin}));
    case 'fault':
      out.add(
        s.faultOk
            ? T('cFaultOk')
            : T(
                s.faultCode == 'range'
                    ? 'cFaultRange'
                    : s.faultCode == 'stuck'
                    ? 'cFaultStuck'
                    : 'cFaultNodata',
                {'msg': fmsg()},
              ),
      );
    case 'alerts':
      final a = s.alerts, un = a.where((x) => !x.ack).toList();
      if (a.isEmpty) {
        out.add(T('cAlertsNone'));
      } else {
        final x = un.isNotEmpty ? un.first : a.first;
        final v = {'ago': ago(x.time), 'title': trTitle(L, x.title), 'msg': trMsg(L, x.message)};
        out.add(un.isNotEmpty ? T('cAlertsUnread', {'n': un.length, ...v}) : T('cAlertsRead', v));
      }
    case 'disease' || 'todoDisease' || 'whyScan':
      final x = s.scan;
      if (x == null) {
        out.add(T('cScanNone'));
        break;
      }
      if (!x.accepted) {
        out.add(T('ansScanLow'));
        break;
      }
      final p = _round(x.confidence * 100);
      if (intent == 'whyScan') {
        out.add(T('cWhyScan', {'p': p}));
        break;
      }
      if (x.disease == 'disHealthy') {
        out.add(T('cScanHealthy', {'ago': ago(x.time), 'crop': T(x.crop), 'p': p}));
        break;
      }
      if (intent == 'disease') {
        out.add(T('cScanFound', {'ago': ago(x.time), 'disease': T(x.disease), 'crop': T(x.crop), 'p': p}));
      }
      if (x.adv.isNotEmpty) out.add(T(x.adv));
      out.add(T('cScanConfirm'));
      if (intent == 'todoDisease') out.add(T('cScanKcc', {'kcc': kccNumber}));
    case 'crop':
      out.add(
        T('cCrop', {'crop': T(s.crop), 'stage': stage(), 'soilType': T(s.soilLine), 'dry': n(s.dry), 'stop': n(s.stop), 'max': s.maxRun}),
      );
      if (s.sens) out.add(T('cSensitive'));
    case 'device':
      out.add(T('cDevice', {'conn': T(s.conn), 'ago': ago(s.ts)}));
      if (s.conn != 'connOffline' && (stale || s.conn == 'connEspOff')) out.add(T('cDeviceOld'));
      if (s.conn == 'connOffline') {
        out.add(T('cDemo'));
      } else if (s.conn == 'connSim' || s.conn == 'connSimHere') {
        out.add(T('cSimNote'));
      }
    default: // status
      if (!s.faultOk) {
        out.addAll([
          T('cSensorsBad', {'msg': fmsg()}),
          T('cSoilLast', {'soil': n(s.soil)}),
        ]);
      } else {
        out.add(soilLine());
      }
      final mode = T(auto ? 'modeAuto' : 'modeManual');
      out.add(s.pump ? T('cPumpOnShort', {'n': s.runMin, 'mode': mode}) : T('cPumpOffShort', {'mode': mode}));
      if (s.faultOk) out.add(T('cSensorsOk'));
      final un = s.alerts.where((x) => !x.ack).length;
      out.add(un > 0 ? T('cAlertsShort', {'n': un}) : T('cAlertsNoneShort'));
      if (stale) out.add(T('cStale', {'ago': ago(s.ts)}));
      if (s.conn == 'connOffline') out.add(T('cDemo'));
  }
  final topical = _topics.contains(intent)
      ? intent
      : intent == 'todoDisease' || intent == 'whyScan'
      ? 'disease'
      : null;
  return ChatAnswer(intent: intent, topic: topical ?? prev, lang: L, text: out.join(' '));
}

const _langName = {'en': 'English', 'hi': 'Hindi', 'mr': 'Marathi'};

/// What Gemini is told: the rules, how the app decides, the farm now (in
/// English) and the engine's own answer as a guide.
String chatPrompt(ChatSnap s, String q, String? prev) {
  String en(String k) => tr('en', k);
  final n = chatFmt;
  String ago(int t) => chatAgo('en', t, s.now);
  final L = chatLang(q, s.lang);
  final t = chatTrend(s), eta = chatEta(s, 'en'), runs = s.runs.take(3), al = s.alerts.take(5);
  final un = s.alerts.where((a) => !a.ack).length, x = s.scan;
  final state = s.soil <= s.dry
      ? 'at or below the dry limit'
      : s.soil >= s.fc
      ? 'at field capacity or wetter'
      : 'between the dry limit and field capacity';
  final lines = [
    '- Field: ${en(s.crop)}, ${en(s.stage)} stage${s.sens ? ' (water-sensitive)' : ''}, ${en(s.soilLine)}${s.loc.isNotEmpty ? ', location ${s.loc}' : ''}.',
    '- Soil moisture ${n(s.soil)}%, read ${s.ts != 0 ? ago(s.ts) : 'at an unknown time'}${s.ts != 0 && s.now - s.ts > chatStaleMs ? ' (old: the device may be offline)' : ''}. It is $state.',
    t != null
        ? '- Moisture trend: ${t.d.abs() < 0.3 ? 'about the same' : '${t.d < 0 ? 'fell ' : 'rose '}${n(t.d.abs())} points'} over the last ${t.m} min${t.pumped ? ' (the pump ran in that time)' : ''}.${eta.isNotEmpty ? ' $eta' : ''}'
        : '- Moisture trend: not enough history yet.',
    '- Dry limit ${n(s.dry)}% = FC ${n(s.fc)} - p ${n(s.p)} x (FC ${n(s.fc)} - WP ${n(s.wp)}). The pump stops at ${n(s.stop)}%. Maximum run ${s.maxRun} min.',
    '- Pump ${s.pump ? 'ON for ${s.runMin} min' : 'OFF'}, ${s.mode == 'auto' ? 'Auto' : 'Manual'} mode.',
    '- Sensors: ${s.faultOk ? 'normal' : 'FAULT: ${s.faultMsg}'}.',
    '- Air: ${n(s.temp)} °C, humidity ${n(s.hum)}%.',
    '- Data source: ${en(s.conn)}.${s.conn == 'connOffline' ? ' These are simulated demo readings, not the real field.' : ''}',
    runs.isNotEmpty
        ? '- Recent pump runs, newest first: ${runs.map((r) => '${ago(r.t)}, ${n(r.dur)} min, ${r.mode}${r.why.isNotEmpty ? ', stopped: ${r.why}' : ''}, moisture at start ${r.sm != null ? '${n(r.sm!)}%' : 'unknown'}').join('; ')}.'
        : '- No pump runs recorded.',
    al.isNotEmpty
        ? '- Alerts ($un unread), newest first: ${al.map((a) => '${ago(a.time)}, ${a.title}: ${a.message}${a.ack ? '' : ' (unread)'}').join('; ')}.'
        : '- No alerts.',
    x == null
        ? '- No leaf check yet.'
        : !x.accepted
        ? '- Last leaf check ${ago(x.time)}: below the 70% confidence limit, so no result was given.'
        : '- Last leaf check ${ago(x.time)}: ${en(x.crop)}, ${en(x.disease)}, ${_round(x.confidence * 100)}% confidence.${x.adv.isNotEmpty ? ' Advice: ${en(x.adv)}' : ''}',
  ];
  return '''You are "Ask an expert" in a smart irrigation app for a small farm in India (final-year project, AISSMS IOIT Pune). You talk to the farmer.
Reply in ${_langName[L] ?? 'English'}. If the farmer writes Hindi or Marathi in Latin letters, reply the same way, in Latin letters.
Answer the question first, in plain words a farmer understands, in at most 3 short sentences (80 words). Use the numbers below. No greeting, no lists, no markdown.

Rules you must keep:
- Never name a pesticide, fungicide, insecticide, herbicide, fertiliser product or active ingredient, and never give a dose, quantity or mixing rate. For those, tell the farmer to call the Kisan Call Centre on $kccNumber (free) or ask their KVK.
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
"${chatAnswer(s, q, prev, force: 'en').text}"''';
}
