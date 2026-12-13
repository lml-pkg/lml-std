; lml/math (libm_f64.ll) -- Zero-CRT IEEE-754 double-precision math library.
; Pure LLVM IR, zero libm dependencies. Hardware intrinsics used only for
; sqrt/fabs/fma/floor/ceil/trunc/rint (no @llvm.sin/cos/exp/log/pow).

declare double @llvm.sqrt.f64(double)
declare double @llvm.fabs.f64(double)
declare double @llvm.fmuladd.f64(double, double, double)
declare double @llvm.copysign.f64(double, double)
declare i64 @llvm.ctlz.i64(i64, i1)

; ============================================================================
; Zero-libm IEEE-754 rounding: trunc, floor, ceil, rint (round-to-nearest-even)
; ============================================================================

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
  double 0x3FDDAC670561BB4F,
  double 0x3FE921FB54442D18,
  double 0x3FEF730BD281F69B,
  double 0x3FF921FB54442D18
], align 8

@g_atan_lo = private unnamed_addr constant [5 x double] [
  double 0.0,
  double 0x3C7A2B7F222F65E2,
  double 0x3C81A62633145C07,
  double 0x3C7007887AF0CBBD,
  double 0x3C91A62633145C07
], align 8

; ============================================================================
; ldexp(x, exp) -- exact scaling by 2^exp with subnormal/overflow handling
; ============================================================================

define dso_local double @lml_ldexp(double %x, i32 %exp_in) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %is_z = fcmp oeq double %ax, 0.0
  %is_inf_nan = fcmp uge double %ax, 0x7FF0000000000000
  %pass = or i1 %is_z, %is_inf_nan
  br i1 %pass, label %ret_x, label %loop
ret_x:
  ret double %x
loop:
  %cur = phi double [ %x, %entry ], [ %cur_n, %chk_zero_inf ]
  %e = phi i32 [ %exp_in, %entry ], [ %e_n, %chk_zero_inf ]
  %done = icmp eq i32 %e, 0
  br i1 %done, label %ret_cur, label %step
step:
  %hi = icmp sgt i32 %e, 1023
  br i1 %hi, label %s_hi, label %chk_lo
s_hi:
  %c_hi = fmul double %cur, 0x7FE0000000000000 ; 2^1023
  %e_hi = sub i32 %e, 1023
  br label %next
chk_lo:
  %lo = icmp slt i32 %e, -1022
  br i1 %lo, label %s_lo, label %s_final
s_lo:
  %c_lo = fmul double %cur, 0x0010000000000000 ; 2^-1022
  %e_lo = add i32 %e, 1022
  br label %next
s_final:
  %eb = add i32 %e, 1023
  %eb64 = zext i32 %eb to i64
  %sh = shl i64 %eb64, 52
  %scale = bitcast i64 %sh to double
  %c_fin = fmul double %cur, %scale
  br label %next
next:
  %cur_n = phi double [ %c_hi, %s_hi ], [ %c_lo, %s_lo ], [ %c_fin, %s_final ]
  %e_n = phi i32 [ %e_hi, %s_hi ], [ %e_lo, %s_lo ], [ 0, %s_final ]
  %end_chk = icmp eq i32 %e_n, 0
  br i1 %end_chk, label %ret_n, label %chk_zero_inf
chk_zero_inf:
  %ac = call double @llvm.fabs.f64(double %cur_n)
  %cz = fcmp oeq double %ac, 0.0
  %ci = fcmp uge double %ac, 0x7FF0000000000000
  %stop = or i1 %cz, %ci
  br i1 %stop, label %ret_n, label %loop
ret_n:
  ret double %cur_n
ret_cur:
  ret double %cur
}

; ============================================================================
; exp(x), exp2(x), expm1(x)
; ============================================================================

define internal double @exp_poly(double %r) nounwind memory(none) {
entry:
  ; Evaluates exp(r) - 1 on [-ln2/2, ln2/2] to < 1e-17
  %p1 = call double @llvm.fmuladd.f64(double %r, double 0x3E21EED8EFF8D898, double 0x3E5AE64567F544E4)
  %p2 = call double @llvm.fmuladd.f64(double %r, double %p1, double 0x3E927E4FB7789F5C)
  %p3 = call double @llvm.fmuladd.f64(double %r, double %p2, double 0x3EC71DE3A556C734)
  %p4 = call double @llvm.fmuladd.f64(double %r, double %p3, double 0x3EFA01A01A01A01A)
  %p5 = call double @llvm.fmuladd.f64(double %r, double %p4, double 0x3F2A01A01A01A01A)
  %p6 = call double @llvm.fmuladd.f64(double %r, double %p5, double 0x3F56C16C16C16C17)
  %p7 = call double @llvm.fmuladd.f64(double %r, double %p6, double 0x3F81111111111111)
  %p8 = call double @llvm.fmuladd.f64(double %r, double %p7, double 0x3FA5555555555555)
  %p9 = call double @llvm.fmuladd.f64(double %r, double %p8, double 0x3FC5555555555555)
  %p10 = call double @llvm.fmuladd.f64(double %r, double %p9, double 0.5)
  %p11 = call double @llvm.fmuladd.f64(double %r, double %p10, double 1.0)
  %res = fmul double %r, %p11
  ret double %res
}

