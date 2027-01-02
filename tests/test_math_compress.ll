; tests/test_math_compress.ll -- Portable Zero-CRT tests for core extensions
; (fmt, arena, hash, rng), lml/math (f64/f32/half/sRGB), and lml/compress.

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlArena = type { ptr, ptr, i64, i64 }
%struct.LmlRng = type { i64, i64 }
%struct.LmlJsonCursor = type { ptr, i32, i32 }

declare void @lml_test_record(ptr, i32)
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_cstr(ptr, ptr)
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
declare double @lml_expm1(double)
declare double @lml_log(double)
declare double @lml_log2(double)
declare double @lml_log1p(double)
declare double @lml_ldexp(double, i32)
declare double @lml_cbrt(double)
declare double @lml_sinh(double)
declare double @lml_cosh(double)
declare double @lml_tanh(double)
declare double @lml_pow(double, double)
declare double @lml_atan2(double, double)
declare float @lml_sinf(float)
declare float @lml_cosf(float)
declare float @lml_expf(float)
declare float @lml_logf(float)
declare float @lml_expf_approx(float)
declare <4 x float> @lml_exp4f_approx(<4 x float>)
declare float @lml_half_to_f32(i16)
declare i16 @lml_f32_to_half(float)
declare float @lml_srgb_to_linear(float)
declare float @lml_linear_to_srgb(float)
declare double @llvm.fabs.f64(double)
declare float @llvm.fabs.f32(float)

; lml/compress
declare i32 @lml_crc32(ptr, i64, i32)
declare i32 @lml_adler32(ptr, i64)
declare i32 @lml_inflate_raw(ptr, i64, ptr, i64, ptr)
declare i32 @lml_deflate_raw(ptr, i64, ptr, i64, ptr)
declare i32 @lml_zlib_compress(ptr, i64, ptr, i64, ptr)
declare i32 @lml_zlib_decompress(ptr, i64, ptr, i64, ptr)
declare i32 @lml_gzip_decompress_alloc(ptr, i64, ptr, ptr)
declare i32 @lml_gzip_decompress_capped_alloc(ptr, i64, i64, ptr, ptr)

; lml/json
declare void @lml_json_init(ptr, ptr, i32)
declare i32 @lml_json_peek_byte(ptr)
declare void @lml_json_advance_byte(ptr)
declare i32 @lml_json_append_escaped_string(ptr, ptr, i32)
declare i32 @lml_json_parse_string_append_to_buf(ptr, ptr)
declare i32 @lml_json_parse_string_cstr(ptr, ptr, i32)
declare i32 @lml_json_parse_bool(ptr, ptr)
declare i32 @lml_json_parse_i64(ptr, ptr)
declare i32 @lml_json_skip_value(ptr, i32)

@t_fmt = private unnamed_addr constant [19 x i8] c"core/fmt_parse_fmt\00", align 1
@t_arena = private unnamed_addr constant [21 x i8] c"core/arena_align_rst\00", align 1
@t_hash_rng = private unnamed_addr constant [20 x i8] c"core/hash_and_pcg32\00", align 1
@t_math_f64 = private unnamed_addr constant [21 x i8] c"math/libm_f64_values\00", align 1
@t_math_f32 = private unnamed_addr constant [22 x i8] c"math/libm_f32_and_f16\00", align 1
@t_math_std2 = private unnamed_addr constant [26 x i8] c"math/std2_ldexp_ulp_exact\00", align 1
@t_comp_chk = private unnamed_addr constant [21 x i8] c"compress/crc32_adler\00", align 1
@t_comp_z = private unnamed_addr constant [25 x i8] c"compress/zlib_gzip_round\00", align 1
@t_comp_std2 = private unnamed_addr constant [29 x i8] c"compress/std2_rfc1952_strict\00", align 1
@t_comp_subtbl = private unnamed_addr constant [30 x i8] c"compress/inflate_11bit_subtbl\00", align 1
@t_json_std2 = private unnamed_addr constant [28 x i8] c"json/std2_bounds_delim_cstr\00", align 1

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
; STD2 compress vectors (trailing garbage, empty gzip, FHCRC ok/bad, reserved FLG, multi-member)
@g_z_garb = private unnamed_addr constant [14 x i8] [i8 120, i8 -100, i8 -53, i8 72, i8 -51, i8 -55, i8 -55, i8 7, i8 0, i8 -86, i8 6, i8 44, i8 2, i8 21], align 1
@g_gz_emp = private unnamed_addr constant [20 x i8] [i8 31, i8 -117, i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3, i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0], align 1
@g_gz_hcrc_ok = private unnamed_addr constant [26 x i8] [i8 31, i8 -117, i8 8, i8 10, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3, i8 97, i8 0, i8 -20, i8 40, i8 -53, i8 -56, i8 4, i8 0, i8 -84, i8 42, i8 -109, i8 -40, i8 2, i8 0, i8 0, i8 0], align 1
@g_gz_hcrc_bad = private unnamed_addr constant [26 x i8] [i8 31, i8 -117, i8 8, i8 10, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3, i8 97, i8 0, i8 -40, i8 58, i8 -53, i8 -56, i8 4, i8 0, i8 -84, i8 42, i8 -109, i8 -40, i8 2, i8 0, i8 0, i8 0], align 1
@g_gz_rsv = private unnamed_addr constant [22 x i8] [i8 31, i8 -117, i8 8, i8 32, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3, i8 -53, i8 -56, i8 4, i8 0, i8 -84, i8 42, i8 -109, i8 -40, i8 2, i8 0, i8 0, i8 0], align 1
@g_gz_trail = private unnamed_addr constant [23 x i8] [i8 31, i8 -117, i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3, i8 -53, i8 -56, i8 4, i8 0, i8 0, i8 -84, i8 42, i8 -109, i8 -40, i8 2, i8 0, i8 0, i8 0], align 1
@g_gz_multi = private unnamed_addr constant [67 x i8] [i8 31, i8 -117, i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3, i8 -53, i8 -56, i8 84, i8 0, i8 0, i8 -84, i8 -77, i8 -44, i8 54, i8 3, i8 0, i8 0, i8 0, i8 31, i8 -117, i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3, i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 31, i8 -117, i8 8, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3, i8 -89, i8 119, i8 -53, i8 -49, i8 6, i8 0, i8 71, i8 -35, i8 -36, i8 121, i8 2, i8 0, i8 0, i8 0], align 1
; 11-bit primary + 12..15-bit litlen/dist subtable + edge/invalid raw deflate vectors
@g_raw_deep15 = private unnamed_addr constant [293 x i8] [i8 77, i8 -17, i8 -47, i8 -110, i8 36, i8 73, i8 -110, i8 36, i8 -53, i8 126, i8 27, i8 18, i8 -117, i8 -102, i8 71, i8 86, i8 -49, i8 -98, i8 -1, i8 -1, i8 -100, i8 -5, i8 122, i8 -111, i8 88, i8 -44, i8 60, i8 -78, i8 122, i8 -10, i8 -36, i8 11, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 80, i8 85, i8 85, i8 -75, i8 109, i8 -37, i8 -74, i8 109, i8 119, i8 119, i8 119, i8 119, i8 119, i8 119, i8 -17, i8 -67, i8 -9, i8 -34, i8 123, i8 -17, i8 -67, i8 -9, i8 125, i8 -33, i8 -9, i8 125, i8 -33, i8 -9, i8 125, i8 -33, i8 -9, i8 -5, i8 -3, i8 126, i8 -65, i8 -33, i8 -17, i8 -9, i8 -5, i8 -3, i8 126, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 -1, i8 -2, i8 -3, i8 -5, i8 -9, i8 -17, i8 -33, i8 -65, i8 127, i8 -1, i8 -2, i8 -3, i8 -5, i8 -9, i8 -33, i8 127, i8 -1, i8 -3, i8 -9, i8 -33, i8 127, i8 -1, i8 -3, i8 -9, i8 -33, i8 127, i8 -1, i8 -3, i8 -9, i8 -65, i8 -1, i8 -3, i8 -17, i8 127, i8 -1, i8 -5, i8 -33, i8 -1, i8 -2, i8 -9, i8 -65, i8 -1, i8 -3, i8 -17, i8 127, i8 -1, i8 -9, i8 127, i8 -1, i8 -9, i8 127, i8 -1, i8 -9, i8 127, i8 -1, i8 -9, i8 127, i8 -1, i8 -9, i8 127, i8 -1, i8 -9, i8 127, i8 -1, i8 -17, i8 -1, i8 -3, i8 -65, i8 -1, i8 -9, i8 -1, i8 -2, i8 -33, i8 -1, i8 -5, i8 127, i8 -1, i8 -17, i8 -1, i8 -3, i8 -65, i8 -1, i8 -9, i8 -1, i8 -3, i8 127, i8 -1, i8 -33, i8 -1, i8 -9, i8 -1, i8 -3, i8 127, i8 -1, i8 -33, i8 -1, i8 -9, i8 -1, i8 -3, i8 127, i8 -1, i8 -33, i8 -1, i8 -9, i8 -1, i8 -9, i8 -1, i8 3, i8 -4, i8 127, i8 -1, i8 -1, i8 -1, i8 -1, i8 -62, i8 -1, i8 -9, i8 -1, i8 -9, i8 -1, i8 83, i8 -4, i8 127, i8 -1, i8 -1, i8 -1, i8 -1, i8 -57, i8 -1, i8 -9, i8 -1, i8 -9, i8 -1, i8 -93, i8 -4, i8 127, i8 -1, i8 -1, i8 -1, i8 -1, i8 -52, i8 -1, i8 -9, i8 -1, i8 -9, i8 -1, i8 -13, i8 -4, i8 127, i8 -1, i8 -1, i8 -1, i8 -1, i8 -47, i8 -1, i8 -9, i8 -1, i8 -9, i8 -1, i8 67, i8 -3, i8 127, i8 -1, i8 -1, i8 -1, i8 -1, i8 -42, i8 -1, i8 -9, i8 -1, i8 -9, i8 -1, i8 -109, i8 -3, i8 127, i8 -1, i8 -1, i8 -1, i8 -1, i8 -37, i8 -1, i8 -9, i8 -1, i8 3], align 1
@g_raw_eob_only = private unnamed_addr constant [14 x i8] [i8 5, i8 -32, i8 -47, i8 -110, i8 36, i8 73, i8 -110, i8 36, i8 -53, i8 -2, i8 -1, i8 95, i8 35, i8 0], align 1
@g_raw_bad_ll286 = private unnamed_addr constant [3 x i8] [i8 27, i8 3, i8 0], align 1
@g_raw_bad_d30 = private unnamed_addr constant [4 x i8] [i8 115, i8 4, i8 62, i8 0], align 1
@g_raw_incomp2 = private unnamed_addr constant [14 x i8] [i8 5, i8 -32, i8 -47, i8 -110, i8 36, i8 73, i8 -110, i8 36, i8 -53, i8 -2, i8 -1, i8 95, i8 19, i8 0], align 1
; STD2 json vectors
@j_0p5 = private unnamed_addr constant [4 x i8] c"0.5\00", align 1
@j_123abc = private unnamed_addr constant [7 x i8] c"123abc\00", align 1
@j_trueabc = private unnamed_addr constant [8 x i8] c"trueabc\00", align 1
@j_abc_q = private unnamed_addr constant [6 x i8] c"\22abc\22\00", align 1
@j_abc_nul = private unnamed_addr constant [11 x i8] c"\22a\\u0000b\22\00", align 1
@j_bad_esc = private unnamed_addr constant [13 x i8] c" \22part\\q\22end\00", align 1
@j_pre = private unnamed_addr constant [5 x i8] c"PRE:\00", align 1
@j_abc = private unnamed_addr constant [4 x i8] c"abc\00", align 1

