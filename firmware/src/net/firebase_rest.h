// Firebase over plain REST: Email/Password sign-in for the unit's own
// device account, token refresh, and Realtime Database reads and writes.
// No Firebase library: fewer dependencies, less RAM, and the same code runs
// against the local emulators in the PC tests.
//
// Requests made:
//  sign in   POST {authHost}/v1/accounts:signInWithPassword?key=API_KEY
//  refresh   POST {tokenHost}/v1/token?key=API_KEY   (grant_type=refresh_token)
//  database  {dbUrl}/{base}/{path}.json?auth=ID_TOKEN
#pragma once

#include <stdint.h>

#include <string>

#include "http.h"

struct FirebaseOptions {
  std::string apiKey, dbUrl, email, password;
  std::string basePath;  // "" = the apps' layout at the database root
  std::string authHost = "https://identitytoolkit.googleapis.com";
  std::string tokenHost = "https://securetoken.googleapis.com";
  std::string ns;  // emulator only: the database name (?ns=)
};

class FirebaseRest {
 public:
  FirebaseRest(HttpTransport& http, const FirebaseOptions& o) : http_(http), o_(o) {}

  // Signs in or refreshes when needed. Cheap to call every loop: it only
  // makes a request when the token is missing or within 5 min of expiry,
  // and after a failure it waits (30 s doubling up to 10 min).
  bool ensureToken(uint64_t nowS);
  bool hasToken() const { return !idToken_.empty(); }
  const std::string& uid() const { return uid_; }
  const std::string& lastError() const { return err_; }
  void invalidate() { expiresS_ = 0; }

  // Database calls; return the HTTP status (<= 0 = no answer). Writes ask
  // for no reply body (print=silent, status 204) to save time and RAM.
  int get(const std::string& path, std::string* body, std::string* etag = nullptr, uint64_t nowS = 0);
  int patch(const std::string& path, const std::string& json, uint64_t nowS = 0);
  int put(const std::string& path, const std::string& json, uint64_t nowS = 0);
  // Deletes only if the value is still the one read with that ETag (412 if not).
  int removeIf(const std::string& path, const std::string& etag, uint64_t nowS = 0);

  std::string url(const std::string& path) const;

 private:
  int db(const char* method, const std::string& path, const std::string& body, const Headers& extra,
         const char* query, HttpResponse* out, uint64_t nowS);
  bool signIn(uint64_t nowS);
  bool refresh(uint64_t nowS);
  void fail(uint64_t nowS, const std::string& why);

  HttpTransport& http_;
  FirebaseOptions o_;
  std::string idToken_, refreshToken_, uid_, err_;
  uint64_t expiresS_ = 0, retryAtS_ = 0;
  uint32_t backoffS_ = 0;
};
