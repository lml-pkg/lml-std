; lml/http (Linux backend) -- Thread-safe HTTP/HTTPS client using OpenSSL 3
; and POSIX sockets. Exposes the same cross-platform API as http.ll (WinHTTP)
; plus UTF-8 native @lml_http_request_u8.

%struct.LmlByteBuf = type { ptr, i32, i32 }
; Thread-safe session container (0: SSL_CTX* handle, atomically accessed)
%struct.LmlHttpSession = type { ptr }
%struct.PollFd = type { i32, i16, i16 }
%struct.TimeVal = type { i64, i64 }
%struct.TimeSpec = type { i64, i64 }
%struct.SigSet = type { [16 x i64] }

; lml/core imports
declare ptr @memset(ptr, i32, i64)
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare i32 @lml_buf_push_cstr(ptr, ptr)
declare i32 @lml_buf_push_u32_dec(ptr, i32)
declare i32 @lml_str_len(ptr)
declare ptr @lml_utf16_to_utf8_alloc(ptr, ptr)
declare void @lml_free(ptr)

; POSIX / libc imports
declare ptr @__errno_location()
declare i32 @sigprocmask(i32, ptr, ptr)
declare i32 @sigtimedwait(ptr, ptr, ptr)
declare i32 @clock_gettime(i32, ptr)
declare i32 @getaddrinfo(ptr, ptr, ptr, ptr)
declare void @freeaddrinfo(ptr)
declare i32 @socket(i32, i32, i32)
declare i32 @connect(i32, ptr, i32)
declare i32 @close(i32)
declare i32 @poll(ptr, i64, i32)
declare i32 @fcntl(i32, i32, ...)
declare i32 @setsockopt(i32, i32, i32, ptr, i32)
declare i32 @getsockopt(i32, i32, i32, ptr, ptr)
declare i64 @send(i32, ptr, i64, i32)
declare i64 @recv(i32, ptr, i64, i32)
declare i32 @sched_yield()

; OpenSSL 3 imports
declare ptr @TLS_client_method()
declare ptr @SSL_CTX_new(ptr)
declare i32 @SSL_CTX_up_ref(ptr)
declare void @SSL_CTX_free(ptr)
declare i32 @SSL_CTX_set_default_verify_paths(ptr)
declare void @SSL_CTX_set_verify(ptr, i32, ptr)
declare i64 @SSL_CTX_ctrl(ptr, i32, i64, ptr)
declare ptr @SSL_new(ptr)
declare void @SSL_free(ptr)
declare i32 @SSL_set_fd(ptr, i32)
declare i64 @SSL_ctrl(ptr, i32, i64, ptr)
declare i32 @SSL_set1_host(ptr, ptr)
declare ptr @SSL_get0_param(ptr)
declare i32 @X509_VERIFY_PARAM_set1_ip_asc(ptr, ptr)
declare i32 @SSL_connect(ptr)
declare i32 @SSL_write(ptr, ptr, i32)
declare i32 @SSL_read(ptr, ptr, i32)
declare i32 @SSL_shutdown(ptr)
declare i32 @SSL_get_error(ptr, i32)
declare void @ERR_clear_error()

; Constants
@s_http_def_ua = private unnamed_addr constant [13 x i8] c"lml-http/0.1\00", align 1
@s_http_v11 = private unnamed_addr constant [18 x i8] c" HTTP/1.1\0D\0AHost: \00", align 1
@s_http_ua_hdr = private unnamed_addr constant [15 x i8] c"\0D\0AUser-Agent: \00", align 1
@s_http_conn_hdr = private unnamed_addr constant [49 x i8] c"\0D\0AConnection: close\0D\0AAccept-Encoding: identity\0D\0A\00", align 1
@s_http_cl_hdr = private unnamed_addr constant [17 x i8] c"Content-Length: \00", align 1
@s_http_crlf = private unnamed_addr constant [3 x i8] c"\0D\0A\00", align 1
@s_http_colon = private unnamed_addr constant [2 x i8] c":\00", align 1
@s_http_sp = private unnamed_addr constant [2 x i8] c" \00", align 1
@s_http_lbrack = private unnamed_addr constant [2 x i8] c"[\00", align 1
@s_http_rbrack = private unnamed_addr constant [2 x i8] c"]\00", align 1
@s_http_te_name = private unnamed_addr constant [18 x i8] c"transfer-encoding\00", align 1
@s_http_cl_name = private unnamed_addr constant [15 x i8] c"content-length\00", align 1
@s_http_host_name = private unnamed_addr constant [5 x i8] c"host\00", align 1
@s_http_conn_name = private unnamed_addr constant [11 x i8] c"connection\00", align 1
@s_http_chunked = private unnamed_addr constant [8 x i8] c"chunked\00", align 1
@s_http_head = private unnamed_addr constant [5 x i8] c"head\00", align 1
@s_http_post = private unnamed_addr constant [5 x i8] c"post\00", align 1
@s_http_put = private unnamed_addr constant [4 x i8] c"put\00", align 1
@s_http_patch = private unnamed_addr constant [6 x i8] c"patch\00", align 1

; RFC 9110 §5.6.2 tchar lookup table (0..127)
@c_http_tchar = private unnamed_addr constant [128 x i8] [
  i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0,
  i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0,
  i8 0, i8 1, i8 0, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0, i8 0, i8 1, i8 1, i8 0, i8 1, i8 1, i8 0,
  i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0,
  i8 0, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1,
  i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0, i8 0, i8 0, i8 1, i8 1,
  i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1,
  i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0, i8 1, i8 0, i8 1, i8 0
], align 1

; ============================================================================
; Thread-local SIGPIPE suppression (for OpenSSL BIO_s_socket write() calls)
; Does NOT mutate process-wide signal(SIGPIPE, SIG_IGN) disposition.
; Plain TCP sends use MSG_NOSIGNAL directly.
; ============================================================================

define internal i32 @http_sigpipe_enter(ptr %oldset) minsize optsize nounwind {
entry:
  %set = alloca %struct.SigSet, align 8
  %z = call ptr @memset(ptr %set, i32 0, i64 128)
  ; SIGPIPE = 13 -> bit (13 - 1) = 12 = 4096 in first u64 word on Linux x86_64 & aarch64
  %s0p = getelementptr %struct.SigSet, ptr %set, i64 0, i32 0, i64 0
  store i64 4096, ptr %s0p, align 8
  %z2 = call ptr @memset(ptr %oldset, i32 0, i64 128)
  ; SIG_BLOCK = 0
  %rc = call i32 @sigprocmask(i32 0, ptr %set, ptr %oldset)
  %o0p = getelementptr %struct.SigSet, ptr %oldset, i64 0, i32 0, i64 0
  %o0 = load i64, ptr %o0p, align 8
  %m = and i64 %o0, 4096
  %was = icmp ne i64 %m, 0
  %r = zext i1 %was to i32
  ret i32 %r
}

define internal void @http_sigpipe_leave(ptr %oldset, i32 %was_blocked) minsize optsize nounwind {
entry:
  %set = alloca %struct.SigSet, align 8
  %ts = alloca %struct.TimeSpec, align 8
  %ep = call ptr @__errno_location()
  %saved_errno = load i32, ptr %ep, align 4
  %already = icmp ne i32 %was_blocked, 0
  br i1 %already, label %restore_errno, label %drain_pipe
drain_pipe:
  %z = call ptr @memset(ptr %set, i32 0, i64 128)
  %s0p = getelementptr %struct.SigSet, ptr %set, i64 0, i32 0, i64 0
  store i64 4096, ptr %s0p, align 8
  %ts0 = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 0
  %ts1 = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 1
  store i64 0, ptr %ts0, align 8
  store i64 0, ptr %ts1, align 8
  br label %drain_loop
drain_loop:
  %wr = call i32 @sigtimedwait(ptr %set, ptr null, ptr %ts)
  %is_neg = icmp slt i32 %wr, 0
  br i1 %is_neg, label %chk_intr, label %restore_mask
chk_intr:
  %ev = load i32, ptr %ep, align 4
  %is_intr = icmp eq i32 %ev, 4 ; EINTR
  br i1 %is_intr, label %drain_loop, label %restore_mask
restore_mask:
  ; SIG_SETMASK = 2
  %rc = call i32 @sigprocmask(i32 2, ptr %oldset, ptr null)
  br label %restore_errno
restore_errno:
  store i32 %saved_errno, ptr %ep, align 4
  ret void
}

; ============================================================================
; Session Lifecycle (SSL_CTX cached with spinlock + SSL_CTX_up_ref pin)
; ============================================================================

@g_http_sess_lock = internal global i32 0, align 4

define internal void @http_sess_lock() minsize optsize nounwind {
entry:
  br label %spin
spin:
  %old = atomicrmw xchg ptr @g_http_sess_lock, i32 1 acquire, align 4
  %got = icmp eq i32 %old, 0
  br i1 %got, label %done, label %yield
yield:
  %y = call i32 @sched_yield()
  br label %spin
done:
  ret void
}

define internal void @http_sess_unlock() minsize optsize nounwind {
entry:
  store atomic i32 0, ptr @g_http_sess_lock release, align 4
  ret void
}

define dso_local void @lml_http_session_init(ptr captures(none) %sess) minsize optsize nounwind memory(argmem: write) {
entry:
  %hp = getelementptr %struct.LmlHttpSession, ptr %sess, i64 0, i32 0
  store ptr null, ptr %hp, align 8
  ret void
}

; Acquires the session's SSL_CTX*, creating one lazily if needed.
; Fails closed if SSL_CTX_set_default_verify_paths() fails.
define internal ptr @http_session_acquire(ptr captures(address_is_null) %sess, i32 %add_ref) minsize optsize nounwind {
entry:
  %s_null = icmp eq ptr %sess, null
  br i1 %s_null, label %ret_null, label %lock_read
lock_read:
  %hp = getelementptr %struct.LmlHttpSession, ptr %sess, i64 0, i32 0
  call void @http_sess_lock()
  %s0 = load ptr, ptr %hp, align 8
  %has = icmp ne ptr %s0, null
  br i1 %has, label %got_existing, label %unlock_create
got_existing:
  %want_ref = icmp ne i32 %add_ref, 0
  br i1 %want_ref, label %ref_existing, label %unlock_ret_s0
ref_existing:
  %ur0 = call i32 @SSL_CTX_up_ref(ptr %s0)
  %ur0_ok = icmp eq i32 %ur0, 1
  call void @http_sess_unlock()
  %r_ex = select i1 %ur0_ok, ptr %s0, ptr null
  ret ptr %r_ex
unlock_ret_s0:
  call void @http_sess_unlock()
  ret ptr %s0
unlock_create:
  call void @http_sess_unlock()
  %meth = call ptr @TLS_client_method()
  %ctx = call ptr @SSL_CTX_new(ptr %meth)
  %ok = icmp ne ptr %ctx, null
  br i1 %ok, label %cfg, label %fail_new
fail_new:
  call void @ERR_clear_error()
  ret ptr null
cfg:
  %vp = call i32 @SSL_CTX_set_default_verify_paths(ptr %ctx)
  %vp_ok = icmp eq i32 %vp, 1
  br i1 %vp_ok, label %cfg_min_tls, label %fail_ctx
cfg_min_tls:
  ; Pin minimum protocol version to TLS 1.2 (SSL_CTRL_SET_MIN_PROTO_VERSION=123, TLS1_2_VERSION=0x0303=771)
  %mp = call i64 @SSL_CTX_ctrl(ptr %ctx, i32 123, i64 771, ptr null)
  %mp_ok = icmp eq i64 %mp, 1
  br i1 %mp_ok, label %cfg_ok, label %fail_ctx
fail_ctx:
  call void @ERR_clear_error()
  call void @SSL_CTX_free(ptr %ctx)
  ret ptr null
cfg_ok:
  call void @SSL_CTX_set_verify(ptr %ctx, i32 1, ptr null) ; SSL_VERIFY_PEER = 1
  call void @http_sess_lock()
  %s1 = load ptr, ptr %hp, align 8
  %still_null = icmp eq ptr %s1, null
  br i1 %still_null, label %install_new, label %lost_race
install_new:
  store ptr %ctx, ptr %hp, align 8
  %want_ref2 = icmp ne i32 %add_ref, 0
  br i1 %want_ref2, label %ref_new, label %unlock_ret_new
ref_new:
  %ur1 = call i32 @SSL_CTX_up_ref(ptr %ctx)
  %ur1_ok = icmp eq i32 %ur1, 1
  call void @http_sess_unlock()
  %r_nw = select i1 %ur1_ok, ptr %ctx, ptr null
  ret ptr %r_nw
unlock_ret_new:
  call void @http_sess_unlock()
  ret ptr %ctx
lost_race:
  %want_ref3 = icmp ne i32 %add_ref, 0
  br i1 %want_ref3, label %ref_lost, label %unlock_free_lost
ref_lost:
  %ur2 = call i32 @SSL_CTX_up_ref(ptr %s1)
  %ur2_ok = icmp eq i32 %ur2, 1
  call void @http_sess_unlock()
  call void @SSL_CTX_free(ptr %ctx)
  %r_ls = select i1 %ur2_ok, ptr %s1, ptr null
  ret ptr %r_ls
unlock_free_lost:
  call void @http_sess_unlock()
  call void @SSL_CTX_free(ptr %ctx)
  ret ptr %s1
ret_null:
  ret ptr null
}

define dso_local ptr @lml_http_session_get(ptr captures(address_is_null) %sess, ptr %user_agent_w) minsize optsize nounwind {
entry:
  %ctx = call ptr @http_session_acquire(ptr %sess, i32 0)
  ret ptr %ctx
}

define dso_local void @lml_http_session_close(ptr captures(address_is_null) %sess) minsize optsize nounwind {
entry:
  %s_null = icmp eq ptr %sess, null
  br i1 %s_null, label %done, label %lock_clear
lock_clear:
  %hp = getelementptr %struct.LmlHttpSession, ptr %sess, i64 0, i32 0
  call void @http_sess_lock()
  %old = load ptr, ptr %hp, align 8
  store ptr null, ptr %hp, align 8
  call void @http_sess_unlock()
  %has = icmp ne ptr %old, null
  br i1 %has, label %do_close, label %done
do_close:
  call void @SSL_CTX_free(ptr %old)
  br label %done
done:
  ret void
}

; ============================================================================
; Internal Helpers: Input Validation (CRLF defense), Header & Chunked Parsers
; ============================================================================

define internal i8 @http_ascii_lo(i8 %c) minsize optsize nounwind memory(none) {
entry:
  %g1 = icmp uge i8 %c, 65
  %g2 = icmp ule i8 %c, 90
  %up = and i1 %g1, %g2
  %lo = add i8 %c, 32
  %r = select i1 %up, i8 %lo, i8 %c
  ret i8 %r
}

; Case-insensitive exact match of slice [buf, buf+len) against NUL-terminated cstr.
define internal i32 @http_slice_eq_icase(ptr captures(none) %buf, i32 %len, ptr captures(address_is_null) %cstr) minsize optsize nounwind memory(read) {
entry:
  %clen = call i32 @lml_str_len(ptr %cstr)
  %same_l = icmp eq i32 %len, %clen
  br i1 %same_l, label %loop, label %ret0
loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %next ]
  %done = icmp sge i32 %i, %len
  br i1 %done, label %ret1, label %cmp
