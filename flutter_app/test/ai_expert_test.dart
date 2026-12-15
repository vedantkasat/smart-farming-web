import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farming/chat/engine.dart';
import 'package:smart_farming/chat/farm_snapshot.dart';
import 'package:smart_farming/data/ai_expert.dart';
import 'package:smart_farming/data/farm.dart';
import 'package:smart_farming/data/models.dart';

/// Stands in for Gemini: records what it was sent and replies with [reply].
class FakeModel implements ExpertModel {
  FakeModel(this.reply);
  final FutureOr<String> Function() reply;
  String? system;
  List<(bool, String)>? turns;
  int calls = 0;
  @override
  Future<String> generate(String system, List<(bool, String)> turns) async {
    calls++;
    this.system = system;
    this.turns = turns;
    return reply();
  }
}

void main() {
  late Farm f;
  setUp(() => f = Farm());

  test('Gemini answers ordinary questions and gets the live farm data', () async {
    f.lang = 'mr';
    f.lastScan = LeafScan(
      crop: 'cropTomato',
      disease: 'disEarlyBlight',
      label: 'Tomato___Early_blight',
      confidence: .93,
      accepted: true,
      time: 0,
    );
    final m = FakeModel(() => 'माती ओलसर आहे.');
    final r = await askExpert(f, 'माझ्या शेतातील माती कशी आहे?', model: m);
    expect(r.fromAi, isTrue);
    expect(r.text, 'माती ओलसर आहे.');
    expect(r.lang, 'mr');
    expect(m.system, contains('Reply in Marathi'));
    expect(m.system, contains('Dry limit ${f.t.dry}%'));
    expect(m.system, contains('Tomato, Early blight, 93% confidence'));
    expect(m.system, contains('- Field: Tomato, '));
    expect(m.system, contains("The app's own answer to this question"));
    expect(m.system, isNot(matches(RegExp(r'\b(crop|dis|soil|stage|adv)[A-Z]'))), reason: 'no translation keys');
    expect(m.system, contains('Never name a pesticide'));
  });

  test('spray and dose questions never reach Gemini, in any language', () async {
    for (final q in ['How much fungicide should I spray?', 'कौन सी दवा डालूं?', 'फवारणी कधी करू?', 'what dose of copper']) {
      final m = FakeModel(() => 'should not be used');
      final r = await askExpert(f, q, model: m);
      expect(m.calls, 0, reason: q);
      expect(r.fromAi, isFalse);
      expect(r.text, contains('1800-180-1551'), reason: q); // the Kisan Call Centre, in the question's language
    }
  });

  test('a Gemini reply that names a product or a dose is replaced', () async {
    for (final bad in [
      'Spray mancozeb on the leaves.',
      'Mix 2 g in each litre of water.',
      'Use 25 ml per pump.',
      'Add 10 मिली to the tank.',
    ]) {
      final r = await askExpert(f, 'what should I do about early blight', model: FakeModel(() => bad));
      expect(r.fromAi, isFalse, reason: bad);
      expect(r.text, contains('Kisan Call Centre'), reason: bad);
    }
  });

  test('ordinary numbers in a reply are fine', () async {
    final r = await askExpert(f, 'when does the pump start', model: FakeModel(() => 'At 19.8% moisture; it runs at most 30 min.'));
    expect(r.fromAi, isTrue);
  });

  test('falls back to the app rules when Gemini fails, times out or says nothing', () async {
    final rules = chatAnswer(chatSnapOf(f), 'what is the dry limit', null).text;
    for (final m in [
      FakeModel(() => throw Exception('Firebase AI Logic is not enabled')),
      FakeModel(() => Completer<String>().future),
      FakeModel(() => '  '),
    ]) {
      final r = await askExpert(f, 'what is the dry limit', model: m, timeout: const Duration(milliseconds: 50));
      expect(r.fromAi, isFalse);
      expect(r.text, rules);
    }
  });

  test('without Firebase the app rules answer', () async {
    final r = await askExpert(f, 'what is the dry limit');
    expect(r.fromAi, isFalse);
    expect(r.text, contains('= 19.8%'));
  });

  test('only the last six turns go to Gemini', () async {
    final m = FakeModel(() => 'ok');
    final history = [for (var i = 0; i < 10; i++) (i.isEven, 'turn $i')];
    await askExpert(f, 'and now?', history: history, model: m);
    expect(m.turns, hasLength(7));
    expect(m.turns!.first.$2, 'turn 4');
    expect(m.turns!.last, (true, 'and now?'));
  });

  test('greetings and thanks never reach Gemini', () async {
    for (final q in ['hi', 'thanks', 'नमस्ते', 'धन्यवाद']) {
      final m = FakeModel(() => 'should not be used');
      await askExpert(f, q, model: m);
      expect(m.calls, 0, reason: q);
    }
  });

  test('a follow-up question uses the last topic', () async {
    final first = await askExpert(f, 'Should I irrigate?');
    expect(first.topic, 'irrigate');
    final why = await askExpert(f, 'why?', prev: first.topic);
    expect(why.text, contains('= 19.8%'));
  });

  test('the chat reads the farm as it is at the moment of the question', () async {
    f.soil = 18.0;
    final dry = await askExpert(f, 'Should I irrigate?');
    expect(dry.text, startsWith('Yes'));
    f.soil = 26.0;
    final wet = await askExpert(f, 'Should I irrigate?');
    expect(wet.text, startsWith('No.'));
  });
}
