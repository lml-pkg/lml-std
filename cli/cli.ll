; lml/cli -- Cross-platform Zero-CRT CLI flag and CSV argument parser.
; Supports -name, --name, -name=val, --name=val (case-insensitive flag matching),
; string / i32 / f32 / bool flag parsing, and fixed-count CSV integer/float lists.

declare i32 @lml_str_eq_ascii_icase(ptr, ptr)
declare i32 @lml_parse_i64(ptr, ptr, ptr)
declare i32 @lml_parse_f32(ptr, ptr, ptr)
declare i1 @llvm.is.fpclass.f32(float, i32 immarg)

@s_cli_true = private unnamed_addr constant [5 x i8] c"true\00", align 1
@s_cli_false = private unnamed_addr constant [6 x i8] c"false\00", align 1

; Strip 1 or 2 leading '-' from %arg and match %name ASCII case-insensitively.
; Returns:
;   0 = no match
;   1 = exact match (value, if any, is in next argv element)
;   2 = matched with '=val' (*out_val set to pointer after '=' if out_val != null)
; API: Match a dashless name ignoring ASCII case. Returns 0 on mismatch, 1 for a plain flag, 2 for `=value`; the value aliases the input.
define dso_local i32 @lml_cli_match_flag(ptr %arg, ptr captures(address_is_null) %name, ptr captures(address_is_null) %out_val) nounwind memory(argmem: readwrite) {
entry:
  %a_null = icmp eq ptr %arg, null
  %n_null = icmp eq ptr %name, null
  %bad = or i1 %a_null, %n_null
  br i1 %bad, label %no_m, label %chk_name
chk_name:
  %n0 = load i8, ptr %name, align 1
  %n_emp = icmp eq i8 %n0, 0
  br i1 %n_emp, label %no_m, label %chk_dash
chk_dash:
  %c0 = load i8, ptr %arg, align 1
  %is_d0 = icmp eq i8 %c0, 45 ; '-'
  br i1 %is_d0, label %strip1, label %no_m
strip1:
  %p1 = getelementptr i8, ptr %arg, i64 1
  %c1 = load i8, ptr %p1, align 1
  %is_d1 = icmp eq i8 %c1, 45 ; '--'
  %p2 = getelementptr i8, ptr %arg, i64 2
  %p = select i1 %is_d1, ptr %p2, ptr %p1
  br label %cmp_loop

cmp_loop:
  %i = phi i64 [ 0, %strip1 ], [ %i1, %cmp_step ]
  %pa = getelementptr i8, ptr %p, i64 %i
  %pn = getelementptr i8, ptr %name, i64 %i
  %ca0 = load i8, ptr %pa, align 1
  %cn0 = load i8, ptr %pn, align 1
  %end_n = icmp eq i8 %cn0, 0
  br i1 %end_n, label %chk_term, label %cmp_ch

cmp_ch:
  %a_up0 = icmp uge i8 %ca0, 65
  %a_up1 = icmp ule i8 %ca0, 90
  %a_up = and i1 %a_up0, %a_up1
  %ca_l = add i8 %ca0, 32
  %ca = select i1 %a_up, i8 %ca_l, i8 %ca0

  %n_up0 = icmp uge i8 %cn0, 65
  %n_up1 = icmp ule i8 %cn0, 90
  %n_up = and i1 %n_up0, %n_up1
  %cn_l = add i8 %cn0, 32
  %cn = select i1 %n_up, i8 %cn_l, i8 %cn0

  %eq = icmp eq i8 %ca, %cn
  br i1 %eq, label %cmp_step, label %no_m

cmp_step:
  %i1 = add nuw i64 %i, 1
  br label %cmp_loop

chk_term:
  %is0 = icmp eq i8 %ca0, 0
  br i1 %is0, label %ret1, label %chk_eq
chk_eq:
  %iseq = icmp eq i8 %ca0, 61 ; '='
  br i1 %iseq, label %ret2, label %no_m
ret1:
  ret i32 1
ret2:
  %vp = getelementptr i8, ptr %pa, i64 1
  %has_o = icmp ne ptr %out_val, null
  br i1 %has_o, label %st_v, label %ret2_ok
st_v:
  store ptr %vp, ptr %out_val, align 8
  br label %ret2_ok
ret2_ok:
  ret i32 2
no_m:
  ret i32 0
}

