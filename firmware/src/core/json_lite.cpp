#include "json_lite.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>

namespace jl {
namespace {

struct Parser {
  const std::string& s;
  size_t i = 0;
  explicit Parser(const std::string& text) : s(text) {}

  void ws() {
    while (i < s.size() && (s[i] == ' ' || s[i] == '\n' || s[i] == '\r' || s[i] == '\t')) i++;
  }
  bool eat(char c) {
    ws();
    if (i < s.size() && s[i] == c) {
      i++;
      return true;
    }
    return false;
  }

  static void putUtf8(std::string& out, uint32_t cp) {
    if (cp < 0x80) {
      out += char(cp);
    } else if (cp < 0x800) {
      out += char(0xC0 | (cp >> 6));
      out += char(0x80 | (cp & 0x3F));
    } else if (cp < 0x10000) {
      out += char(0xE0 | (cp >> 12));
      out += char(0x80 | ((cp >> 6) & 0x3F));
      out += char(0x80 | (cp & 0x3F));
    } else {
      out += char(0xF0 | (cp >> 18));
      out += char(0x80 | ((cp >> 12) & 0x3F));
      out += char(0x80 | ((cp >> 6) & 0x3F));
      out += char(0x80 | (cp & 0x3F));
    }
  }

  bool hex4(uint32_t& v) {
    if (i + 4 > s.size()) return false;
    v = 0;
    for (int k = 0; k < 4; k++) {
      char c = s[i++];
      v <<= 4;
      if (c >= '0' && c <= '9') v |= uint32_t(c - '0');
      else if (c >= 'a' && c <= 'f') v |= uint32_t(c - 'a' + 10);
      else if (c >= 'A' && c <= 'F') v |= uint32_t(c - 'A' + 10);
      else return false;
    }
    return true;
  }

  bool str(std::string& out) {
    ws();
    if (i >= s.size() || s[i] != '"') return false;
    i++;
    out.clear();
    while (i < s.size()) {
      char c = s[i++];
      if (c == '"') return true;
      if ((unsigned char)c < 0x20) return false;
      if (c != '\\') {
        out += c;
        continue;
      }
      if (i >= s.size()) return false;
      char e = s[i++];
      switch (e) {
        case '"': out += '"'; break;
        case '\\': out += '\\'; break;
        case '/': out += '/'; break;
        case 'b': out += '\b'; break;
        case 'f': out += '\f'; break;
        case 'n': out += '\n'; break;
        case 'r': out += '\r'; break;
        case 't': out += '\t'; break;
        case 'u': {
          uint32_t cp;
          if (!hex4(cp)) return false;
          if (cp >= 0xD800 && cp <= 0xDBFF) {  // surrogate pair
            uint32_t lo;
            if (i + 6 > s.size() || s[i] != '\\' || s[i + 1] != 'u') return false;
            i += 2;
            if (!hex4(lo) || lo < 0xDC00 || lo > 0xDFFF) return false;
            cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
          }
          putUtf8(out, cp);
          break;
        }
        default: return false;
      }
    }
    return false;
  }

  // Skips any value, keeping its raw text; used for nested objects/arrays.
  bool skip(int depth = 0) {
    if (depth > 32) return false;
    ws();
    if (i >= s.size()) return false;
    char c = s[i];
    if (c == '"') {
      std::string tmp;
      return str(tmp);
    }
    if (c == '{' || c == '[') {
      char close = c == '{' ? '}' : ']';
      i++;
      if (eat(close)) return true;
      while (true) {
        if (c == '{') {
          std::string k;
          if (!str(k) || !eat(':')) return false;
        }
        if (!skip(depth + 1)) return false;
        if (eat(',')) continue;
        return eat(close);
      }
    }
    size_t start = i;
    while (i < s.size() && s[i] != ',' && s[i] != '}' && s[i] != ']' && s[i] != ' ' && s[i] != '\n' &&
           s[i] != '\r' && s[i] != '\t')
      i++;
    return i > start;
  }

