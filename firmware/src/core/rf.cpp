#include "rf.h"

float rfProbability(const float x[RF_N_FEATURES]) {
  float sum = 0;
  for (int t = 0; t < RF_N_TREES; t++) {
    uint16_t i = RF_ROOTS[t];
    while (RF_NODES[i].feature >= 0) {
      const RfNode& n = RF_NODES[i];
      i = x[n.feature] <= n.threshold ? n.left : n.right;
    }
    sum += RF_NODES[i].prob;
  }
  return sum / float(RF_N_TREES);
}

float rfProbability(const RfInput& in) {
  // Order must match FEATURES in rf/train_rf.py.
  const float x[RF_N_FEATURES] = {in.moisture, in.slopePerH, in.temperature, in.humidity, in.fc,
                                  in.wp,       in.p,         in.dryLimit,    in.moisture - in.dryLimit};
  return rfProbability(x);
}
