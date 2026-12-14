; lml/math (libm_f32.ll) -- Zero-CRT IEEE-754 single-precision & <4 x float> SIMD math library.
; Native f32 Estrin minimax kernels (sinf/cosf/sincosf/tanf/asinf/acosf/atanf/atan2f/expf/exp2f/
; logf/log2f/powf/cbrtf/erff/erfinvf/fast_expf) + <4 x float> SIMD (exp4f/log4f/fast_log4f/
; pow4f/sincos4f/fast_exp4f). Zero CRT/libm/compiler-rt libcalls on all 6 targets.

declare double @lml_sin(double)
declare double @lml_cos(double)
declare void @lml_sincos(double, ptr captures(none), ptr captures(none)) nounwind memory(argmem: write)
declare double @lml_tan(double)
declare double @lml_expm1(double)
declare double @lml_log1p(double)
declare double @lml_hypot(double, double)
declare double @lml_sinh(double)
declare double @lml_cosh(double)
declare double @lml_tanh(double)
declare double @lml_fmod(double, double)
declare double @lml_ldexp(double, i32)

declare float @llvm.sqrt.f32(float)
declare float @llvm.fabs.f32(float)
declare float @llvm.fmuladd.f32(float, float, float)
declare double @llvm.fmuladd.f64(double, double, double)
declare float @llvm.copysign.f32(float, float)
declare <4 x float> @llvm.fabs.v4f32(<4 x float>)
declare <4 x float> @llvm.fmuladd.v4f32(<4 x float>, <4 x float>, <4 x float>)
declare <4 x double> @llvm.fmuladd.v4f64(<4 x double>, <4 x double>, <4 x double>)

@g_cbrt2_rem = private unnamed_addr constant [3 x double] [
  double 1.0, double 0x3FF428A2F98D728B, double 0x3FF965FEA53D6E3D
], align 8

; Unified 64-byte (single cache line) branchless sin/cos Estrin coefficient table:
; row 0 = sin (s1, s2, s3, s4), row 1 = cos (c1, c2, c3, c4)
@g_sc_poly = private unnamed_addr constant [2 x [4 x double]] [
  [4 x double] [double 0xBFC555555545E87D, double 0x3F811110DF01232D, double 0xBF2A013A88A3719B, double 0x3EC6DBE4AD157424],
  [4 x double] [double 0xBFDFFFFFFFAB5064, double 0x3FA55554CBE2857F, double 0xBF56C0E0A0F594EE, double 0x3EF9A6F97C2B2693]
], align 32

; 16-entry lookup tables for fast f64-precision f32 powf (<= 0.52 ULP)
@g_pow_rcp16 = private unnamed_addr constant [16 x double] [
  double 0x3FF0000000000000, double 0x3FEE1E1E1E1E1E1E, double 0x3FEC71C71C71C71C, double 0x3FEAF286BCA1AF28,
  double 0x3FE999999999999A, double 0x3FE8618618618618, double 0x3FE745D1745D1746, double 0x3FE642C8590B2164,
  double 0x3FE5555555555555, double 0x3FE47AE147AE147B, double 0x3FE3B13B13B13B14, double 0x3FE2F684BDA12F68,
  double 0x3FE2492492492492, double 0x3FE1A7B9611A7B96, double 0x3FE1111111111111, double 0x3FE0842108421084
], align 8

@g_pow_log2_16 = private unnamed_addr constant [16 x double] [
  double 0x0000000000000000, double 0x3FB663F6FAC91318, double 0x3FC5C01A39FBD68B, double 0x3FCFBC16B902680D,
  double 0x3FD49A784BCD1B8A, double 0x3FD91BBA891F170A, double 0x3FDD6753E032EA0E, double 0x3FE0C10500D63AA7,
  double 0x3FE2B803473F7AD2, double 0x3FE49A784BCD1B8B, double 0x3FE66A008E4788CB, double 0x3FE82809D5BE7074,
  double 0x3FE9D5D9FD5010B4, double 0x3FEB74948F5532DA, double 0x3FED053F6D260897, double 0x3FEE88C6B3626A73
], align 8

@g_pow_exp2_16 = private unnamed_addr constant [16 x double] [
  double 0x3FF0000000000000, double 0x3FF0B5586CF9890F, double 0x3FF172B83C7D517B, double 0x3FF2387A6E756238,
  double 0x3FF306FE0A31B715, double 0x3FF3DEA64C123422, double 0x3FF4BFDAD5362A27, double 0x3FF5AB07DD485429,
  double 0x3FF6A09E667F3BCD, double 0x3FF7A11473EB0187, double 0x3FF8ACE5422AA0DB, double 0x3FF9C49182A3F090,
  double 0x3FFAE89F995AD3AD, double 0x3FFC199BDD85529C, double 0x3FFD5818DCFBA487, double 0x3FFEA4AFA2A490DA
], align 8

; ============================================================================
; Rounding: floorf, ceilf (Zero-CRT, no @llvm.floor/@llvm.ceil)
; ============================================================================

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

; ============================================================================
; Trig: sinf, cosf, sincosf, tanf (inline round + zero-branch Estrin + cvtps2pd)
; ============================================================================

; Branchless unified Estrin sin/cos kernel on [-pi/4, pi/4]:
; - Uses 1.5*2^23 float round + single fpext <2 x float> -> <2 x double> (cvtps2pd, zero SSE2 false dep!)
; - Evaluates ONE double-precision Estrin polynomial via 64-byte L1 table @g_sc_poly (zero quadrant branches!)
define dso_local float @lml_sinf(float %x) nounwind memory(none) {
entry:
  ; Single fast guard: |x| in [2^-12, 8192) -> 0x39800000 <= ax_bits < 0x46000000
  %xb = bitcast float %x to i32
  %axb = and i32 %xb, 2147483647
  %u = sub i32 %axb, 964689920 ; - 0x39800000
  %special = icmp uge i32 %u, 209715200 ; >= 0x46000000 - 0x39800000
  br i1 %special, label %on_special, label %fast
on_special:
  %tiny = icmp ult i32 %axb, 964689920
  br i1 %tiny, label %ret_x, label %fallback
ret_x:
  ret float %x
fallback:
  %d = fpext float %x to double
  %r = call double @lml_sin(double %d)
  %f = fptrunc double %r to float
  ret float %f
fast:
  %k0 = fmul float %x, 0x3FE45F3060000000 ; 2/pi
  %t_sh = fadd float %k0, 12582912.0 ; 1.5 * 2^23
  %kf = fsub float %t_sh, 12582912.0
  %k32 = bitcast float %t_sh to i32
  %v0 = insertelement <2 x float> poison, float %x, i32 0
  %v1 = insertelement <2 x float> %v0, float %kf, i32 1
  %d2 = fpext <2 x float> %v1 to <2 x double>
  %xd = extractelement <2 x double> %d2, i32 0
  %kd = extractelement <2 x double> %d2, i32 1
  %nkd = fneg double %kd
  %rd0 = call double @llvm.fmuladd.f64(double %nkd, double 0x3FF921FB54400000, double %xd)
  %rd = call double @llvm.fmuladd.f64(double %nkd, double 0x3DD0B4611A626331, double %rd0)
  %r2 = fmul double %rd, %rd
  %r4 = fmul double %r2, %r2
  %b0_32 = and i32 %k32, 1
  %idx = zext i32 %b0_32 to i64
  %p0 = getelementptr inbounds [2 x [4 x double]], ptr @g_sc_poly, i64 0, i64 %idx, i64 0
  %p1 = getelementptr inbounds [2 x [4 x double]], ptr @g_sc_poly, i64 0, i64 %idx, i64 1
  %p2 = getelementptr inbounds [2 x [4 x double]], ptr @g_sc_poly, i64 0, i64 %idx, i64 2
  %p3 = getelementptr inbounds [2 x [4 x double]], ptr @g_sc_poly, i64 0, i64 %idx, i64 3
  %c0 = load double, ptr %p0, align 8
  %c1 = load double, ptr %p1, align 8
  %c2 = load double, ptr %p2, align 8
  %c3 = load double, ptr %p3, align 8
  %rdb = bitcast double %rd to i64
  %mask64 = sub i64 0, %idx
  %bdiff = xor i64 %rdb, 4607182418800017408 ; 1.0
  %bsel = and i64 %bdiff, %mask64
  %base_b = xor i64 %rdb, %bsel
  %base = bitcast i64 %base_b to double
  %pp0 = call double @llvm.fmuladd.f64(double %c1, double %r2, double %c0)
  %pp1 = call double @llvm.fmuladd.f64(double %c3, double %r2, double %c2)
  %pp = call double @llvm.fmuladd.f64(double %pp1, double %r4, double %pp0)
  %br2 = fmul double %base, %r2
  %val = call double @llvm.fmuladd.f64(double %br2, double %pp, double %base)
  %vf = fptrunc double %val to float
  %vb = bitcast float %vf to i32
  %s_sh = shl i32 %k32, 30
  %sgn = and i32 %s_sh, -2147483648
  %out_b = xor i32 %vb, %sgn
  %res = bitcast i32 %out_b to float
  ret float %res
}

define dso_local float @lml_cosf(float %x) nounwind memory(none) {
entry:
  %xb = bitcast float %x to i32
  %axb = and i32 %xb, 2147483647
  %u = sub i32 %axb, 964689920 ; - 0x39800000
  %special = icmp uge i32 %u, 209715200
  br i1 %special, label %on_special, label %fast
on_special:
  %tiny = icmp ult i32 %axb, 964689920
  br i1 %tiny, label %ret_one, label %fallback
ret_one:
  ret float 1.0
fallback:
  %d = fpext float %x to double
  %r = call double @lml_cos(double %d)
  %f = fptrunc double %r to float
  ret float %f
fast:
  %k0 = fmul float %x, 0x3FE45F3060000000
  %t_sh = fadd float %k0, 12582912.0
  %kf = fsub float %t_sh, 12582912.0
  %k0_32 = bitcast float %t_sh to i32
  %v0 = insertelement <2 x float> poison, float %x, i32 0
  %v1 = insertelement <2 x float> %v0, float %kf, i32 1
  %d2 = fpext <2 x float> %v1 to <2 x double>
  %xd = extractelement <2 x double> %d2, i32 0
  %kd = extractelement <2 x double> %d2, i32 1
  %nkd = fneg double %kd
  %rd0 = call double @llvm.fmuladd.f64(double %nkd, double 0x3FF921FB54400000, double %xd)
  %rd = call double @llvm.fmuladd.f64(double %nkd, double 0x3DD0B4611A626331, double %rd0)
  %r2 = fmul double %rd, %rd
  %r4 = fmul double %r2, %r2
  %k32 = add i32 %k0_32, 1
  %b0_32 = and i32 %k32, 1
  %idx = zext i32 %b0_32 to i64
  %p0 = getelementptr inbounds [2 x [4 x double]], ptr @g_sc_poly, i64 0, i64 %idx, i64 0
  %p1 = getelementptr inbounds [2 x [4 x double]], ptr @g_sc_poly, i64 0, i64 %idx, i64 1
  %p2 = getelementptr inbounds [2 x [4 x double]], ptr @g_sc_poly, i64 0, i64 %idx, i64 2
  %p3 = getelementptr inbounds [2 x [4 x double]], ptr @g_sc_poly, i64 0, i64 %idx, i64 3
  %c0 = load double, ptr %p0, align 8
  %c1 = load double, ptr %p1, align 8
  %c2 = load double, ptr %p2, align 8
  %c3 = load double, ptr %p3, align 8
  %rdb = bitcast double %rd to i64
  %mask64 = sub i64 0, %idx
  %bdiff = xor i64 %rdb, 4607182418800017408 ; 1.0
  %bsel = and i64 %bdiff, %mask64
  %base_b = xor i64 %rdb, %bsel
  %base = bitcast i64 %base_b to double
  %pp0 = call double @llvm.fmuladd.f64(double %c1, double %r2, double %c0)
  %pp1 = call double @llvm.fmuladd.f64(double %c3, double %r2, double %c2)
  %pp = call double @llvm.fmuladd.f64(double %pp1, double %r4, double %pp0)
  %br2 = fmul double %base, %r2
  %val = call double @llvm.fmuladd.f64(double %br2, double %pp, double %base)
  %vf = fptrunc double %val to float
  %vb = bitcast float %vf to i32
  %s_sh = shl i32 %k32, 30
  %sgn = and i32 %s_sh, -2147483648
  %out_b = xor i32 %vb, %sgn
  %res = bitcast i32 %out_b to float
  ret float %res
}

