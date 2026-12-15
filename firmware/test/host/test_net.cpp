// Firebase sync and SMS/WhatsApp requests, against a fake network.
#include <functional>
#include <map>

#include "../../src/core/json_lite.h"
#include "../../src/net/firebase_rest.h"
#include "../../src/net/messages.h"
#include "../../src/net/notifier.h"
#include "../../src/net/sync.h"
#include "check.h"

namespace {

struct Call {
  std::string method, url, body;
  Headers headers;
  std::string header(const std::string& k) const {
    for (auto& h : headers)
      if (h.first == k) return h.second;
    return "";
  }
};

struct FakeHttp : HttpTransport {
  std::vector<Call> calls;
  std::function<HttpResponse(const Call&)> answer;
  HttpResponse request(const char* method, const std::string& url, const Headers& headers,
                       const std::string& body) override {
    Call c{method, url, body, headers};
    calls.push_back(c);
    return answer(c);
  }
};

HttpResponse ok(const std::string& body, int status = 200) {
  HttpResponse r;
  r.status = status;
  r.body = body;
  return r;
}

struct NoPump : PumpDriver {
  void set(bool) override {}
};

FirebaseOptions fbOpts() {
  FirebaseOptions o;
  o.apiKey = "KEY";
  o.dbUrl = "https://db.example";
  o.email = "unit@farm.example";
  o.password = "pw";
  return o;
}

const char* kSignIn = R"({"idToken":"T1","refreshToken":"R1","expiresIn":"3600","localId":"UID9"})";

}  // namespace

TEST(firebase_sign_in_refresh_and_retry) {
  FakeHttp h;
  int dbCalls = 0;
  h.answer = [&](const Call& c) {
    if (c.url.find("signInWithPassword") != std::string::npos) return ok(kSignIn);
    if (c.url.find("/v1/token") != std::string::npos)
      return ok(R"({"id_token":"T2","refresh_token":"R2","expires_in":"3600","user_id":"UID9"})");
    dbCalls++;
    if (dbCalls == 2) return ok(R"({"error":"Auth token is expired"})", 401);
    return ok("null");
  };
  FirebaseRest fb(h, fbOpts());
  std::string body;
  CHECK_EQ(fb.get("config", &body, nullptr, 0), 200);
  CHECK_EQ(h.calls[0].method, std::string("POST"));
  CHECK_EQ(h.calls[0].url,
           std::string("https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=KEY"));
  std::map<std::string, jl::Value> m;
  CHECK(jl::parseObject(h.calls[0].body, m));
  CHECK_EQ(jl::getStr(m, "email"), std::string("unit@farm.example"));
  CHECK(m["returnSecureToken"].b);
  CHECK_EQ(h.calls[1].url, std::string("https://db.example/config.json?auth=T1"));
  CHECK_EQ(fb.uid(), std::string("UID9"));
  // 401 -> refresh once and repeat the request with the new token.
  CHECK_EQ(fb.get("config", &body, nullptr, 10), 200);
  CHECK_EQ(h.calls[3].url, std::string("https://securetoken.googleapis.com/v1/token?key=KEY"));
  CHECK_EQ(h.calls[3].body, std::string("grant_type=refresh_token&refresh_token=R1"));
  CHECK_EQ(h.calls[4].url, std::string("https://db.example/config.json?auth=T2"));
  // Refreshed 5 min before expiry, not before.
  size_t n = h.calls.size();
  fb.ensureToken(10 + 3600 - 301);
  CHECK_EQ(h.calls.size(), n);
  fb.ensureToken(10 + 3600 - 299);
  CHECK_EQ(h.calls.size(), n + 1);
}

TEST(firebase_wrong_password_backs_off) {
  FakeHttp h;
  h.answer = [](const Call&) { return ok(R"({"error":{"code":400,"message":"INVALID_LOGIN_CREDENTIALS"}})", 400); };
  FirebaseRest fb(h, fbOpts());
  CHECK(!fb.ensureToken(0));
  CHECK_EQ(fb.lastError(), std::string("sign-in failed: HTTP 400 INVALID_LOGIN_CREDENTIALS"));
  CHECK(!fb.ensureToken(10));
  CHECK_EQ(h.calls.size(), size_t(1));  // waits 30 s
  fb.ensureToken(30);
  CHECK_EQ(h.calls.size(), size_t(2));
  fb.ensureToken(60);
  CHECK_EQ(h.calls.size(), size_t(2));  // now 60 s
  fb.ensureToken(90);
  CHECK_EQ(h.calls.size(), size_t(3));
}

