// The firmware's real Firebase code (FirebaseRest + Sync + Controller)
// against the local Auth and Realtime Database emulators running the
// project's own security rules (firebase/database.rules.json).
// Run with:  firmware/test/emulator/run.sh
#include <time.h>

#include <map>

#include "../../src/core/controller.h"
#include "../../src/core/json_lite.h"
#include "../../src/net/firebase_rest.h"
#include "../../src/net/sync.h"
#include "../host/check.h"
#include "posix_http.h"

namespace {

const std::string AUTH = "http://127.0.0.1:9099";
const std::string DB = "http://127.0.0.1:9000";
const std::string NS = "demo-smart-farming-default-rtdb";

PosixHttp http;

struct Relay : PumpDriver {
  bool on = false;
  void set(bool v) override { on = v; }
};

// Admin access ("owner" is the emulator's admin token): bypasses the rules,
// standing in for the Firebase console.
HttpResponse admin(const char* method, const std::string& path, const std::string& body = "") {
  return http.request(method, DB + "/" + path + ".json?ns=" + NS, {{"Authorization", "Bearer owner"}}, body);
}

std::map<std::string, jl::Value> adminGet(const std::string& path) {
  std::map<std::string, jl::Value> m;
  jl::parseObject(admin("GET", path).body, m);
  return m;
}

std::string signUp(const std::string& email) {
  HttpResponse r = http.request("POST", AUTH + "/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo",
                                {{"Content-Type", "application/json"}},
                                R"({"email":")" + email + R"(","password":"test-only-1","returnSecureToken":true})");
  std::map<std::string, jl::Value> m;
  jl::parseObject(r.body, m);
  return jl::getStr(m, "localId");
}

FirebaseOptions opts(const std::string& email) {
  FirebaseOptions o;
  o.apiKey = "demo";
  o.dbUrl = DB;
  o.ns = NS;
  o.email = email;
  o.password = "test-only-1";
  o.authHost = AUTH + "/identitytoolkit.googleapis.com";
  o.tokenHost = AUTH + "/securetoken.googleapis.com";
  return o;
}

int64_t nowMs() {
  timespec ts;
  clock_gettime(CLOCK_REALTIME, &ts);
  return int64_t(ts.tv_sec) * 1000 + ts.tv_nsec / 1000000;
}

std::string deviceUid, appUid, strangerUid;

void setupOnce() {
  static bool done = false;
  if (done) return;
  done = true;
  // Accounts in the Auth emulator only (never real ones).
  deviceUid = signUp("unit1@farm.test");
  appUid = signUp("farmer@farm.test");
  strangerUid = signUp("stranger@farm.test");
  CHECK(!deviceUid.empty() && !appUid.empty() && !strangerUid.empty());
  // What the team does once in the Firebase console: add the device and the
  // farmer as members, and the data the apps already wrote.
  CHECK_EQ(admin("PUT", "", R"({"members":{")" + deviceUid + R"(":true,")" + appUid +
                                R"(":true},"config":{"crop":"onion","stage":"bulbing","soil":"sandy","fc":12,"wp":5,"p":0.225,"maxRunMin":25},)"
                                R"("device":{"seq":{"h":5,"a":3,"r":1,"d":7}},"disease":{"x":{"label":"leaf blight"}}})")
               .status,
           200);
}

}  // namespace

TEST(member_device_reads_config_and_writes_every_path) {
  setupOnce();
  Relay relay;
  Controller c(relay);
  c.setDecision(Decision::Rule);
  c.begin();
  FirebaseRest fb(http, opts("unit1@farm.test"));
  Sync s(fb, c);
  CHECK(fb.ensureToken(0));
  CHECK_EQ(fb.uid(), deviceUid);
  int changed = 0;
  CHECK(s.pullConfig(0, [&](const FieldConfig&) { changed++; }));
  CHECK_EQ(changed, 1);
  CHECK_NEAR(c.config().dryLimit(), 10.4, 1e-9);
  CHECK_EQ(c.config().maxRunMin, 25);
  s.setClock(nowMs(), 0);
  CHECK(s.loadSeq(0));
  c.cycle(0, Reading{true, 9.5, true, 31.4, 48});  // below the onion/sandy dry limit
  CHECK(relay.on);
  const int64_t before = nowMs();
  CHECK(s.publish(1, -58, "esp32-emulator", R"({"uptimeS":1})"));

  auto latest = adminGet("sensors/latest");
  CHECK_EQ(jl::getNum(latest, "moisture", -1), 9.5);
  CHECK_EQ(jl::getNum(latest, "humidity", -1), 48.0);
  auto status = adminGet("pump/status");
  CHECK_EQ(jl::getStr(status, "state"), std::string("ON"));
  CHECK_EQ(jl::getStr(status, "mode"), std::string("AUTO"));
  auto dry = adminGet("alerts/3");
  CHECK_EQ(jl::getStr(dry, "title"), std::string("Dry soil"));
  CHECK_EQ(jl::getStr(dry, "message"), std::string("Moisture 9.5% reached the dry limit of 10.4%."));
  CHECK_EQ(jl::getStr(adminGet("alerts/4"), "message"), std::string("Auto, moisture 9.5%"));
  CHECK_EQ(jl::getNum(adminGet("sensors/history/5"), "moisture", -1), 9.5);
  auto dev = adminGet("device");
  CHECK_EQ(jl::getStr(dev, "source"), std::string("esp32"));
  CHECK_EQ(jl::getStr(dev, "owner"), deviceUid);
  const double hb = jl::getNum(dev, "heartbeat", 0);
  CHECK(hb >= before - 5000 && hb <= nowMs() + 5000);  // server time
  auto seq = adminGet("device/seq");
  CHECK_EQ(jl::getNum(seq, "h", 0), 6.0);
  CHECK_EQ(jl::getNum(seq, "a", 0), 5.0);
  CHECK_EQ(jl::getNum(seq, "d", 0), 7.0);  // the apps' disease counter is untouched
  CHECK_EQ(jl::getStr(adminGet("disease/x"), "label"), std::string("leaf blight"));
  CHECK_EQ(jl::getNum(adminGet("device/esp32"), "uptimeS", 0), 1.0);
}