define dso_local void @lml_sincosf(float %x, ptr captures(none) %out_s, ptr captures(none) %out_c) nounwind memory(argmem: write) {
entry:
  %sd = alloca double, align 8
  %cd = alloca double, align 8
  %xb = bitcast float %x to i32
  %axb = and i32 %xb, 2147483647
  %u = sub i32 %axb, 964689920
  %special = icmp uge i32 %u, 209715200
  br i1 %special, label %on_special, label %fast
on_special:
  %tiny = icmp ult i32 %axb, 964689920
  br i1 %tiny, label %ret_tiny, label %fallback
ret_tiny:
  store float %x, ptr %out_s, align 4
  store float 1.0, ptr %out_c, align 4
  ret void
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
  %k0 = fmul float %x, 0x3FE45F3060000000
  %t_sh = fadd float %k0, 12582912.0
  %kf = fsub float %t_sh, 12582912.0
  %k32 = bitcast float %t_sh to i32
  %v0 = insertelement <2 x float> poison, float %x, i32 0
  %v1 = insertelement <2 x float> %v0, float %kf, i32 1
  %d2 = fpext <2 x float> %v1 to <2 x double>
  %xd = extractelement <2 x double> %d2, i32 0
  %kd = extractelement <2 x double> %d2, i32 1
  %nkd = fneg double %kd
  %rd0 = call double @llvm.fmuladd.f64(double %nkd, double 0x3FF921FB54400000, double %xd)
  %rd = call double @llvm.fmuladd.f64(double %nkd, double 0x3DD0B4611A626331, double %rd0)
  %r2 = fmul double %rd, %rd
  %r4 = fmul double %r2, %r2
  %sp0 = call double @llvm.fmuladd.f64(double 0x3F811110DF01232D, double %r2, double 0xBFC555555545E87D)
  %sp1 = call double @llvm.fmuladd.f64(double 0x3EC6DBE4AD157424, double %r2, double 0xBF2A013A88A3719B)
  %sp = call double @llvm.fmuladd.f64(double %sp1, double %r4, double %sp0)
  %r3 = fmul double %rd, %r2
  %svd = call double @llvm.fmuladd.f64(double %r3, double %sp, double %rd)
  %sf = fptrunc double %svd to float
  %cp0 = call double @llvm.fmuladd.f64(double 0x3FA55554CBE2857F, double %r2, double 0xBFDFFFFFFFAB5064)
  %cp1 = call double @llvm.fmuladd.f64(double 0x3EF9A6F97C2B2693, double %r2, double 0xBF56C0E0A0F594EE)
  %cp = call double @llvm.fmuladd.f64(double %cp1, double %r4, double %cp0)
  %cvd = call double @llvm.fmuladd.f64(double %r2, double %cp, double 1.0)
  %cf = fptrunc double %cvd to float
  %sb = bitcast float %sf to i32
  %cb = bitcast float %cf to i32
  %s_odd_i = and i32 %k32, 1
  %s_odd = icmp ne i32 %s_odd_i, 0
  %sm_b = select i1 %s_odd, i32 %cb, i32 %sb
  %cm_b = select i1 %s_odd, i32 %sb, i32 %cb
  %s_sh = shl i32 %k32, 30
  %s_sgn = and i32 %s_sh, -2147483648
  %kp1 = add i32 %k32, 1
  %c_sh = shl i32 %kp1, 30
  %c_sgn = and i32 %c_sh, -2147483648
  %sr_b = xor i32 %sm_b, %s_sgn
  %cr_b = xor i32 %cm_b, %c_sgn
  store i32 %sr_b, ptr %out_s, align 4
  store i32 %cr_b, ptr %out_c, align 4
  ret void
}

define dso_local float @lml_tanf(float %x) nounwind memory(none) {
entry:
  %xb = bitcast float %x to i32
  %axb = and i32 %xb, 2147483647
  %u = sub i32 %axb, 964689920
  %special = icmp uge i32 %u, 209715200
  br i1 %special, label %on_special, label %fast
on_special:
  %tiny = icmp ult i32 %axb, 964689920
  br i1 %tiny, label %ret_x, label %fallback
ret_x:
  ret float %x
fallback:
  %d = fpext float %x to double
  %r = call double @lml_tan(double %d)
  %f = fptrunc double %r to float
  ret float %f
fast:
  %k0 = fmul float %x, 0x3FE45F3060000000
  %t_sh = fadd float %k0, 12582912.0
  %kf = fsub float %t_sh, 12582912.0
  %k32 = bitcast float %t_sh to i32
  %v0 = insertelement <2 x float> poison, float %x, i32 0
  %v1 = insertelement <2 x float> %v0, float %kf, i32 1
  %d2 = fpext <2 x float> %v1 to <2 x double>
  %xd = extractelement <2 x double> %d2, i32 0
  %kd = extractelement <2 x double> %d2, i32 1
  %nkd = fneg double %kd
  %rd0 = call double @llvm.fmuladd.f64(double %nkd, double 0x3FF921FB54400000, double %xd)
  %rd = call double @llvm.fmuladd.f64(double %nkd, double 0x3DD0B4611A626331, double %rd0)
  %r2 = fmul double %rd, %rd
  %r4 = fmul double %r2, %r2
  ; Scalar double Pade [7/6] rational approximation for tan(rd) (rel err < 2e-13, 0 ULP!)
  %pp0 = call double @llvm.fmuladd.f64(double 0xBFC0690690690690, double %r2, double 1.0)
  %pp1 = call double @llvm.fmuladd.f64(double 0xBEDF09B28BA4D955, double %r2, double 0x3F66EA28D118B474)
  %pp = call double @llvm.fmuladd.f64(double %pp1, double %r4, double %pp0)
  %num0 = fmul double %rd, %pp
  %qq0 = call double @llvm.fmuladd.f64(double 0xBFDD89D89D89D89E, double %r2, double 1.0)
  %qq1 = call double @llvm.fmuladd.f64(double 0xBF2B287C3A303E2B, double %r2, double 0x3F97DE952F2466A4)
  %den0 = call double @llvm.fmuladd.f64(double %qq1, double %r4, double %qq0)
  ; Branchless i64 bitmask swap (odd quadrant: -den0 / num0; even: num0 / den0)
  %nb0 = bitcast double %num0 to i64
  %db0 = bitcast double %den0 to i64
  %ndb0 = xor i64 %db0, -9223372036854775808
  %odd32 = and i32 %k32, 1
  %odd_i = zext i32 %odd32 to i64
  %odd_m = sub i64 0, %odd_i ; -1 if odd else 0
  %nd_x = xor i64 %nb0, %ndb0
  %nd_a = and i64 %nd_x, %odd_m
  %num_b = xor i64 %nb0, %nd_a
  %dn_x = xor i64 %db0, %nb0
  %dn_a = and i64 %dn_x, %odd_m
  %den_b = xor i64 %db0, %dn_a
  %num = bitcast i64 %num_b to double
  %den = bitcast i64 %den_b to double
  %res_d = fdiv double %num, %den
  %res = fptrunc double %res_d to float
  ret float %res
}

; ============================================================================
; Inverse trig: asinf, acosf, atanf, atan2f (pure ashr bitmask -- 100% branchless on SSE2!)
; ============================================================================

define dso_local float @lml_asinf(float %x) nounwind memory(none) {
entry:
  %xb = bitcast float %x to i32
  %axb = and i32 %xb, 2147483647
  %bad = icmp ugt i32 %axb, 1065353216 ; > 1.0 or NaN
  br i1 %bad, label %ret_nan, label %fast
ret_nan:
  ret float 0x7FF8000000000000
fast:
  %ax = bitcast i32 %axb to float
  ; Pure arithmetic mask: -1 if |x| > 0.5 else 0 (never lowered to branches on SSE2)
  %gt_diff = sub i32 1056964608, %axb
  %gt_m = ashr i32 %gt_diff, 31
  %z_lo = fmul float %ax, %ax
  %omx = fsub float 1.0, %ax
  %z_hi = fmul float %omx, 0.5
  %z_lo_b = bitcast float %z_lo to i32
  %z_hi_b = bitcast float %z_hi to i32
  %zx = xor i32 %z_lo_b, %z_hi_b
  %za = and i32 %zx, %gt_m
  %z_b = xor i32 %z_lo_b, %za
  %z = bitcast i32 %z_b to float
  %s = call float @llvm.sqrt.f32(float %z_hi)
  %z2 = fmul float %z, %z
  %z4 = fmul float %z2, %z2
  %p01 = call float @llvm.fmuladd.f32(float 0x3FB3334480000000, float %z, float 0x3FC5555540000000)
  %p23 = call float @llvm.fmuladd.f32(float 0x3F9FE10BA0000000, float %z, float 0x3FA6D55E60000000)
  %p45 = call float @llvm.fmuladd.f32(float 0x3FA15E1A40000000, float %z, float 0x3F9169F760000000)
  %p03 = call float @llvm.fmuladd.f32(float %p23, float %z2, float %p01)
  %R = call float @llvm.fmuladd.f32(float %p45, float %z4, float %p03)
  %ns2 = fmul float %s, -2.0
  %ns2_b = bitcast float %ns2 to i32
  %wx = xor i32 %axb, %ns2_b
  %wa = and i32 %wx, %gt_m
  %w_b = xor i32 %axb, %wa
  %w = bitcast i32 %w_b to float
  %hi_b = and i32 %gt_m, 1070141403 ; PI_2_HI or 0
  %lo_b = and i32 %gt_m, -1287930578 ; PI_2_LO or 0
  %hi = bitcast i32 %hi_b to float
  %lo = bitcast i32 %lo_b to float
  %wz = fmul float %w, %z
  %tail = call float @llvm.fmuladd.f32(float %wz, float %R, float %lo)
  %hw = fadd float %hi, %w
  %hw_df = fsub float %hi, %hw
  %hw_lo = fadd float %hw_df, %w
  %rem = fadd float %hw_lo, %tail
  %mag = fadd float %hw, %rem
  %mag_b = bitcast float %mag to i32
  %sgn = and i32 %xb, -2147483648
  %out_b = or i32 %mag_b, %sgn
  %res = bitcast i32 %out_b to float
  ret float %res
}

define dso_local float @lml_acosf(float %x) nounwind memory(none) {
entry:
  %xb = bitcast float %x to i32
  %axb = and i32 %xb, 2147483647
  %bad = icmp ugt i32 %axb, 1065353216 ; > 1.0 or NaN
  br i1 %bad, label %ret_nan, label %fast
ret_nan:
  ret float 0x7FF8000000000000
fast:
  %ax = bitcast i32 %axb to float
  %gt_diff = sub i32 1056964608, %axb
  %gt_m = ashr i32 %gt_diff, 31 ; -1 if |x| > 0.5 else 0
  %z_lo = fmul float %ax, %ax
  %omx = fsub float 1.0, %ax
  %z_hi = fmul float %omx, 0.5
  %z_lo_b = bitcast float %z_lo to i32
  %z_hi_b = bitcast float %z_hi to i32
  %zx = xor i32 %z_lo_b, %z_hi_b
  %za = and i32 %zx, %gt_m
  %z_b = xor i32 %z_lo_b, %za
  %z = bitcast i32 %z_b to float
  %s = call float @llvm.sqrt.f32(float %z_hi)
  %z2 = fmul float %z, %z
  %z4 = fmul float %z2, %z2
  %p01 = call float @llvm.fmuladd.f32(float 0x3FB3334480000000, float %z, float 0x3FC5555540000000)
  %p23 = call float @llvm.fmuladd.f32(float 0x3F9FE10BA0000000, float %z, float 0x3FA6D55E60000000)
  %p45 = call float @llvm.fmuladd.f32(float 0x3FA15E1A40000000, float %z, float 0x3F9169F760000000)
  %p03 = call float @llvm.fmuladd.f32(float %p23, float %z2, float %p01)
  %R = call float @llvm.fmuladd.f32(float %p45, float %z4, float %p03)
  %sgn = and i32 %xb, -2147483648
  %neg_m = ashr i32 %xb, 31
  %s2 = fmul float %s, 2.0
  %s2_b = bitcast float %s2 to i32
  %w_hi_b = xor i32 %s2_b, %sgn
  %nx_b = xor i32 %xb, -2147483648
  %wx = xor i32 %nx_b, %w_hi_b
  %wa = and i32 %wx, %gt_m
  %w_b = xor i32 %nx_b, %wa
  %w = bitcast i32 %w_b to float
  %hi_edge_b = and i32 %neg_m, 1078530011 ; PI_HI or 0
  %lo_edge_b = and i32 %neg_m, -1279541970 ; PI_LO or 0
  %hix = xor i32 1070141403, %hi_edge_b
  %hia = and i32 %hix, %gt_m
  %hi_b = xor i32 1070141403, %hia
  %lox = xor i32 -1287930578, %lo_edge_b
  %loa = and i32 %lox, %gt_m
  %lo_b = xor i32 -1287930578, %loa
  %hi = bitcast i32 %hi_b to float
  %lo = bitcast i32 %lo_b to float
  %wz = fmul float %w, %z
  %tail = call float @llvm.fmuladd.f32(float %wz, float %R, float %lo)
  %wt = fadd float %w, %tail
  %res = fadd float %hi, %wt
  ret float %res
}

; Weighted degree-8 Estrin minimax for atan(z) on [0, 1] (used by atan2f)
define internal float @atan_unit_f32(float %z) nounwind memory(none) alwaysinline {
entry:
  %t = fmul float %z, %z
  %t2 = fmul float %t, %t
  %t4 = fmul float %t2, %t2
  %t8 = fmul float %t4, %t4
  %p01 = call float @llvm.fmuladd.f32(float 0x3FC9991FE0000000, float %t, float 0xBFD55553E0000000)
  %p23 = call float @llvm.fmuladd.f32(float 0x3FBC099FE0000000, float %t, float 0xBFC2421B60000000)
  %p45 = call float @llvm.fmuladd.f32(float 0x3FADAC9E80000000, float %t, float 0xBFB5834920000000)
  %p67 = call float @llvm.fmuladd.f32(float 0x3F865A6660000000, float %t, float 0xBF9FED1680000000)
  %p03 = call float @llvm.fmuladd.f32(float %p23, float %t2, float %p01)
  %p47 = call float @llvm.fmuladd.f32(float %p67, float %t2, float %p45)
  %p07 = call float @llvm.fmuladd.f32(float %p47, float %t4, float %p03)
  %p = call float @llvm.fmuladd.f32(float 0xBF5D630000000000, float %t8, float %p07)
  %z3 = fmul float %z, %t
  %res = call float @llvm.fmuladd.f32(float %z3, float %p, float %z)
  ret float %res
}

