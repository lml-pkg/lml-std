; lml/json -- Cross-platform streaming JSON parser & string escaper.
; Supports RFC 8259 strings including \uXXXX + UTF-16 surrogate pairs,
; booleans, integers, null, and bounded-depth generic value skipping.

%struct.LmlByteBuf = type { ptr, i32, i32 }
; Streaming JSON cursor: 0: data (ptr), 1: len (i32), 2: pos (i32)
%struct.LmlJsonCursor = type { ptr, i32, i32 }

declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_u8(ptr, i8)
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare i32 @lml_str_copy(ptr, i32, ptr)

@s_hex = private unnamed_addr constant [17 x i8] c"0123456789abcdef\00", align 1
@s_true = private unnamed_addr constant [5 x i8] c"true\00", align 1
@s_false = private unnamed_addr constant [6 x i8] c"false\00", align 1
@s_null = private unnamed_addr constant [5 x i8] c"null\00", align 1

; ============================================================================
; Serializer
; ============================================================================

define dso_local i32 @lml_json_append_escaped_string(ptr %buf, ptr %utf8, i32 %len) minsize optsize nounwind {
entry:
  %u = alloca [6 x i8], align 1
  %ok0 = call i32 @lml_buf_push_u8(ptr %buf, i8 34)
  %c0 = icmp eq i32 %ok0, 0
  br i1 %c0, label %fail, label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %next ]
  %done = icmp sge i32 %i, %len
  br i1 %done, label %close_q, label %read
read:
  %idx = sext i32 %i to i64
  %p = getelementptr i8, ptr %utf8, i64 %idx
  %b = load i8, ptr %p, align 1
  switch i8 %b, label %check_ctrl [
    i8 34, label %esc_q
    i8 92, label %esc_bs
    i8 8,  label %esc_b
    i8 12, label %esc_f
    i8 10, label %esc_n
    i8 13, label %esc_r
    i8 9,  label %esc_t
  ]
esc_q:  br label %emit_esc
esc_bs: br label %emit_esc
esc_b:  br label %emit_esc
esc_f:  br label %emit_esc
esc_n:  br label %emit_esc
esc_r:  br label %emit_esc
esc_t:  br label %emit_esc
emit_esc:
  %ch = phi i8 [ 34, %esc_q ], [ 92, %esc_bs ], [ 98, %esc_b ], [ 102, %esc_f ], [ 110, %esc_n ], [ 114, %esc_r ], [ 116, %esc_t ]
  %a1 = call i32 @lml_buf_push_u8(ptr %buf, i8 92)
  %a2 = call i32 @lml_buf_push_u8(ptr %buf, i8 %ch)
  %aok = and i32 %a1, %a2
  %af = icmp eq i32 %aok, 0
  br i1 %af, label %fail, label %next
check_ctrl:
  %is_ctrl = icmp ult i8 %b, 32
  br i1 %is_ctrl, label %emit_u00, label %emit_raw
emit_u00:
  store i8 92, ptr %u, align 1
  %u1 = getelementptr i8, ptr %u, i64 1
  store i8 117, ptr %u1, align 1
  %u2 = getelementptr i8, ptr %u, i64 2
  store i8 48, ptr %u2, align 1
  %u3 = getelementptr i8, ptr %u, i64 3
  store i8 48, ptr %u3, align 1
  %hi = lshr i8 %b, 4
  %lo = and i8 %b, 15
  %hi64 = zext i8 %hi to i64
  %lo64 = zext i8 %lo to i64
  %hp = getelementptr i8, ptr @s_hex, i64 %hi64
  %lp = getelementptr i8, ptr @s_hex, i64 %lo64
  %hc = load i8, ptr %hp, align 1
  %lc = load i8, ptr %lp, align 1
  %u4 = getelementptr i8, ptr %u, i64 4
  %u5 = getelementptr i8, ptr %u, i64 5
  store i8 %hc, ptr %u4, align 1
  store i8 %lc, ptr %u5, align 1
  %ok_u = call i32 @lml_buf_push_bytes(ptr %buf, ptr %u, i32 6)
  %uf = icmp eq i32 %ok_u, 0
  br i1 %uf, label %fail, label %next
