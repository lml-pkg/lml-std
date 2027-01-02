; Core and math contracts shared by all platform test runners.

%Buf = type { ptr, i32, i32 }
%Buf64 = type { ptr, i64, i64 }
%struct.LmlInterval64 = type { double, double }
@knots = private constant [5 x float] [float 0.0, float 0.25, float 0.25, float 0.75, float 1.0]
@knots_d = private constant [5 x double] [double 0.0, double 0.25, double 0.25, double 0.75, double 1.0]
@knots64_d = private constant [64 x double] [
  double 0.0, double 1.0, double 2.0, double 3.0, double 4.0, double 5.0, double 6.0, double 7.0,
  double 8.0, double 9.0, double 10.0, double 11.0, double 12.0, double 13.0, double 14.0, double 15.0,
  double 16.0, double 17.0, double 18.0, double 19.0, double 20.0, double 21.0, double 22.0, double 23.0,
  double 24.0, double 25.0, double 26.0, double 27.0, double 28.0, double 29.0, double 30.0, double 31.0,
  double 32.0, double 33.0, double 34.0, double 35.0, double 36.0, double 37.0, double 38.0, double 39.0,
  double 40.0, double 41.0, double 42.0, double 43.0, double 44.0, double 45.0, double 46.0, double 47.0,
  double 48.0, double 49.0, double 50.0, double 51.0, double 52.0, double 53.0, double 54.0, double 55.0,
  double 56.0, double 57.0, double 58.0, double 59.0, double 60.0, double 61.0, double 62.0, double 63.0
]
@wide = private constant [2 x i16] [i16 65, i16 0]
@blank = private constant [3 x i16] [i16 32, i16 9, i16 0]
@ascii = private constant [2 x i8] c"A\00"
@empty = private constant [1 x i8] zeroinitializer
@json = private constant [4 x i8] c" \09\0A0"
@decimal = private constant [26 x i8] c"18446744073709551615:1.12\00"

@label_pcg = private unnamed_addr constant [53 x i8] c"core/PCG reference seed, jump and double consumption\00"

@label_bytes = private unnamed_addr constant [32 x i8] c"core/hash width and signed zero\00"

@label_format = private unnamed_addr constant [36 x i8] c"core/u64 max and fixed ties to even\00"

@label_text = private unnamed_addr constant [53 x i8] c"core/byte order, bounds, wide trim and owned strings\00"

@label_mem_ops = private constant [38 x i8] c"core/memory return, range and overlap\00"
@label_memory = private unnamed_addr constant [54 x i8] c"core/64-bit append, allocation and zero-length writes\00"

@label_cursor = private unnamed_addr constant [43 x i8] c"json/skip whitespace on unterminated slice\00"

@label_search = private unnamed_addr constant [47 x i8] c"math/rightmost duplicate and clamped intervals\00"

@label_edges = private unnamed_addr constant [42 x i8] c"math/NaN, signed zero and clamped domains\00"

@label_float32 = private unnamed_addr constant [36 x i8] c"math/float32 exact values and signs\00"

@label_float64 = private unnamed_addr constant [36 x i8] c"math/float64 exact values and signs\00"

@label_lanes = private unnamed_addr constant [47 x i8] c"math/frexp reconstruction and mixed SIMD lanes\00"
@label_fp64_ext = private unnamed_addr constant [45 x i8] c"math/fp64 helpers, intervals and compensated\00"

declare double @lml_acos(double)
declare float @lml_acosf(float)
declare void @lml_advise_hugepage(ptr, i64)
declare ptr @lml_alloc(i64)
declare ptr @lml_arch_name()
declare i8 @lml_ascii_lower(i8)
declare i8 @lml_ascii_upper(i8)
declare double @lml_asin(double)
declare float @lml_asinf(float)
declare double @lml_atan(double)
declare float @lml_atan2f(float, float)
declare float @lml_atanf(float)
declare float @lml_expf(float)
declare float @lml_hypotf(float, float)
declare void @lml_buf64_free(ptr)
declare void @lml_buf64_init(ptr)
declare i32 @lml_buf64_push_bytes(ptr, ptr, i64)
declare void @lml_buf_free(ptr)
declare void @lml_buf_init(ptr)
declare i32 @lml_buf_push_u8(ptr, i8)
declare float @lml_cbrtf(float)
declare double @lml_ceil(double)
declare float @lml_ceilf(float)
declare float @lml_coshf(float)
declare double @lml_erf(double)
declare float @lml_erff(float)
declare double @lml_exp2(double)
declare float @lml_exp2f(float)
declare <4 x float> @lml_exp4f(<4 x float>)
declare float @lml_expm1f(float)
declare float @lml_fclamp(float, float, float)
declare i32 @lml_find_interval_f32(i32, ptr, float)
declare double @lml_floor(double)
declare float @lml_floorf(float)
declare float @lml_fmax(float, float)
declare float @lml_fmin(float, float)
declare double @lml_fmod(double, double)
declare float @lml_fmodf(float, float)
declare void @lml_fmt_f32_fixed(ptr, float, i32)
declare void @lml_fmt_u64(ptr, i64)
declare void @lml_free(ptr)
declare float @lml_frexpf(float, ptr)
declare i64 @lml_hash_f32(float, i64)
declare i64 @lml_hash_u64(i64, i64)
declare void @lml_json_init(ptr, ptr, i32)
declare i32 @lml_json_peek_byte(ptr)
declare void @lml_json_skip_ws(ptr)
declare float @lml_ldexpf(float, i32)
declare float @lml_log1pf(float)
declare float @lml_log2f(float)
declare i64 @lml_murmur_hash64a(ptr, i64, i64)
declare float @lml_next_float_down(float)
declare float @lml_next_float_up(float)
declare float @lml_powf(float, float)
declare double @lml_rint(double)
declare void @lml_rng_advance(ptr, i64)
declare void @lml_rng_set_sequence(ptr, i64, i64)
declare double @lml_rng_uniform_f64(ptr)
declare i32 @lml_rng_uniform_u32(ptr)
declare float @lml_safe_acosf(float)
declare float @lml_safe_asinf(float)
declare float @lml_safe_sqrtf(float)
declare void @lml_sincos(double, ptr, ptr)
declare void @lml_sincos4f(<4 x float>, ptr, ptr)
declare void @lml_sincosf(float, ptr, ptr)
declare float @lml_sinhf(float)
declare void @lml_stderr_write(ptr, i32)
declare void @lml_stdout_write(ptr, i32)
declare i32 @lml_str_cmp(ptr, ptr)
declare i32 @lml_str_eq(ptr, ptr)
declare i32 @lml_str_len(ptr)
declare ptr @lml_strdup(ptr)
declare i64 @lml_strnlen(ptr, i64)
declare float @lml_tanhf(float)
declare void @lml_test_print(ptr)
declare void @lml_test_record(ptr, i32)
declare double @lml_trunc(double)
declare double @lml_dmin(double, double)
declare double @lml_dmax(double, double)
declare double @lml_dclamp(double, double, double)
declare i64 @lml_hash_f64(double, i64)
declare <4 x double> @lml_exp4(<4 x double>)
declare <4 x double> @lml_log4(<4 x double>)
declare double @lml_erfinv(double)
declare double @lml_next_double_up(double)
declare double @lml_next_double_down(double)
declare double @lml_lerp_f64(double, double, double)
declare double @lml_safe_sqrt_f64(double)
declare double @lml_safe_asin_f64(double)
declare double @lml_safe_acos_f64(double)
declare double @lml_diff_of_products_f64(double, double, double, double)
declare double @lml_sum_of_products_f64(double, double, double, double)
declare i32 @lml_quadratic_f64(double, double, double, ptr, ptr)
declare i32 @lml_find_interval_f64(i32, ptr, double)
declare double @lml_add_then_next_up_f64(double, double)
declare double @lml_add_then_next_down_f64(double, double)
declare double @lml_sub_then_next_up_f64(double, double)
declare double @lml_sub_then_next_down_f64(double, double)
declare double @lml_mul_then_next_up_f64(double, double)
declare double @lml_mul_then_next_down_f64(double, double)
declare double @lml_div_then_next_up_f64(double, double)
declare double @lml_div_then_next_down_f64(double, double)
declare %struct.LmlInterval64 @lml_interval_from_error_f64(double, double)
declare %struct.LmlInterval64 @lml_interval_add_f64(%struct.LmlInterval64, %struct.LmlInterval64)
declare %struct.LmlInterval64 @lml_interval_sub_f64(%struct.LmlInterval64, %struct.LmlInterval64)
declare %struct.LmlInterval64 @lml_interval_mul_f64(%struct.LmlInterval64, %struct.LmlInterval64)
declare double @llvm.fabs.f64(double)
declare ptr @lml_utf16_to_utf8_alloc(ptr, ptr)
declare i16 @lml_wch_upper_ascii(i16)
declare i32 @lml_wstr_cmp(ptr, ptr)
declare i32 @lml_wstr_eq(ptr, ptr)
declare i32 @lml_wstr_is_blank(ptr)
declare i32 @lml_wstr_len(ptr)
declare void @lml_wstr_trim_inplace(ptr)

