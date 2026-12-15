#include "messages.h"

#include "../core/util.h"

namespace {

struct Tr {
  const char *en, *hi, *mr;
};

const char* pick(const Tr& t, const std::string& lang) {
  if (lang == "hi") return t.hi;
  if (lang == "mr") return t.mr;
  return t.en;
}

// {farm} name, {m} moisture %, {d} dry limit %, {min} minutes, {n} count,
// {fault} fault text, {status} fault text or "All readings normal".
const Tr kStarted = {
    // alPumpOn + modeAuto + msgDry
    "{farm}: Pump ON (Auto). Moisture {m}% reached the dry limit of {d}%.",
    "{farm}: पंप चालू हुआ (ऑटो)। नमी {m}% हो गई, सूखे की सीमा {d}% है।",
    "{farm}: पंप सुरू झाला (ऑटो). ओलावा {m}% झाला, कोरडेपणाची मर्यादा {d}% आहे."};
const Tr kStartedEarly = {
    // NEW
    "{farm}: Pump ON (Auto). The soil is drying fast: moisture {m}%, dry limit {d}%.",
    "{farm}: पंप चालू हुआ (ऑटो)। मिट्टी तेज़ी से सूख रही है: नमी {m}%, सूखे की सीमा {d}%।",
    "{farm}: पंप सुरू झाला (ऑटो). माती वेगाने कोरडी होत आहे: ओलावा {m}%, कोरडेपणाची मर्यादा {d}%."};
const Tr kDone = {
    // alPumpOff + whyFc, NEW sentence order
    "{farm}: Pump OFF after {min} min, field capacity reached. Moisture {m}%.",
    "{farm}: {min} मिनट बाद पंप बंद हुआ, पूरी नमी हो गई। नमी {m}%।",
    "{farm}: {min} मिनिटांनंतर पंप बंद झाला, पूर्ण ओलावा झाला. ओलावा {m}%."};
const Tr kManualOn = {
    // alPumpOn + modeManual + msgPumpOff
    "{farm}: Pump ON (Manual). Moisture {m}%.",
    "{farm}: पंप चालू हुआ (मैनुअल)। नमी {m}%।",
    "{farm}: पंप सुरू झाला (मॅन्युअल). ओलावा {m}%."};
const Tr kManualOff = {
    // NEW
    "{farm}: Pump OFF after {min} min. Moisture {m}%.",
    "{farm}: {min} मिनट बाद पंप बंद हुआ। नमी {m}%।",
    "{farm}: {min} मिनिटांनंतर पंप बंद झाला. ओलावा {m}%."};
const Tr kFault = {
    // alFault + the fault text; "Check the sensor and its wire" is NEW
    "{farm}: Sensor fault. {fault}.{stop} Please check the sensor and its wire.",
    "{farm}: सेंसर में खराबी। {fault}।{stop} कृपया सेंसर और उसका तार जांचें।",
    "{farm}: सेन्सरमध्ये बिघाड. {fault}.{stop} कृपया सेन्सर आणि त्याची वायर तपासा."};
const Tr kFaultStop = {  // NEW
    " Pump stopped.", " पंप बंद कर दिया गया।", " पंप बंद केला."};
const Tr kOk = {
    // NEW
    "{farm}: The sensor is working again. Moisture {m}%.",
    "{farm}: सेंसर फिर से काम कर रहा है। नमी {m}%।",
    "{farm}: सेन्सर पुन्हा काम करत आहे. ओलावा {m}%."};
const Tr kMaxRun = {
    // alMaxRun + msgMaxRun; "Check the pump and pipes" is NEW
    "{farm}: Maximum run time. Pump stopped after {min} min. Please check the pump and pipes.",
    "{farm}: चलने का अधिकतम समय पूरा। {min} मिनट बाद पंप रोक दिया गया। कृपया पंप और पाइप जांचें।",
    "{farm}: चालण्याची कमाल वेळ पूर्ण. {min} मिनिटांनंतर पंप थांबवला. कृपया पंप आणि पाइप तपासा."};
const Tr kBoot = {
    // NEW
    "{farm}: The field unit has started. Moisture {m}%.",
    "{farm}: फील्ड यूनिट चालू हो गई। नमी {m}%।",
    "{farm}: फील्ड युनिट सुरू झाले. ओलावा {m}%."};
const Tr kDaily = {
    // NEW
    "{farm} today: moisture {m}%, the pump ran {n} times for {min} min. {status}",
    "{farm} आज: नमी {m}%, पंप {n} बार में कुल {min} मिनट चला। {status}",
    "{farm} आज: ओलावा {m}%, पंप {n} वेळा मिळून {min} मिनिटे चालला. {status}"};
const Tr kTest = {
    // NEW
    "{farm}: Test message from your Smart Farming field unit. Alerts are working.",
    "{farm}: आपकी स्मार्ट खेती फील्ड यूनिट से परीक्षण संदेश। अलर्ट काम कर रहे हैं।",
    "{farm}: तुमच्या स्मार्ट शेती फील्ड युनिटकडून चाचणी संदेश. अलर्ट काम करत आहेत."};

// Fault texts as in i18n/strings.json (without the full stop: the template adds it).
const Tr kNoData = {"No valid reading for 3 cycles", "लगातार 3 बार कोई सही रीडिंग नहीं मिली",
                    "सलग 3 वेळा योग्य नोंद मिळाली नाही"};
const Tr kStuck = {"Moisture flat for 30 min with the pump ON: sensor or pump fault",
                   "पंप चालू होने पर भी 30 मिनट से नमी नहीं बदली: सेंसर या पंप में खराबी",
                   "पंप चालू असूनही 30 मिनिटे ओलावा बदलला नाही: सेन्सर किंवा पंपात बिघाड"};
const Tr kRange = {"Reading out of range ({v}%), rejected", "रीडिंग सीमा से बाहर ({v}%), इसे नहीं माना गया",
                   "नोंद मर्यादेबाहेर ({v}%), ती नाकारली"};
const Tr kNone = {"All readings normal.", "सभी रीडिंग सामान्य हैं।", "सर्व नोंदी सामान्य आहेत."};
const Tr kFaultNow = {  // NEW: daily summary while a fault is active
    "Sensor fault: {fault}.", "सेंसर में खराबी: {fault}।", "सेन्सरमध्ये बिघाड: {fault}."};

std::string faultText(const NoticeEvent& n, const std::string& lang) {
  switch (n.fault) {
    case FaultCode::NoData: return pick(kNoData, lang);
    case FaultCode::Stuck: return pick(kStuck, lang);
    case FaultCode::Range: return fill(pick(kRange, lang), {{"v", fmtNum(n.value)}});
    default: return n.faultMsg;
  }
}

}  // namespace

