; lml/core (fmt) -- Portable Zero-CRT integer & floating-point parsing and formatting.

%struct.LmlByteBuf = type { ptr, i32, i32 }

declare i32 @lml_buf_push_u8(ptr, i8)
declare i32 @lml_buf_push_cstr(ptr, ptr)
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare double @llvm.fabs.f64(double)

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

@s_nan = private unnamed_addr constant [4 x i8] c"NaN\00", align 1
@s_inf = private unnamed_addr constant [4 x i8] c"Inf\00", align 1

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

define internal double @scale_pow10(double %v, i32 %exp10) nounwind memory(none) {
entry:
  %is_z = fcmp oeq double %v, 0.0
  %e_z = icmp eq i32 %exp10, 0
  %skip = or i1 %is_z, %e_z
  br i1 %skip, label %ret_v, label %chk_bounds
ret_v:
  ret double %v
chk_bounds:
  %under = icmp slt i32 %exp10, -360
  br i1 %under, label %ret_zero, label %chk_over
ret_zero:
  ret double 0.0
chk_over:
  %over = icmp sgt i32 %exp10, 310
  br i1 %over, label %ret_inf, label %prep
ret_inf:
  ret double 0x7FF0000000000000
prep:
  %neg = icmp slt i32 %exp10, 0
  %ae = sub i32 0, %exp10
  %rem0 = select i1 %neg, i32 %ae, i32 %exp10
  ; Apply remainder (rem0 % 22) first so negative scaling stays in normal IEEE-754
  ; range until the final / 1e22 step, preserving subnormals down to 5e-324.
  %first = urem i32 %rem0, 22
  %has_first = icmp ne i32 %first, 0
  br i1 %has_first, label %do_first, label %loop_pre
do_first:
  %f64 = zext i32 %first to i64
  %fp = getelementptr [23 x double], ptr @g_pow10, i64 0, i64 %f64
  %fac0 = load double, ptr %fp, align 8
  %mul0 = fmul double %v, %fac0
  %div0 = fdiv double %v, %fac0
  %cur0 = select i1 %neg, double %div0, double %mul0
  %rem1 = sub i32 %rem0, %first
  br label %loop_pre
loop_pre:
  %cur_init = phi double [ %v, %prep ], [ %cur0, %do_first ]
  %rem_init = phi i32 [ %rem0, %prep ], [ %rem1, %do_first ]
  %p22 = getelementptr [23 x double], ptr @g_pow10, i64 0, i64 22
  %fac22 = load double, ptr %p22, align 8
  br label %loop
loop:
  %cur = phi double [ %cur_init, %loop_pre ], [ %cur_n, %step ]
  %rem = phi i32 [ %rem_init, %loop_pre ], [ %rem_n, %step ]
  %done = icmp sle i32 %rem, 0
  br i1 %done, label %ret_cur, label %step
step:
  %mul_v = fmul double %cur, %fac22
  %div_v = fdiv double %cur, %fac22
  %cur_n = select i1 %neg, double %div_v, double %mul_v
  %rem_n = sub i32 %rem, 22
  br label %loop
ret_cur:
  ret double %cur
}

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
  br i1 %at_end1, label %ret0, label %chk_special

chk_special:
  %ps0 = getelementptr i8, ptr %s, i64 %i_start
  %cs0 = load i8, ptr %ps0, align 1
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
  br i1 %is_i, label %try_inf_1, label %int_loop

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

; Parse integer part (up to 19 significant digits in u64, excess increments exp10)
int_loop:
  %ii = phi i64 [ %i_start, %chk_inf_0 ], [ %ii_n, %int_step ]
  %mant_i = phi i64 [ 0, %chk_inf_0 ], [ %mant_i1, %int_step ]
  %sig_i = phi i32 [ 0, %chk_inf_0 ], [ %sig_i1, %int_step ]
  %exp_i = phi i32 [ 0, %chk_inf_0 ], [ %exp_i1, %int_step ]
  %nd_i = phi i64 [ 0, %chk_inf_0 ], [ %nd_i1, %int_step ]
  %has_ci = icmp slt i64 %ii, %len
  br i1 %has_ci, label %int_read, label %chk_exp
int_read:
  %pi = getelementptr i8, ptr %s, i64 %ii
  %ci = load i8, ptr %pi, align 1
  %di = sub i8 %ci, 48
  %is_di = icmp ule i8 %di, 9
  br i1 %is_di, label %int_step, label %chk_dot
int_step:
  %nd_i1 = add i64 %nd_i, 1
  %is_lead_z = icmp eq i64 %mant_i, 0
  %d_is_z = icmp eq i8 %di, 0
  %skip_z = and i1 %is_lead_z, %d_is_z
  %can_add = icmp slt i32 %sig_i, 19
  %di64 = zext i8 %di to i64
  %m10 = mul i64 %mant_i, 10
  %m_add = add i64 %m10, %di64
  %want_add = xor i1 %skip_z, true
  %take_add = and i1 %can_add, %want_add
  %mant_i1 = select i1 %take_add, i64 %m_add, i64 %mant_i
  %s_inc = add i32 %sig_i, 1
  %sig_i1 = select i1 %take_add, i32 %s_inc, i32 %sig_i
  %e_can = icmp slt i32 %exp_i, 1000000
  %e_inc = add i32 %exp_i, 1
  %overflow_d = xor i1 %can_add, true
  %do_e_inc = and i1 %overflow_d, %e_can
  %exp_i1 = select i1 %do_e_inc, i32 %e_inc, i32 %exp_i
  %ii_n = add i64 %ii, 1
  br label %int_loop

