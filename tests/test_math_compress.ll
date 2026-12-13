; tests/test_math_compress.ll -- Portable Zero-CRT tests for core extensions
; (fmt, arena, hash, rng), lml/math (f64/f32/half/sRGB), and lml/compress.

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlArena = type { ptr, ptr, i64, i64 }
%struct.LmlRng = type { i64, i64 }

declare void @lml_test_record(ptr, i32)
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare void @lml_free(ptr)
declare i32 @lml_str_eq(ptr, ptr)

; core extensions
declare i32 @lml_parse_i64(ptr, ptr, ptr)
declare i32 @lml_parse_f64(ptr, ptr, ptr)
declare void @lml_fmt_i64(ptr, i64)
declare void @lml_fmt_f64(ptr, double, i32)
declare void @lml_arena_init(ptr, i64)
declare ptr @lml_arena_alloc(ptr, i64, i64)
declare ptr @lml_arena_alloc_zero(ptr, i64, i64)
declare void @lml_arena_reset(ptr)
declare void @lml_arena_free(ptr)
declare i64 @lml_murmur_hash64a(ptr, i64, i64)
declare i64 @lml_mix_bits(i64)
declare void @lml_rng_init_default(ptr)
declare i32 @lml_rng_uniform_u32(ptr)
declare float @lml_rng_uniform_f32(ptr)

; lml/math
declare double @lml_sin(double)
declare double @lml_cos(double)
declare double @lml_exp(double)
declare double @lml_log(double)
declare double @lml_pow(double, double)
declare double @lml_atan2(double, double)
declare float @lml_sinf(float)
declare float @lml_cosf(float)
declare float @lml_expf(float)
declare float @lml_logf(float)
declare float @lml_fast_expf(float)
declare <4 x float> @lml_fast_exp4f(<4 x float>)
declare float @lml_half_to_f32(i16)
declare i16 @lml_f32_to_half(float)
declare float @lml_srgb_to_linear(float)
declare float @lml_linear_to_srgb(float)
declare double @llvm.fabs.f64(double)
declare float @llvm.fabs.f32(float)

; lml/compress
declare i32 @lml_crc32(ptr, i64, i32)
declare i32 @lml_adler32(ptr, i64)
declare i32 @lml_zlib_compress(ptr, i64, ptr, i64, ptr)
declare i32 @lml_zlib_decompress(ptr, i64, ptr, i64, ptr)
declare i32 @lml_gzip_decompress(ptr, i64, ptr, ptr)
declare i32 @lml_gzip_decompress_capped(ptr, i64, i64, ptr, ptr)

@t_fmt = private unnamed_addr constant [19 x i8] c"core/fmt_parse_fmt\00", align 1
@t_arena = private unnamed_addr constant [21 x i8] c"core/arena_align_rst\00", align 1
@t_hash_rng = private unnamed_addr constant [20 x i8] c"core/hash_and_pcg32\00", align 1
@t_math_f64 = private unnamed_addr constant [21 x i8] c"math/libm_f64_values\00", align 1
@t_math_f32 = private unnamed_addr constant [22 x i8] c"math/libm_f32_and_f16\00", align 1
@t_comp_chk = private unnamed_addr constant [21 x i8] c"compress/crc32_adler\00", align 1
@t_comp_z = private unnamed_addr constant [25 x i8] c"compress/zlib_gzip_round\00", align 1

@s_num_i = private unnamed_addr constant [7 x i8] c"-42195\00", align 1
@s_num_f = private unnamed_addr constant [10 x i8] c"-3.141593\00", align 1
@s_exp_f = private unnamed_addr constant [9 x i8] c"-3.14159\00", align 1
@s_123456789 = private unnamed_addr constant [10 x i8] c"123456789\00", align 1
@s_wiki = private unnamed_addr constant [10 x i8] c"Wikipedia\00", align 1
@s_payload = private unnamed_addr constant [65 x i8] c"The quick brown fox jumps over the lazy dog! 0123456789 repeated\00", align 1
; Valid gzip of "hello" (25 bytes): 1f 8b 08 00 00 00 00 00 00 03 cb 48 cd c9 c9 07 00 86 a6 10 36 05 00 00 00
@g_gz_hello = private unnamed_addr constant [25 x i8] [
  i8 31, i8 -117, i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3,
  i8 -53, i8 72, i8 -51, i8 -55, i8 -55, i8 7, i8 0,
  i8 -122, i8 -90, i8 16, i8 54, i8 5, i8 0, i8 0, i8 0
], align 1
@s_hello = private unnamed_addr constant [6 x i8] c"hello\00", align 1

