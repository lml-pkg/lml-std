; Zero-CRT compiler support. LLVM can introduce these calls *after* LTO on
; targets without FMA or vector rounding instructions. Keep them available to
; codegen but let the linker discard unreferenced sections. The names are
; private to the linked image, including when a host program uses libm.
@llvm.compiler.used = appending global [10 x ptr] [
  ptr @fma, ptr @fmaf, ptr @floor, ptr @floorf, ptr @ceil, ptr @ceilf,
  ptr @trunc, ptr @truncf, ptr @roundeven, ptr @roundevenf
], section "llvm.metadata"

declare i64 @llvm.ctlz.i64(i64, i1 immarg)
declare i128 @llvm.ctlz.i128(i128, i1 immarg)
declare i64 @llvm.umax.i64(i64, i64)
declare i64 @llvm.smax.i64(i64, i64)
declare i64 @llvm.umin.i64(i64, i64)

; Decode a finite magnitude as m * 2^(e-52) with the leading one at bit 52.
; Also accept zero for the addend, whose exponent is ignored in that case.
define internal { i64, i64 } @unpack(i64 %mag, i64 %fraction, i64 %bias) #1 {
entry:
  %field = lshr i64 %mag, %fraction
  %bit = shl i64 1, %fraction
  %mask = sub i64 %bit, 1
  %payload = and i64 %mag, %mask
  %tiny = icmp eq i64 %field, 0
  %hidden = select i1 %tiny, i64 0, i64 %bit
  %raw = or i64 %payload, %hidden
  %lz = call i64 @llvm.ctlz.i64(i64 %raw, i1 false)
  %shift = sub i64 %lz, 11
  %m = shl i64 %raw, %shift
  %biased = call i64 @llvm.umax.i64(i64 %field, i64 1)
  %base = sub i64 %biased, %bias
  %top = sub i64 63, %lz
  %adjustment = sub i64 %top, %fraction
  %e = add i64 %base, %adjustment
  %a = insertvalue { i64, i64 } poison, i64 %m, 0
  %b = insertvalue { i64, i64 } %a, i64 %e, 1
  ret { i64, i64 } %b
}

; All operands use their original unsigned IEEE encodings. The complete
; 53-by-53-bit product fits in i128. Round only after adding or subtracting
; the aligned significands, directly to the requested precision.
define internal i64 @fused_bits(i64 %x, i64 %y, i64 %z, i64 %fraction, i64 %bias) #1 {
entry:
  %fields = shl i64 %bias, 1
  %all = add i64 %fields, 1
  %inf = shl i64 %all, %fraction
  %next = add i64 %all, 1
  %sign = shl i64 %next, %fraction
  %mask = sub i64 %sign, 1
  %a = and i64 %x, %mask
  %b = and i64 %y, %mask
  %c = and i64 %z, %mask
  %xor = xor i64 %x, %y
  %ps = and i64 %xor, %sign
  %cs = and i64 %z, %sign
  %subtract = icmp ne i64 %ps, %cs
  %abmax = call i64 @llvm.umax.i64(i64 %a, i64 %b)
  %largest = call i64 @llvm.umax.i64(i64 %abmax, i64 %c)
  %nonfinite = icmp uge i64 %largest, %inf
  %az = icmp eq i64 %a, 0
  %bz = icmp eq i64 %b, 0
  %cz = icmp eq i64 %c, 0
  %pz = or i1 %az, %bz
  br i1 %nonfinite, label %special, label %finite

special:
  ; An infinite addend dominates a finite product even if the product
  ; would overflow in isolation. Quiet NaNs and invalid operations.
  %nan = icmp ugt i64 %largest, %inf
  %pinf = icmp eq i64 %abmax, %inf
  %cinf = icmp eq i64 %c, %inf
  %opposite = and i1 %cinf, %subtract
  %invalidp = or i1 %opposite, %pz
  %invalid = and i1 %pinf, %invalidp
  %quiet = or i1 %nan, %invalid
  %qpos = sub i64 %fraction, 1
  %qbit = shl i64 1, %qpos
  %qnan = or i64 %inf, %qbit
  %productinf = or i64 %ps, %inf
  %infinite = select i1 %pinf, i64 %productinf, i64 %z
  %result = select i1 %quiet, i64 %qnan, i64 %infinite
  ret i64 %result

