// Fixed-size FIFO. When full, a push drops the oldest item (and counts it),
// so memory stays bounded however long the unit is offline.
#pragma once

#include <stdint.h>

template <typename T, int N>
class Ring {
 public:
  void push(const T& v) {
    if (n_ == N) {
      head_ = (head_ + 1) % N;
      n_--;
      dropped_++;
    }
    buf_[(head_ + n_) % N] = v;
    n_++;
  }
  bool empty() const { return n_ == 0; }
  int size() const { return n_; }
  const T& at(int i) const { return buf_[(head_ + i) % N]; }  // 0 = oldest
  T& at(int i) { return buf_[(head_ + i) % N]; }
  const T& front() const { return buf_[head_]; }
  void pop() {
    if (n_) {
      head_ = (head_ + 1) % N;
      n_--;
    }
  }
  void clear() { head_ = n_ = 0; }
  uint32_t dropped() const { return dropped_; }

 private:
  T buf_[N];
  int head_ = 0, n_ = 0;
  uint32_t dropped_ = 0;
};