define dso_local void @test_core_math() nounwind {
entry:
  call void @test_compiler_math()
  %pcg = call i1 @check_pcg()
  %rc_pcg = zext i1 %pcg to i32
  call void @lml_test_record(ptr @label_pcg, i32 %rc_pcg)
  %bytes = call i1 @check_bytes()
  %rc_bytes = zext i1 %bytes to i32
  call void @lml_test_record(ptr @label_bytes, i32 %rc_bytes)
  %format = call i1 @check_format()
  %rc_format = zext i1 %format to i32
  call void @lml_test_record(ptr @label_format, i32 %rc_format)
  %text = call i1 @check_text()
  %rc_text = zext i1 %text to i32
  call void @lml_test_record(ptr @label_text, i32 %rc_text)
  %ops = call i1 @check_mem_primitives()
  %rc_ops = zext i1 %ops to i32
  call void @lml_test_record(ptr @label_mem_ops, i32 %rc_ops)
  %memory = call i1 @check_memory()
  %rc_memory = zext i1 %memory to i32
  call void @lml_test_record(ptr @label_memory, i32 %rc_memory)
  %cursor = call i1 @check_cursor()
  %rc_cursor = zext i1 %cursor to i32
  call void @lml_test_record(ptr @label_cursor, i32 %rc_cursor)
  %search = call i1 @check_search()
  %rc_search = zext i1 %search to i32
  call void @lml_test_record(ptr @label_search, i32 %rc_search)
  %edges = call i1 @check_edges()
  %rc_edges = zext i1 %edges to i32
  call void @lml_test_record(ptr @label_edges, i32 %rc_edges)
  %float32 = call i1 @check_float32()
  %rc_float32 = zext i1 %float32 to i32
  call void @lml_test_record(ptr @label_float32, i32 %rc_float32)
  %float64 = call i1 @check_float64()
  %rc_float64 = zext i1 %float64 to i32
  call void @lml_test_record(ptr @label_float64, i32 %rc_float64)
  %lanes = call i1 @check_lanes()
  %rc_lanes = zext i1 %lanes to i32
  call void @lml_test_record(ptr @label_lanes, i32 %rc_lanes)
  %fp64_ext = call i1 @check_fp64_ext()
  %rc_fp64_ext = zext i1 %fp64_ext to i32
  call void @lml_test_record(ptr @label_fp64_ext, i32 %rc_fp64_ext)
  ret void
}

define internal i1 @check_pcg() nounwind {
entry:
  %a = alloca [2 x i64], align 8
  %b = alloca [2 x i64], align 8
  ; PCG32 reference vector: initstate 42, initseq 54.
  call void @lml_rng_set_sequence(ptr %a, i64 54, i64 42)
  call void @lml_rng_set_sequence(ptr %b, i64 54, i64 42)
  %first = call i32 @lml_rng_uniform_u32(ptr %a)
  %reference = icmp eq i32 %first, 2707161783
  br label %walk
walk:
  %n = phi i32 [ 1, %entry ], [ %next, %walk ]
  %draw = call i32 @lml_rng_uniform_u32(ptr %a)
  %next = add i32 %n, 1
  %more = icmp ult i32 %next, 257
  br i1 %more, label %walk, label %compare
compare:
  call void @lml_rng_advance(ptr %b, i64 257)
  %lo = call i32 @lml_rng_uniform_u32(ptr %a)
  %hi = call i32 @lml_rng_uniform_u32(ptr %a)
  %l = zext i32 %lo to i64
  %h = zext i32 %hi to i64
  %low = lshr i64 %l, 11
  %high = shl i64 %h, 21
  %bits = add i64 %low, %high
  %f = uitofp i64 %bits to double
  %expected = fdiv double %f, 9007199254740992.0
  %actual = call double @lml_rng_uniform_f64(ptr %b)
  %same = fcmp oeq double %actual, %expected
  %d1 = call i32 @lml_rng_uniform_u32(ptr %a)
  %d2 = call i32 @lml_rng_uniform_u32(ptr %b)
  %aligned = icmp eq i32 %d1, %d2
  %pass1 = and i1 %aligned, %same
  %pass2 = and i1 %pass1, %reference
  ret i1 %pass2
}

define internal i1 @check_bytes() nounwind {
entry:
  %slot = alloca i64, align 8
  store i64 4294967297, ptr %slot, align 8
  %raw = call i64 @lml_murmur_hash64a(ptr %slot, i64 8, i64 19)
  %hash = call i64 @lml_hash_u64(i64 4294967297, i64 19)
  %width = icmp eq i64 %raw, %hash
  %lhs = call i64 @lml_hash_f32(float -0.0, i64 7)
  %rhs = call i64 @lml_hash_f32(float 0.0, i64 7)
  %zero = icmp eq i64 %lhs, %rhs
  %both = and i1 %width, %zero
  ret i1 %both
}

define internal i1 @check_format() nounwind {
entry:
  %b = alloca %Buf, align 8
  call void @lml_buf_init(ptr %b)
  call void @lml_fmt_u64(ptr %b, i64 -1)
  %ok = call i32 @lml_buf_push_u8(ptr %b, i8 58)
  call void @lml_fmt_f32_fixed(ptr %b, float 1.125, i32 2)
  %data = load ptr, ptr %b, align 8
  %same = call i32 @lml_str_eq(ptr %data, ptr @decimal)
  call void @lml_buf_free(ptr %b)
  %success = and i32 %ok, %same
  %pass = icmp eq i32 %success, 1
  ret i1 %pass
}

define internal i1 @check_text() nounwind {
entry:
  %w = alloca [4 x i16], align 2
  %len = alloca i32, align 4
  store [4 x i16] [i16 32, i16 65, i16 9, i16 0], ptr %w, align 2
  call void @lml_wstr_trim_inplace(ptr %w)
  %n = call i32 @lml_wstr_len(ptr %w)
  %size = icmp eq i32 %n, 1
  %we = call i32 @lml_wstr_eq(ptr %w, ptr @wide)
  %equal = icmp eq i32 %we, 1
  %cmp = call i32 @lml_wstr_cmp(ptr @wide, ptr @blank)
  %order = icmp sgt i32 %cmp, 0
  %blank = call i32 @lml_wstr_is_blank(ptr @blank)
  %ws = icmp eq i32 %blank, 1
  %wc = call i16 @lml_wch_upper_ascii(i16 97)
  %upper = icmp eq i16 %wc, 65
  %lc = call i8 @lml_ascii_lower(i8 65)
  %uc = call i8 @lml_ascii_upper(i8 %lc)
  %case = icmp eq i8 %uc, 65
  %short = call i64 @lml_strnlen(ptr @decimal, i64 2)
  %limit = icmp eq i64 %short, 2
  %lt = call i32 @lml_str_cmp(ptr @empty, ptr @ascii)
  %before = icmp slt i32 %lt, 0
  %dup = call ptr @lml_strdup(ptr @ascii)
  %str = call ptr @lml_utf16_to_utf8_alloc(ptr %w, ptr %len)
  %distinct = icmp ne ptr %dup, @ascii
  %ascii = call i32 @lml_str_eq(ptr %str, ptr @ascii)
  %check = call i32 @lml_str_eq(ptr %dup, ptr @ascii)
  %matches = and i32 %check, %ascii
  %utf = icmp eq i32 %matches, 1
  call void @lml_free(ptr %dup)
  call void @lml_free(ptr %str)
  %pass1 = and i1 %size, %equal
  %pass2 = and i1 %pass1, %order
  %pass3 = and i1 %pass2, %ws
  %pass4 = and i1 %pass3, %upper
  %pass5 = and i1 %pass4, %case
  %pass6 = and i1 %pass5, %limit
  %pass7 = and i1 %pass6, %before
  %pass8 = and i1 %pass7, %distinct
  %pass9 = and i1 %pass8, %utf
  ret i1 %pass9
}

define internal i1 @check_memory() nounwind {
entry:
  %b = alloca %Buf64, align 8
  call void @lml_buf64_init(ptr %b)
  %ok = call i32 @lml_buf64_push_bytes(ptr %b, ptr @ascii, i64 1)
  %data = load ptr, ptr %b, align 8
  %same = call i32 @lml_str_eq(ptr %data, ptr @ascii)
  call void @lml_buf64_free(ptr %b)
  %buf = and i32 %ok, %same
  %bytes = icmp eq i32 %buf, 1
  %mem = call ptr @lml_alloc(i64 32)
  %allocated = icmp ne ptr %mem, null
  call void @lml_advise_hugepage(ptr %mem, i64 32)
  call void @lml_free(ptr %mem)
  %arch = call ptr @lml_arch_name()
  %n = call i32 @lml_str_len(ptr %arch)
  %named = icmp sgt i32 %n, 0
  call void @lml_stdout_write(ptr @ascii, i32 0)
  call void @lml_stderr_write(ptr @ascii, i32 0)
  call void @lml_test_print(ptr @empty)
  %pass1 = and i1 %bytes, %allocated
  %pass2 = and i1 %pass1, %named
  ret i1 %pass2
}

define internal i1 @check_cursor() nounwind {
entry:
  %j = alloca {ptr, i32, i32}, align 8
  call void @lml_json_init(ptr %j, ptr @json, i32 4)
  call void @lml_json_skip_ws(ptr %j)
  %v = call i32 @lml_json_peek_byte(ptr %j)
  %ok = icmp eq i32 %v, 48
  ret i1 %ok
}

define internal i1 @check_search() nounwind {
entry:
  %a = call i32 @lml_find_interval_f32(i32 5, ptr @knots, float 0.25)
  %b = call i32 @lml_find_interval_f32(i32 5, ptr @knots, float -1.0)
  %c = call i32 @lml_find_interval_f32(i32 5, ptr @knots, float 1.0)
  %d = call i32 @lml_find_interval_f32(i32 1, ptr null, float 0.0)
  %dup = icmp eq i32 %a, 2
  %low = icmp eq i32 %b, 0
  %high = icmp eq i32 %c, 3
  %bad = icmp eq i32 %d, 0
  %pass1 = and i1 %dup, %low
  %pass2 = and i1 %pass1, %high
  %pass3 = and i1 %pass2, %bad
  ret i1 %pass3
}