std::string renderNotice(const NoticeEvent& n, const std::string& lang, const std::string& farm) {
  const std::string m = n.hasMoisture ? fmtNum(n.moisture) : "--";
  const std::string d = fmtNum(n.limit), min = std::to_string(n.minutes), cnt = std::to_string(n.count);
  switch (n.kind) {
    case Notice::IrrigationStarted: return fill(pick(kStarted, lang), {{"farm", farm}, {"m", m}, {"d", d}});
    case Notice::IrrigationStartedEarly:
      return fill(pick(kStartedEarly, lang), {{"farm", farm}, {"m", m}, {"d", d}});
    case Notice::IrrigationDone: return fill(pick(kDone, lang), {{"farm", farm}, {"m", m}, {"min", min}});
    case Notice::ManualOn: return fill(pick(kManualOn, lang), {{"farm", farm}, {"m", m}});
    case Notice::ManualOff: return fill(pick(kManualOff, lang), {{"farm", farm}, {"m", m}, {"min", min}});
    case Notice::SensorFault:
      return fill(pick(kFault, lang), {{"farm", farm},
                                       {"fault", faultText(n, lang)},
                                       {"stop", n.count ? std::string(pick(kFaultStop, lang)) : std::string()}});
    case Notice::SensorOk: return fill(pick(kOk, lang), {{"farm", farm}, {"m", m}});
    case Notice::MaxRun: return fill(pick(kMaxRun, lang), {{"farm", farm}, {"min", min}});
    case Notice::Boot: return fill(pick(kBoot, lang), {{"farm", farm}, {"m", m}});
    case Notice::DailySummary: {
      const std::string status = n.fault == FaultCode::None
                                     ? std::string(pick(kNone, lang))
                                     : fill(pick(kFaultNow, lang), {{"fault", faultText(n, lang)}});
      return fill(pick(kDaily, lang), {{"farm", farm}, {"m", m}, {"n", cnt}, {"min", min}, {"status", status}});
    }
    case Notice::Test:
    default: return fill(pick(kTest, lang), {{"farm", farm}});
  }
}
