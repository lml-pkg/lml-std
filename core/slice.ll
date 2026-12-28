; lml/core -- byte slices, validated UTF-8 iteration and buffer operations.

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlUtf8Step = type { i32, i32 }

declare void @lml_buf_clear(ptr captures(none)) nounwind
declare i8 @lml_ascii_lower(i8) nounwind memory(none)
declare void @llvm.memmove.p0.p0.i64(ptr, ptr, i64, i1 immarg) nounwind

@slice_empty = private unnamed_addr constant [1 x i8] c"\00", align 1

define internal i1 @slice_is_ascii_ws(i8 %b) nounwind memory(none) {
entry:
  %is_sp = icmp eq i8 %b, 32
  %ge9 = icmp uge i8 %b, 9
  %le13 = icmp ule i8 %b, 13
  %ctl = and i1 %ge9, %le13
  %r = or i1 %is_sp, %ctl
  ret i1 %r
}

; API: Return a borrowed slice trimmed of ASCII whitespace, U+0085, U+00A0 and U+3000. Empty input returns an empty static string.
define dso_local void @lml_utf8_trim_slice(ptr %s, i32 %len, ptr captures(none) %out_ptr, ptr captures(none) %out_len) nounwind memory(argmem: readwrite) {
entry:
  %sn = icmp eq ptr %s, null
  %le0 = icmp sle i32 %len, 0
  %emp = or i1 %sn, %le0
  br i1 %emp, label %ret_emp, label %lead_loop
ret_emp:
  store ptr @slice_empty, ptr %out_ptr, align 8
  store i32 0, ptr %out_len, align 4
  ret void
lead_loop:
  %st = phi i32 [ 0, %entry ], [ %st_n1, %lead_adv1 ], [ %st_n2, %lead_adv2 ], [ %st_n3, %lead_adv3 ]
  %rem = sub i32 %len, %st
  %has = icmp sgt i32 %rem, 0
  br i1 %has, label %lead_chk, label %ret_emp
lead_chk:
  %st64 = zext i32 %st to i64
  %p0 = getelementptr i8, ptr %s, i64 %st64
  %b0 = load i8, ptr %p0, align 1
  %ws1 = call i1 @slice_is_ascii_ws(i8 %b0)
  br i1 %ws1, label %lead_adv1, label %lead_chk2
lead_adv1:
  %st_n1 = add i32 %st, 1
  br label %lead_loop
lead_chk2:
  %is_c2 = icmp eq i8 %b0, -62
  %ge2 = icmp sge i32 %rem, 2
  %try2 = and i1 %is_c2, %ge2
  br i1 %try2, label %lead_b2, label %lead_chk3
lead_b2:
  %p1 = getelementptr i8, ptr %p0, i64 1
  %b1 = load i8, ptr %p1, align 1
  %is_85 = icmp eq i8 %b1, -123
  %is_a0 = icmp eq i8 %b1, -96
  %ws2 = or i1 %is_85, %is_a0
  br i1 %ws2, label %lead_adv2, label %trail_loop
lead_adv2:
  %st_n2 = add i32 %st, 2
  br label %lead_loop
lead_chk3:
  %is_e3 = icmp eq i8 %b0, -29
  %ge3 = icmp sge i32 %rem, 3
  %try3 = and i1 %is_e3, %ge3
  br i1 %try3, label %lead_b3, label %trail_loop
lead_b3:
  %p1b = getelementptr i8, ptr %p0, i64 1
  %p2b = getelementptr i8, ptr %p0, i64 2
  %b1b = load i8, ptr %p1b, align 1
  %b2b = load i8, ptr %p2b, align 1
  %z1 = icmp eq i8 %b1b, -128
  %z2 = icmp eq i8 %b2b, -128
  %ws3 = and i1 %z1, %z2
  br i1 %ws3, label %lead_adv3, label %trail_loop
lead_adv3:
  %st_n3 = add i32 %st, 3
  br label %lead_loop
trail_loop:
  %en = phi i32 [ %len, %lead_b2 ], [ %len, %lead_chk3 ], [ %len, %lead_b3 ], [ %en_n1, %trail_dec1 ], [ %en_n2, %trail_dec2 ], [ %en_n3, %trail_dec3 ]
  %tlen = sub i32 %en, %st
  %thas = icmp sgt i32 %tlen, 0
  br i1 %thas, label %trail_chk, label %done
trail_chk:
  %em1 = sub i32 %en, 1
  %em1_64 = zext i32 %em1 to i64
  %pe = getelementptr i8, ptr %s, i64 %em1_64
  %be = load i8, ptr %pe, align 1
  %tws1 = call i1 @slice_is_ascii_ws(i8 %be)
  br i1 %tws1, label %trail_dec1, label %trail_chk2
trail_dec1:
  %en_n1 = sub i32 %en, 1
  br label %trail_loop
trail_chk2:
  %t_85 = icmp eq i8 %be, -123
  %t_a0 = icmp eq i8 %be, -96
  %t_b2 = or i1 %t_85, %t_a0
  %tge2 = icmp sge i32 %tlen, 2
  %ttry2 = and i1 %t_b2, %tge2
  br i1 %ttry2, label %trail_p2, label %trail_chk3
trail_p2:
  %em2 = sub i32 %en, 2
  %em2_64 = zext i32 %em2 to i64
  %pe2 = getelementptr i8, ptr %s, i64 %em2_64
  %be2 = load i8, ptr %pe2, align 1
  %t_c2 = icmp eq i8 %be2, -62
  br i1 %t_c2, label %trail_dec2, label %done
trail_dec2:
  %en_n2 = sub i32 %en, 2
  br label %trail_loop
trail_chk3:
  %t_80 = icmp eq i8 %be, -128
  %tge3 = icmp sge i32 %tlen, 3
  %ttry3 = and i1 %t_80, %tge3
  br i1 %ttry3, label %trail_p3, label %done
trail_p3:
  %em2b = sub i32 %en, 2
  %em3b = sub i32 %en, 3
  %em2b_64 = zext i32 %em2b to i64
  %em3b_64 = zext i32 %em3b to i64
  %pe2b = getelementptr i8, ptr %s, i64 %em2b_64
  %pe3b = getelementptr i8, ptr %s, i64 %em3b_64
  %be2b = load i8, ptr %pe2b, align 1
  %be3b = load i8, ptr %pe3b, align 1
  %tm1 = icmp eq i8 %be2b, -128
  %tm2 = icmp eq i8 %be3b, -29
  %tws3 = and i1 %tm1, %tm2
  br i1 %tws3, label %trail_dec3, label %done
trail_dec3:
  %en_n3 = sub i32 %en, 3
  br label %trail_loop
done:
  %fin_len = sub i32 %en, %st
  %st_fin64 = zext i32 %st to i64
  %fin_ptr = getelementptr i8, ptr %s, i64 %st_fin64
  store ptr %fin_ptr, ptr %out_ptr, align 8
  store i32 %fin_len, ptr %out_len, align 4
  ret void
}

