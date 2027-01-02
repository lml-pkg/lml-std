; lml/math (float_bits.ll) -- Portable Zero-CRT IEEE-754 half (binary16) <-> f32,
; NextFloatUp/Down, exact products, safe trig, quadratic solver, FindInterval,
; and sRGB <-> linear transfer functions.

declare i1 @llvm.is.fpclass.f32(float, i32 immarg)
declare i1 @llvm.is.fpclass.f64(double, i32 immarg)
declare float @llvm.sqrt.f32(float)
declare double @llvm.sqrt.f64(double)
declare double @llvm.fabs.f64(double)
declare double @llvm.copysign.f64(double, double)
declare float @llvm.fmuladd.f32(float, float, float)
declare i32 @llvm.ctlz.i32(i32, i1)
declare float @lml_powf(float, float)
declare float @lml_asinf(float)
declare float @lml_acosf(float)
declare double @lml_asin(double)
declare double @lml_acos(double)

; ============================================================================
; IEEE-754 binary16 (Half) <-> binary32 (float) branchless/low-branch exact conversion
; ============================================================================

; API: Decode binary16 bits including subnormals, signed zeros, infinities and NaNs into a float.
define dso_local float @lml_half_to_f32(i16 %h) nounwind memory(none) {
entry:
  ; Single fast guard for normal half values [0x0400, 0x7BFF] (4 int ops + movd);
  ; branchless pure-GPR ctlz path for zero, all 2,046 subnormals, +-Inf, and NaNs.
  %h32 = zext i16 %h to i32
  %sgn = and i32 %h32, 32768 ; 0x8000
  %sgn_f = shl i32 %sgn, 16
  %em = and i32 %h32, 32767 ; 0x7FFF (exp << 10 | mant)
  %sh = shl i32 %em, 13
  %base = add i32 %sh, 939524096 ; + 0x38000000 = (127 - 15) << 23
  %u = sub i32 %em, 1024 ; - 0x0400
  %is_special = icmp uge i32 %u, 30720 ; >= 0x7C00 - 0x0400
  br i1 %is_special, label %special, label %norm
norm:
  %out_n = or i32 %sgn_f, %base
  %res_n = bitcast i32 %out_n to float
  ret float %res_n
special:
  ; Inf/NaN (em >= 0x7C00): base + 0x38000000 = 0x7F800000 | (mant << 13)
  %inf_b = add i32 %base, 939524096
  ; Zero / subnormal (em < 0x0400): shift leading 1 to bit 23 via ctlz, add (133 - lz) << 23
  %is_z = icmp eq i32 %em, 0
  %em_nz = select i1 %is_z, i32 1, i32 %em
  %lz = call i32 @llvm.ctlz.i32(i32 %em_nz, i1 true) ; in [17, 31] -> sh_s in [9, 23]
  %sh_s = sub i32 %lz, 8
  %m_norm = shl i32 %em, %sh_s
  %e_sub = sub i32 133, %lz
  %e_sub_sh = shl i32 %e_sub, 23
  %sub_nz = add i32 %m_norm, %e_sub_sh
  %sub_b = select i1 %is_z, i32 0, i32 %sub_nz
  %is_sub = icmp ult i32 %em, 1024
  %mag = select i1 %is_sub, i32 %sub_b, i32 %inf_b
  %out_s = or i32 %sgn_f, %mag
  %res_s = bitcast i32 %out_s to float
  ret float %res_s
}

; API: Round to binary16 bits including signed zeros and subnormals; overflow can produce infinity.
define dso_local i16 @lml_f32_to_half(float %f) nounwind memory(none) {
entry:
  %b = bitcast float %f to i32
  %sgn = lshr i32 %b, 16
  %sgn_h = and i32 %sgn, 32768 ; 0x8000
  %abs = and i32 %b, 2147483647 ; 0x7FFFFFFF
  ; Single fast guard: normal half range [0x38800000, 0x477FEFFF] (99%+ of finite inputs)
  %unbiased = sub i32 %abs, 939524096 ; - 0x38000000
  %u = sub i32 %abs, 947912704 ; - 0x38800000
  %is_special = icmp uge i32 %u, 251654144 ; >= 0x477FF000 - 0x38800000
  br i1 %is_special, label %special, label %norm
norm:
  %lsb = lshr i32 %unbiased, 13
  %lsb1 = and i32 %lsb, 1
  %bias = add i32 4095, %lsb1 ; 0x0FFF + lsb
  %rounded = add i32 %unbiased, %bias
  %norm_h = lshr i32 %rounded, 13
  %rn32 = or i32 %sgn_h, %norm_h
  %rn = trunc i32 %rn32 to i16
  ret i16 %rn
special:
  ; Branchless exact handling of subnormals, underflow, overflow, +-Inf, and NaN
  %is_sub = icmp ult i32 %abs, 947912704 ; < 0x38800000 (2^-14)
  %ge_min = icmp uge i32 %abs, 855638016 ; >= 0x33000000 (2^-25)
  %in_sub = and i1 %is_sub, %ge_min
  %sub_in_b = select i1 %in_sub, i32 %abs, i32 0
  %sub_in_f = bitcast i32 %sub_in_b to float
  %sub_sum = fadd float %sub_in_f, 0.5 ; exact IEEE-754 RNE at ULP = 2^-24
  %sub_sum_b = bitcast float %sub_sum to i32
  %sub_h = sub i32 %sub_sum_b, 1056964608 ; - 0x3F000000
  %is_nan = icmp ugt i32 %abs, 2139095040 ; > 0x7F800000
  %mant_raw = and i32 %abs, 8388607
  %mant_sh = lshr i32 %mant_raw, 13
  %nan_h = or i32 %mant_sh, 32256 ; 0x7E00 (0x7C00 | quiet bit 0x0200)
  %h0 = select i1 %is_sub, i32 %sub_h, i32 31744 ; subnormal/0 or overflow/Inf 0x7C00
  %h1 = select i1 %is_nan, i32 %nan_h, i32 %h0
  %rs32 = or i32 %sgn_h, %h1
  %rs = trunc i32 %rs32 to i16
  ret i16 %rs
}

; ============================================================================
; NextFloatUp / NextFloatDown / Lerp / Safe Math / Exact Products
; ============================================================================

; API: Step toward positive infinity by one FP32 value. Either signed zero steps to the smallest positive subnormal.
define dso_local float @lml_next_float_up(float %v_in) nounwind memory(none) {
entry:
  %is_pinf = fcmp oeq float %v_in, f0x7F800000
  %is_nan = fcmp uno float %v_in, %v_in
  %pass = or i1 %is_pinf, %is_nan
  br i1 %pass, label %ret_v, label %step
ret_v:
  ret float %v_in
step:
  %is_z = fcmp oeq float %v_in, 0.0
  %v = select i1 %is_z, float 0.0, float %v_in
  %ui = bitcast float %v to i32
  %ge0 = fcmp oge float %v, 0.0
  %inc = add i32 %ui, 1
  %dec = sub i32 %ui, 1
  %nui = select i1 %ge0, i32 %inc, i32 %dec
  %res = bitcast i32 %nui to float
  ret float %res
}