cmp:
  %i64 = zext i32 %i to i64
  %bp = getelementptr i8, ptr %buf, i64 %i64
  %cp = getelementptr i8, ptr %cstr, i64 %i64
  %bc = load i8, ptr %bp, align 1
  %cc = load i8, ptr %cp, align 1
  %bl = call i8 @http_ascii_lo(i8 %bc)
  %cl = call i8 @http_ascii_lo(i8 %cc)
  %eq = icmp eq i8 %bl, %cl
  br i1 %eq, label %next, label %ret0
next:
  %i1 = add i32 %i, 1
  br label %loop
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; RFC 9110 §5.6.2 tchar predicate
define internal i1 @http_is_tchar(i8 %c) minsize optsize nounwind memory(read) {
entry:
  %ascii = icmp ult i8 %c, 128
  br i1 %ascii, label %lu, label %ret_f
lu:
  %idx = zext i8 %c to i64
  %tp = getelementptr [128 x i8], ptr @c_http_tchar, i64 0, i64 %idx
  %tv = load i8, ptr %tp, align 1
  %ok = icmp ne i8 %tv, 0
  ret i1 %ok
ret_f:
  ret i1 false
}

; Validates non-empty RFC 9110 token (1*tchar) for HTTP verb.
define internal i32 @http_valid_token_str(ptr captures(address_is_null) %s) minsize optsize nounwind memory(read) {
entry:
  %is_null = icmp eq ptr %s, null
  br i1 %is_null, label %ret0, label %chk_first
chk_first:
  %c0 = load i8, ptr %s, align 1
  %empty = icmp eq i8 %c0, 0
  br i1 %empty, label %ret0, label %loop
loop:
  %i = phi i64 [ 0, %chk_first ], [ %i1, %next ]
  %p = getelementptr i8, ptr %s, i64 %i
  %c = load i8, ptr %p, align 1
  %end = icmp eq i8 %c, 0
  br i1 %end, label %ret1, label %chk
chk:
  %ok = call i1 @http_is_tchar(i8 %c)
  br i1 %ok, label %next, label %ret0
next:
  %i1 = add i64 %i, 1
  br label %loop
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; Validates origin-form request-target (RFC 9112 §3.2.1): starts with '/', all bytes visible ASCII 0x21..0x7E.
define internal i32 @http_valid_origin_path(ptr captures(address_is_null) %s) minsize optsize nounwind memory(read) {
entry:
  %is_null = icmp eq ptr %s, null
  br i1 %is_null, label %ret0, label %chk_slash
chk_slash:
  %c0 = load i8, ptr %s, align 1
  %is_sl = icmp eq i8 %c0, 47 ; '/'
  br i1 %is_sl, label %loop, label %ret0
loop:
  %i = phi i64 [ 1, %chk_slash ], [ %i1, %next ]
  %p = getelementptr i8, ptr %s, i64 %i
  %c = load i8, ptr %p, align 1
  %end = icmp eq i8 %c, 0
  br i1 %end, label %ret1, label %chk
chk:
  %ge = icmp uge i8 %c, 33
  %le = icmp ule i8 %c, 126
  %ok = and i1 %ge, %le
  br i1 %ok, label %next, label %ret0
next:
  %i1 = add i64 %i, 1
  br label %loop
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; Validates hostname / IPv4 / bare or bracketed IPv6 literal (blocks @, /, whitespace, CTL, host:port smuggling).
define internal i32 @http_valid_host_str(ptr captures(address_is_null) %s) minsize optsize nounwind memory(read) {
entry:
  %is_null = icmp eq ptr %s, null
  br i1 %is_null, label %ret0, label %chk_first
chk_first:
  %c0 = load i8, ptr %s, align 1
  %empty = icmp eq i8 %c0, 0
  br i1 %empty, label %ret0, label %chk_brack
chk_brack:
  %is_lb = icmp eq i8 %c0, 91 ; '['
  br i1 %is_lb, label %v6_loop, label %scan_loop
v6_loop:
  %vi = phi i64 [ 1, %chk_brack ], [ %vi1, %v6_step ]
  %vcol = phi i32 [ 0, %chk_brack ], [ %vcol1, %v6_step ]
  %vp = getelementptr i8, ptr %s, i64 %vi
  %vc = load i8, ptr %vp, align 1
  %is_rb = icmp eq i8 %vc, 93 ; ']'
  br i1 %is_rb, label %v6_end, label %v6_chk
v6_chk:
  %is_d0 = icmp uge i8 %vc, 48
  %is_d9 = icmp ule i8 %vc, 57
  %is_dig = and i1 %is_d0, %is_d9
  %is_a = icmp uge i8 %vc, 97
  %is_f = icmp ule i8 %vc, 102
  %is_lo = and i1 %is_a, %is_f
  %is_A = icmp uge i8 %vc, 65
  %is_F = icmp ule i8 %vc, 70
  %is_up = and i1 %is_A, %is_F
  %is_cl = icmp eq i8 %vc, 58 ; ':'
  %is_dt = icmp eq i8 %vc, 46 ; '.'
  %h0 = or i1 %is_dig, %is_lo
  %h1 = or i1 %is_up, %is_cl
  %h2 = or i1 %h0, %h1
  %v_ok = or i1 %h2, %is_dt
  br i1 %v_ok, label %v6_step, label %ret0
v6_step:
  %add_c = zext i1 %is_cl to i32
  %vcol1 = add i32 %vcol, %add_c
  %vi1 = add i64 %vi, 1
  br label %v6_loop
v6_end:
  %after_rb = add i64 %vi, 1
  %ap = getelementptr i8, ptr %s, i64 %after_rb
  %ac = load i8, ptr %ap, align 1
  %end_nul = icmp eq i8 %ac, 0
  %has_2col = icmp sge i32 %vcol, 2
  %v6_good = and i1 %end_nul, %has_2col
  br i1 %v6_good, label %ret1, label %ret0

scan_loop:
  %i = phi i64 [ 0, %chk_brack ], [ %i1, %scan_step ]
  %col_cnt = phi i32 [ 0, %chk_brack ], [ %col_cnt1, %scan_step ]
  %non_v6 = phi i1 [ false, %chk_brack ], [ %non_v6_1, %scan_step ]
  %p = getelementptr i8, ptr %s, i64 %i
  %c = load i8, ptr %p, align 1
  %end = icmp eq i8 %c, 0
  br i1 %end, label %scan_done, label %scan_chk
scan_chk:
  %sd0 = icmp uge i8 %c, 48
  %sd9 = icmp ule i8 %c, 57
  %s_dig = and i1 %sd0, %sd9
  %sla = icmp uge i8 %c, 97
  %slz = icmp ule i8 %c, 122
  %s_lo = and i1 %sla, %slz
  %sua = icmp uge i8 %c, 65
  %suz = icmp ule i8 %c, 90
  %s_up = and i1 %sua, %suz
  %s_dt = icmp eq i8 %c, 46 ; '.'
  %s_hy = icmp eq i8 %c, 45 ; '-'
  %s_us = icmp eq i8 %c, 95 ; '_'
  %s_cl = icmp eq i8 %c, 58 ; ':'
  %a0 = or i1 %s_dig, %s_lo
  %a1 = or i1 %s_up, %s_dt
  %a2 = or i1 %s_hy, %s_us
  %a01 = or i1 %a0, %a1
  %a23 = or i1 %a2, %s_cl
  %c_ok = or i1 %a01, %a23
  br i1 %c_ok, label %scan_step, label %ret0
scan_step:
  %slf = icmp ule i8 %c, 102
  %s_hex_lo = and i1 %sla, %slf
  %suf = icmp ule i8 %c, 70
  %s_hex_up = and i1 %sua, %suf
  %is_v6_0 = or i1 %s_dig, %s_hex_lo
  %is_v6_1 = or i1 %s_hex_up, %s_cl
  %is_v6_2 = or i1 %is_v6_0, %is_v6_1
  %is_v6_ch = or i1 %is_v6_2, %s_dt
  %not_v6 = xor i1 %is_v6_ch, true
  %non_v6_1 = or i1 %non_v6, %not_v6
  %c_inc = zext i1 %s_cl to i32
  %col_cnt1 = add i32 %col_cnt, %c_inc
  %i1 = add i64 %i, 1
  br label %scan_loop
scan_done:
  %has_col = icmp sgt i32 %col_cnt, 0
  br i1 %has_col, label %chk_bare_v6, label %ret1
chk_bare_v6:
  %ge2 = icmp sge i32 %col_cnt, 2
  %all_v6 = xor i1 %non_v6, true
  %bv6_ok = and i1 %ge2, %all_v6
  br i1 %bv6_ok, label %ret1, label %ret0
ret1:
  ret i32 1
ret0:
  ret i32 0
}

define internal i1 @http_str_has_colon(ptr captures(none) %s) minsize optsize nounwind memory(read) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %p = getelementptr i8, ptr %s, i64 %i
  %c = load i8, ptr %p, align 1
  %end = icmp eq i8 %c, 0
  br i1 %end, label %ret_f, label %chk
chk:
  %is_col = icmp eq i8 %c, 58
  br i1 %is_col, label %ret_t, label %next
next:
  %i1 = add i64 %i, 1
  br label %loop
ret_t:
  ret i1 true
ret_f:
  ret i1 false
}

; Validates optional single-line header value (blocks CR/LF and CTLs except HTAB).
define internal i32 @http_valid_hdr_val(ptr captures(address_is_null) %s) minsize optsize nounwind memory(read) {
entry:
  %is_null = icmp eq ptr %s, null
  br i1 %is_null, label %ret1, label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %p = getelementptr i8, ptr %s, i64 %i
  %c = load i8, ptr %p, align 1
  %end = icmp eq i8 %c, 0
  br i1 %end, label %ret1, label %chk
chk:
  %is_tab = icmp eq i8 %c, 9
  %ge32 = icmp uge i8 %c, 32
  %ne127 = icmp ne i8 %c, 127
  %vis = and i1 %ge32, %ne127
  %ok = or i1 %is_tab, %vis
  br i1 %ok, label %next, label %ret0
next:
  %i1 = add i64 %i, 1
  br label %loop
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; Validates optional CRLF-delimited custom request headers ("Name: Value\r\n...").
; Rejects empty lines (\r\n\r\n), bare \r or \n, control bytes, non-tchar/empty header names,
; and caller-supplied Host / Content-Length / Transfer-Encoding / Connection headers.
define internal i32 @http_validate_headers(ptr captures(address_is_null) %hdrs) minsize optsize nounwind memory(read) {
entry:
  %is_null = icmp eq ptr %hdrs, null
  br i1 %is_null, label %ret1, label %line_start
line_start:
  %pos = phi i64 [ 0, %entry ], [ %next_line, %after_crlf ]
  %p0 = getelementptr i8, ptr %hdrs, i64 %pos
  %c0 = load i8, ptr %p0, align 1
  %at_nul = icmp eq i8 %c0, 0
  br i1 %at_nul, label %ret1, label %scan_name
scan_name:
  %ni = phi i64 [ %pos, %line_start ], [ %ni1, %name_step ]
  %np = getelementptr i8, ptr %hdrs, i64 %ni
  %nc = load i8, ptr %np, align 1
  %is_col = icmp eq i8 %nc, 58 ; ':'
  br i1 %is_col, label %got_colon, label %chk_name_ch
chk_name_ch:
  %nok = call i1 @http_is_tchar(i8 %nc)
  br i1 %nok, label %name_step, label %ret0
name_step:
  %ni1 = add i64 %ni, 1
  br label %scan_name
got_colon:
  %nlen = sub i64 %ni, %pos
  %has_name = icmp sgt i64 %nlen, 0
  br i1 %has_name, label %chk_forb_len, label %ret0
chk_forb_len:
  %short_n = icmp sle i64 %nlen, 32
  br i1 %short_n, label %chk_forbidden, label %scan_val_init
chk_forbidden:
  %nlen32 = trunc i64 %nlen to i32
  %m_host = call i32 @http_slice_eq_icase(ptr %p0, i32 %nlen32, ptr @s_http_host_name)
  %m_cl = call i32 @http_slice_eq_icase(ptr %p0, i32 %nlen32, ptr @s_http_cl_name)
  %m_te = call i32 @http_slice_eq_icase(ptr %p0, i32 %nlen32, ptr @s_http_te_name)
  %m_cn = call i32 @http_slice_eq_icase(ptr %p0, i32 %nlen32, ptr @s_http_conn_name)
  %f01 = or i32 %m_host, %m_cl
  %f23 = or i32 %m_te, %m_cn
  %forb = or i32 %f01, %f23
  %is_forb = icmp ne i32 %forb, 0
  br i1 %is_forb, label %ret0, label %scan_val_init
scan_val_init:
  %v0 = add i64 %ni, 1
  br label %scan_val
scan_val:
  %vi = phi i64 [ %v0, %scan_val_init ], [ %vi1, %val_step ]
  %vp = getelementptr i8, ptr %hdrs, i64 %vi
  %vc = load i8, ptr %vp, align 1
  %v_nul = icmp eq i8 %vc, 0
  br i1 %v_nul, label %ret1, label %chk_v_cr
chk_v_cr:
  %v_cr = icmp eq i8 %vc, 13
  br i1 %v_cr, label %chk_v_lf, label %chk_v_ch
chk_v_lf:
  %vi_p1 = add i64 %vi, 1
  %vlp = getelementptr i8, ptr %hdrs, i64 %vi_p1
  %vlc = load i8, ptr %vlp, align 1
  %is_lf = icmp eq i8 %vlc, 10
  br i1 %is_lf, label %after_crlf, label %ret0
after_crlf:
  %next_line = add i64 %vi, 2
  br label %line_start
chk_v_ch:
  %v_tab = icmp eq i8 %vc, 9
  %v_ge32 = icmp uge i8 %vc, 32
  %v_ne127 = icmp ne i8 %vc, 127
  %v_vis = and i1 %v_ge32, %v_ne127
  %v_ok = or i1 %v_tab, %v_vis
  br i1 %v_ok, label %val_step, label %ret0
val_step:
  %vi1 = add i64 %vi, 1
  br label %scan_val
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; Finds "\r\n\r\n" in [buf, buf+len). Returns offset of first '\r' or -1.
define internal i32 @http_find_hdr_end(ptr captures(none) %buf, i32 %len) minsize optsize nounwind memory(read) {
entry:
  %small = icmp slt i32 %len, 4
  br i1 %small, label %not_found, label %prep
prep:
  %lim = sub i32 %len, 3
  br label %loop
loop:
  %i = phi i32 [ 0, %prep ], [ %i1, %next ]
  %done = icmp sge i32 %i, %lim
  br i1 %done, label %not_found, label %chk
chk:
  %i64 = zext i32 %i to i64
  %p0 = getelementptr i8, ptr %buf, i64 %i64
  %b0 = load i8, ptr %p0, align 1
  %c0 = icmp eq i8 %b0, 13
  br i1 %c0, label %chk1, label %next
chk1:
  %p1 = getelementptr i8, ptr %p0, i64 1
  %p2 = getelementptr i8, ptr %p0, i64 2
  %p3 = getelementptr i8, ptr %p0, i64 3
  %b1 = load i8, ptr %p1, align 1
  %b2 = load i8, ptr %p2, align 1
  %b3 = load i8, ptr %p3, align 1
  %m1 = icmp eq i8 %b1, 10
  %m2 = icmp eq i8 %b2, 13
  %m3 = icmp eq i8 %b3, 10
  %m12 = and i1 %m1, %m2
  %all = and i1 %m12, %m3
  br i1 %all, label %found, label %next
next:
  %i1 = add i32 %i, 1
  br label %loop
found:
  ret i32 %i
not_found:
  ret i32 -1
}

; Parses HTTP status code from "HTTP/1.x NNN ...". Returns 100..599 or 0 if invalid.
define internal i32 @http_parse_status(ptr captures(none) %buf, i32 %hdr_end) minsize optsize nounwind memory(read) {
entry:
  ; Require at least "HTTP/1.x NNN" (12 bytes)
  %short = icmp slt i32 %hdr_end, 12
  br i1 %short, label %ret0, label %chk_prefix
chk_prefix:
  %b0 = load i8, ptr %buf, align 1
  %p1 = getelementptr i8, ptr %buf, i64 1
  %p2 = getelementptr i8, ptr %buf, i64 2
  %p3 = getelementptr i8, ptr %buf, i64 3
  %p4 = getelementptr i8, ptr %buf, i64 4
  %p5 = getelementptr i8, ptr %buf, i64 5
  %p6 = getelementptr i8, ptr %buf, i64 6
  %p7 = getelementptr i8, ptr %buf, i64 7
  %p8 = getelementptr i8, ptr %buf, i64 8
  %b1 = load i8, ptr %p1, align 1
  %b2 = load i8, ptr %p2, align 1
  %b3 = load i8, ptr %p3, align 1
  %b4 = load i8, ptr %p4, align 1
  %b5 = load i8, ptr %p5, align 1
  %b6 = load i8, ptr %p6, align 1
  %b7 = load i8, ptr %p7, align 1
  %b8 = load i8, ptr %p8, align 1
  %m0 = icmp eq i8 %b0, 72 ; 'H'
  %m1 = icmp eq i8 %b1, 84 ; 'T'
  %m2 = icmp eq i8 %b2, 84 ; 'T'
  %m3 = icmp eq i8 %b3, 80 ; 'P'
  %m4 = icmp eq i8 %b4, 47 ; '/'
  %m5 = icmp eq i8 %b5, 49 ; '1'
  %m6 = icmp eq i8 %b6, 46 ; '.'
  %m7a = icmp uge i8 %b7, 48
  %m7b = icmp ule i8 %b7, 57
  %m7 = and i1 %m7a, %m7b
  %m8 = icmp eq i8 %b8, 32 ; ' '
  %a01 = and i1 %m0, %m1
  %a23 = and i1 %m2, %m3
  %a45 = and i1 %m4, %m5
  %a67 = and i1 %m6, %m7
  %a03 = and i1 %a01, %a23
  %a47 = and i1 %a45, %a67
  %a07 = and i1 %a03, %a47
  %pfx_ok = and i1 %a07, %m8
  br i1 %pfx_ok, label %parse_digits, label %ret0
parse_digits:
  %p9 = getelementptr i8, ptr %buf, i64 9
  %p10 = getelementptr i8, ptr %buf, i64 10
  %p11 = getelementptr i8, ptr %buf, i64 11
  %d0 = load i8, ptr %p9, align 1
  %d1 = load i8, ptr %p10, align 1
  %d2 = load i8, ptr %p11, align 1
  %g0a = icmp uge i8 %d0, 49 ; '1'..'5' (100..599 only)
  %g0b = icmp ule i8 %d0, 53
  %g1a = icmp uge i8 %d1, 48
  %g1b = icmp ule i8 %d1, 57
  %g2a = icmp uge i8 %d2, 48
  %g2b = icmp ule i8 %d2, 57
  %ok0 = and i1 %g0a, %g0b
  %ok1 = and i1 %g1a, %g1b
  %ok2 = and i1 %g2a, %g2b
  %ok01 = and i1 %ok0, %ok1
  %digs_ok = and i1 %ok01, %ok2
  br i1 %digs_ok, label %chk_term, label %ret0
chk_term:
  %has_12 = icmp sgt i32 %hdr_end, 12
  br i1 %has_12, label %chk_c12, label %calc_val
chk_c12:
  %p12 = getelementptr i8, ptr %buf, i64 12
  %c12 = load i8, ptr %p12, align 1
  %is_sp = icmp eq i8 %c12, 32
  %is_cr = icmp eq i8 %c12, 13
  %t_ok = or i1 %is_sp, %is_cr
  br i1 %t_ok, label %calc_val, label %ret0
calc_val:
  %v0_8 = sub i8 %d0, 48
  %v1_8 = sub i8 %d1, 48
  %v2_8 = sub i8 %d2, 48
  %v0 = zext i8 %v0_8 to i32
  %v1 = zext i8 %v1_8 to i32
  %v2 = zext i8 %v2_8 to i32
  %h = mul i32 %v0, 100
  %t = mul i32 %v1, 10
  %ht = add i32 %h, %t
  %code = add i32 %ht, %v2
  ret i32 %code
ret0:
  ret i32 0
}

; Parses strict decimal Content-Length from trimmed slice [val, val+vlen).
; Returns parsed non-negative i32 (<= 67108864) or -1 on error/overflow.
define internal i32 @http_parse_cl_val(ptr captures(none) %val, i32 %vlen) minsize optsize nounwind memory(read) {
entry:
  %empty = icmp sle i32 %vlen, 0
  br i1 %empty, label %fail, label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %step ]
  %acc = phi i64 [ 0, %entry ], [ %acc1, %step ]
  %done = icmp sge i32 %i, %vlen
  br i1 %done, label %ok, label %chk
chk:
  %i64 = zext i32 %i to i64
  %p = getelementptr i8, ptr %val, i64 %i64
  %c = load i8, ptr %p, align 1
  %ge0 = icmp uge i8 %c, 48
  %le9 = icmp ule i8 %c, 57
  %dig = and i1 %ge0, %le9
  br i1 %dig, label %acc_step, label %fail
acc_step:
  %d8 = sub i8 %c, 48
  %d64 = zext i8 %d8 to i64
  %a10 = mul i64 %acc, 10
  %acc1 = add i64 %a10, %d64
  %too_big = icmp sgt i64 %acc1, 67108864 ; 64 MiB cap
  br i1 %too_big, label %fail, label %step
step:
  %i1 = add i32 %i, 1
  br label %loop
ok:
  %res = trunc i64 %acc to i32
  ret i32 %res
fail:
  ret i32 -1
}

; Strict RFC 9112 response header parser over [hdr, hdr+hdr_len) (up to first '\r' of '\r\n\r\n').
; Enforces strict CRLF line endings (no bare \r/\n or empty lines), non-empty tchar field names
; (no obs-fold or whitespace before ':'), strict sole "chunked" Transfer-Encoding (rejects
; non-chunked/multi-coding/duplicate TE), and rejects Transfer-Encoding + Content-Length together.
; Returns 1 on valid headers, 0 on any violation.
define internal i32 @http_parse_headers(ptr captures(none) %hdr, i32 %hdr_len, ptr captures(none) %out_chunked, ptr captures(none) %out_has_cl, ptr captures(none) %out_cl) minsize optsize nounwind {
entry:
  %had_te = alloca i32, align 4
  store i32 0, ptr %had_te, align 4
  store i32 0, ptr %out_chunked, align 4
  store i32 0, ptr %out_has_cl, align 4
  store i32 0, ptr %out_cl, align 4
  ; Scan status line strictly up to CRLF (or hdr_len if no header lines follow)
  br label %skip_status
skip_status:
  %s = phi i32 [ 0, %entry ], [ %s1, %skip_status_next ]
  %s_end = icmp sge i32 %s, %hdr_len
  br i1 %s_end, label %ret1, label %skip_status_chk
skip_status_chk:
  %s64 = zext i32 %s to i64
  %sp = getelementptr i8, ptr %hdr, i64 %s64
  %sc = load i8, ptr %sp, align 1
  %is_cr_s = icmp eq i8 %sc, 13
  br i1 %is_cr_s, label %st_chk_lf, label %st_chk_bad
st_chk_bad:
  %is_lf_s = icmp eq i8 %sc, 10
  %is_nul_s = icmp eq i8 %sc, 0
  %bad_s = or i1 %is_lf_s, %is_nul_s
  br i1 %bad_s, label %ret0, label %skip_status_next
st_chk_lf:
  %sp1 = add i32 %s, 1
  %has_sp1 = icmp slt i32 %sp1, %hdr_len
  br i1 %has_sp1, label %st_rd_lf, label %ret0
st_rd_lf:
  %sp1_64 = zext i32 %sp1 to i64
  %slf_p = getelementptr i8, ptr %hdr, i64 %sp1_64
  %slf_c = load i8, ptr %slf_p, align 1
  %st_is_lf = icmp eq i8 %slf_c, 10
  br i1 %st_is_lf, label %hdr_lines_start, label %ret0
skip_status_next:
  %s1 = add i32 %s, 1
  br label %skip_status
hdr_lines_start:
  %first_l = add i32 %s, 2
  br label %line_loop
line_loop:
  %ls = phi i32 [ %first_l, %hdr_lines_start ], [ %next_ls, %line_next ]
  %at_end = icmp sge i32 %ls, %hdr_len
  br i1 %at_end, label %chk_te_cl_final, label %find_eol
find_eol:
  %e = phi i32 [ %ls, %line_loop ], [ %e1, %eol_next ]
  %e_end = icmp sge i32 %e, %hdr_len
  br i1 %e_end, label %have_last_line, label %eol_chk
eol_chk:
  %e64 = zext i32 %e to i64
  %ep = getelementptr i8, ptr %hdr, i64 %e64
  %ec = load i8, ptr %ep, align 1
  %e_cr = icmp eq i8 %ec, 13
  br i1 %e_cr, label %eol_chk_lf, label %eol_chk_lf_bare
eol_chk_lf_bare:
  %e_lf = icmp eq i8 %ec, 10
  br i1 %e_lf, label %ret0, label %eol_next
eol_chk_lf:
  %ep1 = add i32 %e, 1
  %has_ep1 = icmp slt i32 %ep1, %hdr_len
  br i1 %has_ep1, label %eol_rd_lf, label %ret0
eol_rd_lf:
  %ep1_64 = zext i32 %ep1 to i64
  %elf_p = getelementptr i8, ptr %hdr, i64 %ep1_64
  %elf_c = load i8, ptr %elf_p, align 1
  %elf_ok = icmp eq i8 %elf_c, 10
  br i1 %elf_ok, label %have_crlf_line, label %ret0
eol_next:
  %e1 = add i32 %e, 1
  br label %find_eol
have_crlf_line:
  %next_ls_crlf = add i32 %e, 2
  br label %have_line
have_last_line:
  br label %have_line
have_line:
  %le = phi i32 [ %e, %have_crlf_line ], [ %hdr_len, %have_last_line ]
  %next_ls = phi i32 [ %next_ls_crlf, %have_crlf_line ], [ %hdr_len, %have_last_line ]
  ; Reject empty line inside header block
  %empty_l = icmp sle i32 %le, %ls
  br i1 %empty_l, label %ret0, label %find_col
find_col:
  %col = phi i32 [ %ls, %have_line ], [ %col1, %col_next ]
  %col_end = icmp sge i32 %col, %le
  br i1 %col_end, label %ret0, label %col_chk
col_chk:
  %c64 = zext i32 %col to i64
  %cp = getelementptr i8, ptr %hdr, i64 %c64
  %cc = load i8, ptr %cp, align 1
  %is_c = icmp eq i8 %cc, 58 ; ':'
  br i1 %is_c, label %got_col, label %chk_name_tchar
chk_name_tchar:
  ; Reject obs-fold (leading SP/HTAB), whitespace before ':', CTLs, and non-tchar delimiters
  %is_tc = call i1 @http_is_tchar(i8 %cc)
  br i1 %is_tc, label %col_next, label %ret0
col_next:
  %col1 = add i32 %col, 1
  br label %find_col
got_col:
  %nlen = sub i32 %col, %ls
  %has_n = icmp sgt i32 %nlen, 0
  br i1 %has_n, label %val_chk_init, label %ret0
val_chk_init:
  ; Validate all bytes in field-value [col+1, le): HTAB(9) or >= 32 && != 127 (no NUL/CTL)
  %vs0 = add i32 %col, 1
  br label %val_chk_loop
val_chk_loop:
  %vi = phi i32 [ %vs0, %val_chk_init ], [ %vi1, %val_chk_next ]
  %vi_end = icmp sge i32 %vi, %le
  br i1 %vi_end, label %trim_l, label %val_chk_byte
val_chk_byte:
  %vi64 = zext i32 %vi to i64
  %vip = getelementptr i8, ptr %hdr, i64 %vi64
  %vic = load i8, ptr %vip, align 1
  %v_tab = icmp eq i8 %vic, 9
  %v_ge32 = icmp uge i8 %vic, 32
  %v_ne127 = icmp ne i8 %vic, 127
  %v_vis = and i1 %v_ge32, %v_ne127
  %v_ok = or i1 %v_tab, %v_vis
  br i1 %v_ok, label %val_chk_next, label %ret0
val_chk_next:
  %vi1 = add i32 %vi, 1
  br label %val_chk_loop
trim_l:
  %vs = phi i32 [ %vs0, %val_chk_loop ], [ %vs1, %trim_l_step ]
  %tl_end = icmp sge i32 %vs, %le
  br i1 %tl_end, label %trim_r, label %trim_l_chk
trim_l_chk:
  %vs64 = zext i32 %vs to i64
  %vsp = getelementptr i8, ptr %hdr, i64 %vs64
  %vsc = load i8, ptr %vsp, align 1
  %vl_sp = icmp eq i8 %vsc, 32
  %vl_tb = icmp eq i8 %vsc, 9
  %vl_ws = or i1 %vl_sp, %vl_tb
  br i1 %vl_ws, label %trim_l_step, label %trim_r
trim_l_step:
  %vs1 = add i32 %vs, 1
  br label %trim_l
trim_r:
  %ve = phi i32 [ %le, %trim_l ], [ %le, %trim_l_chk ], [ %ve1, %trim_r_step ]
  %tr_end = icmp sle i32 %ve, %vs
  br i1 %tr_end, label %match_hdr, label %trim_r_chk
trim_r_chk:
  %ve1 = sub i32 %ve, 1
  %ve64 = zext i32 %ve1 to i64
  %vep = getelementptr i8, ptr %hdr, i64 %ve64
  %vec = load i8, ptr %vep, align 1
  %vr_sp = icmp eq i8 %vec, 32
  %vr_tb = icmp eq i8 %vec, 9
  %vr_ws = or i1 %vr_sp, %vr_tb
  br i1 %vr_ws, label %trim_r_step, label %match_hdr
trim_r_step:
  br label %trim_r
match_hdr:
  %ls64 = zext i32 %ls to i64
  %np = getelementptr i8, ptr %hdr, i64 %ls64
  %vlen = sub i32 %ve, %vs
  %vs64b = zext i32 %vs to i64
  %vp = getelementptr i8, ptr %hdr, i64 %vs64b
  %is_te = call i32 @http_slice_eq_icase(ptr %np, i32 %nlen, ptr @s_http_te_name)
  %te_b = icmp ne i32 %is_te, 0
  br i1 %te_b, label %do_te, label %chk_cl
do_te:
  ; Reject duplicate Transfer-Encoding headers or any value other than exact sole "chunked"
  %prev_te = load i32, ptr %had_te, align 4
  %dup_te = icmp ne i32 %prev_te, 0
  br i1 %dup_te, label %ret0, label %chk_exact_chunked
chk_exact_chunked:
  store i32 1, ptr %had_te, align 4
  %exact_ch = call i32 @http_slice_eq_icase(ptr %vp, i32 %vlen, ptr @s_http_chunked)
  %ch_ok = icmp ne i32 %exact_ch, 0
  br i1 %ch_ok, label %set_ch, label %ret0
set_ch:
  store i32 1, ptr %out_chunked, align 4
  br label %line_next
chk_cl:
  %is_cl = call i32 @http_slice_eq_icase(ptr %np, i32 %nlen, ptr @s_http_cl_name)
  %cl_b = icmp ne i32 %is_cl, 0
  br i1 %cl_b, label %do_cl, label %line_next
do_cl:
  %clv = call i32 @http_parse_cl_val(ptr %vp, i32 %vlen)
  %cl_bad = icmp slt i32 %clv, 0
  br i1 %cl_bad, label %ret0, label %chk_dup_cl
chk_dup_cl:
  %prev_has = load i32, ptr %out_has_cl, align 4
  %had_cl = icmp ne i32 %prev_has, 0
  br i1 %had_cl, label %cmp_dup_cl, label %store_cl
cmp_dup_cl:
  %prev_cl = load i32, ptr %out_cl, align 4
  %cl_same = icmp eq i32 %prev_cl, %clv
  br i1 %cl_same, label %line_next, label %ret0
store_cl:
  store i32 1, ptr %out_has_cl, align 4
  store i32 %clv, ptr %out_cl, align 4
  br label %line_next
line_next:
  br label %line_loop
chk_te_cl_final:
  ; RFC 9112 §6.3: reject responses containing BOTH Transfer-Encoding and Content-Length
  %f_te = load i32, ptr %had_te, align 4
  %f_cl = load i32, ptr %out_has_cl, align 4
  %both_te_cl = and i32 %f_te, %f_cl
  %has_both = icmp ne i32 %both_te_cl, 0
  br i1 %has_both, label %ret0, label %ret1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; Incremental RFC 9112 §7.1 chunked-body completion scanner (O(N) total across reads).
; Advances *io_pos past each completed chunk/trailer line; *io_in_tr becomes 1 after 0-chunk.
; Returns: 1 = complete terminating 0-chunk + trailers + CRLF at exact slen,
;          0 = valid prefix needing more bytes,
;         -1 = malformed framing or trailing garbage after terminator.
define internal i32 @http_chunked_scan(ptr captures(none) %src, i32 %slen, ptr captures(none) %io_pos, ptr captures(none) %io_in_tr) minsize optsize nounwind {
entry:
  %in_tr0 = load i32, ptr %io_in_tr, align 4
  %is_tr0 = icmp ne i32 %in_tr0, 0
  %pos0 = load i32, ptr %io_pos, align 4
  br i1 %is_tr0, label %scan_trailers, label %chunk_loop

chunk_loop:
  %pos = phi i32 [ %pos0, %entry ], [ %pos_next, %after_chunk ]
  store i32 %pos, ptr %io_pos, align 4
  %at_end = icmp sge i32 %pos, %slen
  br i1 %at_end, label %ret_need, label %parse_sz
parse_sz:
  %p = phi i32 [ %pos, %chunk_loop ], [ %p1, %sz_acc ]
  %sz = phi i32 [ 0, %chunk_loop ], [ %nsz, %sz_acc ]
  %got_dig = phi i32 [ 0, %chunk_loop ], [ 1, %sz_acc ]
  %pe = icmp sge i32 %p, %slen
  br i1 %pe, label %ret_need, label %sz_rd
sz_rd:
  %p64 = zext i32 %p to i64
  %cp = getelementptr i8, ptr %src, i64 %p64
  %c = load i8, ptr %cp, align 1
  %is_d0 = icmp uge i8 %c, 48
  %is_d9 = icmp ule i8 %c, 57
  %is_dec = and i1 %is_d0, %is_d9
  br i1 %is_dec, label %d_dec, label %chk_lo
d_dec:
  %v_d = sub i8 %c, 48
  %v_d32 = zext i8 %v_d to i32
  br label %sz_step
chk_lo:
  %is_la = icmp uge i8 %c, 97
  %is_lf = icmp ule i8 %c, 102
  %is_lo = and i1 %is_la, %is_lf
  br i1 %is_lo, label %d_lo, label %chk_up
d_lo:
  %v_l0 = sub i8 %c, 87
  %v_l32 = zext i8 %v_l0 to i32
  br label %sz_step
chk_up:
  %is_ua = icmp uge i8 %c, 65
  %is_uf = icmp ule i8 %c, 70
  %is_up = and i1 %is_ua, %is_uf
  br i1 %is_up, label %d_up, label %after_hex
d_up:
  %v_u0 = sub i8 %c, 55
  %v_u32 = zext i8 %v_u0 to i32
  br label %sz_step
sz_step:
  %hv = phi i32 [ %v_d32, %d_dec ], [ %v_l32, %d_lo ], [ %v_u32, %d_up ]
  %ovf = icmp ugt i32 %sz, 67108863
  br i1 %ovf, label %ret_bad, label %sz_acc
sz_acc:
  %sh = shl i32 %sz, 4
  %nsz = or i32 %sh, %hv
  %p1 = add i32 %p, 1
  br label %parse_sz
after_hex:
  %has_d = icmp ne i32 %got_dig, 0
  br i1 %has_d, label %skip_bws, label %ret_bad
skip_bws:
  %q = phi i32 [ %p, %after_hex ], [ %q1, %bws_step ]
  %qe = icmp sge i32 %q, %slen
  br i1 %qe, label %ret_need, label %bws_chk
bws_chk:
  %q64 = zext i32 %q to i64
  %qp = getelementptr i8, ptr %src, i64 %q64
  %qc = load i8, ptr %qp, align 1
  %q_sp = icmp eq i8 %qc, 32
  %q_tb = icmp eq i8 %qc, 9
  %q_ws = or i1 %q_sp, %q_tb
  br i1 %q_ws, label %bws_step, label %chk_ext_or_cr
bws_step:
  %q1 = add i32 %q, 1
  br label %skip_bws
chk_ext_or_cr:
  %is_cr0 = icmp eq i8 %qc, 13
  br i1 %is_cr0, label %verify_hdr_lf, label %chk_semi
chk_semi:
  %is_semi = icmp eq i8 %qc, 59
  br i1 %is_semi, label %ext_init, label %ret_bad
ext_init:
  %ex0 = add i32 %q, 1
  br label %ext_loop
ext_loop:
  %ex = phi i32 [ %ex0, %ext_init ], [ %ex1, %ext_step ]
  %ex_end = icmp sge i32 %ex, %slen
  br i1 %ex_end, label %ret_need, label %ext_chk
ext_chk:
  %ex64 = zext i32 %ex to i64
  %exp = getelementptr i8, ptr %src, i64 %ex64
  %exc = load i8, ptr %exp, align 1
  %ex_cr = icmp eq i8 %exc, 13
  br i1 %ex_cr, label %verify_hdr_lf, label %ext_valid
ext_valid:
  %ex_tab = icmp eq i8 %exc, 9
  %ex_ge32 = icmp uge i8 %exc, 32
  %ex_ne127 = icmp ne i8 %exc, 127
  %ex_vis = and i1 %ex_ge32, %ex_ne127
  %ex_ok = or i1 %ex_tab, %ex_vis
  br i1 %ex_ok, label %ext_step, label %ret_bad
ext_step:
  %ex1 = add i32 %ex, 1
  br label %ext_loop
verify_hdr_lf:
  %cr_pos = phi i32 [ %q, %chk_ext_or_cr ], [ %ex, %ext_chk ]
  %lf_pos = add i32 %cr_pos, 1
  %lf_ok = icmp slt i32 %lf_pos, %slen
  br i1 %lf_ok, label %chk_hdr_lf_byte, label %ret_need
chk_hdr_lf_byte:
  %lfp64 = zext i32 %lf_pos to i64
  %lfp = getelementptr i8, ptr %src, i64 %lfp64
  %lfc = load i8, ptr %lfp, align 1
  %is_hlf = icmp eq i8 %lfc, 10
  br i1 %is_hlf, label %have_data, label %ret_bad
have_data:
  %data_off = add i32 %lf_pos, 1
  %is_zero = icmp eq i32 %sz, 0
  br i1 %is_zero, label %enter_trailers, label %chk_chunk_data
enter_trailers:
  store i32 1, ptr %io_in_tr, align 4
  br label %scan_trailers
chk_chunk_data:
  %rem = sub i32 %slen, %data_off
  %need_c = add i32 %sz, 2
  %need_more = icmp slt i32 %rem, %need_c
  br i1 %need_more, label %ret_need, label %chk_data_crlf
chk_data_crlf:
  %after = add i32 %data_off, %sz
  %a64 = zext i32 %after to i64
  %ap = getelementptr i8, ptr %src, i64 %a64
  %ap1 = getelementptr i8, ptr %ap, i64 1
  %ac0 = load i8, ptr %ap, align 1
  %ac1 = load i8, ptr %ap1, align 1
  %d_cr = icmp eq i8 %ac0, 13
  %d_lf = icmp eq i8 %ac1, 10
  %d_crlf = and i1 %d_cr, %d_lf
  br i1 %d_crlf, label %after_chunk, label %ret_bad
after_chunk:
  %pos_next = add i32 %after, 2
  br label %chunk_loop

scan_trailers:
  %tpos = phi i32 [ %pos0, %entry ], [ %data_off, %enter_trailers ], [ %t_next, %tr_line_done ]
  store i32 %tpos, ptr %io_pos, align 4
  %t_rem = sub i32 %slen, %tpos
  %t_has2 = icmp sge i32 %t_rem, 2
  br i1 %t_has2, label %tr_chk_end, label %ret_need
tr_chk_end:
  %tp64 = zext i32 %tpos to i64
  %tp0 = getelementptr i8, ptr %src, i64 %tp64
  %tp1 = getelementptr i8, ptr %tp0, i64 1
  %tc0 = load i8, ptr %tp0, align 1
  %tc1 = load i8, ptr %tp1, align 1
  %t_cr = icmp eq i8 %tc0, 13
  %t_lf = icmp eq i8 %tc1, 10
  %t_empty = and i1 %t_cr, %t_lf
  br i1 %t_empty, label %tr_finish, label %tr_scan_name
tr_finish:
  %end_pos = add i32 %tpos, 2
  %at_eof = icmp eq i32 %end_pos, %slen
  br i1 %at_eof, label %ret_done, label %ret_bad
tr_scan_name:
  ; Require non-empty tchar+ trailer field-name followed by ':'
  %tni = phi i32 [ %tpos, %tr_chk_end ], [ %tni1, %tr_name_step ]
  %tni_end = icmp sge i32 %tni, %slen
  br i1 %tni_end, label %ret_need, label %tr_name_ch
tr_name_ch:
  %tni64 = zext i32 %tni to i64
  %tnip = getelementptr i8, ptr %src, i64 %tni64
  %tnic = load i8, ptr %tnip, align 1
  %is_tcol = icmp eq i8 %tnic, 58 ; ':'
  br i1 %is_tcol, label %tr_got_col, label %tr_chk_tchar
tr_chk_tchar:
  %t_tc = call i1 @http_is_tchar(i8 %tnic)
  br i1 %t_tc, label %tr_name_step, label %ret_bad
tr_name_step:
  %tni1 = add i32 %tni, 1
  br label %tr_scan_name
tr_got_col:
  %tnlen = sub i32 %tni, %tpos
  %has_tn = icmp sgt i32 %tnlen, 0
  br i1 %has_tn, label %tr_val_init, label %ret_bad
tr_val_init:
  %tv0 = add i32 %tni, 1
  br label %tr_scan_val
tr_scan_val:
  %ti = phi i32 [ %tv0, %tr_val_init ], [ %ti1, %tr_step ]
  %ti_end = icmp sge i32 %ti, %slen
  br i1 %ti_end, label %ret_need, label %tr_ch
tr_ch:
  %ti64 = zext i32 %ti to i64
  %tip = getelementptr i8, ptr %src, i64 %ti64
  %tic = load i8, ptr %tip, align 1
  %ti_cr = icmp eq i8 %tic, 13
  br i1 %ti_cr, label %tr_chk_lf, label %tr_valid
tr_valid:
  %ti_tab = icmp eq i8 %tic, 9
  %ti_ge32 = icmp uge i8 %tic, 32
  %ti_ne127 = icmp ne i8 %tic, 127
  %ti_vis = and i1 %ti_ge32, %ti_ne127
  %ti_ok = or i1 %ti_tab, %ti_vis
  br i1 %ti_ok, label %tr_step, label %ret_bad
tr_step:
  %ti1 = add i32 %ti, 1
  br label %tr_scan_val
tr_chk_lf:
  %tlf_i = add i32 %ti, 1
  %tlf_in = icmp slt i32 %tlf_i, %slen
  br i1 %tlf_in, label %tr_lf_b, label %ret_need
tr_lf_b:
  %tlf64 = zext i32 %tlf_i to i64
  %tlfp = getelementptr i8, ptr %src, i64 %tlf64
  %tlfc = load i8, ptr %tlfp, align 1
  %tlf_ok = icmp eq i8 %tlfc, 10
  br i1 %tlf_ok, label %tr_line_done, label %ret_bad
tr_line_done:
  %t_next = add i32 %tlf_i, 1
  br label %scan_trailers

ret_done:
  ret i32 1
ret_need:
  ret i32 0
ret_bad:
  ret i32 -1
}

; Decodes strict RFC 9112 §7.1 Transfer-Encoding: chunked payload into out_body.
; Requires 1*HEXDIG [BWS][;chunk-ext] CRLF, strict CRLF after each chunk,
; and valid tchar+':' trailer-section + terminating CRLF after 0-chunk with no trailing garbage.
; Rolls back out_body->len (+ NUL terminator) on any error.
; Returns 1 on valid terminating 0-chunk, 0 on malformed/truncated/overflow, -1 on OOM.
define internal i32 @http_decode_chunked(ptr %src, i32 %slen, ptr %out_body) minsize optsize nounwind {
entry:
  %ob_lenp = getelementptr %struct.LmlByteBuf, ptr %out_body, i64 0, i32 1
  %saved_len = load i32, ptr %ob_lenp, align 4
  br label %chunk_loop
chunk_loop:
  %pos = phi i32 [ 0, %entry ], [ %pos_next, %after_chunk ]
  %at_end = icmp sge i32 %pos, %slen
  br i1 %at_end, label %ret0, label %parse_sz
parse_sz:
  %p = phi i32 [ %pos, %chunk_loop ], [ %p1, %sz_acc ]
  %sz = phi i32 [ 0, %chunk_loop ], [ %nsz, %sz_acc ]
  %got_dig = phi i32 [ 0, %chunk_loop ], [ 1, %sz_acc ]
  %pe = icmp sge i32 %p, %slen
  br i1 %pe, label %ret0, label %sz_rd
sz_rd:
  %p64 = zext i32 %p to i64
  %cp = getelementptr i8, ptr %src, i64 %p64
  %c = load i8, ptr %cp, align 1
  %is_d0 = icmp uge i8 %c, 48
  %is_d9 = icmp ule i8 %c, 57
  %is_dec = and i1 %is_d0, %is_d9
  br i1 %is_dec, label %d_dec, label %chk_lo
d_dec:
  %v_d = sub i8 %c, 48
  %v_d32 = zext i8 %v_d to i32
  br label %sz_step
chk_lo:
  %is_la = icmp uge i8 %c, 97
  %is_lf = icmp ule i8 %c, 102
  %is_lo = and i1 %is_la, %is_lf
  br i1 %is_lo, label %d_lo, label %chk_up
d_lo:
  %v_l0 = sub i8 %c, 87
  %v_l32 = zext i8 %v_l0 to i32
  br label %sz_step
chk_up:
  %is_ua = icmp uge i8 %c, 65
  %is_uf = icmp ule i8 %c, 70
  %is_up = and i1 %is_ua, %is_uf
  br i1 %is_up, label %d_up, label %after_hex
d_up:
  %v_u0 = sub i8 %c, 55
  %v_u32 = zext i8 %v_u0 to i32
  br label %sz_step
sz_step:
  %hv = phi i32 [ %v_d32, %d_dec ], [ %v_l32, %d_lo ], [ %v_u32, %d_up ]
  %ovf = icmp ugt i32 %sz, 67108863
  br i1 %ovf, label %ret0, label %sz_acc
sz_acc:
  %sh = shl i32 %sz, 4
  %nsz = or i32 %sh, %hv
  %p1 = add i32 %p, 1
  br label %parse_sz
after_hex:
  %has_d = icmp ne i32 %got_dig, 0
  br i1 %has_d, label %skip_bws, label %ret0
skip_bws:
  %q = phi i32 [ %p, %after_hex ], [ %q1, %bws_step ]
  %qe = icmp sge i32 %q, %slen
  br i1 %qe, label %ret0, label %bws_chk
bws_chk:
  %q64 = zext i32 %q to i64
  %qp = getelementptr i8, ptr %src, i64 %q64
  %qc = load i8, ptr %qp, align 1
  %q_sp = icmp eq i8 %qc, 32
  %q_tb = icmp eq i8 %qc, 9
  %q_ws = or i1 %q_sp, %q_tb
  br i1 %q_ws, label %bws_step, label %chk_ext_or_cr
bws_step:
  %q1 = add i32 %q, 1
  br label %skip_bws
chk_ext_or_cr:
  %is_cr0 = icmp eq i8 %qc, 13
  br i1 %is_cr0, label %verify_hdr_lf, label %chk_semi
chk_semi:
  %is_semi = icmp eq i8 %qc, 59
  br i1 %is_semi, label %ext_init, label %ret0
ext_init:
  %ex0 = add i32 %q, 1
  br label %ext_loop
ext_loop:
  %ex = phi i32 [ %ex0, %ext_init ], [ %ex1, %ext_step ]
  %ex_end = icmp sge i32 %ex, %slen
  br i1 %ex_end, label %ret0, label %ext_chk
ext_chk:
  %ex64 = zext i32 %ex to i64
  %exp = getelementptr i8, ptr %src, i64 %ex64
  %exc = load i8, ptr %exp, align 1
  %ex_cr = icmp eq i8 %exc, 13
  br i1 %ex_cr, label %verify_hdr_lf, label %ext_valid
ext_valid:
  %ex_tab = icmp eq i8 %exc, 9
  %ex_ge32 = icmp uge i8 %exc, 32
  %ex_ne127 = icmp ne i8 %exc, 127
  %ex_vis = and i1 %ex_ge32, %ex_ne127
  %ex_ok = or i1 %ex_tab, %ex_vis
  br i1 %ex_ok, label %ext_step, label %ret0
ext_step:
  %ex1 = add i32 %ex, 1
  br label %ext_loop
verify_hdr_lf:
  %cr_pos = phi i32 [ %q, %chk_ext_or_cr ], [ %ex, %ext_chk ]
  %lf_pos = add i32 %cr_pos, 1
  %lf_ok = icmp slt i32 %lf_pos, %slen
  br i1 %lf_ok, label %chk_hdr_lf_byte, label %ret0
chk_hdr_lf_byte:
  %lfp64 = zext i32 %lf_pos to i64
  %lfp = getelementptr i8, ptr %src, i64 %lfp64
  %lfc = load i8, ptr %lfp, align 1
  %is_hlf = icmp eq i8 %lfc, 10
  br i1 %is_hlf, label %have_data, label %ret0
have_data:
  %data_off = add i32 %lf_pos, 1
  %is_zero = icmp eq i32 %sz, 0
  br i1 %is_zero, label %parse_trailers, label %copy_chunk
parse_trailers:
  ; RFC 9112 §7.1.2: *( field-line CRLF ) CRLF at exact end of stream
  %tpos = phi i32 [ %data_off, %have_data ], [ %t_next, %tr_line_done ]
  %t_rem = sub i32 %slen, %tpos
  %t_has2 = icmp sge i32 %t_rem, 2
  br i1 %t_has2, label %tr_chk_end, label %ret0
tr_chk_end:
  %tp64 = zext i32 %tpos to i64
  %tp0 = getelementptr i8, ptr %src, i64 %tp64
  %tp1 = getelementptr i8, ptr %tp0, i64 1
  %tc0 = load i8, ptr %tp0, align 1
  %tc1 = load i8, ptr %tp1, align 1
  %t_cr = icmp eq i8 %tc0, 13
  %t_lf = icmp eq i8 %tc1, 10
  %t_empty = and i1 %t_cr, %t_lf
  br i1 %t_empty, label %tr_finish, label %tr_scan_name
tr_finish:
  %end_pos = add i32 %tpos, 2
  %at_eof = icmp eq i32 %end_pos, %slen
  br i1 %at_eof, label %ret1, label %ret0
tr_scan_name:
  ; Require non-empty tchar+ trailer field-name followed by ':'
  %tni = phi i32 [ %tpos, %tr_chk_end ], [ %tni1, %tr_name_step ]
  %tni_end = icmp sge i32 %tni, %slen
  br i1 %tni_end, label %ret0, label %tr_name_ch
tr_name_ch:
  %tni64 = zext i32 %tni to i64
  %tnip = getelementptr i8, ptr %src, i64 %tni64
  %tnic = load i8, ptr %tnip, align 1
  %is_tcol = icmp eq i8 %tnic, 58 ; ':'
  br i1 %is_tcol, label %tr_got_col, label %tr_chk_tchar
tr_chk_tchar:
  %t_tc = call i1 @http_is_tchar(i8 %tnic)
  br i1 %t_tc, label %tr_name_step, label %ret0
tr_name_step:
  %tni1 = add i32 %tni, 1
  br label %tr_scan_name
tr_got_col:
  %tnlen = sub i32 %tni, %tpos
  %has_tn = icmp sgt i32 %tnlen, 0
  br i1 %has_tn, label %tr_val_init, label %ret0
tr_val_init:
  %tv0 = add i32 %tni, 1
  br label %tr_scan_line
tr_scan_line:
  %ti = phi i32 [ %tv0, %tr_val_init ], [ %ti1, %tr_step ]
  %ti_end = icmp sge i32 %ti, %slen
  br i1 %ti_end, label %ret0, label %tr_ch
tr_ch:
  %ti64 = zext i32 %ti to i64
  %tip = getelementptr i8, ptr %src, i64 %ti64
  %tic = load i8, ptr %tip, align 1
  %ti_cr = icmp eq i8 %tic, 13
  br i1 %ti_cr, label %tr_chk_lf, label %tr_valid
tr_valid:
  %ti_tab = icmp eq i8 %tic, 9
  %ti_ge32 = icmp uge i8 %tic, 32
  %ti_ne127 = icmp ne i8 %tic, 127
  %ti_vis = and i1 %ti_ge32, %ti_ne127
  %ti_ok = or i1 %ti_tab, %ti_vis
  br i1 %ti_ok, label %tr_step, label %ret0
tr_step:
  %ti1 = add i32 %ti, 1
  br label %tr_scan_line
tr_chk_lf:
  %tlf_i = add i32 %ti, 1
  %tlf_in = icmp slt i32 %tlf_i, %slen
  br i1 %tlf_in, label %tr_lf_b, label %ret0
tr_lf_b:
  %tlf64 = zext i32 %tlf_i to i64
  %tlfp = getelementptr i8, ptr %src, i64 %tlf64
  %tlfc = load i8, ptr %tlfp, align 1
  %tlf_ok = icmp eq i8 %tlfc, 10
  br i1 %tlf_ok, label %tr_line_done, label %ret0
tr_line_done:
  %t_next = add i32 %tlf_i, 1
  br label %parse_trailers
copy_chunk:
  %rem = sub i32 %slen, %data_off
  %need_c = add i32 %sz, 2 ; chunk-data + mandatory CRLF
  %trunc = icmp slt i32 %rem, %need_c
  br i1 %trunc, label %ret0, label %push_chunk
push_chunk:
  %do64 = zext i32 %data_off to i64
  %dp = getelementptr i8, ptr %src, i64 %do64
  %ok_p = call i32 @lml_buf_push_bytes(ptr %out_body, ptr %dp, i32 %sz)
  %ok_b = icmp ne i32 %ok_p, 0
  br i1 %ok_b, label %chk_data_crlf, label %ret_oom
chk_data_crlf:
  %after = add i32 %data_off, %sz
  %a64 = zext i32 %after to i64
  %ap = getelementptr i8, ptr %src, i64 %a64
  %ap1 = getelementptr i8, ptr %ap, i64 1
  %ac0 = load i8, ptr %ap, align 1
  %ac1 = load i8, ptr %ap1, align 1
  %d_cr = icmp eq i8 %ac0, 13
  %d_lf = icmp eq i8 %ac1, 10
  %d_crlf = and i1 %d_cr, %d_lf
  br i1 %d_crlf, label %after_chunk, label %ret0
after_chunk:
  %pos_next = add i32 %after, 2
  br label %chunk_loop
ret1:
  ret i32 1
ret0:
  br label %rollback
ret_oom:
  br label %rollback
rollback:
  %err_rc = phi i32 [ 0, %ret0 ], [ -1, %ret_oom ]
  store i32 %saved_len, ptr %ob_lenp, align 4
  %ob_dp = getelementptr %struct.LmlByteBuf, ptr %out_body, i64 0, i32 0
  %ob_d = load ptr, ptr %ob_dp, align 8
  %ob_nn = icmp ne ptr %ob_d, null
  br i1 %ob_nn, label %rb_nul, label %rb_ret
rb_nul:
  %sl64 = sext i32 %saved_len to i64
  %rb_np = getelementptr i8, ptr %ob_d, i64 %sl64
  store i8 0, ptr %rb_np, align 1
  br label %rb_ret
rb_ret:
  ret i32 %err_rc
}

; Monotonic millisecond helper using CLOCK_MONOTONIC (1)
define internal i64 @http_now_ms() minsize optsize nounwind {
entry:
  %ts = alloca %struct.TimeSpec, align 8
  %rc = call i32 @clock_gettime(i32 1, ptr %ts)
  %ok = icmp eq i32 %rc, 0
  br i1 %ok, label %calc, label %ret0
calc:
  %sp = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 0
  %np = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 1
  %sec = load i64, ptr %sp, align 8
  %nsec = load i64, ptr %np, align 8
  %ms_s = mul i64 %sec, 1000
  %ms_n = sdiv i64 %nsec, 1000000
  %tot = add i64 %ms_s, %ms_n
  ret i64 %tot
ret0:
  ret i64 0
}

; Connects TCP socket to host:port with 8s connect timeout (retrying poll on EINTR).
; Returns fd >= 0 on success, or -1 on error (sets out_err to 12007/12002/12029).
define internal i32 @http_tcp_connect(ptr %host_u8, ptr %port_str, i32 %recv_timeout_ms, ptr %out_err) minsize optsize nounwind {
entry:
  %hints = alloca [48 x i8], align 8
  %res_ptr = alloca ptr, align 8
  %pfd = alloca %struct.PollFd, align 4
  %so_err = alloca i32, align 4
  %so_len = alloca i32, align 4
  %tv = alloca %struct.TimeVal, align 8

  %z = call ptr @memset(ptr %hints, i32 0, i64 48)
  %st_p = getelementptr i8, ptr %hints, i64 8 ; ai_socktype
  store i32 1, ptr %st_p, align 4 ; SOCK_STREAM = 1
  store ptr null, ptr %res_ptr, align 8
  %gr = call i32 @getaddrinfo(ptr %host_u8, ptr %port_str, ptr %hints, ptr %res_ptr)
  %gok = icmp eq i32 %gr, 0
  br i1 %gok, label %iter_init, label %fail_dns

fail_dns:
  store i32 12007, ptr %out_err, align 4
  ret i32 -1

iter_init:
  %head = load ptr, ptr %res_ptr, align 8
  ; Single shared 8s connect deadline across all addrinfo records
  %t_start0 = call i64 @http_now_ms()
  %t_dead = add i64 %t_start0, 8000
  br label %iter_loop

iter_loop:
  %cur = phi ptr [ %head, %iter_init ], [ %nxt, %iter_next ]
  %had_to = phi i32 [ 0, %iter_init ], [ %had_to_n, %iter_next ]
  %is_null = icmp eq ptr %cur, null
  br i1 %is_null, label %fail_conn, label %chk_ai_dead

chk_ai_dead:
  %now_ai = call i64 @http_now_ms()
  %ai_exp = icmp sge i64 %now_ai, %t_dead
  br i1 %ai_exp, label %fail_conn_to, label %try_ai

try_ai:
  %fam_p = getelementptr i8, ptr %cur, i64 4
  %typ_p = getelementptr i8, ptr %cur, i64 8
  %pro_p = getelementptr i8, ptr %cur, i64 12
  %aln_p = getelementptr i8, ptr %cur, i64 16
  %adr_p = getelementptr i8, ptr %cur, i64 24
  %fam = load i32, ptr %fam_p, align 4
  %typ = load i32, ptr %typ_p, align 4
  %pro = load i32, ptr %pro_p, align 4
  %aln = load i32, ptr %aln_p, align 4
  %adr = load ptr, ptr %adr_p, align 8
  ; SOCK_CLOEXEC(524288) | SOCK_NONBLOCK(2048) = 526336
  %typ_nb = or i32 %typ, 526336
  %fd = call i32 @socket(i32 %fam, i32 %typ_nb, i32 %pro)
  %fd_ok = icmp sge i32 %fd, 0
  br i1 %fd_ok, label %do_conn, label %iter_next_same

do_conn:
  %cr = call i32 @connect(i32 %fd, ptr %adr, i32 %aln)
  %c_now = icmp eq i32 %cr, 0
  br i1 %c_now, label %connected, label %chk_einp

chk_einp:
  %ep = call ptr @__errno_location()
  %ev = load i32, ptr %ep, align 4
  %is_inp = icmp eq i32 %ev, 115 ; EINPROGRESS
  %is_cin = icmp eq i32 %ev, 4   ; EINTR -> connect continues asynchronously on non-blocking socket
  %wait_ok = or i1 %is_inp, %is_cin
  br i1 %wait_ok, label %wait_conn, label %close_next

wait_conn:
  %now = call i64 @http_now_ms()
  %rem64 = sub i64 %t_dead, %now
  %expired = icmp sle i64 %rem64, 0
  br i1 %expired, label %close_to, label %do_poll

do_poll:
  %rem_gt = icmp sgt i64 %rem64, 8000
  %rem_cl = select i1 %rem_gt, i64 8000, i64 %rem64
  %rem32 = trunc i64 %rem_cl to i32
  %pf0 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 0
  %pf1 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %pf2 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  store i32 %fd, ptr %pf0, align 4
  store i16 4, ptr %pf1, align 2 ; POLLOUT
  store i16 0, ptr %pf2, align 2
  %pr = call i32 @poll(ptr %pfd, i64 1, i32 %rem32)
  %p_to = icmp eq i32 %pr, 0
  br i1 %p_to, label %close_to, label %chk_poll_ok

chk_poll_ok:
  %p_pos = icmp sgt i32 %pr, 0
  br i1 %p_pos, label %chk_soerr, label %chk_poll_eintr

chk_poll_eintr:
  %ep_p = call ptr @__errno_location()
  %ev_p = load i32, ptr %ep_p, align 4
  %p_intr = icmp eq i32 %ev_p, 4 ; EINTR
  br i1 %p_intr, label %wait_conn, label %close_next

chk_soerr:
  store i32 0, ptr %so_err, align 4
  store i32 4, ptr %so_len, align 4
  %gs = call i32 @getsockopt(i32 %fd, i32 1, i32 4, ptr %so_err, ptr %so_len) ; SOL_SOCKET, SO_ERROR
  %gs_ok = icmp eq i32 %gs, 0
  %sev = load i32, ptr %so_err, align 4
  %se_ok = icmp eq i32 %sev, 0
  %conn_ok = and i1 %gs_ok, %se_ok
  br i1 %conn_ok, label %connected, label %close_next

close_to:
  %cl_t = call i32 @close(i32 %fd)
  br label %iter_next_to

close_next:
  %cl_n = call i32 @close(i32 %fd)
  br label %iter_next_same

iter_next_to:
  br label %iter_next
iter_next_same:
  br label %iter_next
iter_next:
  %had_to_n = phi i32 [ 1, %iter_next_to ], [ %had_to, %iter_next_same ]
  %nxt_p = getelementptr i8, ptr %cur, i64 40 ; ai_next
  %nxt = load ptr, ptr %nxt_p, align 8
  br label %iter_loop

connected:
  call void @freeaddrinfo(ptr %head)
  ; Switch back to blocking mode
  %fl0 = call i32 (i32, i32, ...) @fcntl(i32 %fd, i32 3, i32 0) ; F_GETFL
  %fl1 = and i32 %fl0, -2049 ; ~O_NONBLOCK
  %fs = call i32 (i32, i32, ...) @fcntl(i32 %fd, i32 4, i32 %fl1) ; F_SETFL
  ; SO_SNDTIMEO = 15s
  %tv_s = getelementptr %struct.TimeVal, ptr %tv, i64 0, i32 0
  %tv_u = getelementptr %struct.TimeVal, ptr %tv, i64 0, i32 1
  store i64 15, ptr %tv_s, align 8
  store i64 0, ptr %tv_u, align 8
  %ss1 = call i32 @setsockopt(i32 %fd, i32 1, i32 21, ptr %tv, i32 16) ; SO_SNDTIMEO
  ; SO_RCVTIMEO
  %to_pos = icmp sgt i32 %recv_timeout_ms, 0
  %to_ms = select i1 %to_pos, i32 %recv_timeout_ms, i32 30000
  %to_sec32 = sdiv i32 %to_ms, 1000
  %to_rem32 = srem i32 %to_ms, 1000
  %to_usec32 = mul i32 %to_rem32, 1000
  %to_sec = sext i32 %to_sec32 to i64
  %to_usec = sext i32 %to_usec32 to i64
  store i64 %to_sec, ptr %tv_s, align 8
  store i64 %to_usec, ptr %tv_u, align 8
  %ss2 = call i32 @setsockopt(i32 %fd, i32 1, i32 20, ptr %tv, i32 16) ; SO_RCVTIMEO
  ret i32 %fd

fail_conn_to:
  call void @freeaddrinfo(ptr %head)
  store i32 12002, ptr %out_err, align 4
  ret i32 -1

fail_conn:
  call void @freeaddrinfo(ptr %head)
  %is_to = icmp ne i32 %had_to, 0
  %ec = select i1 %is_to, i32 12002, i32 12029
  store i32 %ec, ptr %out_err, align 4
  ret i32 -1
}

; Writes all bytes over TLS (if ssl != null, retrying EINTR/WANT_*) or plain TCP fd (MSG_NOSIGNAL).
define internal i32 @http_write_all(ptr %ssl, i32 %fd, ptr %data, i32 %len, ptr %out_err) minsize optsize nounwind {
entry:
  br label %loop
loop:
  %off = phi i32 [ 0, %entry ], [ %off_n, %step ]
  %done = icmp sge i32 %off, %len
  br i1 %done, label %ret1, label %do_wr
do_wr:
  %o64 = zext i32 %off to i64
  %rem = sub i32 %len, %off
  %p = getelementptr i8, ptr %data, i64 %o64
  %use_ssl = icmp ne ptr %ssl, null
  br i1 %use_ssl, label %wr_ssl, label %wr_tcp
wr_ssl:
  %ep_w0 = call ptr @__errno_location()
  store i32 0, ptr %ep_w0, align 4
  %ws = call i32 @SSL_write(ptr %ssl, ptr %p, i32 %rem)
  %ws_ok = icmp sgt i32 %ws, 0
  br i1 %ws_ok, label %adv_ssl, label %chk_ssl_wr_err
chk_ssl_wr_err:
  %werr = call i32 @SSL_get_error(ptr %ssl, i32 %ws)
  ; On a blocking socket, retry only on EINTR (never loop on EAGAIN/SO_SNDTIMEO timeout)
  %wev = load i32, ptr %ep_w0, align 4
  %w_in = icmp eq i32 %wev, 4 ; EINTR
  %w_wr = icmp eq i32 %werr, 2 ; SSL_ERROR_WANT_READ
  %w_ww = icmp eq i32 %werr, 3 ; SSL_ERROR_WANT_WRITE
  %w_sy = icmp eq i32 %werr, 5 ; SSL_ERROR_SYSCALL
  %w_rw = or i1 %w_wr, %w_ww
  %w_ret_t = or i1 %w_rw, %w_sy
  %w_ri = and i1 %w_ret_t, %w_in
  br i1 %w_ri, label %step_retry, label %fail_wr
adv_ssl:
  %off_s = add i32 %off, %ws
  br label %step
wr_tcp:
  %r64 = zext i32 %rem to i64
  %wt = call i64 @send(i32 %fd, ptr %p, i64 %r64, i32 16384) ; MSG_NOSIGNAL
  %wt_ok = icmp sgt i64 %wt, 0
  br i1 %wt_ok, label %adv_tcp, label %chk_tcp_err
adv_tcp:
  %wt32 = trunc i64 %wt to i32
  %off_t = add i32 %off, %wt32
  br label %step
chk_tcp_err:
  %ep = call ptr @__errno_location()
  %ev = load i32, ptr %ep, align 4
  %is_intr = icmp eq i32 %ev, 4 ; EINTR
  br i1 %is_intr, label %step_retry, label %fail_wr
step_retry:
  br label %step
step:
  %off_n = phi i32 [ %off_s, %adv_ssl ], [ %off_t, %adv_tcp ], [ %off, %step_retry ]
  br label %loop
fail_wr:
  %ep2 = call ptr @__errno_location()
  %ev2 = load i32, ptr %ep2, align 4
  %is_ag = icmp eq i32 %ev2, 11
  %is_to = icmp eq i32 %ev2, 110
  %to_b = or i1 %is_ag, %is_to
  %ec = select i1 %to_b, i32 12002, i32 12030
  store i32 %ec, ptr %out_err, align 4
  ret i32 0
ret1:
  ret i32 1
}

; ============================================================================
; UTF-8 Native HTTP/HTTPS Request
; ============================================================================

define dso_local i32 @lml_http_request_u8(ptr captures(address_is_null) %sess, ptr %user_agent_u8, ptr %verb_u8, ptr %host_u8, i16 %port, i32 %secure, ptr %path_u8, ptr %headers_u8, ptr %req_body, i32 %req_len, i32 %recv_timeout_ms, ptr %out_body, ptr captures(address_is_null) %out_status, ptr captures(address_is_null) %out_err) minsize optsize nounwind {
entry:
  %port_buf = alloca %struct.LmlByteBuf, align 8
  %host_buf = alloca %struct.LmlByteBuf, align 8
  %req_buf = alloca %struct.LmlByteBuf, align 8
  %raw_buf = alloca %struct.LmlByteBuf, align 8
  %chunk = alloca [4096 x i8], align 1
  %local_err = alloca i32, align 4
  %sig_old = alloca %struct.SigSet, align 8
  %hdr_chunked = alloca i32, align 4
  %hdr_has_cl = alloca i32, align 4
  %hdr_cl = alloca i32, align 4
  %inc_parsed = alloca i32, align 4
  %inc_resp_off = alloca i32, align 4
  %inc_interim = alloca i32, align 4
  %inc_status = alloca i32, align 4
  %inc_body_off = alloca i32, align 4
  %inc_framing = alloca i32, align 4
  %inc_chk_pos = alloca i32, align 4
  %inc_chk_tr = alloca i32, align 4
  %last_tv_ms = alloca i64, align 8
  %tv_recv = alloca %struct.TimeVal, align 8
  store i32 0, ptr %local_err, align 4

  %has_os = icmp ne ptr %out_status, null
  br i1 %has_os, label %z_st, label %chk_oe
z_st:
  store i32 0, ptr %out_status, align 4
  br label %chk_oe
chk_oe:
  %has_oe = icmp ne ptr %out_err, null
  br i1 %has_oe, label %z_oe, label %validate_inputs
z_oe:
  store i32 0, ptr %out_err, align 4
  br label %validate_inputs

validate_inputs:
  ; Reject invalid/null pointers, port == 0, negative req_len, null req_body with req_len > 0,
  ; non-tchar verb, bad host chars, non-origin path, CRLF injection, and forbidden framing headers
  %is_sec = icmp ne i32 %secure, 0
  %null_sess = icmp eq ptr %sess, null
  %bad_sess = and i1 %is_sec, %null_sess
  %zero_port = icmp eq i16 %port, 0
  %null_ob = icmp eq ptr %out_body, null
  %neg_len = icmp slt i32 %req_len, 0
  %has_body = icmp sgt i32 %req_len, 0
  %null_rb = icmp eq ptr %req_body, null
  %bad_body = and i1 %has_body, %null_rb
  %v_verb = call i32 @http_valid_token_str(ptr %verb_u8)
  %v_host = call i32 @http_valid_host_str(ptr %host_u8)
  %v_path = call i32 @http_valid_origin_path(ptr %path_u8)
  %v_ua = call i32 @http_valid_hdr_val(ptr %user_agent_u8)
  %v_hdrs = call i32 @http_validate_headers(ptr %headers_u8)
  %ok_v1 = and i32 %v_verb, %v_host
  %ok_v2 = and i32 %v_path, %v_ua
  %ok_v3 = and i32 %ok_v1, %ok_v2
  %ok_str_i = and i32 %ok_v3, %v_hdrs
  %bad_str = icmp eq i32 %ok_str_i, 0
  %e01 = or i1 %bad_sess, %zero_port
  %e23 = or i1 %null_ob, %neg_len
  %e45 = or i1 %bad_body, %bad_str
  %e03 = or i1 %e01, %e23
  %bad_in = or i1 %e03, %e45
  br i1 %bad_in, label %fail_invalid_param, label %prep_port

fail_invalid_param:
  br i1 %has_oe, label %st_inv_err, label %ret0
st_inv_err:
  store i32 87, ptr %out_err, align 4 ; ERROR_INVALID_PARAMETER
  br label %ret0

prep_port:
  call void @lml_buf_init(ptr %port_buf)
  call void @lml_buf_init(ptr %host_buf)
  %port32 = zext i16 %port to i32
  %pp = call i32 @lml_buf_push_u32_dec(ptr %port_buf, i32 %port32)
  %pp_ok = icmp ne i32 %pp, 0
  br i1 %pp_ok, label %prep_conn_host, label %fail_port_oom
prep_conn_host:
  ; Strip surrounding [...] from bracketed IPv6 host for getaddrinfo / OpenSSL IP SAN verification
  %h0_ch = load i8, ptr %host_u8, align 1
  %host_bracketed = icmp eq i8 %h0_ch, 91 ; '['
  br i1 %host_bracketed, label %strip_host_brack, label %do_conn
strip_host_brack:
  %hlen_b = call i32 @lml_str_len(ptr %host_u8)
  %inner_len = sub i32 %hlen_b, 2
  %inner_p = getelementptr i8, ptr %host_u8, i64 1
  %hb_ok_i = call i32 @lml_buf_push_bytes(ptr %host_buf, ptr %inner_p, i32 %inner_len)
  %hb_ok = icmp ne i32 %hb_ok_i, 0
  br i1 %hb_ok, label %load_unbrack, label %fail_port_oom
load_unbrack:
  %hbdp = getelementptr %struct.LmlByteBuf, ptr %host_buf, i64 0, i32 0
  %host_unbrack = load ptr, ptr %hbdp, align 8
  br label %do_conn
fail_port_oom:
  store i32 8, ptr %local_err, align 4
  br label %fail_port
do_conn:
  %conn_host = phi ptr [ %host_u8, %prep_conn_host ], [ %host_unbrack, %load_unbrack ]
  %pdp = getelementptr %struct.LmlByteBuf, ptr %port_buf, i64 0, i32 0
  %port_str = load ptr, ptr %pdp, align 8

  %fd = call i32 @http_tcp_connect(ptr %conn_host, ptr %port_str, i32 %recv_timeout_ms, ptr %local_err)
  %fd_ok = icmp sge i32 %fd, 0
  br i1 %fd_ok, label %chk_tls, label %fail_port

chk_tls:
  br i1 %is_sec, label %do_tls, label %build_req

do_tls:
  %ctx = call ptr @http_session_acquire(ptr %sess, i32 1)
  %ctx_ok = icmp ne ptr %ctx, null
  br i1 %ctx_ok, label %mk_ssl, label %fail_tls_no_ssl
mk_ssl:
  %ssl0 = call ptr @SSL_new(ptr %ctx)
  call void @SSL_CTX_free(ptr %ctx)
  %ssl_ok = icmp ne ptr %ssl0, null
  br i1 %ssl_ok, label %cfg_ssl, label %fail_tls_no_ssl
cfg_ssl:
  ; Fail closed on every TLS configuration step
  %sf = call i32 @SSL_set_fd(ptr %ssl0, i32 %fd)
  %sf_ok = icmp eq i32 %sf, 1
  br i1 %sf_ok, label %cfg_host, label %fail_tls_nosig
cfg_host:
  %vparam = call ptr @SSL_get0_param(ptr %ssl0)
  %vp_nn = icmp ne ptr %vparam, null
  br i1 %vp_nn, label %chk_ip_lit, label %fail_tls_nosig
chk_ip_lit:
  ; OpenSSL X509_VERIFY_PARAM_set1_ip_asc returns 1 iff conn_host is a valid IPv4/IPv6 literal
  ; (and configures IP SAN verification). RFC 6066 forbids IP literals in SNI.
  %ip_ok = call i32 @X509_VERIFY_PARAM_set1_ip_asc(ptr %vparam, ptr %conn_host)
  %is_ip = icmp eq i32 %ip_ok, 1
  br i1 %is_ip, label %tls_sig_enter, label %cfg_dns_host
cfg_dns_host:
  ; SSL_CTRL_SET_TLSEXT_HOSTNAME = 55, TLSEXT_NAMETYPE_host_name = 0
  %sni = call i64 @SSL_ctrl(ptr %ssl0, i32 55, i64 0, ptr %conn_host)
  %sni_ok = icmp eq i64 %sni, 1
  br i1 %sni_ok, label %cfg_s1h, label %fail_tls_nosig
cfg_s1h:
  %sh1 = call i32 @SSL_set1_host(ptr %ssl0, ptr %conn_host)
  %sh1_ok = icmp eq i32 %sh1, 1
  br i1 %sh1_ok, label %tls_sig_enter, label %fail_tls_nosig
tls_sig_enter:
  %sig_was0 = call i32 @http_sigpipe_enter(ptr %sig_old)
  br label %ssl_conn_loop
ssl_conn_loop:
  %ep_sc = call ptr @__errno_location()
  store i32 0, ptr %ep_sc, align 4
  %sc = call i32 @SSL_connect(ptr %ssl0)
  %sc_ok = icmp eq i32 %sc, 1
  br i1 %sc_ok, label %build_req, label %chk_sc_retry
chk_sc_retry:
  %sc_err = call i32 @SSL_get_error(ptr %ssl0, i32 %sc)
  %sc_ev = load i32, ptr %ep_sc, align 4
  %sc_in = icmp eq i32 %sc_ev, 4 ; EINTR only (blocking socket; EAGAIN is timeout)
  %sc_wr = icmp eq i32 %sc_err, 2
  %sc_ww = icmp eq i32 %sc_err, 3
  %sc_sy = icmp eq i32 %sc_err, 5
  %sc_rw = or i1 %sc_wr, %sc_ww
  %sc_rt = or i1 %sc_rw, %sc_sy
  %sc_ri = and i1 %sc_rt, %sc_in
  br i1 %sc_ri, label %ssl_conn_loop, label %fail_tls

fail_tls_no_ssl:
  call void @ERR_clear_error()
  store i32 12175, ptr %local_err, align 4
  %cl0 = call i32 @close(i32 %fd)
  br label %fail_port

fail_tls_nosig:
  call void @ERR_clear_error()
  store i32 12175, ptr %local_err, align 4
  call void @SSL_free(ptr %ssl0)
  %cl0b = call i32 @close(i32 %fd)
  br label %fail_port

fail_tls:
  call void @ERR_clear_error()
  store i32 12175, ptr %local_err, align 4
  call void @SSL_free(ptr %ssl0)
  call void @http_sigpipe_leave(ptr %sig_old, i32 %sig_was0)
  %cl1 = call i32 @close(i32 %fd)
  br label %fail_port

build_req:
  %ssl = phi ptr [ null, %chk_tls ], [ %ssl0, %ssl_conn_loop ]
  %sig_was = phi i32 [ 1, %chk_tls ], [ %sig_was0, %ssl_conn_loop ]
  call void @lml_buf_init(ptr %req_buf)
  %r1 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr %verb_u8)
  %r2 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_sp)
  %r3 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr %path_u8)
  %r4 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_v11)
  %ok12 = and i32 %r1, %r2
  %ok34 = and i32 %r3, %r4
  %ok14 = and i32 %ok12, %ok34
  ; RFC 9110 §7.2: wrap bare IPv6 literals (containing ':' and not already bracketed) in '[' ']'
  %host_has_col = call i1 @http_str_has_colon(ptr %host_u8)
  %not_brack = xor i1 %host_bracketed, true
  %wrap_v6 = and i1 %host_has_col, %not_brack
  br i1 %wrap_v6, label %add_host_v6, label %add_host_plain