TEST(sync_writes_the_apps_paths_in_one_request) {
  FakeHttp h;
  h.answer = [](const Call& c) {
    if (c.url.find("signInWithPassword") != std::string::npos) return ok(kSignIn);
    if (c.url.find("/device/seq.json") != std::string::npos) return ok(R"({"h":40,"a":9,"r":2,"d":5})");
    return ok("", 204);
  };
  NoPump pump;
  Controller c(pump);
  c.setDecision(Decision::Rule);
  c.begin();
  FirebaseRest fb(h, fbOpts());
  Sync s(fb, c);
  c.cycle(0, Reading{true, 15, true, 30.2, 55});  // starts the pump: 2 alerts, 1 history point
  CHECK(!s.publish(0, -60, "esp32-test", ""));    // no clock yet: nothing written
  CHECK(h.calls.empty());
  const int64_t T0 = 1765500000000LL;
  s.setClock(T0, 0);
  CHECK(s.loadSeq(5));
  CHECK_EQ(c.seqH(), uint32_t(41));  // the waiting point became number 40
  CHECK(s.publish(5, -61, "esp32-test", R"({"x":1})"));
  const Call& w = h.calls.back();
  CHECK_EQ(w.method, std::string("PATCH"));
  CHECK_EQ(w.url, std::string("https://db.example/.json?auth=T1&print=silent"));
  std::map<std::string, jl::Value> m;
  CHECK(jl::parseObject(w.body, m));
  std::map<std::string, jl::Value> x;
  CHECK(jl::parseObject(m["sensors/latest"].str, x));
  CHECK_EQ(jl::getNum(x, "moisture", 0), 15.0);
  CHECK_EQ(jl::getNum(x, "temperature", 0), 30.2);
  CHECK_EQ(int64_t(jl::getNum(x, "timestamp", 0)), T0);
  CHECK(jl::parseObject(m["pump/status"].str, x));
  CHECK_EQ(jl::getStr(x, "state"), std::string("ON"));
  CHECK_EQ(jl::getStr(x, "mode"), std::string("AUTO"));
  CHECK_EQ(int64_t(jl::getNum(x, "startTime", 0)), T0);
  CHECK(m.count("alerts/9") && m.count("alerts/10"));  // continues from the database's a = 9
  CHECK(jl::parseObject(m["alerts/10"].str, x));
  CHECK_EQ(jl::getStr(x, "title"), std::string("Pump ON"));
  CHECK_EQ(int(jl::getNum(x, "seq", 0)), 10);
  CHECK(x["ack"].type == jl::Value::Bool && !x["ack"].b);
  CHECK(m.count("sensors/history/40"));
  CHECK_EQ(jl::getStr(m, "device/source"), std::string("esp32"));
  CHECK_EQ(jl::getStr(m, "device/owner"), std::string("UID9"));
  CHECK_EQ(m["device/heartbeat"].str, std::string(R"({".sv":"timestamp"})"));
  CHECK(m["device/simT"].type == jl::Value::Null);
  CHECK_EQ(jl::getNum(m, "device/seq/h", 0), 41.0);
  CHECK(!m.count("device/seq"));  // never overwrite the apps' "d" (disease) counter
  CHECK_EQ(jl::getNum(m, "device/rssi", 0), -61.0);
  CHECK(jl::parseObject(m["device/fault"].str, x));
  CHECK(x["ok"].b);
  CHECK_EQ(m["device/esp32"].str, std::string(R"({"x":1})"));
  // Sent records are removed; the next write carries state only.
  CHECK(c.alerts.empty() && c.history.empty());
  CHECK(s.publish(20, -61, "esp32-test", ""));
  CHECK(jl::parseObject(h.calls.back().body, m));
  CHECK(!m.count("alerts/9"));
}

TEST(sync_keeps_records_when_the_write_fails) {
  FakeHttp h;
  bool down = true;
  h.answer = [&](const Call& c) {
    if (c.url.find("signInWithPassword") != std::string::npos) return ok(kSignIn);
    if (c.url.find("/device/seq.json") != std::string::npos) return ok("null");
    if (down) {
      HttpResponse r;
      r.error = "connection lost";
      return r;
    }
    return ok("", 204);
  };
  NoPump pump;
  Controller c(pump);
  c.begin();
  FirebaseRest fb(h, fbOpts());
  Sync s(fb, c);
  s.setClock(1765500000000LL, 0);
  CHECK(s.loadSeq(0));
  for (int i = 0; i < 50; i++) c.cycle(i * 60, Reading{true, 23, false, 0, 0});
  CHECK(!s.publish(3000, 0, "t", ""));
  CHECK_EQ(c.history.size(), 10);
  down = false;
  CHECK(s.publish(3010, 0, "t", ""));
  CHECK(c.history.empty());
}

