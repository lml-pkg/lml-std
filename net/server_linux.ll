; lml/net -- loopback listener and TCP I/O (linux).

%struct.SockAddrIn = type { i16, i16, i32, i64 }
%struct.PollFd = type { i32, i16, i16 }
%struct.TimeSpec = type { i64, i64 }

declare i64 @lml_tcp_connect_ipv4(i32, i32, i32)
declare i64 @lml_tcp_close(i64)
declare i64 @lml_time_monotonic_ns()
declare i64 @lml_linux_syscall3_by_id(i32, i64, i64, i64)
declare i64 @lml_linux_syscall5_by_id(i32, i64, i64, i64, i64, i64)
declare i64 @lml_linux_syscall6_by_id(i32, i64, i64, i64, i64, i64, i64)
declare i64 @lml_linux_sys_bind(i64, i64, i64)
declare i64 @lml_linux_sys_listen(i64, i64)
declare i64 @lml_linux_sys_accept4(i64, i64, i64, i64)
declare i64 @lml_linux_sys_getsockname(i64, i64, i64)
declare i64 @lml_linux_sys_recvfrom(i64, i64, i64, i64, i64, i64)
declare i64 @lml_linux_sys_ppoll(i64, i64, i64, i64, i64)
declare i32 @lml_ipv4_parse_host(ptr captures(address_is_null) %host, ptr captures(address_is_null) %out_ip_be) nounwind memory(argmem: readwrite)

; API: Open a nonblocking IPv4 loopback listener. Port zero selects an ephemeral port. Return descriptor or -1; close once with lml_tcp_close.
define dso_local i64 @lml_tcp_listen_loopback(i32 %port, ptr captures(address_is_null) %out_bound_port) nounwind {
entry:
  %sa = alloca %struct.SockAddrIn, align 8
  %one = alloca i32, align 4
  %alen = alloca i32, align 4
  %p_ge0 = icmp sge i32 %port, 0
  %p_le = icmp sle i32 %port, 65535
  %p_ok = and i1 %p_ge0, %p_le
  br i1 %p_ok, label %open_sock, label %fail

open_sock:
  ; AF_INET=2, SOCK_STREAM|SOCK_NONBLOCK|SOCK_CLOEXEC = 1 | 2048 | 524288 = 526337
  %fd = call i64 @lml_linux_syscall3_by_id(i32 31, i64 2, i64 526337, i64 0)
  %bad_fd = icmp slt i64 %fd, 0
  br i1 %bad_fd, label %fail, label %set_reuse

set_reuse:
  ; SOL_SOCKET=1, SO_REUSEADDR=2
  store i32 1, ptr %one, align 4
  %one_i = ptrtoint ptr %one to i64
  %sr = call i64 @lml_linux_syscall5_by_id(i32 32, i64 %fd, i64 1, i64 2, i64 %one_i, i64 4)
  %sr_ok = icmp eq i64 %sr, 0
  br i1 %sr_ok, label %do_bind, label %close_fail

do_bind:
  %p16 = trunc i32 %port to i16
  %hi = lshr i16 %p16, 8
  %lo = shl i16 %p16, 8
  %port_be = or i16 %hi, %lo
  %s0 = getelementptr %struct.SockAddrIn, ptr %sa, i64 0, i32 0
  %s1 = getelementptr %struct.SockAddrIn, ptr %sa, i64 0, i32 1
  %s2 = getelementptr %struct.SockAddrIn, ptr %sa, i64 0, i32 2
  %s3 = getelementptr %struct.SockAddrIn, ptr %sa, i64 0, i32 3
  store i16 2, ptr %s0, align 2
  store i16 %port_be, ptr %s1, align 2
  store i32 16777343, ptr %s2, align 4 ; 127.0.0.1 network order
  store i64 0, ptr %s3, align 8
  %sa_i = ptrtoint ptr %sa to i64
  %br = call i64 @lml_linux_sys_bind(i64 %fd, i64 %sa_i, i64 16)
  %br_ok = icmp eq i64 %br, 0
  br i1 %br_ok, label %do_listen, label %close_fail

do_listen:
  %lr = call i64 @lml_linux_sys_listen(i64 %fd, i64 16)
  %lr_ok = icmp eq i64 %lr, 0
  br i1 %lr_ok, label %do_gsn, label %close_fail

do_gsn:
  store i32 16, ptr %alen, align 4
  %alen_i = ptrtoint ptr %alen to i64
  %gr = call i64 @lml_linux_sys_getsockname(i64 %fd, i64 %sa_i, i64 %alen_i)
  %gr_ok = icmp eq i64 %gr, 0
  br i1 %gr_ok, label %store_port, label %close_fail

store_port:
  %has_out = icmp ne ptr %out_bound_port, null
  br i1 %has_out, label %write_port, label %ok

write_port:
  %bp_be = load i16, ptr %s1, align 2
  %bhi = lshr i16 %bp_be, 8
  %blo = shl i16 %bp_be, 8
  %bp_h = or i16 %bhi, %blo
  %bp32 = zext i16 %bp_h to i32
  store i32 %bp32, ptr %out_bound_port, align 4
  br label %ok

ok:
  ret i64 %fd

close_fail:
  %ig = call i64 @lml_tcp_close(i64 %fd)
  br label %fail

fail:
  ret i64 -1
}