declare hidden i1 @test_ulp64_le(double, i64, i64) nounwind memory(none)
declare hidden i1 @test_ulp32_le(float, i32, i32) nounwind memory(none)

@t_ulp = private constant [16 x i8] c"math/ulp_policy\00"

define internal void @test_ulp_policy() nounwind {
entry:
  %pos = call i1 @test_ulp32_le(float 0.0, i32 -2147483648, i32 2)
  %neg = call i1 @test_ulp64_le(double -0.0, i64 0, i64 2)
  %tiny = call i1 @test_ulp32_le(float 0.0, i32 1, i32 1)
  %edge = call i1 @test_ulp64_le(double +inf, i64 9218868437227405311, i64 1)
  %opposite = call i1 @test_ulp32_le(float -1.0, i32 1065353216, i32 1)
  %far = call i1 @test_ulp64_le(double 1.0, i64 4607182418800017410, i64 1)
  %a = or i1 %pos, %neg
  %b = or i1 %tiny, %edge
  %c = or i1 %opposite, %far
  %d = or i1 %a, %b
  %wrong = or i1 %c, %d
  %nan = call i1 @test_ulp32_le(float +qnan, i32 2143289345, i32 0)
  %inf = call i1 @test_ulp64_le(double -inf, i64 -4503599627370496, i64 0)
  %step = call i1 @test_ulp32_le(float -1.0, i32 -1082130431, i32 1)
  %near = call i1 @test_ulp64_le(double 1.0, i64 4607182418800017409, i64 1)
  %special = and i1 %nan, %inf
  %ordinary = and i1 %near, %step
  %ok = and i1 %special, %ordinary
  %pass = select i1 %wrong, i1 false, i1 %ok
  %status = zext i1 %pass to i32
  call void @lml_test_record(ptr @t_ulp, i32 %status)
  ret void
}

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
  %i1 = ptrtoaddr ptr %p1 to i64
  %i2 = ptrtoaddr ptr %p2 to i64
  %m1 = and i64 %i1, 63
  %m2 = and i64 %i2, 63
  %first = icmp ne ptr %p1, null
  %second = icmp ne ptr %p2, null
  %ok_a1 = and i1 %first, %second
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
  %s1 = call double @lml_sin(double f0x3FF921FB54442D18) ; pi/2
  %c1 = call double @lml_cos(double f0x400921FB54442D18) ; pi
  %e1 = call double @lml_exp(double 1.0)
  %l1 = call double @lml_log(double f0x4005BF0A8B145769) ; e
  %pw = call double @lml_pow(double 2.0, double 10.0)
  %at = call double @lml_atan2(double 1.0, double 1.0)
  %k0 = call i1 @near_d(double %s1, double 1.0, double 1.0e-12)
  %k1 = call i1 @near_d(double %c1, double -1.0, double 1.0e-12)
  %k2 = call i1 @near_d(double %e1, double f0x4005BF0A8B145769, double 1.0e-12)
  %k3 = call i1 @near_d(double %l1, double 1.0, double 1.0e-12)
  %k4 = call i1 @near_d(double %pw, double 1024.0, double 1.0e-9)
  %k5 = call i1 @near_d(double %at, double f0x3FE921FB54442D18, double 1.0e-12)
  %d0 = and i1 %k0, %k1
  %d1 = and i1 %k2, %k3
  %d2 = and i1 %k4, %k5
  %d3 = and i1 %d0, %d1
  %dok = and i1 %d3, %d2
  %doki = zext i1 %dok to i32
  call void @lml_test_record(ptr @t_math_f64, i32 %doki)

  ; f32 + fast_exp + f16 half + sRGB
  %sf = call float @lml_sinf(float f0x3FC90FDB)
  %cf = call float @lml_cosf(float 0.0)
  %ef = call float @lml_expf(float 1.0)
  %lf = call float @lml_logf(float f0x402DF854)
  %fe_neg = call float @lml_expf_approx(float f0xFF800000) ; -Inf -> 0
  %fe_pos = call float @lml_expf_approx(float f0x7F800000) ; +Inf -> +Inf
  %fe_nan = call float @lml_expf_approx(float f0x7FC00000) ; NaN -> NaN
  %h_max = call i16 @lml_f32_to_half(float 65504.0)
  %f_max = call float @lml_half_to_f32(i16 %h_max)
  %sr_lin = call float @lml_srgb_to_linear(float 0.5)
  %sr_rt = call float @lml_linear_to_srgb(float %sr_lin)

  %f0 = call i1 @test_ulp32_le(float %sf, i32 1065353216, i32 1)
  %f1 = call i1 @test_ulp32_le(float %cf, i32 1065353216, i32 1)
  %f2 = call i1 @test_ulp32_le(float %ef, i32 1076754516, i32 1)
  %f3 = call i1 @test_ulp32_le(float %lf, i32 1065353216, i32 1)
  %f4 = fcmp oeq float %fe_neg, 0.0
  %f5 = fcmp oeq float %fe_pos, f0x7F800000
  %f6 = fcmp uno float %fe_nan, %fe_nan
  %f7 = icmp eq i16 %h_max, 31743 ; 0x7BFF
  %f8 = fcmp oeq float %f_max, 65504.0
  %f9 = call i1 @near_f(float %sr_rt, float 0.5, float f0x3727C5AC)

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
  %compressed = icmp ne i32 %cok, 0
  br i1 %compressed, label %inflate, label %failed
failed:
  call void @lml_test_record(ptr @t_comp_z, i32 0)
  ret void
inflate:
  %zl = load i64, ptr %zlen, align 8
  %dok = call i32 @lml_zlib_decompress(ptr %zbuf, i64 %zl, ptr %obuf, i64 256, ptr %olen)
  %ol = load i64, ptr %olen, align 8
  %ob_term = getelementptr [256 x i8], ptr %obuf, i64 0, i64 64
  store i8 0, ptr %ob_term, align 1
  %eq_z = call i32 @lml_str_eq(ptr %obuf, ptr @s_payload)

  ; Too-small dst_cap must fail cleanly
  %cap_fail = call i32 @lml_zlib_decompress(ptr %zbuf, i64 %zl, ptr %obuf, i64 10, ptr %olen)

  ; Gzip decompress "hello"
  %gok = call i32 @lml_gzip_decompress_alloc(ptr @g_gz_hello, i64 25, ptr %gz_ptr, ptr %gz_len)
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
  %gz_pass = phi i1 [ false, %inflate ], [ %gh_ok, %chk_gz ]
  ; Capped gzip with max_out=3 must reject 5-byte "hello"
  %gcap_rej = call i32 @lml_gzip_decompress_capped_alloc(ptr @g_gz_hello, i64 25, i64 3, ptr %gz_ptr, ptr %gz_len)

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

