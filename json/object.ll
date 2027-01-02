; Single-pass object projection, cursor helpers and checked writers.

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlJsonCursor = type { ptr, i32, i32 }
%struct.LmlJsonSlice = type { i32, i32, i32 }

declare hidden void @lml_buf_restore(ptr captures(none), i32) nounwind
declare i32 @lml_str_len(ptr captures(address_is_null) %s) nounwind
declare void @lml_buf_init(ptr captures(none) %buf) nounwind memory(argmem: write)
declare void @lml_buf_free(ptr captures(none) %buf) nounwind
declare i32 @lml_buf_push_u8(ptr captures(none) %buf, i8 %b) nounwind
declare i32 @lml_buf_push_cstr(ptr captures(none) %buf, ptr captures(address) %s) nounwind
declare ptr @memset(ptr %dst, i32 %val, i64 %len) nounwind
declare void @lml_fmt_i64(ptr captures(none) %buf, i64 %v) nounwind
declare void @lml_fmt_u64(ptr captures(none) %buf, i64 %v) nounwind
declare void @lml_json_init(ptr captures(none) %jc, ptr %data, i32 %len) nounwind memory(argmem: write)
declare void @lml_json_skip_ws(ptr captures(none) %jc) nounwind
declare i32 @lml_json_peek_byte(ptr captures(none) %jc) nounwind memory(read)
declare void @lml_json_advance_byte(ptr captures(none) %jc) nounwind memory(argmem: readwrite)
declare i32 @lml_json_consume_if_byte(ptr captures(none) %jc, i32 %ch) nounwind
declare i32 @lml_json_parse_string_append_to_buf(ptr captures(none) %jc, ptr captures(address_is_null) %out_buf) nounwind
declare i32 @lml_json_skip_value(ptr captures(none) %jc, i32 %depth) nounwind
declare i32 @lml_json_append_escaped_string(ptr captures(none) %buf, ptr %utf8, i32 %len) nounwind
declare void @lml_buf_clear(ptr captures(none) %buf) nounwind
declare i1 @lml_buf_eq_cstr(ptr captures(none) %buf, ptr captures(address_is_null) %lit) nounwind memory(read)
declare ptr @lml_str_or_empty(ptr %s) nounwind memory(none)
declare i32 @lml_fmt_f64_roundtrip(ptr captures(none), double) nounwind
declare void @lml_fmt_f64_general(ptr captures(none) %buf, double %v_in, i32 %prec_in) nounwind
declare i32 @lml_json_slice_parse_f64(ptr %s, i32 %len, ptr captures(none) %out_v) nounwind
declare i32 @lml_json_slice_parse_u64(ptr %s, i32 %len, ptr captures(none) %out) nounwind

@bool_true = private unnamed_addr constant [5 x i8] c"true\00", align 1
@bool_false = private unnamed_addr constant [6 x i8] c"false\00", align 1

; API: Skip whitespace, then return next byte or -1 at end.
define dso_local i32 @lml_json_peek_ws(ptr captures(none) %jc) nounwind {
entry:
  call void @lml_json_skip_ws(ptr %jc)
  %b = call i32 @lml_json_peek_byte(ptr %jc)
  ret i32 %b
}

; API: Clear an initialized non-aliasing ByteBuf and decode the next string. Length excludes trailing NUL. Return 1 on success; discard contents on 0.
define dso_local i32 @lml_json_parse_string_clear(ptr captures(none) %jc, ptr captures(address_is_null) %buf) nounwind {
entry:
  %has_buf = icmp ne ptr %buf, null
  br i1 %has_buf, label %clear, label %parse
clear:
  call void @lml_buf_clear(ptr %buf)
  br label %parse
parse:
  %ok = call i32 @lml_json_parse_string_append_to_buf(ptr %jc, ptr %buf)
  ret i32 %ok
}