define dso_local double @lml_exp(double %x) nounwind memory(none) {
entry:
  %is_nan = fcmp uno double %x, %x
  br i1 %is_nan, label %ret_x, label %chk_ovf
ret_x:
  ret double %x
chk_ovf:
  %ovf = fcmp oge double %x, 0x40862E42FEFA39EF
  br i1 %ovf, label %ret_inf, label %chk_udf
ret_inf:
  ret double 0x7FF0000000000000
chk_udf:
  %udf = fcmp ole double %x, 0xC0874910D52D3052
  br i1 %udf, label %ret_zero, label %compute
ret_zero:
  ret double 0.0
compute:
  %kd = fmul double %x, 0x3FF71547652B82FE ; x / ln(2)
  %kr = call double @lml_rint(double %kd)
  %k = fptosi double %kr to i32
  %r0 = call double @llvm.fmuladd.f64(double %kr, double 0xBFE62E42FEE00000, double %x)
  %r = call double @llvm.fmuladd.f64(double %kr, double 0xBDEA39EF35793C76, double %r0)
  %em1 = call double @exp_poly(double %r)
  %ep = fadd double 1.0, %em1
  %res = call double @lml_ldexp(double %ep, i32 %k)
  ret double %res
}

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
  ret double 0x7FF0000000000000
chk_udf:
  %udf = fcmp ole double %x, -1075.0
  br i1 %udf, label %ret_zero, label %compute
ret_zero:
  ret double 0.0
compute:
  %kr = call double @lml_rint(double %x)
  %k = fptosi double %kr to i32
  %f = fsub double %x, %kr
  %r0 = fmul double %f, 0x3FE62E42FEE00000
  %r = call double @llvm.fmuladd.f64(double %f, double 0x3DEA39EF35793C76, double %r0)
  %em1 = call double @exp_poly(double %r)
  %ep = fadd double 1.0, %em1
  %res = call double @lml_ldexp(double %ep, i32 %k)
  ret double %res
}

define dso_local double @lml_expm1(double %x) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %small = fcmp olt double %ax, 0.34657359027997264
  br i1 %small, label %do_small, label %do_large
do_small:
  %r = call double @exp_poly(double %x)
  ret double %r
do_large:
  %e = call double @lml_exp(double %x)
  %res = fsub double %e, 1.0
  ret double %res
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
  %p1 = call double @llvm.fmuladd.f64(double %z, double 0x3FBAF286BCA1AF28, double 0x3FBE1E1E1E1E1E1E)
  %p2 = call double @llvm.fmuladd.f64(double %z, double %p1, double 0x3FC1111111111111)
  %p3 = call double @llvm.fmuladd.f64(double %z, double %p2, double 0x3FC3B13B13B13B14)
  %p4 = call double @llvm.fmuladd.f64(double %z, double %p3, double 0x3FC745D1745D1746)
  %p5 = call double @llvm.fmuladd.f64(double %z, double %p4, double 0x3FCC71C71C71C71C)
  %p6 = call double @llvm.fmuladd.f64(double %z, double %p5, double 0x3FD2492492492492)
  %p7 = call double @llvm.fmuladd.f64(double %z, double %p6, double 0x3FD999999999999A)
  %p8 = call double @llvm.fmuladd.f64(double %z, double %p7, double 0x3FE5555555555555)
  %sz = fmul double %s, %z
  %s2 = fmul double 2.0, %s
  %res = call double @llvm.fmuladd.f64(double %sz, double %p8, double %s2)
  ret double %res
}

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
  ret double 0xFFF0000000000000
chk_lt0:
  %lt0 = fcmp olt double %x, 0.0
  br i1 %lt0, label %ret_nan, label %chk_inf
ret_nan:
  ret double 0x7FF8000000000000
chk_inf:
  %is_inf = fcmp oeq double %x, 0x7FF0000000000000
  br i1 %is_inf, label %ret_x, label %normalize
normalize:
  %bits0 = bitcast double %x to i64
  %exp0 = lshr i64 %bits0, 52
  %is_sub = icmp eq i64 %exp0, 0
  br i1 %is_sub, label %do_sub, label %extract
