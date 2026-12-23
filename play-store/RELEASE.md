# Releasing Smart Farming

The app is released **for free** on this repository's [Releases page](https://github.com/vedantkasat/smart-farming-web/releases): anyone can download the APK there and install it. Google Play is an optional later step, because its developer account has a one-time fee; everything for it is ready in this folder (part 2).

The steps below are the ones only the team can do, because they involve a signing key that must stay private, a public contact address, or the Firebase console.

Files in this folder:

| File | What it is |
|---|---|
| `RELEASE.md` | These steps |
| `../privacy.html` | Privacy policy, published at `https://vedantkasat.github.io/smart-farming-web/privacy.html` once merged to main |
| `device_test.sh` | CI tests on an Android emulator, which also take the screenshots |
| `check_bundle.sh` | CI check of the Play bundle against Play's rules (for part 2) |
| `store-listing.md` | Play listing text in English, Hindi and Marathi, made by `listing.py` (for part 2; the text also suits a website or a poster) |
| `data-safety.md` | Answers for Play's Data safety and App content forms (for part 2) |
| `art/icon-512.png`, `art/feature-graphic.png` | Icon and feature graphic, drawn by `make_icons.py` |

## What CI does

- **Flutter app** workflow, on every push: tests, the APK, the Play bundle with its rule check, and the web build. A second job runs the app on an Android 15 emulator: the leaf model on the device, screenshots of every screen in English, Hindi and Marathi (artifact `play-store-screenshots`), and the release APK started with the network off. On main it also updates the team's test build at the `apk-latest` pre-release.
- **Android release** workflow, when a version tag such as `v1.0.0` is pushed: one APK per phone type (about 25 to 32 MB each), obfuscated and signed with the release key, published as a numbered release with SHA-256 sums, the certificate fingerprint, install steps and the debug symbols. It refuses a tag that does not match the version in `pubspec.yaml`, a commit that is not on main, or a missing release key.

## Part 1: free release on GitHub

### 1. Release key

Every APK we hand out must be signed with the same key. Android installs an update only if its key matches, so a lost key means everyone has to uninstall and reinstall. Make the key once, on your own computer (`keytool` comes with Java and Android Studio):

```
keytool -genkeypair -v -keystore release-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias release
```

Choose a strong password and keep the `.jks` file and its password in two safe places (for example a password manager and an offline copy). **Never commit it to the repository.**

Then give it to CI: in GitHub, Settings > Secrets and variables > Actions > New repository secret, add:

- `SF_RELEASE_KEYSTORE_BASE64`: the keystore file as base64. On Linux: `base64 -w0 release-keystore.jks`; macOS: `base64 -i release-keystore.jks`; Windows PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("release-keystore.jks"))`.
- `SF_RELEASE_STORE_PASSWORD` and `SF_RELEASE_KEY_PASSWORD`: the password(s) you chose.
- `SF_RELEASE_KEY_ALIAS`: `release`.

Anyone who can push a branch can run a workflow that uses these secrets, so give write access only to the team.

To build a signed APK on your own computer instead, create `flutter_app/android/key.properties` (git-ignored) with `storeFile=/full/path/to/release-keystore.jks`, `storePassword=...`, `keyAlias=release` and `keyPassword=...`.

The `apk-latest` test build is signed with this key too once the secrets exist. Phones with an older `apk-latest` (debug key) must uninstall it once.

### 2. Privacy policy contact

Replace `CONTACT_EMAIL` (twice) in `privacy.html` with the email address for privacy questions. It is shown publicly.

### 3. Firebase console (all free on the Spark plan)

- **Publish the database rules again** (Realtime Database > Rules): paste `firebase/database.rules.json`, or run `npx firebase-tools deploy --only database --project smart-farming-app-49954` from the repository root (it reads `firebase.json`). This version checks what is written to `config`, `alerts` and `disease` (known crops and soils, numbers in range, pump run 1 to 120 minutes, text length limits), on top of `aiReports/` from the last version. CI tests every write the apps and the ESP32 make against it (`tests/rules_test.mjs`).
- **Password reset emails** (Authentication > Templates, optional): the profile page and the sign-in box send Firebase's reset and verification emails. They work as they are; here you can set the sender name and the wording.
- **Sign-in methods** (Authentication > Sign-in method): turn on **Email/Password** and **Google** (choose a support email). Keep **Anonymous** on: both apps start with an anonymous session, and reports need it.
- **Google sign-in on Android** (Project settings > Your apps > the Android app > Add fingerprint): add the SHA-1 and the SHA-256 of every key that signs an APK people install: the test key that signs `apk-latest` (print it with `keytool -printcert -jarfile app-release.apk`, or `apksigner verify --print-certs`), the release key once you make one, and Play's app signing key if you publish on Play (part 2). Without the right fingerprint, Google sign-in on that APK fails, while email sign-in still works.
- **Authorized domains** (Authentication > Settings): `vedantkasat.github.io` must stay on the list, or Google sign-in on the website fails.
- **New accounts:** anyone can now make an account in the app, but it gets live data only after you add its account ID under `members` (the app shows the ID with a Copy button). Turn on **Email enumeration protection** if it is not on.
- **Firebase AI Logic** (Build > AI Logic): switch it on with the Gemini Developer API, if not done yet. Until then "Ask an expert" answers from the app's own rules.
- **Gemini tier:** on the free tier, Gemini prompts may be used by Google to improve its products and read by reviewers. The privacy policy says so. If the project ever moves to a paid plan, update the policy.
- **App Check** (optional, free): it lets Firebase turn away requests that don't come from the real app. Add the release key's SHA-256 (printed in every release's notes, or `keytool -list -v -keystore release-keystore.jks`) under Project settings > Your apps > the Android app > Add fingerprint. Then App Check > Apps > the Android app > Play Integrity > register, and in its advanced settings stop requiring that the app is recognized by Play (`PLAY_RECOGNIZED`, which an app not on Play cannot get) and set the minimum device integrity level to device integrity. If asked, link the Google Cloud project to Play Integrity; that needs no payment. Leave **enforcement off** until the web app also sends App Check tokens, or the web app loses access.

### 4. A release

1. Set the version in `flutter_app/pubspec.yaml`, for example `version: 1.0.0+1`. For every new release raise both: `1.0.1+2`.
2. Merge to main.
3. Tag that commit and push the tag: `git tag v1.0.0 && git push origin v1.0.0` (or GitHub > Releases > Draft a new release > choose a tag `v1.0.0` on main > Publish; the workflow then adds the files). The tag must be `v` plus the version name.
4. The **Android release** workflow publishes the release. Share its link. People install `smart-farming-<version>-arm64-v8a.apk`; the release notes say which file and how. For updates without checking the page, they can add the repository in [Obtainium](https://github.com/ImranR98/Obtainium), a free, open-source app.

Keep `debug-symbols-<version>.zip` from the release for reading crash reports: `flutter symbolize -i <stack trace file> -d symbols/app.android-arm64.symbols`.

### F-Droid

F-Droid's main catalogue builds every app from source and accepts only free and open-source libraries. This app uses Firebase (sign-in, the farm database, App Check) and Gemini through Firebase AI Logic, which are free of charge but not open source, so F-Droid would refuse it as it is. Getting in would need a separate build without Firebase, which would lose the live farm data and the Gemini answers. The repository also needs an open-source licence file first. GitHub Releases with Obtainium gives people the same free downloads and updates today.

## Part 2: Google Play (later, has a fee)

Play adds the store's reach and automatic updates. The app already meets Play's rules, and CI checks the bundle on every push.

### 1. Google Play developer account

Create it at [play.google.com/console](https://play.google.com/console/signup) with a Google account the team will keep. A personal account is the simple choice for a student project (an organisation account needs a D-U-N-S number).

- One-time fee of US$25, by credit or debit card (not prepaid).
- Google may ask for a government ID and a card in the same legal name.
- Verify an Android phone with the Play Console app before publishing.

New personal accounts must run a **closed test with at least 12 testers, opted in for 14 days in a row**, before the app can go to production. Plan for that (step 5).

### 2. A test account for Google's reviewers

Without signing in, the app runs as an offline demo. To let reviewers see live data:

1. Firebase console > Authentication > Users > Add user, with an email and password made for the review (not anyone's real password).
2. Realtime Database > Data > `members` > add the new user's UID with the value `true`.
3. Give the email and password in Play Console > App content > App access (wording in `data-safety.md`).

### 3. Create the app in Play Console

Create app: name **Smart Farming: Irrigation**, default language **English (India) – en-IN**, App, Free. Accept the declarations (they are yours to accept).

The package name `com.aissmsioit.b18.smartfarming` is fixed for ever after the first upload.

### 4. Store listing and App content

- Main store listing: copy from `store-listing.md`. Add Hindi (hi-IN) and Marathi (mr-IN) under Manage translations > Add your own translations.
- Graphics: `art/icon-512.png`, `art/feature-graphic.png`, and at least 2 phone screenshots per language from the `play-store-screenshots` artifact (the files start with `en-`, `hi-` and `mr-`).
- App content: answer each form as in `data-safety.md`.

### 5. Closed test (12 testers, 14 days)

1. Get the bundle: open the latest successful **Flutter app** run on main in GitHub Actions and download `smart-farming-play-bundle`. Check the run summary says it was signed with the release key.
2. Test and release > Testing > Closed testing > Create track (or use Alpha) > Create release. Play offers Play App Signing on the first upload: choose to use your own key and upload the release key as Play asks, so the Play app and the GitHub APKs share one key and update each other. Upload `app-release.aab`. Upload `mapping.txt` too if Play asks for a deobfuscation file.
3. Testers: add an email list with at least 12 people, save, and send them the opt-in link. They must opt in and keep the app installed for 14 days in a row.
4. If Play signs with a new key instead, anyone with an APK from GitHub must uninstall it before installing from Play.

### 6. Production

After 14 days, Play Console shows **Apply for production**. Answer the questions about the test, then create a production release with the same (or a newer) bundle and send it for review.

### 7. App Check for the Play version

Play Console > Test and release > App integrity > App signing: if Play signs with a different key from the release key, add that SHA-256 in Firebase too (part 1, step 3).

### Every new Play version

Raise the version as in part 1 (the number after `+` must go up for every upload), then upload `app-release.aab` from the `smart-farming-play-bundle` artifact of that commit's Flutter app run, and keep its `symbols/`.

Google Play raises the required target API about once a year (36 since 31 August 2026). The CI check fails when Flutter's default falls behind; then update Flutter.
