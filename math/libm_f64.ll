; lml/math (libm_f64.ll) -- Zero-CRT IEEE-754 double-precision math library.
; Pure LLVM IR, zero libm dependencies. Hardware intrinsics used only for
; sqrt/fabs/fma/floor/ceil/trunc/rint (no @llvm.sin/cos/exp/log/pow).

declare double @llvm.sqrt.f64(double)
declare double @llvm.fabs.f64(double)
declare double @llvm.fmuladd.f64(double, double, double)
declare double @llvm.copysign.f64(double, double)
declare i64 @llvm.ctlz.i64(i64, i1)
declare i64 @llvm.cttz.i64(i64, i1)

; ============================================================================
; Zero-libm IEEE-754 rounding: trunc, floor, ceil, rint (round-to-nearest-even)
; ============================================================================

; API: Drop the fractional part toward zero. Returns a double, not a signed integer.
define dso_local double @lml_trunc(double %x) nounwind memory(none) alwaysinline {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %big = fcmp uge double %ax, 4503599627370496.0 ; 2^52 or NaN
  br i1 %big, label %ret_x, label %do_tr
ret_x:
  ret double %x
do_tr:
  %i = fptosi double %x to i64
  %t = sitofp i64 %i to double
  %res = call double @llvm.copysign.f64(double %t, double %x)
  ret double %res
}

; API: FP64: Round toward negative infinity without narrowing to an integer.
define dso_local double @lml_floor(double %x) nounwind memory(none) alwaysinline {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %big = fcmp uge double %ax, 4503599627370496.0
  br i1 %big, label %ret_x, label %do_fl
ret_x:
  ret double %x
do_fl:
  %i = fptosi double %x to i64
  %t = sitofp i64 %i to double
  %gt = fcmp ogt double %t, %x
  %tm1 = fsub double %t, 1.0
  %r = select i1 %gt, double %tm1, double %t
  %res = call double @llvm.copysign.f64(double %r, double %x)
  ret double %res
}

; API: FP64: Round toward positive infinity without narrowing to an integer.
define dso_local double @lml_ceil(double %x) nounwind memory(none) alwaysinline {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %big = fcmp uge double %ax, 4503599627370496.0
  br i1 %big, label %ret_x, label %do_ce
ret_x:
  ret double %x
do_ce:
  %i = fptosi double %x to i64
  %t = sitofp i64 %i to double
  %lt = fcmp olt double %t, %x
  %tp1 = fadd double %t, 1.0
  %r = select i1 %lt, double %tp1, double %t
  %res = call double @llvm.copysign.f64(double %r, double %x)
  ret double %res
}

; API: Round a double to nearest integral value with ties to even, independent of integer conversion limits.
define dso_local double @lml_rint(double %x) nounwind memory(none) alwaysinline {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %big = fcmp uge double %ax, 4503599627370496.0
  br i1 %big, label %ret_x, label %do_rn
ret_x:
  ret double %x
do_rn:
  ; IEEE-754 round-to-nearest-even via +-2^52 magic add/sub
  %m = call double @llvm.copysign.f64(double 4503599627370496.0, double %x)
  %s = fadd double %x, %m
  %r = fsub double %s, %m
  %res = call double @llvm.copysign.f64(double %r, double %x)
  ret double %res
}

; SunPro fdlibm atan lookup tables
@g_atan_hi = private unnamed_addr constant [5 x double] [
  double 0.0,
  double f0x3FDDAC670561BB4F,
  double f0x3FE921FB54442D18,
  double f0x3FEF730BD281F69B,
  double f0x3FF921FB54442D18
], align 8

@g_atan_lo = private unnamed_addr constant [5 x double] [
  double 0.0,
  double f0x3C7A2B7F222F65E2,
  double f0x3C81A62633145C07,
  double f0x3C7007887AF0CBBD,
  double f0x3C91A62633145C07
], align 8

; 2/pi in 32-bit big-endian fractional limbs (2 leading zero words + 40 fractional words = 1280 bits)
; W[idx] for idx >= 2 holds weight 2^(-32 * (idx - 1)) for exact Payne-Hanek range reduction up to DBL_MAX
@g_two_over_pi = private unnamed_addr constant [42 x i32] [
  i32 0, i32 0, i32 -1560706194, i32 1313084713, i32 -64530479, i32 -181084736,
  i32 -614296167, i32 1011060801, i32 -28220501, i32 -558119583, i32 -1222349254, i32 1112396512,
  i32 105459434, i32 164729372, i32 -31593700, i32 -1322670274, i32 -394119691, i32 784024708,
  i32 -375623642, i32 -1268810175, i32 965858873, i32 -2091697676, i32 -1669046389, i32 -1107744709,
  i32 536385535, i32 -570058737, i32 -282127989, i32 1510632735, i32 1832287951, i32 667617719,
  i32 1330003814, i32 -1637881299, i32 1965537991, i32 -337251973, i32 1023883767, i32 -1974299926,
  i32 1811636145, i32 529358088, i32 1443049542, i32 -59020373, i32 -254821344, i32 -1695271395
], align 4

; ============================================================================
; ldexp(x, exp) -- exact scaling by 2^exp with subnormal/overflow handling
; ============================================================================

; API: FP64: Scale the significand by an integer power of two. Overflow and underflow are possible.
define dso_local double @lml_ldexp(double %x, i32 %exp_in) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %is_z = fcmp oeq double %ax, 0.0
  %is_inf_nan = fcmp uge double %ax, f0x7FF0000000000000
  %pass = or i1 %is_z, %is_inf_nan
  br i1 %pass, label %ret_x, label %normalize
ret_x:
  ret double %x
normalize:
  %bits0 = bitcast double %x to i64
  %exp0_s = lshr i64 %bits0, 52
  %exp0 = and i64 %exp0_s, 2047
  %is_sub = icmp eq i64 %exp0, 0
  br i1 %is_sub, label %norm_sub, label %compute
norm_sub:
  ; Scale subnormal up by 2^54 (exact) to normal form, adjusting exponent by -54
  %xs = fmul double %x, f0x4350000000000000
  %bs = bitcast double %xs to i64
  %es_s = lshr i64 %bs, 52
  %es = and i64 %es_s, 2047
  br label %compute
compute:
  %bits = phi i64 [ %bits0, %normalize ], [ %bs, %norm_sub ]
  %bexp = phi i64 [ %exp0, %normalize ], [ %es, %norm_sub ]
  %adj = phi i64 [ 0, %normalize ], [ -54, %norm_sub ]
  %e64 = sext i32 %exp_in to i64
  %e_tot = add i64 %e64, %adj
  %nb = add i64 %bexp, %e_tot
  %ovf = icmp sge i64 %nb, 2047
  br i1 %ovf, label %ret_inf, label %chk_norm
ret_inf:
  %ri = call double @llvm.copysign.f64(double f0x7FF0000000000000, double %x)
  ret double %ri
chk_norm:
  %is_norm = icmp sge i64 %nb, 1
  br i1 %is_norm, label %ret_norm, label %chk_udf
ret_norm:
  %cleared = and i64 %bits, -9218868437227405313 ; ~0x7FF0000000000000
  %nb_sh = shl i64 %nb, 52
  %res_b = or i64 %cleared, %nb_sh
  %res_n = bitcast i64 %res_b to double
  ret double %res_n
chk_udf:
  %udf = icmp slt i64 %nb, -53
  br i1 %udf, label %ret_zero, label %do_sub_out
ret_zero:
  %rz = call double @llvm.copysign.f64(double 0.0, double %x)
  ret double %rz
do_sub_out:
  ; nb in [-53, 0]: place exact normal exponent (nb + 54) in [1, 54], then single multiply by 2^-54
  %nb_up = add i64 %nb, 54
  %cl_s = and i64 %bits, -9218868437227405313
  %sh_s = shl i64 %nb_up, 52
  %tmp_b = or i64 %cl_s, %sh_s
  %tmp_d = bitcast i64 %tmp_b to double
  %res_s = fmul double %tmp_d, f0x3C90000000000000 ; 2^-54
  ret double %res_s
}

; ============================================================================
; exp(x), exp2(x), expm1(x)
; ============================================================================

define internal double @exp_tail(double %r) nounwind memory(none) {
entry:
  ; Evaluates exp(r) - 1 - r = r^2 * (1/2 + r/6 + ... + r^12/14!) on [-ln2/2, ln2/2]
  %pa = call double @llvm.fmuladd.f64(double %r, double f0x3DA93974A8C07C9D, double f0x3DE6124613A86D09)
  %p0 = call double @llvm.fmuladd.f64(double %r, double %pa, double f0x3E21EED8EFF8D898)
  %p1 = call double @llvm.fmuladd.f64(double %r, double %p0, double f0x3E5AE64567F544E4)
  %p2 = call double @llvm.fmuladd.f64(double %r, double %p1, double f0x3E927E4FB7789F5C)
  %p3 = call double @llvm.fmuladd.f64(double %r, double %p2, double f0x3EC71DE3A556C734)
  %p4 = call double @llvm.fmuladd.f64(double %r, double %p3, double f0x3EFA01A01A01A01A)
  %p5 = call double @llvm.fmuladd.f64(double %r, double %p4, double f0x3F2A01A01A01A01A)
  %p6 = call double @llvm.fmuladd.f64(double %r, double %p5, double f0x3F56C16C16C16C17)
  %p7 = call double @llvm.fmuladd.f64(double %r, double %p6, double f0x3F81111111111111)
  %p8 = call double @llvm.fmuladd.f64(double %r, double %p7, double f0x3FA5555555555555)
  %p9 = call double @llvm.fmuladd.f64(double %r, double %p8, double f0x3FC5555555555555)
  %p10 = call double @llvm.fmuladd.f64(double %r, double %p9, double 0.5)
  %r2 = fmul double %r, %r
  %res = fmul double %r2, %p10
  ret double %res
}

define internal double @exp_poly(double %r) nounwind memory(none) {
entry:
  ; Evaluates exp(r) - 1 on [-ln2/2, ln2/2] to < 1e-18 (preserving -0.0 and subnormals)
  %ar = call double @llvm.fabs.f64(double %r)
  %tiny = fcmp olt double %ar, f0x3C90000000000000 ; 2^-54
  br i1 %tiny, label %ret_r, label %do_poly
ret_r:
  ret double %r
do_poly:
  %t = call double @exp_tail(double %r)
  %res = fadd double %r, %t
  ret double %res
}

; API: FP64: Natural exponential. Large positive values can overflow to infinity.
define dso_local double @lml_exp(double %x) nounwind memory(none) {
entry:
  %is_nan = fcmp uno double %x, %x
  br i1 %is_nan, label %ret_x, label %chk_ovf
ret_x:
  ret double %x
chk_ovf:
  %ovf = fcmp ogt double %x, f0x40862E42FEFA39EF
  br i1 %ovf, label %ret_inf, label %chk_udf
ret_inf:
  ret double f0x7FF0000000000000
chk_udf:
  %udf = fcmp ole double %x, f0xC0874910D52D3052
  br i1 %udf, label %ret_zero, label %compute
ret_zero:
  ret double 0.0
compute:
  %kd = fmul double %x, f0x3FF71547652B82FE ; x / ln(2)
  %kr = call double @lml_rint(double %kd)
  %k = fptosi double %kr to i32
  %r0 = call double @llvm.fmuladd.f64(double %kr, double f0xBFE62E42FEE00000, double %x)
  %r = call double @llvm.fmuladd.f64(double %kr, double f0xBDEA39EF35793C76, double %r0)
  %em1 = call double @exp_poly(double %r)
  %ep = fadd double 1.0, %em1
  %res = call double @lml_ldexp(double %ep, i32 %k)
  ret double %res
}

; API: FP64: Raise two to the supplied real exponent. Very negative arguments can underflow to zero.
define dso_local double @lml_exp2(double %x) nounwind memory(none) {
entry:
  %is_nan = fcmp uno double %x, %x
  br i1 %is_nan, label %ret_x, label %chk_ovf
ret_x:
  ret double %x
chk_ovf:
  %ovf = fcmp oge double %x, 1024.0
  br i1 %ovf, label %ret_inf, label %chk_udf
ret_inf:
  ret double f0x7FF0000000000000
chk_udf:
  %udf = fcmp ole double %x, -1075.0
  br i1 %udf, label %ret_zero, label %compute
ret_zero:
  ret double 0.0
compute:
  %kr = call double @lml_rint(double %x)
  %k = fptosi double %kr to i32
  %f = fsub double %x, %kr
  %r0 = fmul double %f, f0x3FE62E42FEE00000
  %r = call double @llvm.fmuladd.f64(double %f, double f0x3DEA39EF35793C76, double %r0)
  %em1 = call double @exp_poly(double %r)
  %ep = fadd double 1.0, %em1
  %res = call double @lml_ldexp(double %ep, i32 %k)
  ret double %res
}

; API: FP64: Compute exp(x)-1 without the direct subtraction loss near zero.
define dso_local double @lml_expm1(double %x) nounwind memory(none) {
entry:
  %is_nan = fcmp uno double %x, %x
  br i1 %is_nan, label %ret_x, label %chk_ovf
ret_x:
  ret double %x
chk_ovf:
  %ovf = fcmp ogt double %x, f0x40862E42FEFA39EF
  br i1 %ovf, label %ret_inf, label %chk_neg_sat
ret_inf:
  ret double f0x7FF0000000000000
chk_neg_sat:
  %neg_sat = fcmp ole double %x, -40.0
  br i1 %neg_sat, label %ret_m1, label %chk_small
ret_m1:
  ret double -1.0
chk_small:
  %ax = call double @llvm.fabs.f64(double %x)
  %small = fcmp olt double %ax, f0x3FD62E42FEFA39EF ; ln(2)/2
  br i1 %small, label %do_small, label %chk_pos_sat
do_small:
  %rs = call double @exp_poly(double %x)
  ret double %rs
chk_pos_sat:
  ; For x >= 38.0 (k >= 55), 1.0 < 0.5 ULP of exp(x)
  %pos_sat = fcmp oge double %x, 38.0
  br i1 %pos_sat, label %do_exp, label %do_reduced
do_exp:
  %re = call double @lml_exp(double %x)
  ret double %re
do_reduced:
  ; x = k * ln(2) + r_hi + r_lo with k != 0, k in [-58, 55]
  %kd = fmul double %x, f0x3FF71547652B82FE ; x / ln(2)
  %kr = call double @lml_rint(double %kd)
  %k = fptosi double %kr to i32
  %r0 = call double @llvm.fmuladd.f64(double %kr, double f0xBFE62E42FEE00000, double %x)
  %r1 = fmul double %kr, f0xBDEA39EF35793C76
  %rr = call { double, double } @lml_math_two_sum_f64(double %r0, double %r1)
  %rh = extractvalue { double, double } %rr, 0
  %rl = extractvalue { double, double } %rr, 1
  %pt = call double @exp_tail(double %rh)
  %op_r = fadd double 1.0, %rh
  %rl_c = fmul double %rl, %op_r
  %ttot = fadd double %pt, %rl_c
  %k_ge54 = icmp sge i32 %k, 54
  br i1 %k_ge54, label %k_hi, label %chk_k_neg
k_hi:
  %em_h = fadd double %rh, %ttot
  %ep_h = fadd double 1.0, %em_h
  %res_h = call double @lml_ldexp(double %ep_h, i32 %k)
  ret double %res_h
chk_k_neg:
  %k_le_m2 = icmp sle i32 %k, -2
  br i1 %k_le_m2, label %k_lo, label %k_mid
k_lo:
  ; 2^k <= 0.25 -> 2^k * exp(r) <= 0.354 -> subtracting 1.0 has no cancellation
  %em_l = fadd double %rh, %ttot
  %ep_l = fadd double 1.0, %em_l
  %ev_l = call double @lml_ldexp(double %ep_l, i32 %k)
  %res_l = fsub double %ev_l, 1.0
  ret double %res_l
k_mid:
  ; k == -1 or 1 <= k <= 53: c = 1 - 2^-k is exact; 2^k * ((c + rh) + ttot) avoids cancellation
  %nk = sub i32 0, %k
  %twomk = call double @lml_ldexp(double 1.0, i32 %nk)
  %c = fsub double 1.0, %twomk
  %ss = call { double, double } @lml_math_two_sum_f64(double %c, double %rh)
  %sh = extractvalue { double, double } %ss, 0
  %sl = extractvalue { double, double } %ss, 1
  %sl_t = fadd double %sl, %ttot
  %sum = fadd double %sh, %sl_t
  %res_m = call double @lml_ldexp(double %sum, i32 %k)
  ret double %res_m
}

; ============================================================================
; log(x), log2(x), log1p(x)
; ============================================================================

