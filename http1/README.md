# lml/http1

Small, static HTTP/1 response helpers and a plaintext JSON POST client. Unlike `lml/http`, no TLS provider is linked. Do not use plaintext for secrets. Only localhost or numeric IPv4 with optional port is supported; no redirects, proxies or pooling. Header lines are trusted C strings without CR/LF. Supply an initialized, non-aliasing `LmlByteBuf` for the response. Raw responses are limited to 16 MiB. Successful POST requires a 2xx response.

`lml_http1_header_end` returns the byte offset just beyond CRLF CRLF. Pass this exact length to `lml_http1_parse_headers` to extract status, optional content length, and chunked flag. These are framing helpers, not a general-purpose HTTP validator. `lml_http1_decode_chunked` takes a body without headers. First scan with `do_write=false`, then append with `true` only on a complete body. On error discard any partially appended bytes.
