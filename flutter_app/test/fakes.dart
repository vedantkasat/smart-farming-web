import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_farming/data/farm.dart';
import 'package:smart_farming/main.dart';

/// A farm whose Firebase answers are made up: team@b18.in with "right" is a
/// member, other@b18.in with "right" signs in but is not on the members list,
/// anything else is a wrong password. A new account and a Google account are
/// never members; [google] is what the Google page answers.
class FakeFarm extends Farm {
  final calls = <String>[];
  String? google = 'new@gmail.com';

  @override
  bool get canSignIn => true;

  /// What the profile actions answer: null for success, or an error key.
  String? nameAnswer, resetAnswer, verifyAnswer;

  void _as(String email, {String provider = 'password'}) {
    account = email;
    accountId = 'uid-${email.split('@').first}';
    this.provider = provider;
    displayName = null;
    emailVerified = false;
    createdAt = DateTime(2026, 12, 1, 10);
    lastSignInAt = DateTime(2026, 12, 23, 9);
    live = email == 'team@b18.in';
    cloudDenied = !live;
    cloudError = live ? null : 'not a member';
    notifyListeners();
  }

  @override
  Future<String?> signIn(String email, String password) async {
    calls.add('in ${email.trim()}');
    if (password != 'right') return Farm.signInErrorKey('invalid-credential');
    _as(email.trim());
    return null;
  }

  @override
  Future<String?> createAccount(String email, String password) async {
    calls.add('new ${email.trim()}');
    if (password.length < 6) return 'loginWeak';
    if (email.trim() == 'team@b18.in') return Farm.signInErrorKey('email-already-in-use');
    _as(email.trim());
    return null;
  }

  @override
  Future<String?> signInWithGoogle() async {
    calls.add('google');
    if (google == null) return Farm.signInErrorKey('web-context-canceled', google: true);
    _as(google!, provider: 'google.com');
    return null;
  }

  String? deleteAnswer;

  @override
  Future<String?> setDisplayName(String raw) async {
    calls.add('name $raw');
    final n = Farm.cleanName(raw);
    if (n == null) return 'nameInvalid';
    if (nameAnswer != null) return nameAnswer;
    displayName = n;
    notifyListeners();
    return null;
  }

  @override
  Future<String?> sendPasswordReset([String? email]) async {
    final e = (email ?? account ?? '').trim();
    calls.add('reset $e');
    if (e.isEmpty) return 'resetNeedEmail';
    return resetAnswer;
  }

  @override
  Future<String?> sendVerification() async {
    calls.add('verify');
    return verifyAnswer;
  }

  /// Signs in as [email] straight away, as if the person had done it.
  void signInAs(String email, {String provider = 'password'}) => _as(email, provider: provider);

  @override
  Future<String?> deleteAccount() async {
    calls.add('delete');
    if (deleteAnswer != null) return deleteAnswer;
    account = null;
    accountId = null;
    provider = null;
    displayName = null;
    live = false;
    cloudDenied = true;
    notifyListeners();
    return null;
  }

  @override
  Future<void> signOut() async {
    calls.add('out');
    account = null;
    accountId = null;
    provider = null;
    displayName = null;
    live = false;
    cloudDenied = true;
    cloudError = 'nobody signed in';
    notifyListeners();
  }
}

/// The app's own fonts, so widths match the phone (the test font is wider).
Future<void> loadFonts() async {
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

Future<FakeFarm> pumpApp(WidgetTester tester, {String lang = 'en', Size size = const Size(1400, 1000)}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.runAsync(loadFonts);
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

Future<void> fillSignIn(WidgetTester tester, String email, String pass) async {
  await tester.enterText(find.byKey(const ValueKey('signin-email')), email);
  await tester.enterText(find.byKey(const ValueKey('signin-password')), pass);
  await tester.pump();
}
