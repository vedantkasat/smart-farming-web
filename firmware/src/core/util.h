#pragma once

#include <stdint.h>

#include <initializer_list>

#include <string>

// Number text the way the apps print it: "25" for whole numbers, else one
// decimal ("18.9"). Matches fmtNum() in the Flutter and web apps, so alert
// texts are identical and the apps can translate them.
std::string fmtNum(double v);
// Always one decimal ("25.0"), like Dart's toStringAsFixed(1).
std::string fixed1(double v);

std::string urlEncode(const std::string& s);
std::string base64(const std::string& s);

// Replaces {name} placeholders: fill("Moisture {m}%", {{"m","18.9"}}).
struct Kv {
  const char* k;
  std::string v;
};
std::string fill(const char* tmpl, std::initializer_list<Kv> vars);
