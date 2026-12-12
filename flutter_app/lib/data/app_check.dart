import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Firebase App Check on Android: every call to the database and to Gemini
/// (Firebase AI Logic) carries a token proving it comes from this app, as
/// installed from Google Play. Release builds use Play Integrity; debug builds
/// use the debug provider (its token is printed in the log, to register in the
/// Firebase console).
///
/// Turning this on changes nothing until App Check is *enforced* in the
/// Firebase console, which is a separate step (play-store/RELEASE.md). Leave
/// enforcement off until the web apps also send tokens, or they lose access.
Future<void> activateAppCheck(FirebaseApp app) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await FirebaseAppCheck.instanceFor(app: app).activate(
      providerAndroid: kReleaseMode ? const AndroidPlayIntegrityProvider() : const AndroidDebugProvider(),
    );
  } catch (e) {
    // Never block start-up on App Check; without enforcement the app works the same.
    debugPrint('App Check not active: $e');
  }
}
