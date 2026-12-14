; lml/core (fmt) -- Portable Zero-CRT integer & floating-point parsing and formatting.

%struct.LmlByteBuf = type { ptr, i32, i32 }

declare i32 @lml_buf_push_u8(ptr, i8)
declare i32 @lml_buf_push_cstr(ptr, ptr)
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare double @llvm.fabs.f64(double)
declare i64 @llvm.ctlz.i64(i64, i1 immarg)

; Exact powers of 10 representable in IEEE-754 double: 10^0 .. 10^22
@g_pow10 = private unnamed_addr constant [23 x double] [
  double 1.0,
  double 10.0,
  double 100.0,
  double 1000.0,
  double 10000.0,
  double 100000.0,
  double 1000000.0,
  double 10000000.0,
  double 100000000.0,
  double 1000000000.0,
  double 10000000000.0,
  double 100000000000.0,
  double 1000000000000.0,
  double 10000000000000.0,
  double 100000000000000.0,
  double 1000000000000000.0,
  double 10000000000000000.0,
  double 100000000000000000.0,
  double 1000000000000000000.0,
  double 10000000000000000000.0,
  double 100000000000000000000.0,
  double 1000000000000000000000.0,
  double 10000000000000000000000.0
], align 8

; 2-digit decimal pair LUT for fast base-100 integer formatting
@g_digits200 = private unnamed_addr constant [200 x i8] c"00010203040506070809101112131415161718192021222324252627282930313233343536373839404142434445464748495051525354555657585960616263646566676869707172737475767778798081828384858687888990919293949596979899", align 2

@s_nan = private unnamed_addr constant [4 x i8] c"NaN\00", align 1
@s_inf = private unnamed_addr constant [4 x i8] c"Inf\00", align 1
@s_nan_l = private unnamed_addr constant [4 x i8] c"nan\00", align 1
@s_inf_l = private unnamed_addr constant [4 x i8] c"inf\00", align 1
@s_zeros12 = private unnamed_addr constant [13 x i8] c"000000000000\00", align 1

define internal i64 @skip_ws_n(ptr captures(none) %s, i64 %len) nounwind memory(read) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %adv ]
  %in_b = icmp slt i64 %i, %len
  br i1 %in_b, label %read, label %done
read:
  %p = getelementptr i8, ptr %s, i64 %i
  %c = load i8, ptr %p, align 1
  %w1 = icmp eq i8 %c, 32  ; ' '
  %w2 = icmp eq i8 %c, 9   ; '\t'
  %w3 = icmp eq i8 %c, 10  ; '\n'
  %w4 = icmp eq i8 %c, 13  ; '\r'
  %wa = or i1 %w1, %w2
  %wb = or i1 %w3, %w4
  %is_ws = or i1 %wa, %wb
  br i1 %is_ws, label %adv, label %done
adv:
  %i1 = add i64 %i, 1
  br label %loop
done:
  ret i64 %i
}

define internal i64 @skip_ws_cstr(ptr captures(none) %s) nounwind memory(read) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %adv ]
  %p = getelementptr i8, ptr %s, i64 %i
  %c = load i8, ptr %p, align 1
  %w1 = icmp eq i8 %c, 32  ; ' '
  %w2 = icmp eq i8 %c, 9   ; '\t'
  %w3 = icmp eq i8 %c, 10  ; '\n'
  %w4 = icmp eq i8 %c, 13  ; '\r'
  %wa = or i1 %w1, %w2
  %wb = or i1 %w3, %w4
  %is_ws = or i1 %wa, %wb
  br i1 %is_ws, label %adv, label %done
adv:
  %i1 = add nuw i64 %i, 1
  br label %loop
done:
  ret i64 %i
}

