; lml/http (Linux backend) -- Thread-safe HTTP/HTTPS client using OpenSSL 3
; and POSIX sockets. Exposes the same cross-platform API as http.ll (WinHTTP)
; plus UTF-8 native @lml_http_request_u8.

%struct.LmlByteBuf = type { ptr, i32, i32 }
; Thread-safe session container (0: SSL_CTX* handle, atomically accessed)
%struct.LmlHttpSession = type { ptr }
%struct.PollFd = type { i32, i16, i16 }
%struct.TimeVal = type { i64, i64 }

; lml/core imports
declare ptr @memset(ptr, i32, i64)
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare i32 @lml_buf_push_cstr(ptr, ptr)
declare i32 @lml_buf_push_u32_dec(ptr, i32)
declare i32 @lml_str_len(ptr)
declare i32 @lml_wstr_len(ptr)
declare i32 @lml_utf16_to_utf8_buf(ptr, i32, ptr, i32)

; POSIX / libc imports
declare ptr @__errno_location()
declare ptr @signal(i32, ptr)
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

; OpenSSL 3 imports
declare ptr @TLS_client_method()
declare ptr @SSL_CTX_new(ptr)
declare i32 @SSL_CTX_up_ref(ptr)
declare void @SSL_CTX_free(ptr)
declare i32 @SSL_CTX_set_default_verify_paths(ptr)
declare void @SSL_CTX_set_verify(ptr, i32, ptr)
declare ptr @SSL_new(ptr)
declare void @SSL_free(ptr)
declare i32 @SSL_set_fd(ptr, i32)
declare i64 @SSL_ctrl(ptr, i32, i64, ptr)
declare i32 @SSL_set1_host(ptr, ptr)
declare i32 @SSL_connect(ptr)
declare i32 @SSL_write(ptr, ptr, i32)
declare i32 @SSL_read(ptr, ptr, i32)
declare i32 @SSL_shutdown(ptr)
declare i32 @SSL_get_error(ptr, i32)

; Constants
@s_http_def_ua = private unnamed_addr constant [13 x i8] c"lml-http/0.1\00", align 1
@s_http_v11 = private unnamed_addr constant [18 x i8] c" HTTP/1.1\0D\0AHost: \00", align 1
@s_http_ua_hdr = private unnamed_addr constant [15 x i8] c"\0D\0AUser-Agent: \00", align 1
@s_http_conn_hdr = private unnamed_addr constant [49 x i8] c"\0D\0AConnection: close\0D\0AAccept-Encoding: identity\0D\0A\00", align 1
@s_http_cl_hdr = private unnamed_addr constant [17 x i8] c"Content-Length: \00", align 1
@s_http_crlf = private unnamed_addr constant [3 x i8] c"\0D\0A\00", align 1
@s_http_colon = private unnamed_addr constant [2 x i8] c":\00", align 1
@s_http_sp = private unnamed_addr constant [2 x i8] c" \00", align 1
@s_http_te = private unnamed_addr constant [19 x i8] c"transfer-encoding:\00", align 1
@s_http_chunked = private unnamed_addr constant [8 x i8] c"chunked\00", align 1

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
  br i1 %got, label %done, label %spin
done:
  ret void
}

define internal void @http_sess_unlock() minsize optsize nounwind {
entry:
  store atomic i32 0, ptr @g_http_sess_lock release, align 4
  ret void
}

define dso_local void @lml_http_session_init(ptr %sess) minsize optsize nounwind {
entry:
  %hp = getelementptr %struct.LmlHttpSession, ptr %sess, i64 0, i32 0
  store ptr null, ptr %hp, align 8
  ret void
}

