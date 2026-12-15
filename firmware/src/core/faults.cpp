#include "faults.h"

#include <math.h>

#include "util.h"

const char* faultCodeName(FaultCode c) {
  switch (c) {
    case FaultCode::NoData: return "nodata";
    case FaultCode::Range: return "range";
    case FaultCode::Stuck: return "stuck";
    default: return "";
  }
}

void FaultDetector::reset() {
  missed_ = 0;
  hasFlat_ = false;
  flatV_ = 0;
  flatSince_ = 0;
}

Fault FaultDetector::update(bool gotReading, double moisture, bool pumpOn, uint64_t tS) {
  const bool inRange = gotReading && isfinite(moisture) && moisture >= 0 && moisture <= 100;
  if (inRange) missed_ = 0;
  else missed_++;

  Fault f;
  if (missed_ >= MISSED_LIMIT) {
    f.code = FaultCode::NoData;
    f.msg = "No valid reading for 3 cycles";
  } else if (gotReading && !inRange) {
    f.code = FaultCode::Range;
    f.msg = "Reading out of range (" + fmtNum(moisture) + "%), rejected";
  } else if (pumpOn) {
    if (inRange) {
      if (!hasFlat_ || fabs(moisture - flatV_) >= FLAT_DELTA) {
        hasFlat_ = true;
        flatV_ = moisture;
        flatSince_ = tS;
      } else if (tS - flatSince_ >= FLAT_SECONDS) {
        f.code = FaultCode::Stuck;
        f.msg = "Moisture flat for 30 min with the pump ON: sensor or pump fault";
      }
    }
  } else {
    hasFlat_ = false;
    flatSince_ = 0;
  }
  return f;
}