chk_dot:
  %is_dot = icmp eq i8 %ci, 46 ; '.'
  br i1 %is_dot, label %frac_start, label %chk_exp
frac_start:
  %if0 = add i64 %ii, 1
  br label %frac_loop
frac_loop:
  %if = phi i64 [ %if0, %frac_start ], [ %if_n, %frac_step ]
  %mant_f = phi i64 [ %mant_i, %frac_start ], [ %mant_f1, %frac_step ]
  %sig_f = phi i32 [ %sig_i, %frac_start ], [ %sig_f1, %frac_step ]
  %exp_f = phi i32 [ %exp_i, %frac_start ], [ %exp_f1, %frac_step ]
  %nd_f = phi i64 [ %nd_i, %frac_start ], [ %nd_f1, %frac_step ]
  %has_cf = icmp slt i64 %if, %len
  br i1 %has_cf, label %frac_read, label %chk_exp
frac_read:
  %pf = getelementptr i8, ptr %s, i64 %if
  %cf = load i8, ptr %pf, align 1
  %df = sub i8 %cf, 48
  %is_df = icmp ule i8 %df, 9
  br i1 %is_df, label %frac_step, label %chk_exp
frac_step:
  %nd_f1 = add i64 %nd_f, 1
  %can_f = icmp slt i32 %sig_f, 19
  %is_lz_f = icmp eq i64 %mant_f, 0
  %df_z = icmp eq i8 %df, 0
  %skip_lz_f = and i1 %is_lz_f, %df_z
  %df64 = zext i8 %df to i64
  %mf10 = mul i64 %mant_f, 10
  %mf_add = add i64 %mf10, %df64
  %not_skip = xor i1 %skip_lz_f, true
  %take_f = and i1 %can_f, %not_skip
  %mant_f1 = select i1 %take_f, i64 %mf_add, i64 %mant_f
  %sf_inc = add i32 %sig_f, 1
  %sig_f1 = select i1 %take_f, i32 %sf_inc, i32 %sig_f
  %ef_can = icmp sgt i32 %exp_f, -1000000
  %ef_dec = sub i32 %exp_f, 1
  %dec_e0 = or i1 %take_f, %skip_lz_f
  %dec_e = and i1 %dec_e0, %ef_can
  %exp_f1 = select i1 %dec_e, i32 %ef_dec, i32 %exp_f
  %if_n = add i64 %if, 1
  br label %frac_loop

chk_exp:
  %ie0 = phi i64 [ %ii, %int_loop ], [ %ii, %chk_dot ], [ %if, %frac_loop ], [ %if, %frac_read ]
  %mant_e = phi i64 [ %mant_i, %int_loop ], [ %mant_i, %chk_dot ], [ %mant_f, %frac_loop ], [ %mant_f, %frac_read ]
  %exp_e = phi i32 [ %exp_i, %int_loop ], [ %exp_i, %chk_dot ], [ %exp_f, %frac_loop ], [ %exp_f, %frac_read ]
  %nd_tot = phi i64 [ %nd_i, %int_loop ], [ %nd_i, %chk_dot ], [ %nd_f, %frac_loop ], [ %nd_f, %frac_read ]
  %has_d = icmp sgt i64 %nd_tot, 0
  br i1 %has_d, label %chk_e_bounds, label %ret0
chk_e_bounds:
  %has_ce = icmp slt i64 %ie0, %len
  br i1 %has_ce, label %chk_e_char, label %build_val
chk_e_char:
  %pe0 = getelementptr i8, ptr %s, i64 %ie0
  %ce = load i8, ptr %pe0, align 1
  %is_e1 = icmp eq i8 %ce, 101 ; 'e'
  %is_e2 = icmp eq i8 %ce, 69  ; 'E'
  %is_e = or i1 %is_e1, %is_e2
  br i1 %is_e, label %parse_exp, label %build_val
parse_exp:
  %ie1 = add i64 %ie0, 1
  %has_es = icmp slt i64 %ie1, %len
  br i1 %has_es, label %parse_exp_sign, label %build_val
parse_exp_sign:
  %pe1 = getelementptr i8, ptr %s, i64 %ie1
  %ces = load i8, ptr %pe1, align 1
  %eneg = icmp eq i8 %ces, 45
  %epos = icmp eq i8 %ces, 43
  %ehas_s = or i1 %eneg, %epos
  %ie2 = add i64 %ie1, 1
  %ie_d = select i1 %ehas_s, i64 %ie2, i64 %ie1
  br label %exp_loop
