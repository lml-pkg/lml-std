; lml/core (fmt) -- Portable Zero-CRT integer & floating-point parsing and formatting.

%struct.LmlByteBuf = type { ptr, i32, i32 }

declare i32 @lml_buf_push_bytes(ptr captures(none), ptr captures(address), i32) nounwind
declare i64 @llvm.sadd.sat.i64(i64, i64)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)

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

; 2-digit decimal pair LUT for fast base-100 integer formatting
@g_digits200 = private unnamed_addr constant [200 x i8] c"00010203040506070809101112131415161718192021222324252627282930313233343536373839404142434445464748495051525354555657585960616263646566676869707172737475767778798081828384858687888990919293949596979899", align 2

@s_nan = private unnamed_addr constant [4 x i8] c"NaN\00", align 1
@s_inf = private unnamed_addr constant [4 x i8] c"Inf\00", align 1
@s_nan_l = private unnamed_addr constant [4 x i8] c"nan\00", align 1
@s_inf_l = private unnamed_addr constant [4 x i8] c"inf\00", align 1

define internal i64 @skip_ws_n(ptr captures(none) %s, i64 %len) nounwind memory(read) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %adv ]
  %in_b = icmp slt i64 %i, %len
  br i1 %in_b, label %read, label %done
read:
  %p = getelementptr i8, ptr %s, i64 %i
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
  %i1 = add i64 %i, 1
  br label %loop
done:
  ret i64 %i
}

; API: Parse a signed i64 prefix from len bytes, not necessarily terminated. Check success and the end pointer to require full consumption.
define dso_local i32 @lml_parse_i64_slice(ptr %s, i64 %len, ptr captures(address_is_null) %out_end, ptr captures(address_is_null) %out_val) nounwind memory(argmem: readwrite) {
entry:
  %is_null = icmp eq ptr %s, null
  %bad_len = icmp sle i64 %len, 0
  %bad = or i1 %is_null, %bad_len
  br i1 %bad, label %ret0, label %start
start:
  %i0 = call i64 @skip_ws_n(ptr %s, i64 %len)
  %at_end0 = icmp sge i64 %i0, %len
  br i1 %at_end0, label %ret0, label %chk_sign
chk_sign:
  %p0 = getelementptr i8, ptr %s, i64 %i0
  %c0 = load i8, ptr %p0, align 1
  %is_neg = icmp eq i8 %c0, 45 ; '-'
  %is_pos = icmp eq i8 %c0, 43 ; '+'
  %has_sgn = or i1 %is_neg, %is_pos
  %i1 = add i64 %i0, 1
  %i_dig = select i1 %has_sgn, i64 %i1, i64 %i0
  ; INT64_MAX = 9223372036854775807 (cutoff=922337203685477580, cutlim=7)
  ; |INT64_MIN| = 9223372036854775808 (cutoff=922337203685477580, cutlim=8)
  %cutlim = select i1 %is_neg, i64 8, i64 7
  br label %loop
loop:
  %i = phi i64 [ %i_dig, %chk_sign ], [ %i_next, %step ]
  %acc = phi i64 [ 0, %chk_sign ], [ %acc1, %step ]
  %nd = phi i64 [ 0, %chk_sign ], [ %nd1, %step ]
  %has_c = icmp slt i64 %i, %len
  br i1 %has_c, label %read_c, label %finish
read_c:
  %pc = getelementptr i8, ptr %s, i64 %i
  %ch = load i8, ptr %pc, align 1
  %d0 = sub i8 %ch, 48
  %is_dig = icmp ule i8 %d0, 9
  br i1 %is_dig, label %chk_ovf, label %finish
chk_ovf:
  %d64 = zext i8 %d0 to i64
  %gt_cut = icmp ugt i64 %acc, 922337203685477580
  %eq_cut = icmp eq i64 %acc, 922337203685477580
  %gt_lim = icmp ugt i64 %d64, %cutlim
  %ovf_eq = and i1 %eq_cut, %gt_lim
  %ovf = or i1 %gt_cut, %ovf_eq
  br i1 %ovf, label %ret0, label %step
step:
  %a10 = mul i64 %acc, 10
  %acc1 = add i64 %a10, %d64
  %nd1 = add i64 %nd, 1
  %i_next = add i64 %i, 1
  br label %loop
finish:
  %ok = icmp sgt i64 %nd, 0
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
  %p_end = getelementptr i8, ptr %s, i64 %i
  store ptr %p_end, ptr %out_end, align 8
  br label %ret1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; API: Parse a signed i64 prefix from NUL-terminated bytes. Check success and the end pointer to require full consumption.
define dso_local i32 @lml_parse_i64(ptr %s, ptr captures(address_is_null) %out_end, ptr captures(address_is_null) %out_val) nounwind memory(argmem: readwrite) {
entry:
  %r = call i32 @lml_parse_i64_slice(ptr %s, i64 9223372036854775807, ptr %out_end, ptr %out_val)
  ret i32 %r
}

; Exact decimal arithmetic shared by parsing and printing. Limbs are little
; endian in base 10^9. Multipliers are at most 2^29, so a product plus carry
; fits in i64 and the final carry needs at most one additional limb.
define internal i32 @dec_mul(ptr captures(none) %a, i32 %n, i64 %factor) nounwind memory(argmem: readwrite) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %loop ]
  %carry = phi i64 [ 0, %entry ], [ %q, %loop ]
  %p = getelementptr i32, ptr %a, i32 %i
  %x = load i32, ptr %p, align 4
  %wide = zext i32 %x to i64
  %prod = mul i64 %wide, %factor
  %sum = add i64 %prod, %carry
  %q = udiv i64 %sum, 1000000000
  %r = urem i64 %sum, 1000000000
  %low = trunc i64 %r to i32
  store i32 %low, ptr %p, align 4
  %next = add i32 %i, 1
  %more = icmp ult i32 %next, %n
  br i1 %more, label %loop, label %finish
finish:
  %extra = icmp ne i64 %q, 0
  br i1 %extra, label %extend, label %done
extend:
  %last = getelementptr i32, ptr %a, i32 %n
  %hi = trunc i64 %q to i32
  store i32 %hi, ptr %last, align 4
  %longer = add i32 %n, 1
  ret i32 %longer
done:
  ret i32 %n
}

@powers5 = private unnamed_addr constant [13 x i32] [
  i32 1, i32 5, i32 25, i32 125, i32 625, i32 3125, i32 15625,
  i32 78125, i32 390625, i32 1953125, i32 9765625, i32 48828125, i32 244140625
]

