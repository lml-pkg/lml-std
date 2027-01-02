; lml/http -- Thread-safe WinHTTP client.
; Spinlock + refcount-pinned WinHTTP session lifecycle (automatic proxy -> default proxy fallback)
; preventing session handle UAF on concurrent lml_http_session_close(),
; and generic HTTP/HTTPS request helper writing responses into LmlByteBuf.

%struct.LmlByteBuf = type { ptr, i32, i32 }
; Thread-safe WinHTTP session container (0: internal WinHttpRef*, 8-byte ABI preserved)
%struct.LmlHttpSession = type { ptr }
; Refcounted HINTERNET wrapper: { ptr hsession, i32 refcount }
%struct.WinHttpRef = type { ptr, i32 }

; lml/core imports
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)

; Win32 imports
declare dllimport i32 @GetLastError()
declare dllimport i64 @GetTickCount64()
declare dllimport i32 @SwitchToThread()
declare dllimport ptr @WinHttpOpen(ptr, i32, ptr, ptr, i32)
declare dllimport i32 @WinHttpSetTimeouts(ptr, i32, i32, i32, i32)
declare dllimport i32 @WinHttpSetOption(ptr, i32, ptr, i32)
declare dllimport ptr @WinHttpConnect(ptr, ptr, i16 zeroext, i32)
declare dllimport ptr @WinHttpOpenRequest(ptr, ptr, ptr, ptr, ptr, ptr, i32)
declare dllimport i32 @WinHttpAddRequestHeaders(ptr, ptr, i32, i32)
declare dllimport i32 @WinHttpSendRequest(ptr, ptr, i32, ptr, i32, i32, i64)
declare dllimport i32 @WinHttpReceiveResponse(ptr, ptr)
declare dllimport i32 @WinHttpQueryHeaders(ptr, i32, ptr, ptr, ptr, ptr)
declare dllimport i32 @WinHttpReadData(ptr, ptr, i32, ptr)
declare dllimport i32 @WinHttpCloseHandle(ptr)

; Default User-Agent: "lml-http/0.1"
@w_lml_default_ua = private unnamed_addr constant [13 x i16] [i16 108, i16 109, i16 108, i16 45, i16 104, i16 116, i16 116, i16 112, i16 47, i16 48, i16 46, i16 49, i16 0], align 2

; RFC 9110 §5.6.2 tchar lookup table (0..127)
@c_win_http_tchar = private unnamed_addr constant [128 x i8] [
  i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0,
  i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0,
  i8 0, i8 1, i8 0, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0, i8 0, i8 1, i8 1, i8 0, i8 1, i8 1, i8 0,
  i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0,
  i8 0, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1,
  i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0, i8 0, i8 0, i8 1, i8 1,
  i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1,
  i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0, i8 1, i8 0, i8 1, i8 0
], align 1

; Forbidden caller-supplied framing/connection header names (lowercase ASCII)
@s_win_hdr_host = private unnamed_addr constant [5 x i8] c"host\00", align 1
@s_win_hdr_cl   = private unnamed_addr constant [15 x i8] c"content-length\00", align 1
@s_win_hdr_te   = private unnamed_addr constant [18 x i8] c"transfer-encoding\00", align 1
@s_win_hdr_conn = private unnamed_addr constant [11 x i8] c"connection\00", align 1

@g_win_http_lock = internal global i32 0, align 4

define internal void @win_sess_lock() nounwind {
entry:
  br label %spin
spin:
  %old = atomicrmw xchg ptr @g_win_http_lock, i32 1 acquire, align 4
  %got = icmp eq i32 %old, 0
  br i1 %got, label %done, label %yield
yield:
  %y = call i32 @SwitchToThread()
  br label %spin
done:
  ret void
}

define internal void @win_sess_unlock() nounwind {
entry:
  store atomic i32 0, ptr @g_win_http_lock release, align 4
  ret void
}

define internal void @win_ref_release(ptr %ref) nounwind {
entry:
  %is_null = icmp eq ptr %ref, null
  br i1 %is_null, label %done, label %dec
dec:
  %rcp = getelementptr %struct.WinHttpRef, ptr %ref, i64 0, i32 1
  %old = atomicrmw sub ptr %rcp, i32 1 acq_rel, align 4
  %last = icmp eq i32 %old, 1
  br i1 %last, label %destroy, label %done
destroy:
  %hp = getelementptr %struct.WinHttpRef, ptr %ref, i64 0, i32 0
  %h = load ptr, ptr %hp, align 8
  %has_h = icmp ne ptr %h, null
  br i1 %has_h, label %cl_h, label %fr_ref
cl_h:
  %r = call i32 @WinHttpCloseHandle(ptr %h)
  br label %fr_ref
fr_ref:
  call void @lml_free(ptr %ref)
  br label %done
done:
  ret void
}

; API: Initialize a fresh session before sharing. HTTPS requires a session. Close after all users finish.
define dso_local void @lml_http_session_init(ptr captures(none) %sess) nounwind memory(argmem: write) {
entry:
  %hp = getelementptr %struct.LmlHttpSession, ptr %sess, i64 0, i32 0
  store ptr null, ptr %hp, align 8
  ret void
}

