// Sensor fault rules, report Table 6.4:
//  - no valid reading for 3 cycles
//  - a reading outside 0 to 100 % is rejected (and counts as "no valid reading")
//  - moisture changes by less than 0.5 % for 30 min while the pump is ON
#pragma once

#include <stdint.h>

#include <string>

enum class FaultCode : uint8_t { None, NoData, Range, Stuck };

const char* faultCodeName(FaultCode c);  // "nodata", "range", "stuck" (as the apps use)

struct Fault {
  FaultCode code = FaultCode::None;
  std::string msg = "All readings normal";
  bool ok() const { return code == FaultCode::None; }
};

class FaultDetector {
 public:
  static const int MISSED_LIMIT = 3;
  static constexpr double FLAT_DELTA = 0.5;
  static const uint32_t FLAT_SECONDS = 30 * 60;

  // One call per sensor cycle. gotReading=false when the sensor gave nothing.
  Fault update(bool gotReading, double moisture, bool pumpOn, uint64_t tS);
  void reset();
  int missed() const { return missed_; }

 private:
  int missed_ = 0;
  bool hasFlat_ = false;
  double flatV_ = 0;
  uint64_t flatSince_ = 0;
};