define internal double @log_mant(double %m) nounwind memory(none) {
entry:
  ; Computes log(m) for m in [sqrt(0.5), sqrt(2)] via 2*s*(1 + sum s^(2k)/(2k+1))
  %num = fsub double %m, 1.0
  %den = fadd double %m, 1.0
  %s = fdiv double %num, %den
  %z = fmul double %s, %s
  %p1 = call double @llvm.fmuladd.f64(double %z, double f0x3FBAF286BCA1AF28, double f0x3FBE1E1E1E1E1E1E)
  %p2 = call double @llvm.fmuladd.f64(double %z, double %p1, double f0x3FC1111111111111)
  %p3 = call double @llvm.fmuladd.f64(double %z, double %p2, double f0x3FC3B13B13B13B14)
  %p4 = call double @llvm.fmuladd.f64(double %z, double %p3, double f0x3FC745D1745D1746)
  %p5 = call double @llvm.fmuladd.f64(double %z, double %p4, double f0x3FCC71C71C71C71C)
  %p6 = call double @llvm.fmuladd.f64(double %z, double %p5, double f0x3FD2492492492492)
  %p7 = call double @llvm.fmuladd.f64(double %z, double %p6, double f0x3FD999999999999A)
  %p8 = call double @llvm.fmuladd.f64(double %z, double %p7, double f0x3FE5555555555555)
  %sz = fmul double %s, %z
  %s2 = fmul double 2.0, %s
  %res = call double @llvm.fmuladd.f64(double %sz, double %p8, double %s2)
  ret double %res
}

; API: FP64: Natural logarithm. Zero maps to negative infinity and negative finite values are outside the real domain.
define dso_local double @lml_log(double %x) nounwind memory(none) {
entry:
  %is_nan = fcmp uno double %x, %x
  br i1 %is_nan, label %ret_x, label %chk_neg
ret_x:
  ret double %x
chk_neg:
  %is_z = fcmp oeq double %x, 0.0
  br i1 %is_z, label %ret_ninf, label %chk_lt0
ret_ninf:
  ret double f0xFFF0000000000000
chk_lt0:
  %lt0 = fcmp olt double %x, 0.0
  br i1 %lt0, label %ret_nan, label %chk_inf
ret_nan:
  ret double f0x7FF8000000000000
chk_inf:
  %is_inf = fcmp oeq double %x, f0x7FF0000000000000
  br i1 %is_inf, label %ret_x, label %normalize
normalize:
  %bits0 = bitcast double %x to i64
  %exp0 = lshr i64 %bits0, 52
  %is_sub = icmp eq i64 %exp0, 0
  br i1 %is_sub, label %do_sub, label %extract
do_sub:
  %xs = fmul double %x, f0x4350000000000000 ; 2^54
  %bs = bitcast double %xs to i64
  br label %extract
extract:
  %bits = phi i64 [ %bits0, %normalize ], [ %bs, %do_sub ]
  %ebias = phi i32 [ 1023, %normalize ], [ 1077, %do_sub ]
  %eraw64 = lshr i64 %bits, 52
  %eraw = trunc i64 %eraw64 to i32
  %e0 = sub i32 %eraw, %ebias
  %mant_bits = and i64 %bits, 4503599627370495 ; 0x000FFFFFFFFFFFFF
  %m_bits = or i64 %mant_bits, 4607182418800017408 ; 0x3FF0000000000000 -> [1, 2)
  %m0 = bitcast i64 %m_bits to double
  %gt_s2 = fcmp ogt double %m0, f0x3FF6A09E667F3BCD ; sqrt(2)
  %m_adj = fmul double %m0, 0.5
  %e_adj = add i32 %e0, 1
  %m = select i1 %gt_s2, double %m_adj, double %m0
  %e = select i1 %gt_s2, i32 %e_adj, i32 %e0
  %lm = call double @log_mant(double %m)
  %ed = sitofp i32 %e to double
  %lo_term = call double @llvm.fmuladd.f64(double %ed, double f0x3DEA39EF35793C76, double %lm)
  %res = call double @llvm.fmuladd.f64(double %ed, double f0x3FE62E42FEE00000, double %lo_term)
  ret double %res
}

; API: FP64: Base-two logarithm. Use a strictly positive finite input for a finite result.
define dso_local double @lml_log2(double %x) nounwind memory(none) {
entry:
  %is_nan = fcmp uno double %x, %x
  br i1 %is_nan, label %ret_x, label %chk_zero
ret_x:
  ret double %x
chk_zero:
  %is_z = fcmp oeq double %x, 0.0
  br i1 %is_z, label %ret_ninf, label %chk_lt0
ret_ninf:
  ret double f0xFFF0000000000000
chk_lt0:
  %lt0 = fcmp olt double %x, 0.0
  br i1 %lt0, label %ret_nan, label %chk_inf
ret_nan:
  ret double f0x7FF8000000000000
chk_inf:
  %is_inf = fcmp oeq double %x, f0x7FF0000000000000
  br i1 %is_inf, label %ret_x, label %compute
compute:
  %dd = call { double, double } @log2_dd(double %x)
  %res = extractvalue { double, double } %dd, 0
  ret double %res
}

; API: FP64: Compute log(1+x) near zero. Supply x greater than -1 for a finite result.
define dso_local double @lml_log1p(double %x) nounwind memory(none) {
entry:
  %is_nan = fcmp uno double %x, %x
  br i1 %is_nan, label %ret_x, label %chk_m1
ret_x:
  ret double %x
chk_m1:
  %is_m1 = fcmp oeq double %x, -1.0
  br i1 %is_m1, label %ret_ninf, label %chk_lt_m1
ret_ninf:
  ret double f0xFFF0000000000000
chk_lt_m1:
  %lt_m1 = fcmp olt double %x, -1.0
  br i1 %lt_m1, label %ret_nan, label %chk_inf
ret_nan:
  ret double f0x7FF8000000000000
chk_inf:
  %is_inf = fcmp oeq double %x, f0x7FF0000000000000
  br i1 %is_inf, label %ret_x, label %chk_tiny
chk_tiny:
  %ax = call double @llvm.fabs.f64(double %x)
  %tiny = fcmp olt double %ax, f0x3C90000000000000 ; 2^-54 (preserves -0.0 and subnormals)
  br i1 %tiny, label %ret_x, label %chk_small
chk_small:
  ; [sqrt(0.5)-1, sqrt(2)-1] -> |s| = |x/(2+x)| <= 3 - 2*sqrt(2) ~= 0.17157
  %ge_lo = fcmp oge double %x, f0xBFD2BEC333018866
  %le_hi = fcmp ole double %x, f0x3FDA827999FCEF34
  %in_small = and i1 %ge_lo, %le_hi
  br i1 %in_small, label %do_small, label %do_large
do_small:
  %small = call { double, double } @log1p_reduced(double %x)
  %val = extractvalue { double, double } %small, 0
  ret double %val
do_large:
  ; TwoSum(1.0, x) = (u, c) -> log(1 + x) = log(u) + c/u
  %uc = call { double, double } @lml_math_two_sum_f64(double 1.0, double %x)
  %u = extractvalue { double, double } %uc, 0
  %c = extractvalue { double, double } %uc, 1
  %lg = call { double, double } @log2_dd(double %u)
  %h = extractvalue { double, double } %lg, 0
  %l = extractvalue { double, double } %lg, 1
  %ln = call { double, double } @dd_mul(double %h, double %l, double f0x3FE62E42FEFA39EF, double f0x3C7ABC9E3B39803F)
  %lnh = extractvalue { double, double } %ln, 0
  %lnl = extractvalue { double, double } %ln, 1
  %corr = fdiv double %c, %u
  %tail = fadd double %lnl, %corr
  %r = fadd double %lnh, %tail
  ret double %r
}

; ============================================================================
; sin(x), cos(x), sincos(x), tan(x) -- Cody-Waite (< 2^20) + Payne-Hanek (>= 2^20)
; with fdlibm sin/cos and a double-double tangent quotient (<= 1 ULP across full f64 range)
; ============================================================================

define internal double @kernel_sin_dd(double %x, double %y) nounwind memory(none) {
entry:
  ; SunPro fdlibm k_sin.c: sin(x + y) on [-pi/4, pi/4]
  %z = fmul double %x, %x
  %v = fmul double %z, %x
  %p1 = call double @llvm.fmuladd.f64(double %z, double f0x3DE5D93A5ACFD57C, double f0xBE5AE5E68A2B9CEB)
  %p2 = call double @llvm.fmuladd.f64(double %z, double %p1, double f0x3EC71DE357B1FE7D)
  %p3 = call double @llvm.fmuladd.f64(double %z, double %p2, double f0xBF2A01A019C161D5)
  %r = call double @llvm.fmuladd.f64(double %z, double %p3, double f0x3F8111111110F8A6)
  %hy = fmul double 0.5, %y
  %vr = fmul double %v, %r
  %t0 = fsub double %hy, %vr
  %t1 = fmul double %z, %t0
  %t2 = fsub double %t1, %y
  %vs1 = fmul double %v, f0xBFC5555555555549
  %t3 = fsub double %t2, %vs1
  %res = fsub double %x, %t3
  ret double %res
}

define internal double @kernel_cos_dd(double %x, double %y) nounwind memory(none) {
entry:
  ; SunPro fdlibm k_cos.c: cos(x + y) on [-pi/4, pi/4]
  %z = fmul double %x, %x
  %p1 = call double @llvm.fmuladd.f64(double %z, double f0xBDA8FAE9BE8838D4, double f0x3E21EE9EBDB4B1C4)
  %p2 = call double @llvm.fmuladd.f64(double %z, double %p1, double f0xBE927E4F809C52AD)
  %p3 = call double @llvm.fmuladd.f64(double %z, double %p2, double f0x3EFA01A019CB1590)
  %p4 = call double @llvm.fmuladd.f64(double %z, double %p3, double f0xBF56C16C16C15177)
  %p5 = call double @llvm.fmuladd.f64(double %z, double %p4, double f0x3FA555555555554C)
  %r = fmul double %z, %p5
  %hz = fmul double 0.5, %z
  %w = fsub double 1.0, %hz
  %omw = fsub double 1.0, %w
  %cor0 = fsub double %omw, %hz
  %zr = fmul double %z, %r
  %xy = fmul double %x, %y
  %cor1 = fsub double %zr, %xy
  %cor = fadd double %cor0, %cor1
  %res = fadd double %w, %cor
  ret double %res
}

; Exact Payne-Hanek range reduction for finite |x| >= 2^20 (1048576.0).
; Writes r_hi + r_lo in [-pi/4, pi/4] and returns quadrant q in [0..3] for |x|.
define internal i32 @payne_hanek_reduce(double %ax, ptr captures(none) %out_rhi, ptr captures(none) %out_rlo) nounwind memory(argmem: write) {
entry:
  %u_arr = alloca [7 x i64], align 8
  %r_arr = alloca [6 x i64], align 8

  %bits = bitcast double %ax to i64
  %exp_u = lshr i64 %bits, 52
  %exp_m = and i64 %exp_u, 2047
  %exp32 = trunc i64 %exp_m to i32
  ; p = (exp32 - 1023) - 52 = exp32 - 1075; P = p + 32 = exp32 - 1043 >= 0 for |x| >= 2^20
  %P = sub i32 %exp32, 1043
  %base32 = lshr i32 %P, 5
  %base = zext i32 %base32 to i64
  %s32 = and i32 %P, 31
  %s_is_z = icmp eq i32 %s32, 0
  %rsh32_0 = sub i32 32, %s32
  %rsh32 = select i1 %s_is_z, i32 0, i32 %rsh32_0

  ; Extract 7 aligned 32-bit limbs U[0..6] from @g_two_over_pi[base..base+7] << s
  br label %u_loop

u_loop:
  %j = phi i64 [ 0, %entry ], [ %j1, %u_loop ]
  %idx0 = add i64 %base, %j
  %idx1 = add i64 %idx0, 1
  %wp0 = getelementptr [42 x i32], ptr @g_two_over_pi, i64 0, i64 %idx0
  %wp1 = getelementptr [42 x i32], ptr @g_two_over_pi, i64 0, i64 %idx1
  %w0 = load i32, ptr %wp0, align 4
  %w1 = load i32, ptr %wp1, align 4
  %w0_sh = shl i32 %w0, %s32
  %w1_sh = lshr i32 %w1, %rsh32
  %w_comb = or i32 %w0_sh, %w1_sh
  %u32 = select i1 %s_is_z, i32 %w0, i32 %w_comb
  %u64 = zext i32 %u32 to i64
  %up = getelementptr [7 x i64], ptr %u_arr, i64 0, i64 %j
  store i64 %u64, ptr %up, align 8
  %j1 = add i64 %j, 1
  %umore = icmp slt i64 %j1, 7
  br i1 %umore, label %u_loop, label %mul_prep

mul_prep:
  %mant0 = and i64 %bits, 4503599627370495 ; 0x000FFFFFFFFFFFFF
  %M = or i64 %mant0, 4503599627370496     ; 0x0010000000000000
  %m_lo = and i64 %M, 4294967295           ; 0xFFFFFFFF
  %m_hi = lshr i64 %M, 32
  br label %mul_loop

mul_loop:
  %k = phi i64 [ 5, %mul_prep ], [ %k1, %mul_loop ]
  %carry = phi i64 [ 0, %mul_prep ], [ %carry_n, %mul_loop ]
  %ukp = getelementptr [7 x i64], ptr %u_arr, i64 0, i64 %k
  %kp1 = add i64 %k, 1
  %uk1p = getelementptr [7 x i64], ptr %u_arr, i64 0, i64 %kp1
  %uk = load i64, ptr %ukp, align 8
  %uk1 = load i64, ptr %uk1p, align 8
  %p1 = mul i64 %m_lo, %uk
  %p2 = mul i64 %m_hi, %uk1
  %p1_lo = and i64 %p1, 4294967295
  %p2_lo = and i64 %p2, 4294967295
  %c_lo = and i64 %carry, 4294967295
  %sm0 = add i64 %p1_lo, %p2_lo
  %sm = add i64 %sm0, %c_lo
  %rk = and i64 %sm, 4294967295
  %rp = getelementptr [6 x i64], ptr %r_arr, i64 0, i64 %k
  store i64 %rk, ptr %rp, align 8
  %p1_hi = lshr i64 %p1, 32
  %p2_hi = lshr i64 %p2, 32
  %c_hi = lshr i64 %carry, 32
  %sm_hi = lshr i64 %sm, 32
  %cn0 = add i64 %p1_hi, %p2_hi
  %cn1 = add i64 %c_hi, %sm_hi
  %carry_n = add i64 %cn0, %cn1
  %k_done = icmp eq i64 %k, 0
  %k1 = sub i64 %k, 1
  br i1 %k_done, label %extract_frac, label %mul_loop

extract_frac:
  %r0p = getelementptr [6 x i64], ptr %r_arr, i64 0, i64 0
  %r1p = getelementptr [6 x i64], ptr %r_arr, i64 0, i64 1
  %r2p = getelementptr [6 x i64], ptr %r_arr, i64 0, i64 2
  %r3p = getelementptr [6 x i64], ptr %r_arr, i64 0, i64 3
  %r4p = getelementptr [6 x i64], ptr %r_arr, i64 0, i64 4
  %r0 = load i64, ptr %r0p, align 8
  %r1 = load i64, ptr %r1p, align 8
  %r2 = load i64, ptr %r2p, align 8
  %r3 = load i64, ptr %r3p, align 8
  %r4 = load i64, ptr %r4p, align 8
  %r1_sh = shl i64 %r1, 32
  %hi64 = or i64 %r1_sh, %r2
  %r3_sh = shl i64 %r3, 32
  %lo64 = or i64 %r3_sh, %r4
  ; If fraction >= 0.5 (hi64 signed < 0), round quadrant up and negate 128-bit fraction
  %ge_half = icmp slt i64 %hi64, 0
  %r0_p1 = add i64 %r0, 1
  %q64_0 = select i1 %ge_half, i64 %r0_p1, i64 %r0
  %q64 = and i64 %q64_0, 3
  %q32 = trunc i64 %q64 to i32
  %lo_neg = sub i64 0, %lo64
  %lo_nz = icmp ne i64 %lo64, 0
  %borrow = zext i1 %lo_nz to i64
  %hi_neg0 = sub i64 0, %hi64
  %hi_neg = sub i64 %hi_neg0, %borrow
  %hi_f = select i1 %ge_half, i64 %hi_neg, i64 %hi64
  %lo_f = select i1 %ge_half, i64 %lo_neg, i64 %lo64

  ; Normalize 128-bit positive fixed-point fraction (hi_f, lo_f) * 2^-128
  %hi_nz = icmp ne i64 %hi_f, 0
  br i1 %hi_nz, label %norm_hi, label %chk_lo

norm_hi:
  %lz_h = call i64 @llvm.ctlz.i64(i64 %hi_f, i1 true)
  %lzh_z = icmp eq i64 %lz_h, 0
  %rsh_h0 = sub i64 64, %lz_h
  %rsh_h = select i1 %lzh_z, i64 0, i64 %rsh_h0
  %th0 = shl i64 %hi_f, %lz_h
  %th1 = lshr i64 %lo_f, %rsh_h
  %th_c = or i64 %th0, %th1
  %top_h = select i1 %lzh_z, i64 %hi_f, i64 %th_c
  %bot_h = shl i64 %lo_f, %lz_h
  %lzh32 = trunc i64 %lz_h to i32
  %exp_h = sub i32 -64, %lzh32
  br label %to_rad

chk_lo:
  %lo_nz2 = icmp ne i64 %lo_f, 0
  br i1 %lo_nz2, label %norm_lo, label %zero_rad

norm_lo:
  %lz_l = call i64 @llvm.ctlz.i64(i64 %lo_f, i1 true)
  %top_l = shl i64 %lo_f, %lz_l
  %lzl32 = trunc i64 %lz_l to i32
  %exp_l = sub i32 -128, %lzl32
  br label %to_rad

zero_rad:
  store double 0.0, ptr %out_rhi, align 8
  store double 0.0, ptr %out_rlo, align 8
  ret i32 %q32

to_rad:
  %top = phi i64 [ %top_h, %norm_hi ], [ %top_l, %norm_lo ]
  %bot = phi i64 [ %bot_h, %norm_hi ], [ 0, %norm_lo ]
  %exp_f = phi i32 [ %exp_h, %norm_hi ], [ %exp_l, %norm_lo ]

  ; Split normalized 128-bit fraction into 26-bit f1 + 27-bit f2 + 53-bit f3
  %u1 = lshr i64 %top, 38
  %u2_0 = lshr i64 %top, 11
  %u2 = and i64 %u2_0, 134217727 ; 0x7FFFFFF (27 bits)
  %t_lo11 = and i64 %top, 2047
  %t_lo_sh = shl i64 %t_lo11, 42
  %b_hi42 = lshr i64 %bot, 22
  %u3 = or i64 %t_lo_sh, %b_hi42

  %d1 = uitofp i64 %u1 to double
  %d2 = uitofp i64 %u2 to double
  %d3 = uitofp i64 %u3 to double
  %e1 = add i32 %exp_f, 38
  %e2 = add i32 %exp_f, 11
  %e3 = sub i32 %exp_f, 42
  %f1_p = call double @lml_ldexp(double %d1, i32 %e1)
  %f2_p = call double @lml_ldexp(double %d2, i32 %e2)
  %f3_p = call double @lml_ldexp(double %d3, i32 %e3)
  %f1_n = fneg double %f1_p
  %f2_n = fneg double %f2_p
  %f3_n = fneg double %f3_p
  %f1 = select i1 %ge_half, double %f1_n, double %f1_p
  %f2 = select i1 %ge_half, double %f2_n, double %f2_p
  %f3 = select i1 %ge_half, double %f3_n, double %f3_p

  ; Multiply (f1 + f2 + f3) * (P1 + P2) where P1 = exact 26-bit hi(pi/2), P2 = pi/2 - P1
  ; f1 * P1 is bit-exact (26 + 26 = 52 <= 53 bits) without hardware FMA
  %r1_v = fmul double %f1, f0x3FF921FB50000000 ; P1
  %t_a = fmul double %f1, f0x3E5110B4611A6263  ; f1 * P2
  %t_b = fmul double %f2, f0x3FF921FB50000000  ; f2 * P1
  %t_c = fmul double %f2, f0x3E5110B4611A6263  ; f2 * P2
  %t_d = fmul double %f3, f0x3FF921FB50000000  ; f3 * P1
  %t_cd = fadd double %t_c, %t_d
  %t_ab = fadd double %t_a, %t_b
  %r2_v = fadd double %t_ab, %t_cd
  %r_hi = fadd double %r1_v, %r2_v
  %r_df = fsub double %r1_v, %r_hi
  %r_lo = fadd double %r_df, %r2_v
  store double %r_hi, ptr %out_rhi, align 8
  store double %r_lo, ptr %out_rlo, align 8
  ret i32 %q32
}

