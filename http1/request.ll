; lml/http1 -- bounded plaintext JSON POST; no TLS or DNS.

%struct.LmlByteBuf = type { ptr, i32, i32 }

declare ptr @lml_alloc(i64)
declare void @lml_free(ptr)
declare void @lml_buf_init(ptr captures(none))
declare void @lml_buf_clear(ptr captures(none))
declare void @lml_buf_free(ptr captures(none))
declare i32 @lml_buf_push_u8(ptr captures(none), i8)
declare i32 @lml_buf_push_bytes(ptr captures(none), ptr captures(address), i32)
declare i32 @lml_buf_push_cstr(ptr captures(none), ptr captures(address))
declare i32 @lml_buf_push_u32_dec(ptr captures(none), i32)
declare i32 @lml_str_len(ptr captures(address_is_null))
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare i32 @lml_http1_header_end(ptr captures(none) %data, i32 %len) nounwind memory(argmem: read)
declare i32 @lml_http1_parse_headers(ptr captures(none) %data, i32 %hdr_end, ptr captures(none) %out_status, ptr captures(none) %out_cl, ptr captures(none) %out_chunked) nounwind
declare hidden i32 @http1_decode_from(ptr captures(address), i32, ptr captures(none), i1, ptr captures(none)) nounwind
declare i32 @lml_http1_decode_chunked(ptr captures(address) %data, i32 %len, ptr captures(none) %out_buf, i1 %do_write) nounwind
declare i64 @lml_time_monotonic_ns() nounwind
declare i64 @lml_tcp_connect_host(ptr captures(address_is_null) %host, i32 %port, i32 %timeout_ms) nounwind
declare i32 @lml_tcp_recv(i64 %fd, ptr %buf, i32 %cap, i32 %timeout_ms) nounwind
declare i32 @lml_tcp_send_timeout(i64 %fd, ptr %buf, i32 %len, i32 %timeout_ms) nounwind
declare i64 @lml_tcp_close(i64 %fd) nounwind

@s_http_pfx   = private unnamed_addr constant [8 x i8]  c"http://\00", align 1
@s_http_post  = private unnamed_addr constant [6 x i8]  c"POST \00", align 1
@s_http_ver   = private unnamed_addr constant [18 x i8] c" HTTP/1.1\0D\0AHost: \00", align 1
@s_http_hdrs  = private unnamed_addr constant [51 x i8] c"\0D\0AContent-Type: application/json\0D\0AContent-Length: \00", align 1
@s_http_conn  = private unnamed_addr constant [22 x i8] c"\0D\0AConnection: close\0D\0A\00", align 1
@s_crlf       = private unnamed_addr constant [3 x i8]  c"\0D\0A\00", align 1
@s_slash      = private unnamed_addr constant [2 x i8]  c"/\00", align 1

declare hidden i32 @http1_ascii_starts_with_icase(ptr captures(none), i32, ptr captures(none), i32) nounwind memory(read)

define internal i1 @single_line(ptr %s, i1 %forbid_space) nounwind memory(argmem: read) {
entry:
  %empty = icmp eq ptr %s, null
  br i1 %empty, label %done, label %scan
scan:
  %p = phi ptr [ %s, %entry ], [ %next, %advance ]
  %c = load i8, ptr %p, align 1
  %end = icmp eq i8 %c, 0
  br i1 %end, label %done, label %check
check:
  %ctrl = icmp ult i8 %c, 32
  %is_sp = icmp eq i8 %c, 32
  %bad_sp = and i1 %forbid_space, %is_sp
  %is_del = icmp eq i8 %c, 127
  %bad0 = or i1 %ctrl, %bad_sp
  %bad = or i1 %bad0, %is_del
  br i1 %bad, label %fail, label %advance
advance:
  %next = getelementptr i8, ptr %p, i64 1
  br label %scan
done:
  ret i1 true
fail:
  ret i1 false
}

