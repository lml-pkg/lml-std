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
declare i32 @pthread_sigmask(i32, ptr, ptr)
declare i32 @sigpending(ptr)
declare i32 @inet_pton(i32, ptr, ptr)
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
declare i32 @X509_VERIFY_PARAM_set1_ip(ptr, ptr, i64)
declare void @SSL_set_hostflags(ptr, i32)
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
@s_http_head = private unnamed_addr constant [5 x i8] c"HEAD\00", align 1
@s_http_post = private unnamed_addr constant [5 x i8] c"POST\00", align 1
@s_http_put = private unnamed_addr constant [4 x i8] c"PUT\00", align 1
@s_http_patch = private unnamed_addr constant [6 x i8] c"PATCH\00", align 1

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

define internal i32 @http_sigpipe_enter(ptr %oldset) nounwind {
entry:
  %set = alloca %struct.SigSet, align 8
  %z = call ptr @memset(ptr %set, i32 0, i64 128)
  ; SIGPIPE = 13 -> bit (13 - 1) = 12 = 4096 in first u64 word on Linux x86_64 & aarch64
  %s0p = getelementptr %struct.SigSet, ptr %set, i64 0, i32 0, i64 0
  store i64 4096, ptr %s0p, align 8
  %z2 = call ptr @memset(ptr %oldset, i32 0, i64 128)
  ; SIG_BLOCK = 0
  %rc = call i32 @pthread_sigmask(i32 0, ptr %set, ptr %oldset)
  %ok = icmp eq i32 %rc, 0
  br i1 %ok, label %snapshot, label %fail
snapshot:
  %pending = call i32 @sigpending(ptr %set)
  %valid = icmp eq i32 %pending, 0
  br i1 %valid, label %check, label %undo
undo:
  ; Snapshot failed. Restore the caller's mask and fail before any TLS I/O.
  %restore = call i32 @pthread_sigmask(i32 2, ptr %oldset, ptr null)
  br label %fail
fail:
  ret i32 -1
check:
  %o0 = load i64, ptr %set, align 8
  %m = and i64 %o0, 4096
  %was = icmp ne i64 %m, 0
  %r = zext i1 %was to i32
  ret i32 %r
}

define internal i32 @http_sigpipe_leave(ptr %oldset, i32 %was_pending) nounwind {
entry:
  %set = alloca %struct.SigSet, align 8
  %ts = alloca %struct.TimeSpec, align 8
  %ep = call ptr @__errno_location()
  %saved_errno = load i32, ptr %ep, align 4
  %already = icmp ne i32 %was_pending, 0
  br i1 %already, label %restore_mask, label %drain_pipe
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
  %rc = call i32 @pthread_sigmask(i32 2, ptr %oldset, ptr null)
  store i32 %saved_errno, ptr %ep, align 4
  ret i32 %rc
}

; ============================================================================
; Session Lifecycle (SSL_CTX cached with spinlock + SSL_CTX_up_ref pin)
; ============================================================================

@g_http_sess_lock = internal global i32 0, align 4

