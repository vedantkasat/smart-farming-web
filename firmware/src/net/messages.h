// SMS and WhatsApp texts in English, Hindi and Marathi.
// Where the apps already show the same sentence, the wording is copied from
// i18n/strings.json (reviewed Hindi and Marathi): pump on/off, dry limit,
// maximum run time, the three sensor faults and "All readings normal". The
// other sentences are new and are marked NEW in messages.cpp for review.
#pragma once

#include <string>

#include "../core/controller.h"

// lang: "en", "hi" or "mr" (anything else: English).
std::string renderNotice(const NoticeEvent& n, const std::string& lang, const std::string& farm);