; 100% branchless 3-region atanf: thresholds 0.5625 (9/16) & 2.25 avoid 0.5 binade loss (<= 1.0 ULP!)
define dso_local float @lml_atanf(float %x) nounwind memory(none) {
entry:
  %xb = bitcast float %x to i32
  %axb = and i32 %xb, 2147483647
  %ax = bitcast i32 %axb to float
  ; Pure arithmetic masks (safe for all axb in [0, 0x7FFFFFFF]):
  ; m_nan = -1 if axb > 0x7F800000 (NaN) else 0
  %nan_d = sub i32 2139095040, %axb
  %m_nan = ashr i32 %nan_d, 31
  %not_nan = xor i32 %m_nan, -1
  ; m1 = -1 if 0.5625 < ax <= Inf (not NaN) else 0
  %d1 = sub i32 1058013184, %axb ; 0x3F100000 - axb
  %m1_0 = ashr i32 %d1, 31
  %m1 = and i32 %m1_0, %not_nan
  ; m2 = -1 if 2.25 < ax <= Inf (not NaN) else 0
  %d2 = sub i32 1074790400, %axb ; 0x40100000 - axb
  %m2_0 = ashr i32 %d2, 31
  %m2 = and i32 %m2_0, %not_nan
  %r1_num = fsub float %ax, 1.0
  %r1_den = fadd float %ax, 1.0
  %r1_nb = bitcast float %r1_num to i32
  %r1_db = bitcast float %r1_den to i32
  ; Region 0 -> 1 blend (m1)
  %nx0 = xor i32 %axb, %r1_nb
  %na0 = and i32 %nx0, %m1
  %nb0 = xor i32 %axb, %na0
  %dx0 = xor i32 1065353216, %r1_db
  %da0 = and i32 %dx0, %m1
  %db0 = xor i32 1065353216, %da0
  %hi0 = and i32 %m1, 1061752795 ; PI_4_HI
  %lo0 = and i32 %m1, -1296319186 ; PI_4_LO
  ; Region 0/1 -> 2 blend (m2)
  %nx1 = xor i32 %nb0, -1082130432 ; -1.0f
  %na1 = and i32 %nx1, %m2
  %nb = xor i32 %nb0, %na1
  %dx1 = xor i32 %db0, %axb
  %da1 = and i32 %dx1, %m2
  %db = xor i32 %db0, %da1
  %hix = xor i32 %hi0, 1070141403 ; PI_2_HI
  %hia = and i32 %hix, %m2
  %hi_b = xor i32 %hi0, %hia
  %lox = xor i32 %lo0, -1287930578 ; PI_2_LO
  %loa = and i32 %lox, %m2
  %lo_b = xor i32 %lo0, %loa
  %num = bitcast i32 %nb to float
  %den = bitcast i32 %db to float
  %hi = bitcast i32 %hi_b to float
  %lo = bitcast i32 %lo_b to float
  %z = fdiv float %num, %den
  ; Degree-5 in z^2 (6 coeffs, 2-stage Estrin on [0, 0.5625], rel err <= 7.3e-9)
  %t = fmul float %z, %z
  %t2 = fmul float %t, %t
  %t4 = fmul float %t2, %t2
  %p01 = call float @llvm.fmuladd.f32(float 0x3FC9997E80000000, float %t, float 0xBFD5555540000000)
  %p23 = call float @llvm.fmuladd.f32(float 0x3FBBFC7AE0000000, float %t, float 0xBFC2450C80000000)
  %p45 = call float @llvm.fmuladd.f32(float 0x3FA2DD20A0000000, float %t, float 0xBFB4354740000000)
  %p03 = call float @llvm.fmuladd.f32(float %p23, float %t2, float %p01)
  %p = call float @llvm.fmuladd.f32(float %p45, float %t4, float %p03)
  %z3 = fmul float %z, %t
  %tail = call float @llvm.fmuladd.f32(float %z3, float %p, float %lo)
  %hs = fadd float %hi, %z
  %df = fsub float %hi, %hs
  %hs_lo = fadd float %df, %z
  %rem = fadd float %hs_lo, %tail
  %mag = fadd float %hs, %rem
  %res = call float @llvm.copysign.f32(float %mag, float %x)
  ret float %res
}

define dso_local float @lml_atan2f(float %y, float %x) nounwind memory(none) {
entry:
  ; Fast guard catches 0, Inf, NaN in either argument (all finite non-zero floats take fast path)
  %xb = bitcast float %x to i32
  %yb = bitcast float %y to i32
  %axb = and i32 %xb, 2147483647
  %ayb = and i32 %yb, 2147483647
  %xu = sub i32 %axb, 1
  %yu = sub i32 %ayb, 1
  %x_bad = icmp uge i32 %xu, 2139095039 ; 0x7F7FFFFF
  %y_bad = icmp uge i32 %yu, 2139095039
  %special = or i1 %x_bad, %y_bad
  br i1 %special, label %slow, label %fast
fast:
  ; Pure ashr bitmask blend (zero hidden branch mispredictions on SSE2!)
  %sw_d = sub i32 %axb, %ayb
  %sw_m = ashr i32 %sw_d, 31 ; -1 if ayb > axb else 0
  %ab_x = xor i32 %axb, %ayb
  %ab_a = and i32 %ab_x, %sw_m
  %mnb = xor i32 %ayb, %ab_a ; min(axb, ayb)
  %mxb = xor i32 %axb, %ab_a ; max(axb, ayb)
  %mn = bitcast i32 %mnb to float
  %mx = bitcast i32 %mxb to float
  %z = fdiv float %mn, %mx
  %r = call float @atan_unit_f32(float %z)
  %rb = bitcast float %r to i32
  %xneg_m = ashr i32 %xb, 31 ; -1 if x < 0 else 0
  %neg_r_m = xor i32 %sw_m, %xneg_m
  %neg_sgn = and i32 %neg_r_m, -2147483648
  %srb = xor i32 %rb, %neg_sgn
  %sr = bitcast i32 %srb to float
  %hi_ns = and i32 %xneg_m, 1078530011 ; PI_HI or 0
  %lo_ns = and i32 %xneg_m, -1279541970 ; PI_LO or 0
  %hix = xor i32 %hi_ns, 1070141403 ; PI_2_HI
  %hia = and i32 %hix, %sw_m
  %hi_b = xor i32 %hi_ns, %hia
  %lox = xor i32 %lo_ns, -1287930578 ; PI_2_LO
  %loa = and i32 %lox, %sw_m
  %lo_b = xor i32 %lo_ns, %loa
  %hi = bitcast i32 %hi_b to float
  %lo = bitcast i32 %lo_b to float
  %hs = fadd float %hi, %sr
  %df = fsub float %hi, %hs
  %hs_lo = fadd float %df, %sr
  %rem = fadd float %hs_lo, %lo
  %mag = fadd float %hs, %rem
  %mag_b = bitcast float %mag to i32
  %ysgn = and i32 %yb, -2147483648
  %out_b = or i32 %mag_b, %ysgn
  %res = bitcast i32 %out_b to float
  ret float %res
slow:
  %any_nan = fcmp uno float %y, %x
  br i1 %any_nan, label %ret_nan, label %chk_x0
ret_nan:
  ret float 0x7FF8000000000000
chk_x0:
  %x_z = icmp eq i32 %axb, 0
  br i1 %x_z, label %on_x0, label %chk_y0
on_x0:
  %y_z0 = icmp eq i32 %ayb, 0
  br i1 %y_z0, label %both_z, label %ret_p2
both_z:
  %xneg_z = icmp slt i32 %xb, 0
  %zm = select i1 %xneg_z, float 0x400921FB60000000, float 0.0
  %zr = call float @llvm.copysign.f32(float %zm, float %y)
  ret float %zr
ret_p2:
  %p2 = call float @llvm.copysign.f32(float 0x3FF921FB60000000, float %y)
  ret float %p2
chk_y0:
  %y_z = icmp eq i32 %ayb, 0
  br i1 %y_z, label %on_y0, label %chk_inf
on_y0:
  %xneg_y = icmp slt i32 %xb, 0
  %ym = select i1 %xneg_y, float 0x400921FB60000000, float 0.0
  %yr = call float @llvm.copysign.f32(float %ym, float %y)
  ret float %yr
chk_inf:
  %x_inf = icmp eq i32 %axb, 2139095040
  %y_inf = icmp eq i32 %ayb, 2139095040
  %both_inf = and i1 %x_inf, %y_inf
  br i1 %both_inf, label %on_both_inf, label %one_inf
on_both_inf:
  %xneg_i = icmp slt i32 %xb, 0
  %ang_i = select i1 %xneg_i, float 0x4002D97C80000000, float 0x3FE921FB60000000
  %ir = call float @llvm.copysign.f32(float %ang_i, float %y)
  ret float %ir
one_inf:
  br i1 %y_inf, label %ret_p2, label %x_inf_only
x_inf_only:
  %xneg_xi = icmp slt i32 %xb, 0
  %ang_xi = select i1 %xneg_xi, float 0x400921FB60000000, float 0.0
  %xir = call float @llvm.copysign.f32(float %ang_xi, float %y)
  ret float %xir
}

; ============================================================================
; Exponentials: expf, exp2f, expm1f (single guard + Estrin, zero fptosi)
; ============================================================================

define dso_local float @lml_expf(float %x) nounwind memory(none) {
entry:
  ; Single fast guard: |x| < 87.3365f guarantees k in [-126, 126], finite normal output
  %ax = call float @llvm.fabs.f32(float %x)
  %special = fcmp uge float %ax, 0x4055D58960000000 ; 87.33651
  br i1 %special, label %on_special, label %fast
fast:
  %t_sh = call float @llvm.fmuladd.f32(float %x, float 0x3FF7154760000000, float 12582912.0) ; x/ln2 + 1.5*2^23
  %kf = fsub float %t_sh, 12582912.0
  %nkf = fneg float %kf
  %r0 = call float @llvm.fmuladd.f32(float %nkf, float 0x3FE62E4000000000, float %x) ; LN2_HI
  %r = call float @llvm.fmuladd.f32(float %nkf, float 0x3EB7F7D1C0000000, float %r0) ; LN2_LO
  ; Degree-6 minimax Estrin tail: exp(r) = 1 + (r + r^2 * ((c2 + c3*r) + r^2*((c4 + c5*r) + c6*r^2)))
  ; Single rounding at 1.0 avoids binade-crossing ULP loss (<= 1 ULP everywhere)
  %r2 = fmul float %r, %r
  %q01 = call float @llvm.fmuladd.f32(float 0x3FC55547C0000000, float %r, float 0.5)
  %q23 = call float @llvm.fmuladd.f32(float 0x3F8123D860000000, float %r, float 0x3FA5554700000000)
  %q24 = call float @llvm.fmuladd.f32(float 0x3F56DA75C0000000, float %r2, float %q23)
  %q = call float @llvm.fmuladd.f32(float %q24, float %r2, float %q01)
  %tail = call float @llvm.fmuladd.f32(float %q, float %r2, float %r)
  %p = fadd float 1.0, %tail
  ; 2^k directly from t_sh bits ((t_sh_bits + 127) << 23) -- zero fptosi!
  %tb = bitcast float %t_sh to i32
  %eb = add i32 %tb, 127
  %sh = shl i32 %eb, 23
  %sc = bitcast i32 %sh to float
  %res = fmul float %p, %sc
  ret float %res
on_special:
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
  br i1 %udf, label %ret_zero, label %split_scale
ret_zero:
  ret float 0.0
split_scale:
  %ts = call float @llvm.fmuladd.f32(float %x, float 0x3FF7154760000000, float 12582912.0)
  %kfs = fsub float %ts, 12582912.0
  %nkfs = fneg float %kfs
  %rs0 = call float @llvm.fmuladd.f32(float %nkfs, float 0x3FE62E4000000000, float %x)
  %rs = call float @llvm.fmuladd.f32(float %nkfs, float 0x3EB7F7D1C0000000, float %rs0)
  %rs2 = fmul float %rs, %rs
  %sq01 = call float @llvm.fmuladd.f32(float 0x3FC55547C0000000, float %rs, float 0.5)
  %sq23 = call float @llvm.fmuladd.f32(float 0x3F8123D860000000, float %rs, float 0x3FA5554700000000)
  %sq24 = call float @llvm.fmuladd.f32(float 0x3F56DA75C0000000, float %rs2, float %sq23)
  %sq = call float @llvm.fmuladd.f32(float %sq24, float %rs2, float %sq01)
  %stail = call float @llvm.fmuladd.f32(float %sq, float %rs2, float %rs)
  %ps = fadd float 1.0, %stail
  %tbs = bitcast float %ts to i32
  %ks = sub i32 %tbs, 1262485504 ; - 0x4B400000
  %k1 = ashr i32 %ks, 1
  %k2 = sub i32 %ks, %k1
  %e1 = add i32 %k1, 127
  %e2 = add i32 %k2, 127
  %sh1 = shl i32 %e1, 23
  %sh2 = shl i32 %e2, 23
  %s1 = bitcast i32 %sh1 to float
  %s2 = bitcast i32 %sh2 to float
  %ps1 = fmul float %ps, %s1
  %res2 = fmul float %ps1, %s2
  ret float %res2
}

