// Plain-HTTP client for the PC test against the local Firebase emulators
// (they listen on 127.0.0.1 without TLS). One request per connection.
#pragma once

#include <netdb.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

#include <cctype>
#include <cstdlib>
#include <string>

#include "../../src/net/http.h"

class PosixHttp : public HttpTransport {
 public:
  int requests = 0;

  HttpResponse request(const char* method, const std::string& url, const Headers& headers,
                       const std::string& body) override {
    requests++;
    HttpResponse r;
    if (url.compare(0, 7, "http://") != 0) {
      r.error = "only http:// is supported in this test";
      return r;
    }
    const size_t slash = url.find('/', 7);
    const std::string hostPort = url.substr(7, slash == std::string::npos ? std::string::npos : slash - 7);
    const std::string target = slash == std::string::npos ? "/" : url.substr(slash);
    const size_t colon = hostPort.find(':');
    const std::string host = hostPort.substr(0, colon);
    const std::string port = colon == std::string::npos ? "80" : hostPort.substr(colon + 1);

    addrinfo hints{}, *res = nullptr;
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;
    if (getaddrinfo(host.c_str(), port.c_str(), &hints, &res) != 0 || !res) {
      r.error = "cannot resolve " + host;
      return r;
    }
    const int fd = socket(res->ai_family, res->ai_socktype, res->ai_protocol);
    timeval tv{10, 0};
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
    if (fd < 0 || connect(fd, res->ai_addr, res->ai_addrlen) != 0) {
      freeaddrinfo(res);
      if (fd >= 0) close(fd);
      r.error = "cannot connect to " + hostPort;
      return r;
    }
    freeaddrinfo(res);

    std::string req = std::string(method) + " " + target + " HTTP/1.1\r\nHost: " + hostPort +
                      "\r\nConnection: close\r\nContent-Length: " + std::to_string(body.size()) + "\r\n";
    for (const auto& h : headers) req += h.first + ": " + h.second + "\r\n";
    req += "\r\n" + body;
    size_t off = 0;
    while (off < req.size()) {
      const ssize_t n = send(fd, req.data() + off, req.size() - off, 0);
      if (n <= 0) break;
      off += size_t(n);
    }
    std::string raw;
    char buf[4096];
    for (;;) {
      const ssize_t n = recv(fd, buf, sizeof buf, 0);
      if (n <= 0) break;
      raw.append(buf, size_t(n));
    }
    close(fd);

    const size_t hdrEnd = raw.find("\r\n\r\n");
    if (hdrEnd == std::string::npos || raw.compare(0, 5, "HTTP/") != 0) {
      r.error = "bad reply";
      return r;
    }
    r.status = atoi(raw.c_str() + raw.find(' ') + 1);
    bool chunked = false;
    size_t pos = raw.find("\r\n") + 2;
    while (pos < hdrEnd) {
      const size_t eol = raw.find("\r\n", pos);
      std::string line = raw.substr(pos, eol - pos);
      pos = eol + 2;
      const size_t c = line.find(':');
      if (c == std::string::npos) continue;
      std::string k = line.substr(0, c), v = line.substr(c + 1);
      for (auto& ch : k) ch = char(tolower(ch));
      while (!v.empty() && v[0] == ' ') v.erase(0, 1);
      if (k == "etag") r.etag = v;
      if (k == "transfer-encoding" && v.find("chunked") != std::string::npos) chunked = true;
    }
    std::string rest = raw.substr(hdrEnd + 4);
    if (!chunked) {
      r.body = rest;
      return r;
    }
    size_t p = 0;
    for (;;) {
      const size_t eol = rest.find("\r\n", p);
      if (eol == std::string::npos) break;
      const size_t len = strtoul(rest.substr(p, eol - p).c_str(), nullptr, 16);
      if (len == 0) break;
      r.body += rest.substr(eol + 2, len);
      p = eol + 2 + len + 2;
    }
    return r;
  }
};
