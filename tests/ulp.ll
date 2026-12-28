; Shared test comparisons. Equal NaNs compare successfully regardless of payload.
; Zeros and infinities require matching signs, including with a nonzero tolerance.

define hidden i1 @test_ulp64_le(double %got, i64 %exp_bits, i64 %max_ulp) nounwind memory(none) {
entry:
  %bits = bitcast double %got to i64
  %g = and i64 %bits, 9223372036854775807
  %e = and i64 %exp_bits, 9223372036854775807
  %gnan = icmp ugt i64 %g, 9218868437227405312
  %enan = icmp ugt i64 %e, 9218868437227405312
  %both_nan = and i1 %gnan, %enan
  %equal = icmp eq i64 %bits, %exp_bits
  %exact = or i1 %equal, %both_nan
  ; Only nonzero finite values of the same sign admit a ULP tolerance.
  %gm = sub i64 %g, 1
  %em = sub i64 %e, 1
  %gf = icmp ult i64 %gm, 9218868437227405311
  %ef = icmp ult i64 %em, 9218868437227405311
  %finite = and i1 %gf, %ef
  %xor = xor i64 %bits, %exp_bits
  %same_sign = icmp sge i64 %xor, 0
  %compare = and i1 %finite, %same_sign
  br i1 %compare, label %distance, label %special
special:
  ret i1 %exact
distance:
  %ge = icmp uge i64 %g, %e
  %a = sub i64 %g, %e
  %b = sub i64 %e, %g
  %diff = select i1 %ge, i64 %a, i64 %b
  %ok = icmp ule i64 %diff, %max_ulp
  ret i1 %ok
}

define hidden i1 @test_ulp32_le(float %got, i32 %exp_bits, i32 %max_ulp) nounwind memory(none) {
entry:
  %bits = bitcast float %got to i32
  %g = and i32 %bits, 2147483647
  %e = and i32 %exp_bits, 2147483647
  %gnan = icmp ugt i32 %g, 2139095040
  %enan = icmp ugt i32 %e, 2139095040
  %both_nan = and i1 %gnan, %enan
  %equal = icmp eq i32 %bits, %exp_bits
  %exact = or i1 %equal, %both_nan
  ; Only nonzero finite values of the same sign admit a ULP tolerance.
  %gm = sub i32 %g, 1
  %em = sub i32 %e, 1
  %gf = icmp ult i32 %gm, 2139095039
  %ef = icmp ult i32 %em, 2139095039
  %finite = and i1 %gf, %ef
  %xor = xor i32 %bits, %exp_bits
  %same_sign = icmp sge i32 %xor, 0
  %compare = and i1 %finite, %same_sign
  br i1 %compare, label %distance, label %special
special:
  ret i1 %exact
distance:
  %ge = icmp uge i32 %g, %e
  %a = sub i32 %g, %e
  %b = sub i32 %e, %g
  %diff = select i1 %ge, i32 %a, i32 %b
  %ok = icmp ule i32 %diff, %max_ulp
  ret i1 %ok
}