; Return the absolute body offset of a successful final response, zero if
; another read is needed, or -1 on failure. Keep offsets and interim count
; across buffer moves. The caller retains the full sequence for the aggregate
; response limit.
define hidden i32 @http1_post_headers(ptr captures(none) %data, i32 %len, i32 %old_len, ptr captures(none) %cursor, ptr captures(none) %interim_cnt, ptr captures(none) %cl, ptr captures(none) %chunked) nounwind {
entry:
  %status = alloca i32, align 4
  %first = load i32, ptr %cursor, align 4
  ; A split CRLF CRLF needs at most three bytes of overlap.
  %tail = sub i32 %old_len, 3
  br label %scan
scan:
  %start = phi i32 [ %first, %entry ], [ %end, %keep_interim ]
  %after = icmp sgt i32 %tail, %start
  %offset = select i1 %after, i32 %tail, i32 %start
  %p = getelementptr i8, ptr %data, i32 %offset
  %left = sub i32 %len, %offset
  %found = call i32 @lml_http1_header_end(ptr %p, i32 %left)
  %complete = icmp sge i32 %found, 0
  br i1 %complete, label %parse, label %partial
partial:
  store i32 %start, ptr %cursor, align 4
  ret i32 0
parse:
  %end = add i32 %offset, %found
  %size = sub i32 %end, %start
  %header = getelementptr i8, ptr %data, i32 %start
  %ok = call i32 @lml_http1_parse_headers(ptr %header, i32 %size, ptr %status, ptr %cl, ptr %chunked)
  %parsed = icmp ne i32 %ok, 0
  br i1 %parsed, label %classify, label %fail
classify:
  %code = load i32, ptr %status, align 4
  %class = udiv i32 %code, 100
  switch i32 %class, label %fail [
    i32 1, label %interim
    i32 2, label %final
  ]
interim:
  ; RFC 9110 section 15.2. The client cannot switch protocols.
  %upgrade = icmp eq i32 %code, 101
  br i1 %upgrade, label %fail, label %count_interim
count_interim:
  ; Cap consecutive 1xx interim responses at 16 (matching lml/http).
  %ic0 = load i32, ptr %interim_cnt, align 4
  %ic1 = add i32 %ic0, 1
  %too_many = icmp ugt i32 %ic1, 16
  br i1 %too_many, label %fail, label %keep_interim
keep_interim:
  store i32 %ic1, ptr %interim_cnt, align 4
  br label %scan
final:
  %empty = icmp eq i32 %code, 204
  br i1 %empty, label %no_content, label %done
no_content:
  ; RFC 9112 section 6.3. Finish at the empty line regardless of framing fields.
  store i32 0, ptr %cl, align 4
  store i32 0, ptr %chunked, align 4
  br label %done
done:
  ret i32 %end
fail:
  ret i32 -1
}