; API: Count bytes of the first max_chars code points of a valid UTF-8 slice. Does not validate the input.
define dso_local i32 @lml_utf8_prefix_bytes(ptr captures(address_is_null) %s, i32 %len, i32 %max_chars) nounwind memory(read) {
entry:
  %sn = icmp eq ptr %s, null
  %le0 = icmp sle i32 %len, 0
  %mc0 = icmp sle i32 %max_chars, 0
  %b0 = or i1 %sn, %le0
  %skip = or i1 %b0, %mc0
  br i1 %skip, label %ret0, label %loop
ret0:
  ret i32 0
loop:
  %i = phi i32 [ 0, %entry ], [ %ni, %adv ]
  %chars = phi i32 [ 0, %entry ], [ %nchars, %adv ]
  %lt = icmp slt i32 %i, %len
  br i1 %lt, label %chk, label %done
chk:
  %i64 = zext i32 %i to i64
  %p = getelementptr i8, ptr %s, i64 %i64
  %b = load i8, ptr %p, align 1
  %top = and i8 %b, -64
  %is_cont = icmp eq i8 %top, -128
  br i1 %is_cont, label %adv_cont, label %chk_lead
chk_lead:
  %hit = icmp sge i32 %chars, %max_chars
  br i1 %hit, label %done, label %adv_lead
adv_lead:
  %c1 = add i32 %chars, 1
  br label %adv
adv_cont:
  br label %adv
adv:
  %nchars = phi i32 [ %c1, %adv_lead ], [ %chars, %adv_cont ]
  %ni = add i32 %i, 1
  br label %loop
done:
  ret i32 %i
}