define internal void @test_std2_math_comp_json() nounwind {
entry:
  %jc = alloca %struct.LmlJsonCursor, align 8
  %jbuf = alloca %struct.LmlByteBuf, align 8
  %jdst = alloca [8 x i8], align 1
  %jiv = alloca i64, align 8
  %jbv = alloca i32, align 4
  ; 1. Math STD2-M8, M9, L5
  ; ldexp double-rounding subnormal trap -> must match 0x0000000020000001 bit-for-bit (0 ULP)
  %ld_got = call double @lml_ldexp(double f0x3EB0000000BC0000, i32 -1025)
  %ld_b = bitcast double %ld_got to i64
  %m0 = icmp eq i64 %ld_b, 536870913
  ; log2 exact on powers of 2 (subnormal 2^-1074, 2^-1022, 2^0, 2^1023)
  %l2_sub = call double @lml_log2(double f0x0000000000000001)
  %l2_min = call double @lml_log2(double f0x0010000000000000)
  %l2_max = call double @lml_log2(double f0x7FE0000000000000)
  %m1 = fcmp oeq double %l2_sub, -1074.0
  %m2 = fcmp oeq double %l2_min, -1022.0
  %m3 = fcmp oeq double %l2_max, 1023.0
  ; MPFR reference procedure: import exact binary64 inputs, evaluate with
  ; MPFR_RNDN at 256 bits, round to binary64 and reinterpret as signed i64.
  %em_n = call double @lml_expm1(double f0xBFD62E42FEFA39EF)
  %em_p = call double @lml_expm1(double f0x3FD62E42FEFA39EF)
  %lp_n = call double @lml_log1p(double f0xBFD47AE147AE147B)
  %lp_p = call double @lml_log1p(double f0x3FDAE147AE147AE1)
  %cb_x = call double @lml_cbrt(double f0x542CF31450AC17FA)
  %th_x = call double @lml_tanh(double f0x3FCDFE24C735211C)
  %sh_x = call double @lml_sinh(double f0x3FAF0E082B94B340)
  %ch_x = call double @lml_cosh(double f0x4086324B1EBB81DC)
  %m4 = call i1 @test_ulp64_le(double %em_n, i64 -4624424121772439449, i64 2)
  %m5 = call i1 @test_ulp64_le(double %em_p, i64 4601133428098527026, i64 2)
  %m6 = call i1 @test_ulp64_le(double %lp_n, i64 -4622752939317367347, i64 2)
  %m7 = call i1 @test_ulp64_le(double %lp_p, i64 4599988492543233813, i64 2)
  %m8 = call i1 @test_ulp64_le(double %cb_x, i64 5093275358999595409, i64 1)
  %m9 = call i1 @test_ulp64_le(double %th_x, i64 4597459041311750879, i64 2)
  %m10 = call i1 @test_ulp64_le(double %sh_x, i64 4588907334190029692, i64 2)
  %m11 = call i1 @test_ulp64_le(double %ch_x, i64 9217315931308993972, i64 2)
  ; L5: srgb_to_linear(1.0f) == 1.0f exact & tanh(NaN) == NaN
  %sr1 = call float @lml_srgb_to_linear(float 1.0)
  %m12 = fcmp oeq float %sr1, 1.0
  %th_nan = call double @lml_tanh(double f0x7FF8000000000000)
  %m13 = fcmp uno double %th_nan, %th_nan
  %ma0 = and i1 %m0, %m1
  %ma1 = and i1 %m2, %m3
  %ma2 = and i1 %m4, %m5
  %ma3 = and i1 %m6, %m7
  %ma4 = and i1 %m8, %m9
  %ma5 = and i1 %m10, %m11
  %ma6 = and i1 %m12, %m13
  %mb0 = and i1 %ma0, %ma1
  %mb1 = and i1 %ma2, %ma3
  %mb2 = and i1 %ma4, %ma5
  %mc0 = and i1 %mb0, %mb1
  %mc1 = and i1 %mb2, %ma6
  %mok = and i1 %mc0, %mc1
  %moki = zext i1 %mok to i32
  call void @lml_test_record(ptr @t_math_std2, i32 %moki)

  ; 2. Compress STD2-H5, M4, L4
  %obuf = alloca [64 x i8], align 8
  %olen = alloca i64, align 8
  %gp = alloca ptr, align 8
  %gl = alloca i64, align 8
  ; H5 + L4: max_out=0 rejects non-empty & zeroes out_buf/out_len; accepts empty gzip
  store ptr @s_hello, ptr %gp, align 8
  store i64 77, ptr %gl, align 8
  %c_m0_ne = call i32 @lml_gzip_decompress_capped_alloc(ptr @g_gz_hello, i64 25, i64 0, ptr %gp, ptr %gl)
  %gp0 = load ptr, ptr %gp, align 8
  %gl0 = load i64, ptr %gl, align 8
  %c_m0_em = call i32 @lml_gzip_decompress_capped_alloc(ptr @g_gz_emp, i64 20, i64 0, ptr %gp, ptr %gl)
  %gp1 = load ptr, ptr %gp, align 8
  %gl1 = load i64, ptr %gl, align 8
  call void @lml_free(ptr %gp1)
  ; M4: zlib trailing garbage, FHCRC ok/bad, reserved FLG, gzip trailing garbage, multi-member
  store i64 999, ptr %olen, align 8
  %c_zgarb = call i32 @lml_zlib_decompress(ptr @g_z_garb, i64 14, ptr %obuf, i64 64, ptr %olen)
  %zl_zgarb = load i64, ptr %olen, align 8
  store i64 999, ptr %olen, align 8
  %c_ir_bad = call i32 @lml_inflate_raw(ptr @g_z_garb, i64 14, ptr %obuf, i64 0, ptr %olen)
  %zl_ir_bad = load i64, ptr %olen, align 8
  store i64 999, ptr %olen, align 8
  %c_dr_bad = call i32 @lml_deflate_raw(ptr @s_hello, i64 5, ptr %obuf, i64 1, ptr %olen)
  %zl_dr_bad = load i64, ptr %olen, align 8
  %c_hc_ok = call i32 @lml_gzip_decompress_alloc(ptr @g_gz_hcrc_ok, i64 26, ptr %gp, ptr %gl)
  %gp_hc = load ptr, ptr %gp, align 8
  %gl_hc = load i64, ptr %gl, align 8
  call void @lml_free(ptr %gp_hc)
  %c_hc_bd = call i32 @lml_gzip_decompress_alloc(ptr @g_gz_hcrc_bad, i64 26, ptr %gp, ptr %gl)
  %c_rsv = call i32 @lml_gzip_decompress_alloc(ptr @g_gz_rsv, i64 22, ptr %gp, ptr %gl)
  %c_gtr = call i32 @lml_gzip_decompress_alloc(ptr @g_gz_trail, i64 23, ptr %gp, ptr %gl)
  %c_mul = call i32 @lml_gzip_decompress_alloc(ptr @g_gz_multi, i64 67, ptr %gp, ptr %gl)
  %gp_m = load ptr, ptr %gp, align 8
  %gl_m = load i64, ptr %gl, align 8
  %mul_b0 = icmp ne ptr %gp_m, null
  br i1 %mul_b0, label %chk_mul_bytes, label %after_mul
chk_mul_bytes:
  %mb_0 = load i8, ptr %gp_m, align 1
  %mb_4p = getelementptr i8, ptr %gp_m, i64 4
  %mb_4 = load i8, ptr %mb_4p, align 1
  %mb_ok0 = icmp eq i8 %mb_0, 104 ; 'h'
  %mb_ok4 = icmp eq i8 %mb_4, 107 ; 'k'
  %mb_ok = and i1 %mb_ok0, %mb_ok4
  call void @lml_free(ptr %gp_m)
  br label %after_mul
after_mul:
  %mul_ch_ok = phi i1 [ false, %entry ], [ %mb_ok, %chk_mul_bytes ]
  ; L4: zlib_compress rejects invalid src before writing 2-byte header and zeroes *out_len
  store i8 88, ptr %obuf, align 1
  store i64 999, ptr %olen, align 8
  %c_zinv = call i32 @lml_zlib_compress(ptr null, i64 5, ptr %obuf, i64 64, ptr %olen)
  %zl_zinv = load i64, ptr %olen, align 8
  %ob0 = load i8, ptr %obuf, align 1
  %k0 = icmp eq i32 %c_m0_ne, 0
  %k1 = icmp eq ptr %gp0, null
  %k2 = icmp eq i64 %gl0, 0
  %k3 = icmp eq i32 %c_m0_em, 1
  %k4 = icmp eq i64 %gl1, 0
  %k5 = icmp eq i32 %c_zgarb, 0
  %k6 = icmp eq i32 %c_hc_ok, 1
  %k7 = icmp eq i64 %gl_hc, 2
  %k8 = icmp eq i32 %c_hc_bd, 0
  %k9 = icmp eq i32 %c_rsv, 0
  %k10 = icmp eq i32 %c_gtr, 0
  %k11 = icmp eq i32 %c_mul, 1
  %k12 = icmp eq i64 %gl_m, 5
  %k13 = icmp eq i32 %c_zinv, 0
  %k14 = icmp eq i8 %ob0, 88
  %zlen_or0 = or i64 %zl_zgarb, %zl_ir_bad
  %zlen_or1 = or i64 %zl_dr_bad, %zl_zinv
  %zlen_or = or i64 %zlen_or0, %zlen_or1
  %zfail_or = or i32 %c_ir_bad, %c_dr_bad
  %k15 = icmp eq i64 %zlen_or, 0
  %k16 = icmp eq i32 %zfail_or, 0
  %k14_all0 = and i1 %k14, %k15
  %k14_all = and i1 %k14_all0, %k16
  %ca0 = and i1 %k0, %k1
  %ca1 = and i1 %k2, %k3
  %ca2 = and i1 %k4, %k5
  %ca3 = and i1 %k6, %k7
  %ca4 = and i1 %k8, %k9
  %ca5 = and i1 %k10, %k11
  %ca6 = and i1 %k12, %mul_ch_ok
  %ca7 = and i1 %k13, %k14_all
  %cb0 = and i1 %ca0, %ca1
  %cb1 = and i1 %ca2, %ca3
  %cb2 = and i1 %ca4, %ca5
  %cb3 = and i1 %ca6, %ca7
  %cc0 = and i1 %cb0, %cb1
  %cc1 = and i1 %cb2, %cb3
  %cok = and i1 %cc0, %cc1
  %coki = zext i1 %cok to i32
  call void @lml_test_record(ptr @t_comp_std2, i32 %coki)

  ; 3. JSON STD2-M5, M6, M7, L3
  %jc_posp = getelementptr %struct.LmlJsonCursor, ptr %jc, i64 0, i32 2
  ; M6: peek(null / pos=-1) == -1; adv bounded
  call void @lml_json_init(ptr %jc, ptr null, i32 5)
  %pk_n = call i32 @lml_json_peek_byte(ptr %jc)
  call void @lml_json_init(ptr %jc, ptr @j_abc, i32 3)
  store i32 -1, ptr %jc_posp, align 4
  %pk_neg = call i32 @lml_json_peek_byte(ptr %jc)
  call void @lml_json_init(ptr %jc, ptr @j_abc, i32 1)
  call void @lml_json_advance_byte(ptr %jc)
  call void @lml_json_advance_byte(ptr %jc)
  %adv_pos = load i32, ptr %jc_posp, align 4
  ; M5: negative depth + delimiter enforcement on i64/bool/skip
  call void @lml_json_init(ptr %jc, ptr @j_0p5, i32 3)
  %sk_neg = call i32 @lml_json_skip_value(ptr %jc, i32 -1)
  %pi_05 = call i32 @lml_json_parse_i64(ptr %jc, ptr %jiv)
  call void @lml_json_init(ptr %jc, ptr @j_123abc, i32 6)
  %pi_garb = call i32 @lml_json_parse_i64(ptr %jc, ptr %jiv)
  %sk_garb = call i32 @lml_json_skip_value(ptr %jc, i32 0)
  call void @lml_json_init(ptr %jc, ptr @j_trueabc, i32 7)
  %pb_garb = call i32 @lml_json_parse_bool(ptr %jc, ptr %jbv)
  ; M7: cstr null/cap<=0/trunc/embedded-nul rejection + exact-fit success
  call void @lml_json_init(ptr %jc, ptr @j_abc_q, i32 5)
  %cs_null = call i32 @lml_json_parse_string_cstr(ptr %jc, ptr null, i32 8)
  %cs_cap0 = call i32 @lml_json_parse_string_cstr(ptr %jc, ptr %jdst, i32 0)
  %cs_trnc = call i32 @lml_json_parse_string_cstr(ptr %jc, ptr %jdst, i32 3)
  %cs_ok = call i32 @lml_json_parse_string_cstr(ptr %jc, ptr %jdst, i32 4)
  %cs_eq = call i32 @lml_str_eq(ptr %jdst, ptr @j_abc)
  call void @lml_json_init(ptr %jc, ptr @j_abc_nul, i32 10)
  %cs_nul = call i32 @lml_json_parse_string_cstr(ptr %jc, ptr %jdst, i32 8)
  ; L3: append_escaped_string negative len / null ptr + parse_string failure rollback
  call void @lml_buf_init(ptr %jbuf)
  %es_neg = call i32 @lml_json_append_escaped_string(ptr %jbuf, ptr @j_abc, i32 -1)
  %es_nul = call i32 @lml_json_append_escaped_string(ptr %jbuf, ptr null, i32 2)
  %push_pre = call i32 @lml_buf_push_cstr(ptr %jbuf, ptr @j_pre)
  call void @lml_json_init(ptr %jc, ptr @j_bad_esc, i32 12)
  %ps_fail = call i32 @lml_json_parse_string_append_to_buf(ptr %jc, ptr %jbuf)
  %ps_pos = load i32, ptr %jc_posp, align 4
  %jb_dp = getelementptr %struct.LmlByteBuf, ptr %jbuf, i64 0, i32 0
  %jb_lp = getelementptr %struct.LmlByteBuf, ptr %jbuf, i64 0, i32 1
  %jb_d = load ptr, ptr %jb_dp, align 8
  %jb_l = load i32, ptr %jb_lp, align 4
  %jb_eq = call i32 @lml_str_eq(ptr %jb_d, ptr @j_pre)
  call void @lml_buf_free(ptr %jbuf)

  %j0 = icmp eq i32 %pk_n, -1
  %j1 = icmp eq i32 %pk_neg, -1
  %j2 = icmp eq i32 %adv_pos, 1
  %j3 = icmp eq i32 %sk_neg, 0
  %j4 = icmp eq i32 %pi_05, 0
  %j5 = icmp eq i32 %pi_garb, 0
  %j6 = icmp eq i32 %sk_garb, 0
  %j7 = icmp eq i32 %pb_garb, 0
  %j8 = icmp eq i32 %cs_null, 0
  %j9 = icmp eq i32 %cs_cap0, 0
  %j10 = icmp eq i32 %cs_trnc, 0
  %j11 = icmp eq i32 %cs_ok, 1
  %j12 = icmp ne i32 %cs_eq, 0
  %j13 = icmp eq i32 %cs_nul, 0
  %j14 = icmp eq i32 %es_neg, 0
  %j15 = icmp eq i32 %es_nul, 0
  %j16 = icmp eq i32 %ps_fail, 0
  %j17 = icmp eq i32 %ps_pos, 0
  %j18 = icmp eq i32 %jb_l, 4
  %j19 = icmp ne i32 %jb_eq, 0
  %ja0 = and i1 %j0, %j1
  %ja1 = and i1 %j2, %j3
  %ja2 = and i1 %j4, %j5
  %ja3 = and i1 %j6, %j7
  %ja4 = and i1 %j8, %j9
  %ja5 = and i1 %j10, %j11
  %ja6 = and i1 %j12, %j13
  %ja7 = and i1 %j14, %j15
  %ja8 = and i1 %j16, %j17
  %ja9 = and i1 %j18, %j19
  %jb0 = and i1 %ja0, %ja1
  %jb1 = and i1 %ja2, %ja3
  %jb2 = and i1 %ja4, %ja5
  %jb3 = and i1 %ja6, %ja7
  %jb4 = and i1 %ja8, %ja9
  %jc0 = and i1 %jb0, %jb1
  %jc1 = and i1 %jb2, %jb3
  %jc2 = and i1 %jc0, %jc1
  %jok = and i1 %jc2, %jb4
  %joki = zext i1 %jok to i32
  call void @lml_test_record(ptr @t_json_std2, i32 %joki)
  ret void
}

