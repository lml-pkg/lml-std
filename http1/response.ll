; lml/http1 -- HTTP response framing for bounded buffers.

declare i32 @lml_buf_push_bytes(ptr captures(none), ptr captures(address), i32)
declare i8 @lml_ascii_lower(i8)

@s_hdr_cl     = private unnamed_addr constant [16 x i8] c"content-length:\00", align 1
@s_hdr_te     = private unnamed_addr constant [19 x i8] c"transfer-encoding:\00", align 1
@s_chunked    = private unnamed_addr constant [8 x i8]  c"chunked\00", align 1

; RFC 9110 §5.6.2 tchar lookup table (0..127)
@c_http1_tchar = private unnamed_addr constant [128 x i8] [
  i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0,
  i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0,
  i8 0, i8 1, i8 0, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0, i8 0, i8 1, i8 1, i8 0, i8 1, i8 1, i8 0,
  i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0,
  i8 0, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1,
  i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0, i8 0, i8 0, i8 1, i8 1,
  i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1,
  i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0, i8 1, i8 0, i8 1, i8 0
], align 1

; Validate an RFC 9112 field-line: 1*tchar ":" *( HTAB / SP / VCHAR / obs-text ).
; Rejects empty names, obs-fold, whitespace before ':', missing ':', NUL/C0 CTLs, and DEL (0x7F).
; Returns the colon offset (>= 1) on success or -1 on invalid syntax.
define internal i32 @http1_validate_header_line(ptr captures(none) %line, i32 %llen) nounwind memory(read) {
entry:
  br label %scan_name
scan_name:
  %i = phi i32 [ 0, %entry ], [ %i1, %name_step ]
  %at_end = icmp sge i32 %i, %llen
  br i1 %at_end, label %bad, label %name_chk
name_chk:
  %i64 = zext i32 %i to i64
  %np = getelementptr i8, ptr %line, i64 %i64
  %nc = load i8, ptr %np, align 1
  %is_col = icmp eq i8 %nc, 58 ; ':'
  br i1 %is_col, label %got_col, label %chk_tchar
chk_tchar:
  %is_ascii = icmp ult i8 %nc, 128
  br i1 %is_ascii, label %lu_tchar, label %bad
lu_tchar:
  %tidx = zext i8 %nc to i64
  %tp = getelementptr [128 x i8], ptr @c_http1_tchar, i64 0, i64 %tidx
  %tv = load i8, ptr %tp, align 1
  %tc_ok = icmp ne i8 %tv, 0
  br i1 %tc_ok, label %name_step, label %bad
name_step:
  %i1 = add i32 %i, 1
  br label %scan_name
got_col:
  %has_name = icmp sgt i32 %i, 0
  br i1 %has_name, label %val_init, label %bad
val_init:
  %v0 = add i32 %i, 1
  br label %scan_val
scan_val:
  %j = phi i32 [ %v0, %val_init ], [ %j1, %val_step ]
  %v_end = icmp sge i32 %j, %llen
  br i1 %v_end, label %ok, label %val_chk
val_chk:
  %j64 = zext i32 %j to i64
  %vp = getelementptr i8, ptr %line, i64 %j64
  %vc = load i8, ptr %vp, align 1
  %v_tab = icmp eq i8 %vc, 9
  %v_ge32 = icmp uge i8 %vc, 32
  %v_ne127 = icmp ne i8 %vc, 127
  %v_vis = and i1 %v_ge32, %v_ne127
  %v_ok = or i1 %v_tab, %v_vis
  br i1 %v_ok, label %val_step, label %bad
val_step:
  %j1 = add i32 %j, 1
  br label %scan_val
ok:
  ret i32 %i
bad:
  ret i32 -1
}

define hidden i32 @http1_ascii_starts_with_icase(ptr captures(none) %s, i32 %slen, ptr captures(none) %pfx, i32 %plen) nounwind memory(read) {
entry:
  %short = icmp slt i32 %slen, %plen
  br i1 %short, label %ret0, label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %next ]
  %done = icmp sge i32 %i, %plen
  br i1 %done, label %ret1, label %cmp

cmp:
  %i64 = zext i32 %i to i64
  %p1 = getelementptr i8, ptr %s, i64 %i64
  %p2 = getelementptr i8, ptr %pfx, i64 %i64
  %c1 = load i8, ptr %p1, align 1
  %c2 = load i8, ptr %p2, align 1
  %l1 = call i8 @lml_ascii_lower(i8 %c1)
  %l2 = call i8 @lml_ascii_lower(i8 %c2)
  %eq = icmp eq i8 %l1, %l2
  br i1 %eq, label %next, label %ret0

