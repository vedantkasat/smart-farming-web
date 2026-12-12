import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_farming/data/farm.dart';
import 'package:smart_farming/i18n.dart';
import 'package:smart_farming/main.dart';
import 'package:smart_farming/widgets/sign_in.dart';

/// A farm whose Firebase answers are made up: team@b18.in with "right" is a
/// member, other@b18.in with "right" signs in but is not on the members list,
/// anything else is a wrong password.
class FakeFarm extends Farm {
  final calls = <String>[];

  @override
  bool get canSignIn => true;

  @override
  Future<String?> signIn(String email, String password) async {
    calls.add('in ${email.trim()}');
    if (password != 'right') return Farm.signInErrorKey('invalid-credential');
    account = email.trim();
    live = email.trim() == 'team@b18.in';
    cloudDenied = !live;
    cloudError = live ? null : 'not a member';
    notifyListeners();
    return null;
  }

  @override
  Future<void> signOut() async {
    calls.add('out');
    account = null;
    live = false;
    cloudDenied = true;
    cloudError = 'nobody signed in';
    notifyListeners();
  }
}

/// The app's own fonts, so widths match the phone (the test font is wider).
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

Future<FakeFarm> _pump(WidgetTester tester, {String lang = 'en', Size size = const Size(1400, 1000)}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.runAsync(_loadFonts);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final farm = FakeFarm()
    ..lang = lang
    ..booted = true
    ..cloudError = 'nobody signed in'
    ..cloudDenied = true;
  await tester.pumpWidget(FarmScope(farm: farm, child: const SmartFarmingApp()));
  await tester.pump();
  return farm;
}

Future<void> _fill(WidgetTester tester, String email, String pass) async {
  await tester.enterText(find.byKey(const ValueKey('signin-email')), email);
  await tester.enterText(find.byKey(const ValueKey('signin-password')), pass);
  await tester.pump();
}

