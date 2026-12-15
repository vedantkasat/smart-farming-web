#include "esp32_http.h"

#include "../config.h"
#include "root_ca.h"

static std::string hostOf(const std::string& url) {
  size_t s = url.find("://");
  s = s == std::string::npos ? 0 : s + 3;
  size_t e = url.find_first_of(":/?", s);
  return url.substr(s, e == std::string::npos ? std::string::npos : e - s);
}

void Esp32Http::begin() {
  for (WiFiClientSecure* c : {&keepTls_, &oneTls_}) {
    c->setCACert(ROOT_CA_PEM);
    c->setHandshakeTimeout(8);
  }
  keepHttp_.setReuse(true);
}

static HttpResponse run(HTTPClient& http, WiFiClient& tls, const char* method, const std::string& url,
                        const Headers& headers, const std::string& body) {
  HttpResponse r;
  if (!http.begin(tls, url.c_str())) {
    r.error = "bad address";
    return r;
  }
  http.setTimeout(HTTP_TIMEOUT_MS);
  http.setConnectTimeout(HTTP_TIMEOUT_MS);
  static const char* keys[] = {"ETag"};
  http.collectHeaders(keys, 1);
  for (const auto& h : headers) http.addHeader(h.first.c_str(), h.second.c_str());
  int code = http.sendRequest(method, (uint8_t*)body.data(), body.size());
  r.status = code;
  if (code > 0) {
    String s = http.getString();
    r.body.assign(s.c_str(), s.length());
    String e = http.header("ETag");
    r.etag.assign(e.c_str(), e.length());
  } else {
    r.error = HTTPClient::errorToString(code).c_str();
  }
  http.end();
  return r;
}

HttpResponse Esp32Http::request(const char* method, const std::string& url, const Headers& headers,
                                const std::string& body) {
  if (hostOf(url) == keepHost_) {
    HttpResponse r = run(keepHttp_, keepTls_, method, url, headers, body);
    if (r.status <= 0) keepTls_.stop();  // start clean next time
    return r;
  }
  HTTPClient http;
  http.setReuse(false);
  if (url.compare(0, 7, "http://") == 0) {  // self-hosted ntfy on the farm's network
    HttpResponse r = run(http, plain_, method, url, headers, body);
    plain_.stop();
    return r;
  }
  HttpResponse r = run(http, oneTls_, method, url, headers, body);
  oneTls_.stop();
  return r;
}