define dso_local float @lml_exp2f(float %x) nounwind memory(none) {
entry:
  ; Single fast guard: |x| < 126.0 guarantees k in [-126, 126], exact 2^n on integers
  %ax = call float @llvm.fabs.f32(float %x)
  %special = fcmp uge float %ax, 126.0
  br i1 %special, label %on_special, label %fast
fast:
  %t_sh = fadd float %x, 12582912.0 ; 1.5 * 2^23
  %kf = fsub float %t_sh, 12582912.0
  %f = fsub float %x, %kf ; exact in [-0.5, 0.5]
  %f2 = fmul float %f, %f
  ; Degree-6 minimax Estrin for 2^f on [-0.5, 0.5]: 1 + f*(c1 + f*((c2 + c3*f) + f^2*((c4 + c5*f) + c6*f^2)))
  %q01 = call float @llvm.fmuladd.f32(float 0x3FAC6AF6C0000000, float %f, float 0x3FCEBFBE00000000)
  %q23 = call float @llvm.fmuladd.f32(float 0x3F55F08960000000, float %f, float 0x3F83B29E40000000)
  %q24 = call float @llvm.fmuladd.f32(float 0x3F2446C820000000, float %f2, float %q23)
  %q = call float @llvm.fmuladd.f32(float %q24, float %f2, float %q01)
  %t1 = call float @llvm.fmuladd.f32(float %q, float %f, float 0x3FE62E4300000000)
  %p = call float @llvm.fmuladd.f32(float %t1, float %f, float 1.0)
  %tb = bitcast float %t_sh to i32
  %eb = add i32 %tb, 127
  %sh = shl i32 %eb, 23
  %sc = bitcast i32 %sh to float
  %res = fmul float %p, %sc
  ret float %res
on_special:
  %is_nan = fcmp uno float %x, %x
  br i1 %is_nan, label %ret_x, label %chk_ovf
ret_x:
  ret float %x
chk_ovf:
  %ovf = fcmp oge float %x, 128.0
  br i1 %ovf, label %ret_inf, label %chk_udf
ret_inf:
  ret float 0x7FF0000000000000
chk_udf:
  %udf = fcmp ole float %x, -150.0
  br i1 %udf, label %ret_zero, label %split_scale
ret_zero:
  ret float 0.0
split_scale:
  %ts = fadd float %x, 12582912.0
  %kfs = fsub float %ts, 12582912.0
  %fs = fsub float %x, %kfs
  %fs2 = fmul float %fs, %fs
  %sq01 = call float @llvm.fmuladd.f32(float 0x3FAC6AF6C0000000, float %fs, float 0x3FCEBFBE00000000)
  %sq23 = call float @llvm.fmuladd.f32(float 0x3F55F08960000000, float %fs, float 0x3F83B29E40000000)
  %sq24 = call float @llvm.fmuladd.f32(float 0x3F2446C820000000, float %fs2, float %sq23)
  %sq = call float @llvm.fmuladd.f32(float %sq24, float %fs2, float %sq01)
  %st1 = call float @llvm.fmuladd.f32(float %sq, float %fs, float 0x3FE62E4300000000)
  %ps = call float @llvm.fmuladd.f32(float %st1, float %fs, float 1.0)
  %tbs = bitcast float %ts to i32
  %ks = sub i32 %tbs, 1262485504
  %k1 = ashr i32 %ks, 1
  %k2 = sub i32 %ks, %k1
  %e1 = add i32 %k1, 127
  %e2 = add i32 %k2, 127
  %sh1 = shl i32 %e1, 23
  %sh2 = shl i32 %e2, 23
  %s1 = bitcast i32 %sh1 to float
  %s2 = bitcast i32 %sh2 to float
  %ps1 = fmul float %ps, %s1
  %res2 = fmul float %ps1, %s2
  ret float %res2
}

define dso_local float @lml_expm1f(float %x) nounwind memory(none) {
entry:
  %d = fpext float %x to double
  %r = call double @lml_expm1(double %d)
  %f = fptrunc double %r to float
  ret float %f
}

; ============================================================================
; Logarithms: logf, log2f, log1pf (single fast guard + 3-stage Estrin)
; ============================================================================

define dso_local float @lml_logf(float %x) nounwind memory(none) {
entry:
  ; Single fast guard: positive normals [0x00800000, 0x7F7FFFFF]
  %bits0 = bitcast float %x to i32
  %u = sub i32 %bits0, 8388608 ; - 0x00800000
  %special = icmp uge i32 %u, 2130706432 ; >= 0x7F000000
  br i1 %special, label %on_special, label %core
on_special:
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
  br i1 %is_inf, label %ret_inf, label %do_sub
ret_inf:
  ret float 0x7FF0000000000000
do_sub:
  %xs = fmul float %x, 16777216.0 ; 2^24
  %bs = bitcast float %xs to i32
  br label %core
core:
  %bits = phi i32 [ %bits0, %entry ], [ %bs, %do_sub ]
  %ebias = phi i32 [ -127, %entry ], [ -151, %do_sub ]
  %exp_u = lshr i32 %bits, 23
  %e0 = add i32 %exp_u, %ebias
  %mant = and i32 %bits, 8388607 ; 0x007FFFFF
  %mb0 = or i32 %mant, 1065353216 ; 0x3F800000 -> [1, 2)
  %ge_sq2 = icmp uge i32 %mb0, 1068827891 ; 0x3FB504F3 = sqrt(2)
  %e1 = add i32 %e0, 1
  %e = select i1 %ge_sq2, i32 %e1, i32 %e0
  %mb1 = sub i32 %mb0, 8388608
  %mb = select i1 %ge_sq2, i32 %mb1, i32 %mb0
  %m = bitcast i32 %mb to float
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
  %lo_t = call float @llvm.fmuladd.f32(float %ef, float 0x3EB7F7D1C0000000, float %p_tail)
  %lm = fadd float %f, %lo_t
  %res = call float @llvm.fmuladd.f32(float %ef, float 0x3FE62E4000000000, float %lm)
  ret float %res
}

define dso_local float @lml_log2f(float %x) nounwind memory(none) {
entry:
  ; Single fast guard: positive normals [0x00800000, 0x7F7FFFFF]
  %bits0 = bitcast float %x to i32
  %u = sub i32 %bits0, 8388608
  %special = icmp uge i32 %u, 2130706432
  br i1 %special, label %on_special, label %core
on_special:
  %is_z = fcmp oeq float %x, 0.0
  br i1 %is_z, label %ret_ninf, label %chk_bad
ret_ninf:
  ret float 0xFFF0000000000000
chk_bad:
  %bad = fcmp ult float %x, 0.0
  br i1 %bad, label %ret_nan, label %chk_inf
ret_nan:
  ret float 0x7FF8000000000000
chk_inf:
  %is_inf = fcmp oeq float %x, 0x7FF0000000000000
  br i1 %is_inf, label %ret_inf, label %do_sub
ret_inf:
  ret float 0x7FF0000000000000
do_sub:
  %xs = fmul float %x, 16777216.0
  %bs = bitcast float %xs to i32
  br label %core
core:
  %bits = phi i32 [ %bits0, %entry ], [ %bs, %do_sub ]
  %ebias = phi i32 [ -127, %entry ], [ -151, %do_sub ]
  %exp_u = lshr i32 %bits, 23
  %e0 = add i32 %exp_u, %ebias
  %mant = and i32 %bits, 8388607
  %mb0 = or i32 %mant, 1065353216
  %ge_sq2 = icmp uge i32 %mb0, 1068827891 ; sqrt(2)
  %e1 = add i32 %e0, 1
  %e = select i1 %ge_sq2, i32 %e1, i32 %e0
  %mb1 = sub i32 %mb0, 8388608
  %mb = select i1 %ge_sq2, i32 %mb1, i32 %mb0
  %m = bitcast i32 %mb to float
  %f = fsub float %m, 1.0
  %f2 = fmul float %f, %f
  %f4 = fmul float %f2, %f2
  ; Degree-10 Estrin ln(1+f) = f + p_tail -> Fast2Sum (hi_m, lo_m) * (1/ln2) avoids binade loss (<= 1 ULP)
  %q0 = call float @llvm.fmuladd.f32(float 0xBFD0002280000000, float %f, float 0x3FD5555540000000)
  %q1 = call float @llvm.fmuladd.f32(float 0xBFC54720E0000000, float %f, float 0x3FC999FF80000000)
  %q2 = call float @llvm.fmuladd.f32(float 0xBFC0D877C0000000, float %f, float 0x3FC22DA9C0000000)
  %q3 = call float @llvm.fmuladd.f32(float 0xBFB38AE420000000, float %f, float 0x3FC055BB20000000)
  %r0 = call float @llvm.fmuladd.f32(float %q1, float %f2, float %q0)
  %r1 = call float @llvm.fmuladd.f32(float %q3, float %f2, float %q2)
  %q = call float @llvm.fmuladd.f32(float %r1, float %f4, float %r0)
  %fq = call float @llvm.fmuladd.f32(float %f, float %q, float -0.5)
  %p_tail = fmul float %f2, %fq
  %hi_m = fadd float %f, %p_tail
  %df_m = fsub float %f, %hi_m
  %lo_m = fadd float %df_m, %p_tail
  %l2_lo0 = fmul float %lo_m, 0x3FF7154760000000 ; lo_m * INV_LN2_HI
  %l2_lo = call float @llvm.fmuladd.f32(float %hi_m, float 0x3E54AE0C00000000, float %l2_lo0) ; + hi_m * INV_LN2_LO
  %ef = sitofp i32 %e to float
  %hi = call float @llvm.fmuladd.f32(float %hi_m, float 0x3FF7154760000000, float %ef) ; e + hi_m * INV_LN2_HI
  %res = fadd float %hi, %l2_lo
  ret float %res
}

define dso_local float @lml_log1pf(float %x) nounwind memory(none) {
entry:
  %d = fpext float %x to double
  %r = call double @lml_log1p(double %d)
  %f = fptrunc double %r to float
  ret float %f
}

; ============================================================================
; Power: powf (plain f64 16-entry log2 + exp2, <= 0.52 ULP, full IEEE-754)
; ============================================================================

; Positive-base core for finite positive normal (or pre-normalized) x and finite y
define internal float @powf_pos_f64(i32 %xb, i32 %ebias, float %y) nounwind memory(none) alwaysinline {
entry:
  ; 16-entry nearest-table log2(x) in double (~49 bits accurate, zero fdiv)
  %xb_r = add i32 %xb, 262144 ; + 0x00040000 (round to nearest 1/16)
  %e_raw = lshr i32 %xb_r, 23
  %e = add i32 %e_raw, %ebias
  %e_sh = shl i32 %e_raw, 23
  %m_b0 = sub i32 %xb, %e_sh
  %m_b = add i32 %m_b0, 1065353216 ; + 0x3F800000 -> m in [1 - 1/64, 2 - 1/32]
  %m_f = bitcast i32 %m_b to float
  %md = fpext float %m_f to double
  %idx_s = lshr i32 %xb_r, 19
  %idx32 = and i32 %idx_s, 15
  %idx = zext i32 %idx32 to i64
  %rp = getelementptr [16 x double], ptr @g_pow_rcp16, i64 0, i64 %idx
  %lp = getelementptr [16 x double], ptr @g_pow_log2_16, i64 0, i64 %idx
  %rcp = load double, ptr %rp, align 8
  %l16 = load double, ptr %lp, align 8
  %u = call double @llvm.fmuladd.f64(double %md, double %rcp, double -1.0) ; |u| <= 1/32
  %u2 = fmul double %u, %u
  %u4 = fmul double %u2, %u2
  ; Degree-7 Estrin for log2(1+u) on [-1/32, 1/32] (err <= 2.6e-15)
  %q01 = call double @llvm.fmuladd.f64(double 0xBFE71547652E0A4C, double %u, double 0x3FF71547652B82F4)
  %q23 = call double @llvm.fmuladd.f64(double 0xBFD71546C35F10EC, double %u, double 0x3FDEC709DC4A1356)
  %q45 = call double @llvm.fmuladd.f64(double 0xBFCED125C51ADDCD, double %u, double 0x3FD2776B45C1302D)
  %q03 = call double @llvm.fmuladd.f64(double %q23, double %u2, double %q01)
  %q46 = call double @llvm.fmuladd.f64(double 0x3FCA6D047B283E61, double %u2, double %q45)
  %q = call double @llvm.fmuladd.f64(double %q46, double %u4, double %q03)
  %ed = sitofp i32 %e to double
  %el = fadd double %ed, %l16
  %l2x = call double @llvm.fmuladd.f64(double %u, double %q, double %el)
  %yd = fpext float %y to double
  %p = fmul double %yd, %l2x
  ; Check f32 overflow/underflow before exp2
  %ovf = fcmp oge double %p, 128.0
  br i1 %ovf, label %ret_inf, label %chk_udf
ret_inf:
  ret float 0x7FF0000000000000
chk_udf:
  %udf = fcmp ole double %p, -150.0
  br i1 %udf, label %ret_zero, label %do_exp2
ret_zero:
  ret float 0.0
do_exp2:
  ; 16-entry exp2(p) in double (~47 bits accurate)
  %p16 = fmul double %p, 16.0
  %p_sh = fadd double %p16, 6755399441055744.0 ; 1.5 * 2^52
  %kd = fsub double %p_sh, 6755399441055744.0
  %f = call double @llvm.fmuladd.f64(double -0.0625, double %kd, double %p) ; |f| <= 1/32
  %f2 = fmul double %f, %f
  %f4 = fmul double %f2, %f2
  ; Degree-5 Estrin for 2^f on [-1/32, 1/32] (err <= 9.0e-15)
  %e01 = call double @llvm.fmuladd.f64(double 0x3FCEBFBDFF6988C6, double %f, double 0x3FE62E42FEFA39F7)
  %e23 = call double @llvm.fmuladd.f64(double 0x3F83B2C4AC7E3D6F, double %f, double 0x3FAC6B08D6EAA350)
  %e03 = call double @llvm.fmuladd.f64(double %e23, double %f2, double %e01)
  %e_p = call double @llvm.fmuladd.f64(double 0x3F55D89BE4C20ACD, double %f4, double %e03)
  %poly = call double @llvm.fmuladd.f64(double %f, double %e_p, double 1.0)
  %nb = bitcast double %p_sh to i64
  %n32 = trunc i64 %nb to i32
  %j32 = and i32 %n32, 15
  %j = zext i32 %j32 to i64
  %k32 = ashr i32 %n32, 4
  %k64 = sext i32 %k32 to i64
  %tp = getelementptr [16 x double], ptr @g_pow_exp2_16, i64 0, i64 %j
  %tv = load double, ptr %tp, align 8
  %tv_b = bitcast double %tv to i64
  %k_sh = shl i64 %k64, 52
  %sc_b = add i64 %tv_b, %k_sh
  %sc = bitcast i64 %sc_b to double
  %res_d = fmul double %poly, %sc
  %res = fptrunc double %res_d to float
  ret float %res
}

