// Pump controller on simulated readings: the report's irrigation rules, fault
// rules, maximum run, app commands, and alert texts the apps can translate.
#include <regex>

#include "../../src/core/controller.h"
#include "../../src/core/util.h"
#include "check.h"

namespace {

struct FakePump : PumpDriver {
  bool on = false;
  int switches = 0;
  void set(bool v) override {
    if (v != on) switches++;
    on = v;
  }
};

Reading wet(double m) {
  Reading r;
  r.moistureOk = true;
  r.moisture = m;
  r.climateOk = true;
  r.temp = 30;
  r.hum = 55;
  return r;
}

Reading none() { return Reading(); }

std::vector<AlertRec> drainAlerts(Controller& c) {
  std::vector<AlertRec> v;
  while (!c.alerts.empty()) {
    v.push_back(c.alerts.front());
    c.alerts.pop();
  }
  return v;
}

std::vector<NoticeEvent> drainNotices(Controller& c) {
  std::vector<NoticeEvent> v;
  while (!c.notices.empty()) {
    v.push_back(c.notices.front());
    c.notices.pop();
  }
  return v;
}

// The apps' patterns for turning stored English alerts into Hindi/Marathi
// (flutter_app/lib/i18n.dart, trMsg, on the app-review branch).
bool appCanTranslate(const std::string& msg) {
  static const std::regex pats[] = {
      std::regex(R"(^(Auto|Manual), moisture (-?[\d.]+)%(?:, (.+))?$)"),
      std::regex(R"(^Moisture (-?[\d.]+)% reached the dry limit of (-?[\d.]+)%\.$)"),
      std::regex(R"(^Moisture (-?[\d.]+)%(?:, (.+))?$)"),
      std::regex(R"(^Pump stopped after (\d+) min\.$)"),
      std::regex(R"(^Reading out of range \((-?[\d.]+)%\), rejected$)"),
  };
  static const char* fixed[] = {"All readings normal", "No valid reading for 3 cycles",
                                "Moisture flat for 30 min with the pump ON: sensor or pump fault"};
  for (const char* f : fixed)
    if (msg == f) return true;
  for (const auto& p : pats)
    if (std::regex_match(msg, p)) return true;
  return false;
}

// Reasons the apps translate (i18n/strings.json whyAuto, whyFault, whyFc, whyMax).
bool knownWhy(const std::string& w) {
  return w.empty() || w == "returned to Auto" || w == "sensor fault" || w == "field capacity reached" ||
         w == "maximum run time";
}

}  // namespace

TEST(auto_starts_at_dry_limit_and_stops_at_field_capacity) {
  FakePump p;
  Controller c(p);
  c.setDecision(Decision::Rule);
  c.begin();
  uint64_t t = 0;
  double m = 21;
  while (!c.pumpOn() && t < 3600) {
    c.cycle(t, wet(m));
    t += 60;
    m -= 0.1;
  }
  CHECK(c.pumpOn());
  CHECK(p.on);
  CHECK_NEAR(c.moisture(), 19.8, 1e-9);  // tomato/loam dry limit
  auto a = drainAlerts(c);
  CHECK_EQ(a.size(), size_t(2));
  CHECK_EQ(a[0].type, std::string("dry"));
  CHECK_EQ(a[0].title, std::string("Dry soil"));
  CHECK_EQ(a[0].message, std::string("Moisture 19.8% reached the dry limit of 19.8%."));
  CHECK_EQ(a[1].title, std::string("Pump ON"));
  CHECK_EQ(a[1].message, std::string("Auto, moisture 19.8%"));
  auto n = drainNotices(c);
  CHECK_EQ(n.size(), size_t(1));
  CHECK(n[0].kind == Notice::IrrigationStarted);
  CHECK_NEAR(n[0].limit, 19.8, 1e-9);
  const uint64_t start = t - 60;
  // Water goes in: +0.5 per minute until field capacity (25 %).
  while (c.pumpOn() && t < start + 3600) {
    m += 0.5;
    c.cycle(t, wet(m));
    t += 60;
  }
  CHECK(!c.pumpOn());
  CHECK(c.moisture() >= 25);
  a = drainAlerts(c);
  CHECK_EQ(a.size(), size_t(1));
  CHECK_EQ(a[0].title, std::string("Pump OFF"));
  CHECK(c.moisture() < 25.5);  // stops on the first reading at or above 25 %
  CHECK_EQ(a[0].message, "Moisture " + fixed1(c.moisture()) + "%, field capacity reached");
  CHECK(!c.runs.empty());
  const RunRec& r = c.runs.front();
  CHECK_EQ(r.mode, std::string("Auto"));
  CHECK_EQ(r.why, std::string("field capacity reached"));
  CHECK_NEAR(r.sm, 19.8, 1e-9);
  CHECK_EQ(r.dur, 11);
  n = drainNotices(c);
  CHECK_EQ(n.size(), size_t(1));
  CHECK(n[0].kind == Notice::IrrigationDone);
  CHECK_EQ(n[0].minutes, 11);
}