define internal i1 @check_edges() nounwind {
entry:
  %min = call float @lml_fmin(float 0.0, float -0.0)
  %max = call float @lml_fmax(float +qnan, float 3.0)
  %v = call float @lml_fclamp(float 10.0, float 0.0, float 2.0)
  %bits = bitcast float %min to i32
  %negative = icmp eq i32 %bits, -2147483648
  %number = fcmp oeq float %max, 3.0
  %sat = fcmp oeq float %v, 2.0
  %sqrt = call float @lml_safe_sqrtf(float -1.0)
  %nan = call float @lml_safe_sqrtf(float +qnan)
  %domain = fcmp oeq float %sqrt, 0.0
  %propagate = fcmp uno float %nan, %nan
  %cos = call float @lml_safe_acosf(float 2.0)
  %sin = call float @lml_safe_asinf(float -2.0)
  %hi = fcmp oeq float %cos, 0.0
  %lo = fcmp oeq float %sin, f0xBFC90FDB
  %up = call float @lml_next_float_up(float -0.0)
  %down = call float @lml_next_float_down(float 0.0)
  %u = bitcast float %up to i32
  %d = bitcast float %down to i32
  %positive = icmp eq i32 %u, 1
  %tiny = icmp eq i32 %d, -2147483647
  ; Both encodings are one ULP above 1 at their respective precision.
  %prev32 = call float @lml_next_float_down(float f0x3F800001)
  %prev64 = call double @lml_next_double_down(double f0x3FF0000000000001)
  %one32 = fcmp oeq float %prev32, 1.0
  %one64 = fcmp oeq double %prev64, 1.0
  %width = and i1 %one32, %one64
  %minmax = and i1 %negative, %number
  %pass1 = and i1 %minmax, %width
  %pass2 = and i1 %pass1, %sat
  %pass3 = and i1 %pass2, %domain
  %pass4 = and i1 %pass3, %propagate
  %pass5 = and i1 %pass4, %hi
  %pass6 = and i1 %pass5, %lo
  %pass7 = and i1 %pass6, %positive
  %pass8 = and i1 %pass7, %tiny
  ret i1 %pass8
}

define internal i1 @check_float32() nounwind {
entry:
  %sn = alloca float, align 8
  %cs = alloca float, align 8
  call void @lml_sincosf(float 0.0, ptr %sn, ptr %cs)
  %sin = load float, ptr %sn, align 8
  %cos = load float, ptr %cs, align 8
  %s0 = fcmp oeq float %sin, 0.0
  %c1 = fcmp oeq float %cos, 1.0
  %floorf = call float @lml_floorf(float -1.25)
  %floorf_ok = fcmp oeq float %floorf, -2.0
  %ceilf = call float @lml_ceilf(float -1.25)
  %ceilf_ok = fcmp oeq float %ceilf, -1.0
  %acosf = call float @lml_acosf(float 1.0)
  %acosf_ok = fcmp oeq float %acosf, 0.0
  %asinf = call float @lml_asinf(float 0.0)
  %asinf_ok = fcmp oeq float %asinf, 0.0
  %atanf = call float @lml_atanf(float 0.0)
  %atanf_ok = fcmp oeq float %atanf, 0.0
  %coshf = call float @lml_coshf(float 0.0)
  %coshf_ok = fcmp oeq float %coshf, 1.0
  %sinhf = call float @lml_sinhf(float 0.0)
  %sinhf_ok = fcmp oeq float %sinhf, 0.0
  %tanhf = call float @lml_tanhf(float 0.0)
  %tanhf_ok = fcmp oeq float %tanhf, 0.0
  %erff = call float @lml_erff(float +inf)
  %erff_ok = fcmp oeq float %erff, 1.0
  %exp2f = call float @lml_exp2f(float 3.0)
  %exp2f_ok = fcmp oeq float %exp2f, 8.0
  %expm1f = call float @lml_expm1f(float 0.0)
  %expm1f_ok = fcmp oeq float %expm1f, 0.0
  %log2f = call float @lml_log2f(float 8.0)
  %log2f_ok = fcmp oeq float %log2f, 3.0
  %log1pf = call float @lml_log1pf(float 0.0)
  %log1pf_ok = fcmp oeq float %log1pf, 0.0
  %powf = call float @lml_powf(float -2.0, float 3.0)
  %powf_ok = fcmp oeq float %powf, -8.0
  %cbrtf = call float @lml_cbrtf(float -8.0)
  %cbrtf_ok = fcmp oeq float %cbrtf, -2.0
  %fmodf = call float @lml_fmodf(float -5.5, float 2.0)
  %fmodf_ok = fcmp oeq float %fmodf, -1.5
  %ldexpf = call float @lml_ldexpf(float 0.75, i32 3)
  %ldexpf_ok = fcmp oeq float %ldexpf, 6.0
  %ld_ovf = call float @lml_ldexpf(float 1.0, i32 1000)
  %ld_ovf_ok = fcmp oeq float %ld_ovf, f0x7F800000
  %ld_udf = call float @lml_ldexpf(float 1.0, i32 -1000)
  %ld_udf_ok = fcmp oeq float %ld_udf, 0.0
  %at_pz = call float @lml_atan2f(float -0.0, float -1.0)
  %at_pz_ok = fcmp oeq float %at_pz, f0xC0490FDB
  %at_ii = call float @lml_atan2f(float f0x7F800000, float f0xFF800000)
  %at_ii_ok = fcmp oeq float %at_ii, f0x4016CBE4
  %at_n = call float @lml_atan2f(float f0x7FC00000, float 1.0)
  %at_n_ok = fcmp uno float %at_n, %at_n
  %ex_ovf = call float @lml_expf(float f0x42B17218)
  %ex_ovf_ok = fcmp oeq float %ex_ovf, f0x7F800000
  %ex_udf = call float @lml_expf(float f0xC2CFF1B5)
  %ex_udf_ok = fcmp oeq float %ex_udf, 0.0
  %l2_z = call float @lml_log2f(float 0.0)
  %l2_z_ok = fcmp oeq float %l2_z, f0xFF800000
  %l2_neg = call float @lml_log2f(float -1.0)
  %l2_neg_ok = fcmp uno float %l2_neg, %l2_neg
  %lp_m1 = call float @lml_log1pf(float -1.0)
  %lp_m1_ok = fcmp oeq float %lp_m1, f0xFF800000
  %lp_nz = call float @lml_log1pf(float -0.0)
  %lp_nz_b = bitcast float %lp_nz to i32
  %lp_nz_ok = icmp eq i32 %lp_nz_b, -2147483648
  %em_sat = call float @lml_expm1f(float -20.0)
  %em_sat_ok = fcmp oeq float %em_sat, -1.0
  %em_nz = call float @lml_expm1f(float -0.0)
  %em_nz_b = bitcast float %em_nz to i32
  %em_nz_ok = icmp eq i32 %em_nz_b, -2147483648
  %hy_in = call float @lml_hypotf(float f0x7F800000, float f0x7FC00000)
  %hy_in_ok = fcmp oeq float %hy_in, f0x7F800000
  %hy_34 = call float @lml_hypotf(float 3.0, float 4.0)
  %hy_34_ok = fcmp oeq float %hy_34, 5.0
  %th_p = call float @lml_tanhf(float 10.0)
  %th_p_ok = fcmp oeq float %th_p, 1.0
  %th_n = call float @lml_tanhf(float -10.0)
  %th_n_ok = fcmp oeq float %th_n, -1.0
  %sh_ovf = call float @lml_sinhf(float 90.0)
  %sh_ovf_ok = fcmp oeq float %sh_ovf, f0x7F800000
  %ch_ovf = call float @lml_coshf(float -90.0)
  %ch_ovf_ok = fcmp oeq float %ch_ovf, f0x7F800000
  %pass1 = and i1 %s0, %c1
  %pass2 = and i1 %pass1, %floorf_ok
  %pass3 = and i1 %pass2, %ceilf_ok
  %pass4 = and i1 %pass3, %acosf_ok
  %pass5 = and i1 %pass4, %asinf_ok
  %pass6 = and i1 %pass5, %atanf_ok
  %pass7 = and i1 %pass6, %coshf_ok
  %pass8 = and i1 %pass7, %sinhf_ok
  %pass9 = and i1 %pass8, %tanhf_ok
  %pass10 = and i1 %pass9, %erff_ok
  %pass11 = and i1 %pass10, %exp2f_ok
  %pass12 = and i1 %pass11, %expm1f_ok
  %pass13 = and i1 %pass12, %log2f_ok
  %pass14 = and i1 %pass13, %log1pf_ok
  %pass15 = and i1 %pass14, %powf_ok
  %pass16 = and i1 %pass15, %cbrtf_ok
  %pass17 = and i1 %pass16, %fmodf_ok
  %pass18 = and i1 %pass17, %ldexpf_ok
  %ea0 = and i1 %ld_ovf_ok, %ld_udf_ok
  %ea1 = and i1 %at_pz_ok, %at_ii_ok
  %ea2 = and i1 %at_n_ok, %ex_ovf_ok
  %ea3 = and i1 %ex_udf_ok, %l2_z_ok
  %ea4 = and i1 %l2_neg_ok, %lp_m1_ok
  %ea5 = and i1 %lp_nz_ok, %em_sat_ok
  %ea6 = and i1 %em_nz_ok, %hy_in_ok
  %ea7 = and i1 %hy_34_ok, %th_p_ok
  %ea8 = and i1 %th_n_ok, %sh_ovf_ok
  %ea9 = and i1 %ch_ovf_ok, %pass18
  %eb0 = and i1 %ea0, %ea1
  %eb1 = and i1 %ea2, %ea3
  %eb2 = and i1 %ea4, %ea5
  %eb3 = and i1 %ea6, %ea7
  %eb4 = and i1 %ea8, %ea9
  %ec0 = and i1 %eb0, %eb1
  %ec1 = and i1 %eb2, %eb3
  %ec2 = and i1 %ec0, %ec1
  %all_f32 = and i1 %ec2, %eb4
  ret i1 %all_f32
}

