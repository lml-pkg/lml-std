; lml/math (libm_f32.ll) -- Zero-CRT IEEE-754 single-precision math library
; (<= 1 ULP native f32 sinf/cosf/sincosf/expf/logf + f64 core) + ErfInv, FastExp, FastExp4.

declare double @lml_sin(double)
declare double @lml_cos(double)
declare void @lml_sincos(double, ptr captures(none), ptr captures(none)) nounwind memory(argmem: write)
declare double @lml_tan(double)
declare double @lml_asin(double)
declare double @lml_acos(double)
declare double @lml_atan(double)
declare double @lml_atan2(double, double)
declare double @lml_exp(double)
declare double @lml_exp2(double)
declare double @lml_expm1(double)
declare double @lml_log(double)
declare double @lml_log2(double)
declare double @lml_log1p(double)
declare double @lml_pow(double, double)
declare double @lml_cbrt(double)
declare double @lml_hypot(double, double)
declare double @lml_sinh(double)
declare double @lml_cosh(double)
declare double @lml_tanh(double)
declare double @lml_fmod(double, double)
declare double @lml_ldexp(double, i32)
declare double @lml_erf(double)
declare double @lml_rint(double)

declare float @llvm.sqrt.f32(float)
declare float @llvm.fabs.f32(float)
declare float @llvm.fmuladd.f32(float, float, float)
declare double @llvm.fmuladd.f64(double, double, double)
declare float @llvm.copysign.f32(float, float)
declare <4 x float> @llvm.fmuladd.v4f32(<4 x float>, <4 x float>, <4 x float>)

define dso_local float @lml_floorf(float %x) nounwind memory(none) alwaysinline {
entry:
  %ax = call float @llvm.fabs.f32(float %x)
  %big = fcmp uge float %ax, 8388608.0 ; 2^23 or NaN
  br i1 %big, label %ret_x, label %do_fl
ret_x:
  ret float %x
do_fl:
  %i = fptosi float %x to i32
  %t = sitofp i32 %i to float
  %gt = fcmp ogt float %t, %x
  %tm1 = fsub float %t, 1.0
  %r = select i1 %gt, float %tm1, float %t
  %res = call float @llvm.copysign.f32(float %r, float %x)
  ret float %res
}

define dso_local float @lml_ceilf(float %x) nounwind memory(none) alwaysinline {
entry:
  %ax = call float @llvm.fabs.f32(float %x)
  %big = fcmp uge float %ax, 8388608.0
  br i1 %big, label %ret_x, label %do_ce
ret_x:
  ret float %x
do_ce:
  %i = fptosi float %x to i32
  %t = sitofp i32 %i to float
  %lt = fcmp olt float %t, %x
  %tp1 = fadd float %t, 1.0
  %r = select i1 %lt, float %tp1, float %t
  %res = call float @llvm.copysign.f32(float %r, float %x)
  ret float %res
}

