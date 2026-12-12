#include "controller.h"

#include <math.h>

#include "rf.h"
#include "util.h"

void Controller::begin() {
  on_ = false;
  drv_.set(false);
}

int Controller::runMinutes(uint64_t nowS) const {
  return on_ ? int(lround(double(nowS - runStartS_) / 60.0)) : 0;
}

void Controller::rebaseSeq(uint32_t h, uint32_t a, uint32_t r) {
  for (int i = 0; i < history.size(); i++) history.at(i).seq = h++;
  for (int i = 0; i < alerts.size(); i++) alerts.at(i).seq = a++;
  for (int i = 0; i < runs.size(); i++) runs.at(i).seq = r++;
  setSeq(h, a, r);
}

void Controller::alert(const char* type, const char* title, const std::string& msg, uint64_t nowS) {
  AlertRec a;
  a.type = type;
  a.title = title;
  a.message = msg;
  a.tS = nowS;
  a.seq = seqA_++;
  alerts.push(a);
}

// Same texts as _setPump() in the apps, so they translate them.
void Controller::setPump(bool on, uint64_t nowS, const std::string& why) {
  if (on == on_) return;
  on_ = on;
  drv_.set(on);
  NoticeEvent n;
  n.moisture = moisture_;
  n.hasMoisture = hasMoisture_;
  if (on) {
    runStartS_ = nowS;
    runMode_ = mode_;
    runSoil_ = moisture_;
    if (mode_ == Mode::Manual) n.kind = Notice::ManualOn;
    else n.kind = why.empty() ? Notice::IrrigationStarted : Notice::IrrigationStartedEarly;
    n.limit = cfg_.dryLimit();
    notices.push(n);
  } else {
    RunRec r;
    r.startS = runStartS_;
    r.endS = nowS;
    r.dur = int(lround(double(nowS - runStartS_) / 60.0));
    if (r.dur < 1) r.dur = 1;
    r.mode = runMode_ == Mode::Auto ? "Auto" : "Manual";
    r.why = why;
    r.sm = runSoil_;
    r.seq = seqR_++;
    runs.push(r);
    recent_.push(r);
    n.minutes = r.dur;
    if (why == "field capacity reached") {
      n.kind = Notice::IrrigationDone;
      n.limit = cfg_.stopAt();
      notices.push(n);
    } else if (why.empty() || why == "returned to Auto") {
      n.kind = Notice::ManualOff;
      notices.push(n);
    }
    // "maximum run time" and "sensor fault" have their own notice.
  }
  const std::string m = mode_ == Mode::Auto ? "Auto" : "Manual";
  std::string msg = on ? m + ", moisture " + fixed1(moisture_) + "%" : "Moisture " + fixed1(moisture_) + "%";
  if (!why.empty()) msg += ", " + why;
  alert("pump", on ? "Pump ON" : "Pump OFF", msg, nowS);
}

bool Controller::decideStart(double dry, bool* early) {
  const double m = moisture_;
  const bool rule = m <= dry;
  RfInput in;
  in.moisture = float(m);
  in.slopePerH = float(trend_.slopePerHour());
  in.temperature = float(temp_);
  in.humidity = float(hum_);
  in.fc = float(cfg_.fc);
  in.wp = float(cfg_.wp);
  in.p = float(cfg_.p);
  in.dryLimit = float(dry);
  const float prob = rfProbability(in);
  lastProb_ = prob;
  // The forest may start a little before the dry limit when the soil is
  // drying fast, or wait a little past it when it is not; never more.
  const bool forest = (prob > 0.5f && m <= dry + RF_MAX_EARLY) || m <= dry - RF_FLOOR;
  if (forest == rule) rfAgree_++;
  else rfDisagree_++;
  const bool start = decision_ == Decision::Forest ? forest : rule;
  *early = start && m > dry;
  return start;
}