emit_raw:
  %ok_r = call i32 @lml_buf_push_u8(ptr %buf, i8 %b)
  %rf = icmp eq i32 %ok_r, 0
  br i1 %rf, label %fail, label %next
next:
  %i1 = add i32 %i, 1
  br label %loop
close_q:
  %ok_e = call i32 @lml_buf_push_u8(ptr %buf, i8 34)
  ret i32 %ok_e
fail:
  ret i32 0
}

; ============================================================================
; Streaming Cursor Primitives
; ============================================================================

define dso_local void @lml_json_init(ptr %jc, ptr %data, i32 %len) minsize optsize nounwind {
  %p0 = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 0
  %p1 = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 1
  %p2 = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 2
  store ptr %data, ptr %p0, align 8
  store i32 %len, ptr %p1, align 4
  store i32 0, ptr %p2, align 4
  ret void
}

define dso_local i32 @lml_json_peek(ptr %jc) minsize optsize nounwind {
entry:
  %p_pos = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 2
  %p_len = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 1
  %pos = load i32, ptr %p_pos, align 4
  %len = load i32, ptr %p_len, align 4
  %eof = icmp sge i32 %pos, %len
  br i1 %eof, label %ret_eof, label %read
read:
  %p_data = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 0
  %data = load ptr, ptr %p_data, align 8
  %idx = sext i32 %pos to i64
  %bp = getelementptr i8, ptr %data, i64 %idx
  %b = load i8, ptr %bp, align 1
  %v = zext i8 %b to i32
  ret i32 %v
ret_eof:
  ret i32 -1
}

define dso_local void @lml_json_adv(ptr %jc) minsize optsize nounwind {
  %p_pos = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 2
  %pos = load i32, ptr %p_pos, align 4
  %next = add i32 %pos, 1
  store i32 %next, ptr %p_pos, align 4
  ret void
}

define dso_local void @lml_json_skip_ws(ptr %jc) minsize optsize nounwind {
entry:
  br label %loop
loop:
  %c = call i32 @lml_json_peek(ptr %jc)
  %w1 = icmp eq i32 %c, 32
  %w2 = icmp eq i32 %c, 9
  %w3 = icmp eq i32 %c, 10
  %w4 = icmp eq i32 %c, 13
  %wa = or i1 %w1, %w2
  %wb = or i1 %w3, %w4
  %ws = or i1 %wa, %wb
  br i1 %ws, label %step, label %done
step:
  call void @lml_json_adv(ptr %jc)
  br label %loop
done:
  ret void
}

define dso_local i32 @lml_json_expect_char(ptr %jc, i32 %ch) minsize optsize nounwind {
entry:
  call void @lml_json_skip_ws(ptr %jc)
  %c = call i32 @lml_json_peek(ptr %jc)
  %ok = icmp eq i32 %c, %ch
  br i1 %ok, label %hit, label %miss
hit:
  call void @lml_json_adv(ptr %jc)
  ret i32 1
miss:
  ret i32 0
}

define dso_local i32 @lml_json_match_lit(ptr %jc, ptr %lit) minsize optsize nounwind {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %lp = getelementptr i8, ptr %lit, i64 %i
  %lc = load i8, ptr %lp, align 1
  %end = icmp eq i8 %lc, 0
  br i1 %end, label %ok, label %chk
chk:
  %c = call i32 @lml_json_peek(ptr %jc)
  %lc32 = zext i8 %lc to i32
  %same = icmp eq i32 %c, %lc32
  br i1 %same, label %next, label %fail
next:
  call void @lml_json_adv(ptr %jc)
  %i1 = add nuw i64 %i, 1
  br label %loop
ok:
  ret i32 1
fail:
  ret i32 0
}

