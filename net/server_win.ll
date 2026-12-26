; lml/net -- loopback listener and TCP I/O (windows).

%struct.SockAddrIn = type { i16, i16, i32, i64 }
%struct.WinFdSet = type { i32, i32, [64 x i64] }
%struct.WinTimeVal = type { i32, i32 }

declare void @lml_cpu_relax()
declare i64 @lml_tcp_connect_ipv4(i32, i32, i32)
declare i64 @lml_time_monotonic_ns()
declare void @lml_time_sleep_ns(i64)
declare dllimport i32 @WSAStartup(i16, ptr)
declare dllimport i64 @socket(i32, i32, i32)
declare dllimport i32 @bind(i64, ptr, i32)
declare dllimport i32 @listen(i64, i32)
declare dllimport i64 @accept(i64, ptr, ptr)
declare dllimport i32 @getsockname(i64, ptr, ptr)
declare dllimport i32 @setsockopt(i64, i32, i32, ptr, i32)
declare dllimport i32 @ioctlsocket(i64, i32, ptr)
declare dllimport i32 @recv(i64, ptr, i32, i32)
declare dllimport i32 @send(i64, ptr, i32, i32)
declare dllimport i32 @select(i32, ptr, ptr, ptr, ptr)
declare dllimport i32 @WSAGetLastError()
declare dllimport i32 @closesocket(i64)
declare i32 @lml_ipv4_parse_host(ptr captures(address_is_null) %host, ptr captures(none) %out_ip_be) nounwind

@g_lml_wsa_state = internal global i32 0, align 4 ; 0=uninit, 1=initing, 2=ready, 3=failed

define internal i32 @lml_win_wsa_ensure() nounwind {
entry:
  %wsa = alloca [512 x i8], align 8
  %st = load atomic i32, ptr @g_lml_wsa_state acquire, align 4
  %ready = icmp eq i32 %st, 2
  br i1 %ready, label %ok, label %chk_fail
chk_fail:
  %failed = icmp eq i32 %st, 3
  br i1 %failed, label %fail, label %try_init
try_init:
  %res = cmpxchg ptr @g_lml_wsa_state, i32 0, i32 1 acq_rel acquire, align 4
  %won = extractvalue { i32, i1 } %res, 1
  br i1 %won, label %do_init, label %spin
do_init:
  ; MAKEWORD(2, 2) = 0x0202 = 514
  %rc = call i32 @WSAStartup(i16 514, ptr %wsa)
  %is_ok = icmp eq i32 %rc, 0
  br i1 %is_ok, label %mark_ok, label %mark_fail
mark_ok:
  store atomic i32 2, ptr @g_lml_wsa_state release, align 4
  br label %ok
mark_fail:
  store atomic i32 3, ptr @g_lml_wsa_state release, align 4
  br label %fail
spin:
  call void @lml_cpu_relax()
  %s2 = load atomic i32, ptr @g_lml_wsa_state acquire, align 4
  %r2 = icmp eq i32 %s2, 2
  br i1 %r2, label %ok, label %spin_chk
spin_chk:
  %f2 = icmp eq i32 %s2, 3
  br i1 %f2, label %fail, label %spin
ok:
  ret i32 1
fail:
  ret i32 0
}

; API: Open a nonblocking IPv4 loopback listener. Port zero selects an ephemeral port. Return descriptor or -1; close once with lml_tcp_close.
define dso_local i64 @lml_tcp_listen_loopback(i32 %port, ptr captures(address_is_null) %out_bound_port) nounwind {
entry:
  %sa = alloca %struct.SockAddrIn, align 8
  %one = alloca i32, align 4
  %nb = alloca i32, align 4
  %alen = alloca i32, align 4
  %p_ge0 = icmp sge i32 %port, 0
  %p_le = icmp sle i32 %port, 65535
  %p_ok = and i1 %p_ge0, %p_le
  br i1 %p_ok, label %init_wsa, label %fail

init_wsa:
  %wr = call i32 @lml_win_wsa_ensure()
  %wok = icmp ne i32 %wr, 0
  br i1 %wok, label %open_sock, label %fail

open_sock:
  ; AF_INET=2, SOCK_STREAM=1, IPPROTO_TCP=6
  %fd = call i64 @socket(i32 2, i32 1, i32 6)
  %bad_fd = icmp eq i64 %fd, -1
  br i1 %bad_fd, label %fail, label %set_opts

set_opts:
  ; SOL_SOCKET=0xFFFF(65535), SO_REUSEADDR=4
  store i32 1, ptr %one, align 4
  %sr = call i32 @setsockopt(i64 %fd, i32 65535, i32 4, ptr %one, i32 4)
  ; FIONBIO = 0x8004667E = -2147195266
  store i32 1, ptr %nb, align 4
  %ir = call i32 @ioctlsocket(i64 %fd, i32 -2147195266, ptr %nb)
  %ir_ok = icmp eq i32 %ir, 0
  br i1 %ir_ok, label %do_bind, label %close_fail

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
  store i32 16777343, ptr %s2, align 4
  store i64 0, ptr %s3, align 8
  %br = call i32 @bind(i64 %fd, ptr %sa, i32 16)
  %br_ok = icmp eq i32 %br, 0
  br i1 %br_ok, label %do_listen, label %close_fail

do_listen:
  %lr = call i32 @listen(i64 %fd, i32 16)
  %lr_ok = icmp eq i32 %lr, 0
  br i1 %lr_ok, label %do_gsn, label %close_fail

do_gsn:
  store i32 16, ptr %alen, align 4
  %gr = call i32 @getsockname(i64 %fd, ptr %sa, ptr %alen)
  %gr_ok = icmp eq i32 %gr, 0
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
  %ig = call i32 @closesocket(i64 %fd)
  br label %fail

fail:
  ret i64 -1
}