; Acquires the session's SSL_CTX*, creating one lazily if needed.
; When add_ref != 0, bumps the OpenSSL refcount under the lock so concurrent
; lml_http_session_close() cannot free the SSL_CTX before SSL_new() runs;
; the caller must release that reference with SSL_CTX_free().
define internal ptr @http_session_acquire(ptr %sess, i32 %add_ref) minsize optsize nounwind {
entry:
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
  ; Ignore SIGPIPE (13) so dropped peer sockets return EPIPE instead of killing the process.
  %sig = call ptr @signal(i32 13, ptr inttoptr (i64 1 to ptr))
  %meth = call ptr @TLS_client_method()
  %ctx = call ptr @SSL_CTX_new(ptr %meth)
  %ok = icmp ne ptr %ctx, null
  br i1 %ok, label %cfg, label %ret_null
cfg:
  %vp = call i32 @SSL_CTX_set_default_verify_paths(ptr %ctx)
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

define dso_local ptr @lml_http_session_get(ptr %sess, ptr %user_agent_w) minsize optsize nounwind {
entry:
  %ctx = call ptr @http_session_acquire(ptr %sess, i32 0)
  ret ptr %ctx
}

define dso_local void @lml_http_session_close(ptr %sess) minsize optsize nounwind {
entry:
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
; Internal Helpers: ASCII lower, TCP connect with timeout, Chunked Decoder
; ============================================================================

define internal i8 @http_ascii_lo(i8 %c) minsize optsize nounwind {
entry:
  %g1 = icmp uge i8 %c, 65
  %g2 = icmp ule i8 %c, 90
  %up = and i1 %g1, %g2
  %lo = add i8 %c, 32
  %r = select i1 %up, i8 %lo, i8 %c
  ret i8 %r
}

; Case-insensitive substring search in [hay, hay + hlen) for NUL-terminated needle.
define internal i32 @http_find_icase(ptr %hay, i32 %hlen, ptr %needle) minsize optsize nounwind {
entry:
  %nlen = call i32 @lml_str_len(ptr %needle)
  %empty_n = icmp sle i32 %nlen, 0
  %too_short = icmp slt i32 %hlen, %nlen
  %bad = or i1 %empty_n, %too_short
  br i1 %bad, label %not_found, label %prep
prep:
  %limit = sub i32 %hlen, %nlen
  br label %outer
outer:
  %i = phi i32 [ 0, %prep ], [ %i1, %outer_next ]
  %end_o = icmp sgt i32 %i, %limit
  br i1 %end_o, label %not_found, label %inner
inner:
  %j = phi i32 [ 0, %outer ], [ %j1, %inner_next ]
  %done_j = icmp sge i32 %j, %nlen
  br i1 %done_j, label %found, label %cmp_ch
cmp_ch:
  %ij = add i32 %i, %j
  %ij64 = zext i32 %ij to i64
  %j64 = zext i32 %j to i64
  %hp = getelementptr i8, ptr %hay, i64 %ij64
  %np = getelementptr i8, ptr %needle, i64 %j64
  %hc = load i8, ptr %hp, align 1
  %nc = load i8, ptr %np, align 1
  %hl = call i8 @http_ascii_lo(i8 %hc)
  %nl = call i8 @http_ascii_lo(i8 %nc)
  %eq = icmp eq i8 %hl, %nl
  br i1 %eq, label %inner_next, label %outer_next
inner_next:
  %j1 = add i32 %j, 1
  br label %inner
outer_next:
  %i1 = add i32 %i, 1
  br label %outer
found:
  ret i32 %i
not_found:
  ret i32 -1
}

; Finds "\r\n\r\n" in [buf, buf+len). Returns offset of first '\r' or -1.
define internal i32 @http_find_hdr_end(ptr %buf, i32 %len) minsize optsize nounwind {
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

; Parses HTTP status code from "HTTP/1.x NNN ...". Returns 0 if invalid.
define internal i32 @http_parse_status(ptr %buf, i32 %hdr_end) minsize optsize nounwind {
entry:
  br label %find_sp
find_sp:
  %i = phi i32 [ 0, %entry ], [ %i1, %sp_next ]
  %end = icmp sge i32 %i, %hdr_end
  br i1 %end, label %ret0, label %chk_sp
chk_sp:
  %i64 = zext i32 %i to i64
  %p = getelementptr i8, ptr %buf, i64 %i64
  %ch = load i8, ptr %p, align 1
  %is_eol = icmp eq i8 %ch, 10
  br i1 %is_eol, label %ret0, label %chk_sp2
chk_sp2:
  %is_sp = icmp eq i8 %ch, 32
  br i1 %is_sp, label %skip_sp, label %sp_next
sp_next:
  %i1 = add i32 %i, 1
  br label %find_sp
skip_sp:
  %s = phi i32 [ %i, %chk_sp2 ], [ %s1, %skip_sp_loop ]
  %send = icmp sge i32 %s, %hdr_end
  br i1 %send, label %ret0, label %skip_sp_chk
skip_sp_chk:
  %s64 = zext i32 %s to i64
  %sp = getelementptr i8, ptr %buf, i64 %s64
  %sc = load i8, ptr %sp, align 1
  %more_sp = icmp eq i8 %sc, 32
  br i1 %more_sp, label %skip_sp_loop, label %parse_digits
skip_sp_loop:
  %s1 = add i32 %s, 1
  br label %skip_sp
parse_digits:
  %d = phi i32 [ %s, %skip_sp_chk ], [ %d1, %dig_step ]
  %val = phi i32 [ 0, %skip_sp_chk ], [ %nval, %dig_step ]
  %cnt = phi i32 [ 0, %skip_sp_chk ], [ %cnt1, %dig_step ]
  %dend = icmp sge i32 %d, %hdr_end
  br i1 %dend, label %done_d, label %dig_chk
dig_chk:
  %d64 = zext i32 %d to i64
  %dp = getelementptr i8, ptr %buf, i64 %d64
  %dc = load i8, ptr %dp, align 1
  %ge0 = icmp uge i8 %dc, 48
  %le9 = icmp ule i8 %dc, 57
  %is_dig = and i1 %ge0, %le9
  br i1 %is_dig, label %dig_step, label %done_d
dig_step:
  %dv = sub i8 %dc, 48
  %dv32 = zext i8 %dv to i32
  %v10 = mul i32 %val, 10
  %nval = add i32 %v10, %dv32
  %d1 = add i32 %d, 1
  %cnt1 = add i32 %cnt, 1
  br label %parse_digits
done_d:
  %ok = icmp eq i32 %cnt, 3
  %res = select i1 %ok, i32 %val, i32 0
  ret i32 %res
ret0:
  ret i32 0
}

; Checks whether response headers contain "Transfer-Encoding: ... chunked".
define internal i32 @http_is_chunked(ptr %hdr, i32 %hdr_len) minsize optsize nounwind {
entry:
  %pos = call i32 @http_find_icase(ptr %hdr, i32 %hdr_len, ptr @s_http_te)
  %found = icmp sge i32 %pos, 0
  br i1 %found, label %find_eol, label %ret0
find_eol:
  %start = add i32 %pos, 18
  br label %eol_loop
eol_loop:
  %i = phi i32 [ %start, %find_eol ], [ %i1, %eol_next ]
  %at_end = icmp sge i32 %i, %hdr_len
  br i1 %at_end, label %check_line, label %eol_chk
eol_chk:
  %i64 = zext i32 %i to i64
  %p = getelementptr i8, ptr %hdr, i64 %i64
  %c = load i8, ptr %p, align 1
  %is_lf = icmp eq i8 %c, 10
  br i1 %is_lf, label %check_line, label %eol_next
eol_next:
  %i1 = add i32 %i, 1
  br label %eol_loop
check_line:
  %line_len = sub i32 %i, %start
  %s64 = zext i32 %start to i64
  %lp = getelementptr i8, ptr %hdr, i64 %s64
  %ch_pos = call i32 @http_find_icase(ptr %lp, i32 %line_len, ptr @s_http_chunked)
  %is_ch = icmp sge i32 %ch_pos, 0
  %res = zext i1 %is_ch to i32
  ret i32 %res
ret0:
  ret i32 0
}

; Decodes HTTP/1.1 Transfer-Encoding: chunked payload into out_body.
; Returns 1 on valid terminating 0-chunk, 0 on malformed/truncated/overflow, -1 on OOM.
define internal i32 @http_decode_chunked(ptr %src, i32 %slen, ptr %out_body) minsize optsize nounwind {
entry:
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
  br i1 %is_up, label %d_up, label %find_lf
d_up:
  %v_u0 = sub i8 %c, 55
  %v_u32 = zext i8 %v_u0 to i32
  br label %sz_step
sz_step:
  %hv = phi i32 [ %v_d32, %d_dec ], [ %v_l32, %d_lo ], [ %v_u32, %d_up ]
  ; Guard against signed i32 overflow (keep sz <= 0x3fffffff)
  %ovf = icmp ugt i32 %sz, 67108863
  br i1 %ovf, label %ret0, label %sz_acc
sz_acc:
  %sh = shl i32 %sz, 4
  %nsz = or i32 %sh, %hv
  %p1 = add i32 %p, 1
  br label %parse_sz
find_lf:
  %has_d = icmp ne i32 %got_dig, 0
  br i1 %has_d, label %lf_loop, label %ret0
lf_loop:
  %q = phi i32 [ %p, %find_lf ], [ %q1, %lf_next ]
  %qe = icmp sge i32 %q, %slen
  br i1 %qe, label %ret0, label %lf_chk
lf_chk:
  %q64 = zext i32 %q to i64
  %qp = getelementptr i8, ptr %src, i64 %q64
  %qc = load i8, ptr %qp, align 1
  %is_n = icmp eq i8 %qc, 10
  br i1 %is_n, label %have_data, label %lf_next
lf_next:
  %q1 = add i32 %q, 1
  br label %lf_loop
have_data:
  %is_zero = icmp eq i32 %sz, 0
  br i1 %is_zero, label %ret1, label %copy_chunk
copy_chunk:
  %data_off = add i32 %q, 1
  %rem = sub i32 %slen, %data_off
  %trunc = icmp slt i32 %rem, %sz
  br i1 %trunc, label %ret0, label %push_chunk
push_chunk:
  %do64 = zext i32 %data_off to i64
  %dp = getelementptr i8, ptr %src, i64 %do64
  %ok_p = call i32 @lml_buf_push_bytes(ptr %out_body, ptr %dp, i32 %sz)
  %ok_b = icmp ne i32 %ok_p, 0
  br i1 %ok_b, label %skip_crlf, label %ret_oom
skip_crlf:
  %after = add i32 %data_off, %sz
  %a_ok = icmp slt i32 %after, %slen
  br i1 %a_ok, label %chk_cr, label %ret0
chk_cr:
  %a64 = zext i32 %after to i64
  %ap = getelementptr i8, ptr %src, i64 %a64
  %ac = load i8, ptr %ap, align 1
  %is_cr = icmp eq i8 %ac, 13
  %after1 = select i1 %is_cr, i32 1, i32 0
  %after_cr = add i32 %after, %after1
  %b_ok = icmp slt i32 %after_cr, %slen
  br i1 %b_ok, label %chk_lf2, label %ret0
chk_lf2:
  %b64 = zext i32 %after_cr to i64
  %bp = getelementptr i8, ptr %src, i64 %b64
  %bc = load i8, ptr %bp, align 1
  %is_lf2 = icmp eq i8 %bc, 10
  br i1 %is_lf2, label %after_chunk, label %ret0
after_chunk:
  %pos_next = add i32 %after_cr, 1
  br label %chunk_loop
ret1:
  ret i32 1
ret0:
  ret i32 0
ret_oom:
  ret i32 -1
}

; Connects TCP socket to host:port with 8s connect timeout.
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
  br label %iter_loop

iter_loop:
  %cur = phi ptr [ %head, %iter_init ], [ %nxt, %iter_next ]
  %had_to = phi i32 [ 0, %iter_init ], [ %had_to_n, %iter_next ]
  %is_null = icmp eq ptr %cur, null
  br i1 %is_null, label %fail_conn, label %try_ai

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
  br i1 %is_inp, label %wait_conn, label %close_next

wait_conn:
  %pf0 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 0
  %pf1 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %pf2 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  store i32 %fd, ptr %pf0, align 4
  store i16 4, ptr %pf1, align 2 ; POLLOUT
  store i16 0, ptr %pf2, align 2
  %pr = call i32 @poll(ptr %pfd, i64 1, i32 8000)
  %p_to = icmp eq i32 %pr, 0
  br i1 %p_to, label %close_to, label %chk_poll_ok

chk_poll_ok:
  %p_pos = icmp sgt i32 %pr, 0
  br i1 %p_pos, label %chk_soerr, label %close_next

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

fail_conn:
  call void @freeaddrinfo(ptr %head)
  %is_to = icmp ne i32 %had_to, 0
  %ec = select i1 %is_to, i32 12002, i32 12029
  store i32 %ec, ptr %out_err, align 4
  ret i32 -1
}

; Writes all bytes over TLS (if ssl != null) or plain TCP fd.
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
  %ws = call i32 @SSL_write(ptr %ssl, ptr %p, i32 %rem)
  %ws_ok = icmp sgt i32 %ws, 0
  br i1 %ws_ok, label %adv_ssl, label %fail_wr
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

define dso_local i32 @lml_http_request_u8(ptr %sess, ptr %user_agent_u8, ptr %verb_u8, ptr %host_u8, i16 %port, i32 %secure, ptr %path_u8, ptr %headers_u8, ptr %req_body, i32 %req_len, i32 %recv_timeout_ms, ptr %out_body, ptr %out_status, ptr %out_err) minsize optsize nounwind {
entry:
  %port_buf = alloca %struct.LmlByteBuf, align 8
  %req_buf = alloca %struct.LmlByteBuf, align 8
  %raw_buf = alloca %struct.LmlByteBuf, align 8
  %chunk = alloca [4096 x i8], align 1
  %local_err = alloca i32, align 4
  store i32 0, ptr %local_err, align 4

  %has_os = icmp ne ptr %out_status, null
  br i1 %has_os, label %z_st, label %chk_oe
z_st:
  store i32 0, ptr %out_status, align 4
  br label %chk_oe
chk_oe:
  %has_oe = icmp ne ptr %out_err, null
  br i1 %has_oe, label %z_oe, label %prep_port
z_oe:
  store i32 0, ptr %out_err, align 4
  br label %prep_port

prep_port:
  call void @lml_buf_init(ptr %port_buf)
  %port32 = zext i16 %port to i32
  %pp = call i32 @lml_buf_push_u32_dec(ptr %port_buf, i32 %port32)
  %pp_ok = icmp ne i32 %pp, 0
  br i1 %pp_ok, label %do_conn, label %fail_port_oom
fail_port_oom:
  store i32 8, ptr %local_err, align 4
  br label %fail_port
do_conn:
  %pdp = getelementptr %struct.LmlByteBuf, ptr %port_buf, i64 0, i32 0
  %port_str = load ptr, ptr %pdp, align 8

  %fd = call i32 @http_tcp_connect(ptr %host_u8, ptr %port_str, i32 %recv_timeout_ms, ptr %local_err)
  %fd_ok = icmp sge i32 %fd, 0
  br i1 %fd_ok, label %chk_tls, label %fail_port

chk_tls:
  %is_sec = icmp ne i32 %secure, 0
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
  %sf = call i32 @SSL_set_fd(ptr %ssl0, i32 %fd)
  ; SSL_CTRL_SET_TLSEXT_HOSTNAME = 55, TLSEXT_NAMETYPE_host_name = 0
  %sni = call i64 @SSL_ctrl(ptr %ssl0, i32 55, i64 0, ptr %host_u8)
  %sh1 = call i32 @SSL_set1_host(ptr %ssl0, ptr %host_u8)
  %sc = call i32 @SSL_connect(ptr %ssl0)
  %sc_ok = icmp eq i32 %sc, 1
  br i1 %sc_ok, label %build_req, label %fail_tls

fail_tls_no_ssl:
  store i32 12175, ptr %local_err, align 4
  %cl0 = call i32 @close(i32 %fd)
  br label %fail_port

fail_tls:
  store i32 12175, ptr %local_err, align 4
  call void @SSL_free(ptr %ssl0)
  %cl1 = call i32 @close(i32 %fd)
  br label %fail_port

build_req:
  %ssl = phi ptr [ null, %chk_tls ], [ %ssl0, %cfg_ssl ]
  call void @lml_buf_init(ptr %req_buf)
  %r1 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr %verb_u8)
  %r2 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_sp)
  %r3 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr %path_u8)
  %r4 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_v11)
  %r5 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr %host_u8)
  %ok12 = and i32 %r1, %r2
  %ok34 = and i32 %r3, %r4
  %ok14 = and i32 %ok12, %ok34
  %ok0 = and i32 %ok14, %r5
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
  %ok1 = phi i32 [ %ok0, %build_req ], [ %ok_p, %add_port_hdr ]
  %ua_null = icmp eq ptr %user_agent_u8, null
  %use_ua = select i1 %ua_null, ptr @s_http_def_ua, ptr %user_agent_u8
  %r6 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_ua_hdr)
  %r7 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr %use_ua)
  %r8 = call i32 @lml_buf_push_cstr(ptr %req_buf, ptr @s_http_conn_hdr)
  %ok67 = and i32 %r6, %r7
  %ok68 = and i32 %ok67, %r8
  %ok2 = and i32 %ok1, %ok68
  %has_body = icmp sgt i32 %req_len, 0
  br i1 %has_body, label %add_cl_hdr, label %chk_custom_hdr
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
  %push_b = icmp ne ptr %req_body, null
  %do_pb = and i1 %has_body, %push_b
  br i1 %do_pb, label %add_body, label %chk_req_ok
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
  br label %recv_loop