; Open a session with one reference. Save errors before any cleanup.
define internal ptr @win_new_session(ptr %user_agent_w, ptr captures(address_is_null) %out_h, ptr captures(none) %err) nounwind {
entry:
  %sec_proto = alloca i32, align 4
  %ua_null = icmp eq ptr %user_agent_w, null
  %ua = select i1 %ua_null, ptr @w_lml_default_ua, ptr %user_agent_w
  %s1 = call ptr @WinHttpOpen(ptr %ua, i32 4, ptr null, ptr null, i32 0)
  %ok1 = icmp ne ptr %s1, null
  br i1 %ok1, label %setup, label %open_def
open_def:
  %s2 = call ptr @WinHttpOpen(ptr %ua, i32 0, ptr null, ptr null, i32 0)
  %ok2 = icmp ne ptr %s2, null
  br i1 %ok2, label %setup, label %ret_null
setup:
  %s = phi ptr [ %s1, %entry ], [ %s2, %open_def ]
  ; Pin TLS 1.2+ (WINHTTP_OPTION_SECURE_PROTOCOLS=84, TLS1_2|TLS1_3 = 0x2800 = 10240).
  ; Fall back to TLS 1.2 only (0x0800 = 2048) on older Windows builds lacking TLS 1.3 flag support.
  store i32 10240, ptr %sec_proto, align 4
  %sp1 = call i32 @WinHttpSetOption(ptr %s, i32 84, ptr %sec_proto, i32 4)
  %sp1_ok = icmp ne i32 %sp1, 0
  br i1 %sp1_ok, label %set_to, label %try_tls12
try_tls12:
  store i32 2048, ptr %sec_proto, align 4
  %sp2 = call i32 @WinHttpSetOption(ptr %s, i32 84, ptr %sec_proto, i32 4)
  %sp2_ok = icmp ne i32 %sp2, 0
  br i1 %sp2_ok, label %set_to, label %fail_timeout
set_to:
  %to = call i32 @WinHttpSetTimeouts(ptr %s, i32 8000, i32 8000, i32 30000, i32 30000)
  %to_ok = icmp ne i32 %to, 0
  br i1 %to_ok, label %allocate, label %fail_timeout
fail_timeout:
  %timeout_error = call i32 @GetLastError()
  store i32 %timeout_error, ptr %err, align 4
  br label %close
allocate:
  %ref = call ptr @lml_alloc_zero(i64 16)
  %ref_ok = icmp ne ptr %ref, null
  br i1 %ref_ok, label %init_ref, label %fail_alloc
fail_alloc:
  store i32 8, ptr %err, align 4
  br label %close
close:
  %cl_a = call i32 @WinHttpCloseHandle(ptr %s)
  ret ptr null
init_ref:
  %rhp = getelementptr %struct.WinHttpRef, ptr %ref, i64 0, i32 0
  %rrcp = getelementptr %struct.WinHttpRef, ptr %ref, i64 0, i32 1
  store ptr %s, ptr %rhp, align 8
  store i32 1, ptr %rrcp, align 4
  %has_oh = icmp ne ptr %out_h, null
  br i1 %has_oh, label %st_oh, label %ret_ref
st_oh:
  store ptr %s, ptr %out_h, align 8
  br label %ret_ref
ret_ref:
  ret ptr %ref
ret_null:
  %open_error = call i32 @GetLastError()
  store i32 %open_error, ptr %err, align 4
  ret ptr null
}

; Acquires the session's WinHttpRef*, creating one lazily if needed.
; Loads HINTERNET into *out_h (if non-null) BEFORE releasing @g_win_http_lock so
; @lml_http_session_borrow_handle never dereferences WinHttpRef after unlock.
; When add_ref != 0, bumps the atomic refcount under the lock; caller releases via @win_ref_release().
define internal ptr @win_session_acquire(ptr captures(address_is_null) %sess, ptr %user_agent_w, i32 %add_ref, ptr captures(address_is_null) %out_h, ptr captures(none) %err) nounwind {
entry:
  %s_null = icmp eq ptr %sess, null
  br i1 %s_null, label %ret_null, label %lock_read
lock_read:
  %hp = getelementptr %struct.LmlHttpSession, ptr %sess, i64 0, i32 0
  %has_oh = icmp ne ptr %out_h, null
  call void @win_sess_lock()
  %r0 = load ptr, ptr %hp, align 8
  %has = icmp ne ptr %r0, null
  br i1 %has, label %got_existing, label %unlock_create
got_existing:
  %r0_hp = getelementptr %struct.WinHttpRef, ptr %r0, i64 0, i32 0
  %h0 = load ptr, ptr %r0_hp, align 8
  br i1 %has_oh, label %st_h0, label %chk_ref0
st_h0:
  store ptr %h0, ptr %out_h, align 8
  br label %chk_ref0
chk_ref0:
  %want_ref = icmp ne i32 %add_ref, 0
  br i1 %want_ref, label %ref_existing, label %unlock_ret_r0
ref_existing:
  %rcp0 = getelementptr %struct.WinHttpRef, ptr %r0, i64 0, i32 1
  %prev0 = atomicrmw add ptr %rcp0, i32 1 acq_rel, align 4
  call void @win_sess_unlock()
  ret ptr %r0
unlock_ret_r0:
  call void @win_sess_unlock()
  ret ptr %r0
unlock_create:
  call void @win_sess_unlock()
  %ref = call ptr @win_new_session(ptr %user_agent_w, ptr null, ptr %err)
  %ref_ok = icmp ne ptr %ref, null
  br i1 %ref_ok, label %install, label %ret_null
install:
  %s = load ptr, ptr %ref, align 8
  %rrcp = getelementptr %struct.WinHttpRef, ptr %ref, i64 0, i32 1
  call void @win_sess_lock()
  %r1 = load ptr, ptr %hp, align 8
  %still_null = icmp eq ptr %r1, null
  br i1 %still_null, label %install_new, label %lost_race
install_new:
  store ptr %ref, ptr %hp, align 8
  br i1 %has_oh, label %st_h_new, label %chk_ref_new
st_h_new:
  store ptr %s, ptr %out_h, align 8
  br label %chk_ref_new
chk_ref_new:
  %want_ref2 = icmp ne i32 %add_ref, 0
  br i1 %want_ref2, label %ref_new, label %unlock_ret_new
ref_new:
  %prev1 = atomicrmw add ptr %rrcp, i32 1 acq_rel, align 4
  call void @win_sess_unlock()
  ret ptr %ref
unlock_ret_new:
  call void @win_sess_unlock()
  ret ptr %ref
lost_race:
  %r1_hp = getelementptr %struct.WinHttpRef, ptr %r1, i64 0, i32 0
  %h1 = load ptr, ptr %r1_hp, align 8
  br i1 %has_oh, label %st_h_lost, label %chk_ref_lost
st_h_lost:
  store ptr %h1, ptr %out_h, align 8
  br label %chk_ref_lost
chk_ref_lost:
  %want_ref3 = icmp ne i32 %add_ref, 0
  br i1 %want_ref3, label %ref_lost, label %unlock_free_lost
ref_lost:
  %rcp2 = getelementptr %struct.WinHttpRef, ptr %r1, i64 0, i32 1
  %prev2 = atomicrmw add ptr %rcp2, i32 1 acq_rel, align 4
  call void @win_sess_unlock()
  %cl_l1 = call i32 @WinHttpCloseHandle(ptr %s)
  call void @lml_free(ptr %ref)
  ret ptr %r1
unlock_free_lost:
  call void @win_sess_unlock()
  %cl_l2 = call i32 @WinHttpCloseHandle(ptr %s)
  call void @lml_free(ptr %ref)
  ret ptr %r1
ret_null:
  ret ptr null
}

