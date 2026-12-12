// HttpTransport for the ESP32: HTTPClient over TLS, checked against the root
// certificates in root_ca.h. The connection to the database is kept open
// between requests (one TLS handshake instead of one per poll); other hosts
// (sign-in, SMS services) get a fresh connection that is closed afterwards.
#pragma once

#include <Arduino.h>
#include <HTTPClient.h>
#include <WiFiClientSecure.h>

#include <string>

#include "../net/http.h"

class Esp32Http : public HttpTransport {
 public:
  explicit Esp32Http(const char* keepAliveHost) : keepHost_(keepAliveHost) {}
  void begin();
  HttpResponse request(const char* method, const std::string& url, const Headers& headers,
                       const std::string& body) override;

 private:
  std::string keepHost_;
  WiFiClientSecure keepTls_, oneTls_;
  HTTPClient keepHttp_;
};