define dso_local float @lml_sinf(float %x) nounwind memory(none) {
entry:
  %ax = call float @llvm.fabs.f32(float %x)
  %tiny = fcmp olt float %ax, 0x3F30000000000000 ; 2^-12 (preserves +-0.0 & subnormals)
  br i1 %tiny, label %ret_tiny, label %chk_big
ret_tiny:
  ret float %x
chk_big:
  %big = fcmp uge float %ax, 8192.0
  br i1 %big, label %fallback, label %fast
fallback:
  %d = fpext float %x to double
  %r = call double @lml_sin(double %d)
  %f = fptrunc double %r to float
  ret float %f
fast:
  %xd = fpext float %x to double
  %k0 = fmul double %xd, 0x3FE45F306DC9C883 ; 2/pi
  %kd = call double @lml_rint(double %k0)
  %k = fptosi double %kd to i32
  %nkd = fneg double %kd
  %rd0 = call double @llvm.fmuladd.f64(double %nkd, double 0x3FF921FB54400000, double %xd)
  %rd = call double @llvm.fmuladd.f64(double %nkd, double 0x3DD0B4611A626331, double %rd0)
  %r2 = fmul double %rd, %rd
  %q = and i32 %k, 3
  %b0_i = and i32 %q, 1
  %b0 = icmp ne i32 %b0_i, 0
  %b1_i = and i32 %q, 2
  %b1 = icmp ne i32 %b1_i, 0
  br i1 %b0, label %do_cos, label %do_sin
do_sin:
  %sp1 = call double @llvm.fmuladd.f64(double 0x3EC71DE3A556C734, double %r2, double 0xBF2A01A01A01A01A)
  %sp2 = call double @llvm.fmuladd.f64(double %sp1, double %r2, double 0x3F81111111111111)
  %sp3 = call double @llvm.fmuladd.f64(double %sp2, double %r2, double 0xBFC5555555555555)
  %r3 = fmul double %rd, %r2
  %svd = call double @llvm.fmuladd.f64(double %r3, double %sp3, double %rd)
  %sv = fptrunc double %svd to float
  %nsv = fneg float %sv
  %res_s = select i1 %b1, float %nsv, float %sv
  ret float %res_s
do_cos:
  %cp0 = call double @llvm.fmuladd.f64(double 0xBE927E4FB7789F5C, double %r2, double 0x3EFA01A01A01A01A)
  %cp1 = call double @llvm.fmuladd.f64(double %cp0, double %r2, double 0xBF56C16C16C16C17)
  %cp2 = call double @llvm.fmuladd.f64(double %cp1, double %r2, double 0x3FA5555555555555)
  %cp3 = call double @llvm.fmuladd.f64(double %cp2, double %r2, double -0.5)
  %cvd = call double @llvm.fmuladd.f64(double %r2, double %cp3, double 1.0)
  %cv = fptrunc double %cvd to float
  %ncv = fneg float %cv
  %res_c = select i1 %b1, float %ncv, float %cv
  ret float %res_c
}

define dso_local float @lml_cosf(float %x) nounwind memory(none) {
entry:
  %ax = call float @llvm.fabs.f32(float %x)
  %tiny = fcmp olt float %ax, 0x3F30000000000000 ; 2^-12
  br i1 %tiny, label %ret_one, label %chk_big
ret_one:
  ret float 1.0
chk_big:
  %big = fcmp uge float %ax, 8192.0
  br i1 %big, label %fallback, label %fast
fallback:
  %d = fpext float %x to double
  %r = call double @lml_cos(double %d)
  %f = fptrunc double %r to float
  ret float %f
fast:
  %xd = fpext float %x to double
  %k0 = fmul double %xd, 0x3FE45F306DC9C883
  %kd = call double @lml_rint(double %k0)
  %k = fptosi double %kd to i32
  %nkd = fneg double %kd
  %rd0 = call double @llvm.fmuladd.f64(double %nkd, double 0x3FF921FB54400000, double %xd)
  %rd = call double @llvm.fmuladd.f64(double %nkd, double 0x3DD0B4611A626331, double %rd0)
  %r2 = fmul double %rd, %rd
  %kp1 = add i32 %k, 1
  %q = and i32 %kp1, 3
  %b0_i = and i32 %q, 1
  %b0 = icmp ne i32 %b0_i, 0
  %b1_i = and i32 %q, 2
  %b1 = icmp ne i32 %b1_i, 0
  br i1 %b0, label %do_cos, label %do_sin
do_sin:
  %sp1 = call double @llvm.fmuladd.f64(double 0x3EC71DE3A556C734, double %r2, double 0xBF2A01A01A01A01A)
  %sp2 = call double @llvm.fmuladd.f64(double %sp1, double %r2, double 0x3F81111111111111)
  %sp3 = call double @llvm.fmuladd.f64(double %sp2, double %r2, double 0xBFC5555555555555)
  %r3 = fmul double %rd, %r2
  %svd = call double @llvm.fmuladd.f64(double %r3, double %sp3, double %rd)
  %sv = fptrunc double %svd to float
  %nsv = fneg float %sv
  %res_s = select i1 %b1, float %nsv, float %sv
  ret float %res_s
do_cos:
  %cp0 = call double @llvm.fmuladd.f64(double 0xBE927E4FB7789F5C, double %r2, double 0x3EFA01A01A01A01A)
  %cp1 = call double @llvm.fmuladd.f64(double %cp0, double %r2, double 0xBF56C16C16C16C17)
  %cp2 = call double @llvm.fmuladd.f64(double %cp1, double %r2, double 0x3FA5555555555555)
  %cp3 = call double @llvm.fmuladd.f64(double %cp2, double %r2, double -0.5)
  %cvd = call double @llvm.fmuladd.f64(double %r2, double %cp3, double 1.0)
  %cv = fptrunc double %cvd to float
  %ncv = fneg float %cv
  %res_c = select i1 %b1, float %ncv, float %cv
  ret float %res_c
}