define internal void @test_inflate_11bit_subtbl() nounwind {
entry:
  %out_big = alloca [1024 x i8], align 8
  %out_ex = alloca [518 x i8], align 8
  %olen = alloca i64, align 8

  ; 1. Deep 1..15-bit litlen + 1..15-bit dist dynamic stream via fast path (cap=1024 >= 518+336)
  %ok_fast = call i32 @lml_inflate_raw(ptr @g_raw_deep15, i64 293, ptr %out_big, i64 1024, ptr %olen)
  %len_fast = load i64, ptr %olen, align 8
  %crc_fast = call i32 @lml_crc32(ptr %out_big, i64 518, i32 0)

  ; 2. Same stream via exact-capacity slow-path tail (cap=518)
  %ok_ex = call i32 @lml_inflate_raw(ptr @g_raw_deep15, i64 293, ptr %out_ex, i64 518, ptr %olen)
  %len_ex = load i64, ptr %olen, align 8
  %crc_ex = call i32 @lml_crc32(ptr %out_ex, i64 518, i32 0)

  ; 3. Off-by-one capacity overflow and 1-byte input truncation must fail cleanly
  %fail_cap = call i32 @lml_inflate_raw(ptr @g_raw_deep15, i64 293, ptr %out_ex, i64 517, ptr %olen)
  %fail_tr = call i32 @lml_inflate_raw(ptr @g_raw_deep15, i64 292, ptr %out_big, i64 1024, ptr %olen)

  ; 4. Single-symbol 1-bit EOB dynamic litlen + 0-symbol empty dist -> 0 bytes OK
  %ok_eob = call i32 @lml_inflate_raw(ptr @g_raw_eob_only, i64 14, ptr %out_big, i64 1024, ptr %olen)
  %len_eob = load i64, ptr %olen, align 8

  ; 5. Invalid fixed symbols (litlen 286, dist 30) and incomplete tree (max_len=2) must fail
  %fail_ll = call i32 @lml_inflate_raw(ptr @g_raw_bad_ll286, i64 3, ptr %out_big, i64 1024, ptr %olen)
  %fail_d = call i32 @lml_inflate_raw(ptr @g_raw_bad_d30, i64 4, ptr %out_big, i64 1024, ptr %olen)
  %fail_inc = call i32 @lml_inflate_raw(ptr @g_raw_incomp2, i64 14, ptr %out_big, i64 1024, ptr %olen)

  %c0 = icmp eq i32 %ok_fast, 1
  %c1 = icmp eq i64 %len_fast, 518
  %c2 = icmp eq i32 %crc_fast, -1215555262
  %c3 = icmp eq i32 %ok_ex, 1
  %c4 = icmp eq i64 %len_ex, 518
  %c5 = icmp eq i32 %crc_ex, -1215555262
  %c6 = icmp eq i32 %fail_cap, 0
  %c7 = icmp eq i32 %fail_tr, 0
  %c8 = icmp eq i32 %ok_eob, 1
  %c9 = icmp eq i64 %len_eob, 0
  %c10 = icmp eq i32 %fail_ll, 0
  %c11 = icmp eq i32 %fail_d, 0
  %c12 = icmp eq i32 %fail_inc, 0

  %a0 = and i1 %c0, %c1
  %a1 = and i1 %c2, %c3
  %a2 = and i1 %c4, %c5
  %a3 = and i1 %c6, %c7
  %a4 = and i1 %c8, %c9
  %a5 = and i1 %c10, %c11
  %b0 = and i1 %a0, %a1
  %b1 = and i1 %a2, %a3
  %b2 = and i1 %a4, %a5
  %d0 = and i1 %b0, %b1
  %d1 = and i1 %b2, %c12
  %ok = and i1 %d0, %d1
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_comp_subtbl, i32 %oki)
  ret void
}

@t_next = private unnamed_addr constant [21 x i8] c"math/exact_then_next\00"
@t_pow4 = private unnamed_addr constant [28 x i8] c"math/nonnegative_base_lanes\00"
declare float @lml_add_then_next_down(float, float)
declare float @lml_sub_then_next_up(float, float)
declare float @lml_mul_then_next_up(float, float)
declare float @lml_mul_then_next_down(float, float)
declare <4 x float> @lml_pow4f_nonnegative_base(<4 x float>, <4 x float>)
declare i1 @llvm.vector.reduce.and.v4i1(<4 x i1>)

