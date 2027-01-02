; lml/http1 -- HTTP response framing for bounded buffers.

declare i32 @lml_buf_push_bytes(ptr captures(none), ptr captures(address), i32)
declare i8 @lml_ascii_lower(i8)

@s_hdr_cl     = private unnamed_addr constant [16 x i8] c"content-length:\00", align 1
@s_hdr_te     = private unnamed_addr constant [19 x i8] c"transfer-encoding:\00", align 1
@s_chunked    = private unnamed_addr constant [8 x i8]  c"chunked\00", align 1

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

define internal i32 @ascii_contains_icase(ptr captures(none) %hay, i32 %hlen, ptr captures(none) %needle, i32 %nlen) nounwind memory(read) {
entry:
  %bad = icmp sle i32 %nlen, 0
  br i1 %bad, label %ret1, label %chk_len
chk_len:
  %short = icmp slt i32 %hlen, %nlen
  br i1 %short, label %ret0, label %prep
prep:
  %max_i = sub i32 %hlen, %nlen
  br label %loop
loop:
  %i = phi i32 [ 0, %prep ], [ %i1, %next ]
  %over = icmp sgt i32 %i, %max_i
  br i1 %over, label %ret0, label %try_at
try_at:
  %i64 = zext i32 %i to i64
  %hp = getelementptr i8, ptr %hay, i64 %i64
  %rem = sub i32 %hlen, %i
  %m = call i32 @http1_ascii_starts_with_icase(ptr %hp, i32 %rem, ptr %needle, i32 %nlen)
  %ok = icmp ne i32 %m, 0
  br i1 %ok, label %ret1, label %next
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
  %short = icmp slt i32 %hdr_end, 12
  br i1 %short, label %fail, label %chk_http

chk_http:
  ; Verify "HTTP/"
  %h0 = load i8, ptr %data, align 1
  %p1 = getelementptr i8, ptr %data, i64 1
  %p2 = getelementptr i8, ptr %data, i64 2
  %p3 = getelementptr i8, ptr %data, i64 3
  %p4 = getelementptr i8, ptr %data, i64 4
  %h1 = load i8, ptr %p1, align 1
  %h2 = load i8, ptr %p2, align 1
  %h3 = load i8, ptr %p3, align 1
  %h4 = load i8, ptr %p4, align 1
  %ok0 = icmp eq i8 %h0, 72
  %ok1 = icmp eq i8 %h1, 84
  %ok2 = icmp eq i8 %h2, 84
  %ok3 = icmp eq i8 %h3, 80
  %ok4 = icmp eq i8 %h4, 47
  %a01 = and i1 %ok0, %ok1
  %a23 = and i1 %ok2, %ok3
  %a03 = and i1 %a01, %a23
  %aall = and i1 %a03, %ok4
  br i1 %aall, label %find_sp, label %fail

find_sp:
  %si = phi i32 [ 5, %chk_http ], [ %si1, %find_sp_next ]
  %soob = icmp sge i32 %si, %hdr_end
  br i1 %soob, label %fail, label %find_sp_chk
find_sp_chk:
  %si64 = zext i32 %si to i64
  %sp = getelementptr i8, ptr %data, i64 %si64
  %sc = load i8, ptr %sp, align 1
  %is_cr = icmp eq i8 %sc, 13
  %is_lf = icmp eq i8 %sc, 10
  %is_nl = or i1 %is_cr, %is_lf
  br i1 %is_nl, label %fail, label %find_sp_c2
find_sp_c2:
  %is_sp = icmp eq i8 %sc, 32
  br i1 %is_sp, label %skip_sp, label %find_sp_next
find_sp_next:
  %si1 = add i32 %si, 1
  br label %find_sp

skip_sp:
  %ki = phi i32 [ %si, %find_sp_c2 ], [ %ki1, %skip_sp_next ]
  %koob = icmp sge i32 %ki, %hdr_end
  br i1 %koob, label %fail, label %skip_sp_chk
skip_sp_chk:
  %ki64 = zext i32 %ki to i64
  %kp = getelementptr i8, ptr %data, i64 %ki64
  %kc = load i8, ptr %kp, align 1
  %ks = icmp eq i8 %kc, 32
  br i1 %ks, label %skip_sp_next, label %parse_code
skip_sp_next:
  %ki1 = add i32 %ki, 1
  br label %skip_sp

parse_code:
  %c_end = add i32 %ki, 3
  %c_oob = icmp ugt i32 %c_end, %hdr_end
  br i1 %c_oob, label %fail, label %read_digits
read_digits:
  %k0 = zext i32 %ki to i64
  %dp0 = getelementptr i8, ptr %data, i64 %k0
  %dp1 = getelementptr i8, ptr %dp0, i64 1
  %dp2 = getelementptr i8, ptr %dp0, i64 2
  %dc0 = load i8, ptr %dp0, align 1
  %dc1 = load i8, ptr %dp1, align 1
  %dc2 = load i8, ptr %dp2, align 1
  %d0a = icmp uge i8 %dc0, 48
  %d0b = icmp ule i8 %dc0, 57
  %d1a = icmp uge i8 %dc1, 48
  %d1b = icmp ule i8 %dc1, 57
  %d2a = icmp uge i8 %dc2, 48
  %d2b = icmp ule i8 %dc2, 57
  %d0ok = and i1 %d0a, %d0b
  %d1ok = and i1 %d1a, %d1b
  %d2ok = and i1 %d2a, %d2b
  %d01 = and i1 %d0ok, %d1ok
  %dall = and i1 %d01, %d2ok
  br i1 %dall, label %store_status, label %fail

store_status:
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
  store i32 %status, ptr %out_status, align 4
  br label %find_first_eol

find_first_eol:
  %fi = phi i32 [ %c_end, %store_status ], [ %fi1, %find_first_eol_next ]
  %foob = icmp sge i32 %fi, %hdr_end
  br i1 %foob, label %done, label %find_first_eol_chk
find_first_eol_chk:
  %fi64 = zext i32 %fi to i64
  %fp = getelementptr i8, ptr %data, i64 %fi64
  %fc = load i8, ptr %fp, align 1
  %is_flf = icmp eq i8 %fc, 10
  br i1 %is_flf, label %hdr_lines_start, label %find_first_eol_next
find_first_eol_next:
  %fi1 = add i32 %fi, 1
  br label %find_first_eol

hdr_lines_start:
  %hstart = add i32 %fi, 1
  br label %hdr_line

hdr_line:
  %pos = phi i32 [ %hstart, %hdr_lines_start ], [ %next_pos, %hdr_line_next ]
  %hlim = sub i32 %hdr_end, 2
  %hdone = icmp sge i32 %pos, %hlim
  br i1 %hdone, label %done, label %find_line_end

find_line_end:
  %ei = phi i32 [ %pos, %hdr_line ], [ %ei1, %find_line_end_next ]
  %eoob = icmp sge i32 %ei, %hdr_end
  br i1 %eoob, label %done, label %find_line_end_chk
find_line_end_chk:
  %ei64 = zext i32 %ei to i64
  %ep = getelementptr i8, ptr %data, i64 %ei64
  %ec = load i8, ptr %ep, align 1
  %is_ecr = icmp eq i8 %ec, 13
  %is_elf = icmp eq i8 %ec, 10
  %is_end = or i1 %is_ecr, %is_elf
  br i1 %is_end, label %got_line, label %find_line_end_next
find_line_end_next:
  %ei1 = add i32 %ei, 1
  br label %find_line_end

got_line:
  %llen = sub i32 %ei, %pos
  %pos64 = zext i32 %pos to i64
  %lptr = getelementptr i8, ptr %data, i64 %pos64
  ; Check "content-length:" (15 bytes)
  %is_cl = call i32 @http1_ascii_starts_with_icase(ptr %lptr, i32 %llen, ptr @s_hdr_cl, i32 15)
  %cl_hit = icmp ne i32 %is_cl, 0
  br i1 %cl_hit, label %parse_cl, label %chk_te

parse_cl:
  %ci = phi i32 [ 15, %got_line ], [ %ci1, %parse_cl_ws ]
  %coob = icmp sge i32 %ci, %llen
  br i1 %coob, label %hdr_line_adv, label %parse_cl_c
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
  br i1 %noob, label %parse_cl_done, label %parse_cl_chk
parse_cl_chk:
  %ni64 = zext i32 %ni to i64
  %np = getelementptr i8, ptr %lptr, i64 %ni64
  %nc = load i8, ptr %np, align 1
  %nd0 = icmp uge i8 %nc, 48
  %nd1 = icmp ule i8 %nc, 57
  %nd = and i1 %nd0, %nd1
  br i1 %nd, label %parse_cl_d, label %parse_cl_done
parse_cl_d:
  %ndv = sub i8 %nc, 48
  %nd64 = zext i8 %ndv to i64
  %clv10 = mul i64 %clv, 10
  %clv1 = add i64 %clv10, %nd64
  %ncnt1 = add i32 %ncnt, 1
  %cl_big = icmp sgt i64 %clv1, 134217728
  %ni1 = add i32 %ni, 1
  br i1 %cl_big, label %hdr_line_adv, label %parse_cl_num
parse_cl_done:
  %has_d = icmp sgt i32 %ncnt, 0
  br i1 %has_d, label %store_cl, label %hdr_line_adv
store_cl:
  %cl32 = trunc i64 %clv to i32
  store i32 %cl32, ptr %out_cl, align 4
  br label %hdr_line_adv

chk_te:
  ; Check "transfer-encoding:" (18 bytes)
  %is_te = call i32 @http1_ascii_starts_with_icase(ptr %lptr, i32 %llen, ptr @s_hdr_te, i32 18)
  %te_hit = icmp ne i32 %is_te, 0
  br i1 %te_hit, label %chk_te_val, label %hdr_line_adv
chk_te_val:
  %vptr = getelementptr i8, ptr %lptr, i64 18
  %vlen = sub i32 %llen, 18
  %has_ch = call i32 @ascii_contains_icase(ptr %vptr, i32 %vlen, ptr @s_chunked, i32 7)
  %ch_ok = icmp ne i32 %has_ch, 0
  br i1 %ch_ok, label %set_chunked, label %hdr_line_adv
set_chunked:
  store i32 1, ptr %out_chunked, align 4
  br label %hdr_line_adv

hdr_line_adv:
  %adv1 = add i32 %ei, 1
  %has_lf = icmp slt i32 %adv1, %hdr_end
  br i1 %has_lf, label %chk_adv_lf, label %hdr_line_next
chk_adv_lf:
  %adv1_64 = zext i32 %adv1 to i64
  %ap = getelementptr i8, ptr %data, i64 %adv1_64
  %ac = load i8, ptr %ap, align 1
  %was_cr = icmp eq i8 %ec, 13
  %is_nlf = icmp eq i8 %ac, 10
  %skip2 = and i1 %was_cr, %is_nlf
  %adv2 = add i32 %ei, 2
  %np_sel = select i1 %skip2, i32 %adv2, i32 %adv1
  br label %hdr_line_next

hdr_line_next:
  %next_pos = phi i32 [ %adv1, %hdr_line_adv ], [ %np_sel, %chk_adv_lf ]
  br label %hdr_line

done:
  ret i32 1
fail:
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
  %ei = phi i32 [ %hi, %hex_end ], [ %ei1, %skip_ext_next ]
  %eoob = icmp sge i32 %ei, %len
  br i1 %eoob, label %need_more, label %skip_ext_chk
skip_ext_chk:
  %ei64 = zext i32 %ei to i64
  %ep = getelementptr i8, ptr %data, i64 %ei64
  %ec = load i8, ptr %ep, align 1
  %is_cr = icmp eq i8 %ec, 13
  br i1 %is_cr, label %chk_lf, label %skip_ext_next
skip_ext_next:
  %ei1 = add i32 %ei, 1
  br label %skip_ext

chk_lf:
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
  %t_end = add i32 %dstart, 2
  %t_oob = icmp sgt i32 %t_end, %len
  br i1 %t_oob, label %need_more, label %chk_empty_trailer
chk_empty_trailer:
  %ds64 = zext i32 %dstart to i64
  %tp0 = getelementptr i8, ptr %data, i64 %ds64
  %tp1 = getelementptr i8, ptr %tp0, i64 1
  %tc0 = load i8, ptr %tp0, align 1
  %tc1 = load i8, ptr %tp1, align 1
  %te0 = icmp eq i8 %tc0, 13
  %te1 = icmp eq i8 %tc1, 10
  %te_ok = and i1 %te0, %te1
  br i1 %te_ok, label %complete, label %scan_trailer
scan_trailer:
  %trem = sub i32 %len, %dstart
  %tend = call i32 @lml_http1_header_end(ptr %tp0, i32 %trem)
  %found_t = icmp sge i32 %tend, 0
  br i1 %found_t, label %complete, label %need_more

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