define internal i32 @post_request(ptr captures(address) %url, ptr captures(address) %body, i32 %body_len, ptr captures(address) %hdr1, ptr captures(address) %hdr2, ptr captures(none) %out_body_buf) nounwind {
entry:
  %host_buf = alloca [256 x i8], align 1
  %req = alloca %struct.LmlByteBuf, align 8
  %raw = alloca %struct.LmlByteBuf, align 8
  %header_pos = alloca i32, align 4
  %interim_cnt = alloca i32, align 4
  %chunk_pos = alloca i32, align 4
  %cl_val = alloca i32, align 4
  %is_ch = alloca i32, align 4
  ; url starts with "http://" (7 bytes)
  %auth = getelementptr i8, ptr %url, i64 7
  br label %scan_auth

scan_auth:
  %ap = phi ptr [ %auth, %entry ], [ %ap1, %scan_auth_next ]
  %ac = load i8, ptr %ap, align 1
  %a_nul = icmp eq i8 %ac, 0
  %a_sl = icmp eq i8 %ac, 47 ; '/'
  %a_q = icmp eq i8 %ac, 63 ; '?'
  %a_h = icmp eq i8 %ac, 35 ; '#'
  %a01 = or i1 %a_nul, %a_sl
  %a23 = or i1 %a_q, %a_h
  %a_end = or i1 %a01, %a23
  br i1 %a_end, label %find_colon, label %scan_auth_next
scan_auth_next:
  %ap1 = getelementptr i8, ptr %ap, i64 1
  br label %scan_auth

find_colon:
  %cp = phi ptr [ %auth, %scan_auth ], [ %cp1, %fc_next ]
  %at_end = icmp eq ptr %cp, %ap
  br i1 %at_end, label %no_colon, label %fc_chk
fc_chk:
  %cc = load i8, ptr %cp, align 1
  %is_col = icmp eq i8 %cc, 58 ; ':'
  br i1 %is_col, label %has_colon, label %fc_next
fc_next:
  %cp1 = getelementptr i8, ptr %cp, i64 1
  br label %find_colon

no_colon:
  br label %copy_host

has_colon:
  %port_s = getelementptr i8, ptr %cp, i64 1
  br label %pp_loop
pp_loop:
  %pp = phi ptr [ %port_s, %has_colon ], [ %pp1, %pp_step ]
  %pv = phi i32 [ 0, %has_colon ], [ %pv1, %pp_step ]
  %pcnt = phi i32 [ 0, %has_colon ], [ %pcnt1, %pp_step ]
  %pp_done = icmp eq ptr %pp, %ap
  br i1 %pp_done, label %pp_chk, label %pp_c
pp_c:
  %pc = load i8, ptr %pp, align 1
  %pd0 = icmp uge i8 %pc, 48
  %pd1 = icmp ule i8 %pc, 57
  %pd = and i1 %pd0, %pd1
  br i1 %pd, label %pp_step, label %ret0
pp_step:
  %pdv = sub i8 %pc, 48
  %pd32 = zext i8 %pdv to i32
  %pv10 = mul i32 %pv, 10
  %pv1 = add i32 %pv10, %pd32
  %pcnt1 = add i32 %pcnt, 1
  %p_big = icmp sgt i32 %pv1, 65535
  %pp1 = getelementptr i8, ptr %pp, i64 1
  br i1 %p_big, label %ret0, label %pp_loop
pp_chk:
  %p_has = icmp sgt i32 %pcnt, 0
  %p_pos = icmp sgt i32 %pv, 0
  %p_ok = and i1 %p_has, %p_pos
  br i1 %p_ok, label %copy_host, label %ret0

copy_host:
  %host_end = phi ptr [ %ap, %no_colon ], [ %cp, %pp_chk ]
  %port = phi i32 [ 80, %no_colon ], [ %pv, %pp_chk ]
  %he_a = ptrtoaddr ptr %host_end to i64
  %hs_a = ptrtoaddr ptr %auth to i64
  %hlen64 = sub i64 %he_a, %hs_a
  %h_ok0 = icmp ugt i64 %hlen64, 0
  %h_ok1 = icmp ult i64 %hlen64, 256
  %h_ok = and i1 %h_ok0, %h_ok1
  br i1 %h_ok, label %do_copy_host, label %ret0

do_copy_host:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %host_buf, ptr align 1 %auth, i64 %hlen64, i1 false)
  %hnul = getelementptr [256 x i8], ptr %host_buf, i64 0, i64 %hlen64
  store i8 0, ptr %hnul, align 1
  ; Build HTTP/1.1 request in %req
  call void @lml_buf_init(ptr %req)
  %b0 = call i32 @lml_buf_push_cstr(ptr %req, ptr @s_http_post)
  %end_ch = load i8, ptr %ap, align 1
  %is_sl = icmp eq i8 %end_ch, 47
  br i1 %is_sl, label %push_path_scan, label %chk_query_path

chk_query_path:
  %is_q = icmp eq i8 %end_ch, 63
  %b_sl = call i32 @lml_buf_push_cstr(ptr %req, ptr @s_slash)
  %ok_sl = and i32 %b0, %b_sl
  br i1 %is_q, label %push_path_scan, label %after_path

push_path_scan:
  %ok_pre_path = phi i32 [ %b0, %do_copy_host ], [ %ok_sl, %chk_query_path ]
  ; Find length of path up to '#' or '\0'
  br label %ps_loop
