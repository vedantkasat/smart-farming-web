/// English, Hindi and Marathi. The strings live in i18n/strings.json at the
/// repo root; i18n/build.py writes them into i18n_strings.dart for this app
/// and into js/strings.js for the web app, so both say the same thing.
library;

import 'i18n_strings.dart';

const languages = {'en': 'English', 'hi': 'हिन्दी', 'mr': 'मराठी'};

/// The text for [key] in [lang], with each {name} replaced from [vars].
/// Falls back to English, then to [key] itself, so a raw label (say, a class
/// added by retraining) shows as it is.
String tr(String lang, String key, [Map<String, Object?> vars = const {}]) {
  final e = kStrings[key];
  var s = e?[lang] ?? e?['en'] ?? key;
  if (vars.isNotEmpty) {
    s = s.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) => vars.containsKey(m[1]) ? '${vars[m[1]]}' : m[0]!);
  }
  return s;
}

// Firebase keeps alerts, pump runs and fault messages in English (report
// Table 7.1), so the ESP32, the web app and this app all read the same record.
// These turn that English back into the chosen language when it is shown.

/// A stored word or phrase: mode, reason a pump stopped, crop or disease name.
String trWord(String lang, String w) => kFromEnglish['word']![w] != null ? tr(lang, kFromEnglish['word']![w]!) : w;

/// A stored alert title.
String trTitle(String lang, String x) => kFromEnglish['title']![x] != null ? tr(lang, kFromEnglish['title']![x]!) : x;

/// A stored alert or fault message. Text it does not know is shown as it is.
String trMsg(String lang, String m) {
  if (m.isEmpty) return m;
  final f = kFromEnglish['fault']![m];
  if (f != null) return tr(lang, f);
  String why(String? w) => w == null || w.isEmpty ? '' : ', ${trWord(lang, w)}';
  RegExpMatch? r;
  if ((r = RegExp(r'^(Auto|Manual), moisture (-?[\d.]+)%(?:, (.+))?$').firstMatch(m)) != null) {
    return tr(lang, 'msgPumpOn', {'mode': trWord(lang, r![1]!), 'v': r[2]}) + why(r[3]);
  }
  if ((r = RegExp(r'^Moisture (-?[\d.]+)% reached the dry limit of (-?[\d.]+)%\.$').firstMatch(m)) != null) {
    return tr(lang, 'msgDry', {'v': r![1], 'd': r[2]});
  }
  if ((r = RegExp(r'^Moisture (-?[\d.]+)%(?:, (.+))?$').firstMatch(m)) != null) {
    return tr(lang, 'msgPumpOff', {'v': r![1]}) + why(r[2]);
  }
  if ((r = RegExp(r'^Pump stopped after (\d+) min\.$').firstMatch(m)) != null) {
    return tr(lang, 'msgMaxRun', {'n': r![1]});
  }
  if ((r = RegExp(r'^Reading out of range \((-?[\d.]+)%\), rejected$').firstMatch(m)) != null) {
    return tr(lang, 'faultRange', {'v': r![1]});
  }
  if ((r = RegExp(r'^(.+): (.+), (\d+)% confidence$').firstMatch(m)) != null) {
    return tr(lang, 'msgDisease', {'crop': trWord(lang, r![1]!), 'name': trWord(lang, r[2]!), 'p': r[3]});
  }
  return m;
}

/// 12-hour clock in every language, the same as the web app:
/// "2:05 pm", Hindi "दोपहर 2:05", Marathi "दुपारी 2:05".
String fmtTime(int? t, String lang) {
  if (t == null || t == 0) return '--:--';
  final d = DateTime.fromMillisecondsSinceEpoch(t);
  final h = d.hour, m = d.minute.toString().padLeft(2, '0'), h12 = h % 12 == 0 ? 12 : h % 12;
  if (lang == 'en') return '$h12:$m ${h < 12 ? 'am' : 'pm'}';
  final part = h >= 4 && h < 12
      ? 'dpMorning'
      : h >= 12 && h < 16
      ? 'dpAfternoon'
      : h >= 16 && h < 20
      ? 'dpEvening'
      : 'dpNight';
  return '${tr(lang, part)} $h12:$m';
}
