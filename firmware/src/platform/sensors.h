// Sensor drivers: capacitive soil moisture on an ADC1 pin, DHT22 air
// temperature and humidity. Calibration is kept in flash (store.h).
#pragma once

#include <stdint.h>

#include "../core/controller.h"

struct SoilCalibration {
  float mvDry, pctDry, mvWet, pctWet;
  uint8_t points;   // bit 0: dry point set in your soil, bit 1: wet point
  bool calibrated;  // both points set; false = (partly) the defaults from config.h
};

class Sensors {
 public:
  void begin(const SoilCalibration& cal);
  Reading read();  // takes about 5 ms (DHT22) plus the ADC samples
  int soilMv() const { return lastMv_; }  // median of the last measurement
  int measureSoilMv();
  const SoilCalibration& calibration() const { return cal_; }
  void setCalibration(const SoilCalibration& c) { cal_ = c; }
  float toPercent(int mv) const;

 private:
  SoilCalibration cal_{};
  int lastMv_ = 0;
};
