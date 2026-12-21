# Smart Farming capstone: context for Claude Code

Final-year E&TC capstone, Group B-18, AISSMS IOIT Pune (SPPU), 2026–27.
Title: **AI-Enabled Crop Monitoring and Irrigation System**.
Team: Vedant Kasat, Aditi Singh, Gauri Meher. Guide: Mrs. R. S. Pawar. Coordinator: Rohit Deshmukh.

The Stage-I report is the source of truth. When code and report disagree, follow the report or flag it.

## What is in this repo

- `index.html`: the web app's page. Its style is in `css/app.css`; its code is in `js/`: `strings.js` (generated, see i18n below), `lang.js` (language helpers), `chat.js` (the Ask an expert engine) and `app.js` (everything else). No build step; TF.js loads only when a leaf is checked. Live on GitHub Pages at https://vedantkasat.github.io/smart-farming-web/. The Flutter web build is served at `/app/`. `.github/workflows/pages.yml` deploys both on every push to `main` (Pages source: GitHub Actions).
- `model/`: leaf disease model for TensorFlow.js. `model.json` is the topology. `weights.json` holds base64 of the float16 weights, because the claude.ai artifact host can't serve `.bin`. `labels.json` lists the classes (all 38 PlantVillage classes in the shipped model); both apps take the leaf-check crop list and class count from it, so a retrained model needs no code change. Each label's crop, name and advice keys are under `diseases` in `i18n/strings.json` (all 38 PlantVillage classes are there); a label missing from it still works and shows its own English words. `metrics.json` has the measured results of the Android model (`leaf.tflite`) and `metrics_web.json` those of the web model (`model.json`); each app shows its own.
- `flutter_app/`: the Flutter app (Android + web), a full port of the web app. `assets/model` links to `model/` (Android bundles `leaf.tflite`, `labels.json`, `metrics.json`; the web build reads `metrics_web.json`); `web/model/` links to `model/model.json` and `weights.json`, which only the web build serves. Firebase sync and the simulator are in `lib/data/farm.dart`.
- `model/leaf.tflite`: the Android model, MobileNetV3Large with the same 38 classes. The web gets a MobileNetV2 instead, because TF.js's CPU backend can't run MobileNetV3's hard-swish. Both take 224 × 224 RGB in 0 to 255 and rescale inside the model.
- `training/`: scripts that trained and converted the earlier 23-class model (MobileNetV2 frozen + softmax head, PlantVillage colour, ≤320 images per class, 70/15/15 split, seed 42). `train_local.py` retrains on a laptop and exports for both apps (see `training/README.md`). The shipped 38-class models (v3, 19 Dec 2026) were trained separately: all layers fine-tuned on all 54,305 PlantVillage colour images (70/15/15 split) plus 19,265 field photos (PlantDoc photos and leaf crops, AppleLeaf9, Tomato-Village), half of each batch from field photos.
- `firebase/database.rules.json`: Realtime Database rules. Only signed-in accounts listed under `members/{uid}: true` can read or write; pump commands must be ON, OFF or AUTO. The one exception is `aiReports/`: any signed-in app (anonymous too) can add a report, but not read, change or delete one. The members list is edited by hand in the Firebase console.
- `i18n/strings.json`: every word both apps show, in English, Hindi and Marathi. Edit it, then run `python3 i18n/build.py`, which checks it and writes it into `js/strings.js` and `flutter_app/lib/i18n_strings.dart`. `python3 i18n/build.py --check` fails if either is out of date. Firebase records stay in English; both apps translate alerts, pump runs and fault messages when they show them, so keep the English wording in `farm.dart` and `js/app.js` in step with `fromEnglish` in the JSON. Hindi and Marathi use Noto Sans Devanagari (bundled in the Flutter app, Google Fonts on the web).
- Ask an expert: one offline answer engine, written twice, `js/chat.js` and `flutter_app/lib/chat/engine.dart`, kept line for line the same. It answers from the farm data read at the moment of the question (`chatSnap()` in `js/app.js`, `chatSnapOf()` in `lib/chat/farm_snapshot.dart`). `i18n/chat.json` has the question patterns and the words that pick the reply language. `i18n/chat_cases.json` has 112 farmer questions; `node i18n/test_chat.js` (web) and `flutter test test/chat_engine_test.dart` (Android) must both give `i18n/chat_golden.json`. After a change, read the new answers with `node i18n/test_chat.js --print`, then `--update`. Gemini gets `chatPrompt()`: the rules, the farm data in English and the engine's own answer; greetings and dose questions never go to it.
- The design follows the "Hallmark" Furrow theme (warm paper, ink rules, one tangerine accent, Red Hat fonts). Keep that look.

## Firebase

Project `smart-farming-app-49954`, Realtime Database in `asia-southeast1`. Both apps have a **Team sign-in** (Email/Password) that stays signed in between visits; anyone not signed in gets an anonymous session, which the rules turn away, so they see the offline demo. In the Flutter app the sign-in is in `lib/data/farm.dart` (`signIn`, `signOut`, `_initCloud`) and `lib/widgets/sign_in.dart`. The web API key is public by design and restricted to 6 Firebase APIs. `vedantkasat.github.io` is an authorised domain.

Data contract (report Table 7.1). Change it here first, then in the app and the firmware:

