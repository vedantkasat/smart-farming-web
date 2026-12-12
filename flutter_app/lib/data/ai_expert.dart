import 'dart:async';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_core/firebase_core.dart';

import '../i18n.dart';
import '../chat/engine.dart';
import '../chat/farm_snapshot.dart';
import 'farm.dart';
import 'rules.dart';

/// The Gemini model used for "Ask an expert". A stable model that needs no
/// billing on the Gemini Developer API (Firebase AI Logic).
const geminiModel = 'gemini-3.8-flash';

/// One reply in the chat: its text, whether Gemini wrote it, its language,
/// and the topic a follow-up question ("why?", "and now?") refers to.
class ExpertReply {
  final String text, lang;
  final String? topic;
  final bool fromAi;
  const ExpertReply(this.text, {required this.fromAi, this.lang = 'en', this.topic});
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

/// A reply that names a dose or a common active ingredient is not shown.
bool mentionsProductOrDose(String text) => RegExp(
  r'\d+(\.\d+)?\s*((ml|g|gm|grams?|kg|l|litres?|liters?)\b|मिली|ग्राम|लीटर|लिटर|किलो)|'
  r'(\bper|/)\s*(litre|liter|acre|hectare|pump)\b|'
  r'mancozeb|chlorothalonil|carbendazim|metalaxyl|copper oxychloride|imidacloprid|thiamethoxam|'
  r'chlorpyrifos|cypermethrin|propiconazole|hexaconazole|azoxystrobin|tebuconazole|sulphur dust|streptocycline',
  caseSensitive: false,
).hasMatch(text);

/// Small talk and spray or dose questions never go to Gemini.
const _localOnly = {'dose', 'greet', 'thanks'};

/// Answers a question. The app's own engine (chat/engine.dart) works out the
/// answer from the farm data read just now; Gemini, when it is reachable,
/// rewords it and adds general crop care, with the engine's answer as its
/// guide. Any failure, or a Gemini reply that names a product or dose, gets
/// the engine's answer. [prev] is the topic of the last answer.
Future<ExpertReply> askExpert(
  Farm f,
  String question, {
  String? prev,
  List<(bool user, String text)> history = const [],
  ExpertModel? model,
  Duration timeout = const Duration(seconds: 20),
}) async {
  final snap = chatSnapOf(f), local = chatAnswer(snap, question, prev);
  ExpertReply rules() => ExpertReply(local.text, fromAi: false, lang: local.lang, topic: local.topic);
  if (_localOnly.contains(local.intent)) return rules();
  final m = model ?? (Firebase.apps.isNotEmpty ? GeminiExpert() : null);
  if (m == null) return rules();
  try {
    final turns = [...history.skip(history.length > 6 ? history.length - 6 : 0), (true, question)];
    final text = (await m.generate(chatPrompt(snap, question, prev), turns).timeout(timeout)).trim();
    if (text.isEmpty) return rules();
    if (mentionsProductOrDose(text)) {
      return ExpertReply(tr(local.lang, 'ansDose', {'kcc': kccNumber}), fromAi: false, lang: local.lang, topic: local.topic);
    }
    return ExpertReply(text, fromAi: true, lang: local.lang, topic: local.topic);
  } catch (_) {
    return rules();
  }
}
