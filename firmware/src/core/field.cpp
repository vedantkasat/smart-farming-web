#include "field.h"

#include <math.h>

double round1(double v) { return round(v * 10.0) / 10.0; }

double FieldConfig::dryLimit() const { return round1(fc - p * (fc - wp)); }

bool FieldConfig::apply(const std::map<std::string, jl::Value>& m, std::string* why) {
  FieldConfig n = *this;
  n.fc = jl::getNum(m, "fc", fc);
  n.wp = jl::getNum(m, "wp", wp);
  n.p = jl::getNum(m, "p", p);
  double run = jl::getNum(m, "maxRunMin", maxRunMin);
  n.maxRunMin = int(run);
  n.crop = jl::getStr(m, "crop", crop);
  n.stage = jl::getStr(m, "stage", stage);
  n.soil = jl::getStr(m, "soil", soil);

  const char* bad = nullptr;
  if (!(n.fc > 0 && n.fc <= 100)) bad = "fc must be between 0 and 100";
  else if (!(n.wp >= 0 && n.wp < n.fc)) bad = "wp must be below fc";
  else if (!(n.p > 0 && n.p < 1)) bad = "p must be between 0 and 1";
  else if (!(run >= 1 && run <= 240)) bad = "maxRunMin must be 1 to 240";
  if (bad) {
    if (why) *why = bad;
    return false;
  }
  bool changed = !(n == *this);
  *this = n;
  return changed;
}

bool FieldConfig::operator==(const FieldConfig& o) const {
  return fc == o.fc && wp == o.wp && p == o.p && maxRunMin == o.maxRunMin && crop == o.crop && stage == o.stage &&
         soil == o.soil;
}

std::string FieldConfig::toJson() const {
  return jl::Obj()
      .num("fc", fc)
      .num("wp", wp)
      .num("p", p)
      .integer("maxRunMin", maxRunMin)
      .str("crop", crop)
      .str("stage", stage)
      .str("soil", soil)
      .done();
}
