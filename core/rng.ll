; lml/core (rng) -- Portable Zero-CRT PCG32 pseudo-random number generator.

%struct.LmlRng = type { i64, i64 }

; PCG32_DEFAULT_STATE = 0x853c49e6748fea9b = -8846114313915602277
; PCG32_DEFAULT_STREAM = 0xda3e39cb94b95bdb = -2720673578348880933
; PCG32_MULT = 0x5851f42d4c957f2d = 6364136223846793005

; API: Initialize the caller's PCG state deterministically. Use separate state for independently advancing workers.
define dso_local void @lml_rng_init_default(ptr captures(none) %rng) nounwind memory(argmem: write) {
entry:
  %sp = getelementptr %struct.LmlRng, ptr %rng, i64 0, i32 0
  %ip = getelementptr %struct.LmlRng, ptr %rng, i64 0, i32 1
  store i64 -8846114313915602277, ptr %sp, align 8
  store i64 -2720673578348880933, ptr %ip, align 8
  ret void
}

; API: Advance PCG once and return all 32 output bits, interpreted as unsigned.
define dso_local i32 @lml_rng_uniform_u32(ptr captures(none) %rng) nounwind memory(argmem: readwrite) {
entry:
  %sp = getelementptr %struct.LmlRng, ptr %rng, i64 0, i32 0
  %ip = getelementptr %struct.LmlRng, ptr %rng, i64 0, i32 1
  %old = load i64, ptr %sp, align 8
  %inc = load i64, ptr %ip, align 8
  %mul = mul i64 %old, 6364136223846793005
  %nxt = add i64 %mul, %inc
  store i64 %nxt, ptr %sp, align 8
  %s1 = lshr i64 %old, 18
  %x1 = xor i64 %s1, %old
  %s2 = lshr i64 %x1, 27
  %xsh = trunc i64 %s2 to i32
  %rot64 = lshr i64 %old, 59
  %rot = trunc i64 %rot64 to i32
  %r1 = lshr i32 %xsh, %rot
  %neg_rot = sub i32 0, %rot
  %r2_sh = and i32 %neg_rot, 31
  %r2 = shl i32 %xsh, %r2_sh
  %res = or i32 %r1, %r2
  ret i32 %res
}

; API: Set the PCG stream and initial state, in that order. Repeating the pair reproduces the sequence.
define dso_local void @lml_rng_set_sequence(ptr captures(none) %rng, i64 %seq_idx, i64 %seed) nounwind memory(argmem: readwrite) {
entry:
  %sp = getelementptr %struct.LmlRng, ptr %rng, i64 0, i32 0
  %ip = getelementptr %struct.LmlRng, ptr %rng, i64 0, i32 1
  store i64 0, ptr %sp, align 8
  %inc0 = shl i64 %seq_idx, 1
  %inc = or i64 %inc0, 1
  store i64 %inc, ptr %ip, align 8
  %u1 = call i32 @lml_rng_uniform_u32(ptr %rng)
  %st = load i64, ptr %sp, align 8
  %st1 = add i64 %st, %seed
  store i64 %st1, ptr %sp, align 8
  %u2 = call i32 @lml_rng_uniform_u32(ptr %rng)
  ret void
}

; API: Sample below the unsigned exclusive bound with rejection. Supply a positive bound; draws consumed can vary.
define dso_local i32 @lml_rng_uniform_u32_below(ptr captures(none) %rng, i32 %b) nounwind memory(argmem: readwrite) {
entry:
  %le1 = icmp ule i32 %b, 1
  br i1 %le1, label %ret0, label %calc
ret0:
  ret i32 0
calc:
  %neg_b = sub i32 0, %b
  %thresh = urem i32 %neg_b, %b
  br label %loop
loop:
  %r = call i32 @lml_rng_uniform_u32(ptr %rng)
  %ok = icmp uge i32 %r, %thresh
  br i1 %ok, label %done, label %loop
done:
  %res = urem i32 %r, %b
  ret i32 %res
}

; API: Advance PCG and return an FP32 sample in [0,1), never rounding up to 1.
define dso_local float @lml_rng_uniform_f32(ptr captures(none) %rng) nounwind memory(argmem: readwrite) {
entry:
  %u = call i32 @lml_rng_uniform_u32(ptr %rng)
  %top = lshr i32 %u, 8
  %f = uitofp i32 %top to float
  %res = fmul float %f, 0x3E70000000000000 ; 2^-24
  ret float %res
}

; API: Use two consecutive PCG outputs for a 53-bit FP64 sample in [0,1).
define dso_local double @lml_rng_uniform_f64(ptr captures(none) %rng) nounwind memory(argmem: readwrite) {
entry:
  %lo = call i32 @lml_rng_uniform_u32(ptr %rng)
  %hi = call i32 @lml_rng_uniform_u32(ptr %rng)
  %lo64 = zext i32 %lo to i64
  %hi64 = zext i32 %hi to i64
  %hish = shl i64 %hi64, 32
  %u = or i64 %lo64, %hish
  %top = lshr i64 %u, 11
  %f = uitofp i64 %top to double
  %res = fmul double %f, 0x3CA0000000000000 ; 2^-53
  ret double %res
}

; API: Advance the PCG state by delta steps without materializing the skipped outputs. Use the same initialized stream.
define dso_local void @lml_rng_advance(ptr captures(none) %rng, i64 %delta_in) nounwind memory(argmem: readwrite) {
entry:
  %sp = getelementptr %struct.LmlRng, ptr %rng, i64 0, i32 0
  %ip = getelementptr %struct.LmlRng, ptr %rng, i64 0, i32 1
  %inc = load i64, ptr %ip, align 8
  br label %loop
loop:
  %delta = phi i64 [ %delta_in, %entry ], [ %delta1, %next ]
  %cur_mult = phi i64 [ 6364136223846793005, %entry ], [ %cm1, %next ]
  %cur_plus = phi i64 [ %inc, %entry ], [ %cp1, %next ]
  %acc_mult = phi i64 [ 1, %entry ], [ %am_n, %next ]
  %acc_plus = phi i64 [ 0, %entry ], [ %ap_n, %next ]
  %more = icmp ugt i64 %delta, 0
  br i1 %more, label %step, label %done
step:
  %bit = and i64 %delta, 1
  %odd = icmp ne i64 %bit, 0
  br i1 %odd, label %do_acc, label %next
do_acc:
  %am1 = mul i64 %acc_mult, %cur_mult
  %ap0 = mul i64 %acc_plus, %cur_mult
  %ap1 = add i64 %ap0, %cur_plus
  br label %next
next:
  %am_n = phi i64 [ %acc_mult, %step ], [ %am1, %do_acc ]
  %ap_n = phi i64 [ %acc_plus, %step ], [ %ap1, %do_acc ]
  %cm_plus1 = add i64 %cur_mult, 1
  %cp1 = mul i64 %cm_plus1, %cur_plus
  %cm1 = mul i64 %cur_mult, %cur_mult
  %delta1 = lshr i64 %delta, 1
  br label %loop
done:
  %st = load i64, ptr %sp, align 8
  %st1 = mul i64 %acc_mult, %st
  %st2 = add i64 %st1, %acc_plus
  store i64 %st2, ptr %sp, align 8
  ret void
}