; Returns a borrowed HINTERNET session handle (NOT refcount-pinned; caller must not race
; external use of the returned handle against @lml_http_session_close).
; API: Borrow the cached platform handle without an extra reference. Do not release it or race use with session_close.
define dso_local ptr @lml_http_session_borrow_handle(ptr captures(address_is_null) %sess, ptr %user_agent_w) nounwind {
entry:
  %session_err = alloca i32, align 4
  %h_slot = alloca ptr, align 8
  store ptr null, ptr %h_slot, align 8
  %ref = call ptr @win_session_acquire(ptr %sess, ptr %user_agent_w, i32 0, ptr %h_slot, ptr %session_err)
  %h = load ptr, ptr %h_slot, align 8
  ret ptr %h
}

; API: Detach the cached handle. For final shutdown, prevent new requests and wait for all users before closing.
define dso_local void @lml_http_session_close(ptr captures(address_is_null) %sess) nounwind {
entry:
  %s_null = icmp eq ptr %sess, null
  br i1 %s_null, label %done, label %lock_clear
lock_clear:
  %hp = getelementptr %struct.LmlHttpSession, ptr %sess, i64 0, i32 0
  call void @win_sess_lock()
  %old = load ptr, ptr %hp, align 8
  store ptr null, ptr %hp, align 8
  call void @win_sess_unlock()
  %has = icmp ne ptr %old, null
  br i1 %has, label %do_close, label %done
do_close:
  call void @win_ref_release(ptr %old)
  br label %done
done:
  ret void
}

; ============================================================================
; UTF-16 Request Validation Helpers (matching Linux RFC 9110/9112 rules)
; ============================================================================

define internal i1 @win_is_tchar_w(i16 %c) nounwind memory(read) {
entry:
  %ascii = icmp ult i16 %c, 128
  br i1 %ascii, label %lu, label %ret_f
lu:
  %idx = zext i16 %c to i64
  %tp = getelementptr [128 x i8], ptr @c_win_http_tchar, i64 0, i64 %idx
  %tv = load i8, ptr %tp, align 1
  %ok = icmp ne i8 %tv, 0
  ret i1 %ok
ret_f:
  ret i1 false
}

define internal i32 @win_valid_token_w(ptr captures(address_is_null) %s) #1 {
entry:
  %is_null = icmp eq ptr %s, null
  br i1 %is_null, label %ret0, label %chk_first
chk_first:
  %c0 = load i16, ptr %s, align 2
  %empty = icmp eq i16 %c0, 0
  br i1 %empty, label %ret0, label %loop
loop:
  %i = phi i64 [ 0, %chk_first ], [ %i1, %next ]
  %p = getelementptr i16, ptr %s, i64 %i
  %c = load i16, ptr %p, align 2
  %end = icmp eq i16 %c, 0
  br i1 %end, label %ret1, label %chk
chk:
  %ok = call i1 @win_is_tchar_w(i16 %c)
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

define internal i1 @method_is(ptr captures(none) %s, ptr captures(none) %method) #1 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %match ]
  %p = getelementptr i16, ptr %s, i64 %i
  %q = getelementptr i8, ptr %method, i64 %i
  %c = load i16, ptr %p, align 2
  %b = load i8, ptr %q, align 1
  %ascii = zext i8 %b to i16
  %same = icmp eq i16 %c, %ascii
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

define internal i1 @is_hex(i16 %c) nounwind memory(none) {
entry:
  %d = sub i16 %c, 48
  %digit = icmp ult i16 %d, 10
  %lo = or i16 %c, 32
  %a = sub i16 %lo, 97
  %letter = icmp ult i16 %a, 6
  %ok = or i1 %digit, %letter
  ret i1 %ok
}

; Validates origin-form UTF-16 path: non-null, starts with '/', RFC 3986 pchar, slash and query.
define internal i32 @win_valid_origin_path_w(ptr captures(address_is_null) %s) #1 {
entry:
  %is_null = icmp eq ptr %s, null
  br i1 %is_null, label %ret0, label %chk_slash
chk_slash:
  %c0 = load i16, ptr %s, align 2
  %is_sl = icmp eq i16 %c0, 47 ; '/'
  br i1 %is_sl, label %loop, label %ret0
loop:
  %i = phi i64 [ 1, %chk_slash ], [ %i1, %next ]
  %p = getelementptr i16, ptr %s, i64 %i
  %c = load i16, ptr %p, align 2
  %end = icmp eq i16 %c, 0
  br i1 %end, label %ret1, label %chk
chk:
  ; The first '?' starts the query. Subsequent '?' and '/' are legal there.
  %d = sub i16 %c, 48
  %digit = icmp ult i16 %d, 10
  %lo = or i16 %c, 32
  %a = sub i16 %lo, 97
  %letter = icmp ult i16 %a, 26
  %alnum = or i1 %digit, %letter
  br i1 %alnum, label %ordinary, label %punct
punct:
  switch i16 %c, label %ret0 [
    i16 37, label %escape
    i16 45, label %ordinary
    i16 46, label %ordinary
    i16 95, label %ordinary
    i16 126, label %ordinary
    i16 33, label %ordinary
    i16 36, label %ordinary
    i16 38, label %ordinary
    i16 39, label %ordinary
    i16 40, label %ordinary
    i16 41, label %ordinary
    i16 42, label %ordinary
    i16 43, label %ordinary
    i16 44, label %ordinary
    i16 59, label %ordinary
    i16 61, label %ordinary
    i16 58, label %ordinary
    i16 64, label %ordinary
    i16 47, label %ordinary
    i16 63, label %ordinary
  ]
escape:
  %p1 = getelementptr i16, ptr %p, i64 1
  %h1 = load i16, ptr %p1, align 2
  %ok1 = call i1 @is_hex(i16 %h1)
  br i1 %ok1, label %escape2, label %ret0
escape2:
  %p2 = getelementptr i16, ptr %p, i64 2
  %h2 = load i16, ptr %p2, align 2
  %ok2 = call i1 @is_hex(i16 %h2)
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
define internal i32 @host_kind(ptr captures(address_is_null) %s) #1 {
entry:
  %null = icmp eq ptr %s, null
  br i1 %null, label %bad, label %first
first:
  %c0 = load i16, ptr %s, align 2
  %bracket = icmp eq i16 %c0, 91
  br i1 %bracket, label %v6, label %label_start
label_start:
  %start = phi ptr [ %s, %first ], [ %following, %more ]
  %numeric = phi i1 [ true, %first ], [ %still_numeric, %more ]
  %lead = load i16, ptr %start, align 2
  %zero = icmp eq i16 %lead, 48
  br i1 %zero, label %prefix, label %scan
prefix:
  %p1 = getelementptr i16, ptr %start, i64 1
  %second = load i16, ptr %p1, align 2
  %lower = or i16 %second, 32
  %hex = icmp eq i16 %lower, 120
  br label %scan
