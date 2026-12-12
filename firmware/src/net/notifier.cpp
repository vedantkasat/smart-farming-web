#include "notifier.h"

#include <ctype.h>

#include <map>

#include "../core/json_lite.h"
#include "../core/util.h"
#include "messages.h"

// Cooldown slot: one per notice kind, and one per fault code so a "range"
// fault does not hide the "no reading" fault that follows it.
int Notifier::key(const NoticeEvent& n) const {
  if (n.kind == Notice::SensorFault && n.fault != FaultCode::None) return int(Notice::Count) + int(n.fault);
  return int(n.kind);
}

void Notifier::queue(Channel ch, int to, const std::string& text, uint64_t nowS) {
  Job j;
  j.ch = ch;
  j.to = to;
  j.text = text;
  j.dueS = nowS;
  jobs_.push(j);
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

  const std::string text = renderNotice(n, o_.lang, o_.farm);
  if (o_.sms == SmsService::Fast2Sms && !o_.smsTo.empty()) queue(Channel::Fast2Sms, 0, text, nowS);  // one request for all
  if (o_.sms == SmsService::Twilio) {
    for (size_t i = 0; i < o_.smsTo.size(); i++) queue(Channel::Twilio, int(i), text, nowS);
  }
  for (size_t i = 0; i < o_.whatsapp.size(); i++) queue(Channel::CallMeBot, int(i), text, nowS);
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

// Indian 10-digit number for Fast2SMS: "+91 98765 43210" -> "9876543210".
static std::string tenDigits(const std::string& phone) {
  std::string d;
  for (char c : phone)
    if (isdigit((unsigned char)c)) d += c;
  if (d.size() == 12 && d.compare(0, 2, "91") == 0) d = d.substr(2);
  return d;
}

// Error texts are shown in the app (device/esp32/smsError): hide phone
// numbers and anything else with 6 or more digits in a row.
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

int Notifier::send(const Job& j) {
  HttpResponse r;
  if (j.ch == Channel::Fast2Sms) {
    std::string nums;
    for (const std::string& p : o_.smsTo) nums += (nums.empty() ? "" : ",") + tenDigits(p);
    const std::string body = jl::Obj().str("route", "q").str("message", j.text).str("numbers", nums).done();
    r = http_.request("POST", o_.fast2smsUrl, {{"authorization", o_.fast2smsKey}, {"Content-Type", "application/json"}},
                      body);
    std::map<std::string, jl::Value> m;
    if (r.status == 200 && jl::parseObject(r.body, m) && jl::has(m, "return", jl::Value::Bool) && m["return"].b) return 0;
    err_ = "Fast2SMS: HTTP " + std::to_string(r.status) + " " + r.body.substr(0, 120) + r.error;
  } else if (j.ch == Channel::Twilio) {
    const std::string url = o_.twilioBase + "/2010-04-01/Accounts/" + urlEncode(o_.twilioSid) + "/Messages.json";
    const std::string body =
        "To=" + urlEncode(o_.smsTo[j.to]) + "&From=" + urlEncode(o_.twilioFrom) + "&Body=" + urlEncode(j.text);
    r = http_.request("POST", url,
                      {{"Authorization", "Basic " + base64(o_.twilioSid + ":" + o_.twilioToken)},
                       {"Content-Type", "application/x-www-form-urlencoded"}},
                      body);
    if (r.status == 201 || r.status == 200) return 0;
    err_ = "Twilio: HTTP " + std::to_string(r.status) + " " + r.body.substr(0, 120) + r.error;
  } else {
    const auto& w = o_.whatsapp[j.to];
    const std::string url = o_.callmebotUrl + "?phone=" + urlEncode(w.first) + "&text=" + urlEncode(j.text) +
                            "&apikey=" + urlEncode(w.second);
    r = http_.request("GET", url, {}, "");
    // CallMeBot answers with a short HTML/text page; it does not document the
    // wording, so treat 200 without an error word as sent.
    std::string low = r.body;
    for (char& c : low) c = char(tolower((unsigned char)c));
    if (r.status == 200 && low.find("error") == std::string::npos && low.find("invalid") == std::string::npos) return 0;
    err_ = "CallMeBot: HTTP " + std::to_string(r.status) + " " + r.body.substr(0, 120) + r.error;
  }
  err_ = masked(err_);
  return transient(r.status) ? 1 : -1;
}