define internal i1 @near_d(double %a, double %b, double %tol) nounwind {
entry:
  %d = fsub double %a, %b
  %ad = call double @llvm.fabs.f64(double %d)
  %ok = fcmp ole double %ad, %tol
  ret i1 %ok
}

define internal i1 @near_f(float %a, float %b, float %tol) nounwind {
entry:
  %d = fsub float %a, %b
  %ad = call float @llvm.fabs.f32(float %d)
  %ok = fcmp ole float %ad, %tol
  ret i1 %ok
}

define internal void @test_core_ext() nounwind {
entry:
  ; 1. fmt parse + format
  %iv = alloca i64, align 8
  %fv = alloca double, align 8
  %endp = alloca ptr, align 8
  %buf = alloca %struct.LmlByteBuf, align 8

  %pi_ok = call i32 @lml_parse_i64(ptr @s_num_i, ptr %endp, ptr %iv)
  %iv_v = load i64, ptr %iv, align 8
  %pf_ok = call i32 @lml_parse_f64(ptr @s_num_f, ptr %endp, ptr %fv)
  %fv_v = load double, ptr %fv, align 8
  %fv_near = call i1 @near_d(double %fv_v, double -3.141593, double 1.0e-6)

  call void @lml_buf_init(ptr %buf)
  call void @lml_fmt_i64(ptr %buf, i64 -42195)
  %bp0 = load ptr, ptr %buf, align 8
  %eq_i = call i32 @lml_str_eq(ptr %bp0, ptr @s_num_i)
  call void @lml_buf_free(ptr %buf)

  call void @lml_buf_init(ptr %buf)
  call void @lml_fmt_f64(ptr %buf, double -3.14159265, i32 5)
  %bp1 = load ptr, ptr %buf, align 8
  %eq_f = call i32 @lml_str_eq(ptr %bp1, ptr @s_exp_f)
  call void @lml_buf_free(ptr %buf)

  ; Guard huge double >= 2^64 (must not crash/UB)
  call void @lml_buf_init(ptr %buf)
  call void @lml_fmt_f64(ptr %buf, double 1.5e25, i32 2)
  %lp_h = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 1
  %len_h = load i32, ptr %lp_h, align 4
  %huge_ok = icmp sgt i32 %len_h, 4
  call void @lml_buf_free(ptr %buf)

  %c1 = icmp ne i32 %pi_ok, 0
  %c2 = icmp eq i64 %iv_v, -42195
  %c3 = icmp ne i32 %pf_ok, 0
  %c4 = icmp ne i32 %eq_i, 0
  %c5 = icmp ne i32 %eq_f, 0
  %a0 = and i1 %c1, %c2
  %a1 = and i1 %c3, %fv_near
  %a2 = and i1 %c4, %c5
  %a3 = and i1 %a0, %a1
  %a4 = and i1 %a2, %huge_ok
  %fmt_ok = and i1 %a3, %a4
  %fmt_i = zext i1 %fmt_ok to i32
  call void @lml_test_record(ptr @t_fmt, i32 %fmt_i)

  ; 2. arena 64-byte alignment + reset reuse
  %ar = alloca %struct.LmlArena, align 8
  call void @lml_arena_init(ptr %ar, i64 4096)
  %p1 = call ptr @lml_arena_alloc_zero(ptr %ar, i64 33, i64 64)
  %p2 = call ptr @lml_arena_alloc(ptr %ar, i64 128, i64 64)
  %i1 = ptrtoint ptr %p1 to i64
  %i2 = ptrtoint ptr %p2 to i64
  %m1 = and i64 %i1, 63
  %m2 = and i64 %i2, 63
  %ok_a1 = icmp ne ptr %p1, null
  %ok_a2 = icmp eq i64 %m1, 0
  %ok_a3 = icmp eq i64 %m2, 0
  call void @lml_arena_reset(ptr %ar)
  %p3 = call ptr @lml_arena_alloc(ptr %ar, i64 33, i64 64)
  %ok_re = icmp eq ptr %p3, %p1
  call void @lml_arena_free(ptr %ar)
  %ar0 = and i1 %ok_a1, %ok_a2
  %ar1 = and i1 %ok_a3, %ok_re
  %ar_ok = and i1 %ar0, %ar1
  %ar_i = zext i1 %ar_ok to i32
  call void @lml_test_record(ptr @t_arena, i32 %ar_i)

  ; 3. hash & PCG32 rng
  %h1 = call i64 @lml_murmur_hash64a(ptr @s_123456789, i64 9, i64 0)
  %h2 = call i64 @lml_murmur_hash64a(ptr @s_wiki, i64 9, i64 0)
  %h_diff = icmp ne i64 %h1, %h2
  %mb = call i64 @lml_mix_bits(i64 12345)
  %mb_nz = icmp ne i64 %mb, 0
  %rng = alloca %struct.LmlRng, align 8
  call void @lml_rng_init_default(ptr %rng)
  %r0 = call i32 @lml_rng_uniform_u32(ptr %rng)
  %r1 = call i32 @lml_rng_uniform_u32(ptr %rng)
  %rf = call float @lml_rng_uniform_f32(ptr %rng)
  %rd = icmp ne i32 %r0, %r1
  %rf0 = fcmp oge float %rf, 0.0
  %rf1 = fcmp olt float %rf, 1.0
  %hr0 = and i1 %h_diff, %mb_nz
  %hr1 = and i1 %rd, %rf0
  %hr2 = and i1 %hr0, %hr1
  %hr_ok = and i1 %hr2, %rf1
  %hr_i = zext i1 %hr_ok to i32
  call void @lml_test_record(ptr @t_hash_rng, i32 %hr_i)
  ret void
}