; Even exactly representable results are advanced to a neighboring float.
define internal void @test_adjacent_and_power() nounwind {
entry:
  %a = call float @lml_add_then_next_down(float 0.5, float 0.5)
  %s = call float @lml_sub_then_next_up(float 2.0, float 1.0)
  %u = call float @lml_mul_then_next_up(float 2.0, float 0.5)
  %d = call float @lml_mul_then_next_down(float 2.0, float 0.5)
  %ad = fcmp oeq float %a, f0x3F7FFFFF
  %su = fcmp oeq float %s, f0x3F800001
  %mu = fcmp oeq float %u, %s
  %md = fcmp oeq float %d, %a
  %lo = and i1 %ad, %md
  %hi = and i1 %su, %mu
  %ok = and i1 %lo, %hi
  %rc = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_next, i32 %rc)
  %p = call <4 x float> @lml_pow4f_nonnegative_base(<4 x float> <float 0.0, float 1.0, float 4.0, float 2.0>, <4 x float> <float 2.0, float -3.0, float 0.5, float -2.0>)
  %eq = fcmp oeq <4 x float> %p, <float 0.0, float 1.0, float 2.0, float 0.25>
  %all = call i1 @llvm.vector.reduce.and.v4i1(<4 x i1> %eq)
  %pow = zext i1 %all to i32
  call void @lml_test_record(ptr @t_pow4, i32 %pow)
  ret void
}

define dso_local void @test_math_compress_all() nounwind {
entry:
  call void @test_ulp_policy()
  call void @test_core_ext()
  call void @test_math()
  call void @test_math_edges()
  call void @test_interval()
  call void @test_adjacent_and_power()
  call void @test_dense_endpoint()
  call void @test_stream_edges()
  call void @test_compress()
  call void @test_compress_alloc()
  call void @test_std2_math_comp_json()
  call void @test_json_cstr()
  call void @test_inflate_11bit_subtbl()
  ret void
}

declare double @lml_hypot(double, double)
declare float @lml_lerpf(float, float, float)
declare float @lml_erfinvf(float)
declare float @lml_atan2f(float, float)
declare <4 x float> @lml_log4f(<4 x float>)
declare float @lml_diff_of_products(float, float, float, float)
declare float @lml_sum_of_products(float, float, float, float)
declare i32 @lml_quadratic(float, float, float, ptr, ptr)

@t_limits = private constant [22 x i8] c"math/hypot_pow_limits\00"
@t_mono = private constant [21 x i8] c"math/adjacent_inputs\00"
@t_scalar = private constant [17 x i8] c"math/float_edges\00"
@t_simd = private constant [22 x i8] c"math/fast_mixed_lanes\00"
@t_streams = private constant [30 x i8] c"compress/distance_and_overlap\00"

define internal void @test_math_edges() nounwind {
entry:
  %lo = alloca float, align 4
  %hi = alloca float, align 4
  %h0 = call double @lml_hypot(double f0x7FEFFFFFFFFFFFFF, double f0x7E50000000000000)
  %h1 = call double @lml_hypot(double f0x7FE6A09E667F3BCC, double f0x7FE6A09E667F3BCC)
  %p0 = call double @lml_pow(double f0x3FF57E53701166F2, double f0x40A2C97A3BD74F5B)
  %p1 = call double @lml_pow(double f0x3FF789B475A1F974, double f0xC09E291DB33005C3)
  %oh0 = call i1 @test_ulp64_le(double %h0, i64 9218868437227405312, i64 1)
  %oh1 = call i1 @test_ulp64_le(double %h1, i64 9218868437227405311, i64 0)
  %op0 = call i1 @test_ulp64_le(double %p0, i64 9218868437227405311, i64 0)
  %op1 = call i1 @test_ulp64_le(double %p1, i64 1, i64 0)
  %limits_1 = and i1 %oh0, %oh1
  %limits_2 = and i1 %limits_1, %op0
  %limits_3 = and i1 %limits_2, %op1
  %limits_i = zext i1 %limits_3 to i32
  call void @lml_test_record(ptr @t_limits, i32 %limits_i)
  %cbrt0 = call double @lml_cbrt(double f0x0018B9542E8CC39E)
  %cbrt1 = call double @lml_cbrt(double f0x0018B9542E8CC39F)
  %cbrt = fcmp ole double %cbrt0, %cbrt1
  %log1p0 = call double @lml_log1p(double f0x3FE66782B456B001)
  %log1p1 = call double @lml_log1p(double f0x3FE66782B456B002)
  %log1p = fcmp ole double %log1p0, %log1p1
  %tanh0 = call double @lml_tanh(double f0x3FE66EA700A94CEA)
  %tanh1 = call double @lml_tanh(double f0x3FE66EA700A94CEB)
  %tanh = fcmp ole double %tanh0, %tanh1
  %mono_1 = and i1 %cbrt, %log1p
  %mono_2 = and i1 %mono_1, %tanh
  %mono_i = zext i1 %mono_2 to i32
  call void @lml_test_record(ptr @t_mono, i32 %mono_i)

  %lerp = call float @lml_lerpf(float 0.25390625, float f0x7F7FFFFF, float f0x7F7FFFFF)
  %erf = call float @lml_erfinvf(float f0x3F7FF4A6)
  %erf_max = call float @lml_erfinvf(float f0x3F7FFFFF)
  %erf_p1 = call float @lml_erfinvf(float 1.0)
  %erf_nan = call float @lml_erfinvf(float f0x7FC00000)
  %ok_erf_max = call i1 @test_ulp32_le(float %erf_max, i32 1081427915, i32 1)
  %ok_erf_p1 = fcmp oeq float %erf_p1, %erf_max
  %ok_erf_nan = fcmp uno float %erf_nan, %erf_nan
  %atan = call float @lml_atan2f(float 176.0, float 171.0)
  ; The exact product (31 * 2^50) * (1082401 * 2^53) is the overflow midpoint.
  %diff = call float @lml_diff_of_products(float f0x5AF80000, float f0x64042108, float 1.0, float 1.0)
  %sum = call float @lml_sum_of_products(float f0x5AF80000, float f0x64042108, float -1.0, float 1.0)
  store float 2.0, ptr %lo, align 4
  store float 3.0, ptr %hi, align 4
  %rc = call i32 @lml_quadratic(float 1.0, float f0x7F800000, float 1.0, ptr %lo, ptr %hi)
  %l = load float, ptr %lo, align 4
  %h = load float, ptr %hi, align 4
  %reject = icmp eq i32 %rc, 0
  %same_l = fcmp oeq float %l, 2.0
  %same_h = fcmp oeq float %h, 3.0
  %ok_lerp = call i1 @test_ulp32_le(float %lerp, i32 2139095039, i32 0)
  %ok_erf0 = call i1 @test_ulp32_le(float %erf, i32 1076490432, i32 1)
  %ok_erf_a = and i1 %ok_erf0, %ok_erf_max
  %ok_erf_b = and i1 %ok_erf_p1, %ok_erf_nan
  %ok_erf = and i1 %ok_erf_a, %ok_erf_b
  %ok_atan = call i1 @test_ulp32_le(float %atan, i32 1061994525, i32 1)
  %ok_diff = call i1 @test_ulp32_le(float %diff, i32 2139095039, i32 0)
  %ok_sum = call i1 @test_ulp32_le(float %sum, i32 2139095039, i32 0)
  %scalar_1 = and i1 %reject, %same_l
  %scalar_2 = and i1 %scalar_1, %same_h
  %scalar_3 = and i1 %scalar_2, %ok_lerp
  %scalar_4 = and i1 %scalar_3, %ok_erf
  %scalar_5 = and i1 %scalar_4, %ok_atan
  %scalar_6 = and i1 %scalar_5, %ok_diff
  %scalar_7 = and i1 %scalar_6, %ok_sum
  %scalar_i = zext i1 %scalar_7 to i32
  call void @lml_test_record(ptr @t_scalar, i32 %scalar_i)

  %logv = call <4 x float> @lml_log4f(<4 x float> <float f0x00000001, float f0x00000000, float f0x7F800000, float f0xBF800000>)
  %log0_v = extractelement <4 x float> %logv, i32 0
  %log0_ok = call i1 @test_ulp32_le(float %log0_v, i32 -1026650416, i32 0)
  %log1_v = extractelement <4 x float> %logv, i32 1
  %log1_ok = call i1 @test_ulp32_le(float %log1_v, i32 -8388608, i32 0)
  %log2_v = extractelement <4 x float> %logv, i32 2
  %log2_ok = call i1 @test_ulp32_le(float %log2_v, i32 2139095040, i32 0)
  %log3_v = extractelement <4 x float> %logv, i32 3
  %log3_ok = call i1 @test_ulp32_le(float %log3_v, i32 2143289344, i32 0)

  %expv = call <4 x float> @lml_exp4f_approx(<4 x float> <float f0x42B17217, float f0xC2B40000, float f0xFF800000, float f0x7FC00000>)
  %exp0_v = extractelement <4 x float> %expv, i32 0
  %exp0_ok = call i1 @test_ulp32_le(float %exp0_v, i32 2139094916, i32 64)
  %exp1_v = extractelement <4 x float> %expv, i32 1
  %exp1_ok = call i1 @test_ulp32_le(float %exp1_v, i32 584744, i32 2)
  %exp2_v = extractelement <4 x float> %expv, i32 2
  %exp2_ok = call i1 @test_ulp32_le(float %exp2_v, i32 0, i32 0)
  %exp3_v = extractelement <4 x float> %expv, i32 3
  %exp3_ok = call i1 @test_ulp32_le(float %exp3_v, i32 2143289344, i32 0)
  %simd_1 = and i1 %log0_ok, %log1_ok
  %simd_2 = and i1 %simd_1, %log2_ok
  %simd_3 = and i1 %simd_2, %log3_ok
  %simd_4 = and i1 %simd_3, %exp0_ok
  %simd_5 = and i1 %simd_4, %exp1_ok
  %simd_6 = and i1 %simd_5, %exp2_ok
  %simd_7 = and i1 %simd_6, %exp3_ok
  %simd_i = zext i1 %simd_7 to i32
  call void @lml_test_record(ptr @t_simd, i32 %simd_i)
  ret void
}

