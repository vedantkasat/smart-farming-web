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

// Farm name: the first word of every SMS/WhatsApp message.
#define FARM_NAME "Farm"

// ---- SMS: pick one service (README.md compares them) ----
// ALERT_SMS_NONE, ALERT_SMS_FAST2SMS or ALERT_SMS_TWILIO
#define ALERT_SMS ALERT_SMS_NONE
// Up to 3 numbers, with country code, comma-separated: "+919876543210,+919812345678"
#define SMS_NUMBERS ""

#define FAST2SMS_API_KEY ""

#define TWILIO_ACCOUNT_SID ""
#define TWILIO_AUTH_TOKEN ""
#define TWILIO_FROM_NUMBER ""  // the number Twilio gave you, e.g. "+15551234567"

// ---- WhatsApp through CallMeBot (free, personal use) ----
// Each phone first sends the activation message to CallMeBot and gets its own
// API key (README.md). Up to 3 pairs: "+919876543210:123456,+919812345678:654321"
#define CALLMEBOT_PHONES_AND_KEYS ""
