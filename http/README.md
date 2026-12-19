# lml/http

Thread-safe HTTP and HTTPS client for Windows and Linux on x86-64 and Arm64. Use `github:lml-pkg/lml-std@main#http` with [lml/core](../core/README.md). Windows links `kernel32.lib` and `winhttp.lib`. Linux uses POSIX sockets and OpenSSL 3 with `-lssl -lcrypto`.

## Sessions

Initialize the 8-byte `%struct.LmlHttpSession = { ptr }` with `@lml_http_session_init` before sharing it. HTTPS requires a session. Plain HTTP accepts a null session.

- Windows uses a global spinlock to protect the cached session and acquire a reference before connecting. It tries automatic proxy settings first and falls back to the default proxy. A plain request without a session opens a temporary handle.
- Linux plain HTTP skips session acquisition. HTTPS acquires a reference to the cached `SSL_CTX` under a spinlock **after TCP connects**. The new `SSL` object holds its own context reference. TLS requires version 1.2 or later.
- `@lml_http_session_borrow_handle` returns a borrowed `HINTERNET` or `SSL_CTX*`. Synchronize both the call and all use of its result with `@lml_http_session_close`.
- `@lml_http_session_close` detaches the current handle. Requests that already hold references can finish. A concurrent request can still install a new handle after close returns. **For final shutdown**, stop starting requests, wait for in-flight requests and borrowed-handle users to finish, then call `@lml_http_session_close` before releasing session storage.

## Requests

Use `@lml_http_request_w` for UTF-16 on either platform or `@lml_http_request_u8` for UTF-8 on Linux. Run `lml decls` to generate the exact LLVM IR declarations.

Invalid request arguments return error `87`. Pass the host, nonzero port, secure flag and request target separately.

- Use a DNS name, a decimal IPv4 dotted quad without leading zeroes, or a bare or bracketed IPv6 address. Linux uses IP subject alternative names for literals and omits SNI for them. For DNS names it removes the trailing root dot for SNI and certificate matching, requires a DNS subject alternative name and disallows partial-label wildcards.
- The target must start with `/` and contain an RFC 3986 path and optional query. Encode other bytes as `%HH`. Fragments and incomplete escapes are invalid.
- Methods are case-sensitive HTTP tokens. The client rejects `CONNECT` and any `TRACE` request with a nonempty body.
- Supply `User-Agent` through the dedicated argument on each request. Null or empty selects `lml-http/0.1`, including on reused sessions.
- Separate custom header fields with CRLF. A final CRLF is optional. The client reserves `Host`, `Content-Length`, `Transfer-Encoding`, `Connection`, `User-Agent`, `Upgrade` and `TE`. The custom header block and user-agent value each allow up to 65,536 UTF-8 bytes on Linux or 65,536 UTF-16 code units on Windows.

## Responses and timeouts

Both platforms return 3xx responses directly. Each request appends up to **64 MiB of response body** to `out_body` and restores its original length on failure. Headers and chunk framing have separate limits.

Linux allows up to 16 interim responses, 64 KiB per status and header block, 8 KiB per chunk-size line including extensions, and 64 KiB of trailers. It rejects protocol switches (`101`) and HTTP/1.0 transfer coding. A final `HEAD`, `204` or `304` response completes at the headers. For other responses, Linux stops at the declared length, the end of a chunked body or, for close-delimited bodies, EOF.

A nonpositive `recv_timeout_ms` selects 30 seconds. Windows uses WinHTTP receive timeouts. On Linux, synchronous DNS resolution (`getaddrinfo`) is outside the timeout budget. All resolved addresses share an eight-second TCP connect deadline. For HTTPS, one monotonic deadline starts after TCP connect and covers TLS setup, handshake, writes and response processing. Plain HTTP starts its receive deadline after sending the request.

Linux reports timeout as `12002`, clock failure as `12004`, malformed HTTP framing as `12030`, and TLS setup, certificate or protocol failure as `12175`.