; API: Match nkeys C strings against decoded keys by byte length and content. Fill {present,offset,length} i32 triples, last exact match wins. Return 1 for complete object, -1 for other opening byte, 0 on error. Ignore outputs unless 1.
define dso_local i32 @lml_json_obj_scan_keys(ptr %json, i32 %jlen, ptr %slices, ptr %keys, i32 %nkeys) nounwind {
entry:
  %cur = alloca %struct.LmlJsonCursor, align 8
  %kbuf = alloca %struct.LmlByteBuf, align 8
  %neg = icmp slt i32 %nkeys, 0
  %no_keys = icmp eq ptr %keys, null
  %no_out = icmp eq ptr %slices, null
  %null = or i1 %no_keys, %no_out
  %nonzero = icmp ne i32 %nkeys, 0
  %bad_ptr = and i1 %nonzero, %null
  %bad = or i1 %bad_ptr, %neg
  br i1 %bad, label %ret_err, label %init
init:
  br i1 %nonzero, label %zero_out, label %chk_json
zero_out:
  %n64 = sext i32 %nkeys to i64
  %ssz = ptrtoaddr ptr getelementptr (%struct.LmlJsonSlice, ptr null, i64 1) to i64
  %tot = mul i64 %n64, %ssz
  %z = call ptr @memset(ptr %slices, i32 0, i64 %tot)
  br label %chk_json
chk_json:
  %jn = icmp eq ptr %json, null
  %jl0 = icmp sle i32 %jlen, 0
  %bad_in = or i1 %jn, %jl0
  br i1 %bad_in, label %ret_err, label %start
start:
  call void @lml_json_init(ptr %cur, ptr %json, i32 %jlen)
  %b0 = call i32 @lml_json_peek_ws(ptr %cur)
  %is_ob = icmp eq i32 %b0, 123
  br i1 %is_ob, label %open_ok, label %not_obj
not_obj:
  ret i32 -1
open_ok:
  call void @lml_json_advance_byte(ptr %cur)
  call void @lml_buf_init(ptr %kbuf)
  %b1 = call i32 @lml_json_peek_ws(ptr %cur)
  %is_emp = icmp eq i32 %b1, 125
  br i1 %is_emp, label %close_obj, label %loop
loop:
  %ok_k = call i32 @lml_json_parse_string_clear(ptr %cur, ptr %kbuf)
  %bk = icmp ne i32 %ok_k, 0
  br i1 %bk, label %colon, label %syn_err
colon:
  %ok_c = call i32 @lml_json_consume_if_byte(ptr %cur, i32 58)
  %bc = icmp ne i32 %ok_c, 0
  br i1 %bc, label %val_st, label %syn_err
val_st:
  call void @lml_json_skip_ws(ptr %cur)
  %posp = getelementptr %struct.LmlJsonCursor, ptr %cur, i64 0, i32 2
  %vst = load i32, ptr %posp, align 4
  ; The root object is already open. Match the validator's depth count.
  %ok_v = call i32 @lml_json_skip_value(ptr %cur, i32 1)
  %bv = icmp ne i32 %ok_v, 0
  br i1 %bv, label %match_k, label %syn_err
match_k:
  %vend = load i32, ptr %posp, align 4
  %vlen = sub i32 %vend, %vst
  br label %kloop
kloop:
  %ki = phi i32 [ 0, %match_k ], [ %kni, %knext ]
  %klt = icmp slt i32 %ki, %nkeys
  br i1 %klt, label %kbody, label %sep
kbody:
  %ki64 = sext i32 %ki to i64
  %tkp = getelementptr ptr, ptr %keys, i64 %ki64
  %tk = load ptr, ptr %tkp, align 8
  %is_eq = call i1 @lml_buf_eq_cstr(ptr %kbuf, ptr %tk)
  br i1 %is_eq, label %store_sl, label %knext
store_sl:
  %sp0 = getelementptr %struct.LmlJsonSlice, ptr %slices, i64 %ki64, i32 0
  %sp1 = getelementptr %struct.LmlJsonSlice, ptr %slices, i64 %ki64, i32 1
  %sp2 = getelementptr %struct.LmlJsonSlice, ptr %slices, i64 %ki64, i32 2
  store i32 1, ptr %sp0, align 4
  store i32 %vst, ptr %sp1, align 4
  store i32 %vlen, ptr %sp2, align 4
  br label %knext
knext:
  %kni = add i32 %ki, 1
  br label %kloop
sep:
  %sb = call i32 @lml_json_peek_ws(ptr %cur)
  %is_cm = icmp eq i32 %sb, 44
  br i1 %is_cm, label %adv_cm, label %chk_rb
adv_cm:
  call void @lml_json_advance_byte(ptr %cur)
  br label %loop
chk_rb:
  %is_rb = icmp eq i32 %sb, 125
  br i1 %is_rb, label %close_obj, label %syn_err
close_obj:
  call void @lml_json_advance_byte(ptr %cur)
  %tr = call i32 @lml_json_peek_ws(ptr %cur)
  %eof = icmp eq i32 %tr, -1
  call void @lml_buf_free(ptr %kbuf)
  %res = zext i1 %eof to i32
  ret i32 %res
syn_err:
  call void @lml_buf_free(ptr %kbuf)
  ret i32 0
ret_err:
  ret i32 0
}

