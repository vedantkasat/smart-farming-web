# Putting Smart Farming on Google Play

Everything that can be done in code is done: the release build, the checks, the store text and graphics, the privacy policy and the form answers. The steps below are the ones only the account owner can do, because they involve a payment, an ID check, accepting Google's terms, or a signing key that must stay private.

Files in this folder:

| File | What it is |
|---|---|
| `RELEASE.md` | These steps |
| `store-listing.md` | App name, short and full description in English, Hindi and Marathi (made by `listing.py`) |
| `data-safety.md` | Answers for the Data safety form and the other App content forms |
| `art/icon-512.png`, `art/feature-graphic.png` | Store icon and feature graphic (drawn by `make_icons.py`) |
| `check_bundle.sh` | CI check of the bundle against Play's rules |
| `device_test.sh` | CI tests on an Android emulator, which also take the store screenshots |
| `../privacy.html` | Privacy policy, published at `https://vedantkasat.github.io/smart-farming-web/privacy.html` once merged to main |

## What CI does on every push

The **Flutter app** workflow builds the release app bundle (`.aab`) next to the test APK and fails if the bundle breaks a Play rule: target API below 36, a 64-bit native library not aligned for 16 KB pages, a debuggable build, or web-only files inside. The run summary shows the bundle check, including the download size per phone type. A second job runs the app on an Android 15 emulator: the leaf model on the device, screenshots of every screen in English, Hindi and Marathi, and the release APK started with the network off.

Artifacts of each run:

- `smart-farming-play-bundle`: `app-release.aab` (upload this), `mapping.txt` and `symbols/` (keep them for reading crash reports).
- `play-store-screenshots`: 18 screenshots at 1080 x 1920, ready for the listing.
- `smart-farming-apk`: the test APK, as before.

## One-time steps

### 1. Google Play developer account

