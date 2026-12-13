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

define internal ptr @skip_ws(ptr %p0) nounwind readonly {
entry:
  br label %loop
loop:
  %p = phi ptr [ %p0, %entry ], [ %p1, %adv ]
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
  %p1 = getelementptr i8, ptr %p, i64 1
  br label %loop
done:
  ret ptr %p
}

define dso_local i32 @lml_parse_i64(ptr %s, ptr %out_end, ptr %out_val) nounwind {
entry:
  %p0 = call ptr @skip_ws(ptr %s)
  %c0 = load i8, ptr %p0, align 1
  %is_neg = icmp eq i8 %c0, 45 ; '-'
  %is_pos = icmp eq i8 %c0, 43 ; '+'
  %has_sgn = or i1 %is_neg, %is_pos
  %p1 = getelementptr i8, ptr %p0, i64 1
  %p_dig = select i1 %has_sgn, ptr %p1, ptr %p0
  br label %loop
loop:
  %p = phi ptr [ %p_dig, %entry ], [ %pn, %step ]
  %acc = phi i64 [ 0, %entry ], [ %acc1, %step ]
  %nd = phi i32 [ 0, %entry ], [ %nd1, %step ]
  %ch = load i8, ptr %p, align 1
  %d0 = sub i8 %ch, 48
  %is_dig = icmp ule i8 %d0, 9
  br i1 %is_dig, label %step, label %finish
step:
  %d64 = zext i8 %d0 to i64
  %a10 = mul i64 %acc, 10
  %acc1 = add i64 %a10, %d64
  %nd1 = add i32 %nd, 1
  %pn = getelementptr i8, ptr %p, i64 1
  br label %loop
finish:
  %ok = icmp sgt i32 %nd, 0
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
  store ptr %p, ptr %out_end, align 8
  br label %ret1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

define internal double @scale_pow10(double %v, i32 %exp10) nounwind memory(none) {
entry:
  %is_z = fcmp oeq double %v, 0.0
  %e_z = icmp eq i32 %exp10, 0
  %skip = or i1 %is_z, %e_z
  br i1 %skip, label %ret_v, label %chk_sgn
ret_v:
  ret double %v
chk_sgn:
  %neg = icmp slt i32 %exp10, 0
  %ae = sub i32 0, %exp10
  %rem0 = select i1 %neg, i32 %ae, i32 %exp10
  %too_big = icmp sgt i32 %rem0, 340
  br i1 %too_big, label %sat, label %loop
sat:
  %sr = select i1 %neg, double 0.0, double 0x7FF0000000000000
  ret double %sr
loop:
  %cur = phi double [ %v, %chk_sgn ], [ %cur_n, %step ]
  %rem = phi i32 [ %rem0, %chk_sgn ], [ %rem_n, %step ]
  %done = icmp sle i32 %rem, 0
  br i1 %done, label %ret_cur, label %step
step:
  %gt22 = icmp sgt i32 %rem, 22
  %take = select i1 %gt22, i32 22, i32 %rem
  %t64 = zext i32 %take to i64
  %tp = getelementptr [23 x double], ptr @g_pow10, i64 0, i64 %t64
  %fac = load double, ptr %tp, align 8
  %mul_v = fmul double %cur, %fac
  %div_v = fdiv double %cur, %fac
  %cur_n = select i1 %neg, double %div_v, double %mul_v
  %rem_n = sub i32 %rem, %take
  br label %loop
ret_cur:
  ret double %cur
}

define dso_local i32 @lml_parse_f64(ptr %s, ptr %out_end, ptr %out_val) nounwind {
entry:
  %p0 = call ptr @skip_ws(ptr %s)
  %c0 = load i8, ptr %p0, align 1
  %is_neg = icmp eq i8 %c0, 45
  %is_pos = icmp eq i8 %c0, 43
  %has_sgn = or i1 %is_neg, %is_pos
  %p1 = getelementptr i8, ptr %p0, i64 1
  %p_start = select i1 %has_sgn, ptr %p1, ptr %p0
  ; Parse integer part (up to 18 significant digits in u64, excess increments exp10)
  br label %int_loop
int_loop:
  %pi = phi ptr [ %p_start, %entry ], [ %pi_n, %int_step ]
  %mant_i = phi i64 [ 0, %entry ], [ %mant_i1, %int_step ]
  %sig_i = phi i32 [ 0, %entry ], [ %sig_i1, %int_step ]
  %exp_i = phi i32 [ 0, %entry ], [ %exp_i1, %int_step ]
  %nd_i = phi i32 [ 0, %entry ], [ %nd_i1, %int_step ]
  %ci = load i8, ptr %pi, align 1
  %di = sub i8 %ci, 48
  %is_di = icmp ule i8 %di, 9
  br i1 %is_di, label %int_step, label %chk_dot
int_step:
  %nd_i1 = add i32 %nd_i, 1
  %is_lead_z = icmp eq i64 %mant_i, 0
  %d_is_z = icmp eq i8 %di, 0
  %skip_z = and i1 %is_lead_z, %d_is_z
  %can_add = icmp slt i32 %sig_i, 18
  %di64 = zext i8 %di to i64
  %m10 = mul i64 %mant_i, 10
  %m_add = add i64 %m10, %di64
  %do_add = and i1 %can_add, true
  %want_add = xor i1 %skip_z, true
  %take_add = and i1 %do_add, %want_add
  %mant_i1 = select i1 %take_add, i64 %m_add, i64 %mant_i
  %s_inc = add i32 %sig_i, 1
  %sig_i1 = select i1 %take_add, i32 %s_inc, i32 %sig_i
  %e_inc = add i32 %exp_i, 1
  %overflow_d = xor i1 %can_add, true
  %exp_i1 = select i1 %overflow_d, i32 %e_inc, i32 %exp_i
  %pi_n = getelementptr i8, ptr %pi, i64 1
  br label %int_loop

chk_dot:
  %is_dot = icmp eq i8 %ci, 46 ; '.'
  br i1 %is_dot, label %frac_start, label %chk_exp
frac_start:
  %pf0 = getelementptr i8, ptr %pi, i64 1
  br label %frac_loop
frac_loop:
  %pf = phi ptr [ %pf0, %frac_start ], [ %pf_n, %frac_step ]
  %mant_f = phi i64 [ %mant_i, %frac_start ], [ %mant_f1, %frac_step ]
  %sig_f = phi i32 [ %sig_i, %frac_start ], [ %sig_f1, %frac_step ]
  %exp_f = phi i32 [ %exp_i, %frac_start ], [ %exp_f1, %frac_step ]
  %nd_f = phi i32 [ %nd_i, %frac_start ], [ %nd_f1, %frac_step ]
  %cf = load i8, ptr %pf, align 1
  %df = sub i8 %cf, 48
  %is_df = icmp ule i8 %df, 9
  br i1 %is_df, label %frac_step, label %chk_exp
frac_step:
  %nd_f1 = add i32 %nd_f, 1
  %can_f = icmp slt i32 %sig_f, 18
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
  %ef_dec = sub i32 %exp_f, 1
  %dec_e = or i1 %take_f, %skip_lz_f
  %exp_f1 = select i1 %dec_e, i32 %ef_dec, i32 %exp_f
  %pf_n = getelementptr i8, ptr %pf, i64 1
  br label %frac_loop

chk_exp:
  %pe0 = phi ptr [ %pi, %chk_dot ], [ %pf, %frac_loop ]
  %mant_e = phi i64 [ %mant_i, %chk_dot ], [ %mant_f, %frac_loop ]
  %exp_e = phi i32 [ %exp_i, %chk_dot ], [ %exp_f, %frac_loop ]
  %nd_tot = phi i32 [ %nd_i, %chk_dot ], [ %nd_f, %frac_loop ]
  %has_d = icmp sgt i32 %nd_tot, 0
  br i1 %has_d, label %chk_e_char, label %ret0
chk_e_char:
  %ce = load i8, ptr %pe0, align 1
  %is_e1 = icmp eq i8 %ce, 101 ; 'e'
  %is_e2 = icmp eq i8 %ce, 69  ; 'E'
  %is_e = or i1 %is_e1, %is_e2
  br i1 %is_e, label %parse_exp, label %build_val
parse_exp:
  %pe1 = getelementptr i8, ptr %pe0, i64 1
  %ces = load i8, ptr %pe1, align 1
  %eneg = icmp eq i8 %ces, 45
  %epos = icmp eq i8 %ces, 43
  %ehas_s = or i1 %eneg, %epos
  %pe2 = getelementptr i8, ptr %pe1, i64 1
  %pe_d = select i1 %ehas_s, ptr %pe2, ptr %pe1
  br label %exp_loop
exp_loop:
  %pex = phi ptr [ %pe_d, %parse_exp ], [ %pex_n, %exp_step ]
  %ev = phi i32 [ 0, %parse_exp ], [ %ev1, %exp_step ]
  %end_d = phi i32 [ 0, %parse_exp ], [ %end_d1, %exp_step ]
  %cex = load i8, ptr %pex, align 1
  %dex = sub i8 %cex, 48
  %is_dex = icmp ule i8 %dex, 9
  br i1 %is_dex, label %exp_step, label %exp_done
exp_step:
  %dex32 = zext i8 %dex to i32
  %ev_clamp = icmp slt i32 %ev, 10000
  %ev10 = mul i32 %ev, 10
  %ev_a = add i32 %ev10, %dex32
  %ev1 = select i1 %ev_clamp, i32 %ev_a, i32 %ev
  %end_d1 = add i32 %end_d, 1
  %pex_n = getelementptr i8, ptr %pex, i64 1
  br label %exp_loop
exp_done:
  %has_ed = icmp sgt i32 %end_d, 0
  %ev_neg = sub i32 0, %ev
  %ev_s = select i1 %eneg, i32 %ev_neg, i32 %ev
  %exp_sum = add i32 %exp_e, %ev_s
  %pe_fin = select i1 %has_ed, ptr %pex, ptr %pe0
  %exp_fin = select i1 %has_ed, i32 %exp_sum, i32 %exp_e
  br label %build_val

build_val:
  %p_end = phi ptr [ %pe0, %chk_e_char ], [ %pe_fin, %exp_done ]
  %exp_tot = phi i32 [ %exp_e, %chk_e_char ], [ %exp_fin, %exp_done ]
  %md = uitofp i64 %mant_e to double
  %scaled = call double @scale_pow10(double %md, i32 %exp_tot)
  %nscaled = fneg double %scaled
  %val = select i1 %is_neg, double %nscaled, double %scaled
  %has_ov = icmp ne ptr %out_val, null
  br i1 %has_ov, label %st_v, label %chk_oe
st_v:
  store double %val, ptr %out_val, align 8
  br label %chk_oe
chk_oe:
  %has_oe = icmp ne ptr %out_end, null
  br i1 %has_oe, label %st_e, label %ret1
st_e:
  store ptr %p_end, ptr %out_end, align 8
  br label %ret1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

define dso_local i32 @lml_parse_f32(ptr %s, ptr %out_end, ptr %out_val) nounwind {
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

define dso_local void @lml_fmt_u64(ptr %buf, i64 %v) nounwind {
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

define dso_local void @lml_fmt_i64(ptr %buf, i64 %v) nounwind {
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

define dso_local void @lml_fmt_f64(ptr %buf, double %v_in, i32 %prec_in) nounwind {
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
  br label %sci_loop
sci_loop:
  %sv = phi double [ %av, %emit_sci ], [ %sv1, %sci_step ]
  %se = phi i64 [ 0, %emit_sci ], [ %se1, %sci_step ]
  %sge10 = fcmp oge double %sv, 10.0
  br i1 %sge10, label %sci_step, label %sci_done
sci_step:
  %sv1 = fmul double %sv, 0x3FB999999999999A ; 0.1
  %se1 = add i64 %se, 1
  br label %sci_loop
sci_done:
  call void @lml_fmt_f64(ptr %buf, double %sv, i32 %prec)
  %re1 = call i32 @lml_buf_push_u8(ptr %buf, i8 101) ; 'e'
  %re2 = call i32 @lml_buf_push_u8(ptr %buf, i8 43) ; '+'
  call void @lml_fmt_u64(ptr %buf, i64 %se)
  ret void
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
  %ip0 = fptoui double %fl to i64
  %ip1 = add i64 %ip0, 1
  %ip = select i1 %carry, i64 %ip1, i64 %ip0
  %fr_fin = select i1 %carry, i64 0, i64 %fint
  call void @lml_fmt_u64(ptr %buf, i64 %ip)
  %has_p = icmp sgt i32 %prec, 0
  br i1 %has_p, label %emit_frac, label %done
emit_frac:
  %rd = call i32 @lml_buf_push_u8(ptr %buf, i8 46) ; '.'
  br label %floop
floop:
  %fi = phi i32 [ %prec, %emit_frac ], [ %fi1, %floop ]
  %fcur = phi i64 [ %fr_fin, %emit_frac ], [ %fq, %floop ]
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
  br label %done
done:
  ret void
}

define dso_local void @lml_fmt_f32(ptr %buf, float %v, i32 %prec) nounwind {
entry:
  %d = fpext float %v to double
  call void @lml_fmt_f64(ptr %buf, double %d, i32 %prec)
  ret void
}