define internal i32 @hex_digit(i32 %c) minsize optsize nounwind {
entry:
  %d0 = icmp sge i32 %c, 48
  %d9 = icmp sle i32 %c, 57
  %is_d = and i1 %d0, %d9
  br i1 %is_d, label %ret_d, label %chk_lo
ret_d:
  %rd = sub i32 %c, 48
  ret i32 %rd
chk_lo:
  %la = icmp sge i32 %c, 97
  %lf = icmp sle i32 %c, 102
  %is_l = and i1 %la, %lf
  br i1 %is_l, label %ret_l, label %chk_hi
ret_l:
  %rl = sub i32 %c, 87
  ret i32 %rl
chk_hi:
  %ua = icmp sge i32 %c, 65
  %uf = icmp sle i32 %c, 70
  %is_u = and i1 %ua, %uf
  br i1 %is_u, label %ret_u, label %bad
ret_u:
  %ru = sub i32 %c, 55
  ret i32 %ru
bad:
  ret i32 -1
}

define internal i32 @parse_hex4(ptr %jc, ptr %out) minsize optsize nounwind {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %ok_d ]
  %acc = phi i32 [ 0, %entry ], [ %acc1, %ok_d ]
  %done = icmp eq i32 %i, 4
  br i1 %done, label %finish, label %step
step:
  %c = call i32 @lml_json_peek(ptr %jc)
  %d = call i32 @hex_digit(i32 %c)
  %bad = icmp slt i32 %d, 0
  br i1 %bad, label %fail, label %ok_d
ok_d:
  call void @lml_json_adv(ptr %jc)
  %sh = shl i32 %acc, 4
  %acc1 = or i32 %sh, %d
  %i1 = add i32 %i, 1
  br label %loop
finish:
  store i32 %acc, ptr %out, align 4
  ret i32 1
fail:
  ret i32 0
}

define internal i32 @push_utf8_cp(ptr %buf, i32 %cp) minsize optsize nounwind {
entry:
  %b1 = icmp ule i32 %cp, 127
  br i1 %b1, label %one, label %chk2
one:
  %c1 = trunc i32 %cp to i8
  %r1 = call i32 @lml_buf_push_u8(ptr %buf, i8 %c1)
  ret i32 %r1
chk2:
  %b2 = icmp ule i32 %cp, 2047
  br i1 %b2, label %two, label %chk3
two:
  %t0 = lshr i32 %cp, 6
  %t0o = or i32 %t0, 192
  %t1 = and i32 %cp, 63
  %t1o = or i32 %t1, 128
  %a0 = trunc i32 %t0o to i8
  %a1 = trunc i32 %t1o to i8
  %r2a = call i32 @lml_buf_push_u8(ptr %buf, i8 %a0)
  %r2b = call i32 @lml_buf_push_u8(ptr %buf, i8 %a1)
  %r2 = and i32 %r2a, %r2b
  ret i32 %r2
chk3:
  %b3 = icmp ule i32 %cp, 65535
  br i1 %b3, label %three, label %four
three:
  %s0 = lshr i32 %cp, 12
  %s0o = or i32 %s0, 224
  %s1 = lshr i32 %cp, 6
  %s1m = and i32 %s1, 63
  %s1o = or i32 %s1m, 128
  %s2 = and i32 %cp, 63
  %s2o = or i32 %s2, 128
  %x0 = trunc i32 %s0o to i8
  %x1 = trunc i32 %s1o to i8
  %x2 = trunc i32 %s2o to i8
  %r3a = call i32 @lml_buf_push_u8(ptr %buf, i8 %x0)
  %r3b = call i32 @lml_buf_push_u8(ptr %buf, i8 %x1)
  %r3c = call i32 @lml_buf_push_u8(ptr %buf, i8 %x2)
  %r3ab = and i32 %r3a, %r3b
  %r3 = and i32 %r3ab, %r3c
  ret i32 %r3
four:
  %q0 = lshr i32 %cp, 18
  %q0m = and i32 %q0, 7
  %q0o = or i32 %q0m, 240
  %q1 = lshr i32 %cp, 12
  %q1m = and i32 %q1, 63
  %q1o = or i32 %q1m, 128
  %q2 = lshr i32 %cp, 6
  %q2m = and i32 %q2, 63
  %q2o = or i32 %q2m, 128
  %q3 = and i32 %cp, 63
  %q3o = or i32 %q3, 128
  %y0 = trunc i32 %q0o to i8
  %y1 = trunc i32 %q1o to i8
  %y2 = trunc i32 %q2o to i8
  %y3 = trunc i32 %q3o to i8
  %r4a = call i32 @lml_buf_push_u8(ptr %buf, i8 %y0)
  %r4b = call i32 @lml_buf_push_u8(ptr %buf, i8 %y1)
  %r4c = call i32 @lml_buf_push_u8(ptr %buf, i8 %y2)
  %r4d = call i32 @lml_buf_push_u8(ptr %buf, i8 %y3)
  %r4ab = and i32 %r4a, %r4b
  %r4cd = and i32 %r4c, %r4d
  %r4 = and i32 %r4ab, %r4cd
  ret i32 %r4
}