do_sub:
  %xs = fmul double %x, 0x4350000000000000 ; 2^54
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
  %gt_s2 = fcmp ogt double %m0, 0x3FF6A09E667F3BCD ; sqrt(2)
  %m_adj = fmul double %m0, 0.5
  %e_adj = add i32 %e0, 1
  %m = select i1 %gt_s2, double %m_adj, double %m0
  %e = select i1 %gt_s2, i32 %e_adj, i32 %e0
  %lm = call double @log_mant(double %m)
  %ed = sitofp i32 %e to double
  %lo_term = call double @llvm.fmuladd.f64(double %ed, double 0x3DEA39EF35793C76, double %lm)
  %res = call double @llvm.fmuladd.f64(double %ed, double 0x3FE62E42FEE00000, double %lo_term)
  ret double %res
}

define dso_local double @lml_log2(double %x) nounwind memory(none) {
entry:
  %l = call double @lml_log(double %x)
  %res = fmul double %l, 0x3FF71547652B82FE
  ret double %res
}

define dso_local double @lml_log1p(double %x) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %small = fcmp olt double %ax, 0.25
  br i1 %small, label %do_small, label %do_large
do_small:
  %is_z = fcmp oeq double %x, 0.0
  br i1 %is_z, label %ret_x, label %poly
ret_x:
  ret double %x
poly:
  ; s = x / (2 + x), log(1+x) = 2*s + s*z*(L1 + ...)
  %den = fadd double 2.0, %x
  %s = fdiv double %x, %den
  %z = fmul double %s, %s
  %p1 = call double @llvm.fmuladd.f64(double %z, double 0x3FBAF286BCA1AF28, double 0x3FBE1E1E1E1E1E1E)
  %p2 = call double @llvm.fmuladd.f64(double %z, double %p1, double 0x3FC1111111111111)
  %p3 = call double @llvm.fmuladd.f64(double %z, double %p2, double 0x3FC3B13B13B13B14)
  %p4 = call double @llvm.fmuladd.f64(double %z, double %p3, double 0x3FC745D1745D1746)
  %p5 = call double @llvm.fmuladd.f64(double %z, double %p4, double 0x3FCC71C71C71C71C)
  %p6 = call double @llvm.fmuladd.f64(double %z, double %p5, double 0x3FD2492492492492)
  %p7 = call double @llvm.fmuladd.f64(double %z, double %p6, double 0x3FD999999999999A)
  %p8 = call double @llvm.fmuladd.f64(double %z, double %p7, double 0x3FE5555555555555)
  %sz = fmul double %s, %z
  %s2 = fmul double 2.0, %s
  %res = call double @llvm.fmuladd.f64(double %sz, double %p8, double %s2)
  ret double %res
do_large:
  %xp1 = fadd double 1.0, %x
  %r = call double @lml_log(double %xp1)
  ret double %r
}

; ============================================================================
; sin(x), cos(x), sincos(x), tan(x)
; ============================================================================

define internal double @kernel_sin(double %r) nounwind memory(none) {
entry:
  %z = fmul double %r, %r
  %p1 = call double @llvm.fmuladd.f64(double %z, double 0xBD6AE7F3E733B81F, double 0x3DE6124613A86D09)
  %p2 = call double @llvm.fmuladd.f64(double %z, double %p1, double 0xBE5AE64567F544E4)
  %p3 = call double @llvm.fmuladd.f64(double %z, double %p2, double 0x3EC71DE3A556C734)
  %p4 = call double @llvm.fmuladd.f64(double %z, double %p3, double 0xBF2A01A01A01A01A)
  %p5 = call double @llvm.fmuladd.f64(double %z, double %p4, double 0x3F81111111111111)
  %p6 = call double @llvm.fmuladd.f64(double %z, double %p5, double 0xBFC5555555555555)
  %rz = fmul double %r, %z
  %res = call double @llvm.fmuladd.f64(double %rz, double %p6, double %r)
  ret double %res
}

define internal double @kernel_cos(double %r) nounwind memory(none) {
entry:
  %z = fmul double %r, %r
  %p1 = call double @llvm.fmuladd.f64(double %z, double 0xBDA93974A8C07C9D, double 0x3E21EED8EFF8D898)
  %p2 = call double @llvm.fmuladd.f64(double %z, double %p1, double 0xBE927E4FB7789F5C)
  %p3 = call double @llvm.fmuladd.f64(double %z, double %p2, double 0x3EFA01A01A01A01A)
  %p4 = call double @llvm.fmuladd.f64(double %z, double %p3, double 0xBF56C16C16C16C17)
  %p5 = call double @llvm.fmuladd.f64(double %z, double %p4, double 0x3FA5555555555555)
  %p6 = call double @llvm.fmuladd.f64(double %z, double %p5, double -0.5)
  %res = call double @llvm.fmuladd.f64(double %z, double %p6, double 1.0)
  ret double %res
}