define internal i32 @parse_number(ptr %jc, ptr %out, ptr %parse, i1 %allow_minus) nounwind {
entry:
  %pp = getelementptr %struct.LmlJsonCursor, ptr %jc, i64 0, i32 2
  %start = load i32, ptr %pp
  ; Reject non-numeric leading tokens in O(1) before invoking lml_json_skip_value.
  %b = call i32 @lml_json_peek_ws(ptr %jc)
  %ge0 = icmp sge i32 %b, 48
  %le9 = icmp sle i32 %b, 57
  %is_dig = and i1 %ge0, %le9
  %is_neg = icmp eq i32 %b, 45
  %ok_neg = and i1 %allow_minus, %is_neg
  %num_ok = or i1 %is_dig, %ok_neg
  br i1 %num_ok, label %skip, label %fail
skip:
  %num_start = load i32, ptr %pp
  %valid = call i32 @lml_json_skip_value(ptr %jc, i32 0)
  %ok = icmp ne i32 %valid, 0
  br i1 %ok, label %convert, label %fail
convert:
  %end = load i32, ptr %pp
  %n = sub i32 %end, %num_start
  %data = load ptr, ptr %jc
  %p = getelementptr i8, ptr %data, i32 %num_start
  %v = call i32 %parse(ptr %p, i32 %n, ptr %out)
  %good = icmp ne i32 %v, 0
  br i1 %good, label %done, label %fail
fail:
  store i32 %start, ptr %pp
  ret i32 0
done:
  ret i32 1
}

; API: Parse a JSON f64 into a required output slot. Return 1 or restore cursor and return 0; ignore output on failure.
define dso_local i32 @lml_json_parse_f64(ptr %jc, ptr %out) nounwind {
entry:
  %ok = call i32 @parse_number(ptr %jc, ptr %out, ptr @lml_json_slice_parse_f64, i1 true)
  ret i32 %ok
}

; API: Parse a JSON u64 into a required output slot. Return 1 or restore cursor and return 0; ignore output on failure.
define dso_local i32 @lml_json_parse_u64(ptr %jc, ptr %out) nounwind {
entry:
  %ok = call i32 @parse_number(ptr %jc, ptr %out, ptr @lml_json_slice_parse_u64, i1 false)
  ret i32 %ok
}

; API: Append optional comma (first=0), quoted key and colon. Return 1 or discard partial buffer on 0.
define dso_local i32 @lml_json_write_key(ptr %buf, ptr %key, i32 %first) nounwind {
entry:
  %comma = icmp eq i32 %first, 0
  br i1 %comma, label %sep, label %emit
sep:
  %r = call i32 @lml_buf_push_u8(ptr %buf, i8 44)
  %ok = icmp ne i32 %r, 0
  br i1 %ok, label %emit, label %fail
emit:
  %k = call i32 @lml_json_write_string(ptr %buf, ptr %key)
  %wrote = icmp ne i32 %k, 0
  br i1 %wrote, label %colon, label %fail
colon:
  %c = call i32 @lml_buf_push_u8(ptr %buf, i8 58)
  ret i32 %c
fail:
  ret i32 0
}