define internal i1 @check_float64() nounwind {
entry:
  %sn = alloca double, align 8
  %cs = alloca double, align 8
  call void @lml_sincos(double 0.0, ptr %sn, ptr %cs)
  %sin = load double, ptr %sn, align 8
  %cos = load double, ptr %cs, align 8
  %s0 = fcmp oeq double %sin, 0.0
  %c1 = fcmp oeq double %cos, 1.0
  %floor = call double @lml_floor(double -1.25)
  %floor_ok = fcmp oeq double %floor, -2.0
  %ceil = call double @lml_ceil(double -1.25)
  %ceil_ok = fcmp oeq double %ceil, -1.0
  %trunc = call double @lml_trunc(double -1.75)
  %trunc_ok = fcmp oeq double %trunc, -1.0
  %rint = call double @lml_rint(double 2.5)
  %rint_ok = fcmp oeq double %rint, 2.0
  %exp2 = call double @lml_exp2(double 4.0)
  %exp2_ok = fcmp oeq double %exp2, 16.0
  %asin = call double @lml_asin(double 0.0)
  %asin_ok = fcmp oeq double %asin, 0.0
  %acos = call double @lml_acos(double 1.0)
  %acos_ok = fcmp oeq double %acos, 0.0
  %atan = call double @lml_atan(double 0.0)
  %atan_ok = fcmp oeq double %atan, 0.0
  %erf = call double @lml_erf(double +inf)
  %erf_ok = fcmp oeq double %erf, 1.0
  %fmod = call double @lml_fmod(double -5.5, double 2.0)
  %fmod_ok = fcmp oeq double %fmod, -1.5
  %pass1 = and i1 %s0, %c1
  %pass2 = and i1 %pass1, %floor_ok
  %pass3 = and i1 %pass2, %ceil_ok
  %pass4 = and i1 %pass3, %trunc_ok
  %pass5 = and i1 %pass4, %rint_ok
  %pass6 = and i1 %pass5, %exp2_ok
  %pass7 = and i1 %pass6, %asin_ok
  %pass8 = and i1 %pass7, %acos_ok
  %pass9 = and i1 %pass8, %atan_ok
  %pass10 = and i1 %pass9, %erf_ok
  %pass11 = and i1 %pass10, %fmod_ok
  ret i1 %pass11
}

define internal i1 @check_lanes() nounwind {
entry:
  %s = alloca <4 x float>, align 16
  %c = alloca <4 x float>, align 16
  %e = alloca i32, align 4
  %m = call float @lml_frexpf(float -6.0, ptr %e)
  %exponent = load i32, ptr %e, align 4
  %exp_ok = icmp eq i32 %exponent, 3
  %mantissa = fcmp oeq float %m, -0.75
  %a = call <4 x float> @lml_exp4f(<4 x float> <float 0.0, float 1.0, float -inf, float +inf>)
  %correct = fcmp oeq <4 x float> %a, <float 1.0, float f0x402DF854, float 0.0, float +inf>
  %mask = bitcast <4 x i1> %correct to i4
  %all = icmp eq i4 %mask, -1
  call void @lml_sincos4f(<4 x float> <float 0.0, float 0.5, float -0.5, float 0.0>, ptr %s, ptr %c)
  %sv = load <4 x float>, ptr %s, align 16
  %cv = load <4 x float>, ptr %c, align 16
  %s1 = extractelement <4 x float> %sv, i32 1
  %s2 = extractelement <4 x float> %sv, i32 2
  %c0 = extractelement <4 x float> %cv, i32 0
  %sum = fadd float %s1, %s2
  %odd = fcmp oeq float %sum, 0.0
  %nonzero = fcmp ogt float %s1, 0.375
  %one = fcmp oeq float %c0, 1.0
  %pass1 = and i1 %exp_ok, %mantissa
  %pass2 = and i1 %pass1, %all
  %pass3 = and i1 %pass2, %odd
  %pass4 = and i1 %pass3, %nonzero
  %pass5 = and i1 %pass4, %one
  ret i1 %pass5
}