void Controller::cycle(uint64_t nowS, const Reading& r) {
  const double v = r.moistureOk ? round1(r.moisture) : 0;
  const bool valid = r.moistureOk && isfinite(v) && v >= 0 && v <= 100;
  Fault f = det_.update(r.moistureOk, v, on_, nowS);
  if (valid) {
    moisture_ = v;
    hasMoisture_ = true;
    moistureAtS_ = nowS;
    trend_.add(nowS, v);
  }
  if (r.climateOk && isfinite(r.temp) && isfinite(r.hum)) {
    climateOk_ = true;
    temp_ = round1(r.temp);
    hum_ = round(r.hum);
  } else {
    climateOk_ = false;  // keep the last values for the forest and the history
  }

  // A stuck reading stays a fault until it moves (the apps' simulator clears
  // it as soon as the pump is off, which on a real farm restarts the pump
  // every minute on a dead sensor).
  if (f.code == FaultCode::Stuck) {
    stuckLatched_ = true;
    stuckV_ = v;
  } else if (stuckLatched_) {
    if (valid && fabs(v - stuckV_) >= FaultDetector::FLAT_DELTA) stuckLatched_ = false;
    else if (f.ok()) {
      f.code = FaultCode::Stuck;
      f.msg = "Moisture flat for 30 min with the pump ON: sensor or pump fault";
    }
  }

  const FaultCode was = fault_.code;
  if (!f.ok() && f.code != was) {
    alert("fault", "Sensor fault", f.msg, nowS);
    NoticeEvent n;
    n.kind = Notice::SensorFault;
    n.fault = f.code;
    n.faultMsg = f.msg;
    n.value = v;
    n.moisture = moisture_;
    n.hasMoisture = hasMoisture_;
    n.count = on_ && f.code != FaultCode::Range ? 1 : 0;  // 1 = the pump is being stopped
    notices.push(n);
  } else if (f.ok() && was != FaultCode::None) {
    NoticeEvent n;
    n.kind = Notice::SensorOk;
    n.moisture = moisture_;
    n.hasMoisture = hasMoisture_;
    notices.push(n);
  }
  fault_ = f;

  if (!f.ok() && f.code != FaultCode::Range) {
    if (on_) setPump(false, nowS, "sensor fault");
  } else if (f.ok() && mode_ == Mode::Auto && hasMoisture_) {
    const double dry = cfg_.dryLimit();
    if (!on_) {
      bool early = false;
      if (nowS >= autoRestUntilS_ && decideStart(dry, &early)) {
        if (!early) {
          alert("dry", "Dry soil",
                "Moisture " + fmtNum(moisture_) + "% reached the dry limit of " + fmtNum(dry) + "%.", nowS);
        }
        setPump(true, nowS, early ? "drying fast" : "");
      }
    } else if (moisture_ >= cfg_.stopAt()) {
      setPump(false, nowS, "field capacity reached");
    }
  }
  safetyTick(nowS);

  if (hasMoisture_ && (!histStarted_ || nowS - lastHistS_ >= HISTORY_S)) {
    histStarted_ = true;
    lastHistS_ = nowS;
    HistRec h;
    h.moisture = moisture_;
    h.temp = temp_;
    h.hum = hum_;
    h.pump = on_;
    h.ok = fault_.ok();
    h.tS = nowS;
    h.seq = seqH_++;
    history.push(h);
  }
}

// Maximum run applies in both modes (report 6.3).
void Controller::safetyTick(uint64_t nowS) {
  if (!on_) return;
  const int maxMin = cfg_.maxRunMin;
  if (nowS - runStartS_ < uint64_t(maxMin) * 60) return;
  alert("fault", "Maximum run time", "Pump stopped after " + std::to_string(maxMin) + " min.", nowS);
  NoticeEvent n;
  n.kind = Notice::MaxRun;
  n.minutes = maxMin;
  n.moisture = moisture_;
  n.hasMoisture = hasMoisture_;
  notices.push(n);
  if (mode_ == Mode::Auto) autoRestUntilS_ = nowS + MAX_RUN_REST_S;
  setPump(false, nowS, "maximum run time");
}

bool Controller::command(const std::string& c, uint64_t nowS) {
  if (c != "AUTO" && c != "ON" && c != "OFF") return false;
  // The farmer has looked at the field: clear the safety pauses.
  autoRestUntilS_ = 0;
  stuckLatched_ = false;
  if (c == "AUTO") {
    mode_ = Mode::Auto;
    if (on_) setPump(false, nowS, "returned to Auto");
  } else if (c == "ON") {
    mode_ = Mode::Manual;
    if (fault_.code != FaultCode::NoData) setPump(true, nowS);
  } else {
    mode_ = Mode::Manual;
    setPump(false, nowS);
  }
  return true;
}

NoticeEvent Controller::dailySummary(uint64_t nowS) const {
  NoticeEvent n;
  n.kind = Notice::DailySummary;
  n.moisture = moisture_;
  n.hasMoisture = hasMoisture_;
  n.limit = cfg_.dryLimit();
  for (int i = 0; i < recent_.size(); i++) {
    const RunRec& r = recent_.at(i);
    if (r.endS + 86400 > nowS) {
      n.count++;
      n.minutes += r.dur;
    }
  }
  if (on_) {
    n.count++;
    n.minutes += runMinutes(nowS);
  }
  n.fault = fault_.code;
  n.faultMsg = fault_.msg;
  return n;
}