; Parse string-valued flag; advances *idx_p if value consumed from argv[idx+1].
; Returns 1 if matched and parsed, 0 if not matched, -1 if missing/empty value.
; API: Match a dashless flag name ignoring ASCII case and read a borrowed argument string. Check the result before using the output or updated index.
define dso_local i32 @lml_cli_arg_str(i32 %argc, ptr captures(address_is_null) %argv, ptr captures(address_is_null) %idx_p, ptr captures(address_is_null) %name, ptr captures(address_is_null) %out_str) nounwind {
entry:
  %eqv = alloca ptr, align 8
  %b0 = icmp eq ptr %argv, null
  %b1 = icmp eq ptr %idx_p, null
  %b2 = icmp eq ptr %name, null
  %ba = or i1 %b0, %b1
  %bad = or i1 %ba, %b2
  br i1 %bad, label %no, label %load_idx
load_idx:
  %idx = load i32, ptr %idx_p, align 4
  %neg = icmp slt i32 %idx, 0
  %oob = icmp sge i32 %idx, %argc
  %bad_i = or i1 %neg, %oob
  br i1 %bad_i, label %no, label %do_match
do_match:
  %i64 = sext i32 %idx to i64
  %ap = getelementptr ptr, ptr %argv, i64 %i64
  %arg = load ptr, ptr %ap, align 8
  %m = call i32 @lml_cli_match_flag(ptr %arg, ptr %name, ptr %eqv)
  %is0 = icmp eq i32 %m, 0
  br i1 %is0, label %no, label %chk2
chk2:
  %is2 = icmp eq i32 %m, 2
  br i1 %is2, label %from_eq, label %from_next
from_eq:
  %v2 = load ptr, ptr %eqv, align 8
  %v2_c0 = load i8, ptr %v2, align 1
  %v2_emp = icmp eq i8 %v2_c0, 0
  br i1 %v2_emp, label %err, label %store_v2
store_v2:
  %has_o2 = icmp ne ptr %out_str, null
  br i1 %has_o2, label %st_o2, label %ret1
st_o2:
  store ptr %v2, ptr %out_str, align 8
  br label %ret1
from_next:
  %nxt = add i32 %idx, 1
  %ok = icmp slt i32 %nxt, %argc
  br i1 %ok, label %take_next, label %err
take_next:
  %n64 = sext i32 %nxt to i64
  %np = getelementptr ptr, ptr %argv, i64 %n64
  %v1 = load ptr, ptr %np, align 8
  %v1_null = icmp eq ptr %v1, null
  br i1 %v1_null, label %err, label %chk_v1
chk_v1:
  %v1_c0 = load i8, ptr %v1, align 1
  %v1_emp = icmp eq i8 %v1_c0, 0
  br i1 %v1_emp, label %err, label %store_v1
store_v1:
  store i32 %nxt, ptr %idx_p, align 4
  %has_o1 = icmp ne ptr %out_str, null
  br i1 %has_o1, label %st_o1, label %ret1
st_o1:
  store ptr %v1, ptr %out_str, align 8
  br label %ret1
ret1:
  ret i32 1
no:
  ret i32 0
err:
  ret i32 -1
}

