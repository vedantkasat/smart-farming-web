// Tests of the portable core: JSON, number text, field thresholds, trend,
// fault rules and the Random Forest (exact match with scikit-learn).
#include <fstream>
#include <map>
#include <random>
#include <sstream>

#include "../../src/core/faults.h"
#include "../../src/core/field.h"
#include "../../src/core/json_lite.h"
#include "../../src/core/rf.h"
#include "../../src/core/trend.h"
#include "../../src/core/util.h"
#include "check.h"

#ifndef DATA_DIR
#define DATA_DIR "test/data"
#endif

TEST(json_parse) {
  std::map<std::string, jl::Value> m;
  CHECK(jl::parseObject(
      R"({"a":1.5,"b":"x\"y\\zé😀","c":true,"d":null,"e":{"k":[1,2]},"f":[{"x":1}],"g":-2e3})", m));
  CHECK_EQ(m["a"].num, 1.5);
  CHECK_EQ(m["b"].str, std::string("x\"y\\z\xc3\xa9\xf0\x9f\x98\x80"));
  CHECK(m["c"].type == jl::Value::Bool && m["c"].b);
  CHECK(m["d"].type == jl::Value::Null);
  CHECK(m["e"].type == jl::Value::Object);
  CHECK_EQ(m["e"].str, std::string(R"({"k":[1,2]})"));
  CHECK(m["f"].type == jl::Value::Array);
  CHECK_EQ(m["g"].num, -2000.0);
  std::map<std::string, jl::Value> n;
  CHECK(!jl::parseObject("null", n));
  CHECK(!jl::parseObject("{\"a\":1", n));
  CHECK(!jl::parseObject("{\"a\":1} x", n));
}

TEST(json_build) {
  std::string s = jl::Obj().num("m", 18.9).integer("t", 1765500000000LL).str("s", "a\"b\n").boolean("ok", false).null("z").done();
  CHECK_EQ(s, std::string(R"({"m":18.9,"t":1765500000000,"s":"a\"b\n","ok":false,"z":null})"));
  CHECK_EQ(jl::number(25), std::string("25"));
  CHECK_EQ(jl::number(0.1 + 0.2), std::string("0.30000000000000004"));
  CHECK_EQ(jl::number(19.8), std::string("19.8"));
  // Round trip
  std::map<std::string, jl::Value> m;
  CHECK(jl::parseObject(s, m));
  CHECK_EQ(m["s"].str, std::string("a\"b\n"));
}

TEST(util_numbers) {
  CHECK_EQ(fmtNum(25), std::string("25"));
  CHECK_EQ(fmtNum(18.94), std::string("18.9"));
  CHECK_EQ(fmtNum(-0.04), std::string("0"));
  CHECK_EQ(fmtNum(-2.5), std::string("-2.5"));
  CHECK_EQ(fixed1(25), std::string("25.0"));
  CHECK_EQ(fixed1(19.84), std::string("19.8"));
  CHECK_EQ(urlEncode("a b&c=+91"), std::string("a%20b%26c%3D%2B91"));
  CHECK_EQ(urlEncode("नमी"), std::string("%E0%A4%A8%E0%A4%AE%E0%A5%80"));
  CHECK_EQ(base64("AC123:tok"), std::string("QUMxMjM6dG9r"));
  CHECK_EQ(base64("ab"), std::string("YWI="));
  CHECK_EQ(fill("Moisture {m}% of {d}% {x}", {{"m", "18.9"}, {"d", "20"}}), std::string("Moisture 18.9% of 20% {x}"));
}

TEST(field_thresholds) {
  // Report 6.2: dry limit = FC - p (FC - WP); the apps round to 0.1.
  FieldConfig c;  // loam, tomato
  CHECK_NEAR(c.dryLimit(), 19.8, 1e-9);
  CHECK_NEAR(c.stopAt(), 25, 1e-9);
  std::map<std::string, jl::Value> m;
  CHECK(jl::parseObject(R"({"fc":12,"wp":5,"p":0.3,"crop":"onion","soil":"sandy","maxRunMin":20})", m));
  CHECK(c.apply(m));
  CHECK_NEAR(c.dryLimit(), 9.9, 1e-9);
  CHECK_EQ(c.maxRunMin, 20);
  CHECK(!c.apply(m));  // same again: no change
  CHECK(jl::parseObject(R"({"fc":36,"wp":22,"p":0.4125})", m));  // clay, maize, sensitive stage (0.55 x 0.75)
  CHECK(c.apply(m));
  CHECK_NEAR(c.dryLimit(), 30.2, 1e-9);
  // Bad values are refused and the old settings kept.
  std::string why;
  CHECK(jl::parseObject(R"({"fc":20,"wp":25,"p":0.4})", m));
  CHECK(!c.apply(m, &why));
  CHECK_NEAR(c.fc, 36, 1e-9);
  CHECK(!why.empty());
  CHECK(jl::parseObject(R"({"maxRunMin":0})", m));
  CHECK(!c.apply(m));
  // Saved and loaded again.
  FieldConfig d;
  CHECK(jl::parseObject(c.toJson(), m));
  d.apply(m);
  CHECK(d == c);
}