TEST(maximum_run_in_auto_and_manual) {
  FakePump p;
  Controller c(p);
  c.setDecision(Decision::Rule);
  FieldConfig f;
  f.fc = 40;
  f.wp = 12;
  f.p = 0.5;  // dry limit 26
  f.maxRunMin = 30;
  c.setConfig(f);
  c.begin();
  uint64_t t = 100;
  double m = 20;
  c.cycle(t, wet(m));
  CHECK(c.pumpOn());
  drainAlerts(c);
  drainNotices(c);
  // Slow rise (pipe leak?): field capacity is not reached in 30 min.
  for (int i = 1; i <= 29; i++) {
    m += 0.6;
    c.cycle(t + i * 60, wet(m));
  }
  CHECK(c.pumpOn());
  c.safetyTick(t + 30 * 60 - 1);
  CHECK(c.pumpOn());
  c.safetyTick(t + 30 * 60);  // to the second, between sensor cycles
  CHECK(!c.pumpOn());
  auto a = drainAlerts(c);
  CHECK_EQ(a.size(), size_t(2));
  CHECK_EQ(a[0].type, std::string("fault"));
  CHECK_EQ(a[0].title, std::string("Maximum run time"));
  CHECK_EQ(a[0].message, std::string("Pump stopped after 30 min."));
  CHECK_EQ(a[1].message, std::string("Moisture 37.4%, maximum run time"));
  auto n = drainNotices(c);
  CHECK(n.size() == 1 && n[0].kind == Notice::MaxRun && n[0].minutes == 30);
  // Auto rests 30 min before trying again, even though the soil is still below the limit.
  m = 25;
  c.cycle(t + 31 * 60, wet(m));
  CHECK(!c.pumpOn());
  c.cycle(t + 59 * 60, wet(m));
  CHECK(!c.pumpOn());
  c.cycle(t + 61 * 60, wet(m));
  CHECK(c.pumpOn());
  // Manual also stops at the maximum run time.
  uint64_t t2 = t + 200 * 60;
  c.command("ON", t2);
  CHECK(c.pumpOn() && c.mode() == Mode::Manual);
  c.safetyTick(t2 + 30 * 60);
  CHECK(!c.pumpOn());
}

TEST(no_reading_stops_the_pump) {
  FakePump p;
  Controller c(p);
  c.setDecision(Decision::Rule);
  c.begin();
  c.cycle(0, wet(15));
  CHECK(c.pumpOn());
  drainAlerts(c);
  drainNotices(c);
  c.cycle(60, none());
  c.cycle(120, none());
  CHECK(c.pumpOn());
  c.cycle(180, none());
  CHECK(!c.pumpOn());
  CHECK(c.fault().code == FaultCode::NoData);
  auto a = drainAlerts(c);
  CHECK_EQ(a.size(), size_t(2));
  CHECK_EQ(a[0].title, std::string("Sensor fault"));
  CHECK_EQ(a[0].message, std::string("No valid reading for 3 cycles"));
  CHECK_EQ(a[1].message, std::string("Moisture 15.0%, sensor fault"));
  auto n = drainNotices(c);
  CHECK(n.size() == 1 && n[0].kind == Notice::SensorFault && n[0].count == 1);
  // Manual ON is refused while there is no reading (as in the apps).
  c.command("ON", 200);
  CHECK(!c.pumpOn());
  CHECK(c.mode() == Mode::Manual);
  // Reading back: fault clears, "working again" notice.
  c.command("AUTO", 210);
  c.cycle(240, wet(22));
  CHECK(c.fault().ok());
  n = drainNotices(c);
  CHECK(n.size() == 1 && n[0].kind == Notice::SensorOk);
}

