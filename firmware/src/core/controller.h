// The field unit's brain: sensor cycle, fault rules, Auto/Manual pump control,
// maximum run, run log, history and alerts. It behaves like the simulated
// ESP32 in the apps (flutter_app/lib/data/farm.dart, index.html), which follows
// the Stage-I report sections 6.2 to 6.4, so the apps show the real unit
// exactly as they show the simulator. Differences are listed in README.md.
//
// Portable C++ (no Arduino, no network) so it is unit-tested on a PC.
// All times here are seconds of uptime; the publisher turns them into
// wall-clock milliseconds once the clock is set (see publisher.h).
#pragma once

#include <stdint.h>

#include <string>

#include "faults.h"
#include "field.h"
#include "ring.h"
#include "trend.h"

enum class Mode : uint8_t { Auto, Manual };
enum class Decision : uint8_t { Rule, Forest };

// Things worth telling the farmer by SMS or WhatsApp (see notifier.h).
enum class Notice : uint8_t {
  IrrigationStarted,       // Auto start at the dry limit
  IrrigationStartedEarly,  // Auto start by the Random Forest just above the dry limit
  IrrigationDone,          // Auto stop at field capacity
  ManualOn,
  ManualOff,
  SensorFault,  // pump stopped if it was on
  SensorOk,
  MaxRun,
  Boot,
  DailySummary,
  Test,
  Count
};

struct NoticeEvent {
  Notice kind = Notice::Test;
  double moisture = 0, limit = 0;  // limit = dry limit or field capacity
  int minutes = 0, count = 0;
  FaultCode fault = FaultCode::None;
  std::string faultMsg;
  double value = 0;  // SensorFault "range": the rejected reading
  bool hasMoisture = true;
};

struct AlertRec {
  std::string type, title, message;
  uint64_t tS = 0;
  uint32_t seq = 0;
};

struct RunRec {
  uint64_t startS = 0, endS = 0;
  int dur = 0;           // minutes, at least 1 (as the apps)
  std::string mode, why;  // "Auto"/"Manual", reason it stopped
  double sm = 0;         // moisture at start
  uint32_t seq = 0;
};

struct HistRec {
  double moisture = 0, temp = 0, hum = 0;
  bool pump = false, ok = true;
  uint64_t tS = 0;
  uint32_t seq = 0;
};

struct Reading {
  bool moistureOk = false;  // the moisture sensor gave a number
  double moisture = 0;      // % volumetric (out of 0..100 is rejected)
  bool climateOk = false;   // the temperature/humidity sensor answered
  double temp = 0, hum = 0;
};

class PumpDriver {
 public:
  virtual ~PumpDriver() {}
  virtual void set(bool on) = 0;
};

class Controller {
 public:
  static const uint32_t HISTORY_S = 300;        // one history point per 5 min, like the apps
  static constexpr double RF_MAX_EARLY = 2.0;   // the forest may start at most 2 points above the dry limit
  static constexpr double RF_FLOOR = 1.0;       // 1 point below the dry limit the pump starts anyway
  static constexpr double DEFAULT_TEMP = 28.0;  // used by the forest until the climate sensor answers
  static constexpr double DEFAULT_HUM = 57.0;
  static const uint32_t MAX_RUN_REST_S = 30 * 60;  // Auto pause after a maximum-run stop

  explicit Controller(PumpDriver& pump) : drv_(pump) {}

  void begin();  // pump off
  void setConfig(const FieldConfig& c) { cfg_ = c; }
  const FieldConfig& config() const { return cfg_; }
  void setDecision(Decision d) { decision_ = d; }
  Decision decision() const { return decision_; }
  // Continue the apps' record numbers (device/seq) so ring slots line up.
  void setSeq(uint32_t h, uint32_t a, uint32_t r) {
    seqH_ = h;
    seqA_ = a;
    seqR_ = r;
  }
  // Same, renumbering records still waiting to be sent (made before the
  // database's numbers were known) so they follow on from them.
  void rebaseSeq(uint32_t h, uint32_t a, uint32_t r);

  // One sensor cycle (every 60 s).
  void cycle(uint64_t nowS, const Reading& r);
  // Every loop pass: enforces the maximum run time to the second.
  void safetyTick(uint64_t nowS);
  // App command from pump/command: "ON", "OFF" or "AUTO". False if unknown.
  bool command(const std::string& c, uint64_t nowS);

  NoticeEvent dailySummary(uint64_t nowS) const;
  void pushNotice(const NoticeEvent& n) { notices.push(n); }

  // ---- state, for publishing ----
  bool hasMoisture() const { return hasMoisture_; }
  double moisture() const { return moisture_; }
  uint64_t moistureAtS() const { return moistureAtS_; }
  bool climateOk() const { return climateOk_; }
  double temperature() const { return temp_; }
  double humidity() const { return hum_; }
  bool pumpOn() const { return on_; }
  Mode mode() const { return mode_; }
  uint64_t runStartS() const { return runStartS_; }
  int runMinutes(uint64_t nowS) const;
  const Fault& fault() const { return fault_; }
  uint32_t seqH() const { return seqH_; }
  uint32_t seqA() const { return seqA_; }
  uint32_t seqR() const { return seqR_; }
  uint32_t rfAgree() const { return rfAgree_; }
  uint32_t rfDisagree() const { return rfDisagree_; }
  float lastProb() const { return lastProb_; }
  double slopePerHour() const { return trend_.slopePerHour(); }

  // ---- outputs, drained by the publisher and the notifier ----
  Ring<AlertRec, 16> alerts;
  Ring<RunRec, 8> runs;
  Ring<HistRec, 48> history;  // 4 h of points if Firebase cannot be reached
  Ring<NoticeEvent, 8> notices;

 private:
  void setPump(bool on, uint64_t nowS, const std::string& why = "");
  void alert(const char* type, const char* title, const std::string& msg, uint64_t nowS);
  bool decideStart(double dry, bool* early);

  PumpDriver& drv_;
  FieldConfig cfg_;
  Decision decision_ = Decision::Forest;
  FaultDetector det_;
  Trend trend_;
  Fault fault_;

  bool hasMoisture_ = false, climateOk_ = false;
  double moisture_ = 0, temp_ = DEFAULT_TEMP, hum_ = DEFAULT_HUM;
  uint64_t moistureAtS_ = 0;

  bool on_ = false;
  // Safety additions to the apps' rules (README.md, "Differences from the simulator"):
  bool stuckLatched_ = false;  // after a stuck fault, Auto waits until the reading moves
  double stuckV_ = 0;
  uint64_t autoRestUntilS_ = 0;  // after a maximum-run stop, Auto rests
  Mode mode_ = Mode::Auto;
  uint64_t runStartS_ = 0;
  Mode runMode_ = Mode::Auto;
  double runSoil_ = 0;
  Ring<RunRec, 24> recent_;  // the last day's runs, for the daily summary

  bool histStarted_ = false;
  uint64_t lastHistS_ = 0;
  uint32_t seqH_ = 0, seqA_ = 0, seqR_ = 0;
  uint32_t rfAgree_ = 0, rfDisagree_ = 0;
  float lastProb_ = -1;
};
