; lml/net (macOS arm64 backend) -- libSystem.B.dylib blocking TCP client.

; Darwin sockaddr_in (16 bytes): sin_len (u8=16), sin_family (u8=2), sin_port (u16 BE), sin_addr (u32 BE), pad (8B)
%struct.DarwinSockAddrIn = type { i8, i8, i16, i32, i64 }
; Darwin timeval (16 bytes): tv_sec (i64), tv_usec (i32), pad (i32)
%struct.DarwinTimeVal = type { i64, i32, i32 }

declare i32 @socket(i32, i32, i32)
declare i32 @fcntl(i32, i32, ...)
declare i32 @setsockopt(i32, i32, i32, ptr, i32)
declare i32 @connect(i32, ptr, i32)
declare i64 @send(i32, ptr, i64, i32)
declare i32 @close(i32)
declare ptr @__error()

; API: Release the socket once; return 0 or negative errno. Do not retry with a possibly reused descriptor.
define dso_local i64 @lml_tcp_close(i64 %fd) nounwind {
entry:
  %fd32 = trunc i64 %fd to i32
  %rc = call i32 @close(i32 %fd32)
  %rc64 = sext i32 %rc to i64
  ret i64 %rc64
}

; API: Connect to a network-order IPv4 address and host-order port. Timeout is per operation in seconds. Returns -1 or a socket to close with tcp_close.
define dso_local i64 @lml_tcp_connect_ipv4(i32 %ip_be, i32 %port_h, i32 %timeout_seconds) nounwind {
entry:
  %sa = alloca %struct.DarwinSockAddrIn, align 8
  %tv = alloca %struct.DarwinTimeVal, align 8
  %offset = sub i32 %port_h, 1
  %port_ok = icmp ult i32 %offset, 65535
  %positive = icmp sgt i32 %timeout_seconds, 0
  %ok = and i1 %port_ok, %positive
  br i1 %ok, label %open_sock, label %fail
open_sock:
  ; AF_INET=2, SOCK_STREAM=1, protocol=0
  %fd32 = call i32 @socket(i32 2, i32 1, i32 0)
  %bad_fd = icmp slt i32 %fd32, 0
  br i1 %bad_fd, label %fail, label %set_opts
set_opts:
  %configured = call i1 @lml_macos_tcp_setup(i32 %fd32, i1 false)
  br i1 %configured, label %timeout, label %close_fail
timeout:
  ; SO_SNDTIMEO = 0x1005
  %tv0 = getelementptr %struct.DarwinTimeVal, ptr %tv, i64 0, i32 0
  %tv1 = getelementptr %struct.DarwinTimeVal, ptr %tv, i64 0, i32 1
  %tv2 = getelementptr %struct.DarwinTimeVal, ptr %tv, i64 0, i32 2
  %seconds = zext i32 %timeout_seconds to i64
  store i64 %seconds, ptr %tv0, align 8
  store i32 0, ptr %tv1, align 4
  store i32 0, ptr %tv2, align 4
  %rc = call i32 @setsockopt(i32 %fd32, i32 65535, i32 4101, ptr %tv, i32 16)
  %set = icmp eq i32 %rc, 0
  br i1 %set, label %do_conn, label %close_fail
do_conn:
  %p16 = trunc i32 %port_h to i16
  %hi = lshr i16 %p16, 8
  %lo = shl i16 %p16, 8
  %port_be = or i16 %hi, %lo
  %s0 = getelementptr %struct.DarwinSockAddrIn, ptr %sa, i64 0, i32 0
  %s1 = getelementptr %struct.DarwinSockAddrIn, ptr %sa, i64 0, i32 1
  %s2 = getelementptr %struct.DarwinSockAddrIn, ptr %sa, i64 0, i32 2
  %s3 = getelementptr %struct.DarwinSockAddrIn, ptr %sa, i64 0, i32 3
  %s4 = getelementptr %struct.DarwinSockAddrIn, ptr %sa, i64 0, i32 4
  store i8 16, ptr %s0, align 1
  store i8 2, ptr %s1, align 1
  store i16 %port_be, ptr %s2, align 2
  store i32 %ip_be, ptr %s3, align 4
  store i64 0, ptr %s4, align 8
  br label %conn_loop
conn_loop:
  %cr = call i32 @connect(i32 %fd32, ptr %sa, i32 16)
  %is_ok = icmp eq i32 %cr, 0
  br i1 %is_ok, label %success, label %chk_conn_err
chk_conn_err:
  %ep = call ptr @__error()
  %ev = load i32, ptr %ep, align 4
  %eintr = icmp eq i32 %ev, 4 ; EINTR = 4 on Darwin
  br i1 %eintr, label %conn_loop, label %close_fail
success:
  %fd64 = zext i32 %fd32 to i64
  ret i64 %fd64
close_fail:
  %ignored = call i32 @close(i32 %fd32)
  br label %fail
fail:
  ret i64 -1
}