ps_loop:
  %psp = phi ptr [ %ap, %push_path_scan ], [ %psp1, %ps_next ]
  %psc = load i8, ptr %psp, align 1
  %ps_end0 = icmp eq i8 %psc, 0
  %ps_end1 = icmp eq i8 %psc, 35 ; '#'
  %ps_end = or i1 %ps_end0, %ps_end1
  br i1 %ps_end, label %ps_push, label %ps_next
ps_next:
  %psp1 = getelementptr i8, ptr %psp, i64 1
  br label %ps_loop
ps_push:
  %pe_a = ptrtoaddr ptr %psp to i64
  %pa_a = ptrtoaddr ptr %ap to i64
  %plen64 = sub i64 %pe_a, %pa_a
  %plen32 = trunc i64 %plen64 to i32
  %b_path = call i32 @lml_buf_push_bytes(ptr %req, ptr %ap, i32 %plen32)
  %ok_path = and i32 %ok_pre_path, %b_path
  br label %after_path

after_path:
  %ok_ap = phi i32 [ %ok_sl, %chk_query_path ], [ %ok_path, %ps_push ]
  %b1 = call i32 @lml_buf_push_cstr(ptr %req, ptr @s_http_ver)
  %b2 = call i32 @lml_buf_push_cstr(ptr %req, ptr %host_buf)
  %ok_ap1 = and i32 %ok_ap, %b1
  %ok_ap2 = and i32 %ok_ap1, %b2
  %non80 = icmp ne i32 %port, 80
  br i1 %non80, label %push_port, label %push_hdrs

push_port:
  %b_col = call i32 @lml_buf_push_u8(ptr %req, i8 58)
  %b_pnum = call i32 @lml_buf_push_u32_dec(ptr %req, i32 %port)
  %ok_pp0 = and i32 %ok_ap2, %b_col
  %ok_pp1 = and i32 %ok_pp0, %b_pnum
  br label %push_hdrs

push_hdrs:
  %ok_ph0 = phi i32 [ %ok_ap2, %after_path ], [ %ok_pp1, %push_port ]
  %b3 = call i32 @lml_buf_push_cstr(ptr %req, ptr @s_http_hdrs)
  %b4 = call i32 @lml_buf_push_u32_dec(ptr %req, i32 %body_len)
  %b5 = call i32 @lml_buf_push_cstr(ptr %req, ptr @s_http_conn)
  %ok_ph1 = and i32 %ok_ph0, %b3
  %ok_ph2 = and i32 %ok_ph1, %b4
  %ok_ph3 = and i32 %ok_ph2, %b5
  ; Optional hdr1
  %has_h1 = icmp ne ptr %hdr1, null
  br i1 %has_h1, label %chk_h1_nonempty, label %chk_h2
chk_h1_nonempty:
  %h1c = load i8, ptr %hdr1, align 1
  %h1_ne = icmp ne i8 %h1c, 0
  br i1 %h1_ne, label %push_h1, label %chk_h2
push_h1:
  %bh1a = call i32 @lml_buf_push_cstr(ptr %req, ptr %hdr1)
  %bh1b = call i32 @lml_buf_push_cstr(ptr %req, ptr @s_crlf)
  %ok_h1a = and i32 %ok_ph3, %bh1a
  %ok_h1b = and i32 %ok_h1a, %bh1b
  br label %chk_h2

chk_h2:
  %ok_h2_in = phi i32 [ %ok_ph3, %push_hdrs ], [ %ok_ph3, %chk_h1_nonempty ], [ %ok_h1b, %push_h1 ]
  %has_h2 = icmp ne ptr %hdr2, null
  br i1 %has_h2, label %chk_h2_nonempty, label %finish_req
chk_h2_nonempty:
  %h2c = load i8, ptr %hdr2, align 1
  %h2_ne = icmp ne i8 %h2c, 0
  br i1 %h2_ne, label %push_h2, label %finish_req
push_h2:
  %bh2a = call i32 @lml_buf_push_cstr(ptr %req, ptr %hdr2)
  %bh2b = call i32 @lml_buf_push_cstr(ptr %req, ptr @s_crlf)
  %ok_h2a = and i32 %ok_h2_in, %bh2a
  %ok_h2b = and i32 %ok_h2a, %bh2b
  br label %finish_req

