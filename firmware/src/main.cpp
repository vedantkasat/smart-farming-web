// Smart Farming field unit (Group B-18): ESP32 firmware.
//
// One loop, no blocking waits: every task runs when its time comes.
//   every pass      maximum-run safety check, serial commands, alerts queue
//   every 60 s      read sensors, fault rules, Auto decision, history
//   every 3 s       pump command from the app
//   every 15 s      heartbeat and state to Firebase
//   every 60 s      field settings from the app
// Without Wi-Fi it keeps irrigating with the last settings it saved, and
// sends the waiting records when it is back online.
#include <Arduino.h>
#include <WiFi.h>
#include <esp_task_wdt.h>
#include <esp_timer.h>
#include <time.h>

#include <vector>

#include "config.h"
#include "core/controller.h"
#include "core/json_lite.h"
#include "net/firebase_rest.h"
#include "net/notifier.h"
#include "net/sync.h"
#include "platform/esp32_http.h"
#include "platform/sensors.h"
#include "platform/store.h"

#if __has_include("secrets.h")
#include "secrets.h"
#define HAVE_SECRETS 1
#else
#include "secrets.example.h"
#define HAVE_SECRETS 0
#endif

// ---------------------------------------------------------------- pump

class RelayPump : public PumpDriver {
 public:
  void set(bool on) override { digitalWrite(PIN_RELAY, (on != (RELAY_ACTIVE_LOW != 0)) ? HIGH : LOW); }
};

static RelayPump relay;
static Controller ctl(relay);
static Sensors sensors;
static Esp32Http http(
    "smart-farming-app-49954-default-rtdb.asia-southeast1.firebasedatabase.app");  // kept-alive host
static FirebaseRest* fb;
static Sync* sync_;
static Notifier* notifier;

static uint64_t nextCycle = 0, nextCommand = 0, nextHeartbeat = 0, nextConfig = 0, nextSeqSave = 0, nextWifi = 0,
                nextSeqLoad = 0;
static bool publishNow = false, online = false, bootTold = false;
static int32_t summaryDay = -1;
static uint32_t savedH = 0, savedA = 0, savedR = 0;
static String serialLine;

static uint64_t uptimeS() { return uint64_t(esp_timer_get_time() / 1000000); }

static std::vector<std::string> splitList(const char* s) {
  std::vector<std::string> out;
  std::string cur;
  for (const char* p = s;; p++) {
    if (*p == ',' || *p == 0) {
      size_t a = cur.find_first_not_of(' '), b = cur.find_last_not_of(' ');
      if (a != std::string::npos) out.push_back(cur.substr(a, b - a + 1));
      cur.clear();
      if (*p == 0) break;
    } else {
      cur += *p;
    }
  }
  return out;
}

static NotifierOptions alertOptions() {
  NotifierOptions o;
  o.lang = ALERT_LANG;
  o.farm = FARM_NAME;
  o.sms = ALERT_SMS == ALERT_SMS_FAST2SMS ? SmsService::Fast2Sms
          : ALERT_SMS == ALERT_SMS_TWILIO ? SmsService::Twilio
                                          : SmsService::None;
  o.smsTo = splitList(SMS_NUMBERS);
  if (o.smsTo.size() > 3) o.smsTo.resize(3);
  o.fast2smsKey = FAST2SMS_API_KEY;
  o.twilioSid = TWILIO_ACCOUNT_SID;
  o.twilioToken = TWILIO_AUTH_TOKEN;
  o.twilioFrom = TWILIO_FROM_NUMBER;
  for (const std::string& pk : splitList(CALLMEBOT_PHONES_AND_KEYS)) {
    size_t c = pk.find(':');
    if (c != std::string::npos && o.whatsapp.size() < 3) o.whatsapp.push_back({pk.substr(0, c), pk.substr(c + 1)});
  }
  o.cooldownS = ALERT_COOLDOWN_MIN * 60;
  o.dailyCap = ALERT_DAILY_CAP;
  o.enabled[int(Notice::IrrigationStarted)] = ALERT_IRRIGATION_STARTED;
  o.enabled[int(Notice::IrrigationStartedEarly)] = ALERT_IRRIGATION_STARTED;
  o.enabled[int(Notice::IrrigationDone)] = ALERT_IRRIGATION_DONE;
  o.enabled[int(Notice::ManualOn)] = ALERT_MANUAL_PUMP;
  o.enabled[int(Notice::ManualOff)] = ALERT_MANUAL_PUMP;
  o.enabled[int(Notice::SensorFault)] = ALERT_SENSOR_FAULT;
  o.enabled[int(Notice::SensorOk)] = ALERT_SENSOR_OK;
  o.enabled[int(Notice::MaxRun)] = ALERT_MAX_RUN;
  o.enabled[int(Notice::Boot)] = ALERT_BOOT;
  o.enabled[int(Notice::DailySummary)] = DAILY_SUMMARY_HOUR >= 0;
  return o;
}