; API: Append escaped C string (null means empty). Return 1 or discard partial buffer on 0.
define dso_local i32 @lml_json_write_string(ptr %buf, ptr %v) nounwind {
entry:
  %p = call ptr @lml_str_or_empty(ptr %v)
  %len = call i32 @lml_str_len(ptr %p)
  %ok = call i32 @lml_json_append_escaped_string(ptr %buf, ptr %p, i32 %len)
  ret i32 %ok
}

; API: Append optional comma (first=0), key, colon and escaped C string (null means empty). Return 1 or discard partial buffer on 0.
define dso_local i32 @lml_json_write_kv_string(ptr %buf, ptr %key, ptr %v, i32 %first) nounwind {
entry:
  %r = call i32 @lml_json_write_key(ptr %buf, ptr %key, i32 %first)
  %ok = icmp ne i32 %r, 0
  br i1 %ok, label %emit, label %fail
emit:
  %written = call i32 @lml_json_write_string(ptr %buf, ptr %v)
  ret i32 %written
fail:
  ret i32 0
}

; API: Append boolean (nonzero is true). Return 1 or discard partial buffer on 0.
define dso_local i32 @lml_json_write_bool(ptr %buf, i32 %v) nounwind {
entry:
  %b = icmp ne i32 %v, 0
  %s = select i1 %b, ptr @bool_true, ptr @bool_false
  %ok = call i32 @lml_buf_push_cstr(ptr %buf, ptr %s)
  ret i32 %ok
}

; API: Append optional comma (first=0), key, colon and boolean (nonzero is true). Return 1 or discard partial buffer on 0.
define dso_local i32 @lml_json_write_kv_bool(ptr %buf, ptr %key, i32 %v, i32 %first) nounwind {
entry:
  %r = call i32 @lml_json_write_key(ptr %buf, ptr %key, i32 %first)
  %ok = icmp ne i32 %r, 0
  br i1 %ok, label %emit, label %fail
emit:
  %written = call i32 @lml_json_write_bool(ptr %buf, i32 %v)
  ret i32 %written
fail:
  ret i32 0
}

; API: Append i32 decimal. Return 1 or discard partial buffer on 0.
define dso_local i32 @lml_json_write_i32(ptr %buf, i32 %v) nounwind {
entry:
  %value = sext i32 %v to i64
  %ok = call i32 @lml_json_write_i64(ptr %buf, i64 %value)
  ret i32 %ok
}

; API: Append optional comma (first=0), key, colon and i32 decimal. Return 1 or discard partial buffer on 0.
define dso_local i32 @lml_json_write_kv_i32(ptr %buf, ptr %key, i32 %v, i32 %first) nounwind {
entry:
  %r = call i32 @lml_json_write_key(ptr %buf, ptr %key, i32 %first)
  %ok = icmp ne i32 %r, 0
  br i1 %ok, label %emit, label %fail
emit:
  %written = call i32 @lml_json_write_i32(ptr %buf, i32 %v)
  ret i32 %written
fail:
  ret i32 0
}

; API: Append u64 decimal. Return 1 or discard partial buffer on 0.
define dso_local i32 @lml_json_write_u64(ptr %buf, i64 %v) nounwind {
entry:
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 1
  %old = load i32, ptr %lp
  call void @lml_fmt_u64(ptr %buf, i64 %v)
  %new = load i32, ptr %lp
  %wrote = icmp sgt i32 %new, %old
  %ok = zext i1 %wrote to i32
  ret i32 %ok
}

; API: Append optional comma (first=0), key, colon and u64 decimal. Return 1 or discard partial buffer on 0.
define dso_local i32 @lml_json_write_kv_u64(ptr %buf, ptr %key, i64 %v, i32 %first) nounwind {
entry:
  %r = call i32 @lml_json_write_key(ptr %buf, ptr %key, i32 %first)
  %ok = icmp ne i32 %r, 0
  br i1 %ok, label %emit, label %fail
emit:
  %written = call i32 @lml_json_write_u64(ptr %buf, i64 %v)
  ret i32 %written
fail:
  ret i32 0
}