scan:
  %base16 = phi i1 [ false, %label_start ], [ %hex, %prefix ]
  br label %loop
loop:
  %i = phi i64 [ 0, %scan ], [ %inc, %advance ]
  %still_numeric = phi i1 [ %numeric, %scan ], [ %num_next, %advance ]
  %p = getelementptr i16, ptr %start, i64 %i
  %c = load i16, ptr %p, align 2
  %end = icmp eq i16 %c, 0
  %dot = icmp eq i16 %c, 46
  %stop = or i1 %end, %dot
  br i1 %stop, label %label_end, label %character
character:
  %colon = icmp eq i16 %c, 58
  br i1 %colon, label %v6, label %check
check:
  %d = sub i16 %c, 48
  %digit = icmp ult i16 %d, 10
  %lo = or i16 %c, 32
  %a = sub i16 %lo, 97
  %letter = icmp ult i16 %a, 26
  %dash = icmp eq i16 %c, 45
  %under = icmp eq i16 %c, 95
  %a1 = or i1 %digit, %letter
  %a2 = or i1 %dash, %under
  %ok = or i1 %a1, %a2
  br i1 %ok, label %advance, label %bad
advance:
  %prefix_pos = icmp ult i64 %i, 2
  %hex_digit = call i1 @is_hex(i16 %c)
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
  %following = getelementptr i16, ptr %p, i64 1
  %after = load i16, ptr %following, align 2
  %root = icmp eq i16 %after, 0
  br i1 %root, label %classify, label %label_start
classify:
  br i1 %still_numeric, label %v4, label %dns
dns:
  ret i32 1
bad:
  ret i32 0
v4:
  %ip4 = call i1 @win_ipv4(ptr %s, i16 0)
  %kind4 = select i1 %ip4, i32 4, i32 0
  ret i32 %kind4
v6:
  %ip6 = call i1 @win_ipv6(ptr %s, i1 %bracket)
  %kind6 = select i1 %ip6, i32 16, i32 0
  ret i32 %kind6
}

; Four decimal octets, no leading zeroes. The terminator may be ']'.
define internal i1 @win_ipv4(ptr captures(none) %s, i16 %term) #1 {
entry:
  br label %group
group:
  %p = phi ptr [ %s, %entry ], [ %next, %dot ]
  %n = phi i32 [ 1, %entry ], [ %n1, %dot ]
  br label %digit
digit:
  %i = phi i64 [ 0, %group ], [ %i1, %step ]
  %acc = phi i32 [ 0, %group ], [ %val, %step ]
  %q = getelementptr i16, ptr %p, i64 %i
  %c = load i16, ptr %q, align 2
  %d = sub i16 %c, 48
  %num = icmp ult i16 %d, 10
  %first = icmp eq i64 %i, 0
  br i1 %num, label %decimal, label %end
decimal:
  %nz = icmp ne i32 %acc, 0
  %canonical = or i1 %first, %nz
  %ten = mul i32 %acc, 10
  %ext = zext i16 %d to i32
  %val = add i32 %ten, %ext
  %fits = icmp ule i32 %val, 255
  %ok = and i1 %canonical, %fits
  br i1 %ok, label %step, label %bad
step:
  %i1 = add i64 %i, 1
  br label %digit
end:
  br i1 %first, label %bad, label %separator
separator:
  %last = icmp eq i32 %n, 4
  br i1 %last, label %finish, label %dot
dot:
  %sep = icmp eq i16 %c, 46
  %n1 = add i32 %n, 1
  %next = getelementptr i16, ptr %q, i64 1
  br i1 %sep, label %group, label %bad
finish:
  %done = icmp eq i16 %c, %term
  ret i1 %done
bad:
  ret i1 false
}

; Count 16-bit groups. A single '::' must elide at least one group.
define internal i1 @win_ipv6(ptr captures(none) %s, i1 %bracket) #1 {
entry:
  %skip = zext i1 %bracket to i64
  %start = getelementptr i16, ptr %s, i64 %skip
  %term = select i1 %bracket, i16 93, i16 0
  %first = load i16, ptr %start, align 2
  %leading = icmp eq i16 %first, 58
  br i1 %leading, label %colon, label %group
colon:
  %mark = phi ptr [ %start, %entry ], [ %q, %separator ]
  %count = phi i32 [ 0, %entry ], [ %n1, %separator ]
  %seen = phi i1 [ false, %entry ], [ %compressed, %separator ]
  %next = getelementptr i16, ptr %mark, i64 1
  %ch = load i16, ptr %next, align 2
  %double = icmp eq i16 %ch, 58
  br i1 %double, label %compress, label %single
single:
  %empty = icmp eq i32 %count, 0
  br i1 %empty, label %bad, label %group
compress:
  br i1 %seen, label %bad, label %after_double
after_double:
  %after = getelementptr i16, ptr %next, i64 1
  %a = load i16, ptr %after, align 2
  %trailing = icmp eq i16 %a, %term
  br i1 %trailing, label %finish, label %group
group:
  %p = phi ptr [ %start, %entry ], [ %next, %single ], [ %after, %after_double ]
  %n = phi i32 [ 0, %entry ], [ %count, %single ], [ %count, %after_double ]
  %compressed = phi i1 [ false, %entry ], [ %seen, %single ], [ true, %after_double ]
  %room = icmp ult i32 %n, 8
  br i1 %room, label %digit, label %bad
digit:
  %i = phi i64 [ 0, %group ], [ %inc, %advance ]
  %q = getelementptr i16, ptr %p, i64 %i
  %c = load i16, ptr %q, align 2
  %hex = call i1 @is_hex(i16 %c)
  br i1 %hex, label %advance, label %end
advance:
  %inc = add i64 %i, 1
  %fits = icmp ule i64 %inc, 4
  br i1 %fits, label %digit, label %bad
end:
  %nonempty = icmp ne i64 %i, 0
  br i1 %nonempty, label %check_tail, label %bad
check_tail:
  %dot = icmp eq i16 %c, 46
  br i1 %dot, label %tail, label %check_end
tail:
  %valid = call i1 @win_ipv4(ptr %p, i16 %term)
  %n2 = add i32 %n, 2
  br i1 %valid, label %tail_end, label %bad
tail_end:
  %cursor = phi ptr [ %q, %tail ], [ %cursor1, %tail_end ]
  %tc = load i16, ptr %cursor, align 2
  %cursor1 = getelementptr i16, ptr %cursor, i64 1
  %stop = icmp eq i16 %tc, %term
  br i1 %stop, label %finish, label %tail_end