add_host_v6:
  %rv1 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_lbrack)
  %rv2 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr %host_u8)
  %rv3 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_rbrack)
  %okv12 = and i32 %rv1, %rv2
  %okv = and i32 %okv12, %rv3
  %ok0_v6 = and i32 %ok14, %okv
  br label %chk_port_hdr
add_host_plain:
  %r5 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr %host_u8)
  %ok0_pl = and i32 %ok14, %r5
  br label %chk_port_hdr
chk_port_hdr:
  %ok0 = phi i32 [ %ok0_v6, %add_host_v6 ], [ %ok0_pl, %add_host_plain ]
  %def_port = select i1 %is_sec, i32 443, i32 80
  %non_def = icmp ne i32 %port32, %def_port
  br i1 %non_def, label %add_port_hdr, label %add_ua_hdr
add_port_hdr:
  %rp1 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_colon)
  %rp2 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr %port_str)
  %ok_p0 = and i32 %rp1, %rp2
  %ok_p = and i32 %ok0, %ok_p0
  br label %add_ua_hdr
add_ua_hdr:
  %ok1 = phi i32 [ %ok0, %chk_port_hdr ], [ %ok_p, %add_port_hdr ]
  %ua_null = icmp eq ptr %user_agent_u8, null
  %use_ua = select i1 %ua_null, ptr @s_http_def_ua, ptr %user_agent_u8
  %r6 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_ua_hdr)
  %r7 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr %use_ua)
  %r8 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_conn_hdr)
  %ok67 = and i32 %r6, %r7
  %ok68 = and i32 %ok67, %r8
  %ok2 = and i32 %ok1, %ok68
  ; Emit Content-Length whenever req_len > 0 OR verb is POST/PUT/PATCH (RFC 9110 §8.6)
  %vlen_req = call i32 @lml_str_len(ptr %verb_u8)
  %is_post_i = call i32 @http_slice_eq_icase(ptr %verb_u8, i32 %vlen_req, ptr @s_http_post)
  %is_put_i = call i32 @http_slice_eq_icase(ptr %verb_u8, i32 %vlen_req, ptr @s_http_put)
  %is_patch_i = call i32 @http_slice_eq_icase(ptr %verb_u8, i32 %vlen_req, ptr @s_http_patch)
  %need_cl_v0 = or i32 %is_post_i, %is_put_i
  %need_cl_v1 = or i32 %need_cl_v0, %is_patch_i
  %need_cl_vb = icmp ne i32 %need_cl_v1, 0
  %emit_cl = or i1 %has_body, %need_cl_vb
  br i1 %emit_cl, label %add_cl_hdr, label %chk_custom_hdr
