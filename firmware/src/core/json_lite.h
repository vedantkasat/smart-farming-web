// Small JSON helpers for the field unit: a writer for Firebase updates and a
// reader for the flat objects the firmware receives (config, pump command,
// sign-in replies, alert service replies). Portable C++ (no Arduino), so the same
// code runs in the host tests.
#pragma once

#include <map>
#include <stdint.h>
#include <string>

namespace jl {

struct Value {
  enum Type : uint8_t { Null, Bool, Number, String, Object, Array } type = Null;
  bool b = false;
  double num = 0;
  std::string str;  // String: decoded text. Object/Array: the raw JSON text.
};

// Parses a JSON object and returns its top-level members. Nested objects and
// arrays are kept as raw text (parse them again if needed). Returns false if
// the text is not one complete JSON object (for example "null").
bool parseObject(const std::string& json, std::map<std::string, Value>& out);

// Escapes a string for a JSON string literal (without the quotes).
std::string escape(const std::string& s);

// Shortest decimal text that reads back as the same double ("18.9", "25").
std::string number(double v);

// Builds a JSON object member by member.
class Obj {
 public:
  Obj& num(const char* key, double v);
  Obj& integer(const char* key, int64_t v);
  Obj& str(const char* key, const std::string& v);
  Obj& boolean(const char* key, bool v);
  Obj& null(const char* key);
  Obj& raw(const char* key, const std::string& json);
  std::string done() const { return s_ + "}"; }

 private:
  void key(const char* k);
  std::string s_ = "{";
  bool first_ = true;
};

// Helpers for reading values out of a parsed object.
double getNum(const std::map<std::string, Value>& m, const char* key, double fallback);
std::string getStr(const std::map<std::string, Value>& m, const char* key, const std::string& fallback = "");
bool has(const std::map<std::string, Value>& m, const char* key, Value::Type t);

}  // namespace jl
