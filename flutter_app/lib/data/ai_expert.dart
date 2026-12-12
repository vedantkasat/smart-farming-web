import 'dart:async';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_core/firebase_core.dart';

import '../i18n.dart';
import 'expert.dart';
import 'farm.dart';
import 'rules.dart';

/// The Gemini model used for "Ask an expert". A stable model that needs no
/// billing on the Gemini Developer API (Firebase AI Logic).
const geminiModel = 'gemini-3.8-flash';

/// One reply in the chat, and whether Gemini wrote it.
class ExpertReply {
  final String text;
  final bool fromAi;
  const ExpertReply(this.text, {required this.fromAi});
}

/// Anything that can turn a prompt into an answer. Gemini in the app, a fake in tests.
abstract interface class ExpertModel {
  Future<String> generate(String system, List<(bool user, String text)> turns);
}

/// Gemini through Firebase AI Logic. Needs Firebase AI Logic switched on in
/// the Firebase project (Gemini Developer API); until then every call fails
/// and the app answers from its own rules.
class GeminiExpert implements ExpertModel {
  @override
  Future<String> generate(String system, List<(bool user, String text)> turns) async {
    final model = FirebaseAI.googleAI(app: Firebase.app()).generativeModel(
      model: geminiModel,
      systemInstruction: Content.system(system),
      generationConfig: GenerationConfig(
        temperature: 0.3,
        maxOutputTokens: 1024,
        thinkingConfig: ThinkingConfig.withThinkingLevel(ThinkingLevel.low),
      ),
    );
    final res = await model.generateContent([
      for (final (user, text) in turns) user ? Content.text(text) : Content.model([TextPart(text)]),
    ]);
    return res.text ?? '';
  }
}

const _langName = {'en': 'English', 'hi': 'Hindi', 'mr': 'Marathi'};

/// What Gemini is told: the rules it must keep, and the farm as the app sees it
/// now. The farm data is in English whatever the app's language; Gemini is
/// told which language to answer in.
String systemPrompt(Farm f) {
  final t = f.t, c = f.cfg, s = f.lastScan;
  String en(String key) => tr('en', key);
  final scan = s == null
      ? 'No leaf check yet.'
      : s.accepted
      ? 'Last leaf check: ${en(s.crop)}, ${en(s.disease)}, ${(s.confidence * 100).toStringAsFixed(0)}% confidence.'
      : 'Last leaf check was below the 70% confidence limit, so no result was given.';
  return '''
You are the "Ask an expert" helper in a smart irrigation app for a small farm in India (final-year project, AISSMS IOIT Pune).
Reply in ${_langName[f.lang] ?? 'English'}, in plain words a farmer understands, in at most 80 words.

Rules you must keep:
- Never name a pesticide, fungicide, insecticide, herbicide, fertiliser product or active ingredient, and never give a dose, quantity or mixing rate. For those, tell the farmer to call the Kisan Call Centre on $kccNumber or ask their KVK.
- Use the farm data below for anything about this field. Do not invent readings. If the data does not answer the question, say so.
- General crop care (spacing, airflow, removing infected leaves, crop rotation, irrigation timing) is fine.
- The pump rule: in Auto the pump starts when soil moisture reaches the dry limit and stops at field capacity; a sensor fault switches it off and blocks Auto; a run stops after the maximum run time.
- If a disease result is shown, say it is a model result to confirm with the KVK before any treatment.

Farm data now:
- Crop ${en(c.cropInfo.name)}, stage ${en(c.stageInfo.name)}${t.sensitive ? ' (water-sensitive stage)' : ''}, ${en(c.soilInfo.name)} soil${c.loc.isNotEmpty ? ', location ${c.loc}' : ''}.
- Soil moisture ${fmtNum(f.soil)}%. Dry limit ${fmtNum(t.dry)}% = FC ${fmtNum(t.fc)} - p ${fmtNum(t.p)} x (FC ${fmtNum(t.fc)} - WP ${fmtNum(t.wp)}). Pump stops at ${fmtNum(t.stop)}%.
- Pump ${f.pump ? 'ON for ${f.runMinutes} min' : 'OFF'}, mode ${f.mode == 'auto' ? 'Auto' : 'Manual'}, maximum run ${c.maxRunMin} min.
- Sensors: ${f.fault.ok ? 'normal' : 'FAULT: ${f.fault.msg}'}. Temperature ${fmtNum(f.temp)} °C, humidity ${fmtNum(f.hum)}%.
- $scan
''';
}

/// A reply that names a dose or a common active ingredient is not shown.
bool mentionsProductOrDose(String text) => RegExp(
  r'\d+(\.\d+)?\s*((ml|g|gm|grams?|kg|l|litres?|liters?)\b|मिली|ग्राम|लीटर|लिटर|किलो)|'
  r'(\bper|/)\s*(litre|liter|acre|hectare|pump)\b|'
  r'mancozeb|chlorothalonil|carbendazim|metalaxyl|copper oxychloride|imidacloprid|thiamethoxam|'
  r'chlorpyrifos|cypermethrin|propiconazole|hexaconazole|azoxystrobin|tebuconazole|sulphur dust|streptocycline',
  caseSensitive: false,
).hasMatch(text);

/// Answers a question: Gemini when it is reachable, the app's own rules otherwise.
/// Spray and dose questions, and any Gemini reply that names a product or dose,
/// get the Kisan Call Centre answer instead.
Future<ExpertReply> askExpert(
  Farm f,
  String question, {
  List<(bool user, String text)> history = const [],
  ExpertModel? model,
  Duration timeout = const Duration(seconds: 20),
}) async {
  if (asksForProducts(question)) return ExpertReply(answer(f, question), fromAi: false);
  final m = model ?? (Firebase.apps.isNotEmpty ? GeminiExpert() : null);
  if (m == null) return ExpertReply(answer(f, question), fromAi: false);
  try {
    final turns = [...history.skip(history.length > 6 ? history.length - 6 : 0), (true, question)];
    final text = (await m.generate(systemPrompt(f), turns).timeout(timeout)).trim();
    if (text.isEmpty) return ExpertReply(answer(f, question), fromAi: false);
    if (mentionsProductOrDose(text)) return ExpertReply(answer(f, 'dose'), fromAi: false);
    return ExpertReply(text, fromAi: true);
  } catch (_) {
    return ExpertReply(answer(f, question), fromAi: false);
  }
}