define dso_local float @lml_powf(float %x, float %y) nounwind memory(none) {
entry:
  %xb = bitcast float %x to i32
  %yb = bitcast float %y to i32
  %xu = sub i32 %xb, 8388608 ; 0x00800000
  %x_bad = icmp uge i32 %xu, 2130706432 ; 0x7F000000 (not positive normal)
  %ya = and i32 %yb, 2147483647
  %y_bad = icmp uge i32 %ya, 2139095040 ; Inf or NaN
  %special = or i1 %x_bad, %y_bad
  br i1 %special, label %slow, label %fast
fast:
  %rf = call float @powf_pos_f64(i32 %xb, i32 -127, float %y)
  ret float %rf
slow:
  ; IEEE-754 / C99 F.9.4.4 exact special-value handling
  %y_z = fcmp oeq float %y, 0.0
  br i1 %y_z, label %ret_one, label %chk_x1
ret_one:
  ret float 1.0
chk_x1:
  %x_1 = fcmp oeq float %x, 1.0
  br i1 %x_1, label %ret_one, label %chk_nan
chk_nan:
  %anan = fcmp uno float %x, %y
  br i1 %anan, label %ret_nan, label %classify
ret_nan:
  ret float 0x7FF8000000000000
classify:
  %ax = call float @llvm.fabs.f32(float %x)
  %ay = call float @llvm.fabs.f32(float %y)
  %x_neg = icmp slt i32 %xb, 0
  %y_inf = icmp eq i32 %ya, 2139095040
  br i1 %y_inf, label %on_y_inf, label %chk_y_int
on_y_inf:
  %ax_eq1 = fcmp oeq float %ax, 1.0
  br i1 %ax_eq1, label %ret_one, label %y_inf_other
y_inf_other:
  %ax_gt1 = fcmp ogt float %ax, 1.0
  %y_pos = fcmp ogt float %y, 0.0
  %want_inf = icmp eq i1 %ax_gt1, %y_pos
  %ri = select i1 %want_inf, float 0x7FF0000000000000, float 0.0
  ret float %ri
chk_y_int:
  ; Finite non-zero y: determine y_is_int and y_is_odd without UB
  %y_small = fcmp olt float %ay, 16777216.0 ; 2^24 (integers >= 2^24 are always even)
  br i1 %y_small, label %eval_int, label %after_int
eval_int:
  %yi = fptosi float %ay to i32
  %yif = sitofp i32 %yi to float
  %is_i = fcmp oeq float %yif, %ay
  %ylsb = and i32 %yi, 1
  %odd_b = icmp ne i32 %ylsb, 0
  %is_o = and i1 %is_i, %odd_b
  br label %after_int
after_int:
  %y_is_int = phi i1 [ true, %chk_y_int ], [ %is_i, %eval_int ]
  %y_is_odd = phi i1 [ false, %chk_y_int ], [ %is_o, %eval_int ]
  %x_z = fcmp oeq float %ax, 0.0
  br i1 %x_z, label %on_x0, label %chk_xinf
on_x0:
  %ylt0 = fcmp olt float %y, 0.0
  %m0 = select i1 %ylt0, float 0x7FF0000000000000, float 0.0
  %neg0 = and i1 %x_neg, %y_is_odd
  %nm0 = fneg float %m0
  %r0 = select i1 %neg0, float %nm0, float %m0
  ret float %r0
chk_xinf:
  %axb = and i32 %xb, 2147483647
  %x_inf = icmp eq i32 %axb, 2139095040
  br i1 %x_inf, label %on_xinf, label %chk_xneg
on_xinf:
  %ygt0 = fcmp ogt float %y, 0.0
  %mi = select i1 %ygt0, float 0x7FF0000000000000, float 0.0
  %negi = and i1 %x_neg, %y_is_odd
  %nmi = fneg float %mi
  %rxi = select i1 %negi, float %nmi, float %mi
  ret float %rxi
chk_xneg:
  br i1 %x_neg, label %on_xneg, label %pos_sub
on_xneg:
  br i1 %y_is_int, label %neg_int, label %ret_nan
neg_int:
  %is_m1 = fcmp oeq float %ax, 1.0
  br i1 %is_m1, label %ret_m1, label %neg_gen
ret_m1:
  %rm1 = select i1 %y_is_odd, float -1.0, float 1.0
  ret float %rm1
neg_gen:
  %ax_sub = icmp ult i32 %axb, 8388608
  %ax_sc = fmul float %ax, 16777216.0
  %ax_scb = bitcast float %ax_sc to i32
  %n_xb = select i1 %ax_sub, i32 %ax_scb, i32 %axb
  %n_eb = select i1 %ax_sub, i32 -151, i32 -127
  %mag_n = call float @powf_pos_f64(i32 %n_xb, i32 %n_eb, float %y)
  %nmag = fneg float %mag_n
  %rneg = select i1 %y_is_odd, float %nmag, float %mag_n
  ret float %rneg
pos_sub:
  ; Positive subnormal x: scale by 2^24 and use ebias = -151
  %xs = fmul float %x, 16777216.0
  %xsb = bitcast float %xs to i32
  %rsub = call float @powf_pos_f64(i32 %xsb, i32 -151, float %y)
  ret float %rsub
}

; ============================================================================
; cbrtf (deg-3 minimax on [1, 2] + 1 Halley iteration in f64 -> <= 0.51 ULP)
; ============================================================================

define dso_local float @lml_cbrtf(float %x) nounwind memory(none) {
entry:
  %xb = bitcast float %x to i32
  %axb = and i32 %xb, 2147483647
  %u = sub i32 %axb, 8388608
  %special = icmp uge i32 %u, 2130706432
  br i1 %special, label %on_special, label %core
on_special:
  %is_z = icmp eq i32 %axb, 0
  %is_inf_nan = icmp uge i32 %axb, 2139095040
  %pass = or i1 %is_z, %is_inf_nan
  br i1 %pass, label %ret_x, label %do_sub
ret_x:
  ret float %x
do_sub:
  %ax0 = bitcast i32 %axb to float
  %axs = fmul float %ax0, 16777216.0 ; 2^24 = (2^8)^3
  %bs = bitcast float %axs to i32
  br label %core
core:
  %bits = phi i32 [ %axb, %entry ], [ %bs, %do_sub ]
  %q_adj = phi i32 [ -42, %entry ], [ -50, %do_sub ]
  %exp_raw = lshr i32 %bits, 23
  %ep = sub i32 %exp_raw, 1 ; in [0, 253]
  %q0 = udiv i32 %ep, 3
  %q3 = mul i32 %q0, 3
  %rem = sub i32 %ep, %q3 ; in {0, 1, 2}
  %q = add i32 %q0, %q_adj
  %mant = and i32 %bits, 8388607
  %mb = or i32 %mant, 1065353216 ; [1, 2)
  %mf = bitcast i32 %mb to float
  %md = fpext float %mf to double
  ; Degree-3 minimax initial guess on [1, 2] (rel err < 8.2e-5)
  %m2 = fmul double %md, %md
  %p01 = call double @llvm.fmuladd.f64(double 0x3FE2B9762EFEFFEC, double %md, double 0x3FE1B850259B99DD)
  %p23 = call double @llvm.fmuladd.f64(double 0x3F97590CCCFAD50B, double %md, double 0xBFC4AF8EB64EA1EC)
  %y0 = call double @llvm.fmuladd.f64(double %p23, double %m2, double %p01)
  ; Single Halley iteration in double -> rel err < 4e-13 (~41 bits -> <= 0.51 ULP in f32)
  %y2 = fmul double %y0, %y0
  %y3 = fmul double %y2, %y0
  %num = call double @llvm.fmuladd.f64(double 2.0, double %md, double %y3)
  %den = call double @llvm.fmuladd.f64(double 2.0, double %y3, double %md)
  %rat = fdiv double %num, %den
  %y1 = fmul double %y0, %rat
  %rem64 = zext i32 %rem to i64
  %cr_p = getelementptr [3 x double], ptr @g_cbrt2_rem, i64 0, i64 %rem64
  %cr = load double, ptr %cr_p, align 8
  %mag0 = fmul double %y1, %cr
  %mag_b = bitcast double %mag0 to i64
  %q64 = sext i32 %q to i64
  %q_sh = shl i64 %q64, 52
  %sc_b = add i64 %mag_b, %q_sh
  %sc_d = bitcast i64 %sc_b to double
  %mag_f = fptrunc double %sc_d to float
  %res = call float @llvm.copysign.f32(float %mag_f, float %x)
  ret float %res
}

; ============================================================================
; Remaining f32 wrappers (hypot, sinh, cosh, tanh, fmod, ldexp, frexp)
; ============================================================================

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
  %xs = fmul float %x, 33554432.0
  %bs = bitcast float %xs to i32
  %b = select i1 %sub, i32 %bs, i32 %b0
  %bias = select i1 %sub, i32 151, i32 126
  %er = lshr i32 %b, 23
  %em = and i32 %er, 255
  %exp_val = sub i32 %em, %bias
  store i32 %exp_val, ptr %out_exp, align 4
  %cleared = and i32 %b, -2139095041 ; ~0x7F800000
  %mb = or i32 %cleared, 1056964608 ; 0x3F000000
  %res = bitcast i32 %mb to float
  ret float %res
}

; ============================================================================
; Error functions: native f32 erff + Estrin erfinvf
; ============================================================================

define dso_local float @lml_erff(float %x) nounwind memory(none) {
entry:
  %ax = call float @llvm.fabs.f32(float %x)
  %le1 = fcmp ole float %ax, 1.0
  br i1 %le1, label %small, label %chk_sat
small:
  ; erf(x) = x + x * P(x^2) on [0, 1] (deg-7 Estrin, rel err <= 8.4e-9, preserves -0.0)
  %z = fmul float %x, %x
  %z2 = fmul float %z, %z
  %z4 = fmul float %z2, %z2
  %p01 = call float @llvm.fmuladd.f32(float 0xBFD8127460000000, float %z, float 0x3FC06EBA80000000)
  %p23 = call float @llvm.fmuladd.f32(float 0xBF9B829D80000000, float %z, float 0x3FBCE2F0A0000000)
  %p45 = call float @llvm.fmuladd.f32(float 0xBF4BCD7E00000000, float %z, float 0x3F7562B1A0000000)
  %p67 = call float @llvm.fmuladd.f32(float 0xBEE44CFC60000000, float %z, float 0x3F1D8B8900000000)
  %p03 = call float @llvm.fmuladd.f32(float %p23, float %z2, float %p01)
  %p47 = call float @llvm.fmuladd.f32(float %p67, float %z2, float %p45)
  %p = call float @llvm.fmuladd.f32(float %p47, float %z4, float %p03)
  %res1 = call float @llvm.fmuladd.f32(float %x, float %p, float %x)
  ret float %res1
chk_sat:
  %sat = fcmp uge float %ax, 3.921875 ; >= 3.921875 (exact +-1.0f) or NaN
  br i1 %sat, label %on_sat, label %tail
on_sat:
  %is_nan = fcmp uno float %x, %x
  %s1 = call float @llvm.copysign.f32(float 1.0, float %x)
  %rs = select i1 %is_nan, float %x, float %s1
  ret float %rs
tail:
  ; erf(|x|) = 1 - exp(R(|x| - 2) - |x|^2) on (1, 3.921875) (abs err <= 6e-9, ~0.1 ULP)
  %t = fsub float %ax, 2.0
  %t2 = fmul float %t, %t
  %t4 = fmul float %t2, %t2
  %r01 = call float @llvm.fmuladd.f32(float 0xBFDAC32580000000, float %t, float 0xBFF5D6CCA0000000)
  %r23 = call float @llvm.fmuladd.f32(float 0xBF90DC6A20000000, float %t, float 0x3FB3850E60000000)
  %r45 = call float @llvm.fmuladd.f32(float 0xBF47ED8920000000, float %t, float 0x3F6D3FE2E0000000)
  %r67 = call float @llvm.fmuladd.f32(float 0xBEF6BD7E20000000, float %t, float 0x3F220D2340000000)
  %r03 = call float @llvm.fmuladd.f32(float %r23, float %t2, float %r01)
  %r47 = call float @llvm.fmuladd.f32(float %r67, float %t2, float %r45)
  %R = call float @llvm.fmuladd.f32(float %r47, float %t4, float %r03)
  %nax = fneg float %ax
  %arg = call float @llvm.fmuladd.f32(float %nax, float %ax, float %R)
  %ec = call float @lml_expf(float %arg)
  %mag = fsub float 1.0, %ec
  %res2 = call float @llvm.copysign.f32(float %mag, float %x)
  ret float %res2
}