; Multiply by 2^shift exactly. For negative shifts multiply by 5^(-shift)
; instead and let the caller add shift to its decimal exponent. Return the
; number of unpacked digits (least significant first, numeric bytes 0..9).
define internal i32 @dec_scale(ptr captures(none) %a, i32 %count, i32 %shift, ptr captures(none) %digits) nounwind memory(argmem: readwrite) {
entry:
  %negative = icmp slt i32 %shift, 0
  %neg = sub i32 0, %shift
  %steps = select i1 %negative, i32 %neg, i32 %shift
  %chunk = select i1 %negative, i32 12, i32 29
  br label %scale
scale:
  %n = phi i32 [ %count, %entry ], [ %new, %multiply ]
  %left = phi i32 [ %steps, %entry ], [ %rest, %multiply ]
  %finished = icmp eq i32 %left, 0
  br i1 %finished, label %limb, label %choose
choose:
  %small = icmp ult i32 %left, %chunk
  %step = select i1 %small, i32 %left, i32 %chunk
  br i1 %negative, label %five, label %two
five:
  %fp = getelementptr [13 x i32], ptr @powers5, i32 0, i32 %step
  %f = load i32, ptr %fp, align 4
  br label %multiply
two:
  %t = shl i32 1, %step
  br label %multiply
multiply:
  %factor = phi i32 [ %f, %five ], [ %t, %two ]
  %wide = zext i32 %factor to i64
  %new = call i32 @dec_mul(ptr %a, i32 %n, i64 %wide)
  %rest = sub i32 %left, %step
  br label %scale
limb:
  %i = phi i32 [ 0, %scale ], [ %next, %advance ]
  %p = getelementptr i32, ptr %a, i32 %i
  %v = load i32, ptr %p, align 4
  %base = mul i32 %i, 9
  %next = add i32 %i, 1
  %last = icmp eq i32 %next, %n
  br label %digit
digit:
  %j = phi i32 [ 0, %limb ], [ %j1, %advance ]
  %x = phi i32 [ %v, %limb ], [ %q, %advance ]
  %q = udiv i32 %x, 10
  %r = urem i32 %x, 10
  %d = trunc i32 %r to i8
  %idx = add i32 %base, %j
  %dst = getelementptr i8, ptr %digits, i32 %idx
  store i8 %d, ptr %dst, align 1
  %empty = icmp eq i32 %q, 0
  %end = and i1 %last, %empty
  br i1 %end, label %done, label %advance
advance:
  %j1 = add i32 %j, 1
  %full = icmp eq i32 %j1, 9
  br i1 %full, label %limb, label %digit
done:
  %length = add i32 %idx, 1
  ret i32 %length
}

; Any nonzero digit in [0, count)? A nonpositive count is an empty range.
define internal i1 @dec_sticky(ptr captures(none) %digits, i32 %count) nounwind memory(read) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %read ]
  %more = icmp slt i32 %i, %count
  br i1 %more, label %read, label %zero
read:
  %p = getelementptr i8, ptr %digits, i32 %i
  %d = load i8, ptr %p, align 1
  %nz = icmp ne i8 %d, 0
  %next = add i32 %i, 1
  br i1 %nz, label %yes, label %loop
yes:
  ret i1 true
zero:
  ret i1 false
}

; Convert a nonzero decimal prefix to positive IEEE bits. All binary64
; midpoints have at most 768 significant decimal digits (at most 54 bits
; times 5^1075, or an integer of at most 309 digits). Hence no boundary
; can lie strictly inside the 800-digit prefix interval. A discarded tail
; matters only when the prefix itself is a midpoint.
define internal i64 @decimal_bits(ptr captures(none) %prefix, i32 %nd, i32 %order, i1 %tail, i1 %single) nounwind memory(read) {
entry:
  ; At most 800 input digits plus 5^971 or 2^1075 (< 1480 digits).
  %a = alloca [168 x i32], align 4
  %digits = alloca [1512 x i8], align 1
  %p = select i1 %single, i32 23, i32 52
  %maxshift = select i1 %single, i32 150, i32 1075
  %infinity = select i1 %single, i64 2139095040, i64 9218868437227405312
  %minorder = select i1 %single, i32 -46, i32 -324
  %maxorder = select i1 %single, i32 38, i32 308
  %tiny = icmp slt i32 %order, %minorder
  br i1 %tiny, label %zero, label %check
zero:
  ret i64 0
check:
  %huge = icmp sgt i32 %order, %maxorder
  br i1 %huge, label %inf, label %init
inf:
  ret i64 %infinity
init:
  ; Pack the leading (possibly short) group, then groups of nine.
  %last = sub i32 %nd, 1
  %groups = udiv i32 %last, 9
  %count = add i32 %groups, 1
  %first = urem i32 %last, 9
  br label %pack
pack:
  %i = phi i32 [ 0, %init ], [ %next, %pack ], [ %next, %save ]
  %group = phi i32 [ %groups, %init ], [ %group, %pack ], [ %prev, %save ]
  %left = phi i32 [ %first, %init ], [ %less, %pack ], [ 8, %save ]
  %acc = phi i32 [ 0, %init ], [ %sum, %pack ], [ 0, %save ]
  %src = getelementptr i8, ptr %prefix, i32 %i
  %byte = load i8, ptr %src, align 1
  %d = zext i8 %byte to i32
  %ten = mul i32 %acc, 10
  %sum = add i32 %ten, %d
  %next = add i32 %i, 1
  %less = sub i32 %left, 1
  %full = icmp eq i32 %left, 0
  br i1 %full, label %save, label %pack
save:
  %dst = getelementptr i32, ptr %a, i32 %group
  store i32 %sum, ptr %dst, align 4
  %prev = sub i32 %group, 1
  %packed = icmp eq i32 %group, 0
  br i1 %packed, label %scale, label %pack
scale:
  ; floor(order * log2(10)) estimated within one bit. Two extra bits
  ; guarantee a guard bit even at the upper estimate. Clamp to half the
  ; smallest subnormal spacing. The scaled value is below 2^(p+8).
  %product = mul i32 %order, 217706
  %estimate = ashr i32 %product, 16
  %extra = add i32 %p, 2
  %raw = sub i32 %extra, %estimate
  %subnormal = icmp sgt i32 %raw, %maxshift
  %shift = select i1 %subnormal, i32 %maxshift, i32 %raw
  %n = call i32 @dec_scale(ptr %a, i32 %count, i32 %shift, ptr %digits)
  %e = sub i32 %order, %last
  %negative = icmp slt i32 %shift, 0
  %adjust = select i1 %negative, i32 %shift, i32 0
  %exp = add i32 %e, %adjust
  %point = sub i32 0, %exp
  br label %integer
integer:
  %j = phi i32 [ %n, %scale ], [ %idx, %append ]
  %v = phi i64 [ 0, %scale ], [ %v1, %append ]
  %more = icmp sgt i32 %j, %point
  br i1 %more, label %digit, label %fraction
digit:
  %idx = sub i32 %j, 1
  %pad = icmp slt i32 %idx, 0
  br i1 %pad, label %append, label %read
read:
  %dp = getelementptr i8, ptr %digits, i32 %idx
  %ch = load i8, ptr %dp, align 1
  %val = zext i8 %ch to i64
  br label %append
append:
  %add = phi i64 [ 0, %digit ], [ %val, %read ]
  %v10 = mul i64 %v, 10
  %v1 = add i64 %v10, %add
  br label %integer
fraction:
  %zero_int = icmp eq i64 %v, 0
  br i1 %zero_int, label %zero, label %prepare
prepare:
  %frac = call i1 @dec_sticky(ptr %digits, i32 %point)
  %sticky = or i1 %frac, %tail
  %pw = zext i32 %p to i64
  %limit = shl i64 4, %pw
  %base = sub i32 %maxshift, %shift
  br label %normalize
normalize:
  %q = phi i64 [ %v, %prepare ], [ %half, %reduce ]
  %s = phi i1 [ %sticky, %prepare ], [ %s1, %reduce ]
  %ex = phi i32 [ %base, %prepare ], [ %ex1, %reduce ]
  %half = lshr i64 %q, 1
  %bit = trunc i64 %q to i1
  %big = icmp uge i64 %q, %limit
  br i1 %big, label %reduce, label %round
reduce:
  %s1 = or i1 %s, %bit
  %ex1 = add i32 %ex, 1
  br label %normalize
round:
  ; Add the implicit bit into the biased exponent. This also handles
  ; the subnormal transition and carry out of the rounded significand.
  %odd = trunc i64 %half to i1
  %above = or i1 %odd, %s
  %up = and i1 %bit, %above
  %inc = zext i1 %up to i64
  %rounded = add i64 %half, %inc
  %ew = zext i32 %ex to i64
  %high = shl i64 %ew, %pw
  %bits = add i64 %high, %rounded
  %over = icmp uge i64 %bits, %infinity
  %result = select i1 %over, i64 %infinity, i64 %bits
  ret i64 %result
}

