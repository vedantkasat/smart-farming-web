import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_farming/chat/engine.dart';
import 'package:smart_farming/chat/farm_snapshot.dart';
import 'package:smart_farming/data/farm.dart';
import 'package:smart_farming/data/models.dart';
import 'package:smart_farming/i18n.dart';
import 'package:smart_farming/i18n_strings.dart';
import 'package:smart_farming/main.dart';

// Latin words that stay as they are in Hindi and Marathi: names, units and
// Firebase paths. Anything else in Latin letters on a Hindi or Marathi screen
// is a string that was missed.
const _keep = {
  'B', 'ESP32', 'KVK', 'FC', 'WP', 'p', 'SMS', 'WhatsApp', 'Firebase', 'MobileNetV2', 'MobileNetV3Large', 'PlantVillage', 'PlantDoc', //
  'sensors', 'history', 'alerts', 'config', 'x', 'C', 'Wi', 'Fi', 'OK',
};

List<String> _leftoverEnglish(String s) =>
    RegExp(r'[A-Za-z][A-Za-z0-9]*').allMatches(s).map((m) => m[0]!).where((w) => !_keep.contains(w)).toList();

/// Drives the simulator into a state that fills every screen: pump runs,
/// every kind of alert, a sensor fault and a leaf check.
Farm _busyFarm(String lang) {
  final f = Farm()..lang = lang;
  f.simulateFault('dry');
  for (var i = 0; i < 40; i++) {
    f.tickForTest(1);
  }
  f.cfg.maxRunMin = 3;
  f.pumpCommand('ON');
  for (var i = 0; i < 4; i++) {
    f.tickForTest(1);
  }
  f.simulateFault('range');
  f.tickForTest(1);
  f.recordScan(
    LeafScan(crop: 'cropTomato', disease: 'disEarlyBlight', label: 'Tomato___Early_blight', confidence: .91, accepted: true, time: 1),
  );
  return f;
}

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final p in files) {
      l.addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
    }
    await l.load();
  }

  await load('RedHatDisplay', ['assets/fonts/RedHatDisplay-SemiBold.ttf']);
  await load('RedHatText', ['assets/fonts/RedHatText-Regular.ttf', 'assets/fonts/RedHatText-Medium.ttf']);
  await load('RedHatMono', ['assets/fonts/RedHatMono-Regular.ttf', 'assets/fonts/RedHatMono-Medium.ttf']);
  await load('NotoSansDevanagari', ['assets/fonts/NotoSansDevanagari-Regular.ttf', 'assets/fonts/NotoSansDevanagari-Medium.ttf']);
}