define internal i1 @check_fp64_ext() nounwind {
entry:
  %t0 = alloca double, align 8
  %t1 = alloca double, align 8
  %slot = alloca double, align 8
  store double 3.5, ptr %slot, align 8
  %h_raw = call i64 @lml_murmur_hash64a(ptr %slot, i64 8, i64 13)
  %h_val = call i64 @lml_hash_f64(double 3.5, i64 13)
  %h_m0 = call i64 @lml_hash_f64(double -0.0, i64 7)
  %h_p0 = call i64 @lml_hash_f64(double 0.0, i64 7)
  %ok_hash = icmp eq i64 %h_raw, %h_val
  %ok_h0 = icmp eq i64 %h_m0, %h_p0

  %dmin = call double @lml_dmin(double 0.0, double -0.0)
  %dmin_b = bitcast double %dmin to i64
  %ok_dmin = icmp eq i64 %dmin_b, -9223372036854775808
  %dmax = call double @lml_dmax(double +qnan, double 3.0)
  %ok_dmax = fcmp oeq double %dmax, 3.0
  %dcl = call double @lml_dclamp(double 10.0, double 0.0, double 2.0)
  %ok_dcl = fcmp oeq double %dcl, 2.0

  %up = call double @lml_next_double_up(double -0.0)
  %dn = call double @lml_next_double_down(double 0.0)
  %up_b = bitcast double %up to i64
  %dn_b = bitcast double %dn to i64
  %ok_up = icmp eq i64 %up_b, 1
  %ok_dn = icmp eq i64 %dn_b, -9223372036854775807

  %lr0 = call double @lml_lerp_f64(double 0.0, double 2.0, double 6.0)
  %lr1 = call double @lml_lerp_f64(double 1.0, double 2.0, double 6.0)
  %lrm = call double @lml_lerp_f64(double 0.5, double -2.0, double 6.0)
  %ok_lr0 = fcmp oeq double %lr0, 2.0
  %ok_lr1 = fcmp oeq double %lr1, 6.0
  %ok_lrm = fcmp oeq double %lrm, 2.0
  call void @test_fp64_range()
  call void @test_lerp_rounding()
  call void @test_product_midpoints()
  %ssq = call double @lml_safe_sqrt_f64(double -1.0)
  %sas = call double @lml_safe_asin_f64(double -2.0)
  %sac = call double @lml_safe_acos_f64(double 2.0)
  %ok_ssq = fcmp oeq double %ssq, 0.0
  %ok_sas = fcmp oeq double %sas, f0xBFF921FB54442D18
  %ok_sac = fcmp oeq double %sac, 0.0

  ; Compensated exact product tests: (1 + 2^-30)*(1 + 2^-30) - 1*1 == 2^-29 + 2^-60
  ; Actually test 100000001*100000001 - 100000000*100000002 == 1 (exact in 53-bit via FMA)
  %dop = call double @lml_diff_of_products_f64(double 100000001.0, double 100000001.0, double 100000000.0, double 100000002.0)
  %sop = call double @lml_sum_of_products_f64(double 100000001.0, double 100000001.0, double -100000000.0, double 100000002.0)
  %dop_big1 = call double @lml_diff_of_products_f64(double f0x7E70000002000000, double f0x3FF0000002000000, double f0x7E70000000000000, double f0x3FF0000004000000)
  %dop_big2 = call double @lml_diff_of_products_f64(double f0x5FE0000002000000, double f0x5FE0000002000000, double f0x5FE0000000000000, double f0x5FE0000004000000)
  %ok_dop0 = fcmp oeq double %dop, 1.0
  %ok_dop1 = fcmp oeq double %dop_big1, f0x7B10000000000000
  %ok_dop2 = fcmp oeq double %dop_big2, f0x7C70000000000000
  %ok_dop01 = and i1 %ok_dop0, %ok_dop1
  %ok_dop = and i1 %ok_dop01, %ok_dop2
  %ok_sop = fcmp oeq double %sop, 1.0

  %qok = call i32 @lml_quadratic_f64(double 1.0, double -3.0, double 2.0, ptr %t0, ptr %t1)
  %r0 = load double, ptr %t0, align 8
  %r1 = load double, ptr %t1, align 8
  call void @test_quad_exponents(ptr %t0, ptr %t1)
  %qbad = call i32 @lml_quadratic_f64(double 1.0, double 0.0, double 1.0, ptr %t0, ptr %t1)
  %ok_q1 = icmp eq i32 %qok, 1
  %ok_q2 = fcmp oeq double %r0, 1.0
  %ok_q3 = fcmp oeq double %r1, 2.0
  %ok_q4 = icmp eq i32 %qbad, 0

  %fi0 = call i32 @lml_find_interval_f64(i32 5, ptr @knots_d, double 0.25)
  %fi1 = call i32 @lml_find_interval_f64(i32 64, ptr @knots64_d, double 37.5)
  %fi2 = call i32 @lml_find_interval_f64(i32 64, ptr @knots64_d, double 99.0)
  %ok_fi = icmp eq i32 %fi0, 2
  %ok_fi1 = icmp eq i32 %fi1, 37
  %ok_fi2 = icmp eq i32 %fi2, 62

  %e4 = call <4 x double> @lml_exp4(<4 x double> <double 0.0, double 1.0, double -inf, double +inf>)
  %e4_0 = extractelement <4 x double> %e4, i64 0
  %e4_2 = extractelement <4 x double> %e4, i64 2
  %e4_3 = extractelement <4 x double> %e4, i64 3
  %ok_e4 = fcmp oeq double %e4_0, 1.0
  %ok_e4b = fcmp oeq double %e4_2, 0.0
  %ok_e4c = fcmp oeq double %e4_3, +inf
  %l4 = call <4 x double> @lml_log4(<4 x double> <double 1.0, double f0x4005BF0A8B145769, double 0.0, double +inf>)
  %l4_0 = extractelement <4 x double> %l4, i64 0
  %l4_2 = extractelement <4 x double> %l4, i64 2
  %ok_l4 = fcmp oeq double %l4_0, 0.0
  %ok_l4b = fcmp oeq double %l4_2, -inf

  %ei = call double @lml_erfinv(double 0.9)
  %ef = call double @lml_erf(double %ei)
  %ei_err = fsub double %ef, 0.9
  %ei_abs = call double @llvm.fabs.f64(double %ei_err)
  %ok_ei0 = fcmp olt double %ei_abs, 1.0e-14
  ; Full-range tail, clamping, NaN, and signed-zero regression tests
  %ei_99999 = call double @lml_erfinv(double f0x3FEFFFEB074A771D)
  %ei_99999_d = fsub double %ei_99999, f0x4008FCC0194983BC
  %ei_99999_a = call double @llvm.fabs.f64(double %ei_99999_d)
  %ok_ei_99999 = fcmp olt double %ei_99999_a, 1.0e-13
  %ei_1e12 = call double @lml_erfinv(double f0x3FEFFFFFFFFFDCD1)
  %ei_1e12_d = fsub double %ei_1e12, f0x40142B0A68F708BA
  %ei_1e12_a = call double @llvm.fabs.f64(double %ei_1e12_d)
  %ok_ei_1e12 = fcmp olt double %ei_1e12_a, 1.0e-13
  %ei_max = call double @lml_erfinv(double f0x3FEFFFFFFFFFFFFF)
  %ei_max_d = fsub double %ei_max, f0x4017744F8F74E94A
  %ei_max_a = call double @llvm.fabs.f64(double %ei_max_d)
  %ok_ei_max = fcmp olt double %ei_max_a, 1.0e-13
  %ei_p1 = call double @lml_erfinv(double 1.0)
  %ei_m1 = call double @lml_erfinv(double -1.0)
  %ei_nan = call double @lml_erfinv(double f0x7FF8000000000000)
  %ei_mz = call double @lml_erfinv(double -0.0)
  %ei_mz_bits = bitcast double %ei_mz to i64
  %ok_ei_p1 = fcmp oeq double %ei_p1, %ei_max
  %ei_m1_neg = fneg double %ei_p1
  %ok_ei_m1_eq = fcmp oeq double %ei_m1, %ei_m1_neg
  %ok_ei_nan = fcmp uno double %ei_nan, %ei_nan
  %ok_ei_mz = icmp eq i64 %ei_mz_bits, -9223372036854775808
  %ok_ei_a = and i1 %ok_ei0, %ok_ei_99999
  %ok_ei_b = and i1 %ok_ei_1e12, %ok_ei_max
  %ok_ei_c = and i1 %ok_ei_p1, %ok_ei_m1_eq
  %ok_ei_d = and i1 %ok_ei_nan, %ok_ei_mz
  %ok_ei_ab = and i1 %ok_ei_a, %ok_ei_b
  %ok_ei_cd = and i1 %ok_ei_c, %ok_ei_d
  %ok_ei = and i1 %ok_ei_ab, %ok_ei_cd

  %au = call double @lml_add_then_next_up_f64(double 1.0, double 2.0)
  %ad = call double @lml_add_then_next_down_f64(double 1.0, double 2.0)
  %su = call double @lml_sub_then_next_up_f64(double 3.0, double 1.0)
  %sd = call double @lml_sub_then_next_down_f64(double 3.0, double 1.0)
  %mu = call double @lml_mul_then_next_up_f64(double 2.0, double 3.0)
  %md = call double @lml_mul_then_next_down_f64(double 2.0, double 3.0)
  %du = call double @lml_div_then_next_up_f64(double 6.0, double 2.0)
  %dd = call double @lml_div_then_next_down_f64(double 6.0, double 2.0)
  %ok_au = fcmp ogt double %au, 3.0
  %ok_ad = fcmp olt double %ad, 3.0
  %ok_su = fcmp ogt double %su, 2.0
  %ok_sd = fcmp olt double %sd, 2.0
  %ok_mu = fcmp ogt double %mu, 6.0
  %ok_md = fcmp olt double %md, 6.0
  %ok_du = fcmp ogt double %du, 3.0
  %ok_dd = fcmp olt double %dd, 3.0

  %ia = call %struct.LmlInterval64 @lml_interval_from_error_f64(double 2.0, double 0.5)
  %ib = call %struct.LmlInterval64 @lml_interval_from_error_f64(double 3.0, double 0.0)
  %isum = call %struct.LmlInterval64 @lml_interval_add_f64(%struct.LmlInterval64 %ia, %struct.LmlInterval64 %ib)
  %idiff = call %struct.LmlInterval64 @lml_interval_sub_f64(%struct.LmlInterval64 %ib, %struct.LmlInterval64 %ia)
  %iprod = call %struct.LmlInterval64 @lml_interval_mul_f64(%struct.LmlInterval64 %ia, %struct.LmlInterval64 %ib)
  %sum_l = extractvalue %struct.LmlInterval64 %isum, 0
  %sum_h = extractvalue %struct.LmlInterval64 %isum, 1
  %dif_l = extractvalue %struct.LmlInterval64 %idiff, 0
  %dif_h = extractvalue %struct.LmlInterval64 %idiff, 1
  %prd_l = extractvalue %struct.LmlInterval64 %iprod, 0
  %prd_h = extractvalue %struct.LmlInterval64 %iprod, 1
  %ok_is = fcmp olt double %sum_l, 4.5
  %ok_ish = fcmp ogt double %sum_h, 5.5
  %ok_id = fcmp olt double %dif_l, 0.5
  %ok_idh = fcmp ogt double %dif_h, 1.5
  %ok_ip = fcmp olt double %prd_l, 4.5
  %ok_iph = fcmp ogt double %prd_h, 7.5

  %p0 = and i1 %ok_hash, %ok_h0
  %p1 = and i1 %p0, %ok_dmin
  %p2 = and i1 %p1, %ok_dmax
  %p3 = and i1 %p2, %ok_dcl
  %p4 = and i1 %p3, %ok_up
  %p5 = and i1 %p4, %ok_dn
  %p6 = and i1 %p5, %ok_lr0
  %p7 = and i1 %p6, %ok_lr1
  %p8 = and i1 %p7, %ok_lrm
  %p9 = and i1 %p8, %ok_ssq
  %p10 = and i1 %p9, %ok_sas
  %p11 = and i1 %p10, %ok_sac
  %p12 = and i1 %p11, %ok_dop
  %p13 = and i1 %p12, %ok_sop
  %p14 = and i1 %p13, %ok_q1
  %p15 = and i1 %p14, %ok_q2
  %p16 = and i1 %p15, %ok_q3
  %p17 = and i1 %p16, %ok_q4
  %p18 = and i1 %p17, %ok_fi
  %p19 = and i1 %p18, %ok_fi1
  %p20 = and i1 %p19, %ok_fi2
  %p21 = and i1 %p20, %ok_e4
  %p22 = and i1 %p21, %ok_e4b
  %p23 = and i1 %p22, %ok_e4c
  %p24 = and i1 %p23, %ok_l4
  %p25 = and i1 %p24, %ok_l4b
  %p26 = and i1 %p25, %ok_ei
  %p27 = and i1 %p26, %ok_au
  %p28 = and i1 %p27, %ok_ad
  %p29 = and i1 %p28, %ok_su
  %p30 = and i1 %p29, %ok_sd
  %p31 = and i1 %p30, %ok_mu
  %p32 = and i1 %p31, %ok_md
  %p33 = and i1 %p32, %ok_du
  %p34 = and i1 %p33, %ok_dd
  %p35 = and i1 %p34, %ok_is
  %p36 = and i1 %p35, %ok_ish
  %p37 = and i1 %p36, %ok_id
  %p38 = and i1 %p37, %ok_idh
  %p39 = and i1 %p38, %ok_ip
  %p40 = and i1 %p39, %ok_iph
  ret i1 %p40
}

; Indirect volatile targets prevent built-in folding (including of the returned
; pointer). The expected byte comes from the original index, never a libc copy.
@mem_copy = private global ptr @memcpy
@mem_fill = private global ptr @memset
@mem_move = private global ptr @memmove
@mem_gaps = private constant [8 x i64] [i64 0, i64 1, i64 7, i64 16, i64 31, i64 32, i64 63, i64 127]

declare ptr @memcpy(ptr, ptr, i64)
declare ptr @memmove(ptr, ptr, i64)
declare ptr @memset(ptr, i32, i64)

define internal i1 @check_mem_range(i64 %n, i64 %to, i64 %from, i32 %op) nounwind {
entry:
  %buf = alloca [768 x i8], align 64
  br label %init
init:
  %i = phi i64 [ 0, %entry ], [ %next, %init ]
  %addr = getelementptr i8, ptr %buf, i64 %i
  %byte = trunc i64 %i to i8
  store i8 %byte, ptr %addr, align 1
  %next = add nuw i64 %i, 1
  %more = icmp ult i64 %next, 768
  br i1 %more, label %init, label %run
run:
  %dst = getelementptr i8, ptr %buf, i64 %to
  %src = getelementptr i8, ptr %buf, i64 %from
  %end = add nuw i64 %to, %n
  %fill = icmp eq i32 %op, 0
  br i1 %fill, label %set, label %transfer
set:
  %setfn = load volatile ptr, ptr @mem_fill
  %setret = call ptr %setfn(ptr %dst, i32 421, i64 %n)
  br label %result
transfer:
  %copy = icmp eq i32 %op, 1
  %which = select i1 %copy, ptr @mem_copy, ptr @mem_move
  %fn = load volatile ptr, ptr %which
  %ret = call ptr %fn(ptr %dst, ptr %src, i64 %n)
  br label %result
result:
  %actual = phi ptr [ %setret, %set ], [ %ret, %transfer ]
  %same = icmp eq ptr %actual, %dst
  br i1 %same, label %check, label %fail
check:
  %j = phi i64 [ 0, %result ], [ %jn, %advance ]
  %p = getelementptr i8, ptr %buf, i64 %j
  %got = load i8, ptr %p, align 1
  %after = icmp uge i64 %j, %to
  %before = icmp ult i64 %j, %end
  %inside = and i1 %after, %before
  %offset = sub i64 %j, %to
  %original = add i64 %from, %offset
  %copied = trunc i64 %original to i8
  %changed = select i1 %fill, i8 -91, i8 %copied
  %prior = trunc i64 %j to i8
  %expected = select i1 %inside, i8 %changed, i8 %prior
  %ok = icmp eq i8 %got, %expected
  br i1 %ok, label %advance, label %fail
advance:
  %jn = add nuw i64 %j, 1
  %again = icmp ult i64 %jn, 768
  br i1 %again, label %check, label %pass
fail:
  ret i1 false
pass:
  ret i1 true
}