define dso_local i32 @lml_parse_i64_n(ptr %s, i64 %len, ptr captures(address_is_null) %out_end, ptr captures(address_is_null) %out_val) nounwind memory(argmem: readwrite) {
entry:
  %is_null = icmp eq ptr %s, null
  %bad_len = icmp sle i64 %len, 0
  %bad = or i1 %is_null, %bad_len
  br i1 %bad, label %ret0, label %start
start:
  %i0 = call i64 @skip_ws_n(ptr %s, i64 %len)
  %at_end0 = icmp sge i64 %i0, %len
  br i1 %at_end0, label %ret0, label %chk_sign
chk_sign:
  %p0 = getelementptr i8, ptr %s, i64 %i0
  %c0 = load i8, ptr %p0, align 1
  %is_neg = icmp eq i8 %c0, 45 ; '-'
  %is_pos = icmp eq i8 %c0, 43 ; '+'
  %has_sgn = or i1 %is_neg, %is_pos
  %i1 = add i64 %i0, 1
  %i_dig = select i1 %has_sgn, i64 %i1, i64 %i0
  ; INT64_MAX = 9223372036854775807 (cutoff=922337203685477580, cutlim=7)
  ; |INT64_MIN| = 9223372036854775808 (cutoff=922337203685477580, cutlim=8)
  %cutlim = select i1 %is_neg, i64 8, i64 7
  br label %loop
loop:
  %i = phi i64 [ %i_dig, %chk_sign ], [ %i_next, %step ]
  %acc = phi i64 [ 0, %chk_sign ], [ %acc1, %step ]
  %nd = phi i64 [ 0, %chk_sign ], [ %nd1, %step ]
  %has_c = icmp slt i64 %i, %len
  br i1 %has_c, label %read_c, label %finish
read_c:
  %pc = getelementptr i8, ptr %s, i64 %i
  %ch = load i8, ptr %pc, align 1
  %d0 = sub i8 %ch, 48
  %is_dig = icmp ule i8 %d0, 9
  br i1 %is_dig, label %chk_ovf, label %finish
chk_ovf:
  %d64 = zext i8 %d0 to i64
  %gt_cut = icmp ugt i64 %acc, 922337203685477580
  %eq_cut = icmp eq i64 %acc, 922337203685477580
  %gt_lim = icmp ugt i64 %d64, %cutlim
  %ovf_eq = and i1 %eq_cut, %gt_lim
  %ovf = or i1 %gt_cut, %ovf_eq
  br i1 %ovf, label %ret0, label %step
step:
  %a10 = mul i64 %acc, 10
  %acc1 = add i64 %a10, %d64
  %nd1 = add i64 %nd, 1
  %i_next = add i64 %i, 1
  br label %loop
finish:
  %ok = icmp sgt i64 %nd, 0
  br i1 %ok, label %store_ok, label %ret0
store_ok:
  %neg_acc = sub i64 0, %acc
  %val = select i1 %is_neg, i64 %neg_acc, i64 %acc
  %has_ov = icmp ne ptr %out_val, null
  br i1 %has_ov, label %st_v, label %chk_end
st_v:
  store i64 %val, ptr %out_val, align 8
  br label %chk_end
chk_end:
  %has_oe = icmp ne ptr %out_end, null
  br i1 %has_oe, label %st_e, label %ret1
st_e:
  %p_end = getelementptr i8, ptr %s, i64 %i
  store ptr %p_end, ptr %out_end, align 8
  br label %ret1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

define dso_local i32 @lml_parse_i64(ptr %s, ptr captures(address_is_null) %out_end, ptr captures(address_is_null) %out_val) nounwind memory(argmem: readwrite) {
entry:
  %r = call i32 @lml_parse_i64_n(ptr %s, i64 9223372036854775807, ptr %out_end, ptr %out_val)
  ret i32 %r
}

; Fast IEEE-754 decimal power scaling (v * 10^exp10).
; Hot path (|exp10| <= 22): single exact table fmul or fdiv, zero urem, zero speculative fdiv.
define internal double @scale_pow10(double %v, i32 %exp10) nounwind memory(none) {
entry:
  %is_z = fcmp oeq double %v, 0.0
  %e_z = icmp eq i32 %exp10, 0
  %skip = or i1 %is_z, %e_z
  br i1 %skip, label %ret_v, label %chk_sign
ret_v:
  ret double %v

chk_sign:
  %neg = icmp slt i32 %exp10, 0
  br i1 %neg, label %neg_path, label %pos_path

pos_path:
  %fast_p = icmp sle i32 %exp10, 22
  br i1 %fast_p, label %pos_fast, label %pos_slow
pos_fast:
  %p64 = zext i32 %exp10 to i64
  %pp = getelementptr [23 x double], ptr @g_pow10, i64 0, i64 %p64
  %pfac = load double, ptr %pp, align 8
  %pmul = fmul double %v, %pfac
  ret double %pmul
pos_slow:
  %over = icmp sgt i32 %exp10, 310
  br i1 %over, label %ret_inf, label %pos_loop_pre
ret_inf:
  ret double 0x7FF0000000000000
pos_loop_pre:
  %p22p = getelementptr [23 x double], ptr @g_pow10, i64 0, i64 22
  %f22p = load double, ptr %p22p, align 8
  br label %pos_loop
pos_loop:
  %curp = phi double [ %v, %pos_loop_pre ], [ %curp_n, %pos_step ]
  %remp = phi i32 [ %exp10, %pos_loop_pre ], [ %remp_n, %pos_step ]
  %gt22p = icmp sgt i32 %remp, 22
  br i1 %gt22p, label %pos_step, label %pos_last
pos_step:
  %curp_n = fmul double %curp, %f22p
  %remp_n = sub nsw i32 %remp, 22
  br label %pos_loop
pos_last:
  %pl64 = zext i32 %remp to i64
  %plp = getelementptr [23 x double], ptr @g_pow10, i64 0, i64 %pl64
  %plf = load double, ptr %plp, align 8
  %pres = fmul double %curp, %plf
  ret double %pres

neg_path:
  %fast_n = icmp sge i32 %exp10, -22
  br i1 %fast_n, label %neg_fast, label %neg_slow
neg_fast:
  %nk = sub nsw i32 0, %exp10
  %n64 = zext i32 %nk to i64
  %np = getelementptr [23 x double], ptr @g_pow10, i64 0, i64 %n64
  %nfac = load double, ptr %np, align 8
  %ndiv = fdiv double %v, %nfac
  ret double %ndiv
neg_slow:
  %under = icmp slt i32 %exp10, -360
  br i1 %under, label %ret_zero, label %neg_prep
ret_zero:
  ret double 0.0
neg_prep:
  ; Apply remainder (ae % 22) first so negative scaling stays in normal IEEE-754
  ; range until the final / 1e22 step, preserving subnormals down to 5e-324.
  %ae = sub nsw i32 0, %exp10
  %first = urem i32 %ae, 22
  %has_first = icmp ne i32 %first, 0
  br i1 %has_first, label %neg_first, label %neg_loop_pre
neg_first:
  %nf64 = zext i32 %first to i64
  %nfp = getelementptr [23 x double], ptr @g_pow10, i64 0, i64 %nf64
  %nff = load double, ptr %nfp, align 8
  %curn0 = fdiv double %v, %nff
  %remn0 = sub nuw i32 %ae, %first
  br label %neg_loop_pre
neg_loop_pre:
  %curn_init = phi double [ %v, %neg_prep ], [ %curn0, %neg_first ]
  %remn_init = phi i32 [ %ae, %neg_prep ], [ %remn0, %neg_first ]
  %p22n = getelementptr [23 x double], ptr @g_pow10, i64 0, i64 22
  %f22n = load double, ptr %p22n, align 8
  br label %neg_loop
neg_loop:
  %curn = phi double [ %curn_init, %neg_loop_pre ], [ %curn_n, %neg_step ]
  %remn = phi i32 [ %remn_init, %neg_loop_pre ], [ %remn_n, %neg_step ]
  %done_n = icmp sle i32 %remn, 0
  br i1 %done_n, label %neg_ret, label %neg_step
neg_step:
  %curn_n = fdiv double %curn, %f22n
  %remn_n = sub nsw i32 %remn, 22
  br label %neg_loop
neg_ret:
  ret double %curn
}

; Unbounded scaling helper for formatting subnormals (e.g. 5e-324 * 10^338) and DBL_MAX.
define internal double @scale_pow10_unbounded(double %v, i32 %exp10) nounwind memory(none) {
entry:
  %hi = icmp sgt i32 %exp10, 300
  br i1 %hi, label %split_hi, label %chk_lo
split_hi:
  %v1 = call double @scale_pow10(double %v, i32 200)
  %e1 = sub nsw i32 %exp10, 200
  %r1 = call double @scale_pow10(double %v1, i32 %e1)
  ret double %r1
chk_lo:
  %lo = icmp slt i32 %exp10, -300
  br i1 %lo, label %split_lo, label %direct
split_lo:
  %v2 = call double @scale_pow10(double %v, i32 -200)
  %e2 = add nsw i32 %exp10, 200
  %r2 = call double @scale_pow10(double %v2, i32 %e2)
  ret double %r2
direct:
  %r0 = call double @scale_pow10(double %v, i32 %exp10)
  ret double %r0
}

; Bounded slice f64 parser with fast-path leading-digit dispatch & 18-digit u64 accumulator.
define dso_local i32 @lml_parse_f64_n(ptr %s, i64 %len, ptr captures(address_is_null) %out_end, ptr captures(address_is_null) %out_val) nounwind memory(argmem: readwrite) {
entry:
  %is_null = icmp eq ptr %s, null
  %bad_len = icmp sle i64 %len, 0
  %bad = or i1 %is_null, %bad_len
  br i1 %bad, label %ret0, label %start
start:
  %i0 = call i64 @skip_ws_n(ptr %s, i64 %len)
  %at_end0 = icmp sge i64 %i0, %len
  br i1 %at_end0, label %ret0, label %chk_sign
chk_sign:
  %p0 = getelementptr i8, ptr %s, i64 %i0
  %c0 = load i8, ptr %p0, align 1
  %is_neg = icmp eq i8 %c0, 45 ; '-'
  %is_pos = icmp eq i8 %c0, 43 ; '+'
  %has_sgn = or i1 %is_neg, %is_pos
  %i1 = add i64 %i0, 1
  %i_start = select i1 %has_sgn, i64 %i1, i64 %i0
  %at_end1 = icmp sge i64 %i_start, %len
  br i1 %at_end1, label %ret0, label %chk_lead

; Fast-path: check leading digit '0'..'9' FIRST before '.' or cold NaN/Inf checks.
chk_lead:
  %ps0 = getelementptr i8, ptr %s, i64 %i_start
  %cs0 = load i8, ptr %ps0, align 1
  %d0 = sub i8 %cs0, 48
  %is_d0 = icmp ule i8 %d0, 9
  br i1 %is_d0, label %int_fast_init, label %chk_lead_dot

int_fast_init:
  %m0 = zext i8 %d0 to i64
  %i_d1 = add nuw i64 %i_start, 1
  br label %int_fast

; Tight integer mantissa loop: invariant mant < 10^18 (fits 19 digits in u64 without overflow).
int_fast:
  %ii = phi i64 [ %i_d1, %int_fast_init ], [ %ii_n, %int_fast_step ]
  %mant_i = phi i64 [ %m0, %int_fast_init ], [ %mant_i1, %int_fast_step ]
  %has_ci = icmp slt i64 %ii, %len
  br i1 %has_ci, label %int_read, label %chk_exp
int_read:
  %pi = getelementptr i8, ptr %s, i64 %ii
  %ci = load i8, ptr %pi, align 1
  %di = sub i8 %ci, 48
  %is_di = icmp ule i8 %di, 9
  br i1 %is_di, label %int_fast_step, label %chk_dot
int_fast_step:
  %di64 = zext i8 %di to i64
  %m10 = mul nuw i64 %mant_i, 10
  %mant_i1 = add nuw i64 %m10, %di64
  %ii_n = add nuw i64 %ii, 1
  %full_i = icmp uge i64 %mant_i1, 1000000000000000000 ; 10^18 (19 sig digits reached)
  br i1 %full_i, label %int_slow, label %int_fast

; Cold excess integer digits (> 19 significant digits): skip digits & bump exp10.
int_slow:
  %iis = phi i64 [ %ii_n, %int_fast_step ], [ %iis_n, %int_slow_step ]
  %exp_is = phi i32 [ 0, %int_fast_step ], [ %exp_is1, %int_slow_step ]
  %has_cis = icmp slt i64 %iis, %len
  br i1 %has_cis, label %int_slow_read, label %chk_exp
int_slow_read:
  %pis = getelementptr i8, ptr %s, i64 %iis
  %cis = load i8, ptr %pis, align 1
  %dis = sub i8 %cis, 48
  %is_dis = icmp ule i8 %dis, 9
  br i1 %is_dis, label %int_slow_step, label %int_slow_dot
int_slow_step:
  %ec_s = icmp slt i32 %exp_is, 1000000
  %ei_s = add i32 %exp_is, 1
  %exp_is1 = select i1 %ec_s, i32 %ei_s, i32 %exp_is
  %iis_n = add nuw i64 %iis, 1
  br label %int_slow
int_slow_dot:
  %is_dot_s = icmp eq i8 %cis, 46
  br i1 %is_dot_s, label %frac_slow_from_int, label %chk_exp
frac_slow_from_int:
  %ifs_0 = add nuw i64 %iis, 1
  br label %frac_slow

chk_lead_dot:
  %is_ldot = icmp eq i8 %cs0, 46 ; '.'
  br i1 %is_ldot, label %frac_from_lead, label %chk_special
frac_from_lead:
  %ifl0 = add nuw i64 %i_start, 1
  br label %frac_fast_pre

chk_dot:
  %is_dot = icmp eq i8 %ci, 46 ; '.'
  br i1 %is_dot, label %frac_from_int, label %chk_exp
frac_from_int:
  %ifi0 = add nuw i64 %ii, 1
  br label %frac_fast_pre

frac_fast_pre:
  %if0 = phi i64 [ %ifl0, %frac_from_lead ], [ %ifi0, %frac_from_int ]
  %mf0 = phi i64 [ 0, %frac_from_lead ], [ %mant_i, %frac_from_int ]
  %had_int = phi i1 [ false, %frac_from_lead ], [ true, %frac_from_int ]
  br label %frac_fast

; Tight fractional mantissa loop: tracks exponent solely via (if - if0) on exit.
frac_fast:
  %if = phi i64 [ %if0, %frac_fast_pre ], [ %if_n, %frac_fast_step ]
  %mant_f = phi i64 [ %mf0, %frac_fast_pre ], [ %mant_f1, %frac_fast_step ]
  %has_cf = icmp slt i64 %if, %len
  br i1 %has_cf, label %frac_read, label %frac_fast_done
frac_read:
  %pf = getelementptr i8, ptr %s, i64 %if
  %cf = load i8, ptr %pf, align 1
  %df = sub i8 %cf, 48
  %is_df = icmp ule i8 %df, 9
  br i1 %is_df, label %frac_fast_step, label %frac_fast_done
frac_fast_step:
  %df64 = zext i8 %df to i64
  %mf10 = mul nuw i64 %mant_f, 10
  %mant_f1 = add nuw i64 %mf10, %df64
  %if_n = add nuw i64 %if, 1
  %full_f = icmp uge i64 %mant_f1, 1000000000000000000 ; 10^18
  br i1 %full_f, label %frac_to_slow, label %frac_fast

frac_fast_done:
  %f_cnt = sub nuw i64 %if, %if0
  %has_fd = icmp ne i64 %f_cnt, 0
  %any_d = or i1 %had_int, %has_fd
  br i1 %any_d, label %frac_calc_e, label %ret0
frac_calc_e:
  %f_big = icmp ugt i64 %f_cnt, 1000000
  %f_cl = select i1 %f_big, i64 1000000, i64 %f_cnt
  %f_cl32 = trunc i64 %f_cl to i32
  %exp_f = sub nsw i32 0, %f_cl32
  br label %chk_exp

frac_to_slow:
  %fs_cnt = sub nuw i64 %if_n, %if0
  %fs_big = icmp ugt i64 %fs_cnt, 1000000
  %fs_cl = select i1 %fs_big, i64 1000000, i64 %fs_cnt
  %fs_cl32 = trunc i64 %fs_cl to i32
  %exp_fs = sub nsw i32 0, %fs_cl32
  br label %frac_slow

; Cold excess fractional digits (> 19 significant digits): skip remaining digits.
frac_slow:
  %ifs = phi i64 [ %ifs_0, %frac_slow_from_int ], [ %if_n, %frac_to_slow ], [ %ifs_n, %frac_slow_step ]
  %mant_fs = phi i64 [ %mant_i1, %frac_slow_from_int ], [ %mant_f1, %frac_to_slow ], [ %mant_fs, %frac_slow_step ]
  %exp_fs_p = phi i32 [ %exp_is, %frac_slow_from_int ], [ %exp_fs, %frac_to_slow ], [ %exp_fs_p, %frac_slow_step ]
  %has_cfs = icmp slt i64 %ifs, %len
  br i1 %has_cfs, label %frac_slow_read, label %chk_exp
frac_slow_read:
  %pfs = getelementptr i8, ptr %s, i64 %ifs
  %cfs = load i8, ptr %pfs, align 1
  %dfs = sub i8 %cfs, 48
  %is_dfs = icmp ule i8 %dfs, 9
  br i1 %is_dfs, label %frac_slow_step, label %chk_exp
frac_slow_step:
  %ifs_n = add nuw i64 %ifs, 1
  br label %frac_slow

; Cold special values: NaN / Inf / Infinity
chk_special:
  %cs0l = or i8 %cs0, 32
  %is_n = icmp eq i8 %cs0l, 110 ; 'n'
  br i1 %is_n, label %try_nan_1, label %chk_inf_0

try_nan_1:
  %in1 = add i64 %i_start, 1
  %ok_n1 = icmp slt i64 %in1, %len
  br i1 %ok_n1, label %nan_c1, label %ret0
nan_c1:
  %pn1 = getelementptr i8, ptr %s, i64 %in1
  %cn1 = load i8, ptr %pn1, align 1
  %cn1l = or i8 %cn1, 32
  %is_na = icmp eq i8 %cn1l, 97 ; 'a'
  br i1 %is_na, label %try_nan_2, label %ret0
try_nan_2:
  %in2 = add i64 %i_start, 2
  %ok_n2 = icmp slt i64 %in2, %len
  br i1 %ok_n2, label %nan_c2, label %ret0
nan_c2:
  %pn2 = getelementptr i8, ptr %s, i64 %in2
  %cn2 = load i8, ptr %pn2, align 1
  %cn2l = or i8 %cn2, 32
  %is_nan = icmp eq i8 %cn2l, 110 ; 'n'
  br i1 %is_nan, label %ret_nan, label %ret0
ret_nan:
  %nan_end = add i64 %i_start, 3
  %nan_val = select i1 %is_neg, double 0xFFF8000000000000, double 0x7FF8000000000000
  br label %store_res

chk_inf_0:
  %is_i = icmp eq i8 %cs0l, 105 ; 'i'
  br i1 %is_i, label %try_inf_1, label %ret0
try_inf_1:
  %ii1 = add i64 %i_start, 1
  %ok_i1 = icmp slt i64 %ii1, %len
  br i1 %ok_i1, label %inf_c1, label %ret0
inf_c1:
  %pi1 = getelementptr i8, ptr %s, i64 %ii1
  %ci1 = load i8, ptr %pi1, align 1
  %ci1l = or i8 %ci1, 32
  %is_in = icmp eq i8 %ci1l, 110 ; 'n'
  br i1 %is_in, label %try_inf_2, label %ret0
try_inf_2:
  %ii2 = add i64 %i_start, 2
  %ok_i2 = icmp slt i64 %ii2, %len
  br i1 %ok_i2, label %inf_c2, label %ret0
inf_c2:
  %pi2 = getelementptr i8, ptr %s, i64 %ii2
  %ci2 = load i8, ptr %pi2, align 1
  %ci2l = or i8 %ci2, 32
  %is_inf = icmp eq i8 %ci2l, 102 ; 'f'
  br i1 %is_inf, label %try_inf_3, label %ret0
try_inf_3:
  %ii3 = add i64 %i_start, 3
  %ok_i3 = icmp slt i64 %ii3, %len
  br i1 %ok_i3, label %inf_c3, label %ret_inf_3
inf_c3:
  %pi3 = getelementptr i8, ptr %s, i64 %ii3
  %ci3 = load i8, ptr %pi3, align 1
  %ci3l = or i8 %ci3, 32
  %is_i3 = icmp eq i8 %ci3l, 105 ; 'i'
  br i1 %is_i3, label %try_inf_4, label %ret_inf_3
try_inf_4:
  %ii4 = add i64 %i_start, 4
  %ok_i4 = icmp slt i64 %ii4, %len
  br i1 %ok_i4, label %inf_c4, label %ret_inf_3
inf_c4:
  %pi4 = getelementptr i8, ptr %s, i64 %ii4
  %ci4 = load i8, ptr %pi4, align 1
  %ci4l = or i8 %ci4, 32
  %is_i4 = icmp eq i8 %ci4l, 110 ; 'n'
  br i1 %is_i4, label %try_inf_5, label %ret_inf_3
try_inf_5:
  %ii5 = add i64 %i_start, 5
  %ok_i5 = icmp slt i64 %ii5, %len
  br i1 %ok_i5, label %inf_c5, label %ret_inf_3
inf_c5:
  %pi5 = getelementptr i8, ptr %s, i64 %ii5
  %ci5 = load i8, ptr %pi5, align 1
  %ci5l = or i8 %ci5, 32
  %is_i5 = icmp eq i8 %ci5l, 105 ; 'i'
  br i1 %is_i5, label %try_inf_6, label %ret_inf_3
try_inf_6:
  %ii6 = add i64 %i_start, 6
  %ok_i6 = icmp slt i64 %ii6, %len
  br i1 %ok_i6, label %inf_c6, label %ret_inf_3
inf_c6:
  %pi6 = getelementptr i8, ptr %s, i64 %ii6
  %ci6 = load i8, ptr %pi6, align 1
  %ci6l = or i8 %ci6, 32
  %is_i6 = icmp eq i8 %ci6l, 116 ; 't'
  br i1 %is_i6, label %try_inf_7, label %ret_inf_3
try_inf_7:
  %ii7 = add i64 %i_start, 7
  %ok_i7 = icmp slt i64 %ii7, %len
  br i1 %ok_i7, label %inf_c7, label %ret_inf_3
inf_c7:
  %pi7 = getelementptr i8, ptr %s, i64 %ii7
  %ci7 = load i8, ptr %pi7, align 1
  %ci7l = or i8 %ci7, 32
  %is_i7 = icmp eq i8 %ci7l, 121 ; 'y'
  br i1 %is_i7, label %ret_inf_8, label %ret_inf_3
ret_inf_3:
  %inf_val3 = select i1 %is_neg, double 0xFFF0000000000000, double 0x7FF0000000000000
  br label %store_res
ret_inf_8:
  %ii8 = add i64 %i_start, 8
  %inf_val8 = select i1 %is_neg, double 0xFFF0000000000000, double 0x7FF0000000000000
  br label %store_res

chk_exp:
  %ie0 = phi i64 [ %ii, %int_fast ], [ %ii, %chk_dot ], [ %iis, %int_slow ], [ %iis, %int_slow_dot ], [ %if, %frac_calc_e ], [ %ifs, %frac_slow ], [ %ifs, %frac_slow_read ]
  %mant_e = phi i64 [ %mant_i, %int_fast ], [ %mant_i, %chk_dot ], [ %mant_i1, %int_slow ], [ %mant_i1, %int_slow_dot ], [ %mant_f, %frac_calc_e ], [ %mant_fs, %frac_slow ], [ %mant_fs, %frac_slow_read ]
  %exp_e = phi i32 [ 0, %int_fast ], [ 0, %chk_dot ], [ %exp_is, %int_slow ], [ %exp_is, %int_slow_dot ], [ %exp_f, %frac_calc_e ], [ %exp_fs_p, %frac_slow ], [ %exp_fs_p, %frac_slow_read ]
  %has_ce = icmp slt i64 %ie0, %len
  br i1 %has_ce, label %chk_e_char, label %build_val
chk_e_char:
  %pe0 = getelementptr i8, ptr %s, i64 %ie0
  %ce = load i8, ptr %pe0, align 1
  %cel = or i8 %ce, 32
  %is_e = icmp eq i8 %cel, 101 ; 'e' / 'E'
  br i1 %is_e, label %parse_exp, label %build_val
parse_exp:
  %ie1 = add nuw i64 %ie0, 1
  %has_es = icmp slt i64 %ie1, %len
  br i1 %has_es, label %parse_exp_sign, label %build_val
parse_exp_sign:
  %pe1 = getelementptr i8, ptr %s, i64 %ie1
  %ces = load i8, ptr %pe1, align 1
  %eneg = icmp eq i8 %ces, 45
  %epos = icmp eq i8 %ces, 43
  %ehas_s = or i1 %eneg, %epos
  %ie2 = add nuw i64 %ie1, 1
  %ie_d = select i1 %ehas_s, i64 %ie2, i64 %ie1
  br label %exp_loop
exp_loop:
  %iex = phi i64 [ %ie_d, %parse_exp_sign ], [ %iex_n, %exp_step ]
  %ev = phi i32 [ 0, %parse_exp_sign ], [ %ev1, %exp_step ]
  %has_ex = icmp slt i64 %iex, %len
  br i1 %has_ex, label %exp_read, label %exp_done
exp_read:
  %pex = getelementptr i8, ptr %s, i64 %iex
  %cex = load i8, ptr %pex, align 1
  %dex = sub i8 %cex, 48
  %is_dex = icmp ule i8 %dex, 9
  br i1 %is_dex, label %exp_step, label %exp_done
exp_step:
  %dex32 = zext i8 %dex to i32
  %ev_clamp = icmp slt i32 %ev, 1000000
  %ev10 = mul i32 %ev, 10
  %ev_a = add i32 %ev10, %dex32
  %ev1 = select i1 %ev_clamp, i32 %ev_a, i32 %ev
  %iex_n = add nuw i64 %iex, 1
  br label %exp_loop
exp_done:
  %has_ed = icmp ne i64 %iex, %ie_d
  %ev_neg = sub i32 0, %ev
  %ev_s = select i1 %eneg, i32 %ev_neg, i32 %ev
  %exp_sum = add i32 %exp_e, %ev_s
  %ie_fin = select i1 %has_ed, i64 %iex, i64 %ie0
  %exp_fin = select i1 %has_ed, i32 %exp_sum, i32 %exp_e
  br label %build_val

build_val:
  %end_idx_f = phi i64 [ %ie0, %chk_exp ], [ %ie0, %chk_e_char ], [ %ie0, %parse_exp ], [ %ie_fin, %exp_done ]
  %exp_tot = phi i32 [ %exp_e, %chk_exp ], [ %exp_e, %chk_e_char ], [ %exp_e, %parse_exp ], [ %exp_fin, %exp_done ]
  %md = uitofp i64 %mant_e to double
  %scaled = call double @scale_pow10(double %md, i32 %exp_tot)
  %nscaled = fneg double %scaled
  %fval = select i1 %is_neg, double %nscaled, double %scaled
  br label %store_res

store_res:
  %val = phi double [ %nan_val, %ret_nan ], [ %inf_val3, %ret_inf_3 ], [ %inf_val8, %ret_inf_8 ], [ %fval, %build_val ]
  %end_idx = phi i64 [ %nan_end, %ret_nan ], [ %ii3, %ret_inf_3 ], [ %ii8, %ret_inf_8 ], [ %end_idx_f, %build_val ]
  %has_ov = icmp ne ptr %out_val, null
  br i1 %has_ov, label %st_v, label %chk_oe
st_v:
  store double %val, ptr %out_val, align 8
  br label %chk_oe
chk_oe:
  %has_oe = icmp ne ptr %out_end, null
  br i1 %has_oe, label %st_e, label %ret1
st_e:
  %p_end = getelementptr i8, ptr %s, i64 %end_idx
  store ptr %p_end, ptr %out_end, align 8
  br label %ret1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; Fast NUL-terminated f64 parser (eliminates per-byte INT64_MAX length checks).
define dso_local i32 @lml_parse_f64(ptr %s, ptr captures(address_is_null) %out_end, ptr captures(address_is_null) %out_val) nounwind memory(argmem: readwrite) {
entry:
  %is_null = icmp eq ptr %s, null
  br i1 %is_null, label %ret0, label %start
start:
  %i0 = call i64 @skip_ws_cstr(ptr %s)
  %p0 = getelementptr i8, ptr %s, i64 %i0
  %c0 = load i8, ptr %p0, align 1
  %is_neg = icmp eq i8 %c0, 45 ; '-'
  %is_pos = icmp eq i8 %c0, 43 ; '+'
  %has_sgn = or i1 %is_neg, %is_pos
  %i1 = add nuw i64 %i0, 1
  %i_start = select i1 %has_sgn, i64 %i1, i64 %i0
  %ps0 = getelementptr i8, ptr %s, i64 %i_start
  %cs0 = load i8, ptr %ps0, align 1
  %d0 = sub i8 %cs0, 48
  %is_d0 = icmp ule i8 %d0, 9
  br i1 %is_d0, label %int_fast_init, label %chk_lead_dot

int_fast_init:
  %m0 = zext i8 %d0 to i64
  %i_d1 = add nuw i64 %i_start, 1
  br label %int_fast

int_fast:
  %ii = phi i64 [ %i_d1, %int_fast_init ], [ %ii_n, %int_fast_step ]
  %mant_i = phi i64 [ %m0, %int_fast_init ], [ %mant_i1, %int_fast_step ]
  %pi = getelementptr i8, ptr %s, i64 %ii
  %ci = load i8, ptr %pi, align 1
  %di = sub i8 %ci, 48
  %is_di = icmp ule i8 %di, 9
  br i1 %is_di, label %int_fast_step, label %chk_dot
int_fast_step:
  %di64 = zext i8 %di to i64
  %m10 = mul nuw i64 %mant_i, 10
  %mant_i1 = add nuw i64 %m10, %di64
  %ii_n = add nuw i64 %ii, 1
  %full_i = icmp uge i64 %mant_i1, 1000000000000000000
  br i1 %full_i, label %int_slow, label %int_fast

int_slow:
  %iis = phi i64 [ %ii_n, %int_fast_step ], [ %iis_n, %int_slow_step ]
  %exp_is = phi i32 [ 0, %int_fast_step ], [ %exp_is1, %int_slow_step ]
  %pis = getelementptr i8, ptr %s, i64 %iis
  %cis = load i8, ptr %pis, align 1
  %dis = sub i8 %cis, 48
  %is_dis = icmp ule i8 %dis, 9
  br i1 %is_dis, label %int_slow_step, label %int_slow_dot
int_slow_step:
  %ec_s = icmp slt i32 %exp_is, 1000000
  %ei_s = add i32 %exp_is, 1
  %exp_is1 = select i1 %ec_s, i32 %ei_s, i32 %exp_is
  %iis_n = add nuw i64 %iis, 1
  br label %int_slow
int_slow_dot:
  %is_dot_s = icmp eq i8 %cis, 46
  br i1 %is_dot_s, label %frac_slow_from_int, label %chk_exp
frac_slow_from_int:
  %ifs_0 = add nuw i64 %iis, 1
  br label %frac_slow

chk_lead_dot:
  %is_ldot = icmp eq i8 %cs0, 46
  br i1 %is_ldot, label %frac_from_lead, label %chk_special
frac_from_lead:
  %ifl0 = add nuw i64 %i_start, 1
  br label %frac_fast_pre

chk_dot:
  %is_dot = icmp eq i8 %ci, 46
  br i1 %is_dot, label %frac_from_int, label %chk_exp
frac_from_int:
  %ifi0 = add nuw i64 %ii, 1
  br label %frac_fast_pre

frac_fast_pre:
  %if0 = phi i64 [ %ifl0, %frac_from_lead ], [ %ifi0, %frac_from_int ]
  %mf0 = phi i64 [ 0, %frac_from_lead ], [ %mant_i, %frac_from_int ]
  %had_int = phi i1 [ false, %frac_from_lead ], [ true, %frac_from_int ]
  br label %frac_fast

frac_fast:
  %if = phi i64 [ %if0, %frac_fast_pre ], [ %if_n, %frac_fast_step ]
  %mant_f = phi i64 [ %mf0, %frac_fast_pre ], [ %mant_f1, %frac_fast_step ]
  %pf = getelementptr i8, ptr %s, i64 %if
  %cf = load i8, ptr %pf, align 1
  %df = sub i8 %cf, 48
  %is_df = icmp ule i8 %df, 9
  br i1 %is_df, label %frac_fast_step, label %frac_fast_done
frac_fast_step:
  %df64 = zext i8 %df to i64
  %mf10 = mul nuw i64 %mant_f, 10
  %mant_f1 = add nuw i64 %mf10, %df64
  %if_n = add nuw i64 %if, 1
  %full_f = icmp uge i64 %mant_f1, 1000000000000000000
  br i1 %full_f, label %frac_to_slow, label %frac_fast

frac_fast_done:
  %f_cnt = sub nuw i64 %if, %if0
  %has_fd = icmp ne i64 %f_cnt, 0
  %any_d = or i1 %had_int, %has_fd
  br i1 %any_d, label %frac_calc_e, label %ret0
frac_calc_e:
  %f_big = icmp ugt i64 %f_cnt, 1000000
  %f_cl = select i1 %f_big, i64 1000000, i64 %f_cnt
  %f_cl32 = trunc i64 %f_cl to i32
  %exp_f = sub nsw i32 0, %f_cl32
  br label %chk_exp

frac_to_slow:
  %fs_cnt = sub nuw i64 %if_n, %if0
  %fs_big = icmp ugt i64 %fs_cnt, 1000000
  %fs_cl = select i1 %fs_big, i64 1000000, i64 %fs_cnt
  %fs_cl32 = trunc i64 %fs_cl to i32
  %exp_fs = sub nsw i32 0, %fs_cl32
  br label %frac_slow

frac_slow:
  %ifs = phi i64 [ %ifs_0, %frac_slow_from_int ], [ %if_n, %frac_to_slow ], [ %ifs_n, %frac_slow_step ]
  %mant_fs = phi i64 [ %mant_i1, %frac_slow_from_int ], [ %mant_f1, %frac_to_slow ], [ %mant_fs, %frac_slow_step ]
  %exp_fs_p = phi i32 [ %exp_is, %frac_slow_from_int ], [ %exp_fs, %frac_to_slow ], [ %exp_fs_p, %frac_slow_step ]
  %pfs = getelementptr i8, ptr %s, i64 %ifs
  %cfs = load i8, ptr %pfs, align 1
  %dfs = sub i8 %cfs, 48
  %is_dfs = icmp ule i8 %dfs, 9
  br i1 %is_dfs, label %frac_slow_step, label %chk_exp
frac_slow_step:
  %ifs_n = add nuw i64 %ifs, 1
  br label %frac_slow

chk_special:
  %cs0l = or i8 %cs0, 32
  %is_n = icmp eq i8 %cs0l, 110 ; 'n'
  br i1 %is_n, label %try_nan, label %chk_inf
try_nan:
  %pn1 = getelementptr i8, ptr %ps0, i64 1
  %cn1 = load i8, ptr %pn1, align 1
  %cn1l = or i8 %cn1, 32
  %is_na = icmp eq i8 %cn1l, 97 ; 'a'
  br i1 %is_na, label %try_nan2, label %ret0
try_nan2:
  %pn2 = getelementptr i8, ptr %ps0, i64 2
  %cn2 = load i8, ptr %pn2, align 1
  %cn2l = or i8 %cn2, 32
  %is_nan = icmp eq i8 %cn2l, 110 ; 'n'
  br i1 %is_nan, label %ret_nan, label %ret0
ret_nan:
  %nan_end = add nuw i64 %i_start, 3
  %nan_val = select i1 %is_neg, double 0xFFF8000000000000, double 0x7FF8000000000000
  br label %store_res

chk_inf:
  %is_i = icmp eq i8 %cs0l, 105 ; 'i'
  br i1 %is_i, label %try_inf1, label %ret0
try_inf1:
  %pi1 = getelementptr i8, ptr %ps0, i64 1
  %ci1 = load i8, ptr %pi1, align 1
  %ci1l = or i8 %ci1, 32
  %is_in = icmp eq i8 %ci1l, 110
  br i1 %is_in, label %try_inf2, label %ret0
try_inf2:
  %pi2 = getelementptr i8, ptr %ps0, i64 2
  %ci2 = load i8, ptr %pi2, align 1
  %ci2l = or i8 %ci2, 32
  %is_inf = icmp eq i8 %ci2l, 102
  br i1 %is_inf, label %try_inf3, label %ret0
try_inf3:
  %ii3 = add nuw i64 %i_start, 3
  %pi3 = getelementptr i8, ptr %ps0, i64 3
  %ci3 = load i8, ptr %pi3, align 1
  %ci3l = or i8 %ci3, 32
  %is_i3 = icmp eq i8 %ci3l, 105
  br i1 %is_i3, label %try_inf4, label %ret_inf_3
try_inf4:
  %pi4 = getelementptr i8, ptr %ps0, i64 4
  %ci4 = load i8, ptr %pi4, align 1
  %ci4l = or i8 %ci4, 32
  %is_i4 = icmp eq i8 %ci4l, 110
  br i1 %is_i4, label %try_inf5, label %ret_inf_3
try_inf5:
  %pi5 = getelementptr i8, ptr %ps0, i64 5
  %ci5 = load i8, ptr %pi5, align 1
  %ci5l = or i8 %ci5, 32
  %is_i5 = icmp eq i8 %ci5l, 105
  br i1 %is_i5, label %try_inf6, label %ret_inf_3
try_inf6:
  %pi6 = getelementptr i8, ptr %ps0, i64 6
  %ci6 = load i8, ptr %pi6, align 1
  %ci6l = or i8 %ci6, 32
  %is_i6 = icmp eq i8 %ci6l, 116
  br i1 %is_i6, label %try_inf7, label %ret_inf_3
try_inf7:
  %pi7 = getelementptr i8, ptr %ps0, i64 7
  %ci7 = load i8, ptr %pi7, align 1
  %ci7l = or i8 %ci7, 32
  %is_i7 = icmp eq i8 %ci7l, 121
  br i1 %is_i7, label %ret_inf_8, label %ret_inf_3
ret_inf_3:
  %inf_val3 = select i1 %is_neg, double 0xFFF0000000000000, double 0x7FF0000000000000
  br label %store_res
ret_inf_8:
  %ii8 = add nuw i64 %i_start, 8
  %inf_val8 = select i1 %is_neg, double 0xFFF0000000000000, double 0x7FF0000000000000
  br label %store_res

chk_exp:
  %ie0 = phi i64 [ %ii, %chk_dot ], [ %iis, %int_slow_dot ], [ %if, %frac_calc_e ], [ %ifs, %frac_slow ]
  %mant_e = phi i64 [ %mant_i, %chk_dot ], [ %mant_i1, %int_slow_dot ], [ %mant_f, %frac_calc_e ], [ %mant_fs, %frac_slow ]
  %exp_e = phi i32 [ 0, %chk_dot ], [ %exp_is, %int_slow_dot ], [ %exp_f, %frac_calc_e ], [ %exp_fs_p, %frac_slow ]
  %ce = phi i8 [ %ci, %chk_dot ], [ %cis, %int_slow_dot ], [ %cf, %frac_calc_e ], [ %cfs, %frac_slow ]
  %cel = or i8 %ce, 32
  %is_e = icmp eq i8 %cel, 101 ; 'e' / 'E'
  br i1 %is_e, label %parse_exp, label %build_val
parse_exp:
  %ie1 = add nuw i64 %ie0, 1
  %pe1 = getelementptr i8, ptr %s, i64 %ie1
  %ces = load i8, ptr %pe1, align 1
  %eneg = icmp eq i8 %ces, 45
  %epos = icmp eq i8 %ces, 43
  %ehas_s = or i1 %eneg, %epos
  %ie2 = add nuw i64 %ie1, 1
  %ie_d = select i1 %ehas_s, i64 %ie2, i64 %ie1
  br label %exp_loop
exp_loop:
  %iex = phi i64 [ %ie_d, %parse_exp ], [ %iex_n, %exp_step ]
  %ev = phi i32 [ 0, %parse_exp ], [ %ev1, %exp_step ]
  %pex = getelementptr i8, ptr %s, i64 %iex
  %cex = load i8, ptr %pex, align 1
  %dex = sub i8 %cex, 48
  %is_dex = icmp ule i8 %dex, 9
  br i1 %is_dex, label %exp_step, label %exp_done
exp_step:
  %dex32 = zext i8 %dex to i32
  %ev_clamp = icmp slt i32 %ev, 1000000
  %ev10 = mul i32 %ev, 10
  %ev_a = add i32 %ev10, %dex32
  %ev1 = select i1 %ev_clamp, i32 %ev_a, i32 %ev
  %iex_n = add nuw i64 %iex, 1
  br label %exp_loop
exp_done:
  %has_ed = icmp ne i64 %iex, %ie_d
  %ev_neg = sub i32 0, %ev
  %ev_s = select i1 %eneg, i32 %ev_neg, i32 %ev
  %exp_sum = add i32 %exp_e, %ev_s
  %ie_fin = select i1 %has_ed, i64 %iex, i64 %ie0
  %exp_fin = select i1 %has_ed, i32 %exp_sum, i32 %exp_e
  br label %build_val

build_val:
  %end_idx_f = phi i64 [ %ie0, %chk_exp ], [ %ie_fin, %exp_done ]
  %exp_tot = phi i32 [ %exp_e, %chk_exp ], [ %exp_fin, %exp_done ]
  %md = uitofp i64 %mant_e to double
  %scaled = call double @scale_pow10(double %md, i32 %exp_tot)
  %nscaled = fneg double %scaled
  %fval = select i1 %is_neg, double %nscaled, double %scaled
  br label %store_res

store_res:
  %val = phi double [ %nan_val, %ret_nan ], [ %inf_val3, %ret_inf_3 ], [ %inf_val8, %ret_inf_8 ], [ %fval, %build_val ]
  %end_idx = phi i64 [ %nan_end, %ret_nan ], [ %ii3, %ret_inf_3 ], [ %ii8, %ret_inf_8 ], [ %end_idx_f, %build_val ]
  %has_ov = icmp ne ptr %out_val, null
  br i1 %has_ov, label %st_v, label %chk_oe
st_v:
  store double %val, ptr %out_val, align 8
  br label %chk_oe
chk_oe:
  %has_oe = icmp ne ptr %out_end, null
  br i1 %has_oe, label %st_e, label %ret1
st_e:
  %p_end = getelementptr i8, ptr %s, i64 %end_idx
  store ptr %p_end, ptr %out_end, align 8
  br label %ret1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

define dso_local i32 @lml_parse_f32(ptr %s, ptr captures(address_is_null) %out_end, ptr captures(address_is_null) %out_val) nounwind memory(argmem: readwrite) {
entry:
  %dv = alloca double, align 8
  %ok = call i32 @lml_parse_f64(ptr %s, ptr %out_end, ptr %dv)
  %good = icmp ne i32 %ok, 0
  br i1 %good, label %conv, label %ret0
conv:
  %d = load double, ptr %dv, align 8
  %f = fptrunc double %d to float
  %has_ov = icmp ne ptr %out_val, null
  br i1 %has_ov, label %st, label %ret1
st:
  store float %f, ptr %out_val, align 4
  br label %ret1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; ============================================================================
; Formatting into LmlByteBuf (2-digit LUT + single push_bytes)
; ============================================================================

; Internal helper: formats unsigned i64 backwards ending at %end_ptr (needs >= 20 bytes before %end_ptr).
; Returns pointer to the first ASCII digit written.
define internal ptr @fmt_u64_back(ptr %end_ptr, i64 %v) nounwind memory(read, argmem: write) {
entry:
  %ge100 = icmp uge i64 %v, 100
  br i1 %ge100, label %loop100, label %tail
loop100:
  %cur = phi i64 [ %v, %entry ], [ %q, %loop100 ]
  %p = phi ptr [ %end_ptr, %entry ], [ %p2, %loop100 ]
  %q = udiv i64 %cur, 100
  %r = urem i64 %cur, 100
  %off = shl nuw i64 %r, 1
  %lp = getelementptr [200 x i8], ptr @g_digits200, i64 0, i64 %off
  %pair = load i16, ptr %lp, align 1
  %p2 = getelementptr i8, ptr %p, i64 -2
  store i16 %pair, ptr %p2, align 1
  %more = icmp uge i64 %q, 100
  br i1 %more, label %loop100, label %tail
tail:
  %rem = phi i64 [ %v, %entry ], [ %q, %loop100 ]
  %pt = phi ptr [ %end_ptr, %entry ], [ %p2, %loop100 ]
  %ge10 = icmp uge i64 %rem, 10
  br i1 %ge10, label %two_dig, label %one_dig
two_dig:
  %off2 = shl nuw i64 %rem, 1
  %lp2 = getelementptr [200 x i8], ptr @g_digits200, i64 0, i64 %off2
  %pair2 = load i16, ptr %lp2, align 1
  %pt2 = getelementptr i8, ptr %pt, i64 -2
  store i16 %pair2, ptr %pt2, align 1
  ret ptr %pt2
one_dig:
  %d8 = trunc i64 %rem to i8
  %ch = add i8 %d8, 48
  %pt1 = getelementptr i8, ptr %pt, i64 -1
  store i8 %ch, ptr %pt1, align 1
  ret ptr %pt1
}

define dso_local void @lml_fmt_u64(ptr captures(none) %buf, i64 %v) nounwind {
entry:
  %tmp = alloca [24 x i8], align 2
  %lt10 = icmp ult i64 %v, 10
  br i1 %lt10, label %fast1, label %format
fast1:
  %d = trunc i64 %v to i8
  %ch = add i8 %d, 48
  %r1 = call i32 @lml_buf_push_u8(ptr %buf, i8 %ch)
  ret void
format:
  %endp = getelementptr [24 x i8], ptr %tmp, i64 0, i64 24
  %startp = call ptr @fmt_u64_back(ptr %endp, i64 %v)
  %end_i = ptrtoaddr ptr %endp to i64
  %st_i = ptrtoaddr ptr %startp to i64
  %cnt64 = sub i64 %end_i, %st_i
  %cnt = trunc i64 %cnt64 to i32
  %pb = call i32 @lml_buf_push_bytes(ptr %buf, ptr %startp, i32 %cnt)
  ret void
}

define dso_local void @lml_fmt_i64(ptr captures(none) %buf, i64 %v) nounwind {
entry:
  %tmp = alloca [24 x i8], align 2
  %neg = icmp slt i64 %v, 0
  %nv = sub i64 0, %v
  %uv = select i1 %neg, i64 %nv, i64 %v
  %endp = getelementptr [24 x i8], ptr %tmp, i64 0, i64 24
  %p0 = call ptr @fmt_u64_back(ptr %endp, i64 %uv)
  br i1 %neg, label %add_sign, label %emit
add_sign:
  %pm = getelementptr i8, ptr %p0, i64 -1
  store i8 45, ptr %pm, align 1
  br label %emit
emit:
  %startp = phi ptr [ %p0, %entry ], [ %pm, %add_sign ]
  %end_i = ptrtoaddr ptr %endp to i64
  %st_i = ptrtoaddr ptr %startp to i64
  %cnt64 = sub i64 %end_i, %st_i
  %cnt = trunc i64 %cnt64 to i32
  %pb = call i32 @lml_buf_push_bytes(ptr %buf, ptr %startp, i32 %cnt)
  ret void
}

; Internal helper: writes exactly %digits zero-padded decimal digits of %val into %dst[0..digits).
define internal void @fmt_fixed_frac(ptr captures(none) %dst, i64 %val, i32 %digits) nounwind memory(argmem: write) {
entry:
  br label %floop
floop:
  %fi = phi i32 [ %digits, %entry ], [ %fi1, %floop ]
  %fcur = phi i64 [ %val, %entry ], [ %fq, %floop ]
  %fi1 = sub i32 %fi, 1
  %fq = udiv i64 %fcur, 10
  %fr = urem i64 %fcur, 10
  %fd = trunc i64 %fr to i8
  %fch = add i8 %fd, 48
  %fi64 = zext i32 %fi1 to i64
  %fp = getelementptr i8, ptr %dst, i64 %fi64
  store i8 %fch, ptr %fp, align 1
  %fmore = icmp sgt i32 %fi1, 0
  br i1 %fmore, label %floop, label %done
done:
  ret void
}

define dso_local void @lml_fmt_f64(ptr captures(none) %buf, double %v_in, i32 %prec_in) nounwind {
entry:
  %ftmp = alloca [16 x i8], align 1
  %is_nan = fcmp uno double %v_in, %v_in
  br i1 %is_nan, label %emit_nan, label %chk_neg
emit_nan:
  %rn = call i32 @lml_buf_push_cstr(ptr %buf, ptr @s_nan)
  ret void
chk_neg:
  %bits = bitcast double %v_in to i64
  %is_neg = icmp slt i64 %bits, 0
  br i1 %is_neg, label %emit_minus, label %chk_inf
emit_minus:
  %rm = call i32 @lml_buf_push_u8(ptr %buf, i8 45)
  br label %chk_inf
chk_inf:
  %av = call double @llvm.fabs.f64(double %v_in)
  %is_inf = fcmp oeq double %av, 0x7FF0000000000000
  br i1 %is_inf, label %emit_inf, label %format_fixed
emit_inf:
  %ri = call i32 @lml_buf_push_cstr(ptr %buf, ptr @s_inf)
  ret void
format_fixed:
  %p0 = icmp slt i32 %prec_in, 0
  %p_cl0 = select i1 %p0, i32 6, i32 %prec_in
  %p_hi = icmp sgt i32 %p_cl0, 12
  %prec = select i1 %p_hi, i32 12, i32 %p_cl0
  %p64 = zext i32 %prec to i64
  %sp = getelementptr [23 x double], ptr @g_pow10, i64 0, i64 %p64
  %scale = load double, ptr %sp, align 8
  ; Guard against fptoui UB for values >= 2^64 (1.8446744073709552e19);
  ; all doubles in [0, 2^64) format consistently in fixed-point honoring %prec.
  %huge = fcmp oge double %av, 0x43F0000000000000
  br i1 %huge, label %emit_sci, label %do_round
emit_sci:
  %p22 = getelementptr [23 x double], ptr @g_pow10, i64 0, i64 22
  %e22 = load double, ptr %p22, align 8
  br label %sci_big
sci_big:
  %svb = phi double [ %av, %emit_sci ], [ %svb1, %sci_big_step ]
  %seb = phi i64 [ 0, %emit_sci ], [ %seb1, %sci_big_step ]
  %sge22 = fcmp oge double %svb, %e22
  br i1 %sge22, label %sci_big_step, label %sci_loop
sci_big_step:
  %svb1 = fdiv double %svb, %e22
  %seb1 = add i64 %seb, 22
  br label %sci_big
sci_loop:
  %sv = phi double [ %svb, %sci_big ], [ %sv1, %sci_step ]
  %se = phi i64 [ %seb, %sci_big ], [ %se1, %sci_step ]
  %sge10 = fcmp oge double %sv, 10.0
  br i1 %sge10, label %sci_step, label %sci_done
sci_step:
  %sv1 = fdiv double %sv, 10.0
  %se1 = add i64 %se, 1
  br label %sci_loop
sci_done:
  %sip_fl = fptoui double %sv to i64
  %sfl = uitofp i64 %sip_fl to double
  %sfrac = fsub double %sv, %sfl
  %sfsc = fmul double %sfrac, %scale
  %sfsc_r = fadd double %sfsc, 0.5
  %sfint = fptoui double %sfsc_r to i64
  %sscale_i = fptoui double %scale to i64
  %scarry = icmp uge i64 %sfint, %sscale_i
  %sip1 = add i64 %sip_fl, 1
  %sip_r = select i1 %scarry, i64 %sip1, i64 %sip_fl
  %sfr_r = select i1 %scarry, i64 0, i64 %sfint
  ; Normalize carry from 9.99... -> 10.00... to 1.00...e+(se+1)
  %sov10 = icmp uge i64 %sip_r, 10
  %sip_fin = select i1 %sov10, i64 1, i64 %sip_r
  %sfr_fin = select i1 %sov10, i64 0, i64 %sfr_r
  %se_inc = add i64 %se, 1
  %se_fin = select i1 %sov10, i64 %se_inc, i64 %se
  br label %emit_digits
do_round:
  ; 0.0 <= av < 2^64 here, so fptoui -> uitofp is exact for all doubles in range
  %ip_fl = fptoui double %av to i64
  %fl = uitofp i64 %ip_fl to double
  %frac = fsub double %av, %fl
  %fsc = fmul double %frac, %scale
  %fsc_r = fadd double %fsc, 0.5
  %fint = fptoui double %fsc_r to i64
  %scale_i = fptoui double %scale to i64
  %carry = icmp uge i64 %fint, %scale_i
  %ip1 = add i64 %ip_fl, 1
  %ip_d = select i1 %carry, i64 %ip1, i64 %ip_fl
  %fr_d = select i1 %carry, i64 0, i64 %fint
  br label %emit_digits
emit_digits:
  %ip_emit = phi i64 [ %sip_fin, %sci_done ], [ %ip_d, %do_round ]
  %fr_emit = phi i64 [ %sfr_fin, %sci_done ], [ %fr_d, %do_round ]
  %is_sci = phi i1 [ true, %sci_done ], [ false, %do_round ]
  %se_out = phi i64 [ %se_fin, %sci_done ], [ 0, %do_round ]
  call void @lml_fmt_u64(ptr %buf, i64 %ip_emit)
  %has_p = icmp sgt i32 %prec, 0
  br i1 %has_p, label %emit_frac, label %chk_sci
emit_frac:
  %rd = call i32 @lml_buf_push_u8(ptr %buf, i8 46) ; '.'
  call void @fmt_fixed_frac(ptr %ftmp, i64 %fr_emit, i32 %prec)
  %pf = call i32 @lml_buf_push_bytes(ptr %buf, ptr %ftmp, i32 %prec)
  br label %chk_sci
chk_sci:
  br i1 %is_sci, label %emit_exp, label %done
emit_exp:
  %re1 = call i32 @lml_buf_push_u8(ptr %buf, i8 101) ; 'e'
  %re2 = call i32 @lml_buf_push_u8(ptr %buf, i8 43) ; '+'
  call void @lml_fmt_u64(ptr %buf, i64 %se_out)
  br label %done
done:
  ret void
}

define dso_local void @lml_fmt_f32(ptr captures(none) %buf, float %v, i32 %prec) nounwind {
entry:
  %d = fpext float %v to double
  call void @lml_fmt_f64(ptr %buf, double %d, i32 %prec)
  ret void
}

; ============================================================================
; Clean %.*g Formatter (Zero-CRT, pure-IR, no libm / lml/math dependency)
; Formats double into LmlByteBuf using C printf("%.*g") rules (prec in 1..15, <=0 -> 6).
; ============================================================================

define dso_local void @lml_fmt_g(ptr captures(none) %buf, double %v_in, i32 %prec_in) nounwind {
entry:
  %digs = alloca [32 x i8], align 1
  %is_nan = fcmp uno double %v_in, %v_in
  br i1 %is_nan, label %on_nan, label %chk_neg
on_nan:
  %rn = call i32 @lml_buf_push_cstr(ptr %buf, ptr @s_nan_l)
  ret void

chk_neg:
  %bits = bitcast double %v_in to i64
  %is_neg = icmp slt i64 %bits, 0
  %av = call double @llvm.fabs.f64(double %v_in)
  %is_z = fcmp oeq double %av, 0.0
  br i1 %is_z, label %on_zero, label %chk_sign
on_zero:
  br i1 %is_neg, label %z_minus, label %z_digit
z_minus:
  %zm = call i32 @lml_buf_push_u8(ptr %buf, i8 45)
  br label %z_digit
z_digit:
  %zd = call i32 @lml_buf_push_u8(ptr %buf, i8 48)
  ret void

chk_sign:
  br i1 %is_neg, label %emit_minus, label %chk_inf
emit_minus:
  %rm = call i32 @lml_buf_push_u8(ptr %buf, i8 45)
  br label %chk_inf
chk_inf:
  %is_inf = fcmp oeq double %av, 0x7FF0000000000000
  br i1 %is_inf, label %on_inf, label %compute_exp
on_inf:
  %ri = call i32 @lml_buf_push_cstr(ptr %buf, ptr @s_inf_l)
  ret void

compute_exp:
  %s_lo = icmp slt i32 %prec_in, 1
  %s0 = select i1 %s_lo, i32 6, i32 %prec_in
  %s_hi = icmp sgt i32 %s0, 15
  %sig = select i1 %s_hi, i32 15, i32 %s0
  %sm1 = sub nsw i32 %sig, 1

  ; Estimate floor(log10(av)) directly from IEEE-754 binary exponent (within +-1):
  ; log10(2) ~ 78913 / 262144 (exact to < 8e-7).
  %abits = and i64 %bits, 9223372036854775807
  %bexp64 = lshr i64 %abits, 52
  %is_sub = icmp eq i64 %bexp64, 0
  br i1 %is_sub, label %exp_sub, label %exp_norm
exp_sub:
  %lz = call i64 @llvm.ctlz.i64(i64 %abits, i1 true)
  %lz32 = trunc i64 %lz to i32
  %e2_s = sub nsw i32 -1011, %lz32
  br label %exp_have_e2
exp_norm:
  %bexp32 = trunc i64 %bexp64 to i32
  %e2_n = sub nsw i32 %bexp32, 1023
  br label %exp_have_e2
exp_have_e2:
  %e2 = phi i32 [ %e2_s, %exp_sub ], [ %e2_n, %exp_norm ]
  %e2_mul = mul nsw i32 %e2, 78913
  %exp0 = ashr i32 %e2_mul, 18

  %sig64 = zext i32 %sig to i64
  %p_sig_p = getelementptr [23 x double], ptr @g_pow10, i64 0, i64 %sig64
  %p_sig_d = load double, ptr %p_sig_p, align 8
  %p_sig = fptoui double %p_sig_d to i64
  %sm1_64 = zext i32 %sm1 to i64
  %p_sm1_p = getelementptr [23 x double], ptr @g_pow10, i64 0, i64 %sm1_64
  %p_sm1_d = load double, ptr %p_sm1_p, align 8
  %p_sm1 = fptoui double %p_sm1_d to i64

  %shift0 = sub nsw i32 %sm1, %exp0
  %scaled0 = call double @scale_pow10_unbounded(double %av, i32 %shift0)
  %too_hi = fcmp oge double %scaled0, %p_sig_d
  br i1 %too_hi, label %adj_hi, label %chk_lo
adj_hi:
  %exp_hi = add nsw i32 %exp0, 1
  %sh_hi = sub nsw i32 %sm1, %exp_hi
  %sc_hi = call double @scale_pow10_unbounded(double %av, i32 %sh_hi)
  br label %do_round
chk_lo:
  %too_lo = fcmp olt double %scaled0, %p_sm1_d
  br i1 %too_lo, label %adj_lo, label %do_round
adj_lo:
  %exp_lo = sub nsw i32 %exp0, 1
  %sh_lo = sub nsw i32 %sm1, %exp_lo
  %sc_lo = call double @scale_pow10_unbounded(double %av, i32 %sh_lo)
  br label %do_round

do_round:
  %scaled = phi double [ %sc_hi, %adj_hi ], [ %scaled0, %chk_lo ], [ %sc_lo, %adj_lo ]
  %exp_adj = phi i32 [ %exp_hi, %adj_hi ], [ %exp0, %chk_lo ], [ %exp_lo, %adj_lo ]
  ; Round half-to-even (exact: scaled < 10^15 < 2^52)
  %qi = fptoui double %scaled to i64
  %qd = uitofp i64 %qi to double
  %rem = fsub double %scaled, %qd
  %gt_h = fcmp ogt double %rem, 0.5
  %eq_h = fcmp oeq double %rem, 0.5
  %q_odd = and i64 %qi, 1
  %is_odd = icmp ne i64 %q_odd, 0
  %tie_up = and i1 %eq_h, %is_odd
  %up = or i1 %gt_h, %tie_up
  %up64 = zext i1 %up to i64
  %mant0 = add nuw i64 %qi, %up64
  %ovf = icmp uge i64 %mant0, %p_sig
  %exp_ovf = add nsw i32 %exp_adj, 1
  %mant = select i1 %ovf, i64 %p_sm1, i64 %mant0
  %exp = select i1 %ovf, i32 %exp_ovf, i32 %exp_adj

  call void @fmt_fixed_frac(ptr %digs, i64 %mant, i32 %sig)
  br label %trim_z

; Trim trailing zeros from digs[0..sig-1], leaving at least 1 digit
trim_z:
  %len_c = phi i32 [ %sig, %do_round ], [ %len_m1, %trim_chk ]
  %gt1 = icmp sgt i32 %len_c, 1
  br i1 %gt1, label %trim_chk, label %decide_fmt
trim_chk:
  %len_m1 = sub i32 %len_c, 1
  %lm64 = zext i32 %len_m1 to i64
  %tp = getelementptr [32 x i8], ptr %digs, i64 0, i64 %lm64
  %tc = load i8, ptr %tp, align 1
  %is48 = icmp eq i8 %tc, 48
  br i1 %is48, label %trim_z, label %decide_fmt

decide_fmt:
  %ndigs = phi i32 [ %len_c, %trim_z ], [ %len_c, %trim_chk ]
  %use_sci0 = icmp slt i32 %exp, -4
  %use_sci1 = icmp sge i32 %exp, %sig
  %use_sci = or i1 %use_sci0, %use_sci1
  br i1 %use_sci, label %fmt_sci, label %fmt_fixed

fmt_sci:
  %s0p = getelementptr [32 x i8], ptr %digs, i64 0, i64 0
  %s0c = load i8, ptr %s0p, align 1
  %ps0 = call i32 @lml_buf_push_u8(ptr %buf, i8 %s0c)
  %has_f = icmp sgt i32 %ndigs, 1
  br i1 %has_f, label %sci_frac, label %sci_exp
sci_frac:
  %pdot = call i32 @lml_buf_push_u8(ptr %buf, i8 46)
  %s1p = getelementptr [32 x i8], ptr %digs, i64 0, i64 1
  %flen = sub i32 %ndigs, 1
  %pf = call i32 @lml_buf_push_bytes(ptr %buf, ptr %s1p, i32 %flen)
  br label %sci_exp
sci_exp:
  %pe = call i32 @lml_buf_push_u8(ptr %buf, i8 101) ; 'e'
  %eneg = icmp slt i32 %exp, 0
  %esgn = select i1 %eneg, i8 45, i8 43
  %psgn = call i32 @lml_buf_push_u8(ptr %buf, i8 %esgn)
  %aexp0 = sub i32 0, %exp
  %aexp = select i1 %eneg, i32 %aexp0, i32 %exp
  %lt10 = icmp slt i32 %aexp, 10
  br i1 %lt10, label %sci_pad0, label %sci_ev
sci_pad0:
  %pz0 = call i32 @lml_buf_push_u8(ptr %buf, i8 48)
  br label %sci_ev
sci_ev:
  %ae64 = zext i32 %aexp to i64
  call void @lml_fmt_u64(ptr %buf, i64 %ae64)
  ret void

fmt_fixed:
  %exp_neg = icmp slt i32 %exp, 0
  br i1 %exp_neg, label %fix_lt1, label %fix_ge1

fix_lt1:
  %fz0 = call i32 @lml_buf_push_u8(ptr %buf, i8 48)
  %fdot = call i32 @lml_buf_push_u8(ptr %buf, i8 46)
  %nzeros0 = sub i32 -1, %exp
  %has_lz = icmp sgt i32 %nzeros0, 0
  br i1 %has_lz, label %lz_loop, label %lz_done
lz_loop:
  %lzi = phi i32 [ 0, %fix_lt1 ], [ %lzi1, %lz_loop ]
  %plz = call i32 @lml_buf_push_u8(ptr %buf, i8 48)
  %lzi1 = add i32 %lzi, 1
  %lzmore = icmp slt i32 %lzi1, %nzeros0
  br i1 %lzmore, label %lz_loop, label %lz_done
lz_done:
  %pfd = call i32 @lml_buf_push_bytes(ptr %buf, ptr %digs, i32 %ndigs)
  ret void

fix_ge1:
  %int_cnt = add i32 %exp, 1
  %all_int = icmp sge i32 %int_cnt, %ndigs
  br i1 %all_int, label %fix_int_only, label %fix_split
fix_int_only:
  %pi0 = call i32 @lml_buf_push_bytes(ptr %buf, ptr %digs, i32 %ndigs)
  %tz = sub i32 %int_cnt, %ndigs
  %has_tz = icmp sgt i32 %tz, 0
  br i1 %has_tz, label %tz_loop, label %fix_done
tz_loop:
  %tzi = phi i32 [ 0, %fix_int_only ], [ %tzi1, %tz_loop ]
  %ptz = call i32 @lml_buf_push_u8(ptr %buf, i8 48)
  %tzi1 = add i32 %tzi, 1
  %tzmore = icmp slt i32 %tzi1, %tz
  br i1 %tzmore, label %tz_loop, label %fix_done
fix_split:
  %ps1 = call i32 @lml_buf_push_bytes(ptr %buf, ptr %digs, i32 %int_cnt)
  %psdot = call i32 @lml_buf_push_u8(ptr %buf, i8 46)
  %ic64 = zext i32 %int_cnt to i64
  %fp_s = getelementptr [32 x i8], ptr %digs, i64 0, i64 %ic64
  %rem_f = sub i32 %ndigs, %int_cnt
  %ps2 = call i32 @lml_buf_push_bytes(ptr %buf, ptr %fp_s, i32 %rem_f)
  br label %fix_done
fix_done:
  ret void
}

; ============================================================================
; Exact Fixed-Point float32 Formatter (C printf("%.*f", digits, (double)v))
; Handles -0.0, +/-nan, +/-inf, IEEE round-half-to-even (digits in 0..12, <0 -> 6),
; and exact float32 integers >= 2^64 up to FLT_MAX via base-10^9 limbs.
; ============================================================================

define dso_local void @lml_fmt_f32_fixed(ptr captures(none) %buf, float %v, i32 %digits_in) nounwind {
entry:
  %ftmp = alloca [16 x i8], align 1
  %limbs = alloca [5 x i64], align 8
  %bits = bitcast float %v to i32
  %is_neg = icmp slt i32 %bits, 0
  br i1 %is_neg, label %emit_minus, label %chk_special

emit_minus:
  %pm = call i32 @lml_buf_push_u8(ptr %buf, i8 45)
  br label %chk_special

chk_special:
  %abs_bits = and i32 %bits, 2147483647
  %exp_s = lshr i32 %abs_bits, 23
  %is_spec = icmp eq i32 %exp_s, 255
  br i1 %is_spec, label %do_spec, label %clamp_dig

do_spec:
  %mant_s = and i32 %abs_bits, 8388607
  %is_nan = icmp ne i32 %mant_s, 0
  %sp = select i1 %is_nan, ptr @s_nan_l, ptr @s_inf_l
  %ps = call i32 @lml_buf_push_cstr(ptr %buf, ptr %sp)
  ret void

clamp_dig:
  %d_neg = icmp slt i32 %digits_in, 0
  %d0 = select i1 %d_neg, i32 6, i32 %digits_in
  %d_hi = icmp sgt i32 %d0, 12
  %digits = select i1 %d_hi, i32 12, i32 %d0
  %is_big = icmp uge i32 %exp_s, 191 ; |v| >= 2^64 (exact integer in float32)
  br i1 %is_big, label %fmt_big, label %fmt_small

fmt_small:
  %vd = fpext float %v to double
  %av = call double @llvm.fabs.f64(double %vd)
  ; 0 <= av < 2^64: fptoui -> uitofp is exact for all doubles in range.
  %ip0 = fptoui double %av to i64
  %fl = uitofp i64 %ip0 to double
  %frac = fsub double %av, %fl
  %is_d0 = icmp eq i32 %digits, 0
  br i1 %is_d0, label %fmt_small_d0, label %fmt_small_frac

fmt_small_d0:
  %gt_h0 = fcmp ogt double %frac, 0.5
  %eq_h0 = fcmp oeq double %frac, 0.5
  %ip_odd = and i64 %ip0, 1
  %is_odd0 = icmp ne i64 %ip_odd, 0
  %tie0 = and i1 %eq_h0, %is_odd0
  %up0 = or i1 %gt_h0, %tie0
  %up0_64 = zext i1 %up0 to i64
  %ip_r0 = add i64 %ip0, %up0_64
  call void @lml_fmt_u64(ptr %buf, i64 %ip_r0)
  ret void

fmt_small_frac:
  %d64 = zext i32 %digits to i64
  %scp = getelementptr [23 x double], ptr @g_pow10, i64 0, i64 %d64
  %scale = load double, ptr %scp, align 8
  %scaled = fmul double %frac, %scale
  %qi = fptoui double %scaled to i64
  %q = uitofp i64 %qi to double
  %r = fsub double %scaled, %q
  %gt_h = fcmp ogt double %r, 0.5
  %eq_h = fcmp oeq double %r, 0.5
  %q_odd = and i64 %qi, 1
  %is_odd = icmp ne i64 %q_odd, 0
  %tie_up = and i1 %eq_h, %is_odd
  %up = or i1 %gt_h, %tie_up
  %up64 = zext i1 %up to i64
  %fint0 = add nuw i64 %qi, %up64
  %scale_i = fptoui double %scale to i64
  %carry = icmp uge i64 %fint0, %scale_i
  %ip1 = add i64 %ip0, 1
  %ip = select i1 %carry, i64 %ip1, i64 %ip0
  %fint = select i1 %carry, i64 0, i64 %fint0
  call void @lml_fmt_u64(ptr %buf, i64 %ip)
  %pd = call i32 @lml_buf_push_u8(ptr %buf, i8 46)
  call void @fmt_fixed_frac(ptr %ftmp, i64 %fint, i32 %digits)
  %pf = call i32 @lml_buf_push_bytes(ptr %buf, ptr %ftmp, i32 %digits)
  ret void

fmt_big:
  ; Exact float32 integer = mant * 2^shift, mant in [2^23, 2^24), shift in [41, 104].
  ; Compute exact decimal via 5 base-10^9 limbs (capacity 10^45 > FLT_MAX ~ 3.4e38).
  %mant0 = and i32 %abs_bits, 8388607
  %mant = or i32 %mant0, 8388608
  %mant64 = zext i32 %mant to i64
  %shift = sub i32 %exp_s, 150
  %l0p = getelementptr [5 x i64], ptr %limbs, i64 0, i64 0
  %l1p = getelementptr [5 x i64], ptr %limbs, i64 0, i64 1
  %l2p = getelementptr [5 x i64], ptr %limbs, i64 0, i64 2
  %l3p = getelementptr [5 x i64], ptr %limbs, i64 0, i64 3
  %l4p = getelementptr [5 x i64], ptr %limbs, i64 0, i64 4
  store i64 %mant64, ptr %l0p, align 8
  store i64 0, ptr %l1p, align 8
  store i64 0, ptr %l2p, align 8
  store i64 0, ptr %l3p, align 8
  store i64 0, ptr %l4p, align 8
  br label %sh_loop

sh_loop:
  %si = phi i32 [ 0, %fmt_big ], [ %si1, %sh_next ]
  %sdone = icmp sge i32 %si, %shift
  br i1 %sdone, label %top_loop, label %dbl_loop

dbl_loop:
  %ki = phi i64 [ 0, %sh_loop ], [ %ki1, %dbl_loop ]
  %dc = phi i64 [ 0, %sh_loop ], [ %dc1, %dbl_loop ]
  %lkp = getelementptr [5 x i64], ptr %limbs, i64 0, i64 %ki
  %lk = load i64, ptr %lkp, align 8
  %lk2 = shl i64 %lk, 1
  %lv = add i64 %lk2, %dc
  %ge_b = icmp uge i64 %lv, 1000000000
  %lv_s = sub i64 %lv, 1000000000
  %lv_n = select i1 %ge_b, i64 %lv_s, i64 %lv
  store i64 %lv_n, ptr %lkp, align 8
  %dc1 = zext i1 %ge_b to i64
  %ki1 = add nuw i64 %ki, 1
  %kmore = icmp slt i64 %ki1, 5
  br i1 %kmore, label %dbl_loop, label %sh_next

sh_next:
  %si1 = add i32 %si, 1
  br label %sh_loop

top_loop:
  %ti = phi i64 [ 4, %sh_loop ], [ %ti1, %top_step ]
  %tp = getelementptr [5 x i64], ptr %limbs, i64 0, i64 %ti
  %tv = load i64, ptr %tp, align 8
  %t_nz = icmp ne i64 %tv, 0
  %t_is0 = icmp eq i64 %ti, 0
  %t_stop = or i1 %t_nz, %t_is0
  br i1 %t_stop, label %emit_top, label %top_step

top_step:
  %ti1 = sub i64 %ti, 1
  br label %top_loop

emit_top:
  call void @lml_fmt_u64(ptr %buf, i64 %tv)
  br label %emit_low_loop

emit_low_loop:
  %li = phi i64 [ %ti, %emit_top ], [ %li1, %d9_push ]
  %li_done = icmp sle i64 %li, 0
  br i1 %li_done, label %emit_big_tail, label %d9_push

d9_push:
  %li1 = sub i64 %li, 1
  %lip = getelementptr [5 x i64], ptr %limbs, i64 0, i64 %li1
  %liv = load i64, ptr %lip, align 8
  call void @fmt_fixed_frac(ptr %ftmp, i64 %liv, i32 9)
  %pd9 = call i32 @lml_buf_push_bytes(ptr %buf, ptr %ftmp, i32 9)
  br label %emit_low_loop

emit_big_tail:
  %has_d = icmp sgt i32 %digits, 0
  br i1 %has_d, label %big_dot, label %big_done
big_dot:
  %pbd = call i32 @lml_buf_push_u8(ptr %buf, i8 46)
  %pbz = call i32 @lml_buf_push_bytes(ptr %buf, ptr @s_zeros12, i32 %digits)
  br label %big_done
big_done:
  ret void
}
