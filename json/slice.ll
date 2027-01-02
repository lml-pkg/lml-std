; lml/json -- complete document validation and borrowed value slices.

%struct.LmlJsonSlice = type { i32, i32, i32 }
%struct.LmlJsonCursor = type { ptr, i32, i32 }

declare void @lml_buf_clear(ptr captures(none)) nounwind
declare void @lml_free(ptr) nounwind
declare hidden i1 @lml_json_overlaps(ptr captures(none), ptr, i32) nounwind memory(read)
declare hidden ptr @lml_json_snapshot(ptr captures(none), i32) nounwind
declare i32 @lml_parse_f64_slice(ptr, i64, ptr captures(address_is_null), ptr captures(address_is_null)) nounwind memory(argmem: readwrite)
declare i32 @lml_json_obj_scan_keys(ptr, i32, ptr, ptr, i32) nounwind
declare i32 @lml_json_peek_ws(ptr captures(none)) nounwind
declare void @lml_json_init(ptr captures(none), ptr, i32) nounwind memory(argmem: write)
declare i32 @lml_json_peek_byte(ptr captures(none)) nounwind memory(read)
declare void @lml_json_advance_byte(ptr captures(none)) nounwind memory(argmem: readwrite)
declare void @lml_json_skip_ws(ptr captures(none)) nounwind
declare i32 @lml_json_consume_if_byte(ptr captures(none), i32) nounwind
declare i32 @lml_json_parse_string_append_to_buf(ptr captures(none), ptr captures(address_is_null)) nounwind
declare i32 @lml_json_parse_bool(ptr captures(none), ptr captures(address_is_null)) nounwind
declare i32 @lml_json_parse_i64(ptr captures(none), ptr captures(address_is_null)) nounwind
declare i32 @lml_json_skip_value(ptr captures(none), i32) nounwind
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
  %keys = alloca ptr, align 8
  %slice = alloca %struct.LmlJsonSlice, align 4
  %missing = icmp eq ptr %key, null
  br i1 %missing, label %miss, label %scan
scan:
  store ptr %key, ptr %keys, align 8
  %rc = call i32 @lml_json_obj_scan_keys(ptr %obj, i32 %obj_len, ptr %slice, ptr %keys, i32 1)
  %ok = icmp eq i32 %rc, 1
  br i1 %ok, label %check, label %miss
check:
  %present = load i32, ptr %slice, align 4
  %hit = icmp ne i32 %present, 0
  br i1 %hit, label %found, label %miss
found:
  %offp = getelementptr %struct.LmlJsonSlice, ptr %slice, i32 0, i32 1
  %lenp = getelementptr %struct.LmlJsonSlice, ptr %slice, i32 0, i32 2
  %off = load i32, ptr %offp, align 4
  %size = load i32, ptr %lenp, align 4
  %value = getelementptr i8, ptr %obj, i32 %off
  store ptr %value, ptr %out_ptr, align 8
  store i32 %size, ptr %out_len, align 4
  ret i32 1
miss:
  store ptr null, ptr %out_ptr, align 8
  store i32 0, ptr %out_len, align 4
  ret i32 0
}