; API: Step toward negative infinity by one FP32 value. Either signed zero steps to the smallest negative subnormal.
define dso_local float @lml_next_float_down(float %v_in) nounwind memory(none) {
entry:
  %is_ninf = fcmp oeq float %v_in, f0xFF800000
  %is_nan = fcmp uno float %v_in, %v_in
  %pass = or i1 %is_ninf, %is_nan
  br i1 %pass, label %ret_v, label %step
ret_v:
  ret float %v_in
step:
  %is_z = fcmp oeq float %v_in, 0.0
  %v = select i1 %is_z, float -0.0, float %v_in
  %ui = bitcast float %v to i32
  %gt0 = fcmp ogt float %v, 0.0
  %dec = sub i32 %ui, 1
  %inc = add i32 %ui, 1
  %nui = select i1 %gt0, i32 %dec, i32 %inc
  %res = bitcast i32 %nui to float
  ret float %res
}

; Retain the error of each addition for the final binary32 rounding.
define internal float @lerp_refine_f32(double %td, double %ad, double %bd) noinline nounwind memory(none) {
entry:
  %tb = fmul double %td, %bd
  %ta = fmul double %td, %ad
  %nta = fneg double %ta
  %terms = call { double, double } @two_sum_f64(double %tb, double %nta)
  %step = extractvalue { double, double } %terms, 0
  %te = extractvalue { double, double } %terms, 1
  %sum = call { double, double } @two_sum_f64(double %ad, double %step)
  %hi = extractvalue { double, double } %sum, 0
  %se = extractvalue { double, double } %sum, 1
  %lo = fadd double %te, %se
  %special = fcmp uno double %lo, %lo
  br i1 %special, label %nonfinite, label %finite
finite:
  %rounded = call float @round_products(double %hi, double %lo)
  ret float %rounded
nonfinite:
  ; Preserve the original IEEE behavior for nonfinite inputs.
  %d = fsub double %bd, %ad
  %delta = fmul double %td, %d
  %linear = fadd double %ad, %delta
  %u = fsub double 1.0, %td
  %left = fmul double %u, %ad
  %weighted = fadd double %left, %tb
  %an = fcmp olt double %ad, 0.0
  %bn = fcmp olt double %bd, 0.0
  %cross = xor i1 %an, %bn
  %v = select i1 %cross, double %weighted, double %linear
  %fallback = fptrunc double %v to float
  ret float %fallback
}

; API: Interpolate from a at t=0 to b at t=1. Values outside [0,1] extrapolate.
define dso_local float @lml_lerpf(float %t, float %a, float %b) nounwind memory(none) {
entry:
  %nan_ab = fcmp uno float %a, %b
  %nan_t = fcmp uno float %t, %t
  %any_nan = or i1 %nan_ab, %nan_t
  %not_nan = xor i1 %any_nan, true
  %zero = fcmp oeq float %t, 0.0
  %one0 = fcmp oeq float %t, 1.0
  %equal = fcmp oeq float %a, %b
  %use_a0 = or i1 %zero, %equal
  %use_a = and i1 %use_a0, %not_nan
  %one = and i1 %one0, %not_nan
  %td = fpext float %t to double
  %ad = fpext float %a to double
  %bd = fpext float %b to double
  ; The widened products are exact. Only the two additions can
  ; move the result across a binary32 rounding midpoint.
  %tb = fmul double %td, %bd
  %ta = fmul double %td, %ad
  %step = fsub double %tb, %ta
  %hi = fadd double %ad, %step
  %ah = call double @llvm.fabs.f64(double %hi)
  %aa = call double @llvm.fabs.f64(double %ad)
  ; Test the rounding interval without converting both endpoints.
  ; For |a| <= 2^15 |hi|, |step| < 2^16 |hi|. Half an ulp of
  ; step plus half an ulp of hi fits within 2^16 ulps of hi.
  %threshold = fmul double %aa, f0x3F00000000000000
  %tiny = fcmp olt double %ah, f0x3810000000000000 ; 2^-126
  %cancel = fcmp olt double %ah, %threshold
  %small = or i1 %tiny, %cancel
  ; Each normal binary32 midpoint has low 29 bits equal to 2^28.
  ; Test its distance modulo 2^29, covering the overflow tie too.
  %bits = bitcast double %hi to i64
  %low = trunc i64 %bits to i32
  %offset = add i32 %low, -268369920 ; 2^16 - 2^28
  %phase = and i32 %offset, 536870911
  %near = icmp ule i32 %phase, 131072
  %risk = or i1 %small, %near
  %special = fcmp uge double %ah, +inf
  %slow = or i1 %risk, %special
  br i1 %slow, label %check, label %ordinary
ordinary:
  %plain = fptrunc double %hi to float
  br label %done
check:
  %rounded = call float @lerp_refine_f32(double %td, double %ad, double %bd)
  br label %done
done:
  %f = phi float [ %plain, %ordinary ], [ %rounded, %check ]
  %a_or_f = select i1 %use_a, float %a, float %f
  %r = select i1 %one, float %b, float %a_or_f
  ret float %r
}

; API: Clamp negative input to zero before square root. NaN propagates.
define dso_local float @lml_safe_sqrtf(float %x) nounwind memory(none) {
entry:
  %neg = fcmp olt float %x, 0.0
  %cx = select i1 %neg, float 0.0, float %x
  %r = call float @llvm.sqrt.f32(float %cx)
  ret float %r
}

; API: Clamp to [-1,1] before arcsine. Returns radians.
define dso_local float @lml_safe_asinf(float %x) nounwind memory(none) {
entry:
  %lt = fcmp olt float %x, -1.0
  %x0 = select i1 %lt, float -1.0, float %x
  %gt = fcmp ogt float %x0, 1.0
  %xc = select i1 %gt, float 1.0, float %x0
  %r = call float @lml_asinf(float %xc)
  ret float %r
}

; API: Clamp to [-1,1] before arccosine. Returns radians.
define dso_local float @lml_safe_acosf(float %x) nounwind memory(none) {
entry:
  %lt = fcmp olt float %x, -1.0
  %x0 = select i1 %lt, float -1.0, float %x
  %gt = fcmp ogt float %x0, 1.0
  %xc = select i1 %gt, float 1.0, float %x0
  %r = call float @lml_acosf(float %xc)
  ret float %r
}

; Round to odd before narrowing by two or more bits. When discarding
; precisely one bit the odd values themselves are midpoints, so nudge
; those instead. In both cases use the side given by the residual.
define internal double @round_for_narrowing(double %s, double %err, i1 %single_bit) nounwind memory(none) alwaysinline {
entry:
  %bits = bitcast double %s to i64
  %odd = trunc i64 %bits to i1
  %exact = fcmp ueq double %err, 0.0
  %safe = xor i1 %odd, %single_bit
  %keep = or i1 %safe, %exact
  %negative = icmp slt i64 %bits, 0
  %below = fcmp olt double %err, 0.0
  %down = xor i1 %negative, %below
  %step = select i1 %down, i64 -1, i64 1
  %next = add i64 %bits, %step
  %rounded = select i1 %keep, i64 %bits, i64 %next
  %d = bitcast i64 %rounded to double
  ret double %d
}

; The two widened binary32 products are exact.
define internal float @round_products(double %a, double %b) nounwind memory(none) alwaysinline {
entry:
  %pair = call { double, double } @two_sum_f64(double %a, double %b)
  %sum = extractvalue { double, double } %pair, 0
  %err = extractvalue { double, double } %pair, 1
  %d = call double @round_for_narrowing(double %sum, double %err, i1 false)
  %r = fptrunc double %d to float
  ret float %r
}