define internal i64 @reduce_cw(double %x, ptr captures(none) %hi, ptr captures(none) %lo) nounwind memory(argmem: write) alwaysinline {
entry:
  %kd = fmul double %x, f0x3FE45F306DC9C883 ; x * (2/pi)
  %k_sh = fadd double %kd, 6755399441055744.0 ; 1.5 * 2^52
  %kr = fsub double %k_sh, 6755399441055744.0
  %k_bits = bitcast double %k_sh to i64
  ; 3-part Cody-Waite reduction yielding r_hi + r_lo
  %r0 = call double @llvm.fmuladd.f64(double %kr, double f0xBFF921FB54400000, double %x)
  %w1 = fmul double %kr, f0xBDD0B4611A600000
  %r1 = fadd double %r0, %w1
  %e1 = fsub double %r0, %r1
  %t1 = fadd double %e1, %w1
  %w2 = fmul double %kr, f0xBBA3198A2E037073
  %lo0 = fadd double %t1, %w2
  %r_hi = fadd double %r1, %lo0
  %r_df = fsub double %r1, %r_hi
  %r_lo = fadd double %r_df, %lo0
  store double %r_hi, ptr %hi, align 8
  store double %r_lo, ptr %lo, align 8
  ret i64 %k_bits
}

; API: FP64: Write the sine then cosine of a radian angle into separate caller slots.
define dso_local void @lml_sincos(double %x, ptr captures(none) %out_s, ptr captures(none) %out_c) nounwind memory(argmem: write) {
entry:
  %ph_hi = alloca double, align 8
  %ph_lo = alloca double, align 8
  %ax = call double @llvm.fabs.f64(double %x)
  %bad = fcmp uge double %ax, f0x7FF0000000000000
  br i1 %bad, label %ret_nan, label %chk_tiny
ret_nan:
  store double f0x7FF8000000000000, ptr %out_s, align 8
  store double f0x7FF8000000000000, ptr %out_c, align 8
  ret void
chk_tiny:
  ; |x| < 2^-27: sin(x) = x (preserves -0.0 and subnormals), cos(x) = 1.0
  %tiny = fcmp olt double %ax, f0x3E40000000000000
  br i1 %tiny, label %ret_tiny, label %chk_huge
ret_tiny:
  store double %x, ptr %out_s, align 8
  store double 1.0, ptr %out_c, align 8
  ret void
chk_huge:
  ; For |x| >= 2^20 (1048576.0) use exact Payne-Hanek range reduction
  %huge = fcmp oge double %ax, 1048576.0
  br i1 %huge, label %do_ph, label %do_cw
do_ph:
  %q_ph32 = call i32 @payne_hanek_reduce(double %ax, ptr %ph_hi, ptr %ph_lo)
  %r_ph_hi = load double, ptr %ph_hi, align 8
  %r_ph_lo = load double, ptr %ph_lo, align 8
  %sr_ph = call double @kernel_sin_dd(double %r_ph_hi, double %r_ph_lo)
  %cr_ph = call double @kernel_cos_dd(double %r_ph_hi, double %r_ph_lo)
  %qph1 = icmp eq i32 %q_ph32, 1
  %qph2 = icmp eq i32 %q_ph32, 2
  %qph3 = icmp eq i32 %q_ph32, 3
  %nsr_ph = fneg double %sr_ph
  %ncr_ph = fneg double %cr_ph
  %sph1 = select i1 %qph1, double %cr_ph, double %sr_ph
  %sph2 = select i1 %qph2, double %nsr_ph, double %sph1
  %sph_a = select i1 %qph3, double %ncr_ph, double %sph2
  %x_neg = fcmp olt double %x, 0.0
  %nsph_a = fneg double %sph_a
  %sph_f = select i1 %x_neg, double %nsph_a, double %sph_a
  %cph1 = select i1 %qph1, double %nsr_ph, double %cr_ph
  %cph2 = select i1 %qph2, double %ncr_ph, double %cph1
  %cph_f = select i1 %qph3, double %sr_ph, double %cph2
  store double %sph_f, ptr %out_s, align 8
  store double %cph_f, ptr %out_c, align 8
  ret void
do_cw:
  %k_bits = call i64 @reduce_cw(double %x, ptr %ph_hi, ptr %ph_lo)
  %r_hi = load double, ptr %ph_hi, align 8
  %r_lo = load double, ptr %ph_lo, align 8
  %sr = call double @kernel_sin_dd(double %r_hi, double %r_lo)
  %cr = call double @kernel_cos_dd(double %r_hi, double %r_lo)
  %q = and i64 %k_bits, 3
  %q1 = icmp eq i64 %q, 1
  %q2 = icmp eq i64 %q, 2
  %q3 = icmp eq i64 %q, 3
  %nsr = fneg double %sr
  %ncr = fneg double %cr
  %s1 = select i1 %q1, double %cr, double %sr
  %s2 = select i1 %q2, double %nsr, double %s1
  %sf = select i1 %q3, double %ncr, double %s2
  %c1 = select i1 %q1, double %nsr, double %cr
  %c2 = select i1 %q2, double %ncr, double %c1
  %cf = select i1 %q3, double %sr, double %c2
  store double %sf, ptr %out_s, align 8
  store double %cf, ptr %out_c, align 8
  ret void
}

; API: FP64: Sine of an angle in radians.
define dso_local double @lml_sin(double %x) nounwind memory(none) {
entry:
  %ph_hi = alloca double, align 8
  %ph_lo = alloca double, align 8
  %ax = call double @llvm.fabs.f64(double %x)
  %bad = fcmp uge double %ax, f0x7FF0000000000000
  br i1 %bad, label %ret_nan, label %chk_tiny
ret_nan:
  ret double f0x7FF8000000000000
chk_tiny:
  %tiny = fcmp olt double %ax, f0x3E40000000000000 ; 2^-27 (preserves -0.0 & subnormals)
  br i1 %tiny, label %ret_x, label %chk_huge
ret_x:
  ret double %x
chk_huge:
  %huge = fcmp oge double %ax, 1048576.0
  br i1 %huge, label %do_ph, label %do_cw
do_ph:
  %q_ph = call i32 @payne_hanek_reduce(double %ax, ptr %ph_hi, ptr %ph_lo)
  %r_ph_hi = load double, ptr %ph_hi, align 8
  %r_ph_lo = load double, ptr %ph_lo, align 8
  %x_neg = fcmp olt double %x, 0.0
  %x_neg_i = zext i1 %x_neg to i32
  %x_flip = shl i32 %x_neg_i, 1
  %q_ph_s = xor i32 %q_ph, %x_flip
  br label %eval
do_cw:
  %kd = fmul double %x, f0x3FE45F306DC9C883
  %k_sh = fadd double %kd, 6755399441055744.0
  %kr = fsub double %k_sh, 6755399441055744.0
  %k_bits = bitcast double %k_sh to i64
  %q_cw64 = and i64 %k_bits, 3
  %q_cw = trunc i64 %q_cw64 to i32
  %r0 = call double @llvm.fmuladd.f64(double %kr, double f0xBFF921FB54400000, double %x)
  %w1 = fmul double %kr, f0xBDD0B4611A600000
  %r1 = fadd double %r0, %w1
  %e1 = fsub double %r0, %r1
  %t1 = fadd double %e1, %w1
  %w2 = fmul double %kr, f0xBBA3198A2E037073
  %lo0 = fadd double %t1, %w2
  %r_cw_hi = fadd double %r1, %lo0
  %r_df = fsub double %r1, %r_cw_hi
  %r_cw_lo = fadd double %r_df, %lo0
  br label %eval
eval:
  %r_hi = phi double [ %r_ph_hi, %do_ph ], [ %r_cw_hi, %do_cw ]
  %r_lo = phi double [ %r_ph_lo, %do_ph ], [ %r_cw_lo, %do_cw ]
  %q = phi i32 [ %q_ph_s, %do_ph ], [ %q_cw, %do_cw ]
  %b0 = and i32 %q, 1
  %is_cos = icmp ne i32 %b0, 0
  %b1 = and i32 %q, 2
  %is_neg = icmp ne i32 %b1, 0
  br i1 %is_cos, label %eval_cos, label %eval_sin
eval_sin:
  %sv = call double @kernel_sin_dd(double %r_hi, double %r_lo)
  %nsv = fneg double %sv
  %res_s = select i1 %is_neg, double %nsv, double %sv
  ret double %res_s
eval_cos:
  %cv = call double @kernel_cos_dd(double %r_hi, double %r_lo)
  %ncv = fneg double %cv
  %res_c = select i1 %is_neg, double %ncv, double %cv
  ret double %res_c
}

; API: FP64: Cosine of an angle in radians.
define dso_local double @lml_cos(double %x) nounwind memory(none) {
entry:
  %ph_hi = alloca double, align 8
  %ph_lo = alloca double, align 8
  %ax = call double @llvm.fabs.f64(double %x)
  %bad = fcmp uge double %ax, f0x7FF0000000000000
  br i1 %bad, label %ret_nan, label %chk_tiny
ret_nan:
  ret double f0x7FF8000000000000
chk_tiny:
  %tiny = fcmp olt double %ax, f0x3E40000000000000
  br i1 %tiny, label %ret_one, label %chk_huge
ret_one:
  ret double 1.0
chk_huge:
  %huge = fcmp oge double %ax, 1048576.0
  br i1 %huge, label %do_ph, label %do_cw
do_ph:
  %q_ph0 = call i32 @payne_hanek_reduce(double %ax, ptr %ph_hi, ptr %ph_lo)
  %r_ph_hi = load double, ptr %ph_hi, align 8
  %r_ph_lo = load double, ptr %ph_lo, align 8
  %q_ph = add i32 %q_ph0, 1
  br label %eval
do_cw:
  %kd = fmul double %x, f0x3FE45F306DC9C883
  %k_sh = fadd double %kd, 6755399441055744.0
  %kr = fsub double %k_sh, 6755399441055744.0
  %k_bits = bitcast double %k_sh to i64
  %kp1 = add i64 %k_bits, 1
  %q_cw64 = and i64 %kp1, 3
  %q_cw = trunc i64 %q_cw64 to i32
  %r0 = call double @llvm.fmuladd.f64(double %kr, double f0xBFF921FB54400000, double %x)
  %w1 = fmul double %kr, f0xBDD0B4611A600000
  %r1 = fadd double %r0, %w1
  %e1 = fsub double %r0, %r1
  %t1 = fadd double %e1, %w1
  %w2 = fmul double %kr, f0xBBA3198A2E037073
  %lo0 = fadd double %t1, %w2
  %r_cw_hi = fadd double %r1, %lo0
  %r_df = fsub double %r1, %r_cw_hi
  %r_cw_lo = fadd double %r_df, %lo0
  br label %eval
eval:
  %r_hi = phi double [ %r_ph_hi, %do_ph ], [ %r_cw_hi, %do_cw ]
  %r_lo = phi double [ %r_ph_lo, %do_ph ], [ %r_cw_lo, %do_cw ]
  %q = phi i32 [ %q_ph, %do_ph ], [ %q_cw, %do_cw ]
  %b0 = and i32 %q, 1
  %is_cos = icmp ne i32 %b0, 0
  %b1 = and i32 %q, 2
  %is_neg = icmp ne i32 %b1, 0
  br i1 %is_cos, label %eval_cos, label %eval_sin
eval_sin:
  %sv = call double @kernel_sin_dd(double %r_hi, double %r_lo)
  %nsv = fneg double %sv
  %res_s = select i1 %is_neg, double %nsv, double %sv
  ret double %res_s
eval_cos:
  %cv = call double @kernel_cos_dd(double %r_hi, double %r_lo)
  %ncv = fneg double %cv
  %res_c = select i1 %is_neg, double %ncv, double %cv
  ret double %res_c
}

; Taylor coefficients (-1)^i/(2i+1)! and (-1)^i/(2i)! on [-pi/4,pi/4].
@sinc_series = private unnamed_addr constant [11 x [2 x double]] [
  [2 x double] [double f0x3FF0000000000000, double f0x0000000000000000],
  [2 x double] [double f0xBFC5555555555555, double f0xBC65555555555555],
  [2 x double] [double f0x3F81111111111111, double f0x3C01111111111111],
  [2 x double] [double f0xBF2A01A01A01A01A, double f0xBB6A01A01A01A01A],
  [2 x double] [double f0x3EC71DE3A556C734, double f0xBB6C154F8DDC6C00],
  [2 x double] [double f0xBE5AE64567F544E4, double f0x3AFC062E06D1F209],
  [2 x double] [double f0x3DE6124613A86D09, double f0x3A8F28E0CC748EBE],
  [2 x double] [double f0xBD6AE7F3E733B81F, double f0xB9E1D8656B0EE8CB],
  [2 x double] [double f0x3CE952C77030AD4A, double f0x398AC981465DDC6C],
  [2 x double] [double f0xBC62F49B46814157, double f0xB8F2650F61DBDCB4],
  [2 x double] [double f0x3BD71B8EF6DCF572, double f0xB87D043AE40C4647]
], align 8

