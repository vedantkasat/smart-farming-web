// Runs on a real Android device or emulator (CI: the "On an Android phone" job).
//   flutter drive --driver=test_driver/integration_test.dart --target=integration_test/app_test.dart
// Never starts Firebase: the farm below is the offline simulator, so nothing is
// written to the live database.
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:smart_farming/data/farm.dart';
import 'package:smart_farming/data/models.dart';
import 'package:smart_farming/leaf/classifier.dart';
import 'package:smart_farming/leaf/diseases.dart';
import 'package:smart_farming/main.dart';

/// A leaf-like test photo: green with brown spots, 1280x960, as a phone JPEG.
Uint8List _leafPhoto() {
  final r = Random(7);
  final im = img.Image(width: 1280, height: 960);
  img.fill(im, color: img.ColorRgb8(58, 122, 52));
  for (var i = 0; i < 40; i++) {
    img.fillCircle(im, x: r.nextInt(1280), y: r.nextInt(960), radius: 10 + r.nextInt(30), color: img.ColorRgb8(110, 78, 40));
  }
  return img.encodeJpg(im, quality: 88);
}

/// The same busy farm as the language test: a dry spell, a pump run, a sensor
/// fault and a leaf scan, so every screen has something on it.
Farm _busyFarm(String lang) {
  final f = Farm()
    ..lang = lang
    ..booted = true; // as after start-up with no connection: the chip reads "Offline demo"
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
  // The sensor recovers and the pump goes back to Auto, so the dashboard shows a
  // healthy reading while the alerts keep the fault.
  f.simulateFault('clear');
  f.pumpCommand('AUTO');
  for (var i = 0; i < 6; i++) {
    f.tickForTest(1);
  }
  f.recordScan(
    LeafScan(
      crop: 'cropTomato',
      disease: 'disEarlyBlight',
      label: 'Tomato___Early_blight',
      confidence: .91,
      accepted: true,
      time: DateTime.now().millisecondsSinceEpoch,
    ),
  );
  return f;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the leaf model runs on the phone and gives sensible results', (tester) async {
    final c = LeafClassifier.instance;
    final sw = Stopwatch()..start();
    await c.load();
    final loadMs = sw.elapsedMilliseconds;
    final photo = _leafPhoto();
    final crops = {for (final l in c.labels!) describe(l).$1};
    expect(crops, contains('cropTomato'));
    sw.reset();
    final first = await c.classify(photo, 'cropTomato');
    final firstMs = sw.elapsedMilliseconds;
    sw.reset();
    final second = await c.classify(photo, 'cropTomato');
    final secondMs = sw.elapsedMilliseconds;
    // ignore: avoid_print
    print('LEAF MODEL: load ${loadMs}ms, first photo ${firstMs}ms, next photo ${secondMs}ms, '
        'top ${first.first.label} ${(first.first.p * 100).toStringAsFixed(1)}%');
    expect(first, isNotEmpty);
    expect(first.fold<double>(0, (a, r) => a + r.p), closeTo(1, 1e-3));
    for (final r in first) {
      expect(r.p, inInclusiveRange(0, 1));
      expect(r.crop, 'cropTomato');
    }
    // Same photo, same answer: the background isolate gives stable results.
    expect(second.map((r) => r.label), first.map((r) => r.label));
    expect(second.first.p, closeTo(first.first.p, 1e-5));
    // Several photos at once queue up instead of crashing the interpreter.
    final many = await Future.wait([for (final crop in crops.take(3)) c.classify(photo, crop)]);
    expect(many.every((r) => r.isNotEmpty), isTrue);
    await expectLater(c.classify(Uint8List.fromList([1, 2, 3]), 'cropTomato'), throwsA(isA<PhotoUnreadable>()));
  });

  // Play Store screenshots: every tab, in English, Hindi and Marathi.
  for (final lang in ['en', 'hi', 'mr']) {
    testWidgets('screenshots in $lang', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      await tester.pumpWidget(FarmScope(farm: _busyFarm(lang), child: const SmartFarmingApp()));
      await tester.pumpAndSettle();
      const names = ['1-dashboard', '2-history', '3-leaf-check', '4-alerts', '5-ask', '6-setup'];
      for (var tab = 0; tab < names.length; tab++) {
        tester.state<ShellState>(find.byType(Shell)).go(tab);
        await tester.pumpAndSettle();
        // On a phone the tab bar's highlight finishes its animation a frame later than
        // the page; without a real-time pause the shot shows the previous tab lit.
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pumpAndSettle();
        await binding.takeScreenshot('$lang-${names[tab]}');
      }
    });
  }
}