; Member two starts with length 3, distance 1. Its CRC and size describe AAA.
@cross_member = private constant [42 x i8] c"\1F\8B\08\00\00\00\00\00\00\FFs\04\00\8B\9E\D9\D3\01\00\00\00\1F\8B\08\00\00\00\00\00\00\03\03\02\00\A71\A0f\03\00\00\00"
; A literal and a distance-1 run produce 259 bytes, then distance 257.
@window512 = private constant [13 x i8] c"\18\19s\1C\05\C0\00\00\00.\D9B\87"
; HDIST=32, only distance 0 has a code. Literal A followed by EOB.
@dist32 = private constant [46 x i8] c"\05\DF\01\04\00\00\00\00\10\00\00\00\00\00\00\00\00\01\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\80\01\00\00\00\02"

declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
define internal void @test_stream_edges() nounwind {
entry:
  %buf = alloca [512 x i8], align 8
  %src = alloca [13 x i8], align 1
  %out = alloca ptr, align 8
  %len = alloca i64, align 8
  %g = call i32 @lml_gzip_decompress_alloc(ptr @cross_member, i64 42, ptr %out, ptr %len)
  %gp = load ptr, ptr %out, align 8
  call void @lml_free(ptr %gp)
  %bad_ref = icmp eq i32 %g, 0
  %large = call i32 @lml_zlib_decompress(ptr @window512, i64 13, ptr %buf, i64 512, ptr %len)
  %n = load i64, ptr %len, align 8
  %accepted = icmp eq i32 %large, 1
  %complete = icmp eq i64 %n, 262
  call void @llvm.memcpy.p0.p0.i64(ptr %src, ptr @window512, i64 13, i1 false)
  ; Change only CMF and FCHECK to advertise 256 bytes (08 1D).
  store i8 8, ptr %src, align 1
  %flg = getelementptr i8, ptr %src, i64 1
  store i8 29, ptr %flg, align 1
  %small = call i32 @lml_zlib_decompress(ptr %src, i64 13, ptr %buf, i64 512, ptr %len)
  %limited = icmp eq i32 %small, 0
  %hd = call i32 @lml_inflate_raw(ptr @dist32, i64 46, ptr %buf, i64 512, ptr %len)
  %count = load i64, ptr %len, align 8
  %byte = load i8, ptr %buf, align 1
  %valid = icmp eq i32 %hd, 1
  %one = icmp eq i64 %count, 1
  %literal = icmp eq i8 %byte, 65
  %alias = call i32 @lml_zlib_compress(ptr %buf, i64 1, ptr %buf, i64 512, ptr %len)
  %first = load i8, ptr %buf, align 1
  %reject = icmp eq i32 %alias, 0
  %preserved = icmp eq i8 %first, 65
  %streams_1 = and i1 %bad_ref, %accepted
  %streams_2 = and i1 %streams_1, %complete
  %streams_3 = and i1 %streams_2, %limited
  %streams_4 = and i1 %streams_3, %valid
  %streams_5 = and i1 %streams_4, %one
  %streams_6 = and i1 %streams_5, %literal
  %streams_7 = and i1 %streams_6, %reject
  %streams_8 = and i1 %streams_7, %preserved
  %streams_i = zext i1 %streams_8 to i32
  call void @lml_test_record(ptr @t_streams, i32 %streams_i)
  ret void
}

%struct.LmlInterval = type { float, float }
@t_round = private unnamed_addr constant [22 x i8] c"math/outward_interval\00", align 1

declare float @lml_add_then_next_up(float, float)
declare float @lml_sub_then_next_down(float, float)
declare float @lml_div_then_next_up(float, float)
declare float @lml_div_then_next_down(float, float)
declare %struct.LmlInterval @lml_interval_from_error(float, float)
declare %struct.LmlInterval @lml_interval_mul(%struct.LmlInterval, %struct.LmlInterval)
declare %struct.LmlInterval @lml_interval_add(%struct.LmlInterval, %struct.LmlInterval)
declare %struct.LmlInterval @lml_interval_sub(%struct.LmlInterval, %struct.LmlInterval)

define internal void @test_interval() nounwind {
entry:
  %z = call %struct.LmlInterval @lml_interval_from_error(float -0.0, float 0.0)
  %zl = extractvalue %struct.LmlInterval %z, 0
  %zb = bitcast float %zl to i32
  %exact = icmp eq i32 %zb, -2147483648
  %up = call float @lml_add_then_next_up(float -0.0, float -0.0)
  %down = call float @lml_sub_then_next_down(float 0.0, float 0.0)
  %ui = bitcast float %up to i32
  %di = bitcast float %down to i32
  %a = icmp eq i32 %ui, 1
  %b = icmp eq i32 %di, -2147483647
  %ab = and i1 %a, %b
  %zeros = and i1 %ab, %exact
  %inf = call float @lml_div_then_next_up(float 1.0, float 0.0)
  %nan = call float @lml_div_then_next_down(float 0.0, float 0.0)
  %c = fcmp oeq float %inf, f0x7F800000
  %d = fcmp uno float %nan, %nan
  %cd = and i1 %c, %d
  %edge = and i1 %cd, %zeros
  %x = call %struct.LmlInterval @lml_interval_from_error(float 1.0, float 3.0)
  %y = call %struct.LmlInterval @lml_interval_from_error(float -1.0, float 0.5)
  %prod = call %struct.LmlInterval @lml_interval_mul(%struct.LmlInterval %x, %struct.LmlInterval %y)
  %l = extractvalue %struct.LmlInterval %prod, 0
  %h = extractvalue %struct.LmlInterval %prod, 1
  %lo = fcmp olt float %l, -6.0
  %hi = fcmp ogt float %h, 3.0
  %both = and i1 %lo, %hi
  %sum = call %struct.LmlInterval @lml_interval_add(%struct.LmlInterval %x, %struct.LmlInterval %y)
  %diff = call %struct.LmlInterval @lml_interval_sub(%struct.LmlInterval %x, %struct.LmlInterval %y)
  %s = extractvalue %struct.LmlInterval %sum, 0
  %t = extractvalue %struct.LmlInterval %diff, 1
  %e = fcmp olt float %s, -3.5
  %f = fcmp ogt float %t, 5.5
  %ef = and i1 %e, %f
  %finite = and i1 %both, %ef
  %ok = and i1 %finite, %edge
  %r = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_round, i32 %r)
  ret void
}

@t_dense_ep = private unnamed_addr constant [20 x i8] c"core/dense_and_ipv4\00", align 1
@server = private unnamed_addr constant [16 x i8] c"127.0.0.1:65535\00", align 1
@bad_server = private unnamed_addr constant [13 x i8] c"256.1.2.3:42\00", align 1
declare ptr @lml_alloc_zero_with_hugepage_hint(i64)
declare i32 @lml_ipv4_parse_endpoint(ptr, ptr, ptr)

define internal void @test_dense_endpoint() nounwind {
entry:
  %ip = alloca i32, align 4
  %port = alloca i32, align 4
  %buffer = call ptr @lml_alloc_zero_with_hugepage_hint(i64 2097153)
  %null = icmp eq ptr %buffer, null
  br i1 %null, label %fail, label %check
check:
  %last = getelementptr i8, ptr %buffer, i64 2097152
  %zero = load i8, ptr %last, align 1
  %z = icmp eq i8 %zero, 0
  call void @lml_free(ptr %buffer)
  store i32 0, ptr %ip, align 4
  store i32 0, ptr %port, align 4
  %a = call i32 @lml_ipv4_parse_endpoint(ptr @server, ptr %ip, ptr %port)
  %b = call i32 @lml_ipv4_parse_endpoint(ptr @bad_server, ptr %ip, ptr %port)
  %addr = load i32, ptr %ip, align 4
  %num = load i32, ptr %port, align 4
  %good = icmp eq i32 %a, 1
  %bad = icmp eq i32 %b, 0
  %x = icmp eq i32 %addr, 16777343
  %y = icmp eq i32 %num, 65535
  %xy = and i1 %x, %y
  %ab = and i1 %good, %bad
  %ep = and i1 %xy, %ab
  %ok = and i1 %ep, %z
  %v = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_dense_ep, i32 %v)
  ret void
fail:
  call void @lml_test_record(ptr @t_dense_ep, i32 0)
  ret void
}

@t_json_cstr = private constant [18 x i8] c"json/cstr_overlap\00"
@raw_cstr = private constant [9 x i8] c" \09\22a\C3\A9z\22\00"
@raw_value = private constant [5 x i8] c"a\C3\A9z\00"
@esc_cstr = private constant [14 x i8] c"\22xy\5Cu0061\5Cnz\22\00"
@esc_value = private constant [6 x i8] c"xya\0Az\00"
@empty_cstr = private constant [2 x i8] c"\22\22"

