// Field settings the app writes to `config` (report Table 7.1) and the
// irrigation thresholds derived from them (report section 6.2).
#pragma once

#include <map>
#include <string>

#include "json_lite.h"

struct FieldConfig {
  // Defaults = loam, tomato, vegetative stage (the app's defaults), so the
  // unit irrigates sensibly before it has ever reached Firebase.
  double fc = 25;      // field capacity, % volumetric
  double wp = 12;      // wilting point, %
  double p = 0.40;     // depletion fraction, already cut by 25 % in a sensitive stage
  int maxRunMin = 30;  // report: 30 min
  std::string crop = "tomato", stage = "vegetative", soil = "loam";

  // Dry limit = FC - p x (FC - WP), rounded to 0.1 like the apps.
  double dryLimit() const;
  double stopAt() const { return fc; }

  // Reads the app's `config` object. Values out of range are refused and the
  // current ones kept. Returns true if anything changed.
  bool apply(const std::map<std::string, jl::Value>& m, std::string* why = nullptr);
  bool operator==(const FieldConfig& o) const;

  std::string toJson() const;  // for saving on the device
};

double round1(double v);
