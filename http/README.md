# lml/http

Thread-safe HTTP/HTTPS client (WinHTTP with lazy lock-free session creation and automatic proxy fallback on Windows; OpenSSL 3 + POSIX sockets on Linux).

- **Spec**: `github:lml-pkg/lml-std@main#http`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`)
- **Dependencies**: [`lml/core`](../core/README.md)
- **System libraries**: `kernel32.lib`, `winhttp.lib` (Windows); `-lssl`, `-lcrypto` (Linux)

## Key Types & APIs

- **Type**: `%struct.LmlHttpSession = { ptr }` (atomic `HINTERNET` on Windows; OpenSSL `SSL_CTX*` on Linux)
- **Session**: `@lml_http_session_init`, `@lml_http_session_get`, `@lml_http_session_close`
- **Requests**: `@lml_http_request` (HTTP/HTTPS request writing response body into `%struct.LmlByteBuf`, returning status code and platform error)

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.