; API: Accept one peer. Return an owned descriptor, -1 if not ready or -2 on failure.
define dso_local i64 @lml_tcp_accept_nonblock(i64 %lfd) nounwind {
entry:
  %one = alloca i32, align 4
  %bad_lfd = icmp eq i64 %lfd, -1
  br i1 %bad_lfd, label %err_other, label %loop

loop:
  %cfd = call i64 @accept(i64 %lfd, ptr null, ptr null)
  %bad = icmp eq i64 %cfd, -1
  br i1 %bad, label %chk_err, label %set_opts

chk_err:
  %err = call i32 @WSAGetLastError()
  %is_intr = icmp eq i32 %err, 10004 ; WSAEINTR
  br i1 %is_intr, label %loop, label %chk_wb
chk_wb:
  %is_wb = icmp eq i32 %err, 10035 ; WSAEWOULDBLOCK
  br i1 %is_wb, label %ret_wb, label %err_other

set_opts:
  store i32 1, ptr %one, align 4
  %ir = call i32 @ioctlsocket(i64 %cfd, i32 -2147195266, ptr %one)
  %ir_ok = icmp eq i32 %ir, 0
  br i1 %ir_ok, label %set_nd, label %close_err

set_nd:
  store i32 1, ptr %one, align 4
  %nd = call i32 @setsockopt(i64 %cfd, i32 6, i32 1, ptr %one, i32 4)
  ret i64 %cfd

close_err:
  %ig = call i32 @closesocket(i64 %cfd)
  br label %err_other

ret_wb:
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
  %bad = icmp eq i64 %fd, -1
  br i1 %bad, label %fail, label %set_opts

set_opts:
  store i32 1, ptr %one, align 4
  %nd = call i32 @setsockopt(i64 %fd, i32 6, i32 1, ptr %one, i32 4)
  store i32 1, ptr %one, align 4
  %ir = call i32 @ioctlsocket(i64 %fd, i32 -2147195266, ptr %one)
  ret i64 %fd

fail:
  ret i64 -1
}