; API: Append i64 decimal. Return 1 or discard partial buffer on 0.
define dso_local i32 @lml_json_write_i64(ptr %buf, i64 %v) nounwind {
entry:
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 1
  %old = load i32, ptr %lp
  call void @lml_fmt_i64(ptr %buf, i64 %v)
  %new = load i32, ptr %lp
  %wrote = icmp sgt i32 %new, %old
  %ok = zext i1 %wrote to i32
  ret i32 %ok
}

; API: Append optional comma (first=0), key, colon and i64 decimal. Return 1 or discard partial buffer on 0.
define dso_local i32 @lml_json_write_kv_i64(ptr %buf, ptr %key, i64 %v, i32 %first) nounwind {
entry:
  %r = call i32 @lml_json_write_key(ptr %buf, ptr %key, i32 %first)
  %ok = icmp ne i32 %r, 0
  br i1 %ok, label %emit, label %fail
emit:
  %written = call i32 @lml_json_write_i64(ptr %buf, i64 %v)
  ret i32 %written
fail:
  ret i32 0
}

; API: Append finite number (15 significant digits). Return 1 or discard partial buffer on 0.
define dso_local i32 @lml_json_write_f64(ptr %buf, double %v) nounwind {
entry:
  %bits = bitcast double %v to i64
  %exp = and i64 %bits, 9218868437227405312
  %valid = icmp ne i64 %exp, 9218868437227405312
  br i1 %valid, label %emit, label %fail
fail:
  ret i32 0
emit:
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 1
  %old = load i32, ptr %lp
  ; The next 15-digit decimal, 1.79769313486232e308, exceeds DBL_MAX.
  ; Clamp only the last few ulps, preserving the sign (including -0).
  %abs = and i64 %bits, 9223372036854775807
  %edge = icmp ugt i64 %abs, 9218868437227405282
  %sign = and i64 %bits, -9223372036854775808
  %bound = or i64 %sign, 9218868437227405282
  %bounded = select i1 %edge, i64 %bound, i64 %bits
  %finite = bitcast i64 %bounded to double
  call void @lml_fmt_f64_general(ptr %buf, double %finite, i32 15)
  %new = load i32, ptr %lp
  %wrote = icmp sgt i32 %new, %old
  %ok = zext i1 %wrote to i32
  ret i32 %ok
}

; API: Append optional comma (first=0), key, colon and finite number (15 significant digits). Return 1 or discard partial buffer on 0.
define dso_local i32 @lml_json_write_kv_f64(ptr %buf, ptr %key, double %v, i32 %first) nounwind {
entry:
  %r = call i32 @lml_json_write_key(ptr %buf, ptr %key, i32 %first)
  %ok = icmp ne i32 %r, 0
  br i1 %ok, label %emit, label %fail
emit:
  %written = call i32 @lml_json_write_f64(ptr %buf, double %v)
  ret i32 %written
fail:
  ret i32 0
}

; API: Append a finite JSON number that parses to the same double. Return 1 on success or 0 without appending.
define dso_local i32 @lml_json_write_f64_roundtrip(ptr captures(none) %buf, double %v) nounwind {
entry:
  %ok = call i32 @lml_fmt_f64_roundtrip(ptr %buf, double %v)
  ret i32 %ok
}

; API: Append optional comma (first=0), a non-aliasing key and a round-tripping finite double. Return 1 or restore the original contents and return 0.
define dso_local i32 @lml_json_write_kv_f64_roundtrip(ptr %buf, ptr %key, double %v, i32 %first) nounwind {
entry:
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  %old = load i32, ptr %lp, align 4
  %r = call i32 @lml_json_write_key(ptr %buf, ptr %key, i32 %first)
  %ok = icmp ne i32 %r, 0
  br i1 %ok, label %emit, label %rollback
emit:
  %w = call i32 @lml_json_write_f64_roundtrip(ptr %buf, double %v)
  %complete = icmp ne i32 %w, 0
  br i1 %complete, label %done, label %rollback
rollback:
  call void @lml_buf_restore(ptr %buf, i32 %old)
  br label %fail
fail:
  ret i32 0
done:
  ret i32 1
}