add_cl_hdr:
  %r9 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_cl_hdr)
  %r10 = call i32 @lml_buf_push_u32_dec(ptr %req_buf, i32 %req_len)
  %r11 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_crlf)
  %ok90 = and i32 %r9, %r10
  %ok91 = and i32 %ok90, %r11
  %ok_cl = and i32 %ok2, %ok91
  br label %chk_custom_hdr
chk_custom_hdr:
  %ok3 = phi i32 [ %ok2, %add_ua_hdr ], [ %ok_cl, %add_cl_hdr ]
  %has_ch = icmp ne ptr %headers_u8, null
  br i1 %has_ch, label %chk_ch_len, label %end_hdrs
chk_ch_len:
  %ch_len = call i32 @lml_str_len(ptr %headers_u8)
  %ch_pos = icmp sgt i32 %ch_len, 0
  br i1 %ch_pos, label %add_ch, label %end_hdrs
add_ch:
  %r12 = call i32 @lml_buf_push_bytes(ptr %req_buf, ptr %headers_u8, i32 %ch_len)
  %ok_ch0 = and i32 %ok3, %r12
  %last_i = sub i32 %ch_len, 1
  %li64 = zext i32 %last_i to i64
  %lp = getelementptr i8, ptr %headers_u8, i64 %li64
  %lc = load i8, ptr %lp, align 1
  %ends_lf = icmp eq i8 %lc, 10
  br i1 %ends_lf, label %end_hdrs, label %add_ch_crlf
