; lml/core (hash) -- Portable Zero-CRT MurmurHash64A & SplitMix64 MixBits.

; MurmurHash64A: m = 0xc6a4a7935bd1e995 = -4132994306676758123, r = 47.
; API: Hash len bytes with the provided seed. This is a non-cryptographic hash, not an authenticator.
define dso_local i64 @lml_murmur_hash64a(ptr captures(none) %key, i64 %len, i64 %seed) nounwind memory(read) {
entry:
  %lm = mul i64 %len, -4132994306676758123
  %h0 = xor i64 %seed, %lm
  %nblocks = lshr i64 %len, 3
  %has_blk = icmp ugt i64 %nblocks, 0
  br i1 %has_blk, label %blk_loop, label %tail_start
blk_loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %blk_loop ]
  %h = phi i64 [ %h0, %entry ], [ %h_n, %blk_loop ]
  %off = shl i64 %i, 3
  %kp = getelementptr i8, ptr %key, i64 %off
  %k0 = load i64, ptr %kp, align 1
  %k1 = mul i64 %k0, -4132994306676758123
  %k2 = lshr i64 %k1, 47
  %k3 = xor i64 %k1, %k2
  %k4 = mul i64 %k3, -4132994306676758123
  %hx = xor i64 %h, %k4
  %h_n = mul i64 %hx, -4132994306676758123
  %i1 = add i64 %i, 1
  %more = icmp ult i64 %i1, %nblocks
  br i1 %more, label %blk_loop, label %tail_start
tail_start:
  %h_b = phi i64 [ %h0, %entry ], [ %h_n, %blk_loop ]
  %rem = and i64 %len, 7
  %has_rem = icmp ne i64 %rem, 0
  br i1 %has_rem, label %tail_loop, label %finalize
tail_loop:
  %ti = phi i64 [ %rem, %tail_start ], [ %ti1, %tail_loop ]
  %ht = phi i64 [ %h_b, %tail_start ], [ %ht1, %tail_loop ]
  %ti1 = sub i64 %ti, 1
  %base = shl i64 %nblocks, 3
  %toff = add i64 %base, %ti1
  %tp = getelementptr i8, ptr %key, i64 %toff
  %tb = load i8, ptr %tp, align 1
  %tb64 = zext i8 %tb to i64
  %sh = shl i64 %ti1, 3
  %ts = shl i64 %tb64, %sh
  %ht1 = xor i64 %ht, %ts
  %tmore = icmp ugt i64 %ti1, 0
  br i1 %tmore, label %tail_loop, label %tail_mul
tail_mul:
  %h_tm = mul i64 %ht1, -4132994306676758123
  br label %finalize
finalize:
  %hf0 = phi i64 [ %h_b, %tail_start ], [ %h_tm, %tail_mul ]
  %s1 = lshr i64 %hf0, 47
  %hf1 = xor i64 %hf0, %s1
  %hf2 = mul i64 %hf1, -4132994306676758123
  %s2 = lshr i64 %hf2, 47
  %hf3 = xor i64 %hf2, %s2
  ret i64 %hf3
}

; Exact pbrt-v4 MixBits(uint64_t v)
; c1 = 0x7fb5d329728ea185 = 9202493588570546565
; c2 = 0x81dadef4bc2dd44d = -9089707755183418291
; API: Mix one 64-bit word for non-cryptographic indexing. No stored state or seed advancement.
define dso_local i64 @lml_mix_bits(i64 %v0) nounwind memory(none) {
entry:
  %s1 = lshr i64 %v0, 31
  %v1 = xor i64 %v0, %s1
  %v2 = mul i64 %v1, 9202493588570546565
  %s2 = lshr i64 %v2, 27
  %v3 = xor i64 %v2, %s2
  %v4 = mul i64 %v3, -9089707755183418291
  %s3 = lshr i64 %v4, 33
  %v5 = xor i64 %v4, %s3
  ret i64 %v5
}

; API: Hash the eight bytes of the integer with the supplied seed, not its decimal representation.
define dso_local i64 @lml_hash_u64(i64 %v, i64 %seed) nounwind memory(none) {
entry:
  %buf = alloca i64, align 8
  store i64 %v, ptr %buf, align 8
  %r = call i64 @lml_murmur_hash64a(ptr %buf, i64 8, i64 %seed)
  ret i64 %r
}

; API: Hash a float with signed zeros normalized. Use the same seed for comparable results.
define dso_local i64 @lml_hash_f32(float %v, i64 %seed) nounwind memory(none) {
entry:
  %buf = alloca float, align 4
  ; Normalize -0.0f to +0.0f matching pbrt-v4 HashFloat
  %is_z = fcmp oeq float %v, 0.0
  %nv = select i1 %is_z, float 0.0, float %v
  store float %nv, ptr %buf, align 4
  %r = call i64 @lml_murmur_hash64a(ptr %buf, i64 4, i64 %seed)
  ret i64 %r
}

; API: FP64: Hash a double with signed zeros normalized. Use the same seed for comparable results.
define dso_local i64 @lml_hash_f64(double %v, i64 %seed) nounwind memory(none) {
entry:
  %buf = alloca double, align 8
  %is_z = fcmp oeq double %v, 0.0
  %nv = select i1 %is_z, double 0.0, double %v
  store double %nv, ptr %buf, align 8
  %r = call i64 @lml_murmur_hash64a(ptr %buf, i64 8, i64 %seed)
  ret i64 %r
}
