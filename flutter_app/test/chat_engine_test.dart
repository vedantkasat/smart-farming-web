import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farming/chat/engine.dart';

/// The Android engine must give the web engine's answers, word for word: both
/// are checked against i18n/chat_golden.json (node i18n/test_chat.js for the web).
void main() {
  final cases = jsonDecode(File('../i18n/chat_cases.json').readAsStringSync()) as Map<String, dynamic>;
  final golden = jsonDecode(File('../i18n/chat_golden.json').readAsStringSync()) as Map<String, dynamic>;
  final snaps = {for (final e in (cases['snaps'] as Map<String, dynamic>).entries) e.key: ChatSnap.fromJson(e.value)};

  test('every farmer question gets the same answer as the web app', () {
    final want = golden['answers'] as List;
    final qs = cases['cases'] as List;
    expect(qs, hasLength(want.length));
    for (var i = 0; i < qs.length; i++) {
      final c = qs[i], w = want[i];
      final r = chatAnswer(snaps[c['snap']]!, c['q'], c['prev']);
      final where = '[${c['snap']}] ${c['q']}';
      expect(r.intent, w['intent'], reason: where);
      expect(r.topic, w['topic'], reason: where);
      expect(r.lang, w['lang'], reason: where);
      expect(r.text, w['text'], reason: where);
    }
  });

  test('the Gemini prompt is the same as the web app', () {
    for (final w in golden['prompts'] as List) {
      expect(chatPrompt(snaps[w['snap']]!, w['q'], w['prev']), w['text'], reason: w['snap']);
    }
  });

  test('numbers are shown as the web app shows them', () {
    expect(chatFmt(22.44), '22.4');
    expect(chatFmt(22.45), '22.5');
    expect(chatFmt(25.0), '25');
    expect(chatFmt(19.96), '20');
  });
}
