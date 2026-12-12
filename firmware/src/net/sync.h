// Keeps the Realtime Database and the controller in step, using the paths of
// report Table 7.1 that both apps already read and write:
//   reads   config, pump/command (then deletes it), device/seq (once)
//   writes  sensors/latest, sensors/history/{n}, pump/status, pump/runs/{n},
//           alerts/{n}, device/* (heartbeat, source "esp32", fault, seq, ...)
// Records are taken from the controller's rings only after Firebase accepted
// them, so nothing is lost while the network is down (the rings keep the
// newest 4 h of history, 16 alerts and 8 runs).
#pragma once

#include <stdint.h>

#include <functional>
#include <string>

#include "../core/controller.h"
#include "firebase_rest.h"

class Sync {
 public:
  // Ring sizes the apps use (flutter_app/lib/data/farm.dart).
  static const uint32_t HISTORY_RING = 400, ALERT_RING = 50, RUN_RING = 20;
  static const int MAX_RECORDS_PER_WRITE = 40;
  static const int64_t STALE_COMMAND_MS = 10 * 60 * 1000;  // ignore pump commands older than this

  Sync(FirebaseRest& fb, Controller& c) : fb_(fb), c_(c) {}

  // Wall clock: epoch milliseconds at uptime nowS (from NTP). Until it is set
  // nothing is written, because every record needs a real time.
  void setClock(int64_t epochMs, uint64_t nowS) {
    bootMs_ = epochMs - int64_t(nowS) * 1000;
    clockOk_ = true;
  }
  bool clockOk() const { return clockOk_; }
  int64_t epochMs(uint64_t upS) const { return bootMs_ + int64_t(upS) * 1000; }

  // Once after the first sign-in: continue the apps' record numbers.
  bool loadSeq(uint64_t nowS);
  bool seqLoaded() const { return seqLoaded_; }
  // Reads `config`; calls onChange when the field settings changed.
  bool pullConfig(uint64_t nowS, const std::function<void(const FieldConfig&)>& onChange);
  // Reads `pump/command`, deletes it, and applies it. True if a command was applied.
  bool pollCommand(uint64_t nowS);
  // Writes the current state and any waiting records in one request.
  bool publish(uint64_t nowS, int rssi, const std::string& firmware, const std::string& deviceExtraJson);

  const std::string& lastError() const { return fb_.lastError(); }
  uint32_t staleCommands() const { return staleCommands_; }

 private:
  FirebaseRest& fb_;
  Controller& c_;
  int64_t bootMs_ = 0;
  bool clockOk_ = false, seqLoaded_ = false;
  uint32_t staleCommands_ = 0;
};