; Scan once for both APIs. Keep the selected byte range private until
; the final bracket and trailing whitespace have been checked. An empty
; array and an invalid document have the same result for both callers.
define internal { i32, i32, i32 } @scan_array(ptr %arr, i32 %len, i32 %target) nounwind {
entry:
  %jc = alloca %struct.LmlJsonCursor, align 8
  %pos = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 2
  call void @lml_json_init(ptr %jc, ptr %arr, i32 %len)
  %open = call i32 @lml_json_consume_if_byte(ptr %jc, i32 91)
  %array = icmp ne i32 %open, 0
  br i1 %array, label %loop, label %empty
loop:
  %i = phi i32 [ 0, %entry ], [ %count, %comma ]
  %off = phi i32 [ 0, %entry ], [ %next_off, %comma ]
  %size = phi i32 [ 0, %entry ], [ %next_size, %comma ]
  call void @lml_json_skip_ws(ptr %jc)
  %start = load i32, ptr %pos, align 4
  %ok = call i32 @lml_json_skip_value(ptr %jc, i32 1)
  %valid = icmp ne i32 %ok, 0
  br i1 %valid, label %item, label %empty
item:
  %end = load i32, ptr %pos, align 4
  %width = sub i32 %end, %start
  %match = icmp eq i32 %i, %target
  %next_off = select i1 %match, i32 %start, i32 %off
  %next_size = select i1 %match, i32 %width, i32 %size
  %count = add nuw nsw i32 %i, 1
  %sep = call i32 @lml_json_peek_ws(ptr %jc)
  switch i32 %sep, label %empty [ i32 44, label %comma
                                   i32 93, label %close ]
comma:
  call void @lml_json_advance_byte(ptr %jc)
  br label %loop
close:
  call void @lml_json_advance_byte(ptr %jc)
  %tail = call i32 @lml_json_peek_ws(ptr %jc)
  %eof = icmp eq i32 %tail, -1
  br i1 %eof, label %done, label %empty
done:
  %r0 = insertvalue { i32, i32, i32 } poison, i32 %count, 0
  %r1 = insertvalue { i32, i32, i32 } %r0, i32 %next_off, 1
  %r2 = insertvalue { i32, i32, i32 } %r1, i32 %next_size, 2
  ret { i32, i32, i32 } %r2
empty:
  ret { i32, i32, i32 } zeroinitializer
}

; API: Return 1 and a borrowed element at a zero-based index. On invalid input or miss write null/0 and return 0.
define dso_local i32 @lml_json_arr_get_raw(ptr %arr, i32 %arr_len, i32 %target_idx, ptr captures(none) %out_ptr, ptr captures(none) %out_len) nounwind {
entry:
  %neg = icmp slt i32 %target_idx, 0
  br i1 %neg, label %miss, label %scan
scan:
  %r = call { i32, i32, i32 } @scan_array(ptr %arr, i32 %arr_len, i32 %target_idx)
  %size = extractvalue { i32, i32, i32 } %r, 2
  %hit = icmp ne i32 %size, 0
  br i1 %hit, label %found, label %miss
found:
  %off = extractvalue { i32, i32, i32 } %r, 1
  %value = getelementptr i8, ptr %arr, i32 %off
  store ptr %value, ptr %out_ptr, align 8
  store i32 %size, ptr %out_len, align 4
  ret i32 1
miss:
  store ptr null, ptr %out_ptr, align 8
  store i32 0, ptr %out_len, align 4
  ret i32 0
}

; API: Return 1 for a complete object, zero for other values or malformed input.
define dso_local i32 @lml_json_slice_is_object(ptr %s, i32 %len) nounwind {
entry:
  %ok = call i1 @lml_json_validate_object(ptr %s, i32 %len)
  %result = zext i1 %ok to i32
  ret i32 %result
}

