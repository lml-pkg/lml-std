; SPDX-License-Identifier: Apache-2.0 (see LICENSES/Apache-2.0.txt)
; Adapted and modified from pbrt-ports/ll/lib/io/display.ll.
; pbrt is Copyright(c) 1998-2020 Matt Pharr, Wenzel Jakob, and Greg Humphreys.

; sockaddr_in (16 bytes): sin_family (u16=2), sin_port (u16 BE), sin_addr (u32 BE), pad (8B)
%struct.SockAddrIn = type { i16, i16, i32, i64 }
; struct timeval (16 bytes): tv_sec (i64), tv_usec (i64)
%struct.TimeVal = type { i64, i64 }

declare i64 @lml_linux_syscall1_by_id(i32, i64)
declare i64 @lml_linux_syscall3_by_id(i32, i64, i64, i64)
declare i64 @lml_linux_syscall5_by_id(i32, i64, i64, i64, i64, i64)
declare i64 @lml_linux_syscall6_by_id(i32, i64, i64, i64, i64, i64, i64)

; API: Release the socket once; return 0 or negative errno. Do not retry with a possibly reused descriptor.
define dso_local i64 @lml_tcp_close(i64 %fd) nounwind {
entry:
  %rc = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %fd)
  ret i64 %rc
}

; API: Connect to a network-order IPv4 address and host-order port. Timeout is per operation in seconds. Returns -1 or a socket to close with tcp_close.
define dso_local i64 @lml_tcp_connect_ipv4(i32 %ip_be, i32 %port_h, i32 %timeout_seconds) nounwind {
entry:
  %sa = alloca %struct.SockAddrIn, align 8
  %tv = alloca %struct.TimeVal, align 8
  %offset = sub i32 %port_h, 1
  %port_ok = icmp ult i32 %offset, 65535
  %positive = icmp sgt i32 %timeout_seconds, 0
  %ok = and i1 %port_ok, %positive
  br i1 %ok, label %open_sock, label %fail

open_sock:
  ; AF_INET=2, SOCK_STREAM|SOCK_CLOEXEC = 1 | 0x80000 = 524289
  %fd = call i64 @lml_linux_syscall3_by_id(i32 31, i64 2, i64 524289, i64 0)
  %bad_fd = icmp slt i64 %fd, 0
  br i1 %bad_fd, label %fail, label %set_timeo

set_timeo:
  ; Set SO_SNDTIMEO = timeout_seconds (SOL_SOCKET=1, SO_SNDTIMEO=21) to prevent indefinite hang
  %tv0 = getelementptr %struct.TimeVal, ptr %tv, i64 0, i32 0
  %tv1 = getelementptr %struct.TimeVal, ptr %tv, i64 0, i32 1
  %seconds = zext i32 %timeout_seconds to i64
  store i64 %seconds, ptr %tv0, align 8
  store i64 0, ptr %tv1, align 8
  %optaddr = ptrtoint ptr %tv to i64
  %rc = call i64 @lml_linux_syscall5_by_id(i32 32, i64 %fd, i64 1, i64 21, i64 %optaddr, i64 16)
  %set = icmp eq i64 %rc, 0
  br i1 %set, label %do_conn, label %close_fail

do_conn:
  %p16 = trunc i32 %port_h to i16
  %hi = lshr i16 %p16, 8
  %lo = shl i16 %p16, 8
  %port_be = or i16 %hi, %lo
  %s0 = getelementptr %struct.SockAddrIn, ptr %sa, i64 0, i32 0
  %s1 = getelementptr %struct.SockAddrIn, ptr %sa, i64 0, i32 1
  %s2 = getelementptr %struct.SockAddrIn, ptr %sa, i64 0, i32 2
  %s3 = getelementptr %struct.SockAddrIn, ptr %sa, i64 0, i32 3
  store i16 2, ptr %s0, align 2
  store i16 %port_be, ptr %s1, align 2
  store i32 %ip_be, ptr %s2, align 4
  store i64 0, ptr %s3, align 8
  br label %conn_loop

conn_loop:
  %addr = ptrtoint ptr %sa to i64
  %cr = call i64 @lml_linux_syscall3_by_id(i32 33, i64 %fd, i64 %addr, i64 16)
  %is_eintr_c = icmp eq i64 %cr, -4
  br i1 %is_eintr_c, label %conn_loop, label %chk_conn
chk_conn:
  %bad_c = icmp slt i64 %cr, 0
  br i1 %bad_c, label %close_fail, label %success

success:
  ret i64 %fd
close_fail:
  %ignored = call i64 @lml_tcp_close(i64 %fd)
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
  %p = getelementptr i8, ptr %buf, i64 %off
  %rem = sub i64 %len, %off
  ; MSG_NOSIGNAL prevents a disconnected peer from raising SIGPIPE.
  %addr = ptrtoint ptr %p to i64
  %n = call i64 @lml_linux_syscall6_by_id(i32 34, i64 %fd, i64 %addr, i64 %rem, i64 16384, i64 0, i64 0)
  %is_eintr = icmp eq i64 %n, -4
  br i1 %is_eintr, label %retry_eintr, label %chk_n
retry_eintr:
  br label %loop
chk_n:
  %bad = icmp sle i64 %n, 0
  br i1 %bad, label %fail, label %cont
cont:
  %off1 = add i64 %off, %n
  br label %loop
ok:
  ret i32 1
fail:
  ret i32 0
}