TEST(app_command_is_taken_once_and_the_rules_check_it) {
  setupOnce();
  Relay relay;
  Controller c(relay);
  c.setDecision(Decision::Rule);
  c.begin();
  c.cycle(0, Reading{true, 11, false, 0, 0});
  FirebaseRest fb(http, opts("unit1@farm.test"));
  Sync s(fb, c);
  s.setClock(nowMs(), 0);
  // The farmer's app (a member) presses Pump ON.
  FirebaseRest app(http, opts("farmer@farm.test"));
  CHECK_EQ(app.put("pump/command", R"({"command":"ON","requestedAt":)" + std::to_string(nowMs()) + "}", 0), 204);  // print=silent: no body
  CHECK(s.pollCommand(1));
  CHECK(relay.on);
  CHECK(c.mode() == Mode::Manual);
  CHECK_EQ(admin("GET", "pump/command").body, std::string("null"));
  CHECK(!s.pollCommand(4));  // taken once
  // The rules refuse a command the apps would never send.
  const int bad = app.put("pump/command", R"({"command":"FLOOD","requestedAt":1})", 0);
  CHECK(bad == 401 || bad == 403);
  // A command changed after the unit read it is not deleted (ETag check).
  CHECK_EQ(app.put("pump/command", R"({"command":"OFF","requestedAt":1})", 0), 204);
  std::string body, etag;
  CHECK_EQ(fb.get("pump/command", &body, &etag, 5), 200);
  CHECK(!etag.empty());
  CHECK_EQ(app.put("pump/command", R"({"command":"AUTO","requestedAt":2})", 0), 204);
  CHECK_EQ(fb.removeIf("pump/command", etag, 5), 412);
  CHECK(admin("GET", "pump/command").body.find("AUTO") != std::string::npos);
  admin("DELETE", "pump/command");
}

TEST(non_member_can_neither_read_nor_write) {
  setupOnce();
  Relay relay;
  Controller c(relay);
  c.begin();
  c.cycle(0, Reading{true, 40, false, 0, 0});
  FirebaseRest fb(http, opts("stranger@farm.test"));
  Sync s(fb, c);
  s.setClock(nowMs(), 0);
  std::string body;
  const int r = fb.get("config", &body, nullptr, 0);
  CHECK(r == 401 || r == 403);
  CHECK(!s.publish(1, 0, "x", ""));
  CHECK_EQ(jl::getNum(adminGet("sensors/latest"), "moisture", -1), 9.5);  // unchanged
  // Nobody can make themselves a member.
  const int m = fb.put("members/" + strangerUid, "true", 0);
  CHECK(m == 401 || m == 403);
}

TEST(token_refresh_against_the_auth_emulator) {
  setupOnce();
  FirebaseRest fb(http, opts("unit1@farm.test"));
  CHECK(fb.ensureToken(0));
  const int before = http.requests;
  fb.invalidate();  // as if an hour had passed
  CHECK(fb.ensureToken(10));
  CHECK_EQ(http.requests, before + 1);  // one refresh request, no new sign-in
  std::string body;
  CHECK_EQ(fb.get("config", &body, nullptr, 10), 200);
}

TEST(wrong_device_password_is_refused) {
  setupOnce();
  FirebaseOptions o = opts("unit1@farm.test");
  o.password = "wrong";
  FirebaseRest fb(http, o);
  CHECK(!fb.ensureToken(0));
  CHECK(fb.lastError().find("sign-in failed: HTTP 400") == 0);
}