define dso_local void @lml_sincosf(float %x, ptr captures(none) %out_s, ptr captures(none) %out_c) nounwind memory(argmem: write) {
entry:
  %sd = alloca double, align 8
  %cd = alloca double, align 8
  %ax = call float @llvm.fabs.f32(float %x)
  %tiny = fcmp olt float %ax, 0x3F30000000000000 ; 2^-12 (preserves +-0.0 & subnormals)
  br i1 %tiny, label %ret_tiny, label %chk_big
ret_tiny:
  store float %x, ptr %out_s, align 4
  store float 1.0, ptr %out_c, align 4
  ret void
chk_big:
  %big = fcmp uge float %ax, 8192.0
  br i1 %big, label %fallback, label %fast
fallback:
  %d = fpext float %x to double
  call void @lml_sincos(double %d, ptr %sd, ptr %cd)
  %sv0 = load double, ptr %sd, align 8
  %cv0 = load double, ptr %cd, align 8
  %sf0 = fptrunc double %sv0 to float
  %cf0 = fptrunc double %cv0 to float
  store float %sf0, ptr %out_s, align 4
  store float %cf0, ptr %out_c, align 4
  ret void
fast:
  %xd = fpext float %x to double
  %k0 = fmul double %xd, 0x3FE45F306DC9C883
  %kd = call double @lml_rint(double %k0)
  %k = fptosi double %kd to i32
  %nkd = fneg double %kd
  %rd0 = call double @llvm.fmuladd.f64(double %nkd, double 0x3FF921FB54400000, double %xd)
  %rd = call double @llvm.fmuladd.f64(double %nkd, double 0x3DD0B4611A626331, double %rd0)
  %r2 = fmul double %rd, %rd
  %sp1 = call double @llvm.fmuladd.f64(double 0x3EC71DE3A556C734, double %r2, double 0xBF2A01A01A01A01A)
  %sp2 = call double @llvm.fmuladd.f64(double %sp1, double %r2, double 0x3F81111111111111)
  %sp3 = call double @llvm.fmuladd.f64(double %sp2, double %r2, double 0xBFC5555555555555)
  %r3 = fmul double %rd, %r2
  %svd = call double @llvm.fmuladd.f64(double %r3, double %sp3, double %rd)
  %sv = fptrunc double %svd to float
  %cp0 = call double @llvm.fmuladd.f64(double 0xBE927E4FB7789F5C, double %r2, double 0x3EFA01A01A01A01A)
  %cp1 = call double @llvm.fmuladd.f64(double %cp0, double %r2, double 0xBF56C16C16C16C17)
  %cp2 = call double @llvm.fmuladd.f64(double %cp1, double %r2, double 0x3FA5555555555555)
  %cp3 = call double @llvm.fmuladd.f64(double %cp2, double %r2, double -0.5)
  %cvd = call double @llvm.fmuladd.f64(double %r2, double %cp3, double 1.0)
  %cv = fptrunc double %cvd to float
  %q = and i32 %k, 3
  %s_odd_i = and i32 %q, 1
  %s_odd = icmp ne i32 %s_odd_i, 0
  %s_neg_i = and i32 %q, 2
  %s_neg = icmp ne i32 %s_neg_i, 0
  %smag = select i1 %s_odd, float %cv, float %sv
  %nsmag = fneg float %smag
  %sres = select i1 %s_neg, float %nsmag, float %smag
  %kp1 = add i32 %k, 1
  %qc = and i32 %kp1, 3
  %c_odd_i = and i32 %qc, 1
  %c_odd = icmp ne i32 %c_odd_i, 0
  %c_neg_i = and i32 %qc, 2
  %c_neg = icmp ne i32 %c_neg_i, 0
  %cmag = select i1 %c_odd, float %cv, float %sv
  %ncmag = fneg float %cmag
  %cres = select i1 %c_neg, float %ncmag, float %cmag
  store float %sres, ptr %out_s, align 4
  store float %cres, ptr %out_c, align 4
  ret void
}

define dso_local float @lml_tanf(float %x) nounwind memory(none) {
entry:
  %d = fpext float %x to double
  %r = call double @lml_tan(double %d)
  %f = fptrunc double %r to float
  ret float %f
}