add_ch_crlf:
  %r13 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_crlf)
  %ok_ch1 = and i32 %ok_ch0, %r13
  br label %end_hdrs
end_hdrs:
  %ok4 = phi i32 [ %ok3, %chk_custom_hdr ], [ %ok3, %chk_ch_len ], [ %ok_ch0, %add_ch ], [ %ok_ch1, %add_ch_crlf ]
  %r14 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_crlf)
  %ok5 = and i32 %ok4, %r14
  br i1 %has_body, label %add_body, label %chk_req_ok
add_body:
  %r15 = call i32 @lml_buf_push_bytes(ptr %req_buf, ptr %req_body, i32 %req_len)
  %ok_bd = and i32 %ok5, %r15
  br label %chk_req_ok
chk_req_ok:
  %ok_req = phi i32 [ %ok5, %end_hdrs ], [ %ok_bd, %add_body ]
  %req_good = icmp ne i32 %ok_req, 0
  br i1 %req_good, label %send_req, label %fail_req_oom
fail_req_oom:
  call void @lml_buf_free(ptr %req_buf)
  store i32 8, ptr %local_err, align 4
  br label %fail_conn_open

send_req:
  %rdp = getelementptr %struct.LmlByteBuf, ptr %req_buf, i64 0, i32 0
  %rlp = getelementptr %struct.LmlByteBuf, ptr %req_buf, i64 0, i32 1
  %rdata = load ptr, ptr %rdp, align 8
  %rlen = load i32, ptr %rlp, align 4
  %w_ok = call i32 @http_write_all(ptr %ssl, i32 %fd, ptr %rdata, i32 %rlen, ptr %local_err)
  call void @lml_buf_free(ptr %req_buf)
  %wb = icmp ne i32 %w_ok, 0
  br i1 %wb, label %recv_init, label %fail_conn_open