next:
  %i1 = add i32 %i, 1
  br label %loop

ret1:
  ret i32 1
ret0:
  ret i32 0
}

; API: Locate CRLF CRLF in a byte slice. Return offset after the marker or -1 if incomplete.
define dso_local i32 @lml_http1_header_end(ptr captures(none) %data, i32 %len) nounwind memory(argmem: read) {
entry:
  %too_short = icmp slt i32 %len, 4
  br i1 %too_short, label %not_found, label %prep
prep:
  %lim = sub i32 %len, 3
  br label %loop
loop:
  %i = phi i32 [ 0, %prep ], [ %i1, %next ]
  %done = icmp sge i32 %i, %lim
  br i1 %done, label %not_found, label %chk
chk:
  %i64 = zext i32 %i to i64
  %p0 = getelementptr i8, ptr %data, i64 %i64
  %c0 = load i8, ptr %p0, align 1
  %m0 = icmp eq i8 %c0, 13
  br i1 %m0, label %chk1, label %next
chk1:
  %p1 = getelementptr i8, ptr %p0, i64 1
  %p2 = getelementptr i8, ptr %p0, i64 2
  %p3 = getelementptr i8, ptr %p0, i64 3
  %c1 = load i8, ptr %p1, align 1
  %c2 = load i8, ptr %p2, align 1
  %c3 = load i8, ptr %p3, align 1
  %m1 = icmp eq i8 %c1, 10
  %m2 = icmp eq i8 %c2, 13
  %m3 = icmp eq i8 %c3, 10
  %m12 = and i1 %m1, %m2
  %mall = and i1 %m12, %m3
  br i1 %mall, label %found, label %next
found:
  %end = add i32 %i, 4
  ret i32 %end
next:
  %i1 = add i32 %i, 1
  br label %loop
not_found:
  ret i32 -1
}

