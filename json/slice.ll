; lml/json -- complete document validation and borrowed value slices.

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlJsonCursor = type { ptr, i32, i32 }

declare void @lml_buf_init(ptr captures(none)) nounwind memory(argmem: write)
declare void @lml_buf_clear(ptr captures(none)) nounwind
declare void @lml_buf_free(ptr captures(none)) nounwind
declare i32 @lml_parse_f64_slice(ptr, i64, ptr captures(address_is_null), ptr captures(address_is_null)) nounwind memory(argmem: readwrite)
declare void @lml_json_init(ptr captures(none), ptr, i32) nounwind memory(argmem: write)
declare i32 @lml_json_peek_byte(ptr captures(none)) nounwind memory(read)
declare void @lml_json_advance_byte(ptr captures(none)) nounwind memory(argmem: readwrite)
declare void @lml_json_skip_ws(ptr captures(none)) nounwind
declare i32 @lml_json_consume_if_byte(ptr captures(none), i32) nounwind
declare i32 @lml_json_parse_string_append_to_buf(ptr captures(none), ptr captures(address_is_null)) nounwind
declare i32 @lml_json_parse_bool(ptr captures(none), ptr captures(address_is_null)) nounwind
declare i32 @lml_json_parse_i64(ptr captures(none), ptr captures(address_is_null)) nounwind
declare i32 @lml_json_skip_value(ptr captures(none), i32) nounwind
declare i1 @lml_buf_eq_cstr(ptr captures(none) %buf, ptr captures(none) %lit) nounwind memory(read)
declare i32 @lml_parse_u64_digits(ptr captures(address_is_null) %s, i32 %len, i32 %allow_plus, ptr captures(none) %out_val) nounwind memory(argmem: readwrite)

@s_slice_empty = private unnamed_addr constant [1 x i8] c"\00", align 1

define internal i1 @slice_is_ws(i8 %c) nounwind memory(none) {
entry:
  %s = icmp eq i8 %c, 32
  %t = icmp eq i8 %c, 9
  %n = icmp eq i8 %c, 10
  %r = icmp eq i8 %c, 13
  %a = or i1 %s, %t
  %b = or i1 %n, %r
  %res = or i1 %a, %b
  ret i1 %res
}

define internal void @slice_trim_ws(ptr %s, i32 %len, ptr captures(none) %out_ptr, ptr captures(none) %out_len) nounwind memory(argmem: readwrite) {
entry:
  %sn = icmp eq ptr %s, null
  %le0 = icmp sle i32 %len, 0
  %bad = or i1 %sn, %le0
  br i1 %bad, label %ret_empty, label %lead
ret_empty:
  store ptr @s_slice_empty, ptr %out_ptr, align 8
  store i32 0, ptr %out_len, align 4
  ret void
lead:
  %i = phi i32 [ 0, %entry ], [ %i1, %lead_step ]
  %at_end = icmp sge i32 %i, %len
  br i1 %at_end, label %ret_empty, label %lead_chk
lead_chk:
  %i64 = zext i32 %i to i64
  %p = getelementptr i8, ptr %s, i64 %i64
  %c = load i8, ptr %p, align 1
  %ws = call i1 @slice_is_ws(i8 %c)
  br i1 %ws, label %lead_step, label %trail_init
lead_step:
  %i1 = add i32 %i, 1
  br label %lead
trail_init:
  br label %trail
trail:
  %e = phi i32 [ %len, %trail_init ], [ %em1, %trail_step ]
  %done_t = icmp sle i32 %e, %i
  br i1 %done_t, label %finish, label %trail_chk
trail_chk:
  %em1 = sub i32 %e, 1
  %e64 = zext i32 %em1 to i64
  %pe = getelementptr i8, ptr %s, i64 %e64
  %ce = load i8, ptr %pe, align 1
  %wse = call i1 @slice_is_ws(i8 %ce)
  br i1 %wse, label %trail_step, label %finish
trail_step:
  br label %trail
finish:
  %i64f = zext i32 %i to i64
  %pf = getelementptr i8, ptr %s, i64 %i64f
  %lf = sub i32 %e, %i
  store ptr %pf, ptr %out_ptr, align 8
  store i32 %lf, ptr %out_len, align 4
  ret void
}