define dso_local float @lml_asinf(float %x) nounwind memory(none) {
entry:
  %d = fpext float %x to double
  %r = call double @lml_asin(double %d)
  %f = fptrunc double %r to float
  ret float %f
}

define dso_local float @lml_acosf(float %x) nounwind memory(none) {
entry:
  %d = fpext float %x to double
  %r = call double @lml_acos(double %d)
  %f = fptrunc double %r to float
  ret float %f
}

define dso_local float @lml_atanf(float %x) nounwind memory(none) {
entry:
  %d = fpext float %x to double
  %r = call double @lml_atan(double %d)
  %f = fptrunc double %r to float
  ret float %f
}

define dso_local float @lml_atan2f(float %y, float %x) nounwind memory(none) {
entry:
  %yd = fpext float %y to double
  %xd = fpext float %x to double
  %r = call double @lml_atan2(double %yd, double %xd)
  %f = fptrunc double %r to float
  ret float %f
}

define dso_local float @lml_expf(float %x) nounwind memory(none) {
entry:
  %is_nan = fcmp uno float %x, %x
  br i1 %is_nan, label %ret_x, label %chk_ovf
ret_x:
  ret float %x
chk_ovf:
  %ovf = fcmp oge float %x, 0x40562E4300000000 ; 88.722839
  br i1 %ovf, label %ret_inf, label %chk_udf
ret_inf:
  ret float 0x7FF0000000000000
chk_udf:
  %udf = fcmp ole float %x, 0xC059FE36A0000000 ; -103.972084
  br i1 %udf, label %ret_zero, label %compute
ret_zero:
  ret float 0.0
compute:
  %t = fmul float %x, 0x3FF7154760000000 ; 1/ln(2)
  ; Exact round-to-nearest-even via 1.5 * 2^23 = 12582912.0 (|t| <= 150)
  %t_sh = fadd float %t, 12582912.0
  %kf = fsub float %t_sh, 12582912.0
  %k = fptosi float %kf to i32
  %nkf = fneg float %kf
  %r0 = call float @llvm.fmuladd.f32(float %nkf, float 0x3FE62E4000000000, float %x) ; LN2_HI
  %r = call float @llvm.fmuladd.f32(float %nkf, float 0x3EB7F7D1C0000000, float %r0) ; LN2_LO
  ; Degree-6 minimax f32 polynomial for exp(r) on [-ln(2)/2, ln(2)/2] (<= 0.062 ULP poly error)
  %r2 = fmul float %r, %r
  %p1 = call float @llvm.fmuladd.f32(float 0x3F56A266A0000000, float %r, float 0x3F8123A060000000)
  %p2 = call float @llvm.fmuladd.f32(float %p1, float %r, float 0x3FA5558F00000000)
  %p3 = call float @llvm.fmuladd.f32(float %p2, float %r, float 0x3FC5554920000000)
  %p4 = call float @llvm.fmuladd.f32(float %p3, float %r, float 0x3FDFFFFFC0000000)
  %p5 = call float @llvm.fmuladd.f32(float %p4, float %r2, float %r)
  %p = fadd float %p5, 1.0
  %ge_lo = icmp sge i32 %k, -126
  %le_hi = icmp sle i32 %k, 127
  %norm = and i1 %ge_lo, %le_hi
  br i1 %norm, label %scale_norm, label %scale_split
scale_norm:
  %eb = add i32 %k, 127
  %sh = shl i32 %eb, 23
  %sc = bitcast i32 %sh to float
  %res = fmul float %p, %sc
  ret float %res
scale_split:
  %k1 = ashr i32 %k, 1
  %k2 = sub i32 %k, %k1
  %e1 = add i32 %k1, 127
  %e2 = add i32 %k2, 127
  %sh1 = shl i32 %e1, 23
  %sh2 = shl i32 %e2, 23
  %s1 = bitcast i32 %sh1 to float
  %s2 = bitcast i32 %sh2 to float
  %ps1 = fmul float %p, %s1
  %res2 = fmul float %ps1, %s2
  ret float %res2
}

define dso_local float @lml_exp2f(float %x) nounwind memory(none) {
entry:
  %d = fpext float %x to double
  %r = call double @lml_exp2(double %d)
  %f = fptrunc double %r to float
  ret float %f
}