; Use a single hardware rounding only when both operands are exact.
define internal i64 @convert_decimal(ptr captures(none) %prefix, i32 %nd, i64 %mant, i64 %order, i1 %tail, i1 %single) nounwind memory(read) {
entry:
  %empty = icmp eq i32 %nd, 0
  %tiny = icmp slt i64 %order, -324
  %zero = or i1 %empty, %tiny
  br i1 %zero, label %underflow, label %range
underflow:
  ret i64 0
range:
  %huge = icmp sgt i64 %order, 308
  br i1 %huge, label %overflow, label %check
overflow:
  %inf = select i1 %single, i64 2139095040, i64 9218868437227405312
  ret i64 %inf
check:
  %e = trunc i64 %order to i32
  %diff = sub i32 %e, %nd
  %power = add i32 %diff, 1
  %biased = add i32 %power, 22
  %small = icmp ule i32 %biased, 44
  %short = icmp ule i32 %nd, 16
  %exact = icmp ule i64 %mant, 9007199254740992
  %ok = and i1 %short, %exact
  %fast = and i1 %ok, %small
  %use = select i1 %single, i1 false, i1 %fast
  br i1 %use, label %quick, label %slow
quick:
  %md = uitofp i64 %mant to double
  %neg = icmp slt i32 %power, 0
  %inv = sub i32 0, %power
  %idx = select i1 %neg, i32 %inv, i32 %power
  %ptr = getelementptr [23 x double], ptr @g_pow10, i32 0, i32 %idx
  %scale = load double, ptr %ptr, align 8
  br i1 %neg, label %divide, label %multiply
divide:
  %q = fdiv double %md, %scale
  br label %finish
multiply:
  %prod = fmul double %md, %scale
  br label %finish
finish:
  %v = phi double [ %q, %divide ], [ %prod, %multiply ]
  %bits = bitcast double %v to i64
  ret i64 %bits
slow:
  %result = call i64 @decimal_bits(ptr %prefix, i32 %nd, i32 %e, i1 %tail, i1 %single)
  ret i64 %result
}