; API: Consume one entire JSON value plus optional whitespace. Return 1 for object, 2 for other values, 0 for invalid syntax; raw UTF-8 is not checked.
define dso_local i32 @lml_json_validate(ptr %s, i32 %len) nounwind {
entry:
  %jc = alloca %struct.LmlJsonCursor, align 8
  %sn = icmp eq ptr %s, null
  %le0 = icmp sle i32 %len, 0
  %bad = or i1 %sn, %le0
  br i1 %bad, label %ret0, label %run
run:
  call void @lml_json_init(ptr %jc, ptr %s, i32 %len)
  call void @lml_json_skip_ws(ptr %jc)
  %first = call i32 @lml_json_peek_byte(ptr %jc)
  %is_obj = icmp eq i32 %first, 123
  %ok = call i32 @lml_json_skip_value(ptr %jc, i32 0)
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %chk_end, label %ret0
chk_end:
  call void @lml_json_skip_ws(ptr %jc)
  %pp = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 2
  %pos = load i32, ptr %pp, align 4
  %at_end = icmp eq i32 %pos, %len
  br i1 %at_end, label %ret_ok, label %ret0
ret_ok:
  %res = select i1 %is_obj, i32 1, i32 2
  ret i32 %res
ret0:
  ret i32 0
}

; API: Return 1 and a borrowed value slice for a C string key (last duplicate wins); invalid input or miss returns 0 and null/0.
define dso_local i32 @lml_json_obj_get_raw(ptr %obj, i32 %obj_len, ptr captures(address_is_null) %key, ptr captures(none) %out_ptr, ptr captures(none) %out_len) nounwind {
entry:
  %jc = alloca %struct.LmlJsonCursor, align 8
  %kbuf = alloca %struct.LmlByteBuf, align 8
  store ptr null, ptr %out_ptr, align 8
  store i32 0, ptr %out_len, align 4
  %on = icmp eq ptr %obj, null
  %le0 = icmp sle i32 %obj_len, 0
  %kn = icmp eq ptr %key, null
  %b0 = or i1 %on, %le0
  %bad = or i1 %b0, %kn
  br i1 %bad, label %ret0, label %validate
validate:
  %kind = call i32 @lml_json_validate(ptr %obj, i32 %obj_len)
  %invalid = icmp eq i32 %kind, 0
  br i1 %invalid, label %ret0, label %start
start:
  call void @lml_json_init(ptr %jc, ptr %obj, i32 %obj_len)
  %open = call i32 @lml_json_consume_if_byte(ptr %jc, i32 123)
  %is_open = icmp ne i32 %open, 0
  br i1 %is_open, label %chk_empty, label %ret0
chk_empty:
  call void @lml_json_skip_ws(ptr %jc)
  %pk0 = call i32 @lml_json_peek_byte(ptr %jc)
  %is_close0 = icmp eq i32 %pk0, 125
  br i1 %is_close0, label %ret0, label %init_kbuf
init_kbuf:
  call void @lml_buf_init(ptr %kbuf)
  %p_pos = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 2
  br label %loop
loop:
  %found = phi i32 [ 0, %init_kbuf ], [ %found_n, %comma ]
  call void @lml_buf_clear(ptr %kbuf)
  %kok = call i32 @lml_json_parse_string_append_to_buf(ptr %jc, ptr %kbuf)
  %kb = icmp ne i32 %kok, 0
  br i1 %kb, label %colon, label %done
colon:
  %col = call i32 @lml_json_consume_if_byte(ptr %jc, i32 58)
  %cb = icmp ne i32 %col, 0
  br i1 %cb, label %val, label %done
val:
  call void @lml_json_skip_ws(ptr %jc)
  %vstart = load i32, ptr %p_pos, align 4
  %vok = call i32 @lml_json_skip_value(ptr %jc, i32 0)
  %vb = icmp ne i32 %vok, 0
  br i1 %vb, label %chk_key, label %done
chk_key:
  %vend = load i32, ptr %p_pos, align 4
  %hit = call i1 @lml_buf_eq_cstr(ptr %kbuf, ptr %key)
  br i1 %hit, label %save_hit, label %after_hit
save_hit:
  %vs64 = zext i32 %vstart to i64
  %vp = getelementptr i8, ptr %obj, i64 %vs64
  %vl = sub i32 %vend, %vstart
  store ptr %vp, ptr %out_ptr, align 8
  store i32 %vl, ptr %out_len, align 4
  br label %after_hit
after_hit:
  %found_n = phi i32 [ %found, %chk_key ], [ 1, %save_hit ]
  call void @lml_json_skip_ws(ptr %jc)
  %sep = call i32 @lml_json_peek_byte(ptr %jc)
  %is_comma = icmp eq i32 %sep, 44
  br i1 %is_comma, label %comma, label %done_found
comma:
  call void @lml_json_advance_byte(ptr %jc)
  br label %loop
done_found:
  call void @lml_buf_free(ptr %kbuf)
  ret i32 %found_n
done:
  call void @lml_buf_free(ptr %kbuf)
  store ptr null, ptr %out_ptr, align 8
  store i32 0, ptr %out_len, align 4
  ret i32 0
ret0:
  ret i32 0
}