recv_loop:
  %use_s = icmp ne ptr %ssl, null
  br i1 %use_s, label %rd_ssl, label %rd_tcp
rd_ssl:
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
  br i1 %ps_ok, label %recv_loop, label %fail_oom
chk_ssl_end:
  %serr = call i32 @SSL_get_error(ptr %ssl, i32 %ns)
  ; SSL_ERROR_ZERO_RETURN = 6, SSL_ERROR_SYSCALL = 5 with ret==0 (unclean EOF after response)
  %is_zr = icmp eq i32 %serr, 6
  br i1 %is_zr, label %parse_resp, label %chk_ssl_eof
chk_ssl_eof:
  %is_sy = icmp eq i32 %serr, 5
  %raw_lp0 = getelementptr %struct.LmlByteBuf, ptr %raw_buf, i64 0, i32 1
  %raw_n0 = load i32, ptr %raw_lp0, align 4
  %has_raw0 = icmp sgt i32 %raw_n0, 0
  %unclean_ok = and i1 %is_sy, %has_raw0
  br i1 %unclean_ok, label %chk_ssl_to, label %fail_rd
chk_ssl_to:
  %ep_s = call ptr @__errno_location()
  %ev_s = load i32, ptr %ep_s, align 4
  %s_ag = icmp eq i32 %ev_s, 11
  %s_to = icmp eq i32 %ev_s, 110
  %s_timed = or i1 %s_ag, %s_to
  br i1 %s_timed, label %fail_rd_to, label %parse_resp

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
  br i1 %pt_ok, label %recv_loop, label %fail_oom