; Compare a bounded slice with either another slice or a terminated literal.
; Check the end of the pattern before the input so a prefix may match at EOF.
; Constant mode flags let the optimizer remove all unused cases.
define internal i32 @slice_matches(ptr captures(address_is_null) %s, i32 %len, ptr captures(address_is_null) %pattern, i32 %n, i32 %icase, i1 %prefix, i1 %cstr) nounwind memory(argmem: read) {
entry:
  %neg = icmp slt i32 %len, 0
  %pn = icmp slt i32 %n, 0
  %invalid = or i1 %neg, %pn
  %no_input = icmp eq ptr %s, null
  %nonempty = icmp ne i32 %len, 0
  %bad_input = and i1 %no_input, %nonempty
  %no_pattern = icmp eq ptr %pattern, null
  %has_len = icmp ne i32 %n, 0
  %need_pattern = or i1 %cstr, %has_len
  %bad_pattern = and i1 %no_pattern, %need_pattern
  %bad_ptr = or i1 %bad_input, %bad_pattern
  %bad = or i1 %invalid, %bad_ptr
  %eq_len = icmp eq i32 %len, %n
  %fits = icmp uge i32 %len, %n
  %enough = select i1 %prefix, i1 %fits, i1 %eq_len
  %possible = or i1 %cstr, %enough
  %go = select i1 %bad, i1 false, i1 %possible
  %fold = icmp ne i32 %icase, 0
  br i1 %go, label %loop, label %no
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %advance ]
  %end = icmp eq i32 %i, %n
  %stop = select i1 %cstr, i1 false, i1 %end
  br i1 %stop, label %yes, label %peek
peek:
  %pp = getelementptr i8, ptr %pattern, i32 %i
  %b = load i8, ptr %pp, align 1
  %nul = icmp eq i8 %b, 0
  %term = and i1 %cstr, %nul
  %eof = icmp eq i32 %i, %len
  br i1 %term, label %finish, label %check
finish:
  %match = or i1 %prefix, %eof
  %result = zext i1 %match to i32
  ret i32 %result
check:
  br i1 %eof, label %no, label %compare
compare:
  %sp = getelementptr i8, ptr %s, i32 %i
  %a = load i8, ptr %sp, align 1
  %equal = icmp eq i8 %a, %b
  br i1 %equal, label %advance, label %different
different:
  br i1 %fold, label %ascii, label %no
ascii:
  %la = call i8 @lml_ascii_lower(i8 %a)
  %lb = call i8 @lml_ascii_lower(i8 %b)
  %same = icmp eq i8 %la, %lb
  br i1 %same, label %advance, label %no
advance:
  %next = add i32 %i, 1
  br label %loop
yes:
  ret i32 1
no:
  ret i32 0
}

; API: Test a byte slice against a second byte slice, including embedded zero bytes. Return 1 for equality. Nonzero icase folds ASCII only.
define dso_local i32 @lml_slice_eq(ptr captures(address_is_null) %s, i32 %len, ptr captures(address_is_null) %pattern, i32 %n, i32 %icase) nounwind memory(argmem: read) {
entry:
  %ok = call i32 @slice_matches(ptr %s, i32 %len, ptr %pattern, i32 %n, i32 %icase, i1 false, i1 false)
  ret i32 %ok
}

; API: Test a byte slice against a NUL-terminated string. Return 1 for equality. Nonzero icase folds ASCII only.
define dso_local i32 @lml_slice_eq_cstr(ptr captures(address_is_null) %s, i32 %len, ptr captures(address_is_null) %pattern, i32 %icase) nounwind memory(argmem: read) {
entry:
  %ok = call i32 @slice_matches(ptr %s, i32 %len, ptr %pattern, i32 0, i32 %icase, i1 false, i1 true)
  ret i32 %ok
}