recv_init:
  call void @lml_buf_init(ptr %raw_buf)
  store i32 0, ptr %inc_parsed, align 4
  store i32 0, ptr %inc_resp_off, align 4
  store i32 0, ptr %inc_interim, align 4
  store i32 0, ptr %inc_status, align 4
  store i32 0, ptr %inc_body_off, align 4
  store i32 0, ptr %inc_framing, align 4
  store i32 0, ptr %inc_chk_pos, align 4
  store i32 0, ptr %inc_chk_tr, align 4
  store i32 0, ptr %hdr_chunked, align 4
  store i32 0, ptr %hdr_has_cl, align 4
  store i32 0, ptr %hdr_cl, align 4
  ; Monotonic total receive deadline (prevents slow-drip 1-byte peers from bypassing recv_timeout_ms)
  %rt_pos = icmp sgt i32 %recv_timeout_ms, 0
  %rt_ms32 = select i1 %rt_pos, i32 %recv_timeout_ms, i32 30000
  %rt_ms64 = sext i32 %rt_ms32 to i64
  %t_recv0 = call i64 @http_now_ms()
  %recv_deadline = add i64 %t_recv0, %rt_ms64
  store i64 %rt_ms64, ptr %last_tv_ms, align 8
  %vlen_h = call i32 @lml_str_len(ptr %verb_u8)
  %is_head_i = call i32 @http_slice_eq_icase(ptr %verb_u8, i32 %vlen_h, ptr @s_http_head)
  %is_head = icmp ne i32 %is_head_i, 0
  br label %recv_loop