TEST(out_of_range_is_rejected_then_becomes_no_reading) {
  FakePump p;
  Controller c(p);
  c.setDecision(Decision::Rule);
  c.begin();
  c.cycle(0, wet(15));
  CHECK(c.pumpOn());
  drainAlerts(c);
  c.cycle(60, wet(-2.5));
  CHECK(c.fault().code == FaultCode::Range);
  CHECK(c.pumpOn());                       // as in the apps: one bad reading does not stop it
  CHECK_NEAR(c.moisture(), 15, 1e-9);      // the bad value is not used
  auto a = drainAlerts(c);
  CHECK(a.size() == 1 && a[0].message == "Reading out of range (-2.5%), rejected");
  c.cycle(120, wet(130));
  c.cycle(180, wet(130));
  CHECK(c.fault().code == FaultCode::NoData);
  CHECK(!c.pumpOn());
}

TEST(stuck_sensor_stops_the_pump_and_stays_stopped) {
  FakePump p;
  Controller c(p);
  FieldConfig f;
  f.maxRunMin = 60;  // so the 30 min maximum run does not stop it first
  c.setConfig(f);
  c.setDecision(Decision::Rule);
  c.begin();
  // The pump starts at minute 0; the first reading with it running is at
  // minute 1, so 30 flat minutes end at minute 31.
  for (int i = 0; i <= 30; i++) c.cycle(i * 60, wet(15));
  CHECK(c.pumpOn());
  drainAlerts(c);
  c.cycle(31 * 60, wet(15));
  CHECK(!c.pumpOn());
  CHECK(c.fault().code == FaultCode::Stuck);
  auto a = drainAlerts(c);
  CHECK(a.size() == 2 && a[0].message == "Moisture flat for 30 min with the pump ON: sensor or pump fault");
  // The simulator would restart the pump the next minute; the unit waits.
  for (int i = 32; i < 120; i++) c.cycle(i * 60, wet(15));
  CHECK(!c.pumpOn());
  CHECK(c.fault().code == FaultCode::Stuck);
  CHECK(drainAlerts(c).empty());  // no repeated alerts
  // The reading moves again: fault cleared, Auto works again.
  c.cycle(121 * 60, wet(14.4));
  CHECK(c.fault().ok());
  CHECK(c.pumpOn());
}

TEST(app_commands) {
  FakePump p;
  Controller c(p);
  c.begin();
  c.cycle(0, wet(23));
  CHECK(!c.pumpOn());
  CHECK(c.command("ON", 10));
  CHECK(c.pumpOn() && c.mode() == Mode::Manual);
  auto a = drainAlerts(c);
  CHECK(a.size() == 1 && a[0].message == "Manual, moisture 23.0%");
  c.cycle(60, wet(26));  // manual ignores field capacity (only max run and faults stop it)
  CHECK(c.pumpOn());
  CHECK(c.command("AUTO", 400));
  CHECK(!c.pumpOn() && c.mode() == Mode::Auto);
  a = drainAlerts(c);
  CHECK(a.size() == 1 && a[0].message == "Moisture 26.0%, returned to Auto");
  CHECK(!c.runs.empty());
  CHECK_EQ(c.runs.at(0).mode, std::string("Manual"));
  CHECK_EQ(c.runs.at(0).dur, 7);
  auto n = drainNotices(c);
  CHECK(n.size() == 2 && n[0].kind == Notice::ManualOn && n[1].kind == Notice::ManualOff);
  CHECK(c.command("OFF", 500));
  CHECK(c.mode() == Mode::Manual);
  CHECK(!c.command("BOOST", 501));
  CHECK(!c.command("", 501));
}

TEST(history_every_five_minutes_and_record_numbers) {
  FakePump p;
  Controller c(p);
  c.setSeq(100, 7, 3);
  c.begin();
  for (int i = 0; i < 60; i++) c.cycle(i * 60, wet(23));
  CHECK_EQ(c.history.size(), 12);
  CHECK_EQ(c.history.at(0).seq, uint32_t(100));
  CHECK_EQ(c.history.at(11).seq, uint32_t(111));
  CHECK_EQ(c.history.at(1).tS - c.history.at(0).tS, uint64_t(300));
  CHECK_EQ(c.seqH(), uint32_t(112));
  // Renumbering waiting records after reading the database's numbers.
  c.rebaseSeq(500, 7, 3);
  CHECK_EQ(c.history.at(0).seq, uint32_t(500));
  CHECK_EQ(c.seqH(), uint32_t(512));
  // Offline for a long time: only the newest 48 points are kept.
  for (int i = 60; i < 60 + 400 * 5; i++) c.cycle(i * 60, wet(23));
  CHECK_EQ(c.history.size(), 48);
  CHECK(c.history.dropped() > 0);
}