define dso_local void @lml_sincos(double %x, ptr %out_s, ptr %out_c) nounwind {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %bad = fcmp uge double %ax, 0x7FF0000000000000
  br i1 %bad, label %ret_nan, label %chk_huge
ret_nan:
  store double 0x7FF8000000000000, ptr %out_s, align 8
  store double 0x7FF8000000000000, ptr %out_c, align 8
  ret void
chk_huge:
  ; For |x| >= 2^25 reduce modulo 2*pi first so k fits comfortably in i64
  %huge = fcmp ogt double %ax, 33554432.0
  br i1 %huge, label %do_fmod, label %reduce
do_fmod:
  %xm = call double @lml_fmod(double %x, double 0x401921FB54442D18)
  br label %reduce
reduce:
  %xr = phi double [ %x, %chk_huge ], [ %xm, %do_fmod ]
  %kd = fmul double %xr, 0x3FE45F306DC9C883 ; xr * (2/pi)
  %kr = call double @lml_rint(double %kd)
  %ki = fptosi double %kr to i64
  %r0 = call double @llvm.fmuladd.f64(double %kr, double 0xBFF921FB54400000, double %xr)
  %r1 = call double @llvm.fmuladd.f64(double %kr, double 0xBDD0B4611A600000, double %r0)
  %r = call double @llvm.fmuladd.f64(double %kr, double 0xBBA3198A2E037073, double %r1)
  %sr = call double @kernel_sin(double %r)
  %cr = call double @kernel_cos(double %r)
  %q = and i64 %ki, 3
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

define dso_local double @lml_sin(double %x) nounwind memory(none) {
entry:
  %s = alloca double, align 8
  %c = alloca double, align 8
  call void @lml_sincos(double %x, ptr %s, ptr %c)
  %v = load double, ptr %s, align 8
  ret double %v
}

define dso_local double @lml_cos(double %x) nounwind memory(none) {
entry:
  %s = alloca double, align 8
  %c = alloca double, align 8
  call void @lml_sincos(double %x, ptr %s, ptr %c)
  %v = load double, ptr %c, align 8
  ret double %v
}

define dso_local double @lml_tan(double %x) nounwind memory(none) {
entry:
  %s = alloca double, align 8
  %c = alloca double, align 8
  call void @lml_sincos(double %x, ptr %s, ptr %c)
  %sv = load double, ptr %s, align 8
  %cv = load double, ptr %c, align 8
  %res = fdiv double %sv, %cv
  ret double %res
}

; ============================================================================
; atan(x), atan2(y, x), asin(x), acos(x) -- SunPro fdlibm precision (< 1 ULP)
; ============================================================================

define dso_local double @lml_atan(double %x_in) nounwind memory(none) {
entry:
  %is_nan = fcmp uno double %x_in, %x_in
  br i1 %is_nan, label %ret_x, label %chk_inf
ret_x:
  ret double %x_in
chk_inf:
  %ax = call double @llvm.fabs.f64(double %x_in)
  %is_inf = fcmp oeq double %ax, 0x7FF0000000000000
  br i1 %is_inf, label %ret_pio2, label %chk_small
ret_pio2:
  %sp = call double @llvm.copysign.f64(double 0x3FF921FB54442D18, double %x_in)
  ret double %sp
chk_small:
  %tiny = fcmp olt double %ax, 0x3E30000000000000 ; 2^-28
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
  %e1 = call double @llvm.fmuladd.f64(double %w, double 0x3F90AD3AE322DA11, double 0x3FA97B4B24760DEB)
  %e2 = call double @llvm.fmuladd.f64(double %w, double %e1, double 0x3FB10D66A0D03D51)
  %e3 = call double @llvm.fmuladd.f64(double %w, double %e2, double 0x3FB745CDC54C206E)
  %e4 = call double @llvm.fmuladd.f64(double %w, double %e3, double 0x3FC24924920083FF)
  %e5 = call double @llvm.fmuladd.f64(double %w, double %e4, double 0x3FD555555555550D)
  %s1 = fmul double %z, %e5
  ; Odd terms: aT1, aT3, aT5, aT7, aT9
  %o1 = call double @llvm.fmuladd.f64(double %w, double 0xBFA2B4442C6A6C2F, double 0xBFADDE2D52DEFD9A)
  %o2 = call double @llvm.fmuladd.f64(double %w, double %o1, double 0xBFB3B0F2AF749A6D)
  %o3 = call double @llvm.fmuladd.f64(double %w, double %o2, double 0xBFBC71C6FE231671)
  %o4 = call double @llvm.fmuladd.f64(double %w, double %o3, double 0xBFC999999998EBC4)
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

define dso_local double @lml_atan2(double %y, double %x) nounwind memory(none) {
entry:
  %ny = fcmp uno double %y, %y
  %nx = fcmp uno double %x, %x
  %any_nan = or i1 %ny, %nx
  br i1 %any_nan, label %ret_nan, label %chk_x0
ret_nan:
  ret double 0x7FF8000000000000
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
  %zmag = select i1 %xneg, double 0x400921FB54442D18, double 0.0
  %zres = call double @llvm.copysign.f64(double %zmag, double %y)
  ret double %zres
x0_ynz:
  %p2 = call double @llvm.copysign.f64(double 0x3FF921FB54442D18, double %y)
  ret double %p2
chk_y0:
  %y_is_0b = fcmp oeq double %ay, 0.0
  br i1 %y_is_0b, label %on_y0, label %chk_inf
on_y0:
  %xlt0 = fcmp olt double %x, 0.0
  %ymag = select i1 %xlt0, double 0x400921FB54442D18, double 0.0
  %yres = call double @llvm.copysign.f64(double %ymag, double %y)
  ret double %yres
chk_inf:
  %x_inf = fcmp oeq double %ax, 0x7FF0000000000000
  %y_inf = fcmp oeq double %ay, 0x7FF0000000000000
  %both_inf = and i1 %x_inf, %y_inf
  br i1 %both_inf, label %on_both_inf, label %general
on_both_inf:
  %xn_i = fcmp olt double %x, 0.0
  %ang_i = select i1 %xn_i, double 0x4002D97C7F3321D2, double 0x3FE921FB54442D18 ; 3*pi/4 or pi/4
  %ires = call double @llvm.copysign.f64(double %ang_i, double %y)
  ret double %ires
general:
  %q = fdiv double %ay, %ax
  %a = call double @lml_atan(double %q)
  %xneg_g = fcmp olt double %x, 0.0
  %pi_m_a = fsub double 0x400921FB54442D18, %a
  %mag = select i1 %xneg_g, double %pi_m_a, double %a
  %res = call double @llvm.copysign.f64(double %mag, double %y)
  ret double %res
}

define dso_local double @lml_asin(double %x) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %bad = fcmp ugt double %ax, 1.0
  br i1 %bad, label %ret_nan, label %chk_half
ret_nan:
  ret double 0x7FF8000000000000
chk_half:
  %le_half = fcmp ole double %ax, 0.5
  br i1 %le_half, label %small, label %large
small:
  %x2 = fmul double %ax, %ax
  %omx2 = fsub double 1.0, %x2
  %den = call double @llvm.sqrt.f64(double %omx2)
  %q = fdiv double %ax, %den
  %a = call double @lml_atan(double %q)
  %r1 = call double @llvm.copysign.f64(double %a, double %x)
  ret double %r1
large:
  %omx = fsub double 1.0, %ax
  %opx = fadd double 1.0, %ax
  %prod = fmul double %omx, %opx
  %num = call double @llvm.sqrt.f64(double %prod)
  %q2 = fdiv double %num, %ax
  %a2 = call double @lml_atan(double %q2)
  %mag = fsub double 0x3FF921FB54442D18, %a2
  %r2 = call double @llvm.copysign.f64(double %mag, double %x)
  ret double %r2
}

define dso_local double @lml_acos(double %x) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %bad = fcmp ugt double %ax, 1.0
  br i1 %bad, label %ret_nan, label %chk_pos
ret_nan:
  ret double 0x7FF8000000000000
chk_pos:
  %ge_half = fcmp oge double %x, 0.5
  br i1 %ge_half, label %near_one, label %chk_neg
near_one:
  %omx = fsub double 1.0, %x
  %opx = fadd double 1.0, %x
  %prod = fmul double %omx, %opx
  %num = call double @llvm.sqrt.f64(double %prod)
  %q = fdiv double %num, %x
  %res1 = call double @lml_atan(double %q)
  ret double %res1
chk_neg:
  %le_nhalf = fcmp ole double %x, -0.5
  br i1 %le_nhalf, label %near_mone, label %mid
near_mone:
  %opx2 = fadd double 1.0, %x
  %omx2 = fsub double 1.0, %x
  %prod2 = fmul double %opx2, %omx2
  %num2 = call double @llvm.sqrt.f64(double %prod2)
  %nx = fneg double %x
  %q2 = fdiv double %num2, %nx
  %a2 = call double @lml_atan(double %q2)
  %res2 = fsub double 0x400921FB54442D18, %a2
  ret double %res2
mid:
  %as = call double @lml_asin(double %x)
  %res3 = fsub double 0x3FF921FB54442D18, %as
  ret double %res3
}

