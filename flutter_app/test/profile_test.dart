import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_farming/data/farm.dart';
import 'package:smart_farming/i18n.dart';
import 'package:smart_farming/screens/profile.dart';
import 'package:smart_farming/version.dart';
import 'package:smart_farming/widgets/sign_in.dart';

import 'fakes.dart';

/// Signs [f] in as a team member and opens the profile from the top bar.
Future<void> _openProfile(WidgetTester tester, FakeFarm f, {String email = 'team@b18.in', String provider = 'password'}) async {
  f.signInAs(email, provider: provider);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('profile-button')));
  await tester.pumpAndSettle();
  expect(find.byType(ProfilePage), findsOneWidget);
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

/// Every word in Latin letters on the profile page, less the ones that are
/// meant to stay (names, the email, the account ID and brand names).
List<String> _latinWords(WidgetTester tester, Set<String> allowed) => [
  for (final r in tester.widgetList<RichText>(find.descendant(of: find.byType(ProfilePage), matching: find.byType(RichText))))
    ...RegExp(r'[A-Za-z]+').allMatches(r.text.toPlainText()).map((m) => m[0]!).where((w) => !allowed.contains(w)),
];

void main() {
  group('names', () {
    test('a name is trimmed, its spaces collapsed, and kept to 2 to 40 characters', () {
      expect(Farm.cleanName('  Vedant    Kasat '), 'Vedant Kasat');
      expect(Farm.cleanName('वेदांत कासट'), 'वेदांत कासट');
      expect(Farm.cleanName('A'), isNull);
      expect(Farm.cleanName('   '), isNull);
      expect(Farm.cleanName('x' * 41), isNull);
      expect(Farm.cleanName('x' * 40), 'x' * 40);
      expect(Farm.cleanName('<b>Bold</b>'), isNull, reason: 'no markup');
      expect(Farm.cleanName('Line\u0007bell'), isNull, reason: 'no control characters');
    });

    test('the badge shows the first letters of the name, or of the email', () {
      expect(initialsOf('Vedant Kasat', 'v@x.in'), 'VK');
      expect(initialsOf('aditi', null), 'A');
      expect(initialsOf(null, 'gauri@x.in'), 'G');
      expect(initialsOf(null, null), '?');
      expect(initialsOf('वेदांत कासट', null).characters.length, 2);
    });

    test('dates are written dd/mm/yyyy', () {
      expect(fmtDate(DateTime(2026, 3, 7)), '07/03/2026');
      expect(fmtDate(null), '--');
    });
  });

  test('the version on the profile is the one in pubspec.yaml', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    expect(line.trim(), 'version: $appVersion+$appBuild');
  });

  testWidgets('a team member sees who they are, their access and the app version', (tester) async {
    final f = await pumpApp(tester);
    f.live = true;
    f.cloudDenied = false;
    await _openProfile(tester, f);
    expect(find.byKey(const ValueKey('profile-name')), findsOneWidget);
    expect(find.text('team'), findsOneWidget, reason: 'no display name yet: the part of the email before @');
    expect(find.text('team@b18.in'), findsOneWidget);
    expect(find.text('Team member'), findsOneWidget);
    expect(find.text(tr('en', 'memberBody')), findsOneWidget);
    expect(find.text('Email and password'), findsOneWidget);
    expect(find.text('Not verified'), findsOneWidget);
    expect(find.text('01/12/2026'), findsOneWidget, reason: 'account created');
    expect(find.text('23/12/2026'), findsOneWidget, reason: 'last signed in');
    expect(find.text('$appVersion ($appBuild)'), findsOneWidget);
    expect(find.text('uid-team'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a name can be saved; a bad one is explained and not saved', (tester) async {
    final f = await pumpApp(tester);
    f.live = true;
    f.cloudDenied = false;
    await _openProfile(tester, f);
    await tester.enterText(find.byKey(const ValueKey('profile-name-field')), 'V');
    await _tapKey(tester, 'profile-name-save');
    expect(find.text(tr('en', 'nameInvalid')), findsOneWidget);
    expect(f.calls.where((c) => c.startsWith('name')), isEmpty, reason: 'checked before Firebase is asked');

    await tester.enterText(find.byKey(const ValueKey('profile-name-field')), '  Vedant   Kasat ');
    await _tapKey(tester, 'profile-name-save');
    expect(f.displayName, 'Vedant Kasat');
    expect(find.text(tr('en', 'nameInvalid')), findsNothing);
    expect(find.text('Name saved.'), findsOneWidget);
    expect(find.text('Vedant Kasat'), findsWidgets, reason: 'the heading uses the new name');

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('VK'), findsOneWidget, reason: 'the top bar badge shows the initials');
  });

  testWidgets('a failed save keeps the typed name and says why', (tester) async {
    final f = await pumpApp(tester);
    f.nameAnswer = 'loginFailed';
    await _openProfile(tester, f);
    await tester.enterText(find.byKey(const ValueKey('profile-name-field')), 'Vedant');
    await _tapKey(tester, 'profile-name-save');
    expect(find.text(tr('en', 'loginFailed')), findsOneWidget);
    expect(f.displayName, isNull);
  });

  testWidgets('an email account can ask for a reset link and a verification email', (tester) async {
    final f = await pumpApp(tester);
    await _openProfile(tester, f);
    await _tapKey(tester, 'profile-reset');
    expect(f.calls.last, 'reset team@b18.in');
    expect(find.text(tr('en', 'resetSent', {'email': 'team@b18.in'})), findsOneWidget);
    await _tapKey(tester, 'profile-verify');
    expect(f.calls.last, 'verify');
    expect(find.text(tr('en', 'verifySent', {'email': 'team@b18.in'})), findsOneWidget);
    f.resetAnswer = 'loginTooMany';
    await _tapKey(tester, 'profile-reset');
    expect(find.text(tr('en', 'loginTooMany')), findsOneWidget);
  });

  testWidgets('a Google account has no password to reset here', (tester) async {
    final f = await pumpApp(tester);
    await _openProfile(tester, f, email: 'farmer@gmail.com', provider: 'google.com');
    expect(find.text('Google'), findsOneWidget);
    expect(find.text(tr('en', 'googlePasswordNote')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-reset')), findsNothing);
    expect(find.text('Not on the team list'), findsOneWidget);
    expect(find.text(tr('en', 'accountIdNote')), findsOneWidget);
  });

  testWidgets('Forgot password emails a reset link to the address typed', (tester) async {
    final f = await pumpApp(tester);
    await tester.tap(find.text('Team sign-in'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('signin-forgot')));
    await tester.pumpAndSettle();
    expect(find.text(tr('en', 'resetNeedEmail')), findsOneWidget);
    expect(f.calls, isEmpty);
    await tester.enterText(find.byKey(const ValueKey('signin-email')), ' farmer@gmail.com ');
    await tester.tap(find.byKey(const ValueKey('signin-forgot')));
    await tester.pumpAndSettle();
    expect(f.calls, ['reset farmer@gmail.com']);
    expect(find.byKey(const ValueKey('signin-info')), findsOneWidget);
    expect(find.byType(SignInDialog), findsOneWidget, reason: 'the box stays open to sign in with the new password');
  });

  testWidgets('the language can be changed on the profile', (tester) async {
    final f = await pumpApp(tester);
    await _openProfile(tester, f);
    await _tapKey(tester, 'profile-lang-mr');
    expect(f.lang, 'mr');
    expect(find.text(tr('mr', 'profile')), findsWidgets);
    expect(find.text(tr('mr', 'yourName')), findsWidgets);
  });

  for (final lang in ['hi', 'mr']) {
    for (final size in const [Size(1400, 1000), Size(360, 780)]) {
      testWidgets('the profile is all in $lang at ${size.width.toInt()} px', (tester) async {
        final f = await pumpApp(tester, lang: lang, size: size);
        await _openProfile(tester, f);
        // Everything below the fold too: the page is one scroll view.
        // 'T' is the badge (team@...), 'English' the language's own name in the language list.
        final allowed = {'team', 'T', 'b', 'in', 'uid', 'Google', 'ID', 'Firebase', 'members', 'English'};
        expect(_latinWords(tester, allowed), isEmpty);
        expect(tester.takeException(), isNull, reason: 'nothing overflows');
        await tester.scrollUntilVisible(find.byKey(const ValueKey('profile-version')), 300, scrollable: find.byType(Scrollable).last);
        expect(_latinWords(tester, allowed), isEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('a dropped connection shows Reconnecting, which explains itself', (tester) async {
    final f = await pumpApp(tester);
    f.signInAs('team@b18.in');
    f.live = true;
    f.cloudDenied = false;
    f.online = false;
    f.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('conn-reconnecting')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('conn-reconnecting')));
    await tester.pumpAndSettle();
    expect(find.text(tr('en', 'reconnectBody')), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    f.online = true;
    f.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('conn-reconnecting')), findsNothing);
  });

  testWidgets('a refused write is shown as a message, in the chosen language', (tester) async {
    final f = await pumpApp(tester, lang: 'hi');
    f.notice('writeDenied');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(tr('hi', 'writeDenied')), findsOneWidget);
  });

  testWidgets('signed in on a phone, the top bar has the badge and the language icon, and fits', (tester) async {
    final f = await pumpApp(tester, size: const Size(360, 780));
    f.signInAs('team@b18.in');
    f.live = true;
    f.cloudDenied = false;
    f.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('language-menu')), findsOneWidget);
    expect(find.text('English'), findsNothing, reason: 'icon only on a phone');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the profile says so if the account is signed out elsewhere', (tester) async {
    final f = await pumpApp(tester);
    await _openProfile(tester, f);
    await f.signOut();
    await tester.pumpAndSettle();
    expect(find.text(tr('en', 'profileNotSignedIn')), findsOneWidget);
  });
}