; API: Return 1 and a borrowed element at a zero-based index. On invalid input or miss write null/0 and return 0.
define dso_local i32 @lml_json_arr_get_raw(ptr %arr, i32 %arr_len, i32 %target_idx, ptr captures(none) %out_ptr, ptr captures(none) %out_len) nounwind {
entry:
  %jc = alloca %struct.LmlJsonCursor, align 8
  store ptr null, ptr %out_ptr, align 8
  store i32 0, ptr %out_len, align 4
  %an = icmp eq ptr %arr, null
  %le0 = icmp sle i32 %arr_len, 0
  %neg = icmp slt i32 %target_idx, 0
  %b0 = or i1 %an, %le0
  %bad = or i1 %b0, %neg
  br i1 %bad, label %ret0, label %validate
validate:
  %kind = call i32 @lml_json_validate(ptr %arr, i32 %arr_len)
  %invalid = icmp eq i32 %kind, 0
  br i1 %invalid, label %ret0, label %start
start:
  call void @lml_json_init(ptr %jc, ptr %arr, i32 %arr_len)
  %open = call i32 @lml_json_consume_if_byte(ptr %jc, i32 91)
  %is_open = icmp ne i32 %open, 0
  br i1 %is_open, label %chk_empty, label %ret0
chk_empty:
  call void @lml_json_skip_ws(ptr %jc)
  %pk0 = call i32 @lml_json_peek_byte(ptr %jc)
  %is_rb0 = icmp eq i32 %pk0, 93
  br i1 %is_rb0, label %ret0, label %loop_init
loop_init:
  %p_pos = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 2
  br label %loop
loop:
  %idx = phi i32 [ 0, %loop_init ], [ %idx1, %comma ]
  call void @lml_json_skip_ws(ptr %jc)
  %vstart = load i32, ptr %p_pos, align 4
  %vok = call i32 @lml_json_skip_value(ptr %jc, i32 0)
  %vb = icmp ne i32 %vok, 0
  br i1 %vb, label %chk_idx, label %ret0
chk_idx:
  %vend = load i32, ptr %p_pos, align 4
  %is_hit = icmp eq i32 %idx, %target_idx
  br i1 %is_hit, label %found, label %next
found:
  %vs64 = zext i32 %vstart to i64
  %vp = getelementptr i8, ptr %arr, i64 %vs64
  %vl = sub i32 %vend, %vstart
  store ptr %vp, ptr %out_ptr, align 8
  store i32 %vl, ptr %out_len, align 4
  ret i32 1
next:
  call void @lml_json_skip_ws(ptr %jc)
  %sep = call i32 @lml_json_peek_byte(ptr %jc)
  %is_comma = icmp eq i32 %sep, 44
  br i1 %is_comma, label %comma, label %ret0
comma:
  call void @lml_json_advance_byte(ptr %jc)
  %idx1 = add i32 %idx, 1
  br label %loop
ret0:
  ret i32 0
}

; API: Return 1 for a complete object, zero for other values or malformed input.
define dso_local i32 @lml_json_slice_is_object(ptr %s, i32 %len) nounwind {
entry:
  %jc = alloca %struct.LmlJsonCursor, align 8
  %sn = icmp eq ptr %s, null
  %le0 = icmp sle i32 %len, 0
  %bad = or i1 %sn, %le0
  br i1 %bad, label %ret0, label %validate
validate:
  %kind = call i32 @lml_json_validate(ptr %s, i32 %len)
  %invalid = icmp eq i32 %kind, 0
  br i1 %invalid, label %ret0, label %chk
chk:
  call void @lml_json_init(ptr %jc, ptr %s, i32 %len)
  call void @lml_json_skip_ws(ptr %jc)
  %c = call i32 @lml_json_peek_byte(ptr %jc)
  %ok = icmp eq i32 %c, 123
  %r = zext i1 %ok to i32
  ret i32 %r
ret0:
  ret i32 0
}