; Exact RFC 8259 Section 6 number grammar over trimmed non-empty slice [p, p+l):
;   -? ( 0 | [1-9][0-9]* ) ( '.' [0-9]+ )? ( [eE] [+-]? [0-9]+ )?
define internal i1 @slice_is_json_number(ptr captures(none) %p, i32 %l) nounwind memory(argmem: read) {
entry:
  %c0 = load i8, ptr %p, align 1
  %is_minus = icmp eq i8 %c0, 45
  %i0 = zext i1 %is_minus to i32
  %no_dig = icmp sge i32 %i0, %l
  br i1 %no_dig, label %bad, label %int_first
int_first:
  %i0_64 = zext i32 %i0 to i64
  %p0 = getelementptr i8, ptr %p, i64 %i0_64
  %d0 = load i8, ptr %p0, align 1
  %is_z = icmp eq i8 %d0, 48
  br i1 %is_z, label %int_zero, label %int_nz
int_zero:
  %iz = add i32 %i0, 1
  br label %chk_frac
int_nz:
  %g1 = icmp uge i8 %d0, 49
  %l9 = icmp ule i8 %d0, 57
  %nz_ok = and i1 %g1, %l9
  br i1 %nz_ok, label %int_loop_init, label %bad
int_loop_init:
  %in0 = add i32 %i0, 1
  br label %int_loop
int_loop:
  %ii = phi i32 [ %in0, %int_loop_init ], [ %ii1, %int_loop_step ]
  %ii_end = icmp sge i32 %ii, %l
  br i1 %ii_end, label %chk_frac, label %int_loop_chk
int_loop_chk:
  %ii64 = zext i32 %ii to i64
  %iip = getelementptr i8, ptr %p, i64 %ii64
  %iic = load i8, ptr %iip, align 1
  %iid = sub i8 %iic, 48
  %ii_dig = icmp ule i8 %iid, 9
  br i1 %ii_dig, label %int_loop_step, label %chk_frac
int_loop_step:
  %ii1 = add i32 %ii, 1
  br label %int_loop
chk_frac:
  %fi = phi i32 [ %iz, %int_zero ], [ %ii, %int_loop ], [ %ii, %int_loop_chk ]
  %fi_end = icmp sge i32 %fi, %l
  br i1 %fi_end, label %ok, label %chk_dot
chk_dot:
  %fi64 = zext i32 %fi to i64
  %fip = getelementptr i8, ptr %p, i64 %fi64
  %fic = load i8, ptr %fip, align 1
  %is_dot = icmp eq i8 %fic, 46
  br i1 %is_dot, label %frac_first, label %chk_exp_c
frac_first:
  %f1 = add i32 %fi, 1
  %f1_oob = icmp sge i32 %f1, %l
  br i1 %f1_oob, label %bad, label %frac_first_chk
frac_first_chk:
  %f1_64 = zext i32 %f1 to i64
  %f1p = getelementptr i8, ptr %p, i64 %f1_64
  %f1c = load i8, ptr %f1p, align 1
  %f1d = sub i8 %f1c, 48
  %f1_dig = icmp ule i8 %f1d, 9
  br i1 %f1_dig, label %frac_loop_init, label %bad
frac_loop_init:
  %fl0 = add i32 %f1, 1
  br label %frac_loop
frac_loop:
  %fj = phi i32 [ %fl0, %frac_loop_init ], [ %fj1, %frac_loop_step ]
  %fj_end = icmp sge i32 %fj, %l
  br i1 %fj_end, label %ok, label %frac_loop_chk
frac_loop_chk:
  %fj64 = zext i32 %fj to i64
  %fjp = getelementptr i8, ptr %p, i64 %fj64
  %fjc = load i8, ptr %fjp, align 1
  %fjd = sub i8 %fjc, 48
  %fj_dig = icmp ule i8 %fjd, 9
  br i1 %fj_dig, label %frac_loop_step, label %chk_exp_c
frac_loop_step:
  %fj1 = add i32 %fj, 1
  br label %frac_loop
chk_exp_c:
  %ei = phi i32 [ %fi, %chk_dot ], [ %fj, %frac_loop_chk ]
  %ec = phi i8 [ %fic, %chk_dot ], [ %fjc, %frac_loop_chk ]
  %el = icmp eq i8 %ec, 101
  %eu = icmp eq i8 %ec, 69
  %is_exp = or i1 %el, %eu
  br i1 %is_exp, label %exp_sign, label %bad
exp_sign:
  %es = add i32 %ei, 1
  %es_oob = icmp sge i32 %es, %l
  br i1 %es_oob, label %bad, label %exp_sign_chk
exp_sign_chk:
  %es64 = zext i32 %es to i64
  %esp = getelementptr i8, ptr %p, i64 %es64
  %esc = load i8, ptr %esp, align 1
  %is_ep = icmp eq i8 %esc, 43
  %is_em = icmp eq i8 %esc, 45
  %has_esgn = or i1 %is_ep, %is_em
  %es_adv = zext i1 %has_esgn to i32
  %ed0 = add i32 %es, %es_adv
  %ed0_oob = icmp sge i32 %ed0, %l
  br i1 %ed0_oob, label %bad, label %exp_loop
exp_loop:
  %ek = phi i32 [ %ed0, %exp_sign_chk ], [ %ek1, %exp_loop_step ]
  %ek_end = icmp sge i32 %ek, %l
  br i1 %ek_end, label %ok, label %exp_loop_chk
exp_loop_chk:
  %ek64 = zext i32 %ek to i64
  %ekp = getelementptr i8, ptr %p, i64 %ek64
  %ekc = load i8, ptr %ekp, align 1
  %ekd = sub i8 %ekc, 48
  %ek_dig = icmp ule i8 %ekd, 9
  br i1 %ek_dig, label %exp_loop_step, label %bad
exp_loop_step:
  %ek1 = add i32 %ek, 1
  br label %exp_loop
ok:
  ret i1 true
bad:
  ret i1 false
}