chk_tcp_end:
  %is_eof = icmp eq i64 %nt, 0
  br i1 %is_eof, label %parse_resp, label %chk_tcp_rd_err
chk_tcp_rd_err:
  %ep_t = call ptr @__errno_location()
  %ev_t = load i32, ptr %ep_t, align 4
  %t_intr = icmp eq i32 %ev_t, 4
  br i1 %t_intr, label %recv_loop, label %fail_rd

fail_oom:
  store i32 8, ptr %local_err, align 4
  call void @lml_buf_free(ptr %raw_buf)
  br label %fail_conn_open

fail_rd_to:
  store i32 12002, ptr %local_err, align 4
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

parse_resp:
  %raw_dp = getelementptr %struct.LmlByteBuf, ptr %raw_buf, i64 0, i32 0
  %raw_lp = getelementptr %struct.LmlByteBuf, ptr %raw_buf, i64 0, i32 1
  %raw_d = load ptr, ptr %raw_dp, align 8
  %raw_l = load i32, ptr %raw_lp, align 4
  %hdr_end = call i32 @http_find_hdr_end(ptr %raw_d, i32 %raw_l)
  %has_he = icmp sge i32 %hdr_end, 0
  br i1 %has_he, label %got_hdr, label %fail_parse
fail_parse:
  store i32 12030, ptr %local_err, align 4
  call void @lml_buf_free(ptr %raw_buf)
  br label %fail_conn_open