; Exact pbrt-v4 ErfInv(float x) with 3-stage Estrin polynomial evaluation
define dso_local float @lml_erfinvf(float %x_in) nounwind memory(none) {
entry:
  %lo = fcmp olt float %x_in, 0xBFEFFFEB00000000
  %hi = fcmp ogt float %x_in, 0x3FEFFFEB00000000
  %x0 = select i1 %lo, float 0xBFEFFFEB00000000, float %x_in
  %x = select i1 %hi, float 0x3FEFFFEB00000000, float %x0
  %nx = fneg float %x
  %omx2 = call float @llvm.fmuladd.f32(float %nx, float %x, float 1.0)
  %lw = call float @lml_logf(float %omx2)
  %w = fneg float %lw
  %lt5 = fcmp olt float %w, 5.0
  br i1 %lt5, label %branch1, label %branch2
branch1:
  %w1 = fsub float %w, 2.5
  %u2 = fmul float %w1, %w1
  %u4 = fmul float %u2, %u2
  %u8 = fmul float %u4, %u4
  %a01 = call float @llvm.fmuladd.f32(float 0x3FCF91EC60000000, float %w1, float 0x3FF805C5E0000000)
  %a23 = call float @llvm.fmuladd.f32(float 0xBF548A8100000000, float %w1, float 0xBF711C9DE0000000)
  %a45 = call float @llvm.fmuladd.f32(float 0xBED26B5820000000, float %w1, float 0x3F2CA65B60000000)
  %a67 = call float @llvm.fmuladd.f32(float 0x3E970966C0000000, float %w1, float 0xBECD8E6AE0000000)
  %a03 = call float @llvm.fmuladd.f32(float %a23, float %u2, float %a01)
  %a47 = call float @llvm.fmuladd.f32(float %a67, float %u2, float %a45)
  %a07 = call float @llvm.fmuladd.f32(float %a47, float %u4, float %a03)
  %p1 = call float @llvm.fmuladd.f32(float 0x3E5E2CB100000000, float %u8, float %a07)
  %r1 = fmul float %p1, %x
  ret float %r1
branch2:
  %sw = call float @llvm.sqrt.f32(float %w)
  %w2 = fsub float %sw, 3.0
  %v2 = fmul float %w2, %w2
  %v4 = fmul float %v2, %v2
  %v8 = fmul float %v4, %v4
  %b01 = call float @llvm.fmuladd.f32(float 0x3FF006DB60000000, float %w2, float 0x4006A9EFC0000000)
  %b23 = call float @llvm.fmuladd.f32(float 0xBF7F38BAE0000000, float %w2, float 0x3F8354AFC0000000)
  %b45 = call float @llvm.fmuladd.f32(float 0xBF6E17BCE0000000, float %w2, float 0x3F77824F60000000)
  %b67 = call float @llvm.fmuladd.f32(float 0x3F1A76AD60000000, float %w2, float 0x3F561B8E40000000)
  %b03 = call float @llvm.fmuladd.f32(float %b23, float %v2, float %b01)
  %b47 = call float @llvm.fmuladd.f32(float %b67, float %v2, float %b45)
  %b07 = call float @llvm.fmuladd.f32(float %b47, float %v4, float %b03)
  %p2 = call float @llvm.fmuladd.f32(float 0xBF2A3E1360000000, float %v8, float %b07)
  %r2 = fmul float %p2, %x
  ret float %r2
}

; ============================================================================
; Fast Exponentials: fast_expf & fast_exp4f (round-to-nearest + deg-4 Estrin)
; ============================================================================

define dso_local float @lml_fast_expf(float %x) nounwind memory(none) alwaysinline {
entry:
  %is_nan = fcmp uno float %x, %x
  %is_udf = fcmp olt float %x, 0xC055D589E0000000 ; -87.33654
  %is_ovf = fcmp oge float %x, 0x40562E4300000000 ; 88.722839
  %t0 = call float @llvm.fmuladd.f32(float %x, float 0x3FF7154760000000, float 12582912.0)
  ; Ordered clamp t0 into [12582912 - 126, 12582912 + 127] (k in [-126, 127], NaN/Inf-safe)
  %ge_lo = fcmp oge float %t0, 12582786.0
  %t1 = select i1 %ge_lo, float %t0, float 12582786.0
  %le_hi = fcmp ole float %t1, 12583039.0
  %t_sh = select i1 %le_hi, float %t1, float 12583039.0
  %kf = fsub float %t_sh, 12582912.0
  %nkf = fneg float %kf
  %r = call float @llvm.fmuladd.f32(float %nkf, float 0x3FE62E4300000000, float %x)
  ; Degree-4 minimax Estrin on [-ln2/2, ln2/2] (poly rel err <= 3.7e-6, exact 1.0 at x=0)
  %r2 = fmul float %r, %r
  %p01 = call float @llvm.fmuladd.f32(float 0x3FEFFFB340000000, float %r, float 1.0)
  %p23 = call float @llvm.fmuladd.f32(float 0x3FC57E0B60000000, float %r, float 0x3FE0005B60000000)
  %p24 = call float @llvm.fmuladd.f32(float 0x3FA53A1000000000, float %r2, float %p23)
  %ep = call float @llvm.fmuladd.f32(float %p24, float %r2, float %p01)
  %tb = bitcast float %t_sh to i32
  %eb = add i32 %tb, 127
  %sh = shl i32 %eb, 23
  %sf = bitcast i32 %sh to float
  %res0 = fmul float %ep, %sf
  %res1 = select i1 %is_udf, float 0.0, float %res0
  %res2 = select i1 %is_ovf, float 0x7FF0000000000000, float %res1
  %res = select i1 %is_nan, float %x, float %res2
  ret float %res
}

define dso_local <4 x float> @lml_fast_exp4f(<4 x float> %x) nounwind memory(none) alwaysinline {
entry:
  %is_nan = fcmp uno <4 x float> %x, %x
  %is_udf = fcmp olt <4 x float> %x, <float 0xC055D589E0000000, float 0xC055D589E0000000, float 0xC055D589E0000000, float 0xC055D589E0000000>
  %is_ovf = fcmp oge <4 x float> %x, <float 0x40562E4300000000, float 0x40562E4300000000, float 0x40562E4300000000, float 0x40562E4300000000>
  %t0 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %x, <4 x float> <float 0x3FF7154760000000, float 0x3FF7154760000000, float 0x3FF7154760000000, float 0x3FF7154760000000>, <4 x float> <float 12582912.0, float 12582912.0, float 12582912.0, float 12582912.0>)
  %ge_lo = fcmp oge <4 x float> %t0, <float 12582786.0, float 12582786.0, float 12582786.0, float 12582786.0>
  %t1 = select <4 x i1> %ge_lo, <4 x float> %t0, <4 x float> <float 12582786.0, float 12582786.0, float 12582786.0, float 12582786.0>
  %le_hi = fcmp ole <4 x float> %t1, <float 12583039.0, float 12583039.0, float 12583039.0, float 12583039.0>
  %t_sh = select <4 x i1> %le_hi, <4 x float> %t1, <4 x float> <float 12583039.0, float 12583039.0, float 12583039.0, float 12583039.0>
  %kf = fsub <4 x float> %t_sh, <float 12582912.0, float 12582912.0, float 12582912.0, float 12582912.0>
  %nkf = fneg <4 x float> %kf
  %r = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %nkf, <4 x float> <float 0x3FE62E4300000000, float 0x3FE62E4300000000, float 0x3FE62E4300000000, float 0x3FE62E4300000000>, <4 x float> %x)
  %r2 = fmul <4 x float> %r, %r
  %p01 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0x3FEFFFB340000000, float 0x3FEFFFB340000000, float 0x3FEFFFB340000000, float 0x3FEFFFB340000000>, <4 x float> %r, <4 x float> <float 1.0, float 1.0, float 1.0, float 1.0>)
  %p23 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0x3FC57E0B60000000, float 0x3FC57E0B60000000, float 0x3FC57E0B60000000, float 0x3FC57E0B60000000>, <4 x float> %r, <4 x float> <float 0x3FE0005B60000000, float 0x3FE0005B60000000, float 0x3FE0005B60000000, float 0x3FE0005B60000000>)
  %p24 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0x3FA53A1000000000, float 0x3FA53A1000000000, float 0x3FA53A1000000000, float 0x3FA53A1000000000>, <4 x float> %r2, <4 x float> %p23)
  %ep = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %p24, <4 x float> %r2, <4 x float> %p01)
  %tb = bitcast <4 x float> %t_sh to <4 x i32>
  %eb = add <4 x i32> %tb, <i32 127, i32 127, i32 127, i32 127>
  %sh = shl <4 x i32> %eb, <i32 23, i32 23, i32 23, i32 23>
  %sf = bitcast <4 x i32> %sh to <4 x float>
  %res0 = fmul <4 x float> %ep, %sf
  %res1 = select <4 x i1> %is_udf, <4 x float> zeroinitializer, <4 x float> %res0
  %res2 = select <4 x i1> %is_ovf, <4 x float> <float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000>, <4 x float> %res1
  %res = select <4 x i1> %is_nan, <4 x float> %x, <4 x float> %res2
  ret <4 x float> %res
}

; ============================================================================
; <4 x float> SIMD Math: exp4f, log4f, fast_log4f, pow4f, sincos4f
; ============================================================================

; Branchless accurate <4 x float> exp (<= 1 ULP across full range including subnormals)
define dso_local <4 x float> @lml_exp4f(<4 x float> %x) nounwind memory(none) {
entry:
  %is_nan = fcmp uno <4 x float> %x, %x
  %is_udf = fcmp ole <4 x float> %x, <float 0xC059FE36A0000000, float 0xC059FE36A0000000, float 0xC059FE36A0000000, float 0xC059FE36A0000000>
  %is_ovf = fcmp oge <4 x float> %x, <float 0x40562E4300000000, float 0x40562E4300000000, float 0x40562E4300000000, float 0x40562E4300000000>
  %t0 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %x, <4 x float> <float 0x3FF7154760000000, float 0x3FF7154760000000, float 0x3FF7154760000000, float 0x3FF7154760000000>, <4 x float> <float 12582912.0, float 12582912.0, float 12582912.0, float 12582912.0>)
  ; Ordered clamp t0 into [12582912 - 150, 12582912 + 128] (k in [-150, 128])
  %ge_lo = fcmp oge <4 x float> %t0, <float 12582762.0, float 12582762.0, float 12582762.0, float 12582762.0>
  %t1 = select <4 x i1> %ge_lo, <4 x float> %t0, <4 x float> <float 12582762.0, float 12582762.0, float 12582762.0, float 12582762.0>
  %le_hi = fcmp ole <4 x float> %t1, <float 12583040.0, float 12583040.0, float 12583040.0, float 12583040.0>
  %t_sh = select <4 x i1> %le_hi, <4 x float> %t1, <4 x float> <float 12583040.0, float 12583040.0, float 12583040.0, float 12583040.0>
  %kf = fsub <4 x float> %t_sh, <float 12582912.0, float 12582912.0, float 12582912.0, float 12582912.0>
  %nkf = fneg <4 x float> %kf
  %r0 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %nkf, <4 x float> <float 0x3FE62E4000000000, float 0x3FE62E4000000000, float 0x3FE62E4000000000, float 0x3FE62E4000000000>, <4 x float> %x)
  %r = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %nkf, <4 x float> <float 0x3EB7F7D1C0000000, float 0x3EB7F7D1C0000000, float 0x3EB7F7D1C0000000, float 0x3EB7F7D1C0000000>, <4 x float> %r0)
  %r2 = fmul <4 x float> %r, %r
  %q01 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0x3FC55547C0000000, float 0x3FC55547C0000000, float 0x3FC55547C0000000, float 0x3FC55547C0000000>, <4 x float> %r, <4 x float> <float 0.5, float 0.5, float 0.5, float 0.5>)
  %q23 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0x3F8123D860000000, float 0x3F8123D860000000, float 0x3F8123D860000000, float 0x3F8123D860000000>, <4 x float> %r, <4 x float> <float 0x3FA5554700000000, float 0x3FA5554700000000, float 0x3FA5554700000000, float 0x3FA5554700000000>)
  %q24 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0x3F56DA75C0000000, float 0x3F56DA75C0000000, float 0x3F56DA75C0000000, float 0x3F56DA75C0000000>, <4 x float> %r2, <4 x float> %q23)
  %q = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %q24, <4 x float> %r2, <4 x float> %q01)
  %tail = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %q, <4 x float> %r2, <4 x float> %r)
  %p = fadd <4 x float> <float 1.0, float 1.0, float 1.0, float 1.0>, %tail
  ; Branchless split scaling 2^k1 * 2^k2 handles both subnormal outputs and k=128 cleanly
  %tb = bitcast <4 x float> %t_sh to <4 x i32>
  %k = sub <4 x i32> %tb, <i32 1262485504, i32 1262485504, i32 1262485504, i32 1262485504>
  %k1 = ashr <4 x i32> %k, <i32 1, i32 1, i32 1, i32 1>
  %k2 = sub <4 x i32> %k, %k1
  %e1 = add <4 x i32> %k1, <i32 127, i32 127, i32 127, i32 127>
  %e2 = add <4 x i32> %k2, <i32 127, i32 127, i32 127, i32 127>
  %sh1 = shl <4 x i32> %e1, <i32 23, i32 23, i32 23, i32 23>
  %sh2 = shl <4 x i32> %e2, <i32 23, i32 23, i32 23, i32 23>
  %s1 = bitcast <4 x i32> %sh1 to <4 x float>
  %s2 = bitcast <4 x i32> %sh2 to <4 x float>
  %ps1 = fmul <4 x float> %p, %s1
  %res0 = fmul <4 x float> %ps1, %s2
  %res1 = select <4 x i1> %is_udf, <4 x float> zeroinitializer, <4 x float> %res0
  %res2 = select <4 x i1> %is_ovf, <4 x float> <float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000>, <4 x float> %res1
  %res = select <4 x i1> %is_nan, <4 x float> %x, <4 x float> %res2
  ret <4 x float> %res
}