; API: Read up to cap bytes. Zero timeout polls. Return count, 0 on EOF, -1 on timeout or -2 on failure.
define dso_local i32 @lml_tcp_recv(i64 %fd, ptr captures(none) %buf, i32 %cap, i32 %timeout_ms) nounwind {
entry:
  %rfds = alloca %struct.WinFdSet, align 8
  %tv = alloca %struct.WinTimeVal, align 4
  %bad_fd = icmp eq i64 %fd, -1
  %bad_cap = icmp sle i32 %cap, 0
  %bad = or i1 %bad_fd, %bad_cap
  br i1 %bad, label %ret_err, label %chk_mode

chk_mode:
  %nonblock = icmp sle i32 %timeout_ms, 0
  br i1 %nonblock, label %nb_loop, label %timed_prep

nb_loop:
  %rn = call i32 @recv(i64 %fd, ptr %buf, i32 %cap, i32 0)
  %rn_ge0 = icmp sge i32 %rn, 0
  br i1 %rn_ge0, label %nb_ok, label %nb_err
nb_ok:
  ret i32 %rn
nb_err:
  %e0 = call i32 @WSAGetLastError()
  %e0_intr = icmp eq i32 %e0, 10004
  br i1 %e0_intr, label %nb_loop, label %nb_chk_wb
nb_chk_wb:
  %e0_wb = icmp eq i32 %e0, 10035
  br i1 %e0_wb, label %ret_wb, label %ret_err

timed_prep:
  %now0 = call i64 @lml_time_monotonic_ns()
  %tms64 = zext i32 %timeout_ms to i64
  %t_ns = mul i64 %tms64, 1000000
  %deadline = add i64 %now0, %t_ns
  %fd_cnt_p = getelementptr %struct.WinFdSet, ptr %rfds, i64 0, i32 0
  %fd_arr0 = getelementptr %struct.WinFdSet, ptr %rfds, i64 0, i32 2, i64 0
  %tv0 = getelementptr %struct.WinTimeVal, ptr %tv, i64 0, i32 0
  %tv1 = getelementptr %struct.WinTimeVal, ptr %tv, i64 0, i32 1
  br label %sel_loop

sel_loop:
  %rem_ns = phi i64 [ %t_ns, %timed_prep ], [ %rem_n, %sel_retry ]
  store i32 1, ptr %fd_cnt_p, align 4
  store i64 %fd, ptr %fd_arr0, align 8
  %rem_us0 = add i64 %rem_ns, 999
  %rem_us = udiv i64 %rem_us0, 1000
  %sec64 = udiv i64 %rem_us, 1000000
  %usec64 = urem i64 %rem_us, 1000000
  %sec32 = trunc i64 %sec64 to i32
  %usec32 = trunc i64 %usec64 to i32
  store i32 %sec32, ptr %tv0, align 4
  store i32 %usec32, ptr %tv1, align 4
  %sr = call i32 @select(i32 0, ptr %rfds, ptr null, ptr null, ptr %tv)
  %s_to = icmp eq i32 %sr, 0
  br i1 %s_to, label %ret_wb, label %sel_chk_err

sel_chk_err:
  %s_neg = icmp slt i32 %sr, 0
  br i1 %s_neg, label %sel_err, label %do_recv

sel_err:
  %se = call i32 @WSAGetLastError()
  %se_intr = icmp eq i32 %se, 10004
  br i1 %se_intr, label %sel_retry, label %ret_err

do_recv:
  %tn = call i32 @recv(i64 %fd, ptr %buf, i32 %cap, i32 0)
  %t_ge0 = icmp sge i32 %tn, 0
  br i1 %t_ge0, label %t_ok, label %t_err
t_ok:
  ret i32 %tn
t_err:
  %te = call i32 @WSAGetLastError()
  %te_intr = icmp eq i32 %te, 10004
  br i1 %te_intr, label %do_recv, label %t_chk_wb
t_chk_wb:
  %te_wb = icmp eq i32 %te, 10035
  br i1 %te_wb, label %sel_retry, label %ret_err

sel_retry:
  %now1 = call i64 @lml_time_monotonic_ns()
  %expired = icmp sge i64 %now1, %deadline
  %rem_n = sub i64 %deadline, %now1
  br i1 %expired, label %ret_wb, label %sel_loop

ret_wb:
  ret i32 -1
ret_err:
  ret i32 -2
}

; API: Send all bytes with a millisecond timeout (default 50). Return 1 on success; failure can follow a partial write.
define dso_local i32 @lml_tcp_send_timeout(i64 %fd, ptr captures(none) %buf, i32 %len, i32 %timeout_ms) nounwind {
entry:
  %is_zero = icmp eq i32 %len, 0
  br i1 %is_zero, label %ret1, label %chk_args

chk_args:
  %bad_fd = icmp eq i64 %fd, -1
  %bad_len = icmp slt i32 %len, 0
  %bad = or i1 %bad_fd, %bad_len
  br i1 %bad, label %ret0, label %prep

prep:
  %use_def = icmp sle i32 %timeout_ms, 0
  %eff_ms = select i1 %use_def, i32 50, i32 %timeout_ms
  %now0 = call i64 @lml_time_monotonic_ns()
  %ms64 = zext i32 %eff_ms to i64
  %dur_ns = mul i64 %ms64, 1000000
  %deadline = add i64 %now0, %dur_ns
  br label %loop

loop:
  %off = phi i32 [ 0, %prep ], [ %off_n, %adv ], [ %off, %retry_imm ], [ %off, %retry_sleep ]
  %done = icmp sge i32 %off, %len
  br i1 %done, label %ret1, label %step

step:
  %off64 = zext i32 %off to i64
  %p = getelementptr i8, ptr %buf, i64 %off64
  %rem = sub i32 %len, %off
  %big = icmp sgt i32 %rem, 1048576
  %chunk = select i1 %big, i32 1048576, i32 %rem
  %n = call i32 @send(i64 %fd, ptr %p, i32 %chunk, i32 0)
  %pos = icmp sgt i32 %n, 0
  br i1 %pos, label %adv, label %chk_err

adv:
  %off_n = add i32 %off, %n
  br label %loop

chk_err:
  %is_z = icmp eq i32 %n, 0
  br i1 %is_z, label %ret0, label %get_err

get_err:
  %err = call i32 @WSAGetLastError()
  %is_intr = icmp eq i32 %err, 10004
  br i1 %is_intr, label %retry_imm, label %chk_wb

retry_imm:
  br label %loop

chk_wb:
  %is_wb = icmp eq i32 %err, 10035
  br i1 %is_wb, label %chk_deadline, label %ret0

chk_deadline:
  %now1 = call i64 @lml_time_monotonic_ns()
  %expired = icmp sge i64 %now1, %deadline
  br i1 %expired, label %ret0, label %retry_sleep

retry_sleep:
  call void @lml_time_sleep_ns(i64 1000000)
  br label %loop

ret1:
  ret i32 1
ret0:
  ret i32 0
}
