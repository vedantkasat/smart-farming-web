# Smart Farming: Flutter app

The report's app (Flutter + Firebase + on-device model), built from one codebase for **Android** and the **web**.
It is a full port of the web app in `../index.html` and `../js/`: same screens, same rules, same Firebase paths, same look (Hallmark "Furrow").

| Screen | What it does |
|---|---|
| Dashboard | Live soil moisture against wilting point, dry limit, pump stop and field capacity; temperature, humidity and sensor health; pump ON / OFF / Return to Auto, each with a confirm tap; last 30 minutes chart; simulator controls. |
| History | Moisture, temperature and humidity from `sensors/history`, pump run log from `pump/runs`. |
| Leaf check | Camera or gallery photo, then a 38-class leaf model on the device (MobileNetV3Large with TFLite on Android, MobileNetV2 with TF.js on the web). Only the chosen crop's classes are compared. Below 0.70 confidence there is no result. Writes `disease/{push}` and a `disease` alert. |
| Alerts | Mirrors `alerts/`, acknowledge one or all, clear all (with a confirm). |
| Ask an expert | Gemini with the live farm data, rule answers as fallback, never products or doses; Kisan Call Centre and WhatsApp share. |
| Field setup | Crop, stage, soil, location, maximum run, written to `config`; shows the dry-limit working. |

English, Hindi and Marathi labels (`lib/i18n.dart`).

## Run it

Install Flutter 3.50 (stable) and JDK 21 (Android Studio ships it), then from this folder:

```bash
flutter pub get
flutter run -d chrome          # web
flutter run                    # a connected Android phone (USB debugging on)
flutter test                   # rules, simulator, expert and app-shell tests
```

Build an APK to share with the team: `flutter build apk --release` → `build/app/outputs/flutter-apk/app-release.apk`.
On-phone tests and the store screenshots (a phone or emulator connected): `flutter drive --driver=test_driver/integration_test.dart --target=integration_test/app_test.dart`.
Live web version: https://vedantkasat.github.io/smart-farming-web/app/ (deployed by `.github/workflows/pages.yml` on every push to `main`).
GitHub Actions (`.github/workflows/flutter.yml`) also builds the APK, the Google Play bundle and the web app on every push that touches the app or the model, checks the bundle against Play's rules, and runs the app on an Android emulator; download the results from the run's **Artifacts**.
Release builds are signed with the app's release key from `android/key.properties` or the `SF_RELEASE_*` secrets, so every APK installs over the last one. Until those secrets exist, CI signs with a debug key kept in its cache; if that cache expires (7 days without a build), Android says "App not installed": uninstall the old app once.
Numbered releases for everyone (one APK per phone type) come from pushing a `v<version>` tag: see `../play-store/RELEASE.md`. Release builds are shrunk and obfuscated (R8, `--obfuscate` for the bundle and the numbered releases).

## Firebase

`lib/firebase_options.dart` holds the web config for project `smart-farming-app-49954` (the same as the web app).

The Android app (`com.aissmsioit.b18.smartfarming`) is registered in Firebase and its App ID is in `FirebaseConfig.androidAppId`.
If Firebase can't be reached, the app falls back to the **offline demo** and the chip in the top bar says so.

**Team sign-in.** The database rules let in only accounts listed under `members/` (see `../firebase/database.rules.json`).
Like the web app, the app has a Team sign-in with Google, email and password, or a new account (Create account), and a
**Forgot password?** link that emails a reset link: a button in the top bar (an icon on phones, where the language menu is an icon too).
The account stays signed in between launches. Signed in, the top bar shows the person's initials, which open the **profile page**
(`lib/screens/profile.dart`): name (editable), email, access (team member or not), account ID with Copy, sign-in method,
email verified, account dates, language, password reset and verification emails, sign out, delete account, version and privacy policy.
Not signed in, or signed in with an account that is not on the list, the app runs the offline demo and the chip's dialog says
which of the two it is; an account that is not on the list sees its account ID on the profile, to send to the team.
Google sign-in on Android opens Google's sign-in page through Firebase (`signInWithProvider`), so it works only after the
Google provider is on and the SHA-1 and SHA-256 of the key that signed the APK are added to the Android app in Firebase.

To try it against local Firebase emulators (Auth on 9099, Database on 9000) instead of the real project:
`flutter run -d chrome --dart-define=FIREBASE_EMULATOR=127.0.0.1`.

Data contract: see `CLAUDE.md` / report Table 7.1. All reads and writes are in `lib/data/farm.dart`.

## How the parts fit

```
lib/
  main.dart              app shell: rail on wide screens, bottom bar on phones, language menu, connection chip
  theme.dart             Furrow colours and Red Hat fonts (bundled in assets/fonts, no download needed)
  data/rules.dart        Tables 6.2 and 6.3, dry limit (6.2), config document
  data/farm.dart         simulated ESP32 (6.2 to 6.4), Firebase sync, who simulates (one copy at a time)
  data/expert.dart       Ask an expert: rule answers and the spray/dose guard
  data/ai_expert.dart    Ask an expert: Gemini through Firebase AI Logic
  leaf/                  classifier: engine_tflite.dart (Android), engine_web.dart + web/leaf_model.js (web)
  screens/, widgets/     the six screens, chart, moisture scale, confirm button
```

The simulator follows the web app exactly: one open copy (web or phone) becomes the simulated ESP32 and writes the ESP32's paths;
it steps aside when `device/source` is `"esp32"` or another copy holds a fresh heartbeat.

## The leaf model

`assets/model` is a link to the repo's `model/` folder, so the web app and the Flutter app always use the same files:
`leaf.tflite` for Android, `labels.json`, and the results: `metrics.json` (Android) and `metrics_web.json` (web). The web build serves `model.json` + `weights.json` from `web/model/` (also links to `model/`), so the Android app does not carry them.
On Android the photo is decoded and classified in a background isolate (`lib/leaf/engine_tflite.dart`), so the screen never freezes.
To retrain on your own computer, see `../training/README.md`; `--install` updates `model/` and both apps pick it up.

On Windows, git may check out the link as a small text file. Fix it once with
`git config core.symlinks true` and a fresh clone (run the terminal as administrator or turn on Developer Mode),
or replace `flutter_app/assets/model` with a copy of `model/` and `flutter_app/web/model/*.json` with copies of `model/model.json` and `model/weights.json`.
