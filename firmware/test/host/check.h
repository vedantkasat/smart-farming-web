// Minimal test helpers for the PC tests (no test library needed).
#pragma once

#include <math.h>
#include <stdio.h>

#include <string>

extern int g_checks, g_failures;

#define CHECK(cond)                                                    \
  do {                                                                 \
    g_checks++;                                                        \
    if (!(cond)) {                                                     \
      g_failures++;                                                    \
      printf("  FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond);         \
    }                                                                  \
  } while (0)

#define CHECK_EQ(a, b)                                                                              \
  do {                                                                                              \
    g_checks++;                                                                                     \
    auto _a = (a);                                                                                  \
    auto _b = (b);                                                                                  \
    if (!(_a == _b)) {                                                                              \
      g_failures++;                                                                                 \
      printf("  FAIL %s:%d: %s == %s\n    got: %s\n   want: %s\n", __FILE__, __LINE__, #a, #b,      \
             toStr(_a).c_str(), toStr(_b).c_str());                                                 \
    }                                                                                               \
  } while (0)

#define CHECK_NEAR(a, b, tol)                                                                          \
  do {                                                                                                 \
    g_checks++;                                                                                        \
    double _a = (a), _b = (b);                                                                         \
    if (!(fabs(_a - _b) <= (tol))) {                                                                   \
      g_failures++;                                                                                    \
      printf("  FAIL %s:%d: %s ~= %s (got %.6f, want %.6f)\n", __FILE__, __LINE__, #a, #b, _a, _b); \
    }                                                                                                  \
  } while (0)

inline std::string toStr(const std::string& s) { return "\"" + s + "\""; }
inline std::string toStr(const char* s) { return toStr(std::string(s)); }
inline std::string toStr(bool b) { return b ? "true" : "false"; }
template <typename T>
std::string toStr(const T& v) {
  return std::to_string(v);
}

typedef void (*TestFn)();
struct TestReg {
  TestReg(const char* name, TestFn fn);
};
#define TEST(name)                         \
  static void name();                      \
  static TestReg reg_##name(#name, name); \
  static void name()
