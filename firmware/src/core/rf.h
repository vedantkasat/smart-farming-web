// Random Forest "start irrigation now?" (see rf/train_rf.py for how it was
// trained and what its numbers mean). Pure lookup in const arrays: no heap,
// about 1 microsecond per tree on the ESP32.
#pragma once

#include "rf_model.h"

struct RfInput {
  float moisture, slopePerH, temperature, humidity, fc, wp, p, dryLimit;
};

// Mean of the trees' leaf probabilities (0..1). Irrigate when > 0.5.
float rfProbability(const float x[RF_N_FEATURES]);
float rfProbability(const RfInput& in);
