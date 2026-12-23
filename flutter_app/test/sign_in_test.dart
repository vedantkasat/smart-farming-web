import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_farming/data/farm.dart';
import 'package:smart_farming/i18n.dart';
import 'package:smart_farming/screens/profile.dart';
import 'package:smart_farming/widgets/sign_in.dart';

import 'fakes.dart';

void main() {
  test('sign-in errors map to the same three messages as the web app', () {
    for (final c in ['invalid-credential', 'wrong-password', 'user-not-found', 'invalid-email', 'auth/invalid-credential']) {
      expect(Farm.signInErrorKey(c), 'loginBadCreds', reason: c);
    }
    expect(Farm.signInErrorKey('operation-not-allowed'), 'loginNotOn');
    expect(Farm.signInErrorKey('auth/operation-not-allowed'), 'loginNotOn');
    expect(Farm.signInErrorKey('operation-not-allowed', google: true), 'loginGoogleNotOn');
    expect(Farm.signInErrorKey('email-already-in-use'), 'loginInUse');
    expect(Farm.signInErrorKey('weak-password'), 'loginWeak');
    expect(Farm.signInErrorKey('account-exists-with-different-credential'), 'loginOtherWay');
    expect(Farm.signInErrorKey('auth/unauthorized-domain'), 'loginDomain');
    expect(Farm.signInErrorKey('popup-blocked'), 'loginPopup');
    for (final c in ['web-context-canceled', 'popup-closed-by-user', 'auth/cancelled-popup-request']) {
      expect(Farm.signInErrorKey(c, google: true), Farm.cancelled, reason: c);
    }
    expect(Farm.signInErrorKey('too-many-requests'), 'loginTooMany');
    for (final c in ['network-request-failed', 'unknown']) {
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
    final f = await pumpApp(tester);
    await tester.tap(find.text('Team sign-in'));
    await tester.pumpAndSettle();
    expect(find.byType(SignInDialog), findsOneWidget);
    final go = find.byKey(const ValueKey('signin-go'));
    expect(tester.widget<FilledButton>(go).onPressed, isNull, reason: 'Sign in waits for both fields');
    await fillSignIn(tester, 'team@b18.in', 'wrong');
    expect(tester.widget<TextField>(find.byKey(const ValueKey('signin-password'))).obscureText, isTrue);
    await tester.tap(go);
    await tester.pumpAndSettle();
    expect(find.text(tr('en', 'loginBadCreds')), findsOneWidget);
    expect(find.byType(SignInDialog), findsOneWidget);
    expect(f.signedIn, isFalse);
  });

  testWidgets('a team account signs in, gets live data and can sign out', (tester) async {
    final f = await pumpApp(tester);
    await tester.tap(find.text('Team sign-in'));
    await tester.pumpAndSettle();
    await fillSignIn(tester, ' team@b18.in ', 'right');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(f.calls, ['in team@b18.in']);
    expect(find.byType(SignInDialog), findsNothing);
    expect(f.live, isTrue);
    expect(find.text('Signed in as team@b18.in'), findsOneWidget, reason: 'confirmation note');
    expect(find.byKey(const ValueKey('profile-button')), findsOneWidget, reason: 'the top bar now opens the profile');
    expect(find.text('Team sign-in'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('profile-button')));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(find.text('team@b18.in'), findsOneWidget, reason: 'shows which account');
    await tester.ensureVisible(find.byKey(const ValueKey('profile-signout')));
    await tester.tap(find.byKey(const ValueKey('profile-signout')));
    await tester.pumpAndSettle();
    expect(f.calls.last, 'out');
    expect(f.signedIn, isFalse);
    expect(find.byType(ProfilePage), findsNothing, reason: 'signing out closes the profile');
    expect(find.text('Team sign-in'), findsOneWidget);
  });

  testWidgets('an account not on the members list is told why it stays offline', (tester) async {
    final f = await pumpApp(tester);
    await tester.tap(find.text('Team sign-in'));
    await tester.pumpAndSettle();
    await fillSignIn(tester, 'other@b18.in', 'right');
    await tester.tap(find.byKey(const ValueKey('signin-go')));
    await tester.pumpAndSettle();
    expect(f.live, isFalse);
    expect(find.textContaining('not on the team list'), findsWidgets);
    expect(find.byType(ProfilePage), findsOneWidget, reason: 'opens by itself to show the account ID');
    expect(find.text('Not on the team list'), findsOneWidget, reason: 'access chip');
    expect(find.text('uid-other'), findsOneWidget);
    expect(find.text(tr('en', 'accountIdNote')), findsOneWidget);
  });

  testWidgets('the account ID can be copied for the members list', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await pumpApp(tester);
    await tester.tap(find.text('Team sign-in'));
    await tester.pumpAndSettle();
    await fillSignIn(tester, 'other@b18.in', 'right');
    await tester.tap(find.byKey(const ValueKey('signin-go')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('account-copy')));
    await tester.pumpAndSettle();
    expect(copied, 'uid-other');
    expect(find.text('Copied'), findsOneWidget);
  });

  testWidgets('Sign in with Google signs in; closing the Google page shows no error', (tester) async {
    final f = await pumpApp(tester);
    await tester.tap(find.text('Team sign-in'));
    await tester.pumpAndSettle();
    f.google = null;
    await tester.tap(find.byKey(const ValueKey('signin-google')));
    await tester.pumpAndSettle();
    expect(find.byType(SignInDialog), findsOneWidget, reason: 'closing the Google page keeps the box open');
    expect(find.text(tr('en', 'loginFailed')), findsNothing);
    f.google = 'new@gmail.com';
    await tester.tap(find.byKey(const ValueKey('signin-google')));
    await tester.pumpAndSettle();
    expect(f.calls, ['google', 'google']);
    expect(f.account, 'new@gmail.com');
    expect(f.live, isFalse, reason: 'a Google account is not a member until its ID is added');
    expect(find.text('uid-new'), findsOneWidget);
  });

  testWidgets('Create account makes a new account, which waits to be added to members', (tester) async {
    final f = await pumpApp(tester);
    await tester.tap(find.text('Team sign-in'));
    await tester.pumpAndSettle();
    final create = find.byKey(const ValueKey('signin-create'));
    expect(tester.widget<TextButton>(create).onPressed, isNull, reason: 'waits for both fields');
    await fillSignIn(tester, 'team@b18.in', 'secret1');
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(find.text(tr('en', 'loginInUse')), findsOneWidget);
    await fillSignIn(tester, 'farmer@gmail.com', '123');
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(find.text(tr('en', 'loginWeak')), findsOneWidget);
    await fillSignIn(tester, 'farmer@gmail.com', 'secret1');
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(f.calls.last, 'new farmer@gmail.com');
    expect(f.account, 'farmer@gmail.com');
    expect(find.text('uid-farmer'), findsOneWidget);
  });

  testWidgets('an account can be deleted after a second yes', (tester) async {
    final f = await pumpApp(tester);
    await tester.tap(find.text('Team sign-in'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('signin-google')));
    await tester.pumpAndSettle();
    f.deleteAnswer = 'deleteRecent';
    await tester.ensureVisible(find.byKey(const ValueKey('account-delete')));
    await tester.tap(find.byKey(const ValueKey('account-delete')));
    await tester.pumpAndSettle();
    expect(find.text('Delete new@gmail.com for good? Farm data stays.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('account-delete-yes')));
    await tester.pumpAndSettle();
    expect(find.text(tr('en', 'deleteRecent')), findsOneWidget, reason: 'Firebase wants a fresh sign-in first');
    f.deleteAnswer = null;
    await tester.tap(find.byKey(const ValueKey('account-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(f.calls.where((c) => c == 'delete').length, 1, reason: 'Cancel deletes nothing');
    await tester.tap(find.byKey(const ValueKey('account-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('account-delete-yes')));
    await tester.pumpAndSettle();
    expect(f.signedIn, isFalse);
    expect(find.byType(ProfilePage), findsNothing);
    expect(find.text('Account deleted.'), findsOneWidget);
  });

  test('a short password is turned away before Firebase is asked', () async {
    expect(await Farm().createAccount('a@b.in', '12345'), 'loginWeak');
  });

  testWidgets('a mid-size screen gets an icon button in the top bar', (tester) async {
    await pumpApp(tester, size: const Size(600, 900));
    await tester.tap(find.byTooltip('Team sign-in'));
    await tester.pumpAndSettle();
    expect(find.byType(SignInDialog), findsOneWidget);
  });

  testWidgets('on a phone the offline dialog offers the team sign-in', (tester) async {
    await pumpApp(tester, size: const Size(360, 780));
    expect(find.byTooltip('Team sign-in'), findsOneWidget, reason: 'an icon, next to the language icon');
    expect(tester.takeException(), isNull, reason: 'the top bar fits');
    await tester.tap(find.text('Offline demo'));
    await tester.pumpAndSettle();
    expect(find.textContaining(tr('en', 'errNeedSignIn')), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Team sign-in'));
    await tester.pumpAndSettle();
    expect(find.byType(SignInDialog), findsOneWidget);
    await fillSignIn(tester, 'team@b18.in', 'right');
    await tester.tap(find.byKey(const ValueKey('signin-go')));
    await tester.pumpAndSettle();
    expect(find.text('Live, simulated ESP32'), findsOneWidget);

    // Live and signed in: the chip opens the profile, which signs out.
    await tester.tap(find.text('Live, simulated ESP32'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the profile fits a phone');
    await tester.ensureVisible(find.byKey(const ValueKey('profile-signout')));
    await tester.tap(find.byKey(const ValueKey('profile-signout')));
    await tester.pumpAndSettle();
    expect(find.text('Offline demo'), findsOneWidget);
  });

  for (final lang in ['hi', 'mr']) {
    testWidgets('the sign-in box is in $lang', (tester) async {
      await pumpApp(tester, lang: lang, size: const Size(400, 860));
      await tester.tap(find.text(tr(lang, 'connOffline')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, tr(lang, 'signIn')));
      await tester.pumpAndSettle();
      final texts = [
        for (final r in tester.widgetList<RichText>(find.descendant(of: find.byType(SignInDialog), matching: find.byType(RichText))))
          r.text.toPlainText(),
      ];
      final english = [
        for (final s in texts) ...RegExp(r'[A-Za-z]+').allMatches(s).map((m) => m[0]!).where((w) => w != 'B' && w != 'Google'),
      ];
      expect(english, isEmpty, reason: texts.join(' | '));
      await fillSignIn(tester, 'team@b18.in', 'wrong');
      await tester.tap(find.byKey(const ValueKey('signin-go')));
      await tester.pumpAndSettle();
      expect(find.text(tr(lang, 'loginBadCreds')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