define internal void @test_json_cstr() nounwind {
entry:
  %jc = alloca %struct.LmlJsonCursor, align 8
  %buf = alloca [14 x i8], align 1
  %pos = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 2
  ; Move a UTF-8 string one byte to the right. A short buffer must leave
  ; both the source and the position before leading whitespace intact.
  call void @llvm.memcpy.p0.p0.i64(ptr %buf, ptr @raw_cstr, i64 9, i1 false)
  %dst = getelementptr i8, ptr %buf, i32 4
  call void @lml_json_init(ptr %jc, ptr %buf, i32 8)
  %short = call i32 @lml_json_parse_string_cstr(ptr %jc, ptr %dst, i32 4)
  %before = load i32, ptr %pos, align 4
  %intact = call i32 @lml_str_eq(ptr %buf, ptr @raw_cstr)
  %raw = call i32 @lml_json_parse_string_cstr(ptr %jc, ptr %dst, i32 5)
  %after = load i32, ptr %pos, align 4
  %equal = call i32 @lml_str_eq(ptr %dst, ptr @raw_value)
  %bad = or i32 %short, %before
  %rolled = icmp eq i32 %bad, 0
  %advanced = icmp eq i32 %after, 8
  %positions = and i1 %rolled, %advanced
  ; Escaped data can shrink to fit the destination, even in place.
  call void @llvm.memcpy.p0.p0.i64(ptr %buf, ptr @esc_cstr, i64 14, i1 false)
  call void @lml_json_init(ptr %jc, ptr %buf, i32 13)
  %esc = call i32 @lml_json_parse_string_cstr(ptr %jc, ptr %buf, i32 6)
  %decoded = call i32 @lml_str_eq(ptr %buf, ptr @esc_value)
  call void @lml_json_init(ptr %jc, ptr @empty_cstr, i32 2)
  %empty = call i32 @lml_json_parse_string_cstr(ptr %jc, ptr %buf, i32 1)
  %nul = load i8, ptr %buf, align 1
  %terminated = icmp eq i8 %nul, 0
  %state = and i1 %positions, %terminated
  %ok = zext i1 %state to i32
  %a = and i32 %intact, %raw
  %b = and i32 %equal, %esc
  %c = and i32 %decoded, %empty
  %ab = and i32 %a, %b
  %abc = and i32 %ab, %c
  %pass = and i32 %ok, %abc
  call void @lml_test_record(ptr @t_json_cstr, i32 %pass)
  ret void
}

declare i32 @lml_inflate_raw_alloc(ptr, i64, ptr, ptr)
declare i32 @lml_zlib_decompress_alloc(ptr, i64, ptr, ptr)
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)
@t_comp_alloc = private unnamed_addr constant [28 x i8] c"compress/inflate_zlib_alloc\00", align 1
; Two stored blocks: "hello" (non-final) + "world" (final) -> "helloworld"
@g_raw_two_blk = private unnamed_addr constant [20 x i8] [i8 0, i8 5, i8 0, i8 -6, i8 -1, i8 104, i8 101, i8 108, i8 108, i8 111, i8 1, i8 5, i8 0, i8 -6, i8 -1, i8 119, i8 111, i8 114, i8 108, i8 100], align 1