; API: Read a response header ending at header_end. Return 1 for a parsed status, and report length (-1 if absent) and chunked flag.
define dso_local i32 @lml_http1_parse_headers(ptr captures(none) %data, i32 %hdr_end, ptr captures(none) %out_status, ptr captures(none) %out_cl, ptr captures(none) %out_chunked) nounwind {
entry:
  store i32 0, ptr %out_status, align 4
  store i32 -1, ptr %out_cl, align 4
  store i32 0, ptr %out_chunked, align 4
  ; Minimum status line + CRLF: "HTTP/1.x NNN\r\n" (14 bytes).
  %short = icmp slt i32 %hdr_end, 14
  br i1 %short, label %fail, label %chk_http

chk_http:
  ; Require exact "HTTP/1." + ('0' | '1') + ' ' (RFC 9112 section 4).
  %h0 = load i8, ptr %data, align 1
  %p1 = getelementptr i8, ptr %data, i64 1
  %p2 = getelementptr i8, ptr %data, i64 2
  %p3 = getelementptr i8, ptr %data, i64 3
  %p4 = getelementptr i8, ptr %data, i64 4
  %p5 = getelementptr i8, ptr %data, i64 5
  %p6 = getelementptr i8, ptr %data, i64 6
  %p7 = getelementptr i8, ptr %data, i64 7
  %p8 = getelementptr i8, ptr %data, i64 8
  %h1 = load i8, ptr %p1, align 1
  %h2 = load i8, ptr %p2, align 1
  %h3 = load i8, ptr %p3, align 1
  %h4 = load i8, ptr %p4, align 1
  %h5 = load i8, ptr %p5, align 1
  %h6 = load i8, ptr %p6, align 1
  %h7 = load i8, ptr %p7, align 1
  %h8 = load i8, ptr %p8, align 1
  %ok0 = icmp eq i8 %h0, 72
  %ok1 = icmp eq i8 %h1, 84
  %ok2 = icmp eq i8 %h2, 84
  %ok3 = icmp eq i8 %h3, 80
  %ok4 = icmp eq i8 %h4, 47
  %ok5 = icmp eq i8 %h5, 49
  %ok6 = icmp eq i8 %h6, 46
  %min0 = icmp eq i8 %h7, 48
  %min1 = icmp eq i8 %h7, 49
  %ok7 = or i1 %min0, %min1
  %ok8 = icmp eq i8 %h8, 32
  %a01 = and i1 %ok0, %ok1
  %a23 = and i1 %ok2, %ok3
  %a45 = and i1 %ok4, %ok5
  %a67 = and i1 %ok6, %ok7
  %b03 = and i1 %a01, %a23
  %b47 = and i1 %a45, %a67
  %b07 = and i1 %b03, %b47
  %aall = and i1 %b07, %ok8
  br i1 %aall, label %read_digits, label %fail

read_digits:
  %dp0 = getelementptr i8, ptr %data, i64 9
  %dp1 = getelementptr i8, ptr %data, i64 10
  %dp2 = getelementptr i8, ptr %data, i64 11
  %dp3 = getelementptr i8, ptr %data, i64 12
  %dc0 = load i8, ptr %dp0, align 1
  %dc1 = load i8, ptr %dp1, align 1
  %dc2 = load i8, ptr %dp2, align 1
  %dc3 = load i8, ptr %dp3, align 1
  %d0a = icmp uge i8 %dc0, 48
  %d0b = icmp ule i8 %dc0, 57
  %d1a = icmp uge i8 %dc1, 48
  %d1b = icmp ule i8 %dc1, 57
  %d2a = icmp uge i8 %dc2, 48
  %d2b = icmp ule i8 %dc2, 57
  %d0ok = and i1 %d0a, %d0b
  %d1ok = and i1 %d1a, %d1b
  %d2ok = and i1 %d2a, %d2b
  %d3_sp = icmp eq i8 %dc3, 32
  %d3_cr = icmp eq i8 %dc3, 13
  %d3ok = or i1 %d3_sp, %d3_cr
  %d01 = and i1 %d0ok, %d1ok
  %d23 = and i1 %d2ok, %d3ok
  %dall = and i1 %d01, %d23
  br i1 %dall, label %check_status, label %fail

check_status:
  %v0 = sub i8 %dc0, 48
  %v1 = sub i8 %dc1, 48
  %v2 = sub i8 %dc2, 48
  %v0i = zext i8 %v0 to i32
  %v1i = zext i8 %v1 to i32
  %v2i = zext i8 %v2 to i32
  %m0 = mul i32 %v0i, 100
  %m1 = mul i32 %v1i, 10
  %s01 = add i32 %m0, %m1
  %status = add i32 %s01, %v2i
  %st_lo = icmp uge i32 %status, 100
  %st_hi = icmp ule i32 %status, 599
  %st_ok = and i1 %st_lo, %st_hi
  br i1 %st_ok, label %store_status, label %fail

store_status:
  store i32 %status, ptr %out_status, align 4
  br i1 %d3_cr, label %chk_no_reason_lf, label %find_first_eol

chk_no_reason_lf:
  %dp4 = getelementptr i8, ptr %data, i64 13
  %dc4 = load i8, ptr %dp4, align 1
  %nr_lf = icmp eq i8 %dc4, 10
  br i1 %nr_lf, label %hdr_lines_start, label %fail

find_first_eol:
  %fi = phi i32 [ 13, %store_status ], [ %fi1, %find_first_eol_next ]
  %foob = icmp sge i32 %fi, %hdr_end
  br i1 %foob, label %fail, label %find_first_eol_chk
find_first_eol_chk:
  %fi64 = zext i32 %fi to i64
  %fp = getelementptr i8, ptr %data, i64 %fi64
  %fc = load i8, ptr %fp, align 1
  %is_fcr = icmp eq i8 %fc, 13
  br i1 %is_fcr, label %first_eol_cr, label %find_first_eol_bad
first_eol_cr:
  %flfi = add i32 %fi, 1
  %flfoob = icmp sge i32 %flfi, %hdr_end
  br i1 %flfoob, label %fail, label %first_eol_lf
first_eol_lf:
  %flf64 = zext i32 %flfi to i64
  %flfp = getelementptr i8, ptr %data, i64 %flf64
  %flfc = load i8, ptr %flfp, align 1
  %is_flf = icmp eq i8 %flfc, 10
  %eol_next = add i32 %fi, 2
  br i1 %is_flf, label %hdr_lines_start, label %fail
find_first_eol_bad:
  %f_tab = icmp eq i8 %fc, 9
  %f_ge32 = icmp uge i8 %fc, 32
  %f_ne127 = icmp ne i8 %fc, 127
  %f_vis = and i1 %f_ge32, %f_ne127
  %f_ok = or i1 %f_tab, %f_vis
  br i1 %f_ok, label %find_first_eol_next, label %fail
find_first_eol_next:
  %fi1 = add i32 %fi, 1
  br label %find_first_eol

hdr_lines_start:
  %hstart = phi i32 [ 14, %chk_no_reason_lf ], [ %eol_next, %first_eol_lf ]
  br label %hdr_line

hdr_line:
  %pos = phi i32 [ %hstart, %hdr_lines_start ], [ %next_pos, %hdr_line_next ]
  %seen_cl = phi i1 [ false, %hdr_lines_start ], [ %seen_cl_n, %hdr_line_next ]
  %seen_te = phi i1 [ false, %hdr_lines_start ], [ %seen_te_n, %hdr_line_next ]
  %hlim = sub i32 %hdr_end, 2
  %hdone = icmp sge i32 %pos, %hlim
  br i1 %hdone, label %done, label %find_line_end

find_line_end:
  %ei = phi i32 [ %pos, %hdr_line ], [ %ei1, %find_line_end_next ]
  %eoob = icmp sge i32 %ei, %hdr_end
  br i1 %eoob, label %fail, label %find_line_end_chk
find_line_end_chk:
  %ei64 = zext i32 %ei to i64
  %ep = getelementptr i8, ptr %data, i64 %ei64
  %ec = load i8, ptr %ep, align 1
  %is_ecr = icmp eq i8 %ec, 13
  br i1 %is_ecr, label %chk_line_lf, label %chk_line_bare_lf
chk_line_lf:
  %elf_i = add i32 %ei, 1
  %elf_oob = icmp sge i32 %elf_i, %hdr_end
  br i1 %elf_oob, label %fail, label %chk_line_lf_c
chk_line_lf_c:
  %elf_64 = zext i32 %elf_i to i64
  %elf_p = getelementptr i8, ptr %data, i64 %elf_64
  %elf_c = load i8, ptr %elf_p, align 1
  %elf_ok = icmp eq i8 %elf_c, 10
  br i1 %elf_ok, label %got_line, label %fail
chk_line_bare_lf:
  %is_elf = icmp eq i8 %ec, 10
  br i1 %is_elf, label %fail, label %find_line_end_next
find_line_end_next:
  %ei1 = add i32 %ei, 1
  br label %find_line_end

got_line:
  %llen = sub i32 %ei, %pos
  %empty_line = icmp eq i32 %llen, 0
  br i1 %empty_line, label %done, label %validate_hdr_line

validate_hdr_line:
  %pos64 = zext i32 %pos to i64
  %lptr = getelementptr i8, ptr %data, i64 %pos64
  %col_idx = call i32 @http1_validate_header_line(ptr %lptr, i32 %llen)
  %hdr_valid = icmp sgt i32 %col_idx, 0
  br i1 %hdr_valid, label %chk_cl_hdr, label %fail

chk_cl_hdr:
  ; Check "content-length:" (15 bytes)
  %is_cl = call i32 @http1_ascii_starts_with_icase(ptr %lptr, i32 %llen, ptr @s_hdr_cl, i32 15)
  %cl_hit = icmp ne i32 %is_cl, 0
  br i1 %cl_hit, label %chk_cl_conflict, label %chk_te

chk_cl_conflict:
  ; Reject duplicate Content-Length and Transfer-Encoding + Content-Length smuggling (RFC 9112 section 6.3).
  %cl_bad_dup = or i1 %seen_cl, %seen_te
  br i1 %cl_bad_dup, label %fail, label %parse_cl

parse_cl:
  %ci = phi i32 [ 15, %chk_cl_conflict ], [ %ci1, %parse_cl_ws ]
  %coob = icmp sge i32 %ci, %llen
  br i1 %coob, label %fail, label %parse_cl_c
parse_cl_c:
  %ci64 = zext i32 %ci to i64
  %cp = getelementptr i8, ptr %lptr, i64 %ci64
  %cc = load i8, ptr %cp, align 1
  %cws1 = icmp eq i8 %cc, 32
  %cws2 = icmp eq i8 %cc, 9
  %cws = or i1 %cws1, %cws2
  br i1 %cws, label %parse_cl_ws, label %parse_cl_num
parse_cl_ws:
  %ci1 = add i32 %ci, 1
  br label %parse_cl

parse_cl_num:
  %ni = phi i32 [ %ci, %parse_cl_c ], [ %ni1, %parse_cl_d ]
  %clv = phi i64 [ 0, %parse_cl_c ], [ %clv1, %parse_cl_d ]
  %ncnt = phi i32 [ 0, %parse_cl_c ], [ %ncnt1, %parse_cl_d ]
  %noob = icmp sge i32 %ni, %llen
  br i1 %noob, label %parse_cl_tail_chk, label %parse_cl_chk
parse_cl_chk:
  %ni64 = zext i32 %ni to i64
  %np = getelementptr i8, ptr %lptr, i64 %ni64
  %nc = load i8, ptr %np, align 1
  %nd0 = icmp uge i8 %nc, 48
  %nd1 = icmp ule i8 %nc, 57
  %nd = and i1 %nd0, %nd1
  br i1 %nd, label %parse_cl_d, label %parse_cl_tail_chk
parse_cl_d:
  %ndv = sub i8 %nc, 48
  %nd64 = zext i8 %ndv to i64
  %clv10 = mul i64 %clv, 10
  %clv1 = add i64 %clv10, %nd64
  %ncnt1 = add i32 %ncnt, 1
  ; Overflow (> 128 MiB) is a hard parse error; never ignore it.
  %cl_big = icmp sgt i64 %clv1, 134217728
  %ni1 = add i32 %ni, 1
  br i1 %cl_big, label %fail, label %parse_cl_num
parse_cl_tail_chk:
  %has_d = icmp sgt i32 %ncnt, 0
  br i1 %has_d, label %parse_cl_trail, label %fail
parse_cl_trail:
  %ti = phi i32 [ %ni, %parse_cl_tail_chk ], [ %ti1, %parse_cl_trail_next ]
  %toob = icmp sge i32 %ti, %llen
  br i1 %toob, label %store_cl, label %parse_cl_trail_c
parse_cl_trail_c:
  %ti64 = zext i32 %ti to i64
  %tp = getelementptr i8, ptr %lptr, i64 %ti64
  %tc = load i8, ptr %tp, align 1
  %tws1 = icmp eq i8 %tc, 32
  %tws2 = icmp eq i8 %tc, 9
  %tws = or i1 %tws1, %tws2
  br i1 %tws, label %parse_cl_trail_next, label %fail
parse_cl_trail_next:
  %ti1 = add i32 %ti, 1
  br label %parse_cl_trail
store_cl:
  %cl32 = trunc i64 %clv to i32
  store i32 %cl32, ptr %out_cl, align 4
  br label %hdr_line_next

chk_te:
  ; Check "transfer-encoding:" (18 bytes)
  %is_te = call i32 @http1_ascii_starts_with_icase(ptr %lptr, i32 %llen, ptr @s_hdr_te, i32 18)
  %te_hit = icmp ne i32 %is_te, 0
  br i1 %te_hit, label %chk_te_conflict, label %hdr_line_next

chk_te_conflict:
  ; Reject HTTP/1.0 Transfer-Encoding, TE + CL smuggling, and repeated Transfer-Encoding fields.
  %te_bad_dup = or i1 %seen_cl, %seen_te
  %te_bad = or i1 %te_bad_dup, %min0
  br i1 %te_bad, label %fail, label %trim_te_l

trim_te_l:
  %ts = phi i32 [ 18, %chk_te_conflict ], [ %ts1, %trim_te_l_next ]
  %ts_end = icmp sge i32 %ts, %llen
  br i1 %ts_end, label %fail, label %trim_te_l_c
trim_te_l_c:
  %ts64 = zext i32 %ts to i64
  %tsp = getelementptr i8, ptr %lptr, i64 %ts64
  %tsc = load i8, ptr %tsp, align 1
  %ts_sp = icmp eq i8 %tsc, 32
  %ts_tb = icmp eq i8 %tsc, 9
  %ts_ws = or i1 %ts_sp, %ts_tb
  br i1 %ts_ws, label %trim_te_l_next, label %trim_te_r
trim_te_l_next:
  %ts1 = add i32 %ts, 1
  br label %trim_te_l

trim_te_r:
  %te = phi i32 [ %llen, %trim_te_l_c ], [ %te_m1, %trim_te_r_c ]
  %te_gt = icmp sgt i32 %te, %ts
  br i1 %te_gt, label %trim_te_r_c, label %chk_te_exact
trim_te_r_c:
  %te_m1 = sub i32 %te, 1
  %te64 = zext i32 %te_m1 to i64
  %tep = getelementptr i8, ptr %lptr, i64 %te64
  %tec = load i8, ptr %tep, align 1
  %te_sp = icmp eq i8 %tec, 32
  %te_tb = icmp eq i8 %tec, 9
  %te_ws = or i1 %te_sp, %te_tb
  br i1 %te_ws, label %trim_te_r, label %chk_te_exact

chk_te_exact:
  ; Only exact OWS-trimmed "chunked" transfer-coding is supported (rejects "unchunked" or unknown codings).
  %tlen = sub i32 %te, %ts
  %is_len7 = icmp eq i32 %tlen, 7
  br i1 %is_len7, label %chk_te_word, label %fail
chk_te_word:
  %tptr = getelementptr i8, ptr %lptr, i64 %ts64
  %is_ch = call i32 @http1_ascii_starts_with_icase(ptr %tptr, i32 7, ptr @s_chunked, i32 7)
  %ch_ok = icmp ne i32 %is_ch, 0
  br i1 %ch_ok, label %set_chunked, label %fail
set_chunked:
  store i32 1, ptr %out_chunked, align 4
  br label %hdr_line_next

hdr_line_next:
  %seen_cl_n = phi i1 [ true, %store_cl ], [ %seen_cl, %set_chunked ], [ %seen_cl, %chk_te ]
  %seen_te_n = phi i1 [ %seen_te, %store_cl ], [ true, %set_chunked ], [ %seen_te, %chk_te ]
  %next_pos = add i32 %ei, 2
  br label %hdr_line

done:
  ret i32 1
fail:
  store i32 0, ptr %out_status, align 4
  store i32 -1, ptr %out_cl, align 4
  store i32 0, ptr %out_chunked, align 4
  ret i32 0
}