void main() {
  test('every string has English, Hindi and Marathi with the same placeholders', () {
    Set<String> vars(String s) => RegExp(r'\{(\w+)\}').allMatches(s).map((m) => m[1]!).toSet();
    for (final e in kStrings.entries) {
      for (final l in languages.keys) {
        expect(e.value[l], isNotNull, reason: '${e.key} has no $l');
        expect(e.value[l]!.trim(), isNotEmpty, reason: '${e.key} is empty in $l');
        expect(vars(e.value[l]!), vars(e.value['en']!), reason: '${e.key} placeholders in $l');
      }
    }
  });

  test('every model class has a crop, a name and translated advice', () {
    for (final d in kDiseaseKeys.values) {
      for (final k in [d.$1, d.$2, if (d.$3.isNotEmpty) d.$3]) {
        expect(kStrings[k], isNotNull, reason: k);
      }
    }
  });

  test('stored English alerts, runs and faults read back in Hindi and Marathi', () {
    for (final lang in ['hi', 'mr']) {
      final f = _busyFarm(lang);
      expect(f.alerts.map((a) => a.type).toSet(), containsAll(['dry', 'pump', 'fault', 'disease']));
      for (final a in f.alerts) {
        expect(_leftoverEnglish(trTitle(lang, a.title)), isEmpty, reason: '$lang title: ${a.title}');
        expect(_leftoverEnglish(trMsg(lang, a.message)), isEmpty, reason: '$lang message: ${a.message}');
      }
      for (final r in f.runs) {
        expect(_leftoverEnglish('${trWord(lang, r.mode)} ${trWord(lang, r.why)}'), isEmpty, reason: '$lang run: ${r.mode} ${r.why}');
      }
      for (final m in [
        'No valid reading for 3 cycles',
        'Moisture flat for 30 min with the pump ON: sensor or pump fault',
        'No heartbeat from the ESP32',
        'All readings normal',
      ]) {
        expect(_leftoverEnglish(trMsg(lang, m)), isEmpty, reason: '$lang fault: $m');
      }
    }
  });

  test('unknown stored text is shown as it is', () {
    expect(trMsg('hi', 'Something new from the ESP32'), 'Something new from the ESP32');
    expect(trTitle('mr', 'New title'), 'New title');
  });

  test('the expert answers in the chosen language', () {
    final cases = {
      'hi': [
        'पंप क्यों चालू हुआ?',
        'मिट्टी में नमी कितनी है?',
        'सेंसर में खराबी है क्या?',
        'पत्ती में कौन सा रोग है?',
        'कौन सी दवा डालूं?',
        'हवा की नमी कितनी है?',
        'pump kyu chalu hua',
      ],
      'mr': [
        'पंप का सुरू झाला?',
        'मातीत ओलावा किती आहे?',
        'सेन्सर बिघाड आहे का?',
        'पानावर कोणता रोग आहे?',
        'कोणते औषध फवारू?',
        'हवामान कसे आहे?',
      ],
    };
    for (final e in cases.entries) {
      final f = _busyFarm(e.key);
      final seen = <String>{};
      for (final q in e.value) {
        final a = chatAnswer(chatSnapOf(f), q, null).text;
        expect(_leftoverEnglish(a), isEmpty, reason: '${e.key} "$q" -> $a');
        expect(a, isNot(tr(e.key, 'cDefault', {'kcc': '1800-180-1551'})), reason: '${e.key} "$q" was not understood');
        seen.add(a);
      }
      expect(seen.length, e.value.length - (e.key == 'hi' ? 1 : 0), reason: 'each question gets its own answer');
    }
  });

  test('12-hour time in every language', () {
    final t = DateTime(2026, 12, 12, 14, 5).millisecondsSinceEpoch;
    expect(fmtTime(t, 'en'), '2:05 pm');
    expect(fmtTime(t, 'hi'), 'दोपहर 2:05');
    expect(fmtTime(t, 'mr'), 'दुपारी 2:05');
    expect(fmtTime(DateTime(2026, 1, 1, 0, 30).millisecondsSinceEpoch, 'en'), '12:30 am');
  });

  for (final lang in ['hi', 'mr']) {
    for (final size in [const Size(1400, 1000), const Size(400, 860)]) {
      testWidgets('no English left on any screen in $lang at ${size.width.toInt()} px', (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(_loadFonts);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final farm = _busyFarm(lang);
        await tester.pumpWidget(FarmScope(farm: farm, child: const SmartFarmingApp()));
        await tester.pump();
        for (var tab = 0; tab < 6; tab++) {
          tester.state<ShellState>(find.byType(Shell)).go(tab);
          await tester.pump();
          final texts = [
            for (final r in tester.widgetList<RichText>(find.byType(RichText))) r.text.toPlainText(),
            for (final t in tester.widgetList<TextField>(find.byType(TextField))) ...[
              t.decoration?.labelText ?? '',
              t.decoration?.hintText ?? '',
            ],
          ];
          final left = {for (final s in texts) ..._leftoverEnglish(s).map((w) => '$w in "$s"')};
          expect(left, isEmpty, reason: 'tab $tab');
        }
      });
    }
  }

  testWidgets('the language choice is saved and comes back', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final farm = Farm();
    farm.setLang('mr');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    final p = await SharedPreferences.getInstance();
    expect(p.getString('sf-lang'), 'mr');
  });
}