// Local calendar day number (changes at local midnight), or -1 without a clock.
static int32_t localDay() {
  time_t t = time(nullptr);
  return t > 1700000000 ? int32_t((t + TZ_OFFSET_S) / 86400) : -1;
}

// ---------------------------------------------------------------- status light

static void updateLed(uint64_t ms) {
  bool on;
  if (!ctl.fault().ok()) on = (ms / 125) % 2;     // 4 blinks a second
  else if (!online) on = (ms / 500) % 2;          // 1 blink a second
  else on = ctl.pumpOn();
  digitalWrite(PIN_STATUS_LED, on ? HIGH : LOW);
}

// ---------------------------------------------------------------- serial commands

static void printStatus() {
  const SoilCalibration& c = sensors.calibration();
  Serial.printf("firmware %s, uptime %llu s, free heap %u\n", FIRMWARE_VERSION, (unsigned long long)uptimeS(),
                (unsigned)ESP.getFreeHeap());
  Serial.printf("Wi-Fi %s (RSSI %d), Firebase %s, clock %s\n", WiFi.isConnected() ? "connected" : "not connected",
                WiFi.isConnected() ? WiFi.RSSI() : 0, online ? "OK" : (fb->lastError().empty() ? "waiting" : fb->lastError().c_str()),
                sync_->clockOk() ? "set" : "not set");
  Serial.printf("moisture %s%% (sensor %d mV, %s), temperature %.1f C, humidity %.0f %%\n",
                ctl.hasMoisture() ? String(ctl.moisture(), 1).c_str() : "--", sensors.soilMv(),
                c.calibrated ? "calibrated" : "NOT calibrated", ctl.temperature(), ctl.humidity());
  const FieldConfig& f = ctl.config();
  Serial.printf("crop %s, stage %s, soil %s: FC %.1f%%, WP %.1f%%, p %.3f, dry limit %.1f%%, max run %d min\n",
                f.crop.c_str(), f.stage.c_str(), f.soil.c_str(), f.fc, f.wp, f.p, f.dryLimit(), f.maxRunMin);
  Serial.printf("pump %s, mode %s, decision %s (forest %.2f, agrees with rule %u of %u)\n", ctl.pumpOn() ? "ON" : "OFF",
                ctl.mode() == Mode::Auto ? "AUTO" : "MANUAL", ctl.decision() == Decision::Forest ? "forest" : "rule",
                ctl.lastProb(), (unsigned)ctl.rfAgree(), (unsigned)(ctl.rfAgree() + ctl.rfDisagree()));
  Serial.printf("fault: %s\n", ctl.fault().msg.c_str());
  Serial.printf("alerts: %s, sent %u, failed %u, skipped %u %s\n", notifier->configured() ? "on" : "off",
                (unsigned)notifier->sent(), (unsigned)notifier->failed(), (unsigned)notifier->skipped(),
                notifier->lastError().c_str());
}

static void help() {
  Serial.println(
      "commands: status | pump on | pump off | pump auto | cal dry <percent> | cal wet <percent> | cal reset |"
      " decision forest | decision rule | sms test | reboot");
}

