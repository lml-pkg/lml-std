# lml/http

Thread-safe HTTP/HTTPS client (WinHTTP with lazy lock-free session creation and automatic proxy fallback on Windows; OpenSSL 3 + POSIX sockets on Linux).

- **Spec**: `github:lml-pkg/lml-std@main#http`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`)
- **Dependencies**: [`lml/core`](../core/README.md)
- **System libraries**: `kernel32.lib`, `winhttp.lib` (Windows); `-lssl`, `-lcrypto` (Linux)

## Key Types & APIs

- **Type**: `%struct.LmlHttpSession = { ptr }` (refcounted `HINTERNET` wrapper on Windows; OpenSSL `SSL_CTX*` with TLS 1.2+ minimum version on Linux)
- **Session**: `@lml_http_session_init`, `@lml_http_session_get`, `@lml_http_session_close`
  - **Concurrency contract**: `@lml_http_session_get` returns a **borrowed** underlying platform handle (`HINTERNET` / `SSL_CTX*`) that is **not** refcount-pinned. Callers must NOT use the returned handle concurrently with `@lml_http_session_close`. By contrast, `@lml_http_request` and `@lml_http_request_u8` internally acquire a refcount pin for the full request lifetime and are safe to run concurrently with `@lml_http_session_close`.
- **Requests**: `@lml_http_request` (UTF-16, cross-platform) and `@lml_http_request_u8` (UTF-8, Linux)
  - `sess` is required for HTTPS (`secure != 0`) and optional (`null` allowed) for plain HTTP (`secure == 0`) on both platforms.
  - Strictly validates `port != 0`, RFC 9110 `tchar` verb and header names, origin-form path (`/...`), host characters (wrapping bare IPv6 literals in `[...]` for `Host:`), and rejects caller-supplied `Host`, `Content-Length`, `Transfer-Encoding`, and `Connection` headers (`ERROR_INVALID_PARAMETER = 87`).
  - Automatic HTTP redirects are disabled on both platforms (`WINHTTP_OPTION_REDIRECT_POLICY_NEVER` on Windows; no redirect following on Linux); 3xx responses are returned directly.
  - Enforces a 64 MiB response body cap and rolls back `out_body` on failure. Linux enforces a monotonic total receive deadline across reads and completes immediately once `Content-Length`, `Transfer-Encoding: chunked`, or bodyless (`HEAD`/`204`/`304`) framing finishes (compatible with Keep-Alive servers).

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.