; Parse 32-bit signed integer flag.
; Returns 1 if matched and parsed, 0 if not matched, -1 on missing/invalid value or overflow.
; API: Match a dashless flag name ignoring ASCII case and read a signed i32. Check the result before using the output or updated index.
define dso_local i32 @lml_cli_arg_i32(i32 %argc, ptr captures(address_is_null) %argv, ptr captures(address_is_null) %idx_p, ptr captures(address_is_null) %name, ptr captures(address_is_null) %out_v) nounwind {
entry:
  %s = alloca ptr, align 8
  %endp = alloca ptr, align 8
  %v64 = alloca i64, align 8
  %candidate = alloca i32, align 4
  %no_index = icmp eq ptr %idx_p, null
  br i1 %no_index, label %no, label %match
no:
  ret i32 0
match:
  %start = load i32, ptr %idx_p, align 4
  store i32 %start, ptr %candidate, align 4
  %r = call i32 @lml_cli_arg_str(i32 %argc, ptr %argv, ptr %candidate, ptr %name, ptr %s)
  %is1 = icmp eq i32 %r, 1
  br i1 %is1, label %parse, label %ret_r
parse:
  %sp = load ptr, ptr %s, align 8
  %pok = call i32 @lml_parse_i64(ptr %sp, ptr %endp, ptr %v64)
  %pgood = icmp ne i32 %pok, 0
  br i1 %pgood, label %chk_end, label %err
chk_end:
  %ep = load ptr, ptr %endp, align 8
  %ec = load i8, ptr %ep, align 1
  %at_nul = icmp eq i8 %ec, 0
  br i1 %at_nul, label %chk_rng, label %err
chk_rng:
  %vv = load i64, ptr %v64, align 8
  %lo_ok = icmp sge i64 %vv, -2147483648
  %hi_ok = icmp sle i64 %vv, 2147483647
  %in_i32 = and i1 %lo_ok, %hi_ok
  br i1 %in_i32, label %chk_out, label %err
chk_out:
  %index = load i32, ptr %candidate, align 4
  store i32 %index, ptr %idx_p, align 4
  %has_o = icmp ne ptr %out_v, null
  br i1 %has_o, label %st, label %ret1
st:
  %v32 = trunc i64 %vv to i32
  store i32 %v32, ptr %out_v, align 4
  br label %ret1
ret1:
  ret i32 1
err:
  ret i32 -1
ret_r:
  ret i32 %r
}

; Parse 32-bit float flag.
; Returns 1 if matched and parsed, 0 if not matched, -1 on missing/invalid value.
; API: Match a dashless flag name ignoring ASCII case and read a float. Check the result before using the output or updated index.
define dso_local i32 @lml_cli_arg_f32(i32 %argc, ptr captures(address_is_null) %argv, ptr captures(address_is_null) %idx_p, ptr captures(address_is_null) %name, ptr captures(address_is_null) %out_v) nounwind {
entry:
  %s = alloca ptr, align 8
  %endp = alloca ptr, align 8
  %value = alloca float, align 4
  %candidate = alloca i32, align 4
  %no_index = icmp eq ptr %idx_p, null
  br i1 %no_index, label %no, label %match
no:
  ret i32 0
match:
  %start = load i32, ptr %idx_p, align 4
  store i32 %start, ptr %candidate, align 4
  %r = call i32 @lml_cli_arg_str(i32 %argc, ptr %argv, ptr %candidate, ptr %name, ptr %s)
  %is1 = icmp eq i32 %r, 1
  br i1 %is1, label %parse, label %ret_r
parse:
  %sp = load ptr, ptr %s, align 8
  %pok = call i32 @lml_parse_f32(ptr %sp, ptr %endp, ptr %value)
  %pgood = icmp ne i32 %pok, 0
  br i1 %pgood, label %chk_end, label %err
chk_end:
  %ep = load ptr, ptr %endp, align 8
  %ec = load i8, ptr %ep, align 1
  %at_nul = icmp eq i8 %ec, 0
  %vf = load float, ptr %value, align 4
  %finite = call i1 @llvm.is.fpclass.f32(float %vf, i32 504) ; normal, subnormal or zero
  %valid = and i1 %at_nul, %finite
  br i1 %valid, label %chk_out, label %err
chk_out:
  %index = load i32, ptr %candidate, align 4
  store i32 %index, ptr %idx_p, align 4
  %has_o = icmp ne ptr %out_v, null
  br i1 %has_o, label %st, label %ret1
st:
  store float %vf, ptr %out_v, align 4
  br label %ret1
ret1:
  ret i32 1
err:
  ret i32 -1
ret_r:
  ret i32 %r
}

