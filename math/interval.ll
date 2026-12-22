; SPDX-License-Identifier: Apache-2.0 (see LICENSES/Apache-2.0.txt)
; Adapted and modified from pbrt-ports/ll/lib/math/float_bits.ll.
; pbrt is Copyright(c) 1998-2020 Matt Pharr, Wenzel Jakob, and Greg Humphreys.

; Outward-rounded binary32 arithmetic. This deliberately takes one step
; even when the nearest result is exact (except zero-error construction).
%struct.LmlInterval = type { float, float }

declare float @lml_next_float_up(float) nounwind memory(none)
declare float @lml_next_float_down(float) nounwind memory(none)

; API: Perform FP32 addition, then take one representable step up even when the finite result was exact. Not a hardware rounding-mode switch.
define dso_local float @lml_add_then_next_up(float %a, float %b) nounwind memory(none) {
entry:
  %s = fadd float %a, %b
  %r = call float @lml_next_float_up(float %s)
  ret float %r
}

; API: Perform FP32 addition, then take one representable step down even when the finite result was exact. Not a hardware rounding-mode switch.
define dso_local float @lml_add_then_next_down(float %a, float %b) nounwind memory(none) {
entry:
  %s = fadd float %a, %b
  %r = call float @lml_next_float_down(float %s)
  ret float %r
}

; API: Perform FP32 subtraction, then take one representable step up even when the finite result was exact. Not a hardware rounding-mode switch.
define dso_local float @lml_sub_then_next_up(float %a, float %b) nounwind memory(none) {
entry:
  %s = fsub float %a, %b
  %r = call float @lml_next_float_up(float %s)
  ret float %r
}

; API: Perform FP32 subtraction, then take one representable step down even when the finite result was exact. Not a hardware rounding-mode switch.
define dso_local float @lml_sub_then_next_down(float %a, float %b) nounwind memory(none) {
entry:
  %s = fsub float %a, %b
  %r = call float @lml_next_float_down(float %s)
  ret float %r
}

; API: Perform FP32 multiplication, then take one representable step up even when the finite result was exact. Not a hardware rounding-mode switch.
define dso_local float @lml_mul_then_next_up(float %a, float %b) nounwind memory(none) {
entry:
  %s = fmul float %a, %b
  %r = call float @lml_next_float_up(float %s)
  ret float %r
}

; API: Perform FP32 multiplication, then take one representable step down even when the finite result was exact. Not a hardware rounding-mode switch.
define dso_local float @lml_mul_then_next_down(float %a, float %b) nounwind memory(none) {
entry:
  %s = fmul float %a, %b
  %r = call float @lml_next_float_down(float %s)
  ret float %r
}

; API: Perform FP32 division, then take one representable step up even when the finite result was exact. Not a hardware rounding-mode switch.
define dso_local float @lml_div_then_next_up(float %a, float %b) nounwind memory(none) {
entry:
  %s = fdiv float %a, %b
  %r = call float @lml_next_float_up(float %s)
  ret float %r
}

; API: Perform FP32 division, then take one representable step down even when the finite result was exact. Not a hardware rounding-mode switch.
define dso_local float @lml_div_then_next_down(float %a, float %b) nounwind memory(none) {
entry:
  %s = fdiv float %a, %b
  %r = call float @lml_next_float_down(float %s)
  ret float %r
}

; API: Enclose v with a nonnegative absolute error, not a relative percentage. Returns two FP32 endpoints.
define dso_local %struct.LmlInterval @lml_interval_from_error(float %v, float %err) nounwind memory(none) {
entry:
  %z = fcmp oeq float %err, 0.0
  br i1 %z, label %exact, label %spread
exact:
  %e0 = insertvalue %struct.LmlInterval poison, float %v, 0
  %e1 = insertvalue %struct.LmlInterval %e0, float %v, 1
  ret %struct.LmlInterval %e1
spread:
  %lo = call float @lml_sub_then_next_down(float %v, float %err)
  %hi = call float @lml_add_then_next_up(float %v, float %err)
  %s0 = insertvalue %struct.LmlInterval poison, float %lo, 0
  %s1 = insertvalue %struct.LmlInterval %s0, float %hi, 1
  ret %struct.LmlInterval %s1
}