static void handleLine(String line) {
  line.trim();
  const uint64_t now = uptimeS();
  if (line == "status") {
    printStatus();
  } else if (line.startsWith("pump ")) {
    String c = line.substring(5);
    c.toUpperCase();
    Serial.println(ctl.command(c.c_str(), now) ? "done" : "use: pump on | pump off | pump auto");
    publishNow = true;
  } else if (line.startsWith("cal dry ") || line.startsWith("cal wet ")) {
    const bool dry = line.startsWith("cal dry ");
    const float pct = line.substring(8).toFloat();
    if (pct <= 0 && line.substring(8) != "0") {
      Serial.println("give the soil's moisture in percent, e.g. cal dry 5");
      return;
    }
    SoilCalibration c = sensors.calibration();
    const int mv = sensors.measureSoilMv();
    if (dry) {
      c.mvDry = mv;
      c.pctDry = pct;
      c.points |= 1;
    } else {
      c.mvWet = mv;
      c.pctWet = pct;
      c.points |= 2;
    }
    if (fabsf(c.mvWet - c.mvDry) < 200) {
      Serial.println("the dry and wet readings are too close: check the sensor is in the soil, then repeat");
      return;
    }
    c.calibrated = c.points == 3;
    sensors.setCalibration(c);
    store::saveCalibration(c);
    Serial.printf("saved: %d mV = %.1f %%%s\n", mv, pct, c.calibrated ? " (calibration complete)" : " (now do the other point)");
  } else if (line == "cal reset") {
    store::clearCalibration();
    sensors.setCalibration({SOIL_DEFAULT_MV_DRY, SOIL_DEFAULT_PCT_DRY, SOIL_DEFAULT_MV_WET, SOIL_DEFAULT_PCT_WET, 0, false});
    Serial.println("back to the default calibration");
  } else if (line == "decision forest" || line == "decision rule") {
    const bool forest = line.endsWith("forest");
    ctl.setDecision(forest ? Decision::Forest : Decision::Rule);
    store::saveDecision(forest ? DECISION_FOREST : DECISION_RULE);
    Serial.println(forest ? "Auto uses the Random Forest" : "Auto uses the dry-limit rule");
  } else if (line == "sms test") {
    NoticeEvent n;
    n.kind = Notice::Test;
    Serial.println(notifier->offer(n, now, localDay()) ? "test message queued" : "no SMS or WhatsApp service set in secrets.h");
  } else if (line == "reboot") {
    ESP.restart();
  } else if (line.length()) {
    help();
  }
}

static void readSerial() {
  while (Serial.available()) {
    char ch = char(Serial.read());
    if (ch == '\n' || ch == '\r') {
      if (serialLine.length()) handleLine(serialLine);
      serialLine = "";
    } else if (serialLine.length() < 64) {
      serialLine += ch;
    }
  }
}

// ---------------------------------------------------------------- setup / loop

void setup() {
  // Pump OFF before anything else.
  pinMode(PIN_RELAY, OUTPUT);
  relay.set(false);
  pinMode(PIN_STATUS_LED, OUTPUT);
  Serial.begin(115200);
  Serial.printf("\nSmart Farming field unit %s\n", FIRMWARE_VERSION);

  esp_task_wdt_init(WATCHDOG_S, true);
  esp_task_wdt_add(nullptr);

  store::begin();
  SoilCalibration cal{SOIL_DEFAULT_MV_DRY, SOIL_DEFAULT_PCT_DRY, SOIL_DEFAULT_MV_WET, SOIL_DEFAULT_PCT_WET, 0, false};
  store::loadCalibration(cal);
  sensors.begin(cal);
  if (!cal.calibrated) Serial.println("Soil sensor NOT calibrated for your soil: see README, Calibration.");

  FieldConfig cfg;
  if (store::loadConfig(cfg)) Serial.println("Field settings loaded from flash.");
  ctl.setConfig(cfg);
  ctl.setDecision(store::loadDecision(DEFAULT_DECISION) == DECISION_FOREST ? Decision::Forest : Decision::Rule);
  store::loadSeq(savedH, savedA, savedR);
  ctl.setSeq(savedH, savedA, savedR);
  ctl.begin();

  FirebaseOptions fo;
  fo.apiKey = FIREBASE_API_KEY;
  fo.dbUrl = FIREBASE_DATABASE_URL;
  fo.email = DEVICE_EMAIL;
  fo.password = DEVICE_PASSWORD;
  fo.basePath = FIREBASE_BASE_PATH;
  fb = new FirebaseRest(http, fo);
  sync_ = new Sync(*fb, ctl);
  notifier = new Notifier(http, alertOptions());
  http.begin();

  if (!HAVE_SECRETS || strlen(WIFI_SSID) == 0) {
    Serial.println("No secrets.h (or no Wi-Fi name): running OFFLINE. Copy src/secrets.example.h to src/secrets.h.");
  } else {
    WiFi.mode(WIFI_STA);
    WiFi.setAutoReconnect(true);
    WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  }
  configTzTime(TZ_INFO, NTP_SERVER_1, NTP_SERVER_2);
  help();
  nextCycle = uptimeS() + 2;  // give the sensors a moment after power-up
}

// Before each network step: feed the watchdog (each step gets the full time)
// and check the maximum run time, since a slow request can take seconds.
static void betweenRequests() {
  esp_task_wdt_reset();
  ctl.safetyTick(uptimeS());
}