define internal i32 @parse_fp(ptr %s, i64 %len, ptr captures(address_is_null) %out_end, ptr captures(address_is_null) %out_val, i1 %single) nounwind memory(argmem: readwrite) {
entry:
  %prefix = alloca [800 x i8], align 1
  %is_null = icmp eq ptr %s, null
  %bad_len = icmp sle i64 %len, 0
  %bad = or i1 %is_null, %bad_len
  br i1 %bad, label %ret0, label %start
start:
  %i0 = call i64 @skip_ws_n(ptr %s, i64 %len)
  %at_end0 = icmp sge i64 %i0, %len
  br i1 %at_end0, label %ret0, label %chk_sign
chk_sign:
  %p0 = getelementptr i8, ptr %s, i64 %i0
  %c0 = load i8, ptr %p0, align 1
  %is_neg = icmp eq i8 %c0, 45 ; '-'
  %is_pos = icmp eq i8 %c0, 43 ; '+'
  %has_sgn = or i1 %is_neg, %is_pos
  %i1 = add i64 %i0, 1
  %i_start = select i1 %has_sgn, i64 %i1, i64 %i0
  %at_end1 = icmp sge i64 %i_start, %len
  br i1 %at_end1, label %ret0, label %chk_lead

chk_lead:
  %ps0 = getelementptr i8, ptr %s, i64 %i_start
  %cs0 = load i8, ptr %ps0, align 1
  %lead = sub i8 %cs0, 48
  %digit0 = icmp ule i8 %lead, 9
  %dot0 = icmp eq i8 %cs0, 46
  %numeric = or i1 %digit0, %dot0
  br i1 %numeric, label %scan, label %chk_special

; Significant count includes discarded digits, fractional count includes
; leading zeros. Their difference is independent of the prefix capacity.
scan:
  %ie0 = phi i64 [ %i_start, %chk_lead ], [ %next, %advance ]
  %dot = phi i1 [ false, %chk_lead ], [ %dot1, %advance ]
  %seen = phi i1 [ false, %chk_lead ], [ %seen1, %advance ]
  %frac = phi i64 [ 0, %chk_lead ], [ %frac1, %advance ]
  %sig = phi i64 [ 0, %chk_lead ], [ %sig1, %advance ]
  %mant = phi i64 [ 0, %chk_lead ], [ %mant1, %advance ]
  %tail = phi i1 [ false, %chk_lead ], [ %tail1, %advance ]
  %has = icmp slt i64 %ie0, %len
  br i1 %has, label %read, label %finish_mant
read:
  %sp = getelementptr i8, ptr %s, i64 %ie0
  %ch = load i8, ptr %sp, align 1
  %d = sub i8 %ch, 48
  %digit = icmp ule i8 %d, 9
  %period = icmp eq i8 %ch, 46
  %newdot = select i1 %dot, i1 false, i1 %period
  %valid = or i1 %digit, %newdot
  br i1 %valid, label %accept, label %finish_mant
accept:
  %dot1 = or i1 %dot, %period
  %seen1 = or i1 %seen, %digit
  %after = zext i1 %dot to i64
  %frac1 = add i64 %frac, %after
  %started = icmp ne i64 %sig, 0
  %nz = icmp ne i8 %d, 0
  %keep = or i1 %started, %nz
  %significant = and i1 %digit, %keep
  %inc = zext i1 %significant to i64
  %sig1 = add i64 %sig, %inc
  %fits = icmp ult i64 %sig, 800
  %save = and i1 %fits, %significant
  br i1 %save, label %record, label %skip
record:
  %slot = getelementptr i8, ptr %prefix, i64 %sig
  store i8 %d, ptr %slot, align 1
  ; Only used for inputs with at most 16 significant digits.
  %ten = mul i64 %mant, 10
  %wide = zext i8 %d to i64
  %sum = add i64 %ten, %wide
  br label %advance
skip:
  %discarded = and i1 %significant, %nz
  %sticky = or i1 %tail, %discarded
  br label %advance
advance:
  %mant1 = phi i64 [ %sum, %record ], [ %mant, %skip ]
  %tail1 = phi i1 [ %tail, %record ], [ %sticky, %skip ]
  %next = add i64 %ie0, 1
  br label %scan
finish_mant:
  %decimal = sub i64 %sig, %frac
  %exp_e = sub i64 %decimal, 1
  %long = icmp ugt i64 %sig, 800
  %nd0 = trunc i64 %sig to i32
  %nd = select i1 %long, i32 800, i32 %nd0
  br i1 %seen, label %chk_exp, label %ret0

; Cold special values: NaN / Inf / Infinity
chk_special:
  %cs0l = or i8 %cs0, 32
  %is_n = icmp eq i8 %cs0l, 110 ; 'n'
  br i1 %is_n, label %try_nan_1, label %chk_inf_0

try_nan_1:
  %in1 = add i64 %i_start, 1
  %ok_n1 = icmp slt i64 %in1, %len
  br i1 %ok_n1, label %nan_c1, label %ret0
nan_c1:
  %pn1 = getelementptr i8, ptr %s, i64 %in1
  %cn1 = load i8, ptr %pn1, align 1
  %cn1l = or i8 %cn1, 32
  %is_na = icmp eq i8 %cn1l, 97 ; 'a'
  br i1 %is_na, label %try_nan_2, label %ret0
try_nan_2:
  %in2 = add i64 %i_start, 2
  %ok_n2 = icmp slt i64 %in2, %len
  br i1 %ok_n2, label %nan_c2, label %ret0
nan_c2:
  %pn2 = getelementptr i8, ptr %s, i64 %in2
  %cn2 = load i8, ptr %pn2, align 1
  %cn2l = or i8 %cn2, 32
  %is_nan = icmp eq i8 %cn2l, 110 ; 'n'
  br i1 %is_nan, label %ret_nan, label %ret0
ret_nan:
  %nan_end = add i64 %i_start, 3
  %nan_val = select i1 %single, i64 2143289344, i64 9221120237041090560
  br label %store_res

chk_inf_0:
  %is_i = icmp eq i8 %cs0l, 105 ; 'i'
  br i1 %is_i, label %try_inf_1, label %ret0
try_inf_1:
  %ii1 = add i64 %i_start, 1
  %ok_i1 = icmp slt i64 %ii1, %len
  br i1 %ok_i1, label %inf_c1, label %ret0
inf_c1:
  %pi1 = getelementptr i8, ptr %s, i64 %ii1
  %ci1 = load i8, ptr %pi1, align 1
  %ci1l = or i8 %ci1, 32
  %is_in = icmp eq i8 %ci1l, 110 ; 'n'
  br i1 %is_in, label %try_inf_2, label %ret0
try_inf_2:
  %ii2 = add i64 %i_start, 2
  %ok_i2 = icmp slt i64 %ii2, %len
  br i1 %ok_i2, label %inf_c2, label %ret0
inf_c2:
  %pi2 = getelementptr i8, ptr %s, i64 %ii2
  %ci2 = load i8, ptr %pi2, align 1
  %ci2l = or i8 %ci2, 32
  %is_inf = icmp eq i8 %ci2l, 102 ; 'f'
  br i1 %is_inf, label %try_inf_3, label %ret0
try_inf_3:
  %ii3 = add i64 %i_start, 3
  %ok_i3 = icmp slt i64 %ii3, %len
  br i1 %ok_i3, label %inf_c3, label %ret_inf_3
inf_c3:
  %pi3 = getelementptr i8, ptr %s, i64 %ii3
  %ci3 = load i8, ptr %pi3, align 1
  %ci3l = or i8 %ci3, 32
  %is_i3 = icmp eq i8 %ci3l, 105 ; 'i'
  br i1 %is_i3, label %try_inf_4, label %ret_inf_3
try_inf_4:
  %ii4 = add i64 %i_start, 4
  %ok_i4 = icmp slt i64 %ii4, %len
  br i1 %ok_i4, label %inf_c4, label %ret_inf_3
inf_c4:
  %pi4 = getelementptr i8, ptr %s, i64 %ii4
  %ci4 = load i8, ptr %pi4, align 1
  %ci4l = or i8 %ci4, 32
  %is_i4 = icmp eq i8 %ci4l, 110 ; 'n'
  br i1 %is_i4, label %try_inf_5, label %ret_inf_3
try_inf_5:
  %ii5 = add i64 %i_start, 5
  %ok_i5 = icmp slt i64 %ii5, %len
  br i1 %ok_i5, label %inf_c5, label %ret_inf_3
inf_c5:
  %pi5 = getelementptr i8, ptr %s, i64 %ii5
  %ci5 = load i8, ptr %pi5, align 1
  %ci5l = or i8 %ci5, 32
  %is_i5 = icmp eq i8 %ci5l, 105 ; 'i'
  br i1 %is_i5, label %try_inf_6, label %ret_inf_3
try_inf_6:
  %ii6 = add i64 %i_start, 6
  %ok_i6 = icmp slt i64 %ii6, %len
  br i1 %ok_i6, label %inf_c6, label %ret_inf_3
inf_c6:
  %pi6 = getelementptr i8, ptr %s, i64 %ii6
  %ci6 = load i8, ptr %pi6, align 1
  %ci6l = or i8 %ci6, 32
  %is_i6 = icmp eq i8 %ci6l, 116 ; 't'
  br i1 %is_i6, label %try_inf_7, label %ret_inf_3
try_inf_7:
  %ii7 = add i64 %i_start, 7
  %ok_i7 = icmp slt i64 %ii7, %len
  br i1 %ok_i7, label %inf_c7, label %ret_inf_3
inf_c7:
  %pi7 = getelementptr i8, ptr %s, i64 %ii7
  %ci7 = load i8, ptr %pi7, align 1
  %ci7l = or i8 %ci7, 32
  %is_i7 = icmp eq i8 %ci7l, 121 ; 'y'
  br i1 %is_i7, label %ret_inf_8, label %ret_inf_3
ret_inf_3:
  %inf_val3 = select i1 %single, i64 2139095040, i64 9218868437227405312
  br label %store_res
ret_inf_8:
  %ii8 = add i64 %i_start, 8
  %inf_val8 = select i1 %single, i64 2139095040, i64 9218868437227405312
  br label %store_res

chk_exp:
  %has_ce = icmp slt i64 %ie0, %len
  br i1 %has_ce, label %chk_e_char, label %build_val
chk_e_char:
  %pe0 = getelementptr i8, ptr %s, i64 %ie0
  %ce = load i8, ptr %pe0, align 1
  %cel = or i8 %ce, 32
  %is_e = icmp eq i8 %cel, 101 ; 'e' / 'E'
  br i1 %is_e, label %parse_exp, label %build_val
parse_exp:
  %ie1 = add nuw i64 %ie0, 1
  %has_es = icmp slt i64 %ie1, %len
  br i1 %has_es, label %parse_exp_sign, label %build_val
parse_exp_sign:
  %pe1 = getelementptr i8, ptr %s, i64 %ie1
  %ces = load i8, ptr %pe1, align 1
  %eneg = icmp eq i8 %ces, 45
  %epos = icmp eq i8 %ces, 43
  %ehas_s = or i1 %eneg, %epos
  %ie2 = add nuw i64 %ie1, 1
  %ie_d = select i1 %ehas_s, i64 %ie2, i64 %ie1
  br label %exp_loop
exp_loop:
  %iex = phi i64 [ %ie_d, %parse_exp_sign ], [ %iex_n, %exp_step ]
  %ev = phi i64 [ 0, %parse_exp_sign ], [ %ev1, %exp_step ]
  %has_ex = icmp slt i64 %iex, %len
  br i1 %has_ex, label %exp_read, label %exp_done
exp_read:
  %pex = getelementptr i8, ptr %s, i64 %iex
  %cex = load i8, ptr %pex, align 1
  %dex = sub i8 %cex, 48
  %is_dex = icmp ule i8 %dex, 9
  br i1 %is_dex, label %exp_step, label %exp_done
exp_step:
  %dex64 = zext i8 %dex to i64
  %ev10 = mul i64 %ev, 10
  %ev_a = add i64 %ev10, %dex64
  %too_large = icmp ugt i64 %ev, 922337203685477580
  %negative = icmp slt i64 %ev_a, 0
  %overflow = or i1 %too_large, %negative
  %ev1 = select i1 %overflow, i64 9223372036854775807, i64 %ev_a
  %iex_n = add nuw i64 %iex, 1
  br label %exp_loop
exp_done:
  %has_ed = icmp ne i64 %iex, %ie_d
  %ev_neg = sub i64 0, %ev
  %ev_s = select i1 %eneg, i64 %ev_neg, i64 %ev
  %exp_sum = call i64 @llvm.sadd.sat.i64(i64 %exp_e, i64 %ev_s)
  %ie_fin = select i1 %has_ed, i64 %iex, i64 %ie0
  br label %build_val
build_val:
  %end_idx_f = phi i64 [ %ie0, %chk_exp ], [ %ie0, %chk_e_char ], [ %ie0, %parse_exp ], [ %ie_fin, %exp_done ]
  %order = phi i64 [ %exp_e, %chk_exp ], [ %exp_e, %chk_e_char ], [ %exp_e, %parse_exp ], [ %exp_sum, %exp_done ]
  %fval = call i64 @convert_decimal(ptr %prefix, i32 %nd, i64 %mant, i64 %order, i1 %tail, i1 %single)
  br label %store_res
store_res:
  %mag = phi i64 [ %nan_val, %ret_nan ], [ %inf_val3, %ret_inf_3 ], [ %inf_val8, %ret_inf_8 ], [ %fval, %build_val ]
  %end_idx = phi i64 [ %nan_end, %ret_nan ], [ %ii3, %ret_inf_3 ], [ %ii8, %ret_inf_8 ], [ %end_idx_f, %build_val ]
  %has_ov = icmp ne ptr %out_val, null
  br i1 %has_ov, label %st_v, label %chk_oe
st_v:
  %signbit = select i1 %single, i64 2147483648, i64 -9223372036854775808
  %sign = select i1 %is_neg, i64 %signbit, i64 0
  %bits = or i64 %mag, %sign
  br i1 %single, label %store32, label %store64
store32:
  %bits32 = trunc i64 %bits to i32
  store i32 %bits32, ptr %out_val, align 4
  br label %chk_oe
store64:
  store i64 %bits, ptr %out_val, align 8
  br label %chk_oe
chk_oe:
  %has_oe = icmp ne ptr %out_end, null
  br i1 %has_oe, label %st_e, label %ret1
st_e:
  %p_end = getelementptr i8, ptr %s, i64 %end_idx
  store ptr %p_end, ptr %out_end, align 8
  br label %ret1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; API: Parse a double prefix from len bytes, not necessarily terminated. Check success and the end pointer to require full consumption.
define dso_local i32 @lml_parse_f64_slice(ptr %s, i64 %len, ptr captures(address_is_null) %out_end, ptr captures(address_is_null) %out_val) nounwind memory(argmem: readwrite) {
entry:
  %ok = call i32 @parse_fp(ptr %s, i64 %len, ptr %out_end, ptr %out_val, i1 false)
  ret i32 %ok
}

; API: Parse a double prefix from NUL-terminated bytes. Check success and the end pointer to require full consumption.
define dso_local i32 @lml_parse_f64(ptr %s, ptr captures(address_is_null) %out_end, ptr captures(address_is_null) %out_val) nounwind memory(argmem: readwrite) {
entry:
  %ok = call i32 @parse_fp(ptr %s, i64 9223372036854775807, ptr %out_end, ptr %out_val, i1 false)
  ret i32 %ok
}

; API: Parse a float prefix from NUL-terminated bytes. Check success and the end pointer to require full consumption.
define dso_local i32 @lml_parse_f32(ptr %s, ptr captures(address_is_null) %out_end, ptr captures(address_is_null) %out_val) nounwind memory(argmem: readwrite) {
entry:
  %ok = call i32 @parse_fp(ptr %s, i64 9223372036854775807, ptr %out_end, ptr %out_val, i1 true)
  ret i32 %ok
}

; ============================================================================
; Formatting into LmlByteBuf (2-digit LUT + single push_bytes)
; ============================================================================

; Internal helper: formats unsigned i64 backwards ending at %end_ptr (needs >= 20 bytes before %end_ptr).
; Returns pointer to the first ASCII digit written.
define internal ptr @fmt_u64_back(ptr %end_ptr, i64 %v) nounwind memory(read, argmem: write) {
entry:
  %ge100 = icmp uge i64 %v, 100
  br i1 %ge100, label %loop100, label %tail
loop100:
  %cur = phi i64 [ %v, %entry ], [ %q, %loop100 ]
  %p = phi ptr [ %end_ptr, %entry ], [ %p2, %loop100 ]
  %q = udiv i64 %cur, 100
  %r = urem i64 %cur, 100
  %off = shl nuw i64 %r, 1
  %lp = getelementptr [200 x i8], ptr @g_digits200, i64 0, i64 %off
  %pair = load i16, ptr %lp, align 1
  %p2 = getelementptr i8, ptr %p, i64 -2
  store i16 %pair, ptr %p2, align 1
  %more = icmp uge i64 %q, 100
  br i1 %more, label %loop100, label %tail
tail:
  %rem = phi i64 [ %v, %entry ], [ %q, %loop100 ]
  %pt = phi ptr [ %end_ptr, %entry ], [ %p2, %loop100 ]
  %ge10 = icmp uge i64 %rem, 10
  br i1 %ge10, label %two_dig, label %one_dig
two_dig:
  %off2 = shl nuw i64 %rem, 1
  %lp2 = getelementptr [200 x i8], ptr @g_digits200, i64 0, i64 %off2
  %pair2 = load i16, ptr %lp2, align 1
  %pt2 = getelementptr i8, ptr %pt, i64 -2
  store i16 %pair2, ptr %pt2, align 1
  ret ptr %pt2
one_dig:
  %d8 = trunc i64 %rem to i8
  %ch = add i8 %d8, 48
  %pt1 = getelementptr i8, ptr %pt, i64 -1
  store i8 %ch, ptr %pt1, align 1
  ret ptr %pt1
}

; API: Append unsigned base-10 digits to an initialized ByteBuf. The buffer may move.
define dso_local void @lml_fmt_u64(ptr captures(none) %buf, i64 %v) nounwind {
entry:
  %tmp = alloca [64 x i8], align 2
  %endp = getelementptr [64 x i8], ptr %tmp, i64 0, i64 64
  %startp = call ptr @fmt_u64_back(ptr %endp, i64 %v)
  %end_i = ptrtoaddr ptr %endp to i64
  %st_i = ptrtoaddr ptr %startp to i64
  %cnt64 = sub i64 %end_i, %st_i
  %cnt = trunc i64 %cnt64 to i32
  %pb = call i32 @lml_buf_push_bytes(ptr %buf, ptr %startp, i32 %cnt)
  ret void
}

; API: Append signed base-10 digits including any minus sign to an initialized ByteBuf; reload its data pointer afterwards.
define dso_local void @lml_fmt_i64(ptr captures(none) %buf, i64 %v) nounwind {
entry:
  %tmp = alloca [64 x i8], align 2
  %neg = icmp slt i64 %v, 0
  %nv = sub i64 0, %v
  %uv = select i1 %neg, i64 %nv, i64 %v
  %endp = getelementptr [64 x i8], ptr %tmp, i64 0, i64 64
  %p0 = call ptr @fmt_u64_back(ptr %endp, i64 %uv)
  br i1 %neg, label %add_sign, label %emit
add_sign:
  %pm = getelementptr i8, ptr %p0, i64 -1
  store i8 45, ptr %pm, align 1
  br label %emit
emit:
  %startp = phi ptr [ %p0, %entry ], [ %pm, %add_sign ]
  %end_i = ptrtoaddr ptr %endp to i64
  %st_i = ptrtoaddr ptr %startp to i64
  %cnt64 = sub i64 %end_i, %st_i
  %cnt = trunc i64 %cnt64 to i32
  %pb = call i32 @lml_buf_push_bytes(ptr %buf, ptr %startp, i32 %cnt)
  ret void
}

; Round the reversed digit array at position drop. Lower digits are ignored
; by the renderer. The legacy fixed/scientific API rounds ties away from
; zero, while %g and f32_fixed use ties to even.
define internal i32 @dec_round(ptr captures(none) %digits, i32 %n, i32 %drop, i1 %even) nounwind memory(argmem: readwrite) {
entry:
  %none = icmp sle i32 %drop, 0
  %all = icmp sgt i32 %drop, %n
  %skip = or i1 %none, %all
  br i1 %skip, label %same, label %check
check:
  %guard = sub i32 %drop, 1
  %gp = getelementptr i8, ptr %digits, i32 %guard
  %g = load i8, ptr %gp, align 1
  %lower = icmp ult i8 %g, 5
  br i1 %lower, label %same, label %maybe
maybe:
  ; One spare digit also represents the implicit zero when drop == n.
  %extra = getelementptr i8, ptr %digits, i32 %n
  store i8 0, ptr %extra, align 1
  %five = icmp eq i8 %g, 5
  %test = and i1 %five, %even
  br i1 %test, label %tie, label %carry
tie:
  %rp = getelementptr i8, ptr %digits, i32 %drop
  %retained = load i8, ptr %rp, align 1
  %odd = trunc i8 %retained to i1
  %sticky = call i1 @dec_sticky(ptr %digits, i32 %guard)
  %up = or i1 %odd, %sticky
  br i1 %up, label %carry, label %same
carry:
  %i = phi i32 [ %drop, %maybe ], [ %drop, %tie ], [ %next, %carry ]
  %p = getelementptr i8, ptr %digits, i32 %i
  %d = load i8, ptr %p, align 1
  %nine = icmp eq i8 %d, 9
  %inc = add i8 %d, 1
  %out = select i1 %nine, i8 0, i8 %inc
  store i8 %out, ptr %p, align 1
  %next = add i32 %i, 1
  br i1 %nine, label %carry, label %finish
finish:
  %grew = icmp eq i32 %i, %n
  %length = select i1 %grew, i32 %next, i32 %n
  ret i32 %length
same:
  ret i32 %n
}

; Write e[+-]dd or e[+-]ddd. All finite exponents fit in three digits.
define internal i32 @fmt_exponent(ptr captures(none) %dst, i32 %exp) nounwind memory(argmem: write) {
entry:
  store i8 101, ptr %dst, align 1
  %negative = icmp slt i32 %exp, 0
  %sign = select i1 %negative, i8 45, i8 43
  %sp = getelementptr i8, ptr %dst, i32 1
  store i8 %sign, ptr %sp, align 1
  %neg = sub i32 0, %exp
  %abs = select i1 %negative, i32 %neg, i32 %exp
  %big = icmp uge i32 %abs, 100
  %hundreds = udiv i32 %abs, 100
  %h = trunc i32 %hundreds to i8
  %hc = add i8 %h, 48
  %hp = getelementptr i8, ptr %dst, i32 2
  store i8 %hc, ptr %hp, align 1
  %low = urem i32 %abs, 100
  %idx = shl i32 %low, 1
  %from = getelementptr [200 x i8], ptr @g_digits200, i32 0, i32 %idx
  %pair = load i16, ptr %from, align 1
  %off = select i1 %big, i32 3, i32 2
  %to = getelementptr i8, ptr %dst, i32 %off
  store i16 %pair, ptr %to, align 1
  %n = add i32 %off, 2
  ret i32 %n
}

; Render decimal places from high to low inclusive, inserting a point
; before the tenths. Index zero in digits has decimal weight 10^base.
define internal i32 @fmt_places(ptr captures(none) %dst, ptr captures(none) %digits, i32 %n, i32 %base, i32 %high, i32 %low) nounwind memory(argmem: readwrite) {
entry:
  br label %loop
loop:
  %place = phi i32 [ %high, %entry ], [ %prev, %write ]
  %len = phi i32 [ 0, %entry ], [ %next, %write ]
  %point = icmp eq i32 %place, -1
  br i1 %point, label %dot, label %lookup
dot:
  %dp = getelementptr i8, ptr %dst, i32 %len
  store i8 46, ptr %dp, align 1
  %after = add i32 %len, 1
  br label %lookup
lookup:
  %pos = phi i32 [ %len, %loop ], [ %after, %dot ]
  %idx = sub i32 %place, %base
  %inside = icmp ult i32 %idx, %n
  br i1 %inside, label %read, label %write
read:
  %src = getelementptr i8, ptr %digits, i32 %idx
  %d = load i8, ptr %src, align 1
  %ch = add i8 %d, 48
  br label %write
write:
  %byte = phi i8 [ %ch, %read ], [ 48, %lookup ]
  %out = getelementptr i8, ptr %dst, i32 %pos
  store i8 %byte, ptr %out, align 1
  %next = add i32 %pos, 1
  %prev = sub i32 %place, 1
  %more = icmp sgt i32 %place, %low
  br i1 %more, label %loop, label %done
done:
  ret i32 %next
}

; A finite double is mantissa * 2^shift. Its exact decimal expansion
; needs at most 767 digits (53 bits times 5^1074), plus one carry.
define internal i32 @fmt_finite(ptr captures(none) %dst, i64 %mag, i32 %prec, i1 %general, i1 %fixed32) nounwind memory(argmem: write) {
entry:
  %a = alloca [88 x i32], align 4
  %digits = alloca [792 x i8], align 1
  %field64 = lshr i64 %mag, 52
  %field = trunc i64 %field64 to i32
  %fraction = and i64 %mag, 4503599627370495
  %normal = icmp ne i32 %field, 0
  %hidden = select i1 %normal, i64 4503599627370496, i64 0
  %mant = or i64 %fraction, %hidden
  %biased = select i1 %normal, i32 %field, i32 1
  %e2 = sub i32 %biased, 1075
  %zero = icmp eq i64 %mag, 0
  %shift = select i1 %zero, i32 0, i32 %e2
  %rem = urem i64 %mant, 1000000000
  %quot = udiv i64 %mant, 1000000000
  %lo = trunc i64 %rem to i32
  %hi = trunc i64 %quot to i32
  store i32 %lo, ptr %a, align 4
  %second = getelementptr i32, ptr %a, i32 1
  store i32 %hi, ptr %second, align 4
  %small = icmp eq i32 %hi, 0
  %count = select i1 %small, i32 1, i32 2
  %n = call i32 @dec_scale(ptr %a, i32 %count, i32 %shift, ptr %digits)
  %negative = icmp slt i32 %shift, 0
  %base = select i1 %negative, i32 %shift, i32 0
  ; The legacy formatter uses scientific notation at |v| >= 2^64.
  %huge = icmp uge i32 %field, 1087
  %sci = select i1 %fixed32, i1 false, i1 %huge
  %places = sub i32 0, %prec
  %fixed_drop = sub i32 %places, %base
  %sig_drop = sub i32 %n, %prec
  %sci_drop = sub i32 %sig_drop, 1
  %legacy_drop = select i1 %sci, i32 %sci_drop, i32 %fixed_drop
  %drop = select i1 %general, i32 %sig_drop, i32 %legacy_drop
  %even = or i1 %general, %fixed32
  %length = call i32 @dec_round(ptr %digits, i32 %n, i32 %drop, i1 %even)
  %top = sub i32 %length, 1
  %order = add i32 %top, %base
  br i1 %general, label %choose_g, label %render
choose_g:
  ; Choose notation after rounding, then suppress insignificant zeros.
  %tiny = icmp slt i32 %order, -4
  %large = icmp sge i32 %order, %prec
  %gsci = or i1 %tiny, %large
  %first = sub i32 %length, %prec
  %padded = icmp slt i32 %first, 0
  %start = select i1 %padded, i32 0, i32 %first
  br label %trim
trim:
  %i = phi i32 [ %start, %choose_g ], [ %next, %trim ]
  %p = getelementptr i8, ptr %digits, i32 %i
  %d = load i8, ptr %p, align 1
  %z = icmp eq i8 %d, 0
  %more = icmp slt i32 %i, %top
  %skip = and i1 %z, %more
  %next = add i32 %i, 1
  br i1 %skip, label %trim, label %trimmed
trimmed:
  %last_fixed = add i32 %base, %i
  %last_sci = sub i32 %i, %top
  %last = select i1 %gsci, i32 %last_sci, i32 %last_fixed
  %fractional = icmp slt i32 %last, 0
  %glow = select i1 %fractional, i32 %last, i32 0
  br label %render
render:
  %scientific = phi i1 [ %sci, %entry ], [ %gsci, %trimmed ]
  %low = phi i32 [ %places, %entry ], [ %glow, %trimmed ]
  %offset = select i1 %scientific, i32 %order, i32 0
  %weight = sub i32 %base, %offset
  %positive = icmp sgt i32 %order, 0
  %int_top = select i1 %positive, i32 %order, i32 0
  %high = select i1 %scientific, i32 0, i32 %int_top
  %size = call i32 @fmt_places(ptr %dst, ptr %digits, i32 %length, i32 %weight, i32 %high, i32 %low)
  br i1 %scientific, label %exponent, label %done
exponent:
  %ep = getelementptr i8, ptr %dst, i32 %size
  %extra = call i32 @fmt_exponent(ptr %ep, i32 %order)
  %total = add i32 %size, %extra
  ret i32 %total
done:
  ret i32 %size
}

; Longest result is fixed FLT_MAX with sign, point and 12 decimals (53
; bytes). Commit once so even allocation failure cannot expose a prefix.
define internal i32 @fmt_fp(ptr captures(none) %buf, double %v, i32 %requested, i1 %general, i1 %fixed32, i1 %roundtrip) nounwind {
entry:
  %tmp = alloca [64 x i8], align 8
  %bits = bitcast double %v to i64
  %negative = icmp slt i64 %bits, 0
  %mag = and i64 %bits, 9223372036854775807
  %nan = icmp ugt i64 %mag, 9218868437227405312
  %special = icmp uge i64 %mag, 9218868437227405312
  %show_sign = select i1 %nan, i1 %fixed32, i1 true
  %minus = and i1 %negative, %show_sign
  store i8 45, ptr %tmp, align 1
  %off = zext i1 %minus to i32
  %dst = getelementptr i8, ptr %tmp, i32 %off
  br i1 %special, label %literal, label %finite
literal:
  br i1 %roundtrip, label %reject, label %spell
reject:
  ret i32 0
spell:
  %lowercase = or i1 %general, %fixed32
  %upper = select i1 %nan, ptr @s_nan, ptr @s_inf
  %lower = select i1 %nan, ptr @s_nan_l, ptr @s_inf_l
  %src = select i1 %lowercase, ptr %lower, ptr %upper
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 3, i1 false)
  br label %emit
finite:
  %min = zext i1 %general to i32
  %precision = select i1 %roundtrip, i32 17, i32 15
  %max = select i1 %general, i32 %precision, i32 12
  %default = icmp slt i32 %requested, %min
  %p = select i1 %default, i32 6, i32 %requested
  %over = icmp sgt i32 %p, %max
  %prec = select i1 %over, i32 %max, i32 %p
  %size = call i32 @fmt_finite(ptr %dst, i64 %mag, i32 %prec, i1 %general, i1 %fixed32)
  br label %emit
emit:
  %n = phi i32 [ 3, %spell ], [ %size, %finite ]
  %len = add i32 %n, %off
  %ok = call i32 @lml_buf_push_bytes(ptr %buf, ptr %tmp, i32 %len)
  ret i32 %ok
}