TEST(sync_pump_command_is_taken_once) {
  FakeHttp h;
  std::string command = R"({"command":"ON","requestedAt":1765500000000})";
  std::vector<std::string> deletes;
  h.answer = [&](const Call& c) {
    if (c.url.find("signInWithPassword") != std::string::npos) return ok(kSignIn);
    if (c.url.find("/pump/command.json") != std::string::npos) {
      if (c.method == "GET") {
        CHECK_EQ(c.header("X-Firebase-ETag"), std::string("true"));
        HttpResponse r = ok(command);
        r.etag = "E1";
        return r;
      }
      if (c.method == "DELETE") {
        deletes.push_back(c.header("if-match"));
        return ok("null");
      }
    }
    return ok("", 204);
  };
  NoPump pump;
  Controller c(pump);
  c.begin();
  c.cycle(0, Reading{true, 23, false, 0, 0});
  FirebaseRest fb(h, fbOpts());
  Sync s(fb, c);
  s.setClock(1765500000000LL + 5000, 10);
  CHECK(s.pollCommand(10));
  CHECK(c.pumpOn() && c.mode() == Mode::Manual);
  CHECK_EQ(deletes.size(), size_t(1));
  CHECK_EQ(deletes[0], std::string("E1"));
  // Changed between read and delete (412): not applied now.
  h.answer = [&](const Call& cc) {
    if (cc.method == "GET") {
      HttpResponse r = ok(R"({"command":"OFF","requestedAt":1765500005000})");
      r.etag = "E2";
      return r;
    }
    return ok(R"({"error":"..."})", 412);
  };
  CHECK(!s.pollCommand(13));
  CHECK(c.pumpOn());
  // Pressed 15 min ago while the unit was offline: removed but not acted on.
  h.answer = [&](const Call& cc) {
    if (cc.method == "GET") {
      HttpResponse r = ok(R"({"command":"OFF","requestedAt":1765499000000})");
      r.etag = "E3";
      return r;
    }
    return ok("null");
  };
  CHECK(!s.pollCommand(16));
  CHECK(c.pumpOn());
  CHECK_EQ(s.staleCommands(), uint32_t(1));
  // Nothing waiting.
  h.answer = [&](const Call&) {
    HttpResponse r = ok("null");
    r.etag = "E4";
    return r;
  };
  CHECK(!s.pollCommand(19));
}

TEST(sync_config_from_the_app) {
  FakeHttp h;
  h.answer = [](const Call& c) {
    if (c.url.find("signInWithPassword") != std::string::npos) return ok(kSignIn);
    return ok(R"({"crop":"onion","stage":"bulbing","soil":"sandy","fc":12,"wp":5,"p":0.225,"dryLimit":10.4,"maxRunMin":25,"updatedAt":1})");
  };
  NoPump pump;
  Controller c(pump);
  FirebaseRest fb(h, fbOpts());
  Sync s(fb, c);
  int changes = 0;
  CHECK(s.pullConfig(0, [&](const FieldConfig&) { changes++; }));
  CHECK_EQ(changes, 1);
  CHECK_NEAR(c.config().dryLimit(), 10.4, 1e-9);  // same as the app computed
  CHECK_EQ(c.config().maxRunMin, 25);
  CHECK(s.pullConfig(60, [&](const FieldConfig&) { changes++; }));
  CHECK_EQ(changes, 1);
}

// ---------------------------------------------------------------- alerts

static NotifierOptions alertOpts() {
  NotifierOptions o;
  o.farm = "Patil farm";
  for (int i = 0; i < int(Notice::Count); i++) o.enabled[i] = true;
  o.enabled[int(Notice::ManualOn)] = o.enabled[int(Notice::ManualOff)] = false;
  return o;
}

static NoticeEvent started(double m = 19.8) {
  NoticeEvent n;
  n.kind = Notice::IrrigationStarted;
  n.moisture = m;
  n.limit = 19.8;
  return n;
}

