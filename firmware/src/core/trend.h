// Moisture trend over the last 30 minutes (least-squares slope, %/h).
// The Random Forest was trained with exactly this calculation
// (rf/train_rf.py, lsq_slope_per_h), so keep the two in step.
#pragma once

#include <stdint.h>

static const uint32_t SLOPE_WINDOW_S = 30 * 60;
static const uint32_t SLOPE_MIN_SPAN_S = 10 * 60;

class Trend {
 public:
  static const int CAP = 40;  // 31 readings at one per minute, plus slack

  void add(uint64_t tS, double moisture);
  double slopePerHour() const;
  void clear() { n_ = 0; }
  int size() const { return n_; }

 private:
  uint64_t t_[CAP];
  double v_[CAP];
  int head_ = 0, n_ = 0;
};