define dso_local i32 @lml_json_parse_string(ptr %jc, ptr %out_buf) minsize optsize nounwind {
entry:
  %u1 = alloca i32, align 4
  %u2 = alloca i32, align 4
  call void @lml_json_skip_ws(ptr %jc)
  %q = call i32 @lml_json_peek(ptr %jc)
  %is_q = icmp eq i32 %q, 34
  br i1 %is_q, label %start, label %fail
start:
  call void @lml_json_adv(ptr %jc)
  br label %loop
loop:
  %c = call i32 @lml_json_peek(ptr %jc)
  %eof = icmp slt i32 %c, 0
  br i1 %eof, label %fail, label %chk_end
chk_end:
  %is_end = icmp eq i32 %c, 34
  br i1 %is_end, label %finish, label %chk_bs
chk_bs:
  call void @lml_json_adv(ptr %jc)
  %is_bs = icmp eq i32 %c, 92
  br i1 %is_bs, label %escape, label %emit_ch
escape:
  %e = call i32 @lml_json_peek(ptr %jc)
  %e_eof = icmp slt i32 %e, 0
  br i1 %e_eof, label %fail, label %esc_disp
esc_disp:
  call void @lml_json_adv(ptr %jc)
  switch i32 %e, label %fail [
    i32 34,  label %e_q
    i32 92,  label %e_bs
    i32 47,  label %e_sl
    i32 98,  label %e_b
    i32 102, label %e_f
    i32 110, label %e_n
    i32 114, label %e_r
    i32 116, label %e_t
    i32 117, label %e_u
  ]
e_q:  br label %e_simple
e_bs: br label %e_simple
e_sl: br label %e_simple
e_b:  br label %e_simple
e_f:  br label %e_simple
e_n:  br label %e_simple
e_r:  br label %e_simple
e_t:  br label %e_simple
e_simple:
  %eb = phi i8 [ 34, %e_q ], [ 92, %e_bs ], [ 47, %e_sl ], [ 8, %e_b ], [ 12, %e_f ], [ 10, %e_n ], [ 13, %e_r ], [ 9, %e_t ]
  %has_b0 = icmp ne ptr %out_buf, null
  br i1 %has_b0, label %push_eb, label %loop
push_eb:
  %ok_eb = call i32 @lml_buf_push_u8(ptr %out_buf, i8 %eb)
  %eb_f = icmp eq i32 %ok_eb, 0
  br i1 %eb_f, label %fail, label %loop
e_u:
  %ok_h1 = call i32 @parse_hex4(ptr %jc, ptr %u1)
  %h1f = icmp eq i32 %ok_h1, 0
  br i1 %h1f, label %fail, label %chk_surr
chk_surr:
  %cp1 = load i32, ptr %u1, align 4
  %hi_ge = icmp uge i32 %cp1, 55296
  %hi_le = icmp ule i32 %cp1, 56319
  %is_hi = and i1 %hi_ge, %hi_le
  br i1 %is_hi, label %try_lo, label %chk_lone_lo
chk_lone_lo:
  %llo1 = icmp uge i32 %cp1, 56320
  %llo2 = icmp ule i32 %cp1, 57343
  %is_llo = and i1 %llo1, %llo2
  %cp_single = select i1 %is_llo, i32 65533, i32 %cp1
  br label %emit_cp
try_lo:
  %p_pos = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 2
  %saved_pos = load i32, ptr %p_pos, align 4
  %n1 = call i32 @lml_json_peek(ptr %jc)
  %is_bs2 = icmp eq i32 %n1, 92
  br i1 %is_bs2, label %try_lo_u, label %emit_cp
try_lo_u:
  call void @lml_json_adv(ptr %jc)
  %n2 = call i32 @lml_json_peek(ptr %jc)
  %is_u2 = icmp eq i32 %n2, 117
  br i1 %is_u2, label %try_lo_hex, label %restore_pos
try_lo_hex:
  call void @lml_json_adv(ptr %jc)
  %ok_h2 = call i32 @parse_hex4(ptr %jc, ptr %u2)
  %h2_ok = icmp ne i32 %ok_h2, 0
  br i1 %h2_ok, label %chk_lo_range, label %restore_pos
chk_lo_range:
  %cp2 = load i32, ptr %u2, align 4
  %lo_ge = icmp uge i32 %cp2, 56320
  %lo_le = icmp ule i32 %cp2, 57343
  %is_lo = and i1 %lo_ge, %lo_le
  br i1 %is_lo, label %combine_surr, label %restore_pos
combine_surr:
  %hi_sub = sub i32 %cp1, 55296
  %hi_sh = shl i32 %hi_sub, 10
  %lo_sub = sub i32 %cp2, 56320
  %comb0 = add i32 %hi_sh, %lo_sub
  %comb = add i32 %comb0, 65536
  br label %emit_cp
restore_pos:
  store i32 %saved_pos, ptr %p_pos, align 4
  br label %emit_cp
emit_cp:
  %cp_fin = phi i32 [ %cp_single, %chk_lone_lo ], [ 65533, %try_lo ], [ 65533, %restore_pos ], [ %comb, %combine_surr ]
  %has_bu = icmp ne ptr %out_buf, null
  br i1 %has_bu, label %push_cp, label %loop
push_cp:
  %ok_cp = call i32 @push_utf8_cp(ptr %out_buf, i32 %cp_fin)
  %cpf = icmp eq i32 %ok_cp, 0
  br i1 %cpf, label %fail, label %loop
emit_ch:
  %has_b = icmp ne ptr %out_buf, null
  br i1 %has_b, label %push_raw, label %loop
push_raw:
  %cb = trunc i32 %c to i8
  %ok_raw = call i32 @lml_buf_push_u8(ptr %out_buf, i8 %cb)
  %rf = icmp eq i32 %ok_raw, 0
  br i1 %rf, label %fail, label %loop
finish:
  call void @lml_json_adv(ptr %jc)
  ret i32 1
fail:
  ret i32 0
}