finish_req:
  %ok_fin0 = phi i32 [ %ok_h2_in, %chk_h2 ], [ %ok_h2_in, %chk_h2_nonempty ], [ %ok_h2b, %push_h2 ]
  %b_end = call i32 @lml_buf_push_cstr(ptr %req, ptr @s_crlf)
  %ok_fin = and i32 %ok_fin0, %b_end
  %hdrs_ok = icmp ne i32 %ok_fin, 0
  br i1 %hdrs_ok, label %chk_body_push, label %fail_req
chk_body_push:
  %has_body = icmp sgt i32 %body_len, 0
  br i1 %has_body, label %push_body, label %do_connect
push_body:
  %b_body = call i32 @lml_buf_push_bytes(ptr %req, ptr %body, i32 %body_len)
  %body_ok = icmp ne i32 %b_body, 0
  br i1 %body_ok, label %do_connect, label %fail_req

do_connect:
  %req_dp = getelementptr %struct.LmlByteBuf, ptr %req, i64 0, i32 0
  %req_lp = getelementptr %struct.LmlByteBuf, ptr %req, i64 0, i32 1
  %req_data = load ptr, ptr %req_dp, align 8
  %req_len = load i32, ptr %req_lp, align 4
  %req_valid = icmp ne ptr %req_data, null
  br i1 %req_valid, label %open_tcp, label %fail_req

open_tcp:
  %fd = call i64 @lml_tcp_connect_host(ptr %host_buf, i32 %port, i32 10000)
  %fd_ok = icmp sge i64 %fd, 0
  br i1 %fd_ok, label %send_req, label %fail_req

send_req:
  %sr = call i32 @lml_tcp_send_timeout(i64 %fd, ptr %req_data, i32 %req_len, i32 30000)
  call void @lml_buf_free(ptr %req)
  %sr_ok = icmp ne i32 %sr, 0
  br i1 %sr_ok, label %recv_prep, label %fail_fd

recv_prep:
  %chunk = call ptr @lml_alloc(i64 4096)
  %ch_ok = icmp ne ptr %chunk, null
  br i1 %ch_ok, label %recv_start, label %fail_fd

recv_start:
  call void @lml_buf_init(ptr %raw)
  store i32 0, ptr %header_pos, align 4
  store i32 0, ptr %interim_cnt, align 4
  store i32 0, ptr %chunk_pos, align 4
  store i32 -1, ptr %cl_val, align 4
  store i32 0, ptr %is_ch, align 4
  %raw_dp = getelementptr %struct.LmlByteBuf, ptr %raw, i64 0, i32 0
  %raw_lp = getelementptr %struct.LmlByteBuf, ptr %raw, i64 0, i32 1
  %recv_t0 = call i64 @lml_time_monotonic_ns()
  %recv_deadline = add i64 %recv_t0, 30000000000
  br label %recv_loop

recv_loop:
  %hdr_end = phi i32 [ 0, %recv_start ], [ %hdr_end_n, %recv_cont ]
  %recv_now = call i64 @lml_time_monotonic_ns()
  %recv_rem_ns = sub i64 %recv_deadline, %recv_now
  %recv_expired = icmp sle i64 %recv_rem_ns, 0
  br i1 %recv_expired, label %fail_recv, label %recv_call

recv_call:
  %recv_rem_ceil = add i64 %recv_rem_ns, 999999
  %recv_rem_ms64 = udiv i64 %recv_rem_ceil, 1000000
  %recv_rem_big = icmp ugt i64 %recv_rem_ms64, 30000
  %recv_rem_cl = select i1 %recv_rem_big, i64 30000, i64 %recv_rem_ms64
  %recv_rem_ms0 = trunc i64 %recv_rem_cl to i32
  %recv_rem_pos = icmp sgt i32 %recv_rem_ms0, 0
  %recv_rem_ms = select i1 %recv_rem_pos, i32 %recv_rem_ms0, i32 1
  %rn = call i32 @lml_tcp_recv(i64 %fd, ptr %chunk, i32 4096, i32 %recv_rem_ms)
  %rn_pos = icmp sgt i32 %rn, 0
  br i1 %rn_pos, label %recv_push, label %recv_eof_or_err