define dso_local float @lml_expm1f(float %x) nounwind memory(none) {
entry:
  %d = fpext float %x to double
  %r = call double @lml_expm1(double %d)
  %f = fptrunc double %r to float
  ret float %f
}

define dso_local float @lml_logf(float %x) nounwind memory(none) {
entry:
  %is_z = fcmp oeq float %x, 0.0
  br i1 %is_z, label %ret_ninf, label %chk_bad
ret_ninf:
  ret float 0xFFF0000000000000
chk_bad:
  %bad = fcmp ult float %x, 0.0 ; NaN or < 0
  br i1 %bad, label %ret_nan, label %chk_inf
ret_nan:
  ret float 0x7FF8000000000000
chk_inf:
  %is_inf = fcmp oeq float %x, 0x7FF0000000000000
  br i1 %is_inf, label %ret_inf, label %compute
ret_inf:
  ret float 0x7FF0000000000000
compute:
  %is_sub = fcmp olt float %x, 0x3810000000000000 ; 2^-126
  %x_scaled = fmul float %x, 16777216.0 ; 2^24
  %xv = select i1 %is_sub, float %x_scaled, float %x
  %ebias = select i1 %is_sub, i32 -151, i32 -127
  %bits = bitcast float %xv to i32
  %exp_u = lshr i32 %bits, 23
  %e0 = add i32 %exp_u, %ebias
  %mant = and i32 %bits, 8388607 ; 0x007FFFFF
  %mb0 = or i32 %mant, 1065353216 ; 0x3F800000 -> [1, 2)
  %ge_sq2 = icmp uge i32 %mb0, 1068827891 ; 0x3FB504F3 = sqrt(2)
  %e1 = add i32 %e0, 1
  %e = select i1 %ge_sq2, i32 %e1, i32 %e0
  %mb1 = sub i32 %mb0, 8388608 ; / 2 -> [sqrt(0.5), 1)
  %mb = select i1 %ge_sq2, i32 %mb1, i32 %mb0
  %m = bitcast i32 %mb to float
  ; Sterbenz-exact f = m - 1.0 in [sqrt(0.5)-1, sqrt(2)-1]; zero fdiv!
  ; Degree-10 minimax polynomial: log(1+f) = f - 0.5*f^2 + f^3 * Q(f) (Estrin 3-stage FMA)
  %f = fsub float %m, 1.0
  %f2 = fmul float %f, %f
  %f4 = fmul float %f2, %f2
  %q0 = call float @llvm.fmuladd.f32(float 0xBFD0002280000000, float %f, float 0x3FD5555540000000)
  %q1 = call float @llvm.fmuladd.f32(float 0xBFC54720E0000000, float %f, float 0x3FC999FF80000000)
  %q2 = call float @llvm.fmuladd.f32(float 0xBFC0D877C0000000, float %f, float 0x3FC22DA9C0000000)
  %q3 = call float @llvm.fmuladd.f32(float 0xBFB38AE420000000, float %f, float 0x3FC055BB20000000)
  %r0 = call float @llvm.fmuladd.f32(float %q1, float %f2, float %q0)
  %r1 = call float @llvm.fmuladd.f32(float %q3, float %f2, float %q2)
  %q = call float @llvm.fmuladd.f32(float %r1, float %f4, float %r0)
  %fq = call float @llvm.fmuladd.f32(float %f, float %q, float -0.5)
  %p_tail = fmul float %f2, %fq
  %ef = sitofp i32 %e to float
  %lo_t = call float @llvm.fmuladd.f32(float %ef, float 0x3EB7F7D1C0000000, float %p_tail) ; e * LN2_LO + p_tail
  %lm = fadd float %f, %lo_t
  %res = call float @llvm.fmuladd.f32(float %ef, float 0x3FE62E4000000000, float %lm) ; e * LN2_HI + lm
  ret float %res
}

define dso_local float @lml_log2f(float %x) nounwind memory(none) {
entry:
  %d = fpext float %x to double
  %r = call double @lml_log2(double %d)
  %f = fptrunc double %r to float
  ret float %f
}

define dso_local float @lml_log1pf(float %x) nounwind memory(none) {
entry:
  %d = fpext float %x to double
  %r = call double @lml_log1p(double %d)
  %f = fptrunc double %r to float
  ret float %f
}