finite:
  br i1 %pz, label %zero_product, label %product

zero_product:
  ; Only a pair of negative zeros gives negative zero in nearest mode.
  %zs = and i64 %ps, %cs
  %zero_sum = select i1 %cz, i64 %zs, i64 %z
  ret i64 %zero_sum

product:
  %ax = call { i64, i64 } @unpack(i64 %a, i64 %fraction, i64 %bias)
  %by = call { i64, i64 } @unpack(i64 %b, i64 %fraction, i64 %bias)
  %czp = call { i64, i64 } @unpack(i64 %c, i64 %fraction, i64 %bias)
  %ma = extractvalue { i64, i64 } %ax, 0
  %mb = extractvalue { i64, i64 } %by, 0
  %mc = extractvalue { i64, i64 } %czp, 0
  %ea = extractvalue { i64, i64 } %ax, 1
  %eb = extractvalue { i64, i64 } %by, 1
  %ec0 = extractvalue { i64, i64 } %czp, 1
  %wa = zext i64 %ma to i128
  %wb = zext i64 %mb to i128
  %wc = zext i64 %mc to i128
  %prod = mul i128 %wa, %wb
  ; Both leading bits go to position 126. Leave bit 127 free for carry.
  %high = lshr i128 %prod, 105
  %pl = sub i128 22, %high
  %mp = shl i128 %prod, %pl
  %mz = shl i128 %wc, 74
  %extra = trunc i128 %high to i64
  %eab = add i64 %ea, %eb
  %ep = add i64 %eab, %extra
  %ec = select i1 %cz, i64 %ep, i64 %ec0
  %higher = icmp sgt i64 %ep, %ec
  %same = icmp eq i64 %ep, %ec
  %ge = icmp uge i128 %mp, %mz
  %larger = and i1 %same, %ge
  %product_first = or i1 %higher, %larger
  %outsign = select i1 %product_first, i64 %ps, i64 %cs
  %emax = select i1 %product_first, i64 %ep, i64 %ec
  %emin = select i1 %product_first, i64 %ec, i64 %ep
  %big = select i1 %product_first, i128 %mp, i128 %mz
  %small = select i1 %product_first, i128 %mz, i128 %mp

  ; Alignment is exact whenever cancellation can be large. Once the gap
  ; exceeds the 21 spare low bits, the smaller term can change the leading
  ; exponent by at most one. Preserve discarded bits as a sticky low bit.
  %gap = sub i64 %emax, %emin
  %gap_clamped = call i64 @llvm.umin.i64(i64 %gap, i64 127)
  %distance = zext i64 %gap_clamped to i128
  %hi = lshr i128 %small, %distance
  %back = shl i128 %hi, %distance
  %lost = icmp ne i128 %back, %small
  %sticky = zext i1 %lost to i128
  %aligned = or i128 %hi, %sticky
  %neg = sub i128 0, %aligned
  %delta = select i1 %subtract, i128 %neg, i128 %aligned
  %sum = add i128 %big, %delta
  %cancel = icmp eq i128 %sum, 0
  br i1 %cancel, label %exact_zero, label %normalize

exact_zero:
  ret i64 0

normalize:
  %leading = call i128 @llvm.ctlz.i128(i128 %sum, i1 true)
  %lz = trunc i128 %leading to i64
  %norm = shl i128 %sum, %leading
  %expbase = add i64 %emax, 1
  %exp = sub i64 %expbase, %lz
  %huge = icmp sgt i64 %exp, %bias
  br i1 %huge, label %overflow, label %underflow_check

overflow:
  %over = or i64 %outsign, %inf
  ret i64 %over