@cos_series = private unnamed_addr constant [11 x [2 x double]] [
  [2 x double] [double f0x3FF0000000000000, double f0x0000000000000000],
  [2 x double] [double f0xBFE0000000000000, double f0x0000000000000000],
  [2 x double] [double f0x3FA5555555555555, double f0x3C45555555555555],
  [2 x double] [double f0xBF56C16C16C16C17, double f0x3BEF49F49F49F49F],
  [2 x double] [double f0x3EFA01A01A01A01A, double f0x3B3A01A01A01A01A],
  [2 x double] [double f0xBE927E4FB7789F5C, double f0xBB3CBBC05B4FA99A],
  [2 x double] [double f0x3E21EED8EFF8D898, double f0xBAC2AEC959E14C06],
  [2 x double] [double f0xBDA93974A8C07C9D, double f0xBA305D6F8A2EFD1F],
  [2 x double] [double f0x3D2AE7F3E733B81F, double f0x39A1D8656B0EE8CB],
  [2 x double] [double f0xBCA6827863B97D97, double f0xB94EEC01221A8B0B],
  [2 x double] [double f0x3C1E542BA4020225, double f0x387EA72B4AFE3C2F]
], align 8

; API: FP64: Tangent of an angle in radians. Near odd multiples of π/2 small changes in input can dominate.
define dso_local double @lml_tan(double %x) nounwind memory(none) {
entry:
  %hi = alloca double, align 8
  %lo = alloca double, align 8
  %ax = call double @llvm.fabs.f64(double %x)
  %bad = fcmp uge double %ax, f0x7FF0000000000000
  br i1 %bad, label %nan, label %finite
nan:
  ret double f0x7FF8000000000000
finite:
  %tiny = fcmp olt double %ax, f0x3E40000000000000
  br i1 %tiny, label %unchanged, label %reduce
unchanged:
  ret double %x
reduce:
  %large = fcmp oge double %ax, 1048576.0
  br i1 %large, label %huge, label %cw
huge:
  %qp = call i32 @payne_hanek_reduce(double %ax, ptr %hi, ptr %lo)
  %op = trunc i32 %qp to i1
  br label %kernel
cw:
  %qc = call i64 @reduce_cw(double %ax, ptr %hi, ptr %lo)
  %oc = trunc i64 %qc to i1
  br label %kernel
kernel:
  %odd = phi i1 [ %op, %huge ], [ %oc, %cw ]
  %rh = load double, ptr %hi, align 8
  %rl = load double, ptr %lo, align 8
  %z = call { double, double } @dd_mul(double %rh, double %rl, double %rh, double %rl)
  %zh = extractvalue { double, double } %z, 0
  %zl = extractvalue { double, double } %z, 1
  %p = call { double, double } @dd_poly(double %zh, double %zl, ptr @sinc_series, i32 10)
  %ph = extractvalue { double, double } %p, 0
  %pl = extractvalue { double, double } %p, 1
  %s = call { double, double } @dd_mul(double %rh, double %rl, double %ph, double %pl)
  %sh = extractvalue { double, double } %s, 0
  %sl = extractvalue { double, double } %s, 1
  %c = call { double, double } @dd_poly(double %zh, double %zl, ptr @cos_series, i32 10)
  %ch = extractvalue { double, double } %c, 0
  %cl = extractvalue { double, double } %c, 1
  ; Odd quadrants use -cos(r)/sin(r). Round only the quotient.
  %nh = select i1 %odd, double %ch, double %sh
  %nl = select i1 %odd, double %cl, double %sl
  %dh = select i1 %odd, double %sh, double %ch
  %dl = select i1 %odd, double %sl, double %cl
  %q = call { double, double } @dd_div(double %nh, double %nl, double %dh, double %dl)
  %v = extractvalue { double, double } %q, 0
  %negative = fcmp olt double %x, 0.0
  %flip = xor i1 %negative, %odd
  %nv = fneg double %v
  %res = select i1 %flip, double %nv, double %v
  ret double %res
}

; ============================================================================
; atan(x), atan2(y, x), asin(x), acos(x) -- fdlibm atan and compensated angle reduction (<= 1 ULP)
; ============================================================================

; API: FP64: Principal arctangent in radians. Use atan2 for explicit quadrants.
define dso_local double @lml_atan(double %x_in) nounwind memory(none) {
entry:
  %is_nan = fcmp uno double %x_in, %x_in
  br i1 %is_nan, label %ret_x, label %chk_inf
ret_x:
  ret double %x_in
chk_inf:
  %ax = call double @llvm.fabs.f64(double %x_in)
  %is_inf = fcmp oeq double %ax, f0x7FF0000000000000
  br i1 %is_inf, label %ret_pio2, label %chk_small
ret_pio2:
  %sp = call double @llvm.copysign.f64(double f0x3FF921FB54442D18, double %x_in)
  ret double %sp
chk_small:
  %tiny = fcmp olt double %ax, f0x3E30000000000000 ; 2^-28
  br i1 %tiny, label %ret_x, label %chk_id0
chk_id0:
  ; Interval split: < 7/16 (0.4375) -> id=0
  %lt0 = fcmp olt double %ax, 0.4375
  br i1 %lt0, label %eval_poly, label %chk_id1
chk_id1:
  ; < 11/16 (0.6875) -> id=1, x = (2*ax - 1)/(2 + ax)
  %lt1 = fcmp olt double %ax, 0.6875
  br i1 %lt1, label %do_id1, label %chk_id2
do_id1:
  %n1 = call double @llvm.fmuladd.f64(double 2.0, double %ax, double -1.0)
  %d1 = fadd double 2.0, %ax
  %x1 = fdiv double %n1, %d1
  br label %eval_poly
chk_id2:
  ; < 19/16 (1.1875) -> id=2, x = (ax - 1)/(ax + 1)
  %lt2 = fcmp olt double %ax, 1.1875
  br i1 %lt2, label %do_id2, label %chk_id3
do_id2:
  %n2 = fsub double %ax, 1.0
  %d2 = fadd double %ax, 1.0
  %x2 = fdiv double %n2, %d2
  br label %eval_poly
chk_id3:
  ; < 39/16 (2.4375) -> id=3, x = (ax - 1.5)/(1 + 1.5*ax)
  %lt3 = fcmp olt double %ax, 2.4375
  br i1 %lt3, label %do_id3, label %do_id4
do_id3:
  %n3 = fsub double %ax, 1.5
  %d3 = call double @llvm.fmuladd.f64(double 1.5, double %ax, double 1.0)
  %x3 = fdiv double %n3, %d3
  br label %eval_poly
do_id4:
  ; >= 39/16 -> id=4, x = -1 / ax
  %x4 = fdiv double -1.0, %ax
  br label %eval_poly
eval_poly:
  %id = phi i64 [ 0, %chk_id0 ], [ 1, %do_id1 ], [ 2, %do_id2 ], [ 3, %do_id3 ], [ 4, %do_id4 ]
  %xr = phi double [ %ax, %chk_id0 ], [ %x1, %do_id1 ], [ %x2, %do_id2 ], [ %x3, %do_id3 ], [ %x4, %do_id4 ]
  %z = fmul double %xr, %xr
  %w = fmul double %z, %z
  ; Even terms: aT0, aT2, aT4, aT6, aT8, aT10
  %e1 = call double @llvm.fmuladd.f64(double %w, double f0x3F90AD3AE322DA11, double f0x3FA97B4B24760DEB)
  %e2 = call double @llvm.fmuladd.f64(double %w, double %e1, double f0x3FB10D66A0D03D51)
  %e3 = call double @llvm.fmuladd.f64(double %w, double %e2, double f0x3FB745CDC54C206E)
  %e4 = call double @llvm.fmuladd.f64(double %w, double %e3, double f0x3FC24924920083FF)
  %e5 = call double @llvm.fmuladd.f64(double %w, double %e4, double f0x3FD555555555550D)
  %s1 = fmul double %z, %e5
  ; Odd terms: aT1, aT3, aT5, aT7, aT9
  %o1 = call double @llvm.fmuladd.f64(double %w, double f0xBFA2B4442C6A6C2F, double f0xBFADDE2D52DEFD9A)
  %o2 = call double @llvm.fmuladd.f64(double %w, double %o1, double f0xBFB3B0F2AF749A6D)
  %o3 = call double @llvm.fmuladd.f64(double %w, double %o2, double f0xBFBC71C6FE231671)
  %o4 = call double @llvm.fmuladd.f64(double %w, double %o3, double f0xBFC999999998EBC4)
  %s2 = fmul double %w, %o4
  %sum_s = fadd double %s1, %s2
  %corr = fmul double %xr, %sum_s
  %hi_p = getelementptr [5 x double], ptr @g_atan_hi, i64 0, i64 %id
  %lo_p = getelementptr [5 x double], ptr @g_atan_lo, i64 0, i64 %id
  %ahi = load double, ptr %hi_p, align 8
  %alo = load double, ptr %lo_p, align 8
  %t0 = fsub double %corr, %alo
  %t1 = fsub double %xr, %t0
  %mag = fadd double %ahi, %t1
  %res = call double @llvm.copysign.f64(double %mag, double %x_in)
  ret double %res
}

; atan(t) / t = sum (-t^2)^i/(2i+1). After reduction |t| <=
; sqrt(2)-1, so the first omitted term is below 3e-22.
@atan_series = private unnamed_addr constant [26 x [2 x double]] [
  [2 x double] [double f0x3FF0000000000000, double f0x0000000000000000],
  [2 x double] [double f0xBFD5555555555555, double f0xBC75555555555555],
  [2 x double] [double f0x3FC999999999999A, double f0xBC6999999999999A],
  [2 x double] [double f0xBFC2492492492492, double f0xBC62492492492492],
  [2 x double] [double f0x3FBC71C71C71C71C, double f0x3C5C71C71C71C71C],
  [2 x double] [double f0xBFB745D1745D1746, double f0x3C4745D1745D1746],
  [2 x double] [double f0x3FB3B13B13B13B14, double f0xBC53B13B13B13B14],
  [2 x double] [double f0xBFB1111111111111, double f0xBC31111111111111],
  [2 x double] [double f0x3FAE1E1E1E1E1E1E, double f0x3C2E1E1E1E1E1E1E],
  [2 x double] [double f0xBFAAF286BCA1AF28, double f0xBC4AF286BCA1AF28],
  [2 x double] [double f0x3FA8618618618618, double f0x3C48618618618618],
  [2 x double] [double f0xBFA642C8590B2164, double f0xBC3642C8590B2164],
  [2 x double] [double f0x3FA47AE147AE147B, double f0xBC2EB851EB851EB8],
  [2 x double] [double f0xBFA2F684BDA12F68, double f0xBC42F684BDA12F68],
  [2 x double] [double f0x3FA1A7B9611A7B96, double f0x3C21A7B9611A7B96],
  [2 x double] [double f0xBFA0842108421084, double f0xBC30842108421084],
  [2 x double] [double f0x3F9F07C1F07C1F08, double f0xBC2F07C1F07C1F08],
  [2 x double] [double f0xBF9D41D41D41D41D, double f0xBC30750750750750],
  [2 x double] [double f0x3F9BACF914C1BAD0, double f0xBC3BACF914C1BAD0],
  [2 x double] [double f0xBF9A41A41A41A41A, double f0xBC30690690690690],
  [2 x double] [double f0x3F98F9C18F9C18FA, double f0xBC2F3831F3831F38],
  [2 x double] [double f0xBF97D05F417D05F4, double f0xBC17D05F417D05F4],
  [2 x double] [double f0x3F96C16C16C16C17, double f0xBC2F49F49F49F49F],
  [2 x double] [double f0xBF95C9882B931057, double f0xBC2310572620AE4C],
  [2 x double] [double f0x3F94E5E0A72F0539, double f0x3C3E0A72F0539783],
  [2 x double] [double f0xBF94141414141414, double f0xBC14141414141414]
], align 8

; Nonnegative magnitudes, at least one nonzero and scaled near one.
; Use the smaller ratio, then rotate by pi/4 if it exceeds tan(pi/8).
define internal double @angle_dd(double %yh, double %yl, double %xh, double %xl, i1 %left) nounwind memory(none) {
entry:
  %swap = fcmp ogt double %yh, %xh
  %nh = select i1 %swap, double %xh, double %yh
  %nl = select i1 %swap, double %xl, double %yl
  %dh = select i1 %swap, double %yh, double %xh
  %dl = select i1 %swap, double %yl, double %xl
  %r = call { double, double } @dd_div(double %nh, double %nl, double %dh, double %dl)
  %rh = extractvalue { double, double } %r, 0
  %rl = extractvalue { double, double } %r, 1
  %rotate = fcmp ogt double %rh, f0x3FDA827999FCEF32
  br i1 %rotate, label %rotate45, label %kernel
rotate45:
  %a = call { double, double } @dd_add(double %rh, double %rl, double -1.0, double 0.0)
  %ah = extractvalue { double, double } %a, 0
  %al = extractvalue { double, double } %a, 1
  %b = call { double, double } @dd_add(double %rh, double %rl, double 1.0, double 0.0)
  %bh = extractvalue { double, double } %b, 0
  %bl = extractvalue { double, double } %b, 1
  %u = call { double, double } @dd_div(double %ah, double %al, double %bh, double %bl)
  %uh = extractvalue { double, double } %u, 0
  %ul = extractvalue { double, double } %u, 1
  br label %kernel
kernel:
  %th = phi double [ %rh, %entry ], [ %uh, %rotate45 ]
  %tl = phi double [ %rl, %entry ], [ %ul, %rotate45 ]
  %z = call { double, double } @dd_mul(double %th, double %tl, double %th, double %tl)
  %zh = extractvalue { double, double } %z, 0
  %zl = extractvalue { double, double } %z, 1
  %p = call { double, double } @dd_poly(double %zh, double %zl, ptr @atan_series, i32 25)
  %ph = extractvalue { double, double } %p, 0
  %pl = extractvalue { double, double } %p, 1
  %v = call { double, double } @dd_mul(double %th, double %tl, double %ph, double %pl)
  %vh = extractvalue { double, double } %v, 0
  %vl = extractvalue { double, double } %v, 1
  ; Restore pi/4, pi/2 and pi without rounding intermediate angles.
  %baseh = select i1 %rotate, double f0x3FE921FB54442D18, double 0.0
  %basel = select i1 %rotate, double f0x3C81A62633145C07, double 0.0
  %w = call { double, double } @dd_add(double %baseh, double %basel, double %vh, double %vl)
  %wh = extractvalue { double, double } %w, 0
  %wl = extractvalue { double, double } %w, 1
  %nwh = fneg double %wh
  %nwl = fneg double %wl
  %comp = call { double, double } @dd_add(double f0x3FF921FB54442D18, double f0x3C91A62633145C07, double %nwh, double %nwl)
  %comph = extractvalue { double, double } %comp, 0
  %compl = extractvalue { double, double } %comp, 1
  %fh = select i1 %swap, double %comph, double %wh
  %fl = select i1 %swap, double %compl, double %wl
  %nfh = fneg double %fh
  %nfl = fneg double %fl
  %supp = call { double, double } @dd_add(double f0x400921FB54442D18, double f0x3CA1A62633145C07, double %nfh, double %nfl)
  %supph = extractvalue { double, double } %supp, 0
  %angle = select i1 %left, double %supph, double %fh
  ret double %angle
}

; API: FP64: Return the quadrant-aware angle in radians. Argument order is y, then x.
define dso_local double @lml_atan2(double %y, double %x) nounwind memory(none) {
entry:
  %ny = fcmp uno double %y, %y
  %nx = fcmp uno double %x, %x
  %any_nan = or i1 %ny, %nx
  br i1 %any_nan, label %ret_nan, label %chk_x0
ret_nan:
  ret double f0x7FF8000000000000
chk_x0:
  %ax = call double @llvm.fabs.f64(double %x)
  %ay = call double @llvm.fabs.f64(double %y)
  %x_is_0 = fcmp oeq double %ax, 0.0
  br i1 %x_is_0, label %on_x0, label %chk_y0
on_x0:
  %y_is_0 = fcmp oeq double %ay, 0.0
  br i1 %y_is_0, label %both_zero, label %x0_ynz
both_zero:
  %xb = bitcast double %x to i64
  %xneg = icmp slt i64 %xb, 0
  %zmag = select i1 %xneg, double f0x400921FB54442D18, double 0.0
  %zres = call double @llvm.copysign.f64(double %zmag, double %y)
  ret double %zres
x0_ynz:
  %p2 = call double @llvm.copysign.f64(double f0x3FF921FB54442D18, double %y)
  ret double %p2
chk_y0:
  %y_is_0b = fcmp oeq double %ay, 0.0
  br i1 %y_is_0b, label %on_y0, label %chk_inf
on_y0:
  %xlt0 = fcmp olt double %x, 0.0
  %ymag = select i1 %xlt0, double f0x400921FB54442D18, double 0.0
  %yres = call double @llvm.copysign.f64(double %ymag, double %y)
  ret double %yres
chk_inf:
  %x_inf = fcmp oeq double %ax, f0x7FF0000000000000
  %y_inf = fcmp oeq double %ay, f0x7FF0000000000000
  %both_inf = and i1 %x_inf, %y_inf
  br i1 %both_inf, label %on_both_inf, label %general
on_both_inf:
  %xn_i = fcmp olt double %x, 0.0
  %ang_i = select i1 %xn_i, double f0x4002D97C7F3321D2, double f0x3FE921FB54442D18 ; 3*pi/4 or pi/4
  %ires = call double @llvm.copysign.f64(double %ang_i, double %y)
  ret double %ires
general:
  %left = fcmp olt double %x, 0.0
  ; At extreme ratios round the original division directly (including
  ; subnormal results), or return the limiting angle for a vertical ray.
  %ratio = fdiv double %ay, %ax
  %small = fcmp olt double %ratio, f0x3C80000000000000
  br i1 %small, label %horizontal, label %check_large
horizontal:
  %flat = select i1 %left, double f0x400921FB54442D18, double %ratio
  %signed = call double @llvm.copysign.f64(double %flat, double %y)
  ret double %signed
check_large:
  %large = fcmp ogt double %ratio, f0x4360000000000000
  br i1 %large, label %x0_ynz, label %scaled
scaled:
  %e = call i32 @binary_exponent(double %ax)
  %k = sub i32 0, %e
  %xs = call double @lml_ldexp(double %ax, i32 %k)
  %ys = call double @lml_ldexp(double %ay, i32 %k)
  %mag = call double @angle_dd(double %ys, double 0.0, double %xs, double 0.0, i1 %left)
  %res = call double @llvm.copysign.f64(double %mag, double %y)
  ret double %res
}

