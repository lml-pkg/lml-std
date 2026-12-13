; lml/math (float_bits.ll) -- Portable Zero-CRT IEEE-754 half (binary16) <-> f32,
; NextFloatUp/Down, scalar helpers, and sRGB <-> linear transfer functions.

declare float @llvm.sqrt.f32(float)
declare float @lml_powf(float, float)

; ============================================================================
; IEEE-754 binary16 (Half) <-> binary32 (float) exact conversion
; ============================================================================

define dso_local float @lml_half_to_f32(i16 %h) nounwind memory(none) {
entry:
  %h32 = zext i16 %h to i32
  %sgn = and i32 %h32, 32768 ; 0x8000
  %sgn_f = shl i32 %sgn, 16
  %exp = lshr i32 %h32, 10
  %exp_m = and i32 %exp, 31
  %mant = and i32 %h32, 1023
  %is_z_sub = icmp eq i32 %exp_m, 0
  br i1 %is_z_sub, label %chk_sub, label %chk_inf
chk_sub:
  %is_z = icmp eq i32 %mant, 0
  br i1 %is_z, label %ret_z, label %do_sub
ret_z:
  %fz = bitcast i32 %sgn_f to float
  ret float %fz
do_sub:
  ; Subnormal half: value = (-1)^s * mant * 2^-24
  %mf = uitofp i32 %mant to float
  %mag = fmul float %mf, 0x3E70000000000000 ; 2^-24
  %neg_m = fneg float %mag
  %is_neg = icmp ne i32 %sgn, 0
  %rsub = select i1 %is_neg, float %neg_m, float %mag
  ret float %rsub
chk_inf:
  %is_inf = icmp eq i32 %exp_m, 31
  br i1 %is_inf, label %do_inf, label %do_norm
do_inf:
  %mant_f = shl i32 %mant, 13
  %bi0 = or i32 %sgn_f, 2139095040 ; 0x7F800000
  %bi = or i32 %bi0, %mant_f
  %fi = bitcast i32 %bi to float
  ret float %fi
do_norm:
  %e_f = add i32 %exp_m, 112 ; 127 - 15
  %e_sh = shl i32 %e_f, 23
  %m_sh = shl i32 %mant, 13
  %bn0 = or i32 %sgn_f, %e_sh
  %bn = or i32 %bn0, %m_sh
  %fn = bitcast i32 %bn to float
  ret float %fn
}