; Sweep every length through two 128-byte blocks and a tail. The disjoint
; source is 353 bytes away. Test moves both ways plus source == destination.
define internal i1 @check_mem_primitives() nounwind {
entry:
  br label %length
length:
  %n = phi i64 [ 0, %entry ], [ %nn, %advance ]
  %skew = and i64 %n, 31
  %base = add nuw i64 %skew, 32
  %src = add nuw i64 %base, 353
  %filled = call i1 @check_mem_range(i64 %n, i64 %base, i64 0, i32 0)
  %copied = call i1 @check_mem_range(i64 %n, i64 %base, i64 %src, i32 1)
  %ok = and i1 %filled, %copied
  br i1 %ok, label %move, label %fail
move:
  %g = phi i64 [ 0, %length ], [ %gn, %step ]
  %p = getelementptr i64, ptr @mem_gaps, i64 %g
  %gap = load i64, ptr %p, align 8
  %other = add nuw i64 %base, %gap
  %a = call i1 @check_mem_range(i64 %n, i64 %base, i64 %other, i32 2)
  %b = call i1 @check_mem_range(i64 %n, i64 %other, i64 %base, i32 2)
  %both = and i1 %a, %b
  br i1 %both, label %step, label %fail
step:
  %gn = add nuw i64 %g, 1
  %more = icmp ult i64 %gn, 8
  br i1 %more, label %move, label %advance
advance:
  %nn = add nuw i64 %n, 1
  %again = icmp ule i64 %nn, 257
  br i1 %again, label %length, label %pass
fail:
  ret i1 false
pass:
  ret i1 true
}

@quad_scale = private constant [22 x i8] c"math/quad64_exponents\00"

define internal void @test_quad_exponents(ptr %lo, ptr %hi) nounwind {
entry:
  %none = call i32 @lml_quadratic_f64(double 1.0e-200, double 0.0, double 1.0e-200, ptr %lo, ptr %hi)
  %ok0 = icmp eq i32 %none, 0
  %q1 = call i32 @lml_quadratic_f64(double 1.0e-200, double 0.0, double -1.0e-200, ptr %lo, ptr %hi)
  %x1 = load double, ptr %lo, align 8
  %y1 = load double, ptr %hi, align 8
  %a1 = fcmp oeq double %x1, -1.0
  %b1 = fcmp oeq double %y1, 1.0
  %c1 = icmp eq i32 %q1, 1
  %match1 = and i1 %a1, %b1
  %roots1 = and i1 %match1, %c1
  %ok1 = and i1 %ok0, %roots1
  %q2 = call i32 @lml_quadratic_f64(double 1.0e200, double 0.0, double -1.0e200, ptr %lo, ptr %hi)
  %x2 = load double, ptr %lo, align 8
  %y2 = load double, ptr %hi, align 8
  %a2 = fcmp oeq double %x2, -1.0
  %b2 = fcmp oeq double %y2, 1.0
  %c2 = icmp eq i32 %q2, 1
  %match2 = and i1 %a2, %b2
  %roots2 = and i1 %match2, %c2
  %ok2 = and i1 %ok1, %roots2
  %q3 = call i32 @lml_quadratic_f64(double f0x0170000000000000, double 0.0, double f0xFE70000000000000, ptr %lo, ptr %hi)
  %x3 = load double, ptr %lo, align 8
  %y3 = load double, ptr %hi, align 8
  %a3 = fcmp oeq double %x3, f0xFE70000000000000
  %b3 = fcmp oeq double %y3, f0x7E70000000000000
  %c3 = icmp eq i32 %q3, 1
  %match3 = and i1 %a3, %b3
  %roots3 = and i1 %match3, %c3
  %ok3 = and i1 %ok2, %roots3
  %q4 = call i32 @lml_quadratic_f64(double f0x7E70000000000000, double 0.0, double f0x8170000000000000, ptr %lo, ptr %hi)
  %x4 = load double, ptr %lo, align 8
  %y4 = load double, ptr %hi, align 8
  %a4 = fcmp oeq double %x4, f0x8170000000000000
  %b4 = fcmp oeq double %y4, f0x0170000000000000
  %c4 = icmp eq i32 %q4, 1
  %match4 = and i1 %a4, %b4
  %roots4 = and i1 %match4, %c4
  %ok4 = and i1 %ok3, %roots4
  %q5 = call i32 @lml_quadratic_f64(double f0x0000000000000001, double f0x8000000000000002, double f0x0000000000000001, ptr %lo, ptr %hi)
  %x5 = load double, ptr %lo, align 8
  %y5 = load double, ptr %hi, align 8
  %a5 = fcmp oeq double %x5, 1.0
  %b5 = fcmp oeq double %y5, 1.0
  %c5 = icmp eq i32 %q5, 1
  %match5 = and i1 %a5, %b5
  %roots5 = and i1 %match5, %c5
  %ok5 = and i1 %ok4, %roots5
  %q6 = call i32 @lml_quadratic_f64(double f0x7FE0000000000000, double f0x7FE0000000000000, double f0x3CD0000000000000, ptr %lo, ptr %hi)
  %x6 = load double, ptr %lo, align 8
  %y6 = load double, ptr %hi, align 8
  %a6 = fcmp oeq double %x6, -1.0
  %b6 = fcmp oeq double %y6, f0x8000000000000002
  %c6 = icmp eq i32 %q6, 1
  %match6 = and i1 %a6, %b6
  %roots6 = and i1 %match6, %c6
  %ok6 = and i1 %ok5, %roots6
  %result = zext i1 %ok6 to i32
  call void @lml_test_record(ptr @quad_scale, i32 %result)
  ret void
}

@scale_lerp = private constant [31 x i8] c"math/FP64 finite extrapolation\00"

@lerp_residual = private constant [34 x i8] c"math/FP64 interpolation residuals\00"

@scale_products = private constant [46 x i8] c"math/FP64 product cancellation and subnormals\00"