TEST(forest_acts_only_near_the_dry_limit) {
  FakePump p;
  Controller c(p);
  c.setDecision(Decision::Forest);
  c.begin();
  // Wet and steady: never starts.
  for (int i = 0; i < 60; i++) c.cycle(i * 60, wet(23));
  CHECK(!c.pumpOn());
  // Drying fast towards the limit (19.8): the forest may start before it,
  // never more than 2 points above it, and always by 1 point below it.
  double m = 23;
  uint64_t t = 3600;
  double startedAt = -1;
  for (int i = 0; i < 120 && startedAt < 0; i++) {
    m -= 0.08;  // 4.8 %/h
    c.cycle(t, wet(m));
    if (c.pumpOn()) startedAt = c.moisture();
    t += 60;
  }
  CHECK(startedAt > 0);
  CHECK(startedAt <= 19.8 + Controller::RF_MAX_EARLY);
  CHECK(startedAt >= 19.8 - Controller::RF_FLOOR);
  printf("    forest started the pump at %.1f %% (dry limit 19.8 %%, falling 4.8 %%/h)\n", startedAt);
  auto a = drainAlerts(c);
  for (const auto& x : a) CHECK(appCanTranslate(x.message));
  CHECK(c.rfAgree() + c.rfDisagree() > 0);
}

TEST(forest_floor_always_starts) {
  FakePump p;
  Controller c(p);
  c.setDecision(Decision::Forest);
  c.begin();
  c.cycle(0, wet(18.7));  // more than 1 point below 19.8: starts whatever the forest says
  CHECK(c.pumpOn());
}

TEST(alert_texts_are_the_ones_the_apps_translate) {
  FakePump p;
  Controller c(p);
  c.setDecision(Decision::Rule);
  c.begin();
  std::vector<AlertRec> all;
  uint64_t t = 0;
  auto step = [&](const Reading& r) {
    c.cycle(t, r);
    t += 60;
    for (auto& a : drainAlerts(c)) all.push_back(a);
  };
  step(wet(19));
  for (int i = 0; i < 12; i++) step(wet(19 + i * 0.6));
  step(wet(-3));
  step(none());
  step(none());
  step(wet(18));
  c.command("ON", t);
  c.command("AUTO", t + 120);
  c.command("ON", t + 200);
  c.command("OFF", t + 300);
  for (auto& a : drainAlerts(c)) all.push_back(a);
  for (int i = 0; i < 31; i++) step(wet(10));  // stuck
  CHECK(all.size() >= 10);
  for (const auto& a : all) {
    CHECK(appCanTranslate(a.message));
    if (!appCanTranslate(a.message)) printf("    untranslatable: %s\n", a.message.c_str());
  }
  for (int i = 0; i < c.runs.size(); i++) CHECK(knownWhy(c.runs.at(i).why));
}

TEST(early_start_reason_needs_a_translation) {
  // "drying fast" (forest start) is new: the apps show it in English until
  // i18n/strings.json gets it. This test documents that on purpose.
  CHECK(!knownWhy("drying fast"));
  CHECK(appCanTranslate("Auto, moisture 21.0%, drying fast"));  // the sentence itself is translated
}

TEST(daily_summary_counts_the_last_day) {
  FakePump p;
  Controller c(p);
  c.setDecision(Decision::Rule);
  c.begin();
  c.cycle(0, wet(15));
  c.cycle(600, wet(26));  // run 1: 10 min
  c.cycle(5000, wet(15));
  c.cycle(5000 + 1200, wet(26));  // run 2: 20 min
  NoticeEvent s = c.dailySummary(7000);
  CHECK_EQ(s.count, 2);
  CHECK_EQ(s.minutes, 30);
  CHECK(s.fault == FaultCode::None);
  s = c.dailySummary(7000 + 86400);
  CHECK_EQ(s.count, 0);
}