TEST(ntfy_request) {
  FakeHttp h;
  h.answer = [](const Call&) { return ok(R"({"id":"abc","event":"message","topic":"farm-b18-test"})"); };
  NotifierOptions o = alertOpts();
  o.topic = "farm-b18-test";
  Notifier n(h, o);
  CHECK(n.configured());
  CHECK(n.offer(started(), 0, 1));
  CHECK(n.service(0));
  CHECK_EQ(h.calls.size(), size_t(1));
  const Call& c = h.calls[0];
  CHECK_EQ(c.method, std::string("POST"));
  CHECK_EQ(c.url, std::string("https://ntfy.sh/"));  // JSON goes to the server root
  CHECK_EQ(c.header("Content-Type"), std::string("application/json"));
  CHECK_EQ(c.header("Authorization"), std::string(""));  // public server: no account
  std::map<std::string, jl::Value> m;
  CHECK(jl::parseObject(c.body, m));
  CHECK_EQ(jl::getStr(m, "topic"), std::string("farm-b18-test"));
  CHECK_EQ(jl::getStr(m, "title"), std::string("Patil farm"));
  CHECK_EQ(jl::getStr(m, "message"), std::string("Pump ON (Auto). Moisture 19.8% reached the dry limit of 19.8%."));
  CHECK_EQ(jl::getNum(m, "priority", 0), 3.0);
  CHECK_EQ(m["tags"].str, std::string(R"(["droplet"])"));
  CHECK_EQ(n.sent(), uint32_t(1));
  CHECK(!n.service(1));  // nothing left
}

TEST(ntfy_own_server_with_token) {
  FakeHttp h;
  h.answer = [](const Call&) { return ok("{}"); };
  NotifierOptions o = alertOpts();
  o.server = "http://192.168.1.20:8080/";
  o.topic = "farm";
  o.token = "tk_test";
  Notifier n(h, o);
  NoticeEvent f;
  f.kind = Notice::MaxRun;
  f.minutes = 30;
  n.offer(f, 0, 1);
  n.service(0);
  CHECK_EQ(h.calls[0].url, std::string("http://192.168.1.20:8080/"));
  CHECK_EQ(h.calls[0].header("Authorization"), std::string("Bearer tk_test"));
  std::map<std::string, jl::Value> m;
  CHECK(jl::parseObject(h.calls[0].body, m));
  CHECK_EQ(jl::getNum(m, "priority", 0), 4.0);  // safety stop: high
  CHECK_EQ(m["tags"].str, std::string(R"(["warning"])"));
}

TEST(ntfy_alert_in_hindi_stays_utf8) {
  FakeHttp h;
  h.answer = [](const Call&) { return ok("{}"); };
  NotifierOptions o = alertOpts();
  o.lang = "hi";
  o.farm = "पाटील खेत";
  o.topic = "farm";
  Notifier n(h, o);
  CHECK(n.offer(started(), 0, 1));
  CHECK(n.service(0));
  std::map<std::string, jl::Value> m;
  CHECK(jl::parseObject(h.calls[0].body, m));
  CHECK_EQ(jl::getStr(m, "title"), std::string("पाटील खेत"));
  const std::string msg = jl::getStr(m, "message");
  CHECK(msg.find("नमी") != std::string::npos);
  CHECK(msg.find("पाटील खेत") == std::string::npos);  // the title is not repeated
  CHECK(h.calls[0].body.size() < 4096);  // ntfy's message limit
}

TEST(alerts_retry_then_give_up) {
  FakeHttp h;
  int status = 503;
  h.answer = [&](const Call&) { return ok("busy", status); };
  NotifierOptions o = alertOpts();
  o.topic = "farm";
  Notifier n(h, o);
  n.offer(started(), 0, 1);
  CHECK(n.service(0));
  CHECK(!n.service(30));  // waits 60 s
  CHECK(n.service(60));   // second try fails: waits 120 s
  CHECK(!n.service(179));
  CHECK(n.service(180));
  CHECK(n.service(420));
  CHECK(n.service(900));  // fifth and last try
  CHECK(n.idle());
  CHECK_EQ(n.failed(), uint32_t(1));
  // A refused token is not retried.
  status = 403;
  NoticeEvent t;
  t.kind = Notice::Test;
  n.offer(t, 1000, 1);
  CHECK(n.service(1000));
  CHECK(n.idle());
  CHECK_EQ(n.failed(), uint32_t(2));
}

