// TEMPLATE. Copy this file to secrets.h (same folder) and fill it in.
// secrets.h is in .gitignore: never commit real passwords or keys.
// Without secrets.h the firmware still builds (with these empty values) but
// stays offline and says so on the serial monitor.
#pragma once

// Wi-Fi at the field (2.4 GHz; the ESP32 has no 5 GHz).
#define WIFI_SSID ""
#define WIFI_PASSWORD ""

// Firebase: the web API key is the one in index.html (it is not secret; the
// database rules protect the data). The email and password are the field
// unit's OWN account: create it in the Firebase console (Authentication,
// Users, Add user) and add its UID to members in the database (README.md).
#define FIREBASE_API_KEY ""
#define DEVICE_EMAIL ""
#define DEVICE_PASSWORD ""

// Farm name: the title of every alert on the phone.
#define FARM_NAME "Farm"

// ---- Alerts through ntfy (free and open source, no account needed) ----
// 1. Install the ntfy app on each phone that should get alerts (Android:
//    F-Droid or Play Store; iPhone: App Store).
// 2. Make up a long, hard-to-guess topic name: "farm-b18-" followed by 12 or
//    more random letters and digits that you choose (do not copy an example).
//    On the public server anyone who knows the name can read the alerts, so
//    treat it like a password.
// 3. In the app: Subscribe to topic, type the same name, keep the server
//    "ntfy.sh" (or your own server).
// Leave NTFY_TOPIC empty to turn alerts off.
#define NTFY_SERVER "https://ntfy.sh"  // or your own ntfy server, e.g. "http://192.168.1.20"
#define NTFY_TOPIC ""
#define NTFY_TOKEN ""  // only for a protected topic on your own server: an access token "tk_..."
