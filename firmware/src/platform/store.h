// What the unit remembers across power cuts (ESP32 flash, NVS): the last
// field settings from the app (so it irrigates correctly with no internet),
// record numbers, soil calibration and the Auto decision method.
#pragma once

#include <stdint.h>

#include <string>

#include "../core/field.h"
#include "sensors.h"

namespace store {
void begin();
bool loadConfig(FieldConfig& c);
void saveConfig(const FieldConfig& c);
void loadSeq(uint32_t& h, uint32_t& a, uint32_t& r);
void saveSeq(uint32_t h, uint32_t a, uint32_t r);
bool loadCalibration(SoilCalibration& c);
void saveCalibration(const SoilCalibration& c);
void clearCalibration();
int loadDecision(int fallback);
void saveDecision(int d);
}  // namespace store