; API: Accept one peer. Return an owned descriptor, -1 if not ready or -2 on failure.
define dso_local i64 @lml_tcp_accept_nonblock(i64 %lfd) nounwind {
entry:
  %one = alloca i32, align 4
  %bad_lfd = icmp ugt i64 %lfd, 2147483647
  br i1 %bad_lfd, label %err_other, label %loop

loop:
  ; SOCK_NONBLOCK|SOCK_CLOEXEC = 2048 | 524288 = 526336
  %cfd = call i64 @lml_linux_sys_accept4(i64 %lfd, i64 0, i64 0, i64 526336)
  %is_eintr = icmp eq i64 %cfd, -4
  br i1 %is_eintr, label %loop, label %chk

chk:
  %is_ok = icmp sge i64 %cfd, 0
  br i1 %is_ok, label %set_nodelay, label %chk_eagain

chk_eagain:
  %is_ea = icmp eq i64 %cfd, -11
  br i1 %is_ea, label %ret_wouldblock, label %err_other

set_nodelay:
  ; IPPROTO_TCP=6, TCP_NODELAY=1
  store i32 1, ptr %one, align 4
  %one_i = ptrtoint ptr %one to i64
  %nd = call i64 @lml_linux_syscall5_by_id(i32 32, i64 %cfd, i64 6, i64 1, i64 %one_i, i64 4)
  ret i64 %cfd

ret_wouldblock:
  ret i64 -1
err_other:
  ret i64 -2
}

; API: Connect to localhost or dotted IPv4. The timeout hint is in milliseconds. Return an owned descriptor or -1.
define dso_local i64 @lml_tcp_connect_host(ptr captures(address_is_null) %host, i32 %port, i32 %timeout_ms) nounwind {
entry:
  %ip_be = alloca i32, align 4
  %one = alloca i32, align 4
  %p_ge1 = icmp sge i32 %port, 1
  %p_le = icmp sle i32 %port, 65535
  %p_ok = and i1 %p_ge1, %p_le
  br i1 %p_ok, label %parse, label %fail

parse:
  %ok = call i32 @lml_ipv4_parse_host(ptr %host, ptr %ip_be)
  %parsed = icmp ne i32 %ok, 0
  br i1 %parsed, label %do_conn, label %fail

do_conn:
  %nonpos = icmp sle i32 %timeout_ms, 0
  %big = icmp sgt i32 %timeout_ms, 2000000000
  %t_cl = select i1 %big, i32 2000000000, i32 %timeout_ms
  %t_up = add i32 %t_cl, 999
  %t_div = sdiv i32 %t_up, 1000
  %t_pos = icmp sgt i32 %t_div, 0
  %t_sec0 = select i1 %t_pos, i32 %t_div, i32 1
  %t_sec = select i1 %nonpos, i32 1, i32 %t_sec0
  %ip = load i32, ptr %ip_be, align 4
  %fd = call i64 @lml_tcp_connect_ipv4(i32 %ip, i32 %port, i32 %t_sec)
  %bad = icmp slt i64 %fd, 0
  br i1 %bad, label %fail, label %set_nd

set_nd:
  store i32 1, ptr %one, align 4
  %one_i = ptrtoint ptr %one to i64
  %nd = call i64 @lml_linux_syscall5_by_id(i32 32, i64 %fd, i64 6, i64 1, i64 %one_i, i64 4)
  ret i64 %fd

fail:
  ret i64 -1
}