check_end:
  %n1 = add i32 %n, 1
  %done = icmp eq i16 %c, %term
  br i1 %done, label %finish, label %separator
separator:
  %sep = icmp eq i16 %c, 58
  br i1 %sep, label %colon, label %bad
finish:
  %last = phi ptr [ %after, %after_double ], [ %cursor, %tail_end ], [ %q, %check_end ]
  %total = phi i32 [ %count, %after_double ], [ %n2, %tail_end ], [ %n1, %check_end ]
  %gap = phi i1 [ true, %after_double ], [ %compressed, %tail_end ], [ %compressed, %check_end ]
  %full = icmp eq i32 %total, 8
  %short = icmp ult i32 %total, 8
  %groups_ok = select i1 %gap, i1 %short, i1 %full
  %eop = getelementptr i16, ptr %last, i64 %skip
  %e = load i16, ptr %eop, align 2
  %nul = icmp eq i16 %e, 0
  %ok = and i1 %groups_ok, %nul
  ret i1 %ok
bad:
  ret i1 false
}

; Validates optional single-line UTF-16 header value (blocks CR/LF and CTLs except HTAB).
define internal i32 @win_valid_hdr_val_w(ptr captures(address_is_null) %s) #1 {
entry:
  %is_null = icmp eq ptr %s, null
  br i1 %is_null, label %ret1, label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %p = getelementptr i16, ptr %s, i64 %i
  %c = load i16, ptr %p, align 2
  %end = icmp eq i16 %c, 0
  br i1 %end, label %ret1, label %chk
chk:
  %is_tab = icmp eq i16 %c, 9
  %ge32 = icmp uge i16 %c, 32
  %le255 = icmp ule i16 %c, 255
  %ne127 = icmp ne i16 %c, 127
  %in_rng = and i1 %ge32, %le255
  %vis = and i1 %in_rng, %ne127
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

; Case-insensitive exact match of UTF-16 slice [wbuf, wbuf+wlen) against lowercase ASCII [ascii, ascii+alen).
define internal i32 @win_wslice_eq_icase(ptr captures(none) %wbuf, i64 %wlen, ptr captures(none) %ascii, i64 %alen) #1 {
entry:
  %same_l = icmp eq i64 %wlen, %alen
  br i1 %same_l, label %loop, label %ret0
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %done = icmp sge i64 %i, %wlen
  br i1 %done, label %ret1, label %cmp
cmp:
  %wp = getelementptr i16, ptr %wbuf, i64 %i
  %ap = getelementptr i8, ptr %ascii, i64 %i
  %wc = load i16, ptr %wp, align 2
  %ac = load i8, ptr %ap, align 1
  %up1 = icmp uge i16 %wc, 65
  %up2 = icmp ule i16 %wc, 90
  %is_up = and i1 %up1, %up2
  %wc_lo = add i16 %wc, 32
  %w_norm = select i1 %is_up, i16 %wc_lo, i16 %wc
  %ac16 = zext i8 %ac to i16
  %eq = icmp eq i16 %w_norm, %ac16
  br i1 %eq, label %next, label %ret0
next:
  %i1 = add i64 %i, 1
  br label %loop
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; Validates optional CRLF-delimited UTF-16 request headers ("Name: Value\r\n...").
; Rejects empty lines, bare \r/\n, CTLs, non-tchar/empty names, code units > 255,
; and caller-supplied framing, connection, upgrade, Accept-Encoding and User-Agent fields.
define internal i32 @win_validate_headers_w(ptr captures(address_is_null) %hdrs) #1 {
entry:
  %is_null = icmp eq ptr %hdrs, null
  br i1 %is_null, label %ret1, label %line_start
line_start:
  %pos = phi i64 [ 0, %entry ], [ %next_line, %after_crlf ]
  %p0 = getelementptr i16, ptr %hdrs, i64 %pos
  %c0 = load i16, ptr %p0, align 2
  %at_nul = icmp eq i16 %c0, 0
  br i1 %at_nul, label %ret1, label %name_limit
name_limit:
  %room = icmp ult i64 %pos, 65536
  br i1 %room, label %scan_name, label %ret0
scan_name:
  %ni = phi i64 [ %pos, %name_limit ], [ %ni1, %name_step ]
  %np = getelementptr i16, ptr %hdrs, i64 %ni
  %nc = load i16, ptr %np, align 2
  %is_col = icmp eq i16 %nc, 58 ; ':'
  br i1 %is_col, label %got_colon, label %chk_name_ch
chk_name_ch:
  %nok = call i1 @win_is_tchar_w(i16 %nc)
  br i1 %nok, label %name_step, label %ret0
name_step:
  %ni1 = add i64 %ni, 1
  %name_ok = icmp ult i64 %ni1, 65536
  br i1 %name_ok, label %scan_name, label %ret0
got_colon:
  %nlen = sub i64 %ni, %pos
  %has_name = icmp sgt i64 %nlen, 0
  br i1 %has_name, label %chk_forbidden, label %ret0
chk_forbidden:
  %m_host = call i32 @win_wslice_eq_icase(ptr %p0, i64 %nlen, ptr @s_win_hdr_host, i64 4)
  %m_cl = call i32 @win_wslice_eq_icase(ptr %p0, i64 %nlen, ptr @s_win_hdr_cl, i64 14)
  %m_te = call i32 @win_wslice_eq_icase(ptr %p0, i64 %nlen, ptr @s_win_hdr_te, i64 17)
  %m_cn = call i32 @win_wslice_eq_icase(ptr %p0, i64 %nlen, ptr @s_win_hdr_conn, i64 10)
  %f01 = or i32 %m_host, %m_cl
  %f23 = or i32 %m_te, %m_cn
  %m_agent = call i32 @win_wslice_eq_icase(ptr %p0, i64 %nlen, ptr @field_agent, i64 10)
  %m_upgrade = call i32 @win_wslice_eq_icase(ptr %p0, i64 %nlen, ptr @field_upgrade, i64 7)
  %m_short_te = call i32 @win_wslice_eq_icase(ptr %p0, i64 %nlen, ptr @field_te, i64 2)
  %m_accept_enc = call i32 @win_wslice_eq_icase(ptr %p0, i64 %nlen, ptr @field_accept_enc, i64 15)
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
  %vp = getelementptr i16, ptr %hdrs, i64 %vi
  %vc = load i16, ptr %vp, align 2
  %v_nul = icmp eq i16 %vc, 0
  br i1 %v_nul, label %ret1, label %chk_v_cr