; API: Enclose interval addition with outward-stepped FP32 endpoints. Pass ordered lower and upper bounds.
define dso_local %struct.LmlInterval @lml_interval_add(%struct.LmlInterval %a, %struct.LmlInterval %b) nounwind memory(none) {
entry:
  %al = extractvalue %struct.LmlInterval %a, 0
  %ah = extractvalue %struct.LmlInterval %a, 1
  %bl = extractvalue %struct.LmlInterval %b, 0
  %bh = extractvalue %struct.LmlInterval %b, 1
  %lo = call float @lml_add_then_next_down(float %al, float %bl)
  %hi = call float @lml_add_then_next_up(float %ah, float %bh)
  %r0 = insertvalue %struct.LmlInterval poison, float %lo, 0
  %r1 = insertvalue %struct.LmlInterval %r0, float %hi, 1
  ret %struct.LmlInterval %r1
}

; API: Enclose interval subtraction with outward-stepped FP32 endpoints. Pass ordered lower and upper bounds.
define dso_local %struct.LmlInterval @lml_interval_sub(%struct.LmlInterval %a, %struct.LmlInterval %b) nounwind memory(none) {
entry:
  %al = extractvalue %struct.LmlInterval %a, 0
  %ah = extractvalue %struct.LmlInterval %a, 1
  %bl = extractvalue %struct.LmlInterval %b, 0
  %bh = extractvalue %struct.LmlInterval %b, 1
  %lo = call float @lml_sub_then_next_down(float %al, float %bh)
  %hi = call float @lml_sub_then_next_up(float %ah, float %bl)
  %r0 = insertvalue %struct.LmlInterval poison, float %lo, 0
  %r1 = insertvalue %struct.LmlInterval %r0, float %hi, 1
  ret %struct.LmlInterval %r1
}

; API: Enclose interval multiplication with outward-stepped FP32 endpoints. Pass ordered lower and upper bounds.
define dso_local %struct.LmlInterval @lml_interval_mul(%struct.LmlInterval %a, %struct.LmlInterval %b) nounwind memory(none) {
entry:
  %al = extractvalue %struct.LmlInterval %a, 0
  %ah = extractvalue %struct.LmlInterval %a, 1
  %bl = extractvalue %struct.LmlInterval %b, 0
  %bh = extractvalue %struct.LmlInterval %b, 1
  %l0 = call float @lml_mul_then_next_down(float %al, float %bl)
  %l1 = call float @lml_mul_then_next_down(float %ah, float %bl)
  %l2 = call float @lml_mul_then_next_down(float %al, float %bh)
  %l3 = call float @lml_mul_then_next_down(float %ah, float %bh)
  %h0 = call float @lml_mul_then_next_up(float %al, float %bl)
  %h1 = call float @lml_mul_then_next_up(float %ah, float %bl)
  %h2 = call float @lml_mul_then_next_up(float %al, float %bh)
  %h3 = call float @lml_mul_then_next_up(float %ah, float %bh)
  %mna = call float @llvm.minimum.f32(float %l0, float %l1)
  %mnb = call float @llvm.minimum.f32(float %l2, float %l3)
  %lo = call float @llvm.minimum.f32(float %mna, float %mnb)
  %mxa = call float @llvm.maximum.f32(float %h0, float %h1)
  %mxb = call float @llvm.maximum.f32(float %h2, float %h3)
  %hi = call float @llvm.maximum.f32(float %mxa, float %mxb)
  %r0 = insertvalue %struct.LmlInterval poison, float %lo, 0
  %r1 = insertvalue %struct.LmlInterval %r0, float %hi, 1
  ret %struct.LmlInterval %r1
}

declare float @llvm.minimum.f32(float, float)
declare float @llvm.maximum.f32(float, float)