; API: Read up to cap bytes. Zero timeout polls. Return count, 0 on EOF, -1 on timeout or -2 on failure.
define dso_local i32 @lml_tcp_recv(i64 %fd, ptr %buf, i32 %cap, i32 %timeout_ms) nounwind {
entry:
  %pfd = alloca %struct.PollFd, align 4
  %ts = alloca %struct.TimeSpec, align 8
  %bad_fd = icmp ugt i64 %fd, 2147483647
  %bad_cap = icmp sle i32 %cap, 0
  %null_buf = icmp eq ptr %buf, null
  %bad0 = or i1 %bad_fd, %bad_cap
  %bad = or i1 %bad0, %null_buf
  br i1 %bad, label %ret_err, label %chk_mode

chk_mode:
  %cap64 = zext i32 %cap to i64
  %buf_i = ptrtoint ptr %buf to i64
  %nonblock = icmp sle i32 %timeout_ms, 0
  br i1 %nonblock, label %nb_loop, label %timed_prep

nb_loop:
  ; MSG_DONTWAIT = 0x40 = 64
  %rn = call i64 @lml_linux_sys_recvfrom(i64 %fd, i64 %buf_i, i64 %cap64, i64 64, i64 0, i64 0)
  %nb_eintr = icmp eq i64 %rn, -4
  br i1 %nb_eintr, label %nb_loop, label %nb_chk
nb_chk:
  %nb_ge0 = icmp sge i64 %rn, 0
  br i1 %nb_ge0, label %nb_ok, label %nb_err
nb_ok:
  %rn32 = trunc i64 %rn to i32
  ret i32 %rn32
nb_err:
  %nb_ea = icmp eq i64 %rn, -11
  br i1 %nb_ea, label %ret_wb, label %ret_err

timed_prep:
  %now0 = call i64 @lml_time_monotonic_ns()
  %tms64 = zext i32 %timeout_ms to i64
  %t_ns = mul i64 %tms64, 1000000
  %deadline = add i64 %now0, %t_ns
  %fd32 = trunc i64 %fd to i32
  %pf0 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 0
  %pf1 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %pf2 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  %ts0 = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 0
  %ts1 = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 1
  %pfd_i = ptrtoint ptr %pfd to i64
  %ts_i = ptrtoint ptr %ts to i64
  br label %poll_loop

poll_loop:
  %rem_ns = phi i64 [ %t_ns, %timed_prep ], [ %rem_n, %poll_retry ]
  store i32 %fd32, ptr %pf0, align 4
  store i16 1, ptr %pf1, align 2 ; POLLIN = 1
  store i16 0, ptr %pf2, align 2
  %sec = udiv i64 %rem_ns, 1000000000
  %nsec = urem i64 %rem_ns, 1000000000
  store i64 %sec, ptr %ts0, align 8
  store i64 %nsec, ptr %ts1, align 8
  %pr = call i64 @lml_linux_sys_ppoll(i64 %pfd_i, i64 1, i64 %ts_i, i64 0, i64 8)
  %p_eintr = icmp eq i64 %pr, -4
  br i1 %p_eintr, label %poll_retry, label %poll_chk

poll_chk:
  %p_to = icmp eq i64 %pr, 0
  br i1 %p_to, label %ret_wb, label %poll_chk_err
poll_chk_err:
  %p_neg = icmp slt i64 %pr, 0
  br i1 %p_neg, label %ret_err, label %poll_chk_rev
poll_chk_rev:
  %rev = load i16, ptr %pf2, align 2
  %nval = and i16 %rev, 32 ; POLLNVAL = 32
  %is_nval = icmp ne i16 %nval, 0
  br i1 %is_nval, label %ret_err, label %do_recv

do_recv:
  %tn = call i64 @lml_linux_sys_recvfrom(i64 %fd, i64 %buf_i, i64 %cap64, i64 64, i64 0, i64 0)
  %t_eintr = icmp eq i64 %tn, -4
  br i1 %t_eintr, label %poll_retry, label %t_chk
t_chk:
  %t_ge0 = icmp sge i64 %tn, 0
  br i1 %t_ge0, label %t_ok, label %t_err
t_ok:
  %tn32 = trunc i64 %tn to i32
  ret i32 %tn32
t_err:
  %t_ea = icmp eq i64 %tn, -11
  br i1 %t_ea, label %poll_retry, label %ret_err

poll_retry:
  %now1 = call i64 @lml_time_monotonic_ns()
  %rem_n = sub i64 %deadline, %now1
  %expired = icmp sle i64 %rem_n, 0
  br i1 %expired, label %ret_wb, label %poll_loop

ret_wb:
  ret i32 -1
ret_err:
  ret i32 -2
}

