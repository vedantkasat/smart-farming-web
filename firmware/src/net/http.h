// One HTTP request at a time. The ESP32 build uses HTTPClient over TLS
// (src/platform/esp32_http.cpp); the PC tests use a socket client or a fake.
#pragma once

#include <string>
#include <utility>
#include <vector>

struct HttpResponse {
  int status = 0;  // HTTP status, or <= 0 when the request did not complete
  std::string body;
  std::string etag;  // the ETag header, when the server sent one
  std::string error;  // why it did not complete
};

typedef std::vector<std::pair<std::string, std::string>> Headers;

class HttpTransport {
 public:
  virtual ~HttpTransport() {}
  virtual HttpResponse request(const char* method, const std::string& url, const Headers& headers,
                               const std::string& body) = 0;
};
