// Farmer alerts by SMS and WhatsApp over the unit's Wi-Fi (no 4G module).
//
// Services (README.md, "SMS and WhatsApp alerts", says which to pick):
//   Fast2SMS   Indian SMS to any number, paid per SMS (route "q", no DLT)
//   Twilio     SMS; a free trial account sends only to numbers verified on it
//   CallMeBot  WhatsApp, free for personal use; each phone activates itself
//
// It never blocks the pump control: notices go into a small queue and one
// request is sent per service() call. Limits keep a flapping sensor from
// sending a stream of messages: one message per kind every 20 min, and at
// most 12 a day plus 3 kept for faults, maximum run and tests.
#pragma once

#include <stdint.h>

#include <string>
#include <vector>

#include "../core/controller.h"
#include "../core/ring.h"
#include "http.h"

enum class SmsService : uint8_t { None, Fast2Sms, Twilio };

struct NotifierOptions {
  std::string lang = "en";    // "en", "hi" or "mr"
  std::string farm = "Farm";  // first word of every message
  SmsService sms = SmsService::None;
  std::vector<std::string> smsTo;  // +91XXXXXXXXXX, at most 3
  std::string fast2smsKey;
  std::string twilioSid, twilioToken, twilioFrom;
  // WhatsApp through CallMeBot: phone (+91...) and that phone's own API key.
  std::vector<std::pair<std::string, std::string>> whatsapp;
  bool enabled[int(Notice::Count)] = {};
  uint32_t cooldownS = 20 * 60;
  int dailyCap = 12, priorityReserve = 3;
  // Service addresses (changed only by the tests).
  std::string fast2smsUrl = "https://www.fast2sms.com/dev/bulkV2";
  std::string twilioBase = "https://api.twilio.com";
  std::string callmebotUrl = "https://api.callmebot.com/whatsapp.php";
};

class Notifier {
 public:
  static const int MAX_ATTEMPTS = 5;
  static const uint32_t RETRY_S = 60;  // doubles after each failure

  Notifier(HttpTransport& http, const NotifierOptions& o) : http_(http), o_(o) {}

  bool configured() const { return o_.sms != SmsService::None || !o_.whatsapp.empty(); }
  // Decides whether this notice is worth a message and queues it.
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
  enum class Channel : uint8_t { Fast2Sms, Twilio, CallMeBot };
  struct Job {
    Channel ch = Channel::Fast2Sms;
    int to = 0;  // index into smsTo / whatsapp
    std::string text;
    int attempts = 0;
    uint64_t dueS = 0;
  };
  // 0 = sent, 1 = try again later, -1 = give up (bad key, no balance, bad number)
  int send(const Job& j);
  void queue(Channel ch, int to, const std::string& text, uint64_t nowS);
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