recv_push:
  %cur_len = load i32, ptr %raw_lp, align 4
  %next_len = add i32 %cur_len, %rn
  %too_big = icmp sgt i32 %next_len, 16777216
  br i1 %too_big, label %fail_recv, label %recv_push_do
recv_push_do:
  %pr = call i32 @lml_buf_push_bytes(ptr %raw, ptr %chunk, i32 %rn)
  %pr_ok = icmp ne i32 %pr, 0
  br i1 %pr_ok, label %chk_hdrs_yet, label %fail_recv

chk_hdrs_yet:
  %r_data = load ptr, ptr %raw_dp, align 8
  %r_len = load i32, ptr %raw_lp, align 4
  %have_hdr = icmp sgt i32 %hdr_end, 0
  br i1 %have_hdr, label %chk_body_done, label %try_find_hdr

try_find_hdr:
  %he = call i32 @http1_post_headers(ptr %r_data, i32 %r_len, i32 %cur_len, ptr %header_pos, ptr %interim_cnt, ptr %cl_val, ptr %is_ch)
  %found_h = icmp sgt i32 %he, 0
  br i1 %found_h, label %chk_body_done, label %check_partial
check_partial:
  %partial = icmp eq i32 %he, 0
  br i1 %partial, label %recv_cont, label %fail_recv

chk_body_done:
  %he_cur = phi i32 [ %hdr_end, %chk_hdrs_yet ], [ %he, %try_find_hdr ]
  %avail = sub i32 %r_len, %he_cur
  %ch_flag = load i32, ptr %is_ch, align 4
  %is_chunked = icmp ne i32 %ch_flag, 0
  br i1 %is_chunked, label %chk_chunked_done, label %chk_cl_done

chk_chunked_done:
  %he64 = zext i32 %he_cur to i64
  %bptr = getelementptr i8, ptr %r_data, i64 %he64
  %cd = call i32 @http1_decode_from(ptr %bptr, i32 %avail, ptr %out_body_buf, i1 false, ptr %chunk_pos)
  %cd_done = icmp eq i32 %cd, 1
  br i1 %cd_done, label %recv_done, label %chk_cd_bad
chk_cd_bad:
  %cd_err = icmp slt i32 %cd, 0
  br i1 %cd_err, label %fail_recv, label %recv_cont

chk_cl_done:
  %cl = load i32, ptr %cl_val, align 4
  %has_cl = icmp sge i32 %cl, 0
  br i1 %has_cl, label %chk_cl_len, label %recv_cont
chk_cl_len:
  %cl_full = icmp sge i32 %avail, %cl
  br i1 %cl_full, label %recv_done, label %recv_cont

recv_cont:
  %hdr_end_n = phi i32 [ 0, %check_partial ], [ %he_cur, %chk_cd_bad ], [ %he_cur, %chk_cl_done ], [ %he_cur, %chk_cl_len ]
  br label %recv_loop

recv_eof_or_err:
  %is_eof = icmp eq i32 %rn, 0
  br i1 %is_eof, label %recv_done, label %fail_recv

recv_done:
  %he_final = phi i32 [ %he_cur, %chk_chunked_done ], [ %he_cur, %chk_cl_len ], [ %hdr_end, %recv_eof_or_err ]
  call i64 @lml_tcp_close(i64 %fd)
  call void @lml_free(ptr %chunk)
  %has_final_h = icmp sgt i32 %he_final, 0
  br i1 %has_final_h, label %decode_body, label %fail_raw

decode_body:
  %rd_f = load ptr, ptr %raw_dp, align 8
  %rl_f = load i32, ptr %raw_lp, align 4
  %he_f64 = zext i32 %he_final to i64
  %body_ptr = getelementptr i8, ptr %rd_f, i64 %he_f64
  %avail_f = sub i32 %rl_f, %he_final
  %ch_f = load i32, ptr %is_ch, align 4
  %use_ch = icmp ne i32 %ch_f, 0
  br i1 %use_ch, label %do_chunked, label %do_nonchunked