got_hdr:
  %st = call i32 @http_parse_status(ptr %raw_d, i32 %hdr_end)
  %st_ok = icmp sgt i32 %st, 0
  br i1 %st_ok, label %extract_body, label %fail_parse

extract_body:
  %body_off = add i32 %hdr_end, 4
  %body_len = sub i32 %raw_l, %body_off
  %has_bl = icmp sgt i32 %body_len, 0
  br i1 %has_bl, label %chk_chunked, label %done_ok

chk_chunked:
  %bo64 = zext i32 %body_off to i64
  %body_p = getelementptr i8, ptr %raw_d, i64 %bo64
  %is_ch = call i32 @http_is_chunked(ptr %raw_d, i32 %hdr_end)
  %ch_b = icmp ne i32 %is_ch, 0
  br i1 %ch_b, label %do_chunked, label %do_plain
do_chunked:
  %dc_rc = call i32 @http_decode_chunked(ptr %body_p, i32 %body_len, ptr %out_body)
  %dc_ok = icmp eq i32 %dc_rc, 1
  br i1 %dc_ok, label %done_ok, label %chk_dc_err
chk_dc_err:
  %dc_oom = icmp slt i32 %dc_rc, 0
  br i1 %dc_oom, label %fail_oom, label %fail_parse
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
  br label %close_fd_ok