; API: Send all bytes with a millisecond timeout (default 50). Return 1 on success; failure can follow a partial write.
define dso_local i32 @lml_tcp_send_timeout(i64 %fd, ptr %buf, i32 %len, i32 %timeout_ms) nounwind {
entry:
  %pfd = alloca %struct.PollFd, align 4
  %ts = alloca %struct.TimeSpec, align 8
  %bad_fd = icmp ugt i64 %fd, 2147483647
  %bad_len = icmp slt i32 %len, 0
  %pos_len = icmp sgt i32 %len, 0
  %null_buf = icmp eq ptr %buf, null
  %bad_buf = and i1 %pos_len, %null_buf
  %bad0 = or i1 %bad_fd, %bad_len
  %bad = or i1 %bad0, %bad_buf
  br i1 %bad, label %ret0, label %chk_zero

chk_zero:
  %is_zero = icmp eq i32 %len, 0
  br i1 %is_zero, label %ret1, label %prep

prep:
  %fd32 = trunc i64 %fd to i32
  %pf0 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 0
  %pf1 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %pf2 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  %ts0 = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 0
  %ts1 = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 1
  %pfd_i = ptrtoint ptr %pfd to i64
  %ts_i = ptrtoint ptr %ts to i64
  %use_def = icmp sle i32 %timeout_ms, 0
  %eff_ms = select i1 %use_def, i32 50, i32 %timeout_ms
  %now0 = call i64 @lml_time_monotonic_ns()
  %ms64 = zext i32 %eff_ms to i64
  %dur_ns = mul i64 %ms64, 1000000
  %deadline = add i64 %now0, %dur_ns
  br label %step

step:
  %off = phi i32 [ 0, %prep ], [ %next, %retry ]
  %off64 = zext i32 %off to i64
  %p = getelementptr i8, ptr %buf, i64 %off64
  %pi = ptrtoint ptr %p to i64
  %rem = sub i32 %len, %off
  %rem64 = zext i32 %rem to i64
  ; sys id 34 = sendto; MSG_NOSIGNAL(0x4000) | MSG_DONTWAIT(0x40) = 16448
  %n = call i64 @lml_linux_syscall6_by_id(i32 34, i64 %fd, i64 %pi, i64 %rem64, i64 16448, i64 0, i64 0)
  %pos = icmp sgt i64 %n, 0
  br i1 %pos, label %adv, label %chk_err

adv:
  %n32 = trunc i64 %n to i32
  %off_n = add i32 %off, %n32
  %done = icmp eq i32 %off_n, %len
  br i1 %done, label %ret1, label %retry

chk_err:
  %is_eintr = icmp eq i64 %n, -4
  br i1 %is_eintr, label %retry, label %chk_eagain

chk_eagain:
  %is_ea = icmp eq i64 %n, -11
  br i1 %is_ea, label %chk_deadline, label %ret0

chk_deadline:
  %now1 = call i64 @lml_time_monotonic_ns()
  %left = sub i64 %deadline, %now1
  %expired = icmp sle i64 %left, 0
  br i1 %expired, label %ret0, label %poll_wait

poll_wait:
  store i32 %fd32, ptr %pf0, align 4
  store i16 4, ptr %pf1, align 2 ; POLLOUT = 4
  store i16 0, ptr %pf2, align 2
  %sec = udiv i64 %left, 1000000000
  %nsec = urem i64 %left, 1000000000
  store i64 %sec, ptr %ts0, align 8
  store i64 %nsec, ptr %ts1, align 8
  %pr = call i64 @lml_linux_sys_ppoll(i64 %pfd_i, i64 1, i64 %ts_i, i64 0, i64 8)
  %p_ei = icmp eq i64 %pr, -4
  br i1 %p_ei, label %retry, label %poll_chk

poll_chk:
  %p_pos = icmp sgt i64 %pr, 0
  br i1 %p_pos, label %poll_rev, label %ret0

poll_rev:
  %rev = load i16, ptr %pf2, align 2
  %bad_rev = and i16 %rev, 56 ; POLLERR | POLLHUP | POLLNVAL
  %has_bad = icmp ne i16 %bad_rev, 0
  br i1 %has_bad, label %ret0, label %retry

; All retries share one deadline, including short writes, EINTR, and poll wakeups.
retry:
  %next = phi i32 [ %off_n, %adv ], [ %off, %chk_err ], [ %off, %poll_wait ], [ %off, %poll_rev ]
  %now2 = call i64 @lml_time_monotonic_ns()
  %remaining = sub i64 %deadline, %now2
  %timed_out = icmp sle i64 %remaining, 0
  br i1 %timed_out, label %ret0, label %step

ret1:
  ret i32 1
ret0:
  ret i32 0
}