Create it at [play.google.com/console](https://play.google.com/console/signup) with a Google account the team will keep. A personal account is the simple choice for a student project (an organisation account needs a D-U-N-S number).

- One-time fee of US$25, by credit or debit card (not prepaid).
- Google may ask for a government ID and a card in the same legal name.
- Verify an Android phone with the Play Console app before publishing.

New personal accounts must run a **closed test with at least 12 testers, opted in for 14 days in a row**, before the app can go to production. Plan for that (step 8).

### 2. Upload key

Google Play signs the app for phones with its own key (Play App Signing). You sign each upload with an **upload key** that only you keep. Make it once, on your own computer (keytool comes with Java and Android Studio):

```
keytool -genkeypair -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Choose a strong password and keep the `.jks` file and its password in two safe places (for example a password manager and an offline copy). **Never commit it to the repository.** If it is lost, Play can reset the upload key, but that takes a support request and a few days.

Then choose how bundles get signed:

- **In CI (easiest):** in GitHub, Settings > Secrets and variables > Actions > New repository secret, add:
  - `SF_UPLOAD_KEYSTORE_BASE64`: the keystore file as base64. On Linux or macOS: `base64 -w0 upload-keystore.jks` (macOS: `base64 -i upload-keystore.jks`). On Windows PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("upload-keystore.jks"))`.
  - `SF_UPLOAD_STORE_PASSWORD` and `SF_UPLOAD_KEY_PASSWORD`: the password(s) you chose.
  - `SF_UPLOAD_KEY_ALIAS`: `upload`.

  Anyone who can push a branch to the repository can run a workflow that uses these secrets, so give write access only to the team.
- **On your own computer:** create `flutter_app/android/key.properties` (git-ignored):

  ```
  storeFile=/full/path/to/upload-keystore.jks
  storePassword=...
  keyAlias=upload
  keyPassword=...
  ```

  and run `flutter build appbundle --release --obfuscate --split-debug-info=build/symbols` in `flutter_app/`.

Without either, the bundle is signed with the debug key, which Play refuses. The CI bundle check says which key signed it.

### 3. Privacy policy contact

Replace `CONTACT_EMAIL` (twice) in `privacy.html` with the email address for privacy questions. It is shown publicly. Use the same address as the Play listing's contact email.

### 4. Firebase console

- **Publish the database rules again** (Realtime Database > Rules): paste `firebase/database.rules.json`. This version adds `aiReports/`, where the app saves answers people report.
- **Firebase AI Logic** (Build > AI Logic): switch it on with the Gemini Developer API, if not done yet. Until then "Ask an expert" answers from the app's own rules.
- **Gemini tier:** on the free Spark plan, Gemini prompts may be used by Google to improve its products and read by reviewers. The privacy policy and the Data safety answers say so. If the project moves to the paid Blaze plan, tell whoever maintains the app so both can be updated.

### 5. A test account for Google's reviewers

Without signing in, the app runs as an offline demo. To let reviewers see live data:

1. Firebase console > Authentication > Users > Add user, with an email and password made for the review (not anyone's real password).
2. Realtime Database > Data > `members` > add the new user's UID with the value `true`.
3. Give the email and password in Play Console > App content > App access (wording in `data-safety.md`).

### 6. Create the app in Play Console

Create app: name **Smart Farming: Irrigation**, default language **English (India) – en-IN**, App, Free. Accept the declarations (they are yours to accept).

The package name `com.aissmsioit.b18.smartfarming` is fixed for ever after the first upload.

### 7. Store listing and App content

- Main store listing: copy from `store-listing.md`. Add Hindi (hi-IN) and Marathi (mr-IN) under Manage translations > Add your own translations.
- Graphics: `art/icon-512.png`, `art/feature-graphic.png`, and at least 2 phone screenshots per language from the `play-store-screenshots` artifact (the files start with `en-`, `hi-` and `mr-`).
- App content: answer each form as in `data-safety.md`.

### 8. Closed test (12 testers, 14 days)

1. Get the bundle: open the latest successful **Flutter app** run on main in GitHub Actions and download `smart-farming-play-bundle`. Check the run summary says it was signed with the upload key.
2. Test and release > Testing > Closed testing > Create track (or use Alpha) > Create release. Play offers Play App Signing on the first upload; accept it. Upload `app-release.aab`. Upload `mapping.txt` too if Play asks for a deobfuscation file.
3. Testers: add an email list with at least 12 people, save, and send them the opt-in link. They must opt in and keep the app installed for 14 days in a row.
4. Anyone who has the test APK from GitHub (apk-latest) must uninstall it before installing from Play, because the two are signed with different keys.

### 9. Production

After 14 days, Play Console shows **Apply for production**. Answer the questions about the test, then create a production release with the same (or a newer) bundle and send it for review.

### 10. App Check (after the first upload)

App Check proves requests come from the real app. The app already sends Play Integrity tokens in release builds; Firebase needs to know the app's signing key.

1. Play Console > Test and release > App integrity > App signing: copy the **SHA-256 of the app signing key**.
2. Firebase console > Project settings > Your apps > the Android app > Add fingerprint: paste it.
3. Firebase console > App Check > Apps > the Android app > Play Integrity > register. If asked, link the Google Cloud project in Play Console > App integrity > Play Integrity API.
4. Leave **enforcement off** for now. The web app does not send App Check tokens yet, so enforcing would cut it off. Watch the App Check metrics; once the web app is registered too, enforce Realtime Database and AI Logic.

## Every new version

1. Raise the version in `flutter_app/pubspec.yaml`: `version: 1.0.1+2` (the number after `+` must go up for every upload).
2. Push to main and wait for the Flutter app workflow.
3. Download `smart-farming-play-bundle`, upload `app-release.aab` to the track you want, and keep `symbols/` for that version: `flutter symbolize -i <stack trace file> -d symbols/app.android-arm64.symbols` turns an obfuscated Dart crash back into readable lines.

Google Play raises the required target API about once a year (36 since 31 August 2026). The CI check fails when Flutter's default falls behind; then update Flutter.