| Path | Writer | Fields |
|---|---|---|
| `sensors/latest` | ESP32 | moisture, temperature, humidity, timestamp |
| `sensors/history/{0..399}` | ESP32 | + pump, seq (ring buffer, one point per 5 min) |
| `pump/command` | App | command: ON / OFF / AUTO, requestedAt (ESP32 deletes it after applying) |
| `pump/status` | ESP32 | state ON/OFF, mode AUTO/MANUAL, startTime, runMin |
| `pump/runs/{0..19}` | ESP32 | run log |
| `config` | App | crop, stage, soil, fc, wp, p, dryLimit, maxRunMin, loc |
| `alerts/{key}` | ESP32, App | type, title, message, time, ack |
| `disease/{push}` | App | class, crop, name, confidence, accepted, time |
| `device` | ESP32 | heartbeat, firmware, rssi, source ("esp32" or "simulator"), fault |
| `aiReports/{push}` | App | question, answer, lang, model, time ("Report this answer" in Ask an expert; Google Play requires it) |

Until the hardware exists, one open copy of the app acts as a **simulated ESP32** and writes those paths. It steps aside when `device.source == "esp32"`.

## Rules the system follows (from the report)

- Dry limit = FC − p × (FC − WP). Pump starts at the dry limit and stops at field capacity. Sensitive growth stage: p × 0.75.
- Soils (FC/WP %): sandy 12/5, loam 25/12, clay or black cotton 36/22. Crops (p): tomato 0.40, onion 0.30, maize 0.55.
- Faults (Table 6.4): no valid reading for 3 cycles; reading outside 0–100% is rejected; moisture changes < 0.5% for 30 min while the pump is ON. A fault switches the pump off and blocks Auto. Maximum run 30 min.
- Manual ON/OFF takes priority over Auto; "Return to Auto" ends manual mode. Every pump command needs a confirm step.
- Design decisions: no rain sensor, no water tank or water-quantity measurement. No plot area and no plot map in the apps (dropped Nov 2026; area was records-only). Field location is kept. **Report Table 7.1 still lists `area`: update the report.** Keep the hardware asset-light.
- Farmers get alerts on WhatsApp/SMS, sent through an online SMS service over the ESP32's Wi-Fi (there is no 4G module). The app supports English, Hindi and Marathi.
- Disease results below 0.70 confidence are rejected. The "Ask an expert" chat uses Gemini (`gemini-3.8-flash` through Firebase AI Logic, Gemini Developer API) with the live farm data, and falls back to the rule answers in `answer()` when Gemini is unreachable or AI Logic is off. It **never gives pesticide products or doses**: spray and dose questions never go to Gemini, and a reply that names a dose or an active ingredient is replaced. It points to the Kisan Call Centre (1800-180-1551) or the local KVK.

## Measured results (do not invent numbers)

- Classical models on 2,728 PlantVillage tomato test images: SVM 97.58%, Random Forest 96.04%, KNN 94.9%, Decision Tree 84.8%, Naive Bayes 68.1%.
- MobileNetV2 in the team's Colab run (5 frozen + 5 fine-tune epochs, same 2,728 images): 87.3% (macro F1 0.84), int8 TFLite 84.4%, 2.74 MB, 11.9 ms per image.
- Shipped models in `model/` (v3, 38 classes, 8,162 held-out PlantVillage photos): Android MobileNetV3Large 99.51%, web MobileNetV2 98.84%. Tomato only (2,728 photos, the same set as the classical models): 99.52% and 98.24%. Field photos (236 held-out PlantDoc photos, all 38 classes): 74.2% and 70.8%.
- The way the apps use the model (user picks the crop, no result below 0.70) on PlantDoc field photos: Android answers 82% and is right on 90.7% of those; web answers 77% and is right on 89.6%. Apple orchard photos (1,159, AppleLeaf9): 98.7% and 98.1% of answers right. Rajasthan tomato photos (164, Tomato-Village, early blight, late blight, healthy only): 100% and 96.8%.
- Previous v2 models (12 Dec): 99.49% / 99.08% lab, 67.4% / 66.9% PlantDoc field; in the app way, v2 Android was right on 87.1% of PlantDoc answers, 59.7% of apple orchard answers and 26.7% of Rajasthan tomato answers.
- Earlier 23-class web model (1,080 test images): 91.5%; on field photos of its 23 classes (148 photos) it got 25.7%, where the new Android model gets 60.8%. Tomato-only on 492 test images: 86.4%. DenseNet121 on the same split: 91.7% tomato, 94.5% all classes, 7.4 MB.
- Not measured yet: speed on a real phone or in a browser tab, and photos the team takes.
- Never fill a results table with made-up numbers. Unmeasured entries say "Not measured" or "Stage II".

## Open work

1. Flutter app built in `flutter_app/` (Android + web). Android app is registered in Firebase (App ID in `lib/firebase_options.dart`). CI publishes the APK as the `apk-latest` pre-release. Both apps are live (web root and `/app/`); keep them in step until the team retires `index.html`.
2. ESP32 firmware (when hardware is finalised): follow the data contract, set `device.source = "esp32"`, use NTP time, enforce max run in manual mode too.
3. Team email sign-in is in both apps. In the Firebase console: turn on Email/Password, add the team and ESP32 accounts, list their UIDs under `members`, publish the rules, then turn anonymous sign-in off.
4. Field-test the disease model on the team's own leaf photos (the guide requires it). Fine-tune MobileNetV2 for longer on a Colab GPU to approach the published ~98%.
5. Disease detection must cover more crops than tomato; the web model already has tomato, potato, maize, grape and bell pepper.

## Working style

- Vedant prefers things built right away; changes come later.
- Releases: free signed APKs on GitHub Releases from a `v<version>` tag (`.github/workflows/android-release.yml`); Google Play is optional and later. `play-store/RELEASE.md` has the release steps, `play-store/data-safety.md` the form answers (update it when the app starts sending new data), `privacy.html` the privacy policy. CI builds the Play bundle and checks it (`play-store/check_bundle.sh`). Never commit the release keystore or its passwords (CI reads the `SF_RELEASE_*` secrets).
- Keep commits small and describe them plainly. Don't commit service-account keys or other secrets.