; API: Clear the output and decode one complete JSON string to a byte buffer. Return 1 on success.
define dso_local i32 @lml_json_slice_unquote(ptr %s, i32 %len, ptr captures(address_is_null) %out_buf) nounwind {
entry:
  %jc = alloca %struct.LmlJsonCursor, align 8
  %has_out = icmp ne ptr %out_buf, null
  %sn = icmp eq ptr %s, null
  %le0 = icmp sle i32 %len, 0
  %bad = or i1 %sn, %le0
  br i1 %bad, label %clear_fail, label %chk_alias
chk_alias:
  br i1 %has_out, label %test_overlap, label %parse_direct
test_overlap:
  %alias = call i1 @lml_json_overlaps(ptr %out_buf, ptr %s, i32 %len)
  br i1 %alias, label %do_snapshot, label %clear_direct
do_snapshot:
  %snap = call ptr @lml_json_snapshot(ptr %s, i32 %len)
  %oom = icmp eq ptr %snap, null
  br i1 %oom, label %clear_fail, label %clear_snap
clear_snap:
  call void @lml_buf_clear(ptr %out_buf)
  br label %parse
clear_direct:
  call void @lml_buf_clear(ptr %out_buf)
  br label %parse_direct
parse_direct:
  br label %parse
parse:
  %src = phi ptr [ %snap, %clear_snap ], [ %s, %parse_direct ]
  %owned = phi ptr [ %snap, %clear_snap ], [ null, %parse_direct ]
  call void @lml_json_init(ptr %jc, ptr %src, i32 %len)
  %ok = call i32 @lml_json_parse_string_append_to_buf(ptr %jc, ptr %out_buf)
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %chk_end, label %parse_fail
chk_end:
  call void @lml_json_skip_ws(ptr %jc)
  %pp = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 2
  %pos = load i32, ptr %pp, align 4
  %at_end = icmp eq i32 %pos, %len
  br i1 %at_end, label %parse_ok, label %trailing_fail
trailing_fail:
  br i1 %has_out, label %trailing_clear, label %parse_fail
trailing_clear:
  call void @lml_buf_clear(ptr %out_buf)
  br label %parse_fail
parse_ok:
  %has_own1 = icmp ne ptr %owned, null
  br i1 %has_own1, label %free_ok, label %ret1
free_ok:
  call void @lml_free(ptr %owned)
  br label %ret1
ret1:
  ret i32 1
parse_fail:
  %has_own0 = icmp ne ptr %owned, null
  br i1 %has_own0, label %free_fail, label %ret0
free_fail:
  call void @lml_free(ptr %owned)
  br label %ret0
clear_fail:
  br i1 %has_out, label %do_clear_fail, label %ret0
do_clear_fail:
  call void @lml_buf_clear(ptr %out_buf)
  br label %ret0
ret0:
  ret i32 0
}