; API: Compute a*b - c*d, returning a single float. The compensated variant in linalg is a distinct API.
define dso_local float @lml_diff_of_products(float %a, float %b, float %c, float %d) nounwind memory(none) {
entry:
  ; f64 promotion makes 24x24->48-bit products bit-exact (zero catastrophic cancellation)
  %ad = fpext float %a to double
  %bd = fpext float %b to double
  %cd = fpext float %c to double
  %dd = fpext float %d to double
  %ab = fmul double %ad, %bd
  %cdp = fmul double %cd, %dd
  %neg = fneg double %cdp
  %res = call float @round_products(double %ab, double %neg)
  ret float %res
}

; API: Compute a*b + c*d, returning a single float. No caller storage required.
define dso_local float @lml_sum_of_products(float %a, float %b, float %c, float %d) nounwind memory(none) {
entry:
  %ad = fpext float %a to double
  %bd = fpext float %b to double
  %cd = fpext float %c to double
  %dd = fpext float %d to double
  %ab = fmul double %ad, %bd
  %cdp = fmul double %cd, %dd
  %res = call float @round_products(double %ab, double %cdp)
  ret float %res
}

; Solves a*t^2 + b*t + c = 0 with an f64 discriminant; writes sorted roots to t0 <= t1.
; Returns 1 for finite coefficients and finite f32 roots, else 0 without stores.
; API: Solve a*x² + b*x + c = 0. Supply two writable float slots and check success before using the real roots.
define dso_local i32 @lml_quadratic(float %af, float %bf, float %cf, ptr captures(none) %t0, ptr captures(none) %t1) nounwind memory(argmem: write) {
entry:
  %a = fpext float %af to double
  %b = fpext float %bf to double
  %c = fpext float %cf to double
  ; FPClass mask 0x207 covers both infinities and both NaN classes.
  %bad_a = call i1 @llvm.is.fpclass.f32(float %af, i32 519)
  %bad_b = call i1 @llvm.is.fpclass.f32(float %bf, i32 519)
  %bad_c = call i1 @llvm.is.fpclass.f32(float %cf, i32 519)
  %bad_ab = or i1 %bad_a, %bad_b
  %bad = or i1 %bad_ab, %bad_c
  br i1 %bad, label %ret0, label %chk_a
chk_a:
  %a_z = fcmp oeq double %a, 0.0
  br i1 %a_z, label %linear, label %quad
linear:
  %b_z = fcmp ueq double %b, 0.0
  br i1 %b_z, label %ret0, label %lin_ok
lin_ok:
  %nc = fneg double %c
  %t_lin = fdiv double %nc, %b
  %tf = fptrunc double %t_lin to float
  %t_bad = call i1 @llvm.is.fpclass.f32(float %tf, i32 519)
  br i1 %t_bad, label %ret0, label %lin_st
lin_st:
  store float %tf, ptr %t0, align 4
  store float %tf, ptr %t1, align 4
  ret i32 1
quad:
  %b2 = fmul double %b, %b
  %ac = fmul double %a, %c
  %ac4 = fmul double 4.0, %ac
  %disc = fsub double %b2, %ac4
  %neg_d = fcmp ult double %disc, 0.0
  br i1 %neg_d, label %ret0, label %solve
solve:
  %rd = call double @llvm.sqrt.f64(double %disc)
  %blt0 = fcmp olt double %b, 0.0
  %s_neg = fsub double %b, %rd
  %s_pos = fadd double %b, %rd
  %s = select i1 %blt0, double %s_neg, double %s_pos
  %q = fmul double -0.5, %s
  %t0d = fdiv double %q, %a
  %t1d = fdiv double %c, %q
  %q_z = fcmp oeq double %q, 0.0
  %t1_use = select i1 %q_z, double %t0d, double %t1d
  %swap = fcmp ogt double %t0d, %t1_use
  %r0d = select i1 %swap, double %t1_use, double %t0d
  %r1d = select i1 %swap, double %t0d, double %t1_use
  %r0 = fptrunc double %r0d to float
  %r1 = fptrunc double %r1d to float
  %bad0 = call i1 @llvm.is.fpclass.f32(float %r0, i32 519)
  %bad1 = call i1 @llvm.is.fpclass.f32(float %r1, i32 519)
  %invalid = or i1 %bad0, %bad1
  br i1 %invalid, label %ret0, label %store_roots
store_roots:
  store float %r0, ptr %t0, align 4
  store float %r1, ptr %t1, align 4
  ret i32 1
ret0:
  ret i32 0
}

; Branch-clean binary search over sorted float array: returns largest i in [0, n-2] with arr[i] <= val.
; API: Search n nondecreasing floats; choose the rightmost lower endpoint, clamped to [0,n-2]. Returns 0 for n below 2.
define dso_local i32 @lml_find_interval_f32(i32 %n, ptr captures(address_is_null) %arr, float %val) nounwind memory(argmem: read) {
entry:
  %too_small = icmp slt i32 %n, 2
  %is_null = icmp eq ptr %arr, null
  %bad = or i1 %too_small, %is_null
  br i1 %bad, label %ret_zero, label %chk64
ret_zero:
  ret i32 0
chk64:
  %is64 = icmp eq i32 %n, 64
  br i1 %is64, label %fast64, label %loop
fast64:
  ; Unrolled 6-step branchless binary search for n == 64 (e.g. RGB2Spec LUT)
  %p32 = getelementptr float, ptr %arr, i64 32
  %v32 = load float, ptr %p32, align 4
  %c32 = fcmp ole float %v32, %val
  %i0 = select i1 %c32, i64 32, i64 0
  %o16 = add i64 %i0, 16
  %p16 = getelementptr float, ptr %arr, i64 %o16
  %v16 = load float, ptr %p16, align 4
  %c16 = fcmp ole float %v16, %val
  %i1 = select i1 %c16, i64 %o16, i64 %i0
  %o8 = add i64 %i1, 8
  %p8 = getelementptr float, ptr %arr, i64 %o8
  %v8 = load float, ptr %p8, align 4
  %c8 = fcmp ole float %v8, %val
  %i2 = select i1 %c8, i64 %o8, i64 %i1
  %o4 = add i64 %i2, 4
  %p4 = getelementptr float, ptr %arr, i64 %o4
  %v4 = load float, ptr %p4, align 4
  %c4 = fcmp ole float %v4, %val
  %i3 = select i1 %c4, i64 %o4, i64 %i2
  %o2 = add i64 %i3, 2
  %p2 = getelementptr float, ptr %arr, i64 %o2
  %v2 = load float, ptr %p2, align 4
  %c2 = fcmp ole float %v2, %val
  %i4 = select i1 %c2, i64 %o2, i64 %i3
  %o1 = add i64 %i4, 1
  %p1 = getelementptr float, ptr %arr, i64 %o1
  %v1 = load float, ptr %p1, align 4
  %c1 = fcmp ole float %v1, %val
  %i5 = select i1 %c1, i64 %o1, i64 %i4
  %i5_32 = trunc i64 %i5 to i32
  %gt62 = icmp sgt i32 %i5_32, 62
  %res64 = select i1 %gt62, i32 62, i32 %i5_32
  ret i32 %res64
loop:
  %size = phi i32 [ %n, %chk64 ], [ %size_n, %step ]
  %first = phi i32 [ 0, %chk64 ], [ %first_n, %step ]
  %more = icmp sgt i32 %size, 0
  br i1 %more, label %step, label %done
step:
  %half = lshr i32 %size, 1
  %mid = add i32 %first, %half
  %m64 = sext i32 %mid to i64
  %mp = getelementptr float, ptr %arr, i64 %m64
  %mv = load float, ptr %mp, align 4
  %le = fcmp ole float %mv, %val
  %mid1 = add i32 %mid, 1
  %rem = sub i32 %size, %half
  %rem1 = sub i32 %rem, 1
  %first_n = select i1 %le, i32 %mid1, i32 %first
  %size_n = select i1 %le, i32 %rem1, i32 %half
  br label %loop
done:
  %fm1 = sub i32 %first, 1
  %lt0 = icmp slt i32 %fm1, 0
  %c0 = select i1 %lt0, i32 0, i32 %fm1
  %max_i = sub i32 %n, 2
  %gt_m = icmp sgt i32 %c0, %max_i
  %res = select i1 %gt_m, i32 %max_i, i32 %c0
  ret i32 %res
}