define internal void @test_fp64_range() nounwind {
entry:
  %lerp0 = call double @lml_lerp_f64(double 2.0, double f0x7FEFFFFFFFFFFFFF, double 0.0)
  %ok_lerp0 = fcmp oeq double %lerp0, f0xFFEFFFFFFFFFFFFF
  %lerp1 = call double @lml_lerp_f64(double 3.0, double f0x7FEFFFFFFFFFFFFF, double f0x7FDFFFFFFFFFFFFF)
  %ok_lerp1 = fcmp oeq double %lerp1, f0xFFDFFFFFFFFFFFFF
  %all_lerp1 = and i1 %ok_lerp0, %ok_lerp1
  %lerp2 = call double @lml_lerp_f64(double 1.5, double f0xFFEFFFFFFFFFFFFF, double f0xFFCFFFFFFFFFFFFF)
  %ok_lerp2 = fcmp oeq double %lerp2, f0x7FBFFFFFFFFFFFFF
  %all_lerp2 = and i1 %all_lerp1, %ok_lerp2
  %lerp3 = call double @lml_lerp_f64(double -2.0, double f0x7FDFFFFFFFFFFFFF, double f0x7FEFFFFFFFFFFFFF)
  %ok_lerp3 = fcmp oeq double %lerp3, f0xFFDFFFFFFFFFFFFF
  %all_lerp3 = and i1 %all_lerp2, %ok_lerp3
  %lerp4 = call double @lml_lerp_f64(double 2.0, double f0xFFDFFFFFFFFFFFFF, double f0xFFEFFFFFFFFFFFFF)
  %ok_lerp4 = fcmp oeq double %lerp4, -inf
  %all_lerp4 = and i1 %all_lerp3, %ok_lerp4
  %lerp5 = call double @lml_lerp_f64(double 0.0, double f0x7FEFFFFFFFFFFFFF, double 0.0)
  %ok_lerp5 = fcmp oeq double %lerp5, f0x7FEFFFFFFFFFFFFF
  %all_lerp5 = and i1 %all_lerp4, %ok_lerp5
  %lerp6 = call double @lml_lerp_f64(double 0.5, double f0x7FEFFFFFFFFFFFFF, double f0xFFEFFFFFFFFFFFFF)
  %ok_lerp6 = fcmp oeq double %lerp6, 0.0
  %all_lerp6 = and i1 %all_lerp5, %ok_lerp6
  %end = call double @lml_lerp_f64(double 1.0, double +inf, double 2.0)
  %ok_end = fcmp oeq double %end, 2.0
  %all_end = and i1 %all_lerp6, %ok_end
  %rc_lerp = zext i1 %all_end to i32
  call void @lml_test_record(ptr @scale_lerp, i32 %rc_lerp)
  ; Reversing the segment must preserve the residual of 2^-55.
  %forward = call double @lml_lerp_f64(double 0.25, double f0x3FEFFFFFFFFFFFFF, double f0xC007FFFFFFFFFFFF)
  %reverse = call double @lml_lerp_f64(double 0.75, double f0xC007FFFFFFFFFFFF, double f0x3FEFFFFFFFFFFFFF)
  %forward_ok = fcmp oeq double %forward, f0x3C80000000000000
  %reverse_ok = fcmp oeq double %reverse, %forward
  %residual_ok = and i1 %forward_ok, %reverse_ok
  ; In minimum-subnormal units, -10 + 0.75*12 = -1 and 1.5 rounds to 2.
  %tiny = call double @lml_lerp_f64(double 0.75, double f0x800000000000000A, double f0x0000000000000002)
  %tie = call double @lml_lerp_f64(double 0.5, double f0x0000000000000001, double f0x0000000000000002)
  %tiny_ok = fcmp oeq double %tiny, f0x8000000000000001
  %tie_ok = fcmp oeq double %tie, f0x0000000000000002
  %units_ok = and i1 %tiny_ok, %tie_ok
  %before = call double @lml_lerp_f64(double f0x3FEFFFFFFFFFFFFF, double 1.0, double f0x3C90000000000000)
  %at = call double @lml_lerp_f64(double 1.0, double 1.0, double f0x3C90000000000000)
  %after = call double @lml_lerp_f64(double f0x3FF0000000000001, double 1.0, double f0x3C90000000000000)
  %before_ok = fcmp oeq double %before, f0x3CA8000000000000
  %at_ok = fcmp oeq double %at, f0x3C90000000000000
  %after_ok = fcmp olt double %after, %at
  %near_ok = and i1 %before_ok, %after_ok
  %end_ok = and i1 %near_ok, %at_ok
  %values_ok = and i1 %units_ok, %residual_ok
  %lerp_ok = and i1 %values_ok, %end_ok
  %rc_residual = zext i1 %lerp_ok to i32
  call void @lml_test_record(ptr @lerp_residual, i32 %rc_residual)
  %products0 = call double @lml_diff_of_products_f64(double f0x7FEFFFFFFFFFFFFF, double 2.0, double f0x7FEFFFFFFFFFFFFF, double 2.0)
  %ok_products0 = fcmp oeq double %products0, 0.0
  %products1 = call double @lml_diff_of_products_f64(double f0x7FEFFFFFFFFFFFFF, double 2.0, double f0x7FEFFFFFFFFFFFFF, double 1.0)
  %ok_products1 = fcmp oeq double %products1, f0x7FEFFFFFFFFFFFFF
  %all_products1 = and i1 %ok_products0, %ok_products1
  %products2 = call double @lml_diff_of_products_f64(double f0x7FEFFFFFFFFFFFFF, double f0x7FEFFFFFFFFFFFFF, double f0x7FEFFFFFFFFFFFFF, double f0x7FEFFFFFFFFFFFFF)
  %ok_products2 = fcmp oeq double %products2, 0.0
  %all_products2 = and i1 %all_products1, %ok_products2
  %products3 = call double @lml_diff_of_products_f64(double f0x0000000000000001, double 1.5, double f0x0000000000000001, double 0.5)
  %ok_products3 = fcmp oeq double %products3, f0x0000000000000001
  %all_products3 = and i1 %all_products2, %ok_products3
  %products4 = call double @lml_diff_of_products_f64(double f0x6020000000000000, double f0x5FD0000000000000, double f0x6010000000000000, double f0x5FE0000000000000)
  %ok_products4 = fcmp oeq double %products4, 0.0
  %all_products4 = and i1 %all_products3, %ok_products4
  %products5 = call double @lml_sum_of_products_f64(double f0x7FEFFFFFFFFFFFFF, double 2.0, double f0xFFEFFFFFFFFFFFFF, double 2.0)
  %ok_products5 = fcmp oeq double %products5, 0.0
  %all_products5 = and i1 %all_products4, %ok_products5
  %products6 = call double @lml_sum_of_products_f64(double f0x7FEFFFFFFFFFFFFF, double -2.0, double f0x7FEFFFFFFFFFFFFF, double 1.0)
  %ok_products6 = fcmp oeq double %products6, f0xFFEFFFFFFFFFFFFF
  %all_products6 = and i1 %all_products5, %ok_products6
  %products7 = call double @lml_sum_of_products_f64(double f0x0000000000000001, double 0.5, double f0x0000000000000001, double 0.5)
  %ok_products7 = fcmp oeq double %products7, f0x0000000000000001
  %all_products7 = and i1 %all_products6, %ok_products7
  %products8 = call double @lml_sum_of_products_f64(double f0x7FEFFFFFFFFFFFFF, double 2.0, double f0x7FEFFFFFFFFFFFFF, double 1.0)
  %ok_products8 = fcmp oeq double %products8, +inf
  %all_products8 = and i1 %all_products7, %ok_products8
  %products9 = call double @lml_sum_of_products_f64(double f0x0000000000000001, double 0.5, double f0x0000000000000001, double f0x3C30000000000000)
  %ok_products9 = fcmp oeq double %products9, f0x0000000000000001
  %all_products9 = and i1 %all_products8, %ok_products9
  ; The final scale discards exactly one bit just below DBL_MIN.
  %near = call double @lml_sum_of_products_f64(double f0x0008000000000001, double 1.0, double f0x0000000000000001, double 0.25)
  %ok_near = fcmp oeq double %near, f0x0008000000000001
  %mid = call double @lml_sum_of_products_f64(double f0x0000000000000007, double 0.5, double f0x8000000000000001, double f0x0000000000000001)
  %ok_mid = fcmp oeq double %mid, f0x0000000000000003
  %rounding = and i1 %ok_near, %ok_mid
  %total = and i1 %all_products9, %rounding
  %rc_products = zext i1 %total to i32
  call void @lml_test_record(ptr @scale_products, i32 %rc_products)
  ret void
}

@product_midpoints = private constant [28 x i8] c"math/FP64 product midpoints\00"

define internal void @test_product_midpoints() nounwind {
entry:
  ; (2^27 - 1) * (2^27 + 1) * 2^970 is the exact overflow midpoint.
  ; Any negative correction, even below 2^-1074, makes DBL_MAX nearer.
  %below = call double @lml_diff_of_products_f64(double f0x5FEFFFFFFC000000, double f0x5FF0000002000000, double 1.0, double 1.0)
  %negative = call double @lml_sum_of_products_f64(double f0x0000000000000001, double f0x0000000000000001, double f0xDFEFFFFFFC000000, double f0x5FF0000002000000)
  %tie = call double @lml_sum_of_products_f64(double f0x5FEFFFFFFC000000, double f0x5FF0000002000000, double -0.0, double 1.0)
  %above = call double @lml_sum_of_products_f64(double f0x5FEFFFFFFC000000, double f0x5FF0000002000000, double 1.0, double 1.0)
  ; The sum of the two rounded products can also be a midpoint.
  ; The second product here is 2^970 - 2^866.
  %split = call double @lml_sum_of_products_f64(double f0x7FEFFFFFFFFFFFFF, double 1.0, double f0x5E3FFFFFFFFFFFFE, double f0x5E40000000000001)
  %a = fcmp oeq double %below, f0x7FEFFFFFFFFFFFFF
  %b = fcmp oeq double %negative, f0xFFEFFFFFFFFFFFFF
  %c = fcmp oeq double %tie, +inf
  %d = fcmp oeq double %above, +inf
  ; Move the same midpoint to immediately below 1 and also test one above.
  %prev = call double @lml_diff_of_products_f64(double f0x3FEFFFFFFC000000, double f0x3FF0000002000000, double f0x37D0000000000000, double 1.0)
  %next = call double @lml_sum_of_products_f64(double 3.0, double f0x3FD5555555555556, double f0x0000000000000001, double f0x0000000000000001)
  %even = call double @lml_sum_of_products_f64(double 0.0, double 1.0, double 3.0, double f0x3FD5555555555556)
  %e = fcmp oeq double %prev, f0x3FEFFFFFFFFFFFFF
  %f = fcmp oeq double %next, f0x3FF0000000000001
  %g = fcmp oeq double %even, 1.0
  %h = fcmp oeq double %split, f0x7FEFFFFFFFFFFFFF
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %ef = and i1 %e, %f
  %abcd = and i1 %ab, %cd
  %gh = and i1 %g, %h
  %efgh = and i1 %ef, %gh
  %ok = and i1 %abcd, %efgh
  %rc = zext i1 %ok to i32
  call void @lml_test_record(ptr @product_midpoints, i32 %rc)
  ret void
}

declare float @lml_lerpf(float, float, float)

@lerp_wide = private constant [31 x i8] c"math/FP64 extrapolation limits\00"
@lerp_residue = private constant [20 x i8] c"math/FP64 near zero\00"
@lerp_order = private constant [30 x i8] c"math/FP64 monotone refinement\00"
@lerp_narrow = private constant [33 x i8] c"math/FP32 interpolation rounding\00"