; ============================================================================
; Outward-rounded binary64 arithmetic and interval operations
; ============================================================================

%struct.LmlInterval64 = type { double, double }

declare double @lml_next_double_up(double) nounwind memory(none)
declare double @lml_next_double_down(double) nounwind memory(none)
declare double @llvm.minimum.f64(double, double)
declare double @llvm.maximum.f64(double, double)

; API: FP64: Perform double addition, then take one representable step up even when the finite result was exact. Not a hardware rounding-mode switch.
define dso_local double @lml_add_then_next_up_f64(double %a, double %b) nounwind memory(none) {
entry:
  %s = fadd double %a, %b
  %r = call double @lml_next_double_up(double %s)
  ret double %r
}

; API: FP64: Perform double addition, then take one representable step down even when the finite result was exact. Not a hardware rounding-mode switch.
define dso_local double @lml_add_then_next_down_f64(double %a, double %b) nounwind memory(none) {
entry:
  %s = fadd double %a, %b
  %r = call double @lml_next_double_down(double %s)
  ret double %r
}

; API: FP64: Perform double subtraction, then take one representable step up even when the finite result was exact. Not a hardware rounding-mode switch.
define dso_local double @lml_sub_then_next_up_f64(double %a, double %b) nounwind memory(none) {
entry:
  %s = fsub double %a, %b
  %r = call double @lml_next_double_up(double %s)
  ret double %r
}

; API: FP64: Perform double subtraction, then take one representable step down even when the finite result was exact. Not a hardware rounding-mode switch.
define dso_local double @lml_sub_then_next_down_f64(double %a, double %b) nounwind memory(none) {
entry:
  %s = fsub double %a, %b
  %r = call double @lml_next_double_down(double %s)
  ret double %r
}

; API: FP64: Perform double multiplication, then take one representable step up even when the finite result was exact. Not a hardware rounding-mode switch.
define dso_local double @lml_mul_then_next_up_f64(double %a, double %b) nounwind memory(none) {
entry:
  %s = fmul double %a, %b
  %r = call double @lml_next_double_up(double %s)
  ret double %r
}

; API: FP64: Perform double multiplication, then take one representable step down even when the finite result was exact. Not a hardware rounding-mode switch.
define dso_local double @lml_mul_then_next_down_f64(double %a, double %b) nounwind memory(none) {
entry:
  %s = fmul double %a, %b
  %r = call double @lml_next_double_down(double %s)
  ret double %r
}

; API: FP64: Perform double division, then take one representable step up even when the finite result was exact. Not a hardware rounding-mode switch.
define dso_local double @lml_div_then_next_up_f64(double %a, double %b) nounwind memory(none) {
entry:
  %s = fdiv double %a, %b
  %r = call double @lml_next_double_up(double %s)
  ret double %r
}

; API: FP64: Perform double division, then take one representable step down even when the finite result was exact. Not a hardware rounding-mode switch.
define dso_local double @lml_div_then_next_down_f64(double %a, double %b) nounwind memory(none) {
entry:
  %s = fdiv double %a, %b
  %r = call double @lml_next_double_down(double %s)
  ret double %r
}

; API: FP64: Enclose v with a nonnegative absolute error, not a relative percentage. Returns two FP64 endpoints.
define dso_local %struct.LmlInterval64 @lml_interval_from_error_f64(double %v, double %err) nounwind memory(none) {
entry:
  %z = fcmp oeq double %err, 0.0
  br i1 %z, label %exact, label %spread
exact:
  %e0 = insertvalue %struct.LmlInterval64 poison, double %v, 0
  %e1 = insertvalue %struct.LmlInterval64 %e0, double %v, 1
  ret %struct.LmlInterval64 %e1
spread:
  %lo = call double @lml_sub_then_next_down_f64(double %v, double %err)
  %hi = call double @lml_add_then_next_up_f64(double %v, double %err)
  %s0 = insertvalue %struct.LmlInterval64 poison, double %lo, 0
  %s1 = insertvalue %struct.LmlInterval64 %s0, double %hi, 1
  ret %struct.LmlInterval64 %s1
}

