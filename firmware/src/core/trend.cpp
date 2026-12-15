#include "trend.h"

void Trend::add(uint64_t tS, double moisture) {
  if (n_ == CAP) {  // full: forget the oldest reading
    head_ = (head_ + 1) % CAP;
    n_--;
  }
  int idx = (head_ + n_) % CAP;
  t_[idx] = tS;
  v_[idx] = moisture;
  n_++;
  // Drop readings older than the window.
  while (n_ > 0 && t_[head_] + SLOPE_WINDOW_S < tS) {
    head_ = (head_ + 1) % CAP;
    n_--;
  }
}

double Trend::slopePerHour() const {
  if (n_ < 2) return 0;
  const uint64_t tLast = t_[(head_ + n_ - 1) % CAP];
  const uint64_t tFirst = t_[head_];
  if (tLast - tFirst < SLOPE_MIN_SPAN_S) return 0;
  double mx = 0, my = 0;
  for (int k = 0; k < n_; k++) {
    int i = (head_ + k) % CAP;
    mx += -double(tLast - t_[i]) / 3600.0;
    my += v_[i];
  }
  mx /= n_;
  my /= n_;
  double sxx = 0, sxy = 0;
  for (int k = 0; k < n_; k++) {
    int i = (head_ + k) % CAP;
    double x = -double(tLast - t_[i]) / 3600.0 - mx;
    sxx += x * x;
    sxy += x * (v_[i] - my);
  }
  return sxx > 0 ? sxy / sxx : 0;
}