exp_loop:
  %iex = phi i64 [ %ie_d, %parse_exp_sign ], [ %iex_n, %exp_step ]
  %ev = phi i32 [ 0, %parse_exp_sign ], [ %ev1, %exp_step ]
  %end_d = phi i64 [ 0, %parse_exp_sign ], [ %end_d1, %exp_step ]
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
  %end_d1 = add i64 %end_d, 1
  %iex_n = add i64 %iex, 1
  br label %exp_loop
exp_done:
  %has_ed = icmp sgt i64 %end_d, 0
  %ev_neg = sub i32 0, %ev
  %ev_s = select i1 %eneg, i32 %ev_neg, i32 %ev
  %exp_sum = add i32 %exp_e, %ev_s
  %ie_fin = select i1 %has_ed, i64 %iex, i64 %ie0
  %exp_fin = select i1 %has_ed, i32 %exp_sum, i32 %exp_e
  br label %build_val

build_val:
  %end_idx_f = phi i64 [ %ie0, %chk_e_bounds ], [ %ie0, %chk_e_char ], [ %ie0, %parse_exp ], [ %ie_fin, %exp_done ]
  %exp_tot = phi i32 [ %exp_e, %chk_e_bounds ], [ %exp_e, %chk_e_char ], [ %exp_e, %parse_exp ], [ %exp_fin, %exp_done ]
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

define dso_local i32 @lml_parse_f64(ptr %s, ptr captures(address_is_null) %out_end, ptr captures(address_is_null) %out_val) nounwind memory(argmem: readwrite) {
entry:
  %r = call i32 @lml_parse_f64_n(ptr %s, i64 9223372036854775807, ptr %out_end, ptr %out_val)
  ret i32 %r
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
; Formatting into LmlByteBuf
; ============================================================================

define dso_local void @lml_fmt_u64(ptr captures(none) %buf, i64 %v) nounwind {
entry:
  %tmp = alloca [24 x i8], align 1
  %is_z = icmp eq i64 %v, 0
  br i1 %is_z, label %emit_z, label %loop
emit_z:
  %z = call i32 @lml_buf_push_u8(ptr %buf, i8 48)
  ret void
loop:
  %cur = phi i64 [ %v, %entry ], [ %q, %loop ]
  %n = phi i32 [ 0, %entry ], [ %n1, %loop ]
  %q = udiv i64 %cur, 10
  %r = urem i64 %cur, 10
  %d = trunc i64 %r to i8
  %ch = add i8 %d, 48
  %n64 = zext i32 %n to i64
  %tp = getelementptr [24 x i8], ptr %tmp, i64 0, i64 %n64
  store i8 %ch, ptr %tp, align 1
  %n1 = add i32 %n, 1
  %more = icmp ne i64 %q, 0
  br i1 %more, label %loop, label %rev
rev:
  %i = phi i32 [ %n1, %loop ], [ %i1, %rev ]
  %i1 = sub i32 %i, 1
  %i64 = zext i32 %i1 to i64
  %rp = getelementptr [24 x i8], ptr %tmp, i64 0, i64 %i64
  %rc = load i8, ptr %rp, align 1
  %pb = call i32 @lml_buf_push_u8(ptr %buf, i8 %rc)
  %rmore = icmp sgt i32 %i1, 0
  br i1 %rmore, label %rev, label %done
done:
  ret void
}

define dso_local void @lml_fmt_i64(ptr captures(none) %buf, i64 %v) nounwind {
entry:
  %neg = icmp slt i64 %v, 0
  br i1 %neg, label %do_neg, label %do_pos
do_neg:
  %m = call i32 @lml_buf_push_u8(ptr %buf, i8 45)
  %uv = sub i64 0, %v
  call void @lml_fmt_u64(ptr %buf, i64 %uv)
  ret void
do_pos:
  call void @lml_fmt_u64(ptr %buf, i64 %v)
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
  %big = fcmp oge double %av, 1000000000000.0
  br i1 %big, label %emit_big, label %do_round
emit_big:
  ; Guard against fptoui UB for values >= 2^64 (1.8446744073709552e19)
  %huge = fcmp oge double %av, 0x43F0000000000000
  br i1 %huge, label %emit_sci, label %emit_big_u64
emit_big_u64:
  %ip_b = fptoui double %av to i64
  call void @lml_fmt_u64(ptr %buf, i64 %ip_b)
  ret void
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
  ; 0.0 <= av < 1e12 here, so trunc/floor is exact via fptoui -> uitofp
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
  br label %floop
floop:
  %fi = phi i32 [ %prec, %emit_frac ], [ %fi1, %floop ]
  %fcur = phi i64 [ %fr_emit, %emit_frac ], [ %fq, %floop ]
  %fi1 = sub i32 %fi, 1
  %fq = udiv i64 %fcur, 10
  %fr = urem i64 %fcur, 10
  %fd = trunc i64 %fr to i8
  %fch = add i8 %fd, 48
  %fi64 = zext i32 %fi1 to i64
  %fp = getelementptr [16 x i8], ptr %ftmp, i64 0, i64 %fi64
  store i8 %fch, ptr %fp, align 1
  %fmore = icmp sgt i32 %fi1, 0
  br i1 %fmore, label %floop, label %fpush
fpush:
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
