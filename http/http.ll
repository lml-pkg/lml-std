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
declare dllimport i32 @WinHttpQueryDataAvailable(ptr, ptr)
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

define internal void @win_sess_lock() minsize optsize nounwind {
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

define internal void @win_sess_unlock() minsize optsize nounwind {
entry:
  store atomic i32 0, ptr @g_win_http_lock release, align 4
  ret void
}

define internal void @win_ref_release(ptr %ref) minsize optsize nounwind {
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

define dso_local void @lml_http_session_init(ptr captures(none) %sess) minsize optsize nounwind memory(argmem: write) {
entry:
  %hp = getelementptr %struct.LmlHttpSession, ptr %sess, i64 0, i32 0
  store ptr null, ptr %hp, align 8
  ret void
}

; Opens an ephemeral WinHttpRef* (refcount = 1) for plain-HTTP requests with sess == null.
define internal ptr @win_open_temp_session(ptr %user_agent_w, ptr captures(address_is_null) %out_h) minsize optsize nounwind {
entry:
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
  %to = call i32 @WinHttpSetTimeouts(ptr %s, i32 8000, i32 8000, i32 30000, i32 30000)
  %ref = call ptr @lml_alloc_zero(i64 16)
  %ref_ok = icmp ne ptr %ref, null
  br i1 %ref_ok, label %init_ref, label %fail_alloc
fail_alloc:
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
  ret ptr null
}

; Acquires the session's WinHttpRef*, creating one lazily if needed.
; Loads HINTERNET into *out_h (if non-null) BEFORE releasing @g_win_http_lock so
; @lml_http_session_get never dereferences WinHttpRef after unlock.
; When add_ref != 0, bumps the atomic refcount under the lock; caller releases via @win_ref_release().
define internal ptr @win_session_acquire(ptr captures(address_is_null) %sess, ptr %user_agent_w, i32 %add_ref, ptr captures(address_is_null) %out_h) minsize optsize nounwind {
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
  %ua_null = icmp eq ptr %user_agent_w, null
  %ua = select i1 %ua_null, ptr @w_lml_default_ua, ptr %user_agent_w
  ; WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY = 4
  %s1 = call ptr @WinHttpOpen(ptr %ua, i32 4, ptr null, ptr null, i32 0)
  %ok1 = icmp ne ptr %s1, null
  br i1 %ok1, label %setup, label %open_def
open_def:
  ; WINHTTP_ACCESS_TYPE_DEFAULT_PROXY = 0
  %s2 = call ptr @WinHttpOpen(ptr %ua, i32 0, ptr null, ptr null, i32 0)
  %ok2 = icmp ne ptr %s2, null
  br i1 %ok2, label %setup, label %ret_null
setup:
  %s = phi ptr [ %s1, %unlock_create ], [ %s2, %open_def ]
  %to = call i32 @WinHttpSetTimeouts(ptr %s, i32 8000, i32 8000, i32 30000, i32 30000)
  %ref = call ptr @lml_alloc_zero(i64 16)
  %ref_ok = icmp ne ptr %ref, null
  br i1 %ref_ok, label %init_ref, label %fail_alloc
fail_alloc:
  %cl_a = call i32 @WinHttpCloseHandle(ptr %s)
  ret ptr null
init_ref:
  %rhp = getelementptr %struct.WinHttpRef, ptr %ref, i64 0, i32 0
  %rrcp = getelementptr %struct.WinHttpRef, ptr %ref, i64 0, i32 1
  store ptr %s, ptr %rhp, align 8
  store i32 1, ptr %rrcp, align 4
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
define dso_local ptr @lml_http_session_get(ptr captures(address_is_null) %sess, ptr %user_agent_w) minsize optsize nounwind {
entry:
  %h_slot = alloca ptr, align 8
  store ptr null, ptr %h_slot, align 8
  %ref = call ptr @win_session_acquire(ptr %sess, ptr %user_agent_w, i32 0, ptr %h_slot)
  %h = load ptr, ptr %h_slot, align 8
  ret ptr %h
}

define dso_local void @lml_http_session_close(ptr captures(address_is_null) %sess) minsize optsize nounwind {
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

define internal i1 @win_is_tchar_w(i16 %c) minsize optsize nounwind memory(read) {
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

define internal i32 @win_valid_token_w(ptr captures(address_is_null) %s) minsize optsize nounwind memory(read) {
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

; Validates origin-form UTF-16 path: non-null, starts with '/', all code units visible ASCII 0x21..0x7E.
define internal i32 @win_valid_origin_path_w(ptr captures(address_is_null) %s) minsize optsize nounwind memory(read) {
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
  %ge = icmp uge i16 %c, 33
  %le = icmp ule i16 %c, 126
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

; Validates UTF-16 hostname / IPv4 / IPv6 literal (blocks @, /, whitespace, CTL, single-colon host:port smuggling).
define internal i32 @win_valid_host_w(ptr captures(address_is_null) %s) minsize optsize nounwind memory(read) {
entry:
  %is_null = icmp eq ptr %s, null
  br i1 %is_null, label %ret0, label %chk_first
chk_first:
  %c0 = load i16, ptr %s, align 2
  %empty = icmp eq i16 %c0, 0
  br i1 %empty, label %ret0, label %chk_brack
chk_brack:
  %is_lb = icmp eq i16 %c0, 91 ; '['
  br i1 %is_lb, label %v6_loop_init, label %scan_loop
v6_loop_init:
  br label %v6_loop
v6_loop:
  %vi = phi i64 [ 1, %v6_loop_init ], [ %vi1, %v6_step ]
  %vcol = phi i32 [ 0, %v6_loop_init ], [ %vcol1, %v6_step ]
  %vp = getelementptr i16, ptr %s, i64 %vi
  %vc = load i16, ptr %vp, align 2
  %is_rb = icmp eq i16 %vc, 93 ; ']'
  br i1 %is_rb, label %v6_end, label %v6_chk
v6_chk:
  %is_d0 = icmp uge i16 %vc, 48
  %is_d9 = icmp ule i16 %vc, 57
  %is_dig = and i1 %is_d0, %is_d9
  %is_a = icmp uge i16 %vc, 97
  %is_f = icmp ule i16 %vc, 102
  %is_lo = and i1 %is_a, %is_f
  %is_A = icmp uge i16 %vc, 65
  %is_F = icmp ule i16 %vc, 70
  %is_up = and i1 %is_A, %is_F
  %is_cl = icmp eq i16 %vc, 58 ; ':'
  %is_dt = icmp eq i16 %vc, 46 ; '.'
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
  %ap = getelementptr i16, ptr %s, i64 %after_rb
  %ac = load i16, ptr %ap, align 2
  %end_nul = icmp eq i16 %ac, 0
  %has_2col = icmp sge i32 %vcol, 2
  %v6_good = and i1 %end_nul, %has_2col
  br i1 %v6_good, label %ret1, label %ret0

scan_loop:
  %i = phi i64 [ 0, %chk_brack ], [ %i1, %scan_step ]
  %col_cnt = phi i32 [ 0, %chk_brack ], [ %col_cnt1, %scan_step ]
  %non_v6 = phi i1 [ false, %chk_brack ], [ %non_v6_1, %scan_step ]
  %p = getelementptr i16, ptr %s, i64 %i
  %c = load i16, ptr %p, align 2
  %end = icmp eq i16 %c, 0
  br i1 %end, label %scan_done, label %scan_chk
scan_chk:
  %sd0 = icmp uge i16 %c, 48
  %sd9 = icmp ule i16 %c, 57
  %s_dig = and i1 %sd0, %sd9
  %sla = icmp uge i16 %c, 97
  %slz = icmp ule i16 %c, 122
  %s_lo = and i1 %sla, %slz
  %sua = icmp uge i16 %c, 65
  %suz = icmp ule i16 %c, 90
  %s_up = and i1 %sua, %suz
  %s_dt = icmp eq i16 %c, 46 ; '.'
  %s_hy = icmp eq i16 %c, 45 ; '-'
  %s_us = icmp eq i16 %c, 95 ; '_'
  %s_cl = icmp eq i16 %c, 58 ; ':'
  %a0 = or i1 %s_dig, %s_lo
  %a1 = or i1 %s_up, %s_dt
  %a2 = or i1 %s_hy, %s_us
  %a01 = or i1 %a0, %a1
  %a23 = or i1 %a2, %s_cl
  %c_ok = or i1 %a01, %a23
  br i1 %c_ok, label %scan_step, label %ret0
scan_step:
  %slf = icmp ule i16 %c, 102
  %s_hex_lo = and i1 %sla, %slf
  %suf = icmp ule i16 %c, 70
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
  ; If host contains ':', require valid bare IPv6 literal (>= 2 colons and only hex/:/.)
  %ge2 = icmp sge i32 %col_cnt, 2
  %all_v6 = xor i1 %non_v6, true
  %bv6_ok = and i1 %ge2, %all_v6
  br i1 %bv6_ok, label %ret1, label %ret0
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; Validates optional single-line UTF-16 header value (blocks CR/LF and CTLs except HTAB).
define internal i32 @win_valid_hdr_val_w(ptr captures(address_is_null) %s) minsize optsize nounwind memory(read) {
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
  %ne127 = icmp ne i16 %c, 127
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

; Case-insensitive exact match of UTF-16 slice [wbuf, wbuf+wlen) against lowercase ASCII [ascii, ascii+alen).
define internal i32 @win_wslice_eq_icase(ptr captures(none) %wbuf, i64 %wlen, ptr captures(none) %ascii, i64 %alen) minsize optsize nounwind memory(read) {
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
; Rejects empty lines, bare \r/\n, CTLs, non-tchar/empty names, and caller-supplied
; Host / Content-Length / Transfer-Encoding / Connection headers.
define internal i32 @win_validate_headers_w(ptr captures(address_is_null) %hdrs) minsize optsize nounwind memory(read) {
entry:
  %is_null = icmp eq ptr %hdrs, null
  br i1 %is_null, label %ret1, label %line_start
line_start:
  %pos = phi i64 [ 0, %entry ], [ %next_line, %after_crlf ]
  %p0 = getelementptr i16, ptr %hdrs, i64 %pos
  %c0 = load i16, ptr %p0, align 2
  %at_nul = icmp eq i16 %c0, 0
  br i1 %at_nul, label %ret1, label %scan_name
scan_name:
  %ni = phi i64 [ %pos, %line_start ], [ %ni1, %name_step ]
  %np = getelementptr i16, ptr %hdrs, i64 %ni
  %nc = load i16, ptr %np, align 2
  %is_col = icmp eq i16 %nc, 58 ; ':'
  br i1 %is_col, label %got_colon, label %chk_name_ch
chk_name_ch:
  %nok = call i1 @win_is_tchar_w(i16 %nc)
  br i1 %nok, label %name_step, label %ret0
name_step:
  %ni1 = add i64 %ni, 1
  br label %scan_name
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
  %forb = or i32 %f01, %f23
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
  br label %line_start
chk_v_ch:
  %v_tab = icmp eq i16 %vc, 9
  %v_ge32 = icmp uge i16 %vc, 32
  %v_ne127 = icmp ne i16 %vc, 127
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

; Performs an HTTP or HTTPS request.
; - sess: LmlHttpSession* (required for HTTPS; optional null allowed for plain HTTP)
; - user_agent_w: UTF-16 User-Agent (or null for default)
; - verb_w: UTF-16 HTTP verb ("GET", "POST", etc., RFC 9110 tchar token)
; - host_w: UTF-16 host name / IP literal
; - port: non-zero TCP port (e.g., 443 or 80)
; - secure: non-zero for HTTPS (WINHTTP_FLAG_SECURE)
; - path_w: UTF-16 origin-form request path + query (starting with "/")
; - headers_w: optional UTF-16 CRLF-separated request headers (or null; Host/CL/TE/Connection rejected)
; - req_body / req_len: optional request body bytes (null/0 if none; negative req_len or null with >0 rejected)
; - recv_timeout_ms: receive timeout in ms (if <= 0, defaults to 30000)
; - out_body: LmlByteBuf* to append response bytes into (64 MiB cap; rolled back on error)
; - out_status: optional ptr to i32 HTTP status code
; - out_win_err: optional ptr to i32 Win32 error code on failure
; Automatic redirects are disabled (WINHTTP_OPTION_REDIRECT_POLICY_NEVER).
; Returns 1 if an HTTP response was received, 0 on transport/parameter error.
define dso_local i32 @lml_http_request(ptr captures(address_is_null) %sess, ptr %user_agent_w, ptr %verb_w, ptr %host_w, i16 %port, i32 %secure, ptr %path_w, ptr %headers_w, ptr %req_body, i32 %req_len, i32 %recv_timeout_ms, ptr %out_body, ptr captures(address_is_null) %out_status, ptr captures(address_is_null) %out_win_err) minsize optsize nounwind {
entry:
  %st = alloca i32, align 4
  %st_sz = alloca i32, align 4
  %avail = alloca i32, align 4
  %read_n = alloca i32, align 4
  %redir_pol = alloca i32, align 4
  %h_slot = alloca ptr, align 8
  %tot_read = alloca i32, align 4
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
  %v_host = call i32 @win_valid_host_w(ptr %host_w)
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
  br i1 %bad_arg, label %fail_param, label %get_sess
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
  %ref_tmp = call ptr @win_open_temp_session(ptr %user_agent_w, ptr %h_slot)
  br label %chk_sess
get_shared_sess:
  %ref_sh = call ptr @win_session_acquire(ptr %sess, ptr %user_agent_w, i32 1, ptr %h_slot)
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
  ; Disable automatic redirects: WINHTTP_OPTION_REDIRECT_POLICY(88) = WINHTTP_OPTION_REDIRECT_POLICY_NEVER(2)
  store i32 2, ptr %redir_pol, align 4
  %so_r = call i32 @WinHttpSetOption(ptr %req, i32 88, ptr %redir_pol, i32 4)
  %so_ok = icmp ne i32 %so_r, 0
  br i1 %so_ok, label %set_to, label %fail_req
set_to:
  %to_pos = icmp sgt i32 %recv_timeout_ms, 0
  %use_to = select i1 %to_pos, i32 %recv_timeout_ms, i32 30000
  %to_r = call i32 @WinHttpSetTimeouts(ptr %req, i32 8000, i32 8000, i32 15000, i32 %use_to)
  %has_hdr = icmp ne ptr %headers_w, null
  br i1 %has_hdr, label %chk_hdr_ch, label %send_req
chk_hdr_ch:
  %hc0 = load i16, ptr %headers_w, align 2
  %hdr_ne = icmp ne i16 %hc0, 0
  br i1 %hdr_ne, label %add_hdr, label %send_req
add_hdr:
  ; WINHTTP_ADDREQ_FLAG_ADD | WINHTTP_ADDREQ_FLAG_REPLACE = 0xA0000000 (-1610612736)
  %ah = call i32 @WinHttpAddRequestHeaders(ptr %req, ptr %headers_w, i32 -1, i32 -1610612736)
  %ah_ok = icmp ne i32 %ah, 0
  br i1 %ah_ok, label %send_req, label %fail_req
send_req:
  %send_ptr = select i1 %pos_len, ptr %req_body, ptr null
  %sr = call i32 @WinHttpSendRequest(ptr %req, ptr null, i32 0, ptr %send_ptr, i32 %req_len, i32 %req_len, i64 0)
  %sr_ok = icmp ne i32 %sr, 0
  br i1 %sr_ok, label %recv_resp, label %fail_req
recv_resp:
  %rr = call i32 @WinHttpReceiveResponse(ptr %req, ptr null)
  %rr_ok = icmp ne i32 %rr, 0
  br i1 %rr_ok, label %query_st, label %fail_req
query_st:
  store i32 0, ptr %st, align 4
  store i32 4, ptr %st_sz, align 4
  store i32 0, ptr %tot_read, align 4
  ; WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER = 0x20000013 (536870931)
  %qh = call i32 @WinHttpQueryHeaders(ptr %req, i32 536870931, ptr null, ptr %st, ptr %st_sz, ptr null)
  %qh_ok = icmp ne i32 %qh, 0
  br i1 %qh_ok, label %read_loop, label %fail_req
read_loop:
  store i32 0, ptr %avail, align 4
  %qa = call i32 @WinHttpQueryDataAvailable(ptr %req, ptr %avail)
  %qa_ok = icmp ne i32 %qa, 0
  br i1 %qa_ok, label %chk_avail, label %fail_req
chk_avail:
  %av = load i32, ptr %avail, align 4
  %has_av = icmp ugt i32 %av, 0
  br i1 %has_av, label %do_read, label %done_ok
do_read:
  %av_gt = icmp ugt i32 %av, 4096
  %to_read = select i1 %av_gt, i32 4096, i32 %av
  store i32 0, ptr %read_n, align 4
  %rd = call i32 @WinHttpReadData(ptr %req, ptr %chunk, i32 %to_read, ptr %read_n)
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
fail_req:
  %le_r = call i32 @GetLastError()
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
  %le_s0 = call i32 @GetLastError()
  %le_z = icmp eq i32 %le_s0, 0
  %le_s = select i1 %le_z, i32 8, i32 %le_s0
  br i1 %has_oe, label %st_es, label %ret0
st_es:
  store i32 %le_s, ptr %out_win_err, align 4
  br label %ret0
ret0:
  ret i32 0
}