chk_v_cr:
  %v_cr = icmp eq i16 %vc, 13
  br i1 %v_cr, label %chk_v_lf, label %chk_v_ch
chk_v_lf:
  %vi_p1 = add i64 %vi, 1
  %vlp = getelementptr i16, ptr %hdrs, i64 %vi_p1
  %vlc = load i16, ptr %vlp, align 2
  %is_lf = icmp eq i16 %vlc, 10
  br i1 %is_lf, label %after_crlf, label %ret0
after_crlf:
  %next_line = add i64 %vi, 2
  %line_ok = icmp ule i64 %next_line, 65536
  br i1 %line_ok, label %line_start, label %ret0
chk_v_ch:
  %v_tab = icmp eq i16 %vc, 9
  %v_ge32 = icmp uge i16 %vc, 32
  %v_le255 = icmp ule i16 %vc, 255
  %v_ne127 = icmp ne i16 %vc, 127
  %v_rng = and i1 %v_ge32, %v_le255
  %v_vis = and i1 %v_rng, %v_ne127
  %v_ok = or i1 %v_tab, %v_vis
  br i1 %v_ok, label %val_step, label %ret0
val_step:
  %vi1 = add i64 %vi, 1
  %value_ok = icmp ule i64 %vi1, 65536
  br i1 %value_ok, label %scan_val, label %ret0
ret1:
  ret i32 1
ret0:
  ret i32 0
}

declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
@w_agent_prefix = private constant [12 x i16] [i16 85, i16 115, i16 101, i16 114, i16 45, i16 65, i16 103, i16 101, i16 110, i16 116, i16 58, i16 32]

; Override even a cached session's agent. Only this singleton uses ADD | REPLACE.
define internal i32 @win_add_agent(ptr %req, ptr captures(address_is_null) %user_agent) #0 {
entry:
  %null = icmp eq ptr %user_agent, null
  %ua = select i1 %null, ptr @w_lml_default_ua, ptr %user_agent
  %first = load i16, ptr %ua, align 2
  %empty = icmp eq i16 %first, 0
  %value = select i1 %empty, ptr @w_lml_default_ua, ptr %ua
  br label %length
length:
  %n = phi i64 [ 0, %entry ], [ %next, %length ]
  %p = getelementptr i16, ptr %value, i64 %n
  %c = load i16, ptr %p, align 2
  %next = add i64 %n, 1
  %end = icmp eq i16 %c, 0
  br i1 %end, label %allocate, label %length
allocate:
  %chars = add i64 %n, 12
  %bytes = shl i64 %n, 1
  %size = add i64 %bytes, 26
  %buf = call ptr @lml_alloc_zero(i64 %size)
  %oom = icmp eq ptr %buf, null
  br i1 %oom, label %fail, label %add
fail:
  ret i32 8
add:
  call void @llvm.memcpy.p0.p0.i64(ptr %buf, ptr @w_agent_prefix, i64 24, i1 false)
  %dst = getelementptr i16, ptr %buf, i64 12
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %value, i64 %bytes, i1 false)
  %len = trunc i64 %chars to i32
  %rc = call i32 @WinHttpAddRequestHeaders(ptr %req, ptr %buf, i32 %len, i32 -1610612736)
  %ok = icmp ne i32 %rc, 0
  br i1 %ok, label %free, label %error
error:
  %last = call i32 @GetLastError()
  %missing = icmp eq i32 %last, 0
  %le = select i1 %missing, i32 12004, i32 %last
  br label %free
free:
  %code = phi i32 [ 0, %add ], [ %le, %error ]
  call void @lml_free(ptr %buf)
  ret i32 %code
}

; Performs an HTTP or HTTPS request.
; - sess: LmlHttpSession* (required for HTTPS; optional null allowed for plain HTTP)
; - user_agent_w: UTF-16 User-Agent (null or empty selects the default)
; - verb_w: UTF-16 HTTP verb ("GET", "POST", etc., RFC 9110 tchar token)
; - host_w: UTF-16 host name / IP literal
; - port: non-zero TCP port (e.g., 443 or 80)
; - secure: non-zero for HTTPS (WINHTTP_FLAG_SECURE)
; - path_w: UTF-16 origin-form request path + query (starting with "/")
; - headers_w: optional UTF-16 CRLF-separated custom fields (see README for reserved names)
; - req_body / req_len: optional request body bytes (null/0 if none; negative req_len or null with >0 rejected)
; - recv_timeout_ms: receive timeout in ms (if <= 0, defaults to 30000)
; - out_body: LmlByteBuf* to append response bytes into (64 MiB cap; rolled back on error)
; - out_status: optional ptr to i32 HTTP status code
; - out_win_err: optional ptr to i32 Win32 error code on failure
; Automatic redirects are disabled (WINHTTP_OPTION_REDIRECT_POLICY_NEVER).
; Returns 1 if an HTTP response was received, 0 on transport/parameter error.
; API: Use UTF-16 text, a byte body and milliseconds. HTTPS needs a session. Check both transport result and HTTP status; a response need not be 2xx.
define dso_local i32 @lml_http_request_w(ptr captures(address_is_null) %sess, ptr %user_agent_w, ptr %verb_w, ptr %host_w, i16 %port, i32 %secure, ptr %path_w, ptr %headers_w, ptr %req_body, i32 %req_len, i32 %recv_timeout_ms, ptr %out_body, ptr captures(address_is_null) %out_status, ptr captures(address_is_null) %out_win_err) #0 {
entry:
  %st = alloca i32, align 4
  %st_sz = alloca i32, align 4
  %session_err = alloca i32, align 4
  %read_n = alloca i32, align 4
  %redir_pol = alloca i32, align 4
  %h_slot = alloca ptr, align 8
  %tot_read = alloca i32, align 4
  %last_to = alloca i32, align 4
  %chunk = alloca [4096 x i8], align 1
  %has_os = icmp ne ptr %out_status, null
  br i1 %has_os, label %z_st, label %chk_oe
z_st:
  store i32 0, ptr %out_status, align 4
  br label %chk_oe
chk_oe:
  %has_oe = icmp ne ptr %out_win_err, null
  br i1 %has_oe, label %z_oe, label %validate_args
z_oe:
  store i32 0, ptr %out_win_err, align 4
  br label %validate_args