define dso_local i32 @lml_json_parse_string_cstr(ptr %jc, ptr %dst, i32 %cap) minsize optsize nounwind {
entry:
  %b = alloca %struct.LmlByteBuf, align 8
  call void @lml_buf_init(ptr %b)
  %ok = call i32 @lml_json_parse_string(ptr %jc, ptr %b)
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %copy, label %fail
copy:
  %p_data = getelementptr %struct.LmlByteBuf, ptr %b, i32 0, i32 0
  %data = load ptr, ptr %p_data, align 8
  %n = call i32 @lml_str_copy(ptr %dst, i32 %cap, ptr %data)
  call void @lml_buf_free(ptr %b)
  ret i32 1
fail:
  call void @lml_buf_free(ptr %b)
  ret i32 0
}

define dso_local i32 @lml_json_parse_bool(ptr %jc, ptr %out) minsize optsize nounwind {
entry:
  call void @lml_json_skip_ws(ptr %jc)
  %c = call i32 @lml_json_peek(ptr %jc)
  %is_t = icmp eq i32 %c, 116
  br i1 %is_t, label %try_t, label %chk_f
try_t:
  %ok_t = call i32 @lml_json_match_lit(ptr %jc, ptr @s_true)
  %tok = icmp ne i32 %ok_t, 0
  br i1 %tok, label %ret_t, label %fail
ret_t:
  store i32 1, ptr %out, align 4
  ret i32 1
chk_f:
  %is_f = icmp eq i32 %c, 102
  br i1 %is_f, label %try_f, label %fail
try_f:
  %ok_f = call i32 @lml_json_match_lit(ptr %jc, ptr @s_false)
  %fok = icmp ne i32 %ok_f, 0
  br i1 %fok, label %ret_f, label %fail
ret_f:
  store i32 0, ptr %out, align 4
  ret i32 1
fail:
  ret i32 0
}