; Construct the unit-circle ordinate from 1 - x*x including the product
; residual. Both inverse functions use the same compensated angle kernel.
define internal double @unit_angle(double %x, i1 %acos) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %bad = fcmp ugt double %ax, 1.0
  br i1 %bad, label %invalid, label %check_end
invalid:
  ret double f0x7FF8000000000000
check_end:
  %negative = fcmp olt double %x, 0.0
  %end = fcmp oeq double %ax, 1.0
  br i1 %end, label %endpoint, label %check_tiny
endpoint:
  %ac = select i1 %negative, double f0x400921FB54442D18, double 0.0
  %value = select i1 %acos, double %ac, double f0x3FF921FB54442D18
  ret double %value
check_tiny:
  %tiny = fcmp olt double %ax, f0x3C80000000000000
  br i1 %tiny, label %near_zero, label %compute
near_zero:
  %limit = select i1 %acos, double f0x3FF921FB54442D18, double %ax
  ret double %limit
compute:
  %nx = fneg double %ax
  %p = call { double, double } @dd_two_prod(double %nx, double %ax)
  %ph = extractvalue { double, double } %p, 0
  %pl = extractvalue { double, double } %p, 1
  %d = call { double, double } @dd_add(double 1.0, double 0.0, double %ph, double %pl)
  %dh = extractvalue { double, double } %d, 0
  %dl = extractvalue { double, double } %d, 1
  %r = call { double, double } @dd_sqrt(double %dh, double %dl)
  %rh = extractvalue { double, double } %r, 0
  %rl = extractvalue { double, double } %r, 1
  %yh = select i1 %acos, double %rh, double %ax
  %yl = select i1 %acos, double %rl, double 0.0
  %xh = select i1 %acos, double %ax, double %rh
  %xl = select i1 %acos, double 0.0, double %rl
  %left = and i1 %acos, %negative
  %angle = call double @angle_dd(double %yh, double %yl, double %xh, double %xl, i1 %left)
  ret double %angle
}

; API: FP64: Principal arcsine in radians for inputs in [-1,1]. Does not clamp out-of-range inputs.
define dso_local double @lml_asin(double %x) nounwind memory(none) {
entry:
  %mag = call double @unit_angle(double %x, i1 false)
  %res = call double @llvm.copysign.f64(double %mag, double %x)
  ret double %res
}

; API: FP64: Principal arccosine in radians for inputs in [-1,1]. Does not clamp out-of-range inputs.
define dso_local double @lml_acos(double %x) nounwind memory(none) {
entry:
  %res = call double @unit_angle(double %x, i1 true)
  ret double %res
}

; ============================================================================
; Double-double helpers (Dekker TwoSum / TwoProd, zero hardware FMA required)
; & IEEE-754 pow(x, y), cbrt(x), hypot(x, y), sinh/cosh/tanh, fmod(x, y)
; ============================================================================

define hidden { double, double } @lml_math_two_sum_f64(double %a, double %b) nounwind memory(none) alwaysinline {
entry:
  %s = fadd double %a, %b
  %v = fsub double %s, %a
  %sv = fsub double %s, %v
  %da = fsub double %a, %sv
  %db = fsub double %b, %v
  %e = fadd double %da, %db
  %r0 = insertvalue { double, double } poison, double %s, 0
  %r1 = insertvalue { double, double } %r0, double %e, 1
  ret { double, double } %r1
}

define internal { double, double } @dd_two_prod(double %a, double %b) nounwind memory(none) alwaysinline {
entry:
  %p = fmul double %a, %b
  %ca = fmul double %a, 134217729.0 ; 2^27 + 1
  %ca_d = fsub double %ca, %a
  %ah = fsub double %ca, %ca_d
  %al = fsub double %a, %ah
  %cb = fmul double %b, 134217729.0
  %cb_d = fsub double %cb, %b
  %bh = fsub double %cb, %cb_d
  %bl = fsub double %b, %bh
  %ahbh = fmul double %ah, %bh
  %e0 = fsub double %ahbh, %p
  %ahbl = fmul double %ah, %bl
  %e1 = fadd double %e0, %ahbl
  %albh = fmul double %al, %bh
  %e2 = fadd double %e1, %albh
  %albl = fmul double %al, %bl
  %err = fadd double %e2, %albl
  %r0 = insertvalue { double, double } poison, double %p, 0
  %r1 = insertvalue { double, double } %r0, double %err, 1
  ret { double, double } %r1
}

define internal { double, double } @dd_mul(double %ah, double %al, double %bh, double %bl) nounwind memory(none) {
entry:
  %tp = call { double, double } @dd_two_prod(double %ah, double %bh)
  %ph = extractvalue { double, double } %tp, 0
  %pl0 = extractvalue { double, double } %tp, 1
  %t1 = fmul double %ah, %bl
  %t2 = fmul double %al, %bh
  %t12 = fadd double %t1, %t2
  %pl = fadd double %pl0, %t12
  %res = call { double, double } @lml_math_two_sum_f64(double %ph, double %pl)
  ret { double, double } %res
}

define internal { double, double } @dd_add(double %ah, double %al, double %bh, double %bl) nounwind memory(none) {
entry:
  %s = call { double, double } @lml_math_two_sum_f64(double %ah, double %bh)
  %sh = extractvalue { double, double } %s, 0
  %sl = extractvalue { double, double } %s, 1
  %tails = fadd double %al, %bl
  %lo = fadd double %sl, %tails
  %result = call { double, double } @lml_math_two_sum_f64(double %sh, double %lo)
  ret { double, double } %result
}

; Correct the rounded quotient with (a - q*b)/b, including both tails.
define internal { double, double } @dd_div(double %ah, double %al, double %bh, double %bl) nounwind memory(none) {
entry:
  %q = fdiv double %ah, %bh
  %p = call { double, double } @dd_two_prod(double %q, double %bh)
  %ph = extractvalue { double, double } %p, 0
  %pl = extractvalue { double, double } %p, 1
  %d = fsub double %ah, %ph
  %r = fsub double %d, %pl
  %t = fmul double %q, %bl
  %u = fsub double %al, %t
  %rem = fadd double %r, %u
  %corr = fdiv double %rem, %bh
  %result = call { double, double } @lml_math_two_sum_f64(double %q, double %corr)
  ret { double, double } %result
}

; Positive, scaled radicand. Recover the square's rounding error before
; taking the Newton step so the result can also feed a later division.
define internal { double, double } @dd_sqrt(double %ah, double %al) nounwind memory(none) {
entry:
  %q = call double @llvm.sqrt.f64(double %ah)
  %p = call { double, double } @dd_two_prod(double %q, double %q)
  %ph = extractvalue { double, double } %p, 0
  %pl = extractvalue { double, double } %p, 1
  %d = fsub double %ah, %ph
  %t = fsub double %al, %pl
  %rem = fadd double %d, %t
  %den = fadd double %q, %q
  %corr = fdiv double %rem, %den
  %result = call { double, double } @lml_math_two_sum_f64(double %q, double %corr)
  ret { double, double } %result
}

; Tables contain coefficients in ascending order. Each pair holds
; RN(c) and RN(c - RN(c)) for the exact rational Taylor coefficient c.
define internal { double, double } @dd_poly(double %xh, double %xl, ptr captures(none) %coeff, i32 %degree) nounwind memory(argmem: read) {
entry:
  br label %horner
horner:
  %i = phi i32 [ %degree, %entry ], [ %next, %horner ]
  %ah = phi double [ 0.0, %entry ], [ %sh, %horner ]
  %al = phi double [ 0.0, %entry ], [ %sl, %horner ]
  %hi = getelementptr [2 x double], ptr %coeff, i32 %i, i32 0
  %lo = getelementptr [2 x double], ptr %coeff, i32 %i, i32 1
  %ch = load double, ptr %hi, align 8
  %cl = load double, ptr %lo, align 8
  %p = call { double, double } @dd_mul(double %ah, double %al, double %xh, double %xl)
  %ph = extractvalue { double, double } %p, 0
  %pl = extractvalue { double, double } %p, 1
  %s = call { double, double } @dd_add(double %ch, double %cl, double %ph, double %pl)
  %sh = extractvalue { double, double } %s, 0
  %sl = extractvalue { double, double } %s, 1
  %next = sub i32 %i, 1
  %more = icmp ne i32 %i, 0
  br i1 %more, label %horner, label %done
done:
  ret { double, double } %s
}

; Normalize any positive finite value, including a subnormal.
define internal i32 @binary_exponent(double %x) nounwind memory(none) {
entry:
  %bits = bitcast double %x to i64
  %field = lshr i64 %bits, 52
  %e = trunc i64 %field to i32
  %normal = sub i32 %e, 1023
  %zeros = call i64 @llvm.ctlz.i64(i64 %bits, i1 false)
  %lz = trunc i64 %zeros to i32
  %sub = sub i32 -1011, %lz
  %tiny = icmp eq i32 %e, 0
  %result = select i1 %tiny, i32 %sub, i32 %normal
  ret i32 %result
}

; Scale a normalized positive pair. For subnormals, round in units of
; 2^-1074. Only an exact half-integer high part needs the low part to
; break the tie. The integer encoding also works at the normal boundary.
define internal double @dd_scale(double %hi, double %lo, i32 %k) nounwind memory(none) {
entry:
  %e = call i32 @binary_exponent(double %hi)
  %total = add i32 %e, %k
  %sub = icmp slt i32 %total, -1022
  br i1 %sub, label %units, label %normal
normal:
  %res = call double @lml_ldexp(double %hi, i32 %k)
  ret double %res
units:
  %shift = add i32 %k, 1074
  %u = call double @lml_ldexp(double %hi, i32 %shift)
  %rn = call double @lml_rint(double %u)
  %frac = fsub double %u, %rn
  %upper = fcmp oeq double %frac, 0.5
  %lower = fcmp oeq double %frac, -0.5
  %pos = fcmp ogt double %lo, 0.0
  %neg = fcmp olt double %lo, 0.0
  %up = and i1 %upper, %pos
  %down = and i1 %lower, %neg
  %n = fptoui double %rn to i64
  %inc = zext i1 %up to i64
  %dec = zext i1 %down to i64
  %n1 = add i64 %n, %inc
  %bits = sub i64 %n1, %dec
  %rounded = bitcast i64 %bits to double
  ret double %rounded
}

; log(1+u) = s * sum 2*s^(2i)/(2i+1), s = u/(2+u).
; |s| <= 3 - 2*sqrt(2), through s^41 for both log1p and log2.
@log_series = private unnamed_addr constant [21 x [2 x double]] [
  [2 x double] [double f0x4000000000000000, double f0x0000000000000000],
  [2 x double] [double f0x3FE5555555555555, double f0x3C85555555555555],
  [2 x double] [double f0x3FD999999999999A, double f0xBC7999999999999A],
  [2 x double] [double f0x3FD2492492492492, double f0x3C72492492492492],
  [2 x double] [double f0x3FCC71C71C71C71C, double f0x3C6C71C71C71C71C],
  [2 x double] [double f0x3FC745D1745D1746, double f0xBC5745D1745D1746],
  [2 x double] [double f0x3FC3B13B13B13B14, double f0xBC63B13B13B13B14],
  [2 x double] [double f0x3FC1111111111111, double f0x3C41111111111111],
  [2 x double] [double f0x3FBE1E1E1E1E1E1E, double f0x3C3E1E1E1E1E1E1E],
  [2 x double] [double f0x3FBAF286BCA1AF28, double f0x3C5AF286BCA1AF28],
  [2 x double] [double f0x3FB8618618618618, double f0x3C58618618618618],
  [2 x double] [double f0x3FB642C8590B2164, double f0x3C4642C8590B2164],
  [2 x double] [double f0x3FB47AE147AE147B, double f0xBC3EB851EB851EB8],
  [2 x double] [double f0x3FB2F684BDA12F68, double f0x3C52F684BDA12F68],
  [2 x double] [double f0x3FB1A7B9611A7B96, double f0x3C31A7B9611A7B96],
  [2 x double] [double f0x3FB0842108421084, double f0x3C40842108421084],
  [2 x double] [double f0x3FAF07C1F07C1F08, double f0xBC3F07C1F07C1F08],
  [2 x double] [double f0x3FAD41D41D41D41D, double f0x3C40750750750750],
  [2 x double] [double f0x3FABACF914C1BAD0, double f0xBC4BACF914C1BAD0],
  [2 x double] [double f0x3FAA41A41A41A41A, double f0x3C40690690690690],
  [2 x double] [double f0x3FA8F9C18F9C18FA, double f0xBC3F3831F3831F38]
], align 8

define internal { double, double } @log1p_reduced(double %u) nounwind memory(none) {
entry:
  %v = call { double, double } @lml_math_two_sum_f64(double 2.0, double %u)
  %vh = extractvalue { double, double } %v, 0
  %vl = extractvalue { double, double } %v, 1
  %s = call { double, double } @dd_div(double %u, double 0.0, double %vh, double %vl)
  %sh = extractvalue { double, double } %s, 0
  %sl = extractvalue { double, double } %s, 1
  %z = call { double, double } @dd_mul(double %sh, double %sl, double %sh, double %sl)
  %zh = extractvalue { double, double } %z, 0
  %zl = extractvalue { double, double } %z, 1
  %p = call { double, double } @dd_poly(double %zh, double %zl, ptr @log_series, i32 20)
  %ph = extractvalue { double, double } %p, 0
  %pl = extractvalue { double, double } %p, 1
  %result = call { double, double } @dd_mul(double %sh, double %sl, double %ph, double %pl)
  ret { double, double } %result
}

; exp(r) on [-ln(2)/2, ln(2)/2], coefficients 1/i!
@exp_series = private unnamed_addr constant [22 x [2 x double]] [
  [2 x double] [double f0x3FF0000000000000, double f0x0000000000000000],
  [2 x double] [double f0x3FF0000000000000, double f0x0000000000000000],
  [2 x double] [double f0x3FE0000000000000, double f0x0000000000000000],
  [2 x double] [double f0x3FC5555555555555, double f0x3C65555555555555],
  [2 x double] [double f0x3FA5555555555555, double f0x3C45555555555555],
  [2 x double] [double f0x3F81111111111111, double f0x3C01111111111111],
  [2 x double] [double f0x3F56C16C16C16C17, double f0xBBEF49F49F49F49F],
  [2 x double] [double f0x3F2A01A01A01A01A, double f0x3B6A01A01A01A01A],
  [2 x double] [double f0x3EFA01A01A01A01A, double f0x3B3A01A01A01A01A],
  [2 x double] [double f0x3EC71DE3A556C734, double f0xBB6C154F8DDC6C00],
  [2 x double] [double f0x3E927E4FB7789F5C, double f0x3B3CBBC05B4FA99A],
  [2 x double] [double f0x3E5AE64567F544E4, double f0xBAFC062E06D1F209],
  [2 x double] [double f0x3E21EED8EFF8D898, double f0xBAC2AEC959E14C06],
  [2 x double] [double f0x3DE6124613A86D09, double f0x3A8F28E0CC748EBE],
  [2 x double] [double f0x3DA93974A8C07C9D, double f0x3A305D6F8A2EFD1F],
  [2 x double] [double f0x3D6AE7F3E733B81F, double f0x39E1D8656B0EE8CB],
  [2 x double] [double f0x3D2AE7F3E733B81F, double f0x39A1D8656B0EE8CB],
  [2 x double] [double f0x3CE952C77030AD4A, double f0x398AC981465DDC6C],
  [2 x double] [double f0x3CA6827863B97D97, double f0x394EEC01221A8B0B],
  [2 x double] [double f0x3C62F49B46814157, double f0x38F2650F61DBDCB4],
  [2 x double] [double f0x3C1E542BA4020225, double f0x387EA72B4AFE3C2F],
  [2 x double] [double f0x3BD71B8EF6DCF572, double f0xB87D043AE40C4647]
], align 8