; API: FP64: Enclose interval addition with outward-stepped FP64 endpoints. Pass ordered lower and upper bounds.
define dso_local %struct.LmlInterval64 @lml_interval_add_f64(%struct.LmlInterval64 %a, %struct.LmlInterval64 %b) nounwind memory(none) {
entry:
  %al = extractvalue %struct.LmlInterval64 %a, 0
  %ah = extractvalue %struct.LmlInterval64 %a, 1
  %bl = extractvalue %struct.LmlInterval64 %b, 0
  %bh = extractvalue %struct.LmlInterval64 %b, 1
  %lo = call double @lml_add_then_next_down_f64(double %al, double %bl)
  %hi = call double @lml_add_then_next_up_f64(double %ah, double %bh)
  %r0 = insertvalue %struct.LmlInterval64 poison, double %lo, 0
  %r1 = insertvalue %struct.LmlInterval64 %r0, double %hi, 1
  ret %struct.LmlInterval64 %r1
}

; API: FP64: Enclose interval subtraction with outward-stepped FP64 endpoints. Pass ordered lower and upper bounds.
define dso_local %struct.LmlInterval64 @lml_interval_sub_f64(%struct.LmlInterval64 %a, %struct.LmlInterval64 %b) nounwind memory(none) {
entry:
  %al = extractvalue %struct.LmlInterval64 %a, 0
  %ah = extractvalue %struct.LmlInterval64 %a, 1
  %bl = extractvalue %struct.LmlInterval64 %b, 0
  %bh = extractvalue %struct.LmlInterval64 %b, 1
  %lo = call double @lml_sub_then_next_down_f64(double %al, double %bh)
  %hi = call double @lml_sub_then_next_up_f64(double %ah, double %bl)
  %r0 = insertvalue %struct.LmlInterval64 poison, double %lo, 0
  %r1 = insertvalue %struct.LmlInterval64 %r0, double %hi, 1
  ret %struct.LmlInterval64 %r1
}

; API: FP64: Enclose interval multiplication with outward-stepped FP64 endpoints. Pass ordered lower and upper bounds.
define dso_local %struct.LmlInterval64 @lml_interval_mul_f64(%struct.LmlInterval64 %a, %struct.LmlInterval64 %b) nounwind memory(none) {
entry:
  %al = extractvalue %struct.LmlInterval64 %a, 0
  %ah = extractvalue %struct.LmlInterval64 %a, 1
  %bl = extractvalue %struct.LmlInterval64 %b, 0
  %bh = extractvalue %struct.LmlInterval64 %b, 1
  %l0 = call double @lml_mul_then_next_down_f64(double %al, double %bl)
  %l1 = call double @lml_mul_then_next_down_f64(double %ah, double %bl)
  %l2 = call double @lml_mul_then_next_down_f64(double %al, double %bh)
  %l3 = call double @lml_mul_then_next_down_f64(double %ah, double %bh)
  %h0 = call double @lml_mul_then_next_up_f64(double %al, double %bl)
  %h1 = call double @lml_mul_then_next_up_f64(double %ah, double %bl)
  %h2 = call double @lml_mul_then_next_up_f64(double %al, double %bh)
  %h3 = call double @lml_mul_then_next_up_f64(double %ah, double %bh)
  %mna = call double @llvm.minimum.f64(double %l0, double %l1)
  %mnb = call double @llvm.minimum.f64(double %l2, double %l3)
  %lo = call double @llvm.minimum.f64(double %mna, double %mnb)
  %mxa = call double @llvm.maximum.f64(double %h0, double %h1)
  %mxb = call double @llvm.maximum.f64(double %h2, double %h3)
  %hi = call double @llvm.maximum.f64(double %mxa, double %mxb)
  %r0 = insertvalue %struct.LmlInterval64 poison, double %lo, 0
  %r1 = insertvalue %struct.LmlInterval64 %r0, double %hi, 1
  ret %struct.LmlInterval64 %r1
}