; Branchless accurate <4 x float> log (<= 1 ULP across full range including subnormals)
define dso_local <4 x float> @lml_log4f(<4 x float> %x) nounwind memory(none) {
entry:
  %is_z = fcmp oeq <4 x float> %x, zeroinitializer
  %is_bad = fcmp ult <4 x float> %x, zeroinitializer ; < 0 or NaN
  %is_inf = fcmp oeq <4 x float> %x, <float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000>
  %is_sub = fcmp olt <4 x float> %x, <float 0x3810000000000000, float 0x3810000000000000, float 0x3810000000000000, float 0x3810000000000000>
  %xs = fmul <4 x float> %x, <float 16777216.0, float 16777216.0, float 16777216.0, float 16777216.0>
  %xv = select <4 x i1> %is_sub, <4 x float> %xs, <4 x float> %x
  %ebias = select <4 x i1> %is_sub, <4 x i32> <i32 -151, i32 -151, i32 -151, i32 -151>, <4 x i32> <i32 -127, i32 -127, i32 -127, i32 -127>
  %bits = bitcast <4 x float> %xv to <4 x i32>
  %exp_u = lshr <4 x i32> %bits, <i32 23, i32 23, i32 23, i32 23>
  %e0 = add <4 x i32> %exp_u, %ebias
  %mant = and <4 x i32> %bits, <i32 8388607, i32 8388607, i32 8388607, i32 8388607>
  %mb0 = or <4 x i32> %mant, <i32 1065353216, i32 1065353216, i32 1065353216, i32 1065353216>
  %ge_sq2 = icmp uge <4 x i32> %mb0, <i32 1068827891, i32 1068827891, i32 1068827891, i32 1068827891>
  %e1 = add <4 x i32> %e0, <i32 1, i32 1, i32 1, i32 1>
  %e = select <4 x i1> %ge_sq2, <4 x i32> %e1, <4 x i32> %e0
  %mb1 = sub <4 x i32> %mb0, <i32 8388608, i32 8388608, i32 8388608, i32 8388608>
  %mb = select <4 x i1> %ge_sq2, <4 x i32> %mb1, <4 x i32> %mb0
  %m = bitcast <4 x i32> %mb to <4 x float>
  %f = fsub <4 x float> %m, <float 1.0, float 1.0, float 1.0, float 1.0>
  %f2 = fmul <4 x float> %f, %f
  %f4 = fmul <4 x float> %f2, %f2
  %q0 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0xBFD0002280000000, float 0xBFD0002280000000, float 0xBFD0002280000000, float 0xBFD0002280000000>, <4 x float> %f, <4 x float> <float 0x3FD5555540000000, float 0x3FD5555540000000, float 0x3FD5555540000000, float 0x3FD5555540000000>)
  %q1 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0xBFC54720E0000000, float 0xBFC54720E0000000, float 0xBFC54720E0000000, float 0xBFC54720E0000000>, <4 x float> %f, <4 x float> <float 0x3FC999FF80000000, float 0x3FC999FF80000000, float 0x3FC999FF80000000, float 0x3FC999FF80000000>)
  %q2 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0xBFC0D877C0000000, float 0xBFC0D877C0000000, float 0xBFC0D877C0000000, float 0xBFC0D877C0000000>, <4 x float> %f, <4 x float> <float 0x3FC22DA9C0000000, float 0x3FC22DA9C0000000, float 0x3FC22DA9C0000000, float 0x3FC22DA9C0000000>)
  %q3 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0xBFB38AE420000000, float 0xBFB38AE420000000, float 0xBFB38AE420000000, float 0xBFB38AE420000000>, <4 x float> %f, <4 x float> <float 0x3FC055BB20000000, float 0x3FC055BB20000000, float 0x3FC055BB20000000, float 0x3FC055BB20000000>)
  %r0 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %q1, <4 x float> %f2, <4 x float> %q0)
  %r1 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %q3, <4 x float> %f2, <4 x float> %q2)
  %q = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %r1, <4 x float> %f4, <4 x float> %r0)
  %fq = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %f, <4 x float> %q, <4 x float> <float -0.5, float -0.5, float -0.5, float -0.5>)
  %p_tail = fmul <4 x float> %f2, %fq
  %ef = sitofp <4 x i32> %e to <4 x float>
  %lo_t = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %ef, <4 x float> <float 0x3EB7F7D1C0000000, float 0x3EB7F7D1C0000000, float 0x3EB7F7D1C0000000, float 0x3EB7F7D1C0000000>, <4 x float> %p_tail)
  %lm = fadd <4 x float> %f, %lo_t
  %res0 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %ef, <4 x float> <float 0x3FE62E4000000000, float 0x3FE62E4000000000, float 0x3FE62E4000000000, float 0x3FE62E4000000000>, <4 x float> %lm)
  %res1 = select <4 x i1> %is_inf, <4 x float> <float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000>, <4 x float> %res0
  %res2 = select <4 x i1> %is_bad, <4 x float> <float 0x7FF8000000000000, float 0x7FF8000000000000, float 0x7FF8000000000000, float 0x7FF8000000000000>, <4 x float> %res1
  %res = select <4 x i1> %is_z, <4 x float> <float 0xFFF0000000000000, float 0xFFF0000000000000, float 0xFFF0000000000000, float 0xFFF0000000000000>, <4 x float> %res2
  ret <4 x float> %res
}

; Fast positive-input <4 x float> log for shading / HairBxDF (deg-7 Estrin, max abs err <= 2.7e-6)
define dso_local <4 x float> @lml_fast_log4f(<4 x float> %x) nounwind memory(none) alwaysinline {
entry:
  %bits = bitcast <4 x float> %x to <4 x i32>
  %exp_u = lshr <4 x i32> %bits, <i32 23, i32 23, i32 23, i32 23>
  %e0 = sub <4 x i32> %exp_u, <i32 127, i32 127, i32 127, i32 127>
  %mant = and <4 x i32> %bits, <i32 8388607, i32 8388607, i32 8388607, i32 8388607>
  %mb0 = or <4 x i32> %mant, <i32 1065353216, i32 1065353216, i32 1065353216, i32 1065353216>
  %ge_sq2 = icmp uge <4 x i32> %mb0, <i32 1068827891, i32 1068827891, i32 1068827891, i32 1068827891>
  %e1 = add <4 x i32> %e0, <i32 1, i32 1, i32 1, i32 1>
  %e = select <4 x i1> %ge_sq2, <4 x i32> %e1, <4 x i32> %e0
  %mb1 = sub <4 x i32> %mb0, <i32 8388608, i32 8388608, i32 8388608, i32 8388608>
  %mb = select <4 x i1> %ge_sq2, <4 x i32> %mb1, <4 x i32> %mb0
  %m = bitcast <4 x i32> %mb to <4 x float>
  %f = fsub <4 x float> %m, <float 1.0, float 1.0, float 1.0, float 1.0>
  %f2 = fmul <4 x float> %f, %f
  %f4 = fmul <4 x float> %f2, %f2
  %q01 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0xBFCFF0CF20000000, float 0xBFCFF0CF20000000, float 0xBFCFF0CF20000000, float 0xBFCFF0CF20000000>, <4 x float> %f, <4 x float> <float 0x3FD5550140000000, float 0x3FD5550140000000, float 0x3FD5550140000000, float 0x3FD5550140000000>)
  %q23 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0xBFC775FB60000000, float 0xBFC775FB60000000, float 0xBFC775FB60000000, float 0xBFC775FB60000000>, <4 x float> %f, <4 x float> <float 0x3FC9D83960000000, float 0x3FC9D83960000000, float 0x3FC9D83960000000, float 0x3FC9D83960000000>)
  %q03 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %q23, <4 x float> %f2, <4 x float> %q01)
  %q = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0x3FC090A5A0000000, float 0x3FC090A5A0000000, float 0x3FC090A5A0000000, float 0x3FC090A5A0000000>, <4 x float> %f4, <4 x float> %q03)
  %fq = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %f, <4 x float> %q, <4 x float> <float -0.5, float -0.5, float -0.5, float -0.5>)
  %lm = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %f2, <4 x float> %fq, <4 x float> %f)
  %ef = sitofp <4 x i32> %e to <4 x float>
  %res = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %ef, <4 x float> <float 0x3FE62E4300000000, float 0x3FE62E4300000000, float 0x3FE62E4300000000, float 0x3FE62E4300000000>, <4 x float> %lm)
  ret <4 x float> %res
}