; Parse boolean flag: -flag / --flag (true), --flag=true (true), --flag=false (false).
; Returns 1 if matched and parsed, 0 if not matched, -1 on invalid '=val'.
; API: Match a dashless flag name ignoring ASCII case and read a boolean flag. Check the result before using the output or updated index.
define dso_local i32 @lml_cli_arg_bool(i32 %argc, ptr captures(address_is_null) %argv, ptr captures(address_is_null) %idx_p, ptr captures(address_is_null) %name, ptr captures(address_is_null) %out_b) nounwind {
entry:
  %eqv = alloca ptr, align 8
  %b0 = icmp eq ptr %argv, null
  %b1 = icmp eq ptr %idx_p, null
  %b2 = icmp eq ptr %name, null
  %ba = or i1 %b0, %b1
  %bad = or i1 %ba, %b2
  br i1 %bad, label %no, label %load_idx
load_idx:
  %idx = load i32, ptr %idx_p, align 4
  %neg = icmp slt i32 %idx, 0
  %oob = icmp sge i32 %idx, %argc
  %bad_i = or i1 %neg, %oob
  br i1 %bad_i, label %no, label %do_match
do_match:
  %i64 = sext i32 %idx to i64
  %ap = getelementptr ptr, ptr %argv, i64 %i64
  %arg = load ptr, ptr %ap, align 8
  %m = call i32 @lml_cli_match_flag(ptr %arg, ptr %name, ptr %eqv)
  %is0 = icmp eq i32 %m, 0
  br i1 %is0, label %no, label %chk2
chk2:
  %is1 = icmp eq i32 %m, 1
  br i1 %is1, label %set_true, label %from_eq
set_true:
  %has_ot = icmp ne ptr %out_b, null
  br i1 %has_ot, label %st_t, label %ret1
st_t:
  store i32 1, ptr %out_b, align 4
  br label %ret1
from_eq:
  %vp = load ptr, ptr %eqv, align 8
  %is_t = call i32 @lml_str_eq_ascii_icase(ptr %vp, ptr @s_cli_true)
  %bt = icmp ne i32 %is_t, 0
  br i1 %bt, label %set_true, label %chk_f
chk_f:
  %is_f = call i32 @lml_str_eq_ascii_icase(ptr %vp, ptr @s_cli_false)
  %bf = icmp ne i32 %is_f, 0
  br i1 %bf, label %set_false, label %err
set_false:
  %has_of = icmp ne ptr %out_b, null
  br i1 %has_of, label %st_f, label %ret1
st_f:
  store i32 0, ptr %out_b, align 4
  br label %ret1
ret1:
  ret i32 1
no:
  ret i32 0
err:
  ret i32 -1
}

; Parse exactly %n comma-separated signed 32-bit integers (e.g. "10,20,30,40").
; Returns 1 on success, 0 on parse/range/count error.
; API: Require exactly n comma-separated signed integers. Supply n writable slots; ignore partial data on failure (0).
define dso_local i32 @lml_cli_parse_csv_i32s(ptr %s, ptr captures(address_is_null) %out_arr, i32 %n) nounwind {
entry:
  %endp = alloca ptr, align 8
  %v64 = alloca i64, align 8
  %b0 = icmp eq ptr %s, null
  %b1 = icmp eq ptr %out_arr, null
  %b2 = icmp sle i32 %n, 0
  %ba = or i1 %b0, %b1
  %bad = or i1 %ba, %b2
  br i1 %bad, label %fail, label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %next ]
  %cur = phi ptr [ %s, %entry ], [ %cur_n, %next ]
  %ok = call i32 @lml_parse_i64(ptr %cur, ptr %endp, ptr %v64)
  %good = icmp ne i32 %ok, 0
  br i1 %good, label %st, label %fail
