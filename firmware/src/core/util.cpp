#include "util.h"

#include <math.h>
#include <stdio.h>
#include <string.h>

std::string fmtNum(double v) {
  char buf[32];
  double r = round(v * 10.0) / 10.0;
  if (r == floor(r)) snprintf(buf, sizeof buf, "%.0f", r);
  else snprintf(buf, sizeof buf, "%.1f", r);
  if (strcmp(buf, "-0") == 0) return "0";
  return buf;
}

std::string fixed1(double v) {
  char buf[32];
  snprintf(buf, sizeof buf, "%.1f", round(v * 10.0) / 10.0);
  return buf;
}

std::string urlEncode(const std::string& s) {
  static const char* hex = "0123456789ABCDEF";
  std::string out;
  out.reserve(s.size() * 3);
  for (unsigned char c : s) {
    if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-' || c == '_' ||
        c == '.' || c == '~') {
      out += char(c);
    } else {
      out += '%';
      out += hex[c >> 4];
      out += hex[c & 15];
    }
  }
  return out;
}

std::string base64(const std::string& s) {
  static const char* t = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  std::string out;
  size_t i = 0;
  while (i + 2 < s.size()) {
    uint32_t n = (uint8_t(s[i]) << 16) | (uint8_t(s[i + 1]) << 8) | uint8_t(s[i + 2]);
    out += t[n >> 18];
    out += t[(n >> 12) & 63];
    out += t[(n >> 6) & 63];
    out += t[n & 63];
    i += 3;
  }
  if (i + 1 == s.size()) {
    uint32_t n = uint8_t(s[i]) << 16;
    out += t[n >> 18];
    out += t[(n >> 12) & 63];
    out += "==";
  } else if (i + 2 == s.size()) {
    uint32_t n = (uint8_t(s[i]) << 16) | (uint8_t(s[i + 1]) << 8);
    out += t[n >> 18];
    out += t[(n >> 12) & 63];
    out += t[(n >> 6) & 63];
    out += '=';
  }
  return out;
}

std::string fill(const char* tmpl, std::initializer_list<Kv> vars) {
  std::string out;
  for (const char* p = tmpl; *p;) {
    if (*p == '{') {
      const char* end = strchr(p, '}');
      if (end) {
        std::string name(p + 1, end - p - 1);
        bool found = false;
        for (const Kv& kv : vars) {
          if (name == kv.k) {
            out += kv.v;
            found = true;
            break;
          }
        }
        if (found) {
          p = end + 1;
          continue;
        }
      }
    }
    out += *p++;
  }
  return out;
}