define internal void @test_math() nounwind {
entry:
  ; f64 core checks
  %s1 = call double @lml_sin(double 0x3FF921FB54442D18) ; pi/2
  %c1 = call double @lml_cos(double 0x400921FB54442D18) ; pi
  %e1 = call double @lml_exp(double 1.0)
  %l1 = call double @lml_log(double 0x4005BF0A8B145769) ; e
  %pw = call double @lml_pow(double 2.0, double 10.0)
  %at = call double @lml_atan2(double 1.0, double 1.0)
  %k0 = call i1 @near_d(double %s1, double 1.0, double 1.0e-12)
  %k1 = call i1 @near_d(double %c1, double -1.0, double 1.0e-12)
  %k2 = call i1 @near_d(double %e1, double 0x4005BF0A8B145769, double 1.0e-12)
  %k3 = call i1 @near_d(double %l1, double 1.0, double 1.0e-12)
  %k4 = call i1 @near_d(double %pw, double 1024.0, double 1.0e-9)
  %k5 = call i1 @near_d(double %at, double 0x3FE921FB54442D18, double 1.0e-12)
  %d0 = and i1 %k0, %k1
  %d1 = and i1 %k2, %k3
  %d2 = and i1 %k4, %k5
  %d3 = and i1 %d0, %d1
  %dok = and i1 %d3, %d2
  %doki = zext i1 %dok to i32
  call void @lml_test_record(ptr @t_math_f64, i32 %doki)

  ; f32 + fast_exp + f16 half + sRGB
  %sf = call float @lml_sinf(float 0x3FF921FB60000000)
  %cf = call float @lml_cosf(float 0.0)
  %ef = call float @lml_expf(float 1.0)
  %lf = call float @lml_logf(float 0x4005BF0A80000000)
  %fe_neg = call float @lml_fast_expf(float 0xFFF0000000000000) ; -Inf -> 0
  %fe_pos = call float @lml_fast_expf(float 0x7FF0000000000000) ; +Inf -> +Inf
  %fe_nan = call float @lml_fast_expf(float 0x7FF8000000000000) ; NaN -> NaN
  %h_max = call i16 @lml_f32_to_half(float 65504.0)
  %f_max = call float @lml_half_to_f32(i16 %h_max)
  %sr_lin = call float @lml_srgb_to_linear(float 0.5)
  %sr_rt = call float @lml_linear_to_srgb(float %sr_lin)

  %f0 = call i1 @near_f(float %sf, float 1.0, float 0x3EE4F8B580000000)
  %f1 = call i1 @near_f(float %cf, float 1.0, float 0x3EB0C6F7A0000000)
  %f2 = call i1 @near_f(float %ef, float 0x4005BF0A80000000, float 0x3EE4F8B580000000)
  %f3 = call i1 @near_f(float %lf, float 1.0, float 0x3EE4F8B580000000)
  %f4 = fcmp oeq float %fe_neg, 0.0
  %f5 = fcmp oeq float %fe_pos, 0x7FF0000000000000
  %f6 = fcmp uno float %fe_nan, %fe_nan
  %f7 = icmp eq i16 %h_max, 31743 ; 0x7BFF
  %f8 = fcmp oeq float %f_max, 65504.0
  %f9 = call i1 @near_f(float %sr_rt, float 0.5, float 0x3EE4F8B580000000)

  %m0 = and i1 %f0, %f1
  %m1 = and i1 %f2, %f3
  %m2 = and i1 %f4, %f5
  %m3 = and i1 %f6, %f7
  %m4 = and i1 %f8, %f9
  %m5 = and i1 %m0, %m1
  %m6 = and i1 %m2, %m3
  %m7 = and i1 %m5, %m6
  %fok = and i1 %m7, %m4
  %foki = zext i1 %fok to i32
  call void @lml_test_record(ptr @t_math_f32, i32 %foki)
  ret void
}