; API: Append decimal FP64 using 0–12 fractional digits, ties away from zero. Allocation failure leaves the buffer unchanged.
define dso_local void @lml_fmt_f64(ptr captures(none) %buf, double %v_in, i32 %prec_in) nounwind {
entry:
  %ok = call i32 @fmt_fp(ptr %buf, double %v_in, i32 %prec_in, i1 false, i1 false, i1 false)
  ret void
}

; API: Append decimal FP32 using 0–12 fractional digits, ties away from zero. Allocation failure leaves the buffer unchanged.
define dso_local void @lml_fmt_f32(ptr captures(none) %buf, float %v, i32 %prec) nounwind {
entry:
  %d = fpext float %v to double
  %ok = call i32 @fmt_fp(ptr %buf, double %d, i32 %prec, i1 false, i1 false, i1 false)
  ret void
}

; API: Append 1–15 significant digits, ties to even, trimming fractional zeros. Precision below range selects 6; above range selects 15.
define dso_local void @lml_fmt_f64_general(ptr captures(none) %buf, double %v_in, i32 %prec_in) nounwind {
entry:
  %ok = call i32 @fmt_fp(ptr %buf, double %v_in, i32 %prec_in, i1 true, i1 false, i1 false)
  ret void
}

; API: Append fixed notation with 0–12 fractional digits, ties to even. Allocation failure leaves the buffer unchanged.
define dso_local void @lml_fmt_f32_fixed(ptr captures(none) %buf, float %v, i32 %digits_in) nounwind {
entry:
  %d = fpext float %v to double
  %ok = call i32 @fmt_fp(ptr %buf, double %d, i32 %digits_in, i1 false, i1 true, i1 false)
  ret void
}

; API: Append a finite double with up to 17 significant digits for bit-exact parsing, including signed zero. Return 1 or leave the buffer unchanged and return 0.
define dso_local i32 @lml_fmt_f64_roundtrip(ptr captures(none) %buf, double %v) nounwind {
entry:
  %ok = call i32 @fmt_fp(ptr %buf, double %v, i32 17, i1 true, i1 false, i1 true)
  ret i32 %ok
}