; API: Test a byte slice against a second byte slice, including embedded zero bytes. Return 1 for a matching prefix. Nonzero icase folds ASCII only.
define dso_local i32 @lml_slice_starts_with(ptr captures(address_is_null) %s, i32 %len, ptr captures(address_is_null) %pattern, i32 %n, i32 %icase) nounwind memory(argmem: read) {
entry:
  %ok = call i32 @slice_matches(ptr %s, i32 %len, ptr %pattern, i32 %n, i32 %icase, i1 true, i1 false)
  ret i32 %ok
}

; API: Test a byte slice against a NUL-terminated string. Return 1 for a matching prefix. Nonzero icase folds ASCII only.
define dso_local i32 @lml_slice_starts_with_cstr(ptr captures(address_is_null) %s, i32 %len, ptr captures(address_is_null) %pattern, i32 %icase) nounwind memory(argmem: read) {
entry:
  %ok = call i32 @slice_matches(ptr %s, i32 %len, ptr %pattern, i32 0, i32 %icase, i1 true, i1 true)
  ret i32 %ok
}

; API: Return the first byte offset or -1 for no match, a null pointer or nonpositive length.
define dso_local i32 @lml_slice_index_byte(ptr captures(address_is_null) %s, i32 %len, i8 %byte) nounwind memory(argmem: read) {
entry:
  %null = icmp eq ptr %s, null
  %empty = icmp sle i32 %len, 0
  %skip = or i1 %null, %empty
  br i1 %skip, label %miss, label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %advance ]
  %p = getelementptr i8, ptr %s, i32 %i
  %b = load i8, ptr %p, align 1
  %hit = icmp eq i8 %b, %byte
  br i1 %hit, label %found, label %advance
advance:
  %next = add i32 %i, 1
  %more = icmp ult i32 %next, %len
  br i1 %more, label %loop, label %miss
found:
  ret i32 %i
miss:
  ret i32 -1
}

; API: Compare the full buffer length and contents with a NUL-terminated string, including any embedded zero bytes in the buffer.
define dso_local i1 @lml_buf_eq_cstr(ptr captures(none) %buf, ptr captures(address_is_null) %lit) nounwind memory(read) {
entry:
  %p_data = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 0
  %p_len = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 1
  %data = load ptr, ptr %p_data, align 8
  %blen = load i32, ptr %p_len, align 4
  ; Preserve the historical null-as-empty behavior of the buffer helper.
  %null = icmp eq ptr %lit, null
  %text = select i1 %null, ptr @slice_empty, ptr %lit
  %ok = call i32 @lml_slice_eq_cstr(ptr %data, i32 %blen, ptr %text, i32 0)
  %same = icmp ne i32 %ok, 0
  ret i1 %same
}

; API: Parse an entire decimal slice with optional plus if enabled. On overflow or invalid input return 0 without writing the output.
define dso_local i32 @lml_parse_u64_digits(ptr captures(address_is_null) %s, i32 %len, i32 %allow_plus, ptr captures(none) %out_val) nounwind memory(argmem: readwrite) {
entry:
  %sn = icmp eq ptr %s, null
  %le0 = icmp sle i32 %len, 0
  %bad0 = or i1 %sn, %le0
  br i1 %bad0, label %ret0, label %chk_plus
chk_plus:
  %ap = icmp ne i32 %allow_plus, 0
  %b0 = load i8, ptr %s, align 1
  %is_p = icmp eq i8 %b0, 43
  %skip_p = and i1 %ap, %is_p
  %st = select i1 %skip_p, i32 1, i32 0
  %has_d = icmp slt i32 %st, %len
  br i1 %has_d, label %loop, label %ret0
loop:
  %i = phi i32 [ %st, %chk_plus ], [ %ni, %step ]
  %acc = phi i64 [ 0, %chk_plus ], [ %acc2, %step ]
  %lt = icmp slt i32 %i, %len
  br i1 %lt, label %read, label %done
read:
  %i64 = zext i32 %i to i64
  %p = getelementptr i8, ptr %s, i64 %i64
  %ch = load i8, ptr %p, align 1
  %d0 = sub i8 %ch, 48
  %is_dig = icmp ule i8 %d0, 9
  br i1 %is_dig, label %chk_ovf, label %ret0
chk_ovf:
  %d64 = zext i8 %d0 to i64
  %gt_cut = icmp ugt i64 %acc, 1844674407370955161
  %eq_cut = icmp eq i64 %acc, 1844674407370955161
  %gt_lim = icmp ugt i64 %d64, 5
  %ovf_eq = and i1 %eq_cut, %gt_lim
  %ovf = or i1 %gt_cut, %ovf_eq
  br i1 %ovf, label %ret0, label %step
step:
  %acc1 = mul i64 %acc, 10
  %acc2 = add i64 %acc1, %d64
  %ni = add i32 %i, 1
  br label %loop
done:
  store i64 %acc, ptr %out_val, align 8
  ret i32 1
ret0:
  ret i32 0
}