validate_args:
  %is_sec = icmp ne i32 %secure, 0
  %null_s = icmp eq ptr %sess, null
  %bad_sess = and i1 %is_sec, %null_s
  %zero_port = icmp eq i16 %port, 0
  %neg_len = icmp slt i32 %req_len, 0
  %pos_len = icmp sgt i32 %req_len, 0
  %null_body = icmp eq ptr %req_body, null
  %bad_body = and i1 %pos_len, %null_body
  %null_ob = icmp eq ptr %out_body, null
  %v_verb = call i32 @win_valid_token_w(ptr %verb_w)
  %kind = call i32 @host_kind(ptr %host_w)
  %kind_ok = icmp ne i32 %kind, 0
  %v_host = zext i1 %kind_ok to i32
  %v_path = call i32 @win_valid_origin_path_w(ptr %path_w)
  %v_ua = call i32 @win_valid_hdr_val_w(ptr %user_agent_w)
  %v_hdrs = call i32 @win_validate_headers_w(ptr %headers_w)
  %ok_v1 = and i32 %v_verb, %v_host
  %ok_v2 = and i32 %v_path, %v_ua
  %ok_v3 = and i32 %ok_v1, %ok_v2
  %ok_str_i = and i32 %ok_v3, %v_hdrs
  %bad_str = icmp eq i32 %ok_str_i, 0
  %e0 = or i1 %neg_len, %bad_body
  %e1 = or i1 %bad_sess, %zero_port
  %e2 = or i1 %null_ob, %bad_str
  %e01 = or i1 %e0, %e1
  %bad_arg = or i1 %e01, %e2
  br i1 %bad_arg, label %fail_param, label %check_method
check_method:
  %connect_method = call i1 @method_is(ptr %verb_w, ptr @method_connect)
  %trace_method = call i1 @method_is(ptr %verb_w, ptr @method_trace)
  %trace_body = and i1 %trace_method, %pos_len
  %unsupported = or i1 %connect_method, %trace_body
  br i1 %unsupported, label %fail_param, label %get_sess
fail_param:
  br i1 %has_oe, label %st_param, label %ret0
st_param:
  store i32 87, ptr %out_win_err, align 4 ; ERROR_INVALID_PARAMETER
  br label %ret0
get_sess:
  %ob_lp0 = getelementptr %struct.LmlByteBuf, ptr %out_body, i64 0, i32 1
  %saved_ob_len = load i32, ptr %ob_lp0, align 4
  store ptr null, ptr %h_slot, align 8
  br i1 %null_s, label %get_temp_sess, label %get_shared_sess
get_temp_sess:
  %ref_tmp = call ptr @win_new_session(ptr %user_agent_w, ptr %h_slot, ptr %session_err)
  br label %chk_sess
get_shared_sess:
  %ref_sh = call ptr @win_session_acquire(ptr %sess, ptr %user_agent_w, i32 1, ptr %h_slot, ptr %session_err)
  br label %chk_sess
chk_sess:
  %ref = phi ptr [ %ref_tmp, %get_temp_sess ], [ %ref_sh, %get_shared_sess ]
  %s_ok = icmp ne ptr %ref, null
  br i1 %s_ok, label %connect, label %fail_le
connect:
  %hs = load ptr, ptr %h_slot, align 8
  %conn = call ptr @WinHttpConnect(ptr %hs, ptr %host_w, i16 zeroext %port, i32 0)
  %c_ok = icmp ne ptr %conn, null
  br i1 %c_ok, label %open_req, label %fail_le_pin
open_req:
  ; WINHTTP_FLAG_SECURE = 0x00800000 (8388608)
  %flags = select i1 %is_sec, i32 8388608, i32 0
  %req = call ptr @WinHttpOpenRequest(ptr %conn, ptr %verb_w, ptr %path_w, ptr null, ptr null, ptr null, i32 %flags)
  %r_ok = icmp ne ptr %req, null
  br i1 %r_ok, label %set_opts, label %fail_conn
set_opts:
  ; Disable automatic redirects: WINHTTP_OPTION_REDIRECT_POLICY(88) = WINHTTP_OPTION_REDIRECT_POLICY_NEVER(0)
  store i32 0, ptr %redir_pol, align 4
  %so_r = call i32 @WinHttpSetOption(ptr %req, i32 88, ptr %redir_pol, i32 4)
  %so_ok = icmp ne i32 %so_r, 0
  br i1 %so_ok, label %set_to, label %fail_req
set_to:
  %to_pos = icmp sgt i32 %recv_timeout_ms, 0
  %use_to = select i1 %to_pos, i32 %recv_timeout_ms, i32 30000
  %to_r = call i32 @WinHttpSetTimeouts(ptr %req, i32 8000, i32 8000, i32 15000, i32 %use_to)
  %to_ok = icmp ne i32 %to_r, 0
  br i1 %to_ok, label %agent, label %fail_req
agent:
  %ua_err = call i32 @win_add_agent(ptr %req, ptr %user_agent_w)
  %ua_ok = icmp eq i32 %ua_err, 0
  br i1 %ua_ok, label %check_headers, label %request_error
check_headers:
  %has_hdr = icmp ne ptr %headers_w, null
  br i1 %has_hdr, label %line, label %send_req
line:
  %start = phi ptr [ %headers_w, %check_headers ], [ %following, %advance ]
  br label %scan
scan:
  %n = phi i32 [ 0, %line ], [ %n1, %scan ]
  %p = getelementptr i16, ptr %start, i32 %n
  %c = load i16, ptr %p, align 2
  %end = icmp eq i16 %c, 0
  %cr = icmp eq i16 %c, 13
  %stop = or i1 %end, %cr
  %n1 = add i32 %n, 1
  br i1 %stop, label %line_end, label %scan
line_end:
  %empty = icmp eq i32 %n, 0
  br i1 %empty, label %send_req, label %add_hdr
add_hdr:
  ; ADD only. Keep repeated caller fields, excluding CRLF from the length.
  %ah = call i32 @WinHttpAddRequestHeaders(ptr %req, ptr %start, i32 %n, i32 536870912)
  %ah_ok = icmp ne i32 %ah, 0
  br i1 %ah_ok, label %advance, label %fail_req
advance:
  %following = getelementptr i16, ptr %p, i64 2
  br i1 %end, label %send_req, label %line
send_req:
  %send_ptr = select i1 %pos_len, ptr %req_body, ptr null
  %sr = call i32 @WinHttpSendRequest(ptr %req, ptr null, i32 0, ptr %send_ptr, i32 %req_len, i32 %req_len, i64 0)
  %sr_ok = icmp ne i32 %sr, 0
  br i1 %sr_ok, label %recv_resp, label %fail_req
recv_resp:
  %resp_start = call i64 @GetTickCount64()
  %use_to64 = zext i32 %use_to to i64
  %resp_deadline = add i64 %resp_start, %use_to64
  %rr = call i32 @WinHttpReceiveResponse(ptr %req, ptr null)
  %rr_ok = icmp ne i32 %rr, 0
  br i1 %rr_ok, label %query_st, label %fail_req