; Double-double log2 for positive finite arguments.
define internal { double, double } @log2_dd(double %x) nounwind memory(none) {
entry:
  %bits0 = bitcast double %x to i64
  %exp0 = lshr i64 %bits0, 52
  %is_sub = icmp eq i64 %exp0, 0
  br i1 %is_sub, label %do_sub, label %extract
do_sub:
  %xs = fmul double %x, f0x4350000000000000 ; 2^54
  %bs = bitcast double %xs to i64
  br label %extract
extract:
  %bits = phi i64 [ %bits0, %entry ], [ %bs, %do_sub ]
  %ebias = phi i32 [ 1023, %entry ], [ 1077, %do_sub ]
  %eraw64 = lshr i64 %bits, 52
  %eraw = trunc i64 %eraw64 to i32
  %e0 = sub i32 %eraw, %ebias
  %mant_bits = and i64 %bits, 4503599627370495
  %m_bits = or i64 %mant_bits, 4607182418800017408
  %m0 = bitcast i64 %m_bits to double
  %gt_s2 = fcmp ogt double %m0, f0x3FF6A09E667F3BCD ; sqrt(2)
  %m_adj = fmul double %m0, 0.5
  %e_adj = add i32 %e0, 1
  %m = select i1 %gt_s2, double %m_adj, double %m0
  %e = select i1 %gt_s2, i32 %e_adj, i32 %e0

  %u = fsub double %m, 1.0
  %lm = call { double, double } @log1p_reduced(double %u)
  %lmh = extractvalue { double, double } %lm, 0
  %lml = extractvalue { double, double } %lm, 1

  ; log2(m) = ln(m) * (1/ln(2)) in double-double
  %l2m = call { double, double } @dd_mul(double %lmh, double %lml, double f0x3FF71547652B82FE, double f0x3C7777D0FFDA0D24)
  %l2mh = extractvalue { double, double } %l2m, 0
  %l2ml = extractvalue { double, double } %l2m, 1

  ; log2(x) = e + log2(m)
  %ed = sitofp i32 %e to double
  %rs0 = call { double, double } @lml_math_two_sum_f64(double %ed, double %l2mh)
  %rsh = extractvalue { double, double } %rs0, 0
  %rsl0 = extractvalue { double, double } %rs0, 1
  %rsl = fadd double %rsl0, %l2ml
  %res = call { double, double } @lml_math_two_sum_f64(double %rsh, double %rsl)
  ret { double, double } %res
}

; A true subnormal midpoint has the form odd * 2^-1075. Writing
; x = m * 2^e with m odd, this requires e*y = -1075 exactly and
; m^y integral. For dyadic y, test the latter by peeling off its
; denominator one exact integer square root at a time.
define internal i1 @pow_subnormal_tie(double %x, double %y) nounwind memory(none) {
entry:
  %bits = bitcast double %x to i64
  %field = lshr i64 %bits, 52
  %frac = and i64 %bits, 4503599627370495
  %normal = or i64 %frac, 4503599627370496
  %sub = icmp eq i64 %field, 0
  %sig = select i1 %sub, i64 %frac, i64 %normal
  %exp = select i1 %sub, i64 1, i64 %field
  %tz = call i64 @llvm.cttz.i64(i64 %sig, i1 false)
  %biased = add i64 %exp, %tz
  %e = sub i64 %biased, 1075
  %ed = sitofp i64 %e to double
  %prod = call { double, double } @dd_two_prod(double %ed, double %y)
  %ph = extractvalue { double, double } %prod, 0
  %pl = extractvalue { double, double } %prod, 1
  %match = fcmp oeq double %ph, -1075.0
  %exact = fcmp oeq double %pl, 0.0
  %candidate = and i1 %match, %exact
  br i1 %candidate, label %check, label %no
check:
  %odd = lshr i64 %sig, %tz
  %positive = fcmp ogt double %y, 0.0
  %unit = icmp eq i64 %odd, 1
  %possible = or i1 %positive, %unit
  br i1 %possible, label %loop, label %no
loop:
  %m = phi i64 [ %odd, %check ], [ %root, %peel ]
  %power = phi double [ %y, %check ], [ %twice, %peel ]
  %integer = call double @lml_trunc(double %power)
  %done = fcmp oeq double %power, %integer
  br i1 %done, label %yes, label %peel
peel:
  %md = uitofp i64 %m to double
  %r = call double @llvm.sqrt.f64(double %md)
  %root = fptoui double %r to i64
  %square = mul i64 %root, %root
  %perfect = icmp eq i64 %square, %m
  %twice = fadd double %power, %power
  br i1 %perfect, label %loop, label %no
yes:
  ret i1 true
no:
  ret i1 false
}

; Accurate positive-base power: finite x > 0 (x != 1.0), finite y != 0.0 -> <= 2 ULP (0 ULP on exact 2^n)
define internal double @pow_pos_dd(double %x, double %y) nounwind memory(none) {
entry:
  %l2 = call { double, double } @log2_dd(double %x)
  %l2h = extractvalue { double, double } %l2, 0
  %l2l = extractvalue { double, double } %l2, 1
  %pest = fmul double %y, %l2h
  %ovf0 = fcmp ogt double %pest, 1030.0
  br i1 %ovf0, label %ret_inf, label %chk_udf0
ret_inf:
  ret double f0x7FF0000000000000
chk_udf0:
  %udf0 = fcmp olt double %pest, -1080.0
  br i1 %udf0, label %ret_zero, label %mul_y
ret_zero:
  ret double 0.0
mul_y:
  %pp = call { double, double } @dd_mul(double %y, double 0.0, double %l2h, double %l2l)
  %ph = extractvalue { double, double } %pp, 0
  %pl = extractvalue { double, double } %pp, 1
  %ovf1a = fcmp ogt double %ph, 1024.0
  %ovf1b = fcmp oeq double %ph, 1024.0
  ; The overflow midpoint is 2^1024 * (1 - 2^-54).
  %ovf1c = fcmp oge double %pl, f0xBC971547652B82FE
  %ovf1bc = and i1 %ovf1b, %ovf1c
  %ovf1 = or i1 %ovf1a, %ovf1bc
  br i1 %ovf1, label %ret_inf, label %chk_udf1
chk_udf1:
  ; 2^-1075 is exactly halfway to the least subnormal, ties to zero.
  %below = fcmp olt double %ph, -1075.0
  %edge = fcmp oeq double %ph, -1075.0
  %nonpos = fcmp ole double %pl, 0.0
  %at_or_below = and i1 %edge, %nonpos
  %udf1 = or i1 %below, %at_or_below
  br i1 %udf1, label %ret_zero, label %do_exp2
do_exp2:
  %kr = call double @lml_rint(double %ph)
  %k = fptosi double %kr to i32
  %f0 = fsub double %ph, %kr
  %ff = call { double, double } @lml_math_two_sum_f64(double %f0, double %pl)
  %fh = extractvalue { double, double } %ff, 0
  %fl = extractvalue { double, double } %ff, 1
  %rr = call { double, double } @dd_mul(double %fh, double %fl, double f0x3FE62E42FEFA39EF, double f0x3C7ABC9E3B39803F)
  %rh = extractvalue { double, double } %rr, 0
  %rl = extractvalue { double, double } %rr, 1
  %ep = call { double, double } @dd_poly(double %rh, double %rl, ptr @exp_series, i32 21)
  %eph = extractvalue { double, double } %ep, 0
  %epl = extractvalue { double, double } %ep, 1
  %tiny = fcmp olt double %ph, -1022.0
  br i1 %tiny, label %check_tie, label %scale
check_tie:
  ; A log/exp approximation can leave a spurious tail at an exact tie.
  %tie = call i1 @pow_subnormal_tie(double %x, double %y)
  %tail = select i1 %tie, double 0.0, double %epl
  br label %scale
scale:
  %lo = phi double [ %tail, %check_tie ], [ %epl, %do_exp2 ]
  %res = call double @dd_scale(double %eph, double %lo, i32 %k)
  ret double %res
}

; API: FP64: Raise the first argument to the second. Negative finite bases require integer exponents for real results.
define dso_local double @lml_pow(double %x, double %y) nounwind memory(none) {
entry:
  ; IEEE-754 / C99 F.9.4.4 special values
  %y_z = fcmp oeq double %y, 0.0
  br i1 %y_z, label %ret_one, label %chk_x1
ret_one:
  ret double 1.0
chk_x1:
  %x_1 = fcmp oeq double %x, 1.0
  br i1 %x_1, label %ret_one, label %chk_nan
chk_nan:
  %anan = fcmp uno double %x, %y
  br i1 %anan, label %ret_nan, label %classify
ret_nan:
  ret double f0x7FF8000000000000
classify:
  %ax = call double @llvm.fabs.f64(double %x)
  %ay = call double @llvm.fabs.f64(double %y)
  %xbits = bitcast double %x to i64
  %x_neg = icmp slt i64 %xbits, 0
  %y_inf = fcmp oeq double %ay, f0x7FF0000000000000
  br i1 %y_inf, label %on_y_inf, label %chk_y_int

on_y_inf:
  ; |y| == +Inf: pow(-1, +-Inf) == 1.0
  %ax_eq1 = fcmp oeq double %ax, 1.0
  br i1 %ax_eq1, label %ret_one, label %y_inf_other
y_inf_other:
  %ax_gt1 = fcmp ogt double %ax, 1.0
  %y_pos_i = fcmp ogt double %y, 0.0
  %want_inf = icmp eq i1 %ax_gt1, %y_pos_i
  %ri = select i1 %want_inf, double f0x7FF0000000000000, double 0.0
  ret double %ri

chk_y_int:
  ; Finite non-zero y: determine y_is_int and y_is_odd without UB on large y
  %yt = call double @lml_trunc(double %ay)
  %y_is_int = fcmp oeq double %yt, %ay
  %y_small = fcmp olt double %ay, 9007199254740992.0 ; 2^53 (integers >= 2^53 are always even)
  %chk_odd = and i1 %y_is_int, %y_small
  br i1 %chk_odd, label %eval_odd, label %after_odd
eval_odd:
  %yi64 = fptosi double %ay to i64
  %ylsb = and i64 %yi64, 1
  %odd_v = icmp ne i64 %ylsb, 0
  br label %after_odd
after_odd:
  %y_is_odd = phi i1 [ false, %chk_y_int ], [ %odd_v, %eval_odd ]
  %x_z = fcmp oeq double %ax, 0.0
  br i1 %x_z, label %on_x0, label %chk_xinf

on_x0:
  %ylt0 = fcmp olt double %y, 0.0
  %m0 = select i1 %ylt0, double f0x7FF0000000000000, double 0.0
  %neg0 = and i1 %x_neg, %y_is_odd
  %nm0 = fneg double %m0
  %r0 = select i1 %neg0, double %nm0, double %m0
  ret double %r0

chk_xinf:
  %x_inf = fcmp oeq double %ax, f0x7FF0000000000000
  br i1 %x_inf, label %on_xinf, label %chk_xneg

on_xinf:
  %ygt0 = fcmp ogt double %y, 0.0
  %mi = select i1 %ygt0, double f0x7FF0000000000000, double 0.0
  %negi = and i1 %x_neg, %y_is_odd
  %nmi = fneg double %mi
  %rxi = select i1 %negi, double %nmi, double %mi
  ret double %rxi

chk_xneg:
  br i1 %x_neg, label %on_xneg, label %pos_pow

on_xneg:
  br i1 %y_is_int, label %neg_int, label %ret_nan

neg_int:
  %is_m1 = fcmp oeq double %ax, 1.0
  br i1 %is_m1, label %ret_m1_pow, label %neg_general

ret_m1_pow:
  %rm1 = select i1 %y_is_odd, double -1.0, double 1.0
  ret double %rm1

neg_general:
  %mag = call double @pow_pos_dd(double %ax, double %y)
  %nmag = fneg double %mag
  %rneg = select i1 %y_is_odd, double %nmag, double %mag
  ret double %rneg

pos_pow:
  %res = call double @pow_pos_dd(double %x, double %y)
  ret double %res
}

; API: FP64: Real cube root, including negative arguments.
define dso_local double @lml_cbrt(double %x) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %is_z = fcmp oeq double %ax, 0.0
  %is_inf_nan = fcmp uge double %ax, f0x7FF0000000000000
  %pass = or i1 %is_z, %is_inf_nan
  br i1 %pass, label %ret_x, label %compute
ret_x:
  ret double %x
compute:
  ; Divide the nonnegative shifted exponent, then undo the bias.
  ; e = 3*k + r, r in [0,2], so a = |x| * 2^(-3*k) lies in [1,8).
  %e = call i32 @binary_exponent(double %ax)
  %biased = add i32 %e, 1074
  %third = udiv i32 %biased, 3
  %k = sub i32 %third, 358
  %shift = mul i32 %k, -3
  %a = call double @lml_ldexp(double %ax, i32 %shift)
  %abits = bitcast double %a to i64
  %ab_div3 = udiv i64 %abits, 3
  %guess_b = add i64 %ab_div3, 3071303152301506560 ; 0x2A9F7893E6000000
  %y0 = bitcast i64 %guess_b to double
  ; 3 Halley iterations + 1 double-double Newton refinement -> <= 1 ULP
  br label %iter
iter:
  %i = phi i32 [ 0, %compute ], [ %i1, %iter ]
  %y = phi double [ %y0, %compute ], [ %yn, %iter ]
  %y2 = fmul double %y, %y
  %y3 = fmul double %y2, %y
  %num = fadd double %y3, %a
  %num2 = fadd double %num, %a
  %den = fadd double %y3, %y3
  %den2 = fadd double %den, %a
  %ratio = fdiv double %num2, %den2
  %yn = fmul double %y, %ratio
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, 3
  br i1 %more, label %iter, label %refine
refine:
  %y2_dd = call { double, double } @dd_two_prod(double %yn, double %yn)
  %y2h = extractvalue { double, double } %y2_dd, 0
  %y2l = extractvalue { double, double } %y2_dd, 1
  %y3_dd = call { double, double } @dd_mul(double %y2h, double %y2l, double %yn, double 0.0)
  %y3h = extractvalue { double, double } %y3_dd, 0
  %y3l = extractvalue { double, double } %y3_dd, 1
  %r0 = fsub double %a, %y3h
  %r1 = fsub double %r0, %y3l
  %d3 = fmul double 3.0, %y2h
  %delta = fdiv double %r1, %d3
  %yfin = fadd double %yn, %delta
  %mag = call double @lml_ldexp(double %yfin, i32 %k)
  %res = call double @llvm.copysign.f64(double %mag, double %x)
  ret double %res
}

; API: FP64: Compute the Euclidean length of the two components, not its square.
define dso_local double @lml_hypot(double %x, double %y) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %ay = call double @llvm.fabs.f64(double %y)
  ; IEEE-754: hypot(+-Inf, NaN) == +Inf takes precedence over NaN
  %xinf = fcmp oeq double %ax, f0x7FF0000000000000
  %yinf = fcmp oeq double %ay, f0x7FF0000000000000
  %ainf = or i1 %xinf, %yinf
  br i1 %ainf, label %ret_inf, label %chk_nan
ret_inf:
  ret double f0x7FF0000000000000
chk_nan:
  %any_nan = fcmp uno double %ax, %ay
  br i1 %any_nan, label %ret_nan, label %chk_gt
ret_nan:
  ret double f0x7FF8000000000000
chk_gt:
  %gt = fcmp ogt double %ax, %ay
  %hi = select i1 %gt, double %ax, double %ay
  %lo = select i1 %gt, double %ay, double %ax
  %is_z = fcmp oeq double %hi, 0.0
  br i1 %is_z, label %ret_zero, label %compute
ret_zero:
  ret double 0.0
compute:
  ; Common scaling keeps the leading square in [1,4). Carry the
  ; residual through sqrt before testing the final exponent.
  %e = call i32 @binary_exponent(double %hi)
  %shift = sub i32 0, %e
  %a = call double @lml_ldexp(double %hi, i32 %shift)
  %b = call double @lml_ldexp(double %lo, i32 %shift)
  %aa = call { double, double } @dd_two_prod(double %a, double %a)
  %aah = extractvalue { double, double } %aa, 0
  %aal = extractvalue { double, double } %aa, 1
  %bb = call { double, double } @dd_two_prod(double %b, double %b)
  %bbh = extractvalue { double, double } %bb, 0
  %bbl = extractvalue { double, double } %bb, 1
  %sum = call { double, double } @dd_add(double %aah, double %aal, double %bbh, double %bbl)
  %sumh = extractvalue { double, double } %sum, 0
  %suml = extractvalue { double, double } %sum, 1
  %root = call { double, double } @dd_sqrt(double %sumh, double %suml)
  %rooth = extractvalue { double, double } %root, 0
  %rootl = extractvalue { double, double } %root, 1
  %res = call double @dd_scale(double %rooth, double %rootl, i32 %e)
  ret double %res
}

