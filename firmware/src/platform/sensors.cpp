#include "sensors.h"

#include <Arduino.h>

#include <algorithm>

#include "../config.h"

#if CLIMATE_SENSOR == CLIMATE_DHT22
#include <DHT.h>
static DHT dht(PIN_DHT, DHT22);
#endif

void Sensors::begin(const SoilCalibration& cal) {
  cal_ = cal;
  analogReadResolution(12);
  analogSetPinAttenuation(PIN_SOIL_MOISTURE, ADC_11db);  // full 0 to ~3.1 V range
#if CLIMATE_SENSOR == CLIMATE_DHT22
  dht.begin();
#endif
}

int Sensors::measureSoilMv() {
  int v[SOIL_SAMPLES];
  for (int i = 0; i < SOIL_SAMPLES; i++) {
    v[i] = analogReadMilliVolts(PIN_SOIL_MOISTURE);  // uses the chip's factory ADC calibration
    delayMicroseconds(500);
  }
  std::sort(v, v + SOIL_SAMPLES);
  lastMv_ = v[SOIL_SAMPLES / 2];
  return lastMv_;
}

float Sensors::toPercent(int mv) const {
  const float span = cal_.mvWet - cal_.mvDry;
  if (span == 0) return -1;
  float pct = cal_.pctDry + (mv - cal_.mvDry) * (cal_.pctWet - cal_.pctDry) / span;
  // A little past the calibration points is sensor noise; far past is a fault
  // (the controller rejects anything outside 0 to 100 %).
  if (pct < 0 && pct > -3) pct = 0;
  if (pct > 100 && pct < 103) pct = 100;
  return pct;
}

Reading Sensors::read() {
  Reading r;
  const int mv = measureSoilMv();
  if (mv >= SOIL_MV_MIN_VALID && mv <= SOIL_MV_MAX_VALID) {
    r.moistureOk = true;
    r.moisture = toPercent(mv);
  }
#if CLIMATE_SENSOR == CLIMATE_DHT22
  const float t = dht.readTemperature(), h = dht.readHumidity();
  if (!isnan(t) && !isnan(h)) {
    r.climateOk = true;
    r.temp = t;
    r.hum = h;
  }
#endif
  return r;
}