; API: Return the first LF byte offset or -1 if absent. Does not consume input.
define dso_local i32 @lml_buf_find_nl(ptr captures(none) %buf) nounwind memory(read) {
entry:
  %dp = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 0
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  %d = load ptr, ptr %dp, align 8
  %l = load i32, ptr %lp, align 4
  %offset = call i32 @lml_slice_index_byte(ptr %d, i32 %l, i8 10)
  ret i32 %offset
}

; API: Remove up to drop_n bytes in place, retaining capacity. Nonpositive counts do nothing.
define dso_local void @lml_buf_drain_prefix(ptr captures(none) %buf, i32 %drop_n) nounwind {
entry:
  %dp = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 0
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  %d = load ptr, ptr %dp, align 8
  %l = load i32, ptr %lp, align 4
  %le0 = icmp sle i32 %drop_n, 0
  %null_d = icmp eq ptr %d, null
  %skip = or i1 %le0, %null_d
  br i1 %skip, label %done, label %chk_all
chk_all:
  %all = icmp sge i32 %drop_n, %l
  br i1 %all, label %clear, label %shift
clear:
  call void @lml_buf_clear(ptr %buf)
  ret void
shift:
  %rem = sub i32 %l, %drop_n
  %d64 = zext i32 %drop_n to i64
  %r64 = zext i32 %rem to i64
  %src = getelementptr i8, ptr %d, i64 %d64
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %src, i64 %r64, i1 false)
  store i32 %rem, ptr %lp, align 4
  %np = getelementptr i8, ptr %d, i64 %r64
  store i8 0, ptr %np, align 1
  br label %done
done:
  ret void
}

