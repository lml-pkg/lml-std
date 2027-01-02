; lml/net (Windows backend, x64 & arm64) -- Winsock2 (ws2_32.lib) blocking TCP client.

; sockaddr_in (16 bytes): sin_family (u16=2), sin_port (u16 BE), sin_addr (u32 BE), pad (8B)
%struct.SockAddrIn = type { i16, i16, i32, i64 }

declare void @lml_cpu_relax()

declare dllimport i32 @WSAStartup(i16, ptr)
declare dllimport i64 @WSASocketW(i32, i32, i32, ptr, i32, i32)
declare dllimport i32 @WSAGetLastError()
declare dllimport i32 @ioctlsocket(i64, i32, ptr)
declare dllimport i32 @select(i32, ptr, ptr, ptr, ptr)
declare dllimport i32 @getsockopt(i64, i32, i32, ptr, ptr)
declare dllimport i32 @setsockopt(i64, i32, i32, ptr, i32)
declare dllimport i32 @connect(i64, ptr, i32)
declare dllimport i32 @send(i64, ptr, i32, i32)
declare dllimport i32 @closesocket(i64)

@g_wsa_state = internal global i32 0, align 4 ; 0=uninit, 1=initing, 2=ready, 3=failed

define internal i32 @win_wsa_ensure() nounwind {
entry:
  %wsa = alloca [512 x i8], align 8
  %st = load atomic i32, ptr @g_wsa_state acquire, align 4
  %ready = icmp eq i32 %st, 2
  br i1 %ready, label %ok, label %chk_fail
chk_fail:
  %failed = icmp eq i32 %st, 3
  br i1 %failed, label %fail, label %try_init
try_init:
  %res = cmpxchg ptr @g_wsa_state, i32 0, i32 1 acq_rel acquire, align 4
  %won = extractvalue { i32, i1 } %res, 1
  br i1 %won, label %do_init, label %spin
do_init:
  ; MAKEWORD(2, 2) = 0x0202 = 514
  %rc = call i32 @WSAStartup(i16 514, ptr %wsa)
  %is_ok = icmp eq i32 %rc, 0
  br i1 %is_ok, label %mark_ok, label %mark_fail
mark_ok:
  store atomic i32 2, ptr @g_wsa_state release, align 4
  br label %ok
mark_fail:
  store atomic i32 3, ptr @g_wsa_state release, align 4
  br label %fail
spin:
  call void @lml_cpu_relax()
  %s2 = load atomic i32, ptr @g_wsa_state acquire, align 4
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

; WSA_FLAG_OVERLAPPED | WSA_FLAG_NO_HANDLE_INHERIT, including listeners.
define hidden i64 @lml_win_open_tcp() nounwind {
entry:
  %ready = call i32 @win_wsa_ensure()
  %ok = icmp ne i32 %ready, 0
  br i1 %ok, label %open, label %fail
open:
  %sock = call i64 @WSASocketW(i32 2, i32 1, i32 6, ptr null, i32 0, i32 129)
  ret i64 %sock
fail:
  ret i64 -1
}

; API: Release the socket once; return 0 or negative errno. Do not retry with a possibly reused descriptor.
define dso_local i64 @lml_tcp_close(i64 %fd) nounwind {
entry:
  %rc = call i32 @closesocket(i64 %fd)
  %rc64 = sext i32 %rc to i64
  ret i64 %rc64
}

; API: Connect to a network-order IPv4 address and host-order port. Timeout is per operation in seconds. Returns -1 or a socket to close with tcp_close.
define dso_local i64 @lml_tcp_connect_ipv4(i32 %ip_be, i32 %port_h, i32 %timeout_seconds) nounwind {
entry:
  %offset = sub i32 %timeout_seconds, 1
  %valid = icmp ult i32 %offset, 2147483
  br i1 %valid, label %open, label %fail
open:
  %ms = mul i32 %timeout_seconds, 1000
  %fd = call i64 @lml_win_connect(i32 %ip_be, i32 %port_h, i32 %ms, i1 true)
  ret i64 %fd
fail:
  ret i64 -1
}

; Connect in nonblocking mode so the connect budget is independent of the
; kernel TCP retry policy. Only the IPv4 API returns to blocking mode.
define hidden i64 @lml_win_connect(i32 %ip_be, i32 %port_h, i32 %ms, i1 %blocking) nounwind {
entry:
  %sa = alloca %struct.SockAddrIn, align 8
  %flag = alloca i32, align 4
  %writing = alloca [65 x i64], align 8
  %except = alloca [65 x i64], align 8
  %tv = alloca [2 x i32], align 4
  %size = alloca i32, align 4
  %offset = sub i32 %port_h, 1
  %valid = icmp ult i32 %offset, 65535
  br i1 %valid, label %open, label %fail
open:
  %fd = call i64 @lml_win_open_tcp()
  %bad = icmp eq i64 %fd, -1
  br i1 %bad, label %fail, label %set
set:
  store i32 1, ptr %flag, align 4
  %ir = call i32 @ioctlsocket(i64 %fd, i32 -2147195266, ptr %flag)
  %nb = icmp eq i32 %ir, 0
  br i1 %nb, label %connect, label %close_fail
connect:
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
  %cr = call i32 @connect(i64 %fd, ptr %sa, i32 16)
  %cok = icmp eq i32 %cr, 0
  br i1 %cok, label %mode, label %pending
pending:
  %err = call i32 @WSAGetLastError()
  %in_progress = icmp eq i32 %err, 10035 ; WSAEWOULDBLOCK
  br i1 %in_progress, label %wait, label %close_fail
wait:
  ; Windows fd_set starts with a count padded to the SOCKET alignment.
  %wf = getelementptr i64, ptr %writing, i64 1
  %ef = getelementptr i64, ptr %except, i64 1
  store i64 1, ptr %writing, align 8
  store i64 1, ptr %except, align 8
  store i64 %fd, ptr %wf, align 8
  store i64 %fd, ptr %ef, align 8
  %sec = udiv i32 %ms, 1000
  %rem = urem i32 %ms, 1000
  %us = mul i32 %rem, 1000
  %frac = getelementptr i32, ptr %tv, i64 1
  store i32 %sec, ptr %tv, align 4
  store i32 %us, ptr %frac, align 4
  %n = call i32 @select(i32 0, ptr null, ptr %writing, ptr %except, ptr %tv)
  %ready = icmp sgt i32 %n, 0
  br i1 %ready, label %status, label %close_fail
status:
  store i32 4, ptr %size, align 4
  %gr = call i32 @getsockopt(i64 %fd, i32 65535, i32 4103, ptr %flag, ptr %size) ; SO_ERROR
  %got = icmp eq i32 %gr, 0
  %code = load i32, ptr %flag, align 4
  %clear = icmp eq i32 %code, 0
  %count = load i32, ptr %writing, align 4
  %written = icmp eq i32 %count, 1
  %checked = and i1 %got, %clear
  %connected = and i1 %checked, %written
  br i1 %connected, label %mode, label %close_fail
mode:
  br i1 %blocking, label %restore, label %nodelay
nodelay:
  store i32 1, ptr %flag, align 4
  %nd = call i32 @setsockopt(i64 %fd, i32 6, i32 1, ptr %flag, i32 4)
  br label %success
restore:
  store i32 0, ptr %flag, align 4
  %back = call i32 @ioctlsocket(i64 %fd, i32 -2147195266, ptr %flag)
  %restored = icmp eq i32 %back, 0
  store i32 %ms, ptr %flag, align 4
  %rc = call i32 @setsockopt(i64 %fd, i32 65535, i32 4101, ptr %flag, i32 4) ; SO_SNDTIMEO
  %timed = icmp eq i32 %rc, 0
  %ok = and i1 %restored, %timed
  br i1 %ok, label %success, label %close_fail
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
  %bad_fd = icmp eq i64 %fd, -1
  %bad_len = icmp slt i64 %len, 0
  %pos_len = icmp sgt i64 %len, 0
  %null_buf = icmp eq ptr %buf, null
  %bad_buf = and i1 %pos_len, %null_buf
  %b0 = or i1 %bad_fd, %bad_len
  %invalid = or i1 %b0, %bad_buf
  br i1 %invalid, label %fail, label %loop
loop:
  %off = phi i64 [ 0, %entry ], [ %off1, %cont ]
  %done = icmp uge i64 %off, %len
  br i1 %done, label %ok, label %step
step:
  %p = getelementptr i8, ptr %buf, i64 %off
  %rem = sub i64 %len, %off
  %big = icmp ugt i64 %rem, 1048576
  %chunk64 = select i1 %big, i64 1048576, i64 %rem
  %chunk = trunc i64 %chunk64 to i32
  %n = call i32 @send(i64 %fd, ptr %p, i32 %chunk, i32 0)
  %bad = icmp sle i32 %n, 0
  br i1 %bad, label %fail, label %cont
cont:
  %n64 = zext i32 %n to i64
  %off1 = add i64 %off, %n64
  br label %loop
ok:
  ret i32 1
fail:
  ret i32 0
}