void loop() {
  esp_task_wdt_reset();
  const uint64_t now = uptimeS();
  readSerial();
  ctl.safetyTick(now);  // maximum run, to the second, even while offline

  if (now >= nextCycle) {
    nextCycle = now + SENSOR_CYCLE_S;
    ctl.cycle(now, sensors.read());
    publishNow = true;
  }

  // Clock from NTP (needed for record times and for TLS certificate checks).
  if (!sync_->clockOk()) {
    struct timeval tv;
    gettimeofday(&tv, nullptr);
    if (tv.tv_sec > 1700000000) sync_->setClock(int64_t(tv.tv_sec) * 1000 + tv.tv_usec / 1000, uptimeS());
  }

  const bool wifi = HAVE_SECRETS && WiFi.isConnected();
  if (HAVE_SECRETS && strlen(WIFI_SSID) && !wifi && now >= nextWifi) {
    nextWifi = now + WIFI_RETRY_S;
    WiFi.reconnect();
  }

  if (wifi && sync_->clockOk()) {
    if (!sync_->seqLoaded() && now >= nextSeqLoad) {
      nextSeqLoad = now + 30;
      betweenRequests();
      sync_->loadSeq(now);
    }
    if (now >= nextCommand) {
      nextCommand = now + COMMAND_POLL_S;
      betweenRequests();
      if (sync_->pollCommand(now)) publishNow = true;
    }
    if (now >= nextConfig) {
      nextConfig = now + CONFIG_POLL_S;
      betweenRequests();
      sync_->pullConfig(now, [](const FieldConfig& c) {
        store::saveConfig(c);
        Serial.printf("New field settings: dry limit %.1f%%, stop at %.1f%%\n", c.dryLimit(), c.stopAt());
      });
    }
    if (publishNow || now >= nextHeartbeat) {
      const SoilCalibration& c = sensors.calibration();
      const std::string extra =
          jl::Obj()
              .integer("uptimeS", int64_t(now))
              .str("decision", ctl.decision() == Decision::Forest ? "forest" : "rule")
              .num("rfProb", double(lround(ctl.lastProb() * 1000)) / 1000)
              .integer("rfAgree", ctl.rfAgree())
              .integer("rfDisagree", ctl.rfDisagree())
              .num("slopePerH", double(lround(ctl.slopePerHour() * 100)) / 100)
              .integer("soilMv", sensors.soilMv())
              .boolean("calibrated", c.calibrated)
              .integer("heap", ESP.getFreeHeap())
              .integer("smsSent", notifier->sent())
              .integer("smsFailed", notifier->failed())
              .str("smsError", notifier->lastError())
              .integer("historyDropped", ctl.history.dropped())
              .integer("staleCommands", sync_->staleCommands())
              .done();
      betweenRequests();
      online = sync_->publish(now, WiFi.RSSI(), FIRMWARE_VERSION, extra);
      if (online || now >= nextHeartbeat) nextHeartbeat = now + HEARTBEAT_S;
      publishNow = false;
    }
  } else {
    online = false;
  }

  // Record numbers to flash now and then (not on every record: saves flash wear).
  if (now >= nextSeqSave && (ctl.seqH() != savedH || ctl.seqA() != savedA || ctl.seqR() != savedR)) {
    nextSeqSave = now + SEQ_SAVE_S;
    savedH = ctl.seqH();
    savedA = ctl.seqA();
    savedR = ctl.seqR();
    store::saveSeq(savedH, savedA, savedR);
  }

  // Alerts.
  const int32_t day = localDay();
  if (!bootTold && sync_->clockOk()) {
    bootTold = true;
    NoticeEvent n;
    n.kind = Notice::Boot;
    n.moisture = ctl.moisture();
    n.hasMoisture = ctl.hasMoisture();
    ctl.pushNotice(n);
  }
#if DAILY_SUMMARY_HOUR >= 0
  if (day >= 0 && day != summaryDay) {
    time_t t = time(nullptr);
    struct tm lt;
    localtime_r(&t, &lt);
    if (lt.tm_hour == DAILY_SUMMARY_HOUR) {
      summaryDay = day;
      ctl.pushNotice(ctl.dailySummary(now));
    }
  }
#endif
  while (!ctl.notices.empty()) {
    notifier->offer(ctl.notices.front(), now, day >= 0 ? day : int32_t(now / 86400));
    ctl.notices.pop();
  }
  betweenRequests();
  if (wifi && sync_->clockOk()) notifier->service(now);

  updateLed(millis());
  delay(10);  // let the Wi-Fi task run
}
