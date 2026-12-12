#include <stdio.h>
#include <string.h>

#include <vector>

#include "check.h"

int g_checks = 0, g_failures = 0;

static std::vector<std::pair<const char*, TestFn>>& tests() {
  static std::vector<std::pair<const char*, TestFn>> t;
  return t;
}

TestReg::TestReg(const char* name, TestFn fn) { tests().push_back({name, fn}); }

int main(int argc, char** argv) {
  int run = 0;
  for (auto& t : tests()) {
    if (argc > 1 && !strstr(t.first, argv[1])) continue;
    int before = g_failures;
    t.second();
    run++;
    printf("%s %s\n", g_failures == before ? "ok  " : "FAIL", t.first);
  }
  printf("\n%d tests, %d checks, %d failures\n", run, g_checks, g_failures);
  return g_failures ? 1 : 0;
}