; API: Parse an entire boolean slice into i32. On failure return 0 and write zero.
define dso_local i32 @lml_json_slice_parse_bool(ptr %s, i32 %len, ptr captures(address_is_null) %out_b) nounwind {
entry:
  %jc = alloca %struct.LmlJsonCursor, align 8
  %tmp = alloca i32, align 4
  %has_out = icmp ne ptr %out_b, null
  br i1 %has_out, label %init_out, label %chk_in
init_out:
  store i32 0, ptr %out_b, align 4
  br label %chk_in
chk_in:
  %sn = icmp eq ptr %s, null
  %le0 = icmp sle i32 %len, 0
  %bad = or i1 %sn, %le0
  br i1 %bad, label %ret0, label %go
go:
  call void @lml_json_init(ptr %jc, ptr %s, i32 %len)
  %ok = call i32 @lml_json_parse_bool(ptr %jc, ptr %tmp)
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %chk_end, label %ret0
chk_end:
  call void @lml_json_skip_ws(ptr %jc)
  %pp = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 2
  %pos = load i32, ptr %pp, align 4
  %at_end = icmp eq i32 %pos, %len
  br i1 %at_end, label %commit, label %ret0
commit:
  br i1 %has_out, label %store_out, label %ret1
store_out:
  %v = load i32, ptr %tmp, align 4
  store i32 %v, ptr %out_b, align 4
  br label %ret1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; API: Parse an entire integer slice into i64. On failure return 0 and write zero.
define dso_local i32 @lml_json_slice_parse_i64(ptr %s, i32 %len, ptr captures(address_is_null) %out_v) nounwind {
entry:
  %jc = alloca %struct.LmlJsonCursor, align 8
  %tmp = alloca i64, align 8
  %has_out = icmp ne ptr %out_v, null
  br i1 %has_out, label %init_out, label %chk_in
init_out:
  store i64 0, ptr %out_v, align 8
  br label %chk_in
chk_in:
  %sn = icmp eq ptr %s, null
  %le0 = icmp sle i32 %len, 0
  %bad = or i1 %sn, %le0
  br i1 %bad, label %ret0, label %go
go:
  call void @lml_json_init(ptr %jc, ptr %s, i32 %len)
  %ok = call i32 @lml_json_parse_i64(ptr %jc, ptr %tmp)
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %chk_end, label %ret0
chk_end:
  call void @lml_json_skip_ws(ptr %jc)
  %pp = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 2
  %pos = load i32, ptr %pp, align 4
  %at_end = icmp eq i32 %pos, %len
  br i1 %at_end, label %commit, label %ret0
commit:
  br i1 %has_out, label %store_out, label %ret1
store_out:
  %v = load i64, ptr %tmp, align 8
  store i64 %v, ptr %out_v, align 8
  br label %ret1
ret1:
  ret i32 1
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
  br i1 %le0, label %ret0, label %chk_num
chk_num:
  %valid_num = call i1 @slice_is_json_number(ptr %p, i32 %l)
  br i1 %valid_num, label %do_parse, label %ret0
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
  %r = call { i32, i32, i32 } @scan_array(ptr %s, i32 %len, i32 -1)
  %count = extractvalue { i32, i32, i32 } %r, 0
  ret i32 %count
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
  call void @slice_trim_ws(ptr %s, i32 %len, ptr %p, ptr %n)
  %start = load ptr, ptr %p, align 8
  %size = load i32, ptr %n, align 4
  %empty = icmp sle i32 %size, 0
  br i1 %empty, label %fail, label %chk_lead_zero
chk_lead_zero:
  %multi = icmp sgt i32 %size, 1
  %c0 = load i8, ptr %start, align 1
  %is_z = icmp eq i8 %c0, 48
  %lead_zero = and i1 %multi, %is_z
  br i1 %lead_zero, label %fail, label %parse
parse:
  %ok = call i32 @lml_parse_u64_digits(ptr %start, i32 %size, i32 0, ptr %out)
  ret i32 %ok
fail:
  ret i32 0
}
