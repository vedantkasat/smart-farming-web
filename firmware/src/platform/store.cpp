#include "store.h"

#include <Preferences.h>

#include <map>

#include "../core/json_lite.h"

static Preferences prefs;

namespace store {

void begin() { prefs.begin("farm", false); }

bool loadConfig(FieldConfig& c) {
  String s = prefs.getString("cfg", "");
  if (s.isEmpty()) return false;
  std::map<std::string, jl::Value> m;
  if (!jl::parseObject(s.c_str(), m)) return false;
  FieldConfig n = c;
  n.apply(m);
  c = n;
  return true;
}

void saveConfig(const FieldConfig& c) { prefs.putString("cfg", c.toJson().c_str()); }

void loadSeq(uint32_t& h, uint32_t& a, uint32_t& r) {
  h = prefs.getUInt("seqH", 0);
  a = prefs.getUInt("seqA", 0);
  r = prefs.getUInt("seqR", 0);
}

void saveSeq(uint32_t h, uint32_t a, uint32_t r) {
  prefs.putUInt("seqH", h);
  prefs.putUInt("seqA", a);
  prefs.putUInt("seqR", r);
}

bool loadCalibration(SoilCalibration& c) {
  if (!prefs.isKey("calDry")) return false;
  c.mvDry = prefs.getFloat("calDry");
  c.pctDry = prefs.getFloat("calDryP");
  c.mvWet = prefs.getFloat("calWet");
  c.pctWet = prefs.getFloat("calWetP");
  c.points = prefs.getUChar("calPts", 0);
  c.calibrated = c.points == 3;
  return true;
}

void saveCalibration(const SoilCalibration& c) {
  prefs.putFloat("calDry", c.mvDry);
  prefs.putFloat("calDryP", c.pctDry);
  prefs.putFloat("calWet", c.mvWet);
  prefs.putFloat("calWetP", c.pctWet);
  prefs.putUChar("calPts", c.points);
}

void clearCalibration() {
  prefs.remove("calDry");
  prefs.remove("calDryP");
  prefs.remove("calWet");
  prefs.remove("calWetP");
  prefs.remove("calPts");
}

int loadDecision(int fallback) { return prefs.getInt("decision", fallback); }
void saveDecision(int d) { prefs.putInt("decision", d); }

}  // namespace store