; API: Clear the output and decode one complete JSON string to a byte buffer. Return 1 on success.
define dso_local i32 @lml_json_slice_unquote(ptr %s, i32 %len, ptr captures(none) %out_buf) nounwind {
entry:
  %jc = alloca %struct.LmlJsonCursor, align 8
  call void @lml_buf_clear(ptr %out_buf)
  %sn = icmp eq ptr %s, null
  %le0 = icmp sle i32 %len, 0
  %bad = or i1 %sn, %le0
  br i1 %bad, label %ret0, label %validate
validate:
  %kind = call i32 @lml_json_validate(ptr %s, i32 %len)
  %invalid = icmp eq i32 %kind, 0
  br i1 %invalid, label %ret0, label %go
go:
  call void @lml_json_init(ptr %jc, ptr %s, i32 %len)
  %ok = call i32 @lml_json_parse_string_append_to_buf(ptr %jc, ptr %out_buf)
  ret i32 %ok
ret0:
  ret i32 0
}

; API: Parse an entire boolean slice into i32. On failure return 0 and write zero.
define dso_local i32 @lml_json_slice_parse_bool(ptr %s, i32 %len, ptr captures(none) %out_b) nounwind {
entry:
  %jc = alloca %struct.LmlJsonCursor, align 8
  store i32 0, ptr %out_b, align 4
  %sn = icmp eq ptr %s, null
  %le0 = icmp sle i32 %len, 0
  %bad = or i1 %sn, %le0
  br i1 %bad, label %ret0, label %validate
validate:
  %kind = call i32 @lml_json_validate(ptr %s, i32 %len)
  %invalid = icmp eq i32 %kind, 0
  br i1 %invalid, label %ret0, label %go
go:
  call void @lml_json_init(ptr %jc, ptr %s, i32 %len)
  %ok = call i32 @lml_json_parse_bool(ptr %jc, ptr %out_b)
  ret i32 %ok
ret0:
  ret i32 0
}

; API: Parse an entire integer slice into i64. On failure return 0 and write zero.
define dso_local i32 @lml_json_slice_parse_i64(ptr %s, i32 %len, ptr captures(none) %out_v) nounwind {
entry:
  %jc = alloca %struct.LmlJsonCursor, align 8
  store i64 0, ptr %out_v, align 8
  %sn = icmp eq ptr %s, null
  %le0 = icmp sle i32 %len, 0
  %bad = or i1 %sn, %le0
  br i1 %bad, label %ret0, label %validate
validate:
  %kind = call i32 @lml_json_validate(ptr %s, i32 %len)
  %invalid = icmp eq i32 %kind, 0
  br i1 %invalid, label %ret0, label %go
go:
  call void @lml_json_init(ptr %jc, ptr %s, i32 %len)
  %ok = call i32 @lml_json_parse_i64(ptr %jc, ptr %out_v)
  ret i32 %ok
ret0:
  ret i32 0
}