recv_loop:
  %t_cur = call i64 @http_now_ms()
  %rem_ms = sub i64 %recv_deadline, %t_cur
  %dead_exp = icmp sle i64 %rem_ms, 0
  br i1 %dead_exp, label %fail_timeout, label %chk_tighten_tv

chk_tighten_tv:
  %prev_tv = load i64, ptr %last_tv_ms, align 8
  %need_tv = icmp slt i64 %rem_ms, %prev_tv
  br i1 %need_tv, label %update_tv, label %do_read_dispatch

update_tv:
  ; Tighten SO_RCVTIMEO to remaining ms (rem_ms >= 1, so tv is strictly non-zero)
  %tv_s_val = sdiv i64 %rem_ms, 1000
  %tv_r_val = srem i64 %rem_ms, 1000
  %tv_u_val = mul i64 %tv_r_val, 1000
  %tv_sp = getelementptr %struct.TimeVal, ptr %tv_recv, i64 0, i32 0
  %tv_up = getelementptr %struct.TimeVal, ptr %tv_recv, i64 0, i32 1
  store i64 %tv_s_val, ptr %tv_sp, align 8
  store i64 %tv_u_val, ptr %tv_up, align 8
  %ss_tv = call i32 @setsockopt(i32 %fd, i32 1, i32 20, ptr %tv_recv, i32 16) ; SOL_SOCKET, SO_RCVTIMEO
  store i64 %rem_ms, ptr %last_tv_ms, align 8
  br label %do_read_dispatch

do_read_dispatch:
  %use_s = icmp ne ptr %ssl, null
  br i1 %use_s, label %rd_ssl, label %rd_tcp

rd_ssl:
  %ep_rs = call ptr @__errno_location()
  store i32 0, ptr %ep_rs, align 4
  %ns = call i32 @SSL_read(ptr %ssl, ptr %chunk, i32 4096)
  %ns_pos = icmp sgt i32 %ns, 0
  br i1 %ns_pos, label %push_ssl, label %chk_ssl_end
push_ssl:
  ; Cap total buffered HTTP response at 64 MiB (67108864 bytes)
  %raw_lp_s = getelementptr %struct.LmlByteBuf, ptr %raw_buf, i64 0, i32 1
  %raw_cur_s = load i32, ptr %raw_lp_s, align 4
  %raw_rem_s = sub i32 67108864, %raw_cur_s
  %raw_ov_s = icmp sgt i32 %ns, %raw_rem_s
  br i1 %raw_ov_s, label %fail_oom, label %do_push_ssl
do_push_ssl:
  %ps = call i32 @lml_buf_push_bytes(ptr %raw_buf, ptr %chunk, i32 %ns)
  %ps_ok = icmp ne i32 %ps, 0
  br i1 %ps_ok, label %after_push, label %fail_oom
chk_ssl_end:
  %serr = call i32 @SSL_get_error(ptr %ssl, i32 %ns)
  ; Only clean TLS close_notify (SSL_ERROR_ZERO_RETURN = 6) is accepted as EOF.
  ; Retry on EINTR only (on a blocking socket with SO_RCVTIMEO, EAGAIN is a timeout -> 12002).
  %is_zr = icmp eq i32 %serr, 6
  br i1 %is_zr, label %on_eof, label %chk_ssl_retry
chk_ssl_retry:
  %ev_s = load i32, ptr %ep_rs, align 4
  %s_in = icmp eq i32 %ev_s, 4 ; EINTR
  %s_wr = icmp eq i32 %serr, 2 ; SSL_ERROR_WANT_READ
  %s_ww = icmp eq i32 %serr, 3 ; SSL_ERROR_WANT_WRITE
  %s_sy = icmp eq i32 %serr, 5 ; SSL_ERROR_SYSCALL
  %s_rw = or i1 %s_wr, %s_ww
  %s_rt = or i1 %s_rw, %s_sy
  %s_ri = and i1 %s_rt, %s_in
  br i1 %s_ri, label %recv_loop, label %fail_rd

rd_tcp:
  %nt = call i64 @recv(i32 %fd, ptr %chunk, i64 4096, i32 0)
  %nt_pos = icmp sgt i64 %nt, 0
  br i1 %nt_pos, label %push_tcp, label %chk_tcp_end
push_tcp:
  %nt32 = trunc i64 %nt to i32
  %raw_lp_t = getelementptr %struct.LmlByteBuf, ptr %raw_buf, i64 0, i32 1
  %raw_cur_t = load i32, ptr %raw_lp_t, align 4
  %raw_rem_t = sub i32 67108864, %raw_cur_t
  %raw_ov_t = icmp sgt i32 %nt32, %raw_rem_t
  br i1 %raw_ov_t, label %fail_oom, label %do_push_tcp
do_push_tcp:
  %pt = call i32 @lml_buf_push_bytes(ptr %raw_buf, ptr %chunk, i32 %nt32)
  %pt_ok = icmp ne i32 %pt, 0
  br i1 %pt_ok, label %after_push, label %fail_oom