; API: Return 1 after sending all bytes, 0 on failure even after partial progress. Socket remains caller-owned.
define dso_local i32 @lml_tcp_send_all(i64 %fd, ptr %buf, i64 %len) nounwind {
entry:
  %invalid = icmp slt i64 %len, 0
  br i1 %invalid, label %fail, label %loop
loop:
  %off = phi i64 [ 0, %entry ], [ %off1, %cont ], [ %off, %retry_eintr ]
  %done = icmp uge i64 %off, %len
  br i1 %done, label %ok, label %step
step:
  %fd32 = trunc i64 %fd to i32
  %p = getelementptr i8, ptr %buf, i64 %off
  %rem = sub i64 %len, %off
  %n = call i64 @send(i32 %fd32, ptr %p, i64 %rem, i32 0)
  %pos = icmp sgt i64 %n, 0
  br i1 %pos, label %cont, label %chk_err
chk_err:
  %neg = icmp slt i64 %n, 0
  br i1 %neg, label %chk_eintr, label %fail
chk_eintr:
  %ep = call ptr @__error()
  %ev = load i32, ptr %ep, align 4
  %eintr = icmp eq i32 %ev, 4 ; EINTR = 4 on Darwin
  br i1 %eintr, label %retry_eintr, label %fail
retry_eintr:
  br label %loop
cont:
  %off1 = add i64 %off, %n
  br label %loop
ok:
  ret i32 1
fail:
  ret i32 0
}

; Every Darwin socket needs FD_CLOEXEC and SO_NOSIGPIPE. Preserve the
; blocking client mode and existing status flags on nonblocking sockets.
; The caller owns the descriptor on both success and failure.
define hidden i1 @lml_macos_tcp_setup(i32 %fd, i1 %nonblocking) nounwind {
entry:
  %one = alloca i32, align 4
  %ce = call i32 (i32, i32, ...) @fcntl(i32 %fd, i32 2, i32 1) ; F_SETFD, FD_CLOEXEC
  %ce_ok = icmp eq i32 %ce, 0
  br i1 %ce_ok, label %no_sigpipe, label %fail
no_sigpipe:
  store i32 1, ptr %one, align 4
  %ns = call i32 @setsockopt(i32 %fd, i32 65535, i32 4130, ptr %one, i32 4)
  %ns_ok = icmp eq i32 %ns, 0
  br i1 %ns_ok, label %mode, label %fail
mode:
  br i1 %nonblocking, label %get_flags, label %done
get_flags:
  %flags = call i32 (i32, i32, ...) @fcntl(i32 %fd, i32 3) ; F_GETFL
  %valid = icmp sge i32 %flags, 0
  br i1 %valid, label %set_flags, label %fail
set_flags:
  %next = or i32 %flags, 4 ; O_NONBLOCK
  %rc = call i32 (i32, i32, ...) @fcntl(i32 %fd, i32 4, i32 %next) ; F_SETFL
  %ok = icmp eq i32 %rc, 0
  ret i1 %ok
done:
  ret i1 true
fail:
  ret i1 false
}