define dso_local float @lml_powf(float %x, float %y) nounwind memory(none) {
entry:
  %xd = fpext float %x to double
  %yd = fpext float %y to double
  %r = call double @lml_pow(double %xd, double %yd)
  %f = fptrunc double %r to float
  ret float %f
}

define dso_local float @lml_cbrtf(float %x) nounwind memory(none) {
entry:
  %d = fpext float %x to double
  %r = call double @lml_cbrt(double %d)
  %f = fptrunc double %r to float
  ret float %f
}

define dso_local float @lml_hypotf(float %x, float %y) nounwind memory(none) {
entry:
  %xd = fpext float %x to double
  %yd = fpext float %y to double
  %r = call double @lml_hypot(double %xd, double %yd)
  %f = fptrunc double %r to float
  ret float %f
}

define dso_local float @lml_sinhf(float %x) nounwind memory(none) {
entry:
  %d = fpext float %x to double
  %r = call double @lml_sinh(double %d)
  %f = fptrunc double %r to float
  ret float %f
}

define dso_local float @lml_coshf(float %x) nounwind memory(none) {
entry:
  %d = fpext float %x to double
  %r = call double @lml_cosh(double %d)
  %f = fptrunc double %r to float
  ret float %f
}

define dso_local float @lml_tanhf(float %x) nounwind memory(none) {
entry:
  %d = fpext float %x to double
  %r = call double @lml_tanh(double %d)
  %f = fptrunc double %r to float
  ret float %f
}

define dso_local float @lml_fmodf(float %x, float %y) nounwind memory(none) {
entry:
  %xd = fpext float %x to double
  %yd = fpext float %y to double
  %r = call double @lml_fmod(double %xd, double %yd)
  %f = fptrunc double %r to float
  ret float %f
}

define dso_local float @lml_ldexpf(float %x, i32 %e) nounwind memory(none) {
entry:
  %d = fpext float %x to double
  %r = call double @lml_ldexp(double %d, i32 %e)
  %f = fptrunc double %r to float
  ret float %f
}

define dso_local float @lml_frexpf(float %x, ptr captures(none) %out_exp) nounwind memory(argmem: write) {
entry:
  %ax = call float @llvm.fabs.f32(float %x)
  %is_z = fcmp oeq float %ax, 0.0
  %is_inf = fcmp uge float %ax, 0x7FF0000000000000
  %pass = or i1 %is_z, %is_inf
  br i1 %pass, label %ret_z, label %compute
ret_z:
  store i32 0, ptr %out_exp, align 4
  ret float %x
compute:
  %b0 = bitcast float %x to i32
  %e0 = lshr i32 %b0, 23
  %e0m = and i32 %e0, 255
  %sub = icmp eq i32 %e0m, 0
  ; Multiply subnormal by 2^25 (0x4c000000 in f32 = 33554432.0)
  %xs = fmul float %x, 33554432.0
  %bs = bitcast float %xs to i32
  %b = select i1 %sub, i32 %bs, i32 %b0
  %bias = select i1 %sub, i32 151, i32 126
  %er = lshr i32 %b, 23
  %em = and i32 %er, 255
  %exp_val = sub i32 %em, %bias
  store i32 %exp_val, ptr %out_exp, align 4
  ; Replace exponent bits with 126 (0x3F000000 -> [0.5, 1.0))
  %cleared = and i32 %b, -2139095041 ; ~0x7F800000
  %mb = or i32 %cleared, 1056964608 ; 0x3F000000
  %res = bitcast i32 %mb to float
  ret float %res
}

define dso_local float @lml_erff(float %x) nounwind memory(none) {
entry:
  %d = fpext float %x to double
  %r = call double @lml_erf(double %d)
  %f = fptrunc double %r to float
  ret float %f
}