; ============================================================================
; sRGB Transfer Functions
; ============================================================================

; API: Decode a normalized sRGB component, not a byte index. Alpha is not a color component.
define dso_local float @lml_srgb_to_linear(float %v) nounwind memory(none) {
entry:
  %le = fcmp ole float %v, f0x3D25AEE6 ; 0.04045
  br i1 %le, label %lin, label %pow_b
lin:
  %r1 = fmul float %v, f0x3D9E8391 ; 1 / 12.92
  ret float %r1
pow_b:
  ; v * (1/1.055) + (0.055/1.055) -- avoids fdiv and evaluates to exact 1.0f at v == 1.0f
  %q = call float @llvm.fmuladd.f32(float %v, float f0x3F72A76E, float f0x3D558919)
  %r2 = call float @lml_powf(float %q, float f0x4019999A) ; ^ 2.4
  ret float %r2
}

; API: Encode a linear component with the sRGB transfer function. Does not quantize to eight bits.
define dso_local float @lml_linear_to_srgb(float %v) nounwind memory(none) {
entry:
  %le0 = fcmp ole float %v, 0.0
  br i1 %le0, label %ret0, label %chk1
ret0:
  ret float 0.0
chk1:
  %ge1 = fcmp oge float %v, 1.0
  br i1 %ge1, label %ret1, label %chk_t
ret1:
  ret float 1.0
chk_t:
  %le_t = fcmp ole float %v, f0x3B4D2E1C ; 0.0031308
  br i1 %le_t, label %lin, label %pow_b
lin:
  %r1 = fmul float %v, f0x414EB852 ; * 12.92
  ret float %r1
pow_b:
  %p = call float @lml_powf(float %v, float f0x3ED55555) ; ^ (1/2.4)
  %r2 = call float @llvm.fmuladd.f32(float %p, float f0x3F870A3D, float f0xBD6147AE) ; * 1.055 - 0.055
  ret float %r2
}

; ============================================================================
; FP64 NextDoubleUp / NextDoubleDown / Lerp / Safe Math / Compensated Products
; ============================================================================

; API: FP64: Step toward positive infinity by one FP64 value. Either signed zero steps to the smallest positive subnormal.
define dso_local double @lml_next_double_up(double %v_in) nounwind memory(none) {
entry:
  %is_pinf = fcmp oeq double %v_in, f0x7FF0000000000000
  %is_nan = fcmp uno double %v_in, %v_in
  %pass = or i1 %is_pinf, %is_nan
  br i1 %pass, label %ret_v, label %step
ret_v:
  ret double %v_in
step:
  %is_z = fcmp oeq double %v_in, 0.0
  %v = select i1 %is_z, double 0.0, double %v_in
  %ui = bitcast double %v to i64
  %ge0 = fcmp oge double %v, 0.0
  %inc = add i64 %ui, 1
  %dec = sub i64 %ui, 1
  %nui = select i1 %ge0, i64 %inc, i64 %dec
  %res = bitcast i64 %nui to double
  ret double %res
}

; API: FP64: Step toward negative infinity by one FP64 value. Either signed zero steps to the smallest negative subnormal.
define dso_local double @lml_next_double_down(double %v_in) nounwind memory(none) {
entry:
  %is_ninf = fcmp oeq double %v_in, f0xFFF0000000000000
  %is_nan = fcmp uno double %v_in, %v_in
  %pass = or i1 %is_ninf, %is_nan
  br i1 %pass, label %ret_v, label %step
ret_v:
  ret double %v_in
step:
  %is_z = fcmp oeq double %v_in, 0.0
  %v = select i1 %is_z, double -0.0, double %v_in
  %ui = bitcast double %v to i64
  %gt0 = fcmp ogt double %v, 0.0
  %dec = sub i64 %ui, 1
  %inc = add i64 %ui, 1
  %nui = select i1 %gt0, i64 %dec, i64 %inc
  %res = bitcast i64 %nui to double
  ret double %res
}

; When the slope or weight is exact, a single compensated pair suffices.
; Otherwise the two products and a may all determine the rounded result.
define internal double @lerp_refine_f64(double %t, double %a, double %b, double %fast) noinline nounwind memory(none) {
entry:
  %st = call i1 @llvm.is.fpclass.f64(double %t, i32 519)
  %sa = call i1 @llvm.is.fpclass.f64(double %a, i32 519)
  %sb = call i1 @llvm.is.fpclass.f64(double %b, i32 519)
  %se = or i1 %sa, %sb
  %special = or i1 %se, %st
  br i1 %special, label %fallback, label %origin
origin:
  %zero = fcmp oeq double %a, 0.0
  br i1 %zero, label %direct, label %slope_check
direct:
  ; A single product preserves the sign when it rounds to zero.
  %single = fmul double %t, %b
  ret double %single
slope_check:
  %neg_a = fneg double %a
  %slope = call { double, double } @two_sum_f64(double %b, double %neg_a)
  %e = extractvalue { double, double } %slope, 1
  %exact = fcmp oeq double %e, 0.0
  br i1 %exact, label %linear, label %check_weights
linear:
  %d = extractvalue { double, double } %slope, 0
  %l = call double @lml_sum_of_products_f64(double %t, double %d, double %a, double 1.0)
  ret double %l
check_weights:
  %neg_t = fneg double %t
  %weight = call { double, double } @two_sum_f64(double 1.0, double %neg_t)
  %werr = extractvalue { double, double } %weight, 1
  %representable = fcmp oeq double %werr, 0.0
  br i1 %representable, label %weighted, label %normalize
weighted:
  %u = extractvalue { double, double } %weight, 0
  %w = call double @lml_sum_of_products_f64(double %t, double %b, double %u, double %a)
  ret double %w
fallback:
  ret double %fast
normalize:
  ; Retain all three terms a + t*b - t*a. If both terms in a
  ; are far below the last bit of t*b, only their sign can break a
  ; rounding tie. The rounded weight has the correct sign.
  %et = call i32 @coeff_exponent(double %t)
  %ea = call i32 @coeff_exponent(double %a)
  %eb = call i32 @coeff_exponent(double %b)
  %eta = add i32 %et, %ea
  %etb = add i32 %et, %eb
  %ma = call i32 @llvm.smax.i32(i32 %eta, i32 %ea)
  %limit = add i32 %ma, 128
  %tiny_a = icmp sgt i32 %etb, %limit
  br i1 %tiny_a, label %weighted, label %expand
expand:
  ; Normalize t independently, and scale the leading term near
  ; 2^512. Even the smaller of a and t*a is now at least
  ; 2^(512-128-1074). The last product bit is at least 2^-794,
  ; so below 2^-900 the sign of t*b alone can break a tie.
  %largest = call i32 @llvm.smax.i32(i32 %ma, i32 %etb)
  %k = sub i32 %largest, 512
  %nt = sub i32 0, %et
  %ns = sub i32 %et, %k
  %nr = sub i32 0, %k
  %ts = call double @lml_ldexp(double %t, i32 %nt)
  %as = call double @lml_ldexp(double %neg_a, i32 %ns)
  %bs = call double @lml_ldexp(double %b, i32 %ns)
  %r = call double @lml_ldexp(double %a, i32 %nr)
  %ab = call double @llvm.fabs.f64(double %bs)
  %tiny_b = fcmp olt double %ab, f0x07B0000000000000
  %min_b = call double @llvm.copysign.f64(double f0x07B0000000000000, double %b)
  %y = select i1 %tiny_b, double %min_b, double %bs
  %p = call { double, double } @two_prod_f64(double %ts, double %y)
  %hi = extractvalue { double, double } %p, 0
  %lo = extractvalue { double, double } %p, 1
  %q = call { double, double } @two_prod_f64(double %ts, double %as)
  %qh = extractvalue { double, double } %q, 0
  %ql = extractvalue { double, double } %q, 1
  ; Recover the rounding errors of the large terms before combining
  ; them with the product residuals. Retain a sticky bit for ties.
  %s = call { double, double } @two_sum_f64(double %hi, double %r)
  %sh = extractvalue { double, double } %s, 0
  %sl = extractvalue { double, double } %s, 1
  %top = call { double, double } @two_sum_f64(double %sh, double %qh)
  %h = extractvalue { double, double } %top, 0
  %top_err = extractvalue { double, double } %top, 1
  %product_errors = call { double, double } @two_sum_f64(double %lo, double %ql)
  %pe = extractvalue { double, double } %product_errors, 0
  %pe_tail = extractvalue { double, double } %product_errors, 1
  %add_errors = call { double, double } @two_sum_f64(double %sl, double %top_err)
  %ae = extractvalue { double, double } %add_errors, 0
  %ae_tail = extractvalue { double, double } %add_errors, 1
  %errors = call { double, double } @two_sum_f64(double %pe, double %ae)
  %delta = extractvalue { double, double } %errors, 0
  %tail = extractvalue { double, double } %errors, 1
  %sum = call { double, double } @two_sum_f64(double %h, double %delta)
  %v = extractvalue { double, double } %sum, 0
  %err = extractvalue { double, double } %sum, 1
  %tails = fadd double %pe_tail, %ae_tail
  %extra = fadd double %tails, %tail
  %all = call { double, double } @two_sum_f64(double %err, double %extra)
  %residual = extractvalue { double, double } %all, 0
  %sticky = extractvalue { double, double } %all, 1
  %adjusted = call double @round_for_narrowing(double %residual, double %sticky, i1 false)
  %out = call double @rescale_sum(double %v, double %adjusted, i32 %k)
  ret double %out
}

