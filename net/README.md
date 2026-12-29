# lml/net

`i32 @lml_ipv4_parse_endpoint(ptr str, ptr ip, ptr port)` accepts a NUL-terminated
`a.b.c.d:port` (decimal octets) or `localhost:port`. Both this function and `lml_ipv4_parse_host` accept any ASCII letter case for `localhost`. No DNS. Returns 1 and
writes two i32s (network-order address, host-order port 1–65535), or 0 and
leaves both outputs untouched. Works on all LML targets (little-endian).

Windows (`ws2_32.dll`), Linux (no libc, `x86_64` and `aarch64`), and macOS (`libSystem.B.dylib`, `arm64`):

* `i64 @lml_tcp_connect_ipv4(i32 ip, i32 port, i32 seconds)` opens a blocking
  close-on-exec socket using that address convention. The positive timeout is
  SO_SNDTIMEO per blocking operation, not a deadline for the whole transfer.
  Returns a descriptor or -1 (no descriptor to release).
* `i32 @lml_tcp_send_all(i64 fd, ptr bytes, i64 length)` returns 1 on success,
  0 on failure (possibly after partial transmission). Retries EINTR, suppresses
  SIGPIPE. No framing, encryption, or ownership transfer.
* `i64 @lml_tcp_close(i64 fd)` releases the socket once (0 or negative errno).

## Timed streams

`lml_ipv4_parse_host` parses just the host. `lml_tcp_connect_host` accepts a host and port separately. `lml_tcp_listen_loopback` binds only to loopback, including ephemeral port 0. `lml_tcp_accept_nonblock` returns -1 when no connection is waiting, -2 on error. Close each successful descriptor exactly once. `lml_tcp_recv` distinguishes EOF (0), timeout (-1) and error (-2). `lml_tcp_send_timeout` returns 1 only for a complete send. See the [API contracts](../docs/api/net.md).

Each timed receive and send uses a single deadline across retries, including
interruptions and partial writes. A nonpositive send timeout selects 50 ms.
After a failed send, close the socket because a prefix may have been sent.

On Windows, both client APIs and the listener use non-inheritable sockets.
`lml_tcp_connect_ipv4` returns a blocking socket; `lml_tcp_connect_host`
returns a nonblocking one. A zero receive timeout polls either kind. Use
one reader per socket. A timed send uses overlapped I/O without changing
socket mode. Scheduling and draining canceled I/O can extend the wall-clock
time.
