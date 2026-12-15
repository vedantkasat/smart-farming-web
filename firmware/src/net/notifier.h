// Farmer alerts as phone notifications through ntfy, over the unit's Wi-Fi
// (no 4G module, no SMS, nothing to pay for).
//
// ntfy (https://ntfy.sh, source: github.com/binwiederhier/ntfy) is free and
// open source (Apache 2.0 / GPLv2). The unit posts each alert to a topic; the
// farmer's phone runs the free, open-source ntfy app (Android: F-Droid or
// Play Store; iPhone: App Store) subscribed to that topic. The public server
// ntfy.sh needs no account, or the team can run its own ntfy server.
//
// It never blocks the pump control: alerts go into a small queue and one
// request is sent per service() call. Limits keep a flapping sensor from
// sending a stream of alerts: one per kind every 20 min, and at most 12 a day
// plus 3 kept for faults, maximum run and tests.
#pragma once

#include <stdint.h>

#include <string>

#include "../core/controller.h"
#include "../core/ring.h"
#include "http.h"

struct NotifierOptions {
  std::string lang = "en";    // "en", "hi" or "mr"
  std::string farm = "Farm";  // notification title
  std::string server = "https://ntfy.sh";  // or your own ntfy server
  std::string topic;          // empty = alerts off
  std::string token;          // ntfy access token (tk_...), only for a protected topic
  bool enabled[int(Notice::Count)] = {};
  uint32_t cooldownS = 20 * 60;
  int dailyCap = 12, priorityReserve = 3;
};

// ntfy priority (1 = min ... 3 = default ... 5 = max) and tag (shown as an
// emoji in the app) for each kind of alert.
int ntfyPriority(Notice k);
const char* ntfyTag(Notice k);

class Notifier {
 public:
  static const int MAX_ATTEMPTS = 5;
  static const uint32_t RETRY_S = 60;  // doubles after each failure

  Notifier(HttpTransport& http, const NotifierOptions& o) : http_(http), o_(o) {}

  bool configured() const { return !o_.topic.empty() && !o_.server.empty(); }
  // Decides whether this notice is worth an alert and queues it.
  // day = a number that changes at local midnight (resets the daily cap).
  // Returns true if queued.
  bool offer(const NoticeEvent& n, uint64_t nowS, int32_t day);
  // Sends at most one waiting request. Call often; it returns at once when
  // nothing is due. Returns true if it made a request.
  bool service(uint64_t nowS);

  bool idle() const { return jobs_.empty(); }
  uint32_t sent() const { return sent_; }
  uint32_t failed() const { return failed_; }
  uint32_t skipped() const { return skipped_; }
  const std::string& lastError() const { return err_; }
  const NotifierOptions& options() const { return o_; }

 private:
  struct Job {
    Notice kind = Notice::Test;
    std::string text;
    int attempts = 0;
    uint64_t dueS = 0;
  };
  // 0 = sent, 1 = try again later, -1 = give up (wrong token, bad request)
  int send(const Job& j);
  int key(const NoticeEvent& n) const;

  HttpTransport& http_;
  NotifierOptions o_;
  Ring<Job, 12> jobs_;
  uint64_t lastSentS_[int(Notice::Count) + 4] = {};
  bool hasSent_[int(Notice::Count) + 4] = {};
  int32_t day_ = -1;
  int today_ = 0;
  bool faultTold_ = false;
  uint32_t sent_ = 0, failed_ = 0, skipped_ = 0;
  std::string err_;
};