; Exact pbrt-v4 ErfInv(float x) (src/pbrt/util/math.h)
define dso_local float @lml_erfinvf(float %x_in) nounwind memory(none) {
entry:
  %lo = fcmp olt float %x_in, 0xBFEFFFEB00000000
  %hi = fcmp ogt float %x_in, 0x3FEFFFEB00000000
  %x0 = select i1 %lo, float 0xBFEFFFEB00000000, float %x_in
  %x = select i1 %hi, float 0x3FEFFFEB00000000, float %x0
  %x2 = fmul float %x, %x
  %omx2 = fsub float 1.0, %x2
  %lw = call float @lml_logf(float %omx2)
  %w = fneg float %lw
  %lt5 = fcmp olt float %w, 5.0
  br i1 %lt5, label %branch1, label %branch2
branch1:
  %w1 = fsub float %w, 2.5
  %a1 = call float @llvm.fmuladd.f32(float 0x3E5E2CB100000000, float %w1, float 0x3E970966C0000000)
  %a2 = call float @llvm.fmuladd.f32(float %a1, float %w1, float 0xBECD8E6AE0000000)
  %a3 = call float @llvm.fmuladd.f32(float %a2, float %w1, float 0xBED26B5820000000)
  %a4 = call float @llvm.fmuladd.f32(float %a3, float %w1, float 0x3F2CA65B60000000)
  %a5 = call float @llvm.fmuladd.f32(float %a4, float %w1, float 0xBF548A8100000000)
  %a6 = call float @llvm.fmuladd.f32(float %a5, float %w1, float 0xBF711C9DE0000000)
  %a7 = call float @llvm.fmuladd.f32(float %a6, float %w1, float 0x3FCF91EC60000000)
  %p1 = call float @llvm.fmuladd.f32(float %a7, float %w1, float 0x3FF805C5E0000000)
  %r1 = fmul float %p1, %x
  ret float %r1
branch2:
  %sw = call float @llvm.sqrt.f32(float %w)
  %w2 = fsub float %sw, 3.0
  %b1 = call float @llvm.fmuladd.f32(float 0xBF2A3E1360000000, float %w2, float 0x3F1A76AD60000000)
  %b2 = call float @llvm.fmuladd.f32(float %b1, float %w2, float 0x3F561B8E40000000)
  %b3 = call float @llvm.fmuladd.f32(float %b2, float %w2, float 0xBF6E17BCE0000000)
  %b4 = call float @llvm.fmuladd.f32(float %b3, float %w2, float 0x3F77824F60000000)
  %b5 = call float @llvm.fmuladd.f32(float %b4, float %w2, float 0xBF7F38BAE0000000)
  %b6 = call float @llvm.fmuladd.f32(float %b5, float %w2, float 0x3F8354AFC0000000)
  %b7 = call float @llvm.fmuladd.f32(float %b6, float %w2, float 0x3FF006DB60000000)
  %p2 = call float @llvm.fmuladd.f32(float %b7, float %w2, float 0x4006A9EFC0000000)
  %r2 = fmul float %p2, %x
  ret float %r2
}

; Branchless, NaN/Inf-safe FastExp(float x) matching pbrt-v4 (zero fptosi UB)
define dso_local float @lml_fast_expf(float %x) nounwind memory(none) alwaysinline {
entry:
  %xp = fmul float %x, 0x3FF7154760000000
  %is_nan = fcmp uno float %x, %x
  %is_udf = fcmp olt float %xp, -126.0
  %is_ovf = fcmp oge float %xp, 128.0
  ; Ordered clamp guarantees %xpc in [-126.0, 127.99999] (floor in [-126, 127]) even for NaN or +-Inf
  %ge_lo = fcmp oge float %xp, -126.0
  %xpc0 = select i1 %ge_lo, float %xp, float -126.0
  %le_hi = fcmp ole float %xpc0, 0x405FFFFFE0000000
  %xpc = select i1 %le_hi, float %xpc0, float 0x405FFFFFE0000000
  %k0 = fptosi float %xpc to i32
  %kf0 = sitofp i32 %k0 to float
  %kgt = fcmp ogt float %kf0, %xpc
  %km1 = sub i32 %k0, 1
  %k = select i1 %kgt, i32 %km1, i32 %k0
  %xf = sitofp i32 %k to float
  %z = fsub float %xpc, %xf
  %r = fmul float %z, 0x3FE62E4300000000
  %p1 = call float @llvm.fmuladd.f32(float 0x3F81111120000000, float %r, float 0x3FA5555560000000)
  %p2 = call float @llvm.fmuladd.f32(float %p1, float %r, float 0x3FC5555560000000)
  %p3 = call float @llvm.fmuladd.f32(float %p2, float %r, float 0.5)
  %p4 = call float @llvm.fmuladd.f32(float %p3, float %r, float 1.0)
  %ep = call float @llvm.fmuladd.f32(float %p4, float %r, float 1.0)
  %eb = add i32 %k, 127
  %sh = shl i32 %eb, 23
  %sf = bitcast i32 %sh to float
  %res0 = fmul float %ep, %sf
  %res1 = select i1 %is_udf, float 0.0, float %res0
  %res2 = select i1 %is_ovf, float 0x7FF0000000000000, float %res1
  %res = select i1 %is_nan, float %x, float %res2
  ret float %res
}