define dso_local i32 @lml_json_parse_i64(ptr %jc, ptr %out) minsize optsize nounwind {
entry:
  call void @lml_json_skip_ws(ptr %jc)
  %c0 = call i32 @lml_json_peek(ptr %jc)
  %is_neg = icmp eq i32 %c0, 45
  br i1 %is_neg, label %adv_neg, label %digits
adv_neg:
  call void @lml_json_adv(ptr %jc)
  br label %digits
digits:
  %neg = phi i1 [ false, %entry ], [ true, %adv_neg ]
  %c1 = call i32 @lml_json_peek(ptr %jc)
  %g0 = icmp sge i32 %c1, 48
  %l9 = icmp sle i32 %c1, 57
  %has_d = and i1 %g0, %l9
  br i1 %has_d, label %loop, label %fail
loop:
  %acc = phi i64 [ 0, %digits ], [ %acc2, %step ]
  %c = call i32 @lml_json_peek(ptr %jc)
  %dg0 = icmp sge i32 %c, 48
  %dl9 = icmp sle i32 %c, 57
  %is_d = and i1 %dg0, %dl9
  br i1 %is_d, label %step, label %finish
step:
  call void @lml_json_adv(ptr %jc)
  %d = sub i32 %c, 48
  %d64 = sext i32 %d to i64
  %acc1 = mul i64 %acc, 10
  %acc2 = add i64 %acc1, %d64
  br label %loop
finish:
  %negv = sub i64 0, %acc
  %fin = select i1 %neg, i64 %negv, i64 %acc
  store i64 %fin, ptr %out, align 8
  ret i32 1
fail:
  ret i32 0
}