define internal void @test_compress_alloc() nounwind {
entry:
  %raw_buf = alloca [256 x i8], align 8
  %z_buf = alloca [256 x i8], align 8
  %z_bad = alloca [256 x i8], align 8
  %z_emp = alloca [32 x i8], align 8
  %w_small = alloca [13 x i8], align 1
  %ff_buf = alloca [4096 x i8], align 8
  %c_len = alloca i64, align 8
  %z_len = alloca i64, align 8
  %ze_len = alloca i64, align 8
  %out_p = alloca ptr, align 8
  %out_l = alloca i64, align 8

  %pay_crc = call i32 @lml_crc32(ptr @s_payload, i64 64, i32 0)

  ; 1. Empty raw DEFLATE -> non-null buffer, len 0
  %r_emp = call i32 @lml_inflate_raw_alloc(ptr @g_raw_eob_only, i64 14, ptr %out_p, ptr %out_l)
  %p_remp = load ptr, ptr %out_p, align 8
  %l_remp = load i64, ptr %out_l, align 8
  call void @lml_free(ptr %p_remp)
  %ok_remp0 = icmp eq i32 %r_emp, 1
  %ok_remp1 = icmp ne ptr %p_remp, null
  %ok_remp2 = icmp eq i64 %l_remp, 0
  %ok_remp_a = and i1 %ok_remp0, %ok_remp1
  %ok_remp = and i1 %ok_remp_a, %ok_remp2

  ; 2. Small raw DEFLATE roundtrip
  %dc_ok = call i32 @lml_deflate_raw(ptr @s_payload, i64 64, ptr %raw_buf, i64 256, ptr %c_len)
  %cl = load i64, ptr %c_len, align 8
  %r_sm = call i32 @lml_inflate_raw_alloc(ptr %raw_buf, i64 %cl, ptr %out_p, ptr %out_l)
  %p_rsm = load ptr, ptr %out_p, align 8
  %l_rsm = load i64, ptr %out_l, align 8
  %crc_rsm = call i32 @lml_crc32(ptr %p_rsm, i64 %l_rsm, i32 0)
  call void @lml_free(ptr %p_rsm)
  %ok_rsm0 = icmp eq i32 %dc_ok, 1
  %ok_rsm1 = icmp eq i32 %r_sm, 1
  %ok_rsm2 = icmp eq i64 %l_rsm, 64
  %ok_rsm3 = icmp eq i32 %crc_rsm, %pay_crc
  %ok_rsm_a = and i1 %ok_rsm0, %ok_rsm1
  %ok_rsm_b = and i1 %ok_rsm2, %ok_rsm3
  %ok_rsm = and i1 %ok_rsm_a, %ok_rsm_b

  ; 3. Multi-block raw DEFLATE ("hello" + "world")
  %r_mul = call i32 @lml_inflate_raw_alloc(ptr @g_raw_two_blk, i64 20, ptr %out_p, ptr %out_l)
  %p_rmul = load ptr, ptr %out_p, align 8
  %l_rmul = load i64, ptr %out_l, align 8
  %rmul_ok0 = icmp eq i32 %r_mul, 1
  %rmul_ok1 = icmp ne ptr %p_rmul, null
  %rmul_ok2 = icmp eq i64 %l_rmul, 10
  %rmul_a = and i1 %rmul_ok0, %rmul_ok1
  %rmul_can = and i1 %rmul_a, %rmul_ok2
  br i1 %rmul_can, label %chk_rmul, label %after_rmul
chk_rmul:
  %rm_b0 = load i8, ptr %p_rmul, align 1
  %rm_p9 = getelementptr i8, ptr %p_rmul, i64 9
  %rm_b9 = load i8, ptr %rm_p9, align 1
  %rm_c0 = icmp eq i8 %rm_b0, 104
  %rm_c9 = icmp eq i8 %rm_b9, 100
  %rm_ch = and i1 %rm_c0, %rm_c9
  br label %after_rmul
after_rmul:
  %ok_rmul = phi i1 [ false, %entry ], [ %rm_ch, %chk_rmul ]
  call void @lml_free(ptr %p_rmul)

  ; 4. Deep 15-bit dynamic raw DEFLATE (518 B -> exercises OutSink growth)
  %r_deep = call i32 @lml_inflate_raw_alloc(ptr @g_raw_deep15, i64 293, ptr %out_p, ptr %out_l)
  %p_rdeep = load ptr, ptr %out_p, align 8
  %l_rdeep = load i64, ptr %out_l, align 8
  %crc_rdeep = call i32 @lml_crc32(ptr %p_rdeep, i64 %l_rdeep, i32 0)
  call void @lml_free(ptr %p_rdeep)
  %ok_rd0 = icmp eq i32 %r_deep, 1
  %ok_rd1 = icmp eq i64 %l_rdeep, 518
  %ok_rd2 = icmp eq i32 %crc_rdeep, -1215555262
  %ok_rd_a = and i1 %ok_rd0, %ok_rd1
  %ok_rdeep = and i1 %ok_rd_a, %ok_rd2

  ; 5. Empty zlib roundtrip -> non-null buffer, len 0
  %zc_emp = call i32 @lml_zlib_compress(ptr @s_payload, i64 0, ptr %z_emp, i64 32, ptr %ze_len)
  %zel = load i64, ptr %ze_len, align 8
  %z_emp_rc = call i32 @lml_zlib_decompress_alloc(ptr %z_emp, i64 %zel, ptr %out_p, ptr %out_l)
  %p_zemp = load ptr, ptr %out_p, align 8
  %l_zemp = load i64, ptr %out_l, align 8
  call void @lml_free(ptr %p_zemp)
  %ok_zemp0 = icmp eq i32 %zc_emp, 1
  %ok_zemp1 = icmp eq i32 %z_emp_rc, 1
  %ok_zemp2 = icmp ne ptr %p_zemp, null
  %ok_zemp3 = icmp eq i64 %l_zemp, 0
  %ok_zemp_a = and i1 %ok_zemp0, %ok_zemp1
  %ok_zemp_b = and i1 %ok_zemp2, %ok_zemp3
  %ok_zemp = and i1 %ok_zemp_a, %ok_zemp_b

  ; 6. Small zlib roundtrip
  %zc_ok = call i32 @lml_zlib_compress(ptr @s_payload, i64 64, ptr %z_buf, i64 256, ptr %z_len)
  %zl = load i64, ptr %z_len, align 8
  %z_sm = call i32 @lml_zlib_decompress_alloc(ptr %z_buf, i64 %zl, ptr %out_p, ptr %out_l)
  %p_zsm = load ptr, ptr %out_p, align 8
  %l_zsm = load i64, ptr %out_l, align 8
  %crc_zsm = call i32 @lml_crc32(ptr %p_zsm, i64 %l_zsm, i32 0)
  call void @lml_free(ptr %p_zsm)
  %ok_zsm0 = icmp eq i32 %zc_ok, 1
  %ok_zsm1 = icmp eq i32 %z_sm, 1
  %ok_zsm2 = icmp eq i64 %l_zsm, 64
  %ok_zsm3 = icmp eq i32 %crc_zsm, %pay_crc
  %ok_zsm_a = and i1 %ok_zsm0, %ok_zsm1
  %ok_zsm_b = and i1 %ok_zsm2, %ok_zsm3
  %ok_zsm = and i1 %ok_zsm_a, %ok_zsm_b

  ; 7. Zlib >256 B growth + window enforcement
  %z_w512 = call i32 @lml_zlib_decompress_alloc(ptr @window512, i64 13, ptr %out_p, ptr %out_l)
  %p_w512 = load ptr, ptr %out_p, align 8
  %l_w512 = load i64, ptr %out_l, align 8
  call void @lml_free(ptr %p_w512)
  call void @llvm.memcpy.p0.p0.i64(ptr %w_small, ptr @window512, i64 13, i1 false)
  store i8 8, ptr %w_small, align 1
  %w_flg = getelementptr i8, ptr %w_small, i64 1
  store i8 29, ptr %w_flg, align 1
  store ptr @s_hello, ptr %out_p, align 8
  store i64 77, ptr %out_l, align 8
  %z_w256 = call i32 @lml_zlib_decompress_alloc(ptr %w_small, i64 13, ptr %out_p, ptr %out_l)
  %p_w256 = load ptr, ptr %out_p, align 8
  %l_w256 = load i64, ptr %out_l, align 8
  %ok_w0 = icmp eq i32 %z_w512, 1
  %ok_w1 = icmp eq i64 %l_w512, 262
  %ok_w2 = icmp eq i32 %z_w256, 0
  %ok_w3 = icmp eq ptr %p_w256, null
  %ok_w4 = icmp eq i64 %l_w256, 0
  %ok_wa = and i1 %ok_w0, %ok_w1
  %ok_wb = and i1 %ok_w2, %ok_w3
  %ok_wc = and i1 %ok_wa, %ok_wb
  %ok_win = and i1 %ok_wc, %ok_w4

  ; 8. Zlib trailing garbage & bad Adler-32 checksum (exercises fail_free)
  store ptr @s_hello, ptr %out_p, align 8
  store i64 77, ptr %out_l, align 8
  %z_garb = call i32 @lml_zlib_decompress_alloc(ptr @g_z_garb, i64 14, ptr %out_p, ptr %out_l)
  %p_zg = load ptr, ptr %out_p, align 8
  %l_zg = load i64, ptr %out_l, align 8
  call void @llvm.memcpy.p0.p0.i64(ptr %z_bad, ptr %z_buf, i64 %zl, i1 false)
  %zl_last = sub i64 %zl, 1
  %z_lastp = getelementptr i8, ptr %z_bad, i64 %zl_last
  %z_lastb = load i8, ptr %z_lastp, align 1
  %z_flip = xor i8 %z_lastb, 1
  store i8 %z_flip, ptr %z_lastp, align 1
  store ptr @s_hello, ptr %out_p, align 8
  store i64 77, ptr %out_l, align 8
  %z_bad_rc = call i32 @lml_zlib_decompress_alloc(ptr %z_bad, i64 %zl, ptr %out_p, ptr %out_l)
  %p_zb = load ptr, ptr %out_p, align 8
  %l_zb = load i64, ptr %out_l, align 8
  %ok_gb0 = icmp eq i32 %z_garb, 0
  %ok_gb1 = icmp eq ptr %p_zg, null
  %ok_gb2 = icmp eq i64 %l_zg, 0
  %ok_gb3 = icmp eq i32 %z_bad_rc, 0
  %ok_gb4 = icmp eq ptr %p_zb, null
  %ok_gb5 = icmp eq i64 %l_zb, 0
  %ok_gba = and i1 %ok_gb0, %ok_gb1
  %ok_gbb = and i1 %ok_gb2, %ok_gb3
  %ok_gbc = and i1 %ok_gb4, %ok_gb5
  %ok_gbd = and i1 %ok_gba, %ok_gbb
  %ok_gbad = and i1 %ok_gbd, %ok_gbc

  ; 9. Corrupt 4096 bytes of 0xFF immediate rejection
  call void @llvm.memset.p0.i8.i64(ptr %ff_buf, i8 -1, i64 4096, i1 false)
  store ptr @s_hello, ptr %out_p, align 8
  store i64 77, ptr %out_l, align 8
  %r_ff = call i32 @lml_inflate_raw_alloc(ptr %ff_buf, i64 4096, ptr %out_p, ptr %out_l)
  %p_rff = load ptr, ptr %out_p, align 8
  %l_rff = load i64, ptr %out_l, align 8
  store ptr @s_hello, ptr %out_p, align 8
  store i64 77, ptr %out_l, align 8
  %z_ff = call i32 @lml_zlib_decompress_alloc(ptr %ff_buf, i64 4096, ptr %out_p, ptr %out_l)
  %p_zff = load ptr, ptr %out_p, align 8
  %l_zff = load i64, ptr %out_l, align 8
  %ok_ff0 = icmp eq i32 %r_ff, 0
  %ok_ff1 = icmp eq ptr %p_rff, null
  %ok_ff2 = icmp eq i64 %l_rff, 0
  %ok_ff3 = icmp eq i32 %z_ff, 0
  %ok_ff4 = icmp eq ptr %p_zff, null
  %ok_ff5 = icmp eq i64 %l_zff, 0
  %ok_ffa = and i1 %ok_ff0, %ok_ff1
  %ok_ffb = and i1 %ok_ff2, %ok_ff3
  %ok_ffc = and i1 %ok_ff4, %ok_ff5
  %ok_ffd = and i1 %ok_ffa, %ok_ffb
  %ok_ff = and i1 %ok_ffd, %ok_ffc

  ; 10. Alias & null output guards
  store i64 999, ptr %out_l, align 8
  %ra_al = call i32 @lml_inflate_raw_alloc(ptr @g_raw_eob_only, i64 14, ptr %out_l, ptr %out_l)
  %ra_v = load i64, ptr %out_l, align 8
  %za_al = call i32 @lml_zlib_decompress_alloc(ptr %z_buf, i64 %zl, ptr %out_l, ptr %out_l)
  %za_v = load i64, ptr %out_l, align 8
  %rb0_before = load i8, ptr %raw_buf, align 1
  %ra_src = call i32 @lml_inflate_raw_alloc(ptr %raw_buf, i64 %cl, ptr %raw_buf, ptr %out_l)
  %rb0_after = load i8, ptr %raw_buf, align 1
  %zb0_before = load i8, ptr %z_buf, align 1
  %za_src = call i32 @lml_zlib_decompress_alloc(ptr %z_buf, i64 %zl, ptr %z_buf, ptr %out_l)
  %zb0_after = load i8, ptr %z_buf, align 1
  store i64 77, ptr %out_l, align 8
  %ra_nob = call i32 @lml_inflate_raw_alloc(ptr @g_raw_eob_only, i64 14, ptr null, ptr %out_l)
  %ra_nol_v = load i64, ptr %out_l, align 8
  store ptr @s_hello, ptr %out_p, align 8
  %za_nol = call i32 @lml_zlib_decompress_alloc(ptr %z_buf, i64 %zl, ptr %out_p, ptr null)
  %za_nop_v = load ptr, ptr %out_p, align 8
  store ptr @s_hello, ptr %out_p, align 8
  store i64 77, ptr %out_l, align 8
  %ra_ns = call i32 @lml_inflate_raw_alloc(ptr null, i64 10, ptr %out_p, ptr %out_l)
  %ra_nsp = load ptr, ptr %out_p, align 8
  %ra_nsl = load i64, ptr %out_l, align 8
  store ptr @s_hello, ptr %out_p, align 8
  store i64 77, ptr %out_l, align 8
  %za_ns = call i32 @lml_zlib_decompress_alloc(ptr null, i64 10, ptr %out_p, ptr %out_l)
  %za_nsp = load ptr, ptr %out_p, align 8
  %za_nsl = load i64, ptr %out_l, align 8

  %g_or0 = or i32 %ra_al, %za_al
  %g_or1 = or i32 %ra_src, %za_src
  %g_or2 = or i32 %ra_nob, %za_nol
  %g_or3 = or i32 %ra_ns, %za_ns
  %g_or01 = or i32 %g_or0, %g_or1
  %g_or23 = or i32 %g_or2, %g_or3
  %g_or = or i32 %g_or01, %g_or23
  %ok_g0 = icmp eq i32 %g_or, 0
  %ok_g1 = icmp eq i64 %ra_v, 999
  %ok_g2 = icmp eq i64 %za_v, 999
  %ok_g3 = icmp eq i8 %rb0_before, %rb0_after
  %ok_g4 = icmp eq i8 %zb0_before, %zb0_after
  %g_l0 = or i64 %ra_nol_v, %ra_nsl
  %g_l1 = or i64 %g_l0, %za_nsl
  %ok_g5 = icmp eq i64 %g_l1, 0
  %ok_g6 = icmp eq ptr %za_nop_v, null
  %ok_g7 = icmp eq ptr %ra_nsp, null
  %ok_g8 = icmp eq ptr %za_nsp, null
  %ga0 = and i1 %ok_g0, %ok_g1
  %ga1 = and i1 %ok_g2, %ok_g3
  %ga2 = and i1 %ok_g4, %ok_g5
  %ga3 = and i1 %ok_g6, %ok_g7
  %gb0 = and i1 %ga0, %ga1
  %gb1 = and i1 %ga2, %ga3
  %gb2 = and i1 %gb0, %gb1
  %ok_guard = and i1 %gb2, %ok_g8

  %t0 = and i1 %ok_remp, %ok_rsm
  %t1 = and i1 %ok_rmul, %ok_rdeep
  %t2 = and i1 %ok_zemp, %ok_zsm
  %t3 = and i1 %ok_win, %ok_gbad
  %t4 = and i1 %ok_ff, %ok_guard
  %u0 = and i1 %t0, %t1
  %u1 = and i1 %t2, %t3
  %u2 = and i1 %u0, %u1
  %all_ok = and i1 %u2, %t4
  %rc = zext i1 %all_ok to i32
  call void @lml_test_record(ptr @t_comp_alloc, i32 %rc)
  ret void
}