; API: FP64: Interpolate from a at t=0 to b at t=1. Values outside [0,1] extrapolate.
define dso_local double @lml_lerp_f64(double %t, double %a, double %b) nounwind memory(none) {
entry:
  %nan_ab = fcmp uno double %a, %b
  %nan_t = fcmp uno double %t, %t
  %any_nan = or i1 %nan_ab, %nan_t
  %not_nan = xor i1 %any_nan, true
  %zero = fcmp oeq double %t, 0.0
  %one0 = fcmp oeq double %t, 1.0
  %equal = fcmp oeq double %a, %b
  %use_a0 = or i1 %zero, %equal
  %use_a = and i1 %use_a0, %not_nan
  %one = and i1 %one0, %not_nan
  %d = fsub double %b, %a
  %step = fmul double %t, %d
  %linear = fadd double %a, %step
  %u = fsub double 1.0, %t
  %left = fmul double %u, %a
  %right = fmul double %t, %b
  %weighted = fadd double %left, %right
  %an = fcmp olt double %a, 0.0
  %bn = fcmp olt double %b, 0.0
  %cross = xor i1 %an, %bn
  %fast = select i1 %cross, double %weighted, double %linear
  %aa = call double @llvm.fabs.f64(double %a)
  %ab = call double @llvm.fabs.f64(double %b)
  %av = call double @llvm.fabs.f64(double %fast)
  ; Use one path for the whole line if a can cancel an overflowing
  ; step or if t can be subnormal near the root.
  %wide_a = fcmp oge double %aa, f0x7C90000000000000 ; 2^970
  ; Compare exponents without scaling b into the subnormal range.
  %ai = bitcast double %aa to i64
  %bi = bitcast double %ab to i64
  %diff = sub i64 %bi, %ai
  %wide_ratio = icmp sgt i64 %diff, 4363988038922010624 ; 969 << 52
  %fixed = or i1 %wide_a, %wide_ratio
  ; Otherwise refine near overflow, underflow or after seven bits
  ; of cancellation.
  %large = fcmp oge double %av, f0x7FE0000000000000 ; 2^1023
  %threshold = fmul double %aa, 0.0078125 ; |a| / 128
  %use_floor = fcmp olt double %threshold, f0x0370000000000000 ; 2^-968
  %limit = select i1 %use_floor, double f0x0370000000000000, double %threshold
  %small = fcmp olt double %av, %limit
  %edge = or i1 %small, %large
  %refine = or i1 %edge, %fixed
  br i1 %refine, label %recover, label %regular
recover:
  %wide = call double @lerp_refine_f64(double %t, double %a, double %b, double %fast)
  ; Keep the refined result on the monotone side of the adjacent
  ; fast value when the approximation crosses a threshold early.
  %mag = call double @llvm.fabs.f64(double %wide)
  %under = fcmp olt double %mag, f0x7FDFFFFFFFFFFFFF
  %over = fcmp ogt double %mag, %limit
  %clip = select i1 %large, i1 %under, i1 %over
  %bound = select i1 %large, double f0x7FDFFFFFFFFFFFFF, double %limit
  %at_limit = call double @llvm.copysign.f64(double %bound, double %wide)
  %bounded = select i1 %clip, double %at_limit, double %wide
  %result = select i1 %fixed, double %wide, double %bounded
  br label %regular
regular:
  %v = phi double [ %fast, %entry ], [ %result, %recover ]
  %a_or_v = select i1 %use_a, double %a, double %v
  %r = select i1 %one, double %b, double %a_or_v
  ret double %r
}

; API: FP64: Clamp negative input to zero before square root. NaN propagates.
define dso_local double @lml_safe_sqrt_f64(double %x) nounwind memory(none) {
entry:
  %neg = fcmp olt double %x, 0.0
  %cx = select i1 %neg, double 0.0, double %x
  %r = call double @llvm.sqrt.f64(double %cx)
  ret double %r
}

; API: FP64: Clamp to [-1,1] before arcsine. Returns radians.
define dso_local double @lml_safe_asin_f64(double %x) nounwind memory(none) {
entry:
  %lt = fcmp olt double %x, -1.0
  %x0 = select i1 %lt, double -1.0, double %x
  %gt = fcmp ogt double %x0, 1.0
  %xc = select i1 %gt, double 1.0, double %x0
  %r = call double @lml_asin(double %xc)
  ret double %r
}

; API: FP64: Clamp to [-1,1] before arccosine. Returns radians.
define dso_local double @lml_safe_acos_f64(double %x) nounwind memory(none) {
entry:
  %lt = fcmp olt double %x, -1.0
  %x0 = select i1 %lt, double -1.0, double %x
  %gt = fcmp ogt double %x0, 1.0
  %xc = select i1 %gt, double 1.0, double %x0
  %r = call double @lml_acos(double %xc)
  ret double %r
}