void main() {
  test('sign-in errors map to the same three messages as the web app', () {
    for (final c in ['invalid-credential', 'wrong-password', 'user-not-found', 'invalid-email', 'auth/invalid-credential']) {
      expect(Farm.signInErrorKey(c), 'loginBadCreds', reason: c);
    }
    expect(Farm.signInErrorKey('operation-not-allowed'), 'loginNotOn');
    expect(Farm.signInErrorKey('auth/operation-not-allowed'), 'loginNotOn');
    for (final c in ['network-request-failed', 'too-many-requests', 'unknown']) {
      expect(Farm.signInErrorKey(c), 'loginFailed', reason: c);
    }
  });

  test('the offline reason says whether to sign in or to add the account to members', () {
    final f = Farm()
      ..cloudError = 'x'
      ..cloudDenied = true;
    expect(f.cloudErrorText('en'), tr('en', 'errNeedSignIn'));
    f.account = 'a@b18.in';
    expect(f.cloudErrorText('en'), contains('a@b18.in'));
    expect(f.cloudErrorText('en'), contains('members'));
    f.cloudDenied = false;
    f.cloudErrorStage = 'stageRead';
    expect(f.cloudErrorText('en'), startsWith('Failed while reading the database'));
  });

  test('without Firebase on this platform there is no sign-in', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final f = Farm();
    expect(f.canSignIn, isFalse);
    expect(await f.signIn('team@b18.in', 'right'), 'loginFailed');
    expect(f.signedIn, isFalse);
  });

  testWidgets('a wrong password is turned away and the box stays open', (tester) async {
    final f = await _pump(tester);
    await tester.tap(find.text('Team sign-in'));
    await tester.pumpAndSettle();
    expect(find.byType(SignInDialog), findsOneWidget);
    final go = find.byKey(const ValueKey('signin-go'));
    expect(tester.widget<FilledButton>(go).onPressed, isNull, reason: 'Sign in waits for both fields');
    await _fill(tester, 'team@b18.in', 'wrong');
    expect(tester.widget<TextField>(find.byKey(const ValueKey('signin-password'))).obscureText, isTrue);
    await tester.tap(go);
    await tester.pumpAndSettle();
    expect(find.text(tr('en', 'loginBadCreds')), findsOneWidget);
    expect(find.byType(SignInDialog), findsOneWidget);
    expect(f.signedIn, isFalse);
  });

  testWidgets('a team account signs in, gets live data and can sign out', (tester) async {
    final f = await _pump(tester);
    await tester.tap(find.text('Team sign-in'));
    await tester.pumpAndSettle();
    await _fill(tester, ' team@b18.in ', 'right');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(f.calls, ['in team@b18.in']);
    expect(find.byType(SignInDialog), findsNothing);
    expect(f.live, isTrue);
    expect(find.text('Signed in as team@b18.in'), findsOneWidget, reason: 'confirmation note');
    expect(find.text('Sign out'), findsOneWidget, reason: 'top bar button changes, like the web app');

    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Signed in as team@b18.in'), findsWidgets, reason: 'shows which account');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await tester.pumpAndSettle();
    expect(f.calls.last, 'out');
    expect(f.signedIn, isFalse);
    expect(find.text('Team sign-in'), findsOneWidget);
  });

  testWidgets('an account not on the members list is told why it stays offline', (tester) async {
    final f = await _pump(tester);
    await tester.tap(find.text('Team sign-in'));
    await tester.pumpAndSettle();
    await _fill(tester, 'other@b18.in', 'right');
    await tester.tap(find.byKey(const ValueKey('signin-go')));
    await tester.pumpAndSettle();
    expect(f.live, isFalse);
    expect(find.textContaining('not on the team list'), findsOneWidget);
  });

  testWidgets('a mid-size screen gets an icon button in the top bar', (tester) async {
    await _pump(tester, size: const Size(600, 900));
    await tester.tap(find.byTooltip('Team sign-in'));
    await tester.pumpAndSettle();
    expect(find.byType(SignInDialog), findsOneWidget);
  });

  testWidgets('on a phone the offline dialog offers the team sign-in', (tester) async {
    await _pump(tester, size: const Size(360, 780));
    expect(find.byTooltip('Team sign-in'), findsNothing, reason: 'no room next to the title');
    await tester.tap(find.text('Offline demo'));
    await tester.pumpAndSettle();
    expect(find.textContaining(tr('en', 'errNeedSignIn')), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Team sign-in'));
    await tester.pumpAndSettle();
    expect(find.byType(SignInDialog), findsOneWidget);
    await _fill(tester, 'team@b18.in', 'right');
    await tester.tap(find.byKey(const ValueKey('signin-go')));
    await tester.pumpAndSettle();
    expect(find.text('Live, simulated ESP32'), findsOneWidget);

    // Live and signed in: the chip shows the account and signs out.
    await tester.tap(find.text('Live, simulated ESP32'));
    await tester.pumpAndSettle();
    expect(find.text('Signed in as team@b18.in'), findsWidgets);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Offline demo'), findsOneWidget);
  });

  for (final lang in ['hi', 'mr']) {
    testWidgets('the sign-in box is in $lang', (tester) async {
      await _pump(tester, lang: lang, size: const Size(400, 860));
      await tester.tap(find.text(tr(lang, 'connOffline')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, tr(lang, 'signIn')));
      await tester.pumpAndSettle();
      final texts = [
        for (final r in tester.widgetList<RichText>(find.descendant(of: find.byType(SignInDialog), matching: find.byType(RichText))))
          r.text.toPlainText(),
      ];
      final english = [
        for (final s in texts) ...RegExp(r'[A-Za-z]+').allMatches(s).map((m) => m[0]!).where((w) => w != 'B'),
      ];
      expect(english, isEmpty, reason: texts.join(' | '));
      await _fill(tester, 'team@b18.in', 'wrong');
      await tester.tap(find.byKey(const ValueKey('signin-go')));
      await tester.pumpAndSettle();
      expect(find.text(tr(lang, 'loginBadCreds')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