define dso_local i32 @lml_json_skip_value(ptr %jc, i32 %depth) minsize optsize nounwind {
entry:
  %too_deep = icmp sgt i32 %depth, 32
  br i1 %too_deep, label %fail, label %skip
skip:
  call void @lml_json_skip_ws(ptr %jc)
  %c = call i32 @lml_json_peek(ptr %jc)
  switch i32 %c, label %skip_num [
    i32 -1,  label %fail
    i32 34,  label %skip_str
    i32 123, label %skip_obj
    i32 91,  label %skip_arr
    i32 116, label %skip_t
    i32 102, label %skip_f
    i32 110, label %skip_n
  ]
skip_str:
  %rs = call i32 @lml_json_parse_string(ptr %jc, ptr null)
  ret i32 %rs
skip_t:
  %rt = call i32 @lml_json_match_lit(ptr %jc, ptr @s_true)
  ret i32 %rt
skip_f:
  %rf = call i32 @lml_json_match_lit(ptr %jc, ptr @s_false)
  ret i32 %rf
skip_n:
  %rn = call i32 @lml_json_match_lit(ptr %jc, ptr @s_null)
  ret i32 %rn
skip_obj:
  call void @lml_json_adv(ptr %jc)
  call void @lml_json_skip_ws(ptr %jc)
  %o0 = call i32 @lml_json_peek(ptr %jc)
  %o_empty = icmp eq i32 %o0, 125
  br i1 %o_empty, label %obj_end, label %obj_loop
obj_loop:
  %ok_k = call i32 @lml_json_parse_string(ptr %jc, ptr null)
  %kf = icmp eq i32 %ok_k, 0
  br i1 %kf, label %fail, label %obj_colon
obj_colon:
  %col = call i32 @lml_json_expect_char(ptr %jc, i32 58)
  %cf = icmp eq i32 %col, 0
  br i1 %cf, label %fail, label %obj_val
obj_val:
  %d1 = add i32 %depth, 1
  %ok_v = call i32 @lml_json_skip_value(ptr %jc, i32 %d1)
  %vf = icmp eq i32 %ok_v, 0
  br i1 %vf, label %fail, label %obj_next
obj_next:
  call void @lml_json_skip_ws(ptr %jc)
  %sep = call i32 @lml_json_peek(ptr %jc)
  %is_c = icmp eq i32 %sep, 44
  br i1 %is_c, label %obj_comma, label %obj_close
obj_comma:
  call void @lml_json_adv(ptr %jc)
  br label %obj_loop
obj_close:
  %is_rb = icmp eq i32 %sep, 125
  br i1 %is_rb, label %obj_end, label %fail
obj_end:
  call void @lml_json_adv(ptr %jc)
  ret i32 1
skip_arr:
  call void @lml_json_adv(ptr %jc)
  call void @lml_json_skip_ws(ptr %jc)
  %a0 = call i32 @lml_json_peek(ptr %jc)
  %a_empty = icmp eq i32 %a0, 93
  br i1 %a_empty, label %arr_end, label %arr_loop
arr_loop:
  %d2 = add i32 %depth, 1
  %ok_e = call i32 @lml_json_skip_value(ptr %jc, i32 %d2)
  %ef = icmp eq i32 %ok_e, 0
  br i1 %ef, label %fail, label %arr_next
arr_next:
  call void @lml_json_skip_ws(ptr %jc)
  %asep = call i32 @lml_json_peek(ptr %jc)
  %ais_c = icmp eq i32 %asep, 44
  br i1 %ais_c, label %arr_comma, label %arr_close
arr_comma:
  call void @lml_json_adv(ptr %jc)
  br label %arr_loop
arr_close:
  %ais_rb = icmp eq i32 %asep, 93
  br i1 %ais_rb, label %arr_end, label %fail
arr_end:
  call void @lml_json_adv(ptr %jc)
  ret i32 1
skip_num:
  %is_minus = icmp eq i32 %c, 45
  %ge0 = icmp sge i32 %c, 48
  %le9 = icmp sle i32 %c, 57
  %is_dig = and i1 %ge0, %le9
  %valid_start = or i1 %is_minus, %is_dig
  br i1 %valid_start, label %num_loop, label %fail
num_loop:
  call void @lml_json_adv(ptr %jc)
  %nc = call i32 @lml_json_peek(ptr %jc)
  %nge = icmp sge i32 %nc, 48
  %nle = icmp sle i32 %nc, 57
  %n1 = and i1 %nge, %nle
  %n2 = icmp eq i32 %nc, 46
  %n3 = icmp eq i32 %nc, 101
  %n4 = icmp eq i32 %nc, 69
  %n5 = icmp eq i32 %nc, 43
  %n6 = icmp eq i32 %nc, 45
  %na = or i1 %n1, %n2
  %nb = or i1 %n3, %n4
  %nc2 = or i1 %n5, %n6
  %nab = or i1 %na, %nb
  %more = or i1 %nab, %nc2
  br i1 %more, label %num_loop, label %num_done
num_done:
  ret i32 1
fail:
  ret i32 0
}