; API: Decode at a byte offset. Return {scalar,next}; invalid bytes consume one byte as U+FFFD, out of bounds returns {-1,pos}.
define dso_local %struct.LmlUtf8Step @lml_utf8_next(ptr captures(none) %s, i32 %len, i32 %pos) nounwind memory(argmem: read) {
entry:
  %nonneg = icmp sge i32 %pos, 0
  %inside = icmp slt i32 %pos, %len
  %valid = and i1 %nonneg, %inside
  br i1 %valid, label %decode, label %end
end:
  %sentinel = insertvalue %struct.LmlUtf8Step poison, i32 -1, 0
  %stop = insertvalue %struct.LmlUtf8Step %sentinel, i32 %pos, 1
  ret %struct.LmlUtf8Step %stop
decode:
  %pos64 = sext i32 %pos to i64
  %p0 = getelementptr i8, ptr %s, i64 %pos64
  %b0r = load i8, ptr %p0, align 1
  %b0 = zext i8 %b0r to i32
  %p1_i = add i32 %pos, 1
  %is_ascii = icmp ult i32 %b0, 128
  br i1 %is_ascii, label %ret_ascii, label %chk2
ret_ascii:
  %r0 = insertvalue %struct.LmlUtf8Step poison, i32 %b0, 0
  %r1 = insertvalue %struct.LmlUtf8Step %r0, i32 %p1_i, 1
  ret %struct.LmlUtf8Step %r1

chk2:
  %m2 = and i32 %b0, 224
  %is2 = icmp eq i32 %m2, 192
  br i1 %is2, label %do2, label %chk3
do2:
  %ge_c2 = icmp uge i32 %b0, 194
  %has2 = icmp slt i32 %p1_i, %len
  %ok2a = and i1 %ge_c2, %has2
  br i1 %ok2a, label %do2b, label %invalid
do2b:
  %p1_64 = sext i32 %p1_i to i64
  %ptr1 = getelementptr i8, ptr %s, i64 %p1_64
  %b1r = load i8, ptr %ptr1, align 1
  %b1 = zext i8 %b1r to i32
  %c1m = and i32 %b1, 192
  %c1ok = icmp eq i32 %c1m, 128
  br i1 %c1ok, label %ok2, label %invalid
ok2:
  %t20 = and i32 %b0, 31
  %t21 = shl i32 %t20, 6
  %t22 = and i32 %b1, 63
  %cp2 = or i32 %t21, %t22
  %n2 = add i32 %pos, 2
  %r20 = insertvalue %struct.LmlUtf8Step poison, i32 %cp2, 0
  %r21 = insertvalue %struct.LmlUtf8Step %r20, i32 %n2, 1
  ret %struct.LmlUtf8Step %r21

chk3:
  %m3 = and i32 %b0, 240
  %is3 = icmp eq i32 %m3, 224
  br i1 %is3, label %do3, label %chk4
do3:
  %p2_i = add i32 %pos, 2
  %has3 = icmp ult i32 %p2_i, %len
  br i1 %has3, label %do3b, label %invalid
do3b:
  %p1_3 = sext i32 %p1_i to i64
  %p2_3 = sext i32 %p2_i to i64
  %ptr31 = getelementptr i8, ptr %s, i64 %p1_3
  %ptr32 = getelementptr i8, ptr %s, i64 %p2_3
  %b31r = load i8, ptr %ptr31, align 1
  %b32r = load i8, ptr %ptr32, align 1
  %b31 = zext i8 %b31r to i32
  %b32 = zext i8 %b32r to i32
  %c31 = and i32 %b31, 192
  %c32 = and i32 %b32, 192
  %ok31 = icmp eq i32 %c31, 128
  %ok32 = icmp eq i32 %c32, 128
  %ok3c = and i1 %ok31, %ok32
  br i1 %ok3c, label %do3c, label %invalid
do3c:
  %t30 = and i32 %b0, 15
  %t31 = shl i32 %t30, 12
  %t32 = and i32 %b31, 63
  %t33 = shl i32 %t32, 6
  %t34 = and i32 %b32, 63
  %t35 = or i32 %t31, %t33
  %cp3 = or i32 %t35, %t34
  %ge800 = icmp uge i32 %cp3, 2048
  %s_lo = icmp uge i32 %cp3, 55296
  %s_hi = icmp ule i32 %cp3, 57343
  %is_sur = and i1 %s_lo, %s_hi
  %not_sur = xor i1 %is_sur, true
  %ok3 = and i1 %ge800, %not_sur
  br i1 %ok3, label %ret3, label %invalid
ret3:
  %n3 = add i32 %pos, 3
  %r30 = insertvalue %struct.LmlUtf8Step poison, i32 %cp3, 0
  %r31 = insertvalue %struct.LmlUtf8Step %r30, i32 %n3, 1
  ret %struct.LmlUtf8Step %r31

chk4:
  %m4 = and i32 %b0, 248
  %is4 = icmp eq i32 %m4, 240
  br i1 %is4, label %do4, label %invalid
do4:
  %le_f4 = icmp ule i32 %b0, 244
  %p3_i = add i32 %pos, 3
  %has4 = icmp ult i32 %p3_i, %len
  %ok4a = and i1 %le_f4, %has4
  br i1 %ok4a, label %do4b, label %invalid
do4b:
  %p2_4i = add i32 %pos, 2
  %p1_4 = sext i32 %p1_i to i64
  %p2_4 = sext i32 %p2_4i to i64
  %p3_4 = sext i32 %p3_i to i64
  %ptr41 = getelementptr i8, ptr %s, i64 %p1_4
  %ptr42 = getelementptr i8, ptr %s, i64 %p2_4
  %ptr43 = getelementptr i8, ptr %s, i64 %p3_4
  %b41r = load i8, ptr %ptr41, align 1
  %b42r = load i8, ptr %ptr42, align 1
  %b43r = load i8, ptr %ptr43, align 1
  %b41 = zext i8 %b41r to i32
  %b42 = zext i8 %b42r to i32
  %b43 = zext i8 %b43r to i32
  %c41 = and i32 %b41, 192
  %c42 = and i32 %b42, 192
  %c43 = and i32 %b43, 192
  %ok41 = icmp eq i32 %c41, 128
  %ok42 = icmp eq i32 %c42, 128
  %ok43 = icmp eq i32 %c43, 128
  %ok412 = and i1 %ok41, %ok42
  %ok4c = and i1 %ok412, %ok43
  br i1 %ok4c, label %do4c, label %invalid
do4c:
  %t40 = and i32 %b0, 7
  %t41 = shl i32 %t40, 18
  %t42 = and i32 %b41, 63
  %t43 = shl i32 %t42, 12
  %t44 = and i32 %b42, 63
  %t45 = shl i32 %t44, 6
  %t46 = and i32 %b43, 63
  %t47 = or i32 %t41, %t43
  %t48 = or i32 %t45, %t46
  %cp4 = or i32 %t47, %t48
  %ge10000 = icmp uge i32 %cp4, 65536
  %le10ffff = icmp ule i32 %cp4, 1114111
  %ok4 = and i1 %ge10000, %le10ffff
  br i1 %ok4, label %ret4, label %invalid
ret4:
  %n4 = add i32 %pos, 4
  %r40 = insertvalue %struct.LmlUtf8Step poison, i32 %cp4, 0
  %r41 = insertvalue %struct.LmlUtf8Step %r40, i32 %n4, 1
  ret %struct.LmlUtf8Step %r41

invalid:
  %ri0 = insertvalue %struct.LmlUtf8Step poison, i32 65533, 0
  %ri1 = insertvalue %struct.LmlUtf8Step %ri0, i32 %p1_i, 1
  ret %struct.LmlUtf8Step %ri1
}

