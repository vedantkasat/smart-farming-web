// Field unit settings. Everything that depends on the final hardware is in
// the first section, so changing a sensor or a pin means editing only here.
// Passwords and keys do NOT go here: they go in secrets.h (see secrets.example.h).
// The full pin map, with wiring and power notes, is in firmware/README.md.
#pragma once

// ============================ Hardware ============================

// Soil moisture: capacitive sensor (v1.2 style, 3.3 V, analog out).
// GPIO34 = ADC1 channel 6. ADC1 because ADC2 does not work while Wi-Fi is on;
// input-only pin, no boot function, so nothing can drive it by mistake.
#define PIN_SOIL_MOISTURE 34
#define SOIL_SENSOR_NAME "Capacitive soil moisture sensor v1.2"
#define SOIL_SAMPLES 15  // readings per measurement; the median is used

// Voltage outside this window means the sensor is unplugged or shorted:
// "no valid reading" (with the 100 k pull-down in the pin map, unplugged reads ~0 mV).
#define SOIL_MV_MIN_VALID 300
#define SOIL_MV_MAX_VALID 3100

// Two-point calibration, used until you calibrate in your own soil with the
// serial commands "cal dry <percent>" and "cal wet <percent>" (README.md).
// These defaults are typical for v1.2 sensors and are NOT accurate for your
// soil: the unit reports calibrated=false in Firebase until you calibrate.
#define SOIL_DEFAULT_MV_DRY 2600  // sensor in dry soil ...
#define SOIL_DEFAULT_PCT_DRY 5.0  // ... reads about 5 %
#define SOIL_DEFAULT_MV_WET 1250  // sensor in soaked soil ...
#define SOIL_DEFAULT_PCT_WET 45.0 // ... reads about 45 %

// Air temperature and humidity. CLIMATE_DHT22 or CLIMATE_NONE.
#define CLIMATE_DHT22 1
#define CLIMATE_NONE 0
#define CLIMATE_SENSOR CLIMATE_DHT22
#define PIN_DHT 27  // needs a 10 k pull-up to 3.3 V (many DHT22 boards have one)

// Pump relay (or solenoid valve relay).
// GPIO26: not a boot (strapping) pin and does not pulse at power-on, so the
// pump cannot run for a moment while the ESP32 starts.
#define PIN_RELAY 26
// 1 for the usual blue relay boards that switch ON when IN is LOW, 0 for
// boards that switch ON when IN is HIGH.
#define RELAY_ACTIVE_LOW 1

// Status light. GPIO2 is the blue LED on most ESP32 DevKit boards.
//   steady   = pump on        off = pump off
//   1 blink a second = no Wi-Fi or no Firebase
//   4 blinks a second = sensor fault
#define PIN_STATUS_LED 2

// ============================ Behaviour ============================

#define FIRMWARE_VERSION "esp32-1.0.0"

// "Auto" decision: DECISION_FOREST (Random Forest, README.md) or DECISION_RULE
// (plain dry-limit rule of report 6.2). Changeable at run time: "decision rule".
#define DECISION_FOREST 1
#define DECISION_RULE 0
#define DEFAULT_DECISION DECISION_FOREST

#define SENSOR_CYCLE_S 60       // report 6.4 counts faults in these cycles
#define COMMAND_POLL_S 3        // how quickly an app button reaches the pump
#define HEARTBEAT_S 15          // the apps call the unit offline after about 36 s
#define CONFIG_POLL_S 60        // field settings from the app
#define SEQ_SAVE_S 600          // how often record numbers are saved to flash
#define WIFI_RETRY_S 30
#define HTTP_TIMEOUT_MS 4000
#define WATCHDOG_S 60           // restart if the program hangs (the relay drops to OFF);
                                // longer than the slowest Firebase call (sign-in, retry)

// Firebase layout. "" = the apps' current layout at the root of the database.
// For many field units each would use e.g. "farms/unit-01", but that needs
// matching database rules and app changes first (README.md, "Scaling").
#define FIREBASE_BASE_PATH ""
#define FIREBASE_DATABASE_URL "https://smart-farming-app-49954-default-rtdb.asia-southeast1.firebasedatabase.app"

// Time zone for the daily summary (India, no daylight saving).
#define TZ_INFO "IST-5:30"
#define TZ_OFFSET_S (5 * 3600 + 30 * 60)
#define NTP_SERVER_1 "pool.ntp.org"
#define NTP_SERVER_2 "time.google.com"

// ============================ Alerts ============================

// SMS service ids, chosen in secrets.h (ALERT_SMS).
#define ALERT_SMS_NONE 0
#define ALERT_SMS_FAST2SMS 1
#define ALERT_SMS_TWILIO 2

#define ALERT_LANG "en"            // "en", "hi" or "mr"
#define DAILY_SUMMARY_HOUR 19      // local hour for the daily summary; -1 = none
#define ALERT_COOLDOWN_MIN 20      // one message per kind in this time
#define ALERT_DAILY_CAP 12         // plus 3 kept for faults and maximum run

// Which events send a message (1 = yes). App button presses are off: the
// farmer pressed them, so a message adds nothing.
#define ALERT_IRRIGATION_STARTED 1
#define ALERT_IRRIGATION_DONE 1
#define ALERT_MANUAL_PUMP 0
#define ALERT_SENSOR_FAULT 1
#define ALERT_SENSOR_OK 1
#define ALERT_MAX_RUN 1
#define ALERT_BOOT 0