define dso_local i16 @lml_f32_to_half(float %f) nounwind memory(none) {
entry:
  %b = bitcast float %f to i32
  %sgn = lshr i32 %b, 16
  %sgn_h = and i32 %sgn, 32768 ; 0x8000
  %abs = and i32 %b, 2147483647 ; 0x7FFFFFFF
  ; NaN / Inf: abs >= 0x7F800000
  %is_inf_nan = icmp uge i32 %abs, 2139095040
  br i1 %is_inf_nan, label %do_inf_nan, label %chk_ovf
do_inf_nan:
  %is_nan = icmp ugt i32 %abs, 2139095040
  %mant_raw = and i32 %abs, 8388607
  %mant_sh = lshr i32 %mant_raw, 13
  %mant_nz = or i32 %mant_sh, 512 ; quiet NaN bit
  %m_use = select i1 %is_nan, i32 %mant_nz, i32 0
  %hi0 = or i32 %sgn_h, 31744 ; 0x7C00
  %hi = or i32 %hi0, %m_use
  %r_in = trunc i32 %hi to i16
  ret i16 %r_in
chk_ovf:
  ; Overflow to Inf: abs > 0x477FEFFF (i.e. >= 0x477FF000 = 65520.0 -> rounds to 65536 -> Inf;
  ; max finite half 65504.0 = 0x477FE000 and values up to 0x477FEFFF round to 0x7BFF)
  %is_ovf = icmp ugt i32 %abs, 1199566847
  br i1 %is_ovf, label %do_ovf, label %chk_sub
do_ovf:
  %ho = or i32 %sgn_h, 31744
  %r_o = trunc i32 %ho to i16
  ret i16 %r_o
chk_sub:
  ; Subnormal / underflow: abs < 0x38800000 (2^-14)
  %is_sub = icmp ult i32 %abs, 947912704
  br i1 %is_sub, label %do_sub, label %do_norm
do_sub:
  ; Underflow to 0 if abs < 0x33000000 (2^-25)
  %too_sm = icmp ult i32 %abs, 855638016
  br i1 %too_sm, label %ret_z, label %round_sub
ret_z:
  %rz = trunc i32 %sgn_h to i16
  ret i16 %rz
round_sub:
  %e_sub = lshr i32 %abs, 23
  %sh_amt = sub i32 113, %e_sub ; in 1..11
  %sig0 = and i32 %abs, 8388607
  %sig = or i32 %sig0, 8388608
  %tot_sh = add i32 %sh_amt, 13
  %base = lshr i32 %sig, %tot_sh
  ; Round to nearest even
  %rem_sh = sub i32 32, %tot_sh
  %rem = shl i32 %sig, %rem_sh
  %gt_half = icmp ugt i32 %rem, -2147483648 ; > 0x80000000
  %eq_half = icmp eq i32 %rem, -2147483648
  %odd = and i32 %base, 1
  %is_odd = icmp ne i32 %odd, 0
  %tie_up = and i1 %eq_half, %is_odd
  %inc = or i1 %gt_half, %tie_up
  %inc_i = zext i1 %inc to i32
  %mag_s = add i32 %base, %inc_i
  %hs = or i32 %sgn_h, %mag_s
  %rs = trunc i32 %hs to i16
  ret i16 %rs
do_norm:
  ; Normal half with round-to-nearest-even
  %unbiased = sub i32 %abs, 939524096 ; (127 - 15) << 23 = 0x38000000
  %lsb = lshr i32 %unbiased, 13
  %lsb1 = and i32 %lsb, 1
  %bias = add i32 4095, %lsb1 ; 0x0FFF + lsb
  %rounded = add i32 %unbiased, %bias
  %shifted = lshr i32 %rounded, 13
  %hn = or i32 %sgn_h, %shifted
  %rn = trunc i32 %hn to i16
  ret i16 %rn
}

; ============================================================================
; NextFloatUp / NextFloatDown / Gamma / Rounded Arithmetic
; ============================================================================

define dso_local float @lml_next_float_up(float %v_in) nounwind memory(none) {
entry:
  %is_pinf = fcmp oeq float %v_in, 0x7FF0000000000000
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

define dso_local float @lml_next_float_down(float %v_in) nounwind memory(none) {
entry:
  %is_ninf = fcmp oeq float %v_in, 0xFFF0000000000000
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

define dso_local float @lml_lerpf(float %t, float %a, float %b) nounwind memory(none) {
entry:
  %om = fsub float 1.0, %t
  %p0 = fmul float %om, %a
  %p1 = fmul float %t, %b
  %r = fadd float %p0, %p1
  ret float %r
}

define dso_local float @lml_safe_sqrtf(float %x) nounwind memory(none) {
entry:
  %pos = fcmp ogt float %x, 0.0
  %cx = select i1 %pos, float %x, float 0.0
  %r = call float @llvm.sqrt.f32(float %cx)
  ret float %r
}

; sRGB Transfer Function
; ============================================================================

define dso_local float @lml_srgb_to_linear(float %v) nounwind memory(none) {
entry:
  %le = fcmp ole float %v, 0x3FA4B5DCC0000000 ; 0.04045
  br i1 %le, label %lin, label %pow_b
lin:
  %r1 = fmul float %v, 0x3FB3D07220000000 ; / 12.92
  ret float %r1
pow_b:
  %a = fadd float %v, 0x3FAC28F5C0000000 ; + 0.055
  %q = fmul float %a, 0x3FEE54EDC0000000 ; / 1.055
  %r2 = call float @lml_powf(float %q, float 0x4003333340000000) ; ^ 2.4
  ret float %r2
}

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
  %le_t = fcmp ole float %v, 0x3F69A5C380000000 ; 0.0031308
  br i1 %le_t, label %lin, label %pow_b
lin:
  %r1 = fmul float %v, 0x4029D70A40000000 ; * 12.92
  ret float %r1
pow_b:
  %p = call float @lml_powf(float %v, float 0x3FDAAAAAA0000000) ; ^ (1/2.4)
  %s = fmul float %p, 0x3FF0E147A0000000 ; * 1.055
  %r2 = fsub float %s, 0x3FAC28F5C0000000 ; - 0.055
  ret float %r2
}