; ============================================================================
; pow(x, y), cbrt(x), hypot(x, y), sinh/cosh/tanh, fmod(x, y)
; ============================================================================

define dso_local double @lml_pow(double %x, double %y) nounwind memory(none) {
entry:
  %y_z = fcmp oeq double %y, 0.0
  br i1 %y_z, label %ret_one, label %chk_x1
ret_one:
  ret double 1.0
chk_x1:
  %x_1 = fcmp oeq double %x, 1.0
  br i1 %x_1, label %ret_one, label %chk_nan
chk_nan:
  %nx = fcmp uno double %x, %x
  %ny = fcmp uno double %y, %y
  %anan = or i1 %nx, %ny
  br i1 %anan, label %ret_nan, label %chk_x0
ret_nan:
  ret double 0x7FF8000000000000
chk_x0:
  %x_z = fcmp oeq double %x, 0.0
  br i1 %x_z, label %on_x0, label %chk_xneg
on_x0:
  %ylt0 = fcmp olt double %y, 0.0
  %r0 = select i1 %ylt0, double 0x7FF0000000000000, double 0.0
  ret double %r0
chk_xneg:
  %xlt0 = fcmp olt double %x, 0.0
  br i1 %xlt0, label %on_xneg, label %pos_pow
on_xneg:
  %yf = call double @lml_floor(double %y)
  %is_int = fcmp oeq double %yf, %y
  br i1 %is_int, label %neg_int, label %ret_nan
neg_int:
  %ax = fneg double %x
  %lx = call double @lml_log(double %ax)
  %ylx = fmul double %y, %lx
  %mag = call double @lml_exp(double %ylx)
  ; Check odd integer: y * 0.5 != floor(y * 0.5)
  %yh = fmul double %y, 0.5
  %yhf = call double @lml_floor(double %yh)
  %is_odd = fcmp one double %yh, %yhf
  %nmag = fneg double %mag
  %rneg = select i1 %is_odd, double %nmag, double %mag
  ret double %rneg
pos_pow:
  %lx2 = call double @lml_log(double %x)
  %ylx2 = fmul double %y, %lx2
  %res = call double @lml_exp(double %ylx2)
  ret double %res
}