TEST(alerts_cooldown_and_daily_cap) {
  FakeHttp h;
  h.answer = [](const Call&) { return ok("{}"); };
  NotifierOptions o = alertOpts();
  o.topic = "farm";
  Notifier n(h, o);
  CHECK(n.offer(started(), 0, 1));
  CHECK(!n.offer(started(), 600, 1));  // 10 min later: same kind, skipped
  CHECK(n.offer(started(), 1200, 1));  // 20 min: allowed
  // A range fault and the no-reading fault after it are both told.
  NoticeEvent f;
  f.kind = Notice::SensorFault;
  f.fault = FaultCode::Range;
  f.value = -2.5;
  CHECK(n.offer(f, 1300, 1));
  f.fault = FaultCode::NoData;
  CHECK(n.offer(f, 1420, 1));
  NoticeEvent okN;
  okN.kind = Notice::SensorOk;
  CHECK(n.offer(okN, 1500, 1));
  CHECK(!n.offer(okN, 3000, 1));  // no fault told since: nothing to say
  // Daily cap: 12, plus 3 for faults.
  int queued = 5;
  for (int i = 0; i < 20; i++)
    if (n.offer(started(), 10000 + i * 1300, 1)) queued++;
  CHECK_EQ(queued, 12);
  NoticeEvent mr;
  mr.kind = Notice::MaxRun;
  mr.minutes = 30;
  CHECK(n.offer(mr, 50000, 1));
  CHECK(!n.offer(started(), 52000, 1));
  CHECK(n.offer(started(), 52000, 2));  // next day
}

TEST(alert_errors_hide_long_numbers) {
  FakeHttp h;
  h.answer = [](const Call&) {
    return ok(R"({"code":40301,"http":403,"error":"forbidden, ref 9876543210"})", 403);
  };
  NotifierOptions o = alertOpts();
  o.topic = "farm";
  Notifier n(h, o);
  n.offer(started(), 0, 1);
  n.service(0);
  CHECK(n.lastError().find("9876543210") == std::string::npos);
  CHECK(n.lastError().find("40301") != std::string::npos);  // short codes stay readable
  CHECK(n.lastError().find("ntfy: HTTP 403") == 0);
  CHECK(n.idle());  // not retried
}

TEST(alerts_off_when_nothing_is_set_up) {
  FakeHttp h;
  h.answer = [](const Call&) { return ok(""); };
  Notifier n(h, alertOpts());
  CHECK(!n.configured());
  CHECK(!n.offer(started(), 0, 1));
  CHECK(!n.service(0));
}

TEST(message_texts_in_three_languages) {
  std::vector<NoticeEvent> all;
  for (int k = 0; k < int(Notice::Count); k++) {
    NoticeEvent n;
    n.kind = Notice(k);
    n.moisture = 18.94;
    n.limit = 19.8;
    n.minutes = 12;
    n.count = 1;
    n.fault = FaultCode::Range;
    n.value = -2.5;
    all.push_back(n);
  }
  for (const char* lang : {"en", "hi", "mr"}) {
    for (const auto& n : all) {
      const std::string s = renderNotice(n, lang, "Farm");
      CHECK(s.find('{') == std::string::npos);
      CHECK(s.rfind("Farm", 0) == 0);
      CHECK(s.size() < 300);
    }
  }
  NoticeEvent f;
  f.kind = Notice::SensorFault;
  f.fault = FaultCode::NoData;
  f.count = 1;
  CHECK_EQ(renderNotice(f, "en", "Farm"),
           std::string("Farm: Sensor fault. No valid reading for 3 cycles. Pump stopped. Please check the sensor and its wire."));
  CHECK_EQ(renderNotice(f, "mr", "Farm"),
           std::string("Farm: सेन्सरमध्ये बिघाड. सलग 3 वेळा योग्य नोंद मिळाली नाही. पंप बंद केला. कृपया सेन्सर आणि त्याची वायर तपासा."));
  NoticeEvent d;
  d.kind = Notice::DailySummary;
  d.moisture = 22;
  d.count = 3;
  d.minutes = 41;
  CHECK_EQ(renderNotice(d, "en", "Farm"),
           std::string("Farm today: moisture 22%, the pump ran 3 times for 41 min. All readings normal."));
  CHECK_EQ(renderNotice(d, "hi", "Farm"),
           std::string("Farm आज: नमी 22%, पंप 3 बार में कुल 41 मिनट चला। सभी रीडिंग सामान्य हैं।"));
  NoticeEvent u;
  u.kind = Notice::Boot;
  u.hasMoisture = false;
  CHECK_EQ(renderNotice(u, "en", "Farm"), std::string("Farm: The field unit has started. Moisture --%."));
}
