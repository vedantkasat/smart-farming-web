import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_farming/data/ai_expert.dart';
import 'package:smart_farming/data/farm.dart';
import 'package:smart_farming/i18n.dart';
import 'package:smart_farming/main.dart';
import 'package:smart_farming/screens/ask.dart';

/// Stands in for Gemini.
class FakeModel implements ExpertModel {
  FakeModel(this.reply);
  final String Function() reply;
  @override
  Future<String> generate(String system, List<(bool, String)> turns) async => reply();
}

/// Records reports instead of writing to Firebase.
class ReportFarm extends Farm {
  ReportFarm(this.ok);
  bool ok;
  final reports = <(String, String, String)>[];
  @override
  Future<bool> reportAnswer({required String question, required String answer, required String model}) async {
    reports.add((question, answer, model));
    return ok;
  }
}

Future<void> _ask(WidgetTester tester, Farm f, String q) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(420, 1400); // a tall phone, so the chat and its buttons are on screen
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(FarmScope(farm: f, child: const SmartFarmingApp()));
  tester.state<ShellState>(find.byType(Shell)).go(4);
  await tester.pump();
  await tester.enterText(find.descendant(of: find.byType(AskScreen), matching: find.byType(TextField)), q);
  await _tap(tester, find.text(tr(f.lang, 'send')));
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await tester.pump();
}

void main() {
  tearDown(() => AskScreen.model = null);

  testWidgets('a Gemini answer can be reported from inside the app', (tester) async {
    AskScreen.model = FakeModel(() => 'Water early in the morning.');
    final f = ReportFarm(true);
    await _ask(tester, f, 'When should I water?');
    expect(find.text('Water early in the morning.'), findsOneWidget);
    await _tap(tester, find.text('Report this answer'));
    expect(f.reports, [('When should I water?', 'Water early in the morning.', geminiModel)]);
    expect(find.text(tr('en', 'reportSent')), findsOneWidget);
    expect(find.text('Reported'), findsOneWidget);
    // Once is enough: the button is now off.
    await _tap(tester, find.text('Reported'));
    expect(f.reports, hasLength(1));
  });

  testWidgets('a report that cannot be sent says so and can be tried again', (tester) async {
    AskScreen.model = FakeModel(() => 'Water early in the morning.');
    final f = ReportFarm(false)..lang = 'hi';
    await _ask(tester, f, 'पानी कब दें?');
    await _tap(tester, find.text(tr('hi', 'reportAnswer')));
    expect(find.text(tr('hi', 'reportFailed')), findsOneWidget);
    expect(find.text(tr('hi', 'reportAnswer')), findsOneWidget);
  });

  testWidgets('the app\'s own rule-based answers have no Report button', (tester) async {
    AskScreen.model = FakeModel(() => throw StateError('Gemini is off'));
    final f = ReportFarm(true);
    await _ask(tester, f, 'Why did the pump start?');
    expect(find.text('Report this answer'), findsNothing);
  });
}