; API: Parse an entire finite JSON number. Return 1 on success; otherwise zero the output and return 0.
define dso_local i32 @lml_json_slice_parse_f64(ptr %s, i32 %len, ptr captures(none) %out_v) nounwind {
entry:
  %tp = alloca ptr, align 8
  %tl = alloca i32, align 4
  %endp = alloca ptr, align 8
  %val = alloca double, align 8
  store double 0.0, ptr %out_v, align 8
  call void @slice_trim_ws(ptr %s, i32 %len, ptr %tp, ptr %tl)
  %p = load ptr, ptr %tp, align 8
  %l = load i32, ptr %tl, align 4
  %le0 = icmp sle i32 %l, 0
  br i1 %le0, label %ret0, label %validate
validate:
  %kind = call i32 @lml_json_validate(ptr %s, i32 %len)
  %invalid = icmp eq i32 %kind, 0
  br i1 %invalid, label %ret0, label %chk_lead
chk_lead:
  %c0 = load i8, ptr %p, align 1
  %is_m = icmp eq i8 %c0, 45
  %d0 = sub i8 %c0, 48
  %is_d = icmp ule i8 %d0, 9
  %ok_lead = or i1 %is_m, %is_d
  br i1 %ok_lead, label %do_parse, label %ret0
do_parse:
  %l64 = zext i32 %l to i64
  %ok = call i32 @lml_parse_f64_slice(ptr %p, i64 %l64, ptr %endp, ptr %val)
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %chk_end, label %ret0
chk_end:
  %ep = load ptr, ptr %endp, align 8
  %expect = getelementptr i8, ptr %p, i64 %l64
  %full = icmp eq ptr %ep, %expect
  br i1 %full, label %chk_fin, label %ret0
chk_fin:
  %v = load double, ptr %val, align 8
  %bits = bitcast double %v to i64
  %exp = and i64 %bits, 9218868437227405312
  %fin = icmp ne i64 %exp, 9218868437227405312
  br i1 %fin, label %ret1, label %ret0
ret1:
  store double %v, ptr %out_v, align 8
  ret i32 1
ret0:
  ret i32 0
}

; API: Count top-level elements; invalid or non-array input also returns zero.
define dso_local i32 @lml_json_array_len(ptr %s, i32 %len) nounwind {
entry:
  %jc = alloca %struct.LmlJsonCursor, align 8
  %sn = icmp eq ptr %s, null
  %le0 = icmp sle i32 %len, 0
  %bad = or i1 %sn, %le0
  br i1 %bad, label %ret0, label %validate
validate:
  %kind = call i32 @lml_json_validate(ptr %s, i32 %len)
  %invalid = icmp eq i32 %kind, 0
  br i1 %invalid, label %ret0, label %start
start:
  call void @lml_json_init(ptr %jc, ptr %s, i32 %len)
  %open = call i32 @lml_json_consume_if_byte(ptr %jc, i32 91) ; '['
  %is_open = icmp ne i32 %open, 0
  br i1 %is_open, label %chk_empty, label %ret0
chk_empty:
  call void @lml_json_skip_ws(ptr %jc)
  %pk0 = call i32 @lml_json_peek_byte(ptr %jc)
  %is_end0 = icmp eq i32 %pk0, 93 ; ']'
  br i1 %is_end0, label %ret0, label %loop
loop:
  %cnt = phi i32 [ 0, %chk_empty ], [ %cnt1, %comma ]
  %ok = call i32 @lml_json_skip_value(ptr %jc, i32 0)
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %next, label %ret0
next:
  %cnt1 = add i32 %cnt, 1
  call void @lml_json_skip_ws(ptr %jc)
  %sep = call i32 @lml_json_peek_byte(ptr %jc)
  %is_comma = icmp eq i32 %sep, 44
  br i1 %is_comma, label %comma, label %chk_close
comma:
  call void @lml_json_advance_byte(ptr %jc)
  br label %loop
chk_close:
  %is_rb = icmp eq i32 %sep, 93
  %res = select i1 %is_rb, i32 %cnt1, i32 0
  ret i32 %res
ret0:
  ret i32 0
}

; API: Return true only for a syntactically complete object with optional surrounding whitespace.
define dso_local i1 @lml_json_validate_object(ptr %s, i32 %len) nounwind {
entry:
  %kind = call i32 @lml_json_validate(ptr %s, i32 %len)
  %ok = icmp eq i32 %kind, 1
  ret i1 %ok
}

; API: Parse an entire unsigned integer slice. On failure return 0 and leave output untouched.
define dso_local i32 @lml_json_slice_parse_u64(ptr %s, i32 %len, ptr captures(none) %out) nounwind {
entry:
  %p = alloca ptr, align 8
  %n = alloca i32, align 4
  %kind = call i32 @lml_json_validate(ptr %s, i32 %len)
  %valid = icmp eq i32 %kind, 2
  br i1 %valid, label %parse, label %fail
parse:
  call void @slice_trim_ws(ptr %s, i32 %len, ptr %p, ptr %n)
  %start = load ptr, ptr %p, align 8
  %size = load i32, ptr %n, align 4
  %ok = call i32 @lml_parse_u64_digits(ptr %start, i32 %size, i32 0, ptr %out)
  ret i32 %ok
fail:
  ret i32 0
}