define internal void @http_sess_lock() nounwind {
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

define internal void @http_sess_unlock() nounwind {
entry:
  store atomic i32 0, ptr @g_http_sess_lock release, align 4
  ret void
}

; API: Initialize a fresh session before sharing. HTTPS requires a session. Close after all users finish.
define dso_local void @lml_http_session_init(ptr captures(none) %sess) nounwind memory(argmem: write) {
entry:
  %hp = getelementptr %struct.LmlHttpSession, ptr %sess, i64 0, i32 0
  store ptr null, ptr %hp, align 8
  ret void
}

; Acquires the session's SSL_CTX*, creating one lazily if needed.
; Fails closed if SSL_CTX_set_default_verify_paths() fails.
define internal ptr @http_session_acquire(ptr captures(address_is_null) %sess, i32 %add_ref) nounwind {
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

; Borrow the SSL_CTX without retaining it. Do not race its use with session close.
; API: Borrow the cached platform handle without an extra reference. Do not release it or race use with session_close.
define dso_local ptr @lml_http_session_borrow_handle(ptr captures(address_is_null) %sess, ptr %user_agent_w) nounwind {
entry:
  %ctx = call ptr @http_session_acquire(ptr %sess, i32 0)
  ret ptr %ctx
}

; API: Detach the cached handle. For final shutdown, prevent new requests and wait for all users before closing.
define dso_local void @lml_http_session_close(ptr captures(address_is_null) %sess) nounwind {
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

define internal i8 @http_ascii_lo(i8 %c) nounwind memory(none) {
entry:
  %g1 = icmp uge i8 %c, 65
  %g2 = icmp ule i8 %c, 90
  %up = and i1 %g1, %g2
  %lo = add i8 %c, 32
  %r = select i1 %up, i8 %lo, i8 %c
  ret i8 %r
}

; Case-insensitive exact match of slice [buf, buf+len) against NUL-terminated cstr.
define internal i32 @http_slice_eq_icase(ptr captures(none) %buf, i32 %len, ptr captures(address_is_null) %cstr) nounwind memory(read) {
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
define internal i1 @http_is_tchar(i8 %c) nounwind memory(read) {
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
define internal i32 @http_valid_token_str(ptr captures(address_is_null) %s) nounwind memory(read) {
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

@method_connect = private constant [8 x i8] c"CONNECT\00"
@method_trace = private constant [6 x i8] c"TRACE\00"
@field_agent = private constant [11 x i8] c"user-agent\00"
@field_upgrade = private constant [8 x i8] c"upgrade\00"
@field_te = private constant [3 x i8] c"te\00"
@field_accept_enc = private constant [16 x i8] c"accept-encoding\00"

define internal i1 @method_is(ptr captures(none) %s, ptr captures(none) %method) nounwind memory(read) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %match ]
  %p = getelementptr i8, ptr %s, i64 %i
  %q = getelementptr i8, ptr %method, i64 %i
  %c = load i8, ptr %p, align 1
  %b = load i8, ptr %q, align 1
  %same = icmp eq i8 %c, %b
  br i1 %same, label %match, label %no
match:
  %done = icmp eq i8 %b, 0
  %next = add i64 %i, 1
  br i1 %done, label %yes, label %loop
yes:
  ret i1 true
no:
  ret i1 false
}

define internal i1 @is_hex(i8 %c) nounwind memory(none) {
entry:
  %d = sub i8 %c, 48
  %digit = icmp ult i8 %d, 10
  %lo = or i8 %c, 32
  %a = sub i8 %lo, 97
  %letter = icmp ult i8 %a, 6
  %ok = or i1 %digit, %letter
  ret i1 %ok
}

; Validates origin-form request-target (RFC 9112 §3.2.1): starts with '/', RFC 3986 pchar, slash and query.
define internal i32 @http_valid_origin_path(ptr captures(address_is_null) %s) nounwind memory(read) {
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
  ; The first '?' starts the query. Subsequent '?' and '/' are legal there.
  %d = sub i8 %c, 48
  %digit = icmp ult i8 %d, 10
  %lo = or i8 %c, 32
  %a = sub i8 %lo, 97
  %letter = icmp ult i8 %a, 26
  %alnum = or i1 %digit, %letter
  br i1 %alnum, label %ordinary, label %punct
punct:
  switch i8 %c, label %ret0 [
    i8 37, label %escape
    i8 45, label %ordinary
    i8 46, label %ordinary
    i8 95, label %ordinary
    i8 126, label %ordinary
    i8 33, label %ordinary
    i8 36, label %ordinary
    i8 38, label %ordinary
    i8 39, label %ordinary
    i8 40, label %ordinary
    i8 41, label %ordinary
    i8 42, label %ordinary
    i8 43, label %ordinary
    i8 44, label %ordinary
    i8 59, label %ordinary
    i8 61, label %ordinary
    i8 58, label %ordinary
    i8 64, label %ordinary
    i8 47, label %ordinary
    i8 63, label %ordinary
  ]
escape:
  %p1 = getelementptr i8, ptr %p, i64 1
  %h1 = load i8, ptr %p1, align 1
  %ok1 = call i1 @is_hex(i8 %h1)
  br i1 %ok1, label %escape2, label %ret0
escape2:
  %p2 = getelementptr i8, ptr %p, i64 2
  %h2 = load i8, ptr %p2, align 1
  %ok2 = call i1 @is_hex(i8 %h2)
  br i1 %ok2, label %next, label %ret0
ordinary:
  br label %next
next:
  %step = phi i64 [ 1, %ordinary ], [ 3, %escape2 ]
  %i1 = add i64 %i, %step
  br label %loop
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; Classify before resolution. Numeric labels (including legacy 0x forms)
; must pass strict IP parsing, never fall back to a DNS identity.
; 0 invalid, 1 DNS, 4 IPv4, 16 IPv6. Brackets are IPv6-only.
define internal i32 @host_kind(ptr captures(address_is_null) %s) nounwind memory(read) {
entry:
  %null = icmp eq ptr %s, null
  br i1 %null, label %bad, label %first
first:
  %c0 = load i8, ptr %s, align 1
  %bracket = icmp eq i8 %c0, 91
  br i1 %bracket, label %v6, label %label_start
label_start:
  %start = phi ptr [ %s, %first ], [ %following, %more ]
  %numeric = phi i1 [ true, %first ], [ %still_numeric, %more ]
  %lead = load i8, ptr %start, align 1
  %zero = icmp eq i8 %lead, 48
  br i1 %zero, label %prefix, label %scan
prefix:
  %p1 = getelementptr i8, ptr %start, i64 1
  %second = load i8, ptr %p1, align 1
  %lower = or i8 %second, 32
  %hex = icmp eq i8 %lower, 120
  br label %scan
scan:
  %base16 = phi i1 [ false, %label_start ], [ %hex, %prefix ]
  br label %loop
loop:
  %i = phi i64 [ 0, %scan ], [ %inc, %advance ]
  %still_numeric = phi i1 [ %numeric, %scan ], [ %num_next, %advance ]
  %p = getelementptr i8, ptr %start, i64 %i
  %c = load i8, ptr %p, align 1
  %end = icmp eq i8 %c, 0
  %dot = icmp eq i8 %c, 46
  %stop = or i1 %end, %dot
  br i1 %stop, label %label_end, label %character
character:
  %colon = icmp eq i8 %c, 58
  br i1 %colon, label %v6, label %check
check:
  %d = sub i8 %c, 48
  %digit = icmp ult i8 %d, 10
  %lo = or i8 %c, 32
  %a = sub i8 %lo, 97
  %letter = icmp ult i8 %a, 26
  %dash = icmp eq i8 %c, 45
  %under = icmp eq i8 %c, 95
  %a1 = or i1 %digit, %letter
  %a2 = or i1 %dash, %under
  %ok = or i1 %a1, %a2
  br i1 %ok, label %advance, label %bad
advance:
  %prefix_pos = icmp ult i64 %i, 2
  %hex_digit = call i1 @is_hex(i8 %c)
  %hex_ok = or i1 %prefix_pos, %hex_digit
  %num = select i1 %base16, i1 %hex_ok, i1 %digit
  %num_next = and i1 %still_numeric, %num
  %inc = add i64 %i, 1
  br label %loop
label_end:
  %empty = icmp eq i64 %i, 0
  br i1 %empty, label %bad, label %separator
separator:
  br i1 %end, label %classify, label %more
more:
  %following = getelementptr i8, ptr %p, i64 1
  %after = load i8, ptr %following, align 1
  %root = icmp eq i8 %after, 0
  br i1 %root, label %classify, label %label_start
classify:
  br i1 %still_numeric, label %v4, label %dns
dns:
  ret i32 1
bad:
  ret i32 0
v4:
  ret i32 4
v6:
  ret i32 16
}

; Validates optional single-line header value (blocks CR/LF and CTLs except HTAB).
define internal i32 @http_valid_hdr_val(ptr captures(address_is_null) %s) nounwind memory(read) {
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
  %bounded = icmp ule i64 %i1, 65536
  br i1 %bounded, label %loop, label %ret0
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; Validates optional CRLF-delimited custom request headers ("Name: Value\r\n...").
; Rejects empty lines (\r\n\r\n), bare \r or \n, control bytes, non-tchar/empty header names,
; and caller-supplied framing, connection, upgrade, Accept-Encoding and User-Agent fields.
; Returns validated byte count or -1, with a 64 KiB limit.
define internal i64 @http_validate_headers(ptr captures(address_is_null) %hdrs) nounwind memory(read) {
entry:
  %is_null = icmp eq ptr %hdrs, null
  br i1 %is_null, label %ret1, label %line_start
line_start:
  %pos = phi i64 [ 0, %entry ], [ %next_line, %after_crlf ]
  %p0 = getelementptr i8, ptr %hdrs, i64 %pos
  %c0 = load i8, ptr %p0, align 1
  %at_nul = icmp eq i8 %c0, 0
  br i1 %at_nul, label %ret1, label %name_limit
name_limit:
  %room = icmp ult i64 %pos, 65536
  br i1 %room, label %scan_name, label %ret0
scan_name:
  %ni = phi i64 [ %pos, %name_limit ], [ %ni1, %name_step ]
  %np = getelementptr i8, ptr %hdrs, i64 %ni
  %nc = load i8, ptr %np, align 1
  %is_col = icmp eq i8 %nc, 58 ; ':'
  br i1 %is_col, label %got_colon, label %chk_name_ch
chk_name_ch:
  %nok = call i1 @http_is_tchar(i8 %nc)
  br i1 %nok, label %name_step, label %ret0
name_step:
  %ni1 = add i64 %ni, 1
  %name_ok = icmp ult i64 %ni1, 65536
  br i1 %name_ok, label %scan_name, label %ret0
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
  %m_agent = call i32 @http_slice_eq_icase(ptr %p0, i32 %nlen32, ptr @field_agent)
  %m_upgrade = call i32 @http_slice_eq_icase(ptr %p0, i32 %nlen32, ptr @field_upgrade)
  %m_short_te = call i32 @http_slice_eq_icase(ptr %p0, i32 %nlen32, ptr @field_te)
  %m_accept_enc = call i32 @http_slice_eq_icase(ptr %p0, i32 %nlen32, ptr @field_accept_enc)
  %reserved = or i32 %f01, %f23
  %hop = or i32 %m_upgrade, %m_short_te
  %extra0 = or i32 %hop, %m_agent
  %extra = or i32 %extra0, %m_accept_enc
  %forb = or i32 %reserved, %extra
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
  %line_ok = icmp ule i64 %next_line, 65536
  br i1 %line_ok, label %line_start, label %ret0
chk_v_ch:
  %v_tab = icmp eq i8 %vc, 9
  %v_ge32 = icmp uge i8 %vc, 32
  %v_ne127 = icmp ne i8 %vc, 127
  %v_vis = and i1 %v_ge32, %v_ne127
  %v_ok = or i1 %v_tab, %v_vis
  br i1 %v_ok, label %val_step, label %ret0
val_step:
  %vi1 = add i64 %vi, 1
  %value_ok = icmp ule i64 %vi1, 65536
  br i1 %value_ok, label %scan_val, label %ret0
ret1:
  %length = phi i64 [ 0, %entry ], [ %pos, %line_start ], [ %vi, %scan_val ]
  ret i64 %length
ret0:
  ret i64 -1
}

; Finds "\r\n\r\n" in [buf, buf+len). Returns offset of first '\r' or -1.
define internal i32 @http_find_hdr_end(ptr captures(none) %buf, i32 %len, i32 %start) nounwind memory(read) {
entry:
  %small = icmp slt i32 %len, 4
  br i1 %small, label %not_found, label %prep
prep:
  %lim = sub i32 %len, 3
  br label %loop
loop:
  %i = phi i32 [ %start, %prep ], [ %i1, %next ]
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
define internal i32 @http_parse_status(ptr captures(none) %buf, i32 %hdr_end, ptr captures(none) %minor) nounwind memory(argmem: readwrite) {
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
  %version = sub i8 %b7, 48
  store i8 %version, ptr %minor, align 1
  ret i32 %code
ret0:
  ret i32 0
}

; Bounded lexical primitives shared by transfer-coding metadata and chunk extensions.
define internal i32 @http_skip_ws(ptr captures(none) %s, i32 %start, i32 %end) nounwind memory(read) {
entry:
  br label %loop
loop:
  %i = phi i32 [ %start, %entry ], [ %next, %read ]
  %done = icmp uge i32 %i, %end
  br i1 %done, label %stop, label %read
read:
  %p = getelementptr i8, ptr %s, i32 %i
  %c = load i8, ptr %p, align 1
  %sp = icmp eq i8 %c, 32
  %tab = icmp eq i8 %c, 9
  %ws = or i1 %sp, %tab
  %next = add i32 %i, 1
  br i1 %ws, label %loop, label %stop
stop:
  ret i32 %i
}

define internal i32 @http_token_end(ptr captures(none) %s, i32 %start, i32 %end) nounwind memory(read) {
entry:
  br label %loop
loop:
  %i = phi i32 [ %start, %entry ], [ %next, %read ]
  %done = icmp uge i32 %i, %end
  br i1 %done, label %stop, label %read
read:
  %p = getelementptr i8, ptr %s, i32 %i
  %c = load i8, ptr %p, align 1
  %token = call i1 @http_is_tchar(i8 %c)
  %next = add i32 %i, 1
  br i1 %token, label %loop, label %stop
stop:
  ret i32 %i
}

define internal i1 @http_text_byte(i8 %c) nounwind memory(none) {
entry:
  %tab = icmp eq i8 %c, 9
  %print = icmp uge i8 %c, 32
  %allowed = or i1 %tab, %print
  %not_del = icmp ne i8 %c, 127
  %valid = and i1 %allowed, %not_del
  ret i1 %valid
}

; For a chunk size, parse *( BWS ";" BWS token [ BWS "=" BWS (token / quoted-string) ] ).
; For bodyless Transfer-Encoding, validate a list of codings with name=value parameters.
define internal i1 @http_parameters(ptr captures(none) %s, i32 %start, i32 %end, i1 %codings) nounwind memory(read) {
entry:
  br i1 %codings, label %coding, label %more
coding:
  %from = phi i32 [ %start, %entry ], [ %after_sep, %comma ]
  %cs = call i32 @http_skip_ws(ptr %s, i32 %from, i32 %end)
  %ce = call i32 @http_token_end(ptr %s, i32 %cs, i32 %end)
  %has_code = icmp ugt i32 %ce, %cs
  br i1 %has_code, label %more, label %bad
more:
  %off = phi i32 [ %start, %entry ], [ %ce, %coding ], [ %ne, %flag ], [ %ve, %token ], [ %qn, %quote_end ]
  %done = icmp eq i32 %off, %end
  br i1 %done, label %ok, label %separator
separator:
  %sep = call i32 @http_skip_ws(ptr %s, i32 %off, i32 %end)
  %present = icmp ult i32 %sep, %end
  br i1 %present, label %dispatch, label %bad
dispatch:
  %sp = getelementptr i8, ptr %s, i32 %sep
  %ch = load i8, ptr %sp, align 1
  %after_sep = add i32 %sep, 1
  switch i8 %ch, label %bad [
    i8 59, label %name
    i8 44, label %comma
  ]
comma:
  br i1 %codings, label %coding, label %bad
name:
  %ns = call i32 @http_skip_ws(ptr %s, i32 %after_sep, i32 %end)
  %ne = call i32 @http_token_end(ptr %s, i32 %ns, i32 %end)
  %named = icmp ugt i32 %ne, %ns
  br i1 %named, label %assignment, label %bad
assignment:
  %eq = call i32 @http_skip_ws(ptr %s, i32 %ne, i32 %end)
  %inside = icmp ult i32 %eq, %end
  br i1 %inside, label %equals, label %flag
equals:
  %ep = getelementptr i8, ptr %s, i32 %eq
  %ec = load i8, ptr %ep, align 1
  %assign = icmp eq i8 %ec, 61
  br i1 %assign, label %value, label %flag
flag:
  br i1 %codings, label %bad, label %more
value:
  %eq1 = add i32 %eq, 1
  %vs = call i32 @http_skip_ws(ptr %s, i32 %eq1, i32 %end)
  %has_value = icmp ult i32 %vs, %end
  br i1 %has_value, label %kind, label %bad
kind:
  %vp = getelementptr i8, ptr %s, i32 %vs
  %vc = load i8, ptr %vp, align 1
  %quoted = icmp eq i8 %vc, 34
  %first = add i32 %vs, 1
  br i1 %quoted, label %quote, label %token
token:
  %ve = call i32 @http_token_end(ptr %s, i32 %vs, i32 %end)
  %has_token = icmp ugt i32 %ve, %vs
  br i1 %has_token, label %more, label %bad
quote:
  %q = phi i32 [ %first, %kind ], [ %qn, %text ]
  %escaped = phi i1 [ false, %kind ], [ %escape, %text ]
  %in = icmp ult i32 %q, %end
  br i1 %in, label %byte, label %bad
byte:
  %qp = getelementptr i8, ptr %s, i32 %q
  %qc = load i8, ptr %qp, align 1
  %qn = add i32 %q, 1
  %plain = xor i1 %escaped, true
  %slash = icmp eq i8 %qc, 92
  %escape = and i1 %plain, %slash
  %dq = icmp eq i8 %qc, 34
  %close = and i1 %plain, %dq
  br i1 %close, label %quote_end, label %text
text:
  %valid = call i1 @http_text_byte(i8 %qc)
  br i1 %valid, label %quote, label %bad
quote_end:
  br label %more
ok:
  ret i1 true
bad:
  ret i1 false
}

; Parses strict decimal Content-Length from trimmed slice [val, val+vlen).
; Saturate at cap + 1 so arbitrarily long bodyless metadata is still syntax checked.
define internal i32 @http_parse_cl_val(ptr captures(none) %val, i32 %vlen) nounwind memory(read) {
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
  %sum = add i64 %a10, %d64
  %too_big = icmp ugt i64 %sum, 67108864
  %acc1 = select i1 %too_big, i64 67108865, i64 %sum
  br label %step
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
; (no obs-fold or whitespace before ':'), sole "chunked" Transfer-Encoding for actual
; bodies, and rejects Transfer-Encoding + Content-Length together.
; Returns 1 on valid headers, 0 on any violation.
define internal i32 @http_parse_headers(ptr captures(none) %hdr, i32 %hdr_len, i8 %minor, i1 %bodyless, ptr captures(none) %out_chunked, ptr captures(none) %out_has_cl, ptr captures(none) %out_cl) nounwind memory(argmem: readwrite) {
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
  ; Empty reason phrases are accepted. Otherwise allow HTAB, SP, VCHAR and obs-text.
  %valid_text = call i1 @http_text_byte(i8 %sc)
  br i1 %valid_text, label %skip_status_next, label %ret0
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
  %http10 = icmp eq i8 %minor, 0
  %prev_te = load i32, ptr %had_te, align 4
  %dup_te = icmp ne i32 %prev_te, 0
  %invalid_te = or i1 %http10, %dup_te
  br i1 %invalid_te, label %ret0, label %te_kind
te_kind:
  store i32 1, ptr %had_te, align 4
  br i1 %bodyless, label %te_metadata, label %chk_exact_chunked
te_metadata:
  %syntax = call i1 @http_parameters(ptr %vp, i32 0, i32 %vlen, i1 true)
  br i1 %syntax, label %line_next, label %ret0
chk_exact_chunked:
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
  %malformed = icmp slt i32 %clv, 0
  %oversize = icmp ugt i32 %clv, 67108864
  %cl_bad = select i1 %bodyless, i1 %malformed, i1 %oversize
  br i1 %cl_bad, label %ret0, label %chk_dup_cl
chk_dup_cl:
  %prev_has = load i32, ptr %out_has_cl, align 4
  %had_cl = icmp ne i32 %prev_has, 0
  br i1 %had_cl, label %cmp_dup_cl, label %store_cl
cmp_dup_cl:
  %prev_cl = load i32, ptr %out_cl, align 4
  ; Never infer equality from two saturated lengths.
  %same_value = icmp eq i32 %prev_cl, %clv
  %cl_same = select i1 %oversize, i1 false, i1 %same_value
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

; Parse a complete size line once, including RFC 9112 §7.1.1 extensions.
define internal i32 @http_chunk_size(ptr captures(none) %s, i32 %end) nounwind memory(read) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %digit ]
  %size = phi i32 [ 0, %entry ], [ %value, %digit ]
  %done = icmp eq i32 %i, %end
  br i1 %done, label %extensions, label %read
read:
  %p = getelementptr i8, ptr %s, i32 %i
  %ch = load i8, ptr %p, align 1
  %hex = call i1 @is_hex(i8 %ch)
  br i1 %hex, label %digit, label %extensions
digit:
  %d = sub i8 %ch, 48
  %dec = icmp ult i8 %d, 10
  %lo = or i8 %ch, 32
  %alpha = sub i8 %lo, 87
  %nibble = select i1 %dec, i8 %d, i8 %alpha
  %n = zext i8 %nibble to i32
  %shift = shl i32 %size, 4
  %value = or i32 %shift, %n
  %fits = icmp ule i32 %value, 67108864
  %next = add i32 %i, 1
  br i1 %fits, label %loop, label %bad
extensions:
  %digits = icmp ne i32 %i, 0
  %valid = call i1 @http_parameters(ptr %s, i32 %i, i32 %end, i1 false)
  %ok = and i1 %digits, %valid
  %result = select i1 %ok, i32 %size, i32 -1
  ret i32 %result
bad:
  ret i32 -1
}

define internal i1 @http_trailer(ptr captures(none) %s, i32 %len) nounwind memory(read) {
entry:
  %end = call i32 @http_token_end(ptr %s, i32 0, i32 %len)
  %name = icmp ne i32 %end, 0
  %more = icmp ult i32 %end, %len
  %ok = and i1 %name, %more
  br i1 %ok, label %separator, label %bad
separator:
  %p = getelementptr i8, ptr %s, i32 %end
  %c = load i8, ptr %p, align 1
  %colon = icmp eq i8 %c, 58
  br i1 %colon, label %loop, label %bad
loop:
  %prev = phi i32 [ %end, %separator ], [ %i, %read ]
  %i = add i32 %prev, 1
  %done = icmp eq i32 %i, %len
  br i1 %done, label %good, label %read
read:
  %q = getelementptr i8, ptr %s, i32 %i
  %ch = load i8, ptr %q, align 1
  %valid = call i1 @http_text_byte(i8 %ch)
  br i1 %valid, label %loop, label %bad
good:
  ret i1 true
bad:
  ret i1 false
}

declare void @llvm.memmove.p0.p0.i64(ptr, ptr, i64, i1 immarg)

; Scan and decode in place. Across reads the buffer contains a decoded prefix
; followed by one partial line or payload. Only offsets survive reallocation.
; State: decoded bytes, line cursor, phase (0 size, >0 payload length, -1 trailers),
; total trailer bytes. Return 1 complete, 0 incomplete, -1 malformed.
%struct.ChunkState = type { i32, i32, i32, i32 }

define internal i32 @http_chunked_scan(ptr captures(none) %src, i32 %len, ptr captures(none) %state, ptr captures(none) %raw_len) nounwind memory(argmem: readwrite) {
entry:
  %cursor = getelementptr %struct.ChunkState, ptr %state, i32 0, i32 1
  %phase = getelementptr %struct.ChunkState, ptr %state, i32 0, i32 2
  %trailers = getelementptr %struct.ChunkState, ptr %state, i32 0, i32 3
  %initial = load i32, ptr %state, align 4
  br label %dispatch
dispatch:
  %pos = phi i32 [ %initial, %entry ], [ %after, %size_ok ], [ %after, %trailer_ok ], [ %next, %data_ok ]
  %decoded = load i32, ptr %state, align 4
  %mode = load i32, ptr %phase, align 4
  %avail = sub i32 %len, %pos
  %base = getelementptr i8, ptr %src, i32 %pos
  %dst = getelementptr i8, ptr %src, i32 %decoded
  %payload = icmp sgt i32 %mode, 0
  br i1 %payload, label %data, label %line
data:
  %need = add i32 %mode, 2
  %ready = icmp uge i32 %avail, %need
  br i1 %ready, label %data_eol, label %partial
data_eol:
  %crp = getelementptr i8, ptr %base, i32 %mode
  %lfp = getelementptr i8, ptr %crp, i32 1
  %cr = load i8, ptr %crp, align 1
  %lf = load i8, ptr %lfp, align 1
  %dcr = icmp eq i8 %cr, 13
  %dlf = icmp eq i8 %lf, 10
  %crlf = and i1 %dcr, %dlf
  br i1 %crlf, label %data_ok, label %bad
data_ok:
  %bytes = zext i32 %mode to i64
  call void @llvm.memmove.p0.p0.i64(ptr %dst, ptr %base, i64 %bytes, i1 false)
  %total = add i32 %decoded, %mode
  store i32 %total, ptr %state, align 4
  store i32 0, ptr %phase, align 4
  %next = add i32 %pos, %need
  br label %dispatch
line:
  %tr = icmp eq i32 %mode, -1
  %used = load i32, ptr %trailers, align 4
  %room = sub i32 65536, %used
  %limit = select i1 %tr, i32 %room, i32 8192
  %start = load i32, ptr %cursor, align 4
  br label %scan
scan:
  %i = phi i32 [ %start, %line ], [ %inc, %character ]
  %width = add i32 %i, 2
  %fits = icmp ule i32 %width, %limit
  br i1 %fits, label %check_pair, label %bad
check_pair:
  %pair = icmp ule i32 %width, %avail
  br i1 %pair, label %character, label %save
character:
  %p = getelementptr i8, ptr %base, i32 %i
  %c = load i8, ptr %p, align 1
  %inc = add i32 %i, 1
  %is_cr = icmp eq i8 %c, 13
  br i1 %is_cr, label %check_lf, label %scan
check_lf:
  %q = getelementptr i8, ptr %p, i32 1
  %ch = load i8, ptr %q, align 1
  %is_lf = icmp eq i8 %ch, 10
  br i1 %is_lf, label %line_done, label %bad
line_done:
  store i32 0, ptr %cursor, align 4
  %after = add i32 %pos, %width
  br i1 %tr, label %trailer, label %size
trailer:
  %empty = icmp eq i32 %i, 0
  br i1 %empty, label %finish, label %field
field:
  %valid = call i1 @http_trailer(ptr %base, i32 %i)
  br i1 %valid, label %trailer_ok, label %bad
trailer_ok:
  %tr_bytes = add i32 %used, %width
  store i32 %tr_bytes, ptr %trailers, align 4
  br label %dispatch
size:
  %n = call i32 @http_chunk_size(ptr %base, i32 %i)
  %remaining = sub i32 67108864, %decoded
  %allowed = icmp ule i32 %n, %remaining
  br i1 %allowed, label %size_ok, label %bad
size_ok:
  %zero = icmp eq i32 %n, 0
  %new_mode = select i1 %zero, i32 -1, i32 %n
  store i32 %new_mode, ptr %phase, align 4
  br label %dispatch
finish:
  %exact = icmp eq i32 %after, %len
  br i1 %exact, label %complete, label %bad
complete:
  %discard = sub i32 %len, %decoded
  %old = load i32, ptr %raw_len, align 4
  %final = sub i32 %old, %discard
  store i32 %final, ptr %raw_len, align 4
  ret i32 1
save:
  store i32 %i, ptr %cursor, align 4
  br label %partial
partial:
  ; Compact once when framing was consumed. Never re-copy a growing partial line.
  %gap = sub i32 %pos, %decoded
  %shift = icmp ne i32 %gap, 0
  br i1 %shift, label %compact, label %incomplete
compact:
  %left = zext i32 %avail to i64
  call void @llvm.memmove.p0.p0.i64(ptr %dst, ptr %base, i64 %left, i1 false)
  %before = load i32, ptr %raw_len, align 4
  %shorter = sub i32 %before, %gap
  store i32 %shorter, ptr %raw_len, align 4
  br label %incomplete
incomplete:
  ret i32 0
bad:
  ret i32 -1
}

; Monotonic millisecond helper using CLOCK_MONOTONIC (1)
define internal i64 @http_now_ms() nounwind {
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
  ret i64 -1
}

; Connects TCP socket to host:port with 8s connect timeout (retrying poll on EINTR).
; Returns fd >= 0 on success, or -1 on error (sets out_err to 12007/12002/12029/12004).
define internal i32 @http_tcp_connect(ptr %host_u8, ptr %port_str, i1 %tls, i32 %to_ms, ptr captures(none) %out_err) nounwind {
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
  %start_failed = icmp slt i64 %t_start0, 0
  br i1 %start_failed, label %clock_error, label %iter_loop

clock_error:
  call void @freeaddrinfo(ptr %head)
  store i32 12004, ptr %out_err, align 4 ; internal clock failure
  ret i32 -1

iter_loop:
  %cur = phi ptr [ %head, %iter_init ], [ %nxt, %iter_next ]
  %had_to = phi i32 [ 0, %iter_init ], [ %had_to_n, %iter_next ]
  %is_null = icmp eq ptr %cur, null
  br i1 %is_null, label %fail_conn, label %chk_ai_dead

chk_ai_dead:
  %now_ai = call i64 @http_now_ms()
  %ai_failed = icmp slt i64 %now_ai, 0
  br i1 %ai_failed, label %clock_error, label %check_time
check_time:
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
  %poll_failed = icmp slt i64 %now, 0
  br i1 %poll_failed, label %close_clock, label %remaining
close_clock:
  %cc = call i32 @close(i32 %fd)
  br label %clock_error
remaining:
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
  ; TLS always uses the nonblocking fd. Only plain TCP uses socket timeouts.
  br i1 %tls, label %success, label %plain
plain:
  %fl0 = call i32 (i32, i32, ...) @fcntl(i32 %fd, i32 3, i32 0) ; F_GETFL
  %got_flags = icmp sge i32 %fl0, 0
  br i1 %got_flags, label %set_flags, label %fail_config
set_flags:
  %fl1 = and i32 %fl0, -2049 ; ~O_NONBLOCK
  %fs = call i32 (i32, i32, ...) @fcntl(i32 %fd, i32 4, i32 %fl1) ; F_SETFL
  %flags_ok = icmp eq i32 %fs, 0
  br i1 %flags_ok, label %set_send, label %fail_config
set_send:
  ; SO_SNDTIMEO = 15s
  %tv_s = getelementptr %struct.TimeVal, ptr %tv, i64 0, i32 0
  %tv_u = getelementptr %struct.TimeVal, ptr %tv, i64 0, i32 1
  store i64 15, ptr %tv_s, align 8
  store i64 0, ptr %tv_u, align 8
  %ss1 = call i32 @setsockopt(i32 %fd, i32 1, i32 21, ptr %tv, i32 16) ; SO_SNDTIMEO
  %send_ok = icmp eq i32 %ss1, 0
  br i1 %send_ok, label %set_recv, label %fail_config
set_recv:
  ; SO_RCVTIMEO
  %to_sec32 = sdiv i32 %to_ms, 1000
  %to_rem32 = srem i32 %to_ms, 1000
  %to_usec32 = mul i32 %to_rem32, 1000
  %to_sec = sext i32 %to_sec32 to i64
  %to_usec = sext i32 %to_usec32 to i64
  store i64 %to_sec, ptr %tv_s, align 8
  store i64 %to_usec, ptr %tv_u, align 8
  %ss2 = call i32 @setsockopt(i32 %fd, i32 1, i32 20, ptr %tv, i32 16) ; SO_RCVTIMEO
  %recv_ok = icmp eq i32 %ss2, 0
  br i1 %recv_ok, label %success, label %fail_config
fail_config:
  %closed = call i32 @close(i32 %fd)
  store i32 12029, ptr %out_err, align 4
  ret i32 -1
success:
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

; Run one nonblocking TLS operation (0 connect, 1 write, 2 read).
; Retry with identical arguments only after WANT_READ/WRITE. A zero result
; denotes a clean read EOF, a negative result carries the error in out_err.
define internal i32 @http_tls_io(ptr %ssl, i32 %fd, i32 %op, ptr %buf, i32 %len, i64 %deadline, ptr captures(none) %out_err) nounwind {
entry:
  %pfd = alloca %struct.PollFd, align 4
  %events = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %revents = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  store i32 %fd, ptr %pfd, align 4
  %ep = call ptr @__errno_location()
  br label %attempt
attempt:
  %now = call i64 @http_now_ms()
  %invalid = icmp slt i64 %now, 0
  br i1 %invalid, label %clock_error, label %check
check:
  %expired = icmp sge i64 %now, %deadline
  br i1 %expired, label %timeout, label %dispatch
dispatch:
  store i32 0, ptr %ep, align 4
  switch i32 %op, label %handshake [
    i32 1, label %write
    i32 2, label %read
  ]
handshake:
  call void @ERR_clear_error()
  %hs = call i32 @SSL_connect(ptr %ssl)
  br label %result
write:
  call void @ERR_clear_error()
  %wr = call i32 @SSL_write(ptr %ssl, ptr %buf, i32 %len)
  br label %result
read:
  call void @ERR_clear_error()
  %rd = call i32 @SSL_read(ptr %ssl, ptr %buf, i32 %len)
  br label %result
result:
  %rc = phi i32 [ %hs, %handshake ], [ %wr, %write ], [ %rd, %read ]
  %positive = icmp sgt i32 %rc, 0
  br i1 %positive, label %success, label %classify
success:
  ret i32 %rc
classify:
  %saved_errno = load i32, ptr %ep, align 4
  %error = call i32 @SSL_get_error(ptr %ssl, i32 %rc)
  switch i32 %error, label %fatal [
    i32 2, label %want
    i32 3, label %want
    i32 5, label %syscall
    i32 6, label %closed
  ]
syscall:
  ; SSL_ERROR_SYSCALL is fatal even on EINTR. Preserve kernel ETIMEDOUT.
  %kernel_timeout = icmp eq i32 %saved_errno, 110
  br i1 %kernel_timeout, label %timeout, label %fatal
closed:
  %reading = icmp eq i32 %op, 2
  br i1 %reading, label %eof, label %fatal
eof:
  ret i32 0
want:
  %input = icmp eq i32 %error, 2
  %event = select i1 %input, i16 1, i16 4 ; POLLIN / POLLOUT
  store i16 %event, ptr %events, align 2
  br label %wait
wait:
  %t = call i64 @http_now_ms()
  %failed = icmp slt i64 %t, 0
  br i1 %failed, label %clock_error, label %remaining
remaining:
  %left = sub i64 %deadline, %t
  %late = icmp sle i64 %left, 0
  br i1 %late, label %timeout, label %poll
poll:
  %ms = trunc i64 %left to i32
  store i16 0, ptr %revents, align 2
  %ready = call i32 @poll(ptr %pfd, i64 1, i32 %ms)
  %timed_out = icmp eq i32 %ready, 0
  br i1 %timed_out, label %timeout, label %poll_result
poll_result:
  %ok = icmp sgt i32 %ready, 0
  br i1 %ok, label %attempt, label %interrupted
interrupted:
  %errno = load i32, ptr %ep, align 4
  %intr = icmp eq i32 %errno, 4
  br i1 %intr, label %wait, label %fatal
clock_error:
  store i32 12004, ptr %out_err, align 4
  ret i32 -1
timeout:
  store i32 12002, ptr %out_err, align 4
  ret i32 -1
fatal:
  store i32 12175, ptr %out_err, align 4
  ret i32 -1
}

define internal i32 @http_write_all(ptr %ssl, i32 %fd, ptr %data, i32 %len, i64 %deadline, ptr captures(none) %out_err) nounwind {
entry:
  %tv_send = alloca %struct.TimeVal, align 8
  %last_tv_ms = alloca i64, align 8
  ; Plain TCP initializes SO_SNDTIMEO to 15s in http_tcp_connect.
  store i64 15000, ptr %last_tv_ms, align 8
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
  br i1 %use_ssl, label %wr_ssl, label %wr_tcp_time
wr_ssl:
  %ws = call i32 @http_tls_io(ptr %ssl, i32 %fd, i32 1, ptr %p, i32 %rem, i64 %deadline, ptr %out_err)
  %ws_ok = icmp sgt i32 %ws, 0
  br i1 %ws_ok, label %adv_ssl, label %tls_failed
tls_failed:
  ret i32 0
adv_ssl:
  %off_s = add i32 %off, %ws
  br label %step
wr_tcp_time:
  %t_cur = call i64 @http_now_ms()
  %time_bad = icmp slt i64 %t_cur, 0
  br i1 %time_bad, label %fail_clock, label %wr_tcp_budget
wr_tcp_budget:
  %rem_ms = sub i64 %deadline, %t_cur
  %dead_exp = icmp sle i64 %rem_ms, 0
  br i1 %dead_exp, label %fail_timeout, label %wr_chk_tv
wr_chk_tv:
  %prev_tv = load i64, ptr %last_tv_ms, align 8
  %need_tv = icmp slt i64 %rem_ms, %prev_tv
  br i1 %need_tv, label %wr_update_tv, label %wr_tcp
wr_update_tv:
  %tv_s_val = sdiv i64 %rem_ms, 1000
  %tv_r_val = srem i64 %rem_ms, 1000
  %tv_u_val = mul i64 %tv_r_val, 1000
  %tv_sp = getelementptr %struct.TimeVal, ptr %tv_send, i64 0, i32 0
  %tv_up = getelementptr %struct.TimeVal, ptr %tv_send, i64 0, i32 1
  store i64 %tv_s_val, ptr %tv_sp, align 8
  store i64 %tv_u_val, ptr %tv_up, align 8
  %ss_tv = call i32 @setsockopt(i32 %fd, i32 1, i32 21, ptr %tv_send, i32 16) ; SOL_SOCKET, SO_SNDTIMEO
  %tv_ok = icmp eq i32 %ss_tv, 0
  br i1 %tv_ok, label %wr_record_tv, label %fail_wr_conn
wr_record_tv:
  store i64 %rem_ms, ptr %last_tv_ms, align 8
  br label %wr_tcp
wr_tcp:
  %r64 = zext i32 %rem to i64
  %wt = call i64 @send(i32 %fd, ptr %p, i64 %r64, i32 16384) ; MSG_NOSIGNAL
  %wt_ok = icmp sgt i64 %wt, 0
  br i1 %wt_ok, label %adv_tcp, label %chk_tcp_zero
adv_tcp:
  %wt32 = trunc i64 %wt to i32
  %off_t = add i32 %off, %wt32
  br label %step
chk_tcp_zero:
  %wt_neg = icmp slt i64 %wt, 0
  br i1 %wt_neg, label %chk_tcp_err, label %fail_wr_conn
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
fail_clock:
  store i32 12004, ptr %out_err, align 4
  ret i32 0
fail_timeout:
  store i32 12002, ptr %out_err, align 4
  ret i32 0
fail_wr_conn:
  store i32 12030, ptr %out_err, align 4
  ret i32 0
fail_wr:
  %is_ag = icmp eq i32 %ev, 11
  %is_to = icmp eq i32 %ev, 110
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

; API: Use UTF-8 text, a byte body and milliseconds. HTTPS needs a session. Check both transport result and HTTP status; a response need not be 2xx.
define dso_local i32 @lml_http_request_u8(ptr captures(address_is_null) %sess, ptr %user_agent_u8, ptr %verb_u8, ptr %host_u8, i16 %port, i32 %secure, ptr %path_u8, ptr %headers_u8, ptr %req_body, i32 %req_len, i32 %recv_timeout_ms, ptr %out_body, ptr captures(address_is_null) %out_status, ptr captures(address_is_null) %out_err) nounwind {
entry:
  %port_buf = alloca %struct.LmlByteBuf, align 8
  %host_buf = alloca %struct.LmlByteBuf, align 8
  %req_buf = alloca %struct.LmlByteBuf, align 8
  %raw_buf = alloca %struct.LmlByteBuf, align 8
  %chunk = alloca [4096 x i8], align 1
  %local_err = alloca i32, align 4
  %ip_bytes = alloca [16 x i8], align 4
  %sig_old = alloca %struct.SigSet, align 8
  %hdr_chunked = alloca i32, align 4
  %hdr_has_cl = alloca i32, align 4
  %hdr_cl = alloca i32, align 4
  %inc_parsed = alloca i32, align 4
  %minor_slot = alloca i8, align 1
  %hdr_scan = alloca i32, align 4
  %inc_resp_off = alloca i32, align 4
  %inc_interim = alloca i32, align 4
  %inc_status = alloca i32, align 4
  %inc_body_off = alloca i32, align 4
  %inc_framing = alloca i32, align 4
  %chunks = alloca %struct.ChunkState, align 4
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
  %kind = call i32 @host_kind(ptr %host_u8)
  %kind_ok = icmp ne i32 %kind, 0
  %v_host = zext i1 %kind_ok to i32
  %v_path = call i32 @http_valid_origin_path(ptr %path_u8)
  %v_ua = call i32 @http_valid_hdr_val(ptr %user_agent_u8)
  %header_bytes = call i64 @http_validate_headers(ptr %headers_u8)
  %valid_headers = icmp sge i64 %header_bytes, 0
  %v_hdrs = zext i1 %valid_headers to i32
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
  br i1 %bad_in, label %fail_invalid_param, label %check_method
check_method:
  %connect_method = call i1 @method_is(ptr %verb_u8, ptr @method_connect)
  %trace_method = call i1 @method_is(ptr %verb_u8, ptr @method_trace)
  %trace_body = and i1 %trace_method, %has_body
  %unsupported = or i1 %connect_method, %trace_body
  br i1 %unsupported, label %fail_invalid_param, label %prep_port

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
  %hlen_b = call i32 @lml_str_len(ptr %host_u8)
  %last_index = sub i32 %hlen_b, 1
  %last_p = getelementptr i8, ptr %host_u8, i32 %last_index
  %last_ch = load i8, ptr %last_p, align 1
  br i1 %host_bracketed, label %check_bracket, label %classify_host
check_bracket:
  %closed = icmp eq i8 %last_ch, 93
  %long_enough = icmp sge i32 %hlen_b, 4
  %brackets_ok = and i1 %closed, %long_enough
  br i1 %brackets_ok, label %strip_host_brack, label %invalid_host
strip_host_brack:
  %inner_len = sub i32 %hlen_b, 2
  %inner_p = getelementptr i8, ptr %host_u8, i64 1
  %hb_ok_i = call i32 @lml_buf_push_bytes(ptr %host_buf, ptr %inner_p, i32 %inner_len)
  %hb_ok = icmp ne i32 %hb_ok_i, 0
  br i1 %hb_ok, label %load_unbrack, label %fail_port_oom
load_unbrack:
  %hbdp = getelementptr %struct.LmlByteBuf, ptr %host_buf, i64 0, i32 0
  %host_unbrack = load ptr, ptr %hbdp, align 8
  br label %classify_host
invalid_host:
  store i32 87, ptr %local_err, align 4
  br label %fail_port
fail_port_oom:
  store i32 8, ptr %local_err, align 4
  br label %fail_port
classify_host:
  %conn_host = phi ptr [ %host_u8, %prep_conn_host ], [ %host_unbrack, %load_unbrack ]
  %is_ip = icmp ne i32 %kind, 1
  br i1 %is_ip, label %parse_ip, label %dns_identity
parse_ip:
  %v6 = icmp eq i32 %kind, 16
  %family = select i1 %v6, i32 10, i32 2
  %parsed = call i32 @inet_pton(i32 %family, ptr %conn_host, ptr %ip_bytes)
  %valid_ip = icmp eq i32 %parsed, 1
  br i1 %valid_ip, label %do_conn, label %invalid_host
dns_identity:
  ; Preserve the absolute DNS name for getaddrinfo and Host, omit root dot in TLS.
  %absolute = icmp eq i8 %last_ch, 46
  br i1 %absolute, label %strip_dot, label %do_conn
strip_dot:
  %copy = call i32 @lml_buf_push_bytes(ptr %host_buf, ptr %host_u8, i32 %last_index)
  %copied = icmp ne i32 %copy, 0
  %trimmed = load ptr, ptr %host_buf, align 8
  br i1 %copied, label %do_conn, label %fail_port_oom
do_conn:
  %tls_name = phi ptr [ %trimmed, %strip_dot ], [ %conn_host, %dns_identity ], [ null, %parse_ip ]
  %pdp = getelementptr %struct.LmlByteBuf, ptr %port_buf, i64 0, i32 0
  %port_str = load ptr, ptr %pdp, align 8

  %rt_pos = icmp sgt i32 %recv_timeout_ms, 0
  %rt_ms32 = select i1 %rt_pos, i32 %recv_timeout_ms, i32 30000
  %fd = call i32 @http_tcp_connect(ptr %conn_host, ptr %port_str, i1 %is_sec, i32 %rt_ms32, ptr %local_err)
  %fd_ok = icmp sge i32 %fd, 0
  br i1 %fd_ok, label %chk_tls, label %fail_port

chk_tls:
  %rt_ms64 = zext i32 %rt_ms32 to i64
  %start = call i64 @http_now_ms()
  %deadline = add i64 %start, %rt_ms64
  %clock_bad = icmp slt i64 %start, 0
  br i1 %clock_bad, label %early_clock_error, label %dispatch
early_clock_error:
  store i32 12004, ptr %local_err, align 4
  %early_close = call i32 @close(i32 %fd)
  br label %fail_port
dispatch:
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
  br i1 %is_ip, label %cfg_ip, label %cfg_dns_host
cfg_ip:
  %ip_len = zext i32 %kind to i64
  %ip_ok = call i32 @X509_VERIFY_PARAM_set1_ip(ptr %vparam, ptr %ip_bytes, i64 %ip_len)
  %configured = icmp eq i32 %ip_ok, 1
  br i1 %configured, label %tls_sig_enter, label %fail_tls_nosig
cfg_dns_host:
  ; SSL_CTRL_SET_TLSEXT_HOSTNAME = 55, TLSEXT_NAMETYPE_host_name = 0
  %sni = call i64 @SSL_ctrl(ptr %ssl0, i32 55, i64 0, ptr %tls_name)
  %sni_ok = icmp eq i64 %sni, 1
  br i1 %sni_ok, label %cfg_s1h, label %fail_tls_nosig
cfg_s1h:
  ; X509_CHECK_FLAG_NEVER_CHECK_SUBJECT | NO_PARTIAL_WILDCARDS (0x24)
  call void @SSL_set_hostflags(ptr %ssl0, i32 36)
  %sh1 = call i32 @SSL_set1_host(ptr %ssl0, ptr %tls_name)
  %sh1_ok = icmp eq i32 %sh1, 1
  br i1 %sh1_ok, label %tls_sig_enter, label %fail_tls_nosig
tls_sig_enter:
  %pending_at_entry = call i32 @http_sigpipe_enter(ptr %sig_old)
  %masked = icmp sge i32 %pending_at_entry, 0
  br i1 %masked, label %ssl_connect, label %signal_error
signal_error:
  br label %free_unmasked
ssl_connect:
  %sc = call i32 @http_tls_io(ptr %ssl0, i32 %fd, i32 0, ptr null, i32 0, i64 %deadline, ptr %local_err)
  %sc_ok = icmp eq i32 %sc, 1
  br i1 %sc_ok, label %build_req, label %fail_tls

fail_tls_no_ssl:
  call void @ERR_clear_error()
  store i32 12175, ptr %local_err, align 4
  %cl0 = call i32 @close(i32 %fd)
  br label %fail_port

fail_tls_nosig:
  br label %free_unmasked
free_unmasked:
  %setup_error = phi i32 [ 12175, %fail_tls_nosig ], [ 12004, %signal_error ]
  call void @ERR_clear_error()
  store i32 %setup_error, ptr %local_err, align 4
  call void @SSL_free(ptr %ssl0)
  %cl0b = call i32 @close(i32 %fd)
  br label %fail_port

fail_tls:
  br label %release_failed_tls

build_req:
  %ssl = phi ptr [ null, %dispatch ], [ %ssl0, %ssl_connect ]
  %was_pending = phi i32 [ 1, %dispatch ], [ %pending_at_entry, %ssl_connect ]
  call void @lml_buf_init(ptr %req_buf)
  %r1 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr %verb_u8)
  %r2 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_sp)
  %r3 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr %path_u8)
  %r4 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_v11)
  %ok12 = and i32 %r1, %r2
  %ok34 = and i32 %r3, %r4
  %ok14 = and i32 %ok12, %ok34
  ; RFC 9110 §7.2: wrap bare IPv6 literals (containing ':' and not already bracketed) in '[' ']'
  %host_has_col = icmp eq i32 %kind, 16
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
  %agent = select i1 %ua_null, ptr @s_http_def_ua, ptr %user_agent_u8
  %initial = load i8, ptr %agent, align 1
  %empty_ua = icmp eq i8 %initial, 0
  %use_ua = select i1 %empty_ua, ptr @s_http_def_ua, ptr %agent
  %r6 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_ua_hdr)
  %r7 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr %use_ua)
  %r8 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_conn_hdr)
  %ok67 = and i32 %r6, %r7
  %ok68 = and i32 %ok67, %r8
  %ok2 = and i32 %ok1, %ok68
  ; Emit Content-Length whenever req_len > 0 OR verb is POST/PUT/PATCH (RFC 9110 §8.6)
  %is_post = call i1 @method_is(ptr %verb_u8, ptr @s_http_post)
  %is_put = call i1 @method_is(ptr %verb_u8, ptr @s_http_put)
  %is_patch = call i1 @method_is(ptr %verb_u8, ptr @s_http_patch)
  %post_put = or i1 %is_post, %is_put
  %need_cl_vb = or i1 %post_put, %is_patch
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
  %ch_len = trunc i64 %header_bytes to i32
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
  ; Dedicated 15-second upload deadline (matching Windows WinHttpSetTimeouts and SO_SNDTIMEO).
  %t_send0 = call i64 @http_now_ms()
  %send_clk_bad = icmp slt i64 %t_send0, 0
  br i1 %send_clk_bad, label %fail_send_clock, label %send_req_do
fail_send_clock:
  call void @lml_buf_free(ptr %req_buf)
  store i32 12004, ptr %local_err, align 4
  br label %fail_conn_open
send_req_do:
  %send_deadline = add i64 %t_send0, 15000
  %rdp = getelementptr %struct.LmlByteBuf, ptr %req_buf, i64 0, i32 0
  %rlp = getelementptr %struct.LmlByteBuf, ptr %req_buf, i64 0, i32 1
  %rdata = load ptr, ptr %rdp, align 8
  %rlen = load i32, ptr %rlp, align 4
  %w_ok = call i32 @http_write_all(ptr %ssl, i32 %fd, ptr %rdata, i32 %rlen, i64 %send_deadline, ptr %local_err)
  call void @lml_buf_free(ptr %req_buf)
  %wb = icmp ne i32 %w_ok, 0
  br i1 %wb, label %recv_init, label %fail_conn_open

recv_init:
  call void @lml_buf_init(ptr %raw_buf)
  store i32 0, ptr %inc_parsed, align 4
  store i32 0, ptr %hdr_scan, align 4
  store i32 0, ptr %inc_resp_off, align 4
  store i32 0, ptr %inc_interim, align 4
  store i32 0, ptr %inc_status, align 4
  store i32 0, ptr %inc_body_off, align 4
  store i32 0, ptr %inc_framing, align 4
  store %struct.ChunkState zeroinitializer, ptr %chunks, align 4
  store i32 0, ptr %hdr_chunked, align 4
  store i32 0, ptr %hdr_has_cl, align 4
  store i32 0, ptr %hdr_cl, align 4
  ; Start the receive timeout budget after upload completes (matching WinHTTP).
  %t_recv0 = call i64 @http_now_ms()
  %recv_deadline = add i64 %t_recv0, %rt_ms64
  store i64 %rt_ms64, ptr %last_tv_ms, align 8
  %is_head = call i1 @method_is(ptr %verb_u8, ptr @s_http_head)
  %recv_clock_bad = icmp slt i64 %t_recv0, 0
  br i1 %recv_clock_bad, label %fail_clock, label %recv_loop

recv_loop:
  br i1 %is_sec, label %rd_ssl, label %tcp_time
tcp_time:
  %t_cur = call i64 @http_now_ms()
  %time_bad = icmp slt i64 %t_cur, 0
  br i1 %time_bad, label %fail_clock, label %tcp_budget
tcp_budget:
  %rem_ms = sub i64 %recv_deadline, %t_cur
  %dead_exp = icmp sle i64 %rem_ms, 0
  br i1 %dead_exp, label %fail_timeout, label %chk_tighten_tv

chk_tighten_tv:
  %prev_tv = load i64, ptr %last_tv_ms, align 8
  %need_tv = icmp slt i64 %rem_ms, %prev_tv
  br i1 %need_tv, label %update_tv, label %rd_tcp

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
  %tv_ok = icmp eq i32 %ss_tv, 0
  br i1 %tv_ok, label %record_tv, label %fail_transport
record_tv:
  store i64 %rem_ms, ptr %last_tv_ms, align 8
  br label %rd_tcp

rd_ssl:
  %ns = call i32 @http_tls_io(ptr %ssl, i32 %fd, i32 2, ptr %chunk, i32 4096, i64 %recv_deadline, ptr %local_err)
  %ns_pos = icmp sgt i32 %ns, 0
  br i1 %ns_pos, label %push_raw, label %chk_ssl_end
chk_ssl_end:
  %clean = icmp eq i32 %ns, 0
  br i1 %clean, label %on_eof, label %fail_recv

rd_tcp:
  %nt = call i64 @recv(i32 %fd, ptr %chunk, i64 4096, i32 0)
  %nt_pos = icmp sgt i64 %nt, 0
  br i1 %nt_pos, label %push_tcp, label %chk_tcp_end
push_tcp:
  %nt32 = trunc i64 %nt to i32
  br label %push_raw
push_raw:
  %read_n = phi i32 [ %ns, %rd_ssl ], [ %nt32, %push_tcp ]
  %pt = call i32 @lml_buf_push_bytes(ptr %raw_buf, ptr %chunk, i32 %read_n)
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
  %offset = load i32, ptr %hdr_scan, align 4
  %he = call i32 @http_find_hdr_end(ptr %rp, i32 %rem_r, i32 %offset)
  %has_he = icmp sge i32 %he, 0
  br i1 %has_he, label %inc_got_hdr, label %partial_header
partial_header:
  ; Retain only the possible CRLFCRLF overlap for the next search.
  %tail = sub i32 %rem_r, 3
  %positive = icmp sgt i32 %tail, 0
  %resume = select i1 %positive, i32 %tail, i32 0
  store i32 %resume, ptr %hdr_scan, align 4
  %room = icmp ult i32 %rem_r, 65536
  br i1 %room, label %recv_loop, label %fail_parse
inc_got_hdr:
  %fits = icmp ule i32 %he, 65532
  br i1 %fits, label %status_line, label %fail_parse
status_line:
  %st_cur = call i32 @http_parse_status(ptr %rp, i32 %he, ptr %minor_slot)
  %st_ok = icmp sgt i32 %st_cur, 0
  %not_101 = icmp ne i32 %st_cur, 101
  %supported = and i1 %st_ok, %not_101
  br i1 %supported, label %validate_response, label %fail_parse
validate_response:
  %minor = load i8, ptr %minor_slot, align 1
  %interim = icmp ult i32 %st_cur, 200
  %is_204 = icmp eq i32 %st_cur, 204
  %is_304 = icmp eq i32 %st_cur, 304
  %no_content = or i1 %is_204, %is_304
  %no_body = or i1 %is_head, %no_content
  %bodyless = or i1 %interim, %no_body
  %ph_ok = call i32 @http_parse_headers(ptr %rp, i32 %he, i8 %minor, i1 %bodyless, ptr %hdr_chunked, ptr %hdr_has_cl, ptr %hdr_cl)
  %ph_b = icmp ne i32 %ph_ok, 0
  br i1 %ph_b, label %classify_response, label %fail_parse
classify_response:
  br i1 %interim, label %inc_skip_interim, label %inc_set_framing

inc_skip_interim:
  %ic0 = load i32, ptr %inc_interim, align 4
  %ic1 = add i32 %ic0, 1
  %too_many = icmp sgt i32 %ic1, 16
  br i1 %too_many, label %fail_parse, label %inc_adv_interim
inc_adv_interim:
  store i32 0, ptr %hdr_scan, align 4
  store i32 %ic1, ptr %inc_interim, align 4
  %adv_h = add i32 %he, 4
  %next_ro = add i32 %ro, %adv_h
  store i32 %next_ro, ptr %inc_resp_off, align 4
  br label %inc_hdr_loop

inc_set_framing:
  store i32 1, ptr %inc_parsed, align 4
  store i32 %st_cur, ptr %inc_status, align 4
  %bo_rel = add i32 %he, 4
  %bo_abs = add i32 %ro, %bo_rel
  store i32 %bo_abs, ptr %inc_body_off, align 4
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
  switch i32 %fr_mode, label %check_eof_size [
    i32 1, label %extract_body
    i32 2, label %chk_cl_done
    i32 3, label %chk_chunked_done
  ]

check_eof_size:
  %over = icmp ugt i32 %cur_bl, 67108864
  br i1 %over, label %fail_oom, label %recv_loop

chk_cl_done:
  %need_cl = load i32, ptr %hdr_cl, align 4
  %cl_ready = icmp sge i32 %cur_bl, %need_cl
  br i1 %cl_ready, label %extract_body, label %recv_loop

chk_chunked_done:
  %cbo64 = zext i32 %cur_bo to i64
  %cbp = getelementptr i8, ptr %ap_d, i64 %cbo64
  %cscan = call i32 @http_chunked_scan(ptr %cbp, i32 %cur_bl, ptr %chunks, ptr %ap_lp)
  %cs_done = icmp eq i32 %cscan, 1
  br i1 %cs_done, label %extract_body, label %chk_cs_err
chk_cs_err:
  %cs_bad = icmp slt i32 %cscan, 0
  br i1 %cs_bad, label %fail_parse, label %recv_loop

on_eof:
  %eof_p = load i32, ptr %inc_parsed, align 4
  %eof_has_hdr = icmp ne i32 %eof_p, 0
  %eof_mode = load i32, ptr %inc_framing, align 4
  %until_close = icmp eq i32 %eof_mode, 0
  %complete = and i1 %eof_has_hdr, %until_close
  br i1 %complete, label %extract_body, label %fail_parse

fail_clock:
  store i32 12004, ptr %local_err, align 4
  br label %fail_recv
fail_timeout:
  store i32 12002, ptr %local_err, align 4
  br label %fail_recv

fail_oom:
  store i32 8, ptr %local_err, align 4
  br label %fail_recv

fail_rd:
  %ep_r = call ptr @__errno_location()
  %ev_r = load i32, ptr %ep_r, align 4
  %r_ag = icmp eq i32 %ev_r, 11
  %r_to = icmp eq i32 %ev_r, 110
  %r_timed = or i1 %r_ag, %r_to
  %rec = select i1 %r_timed, i32 12002, i32 12030
  store i32 %rec, ptr %local_err, align 4
  br label %fail_recv

fail_parse:
  br label %fail_transport
fail_transport:
  store i32 12030, ptr %local_err, align 4
  br label %fail_recv
fail_recv:
  call void @lml_buf_free(ptr %raw_buf)
  br label %fail_conn_open

extract_body:
  %before_copy = call i64 @http_now_ms()
  %bad_clock = icmp slt i64 %before_copy, 0
  br i1 %bad_clock, label %fail_clock, label %check_deadline
check_deadline:
  %expired = icmp sge i64 %before_copy, %recv_deadline
  br i1 %expired, label %fail_timeout, label %copy_body
copy_body:
  %out_len = getelementptr %struct.LmlByteBuf, ptr %out_body, i32 0, i32 1
  %saved = load i32, ptr %out_len, align 4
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
    i32 2, label %verify_cl
  ]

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
  br i1 %is_sec, label %shut_ssl, label %final_time
shut_ssl:
  %sh_r = call i32 @SSL_shutdown(ptr %ssl)
  call void @SSL_free(ptr %ssl)
  call void @ERR_clear_error()
  %restore = call i32 @http_sigpipe_leave(ptr %sig_old, i32 %was_pending)
  %restored = icmp eq i32 %restore, 0
  br i1 %restored, label %final_time, label %rollback
final_time:
  %finished = call i64 @http_now_ms()
  %clock_ok = icmp sge i64 %finished, 0
  %on_time = icmp slt i64 %finished, %recv_deadline
  %success = and i1 %clock_ok, %on_time
  %time_error = select i1 %clock_ok, i32 12002, i32 12004
  br i1 %success, label %publish, label %rollback
rollback:
  %final_error = phi i32 [ 12004, %shut_ssl ], [ %time_error, %final_time ]
  store i32 %final_error, ptr %local_err, align 4
  store i32 %saved, ptr %out_len, align 4
  %out_data = load ptr, ptr %out_body, align 8
  %allocated = icmp ne ptr %out_data, null
  br i1 %allocated, label %terminate, label %close_fd_f
terminate:
  %nul = getelementptr i8, ptr %out_data, i32 %saved
  store i8 0, ptr %nul, align 1
  br label %close_fd_f
publish:
  br i1 %has_os, label %st_status, label %close_fd_ok
st_status:
  store i32 %st, ptr %out_status, align 4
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
  br label %release_failed_tls
release_failed_tls:
  %failed_ssl = phi ptr [ %ssl0, %fail_tls ], [ %ssl, %free_ssl_f ]
  %pending_before = phi i32 [ %pending_at_entry, %fail_tls ], [ %was_pending, %free_ssl_f ]
  call void @SSL_free(ptr %failed_ssl)
  call void @ERR_clear_error()
  %mask_rc = call i32 @http_sigpipe_leave(ptr %sig_old, i32 %pending_before)
  %mask_ok = icmp eq i32 %mask_rc, 0
  br i1 %mask_ok, label %close_fd_f, label %fail_restore
fail_restore:
  store i32 12004, ptr %local_err, align 4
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

; API: Use UTF-16 text, a byte body and milliseconds. HTTPS needs a session. Check both transport result and HTTP status; a response need not be 2xx.
define dso_local i32 @lml_http_request_w(ptr captures(address_is_null) %sess, ptr %user_agent_w, ptr %verb_w, ptr %host_w, i16 %port, i32 %secure, ptr %path_w, ptr %headers_w, ptr %req_body, i32 %req_len, i32 %recv_timeout_ms, ptr %out_body, ptr captures(address_is_null) %out_status, ptr captures(address_is_null) %out_win_err) nounwind {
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