; API: Scan up to 16 MiB; optionally append chunks to a ByteBuf. Return 1 complete, 0 incomplete, -1 on error. Scan before writing to avoid partial output.
define dso_local i32 @lml_http1_decode_chunked(ptr captures(address) %data, i32 %len, ptr captures(none) %out_buf, i1 %do_write) nounwind {
entry:
  %cursor = alloca i32, align 4
  store i32 0, ptr %cursor, align 4
  %status = call i32 @http1_decode_from(ptr %data, i32 %len, ptr %out_buf, i1 %do_write, ptr %cursor)
  ret i32 %status
}

; The POST receive loop passes the entire growing body and the offset of
; its first incomplete chunk. The one-shot API always starts at zero.
define hidden i32 @http1_decode_from(ptr captures(address) %data, i32 %len, ptr captures(none) %out_buf, i1 %do_write, ptr captures(none) %cursor) nounwind {
entry:
  %start = load i32, ptr %cursor, align 4
  %oversized = icmp ugt i32 %len, 16777216
  br i1 %oversized, label %malformed, label %chunk_loop

chunk_loop:
  %pos = phi i32 [ %start, %entry ], [ %pos_after_chunk, %chunk_done ]
  %oob0 = icmp sge i32 %pos, %len
  br i1 %oob0, label %need_more, label %hex_loop

hex_loop:
  %hi = phi i32 [ %pos, %chunk_loop ], [ %hi1, %hex_add ]
  %sz = phi i64 [ 0, %chunk_loop ], [ %sz1, %hex_add ]
  %hcnt = phi i32 [ 0, %chunk_loop ], [ %hcnt1, %hex_add ]
  %hoob = icmp sge i32 %hi, %len
  br i1 %hoob, label %need_more, label %hex_chk
hex_chk:
  %hi64 = zext i32 %hi to i64
  %hp = getelementptr i8, ptr %data, i64 %hi64
  %hc = load i8, ptr %hp, align 1
  %is_09a = icmp uge i8 %hc, 48
  %is_09b = icmp ule i8 %hc, 57
  %is_09 = and i1 %is_09a, %is_09b
  br i1 %is_09, label %hex_d09, label %hex_chk_af
hex_d09:
  %d09 = sub i8 %hc, 48
  %d09_64 = zext i8 %d09 to i64
  br label %hex_add
hex_chk_af:
  %hl = call i8 @lml_ascii_lower(i8 %hc)
  %is_afa = icmp uge i8 %hl, 97
  %is_afb = icmp ule i8 %hl, 102
  %is_af = and i1 %is_afa, %is_afb
  br i1 %is_af, label %hex_daf, label %hex_end
hex_daf:
  %daf = sub i8 %hl, 87
  %daf_64 = zext i8 %daf to i64
  br label %hex_add
hex_add:
  %dig = phi i64 [ %d09_64, %hex_d09 ], [ %daf_64, %hex_daf ]
  %sz_sh = shl i64 %sz, 4
  %sz1 = or i64 %sz_sh, %dig
  %hcnt1 = add i32 %hcnt, 1
  %sz_big = icmp sgt i64 %sz1, 16777216
  %hi1 = add i32 %hi, 1
  br i1 %sz_big, label %malformed, label %hex_loop

hex_end:
  %has_hex = icmp sgt i32 %hcnt, 0
  br i1 %has_hex, label %skip_ext, label %malformed

skip_ext:
  ; RFC 9112 section 7.1.1: immediate CRLF, or optional OWS followed by ';' and chunk-ext bytes + CRLF.
  %eoob0 = icmp sge i32 %hi, %len
  br i1 %eoob0, label %need_more, label %skip_ext_first
skip_ext_first:
  %hi64_f = zext i32 %hi to i64
  %ep0 = getelementptr i8, ptr %data, i64 %hi64_f
  %ec0 = load i8, ptr %ep0, align 1
  %is_cr0 = icmp eq i8 %ec0, 13
  br i1 %is_cr0, label %chk_lf, label %skip_ext_ows

skip_ext_ows:
  %oi = phi i32 [ %hi, %skip_ext_first ], [ %oi1, %skip_ext_ows_next ]
  %ooob = icmp sge i32 %oi, %len
  br i1 %ooob, label %need_more, label %skip_ext_ows_chk
skip_ext_ows_chk:
  %oi64 = zext i32 %oi to i64
  %op = getelementptr i8, ptr %data, i64 %oi64
  %oc = load i8, ptr %op, align 1
  %o_sp = icmp eq i8 %oc, 32
  %o_tb = icmp eq i8 %oc, 9
  %o_ws = or i1 %o_sp, %o_tb
  br i1 %o_ws, label %skip_ext_ows_next, label %skip_ext_semi
skip_ext_ows_next:
  %oi1 = add i32 %oi, 1
  br label %skip_ext_ows
skip_ext_semi:
  %is_semi = icmp eq i8 %oc, 59 ; ';'
  %ext_start = add i32 %oi, 1
  br i1 %is_semi, label %skip_ext_body, label %malformed

skip_ext_body:
  %bi = phi i32 [ %ext_start, %skip_ext_semi ], [ %bi1, %skip_ext_body_next ]
  %boob = icmp sge i32 %bi, %len
  br i1 %boob, label %need_more, label %skip_ext_body_chk
skip_ext_body_chk:
  %bi64 = zext i32 %bi to i64
  %bp = getelementptr i8, ptr %data, i64 %bi64
  %bc = load i8, ptr %bp, align 1
  %is_bcr = icmp eq i8 %bc, 13
  br i1 %is_bcr, label %chk_lf, label %skip_ext_body_val
skip_ext_body_val:
  ; Reject NUL, bare LF, C0 controls (except HTAB), and DEL inside chunk-ext.
  %b_tab = icmp eq i8 %bc, 9
  %b_ge32 = icmp uge i8 %bc, 32
  %b_ne127 = icmp ne i8 %bc, 127
  %b_vis = and i1 %b_ge32, %b_ne127
  %b_ok = or i1 %b_tab, %b_vis
  br i1 %b_ok, label %skip_ext_body_next, label %malformed
skip_ext_body_next:
  %bi1 = add i32 %bi, 1
  br label %skip_ext_body

chk_lf:
  %ei = phi i32 [ %hi, %skip_ext_first ], [ %bi, %skip_ext_body_chk ]
  %lfi = add i32 %ei, 1
  %lfoob = icmp sge i32 %lfi, %len
  br i1 %lfoob, label %need_more, label %chk_lf_c
chk_lf_c:
  %lfi64 = zext i32 %lfi to i64
  %lfp = getelementptr i8, ptr %data, i64 %lfi64
  %lfc = load i8, ptr %lfp, align 1
  %lf_ok = icmp eq i8 %lfc, 10
  br i1 %lf_ok, label %after_sz_line, label %malformed

after_sz_line:
  %dstart = add i32 %ei, 2
  %is_zero = icmp eq i64 %sz, 0
  br i1 %is_zero, label %chk_trailer, label %copy_chunk

chk_trailer:
  ; RFC 9112 section 7.1: validate every trailer field-line up to the terminating
  ; empty CRLF line, and reject any unexpected trailing bytes after it.
  br label %trailer_line

trailer_line:
  %tpos = phi i32 [ %dstart, %chk_trailer ], [ %tnext, %trailer_valid ]
  %t_at_end = icmp sge i32 %tpos, %len
  br i1 %t_at_end, label %need_more, label %trailer_eol

trailer_eol:
  %ti = phi i32 [ %tpos, %trailer_line ], [ %ti1, %trailer_eol_next ]
  %ti_oob = icmp sge i32 %ti, %len
  br i1 %ti_oob, label %need_more, label %trailer_eol_chk

trailer_eol_chk:
  %ti64 = zext i32 %ti to i64
  %tip = getelementptr i8, ptr %data, i64 %ti64
  %tic = load i8, ptr %tip, align 1
  %ti_cr = icmp eq i8 %tic, 13
  br i1 %ti_cr, label %trailer_chk_lf, label %trailer_chk_lf_bare

trailer_chk_lf_bare:
  %ti_lf = icmp eq i8 %tic, 10
  br i1 %ti_lf, label %malformed, label %trailer_eol_next

trailer_eol_next:
  %ti1 = add i32 %ti, 1
  br label %trailer_eol

trailer_chk_lf:
  %tlf_i = add i32 %ti, 1
  %tlf_oob = icmp sge i32 %tlf_i, %len
  br i1 %tlf_oob, label %need_more, label %trailer_rd_lf

trailer_rd_lf:
  %tlf64 = zext i32 %tlf_i to i64
  %tlfp = getelementptr i8, ptr %data, i64 %tlf64
  %tlfc = load i8, ptr %tlfp, align 1
  %tlf_ok = icmp eq i8 %tlfc, 10
  br i1 %tlf_ok, label %trailer_got_line, label %malformed

trailer_got_line:
  %tllen = sub i32 %ti, %tpos
  %tnext = add i32 %ti, 2
  %t_empty = icmp eq i32 %tllen, 0
  br i1 %t_empty, label %trailer_end_chk, label %trailer_validate

trailer_validate:
  %tpos64 = zext i32 %tpos to i64
  %tlptr = getelementptr i8, ptr %data, i64 %tpos64
  %tcol = call i32 @http1_validate_header_line(ptr %tlptr, i32 %tllen)
  %t_ok = icmp sgt i32 %tcol, 0
  br i1 %t_ok, label %trailer_valid, label %malformed

trailer_valid:
  br label %trailer_line

trailer_end_chk:
  %no_trailing = icmp eq i32 %tnext, %len
  br i1 %no_trailing, label %complete, label %malformed

copy_chunk:
  %sz32 = trunc i64 %sz to i32
  %dend = add i32 %dstart, %sz32
  %pos_after_chunk = add i32 %dend, 2
  %too_far = icmp sgt i32 %pos_after_chunk, %len
  br i1 %too_far, label %need_more, label %chk_chunk_crlf

chk_chunk_crlf:
  %de64 = zext i32 %dend to i64
  %cp0 = getelementptr i8, ptr %data, i64 %de64
  %cp1 = getelementptr i8, ptr %cp0, i64 1
  %cc0 = load i8, ptr %cp0, align 1
  %cc1 = load i8, ptr %cp1, align 1
  %cr_ok = icmp eq i8 %cc0, 13
  %cl_ok = icmp eq i8 %cc1, 10
  %crlf_ok = and i1 %cr_ok, %cl_ok
  br i1 %crlf_ok, label %maybe_write, label %malformed

maybe_write:
  br i1 %do_write, label %do_push, label %chunk_done
do_push:
  %ds2 = zext i32 %dstart to i64
  %src = getelementptr i8, ptr %data, i64 %ds2
  %pr = call i32 @lml_buf_push_bytes(ptr %out_buf, ptr %src, i32 %sz32)
  %pok = icmp ne i32 %pr, 0
  br i1 %pok, label %chunk_done, label %malformed

chunk_done:
  br label %chunk_loop

complete:
  ret i32 1
need_more:
  store i32 %pos, ptr %cursor, align 4
  ret i32 0
malformed:
  ret i32 -1
}