; Pure IEEE-754 TwoSum and Veltkamp/Dekker TwoProd (zero libm/CRT dependency on baseline x86_64 -O0).
define internal { double, double } @two_sum_f64(double %a, double %b) nounwind memory(none) alwaysinline {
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

define internal { double, double } @two_prod_f64(double %a, double %b) nounwind memory(none) alwaysinline {
entry:
  %p = fmul double %a, %b
  %ap = call double @llvm.fabs.f64(double %p)
  %p_fin = fcmp olt double %ap, f0x7FF0000000000000
  %aa = call double @llvm.fabs.f64(double %a)
  %ab = call double @llvm.fabs.f64(double %b)
  ; Scale operands exceeding 2^995 (or when |p| > 2^1020) by 2^-28 so Dekker splitting never overflows.
  %a_big = fcmp ogt double %aa, f0x7E20000000000000
  %b_big = fcmp ogt double %ab, f0x7E20000000000000
  %p_big = fcmp ogt double %ap, f0x7FB0000000000000
  %a_ge_b = fcmp oge double %aa, %ab
  %sa_p = and i1 %p_big, %a_ge_b
  %sa = or i1 %a_big, %sa_p
  %b_gt_a = fcmp ogt double %ab, %aa
  %sb_p = and i1 %p_big, %b_gt_a
  %sb = or i1 %b_big, %sb_p
  %scale_a = select i1 %sa, double f0x3E30000000000000, double 1.0
  %scale_b = select i1 %sb, double f0x3E30000000000000, double 1.0
  %a_s = fmul double %a, %scale_a
  %b_s = fmul double %b, %scale_b
  %p_s = fmul double %a_s, %b_s
  %ca = fmul double %a_s, 134217729.0 ; 2^27 + 1
  %ca_d = fsub double %ca, %a_s
  %ah = fsub double %ca, %ca_d
  %al = fsub double %a_s, %ah
  %cb = fmul double %b_s, 134217729.0
  %cb_d = fsub double %cb, %b_s
  %bh = fsub double %cb, %cb_d
  %bl = fsub double %b_s, %bh
  %ahbh = fmul double %ah, %bh
  %e0 = fsub double %ahbh, %p_s
  %ahbl = fmul double %ah, %bl
  %e1 = fadd double %e0, %ahbl
  %albh = fmul double %al, %bh
  %e2 = fadd double %e1, %albh
  %albl = fmul double %al, %bl
  %err_s = fadd double %e2, %albl
  %inv_a = select i1 %sa, double f0x41B0000000000000, double 1.0
  %inv_b = select i1 %sb, double f0x41B0000000000000, double 1.0
  %inv = fmul double %inv_a, %inv_b
  %err_sc = fmul double %err_s, %inv
  %err_nan = fcmp uno double %err_sc, %err_sc
  %err_not_nan = xor i1 %err_nan, true
  %err_ok = and i1 %p_fin, %err_not_nan
  %err = select i1 %err_ok, double %err_sc, double 0.0
  %r0 = insertvalue { double, double } poison, double %p, 0
  %r1 = insertvalue { double, double } %r0, double %err, 1
  ret { double, double } %r1
}

define internal { double, double } @product_sum(double %a, double %b, double %c, double %d, i1 %scaled) nounwind memory(none) alwaysinline {
entry:
  %ab = call { double, double } @two_prod_f64(double %a, double %b)
  %ab_h = extractvalue { double, double } %ab, 0
  %ab_l = extractvalue { double, double } %ab, 1
  %cd = call { double, double } @two_prod_f64(double %c, double %d)
  %cd_h = extractvalue { double, double } %cd, 0
  %cd_l = extractvalue { double, double } %cd, 1
  %s = call { double, double } @two_sum_f64(double %ab_h, double %cd_h)
  %sl = extractvalue { double, double } %s, 1
  %tl = fadd double %ab_l, %cd_l
  %err = fadd double %sl, %tl
  ; A half-ulp residual is a nonzero power of two. Recover the
  ; bits lost while combining the corrections to break such ties.
  %bits = bitcast double %err to i64
  %fraction = shl i64 %bits, 12
  %power = icmp eq i64 %fraction, 0
  %nonzero = fcmp one double %err, 0.0
  %possible = and i1 %power, %nonzero
  br i1 %possible, label %check, label %done
check:
  ; Rounding the residual to odd keeps its side of the midpoint.
  ; The final addition must discard at least two bits to use this.
  %hi = extractvalue { double, double } %s, 0
  %hmag = call double @llvm.fabs.f64(double %hi)
  %lmag = call double @llvm.fabs.f64(double %err)
  %quarter = fmul double %hmag, 0.25
  %narrow = fcmp olt double %lmag, %quarter
  %t = call { double, double } @two_sum_f64(double %ab_l, double %cd_l)
  %te = extractvalue { double, double } %t, 1
  %r = call { double, double } @two_sum_f64(double %sl, double %tl)
  %re = extractvalue { double, double } %r, 1
  %tail = fadd double %te, %re
  ; The scaled path has already excluded exact zero inputs. Even if
  ; the smaller product underflowed entirely, its signed zero still
  ; tells which way to round.
  %za = fcmp oeq double %ab_h, 0.0
  %zb = fcmp oeq double %cd_h, 0.0
  %zero = or i1 %za, %zb
  %u = select i1 %za, double %a, double %c
  %v = select i1 %za, double %b, double %d
  %nz_u = fcmp one double %u, 0.0
  %nz_v = fcmp one double %v, 0.0
  %nz = and i1 %nz_u, %nz_v
  %present = or i1 %nz, %scaled
  %underflow = and i1 %zero, %present
  %small = select i1 %za, double %ab_h, double %cd_h
  %side = call double @llvm.copysign.f64(double 1.0, double %small)
  %sticky = select i1 %underflow, double %side, double %tail
  %odd = call double @round_for_narrowing(double %err, double %sticky, i1 false)
  %updated = select i1 %narrow, double %odd, double %err
  br label %done
done:
  %low = phi double [ %err, %entry ], [ %updated, %check ]
  %pair = insertvalue { double, double } %s, double %low, 1
  ret { double, double } %pair
}

; API: FP64: Compute a*b - c*d with double-double error compensation against catastrophic cancellation.
define dso_local double @lml_diff_of_products_f64(double %a, double %b, double %c, double %d) nounwind memory(none) {
entry:
  %nc = fneg double %c
  %v = call double @lml_sum_of_products_f64(double %a, double %b, double %nc, double %d)
  ret double %v
}

; API: FP64: Compute a*b + c*d with double-double error compensation against catastrophic cancellation.
define dso_local double @lml_sum_of_products_f64(double %a, double %b, double %c, double %d) nounwind memory(none) {
entry:
  %ab = fmul double %a, %b
  %cd = fmul double %c, %d
  %x = call double @llvm.fabs.f64(double %ab)
  %y = call double @llvm.fabs.f64(double %cd)
  ; Allow room for one carry and for the low bits of a 106-bit product.
  %large_x = fcmp uge double %x, f0x7FD0000000000000
  %large_y = fcmp uge double %y, f0x7FD0000000000000
  %large = or i1 %large_x, %large_y
  %small_x = fcmp olt double %x, f0x07B0000000000000
  %small_y = fcmp olt double %y, f0x07B0000000000000
  %tiny = and i1 %small_x, %small_y
  %risk = or i1 %large, %tiny
  br i1 %risk, label %check, label %normal
normal:
  %pair = call { double, double } @product_sum(double %a, double %b, double %c, double %d, i1 false)
  %hi = extractvalue { double, double } %pair, 0
  %lo = extractvalue { double, double } %pair, 1
  %result = fadd double %hi, %lo
  ret double %result
check:
  ; Retain IEEE special values. A zero term needs no compensation.
  %sa = call i1 @llvm.is.fpclass.f64(double %a, i32 615)
  %sb = call i1 @llvm.is.fpclass.f64(double %b, i32 615)
  %sc = call i1 @llvm.is.fpclass.f64(double %c, i32 615)
  %sd = call i1 @llvm.is.fpclass.f64(double %d, i32 615)
  %sab = or i1 %sa, %sb
  %scd = or i1 %sc, %sd
  %special = or i1 %sab, %scd
  br i1 %special, label %direct, label %scale
direct:
  %plain = fadd double %ab, %cd
  ; Match the existing compensated sum's positive zero on cancellation.
  %direct_result = fadd double %plain, 0.0
  ret double %direct_result
scale:
  ; Scale both products by 2^-k. Normalize one factor of each pair
  ; separately so factors of very different sizes never overflow.
  %ea = call i32 @coeff_exponent(double %a)
  %eb = call i32 @coeff_exponent(double %b)
  %ec = call i32 @coeff_exponent(double %c)
  %ed = call i32 @coeff_exponent(double %d)
  %eab = add i32 %ea, %eb
  %ecd = add i32 %ec, %ed
  ; An extra 256 bits of headroom below the leading product preserve
  ; even 2^-2148 as a tie breaker when a subnormal result is possible.
  %largest = call i32 @llvm.smax.i32(i32 %eab, i32 %ecd)
  %k = sub i32 %largest, 256
  %na = sub i32 0, %ea
  %nb = sub i32 %ea, %k
  %nc = sub i32 0, %ec
  %nd = sub i32 %ec, %k
  %as = call double @lml_ldexp(double %a, i32 %na)
  %bs = call double @lml_ldexp(double %b, i32 %nb)
  %cs = call double @lml_ldexp(double %c, i32 %nc)
  %ds = call double @lml_ldexp(double %d, i32 %nd)
  %scaled = call { double, double } @product_sum(double %as, double %bs, double %cs, double %ds, i1 true)
  %h = extractvalue { double, double } %scaled, 0
  %l = extractvalue { double, double } %scaled, 1
  %result_scaled = call double @rescale_sum(double %h, double %l, i32 %k)
  ret double %result_scaled
}

; Round the compensated sum once, including when rescaling loses bits.
define internal double @rescale_sum(double %h, double %l, i32 %k) nounwind memory(none) {
entry:
  %sum = call { double, double } @two_sum_f64(double %h, double %l)
  %v = extractvalue { double, double } %sum, 0
  %err = extractvalue { double, double } %sum, 1
  ; If the final rescaling rounds to a subnormal, avoid double rounding.
  %e = call i32 @coeff_exponent(double %v)
  %exponent = add i32 %e, %k
  %sub = icmp slt i32 %exponent, -1022
  %single = icmp eq i32 %exponent, -1023
  %adjusted = call double @round_for_narrowing(double %v, double %err, i1 %single)
  %mantissa = select i1 %sub, double %adjusted, double %v
  %out = call double @lml_ldexp(double %mantissa, i32 %k)
  ret double %out
}

declare double @lml_ldexp(double, i32) nounwind memory(none)
declare i32 @llvm.smax.i32(i32, i32)

; Floor(log2(abs(x))) for finite x. Use a sentinel below every possible
; product exponent for zero. Scaling subnormals by 2^54 is exact.
define internal i32 @coeff_exponent(double %x) nounwind memory(none) {
entry:
  %abs = call double @llvm.fabs.f64(double %x)
  %bits = bitcast double %abs to i64
  %hi = lshr i64 %bits, 52
  %exp = trunc i64 %hi to i32
  %sub = icmp eq i32 %exp, 0
  br i1 %sub, label %tiny, label %normal
normal:
  %e = sub i32 %exp, 1023
  ret i32 %e
tiny:
  %scaled = fmul double %abs, f0x4350000000000000
  %u = bitcast double %scaled to i64
  %h = lshr i64 %u, 52
  %n = trunc i64 %h to i32
  %adj = sub i32 %n, 1077
  %zero = icmp eq i32 %n, 0
  %r = select i1 %zero, i32 -4096, i32 %adj
  ret i32 %r
}

; API: FP64: Solve a*x² + b*x + c = 0 with compensated discriminant. Supply two writable double slots and check success before reading roots.
define dso_local i32 @lml_quadratic_f64(double %a, double %b, double %c, ptr captures(none) %t0, ptr captures(none) %t1) nounwind memory(argmem: write) {
entry:
  %bad_a = call i1 @llvm.is.fpclass.f64(double %a, i32 519)
  %bad_b = call i1 @llvm.is.fpclass.f64(double %b, i32 519)
  %bad_c = call i1 @llvm.is.fpclass.f64(double %c, i32 519)
  %bad_ab = or i1 %bad_a, %bad_b
  %bad = or i1 %bad_ab, %bad_c
  br i1 %bad, label %ret0, label %chk_a
chk_a:
  %a_z = fcmp oeq double %a, 0.0
  br i1 %a_z, label %linear, label %quad
linear:
  %b_z = fcmp ueq double %b, 0.0
  br i1 %b_z, label %ret0, label %lin_ok
lin_ok:
  %nc = fneg double %c
  %t_lin = fdiv double %nc, %b
  %t_bad = call i1 @llvm.is.fpclass.f64(double %t_lin, i32 519)
  br i1 %t_bad, label %ret0, label %lin_st
lin_st:
  store double %t_lin, ptr %t0, align 8
  store double %t_lin, ptr %t1, align 8
  ret i32 1
quad:
  %absa = call double @llvm.fabs.f64(double %a)
  %largea = fcmp oge double %absa, f0x5C10000000000000
  %tinya = fcmp olt double %absa, f0x23D0000000000000
  %nza = fcmp one double %a, 0.0
  %smalla = and i1 %tinya, %nza
  %riska = or i1 %largea, %smalla
  %absb = call double @llvm.fabs.f64(double %b)
  %largeb = fcmp oge double %absb, f0x5C10000000000000
  %tinyb = fcmp olt double %absb, f0x23D0000000000000
  %nzb = fcmp one double %b, 0.0
  %smallb = and i1 %tinyb, %nzb
  %riskb = or i1 %largeb, %smallb
  %absc = call double @llvm.fabs.f64(double %c)
  %largec = fcmp oge double %absc, f0x5C10000000000000
  %tinyc = fcmp olt double %absc, f0x23D0000000000000
  %nzc = fcmp one double %c, 0.0
  %smallc = and i1 %tinyc, %nzc
  %riskc = or i1 %largec, %smallc
  %riskab = or i1 %riska, %riskb
  %risk = or i1 %riskab, %riskc
  br i1 %risk, label %normalize, label %products
normalize:
  ; Substitute x = y * 2^(k-ea). Bound both b^2 and 4ac, even when
  ; a and c differ by thousands of exponents. Keep the original c for
  ; the small root if its contribution to the discriminant rounds away.
  %ea = call i32 @coeff_exponent(double %a)
  %eb = call i32 @coeff_exponent(double %b)
  %ec = call i32 @coeff_exponent(double %c)
  %sum = add i32 %ea, %ec
  %mean = ashr i32 %sum, 1
  %k0 = call i32 @llvm.smax.i32(i32 %eb, i32 %mean)
  %k = select i1 %nzc, i32 %k0, i32 %eb
  %na = sub i32 0, %ea
  %nb = sub i32 0, %k
  %nk2 = add i32 %nb, %nb
  %ncscale = add i32 %ea, %nk2
  %as = call double @lml_ldexp(double %a, i32 %na)
  %bs = call double @lml_ldexp(double %b, i32 %nb)
  %cs = call double @lml_ldexp(double %c, i32 %ncscale)
  %left = sub i32 %k, %ea
  %right = sub i32 %ec, %k
  %ne = sub i32 0, %ec
  br label %products
products:
  %an = phi double [ %a, %quad ], [ %as, %normalize ]
  %bn = phi double [ %b, %quad ], [ %bs, %normalize ]
  %cn = phi double [ %c, %quad ], [ %cs, %normalize ]
  %shift0 = phi i32 [ 0, %quad ], [ %left, %normalize ]
  %shift1 = phi i32 [ 0, %quad ], [ %right, %normalize ]
  %shiftc = phi i32 [ 0, %quad ], [ %ne, %normalize ]
  ; Compensated discriminant: b*b - 4*a*c using pure Zero-CRT TwoProd/TwoSum
  %bb = call { double, double } @two_prod_f64(double %bn, double %bn)
  %bb_h = extractvalue { double, double } %bb, 0
  %bb_l = extractvalue { double, double } %bb, 1
  %ac = call { double, double } @two_prod_f64(double %an, double %cn)
  %ac_h = extractvalue { double, double } %ac, 0
  %ac_l = extractvalue { double, double } %ac, 1
  %w_h = fmul double -4.0, %ac_h
  %w_l = fmul double -4.0, %ac_l
  %ds = call { double, double } @two_sum_f64(double %bb_h, double %w_h)
  %d_h = extractvalue { double, double } %ds, 0
  %d_l = extractvalue { double, double } %ds, 1
  %tl = fadd double %bb_l, %w_l
  %err = fadd double %d_l, %tl
  %err_nan = fcmp uno double %err, %err
  %disc0 = fadd double %d_h, %err
  %disc = select i1 %err_nan, double %d_h, double %disc0
  %neg_d = fcmp ult double %disc, 0.0
  br i1 %neg_d, label %ret0, label %solve
solve:
  %rd = call double @llvm.sqrt.f64(double %disc)
  %blt0 = fcmp olt double %bn, 0.0
  %s_neg = fsub double %bn, %rd
  %s_pos = fadd double %bn, %rd
  %s = select i1 %blt0, double %s_neg, double %s_pos
  %q = fmul double -0.5, %s
  %root0 = fdiv double %q, %an
  %q_z = fcmp oeq double %q, 0.0
  %denom = select i1 %q_z, double 1.0, double %q
  br i1 %risk, label %rescale, label %regular
regular:
  %root1 = fdiv double %c, %denom
  br label %order
rescale:
  %cm = call double @lml_ldexp(double %c, i32 %shiftc)
  %r1n = fdiv double %cm, %denom
  %x0 = call double @lml_ldexp(double %root0, i32 %shift0)
  %x1 = call double @lml_ldexp(double %r1n, i32 %shift1)
  br label %order
order:
  %t0d = phi double [ %root0, %regular ], [ %x0, %rescale ]
  %t1d = phi double [ %root1, %regular ], [ %x1, %rescale ]
  %t1_use = select i1 %q_z, double %t0d, double %t1d
  %swap = fcmp ogt double %t0d, %t1_use
  %r0 = select i1 %swap, double %t1_use, double %t0d
  %r1 = select i1 %swap, double %t0d, double %t1_use
  %bad0 = call i1 @llvm.is.fpclass.f64(double %r0, i32 519)
  %bad1 = call i1 @llvm.is.fpclass.f64(double %r1, i32 519)
  %invalid = or i1 %bad0, %bad1
  br i1 %invalid, label %ret0, label %store_roots
store_roots:
  store double %r0, ptr %t0, align 8
  store double %r1, ptr %t1, align 8
  ret i32 1
ret0:
  ret i32 0
}

; API: FP64: Search n nondecreasing doubles; choose the rightmost lower endpoint, clamped to [0,n-2]. Returns 0 for n below 2.
define dso_local i32 @lml_find_interval_f64(i32 %n, ptr captures(address_is_null) %arr, double %val) nounwind memory(argmem: read) {
entry:
  %too_small = icmp slt i32 %n, 2
  %is_null = icmp eq ptr %arr, null
  %bad = or i1 %too_small, %is_null
  br i1 %bad, label %ret_zero, label %chk64
ret_zero:
  ret i32 0
chk64:
  %is64 = icmp eq i32 %n, 64
  br i1 %is64, label %fast64, label %loop
fast64:
  %p32 = getelementptr double, ptr %arr, i64 32
  %v32 = load double, ptr %p32, align 8
  %c32 = fcmp ole double %v32, %val
  %i0 = select i1 %c32, i64 32, i64 0
  %o16 = add i64 %i0, 16
  %p16 = getelementptr double, ptr %arr, i64 %o16
  %v16 = load double, ptr %p16, align 8
  %c16 = fcmp ole double %v16, %val
  %i1 = select i1 %c16, i64 %o16, i64 %i0
  %o8 = add i64 %i1, 8
  %p8 = getelementptr double, ptr %arr, i64 %o8
  %v8 = load double, ptr %p8, align 8
  %c8 = fcmp ole double %v8, %val
  %i2 = select i1 %c8, i64 %o8, i64 %i1
  %o4 = add i64 %i2, 4
  %p4 = getelementptr double, ptr %arr, i64 %o4
  %v4 = load double, ptr %p4, align 8
  %c4 = fcmp ole double %v4, %val
  %i3 = select i1 %c4, i64 %o4, i64 %i2
  %o2 = add i64 %i3, 2
  %p2 = getelementptr double, ptr %arr, i64 %o2
  %v2 = load double, ptr %p2, align 8
  %c2 = fcmp ole double %v2, %val
  %i4 = select i1 %c2, i64 %o2, i64 %i3
  %o1 = add i64 %i4, 1
  %p1 = getelementptr double, ptr %arr, i64 %o1
  %v1 = load double, ptr %p1, align 8
  %c1 = fcmp ole double %v1, %val
  %i5 = select i1 %c1, i64 %o1, i64 %i4
  %i5_32 = trunc i64 %i5 to i32
  %gt62 = icmp sgt i32 %i5_32, 62
  %res64 = select i1 %gt62, i32 62, i32 %i5_32
  ret i32 %res64
loop:
  %size = phi i32 [ %n, %chk64 ], [ %size_n, %step ]
  %first = phi i32 [ 0, %chk64 ], [ %first_n, %step ]
  %more = icmp sgt i32 %size, 0
  br i1 %more, label %step, label %done
step:
  %half = lshr i32 %size, 1
  %mid = add i32 %first, %half
  %m64 = sext i32 %mid to i64
  %mp = getelementptr double, ptr %arr, i64 %m64
  %mv = load double, ptr %mp, align 8
  %le = fcmp ole double %mv, %val
  %mid1 = add i32 %mid, 1
  %rem = sub i32 %size, %half
  %rem1 = sub i32 %rem, 1
  %first_n = select i1 %le, i32 %mid1, i32 %first
  %size_n = select i1 %le, i32 %rem1, i32 %half
  br label %loop
done:
  %fm1 = sub i32 %first, 1
  %lt0 = icmp slt i32 %fm1, 0
  %c0 = select i1 %lt0, i32 0, i32 %fm1
  %max_i = sub i32 %n, 2
  %gt_m = icmp sgt i32 %c0, %max_i
  %res = select i1 %gt_m, i32 %max_i, i32 %c0
  ret i32 %res
}
