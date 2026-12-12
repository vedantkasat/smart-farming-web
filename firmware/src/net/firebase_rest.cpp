#include "firebase_rest.h"

#include <stdlib.h>

#include <map>

#include "../core/json_lite.h"
#include "../core/util.h"

static const uint32_t REFRESH_EARLY_S = 5 * 60;
static const uint32_t BACKOFF_MIN_S = 30, BACKOFF_MAX_S = 10 * 60;

// Firebase error replies look like {"error":{"code":400,"message":"..."}}.
static std::string errorText(const HttpResponse& r) {
  if (r.status <= 0) return r.error.empty() ? "no answer" : r.error;
  std::map<std::string, jl::Value> m, e;
  if (jl::parseObject(r.body, m)) {
    if (jl::has(m, "error", jl::Value::Object) && jl::parseObject(m["error"].str, e)) {
      const std::string msg = jl::getStr(e, "message");
      if (!msg.empty()) return "HTTP " + std::to_string(r.status) + " " + msg;
    }
    const std::string msg = jl::getStr(m, "error");
    if (!msg.empty()) return "HTTP " + std::to_string(r.status) + " " + msg;
  }
  return "HTTP " + std::to_string(r.status);
}

void FirebaseRest::fail(uint64_t nowS, const std::string& why) {
  err_ = why;
  backoffS_ = backoffS_ == 0 ? BACKOFF_MIN_S : (backoffS_ * 2 > BACKOFF_MAX_S ? BACKOFF_MAX_S : backoffS_ * 2);
  retryAtS_ = nowS + backoffS_;
}

bool FirebaseRest::signIn(uint64_t nowS) {
  const std::string body = jl::Obj()
                               .str("email", o_.email)
                               .str("password", o_.password)
                               .boolean("returnSecureToken", true)
                               .done();
  HttpResponse r = http_.request("POST", o_.authHost + "/v1/accounts:signInWithPassword?key=" + urlEncode(o_.apiKey),
                                 {{"Content-Type", "application/json"}}, body);
  std::map<std::string, jl::Value> m;
  if (r.status != 200 || !jl::parseObject(r.body, m) || jl::getStr(m, "idToken").empty()) {
    fail(nowS, "sign-in failed: " + errorText(r));
    return false;
  }
  idToken_ = jl::getStr(m, "idToken");
  refreshToken_ = jl::getStr(m, "refreshToken");
  uid_ = jl::getStr(m, "localId");
  expiresS_ = nowS + uint64_t(atof(jl::getStr(m, "expiresIn", "3600").c_str()));
  backoffS_ = 0;
  err_.clear();
  return true;
}

bool FirebaseRest::refresh(uint64_t nowS) {
  const std::string body = "grant_type=refresh_token&refresh_token=" + urlEncode(refreshToken_);
  HttpResponse r = http_.request("POST", o_.tokenHost + "/v1/token?key=" + urlEncode(o_.apiKey),
                                 {{"Content-Type", "application/x-www-form-urlencoded"}}, body);
  std::map<std::string, jl::Value> m;
  if (r.status != 200 || !jl::parseObject(r.body, m) || jl::getStr(m, "id_token").empty()) {
    // A refused refresh token (account disabled, password changed) means a new sign-in.
    if (r.status >= 400 && r.status < 500) refreshToken_.clear();
    fail(nowS, "token refresh failed: " + errorText(r));
    return false;
  }
  idToken_ = jl::getStr(m, "id_token");
  refreshToken_ = jl::getStr(m, "refresh_token", refreshToken_);
  uid_ = jl::getStr(m, "user_id", uid_);
  expiresS_ = nowS + uint64_t(atof(jl::getStr(m, "expires_in", "3600").c_str()));
  backoffS_ = 0;
  err_.clear();
  return true;
}

bool FirebaseRest::ensureToken(uint64_t nowS) {
  if (!idToken_.empty() && nowS + REFRESH_EARLY_S < expiresS_) return true;
  if (nowS < retryAtS_) return !idToken_.empty() && nowS < expiresS_;
  if (!refreshToken_.empty() && refresh(nowS)) return true;
  if (refreshToken_.empty() && signIn(nowS)) return true;
  return !idToken_.empty() && nowS < expiresS_;
}

std::string FirebaseRest::url(const std::string& path) const {
  std::string p = o_.basePath;
  if (!path.empty()) p += (p.empty() ? "" : "/") + path;
  std::string u = o_.dbUrl + "/" + p + ".json?auth=" + urlEncode(idToken_);
  if (!o_.ns.empty()) u += "&ns=" + urlEncode(o_.ns);
  return u;
}

int FirebaseRest::db(const char* method, const std::string& path, const std::string& body, const Headers& extra,
                     const char* query, HttpResponse* out, uint64_t nowS) {
  for (int attempt = 0; attempt < 2; attempt++) {
    if (!ensureToken(nowS)) {
      out->status = 0;
      out->error = err_;
      return 0;
    }
    Headers h = extra;
    if (!body.empty()) h.push_back({"Content-Type", "application/json"});
    *out = http_.request(method, url(path) + query, h, body);
    // 401: the token expired early or was revoked; get a new one once.
    if (out->status == 401 && attempt == 0) {
      expiresS_ = 0;
      retryAtS_ = 0;
      continue;
    }
    break;
  }
  if (out->status < 200 || out->status >= 300) err_ = std::string(method) + " " + path + ": " + errorText(*out);
  return out->status;
}

int FirebaseRest::get(const std::string& path, std::string* body, std::string* etag, uint64_t nowS) {
  HttpResponse r;
  Headers h;
  if (etag) h.push_back({"X-Firebase-ETag", "true"});
  int s = db("GET", path, "", h, "", &r, nowS);
  if (body) *body = r.body;
  if (etag) *etag = r.etag;
  return s;
}

int FirebaseRest::patch(const std::string& path, const std::string& json, uint64_t nowS) {
  HttpResponse r;
  return db("PATCH", path, json, {}, "&print=silent", &r, nowS);
}

int FirebaseRest::put(const std::string& path, const std::string& json, uint64_t nowS) {
  HttpResponse r;
  return db("PUT", path, json, {}, "&print=silent", &r, nowS);
}

int FirebaseRest::removeIf(const std::string& path, const std::string& etag, uint64_t nowS) {
  HttpResponse r;
  return db("DELETE", path, "", {{"if-match", etag}}, "", &r, nowS);
}