define internal double @exp_half(double %x) nounwind memory(none) {
entry:
  ; Computes 0.5 * exp(x) for x > 22.0 without premature overflow up to ln(2*DBL_MAX)
  %is_nan = fcmp uno double %x, %x
  br i1 %is_nan, label %ret_x, label %chk_ovf
ret_x:
  ret double %x
chk_ovf:
  %ovf = fcmp ogt double %x, f0x408633CE8FB9F87D ; ln(2 * DBL_MAX) = 710.4758600739439
  br i1 %ovf, label %ret_inf, label %compute
ret_inf:
  ret double f0x7FF0000000000000
compute:
  %kd = fmul double %x, f0x3FF71547652B82FE ; x / ln(2)
  %kr = call double @lml_rint(double %kd)
  %k = fptosi double %kr to i32
  %r0 = call double @llvm.fmuladd.f64(double %kr, double f0xBFE62E42FEE00000, double %x)
  %r = call double @llvm.fmuladd.f64(double %kr, double f0xBDEA39EF35793C76, double %r0)
  %em1 = call double @exp_poly(double %r)
  %ep = fadd double 1.0, %em1
  %km1 = sub i32 %k, 1
  %res = call double @lml_ldexp(double %ep, i32 %km1)
  ret double %res
}

; API: FP64: Hyperbolic sine, not a circular function; large magnitudes can overflow.
define dso_local double @lml_sinh(double %x) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %small = fcmp olt double %ax, 1.0
  br i1 %small, label %do_small, label %do_large
do_small:
  ; Direct odd Taylor series x + x*(x^2*P(x^2)) up to x^19/19! avoids
  ; expm1(x) binade-crossing amplification on |x| < 1 (all terms positive, <= 1 ULP)
  %x2 = fmul double %x, %x
  %p8 = call double @llvm.fmuladd.f64(double %x2, double f0x3C62F49B46814157, double f0x3CE952C77030AD4A) ; 1/19!, 1/17!
  %p7 = call double @llvm.fmuladd.f64(double %x2, double %p8, double f0x3D6AE7F3E733B81F) ; 1/15!
  %p6 = call double @llvm.fmuladd.f64(double %x2, double %p7, double f0x3DE6124613A86D09) ; 1/13!
  %p5 = call double @llvm.fmuladd.f64(double %x2, double %p6, double f0x3E5AE64567F544E4) ; 1/11!
  %p4 = call double @llvm.fmuladd.f64(double %x2, double %p5, double f0x3EC71DE3A556C734) ; 1/9!
  %p3 = call double @llvm.fmuladd.f64(double %x2, double %p4, double f0x3F2A01A01A01A01A) ; 1/7!
  %p2 = call double @llvm.fmuladd.f64(double %x2, double %p3, double f0x3F81111111111111) ; 1/5!
  %p1 = call double @llvm.fmuladd.f64(double %x2, double %p2, double f0x3FC5555555555555) ; 1/3!
  %x2p = fmul double %x2, %p1
  %r1 = call double @llvm.fmuladd.f64(double %x, double %x2p, double %x)
  ret double %r1
do_large:
  %big = fcmp ogt double %ax, 22.0
  br i1 %big, label %do_big, label %do_mid
do_mid:
  %e = call double @lml_exp(double %ax)
  %inv = fdiv double 1.0, %e
  %diff = fsub double %e, %inv
  %m2 = fmul double 0.5, %diff
  %r2 = call double @llvm.copysign.f64(double %m2, double %x)
  ret double %r2
do_big:
  %mb = call double @exp_half(double %ax)
  %rb = call double @llvm.copysign.f64(double %mb, double %x)
  ret double %rb
}

; API: FP64: Hyperbolic cosine with minimum 1 at zero. Large magnitudes can overflow.
define dso_local double @lml_cosh(double %x) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %big = fcmp ogt double %ax, 22.0
  br i1 %big, label %do_big, label %do_mid
do_mid:
  %e = call double @lml_exp(double %ax)
  %inv = fdiv double 1.0, %e
  %sum = fadd double %e, %inv
  %res = fmul double 0.5, %sum
  ret double %res
do_big:
  %resb = call double @exp_half(double %ax)
  ret double %resb
}

; API: FP64: Hyperbolic tangent, bounded by -1 and 1 for real input.
define dso_local double @lml_tanh(double %x) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %big = fcmp uge double %ax, 22.0
  br i1 %big, label %ret_one, label %compute
ret_one:
  %is_nan = fcmp uno double %x, %x
  br i1 %is_nan, label %ret_x, label %ret_s1
ret_x:
  ret double %x
ret_s1:
  %r1 = call double @llvm.copysign.f64(double 1.0, double %x)
  ret double %r1
compute:
  %tiny = fcmp olt double %ax, f0x3E40000000000000
  br i1 %tiny, label %ret_x, label %reduce
reduce:
  ; Keep expm1(2|x|) as a pair through the final quotient.
  %x2 = fmul double 2.0, %ax
  %n = fmul double %x2, f0x3FF71547652B82FE
  %k = call double @lml_rint(double %n)
  %ki = fptosi double %k to i32
  %nk = fneg double %k
  %off = call { double, double } @dd_mul(double %nk, double 0.0, double f0x3FE62E42FEFA39EF, double f0x3C7ABC9E3B39803F)
  %offh = extractvalue { double, double } %off, 0
  %offl = extractvalue { double, double } %off, 1
  %r = call { double, double } @dd_add(double %x2, double 0.0, double %offh, double %offl)
  %rh = extractvalue { double, double } %r, 0
  %rl = extractvalue { double, double } %r, 1
  %ep = call { double, double } @dd_poly(double %rh, double %rl, ptr @exp_series, i32 21)
  %eph = extractvalue { double, double } %ep, 0
  %epl = extractvalue { double, double } %ep, 1
  %eh = call double @lml_ldexp(double %eph, i32 %ki)
  %el = call double @lml_ldexp(double %epl, i32 %ki)
  %em = call { double, double } @dd_add(double %eh, double %el, double -1.0, double 0.0)
  %emh = extractvalue { double, double } %em, 0
  %eml = extractvalue { double, double } %em, 1
  %den = call { double, double } @dd_add(double 2.0, double 0.0, double %emh, double %eml)
  %denh = extractvalue { double, double } %den, 0
  %denl = extractvalue { double, double } %den, 1
  %q = call { double, double } @dd_div(double %emh, double %eml, double %denh, double %denl)
  %mag = extractvalue { double, double } %q, 0
  %res = call double @llvm.copysign.f64(double %mag, double %x)
  ret double %res
}

; API: FP64: Floating remainder using a truncated quotient. Sign follows the dividend; divisor must be nonzero.
define dso_local double @lml_fmod(double %x, double %y) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %ay = call double @llvm.fabs.f64(double %y)
  %bad1 = fcmp uge double %ax, f0x7FF0000000000000
  %bad2 = fcmp uno double %ay, %ay
  %bad3 = fcmp oeq double %ay, 0.0
  %b12 = or i1 %bad1, %bad2
  %bad = or i1 %b12, %bad3
  br i1 %bad, label %ret_nan, label %chk_lt
ret_nan:
  ret double f0x7FF8000000000000
chk_lt:
  %lt = fcmp olt double %ax, %ay
  br i1 %lt, label %ret_x, label %chk_eq
ret_x:
  ret double %x
chk_eq:
  %eq = fcmp oeq double %ax, %ay
  br i1 %eq, label %ret_zero, label %unpack
ret_zero:
  %rz = call double @llvm.copysign.f64(double 0.0, double %x)
  ret double %rz
unpack:
  ; Binary long division on normalized 53-bit significands (exact IEEE fmod)
  %xb0 = bitcast double %ax to i64
  %yb0 = bitcast double %ay to i64
  %xe0 = lshr i64 %xb0, 52
  %ye0 = lshr i64 %yb0, 52
  %xsub = icmp eq i64 %xe0, 0
  %ysub = icmp eq i64 %ye0, 0
  %xm0 = and i64 %xb0, 4503599627370495
  %ym0 = and i64 %yb0, 4503599627370495
  %xm_n = or i64 %xm0, 4503599627370496
  %ym_n = or i64 %ym0, 4503599627370496
  %xm_i = select i1 %xsub, i64 %xm0, i64 %xm_n
  %ym_i = select i1 %ysub, i64 %ym0, i64 %ym_n
  %xe_i = select i1 %xsub, i64 1, i64 %xe0
  %ye_i = select i1 %ysub, i64 1, i64 %ye0
  ; Single-instruction O(1) normalization via ctlz (bit 52 -> 11 leading zeros)
  %xlz = call i64 @llvm.ctlz.i64(i64 %xm_i, i1 true)
  %xsh = sub i64 %xlz, 11
  %xm = shl i64 %xm_i, %xsh
  %xe = sub i64 %xe_i, %xsh
  %ylz = call i64 @llvm.ctlz.i64(i64 %ym_i, i1 true)
  %ysh = sub i64 %ylz, 11
  %ym = shl i64 %ym_i, %ysh
  %ye = sub i64 %ye_i, %ysh
  %nsteps = sub i64 %xe, %ye
  br label %div_loop
div_loop:
  %k = phi i64 [ %nsteps, %unpack ], [ %k1, %div_next ]
  %rem = phi i64 [ %xm, %unpack ], [ %rem_n, %div_next ]
  %ge = icmp uge i64 %rem, %ym
  %rsub = sub i64 %rem, %ym
  %r1 = select i1 %ge, i64 %rsub, i64 %rem
  %done_k = icmp eq i64 %k, 0
  br i1 %done_k, label %pack, label %div_next
div_next:
  %rem_n = shl i64 %r1, 1
  %k1 = sub i64 %k, 1
  br label %div_loop
pack:
  %rem_z = icmp eq i64 %r1, 0
  br i1 %rem_z, label %ret_zero, label %finish
finish:
  %rlz = call i64 @llvm.ctlz.i64(i64 %r1, i1 true)
  %rsh = sub i64 %rlz, 11
  %rm = shl i64 %r1, %rsh
  %re = sub i64 %ye, %rsh
  %m_d = sitofp i64 %rm to double
  %exp_adj = sub i64 %re, 1075 ; 1023 + 52
  %exp_i32 = trunc i64 %exp_adj to i32
  %mag = call double @lml_ldexp(double %m_d, i32 %exp_i32)
  %res = call double @llvm.copysign.f64(double %mag, double %x)
  ret double %res
}

; ============================================================================
; erf(x) -- Exact SunPro fdlibm s_erf.c (matches glibc & pbrt-cs Libm.cs)
; ============================================================================

define internal double @erfc_pos(double %ax) nounwind memory(none) {
entry:
  %ax2 = fmul double %ax, %ax
  %s3 = fdiv double 1.0, %ax2
  %lt_b = fcmp olt double %ax, f0x4006DB6DB6DB6DB7 ; 1/0.35 = 2.85714...
  br i1 %lt_b, label %erfc_a, label %erfc_b
erfc_a:
  %ra1 = call double @llvm.fmuladd.f64(double %s3, double f0xC023A0EFC69AC25C, double f0xC054526557E4D2F2)
  %ra2 = call double @llvm.fmuladd.f64(double %s3, double %ra1, double f0xC067135CEBCCABB2)
  %ra3 = call double @llvm.fmuladd.f64(double %s3, double %ra2, double f0xC0644CB184282266)
  %ra4 = call double @llvm.fmuladd.f64(double %s3, double %ra3, double f0xC04F300AE4CBA38D)
  %ra5 = call double @llvm.fmuladd.f64(double %s3, double %ra4, double f0xC0251E0441B0E726)
  %ra6 = call double @llvm.fmuladd.f64(double %s3, double %ra5, double f0xBFE63416E4BA7360)
  %Ra = call double @llvm.fmuladd.f64(double %s3, double %ra6, double f0xBF843412600D6435)
  %sa1 = call double @llvm.fmuladd.f64(double %s3, double f0xBFAEEFF2EE749A62, double f0x401A47EF8E484A93)
  %sa2 = call double @llvm.fmuladd.f64(double %s3, double %sa1, double f0x405B28A3EE48AE2C)
  %sa3 = call double @llvm.fmuladd.f64(double %s3, double %sa2, double f0x407AD02157700314)
  %sa4 = call double @llvm.fmuladd.f64(double %s3, double %sa3, double f0x40842B1921EC2868)
  %sa5 = call double @llvm.fmuladd.f64(double %s3, double %sa4, double f0x407B290DD58A1A71)
  %sa6 = call double @llvm.fmuladd.f64(double %s3, double %sa5, double f0x4061350C526AE721)
  %sa7 = call double @llvm.fmuladd.f64(double %s3, double %sa6, double f0x4033A6B9BD707687)
  %Sa = call double @llvm.fmuladd.f64(double %s3, double %sa7, double 1.0)
  %RSa = fdiv double %Ra, %Sa
  br label %erfc_fin
erfc_b:
  %rb1 = call double @llvm.fmuladd.f64(double %s3, double f0xC07E384E9BDC383F, double f0xC09004616A2E5992)
  %rb2 = call double @llvm.fmuladd.f64(double %s3, double %rb1, double f0xC083EC881375F228)
  %rb3 = call double @llvm.fmuladd.f64(double %s3, double %rb2, double f0xC064145D43C5ED98)
  %rb4 = call double @llvm.fmuladd.f64(double %s3, double %rb3, double f0xC031C209555F995A)
  %rb5 = call double @llvm.fmuladd.f64(double %s3, double %rb4, double f0xBFE993BA70C285DE)
  %Rb = call double @llvm.fmuladd.f64(double %s3, double %rb5, double f0xBF84341239E86F4A)
  %sb1 = call double @llvm.fmuladd.f64(double %s3, double f0xC03670E242712D62, double f0x407DA874E79FE763)
  %sb2 = call double @llvm.fmuladd.f64(double %s3, double %sb1, double f0x40A3F219CEDF3BE6)
  %sb3 = call double @llvm.fmuladd.f64(double %s3, double %sb2, double f0x40A8FFB7688C246A)
  %sb4 = call double @llvm.fmuladd.f64(double %s3, double %sb3, double f0x409802EB189D5118)
  %sb5 = call double @llvm.fmuladd.f64(double %s3, double %sb4, double f0x40745CAE221B9F0A)
  %sb6 = call double @llvm.fmuladd.f64(double %s3, double %sb5, double f0x403E568B261D5190)
  %Sb = call double @llvm.fmuladd.f64(double %s3, double %sb6, double 1.0)
  %RSb = fdiv double %Rb, %Sb
  br label %erfc_fin
erfc_fin:
  %RS = phi double [ %RSa, %erfc_a ], [ %RSb, %erfc_b ]
  ; High-word split z = trunc_low32(ax) for exact exp(-z^2 - (ax-z)*(ax+z))
  %axb = bitcast double %ax to i64
  %zb = and i64 %axb, -4294967296 ; 0xFFFFFFFF00000000
  %z3 = bitcast i64 %zb to double
  %nz2 = fmul double %z3, %z3
  %neg_z2 = fneg double %nz2
  %arg1 = fsub double %neg_z2, 0.5625
  %e1 = call double @lml_exp(double %arg1)
  %dz = fsub double %ax, %z3
  %sz = fadd double %ax, %z3
  %nrem = fmul double %dz, %sz
  %neg_rem = fneg double %nrem
  %arg2 = fadd double %neg_rem, %RS
  %e2 = call double @lml_exp(double %arg2)
  %prod_e = fmul double %e1, %e2
  %erfc_v = fdiv double %prod_e, %ax
  ret double %erfc_v
}

