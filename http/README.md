# lml/http

Thread-safe WinHTTP client with lazy lock-free session creation and automatic proxy fallback.

- **Spec**: `github:lml-pkg/lml-std@main#http`
- **Platforms**: Windows (`x64`, `arm64`)
- **Dependencies**: [`lml/core`](../core/README.md)
- **System libraries**: `kernel32.lib`, `winhttp.lib`

## Key Types & APIs

- **Type**: `%struct.LmlHttpSession = { ptr }` (atomic `HINTERNET`)
- **Session**: `@lml_http_session_init`, `@lml_http_session_get`, `@lml_http_session_close`
- **Requests**: `@lml_http_request` (HTTP/HTTPS request writing response body into `%struct.LmlByteBuf`, returning status code and Win32 error)

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.