; SIMD 4-wide NaN/Inf-safe FastExp4 for SampledSpectrum (<4 x float>)
define dso_local <4 x float> @lml_fast_exp4f(<4 x float> %x) nounwind memory(none) alwaysinline {
entry:
  %xp = fmul <4 x float> %x, <float 0x3FF7154760000000, float 0x3FF7154760000000, float 0x3FF7154760000000, float 0x3FF7154760000000>
  %is_nan = fcmp uno <4 x float> %x, %x
  %is_udf = fcmp olt <4 x float> %xp, <float -126.0, float -126.0, float -126.0, float -126.0>
  %is_ovf = fcmp oge <4 x float> %xp, <float 128.0, float 128.0, float 128.0, float 128.0>
  ; Ordered clamp guarantees %xpc in [-126.0, 127.99999] (floor in [-126, 127]) even for NaN or +-Inf
  %ge_lo = fcmp oge <4 x float> %xp, <float -126.0, float -126.0, float -126.0, float -126.0>
  %xpc0 = select <4 x i1> %ge_lo, <4 x float> %xp, <4 x float> <float -126.0, float -126.0, float -126.0, float -126.0>
  %le_hi = fcmp ole <4 x float> %xpc0, <float 0x405FFFFFE0000000, float 0x405FFFFFE0000000, float 0x405FFFFFE0000000, float 0x405FFFFFE0000000>
  %xpc = select <4 x i1> %le_hi, <4 x float> %xpc0, <4 x float> <float 0x405FFFFFE0000000, float 0x405FFFFFE0000000, float 0x405FFFFFE0000000, float 0x405FFFFFE0000000>
  %k0 = fptosi <4 x float> %xpc to <4 x i32>
  %kf0 = sitofp <4 x i32> %k0 to <4 x float>
  %kgt = fcmp ogt <4 x float> %kf0, %xpc
  %k_m1 = sub <4 x i32> %k0, <i32 1, i32 1, i32 1, i32 1>
  %k = select <4 x i1> %kgt, <4 x i32> %k_m1, <4 x i32> %k0
  %xf = sitofp <4 x i32> %k to <4 x float>
  %z = fsub <4 x float> %xpc, %xf
  %r = fmul <4 x float> %z, <float 0x3FE62E4300000000, float 0x3FE62E4300000000, float 0x3FE62E4300000000, float 0x3FE62E4300000000>
  %p1 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0x3F81111120000000, float 0x3F81111120000000, float 0x3F81111120000000, float 0x3F81111120000000>, <4 x float> %r, <4 x float> <float 0x3FA5555560000000, float 0x3FA5555560000000, float 0x3FA5555560000000, float 0x3FA5555560000000>)
  %p2 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %p1, <4 x float> %r, <4 x float> <float 0x3FC5555560000000, float 0x3FC5555560000000, float 0x3FC5555560000000, float 0x3FC5555560000000>)
  %p3 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %p2, <4 x float> %r, <4 x float> <float 0.5, float 0.5, float 0.5, float 0.5>)
  %p4 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %p3, <4 x float> %r, <4 x float> <float 1.0, float 1.0, float 1.0, float 1.0>)
  %ep = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %p4, <4 x float> %r, <4 x float> <float 1.0, float 1.0, float 1.0, float 1.0>)
  %eb = add <4 x i32> %k, <i32 127, i32 127, i32 127, i32 127>
  %sh = shl <4 x i32> %eb, <i32 23, i32 23, i32 23, i32 23>
  %sf = bitcast <4 x i32> %sh to <4 x float>
  %res0 = fmul <4 x float> %ep, %sf
  %res1 = select <4 x i1> %is_udf, <4 x float> zeroinitializer, <4 x float> %res0
  %res2 = select <4 x i1> %is_ovf, <4 x float> <float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000>, <4 x float> %res1
  %res = select <4 x i1> %is_nan, <4 x float> %x, <4 x float> %res2
  ret <4 x float> %res
}
