#include "sync.h"

#include <map>

#include "../core/json_lite.h"

static std::string faultJson(const Fault& f) {
  jl::Obj o;
  o.boolean("ok", f.ok());
  if (!f.ok()) o.str("code", faultCodeName(f.code));
  o.str("msg", f.msg);
  return o.done();
}

bool Sync::loadSeq(uint64_t nowS) {
  std::string body;
  if (fb_.get("device/seq", &body, nullptr, nowS) != 200) return false;
  std::map<std::string, jl::Value> m;
  if (jl::parseObject(body, m)) {
    // Never go backwards: take the larger of the database and our own count.
    // Records already waiting are renumbered to follow the database's numbers.
    auto base = [&](const char* k, uint32_t next, int waiting) {
      const uint32_t first = next - uint32_t(waiting);
      const double v = jl::getNum(m, k, 0);
      return v > first ? uint32_t(v) : first;
    };
    c_.rebaseSeq(base("h", c_.seqH(), c_.history.size()), base("a", c_.seqA(), c_.alerts.size()),
                 base("r", c_.seqR(), c_.runs.size()));
  }
  seqLoaded_ = true;  // "null" (no record yet) is fine too
  return true;
}

bool Sync::pullConfig(uint64_t nowS, const std::function<void(const FieldConfig&)>& onChange) {
  std::string body;
  if (fb_.get("config", &body, nullptr, nowS) != 200) return false;
  std::map<std::string, jl::Value> m;
  if (!jl::parseObject(body, m)) return true;  // no config yet: keep ours
  FieldConfig cfg = c_.config();
  if (cfg.apply(m)) {
    c_.setConfig(cfg);
    if (onChange) onChange(cfg);
  }
  return true;
}

bool Sync::pollCommand(uint64_t nowS) {
  std::string body, etag;
  if (fb_.get("pump/command", &body, &etag, nowS) != 200) return false;
  std::map<std::string, jl::Value> m;
  if (!jl::parseObject(body, m)) return false;  // "null": no command waiting
  // Take it only if nobody changed it since we read it (412 = changed: read again next time).
  if (etag.empty() || fb_.removeIf("pump/command", etag, nowS) != 200) return false;
  const int64_t at = int64_t(jl::getNum(m, "requestedAt", 0));
  if (clockOk_ && at > 0 && epochMs(nowS) - at > STALE_COMMAND_MS) {
    staleCommands_++;  // pressed long ago while the unit was offline: do not act on it now
    return false;
  }
  return c_.command(jl::getStr(m, "command"), nowS);
}

bool Sync::publish(uint64_t nowS, int rssi, const std::string& firmware, const std::string& deviceExtraJson) {
  if (!clockOk_ || !fb_.ensureToken(nowS)) return false;
  jl::Obj up;
  if (c_.hasMoisture()) {
    up.raw("sensors/latest", jl::Obj()
                                 .num("moisture", c_.moisture())
                                 .num("temperature", c_.temperature())
                                 .num("humidity", c_.humidity())
                                 .integer("timestamp", epochMs(c_.moistureAtS()))
                                 .done());
  }
  jl::Obj st;
  st.str("state", c_.pumpOn() ? "ON" : "OFF").str("mode", c_.mode() == Mode::Auto ? "AUTO" : "MANUAL");
  if (c_.pumpOn()) st.integer("startTime", epochMs(c_.runStartS()));
  else st.null("startTime");
  st.integer("runMin", c_.runMinutes(nowS));
  up.raw("pump/status", st.done());

  // Waiting records, oldest first, at most MAX_RECORDS_PER_WRITE per request.
  // Records wait until the database's record numbers are known (loadSeq).
  int nA = 0, nR = 0, nH = 0, budget = seqLoaded_ ? MAX_RECORDS_PER_WRITE : 0;
  for (; nA < c_.alerts.size() && budget > 0; nA++, budget--) {
    const AlertRec& a = c_.alerts.at(nA);
    up.raw(("alerts/" + std::to_string(a.seq % ALERT_RING)).c_str(), jl::Obj()
                                                                         .str("type", a.type)
                                                                         .str("title", a.title)
                                                                         .str("message", a.message)
                                                                         .integer("time", epochMs(a.tS))
                                                                         .boolean("ack", false)
                                                                         .integer("seq", a.seq)
                                                                         .done());
  }
  for (; nR < c_.runs.size() && budget > 0; nR++, budget--) {
    const RunRec& r = c_.runs.at(nR);
    up.raw(("pump/runs/" + std::to_string(r.seq % RUN_RING)).c_str(), jl::Obj()
                                                                          .integer("t", epochMs(r.startS))
                                                                          .integer("dur", r.dur)
                                                                          .str("m", r.mode)
                                                                          .str("why", r.why)
                                                                          .num("sm", r.sm)
                                                                          .integer("seq", r.seq)
                                                                          .done());
  }
  for (; nH < c_.history.size() && budget > 0; nH++, budget--) {
    const HistRec& h = c_.history.at(nH);
    up.raw(("sensors/history/" + std::to_string(h.seq % HISTORY_RING)).c_str(), jl::Obj()
                                                                                    .num("moisture", h.moisture)
                                                                                    .num("temperature", h.temp)
                                                                                    .num("humidity", h.hum)
                                                                                    .boolean("pump", h.pump)
                                                                                    .boolean("ok", h.ok)
                                                                                    .integer("timestamp", epochMs(h.tS))
                                                                                    .integer("seq", h.seq)
                                                                                    .done());
  }

  up.str("device/owner", fb_.uid())
      .raw("device/heartbeat", "{\".sv\":\"timestamp\"}")
      .str("device/source", "esp32")
      .str("device/firmware", firmware)
      .null("device/simT")
      .raw("device/fault", faultJson(c_.fault()));
  if (rssi != 0) up.integer("device/rssi", rssi);
  else up.null("device/rssi");
  // Only after the database's own numbers were read, or a reboot could reuse them.
  if (seqLoaded_) {
    up.integer("device/seq/h", c_.seqH()).integer("device/seq/a", c_.seqA()).integer("device/seq/r", c_.seqR());
  }
  if (!deviceExtraJson.empty()) up.raw("device/esp32", deviceExtraJson);

  const int s = fb_.patch("", up.done(), nowS);
  if (s < 200 || s >= 300) return false;
  for (int i = 0; i < nA; i++) c_.alerts.pop();
  for (int i = 0; i < nR; i++) c_.runs.pop();
  for (int i = 0; i < nH; i++) c_.history.pop();
  return true;
}