define internal void @test_lerp_rounding() nounwind {
entry:
  ; Compare with one rounding of a + t*(b-a). At the overflow
  ; midpoint either endpoint can supply the deciding bit.
  %bound = call double @lml_lerp_f64(double f0x3FF6A29AF9879AC8, double f0xFFB60EAF3C196EE8, double f0x7FE5CFBA2D34DFCC)
  %bound_ok = fcmp oeq double %bound, f0x7FEFFFFFFFFFFFFF
  %split = call double @lml_lerp_f64(double f0x4000000002000000, double f0x0000000000000001, double f0x7FDFFFFFFC000000)
  %split_ok = fcmp oeq double %split, f0x7FEFFFFFFFFFFFFF
  %tiny_b = call double @lml_lerp_f64(double f0xBFEFFFFFFFFFFFFF, double f0x7FE0000000000000, double f0x0000000000000001)
  %tiny_b_ok = fcmp oeq double %tiny_b, f0x7FEFFFFFFFFFFFFF
  %tie = call double @lml_lerp_f64(double f0xC18FFFFFFC000000, double f0x7E4FFFFFFC000000, double f0x0000000000000000)
  %tie_ok = fcmp oeq double %tie, +inf
  %cancel = call double @lml_lerp_f64(double f0x3FF6A90F6F2BAE52, double f0x7FEFFFFFFFFFFFFF, double f0x7FD2CF9EFA478C6B)
  %cancel_ok = fcmp oeq double %cancel, f0x7C49CA74B5821D40
  %wide0 = and i1 %bound_ok, %split_ok
  %wide1 = and i1 %wide0, %tiny_b_ok
  %wide2 = and i1 %wide1, %tie_ok
  %wide3 = and i1 %wide2, %cancel_ok
  %wide_rc = zext i1 %wide3 to i32
  call void @lml_test_record(ptr @lerp_wide, i32 %wide_rc)

  ; Both differences can be inexact. The first residual is -2^-157.
  %outside = call double @lml_lerp_f64(double f0xBCA5555555555556, double f0x3FEFFFFFFFFFFFFD, double f0x4337FFFFFFFFFFFE)
  %outside_ok = fcmp oeq double %outside, f0xB620000000000000
  %inside = call double @lml_lerp_f64(double f0x3C95555555555554, double f0x3FEFFFFFFFFFFFFC, double f0xC347FFFFFFFFFFFE)
  %inside_ok = fcmp oeq double %inside, f0xB955555555555558
  %sub = call double @lml_lerp_f64(double f0x3FDE65A5B800C6CC, double f0x001652EA7FC5937B, double f0x8018ADA65B10F9D6)
  %sub_ok = fcmp oeq double %sub, f0x0000000000000000
  %neg_zero = call double @lml_lerp_f64(double f0x0000000000000001, double f0x0000000000000000, double f0xBFE0000000000000)
  %signed = bitcast double %neg_zero to i64
  %neg_zero_ok = icmp eq i64 %signed, -9223372036854775808
  %forward = call double @lml_lerp_f64(double 0.9375, double f0x00315BBBFC684E56, double f0x8004A0FEEDF9AE7E)
  %reverse = call double @lml_lerp_f64(double 0.0625, double f0x8004A0FEEDF9AE7E, double f0x00315BBBFC684E56)
  %forward_ok = fcmp oeq double %forward, f0x8000000000000001
  %reverse_ok = fcmp oeq double %reverse, %forward
  %residue0 = and i1 %outside_ok, %inside_ok
  %residue1 = and i1 %residue0, %sub_ok
  %residue2 = and i1 %residue1, %neg_zero_ok
  %residue3 = and i1 %residue2, %forward_ok
  %residue4 = and i1 %residue3, %reverse_ok
  %residue_rc = zext i1 %residue4 to i32
  call void @lml_test_record(ptr @lerp_residue, i32 %residue_rc)

  ; Adjacent t across an overflowing step and a cancellation threshold.
  %early = call double @lml_lerp_f64(double f0x3FFB8E2997EE5072, double f0x7FEF05AA42DB9721, double f0x7FD8E1F5927F5E37)
  %late = call double @lml_lerp_f64(double f0x3FFB8E2997EE5073, double f0x7FEF05AA42DB9721, double f0x7FD8E1F5927F5E37)
  %low = call double @lml_lerp_f64(double f0x3D3C6B23CD6B757F, double f0xCEE6555EB1E2A7CD, double f0x51993F0ED2452068)
  %high = call double @lml_lerp_f64(double f0x3D3C6B23CD6B7580, double f0xCEE6555EB1E2A7CD, double f0x51993F0ED2452068)
  %falling_ok = fcmp ogt double %early, %late
  %rising_ok = fcmp ole double %low, %high
  %order0 = and i1 %falling_ok, %rising_ok
  %order_rc = zext i1 %order0 to i32
  call void @lml_test_record(ptr @lerp_order, i32 %order_rc)

  ; t*b = 2^128 - 2^103. The first endpoint breaks the tie.
  %finite = call float @lml_lerpf(float 1.9375, float 1.0, float f0x7F042108)
  %finite_ok = fcmp oeq float %finite, f0x7F7FFFFF
  %infinite = call float @lml_lerpf(float 1.9375, float -1.0, float f0x7F042108)
  %infinite_ok = fcmp oeq float %infinite, +inf
  %rounded = call float @lml_lerpf(float f0x3F800001, float f0x4F63B973, float f0x43C8AC77)
  %rounded_ok = fcmp oeq float %rounded, f0xC25867D3
  ; NaN in any operand must propagate instead of returning an endpoint shortcut.
  %nf0 = call float @lml_lerpf(float 0.0, float 2.0, float f0x7FC00000)
  %nf1 = call float @lml_lerpf(float 1.0, float f0x7FC00000, float 2.0)
  %nf2 = call float @lml_lerpf(float f0x7FC00000, float 5.0, float 5.0)
  %nd0 = call double @lml_lerp_f64(double 0.0, double 2.0, double f0x7FF8000000000000)
  %nd1 = call double @lml_lerp_f64(double 1.0, double f0x7FF8000000000000, double 2.0)
  %nd2 = call double @lml_lerp_f64(double f0x7FF8000000000000, double 5.0, double 5.0)
  %ok_nf0 = fcmp uno float %nf0, %nf0
  %ok_nf1 = fcmp uno float %nf1, %nf1
  %ok_nf2 = fcmp uno float %nf2, %nf2
  %ok_nd0 = fcmp uno double %nd0, %nd0
  %ok_nd1 = fcmp uno double %nd1, %nd1
  %ok_nd2 = fcmp uno double %nd2, %nd2
  %ok_nf = and i1 %ok_nf0, %ok_nf1
  %ok_nfa = and i1 %ok_nf, %ok_nf2
  %ok_nd = and i1 %ok_nd0, %ok_nd1
  %ok_nda = and i1 %ok_nd, %ok_nd2
  %ok_nan = and i1 %ok_nfa, %ok_nda
  %narrow0 = and i1 %finite_ok, %infinite_ok
  %narrow1 = and i1 %narrow0, %rounded_ok
  %narrow2 = and i1 %narrow1, %ok_nan
  %narrow_rc = zext i1 %narrow2 to i32
  call void @lml_test_record(ptr @lerp_narrow, i32 %narrow_rc)
  ret void
}

; Call the target-independent compiler helpers even on hosts with a native FMA.
@fused64 = private unnamed_addr constant [22 x i8] c"math/fused_rounding64\00"
@fused32 = private unnamed_addr constant [22 x i8] c"math/fused_rounding32\00"
@integral = private unnamed_addr constant [23 x i8] c"math/integral_rounding\00"

declare double @fma(double, double, double) nobuiltin nounwind
declare float @fmaf(float, float, float) nobuiltin nounwind
declare double @roundeven(double) nobuiltin nounwind
declare float @roundevenf(float) nobuiltin nounwind
declare double @trunc(double) nobuiltin nounwind
declare float @truncf(float) nobuiltin nounwind
declare double @floor(double) nobuiltin nounwind
declare float @floorf(float) nobuiltin nounwind
declare double @ceil(double) nobuiltin nounwind
declare float @ceilf(float) nobuiltin nounwind

define internal void @test_compiler_math() nounwind {
entry:
  ; (1+u)(1-u)-1, cancellation after product overflow, and a midpoint
  ; moved one smallest subnormal toward the lower result.
  %a = call double @fma(double f0x3FF0000000000001, double f0x3FEFFFFFFFFFFFFE, double -1.0) nobuiltin
  %b = call double @fma(double f0x7FEFFFFFFFFFFFFF, double 2.0, double f0xFFEFFFFFFFFFFFFF) nobuiltin
  %c = call double @fma(double 1.5, double f0x3FF0000000000001, double f0x8000000000000001) nobuiltin
  %d = call double @fma(double f0x0000000000000001, double 0.5, double f0x8000000000000001) nobuiltin
  %e = call double @fma(double f0x7FEFFFFFFFFFFFFF, double 2.0, double -inf) nobuiltin
  %a_ok = fcmp oeq double %a, f0xB970000000000000
  %b_ok = fcmp oeq double %b, f0x7FEFFFFFFFFFFFFF
  %c_ok = fcmp oeq double %c, f0x3FF8000000000001
  %sign = bitcast double %d to i64
  %d_ok = icmp eq i64 %sign, -9223372036854775808
  %e_ok = fcmp oeq double %e, -inf
  %ab = and i1 %a_ok, %b_ok
  %cd = and i1 %c_ok, %d_ok
  %abcd = and i1 %ab, %cd
  %all = and i1 %abcd, %e_ok
  %result = zext i1 %all to i32
  call void @lml_test_record(ptr @fused64, i32 %result)

  %af = call float @fmaf(float f0x3F800001, float f0x3F7FFFFE, float -1.0) nobuiltin
  %bf = call float @fmaf(float f0x7F7FFFFF, float 2.0, float f0xFF7FFFFF) nobuiltin
  %cf = call float @fmaf(float 1.5, float f0x3F800001, float f0x80000001) nobuiltin
  %df = call float @fmaf(float f0x00000001, float 0.5, float f0x80000001) nobuiltin
  %ef = call float @fmaf(float +inf, float 0.0, float 1.0) nobuiltin
  %af_ok = fcmp oeq float %af, f0xA8800000
  %bf_ok = fcmp oeq float %bf, f0x7F7FFFFF
  %cf_ok = fcmp oeq float %cf, f0x3FC00001
  %signf = bitcast float %df to i32
  %df_ok = icmp eq i32 %signf, -2147483648
  %ef_ok = fcmp uno float %ef, %ef
  %abf = and i1 %af_ok, %bf_ok
  %cdf = and i1 %cf_ok, %df_ok
  %abcdf = and i1 %abf, %cdf
  %allf = and i1 %abcdf, %ef_ok
  %resultf = zext i1 %allf to i32
  call void @lml_test_record(ptr @fused32, i32 %resultf)

  %up = call double @roundeven(double 3.5) nobuiltin
  %down = call float @roundevenf(float 2.5) nobuiltin
  %lz = call double @trunc(double -0.5) nobuiltin
  %hz = call float @ceilf(float f0x80000001) nobuiltin
  %lo = call double @floor(double f0x8000000000000001) nobuiltin
  %lof = call float @floorf(float -1.25) nobuiltin
  %hi = call double @ceil(double 1.25) nobuiltin
  %chop = call float @truncf(float -2.75) nobuiltin
  %u_ok = fcmp oeq double %up, 4.0
  %v_ok = fcmp oeq float %down, 2.0
  %lzb = bitcast double %lz to i64
  %hzb = bitcast float %hz to i32
  %lz_ok = icmp eq i64 %lzb, -9223372036854775808
  %hz_ok = icmp eq i32 %hzb, -2147483648
  %lo_ok = fcmp oeq double %lo, -1.0
  %lof_ok = fcmp oeq float %lof, -2.0
  %hi_ok = fcmp oeq double %hi, 2.0
  %chop_ok = fcmp oeq float %chop, -2.0
  %ties = and i1 %u_ok, %v_ok
  %zeros = and i1 %lz_ok, %hz_ok
  %floors = and i1 %lo_ok, %lof_ok
  %others = and i1 %hi_ok, %chop_ok
  %x = and i1 %ties, %zeros
  %y = and i1 %floors, %others
  %pass = and i1 %x, %y
  %rc = zext i1 %pass to i32
  call void @lml_test_record(ptr @integral, i32 %rc)
  ret void
}
