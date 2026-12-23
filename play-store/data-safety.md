# Play Console answers: Data safety, and the other App content forms

Answers for **Policy and programs > App content** in Play Console, worked out from what the code does (December 2026). The person submitting them is responsible for them, so read each one against the app before you submit. If the app changes what it sends, update this file and the form.

What the answers rest on:

- Leaf photos are decoded and checked on the phone (`lib/leaf/engine_tflite.dart`) and never leave it. Data handled only on the device does not count as collected.
- The only Android permission is `INTERNET` (the CI bundle check prints the full list).
- No ads, analytics, crash reporting or tracking SDKs.
- Firebase (Auth, Realtime Database, App Check, Installations, AI Logic) acts for us. Google's [Firebase data disclosure page](https://firebase.google.com/docs/android/play-data-disclosure) lists what each SDK collects.
- "Ask an expert" uses the Gemini Developer API through Firebase AI Logic. On the no-cost tier, Google's terms let Google use prompts and replies to improve its products and let human reviewers read them. That goes beyond a service provider acting only for us, so the chat and the field location in it are answered as **shared**. If the Firebase project moves to a paid plan (Blaze), Gemini no longer uses the data this way: then change those two rows to "not shared" and update `privacy.html`.

## Data safety

### Data collection and security

| Question | Answer |
|---|---|
| Does your app collect or share any of the required user data types? | Yes |
| Is all of the user data collected by your app encrypted in transit? | Yes (Firebase and Gemini use HTTPS only) |
| Which of the following methods of account creation does your app support? | Username and password, and OAuth (Sign in with Google). Accounts are deleted in the app (Profile > Delete account) or on request: link `https://vedantkasat.github.io/smart-farming-web/privacy.html#delete` |
| Do you provide a way for users to request that their data is deleted? | Yes. Link: `https://vedantkasat.github.io/smart-farming-web/privacy.html#delete` |

### Data types

Answer "No" for every type not listed here (financial info, health, photos and videos, audio, files, calendar, contacts, web browsing, app info and performance, precise location, name, phone, address, and the rest).

| Category > Data type | Collected | Shared | Processed ephemerally | Required or optional | Purposes |
|---|---|---|---|---|---|
| Location > Approximate location | Yes | Yes | No | Optional | App functionality |
| Personal info > Email address | Yes | No | No | Optional | App functionality, Account management |
| Personal info > Name | Yes | No | No | Optional | App functionality, Account management |
| Personal info > User IDs | Yes | No | No | Required | App functionality, Fraud prevention, security, and compliance |
| Messages > Other in-app messages | Yes | Yes | No | Optional | App functionality |
| App activity > Other user-generated content | Yes | No | No | Optional | App functionality |
| Device or other IDs | Yes | No | No | Required | App functionality, Fraud prevention, security, and compliance |

Why each row:

- **Approximate location:** the field location the user types in Field setup (a village or town). It is saved in the farm database for team members and sent to Gemini inside the "Ask an expert" farm summary. The app never reads the phone's location.
- **Email address:** sign-in and account creation only (Firebase Authentication, email or Google). Optional because the app works without signing in.
- **Name:** the name Google passes to Firebase Authentication with Sign in with Google, and an optional display name the person types on the profile page. Both stay in Firebase Authentication and are shown only to that person, in the app.
- **User IDs:** the random Firebase account ID (anonymous when not signed in) sent with every database and Gemini request.
- **Other in-app messages:** questions and recent chat sent to Gemini, and answers the user reports (stored under `aiReports/`).
- **Other user-generated content:** farm data team members create: field settings, pump commands, alerts and leaf check results (crop, disease, confidence; not the photo).
- **Device or other IDs:** the Firebase installation ID and the App Check (Play Integrity) token.

## Other App content forms

| Form | Answer |
|---|---|
| Privacy policy | `https://vedantkasat.github.io/smart-farming-web/privacy.html` (live once this branch is merged to main and the Pages workflow has run; fill in the contact email first) |
| App access | All or some functionality is restricted. Add a team test account for Google's reviewers (see `RELEASE.md`, step 5) with the note: "Without signing in, every screen runs as an offline demo. To see live farm data, tap the account icon (or the Offline demo chip on phones), choose Team sign-in, and use this account." |
| Ads | No, my app does not contain ads |
| Content rating | Fill in the questionnaire with category **Utility, Productivity, Communication, or Other**. Answer No to violence, sexual content, language, controlled substances, gambling and crude humour. Users can interact or exchange content: No. Shares the user's location with other users: No. Digital purchases: No. The questionnaire may ask about AI-generated content: answer Yes, the app has an AI chat whose answers users can report in the app. |
| Target audience and content | Ages **18 and over** only. Not designed to appeal to children. |
| News app | No |
| COVID-19 contact tracing or status | No |
| Data safety | As above |
| Government app | No |
| Financial features | My app doesn't provide any financial features |
| Health | My app does not have any health features |
| Advertising ID | No (the app does not use the advertising ID) |

## Store settings

| Setting | Answer |
|---|---|
| App or game | App |
| Free or paid | Free (cannot be changed to paid later) |
| Category | Tools |
| Tags | Choose up to five that describe the app |
| Contact email | The same address as in the privacy policy (shown publicly) |
| Website | `https://vedantkasat.github.io/smart-farming-web/` |
| Countries | India (add others later if wanted) |