do_chunked:
  %dr = call i32 @lml_http1_decode_chunked(ptr %body_ptr, i32 %avail_f, ptr %out_body_buf, i1 true)
  %dr_ok = icmp eq i32 %dr, 1
  br i1 %dr_ok, label %ok_raw, label %fail_raw

do_nonchunked:
  %cl_f = load i32, ptr %cl_val, align 4
  %has_cl_f = icmp sge i32 %cl_f, 0
  br i1 %has_cl_f, label %use_cl, label %use_avail

use_cl:
  %enough = icmp sge i32 %avail_f, %cl_f
  br i1 %enough, label %push_final, label %fail_raw

use_avail:
  br label %push_final

push_final:
  %copy_n = phi i32 [ %cl_f, %use_cl ], [ %avail_f, %use_avail ]
  %c_pos = icmp sgt i32 %copy_n, 0
  br i1 %c_pos, label %push_final_do, label %ok_raw
push_final_do:
  %pf = call i32 @lml_buf_push_bytes(ptr %out_body_buf, ptr %body_ptr, i32 %copy_n)
  %pf_ok = icmp ne i32 %pf, 0
  br i1 %pf_ok, label %ok_raw, label %fail_raw

ok_raw:
  call void @lml_buf_free(ptr %raw)
  ret i32 1

fail_recv:
  call i64 @lml_tcp_close(i64 %fd)
  call void @lml_free(ptr %chunk)
  call void @lml_buf_free(ptr %raw)
  call void @lml_buf_clear(ptr %out_body_buf)
  ret i32 0

fail_raw:
  call void @lml_buf_free(ptr %raw)
  call void @lml_buf_clear(ptr %out_body_buf)
  ret i32 0

fail_fd:
  call i64 @lml_tcp_close(i64 %fd)
  ret i32 0

fail_req:
  call void @lml_buf_free(ptr %req)
  br label %ret0

ret0:
  ret i32 0
}

; API: Plain HTTP POST to localhost or numeric IPv4, two optional trusted header lines. Replace output with a 2xx body; 0 on failure. No TLS.
define dso_local i32 @lml_http1_post_json(ptr captures(address) %url, ptr captures(address) %body, i32 %body_len, ptr captures(address) %hdr1, ptr captures(address) %hdr2, ptr captures(address_is_null) %out_body_buf) nounwind {
entry:
  %out_null = icmp eq ptr %out_body_buf, null
  br i1 %out_null, label %ret0, label %clear_out

clear_out:
  call void @lml_buf_clear(ptr %out_body_buf)
  %url_null = icmp eq ptr %url, null
  %blen_neg = icmp slt i32 %body_len, 0
  %bad0 = or i1 %url_null, %blen_neg
  br i1 %bad0, label %ret0, label %chk_body

chk_body:
  %need_b = icmp sgt i32 %body_len, 0
  %b_null = icmp eq ptr %body, null
  %bad_b = and i1 %need_b, %b_null
  br i1 %bad_b, label %ret0, label %chk_scheme

chk_scheme:
  %url_ok = call i1 @single_line(ptr %url, i1 true)
  %h1_ok = call i1 @single_line(ptr %hdr1, i1 false)
  %h2_ok = call i1 @single_line(ptr %hdr2, i1 false)
  %headers_ok = and i1 %h1_ok, %h2_ok
  %safe = and i1 %headers_ok, %url_ok
  br i1 %safe, label %scheme, label %ret0
scheme:
  %ulen = call i32 @lml_str_len(ptr %url)
  %is_http = call i32 @http1_ascii_starts_with_icase(ptr %url, i32 %ulen, ptr @s_http_pfx, i32 7)
  %http_hit = icmp ne i32 %is_http, 0
  br i1 %http_hit, label %do_http, label %ret0

do_http:
  %r1 = call i32 @post_request(ptr %url, ptr %body, i32 %body_len, ptr %hdr1, ptr %hdr2, ptr %out_body_buf)
  ret i32 %r1

ret0:
  ; https:// and unsupported schemes return 0 cleanly
  ret i32 0
}