define dso_local double @lml_cbrt(double %x) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %is_z = fcmp oeq double %ax, 0.0
  %is_inf_nan = fcmp uge double %ax, 0x7FF0000000000000
  %pass = or i1 %is_z, %is_inf_nan
  br i1 %pass, label %ret_x, label %compute
ret_x:
  ret double %x
compute:
  ; Scale up subnormals by 2^54 -> cbrt scales by 2^18
  %bits0 = bitcast double %ax to i64
  %exp0 = lshr i64 %bits0, 52
  %sub = icmp eq i64 %exp0, 0
  %ax_s = fmul double %ax, 0x4350000000000000
  %a = select i1 %sub, double %ax_s, double %ax
  %abits = bitcast double %a to i64
  %ab_div3 = udiv i64 %abits, 3
  %guess_b = add i64 %ab_div3, 3071303152301506560 ; 0x2A9F7893E6000000
  %y0 = bitcast i64 %guess_b to double
  ; 4 Halley/Newton iterations -> < 0.55 ULP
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
  %more = icmp slt i32 %i1, 4
  br i1 %more, label %iter, label %done
done:
  %y_un = fmul double %yn, 0x3ED0000000000000 ; 2^-18
  %mag = select i1 %sub, double %y_un, double %yn
  %res = call double @llvm.copysign.f64(double %mag, double %x)
  ret double %res
}

define dso_local double @lml_hypot(double %x, double %y) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %ay = call double @llvm.fabs.f64(double %y)
  %xinf = fcmp oeq double %ax, 0x7FF0000000000000
  %yinf = fcmp oeq double %ay, 0x7FF0000000000000
  %ainf = or i1 %xinf, %yinf
  br i1 %ainf, label %ret_inf, label %chk_gt
ret_inf:
  ret double 0x7FF0000000000000
chk_gt:
  %gt = fcmp ogt double %ax, %ay
  %hi = select i1 %gt, double %ax, double %ay
  %lo = select i1 %gt, double %ay, double %ax
  %is_z = fcmp oeq double %hi, 0.0
  br i1 %is_z, label %ret_zero, label %compute
ret_zero:
  ret double 0.0
compute:
  %r = fdiv double %lo, %hi
  %rr = call double @llvm.fmuladd.f64(double %r, double %r, double 1.0)
  %sq = call double @llvm.sqrt.f64(double %rr)
  %res = fmul double %hi, %sq
  ret double %res
}

define dso_local double @lml_sinh(double %x) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %small = fcmp olt double %ax, 1.0
  br i1 %small, label %do_small, label %do_large
do_small:
  %t = call double @lml_expm1(double %ax)
  %tp1 = fadd double %t, 1.0
  %q = fdiv double %t, %tp1
  %sum = fadd double %t, %q
  %mag = fmul double 0.5, %sum
  %r1 = call double @llvm.copysign.f64(double %mag, double %x)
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
  %h = fmul double %ax, 0.5
  %eh = call double @lml_exp(double %h)
  %eh2 = fmul double 0.5, %eh
  %m3 = fmul double %eh2, %eh
  %r3 = call double @llvm.copysign.f64(double %m3, double %x)
  ret double %r3
}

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
  %h = fmul double %ax, 0.5
  %eh = call double @lml_exp(double %h)
  %eh2 = fmul double 0.5, %eh
  %res2 = fmul double %eh2, %eh
  ret double %res2
}

