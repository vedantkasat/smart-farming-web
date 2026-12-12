#include "notifier.h"

#include <ctype.h>

#include "../core/json_lite.h"
#include "../core/util.h"
#include "messages.h"

// Cooldown slot: one per notice kind, and one per fault code so a "range"
// fault does not hide the "no reading" fault that follows it.
int Notifier::key(const NoticeEvent& n) const {
  if (n.kind == Notice::SensorFault && n.fault != FaultCode::None) return int(Notice::Count) + int(n.fault);
  return int(n.kind);
}

bool Notifier::offer(const NoticeEvent& n, uint64_t nowS, int32_t day) {
  if (!configured()) return false;
  const bool priority = n.kind == Notice::SensorFault || n.kind == Notice::MaxRun || n.kind == Notice::Test;
  // "Working again" only makes sense after we told them it was broken.
  if (n.kind == Notice::SensorOk && !faultTold_) return false;
  if (n.kind != Notice::Test && !o_.enabled[int(n.kind)]) return false;
  if (day != day_) {
    day_ = day;
    today_ = 0;
  }
  const int k = key(n);
  if (n.kind != Notice::Test && hasSent_[k] && nowS - lastSentS_[k] < o_.cooldownS) {
    skipped_++;
    return false;
  }
  if (today_ >= o_.dailyCap + (priority ? o_.priorityReserve : 0)) {
    skipped_++;
    return false;
  }
  hasSent_[k] = true;
  lastSentS_[k] = nowS;
  today_++;
  if (n.kind == Notice::SensorFault) faultTold_ = true;
  if (n.kind == Notice::SensorOk) faultTold_ = false;

  Job j;
  j.kind = n.kind;
  j.text = renderNotice(n, o_.lang, o_.farm);
  // The farm name is the notification's title: not twice.
  const std::string lead = o_.farm + ": ";
  if (j.text.compare(0, lead.size(), lead) == 0) j.text.erase(0, lead.size());
  j.dueS = nowS;
  jobs_.push(j);
  return true;
}

bool Notifier::service(uint64_t nowS) {
  if (jobs_.empty() || jobs_.front().dueS > nowS) return false;
  Job j = jobs_.front();
  jobs_.pop();
  const int r = send(j);
  if (r == 0) {
    sent_++;
  } else if (r > 0 && ++j.attempts < MAX_ATTEMPTS) {
    j.dueS = nowS + (uint64_t(RETRY_S) << (j.attempts - 1));
    jobs_.push(j);  // goes behind the others, so one stuck message does not block the rest
  } else {
    failed_++;
  }
  return true;
}

// Error texts are written to device/esp32/alertError, which every member can
// read: hide anything with 6 or more digits in a row.
static std::string masked(const std::string& s) {
  std::string out;
  size_t i = 0;
  while (i < s.size()) {
    size_t j = i;
    while (j < s.size() && isdigit((unsigned char)s[j])) j++;
    if (j - i >= 6) out += "######";
    else out.append(s, i, j - i);
    if (j < s.size()) out += s[j];
    i = j + 1;
  }
  return out;
}

static bool transient(int status) { return status <= 0 || status == 429 || status >= 500; }

int ntfyPriority(Notice k) {
  switch (k) {
    case Notice::SensorFault:
    case Notice::MaxRun: return 4;  // high: the pump was stopped for safety
    case Notice::DailySummary:
    case Notice::ManualOn:
    case Notice::ManualOff:
    case Notice::Boot: return 2;  // low: no sound on most phones
    default: return 3;
  }
}

const char* ntfyTag(Notice k) {
  switch (k) {
    case Notice::IrrigationStarted:
    case Notice::IrrigationStartedEarly:
    case Notice::ManualOn: return "droplet";
    case Notice::IrrigationDone:
    case Notice::ManualOff: return "white_check_mark";
    case Notice::SensorFault:
    case Notice::MaxRun: return "warning";
    case Notice::SensorOk: return "ok";
    case Notice::DailySummary: return "seedling";
    default: return "information_source";
  }
}

int Notifier::send(const Job& j) {
  // JSON publishing (POST to the server root): UTF-8 text such as Hindi and
  // Marathi is safe in a JSON body, unlike in HTTP headers.
  std::string url = o_.server;
  if (url.empty() || url.back() != '/') url += '/';
  const std::string body = jl::Obj()
                               .str("topic", o_.topic)
                               .str("title", o_.farm)
                               .str("message", j.text)
                               .integer("priority", ntfyPriority(j.kind))
                               .raw("tags", std::string("[\"") + ntfyTag(j.kind) + "\"]")
                               .done();
  Headers h = {{"Content-Type", "application/json"}};
  if (!o_.token.empty()) h.push_back({"Authorization", "Bearer " + o_.token});
  const HttpResponse r = http_.request("POST", url, h, body);
  if (r.status == 200) return 0;
  err_ = masked("ntfy: HTTP " + std::to_string(r.status) + " " + r.body.substr(0, 120) + r.error);
  return transient(r.status) ? 1 : -1;
}