chk_tcp_end:
  %is_eof = icmp eq i64 %nt, 0
  br i1 %is_eof, label %on_eof, label %chk_tcp_rd_err
chk_tcp_rd_err:
  %ep_t = call ptr @__errno_location()
  %ev_t = load i32, ptr %ep_t, align 4
  %t_intr = icmp eq i32 %ev_t, 4
  br i1 %t_intr, label %recv_loop, label %fail_rd

; Incremental header detection & framing completion (prevents Keep-Alive servers from hanging until timeout)
after_push:
  %ap_dp = getelementptr %struct.LmlByteBuf, ptr %raw_buf, i64 0, i32 0
  %ap_lp = getelementptr %struct.LmlByteBuf, ptr %raw_buf, i64 0, i32 1
  %ap_d = load ptr, ptr %ap_dp, align 8
  %ap_l = load i32, ptr %ap_lp, align 4
  %already_p = load i32, ptr %inc_parsed, align 4
  %is_parsed = icmp ne i32 %already_p, 0
  br i1 %is_parsed, label %chk_body_done, label %inc_hdr_loop

inc_hdr_loop:
  %ro = load i32, ptr %inc_resp_off, align 4
  %rem_r = sub i32 %ap_l, %ro
  %ro64 = zext i32 %ro to i64
  %rp = getelementptr i8, ptr %ap_d, i64 %ro64
  %he = call i32 @http_find_hdr_end(ptr %rp, i32 %rem_r)
  %has_he = icmp sge i32 %he, 0
  br i1 %has_he, label %inc_got_hdr, label %recv_loop

inc_got_hdr:
  %st_cur = call i32 @http_parse_status(ptr %rp, i32 %he)
  %st_ok = icmp sgt i32 %st_cur, 0
  br i1 %st_ok, label %inc_chk_interim, label %fail_parse

inc_chk_interim:
  %is_1xx_a = icmp sge i32 %st_cur, 100
  %is_1xx_b = icmp sle i32 %st_cur, 199
  %not_101 = icmp ne i32 %st_cur, 101
  %is_1xx = and i1 %is_1xx_a, %is_1xx_b
  %is_interim = and i1 %is_1xx, %not_101
  br i1 %is_interim, label %inc_skip_interim, label %inc_parse_final

inc_skip_interim:
  %ic0 = load i32, ptr %inc_interim, align 4
  %ic1 = add i32 %ic0, 1
  %too_many = icmp sgt i32 %ic1, 16
  br i1 %too_many, label %fail_parse, label %inc_val_interim
inc_val_interim:
  %iph_ok = call i32 @http_parse_headers(ptr %rp, i32 %he, ptr %hdr_chunked, ptr %hdr_has_cl, ptr %hdr_cl)
  %iph_b = icmp ne i32 %iph_ok, 0
  br i1 %iph_b, label %inc_adv_interim, label %fail_parse
inc_adv_interim:
  store i32 %ic1, ptr %inc_interim, align 4
  %adv_h = add i32 %he, 4
  %next_ro = add i32 %ro, %adv_h
  store i32 %next_ro, ptr %inc_resp_off, align 4
  br label %inc_hdr_loop

inc_parse_final:
  %ph_ok = call i32 @http_parse_headers(ptr %rp, i32 %he, ptr %hdr_chunked, ptr %hdr_has_cl, ptr %hdr_cl)
  %ph_b = icmp ne i32 %ph_ok, 0
  br i1 %ph_b, label %inc_set_framing, label %fail_parse

inc_set_framing:
  store i32 1, ptr %inc_parsed, align 4
  store i32 %st_cur, ptr %inc_status, align 4
  %bo_rel = add i32 %he, 4
  %bo_abs = add i32 %ro, %bo_rel
  store i32 %bo_abs, ptr %inc_body_off, align 4
  %is_204 = icmp eq i32 %st_cur, 204
  %is_304 = icmp eq i32 %st_cur, 304
  %no_b0 = or i1 %is_204, %is_304
  %bodyless = or i1 %is_head, %no_b0
  br i1 %bodyless, label %set_fr_bodyless, label %chk_fr_chunked
set_fr_bodyless:
  store i32 1, ptr %inc_framing, align 4
  br label %extract_body
chk_fr_chunked:
  %f_ch = load i32, ptr %hdr_chunked, align 4
  %is_f_ch = icmp ne i32 %f_ch, 0
  br i1 %is_f_ch, label %set_fr_chunked, label %chk_fr_cl
set_fr_chunked:
  store i32 3, ptr %inc_framing, align 4
  br label %chk_body_done
chk_fr_cl:
  %f_cl = load i32, ptr %hdr_has_cl, align 4
  %is_f_cl = icmp ne i32 %f_cl, 0
  br i1 %is_f_cl, label %set_fr_cl, label %set_fr_eof
set_fr_cl:
  store i32 2, ptr %inc_framing, align 4
  br label %chk_body_done
set_fr_eof:
  store i32 0, ptr %inc_framing, align 4
  br label %recv_loop

chk_body_done:
  %fr_mode = load i32, ptr %inc_framing, align 4
  %cur_bo = load i32, ptr %inc_body_off, align 4
  %cur_bl = sub i32 %ap_l, %cur_bo
  switch i32 %fr_mode, label %recv_loop [
    i32 1, label %extract_body
    i32 2, label %chk_cl_done
    i32 3, label %chk_chunked_done
  ]

chk_cl_done:
  %need_cl = load i32, ptr %hdr_cl, align 4
  %cl_ready = icmp sge i32 %cur_bl, %need_cl
  br i1 %cl_ready, label %extract_body, label %recv_loop

chk_chunked_done:
  %cbo64 = zext i32 %cur_bo to i64
  %cbp = getelementptr i8, ptr %ap_d, i64 %cbo64
  %cscan = call i32 @http_chunked_scan(ptr %cbp, i32 %cur_bl, ptr %inc_chk_pos, ptr %inc_chk_tr)
  %cs_done = icmp eq i32 %cscan, 1
  br i1 %cs_done, label %extract_body, label %chk_cs_err
chk_cs_err:
  %cs_bad = icmp slt i32 %cscan, 0
  br i1 %cs_bad, label %fail_parse, label %recv_loop

on_eof:
  %eof_p = load i32, ptr %inc_parsed, align 4
  %eof_has_hdr = icmp ne i32 %eof_p, 0
  br i1 %eof_has_hdr, label %extract_body, label %fail_parse

fail_timeout:
  store i32 12002, ptr %local_err, align 4
  call void @lml_buf_free(ptr %raw_buf)
  br label %fail_conn_open

fail_oom:
  store i32 8, ptr %local_err, align 4
  call void @lml_buf_free(ptr %raw_buf)
  br label %fail_conn_open

fail_rd:
  %ep_r = call ptr @__errno_location()
  %ev_r = load i32, ptr %ep_r, align 4
  %r_ag = icmp eq i32 %ev_r, 11
  %r_to = icmp eq i32 %ev_r, 110
  %r_timed = or i1 %r_ag, %r_to
  %rec = select i1 %r_timed, i32 12002, i32 12030
  store i32 %rec, ptr %local_err, align 4
  call void @lml_buf_free(ptr %raw_buf)
  br label %fail_conn_open

fail_parse:
  store i32 12030, ptr %local_err, align 4
  call void @lml_buf_free(ptr %raw_buf)
  br label %fail_conn_open

extract_body:
  %raw_dp = getelementptr %struct.LmlByteBuf, ptr %raw_buf, i64 0, i32 0
  %raw_lp = getelementptr %struct.LmlByteBuf, ptr %raw_buf, i64 0, i32 1
  %raw_d = load ptr, ptr %raw_dp, align 8
  %raw_l = load i32, ptr %raw_lp, align 4
  %st = load i32, ptr %inc_status, align 4
  %body_off = load i32, ptr %inc_body_off, align 4
  %body_len = sub i32 %raw_l, %body_off
  %bo64 = zext i32 %body_off to i64
  %body_p = getelementptr i8, ptr %raw_d, i64 %bo64
  %fr_fin = load i32, ptr %inc_framing, align 4
  switch i32 %fr_fin, label %do_plain_opt [
    i32 1, label %done_ok
    i32 3, label %do_chunked
    i32 2, label %verify_cl
  ]

do_chunked:
  %dc_rc = call i32 @http_decode_chunked(ptr %body_p, i32 %body_len, ptr %out_body)
  %dc_ok = icmp eq i32 %dc_rc, 1
  br i1 %dc_ok, label %done_ok, label %chk_dc_err
chk_dc_err:
  %dc_oom = icmp slt i32 %dc_rc, 0
  br i1 %dc_oom, label %fail_oom, label %fail_parse

verify_cl:
  %exp_cl = load i32, ptr %hdr_cl, align 4
  %cl_match = icmp eq i32 %body_len, %exp_cl
  br i1 %cl_match, label %do_plain_opt, label %fail_parse

do_plain_opt:
  %has_bl = icmp sgt i32 %body_len, 0
  br i1 %has_bl, label %do_plain, label %done_ok
do_plain:
  %pl_ok = call i32 @lml_buf_push_bytes(ptr %out_body, ptr %body_p, i32 %body_len)
  %plb = icmp ne i32 %pl_ok, 0
  br i1 %plb, label %done_ok, label %fail_oom

done_ok:
  call void @lml_buf_free(ptr %raw_buf)
  br i1 %has_os, label %st_status, label %close_ok
st_status:
  store i32 %st, ptr %out_status, align 4
  br label %close_ok
close_ok:
  %has_ssl_ok = icmp ne ptr %ssl, null
  br i1 %has_ssl_ok, label %shut_ssl, label %close_fd_ok
shut_ssl:
  %sh_r = call i32 @SSL_shutdown(ptr %ssl)
  call void @SSL_free(ptr %ssl)
  call void @http_sigpipe_leave(ptr %sig_old, i32 %sig_was)
  br label %close_fd_ok
close_fd_ok:
  %cl_ok = call i32 @close(i32 %fd)
  call void @lml_buf_free(ptr %host_buf)
  call void @lml_buf_free(ptr %port_buf)
  ret i32 1

fail_conn_open:
  %has_ssl_f = icmp ne ptr %ssl, null
  br i1 %has_ssl_f, label %free_ssl_f, label %close_fd_f
free_ssl_f:
  call void @ERR_clear_error()
  call void @SSL_free(ptr %ssl)
  call void @http_sigpipe_leave(ptr %sig_old, i32 %sig_was)
  br label %close_fd_f
close_fd_f:
  %cl_f = call i32 @close(i32 %fd)
  br label %fail_port

fail_port:
  call void @lml_buf_free(ptr %host_buf)
  call void @lml_buf_free(ptr %port_buf)
  br i1 %has_oe, label %st_err, label %ret0
st_err:
  %ev_out = load i32, ptr %local_err, align 4
  store i32 %ev_out, ptr %out_err, align 4
  br label %ret0
ret0:
  ret i32 0
}

; ============================================================================
; Cross-platform UTF-16 API Wrapper (matches Windows lml/http exactly)
; Heap-allocates UTF-8 conversions so long URLs/headers are never truncated.
; ============================================================================

define dso_local i32 @lml_http_request(ptr captures(address_is_null) %sess, ptr %user_agent_w, ptr %verb_w, ptr %host_w, i16 %port, i32 %secure, ptr %path_w, ptr %headers_w, ptr %req_body, i32 %req_len, i32 %recv_timeout_ms, ptr %out_body, ptr captures(address_is_null) %out_status, ptr captures(address_is_null) %out_win_err) minsize optsize nounwind {
entry:
  %has_os = icmp ne ptr %out_status, null
  br i1 %has_os, label %z_st, label %chk_oe
z_st:
  store i32 0, ptr %out_status, align 4
  br label %chk_oe
chk_oe:
  %has_oe = icmp ne ptr %out_win_err, null
  br i1 %has_oe, label %z_oe, label %chk_req_ptrs
z_oe:
  store i32 0, ptr %out_win_err, align 4
  br label %chk_req_ptrs
chk_req_ptrs:
  %nv = icmp eq ptr %verb_w, null
  %nh = icmp eq ptr %host_w, null
  %np = icmp eq ptr %path_w, null
  %nvh = or i1 %nv, %nh
  %bad_p = or i1 %nvh, %np
  br i1 %bad_p, label %fail_param, label %cv_ua_chk
fail_param:
  br i1 %has_oe, label %st_param, label %ret0
st_param:
  store i32 87, ptr %out_win_err, align 4
  br label %ret0
cv_ua_chk:
  %has_ua = icmp ne ptr %user_agent_w, null
  br i1 %has_ua, label %cv_ua, label %cv_req
cv_ua:
  %ua_a = call ptr @lml_utf16_to_utf8_alloc(ptr %user_agent_w, ptr null)
  %ua_ok = icmp ne ptr %ua_a, null
  br i1 %ua_ok, label %cv_req, label %fail_oom0
cv_req:
  %ua_p = phi ptr [ %ua_a, %cv_ua ], [ null, %cv_ua_chk ]
  %vb_p = call ptr @lml_utf16_to_utf8_alloc(ptr %verb_w, ptr null)
  %hs_p = call ptr @lml_utf16_to_utf8_alloc(ptr %host_w, ptr null)
  %pt_p = call ptr @lml_utf16_to_utf8_alloc(ptr %path_w, ptr null)
  %has_hd = icmp ne ptr %headers_w, null
  br i1 %has_hd, label %cv_hd, label %chk_allocs
cv_hd:
  %hd_a = call ptr @lml_utf16_to_utf8_alloc(ptr %headers_w, ptr null)
  br label %chk_allocs
chk_allocs:
  %hd_p = phi ptr [ %hd_a, %cv_hd ], [ null, %cv_req ]
  %vb_ok = icmp ne ptr %vb_p, null
  %hs_ok = icmp ne ptr %hs_p, null
  %pt_ok = icmp ne ptr %pt_p, null
  %hd_nn = icmp ne ptr %hd_p, null
  %hd_ok = select i1 %has_hd, i1 %hd_nn, i1 true
  %a01 = and i1 %vb_ok, %hs_ok
  %a23 = and i1 %pt_ok, %hd_ok
  %all_ok = and i1 %a01, %a23
  br i1 %all_ok, label %do_call, label %fail_oom_free
do_call:
  %r = call i32 @lml_http_request_u8(ptr %sess, ptr %ua_p, ptr %vb_p, ptr %hs_p, i16 %port, i32 %secure, ptr %pt_p, ptr %hd_p, ptr %req_body, i32 %req_len, i32 %recv_timeout_ms, ptr %out_body, ptr %out_status, ptr %out_win_err)
  call void @lml_free(ptr %ua_p)
  call void @lml_free(ptr %vb_p)
  call void @lml_free(ptr %hs_p)
  call void @lml_free(ptr %pt_p)
  call void @lml_free(ptr %hd_p)
  ret i32 %r
fail_oom_free:
  call void @lml_free(ptr %ua_p)
  call void @lml_free(ptr %vb_p)
  call void @lml_free(ptr %hs_p)
  call void @lml_free(ptr %pt_p)
  call void @lml_free(ptr %hd_p)
  br label %fail_oom0
fail_oom0:
  br i1 %has_oe, label %st_oom, label %ret0
st_oom:
  store i32 8, ptr %out_win_err, align 4
  br label %ret0
ret0:
  ret i32 0
}