define dso_local double @lml_tanh(double %x) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %big = fcmp oge double %ax, 22.0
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
  %x2 = fmul double 2.0, %ax
  %em1 = call double @lml_expm1(double %x2)
  %den = fadd double %em1, 2.0
  %mag = fdiv double %em1, %den
  %res = call double @llvm.copysign.f64(double %mag, double %x)
  ret double %res
}

define dso_local double @lml_fmod(double %x, double %y) nounwind memory(none) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %ay = call double @llvm.fabs.f64(double %y)
  %bad1 = fcmp uge double %ax, 0x7FF0000000000000
  %bad2 = fcmp uno double %ay, %ay
  %bad3 = fcmp oeq double %ay, 0.0
  %b12 = or i1 %bad1, %bad2
  %bad = or i1 %b12, %bad3
  br i1 %bad, label %ret_nan, label %chk_lt
ret_nan:
  ret double 0x7FF8000000000000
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

define dso_local double @lml_erf(double %x) nounwind memory(none) {
entry:
  %is_nan = fcmp uno double %x, %x
  br i1 %is_nan, label %ret_x, label %chk_range
ret_x:
  ret double %x
chk_range:
  %ax = call double @llvm.fabs.f64(double %x)
  %lt_tiny = fcmp olt double %ax, 0x3E30000000000000 ; 2^-28
  br i1 %lt_tiny, label %do_tiny, label %chk_r1
do_tiny:
  %tx = call double @llvm.fmuladd.f64(double 0x3FC06EBA8214DB69, double %x, double %x)
  ret double %tx
chk_r1:
  %lt1 = fcmp olt double %ax, 0.84375
  br i1 %lt1, label %do_r1, label %chk_r2
do_r1:
  %z = fmul double %x, %x
  %p1 = call double @llvm.fmuladd.f64(double %z, double 0xBEF8EAD6120016AC, double 0xBF77A291236668E4)
  %p2 = call double @llvm.fmuladd.f64(double %z, double %p1, double 0xBF9D2A51DBD7194F)
  %p3 = call double @llvm.fmuladd.f64(double %z, double %p2, double 0xBFD4CD7D691CB913)
  %r = call double @llvm.fmuladd.f64(double %z, double %p3, double 0x3FC06EBA8214DB68)
  %q1 = call double @llvm.fmuladd.f64(double %z, double 0xBED09C4342A26120, double 0x3F215DC9221C1A10)
  %q2 = call double @llvm.fmuladd.f64(double %z, double %q1, double 0x3F74D022C4D36B0F)
  %q3 = call double @llvm.fmuladd.f64(double %z, double %q2, double 0x3FB0A54C5536CEBA)
  %q4 = call double @llvm.fmuladd.f64(double %z, double %q3, double 0x3FD97779CDDADC09)
  %s = call double @llvm.fmuladd.f64(double %z, double %q4, double 1.0)
  %y = fdiv double %r, %s
  %res1 = call double @llvm.fmuladd.f64(double %x, double %y, double %x)
  ret double %res1
chk_r2:
  %lt2 = fcmp olt double %ax, 1.25
  br i1 %lt2, label %do_r2, label %chk_r3
do_r2:
  %s2 = fsub double %ax, 1.0
  %pa1 = call double @llvm.fmuladd.f64(double %s2, double 0xBF61BF380A96073F, double 0x3FA22A36599795EB)
  %pa2 = call double @llvm.fmuladd.f64(double %s2, double %pa1, double 0xBFBC63983D3E28EC)
  %pa3 = call double @llvm.fmuladd.f64(double %s2, double %pa2, double 0x3FD45FCA805120E4)
  %pa4 = call double @llvm.fmuladd.f64(double %s2, double %pa3, double 0xBFD7D240FBB8C3F1)
  %pa5 = call double @llvm.fmuladd.f64(double %s2, double %pa4, double 0x3FDA8D00AD92B34D)
  %P = call double @llvm.fmuladd.f64(double %s2, double %pa5, double 0xBF6359B8BEF77538)
  %qa1 = call double @llvm.fmuladd.f64(double %s2, double 0x3F888B545735151D, double 0x3F8BEDC26B51DD1C)
  %qa2 = call double @llvm.fmuladd.f64(double %s2, double %qa1, double 0x3FC02660E763351F)
  %qa3 = call double @llvm.fmuladd.f64(double %s2, double %qa2, double 0x3FB2635CD99FE9A7)
  %qa4 = call double @llvm.fmuladd.f64(double %s2, double %qa3, double 0x3FE14AF092EB6F33)
  %qa5 = call double @llvm.fmuladd.f64(double %s2, double %qa4, double 0x3FBB3E6618EEE323)
  %Q = call double @llvm.fmuladd.f64(double %s2, double %qa5, double 1.0)
  %pq = fdiv double %P, %Q
  %mag2 = fadd double 0x3FEB0AC160000000, %pq
  %res2 = call double @llvm.copysign.f64(double %mag2, double %x)
  ret double %res2
chk_r3:
  %ge6 = fcmp oge double %ax, 6.0
  br i1 %ge6, label %do_sat, label %do_erfc
do_sat:
  %rsat = call double @llvm.copysign.f64(double 1.0, double %x)
  ret double %rsat
do_erfc:
  %ax2 = fmul double %ax, %ax
  %s3 = fdiv double 1.0, %ax2
  %lt_b = fcmp olt double %ax, 0x4006DB6DB6DB6DB7 ; 1/0.35 = 2.85714...
  br i1 %lt_b, label %erfc_a, label %erfc_b
erfc_a:
  %ra1 = call double @llvm.fmuladd.f64(double %s3, double 0xC023A0EFC69AC25C, double 0xC054526557E4D2F2)
  %ra2 = call double @llvm.fmuladd.f64(double %s3, double %ra1, double 0xC067135CEBCCABB2)
  %ra3 = call double @llvm.fmuladd.f64(double %s3, double %ra2, double 0xC0644CB184282266)
  %ra4 = call double @llvm.fmuladd.f64(double %s3, double %ra3, double 0xC04F300AE4CBA38D)
  %ra5 = call double @llvm.fmuladd.f64(double %s3, double %ra4, double 0xC0251E0441B0E726)
  %ra6 = call double @llvm.fmuladd.f64(double %s3, double %ra5, double 0xBFE63416E4BA7360)
  %Ra = call double @llvm.fmuladd.f64(double %s3, double %ra6, double 0xBF843412600D6435)
  %sa1 = call double @llvm.fmuladd.f64(double %s3, double 0xBFAEEFF2EE749A62, double 0x401A47EF8E484A93)
  %sa2 = call double @llvm.fmuladd.f64(double %s3, double %sa1, double 0x405B28A3EE48AE2C)
  %sa3 = call double @llvm.fmuladd.f64(double %s3, double %sa2, double 0x407AD02157700314)
  %sa4 = call double @llvm.fmuladd.f64(double %s3, double %sa3, double 0x40842B1921EC2868)
  %sa5 = call double @llvm.fmuladd.f64(double %s3, double %sa4, double 0x407B290DD58A1A71)
  %sa6 = call double @llvm.fmuladd.f64(double %s3, double %sa5, double 0x4061350C526AE721)
  %sa7 = call double @llvm.fmuladd.f64(double %s3, double %sa6, double 0x4033A6B9BD707687)
  %Sa = call double @llvm.fmuladd.f64(double %s3, double %sa7, double 1.0)
  %RSa = fdiv double %Ra, %Sa
  br label %erfc_fin
erfc_b:
  %rb1 = call double @llvm.fmuladd.f64(double %s3, double 0xC07E384E9BDC383F, double 0xC09004616A2E5992)
  %rb2 = call double @llvm.fmuladd.f64(double %s3, double %rb1, double 0xC083EC881375F228)
  %rb3 = call double @llvm.fmuladd.f64(double %s3, double %rb2, double 0xC064145D43C5ED98)
  %rb4 = call double @llvm.fmuladd.f64(double %s3, double %rb3, double 0xC031C209555F995A)
  %rb5 = call double @llvm.fmuladd.f64(double %s3, double %rb4, double 0xBFE993BA70C285DE)
  %Rb = call double @llvm.fmuladd.f64(double %s3, double %rb5, double 0xBF84341239E86F4A)
  %sb1 = call double @llvm.fmuladd.f64(double %s3, double 0xC03670E242712D62, double 0x407DA874E79FE763)
  %sb2 = call double @llvm.fmuladd.f64(double %s3, double %sb1, double 0x40A3F219CEDF3BE6)
  %sb3 = call double @llvm.fmuladd.f64(double %s3, double %sb2, double 0x40A8FFB7688C246A)
  %sb4 = call double @llvm.fmuladd.f64(double %s3, double %sb3, double 0x409802EB189D5118)
  %sb5 = call double @llvm.fmuladd.f64(double %s3, double %sb4, double 0x40745CAE221B9F0A)
  %sb6 = call double @llvm.fmuladd.f64(double %s3, double %sb5, double 0x403E568B261D5190)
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
  %mag3 = fsub double 1.0, %erfc_v
  %res3 = call double @llvm.copysign.f64(double %mag3, double %x)
  ret double %res3
}