; API: Validate the entire slice. Return 1 for valid UTF-8, 0 on failure. Optional bad_offset receives -1 or the start of the first invalid sequence. Null is valid at length zero.
define dso_local i32 @lml_utf8_validate(ptr captures(address_is_null) %s, i32 %len, ptr captures(address_is_null) %bad_offset) nounwind memory(argmem: readwrite) {
entry:
  %empty = icmp eq i32 %len, 0
  %negative = icmp slt i32 %len, 0
  %null = icmp eq ptr %s, null
  %invalid = or i1 %negative, %null
  br i1 %empty, label %valid, label %check
check:
  br i1 %invalid, label %finish, label %loop
loop:
  %pos = phi i32 [ 0, %check ], [ %next, %advance ]
  %step = call %struct.LmlUtf8Step @lml_utf8_next(ptr %s, i32 %len, i32 %pos)
  %cp = extractvalue %struct.LmlUtf8Step %step, 0
  %next = extractvalue %struct.LmlUtf8Step %step, 1
  ; Only an error consumes a single byte as U+FFFD. The scalar itself needs three.
  %replacement = icmp eq i32 %cp, 65533
  %one = add i32 %pos, 1
  %single = icmp eq i32 %next, %one
  %err = and i1 %replacement, %single
  br i1 %err, label %finish, label %advance
advance:
  %more = icmp ult i32 %next, %len
  br i1 %more, label %loop, label %valid
valid:
  br label %finish
finish:
  %off = phi i32 [ -1, %valid ], [ 0, %check ], [ %pos, %loop ]
  %report = icmp ne ptr %bad_offset, null
  br i1 %report, label %store, label %done
store:
  store i32 %off, ptr %bad_offset, align 4
  br label %done
done:
  %good = icmp eq i32 %off, -1
  %result = zext i1 %good to i32
  ret i32 %result
}