query_st:
  store i32 0, ptr %st, align 4
  store i32 4, ptr %st_sz, align 4
  store i32 0, ptr %tot_read, align 4
  store i32 %use_to, ptr %last_to, align 4
  ; WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER = 0x20000013 (536870931)
  %qh = call i32 @WinHttpQueryHeaders(ptr %req, i32 536870931, ptr null, ptr %st, ptr %st_sz, ptr null)
  %qh_ok = icmp ne i32 %qh, 0
  br i1 %qh_ok, label %read_loop, label %fail_req
read_loop:
  ; Enforce an overall receive deadline across all body chunks (Slowloris protection).
  %now_ms = call i64 @GetTickCount64()
  %rem_ms = sub i64 %resp_deadline, %now_ms
  %expired = icmp sle i64 %rem_ms, 0
  br i1 %expired, label %fail_timeout, label %set_rem_to
set_rem_to:
  %rem_big = icmp ugt i64 %rem_ms, 2147483647
  %rem_cl = select i1 %rem_big, i64 2147483647, i64 %rem_ms
  %rem_to = trunc i64 %rem_cl to i32
  ; Only update WinHttpSetTimeouts when remaining budget drops by >= 100 ms (or any ms near expiry).
  %prev_to = load i32, ptr %last_to, align 4
  %to_diff = sub i32 %prev_to, %rem_to
  %changed_enough = icmp sge i32 %to_diff, 100
  %near_end = icmp sle i32 %rem_to, 100
  %changed_any = icmp slt i32 %rem_to, %prev_to
  %want_near = and i1 %near_end, %changed_any
  %need_set_to = or i1 %changed_enough, %want_near
  br i1 %need_set_to, label %apply_rem_to, label %do_read
apply_rem_to:
  %rto = call i32 @WinHttpSetTimeouts(ptr %req, i32 8000, i32 8000, i32 15000, i32 %rem_to)
  %rto_ok = icmp ne i32 %rto, 0
  br i1 %rto_ok, label %save_rem_to, label %fail_req
save_rem_to:
  store i32 %rem_to, ptr %last_to, align 4
  br label %do_read
do_read:
  store i32 0, ptr %read_n, align 4
  %rd = call i32 @WinHttpReadData(ptr %req, ptr %chunk, i32 4096, ptr %read_n)
  %rd_ok = icmp ne i32 %rd, 0
  br i1 %rd_ok, label %push_chunk, label %fail_req
push_chunk:
  %rn = load i32, ptr %read_n, align 4
  %has_rn = icmp ugt i32 %rn, 0
  br i1 %has_rn, label %chk_cap, label %done_ok
chk_cap:
  ; Cap total HTTP response body at 64 MiB (67108864 bytes), matching Linux
  %tot = load i32, ptr %tot_read, align 4
  %rem_cap = sub i32 67108864, %tot
  %over_cap = icmp ugt i32 %rn, %rem_cap
  br i1 %over_cap, label %fail_oom, label %append_b
append_b:
  %pb = call i32 @lml_buf_push_bytes(ptr %out_body, ptr %chunk, i32 %rn)
  %pb_ok = icmp ne i32 %pb, 0
  br i1 %pb_ok, label %adv_tot, label %fail_oom
adv_tot:
  %tot_n = add i32 %tot, %rn
  store i32 %tot_n, ptr %tot_read, align 4
  br label %read_loop
done_ok:
  %stv = load i32, ptr %st, align 4
  br i1 %has_os, label %store_st, label %close_ok
store_st:
  store i32 %stv, ptr %out_status, align 4
  br label %close_ok
close_ok:
  %cr1 = call i32 @WinHttpCloseHandle(ptr %req)
  %cc1 = call i32 @WinHttpCloseHandle(ptr %conn)
  call void @win_ref_release(ptr %ref)
  ret i32 1
fail_oom:
  br i1 %has_oe, label %st_oom, label %cl_fr
st_oom:
  store i32 8, ptr %out_win_err, align 4 ; ERROR_NOT_ENOUGH_MEMORY
  br label %cl_fr
fail_timeout:
  br label %request_error
fail_req:
  %req_err = call i32 @GetLastError()
  br label %request_error
request_error:
  %le_r = phi i32 [ %req_err, %fail_req ], [ %ua_err, %agent ], [ 12002, %fail_timeout ]
  br i1 %has_oe, label %st_er, label %cl_fr
st_er:
  store i32 %le_r, ptr %out_win_err, align 4
  br label %cl_fr
cl_fr:
  ; Roll back any partial response bytes written to out_body
  store i32 %saved_ob_len, ptr %ob_lp0, align 4
  %ob_dp_f = getelementptr %struct.LmlByteBuf, ptr %out_body, i64 0, i32 0
  %ob_d_f = load ptr, ptr %ob_dp_f, align 8
  %ob_has_d = icmp ne ptr %ob_d_f, null
  br i1 %ob_has_d, label %rb_nul, label %cl_fr_handles
rb_nul:
  %sol64 = sext i32 %saved_ob_len to i64
  %rb_np = getelementptr i8, ptr %ob_d_f, i64 %sol64
  store i8 0, ptr %rb_np, align 1
  br label %cl_fr_handles
cl_fr_handles:
  %cr0 = call i32 @WinHttpCloseHandle(ptr %req)
  %cc0 = call i32 @WinHttpCloseHandle(ptr %conn)
  call void @win_ref_release(ptr %ref)
  ret i32 0
fail_conn:
  %le_c = call i32 @GetLastError()
  br i1 %has_oe, label %st_ec, label %cl_fc
st_ec:
  store i32 %le_c, ptr %out_win_err, align 4
  br label %cl_fc
cl_fc:
  %cc2 = call i32 @WinHttpCloseHandle(ptr %conn)
  call void @win_ref_release(ptr %ref)
  ret i32 0
fail_le_pin:
  %le_p = call i32 @GetLastError()
  call void @win_ref_release(ptr %ref)
  br i1 %has_oe, label %st_ep, label %ret0
st_ep:
  store i32 %le_p, ptr %out_win_err, align 4
  br label %ret0
fail_le:
  %le_s = load i32, ptr %session_err, align 4
  br i1 %has_oe, label %st_es, label %ret0
st_es:
  store i32 %le_s, ptr %out_win_err, align 4
  br label %ret0
ret0:
  ret i32 0
}

attributes #0 = { nounwind "no-builtins" }
attributes #1 = { nounwind memory(read) "no-builtins" }