  bool value(Value& v) {
    ws();
    if (i >= s.size()) return false;
    char c = s[i];
    if (c == '"') {
      v.type = Value::String;
      return str(v.str);
    }
    if (c == '{' || c == '[') {
      size_t start = i;
      if (!skip()) return false;
      v.type = c == '{' ? Value::Object : Value::Array;
      v.str = s.substr(start, i - start);
      return true;
    }
    if (s.compare(i, 4, "true") == 0) {
      i += 4;
      v.type = Value::Bool;
      v.b = true;
      return true;
    }
    if (s.compare(i, 5, "false") == 0) {
      i += 5;
      v.type = Value::Bool;
      v.b = false;
      return true;
    }
    if (s.compare(i, 4, "null") == 0) {
      i += 4;
      v.type = Value::Null;
      return true;
    }
    const char* begin = s.c_str() + i;
    char* end = nullptr;
    double d = strtod(begin, &end);
    if (end == begin) return false;
    i += size_t(end - begin);
    v.type = Value::Number;
    v.num = d;
    return true;
  }
};

}  // namespace

bool parseObject(const std::string& json, std::map<std::string, Value>& out) {
  out.clear();
  Parser p(json);
  if (!p.eat('{')) return false;
  if (!p.eat('}')) {
    while (true) {
      std::string k;
      Value v;
      if (!p.str(k) || !p.eat(':') || !p.value(v)) return false;
      out[k] = v;
      if (p.eat(',')) continue;
      if (!p.eat('}')) return false;
      break;
    }
  }
  p.ws();
  return p.i == json.size();
}

std::string escape(const std::string& s) {
  std::string out;
  out.reserve(s.size() + 8);
  for (unsigned char c : s) {
    switch (c) {
      case '"': out += "\\\""; break;
      case '\\': out += "\\\\"; break;
      case '\n': out += "\\n"; break;
      case '\r': out += "\\r"; break;
      case '\t': out += "\\t"; break;
      default:
        if (c < 0x20) {
          char buf[8];
          snprintf(buf, sizeof buf, "\\u%04x", c);
          out += buf;
        } else {
          out += char(c);
        }
    }
  }
  return out;
}

std::string number(double v) {
  if (!isfinite(v)) return "null";
  char buf[32];
  if (v == floor(v) && fabs(v) < 9.0e15) {
    snprintf(buf, sizeof buf, "%lld", (long long)v);
    return buf;
  }
  for (int prec = 1; prec <= 17; prec++) {
    snprintf(buf, sizeof buf, "%.*g", prec, v);
    if (strtod(buf, nullptr) == v) break;
  }
  return buf;
}

void Obj::key(const char* k) {
  if (!first_) s_ += ',';
  first_ = false;
  s_ += '"';
  s_ += escape(k);
  s_ += "\":";
}
Obj& Obj::num(const char* k, double v) {
  key(k);
  s_ += number(v);
  return *this;
}
Obj& Obj::integer(const char* k, int64_t v) {
  key(k);
  char buf[24];
  snprintf(buf, sizeof buf, "%lld", (long long)v);
  s_ += buf;
  return *this;
}
Obj& Obj::str(const char* k, const std::string& v) {
  key(k);
  s_ += '"';
  s_ += escape(v);
  s_ += '"';
  return *this;
}
Obj& Obj::boolean(const char* k, bool v) {
  key(k);
  s_ += v ? "true" : "false";
  return *this;
}
Obj& Obj::null(const char* k) {
  key(k);
  s_ += "null";
  return *this;
}
Obj& Obj::raw(const char* k, const std::string& json) {
  key(k);
  s_ += json;
  return *this;
}

double getNum(const std::map<std::string, Value>& m, const char* key, double fallback) {
  auto it = m.find(key);
  return it != m.end() && it->second.type == Value::Number ? it->second.num : fallback;
}
std::string getStr(const std::map<std::string, Value>& m, const char* key, const std::string& fallback) {
  auto it = m.find(key);
  return it != m.end() && it->second.type == Value::String ? it->second.str : fallback;
}
bool has(const std::map<std::string, Value>& m, const char* key, Value::Type t) {
  auto it = m.find(key);
  return it != m.end() && it->second.type == t;
}

}  // namespace jl