underflow_check:
  ; Clamp the exponent *before* rounding to avoid a second rounding step
  ; for subnormals. The guard bit may be the leading bit itself.
  %min = sub i64 1, %bias
  %target = call i64 @llvm.smax.i64(i64 %min, i64 %exp)
  %sub = sub i64 %target, %exp
  %standard = sub i64 126, %fraction
  %guardpos = add i64 %standard, %sub
  %tiny = icmp ugt i64 %guardpos, 127
  br i1 %tiny, label %underflow, label %round

underflow:
  ret i64 %outsign

round:
  %shift = zext i64 %guardpos to i128
  %retained = lshr i128 %norm, %shift
  %regrown = shl i128 %retained, %shift
  %more = icmp ne i128 %regrown, %norm
  %bits = trunc i128 %retained to i64
  %guard = trunc i64 %bits to i1
  %main = lshr i64 %bits, 1
  %odd = trunc i64 %main to i1
  %above = or i1 %odd, %more
  %up = and i1 %guard, %above
  %incr = zext i1 %up to i64
  %rounded = add i64 %main, %incr
  ; Add the implicit bit into the exponent. A rounding carry can change
  ; a subnormal into a normal or the largest finite number into infinity.
  %base = sub i64 %target, %min
  %ebits = shl i64 %base, %fraction
  %mag = add i64 %ebits, %rounded
  %value = or i64 %mag, %outsign
  ret i64 %value
}

define hidden double @fma(double %x, double %y, double %z) #0 {
entry:
  %a = bitcast double %x to i64
  %b = bitcast double %y to i64
  %c = bitcast double %z to i64
  %bits = call i64 @fused_bits(i64 %a, i64 %b, i64 %c, i64 52, i64 1023)
  %f = bitcast i64 %bits to double
  ret double %f
}

define hidden float @fmaf(float %x, float %y, float %z) #0 {
entry:
  %a0 = bitcast float %x to i32
  %b0 = bitcast float %y to i32
  %c0 = bitcast float %z to i32
  %a = zext i32 %a0 to i64
  %b = zext i32 %b0 to i64
  %c = zext i32 %c0 to i64
  %bits = call i64 @fused_bits(i64 %a, i64 %b, i64 %c, i64 23, i64 127)
  %narrow = trunc i64 %bits to i32
  %f = bitcast i32 %narrow to float
  ret float %f
}

; Existing pure IR routines already implement these modes. Binary32 values
; widen exactly, and every possible integral result fits the input precision.
declare double @lml_floor(double) nounwind memory(none)
declare float @lml_floorf(float) nounwind memory(none)
declare double @lml_ceil(double) nounwind memory(none)
declare float @lml_ceilf(float) nounwind memory(none)
declare double @lml_trunc(double) nounwind memory(none)
declare double @lml_rint(double) nounwind memory(none)

define hidden double @floor(double %x) #0 {
entry:
  %result = call double @lml_floor(double %x)
  ret double %result
}

define hidden float @floorf(float %x) #0 {
entry:
  %result = call float @lml_floorf(float %x)
  ret float %result
}

define hidden double @ceil(double %x) #0 {
entry:
  %result = call double @lml_ceil(double %x)
  ret double %result
}

define hidden float @ceilf(float %x) #0 {
entry:
  %result = call float @lml_ceilf(float %x)
  ret float %result
}

define hidden double @trunc(double %x) #0 {
entry:
  %result = call double @lml_trunc(double %x)
  ret double %result
}

define hidden float @truncf(float %x) #0 {
entry:
  %wide = fpext float %x to double
  %rounded = call double @lml_trunc(double %wide)
  %result = fptrunc double %rounded to float
  ret float %result
}

define hidden double @roundeven(double %x) #0 {
entry:
  %result = call double @lml_rint(double %x)
  ret double %result
}

define hidden float @roundevenf(float %x) #0 {
entry:
  %wide = fpext float %x to double
  %rounded = call double @lml_rint(double %wide)
  %result = fptrunc double %rounded to float
  ret float %result
}

attributes #0 = { nounwind memory(none) "no-builtins" }
attributes #1 = { alwaysinline nounwind memory(none) "no-builtins" }