st:
  %vv = load i64, ptr %v64, align 8
  %lo_ok = icmp sge i64 %vv, -2147483648
  %hi_ok = icmp sle i64 %vv, 2147483647
  %in_i32 = and i1 %lo_ok, %hi_ok
  br i1 %in_i32, label %st_val, label %fail
st_val:
  %v32 = trunc i64 %vv to i32
  %i64 = sext i32 %i to i64
  %op = getelementptr i32, ptr %out_arr, i64 %i64
  store i32 %v32, ptr %op, align 4
  %i1 = add i32 %i, 1
  %done = icmp sge i32 %i1, %n
  br i1 %done, label %chk_term, label %chk_comma
chk_term:
  %ep_t = load ptr, ptr %endp, align 8
  %ct = load i8, ptr %ep_t, align 1
  %at_nul = icmp eq i8 %ct, 0
  br i1 %at_nul, label %ok_ret, label %fail
chk_comma:
  %ep = load ptr, ptr %endp, align 8
  %c = load i8, ptr %ep, align 1
  %is_c = icmp eq i8 %c, 44 ; ','
  br i1 %is_c, label %next, label %fail
next:
  %cur_n = getelementptr i8, ptr %ep, i64 1
  br label %loop
ok_ret:
  ret i32 1
fail:
  ret i32 0
}

; Parse exactly %n comma-separated 32-bit floats (e.g. "0.3127,0.3290").
; Returns 1 on success, 0 on parse/count error.
; API: Require exactly n comma-separated floats. Supply n writable slots; ignore partial data on failure (0).
define dso_local i32 @lml_cli_parse_csv_f32s(ptr %s, ptr captures(address_is_null) %out_arr, i32 %n) nounwind {
entry:
  %endp = alloca ptr, align 8
  %value = alloca float, align 4
  %b0 = icmp eq ptr %s, null
  %b1 = icmp eq ptr %out_arr, null
  %b2 = icmp sle i32 %n, 0
  %ba = or i1 %b0, %b1
  %bad = or i1 %ba, %b2
  br i1 %bad, label %fail, label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %next ]
  %cur = phi ptr [ %s, %entry ], [ %cur_n, %next ]
  %ok = call i32 @lml_parse_f32(ptr %cur, ptr %endp, ptr %value)
  %good = icmp ne i32 %ok, 0
  br i1 %good, label %st, label %fail
st:
  %vf = load float, ptr %value, align 4
  %finite = call i1 @llvm.is.fpclass.f32(float %vf, i32 504) ; normal, subnormal or zero
  br i1 %finite, label %st_val, label %fail
st_val:
  %i64 = sext i32 %i to i64
  %op = getelementptr float, ptr %out_arr, i64 %i64
  store float %vf, ptr %op, align 4
  %i1 = add i32 %i, 1
  %done = icmp sge i32 %i1, %n
  br i1 %done, label %chk_term, label %chk_comma
chk_term:
  %ep_t = load ptr, ptr %endp, align 8
  %ct = load i8, ptr %ep_t, align 1
  %at_nul = icmp eq i8 %ct, 0
  br i1 %at_nul, label %ok_ret, label %fail
chk_comma:
  %ep = load ptr, ptr %endp, align 8
  %c = load i8, ptr %ep, align 1
  %is_c = icmp eq i8 %c, 44 ; ','
  br i1 %is_c, label %next, label %fail
next:
  %cur_n = getelementptr i8, ptr %ep, i64 1
  br label %loop
ok_ret:
  ret i32 1
fail:
  ret i32 0
}