define internal void @test_compress() nounwind {
entry:
  ; CRC32("123456789") = 0xCBF43926 = -873187034, Adler32("Wikipedia") = 0x11E60398 = 300286872
  %crc = call i32 @lml_crc32(ptr @s_123456789, i64 9, i32 0)
  %adl = call i32 @lml_adler32(ptr @s_wiki, i64 9)
  %c_ok = icmp eq i32 %crc, -873187034
  %a_ok = icmp eq i32 %adl, 300286872
  %ca_ok = and i1 %c_ok, %a_ok
  %ca_i = zext i1 %ca_ok to i32
  call void @lml_test_record(ptr @t_comp_chk, i32 %ca_i)

  ; zlib compress -> decompress roundtrip + gzip + gzip_capped bomb rejection
  %zbuf = alloca [256 x i8], align 8
  %obuf = alloca [256 x i8], align 8
  %zlen = alloca i64, align 8
  %olen = alloca i64, align 8
  %gz_ptr = alloca ptr, align 8
  %gz_len = alloca i64, align 8

  %cok = call i32 @lml_zlib_compress(ptr @s_payload, i64 64, ptr %zbuf, i64 256, ptr %zlen)
  %zl = load i64, ptr %zlen, align 8
  %dok = call i32 @lml_zlib_decompress(ptr %zbuf, i64 %zl, ptr %obuf, i64 256, ptr %olen)
  %ol = load i64, ptr %olen, align 8
  %ob_term = getelementptr [256 x i8], ptr %obuf, i64 0, i64 64
  store i8 0, ptr %ob_term, align 1
  %eq_z = call i32 @lml_str_eq(ptr %obuf, ptr @s_payload)

  ; Too-small dst_cap must fail cleanly
  %cap_fail = call i32 @lml_zlib_decompress(ptr %zbuf, i64 %zl, ptr %obuf, i64 10, ptr %olen)

  ; Gzip decompress "hello"
  %gok = call i32 @lml_gzip_decompress(ptr @g_gz_hello, i64 25, ptr %gz_ptr, ptr %gz_len)
  %gp = load ptr, ptr %gz_ptr, align 8
  %gl = load i64, ptr %gz_len, align 8
  %g_valid = icmp ne i32 %gok, 0
  br i1 %g_valid, label %chk_gz, label %gz_done
chk_gz:
  %gb0 = load i8, ptr %gp, align 1
  %gp4 = getelementptr i8, ptr %gp, i64 4
  %gb4 = load i8, ptr %gp4, align 1
  %gh_ok0 = icmp eq i8 %gb0, 104 ; 'h'
  %gh_ok4 = icmp eq i8 %gb4, 111 ; 'o'
  %gh_okl = icmp eq i64 %gl, 5
  %gh_a = and i1 %gh_ok0, %gh_ok4
  %gh_ok = and i1 %gh_a, %gh_okl
  call void @lml_free(ptr %gp)
  br label %gz_done
gz_done:
  %gz_pass = phi i1 [ false, %entry ], [ %gh_ok, %chk_gz ]
  ; Capped gzip with max_out=3 must reject 5-byte "hello"
  %gcap_rej = call i32 @lml_gzip_decompress_capped(ptr @g_gz_hello, i64 25, i64 3, ptr %gz_ptr, ptr %gz_len)

  %z0 = icmp ne i32 %cok, 0
  %z1 = icmp ne i32 %dok, 0
  %z2 = icmp eq i64 %ol, 64
  %z3 = icmp ne i32 %eq_z, 0
  %z4 = icmp eq i32 %cap_fail, 0
  %z5 = icmp eq i32 %gcap_rej, 0
  %p0 = and i1 %z0, %z1
  %p1 = and i1 %z2, %z3
  %p2 = and i1 %z4, %z5
  %p3 = and i1 %p0, %p1
  %p4 = and i1 %p2, %gz_pass
  %zok = and i1 %p3, %p4
  %zoki = zext i1 %zok to i32
  call void @lml_test_record(ptr @t_comp_z, i32 %zoki)
  ret void
}

define dso_local void @test_math_compress_all() nounwind {
entry:
  call void @test_core_ext()
  call void @test_math()
  call void @test_compress()
  ret void
}