; API: FP64: Gaussian error function. For real input the result is in [-1,1].
define dso_local double @lml_erf(double %x) nounwind memory(none) {
entry:
  %is_nan = fcmp uno double %x, %x
  br i1 %is_nan, label %ret_x, label %chk_range
ret_x:
  ret double %x
chk_range:
  %ax = call double @llvm.fabs.f64(double %x)
  %lt_tiny = fcmp olt double %ax, f0x3E30000000000000 ; 2^-28
  br i1 %lt_tiny, label %do_tiny, label %chk_r1
do_tiny:
  %tx = call double @llvm.fmuladd.f64(double f0x3FC06EBA8214DB69, double %x, double %x)
  ret double %tx
chk_r1:
  %lt1 = fcmp olt double %ax, 0.84375
  br i1 %lt1, label %do_r1, label %chk_r2
do_r1:
  %z = fmul double %x, %x
  %p1 = call double @llvm.fmuladd.f64(double %z, double f0xBEF8EAD6120016AC, double f0xBF77A291236668E4)
  %p2 = call double @llvm.fmuladd.f64(double %z, double %p1, double f0xBF9D2A51DBD7194F)
  %p3 = call double @llvm.fmuladd.f64(double %z, double %p2, double f0xBFD4CD7D691CB913)
  %r = call double @llvm.fmuladd.f64(double %z, double %p3, double f0x3FC06EBA8214DB68)
  %q1 = call double @llvm.fmuladd.f64(double %z, double f0xBED09C4342A26120, double f0x3F215DC9221C1A10)
  %q2 = call double @llvm.fmuladd.f64(double %z, double %q1, double f0x3F74D022C4D36B0F)
  %q3 = call double @llvm.fmuladd.f64(double %z, double %q2, double f0x3FB0A54C5536CEBA)
  %q4 = call double @llvm.fmuladd.f64(double %z, double %q3, double f0x3FD97779CDDADC09)
  %s = call double @llvm.fmuladd.f64(double %z, double %q4, double 1.0)
  %y = fdiv double %r, %s
  %res1 = call double @llvm.fmuladd.f64(double %x, double %y, double %x)
  ret double %res1
chk_r2:
  %lt2 = fcmp olt double %ax, 1.25
  br i1 %lt2, label %do_r2, label %chk_r3
do_r2:
  %s2 = fsub double %ax, 1.0
  %pa1 = call double @llvm.fmuladd.f64(double %s2, double f0xBF61BF380A96073F, double f0x3FA22A36599795EB)
  %pa2 = call double @llvm.fmuladd.f64(double %s2, double %pa1, double f0xBFBC63983D3E28EC)
  %pa3 = call double @llvm.fmuladd.f64(double %s2, double %pa2, double f0x3FD45FCA805120E4)
  %pa4 = call double @llvm.fmuladd.f64(double %s2, double %pa3, double f0xBFD7D240FBB8C3F1)
  %pa5 = call double @llvm.fmuladd.f64(double %s2, double %pa4, double f0x3FDA8D00AD92B34D)
  %P = call double @llvm.fmuladd.f64(double %s2, double %pa5, double f0xBF6359B8BEF77538)
  %qa1 = call double @llvm.fmuladd.f64(double %s2, double f0x3F888B545735151D, double f0x3F8BEDC26B51DD1C)
  %qa2 = call double @llvm.fmuladd.f64(double %s2, double %qa1, double f0x3FC02660E763351F)
  %qa3 = call double @llvm.fmuladd.f64(double %s2, double %qa2, double f0x3FB2635CD99FE9A7)
  %qa4 = call double @llvm.fmuladd.f64(double %s2, double %qa3, double f0x3FE14AF092EB6F33)
  %qa5 = call double @llvm.fmuladd.f64(double %s2, double %qa4, double f0x3FBB3E6618EEE323)
  %Q = call double @llvm.fmuladd.f64(double %s2, double %qa5, double 1.0)
  %pq = fdiv double %P, %Q
  %mag2 = fadd double f0x3FEB0AC160000000, %pq
  %res2 = call double @llvm.copysign.f64(double %mag2, double %x)
  ret double %res2
chk_r3:
  %ge6 = fcmp oge double %ax, 6.0
  br i1 %ge6, label %do_sat, label %do_erfc
do_sat:
  %rsat = call double @llvm.copysign.f64(double 1.0, double %x)
  ret double %rsat
do_erfc:
  %erfc_v = call double @erfc_pos(double %ax)
  %mag3 = fsub double 1.0, %erfc_v
  %res3 = call double @llvm.copysign.f64(double %mag3, double %x)
  ret double %res3
}

declare <4 x double> @llvm.fmuladd.v4f64(<4 x double>, <4 x double>, <4 x double>)

; API: FP64: Natural exponential across four double lanes matching scalar `lml_exp` semantics.
define dso_local <4 x double> @lml_exp4(<4 x double> %x) nounwind memory(none) {
entry:
  ; Sanitize before reduction. No exceptional lane can poison the others.
  %nan = fcmp uno <4 x double> %x, %x
  %ov = fcmp ogt <4 x double> %x, splat (double f0x40862E42FEFA39EF)
  %ud = fcmp ole <4 x double> %x, splat (double f0xC0874910D52D3052)
  %outside = or <4 x i1> %ov, %ud
  %special = or <4 x i1> %nan, %outside
  %v = select <4 x i1> %special, <4 x double> zeroinitializer, <4 x double> %x
  ; Round k to the nearest integer. The biased representation also supplies
  ; k mod 2^12 in the low bits, without a vector double-to-i64 conversion.
  %kd = fmul <4 x double> %v, splat (double f0x3FF71547652B82FE)
  %biased = fadd <4 x double> %kd, splat (double 6755399441055744.0)
  %kr = fsub <4 x double> %biased, splat (double 6755399441055744.0)
  %r0 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %kr, <4 x double> splat (double f0xBFE62E42FEE00000), <4 x double> %v)
  %r = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %kr, <4 x double> splat (double f0xBDEA39EF35793C76), <4 x double> %r0)
  ; Same Horner order as exp_tail. For |r| < 2^-54 the final sum is 1.
  %pa = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %r, <4 x double> splat (double f0x3DA93974A8C07C9D), <4 x double> splat (double f0x3DE6124613A86D09))
  %p0 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %r, <4 x double> %pa, <4 x double> splat (double f0x3E21EED8EFF8D898))
  %p1 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %r, <4 x double> %p0, <4 x double> splat (double f0x3E5AE64567F544E4))
  %p2 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %r, <4 x double> %p1, <4 x double> splat (double f0x3E927E4FB7789F5C))
  %p3 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %r, <4 x double> %p2, <4 x double> splat (double f0x3EC71DE3A556C734))
  %p4 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %r, <4 x double> %p3, <4 x double> splat (double f0x3EFA01A01A01A01A))
  %p5 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %r, <4 x double> %p4, <4 x double> splat (double f0x3F2A01A01A01A01A))
  %p6 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %r, <4 x double> %p5, <4 x double> splat (double f0x3F56C16C16C16C17))
  %p7 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %r, <4 x double> %p6, <4 x double> splat (double f0x3F81111111111111))
  %p8 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %r, <4 x double> %p7, <4 x double> splat (double f0x3FA5555555555555))
  %p9 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %r, <4 x double> %p8, <4 x double> splat (double f0x3FC5555555555555))
  %p10 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %r, <4 x double> %p9, <4 x double> splat (double 0.5))
  %r2 = fmul <4 x double> %r, %r
  %tail = fmul <4 x double> %r2, %p10
  %em1 = fadd <4 x double> %r, %tail
  %ep = fadd <4 x double> %em1, splat (double 1.0)
  ; Split k in [-1075,1024] into two normal exponents. The first scaling
  ; is exact; only the second can produce a subnormal or an infinity.
  %ki = bitcast <4 x double> %biased to <4 x i64>
  %k = sub <4 x i64> %ki, splat (i64 4843621399236968448)
  %ka = ashr <4 x i64> %k, splat (i64 1)
  %kb = sub <4 x i64> %k, %ka
  %a = add <4 x i64> %ka, splat (i64 1023)
  %b = add <4 x i64> %kb, splat (i64 1023)
  %ah = shl <4 x i64> %a, splat (i64 52)
  %bh = shl <4 x i64> %b, splat (i64 52)
  %fa = bitcast <4 x i64> %ah to <4 x double>
  %fb = bitcast <4 x i64> %bh to <4 x double>
  %partial = fmul <4 x double> %ep, %fa
  %scaled = fmul <4 x double> %partial, %fb
  %hi = select <4 x i1> %ov, <4 x double> splat (double +inf), <4 x double> %scaled
  %lo = select <4 x i1> %ud, <4 x double> zeroinitializer, <4 x double> %hi
  %result = select <4 x i1> %nan, <4 x double> %x, <4 x double> %lo
  ret <4 x double> %result
}

; API: FP64: Natural logarithm across four double lanes matching scalar `lml_log` semantics.
define dso_local <4 x double> @lml_log4(<4 x double> %x) nounwind memory(none) {
entry:
  ; Normalize subnormals before extracting exponent and significand. Mask
  ; large arguments before the multiply to avoid spurious overflow.
  %tiny = fcmp olt <4 x double> %x, splat (double f0x0010000000000000)
  %pos = fcmp ogt <4 x double> %x, zeroinitializer
  %sub = and <4 x i1> %tiny, %pos
  %small = select <4 x i1> %sub, <4 x double> %x, <4 x double> zeroinitializer
  %xs = fmul <4 x double> %small, splat (double f0x4350000000000000)
  %v = select <4 x i1> %sub, <4 x double> %xs, <4 x double> %x
  %bits = bitcast <4 x double> %v to <4 x i64>
  %mant = and <4 x i64> %bits, splat (i64 4503599627370495)
  %mb = or <4 x i64> %mant, splat (i64 4607182418800017408)
  %m0 = bitcast <4 x i64> %mb to <4 x double>
  %gt = fcmp ogt <4 x double> %m0, splat (double f0x3FF6A09E667F3BCD)
  %half = fmul <4 x double> %m0, splat (double 0.5)
  %m = select <4 x i1> %gt, <4 x double> %half, <4 x double> %m0
  ; Same centered odd series as log_mant.
  %num = fsub <4 x double> %m, splat (double 1.0)
  %den = fadd <4 x double> %m, splat (double 1.0)
  %s = fdiv <4 x double> %num, %den
  %z = fmul <4 x double> %s, %s
  %p1 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %z, <4 x double> splat (double f0x3FBAF286BCA1AF28), <4 x double> splat (double f0x3FBE1E1E1E1E1E1E))
  %p2 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %z, <4 x double> %p1, <4 x double> splat (double f0x3FC1111111111111))
  %p3 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %z, <4 x double> %p2, <4 x double> splat (double f0x3FC3B13B13B13B14))
  %p4 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %z, <4 x double> %p3, <4 x double> splat (double f0x3FC745D1745D1746))
  %p5 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %z, <4 x double> %p4, <4 x double> splat (double f0x3FCC71C71C71C71C))
  %p6 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %z, <4 x double> %p5, <4 x double> splat (double f0x3FD2492492492492))
  %p7 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %z, <4 x double> %p6, <4 x double> splat (double f0x3FD999999999999A))
  %p8 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %z, <4 x double> %p7, <4 x double> splat (double f0x3FE5555555555555))
  %sz = fmul <4 x double> %s, %z
  %s2 = fmul <4 x double> splat (double 2.0), %s
  %lm = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %sz, <4 x double> %p8, <4 x double> %s2)
  %raw = lshr <4 x i64> %bits, splat (i64 52)
  %bias = select <4 x i1> %sub, <4 x i64> splat (i64 1077), <4 x i64> splat (i64 1023)
  %e0 = sub <4 x i64> %raw, %bias
  %adj = zext <4 x i1> %gt to <4 x i64>
  %exp = add <4 x i64> %e0, %adj
  %e = trunc <4 x i64> %exp to <4 x i32>
  %ed = sitofp <4 x i32> %e to <4 x double>
  %lo = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %ed, <4 x double> splat (double f0x3DEA39EF35793C76), <4 x double> %lm)
  %sum = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %ed, <4 x double> splat (double f0x3FE62E42FEE00000), <4 x double> %lo)
  %neg = fcmp olt <4 x double> %x, zeroinitializer
  %zero = fcmp oeq <4 x double> %x, zeroinitializer
  %pass = fcmp ueq <4 x double> %x, splat (double +inf)
  %domain = select <4 x i1> %neg, <4 x double> splat (double +qnan), <4 x double> %sum
  %pole = select <4 x i1> %zero, <4 x double> splat (double -inf), <4 x double> %domain
  %result = select <4 x i1> %pass, <4 x double> %x, <4 x double> %pole
  ret <4 x double> %result
}

define internal double @erfinv_halley_step(double %y, double %ax, double %om) nounwind memory(none) alwaysinline {
entry:
  %use_erfc = fcmp oge double %y, 1.25
  br i1 %use_erfc, label %do_erfc, label %do_erf
do_erfc:
  %ec = call double @erfc_pos(double %y)
  %err_ec = fsub double %ec, %om
  br label %step
do_erf:
  %ef = call double @lml_erf(double %y)
  %err_ef = fsub double %ax, %ef
  br label %step
step:
  %err = phi double [ %err_ec, %do_erfc ], [ %err_ef, %do_erf ]
  %yy = fmul double %y, %y
  %ey = call double @lml_exp(double %yy)
  %slope = fmul double %ey, f0x3FEC5BF891B4EF6B ; sqrt(pi)/2
  %d = fmul double %err, %slope
  %ny = fneg double %y
  %denom = call double @llvm.fmuladd.f64(double %ny, double %d, double 1.0)
  %h = fdiv double %d, %denom
  %y_next = fadd double %y, %h
  ret double %y_next
}

; Clamped Giles/asymptotic estimate followed by two cancellation-free Halley steps for full FP64 accuracy.
; API: FP64: Inverse error function after clamping to [-0x1.fffffffffffffp-1,0x1.fffffffffffffp-1]. Inputs of ±1 yield finite values rather than infinities.
define dso_local double @lml_erfinv(double %x_in) nounwind memory(none) {
entry:
  %is_nan = fcmp uno double %x_in, %x_in
  br i1 %is_nan, label %ret_nan, label %clamp
ret_nan:
  ret double %x_in
clamp:
  %lo = fcmp olt double %x_in, f0xBFEFFFFFFFFFFFFF
  %hi = fcmp ogt double %x_in, f0x3FEFFFFFFFFFFFFF
  %x0 = select i1 %lo, double f0xBFEFFFFFFFFFFFFF, double %x_in
  %x = select i1 %hi, double f0x3FEFFFFFFFFFFFFF, double %x0
  %ax = call double @llvm.fabs.f64(double %x)
  %om = fsub double 1.0, %ax
  %one_p = fadd double 1.0, %ax
  %omx2 = fmul double %om, %one_p
  %lw = call double @lml_log(double %omx2)
  %w = fneg double %lw
  %lt5 = fcmp olt double %w, 5.0
  br i1 %lt5, label %branch1, label %chk_w16
chk_w16:
  %lt16 = fcmp olt double %w, 16.0
  br i1 %lt16, label %branch2, label %branch3
branch1:
  %w1 = fsub double %w, 2.5
  %u2 = fmul double %w1, %w1
  %u4 = fmul double %u2, %u2
  %u8 = fmul double %u4, %u4
  %a01 = call double @llvm.fmuladd.f64(double f0x3FCF91EC60000000, double %w1, double f0x3FF805C5E0000000)
  %a23 = call double @llvm.fmuladd.f64(double f0xBF548A8100000000, double %w1, double f0xBF711C9DE0000000)
  %a45 = call double @llvm.fmuladd.f64(double f0xBED26B5820000000, double %w1, double f0x3F2CA65B60000000)
  %a67 = call double @llvm.fmuladd.f64(double f0x3E970966C0000000, double %w1, double f0xBECD8E6AE0000000)
  %a03 = call double @llvm.fmuladd.f64(double %a23, double %u2, double %a01)
  %a47 = call double @llvm.fmuladd.f64(double %a67, double %u2, double %a45)
  %a07 = call double @llvm.fmuladd.f64(double %a47, double %u4, double %a03)
  %p1 = call double @llvm.fmuladd.f64(double f0x3E5E2CB100000000, double %u8, double %a07)
  %y0_1 = fmul double %p1, %ax
  br label %refine
branch2:
  %sw = call double @llvm.sqrt.f64(double %w)
  %w2 = fsub double %sw, 3.0
  %v2 = fmul double %w2, %w2
  %v4 = fmul double %v2, %v2
  %v8 = fmul double %v4, %v4
  %b01 = call double @llvm.fmuladd.f64(double f0x3FF006DB60000000, double %w2, double f0x4006A9EFC0000000)
  %b23 = call double @llvm.fmuladd.f64(double f0xBF7F38BAE0000000, double %w2, double f0x3F8354AFC0000000)
  %b45 = call double @llvm.fmuladd.f64(double f0xBF6E17BCE0000000, double %w2, double f0x3F77824F60000000)
  %b67 = call double @llvm.fmuladd.f64(double f0x3F1A76AD60000000, double %w2, double f0x3F561B8E40000000)
  %b03 = call double @llvm.fmuladd.f64(double %b23, double %v2, double %b01)
  %b47 = call double @llvm.fmuladd.f64(double %b67, double %v2, double %b45)
  %b07 = call double @llvm.fmuladd.f64(double %b47, double %v4, double %b03)
  %p2 = call double @llvm.fmuladd.f64(double f0xBF2A3E1360000000, double %v8, double %b07)
  %y0_2 = fmul double %p2, %ax
  br label %refine
branch3:
  %lom = call double @lml_log(double %om)
  %t = fneg double %lom
  %pi_t = fmul double f0x400921FB54442D18, %t ; pi * t
  %lpt = call double @lml_log(double %pi_t)
  %u = call double @llvm.fmuladd.f64(double -0.5, double %lpt, double %t)
  %y0_3 = call double @llvm.sqrt.f64(double %u)
  br label %refine
refine:
  %y0 = phi double [ %y0_1, %branch1 ], [ %y0_2, %branch2 ], [ %y0_3, %branch3 ]
  %y1 = call double @erfinv_halley_step(double %y0, double %ax, double %om)
  %y2 = call double @erfinv_halley_step(double %y1, double %ax, double %om)
  %res = call double @llvm.copysign.f64(double %y2, double %x)
  ret double %res
}
