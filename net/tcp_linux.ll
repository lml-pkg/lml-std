; SPDX-License-Identifier: Apache-2.0 (see LICENSES/Apache-2.0.txt)
; Adapted and modified from pbrt-ports/ll/lib/io/display.ll.
; pbrt is Copyright(c) 1998-2020 Matt Pharr, Wenzel Jakob, and Greg Humphreys.

; sockaddr_in (16 bytes): sin_family (u16=2), sin_port (u16 BE), sin_addr (u32 BE), pad (8B)
%struct.SockAddrIn = type { i16, i16, i32, i64 }
; struct timeval (16 bytes): tv_sec (i64), tv_usec (i64)
%struct.TimeVal = type { i64, i64 }
%struct.PollFd = type { i32, i16, i16 }
%struct.TimeSpec = type { i64, i64 }

declare i64 @lml_linux_syscall1_by_id(i32, i64)
declare i64 @lml_linux_syscall2_by_id(i32, i64, i64)
declare i64 @lml_linux_syscall3_by_id(i32, i64, i64, i64)
declare i64 @lml_linux_syscall5_by_id(i32, i64, i64, i64, i64, i64)
declare i64 @lml_linux_syscall6_by_id(i32, i64, i64, i64, i64, i64, i64)
declare i64 @lml_linux_sys_ppoll(i64, i64, i64, i64, i64)
declare i64 @lml_linux_sys_getsockopt(i64, i64, i64, i64, i64)

define internal i64 @tcp_monotonic_ns() nounwind {
entry:
  %ts = alloca %struct.TimeSpec, align 8
  store %struct.TimeSpec zeroinitializer, ptr %ts, align 8
  %ts_i = ptrtoint ptr %ts to i64
  %rc = call i64 @lml_linux_syscall2_by_id(i32 28, i64 1, i64 %ts_i) ; CLOCK_MONOTONIC = 1
  %p0 = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 0
  %p1 = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 1
  %sec = load i64, ptr %p0, align 8
  %nsec = load i64, ptr %p1, align 8
  %s_ns = mul i64 %sec, 1000000000
  %tot = add i64 %s_ns, %nsec
  ret i64 %tot
}

; API: Release the socket once; return 0 or negative errno. Do not retry with a possibly reused descriptor.
define dso_local i64 @lml_tcp_close(i64 %fd) nounwind {
entry:
  %bad_fd = icmp ugt i64 %fd, 2147483647
  br i1 %bad_fd, label %ebadf, label %do_close
do_close:
  %rc = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %fd)
  ret i64 %rc
ebadf:
  ret i64 -9
}

; API: Connect to a network-order IPv4 address and host-order port. Timeout is per operation in seconds. Returns -1 or a socket to close with tcp_close.
define dso_local i64 @lml_tcp_connect_ipv4(i32 %ip_be, i32 %port_h, i32 %timeout_seconds) nounwind {
entry:
  %sa = alloca %struct.SockAddrIn, align 8
  %tv = alloca %struct.TimeVal, align 8
  %pfd = alloca %struct.PollFd, align 4
  %ts = alloca %struct.TimeSpec, align 8
  %so_err = alloca i32, align 4
  %opt_len = alloca i32, align 4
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
  %t0 = call i64 @tcp_monotonic_ns()
  %t_ns = mul i64 %seconds, 1000000000
  %deadline = add i64 %t0, %t_ns
  %addr = ptrtoint ptr %sa to i64
  %cr = call i64 @lml_linux_syscall3_by_id(i32 33, i64 %fd, i64 %addr, i64 16)
  %is_ok = icmp eq i64 %cr, 0
  br i1 %is_ok, label %success, label %chk_eintr
chk_eintr:
  ; POSIX connect interrupted by EINTR continues asynchronously; wait for POLLOUT + SO_ERROR.
  %is_eintr_c = icmp eq i64 %cr, -4
  br i1 %is_eintr_c, label %wait_prep, label %close_fail
wait_prep:
  %fd32 = trunc i64 %fd to i32
  %pf0 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 0
  %pf1 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %pf2 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  %ts0 = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 0
  %ts1 = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 1
  %pfd_i = ptrtoint ptr %pfd to i64
  %ts_i = ptrtoint ptr %ts to i64
  br label %wait_loop
wait_loop:
  %now = call i64 @tcp_monotonic_ns()
  %rem_ns = sub i64 %deadline, %now
  %expired = icmp sle i64 %rem_ns, 0
  br i1 %expired, label %close_fail, label %wait_poll
wait_poll:
  store i32 %fd32, ptr %pf0, align 4
  store i16 4, ptr %pf1, align 2 ; POLLOUT = 4
  store i16 0, ptr %pf2, align 2
  %wsec = udiv i64 %rem_ns, 1000000000
  %wnsec = urem i64 %rem_ns, 1000000000
  store i64 %wsec, ptr %ts0, align 8
  store i64 %wnsec, ptr %ts1, align 8
  %pr = call i64 @lml_linux_sys_ppoll(i64 %pfd_i, i64 1, i64 %ts_i, i64 0, i64 8)
  %p_eintr = icmp eq i64 %pr, -4
  br i1 %p_eintr, label %wait_loop, label %wait_chk
wait_chk:
  %p_ready = icmp sgt i64 %pr, 0
  br i1 %p_ready, label %wait_soerr, label %close_fail
wait_soerr:
  store i32 0, ptr %so_err, align 4
  store i32 4, ptr %opt_len, align 4
  %err_i = ptrtoint ptr %so_err to i64
  %olen_i = ptrtoint ptr %opt_len to i64
  %gr = call i64 @lml_linux_sys_getsockopt(i64 %fd, i64 1, i64 4, i64 %err_i, i64 %olen_i) ; SOL_SOCKET=1, SO_ERROR=4
  %gr_ok = icmp eq i64 %gr, 0
  %se = load i32, ptr %so_err, align 4
  %se_ok = icmp eq i32 %se, 0
  %conn_ok = and i1 %gr_ok, %se_ok
  br i1 %conn_ok, label %success, label %close_fail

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
  %bad_fd = icmp ugt i64 %fd, 2147483647
  %bad_len = icmp slt i64 %len, 0
  %invalid = or i1 %bad_fd, %bad_len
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