close_fd_ok:
  %cl_ok = call i32 @close(i32 %fd)
  call void @lml_buf_free(ptr %port_buf)
  ret i32 1

fail_conn_open:
  %has_ssl_f = icmp ne ptr %ssl, null
  br i1 %has_ssl_f, label %free_ssl_f, label %close_fd_f
free_ssl_f:
  call void @SSL_free(ptr %ssl)
  br label %close_fd_f
close_fd_f:
  %cl_f = call i32 @close(i32 %fd)
  br label %fail_port

fail_port:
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
; ============================================================================

define dso_local i32 @lml_http_request(ptr %sess, ptr %user_agent_w, ptr %verb_w, ptr %host_w, i16 %port, i32 %secure, ptr %path_w, ptr %headers_w, ptr %req_body, i32 %req_len, i32 %recv_timeout_ms, ptr %out_body, ptr %out_status, ptr %out_win_err) minsize optsize nounwind {
entry:
  %ua_u8 = alloca [256 x i8], align 1
  %vb_u8 = alloca [32 x i8], align 1
  %hs_u8 = alloca [256 x i8], align 1
  %pt_u8 = alloca [1024 x i8], align 1
  %hd_u8 = alloca [2048 x i8], align 1

  %has_ua = icmp ne ptr %user_agent_w, null
  br i1 %has_ua, label %cv_ua, label %no_ua
cv_ua:
  %ual = call i32 @lml_wstr_len(ptr %user_agent_w)
  %uan = call i32 @lml_utf16_to_utf8_buf(ptr %user_agent_w, i32 %ual, ptr %ua_u8, i32 256)
  br label %cv_req
no_ua:
  br label %cv_req
cv_req:
  %ua_p = phi ptr [ %ua_u8, %cv_ua ], [ null, %no_ua ]
  %vbl = call i32 @lml_wstr_len(ptr %verb_w)
  %vbn = call i32 @lml_utf16_to_utf8_buf(ptr %verb_w, i32 %vbl, ptr %vb_u8, i32 32)
  %hsl = call i32 @lml_wstr_len(ptr %host_w)
  %hsn = call i32 @lml_utf16_to_utf8_buf(ptr %host_w, i32 %hsl, ptr %hs_u8, i32 256)
  %ptl = call i32 @lml_wstr_len(ptr %path_w)
  %ptn = call i32 @lml_utf16_to_utf8_buf(ptr %path_w, i32 %ptl, ptr %pt_u8, i32 1024)

  %has_hd = icmp ne ptr %headers_w, null
  br i1 %has_hd, label %cv_hd, label %no_hd
cv_hd:
  %hdl = call i32 @lml_wstr_len(ptr %headers_w)
  %hdn = call i32 @lml_utf16_to_utf8_buf(ptr %headers_w, i32 %hdl, ptr %hd_u8, i32 2048)
  br label %do_call
no_hd:
  br label %do_call
do_call:
  %hd_p = phi ptr [ %hd_u8, %cv_hd ], [ null, %no_hd ]
  %r = call i32 @lml_http_request_u8(ptr %sess, ptr %ua_p, ptr %vb_u8, ptr %hs_u8, i16 %port, i32 %secure, ptr %pt_u8, ptr %hd_p, ptr %req_body, i32 %req_len, i32 %recv_timeout_ms, ptr %out_body, ptr %out_status, ptr %out_win_err)
  ret i32 %r
}