; Branchless positive-base <4 x float> pow via table-free <4 x double> exp2(y * log2(x)) (<= 0.52 ULP)
define dso_local <4 x float> @lml_pow4f(<4 x float> %x, <4 x float> %y) nounwind memory(none) {
entry:
  %is_y0 = fcmp oeq <4 x float> %y, zeroinitializer
  %is_x1 = fcmp oeq <4 x float> %x, <float 1.0, float 1.0, float 1.0, float 1.0>
  %is_ret1 = or <4 x i1> %is_y0, %is_x1
  %nan_x = fcmp uno <4 x float> %x, %x
  %nan_y = fcmp uno <4 x float> %y, %y
  %neg_x = fcmp olt <4 x float> %x, zeroinitializer
  %bad0 = or <4 x i1> %nan_x, %nan_y
  %is_bad = or <4 x i1> %bad0, %neg_x
  %is_x0 = fcmp oeq <4 x float> %x, zeroinitializer
  %is_xinf = fcmp oeq <4 x float> %x, <float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000>
  %x_sp0 = or <4 x i1> %is_bad, %is_x0
  %x_sp = or <4 x i1> %x_sp0, %is_xinf
  %x_safe = select <4 x i1> %x_sp, <4 x float> <float 1.0, float 1.0, float 1.0, float 1.0>, <4 x float> %x
  %is_sub = fcmp olt <4 x float> %x_safe, <float 0x3810000000000000, float 0x3810000000000000, float 0x3810000000000000, float 0x3810000000000000>
  %xs = fmul <4 x float> %x_safe, <float 16777216.0, float 16777216.0, float 16777216.0, float 16777216.0>
  %xv = select <4 x i1> %is_sub, <4 x float> %xs, <4 x float> %x_safe
  %ebias = select <4 x i1> %is_sub, <4 x i32> <i32 -151, i32 -151, i32 -151, i32 -151>, <4 x i32> <i32 -127, i32 -127, i32 -127, i32 -127>
  %bits = bitcast <4 x float> %xv to <4 x i32>
  %exp_u = lshr <4 x i32> %bits, <i32 23, i32 23, i32 23, i32 23>
  %e0 = add <4 x i32> %exp_u, %ebias
  %mant = and <4 x i32> %bits, <i32 8388607, i32 8388607, i32 8388607, i32 8388607>
  %mb0 = or <4 x i32> %mant, <i32 1065353216, i32 1065353216, i32 1065353216, i32 1065353216>
  %ge_sq2 = icmp uge <4 x i32> %mb0, <i32 1068827891, i32 1068827891, i32 1068827891, i32 1068827891>
  %e1 = add <4 x i32> %e0, <i32 1, i32 1, i32 1, i32 1>
  %e = select <4 x i1> %ge_sq2, <4 x i32> %e1, <4 x i32> %e0
  %mb1 = sub <4 x i32> %mb0, <i32 8388608, i32 8388608, i32 8388608, i32 8388608>
  %mb = select <4 x i1> %ge_sq2, <4 x i32> %mb1, <4 x i32> %mb0
  %mf = bitcast <4 x i32> %mb to <4 x float>
  ; Table-free <4 x double> log2(m) via s = (m - 1) / (m + 1), deg-11 Estrin (err <= 1.4e-14)
  %md = fpext <4 x float> %mf to <4 x double>
  %ed = sitofp <4 x i32> %e to <4 x double>
  %yd = fpext <4 x float> %y to <4 x double>
  %num = fsub <4 x double> %md, <double 1.0, double 1.0, double 1.0, double 1.0>
  %den = fadd <4 x double> %md, <double 1.0, double 1.0, double 1.0, double 1.0>
  %s = fdiv <4 x double> %num, %den
  %z = fmul <4 x double> %s, %s
  %z2 = fmul <4 x double> %z, %z
  %z4 = fmul <4 x double> %z2, %z2
  %l01 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> <double 0x3FEEC709DC53DA0C, double 0x3FEEC709DC53DA0C, double 0x3FEEC709DC53DA0C, double 0x3FEEC709DC53DA0C>, <4 x double> %z, <4 x double> <double 0x40071547652B8250, double 0x40071547652B8250, double 0x40071547652B8250, double 0x40071547652B8250>)
  %l23 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> <double 0x3FDA61A2FB2F6481, double 0x3FDA61A2FB2F6481, double 0x3FDA61A2FB2F6481, double 0x3FDA61A2FB2F6481>, <4 x double> %z, <4 x double> <double 0x3FE2776C291FB2C3, double 0x3FE2776C291FB2C3, double 0x3FE2776C291FB2C3, double 0x3FE2776C291FB2C3>)
  %l45 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> <double 0x3FD21B2ADC995666, double 0x3FD21B2ADC995666, double 0x3FD21B2ADC995666, double 0x3FD21B2ADC995666>, <4 x double> %z, <4 x double> <double 0x3FD479533EBCC38D, double 0x3FD479533EBCC38D, double 0x3FD479533EBCC38D, double 0x3FD479533EBCC38D>)
  %l03 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %l23, <4 x double> %z2, <4 x double> %l01)
  %lp = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %l45, <4 x double> %z4, <4 x double> %l03)
  %l2x = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %s, <4 x double> %lp, <4 x double> %ed)
  %p = fmul <4 x double> %yd, %l2x
  %p_ovf = fcmp oge <4 x double> %p, <double 128.0, double 128.0, double 128.0, double 128.0>
  %p_udf = fcmp ole <4 x double> %p, <double -150.0, double -150.0, double -150.0, double -150.0>
  ; Ordered clamp p into [-150.0, 128.0]
  %p_ge = fcmp oge <4 x double> %p, <double -150.0, double -150.0, double -150.0, double -150.0>
  %pc0 = select <4 x i1> %p_ge, <4 x double> %p, <4 x double> <double -150.0, double -150.0, double -150.0, double -150.0>
  %p_le = fcmp ole <4 x double> %pc0, <double 128.0, double 128.0, double 128.0, double 128.0>
  %pc = select <4 x i1> %p_le, <4 x double> %pc0, <4 x double> <double 128.0, double 128.0, double 128.0, double 128.0>
  ; Table-free <4 x double> exp2(pc), deg-9 Estrin on [-0.5, 0.5] (err <= 2.7e-14)
  %p_sh = fadd <4 x double> %pc, <double 6755399441055744.0, double 6755399441055744.0, double 6755399441055744.0, double 6755399441055744.0>
  %kd = fsub <4 x double> %p_sh, <double 6755399441055744.0, double 6755399441055744.0, double 6755399441055744.0, double 6755399441055744.0>
  %f = fsub <4 x double> %pc, %kd
  %f2 = fmul <4 x double> %f, %f
  %f4 = fmul <4 x double> %f2, %f2
  %f8 = fmul <4 x double> %f4, %f4
  %e01 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> <double 0x3FCEBFBDFF823CE7, double 0x3FCEBFBDFF823CE7, double 0x3FCEBFBDFF823CE7, double 0x3FCEBFBDFF823CE7>, <4 x double> %f, <4 x double> <double 0x3FE62E42FEFA39FF, double 0x3FE62E42FEFA39FF, double 0x3FE62E42FEFA39FF, double 0x3FE62E42FEFA39FF>)
  %e23 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> <double 0x3F83B2AB7181C296, double 0x3F83B2AB7181C296, double 0x3F83B2AB7181C296, double 0x3F83B2AB7181C296>, <4 x double> %f, <4 x double> <double 0x3FAC6B08D70403D5, double 0x3FAC6B08D70403D5, double 0x3FAC6B08D70403D5, double 0x3FAC6B08D70403D5>)
  %e45 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> <double 0x3F24308AC84427AB, double 0x3F24308AC84427AB, double 0x3F24308AC84427AB, double 0x3F24308AC84427AB>, <4 x double> %f, <4 x double> <double 0x3F55D87FE9A22225, double 0x3F55D87FE9A22225, double 0x3F55D87FE9A22225, double 0x3F55D87FE9A22225>)
  %e67 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> <double 0x3EB63D137D1FB742, double 0x3EB63D137D1FB742, double 0x3EB63D137D1FB742, double 0x3EB63D137D1FB742>, <4 x double> %f, <4 x double> <double 0x3EEFFCB57D6B1AA4, double 0x3EEFFCB57D6B1AA4, double 0x3EEFFCB57D6B1AA4, double 0x3EEFFCB57D6B1AA4>)
  %e03 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %e23, <4 x double> %f2, <4 x double> %e01)
  %e47 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %e67, <4 x double> %f2, <4 x double> %e45)
  %e07 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %e47, <4 x double> %f4, <4 x double> %e03)
  %ep = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> <double 0x3E7B675BFC6137D6, double 0x3E7B675BFC6137D6, double 0x3E7B675BFC6137D6, double 0x3E7B675BFC6137D6>, <4 x double> %f8, <4 x double> %e07)
  %poly = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %f, <4 x double> %ep, <4 x double> <double 1.0, double 1.0, double 1.0, double 1.0>)
  %pb = bitcast <4 x double> %p_sh to <4 x i64>
  %k32 = trunc <4 x i64> %pb to <4 x i32>
  %k64 = sext <4 x i32> %k32 to <4 x i64>
  %eb64 = add <4 x i64> %k64, <i64 1023, i64 1023, i64 1023, i64 1023>
  %sc_b = shl <4 x i64> %eb64, <i64 52, i64 52, i64 52, i64 52>
  %sc = bitcast <4 x i64> %sc_b to <4 x double>
  %res_d = fmul <4 x double> %poly, %sc
  %res0 = fptrunc <4 x double> %res_d to <4 x float>
  %res1 = select <4 x i1> %p_udf, <4 x float> zeroinitializer, <4 x float> %res0
  %res2 = select <4 x i1> %p_ovf, <4 x float> <float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000>, <4 x float> %res1
  %y_lt0 = fcmp olt <4 x float> %y, zeroinitializer
  %x0_val = select <4 x i1> %y_lt0, <4 x float> <float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000>, <4 x float> zeroinitializer
  %res3 = select <4 x i1> %is_x0, <4 x float> %x0_val, <4 x float> %res2
  %xinf_val = select <4 x i1> %y_lt0, <4 x float> zeroinitializer, <4 x float> <float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000, float 0x7FF0000000000000>
  %res4 = select <4 x i1> %is_xinf, <4 x float> %xinf_val, <4 x float> %res3
  %res5 = select <4 x i1> %is_bad, <4 x float> <float 0x7FF8000000000000, float 0x7FF8000000000000, float 0x7FF8000000000000, float 0x7FF8000000000000>, <4 x float> %res4
  %res = select <4 x i1> %is_ret1, <4 x float> <float 1.0, float 1.0, float 1.0, float 1.0>, <4 x float> %res5
  ret <4 x float> %res
}

; Branchless 4-wide sin/cos (<= 1 ULP for |x| < 8192, scalar Payne-Hanek fallback for huge/NaN)
define dso_local void @lml_sincos4f(<4 x float> %x, ptr captures(none) %out_sin4, ptr captures(none) %out_cos4) nounwind memory(argmem: write) {
entry:
  %s_arr = alloca [4 x float], align 16
  %c_arr = alloca [4 x float], align 16
  %ax = call <4 x float> @llvm.fabs.v4f32(<4 x float> %x)
  %big = fcmp uge <4 x float> %ax, <float 8192.0, float 8192.0, float 8192.0, float 8192.0>
  %b0 = extractelement <4 x i1> %big, i32 0
  %b1 = extractelement <4 x i1> %big, i32 1
  %b2 = extractelement <4 x i1> %big, i32 2
  %b3 = extractelement <4 x i1> %big, i32 3
  %b01 = or i1 %b0, %b1
  %b23 = or i1 %b2, %b3
  %any_big = or i1 %b01, %b23
  br i1 %any_big, label %fallback, label %fast
fast:
  %xd = fpext <4 x float> %x to <4 x double>
  %k0 = fmul <4 x double> %xd, <double 0x3FE45F306DC9C883, double 0x3FE45F306DC9C883, double 0x3FE45F306DC9C883, double 0x3FE45F306DC9C883>
  %t_sh = fadd <4 x double> %k0, <double 6755399441055744.0, double 6755399441055744.0, double 6755399441055744.0, double 6755399441055744.0>
  %kd = fsub <4 x double> %t_sh, <double 6755399441055744.0, double 6755399441055744.0, double 6755399441055744.0, double 6755399441055744.0>
  %nkd = fneg <4 x double> %kd
  %rd0 = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %nkd, <4 x double> <double 0x3FF921FB54400000, double 0x3FF921FB54400000, double 0x3FF921FB54400000, double 0x3FF921FB54400000>, <4 x double> %xd)
  %rd = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %nkd, <4 x double> <double 0x3DD0B4611A626331, double 0x3DD0B4611A626331, double 0x3DD0B4611A626331, double 0x3DD0B4611A626331>, <4 x double> %rd0)
  %r = fptrunc <4 x double> %rd to <4 x float>
  %r2 = fmul <4 x float> %r, %r
  %r4 = fmul <4 x float> %r2, %r2
  ; Parallel 2-stage Estrin for sin(r) and cos(r) in <4 x float>
  %sp0 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0x3F811110E0000000, float 0x3F811110E0000000, float 0x3F811110E0000000, float 0x3F811110E0000000>, <4 x float> %r2, <4 x float> <float 0xBFC5555560000000, float 0xBFC5555560000000, float 0xBFC5555560000000, float 0xBFC5555560000000>)
  %sp1 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0x3EC6DBE4A0000000, float 0x3EC6DBE4A0000000, float 0x3EC6DBE4A0000000, float 0x3EC6DBE4A0000000>, <4 x float> %r2, <4 x float> <float 0xBF2A013A80000000, float 0xBF2A013A80000000, float 0xBF2A013A80000000, float 0xBF2A013A80000000>)
  %sp = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %sp1, <4 x float> %r4, <4 x float> %sp0)
  %r3 = fmul <4 x float> %r, %r2
  %sv0 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %r3, <4 x float> %sp, <4 x float> %r)
  ; Preserve exact -0.0 and tiny subnormals on sin
  %tiny = fcmp olt <4 x float> %ax, <float 0x3F30000000000000, float 0x3F30000000000000, float 0x3F30000000000000, float 0x3F30000000000000>
  %sv = select <4 x i1> %tiny, <4 x float> %x, <4 x float> %sv0
  %cp0 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0x3FA55554C0000000, float 0x3FA55554C0000000, float 0x3FA55554C0000000, float 0x3FA55554C0000000>, <4 x float> %r2, <4 x float> <float -0.5, float -0.5, float -0.5, float -0.5>)
  %cp1 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> <float 0x3EF9A6F980000000, float 0x3EF9A6F980000000, float 0x3EF9A6F980000000, float 0x3EF9A6F980000000>, <4 x float> %r2, <4 x float> <float 0xBF56C0E0A0000000, float 0xBF56C0E0A0000000, float 0xBF56C0E0A0000000, float 0xBF56C0E0A0000000>)
  %cp = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %cp1, <4 x float> %r4, <4 x float> %cp0)
  %cv = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %r2, <4 x float> %cp, <4 x float> <float 1.0, float 1.0, float 1.0, float 1.0>)
  ; Branchless 4-lane quadrant select & XOR sign flip
  %tb64 = bitcast <4 x double> %t_sh to <4 x i64>
  %k = trunc <4 x i64> %tb64 to <4 x i32>
  %odd_i = and <4 x i32> %k, <i32 1, i32 1, i32 1, i32 1>
  %s_odd = icmp ne <4 x i32> %odd_i, zeroinitializer
  %smag = select <4 x i1> %s_odd, <4 x float> %cv, <4 x float> %sv
  %cmag = select <4 x i1> %s_odd, <4 x float> %sv, <4 x float> %cv
  %sm_b = bitcast <4 x float> %smag to <4 x i32>
  %cm_b = bitcast <4 x float> %cmag to <4 x i32>
  %s_sh = shl <4 x i32> %k, <i32 30, i32 30, i32 30, i32 30>
  %s_sgn = and <4 x i32> %s_sh, <i32 -2147483648, i32 -2147483648, i32 -2147483648, i32 -2147483648>
  %kp1 = add <4 x i32> %k, <i32 1, i32 1, i32 1, i32 1>
  %c_sh = shl <4 x i32> %kp1, <i32 30, i32 30, i32 30, i32 30>
  %c_sgn = and <4 x i32> %c_sh, <i32 -2147483648, i32 -2147483648, i32 -2147483648, i32 -2147483648>
  %sr_b = xor <4 x i32> %sm_b, %s_sgn
  %cr_b = xor <4 x i32> %cm_b, %c_sgn
  %sres = bitcast <4 x i32> %sr_b to <4 x float>
  %cres = bitcast <4 x i32> %cr_b to <4 x float>
  store <4 x float> %sres, ptr %out_sin4, align 4
  store <4 x float> %cres, ptr %out_cos4, align 4
  ret void
fallback:
  %x0 = extractelement <4 x float> %x, i32 0
  %x1 = extractelement <4 x float> %x, i32 1
  %x2 = extractelement <4 x float> %x, i32 2
  %x3 = extractelement <4 x float> %x, i32 3
  %s0 = getelementptr [4 x float], ptr %s_arr, i64 0, i64 0
  %c0 = getelementptr [4 x float], ptr %c_arr, i64 0, i64 0
  call void @lml_sincosf(float %x0, ptr %s0, ptr %c0)
  %s1 = getelementptr [4 x float], ptr %s_arr, i64 0, i64 1
  %c1 = getelementptr [4 x float], ptr %c_arr, i64 0, i64 1
  call void @lml_sincosf(float %x1, ptr %s1, ptr %c1)
  %s2 = getelementptr [4 x float], ptr %s_arr, i64 0, i64 2
  %c2 = getelementptr [4 x float], ptr %c_arr, i64 0, i64 2
  call void @lml_sincosf(float %x2, ptr %s2, ptr %c2)
  %s3 = getelementptr [4 x float], ptr %s_arr, i64 0, i64 3
  %c3 = getelementptr [4 x float], ptr %c_arr, i64 0, i64 3
  call void @lml_sincosf(float %x3, ptr %s3, ptr %c3)
  %sv_fb = load <4 x float>, ptr %s_arr, align 16
  %cv_fb = load <4 x float>, ptr %c_arr, align 16
  store <4 x float> %sv_fb, ptr %out_sin4, align 4
  store <4 x float> %cv_fb, ptr %out_cos4, align 4
  ret void
}