TEST(trend_slope) {
  Trend t;
  CHECK_EQ(t.slopePerHour(), 0.0);
  for (int i = 0; i <= 5; i++) t.add(1000 + i * 60, 20 - 0.01 * i);  // 5 min: too short
  CHECK_EQ(t.slopePerHour(), 0.0);
  Trend u;
  for (int i = 0; i <= 60; i++) u.add(1000 + i * 60, 30 - i * (1.2 / 60));  // -1.2 %/h for an hour
  CHECK_NEAR(u.slopePerHour(), -1.2, 1e-9);
  CHECK_EQ(u.size(), 31);  // last 30 min only
  // Same as the Python training code on a noisy series (value from lsq_slope_per_h).
  Trend v;
  const double vals[] = {20.1, 20.3, 19.9, 20.0, 19.8, 19.9, 19.6, 19.7, 19.5, 19.6, 19.3};
  for (int i = 0; i < 11; i++) v.add(i * 60, vals[i]);
  CHECK_NEAR(v.slopePerHour(), -4.799999999999998, 1e-9);  // rf/train_rf.py lsq_slope_per_h
}

TEST(fault_rules) {
  FaultDetector d;
  // No valid reading for 3 cycles
  CHECK(d.update(true, 20, false, 0).ok());
  CHECK(d.update(false, 0, false, 60).ok());
  CHECK(d.update(false, 0, false, 120).ok());
  Fault f = d.update(false, 0, false, 180);
  CHECK(f.code == FaultCode::NoData);
  CHECK_EQ(f.msg, std::string("No valid reading for 3 cycles"));
  CHECK(d.update(true, 20, false, 240).ok());
  // Out of range: rejected, and counts as no valid reading
  f = d.update(true, -2.5, false, 300);
  CHECK(f.code == FaultCode::Range);
  CHECK_EQ(f.msg, std::string("Reading out of range (-2.5%), rejected"));
  CHECK(d.update(true, 104, false, 360).code == FaultCode::Range);
  CHECK(d.update(true, 104, false, 420).code == FaultCode::NoData);
  // Stuck: change < 0.5 for 30 min with the pump on
  FaultDetector s;
  for (int i = 0; i < 30; i++) CHECK(s.update(true, 15.0 + (i % 2) * 0.3, true, i * 60).ok());
  CHECK(s.update(true, 15.2, true, 1800).code == FaultCode::Stuck);
  // A change of 0.5 restarts the 30 min
  FaultDetector r;
  for (int i = 0; i <= 25; i++) r.update(true, 15, true, i * 60);
  CHECK(r.update(true, 15.5, true, 26 * 60).ok());
  CHECK(r.update(true, 15.6, true, 50 * 60).ok());
  CHECK(r.update(true, 15.6, true, 56 * 60).code == FaultCode::Stuck);
  // Pump off: no stuck check
  FaultDetector o;
  for (int i = 0; i < 100; i++) CHECK(o.update(true, 15, false, i * 60).ok());
}

static std::vector<std::string> splitCsv(const std::string& line) {
  std::vector<std::string> out;
  std::stringstream ss(line);
  std::string x;
  while (std::getline(ss, x, ',')) out.push_back(x);
  return out;
}

TEST(random_forest_matches_sklearn) {
  std::ifstream in(std::string(DATA_DIR) + "/rf_parity.csv");
  CHECK(in.good());
  std::string line;
  std::getline(in, line);
  int rows = 0, classSame = 0, ties = 0;
  double worst = 0;
  while (std::getline(in, line)) {
    auto v = splitCsv(line);
    if (v.size() != 11) continue;
    float x[RF_N_FEATURES];
    for (int i = 0; i < RF_N_FEATURES; i++) x[i] = strtof(v[i].c_str(), nullptr);
    const float want = strtof(v[10].c_str(), nullptr);
    const int cls = atoi(v[9].c_str());
    const float got = rfProbability(x);
    worst = std::max(worst, double(fabsf(got - want)));
    if (fabsf(want - 0.5f) < 1e-5f) ties++;
    else if ((got > 0.5f) == (cls == 1)) classSame++;
    rows++;
  }
  CHECK_EQ(rows, 3000);
  CHECK_EQ(classSame + ties, rows);
  CHECK(worst < 1e-5);
  printf("    forest: %d rows, same class as scikit-learn in all %d non-tie rows, largest probability gap %.2g\n",
         rows, classSame, worst);
}

TEST(random_forest_guard_rails_hold) {
  // The controller lets the forest act only between dry-1 and dry+2; check
  // the forest itself also behaves sensibly well outside that band.
  std::mt19937 g(7);
  std::uniform_real_distribution<float> u(0, 1);
  int wetStarts = 0, n = 0;
  for (int i = 0; i < 20000; i++) {
    RfInput in;
    in.fc = 12 + u(g) * 26;
    in.wp = in.fc * (0.4f + 0.2f * u(g));
    in.p = 0.22f + 0.33f * u(g);
    in.dryLimit = float(round1(in.fc - in.p * (in.fc - in.wp)));
    in.moisture = in.dryLimit + 5 + u(g) * 5;  // clearly wet
    in.slopePerH = -0.5f * u(g);
    in.temperature = 22 + 12 * u(g);
    in.humidity = 40 + 30 * u(g);
    if (rfProbability(in) > 0.5f) wetStarts++;
    n++;
  }
  CHECK_EQ(wetStarts, 0);
}
