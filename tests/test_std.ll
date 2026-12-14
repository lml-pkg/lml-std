; tests/test_std.ll -- Cross-platform unit tests for
; lml-pkg/lml-std packages (core, json, fs, test), plus platform
; hook @test_std_platform_extra (tests/test_win.ll, tests/test_linux.ll, or tests/test_macos.ll).

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlJsonCursor = type { ptr, i32, i32 }
%struct.LmlArena = type { ptr, ptr, i64, i64 }
%struct.LmlRng = type { i64, i64 }

; lml/test
declare void @lml_test_reset()
declare void @lml_test_record(ptr, i32)
declare i32 @lml_test_finish()

; lml/core
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_cstr(ptr, ptr)
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare i32 @lml_buf_push_u32_dec(ptr, i32)
declare i32 @lml_buf_push_u64_hex16(ptr, i64)
declare i32 @lml_iclamp(i32, i32, i32)
declare i32 @lml_floor_i32(float)
declare i32 @lml_ceil_i32(float)
declare i32 @lml_round_i32(float)
declare i64 @lml_pack_point(i32, i32)
declare i32 @lml_str_len(ptr)
declare i32 @lml_str_eq(ptr, ptr)
declare i32 @lml_str_eq_icase(ptr, ptr)
declare i32 @lml_str_starts_with(ptr, ptr)
declare i32 @lml_str_ends_with(ptr, ptr)
declare i32 @lml_str_find(ptr, ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)
declare i32 @lml_str_append(ptr, i32, ptr)
declare void @lml_str_trim_inplace(ptr)
declare i32 @lml_wstr_copy(ptr, i32, ptr)
declare i32 @lml_wstr_append(ptr, i32, ptr)
declare i32 @lml_wstr_append_ch(ptr, i32, i16)
declare i32 @lml_wstr_from_u32(ptr, i32, i32)
declare i32 @lml_wstr_tolower_buf(ptr, i32, ptr, i32)
declare i32 @lml_wstr_find_icase(ptr, ptr)
declare i32 @lml_utf8_to_utf16_buf(ptr, i32, ptr, i32)
declare i32 @lml_utf16_to_utf8_buf(ptr, i32, ptr, i32)
declare i32 @lml_parse_i64(ptr, ptr, ptr)
declare i32 @lml_parse_i64_n(ptr, i64, ptr, ptr)
declare i32 @lml_parse_f64(ptr, ptr, ptr)
declare i32 @lml_parse_f64_n(ptr, i64, ptr, ptr)
declare void @lml_fmt_f64(ptr, double, i32)
declare void @lml_rng_init_default(ptr)
declare i32 @lml_rng_uniform_u32_bound(ptr, i32)
declare void @lml_arena_init(ptr, i64)
declare ptr @lml_arena_alloc(ptr, i64, i64)
declare void @lml_arena_free(ptr)
declare i64 @lml_murmur_hash64a(ptr, i64, i64)

; lml/json
declare i32 @lml_json_append_escaped_string(ptr, ptr, i32)
declare void @lml_json_init(ptr, ptr, i32)
declare i32 @lml_json_expect_char(ptr, i32)
declare i32 @lml_json_match_lit(ptr, ptr)
declare i32 @lml_json_parse_string(ptr, ptr)
declare i32 @lml_json_parse_bool(ptr, ptr)
declare i32 @lml_json_parse_i64(ptr, ptr)
declare i32 @lml_json_skip_value(ptr, i32)

; lml/fs
declare i32 @lml_fs_exists(ptr)
declare i32 @lml_fs_is_dir(ptr)
declare i32 @lml_fs_mkdir_p(ptr, i32)
declare i32 @lml_fs_remove(ptr)
declare i32 @lml_fs_rename(ptr, ptr)
declare i32 @lml_fs_read_file(ptr, ptr, i32, ptr)
declare i32 @lml_fs_write_file_atomic(ptr, ptr, i32, i32, ptr)
declare i32 @lml_fs_user_config_dir(ptr, i32)
declare i32 @lml_fs_user_runtime_dir(ptr, i32)
declare i32 @lml_fs_exe_path(ptr, i32)
declare i64 @lml_fs_open(ptr, i32, i32)
declare i64 @lml_fs_read(i64, ptr, i64)
declare i64 @lml_fs_write(i64, ptr, i64)
declare i64 @lml_fs_seek(i64, i64, i32)
declare i32 @lml_fs_close(i64)

declare void @test_std_platform_extra()
declare void @test_math_compress_all()

@t_core_buf = private unnamed_addr constant [17 x i8] c"core/bytebuf_hex\00", align 1
@t_core_math = private unnamed_addr constant [15 x i8] c"core/math_pack\00", align 1
@t_core_m1 = private unnamed_addr constant [21 x i8] c"core/m1_round_bounds\00", align 1
@t_core_str = private unnamed_addr constant [16 x i8] c"core/str_basics\00", align 1
@t_core_m2 = private unnamed_addr constant [21 x i8] c"core/m2_wstr_icase_n\00", align 1
@t_core_m4 = private unnamed_addr constant [22 x i8] c"core/m4_fmt_bounded_n\00", align 1
@t_core_m5l1 = private unnamed_addr constant [22 x i8] c"core/m5_rng_l1_arena\00\00", align 1
@t_core_utf = private unnamed_addr constant [21 x i8] c"core/utf8_utf16_surr\00", align 1
@t_core_bad = private unnamed_addr constant [24 x i8] c"core/utf8_overlong_surr\00", align 1
@t_core_self = private unnamed_addr constant [25 x i8] c"core/std1_h1_self_append\00", align 1
@t_core_grd = private unnamed_addr constant [26 x i8] c"core/std1_m1_m5_l3_guards\00", align 1
@t_json_esc = private unnamed_addr constant [19 x i8] c"json/escape_string\00", align 1
@t_json_prs = private unnamed_addr constant [24 x i8] c"json/parse_surr_num_skp\00", align 1
@t_json_lsr = private unnamed_addr constant [25 x i8] c"json/lone_surrogate_fffd\00", align 1
@t_json_m6 = private unnamed_addr constant [20 x i8] c"json/m6_rfc8259_reg\00", align 1
@t_fs_dirs = private unnamed_addr constant [16 x i8] c"fs/env_and_dirs\00", align 1
@t_fs_exe = private unnamed_addr constant [25 x i8] c"fs/std1_m2_exe_small_cap\00", align 1
@t_fs_io = private unnamed_addr constant [24 x i8] c"fs/mkdir_atomic_read_io\00", align 1
@t_fs_stream = private unnamed_addr constant [22 x i8] c"fs/xr6_stream_h1_edge\00", align 1

@d_val = private unnamed_addr constant [4 x i8] c"val\00", align 1
@d_eq = private unnamed_addr constant [4 x i8] c"=0x\00", align 1
@d_exp_buf = private unnamed_addr constant [25 x i8] c"val42=0x40019999A0000000\00", align 1
@d_trim_in = private unnamed_addr constant [13 x i8] c"  Hello! \0D\0A\09\00", align 1
@d_trim_ex = private unnamed_addr constant [7 x i8] c"Hello!\00", align 1
@d_hello_lo = private unnamed_addr constant [7 x i8] c"hello!\00", align 1
@d_pfx = private unnamed_addr constant [4 x i8] c"Hel\00", align 1
@d_sfx = private unnamed_addr constant [4 x i8] c"lo!\00", align 1
@d_ndl = private unnamed_addr constant [4 x i8] c"llo\00", align 1
@d_utf8_emoji = private unnamed_addr constant [7 x i8] c"hi\F0\9F\98\80\00", align 1
@d_u8_over2 = private unnamed_addr constant [2 x i8] c"\C0\80", align 1
@d_u8_surr3 = private unnamed_addr constant [3 x i8] c"\ED\A0\80", align 1
@d_u8_over4 = private unnamed_addr constant [4 x i8] c"\F0\80\80\80", align 1
@d_jesc_in = private unnamed_addr constant [8 x i8] c"a\22b\\c\0A\01\00", align 1
@d_jesc_ex = private unnamed_addr constant [18 x i8] c"\22a\\\22b\\\\c\\n\\u0001\22\00", align 1
@d_jprs = private unnamed_addr constant [70 x i8] c"{\22s\22:\22A\\uD83D\\uDE00\22,\22b\22:true,\22n\22:-12345,\22skip\22:{\22a\22:[1,null,false]}}\00", align 1
@d_jstr_ex = private unnamed_addr constant [6 x i8] c"A\F0\9F\98\80\00", align 1
@d_jlsr_in = private unnamed_addr constant [16 x i8] c"\22\\uD800A\\uDC00\22\00", align 1
@d_jlsr_ex = private unnamed_addr constant [8 x i8] c"\EF\BF\BDA\EF\BF\BD\00", align 1

; M4 / XR-5 fmt strings
@d_i64_slice = private unnamed_addr constant [6 x i8] c"12345\00", align 1
@d_i64_max = private unnamed_addr constant [20 x i8] c"9223372036854775807\00", align 1
@d_i64_ovf = private unnamed_addr constant [20 x i8] c"9223372036854775808\00", align 1
@d_i64_min = private unnamed_addr constant [21 x i8] c"-9223372036854775808\00", align 1
@d_i64_unf = private unnamed_addr constant [21 x i8] c"-9223372036854775809\00", align 1
@d_f64_sub = private unnamed_addr constant [25 x i8] c"5.00000000000000000e-324\00", align 1
@d_f64_nan = private unnamed_addr constant [7 x i8] c" -nAn!\00", align 1
@d_f64_inf = private unnamed_addr constant [11 x i8] c"+Infinity!\00", align 1
@d_f64_sci_ex = private unnamed_addr constant [9 x i8] c"1.00e+21\00", align 1
@d_f64_e12_ex = private unnamed_addr constant [17 x i8] c"1000000000000.00\00", align 1
@d_f64_e12h_ex = private unnamed_addr constant [16 x i8] c"1000000000000.5\00", align 1
@d_abcd = private unnamed_addr constant [5 x i8] c"ABCD\00", align 1

; M6 json strict strings
@d_j_trux = private unnamed_addr constant [5 x i8] c"trux\00", align 1
@d_j_true = private unnamed_addr constant [5 x i8] c"true\00", align 1
@d_j_ctrl_lf = private unnamed_addr constant [6 x i8] c"\22a\0Ab\22\00", align 1
@d_j_ctrl_nul = private unnamed_addr constant [5 x i8] c"\22a\00b\22", align 1
@d_j_badnum1 = private unnamed_addr constant [10 x i8] c"-..++ee--\00", align 1
@d_j_badnum2 = private unnamed_addr constant [3 x i8] c"01\00", align 1
@d_j_badnum3 = private unnamed_addr constant [3 x i8] c"1.\00", align 1
@d_j_ovf_i64 = private unnamed_addr constant [21 x i8] c"99999999999999999999\00", align 1
@d_j_goodnum = private unnamed_addr constant [8 x i8] c"-0.5e+2\00", align 1

@d_fs_base = private unnamed_addr constant [13 x i8] c"/lml_fs_test\00", align 1
@d_fs_sub = private unnamed_addr constant [17 x i8] c"/lml_fs_test/sub\00", align 1
@d_fs_fa = private unnamed_addr constant [7 x i8] c"/a.txt\00", align 1
@d_fs_fb = private unnamed_addr constant [7 x i8] c"/b.txt\00", align 1
@d_fs_fs = private unnamed_addr constant [7 x i8] c"/s.bin\00", align 1
@d_fs_p1 = private unnamed_addr constant [14 x i8] c"hello atomic!\00", align 1
@d_fs_p2 = private unnamed_addr constant [3 x i8] c"v2\00", align 1
@d_fs_digits = private unnamed_addr constant [11 x i8] c"0123456789\00", align 1

define internal void @test_core() minsize optsize nounwind {
entry:
  %buf = alloca %struct.LmlByteBuf, align 8
  %fbuf = alloca %struct.LmlByteBuf, align 8
  %sbuf = alloca [32 x i8], align 1
  %wbuf = alloca [16 x i16], align 2
  %wcut = alloca [4 x i16], align 2
  %u8out = alloca [16 x i8], align 1
  %hay = alloca [144 x i16], align 2
  %ndl1 = alloca [132 x i16], align 2
  %ndl2 = alloca [4 x i16], align 2
  %endp = alloca ptr, align 8
  %iv = alloca i64, align 8
  %dv = alloca double, align 8
  %rng = alloca %struct.LmlRng, align 8
  %arena = alloca %struct.LmlArena, align 8
  %sbuf_h1 = alloca %struct.LmlByteBuf, align 8
  %w1_l3 = alloca [2 x i16], align 2
  %fbuf_l3 = alloca %struct.LmlByteBuf, align 8

  call void @lml_buf_init(ptr %buf)
  %b1 = call i32 @lml_buf_push_cstr(ptr %buf, ptr @d_val)
  %b2 = call i32 @lml_buf_push_u32_dec(ptr %buf, i32 42)
  %b3 = call i32 @lml_buf_push_cstr(ptr %buf, ptr @d_eq)
  %b4 = call i32 @lml_buf_push_u64_hex16(ptr %buf, i64 4612136378497499136)
  %bdp = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 0
  %bstr = load ptr, ptr %bdp, align 8
  %beq = call i32 @lml_str_eq(ptr %bstr, ptr @d_exp_buf)
  call void @lml_test_record(ptr @t_core_buf, i32 %beq)
  call void @lml_buf_free(ptr %buf)

  %fl1 = call i32 @lml_floor_i32(float -1.5)
  %cl1 = call i32 @lml_ceil_i32(float 1.25)
  %rd1 = call i32 @lml_round_i32(float 2.5)
  %ic1 = call i32 @lml_iclamp(i32 50, i32 0, i32 10)
  %pk = call i64 @lml_pack_point(i32 -1, i32 2)
  %m1 = icmp eq i32 %fl1, -2
  %m2 = icmp eq i32 %cl1, 2
  %m3 = icmp eq i32 %rd1, 3
  %m4 = icmp eq i32 %ic1, 10
  %m5 = icmp eq i64 %pk, 12884901887
  %ma = and i1 %m1, %m2
  %mb = and i1 %m3, %m4
  %mc = and i1 %ma, %mb
  %mok = and i1 %mc, %m5
  %moki = zext i1 %mok to i32
  call void @lml_test_record(ptr @t_core_math, i32 %moki)

  ; M1 regression: NaN/Inf/range guard + exact 0.49999997f & odd [2^23, 2^24)
  %fnan = bitcast i32 2143289344 to float
  %finf = bitcast i32 2139095040 to float
  %fninf = bitcast i32 -8388608 to float
  %f499 = bitcast i32 1056964607 to float ; 0.49999997f
  %fn499 = bitcast i32 -1090519041 to float ; -0.49999997f
  %r_nan1 = call i32 @lml_floor_i32(float %fnan)
  %r_nan2 = call i32 @lml_ceil_i32(float %fnan)
  %r_nan3 = call i32 @lml_round_i32(float %fnan)
  %r_inf = call i32 @lml_floor_i32(float %finf)
  %r_ninf = call i32 @lml_ceil_i32(float %fninf)
  %r_499 = call i32 @lml_round_i32(float %f499)
  %r_n499 = call i32 @lml_round_i32(float %fn499)
  %r_odd = call i32 @lml_round_i32(float 8388609.0)
  %r_nodd = call i32 @lml_round_i32(float -8388609.0)
  %z1 = icmp eq i32 %r_nan1, 0
  %z2 = icmp eq i32 %r_nan2, 0
  %z3 = icmp eq i32 %r_nan3, 0
  %z4 = icmp eq i32 %r_inf, 2147483647
  %z5 = icmp eq i32 %r_ninf, -2147483648
  %z6 = icmp eq i32 %r_499, 0
  %z7 = icmp eq i32 %r_n499, 0
  %z8 = icmp eq i32 %r_odd, 8388609
  %z9 = icmp eq i32 %r_nodd, -8388609
  %za = and i1 %z1, %z2
  %zb = and i1 %z3, %z4
  %zc = and i1 %z5, %z6
  %zd = and i1 %z7, %z8
  %ze = and i1 %za, %zb
  %zf = and i1 %zc, %zd
  %zg = and i1 %ze, %zf
  %zok = and i1 %zg, %z9
  %zoki = zext i1 %zok to i32
  call void @lml_test_record(ptr @t_core_m1, i32 %zoki)

  %sc = call i32 @lml_str_copy(ptr %sbuf, i32 32, ptr @d_trim_in)
  call void @lml_str_trim_inplace(ptr %sbuf)
  %s1 = call i32 @lml_str_eq(ptr %sbuf, ptr @d_trim_ex)
  %s2 = call i32 @lml_str_eq_icase(ptr %sbuf, ptr @d_hello_lo)
  %s3 = call i32 @lml_str_starts_with(ptr %sbuf, ptr @d_pfx)
  %s4 = call i32 @lml_str_ends_with(ptr %sbuf, ptr @d_sfx)
  %s5 = call i32 @lml_str_find(ptr %sbuf, ptr @d_ndl)
  %s5ok = icmp eq i32 %s5, 2
  %s5i = zext i1 %s5ok to i32
  %sa = and i32 %s1, %s2
  %sb = and i32 %s3, %s4
  %sab = and i32 %sa, %sb
  %sok = and i32 %sab, %s5i
  call void @lml_test_record(ptr @t_core_str, i32 %sok)

  ; M2 regression: arbitrary-length wstr_find_icase (> 127 UTF-16 units)
  br label %fill_hay
fill_hay:
  %hi = phi i64 [ 0, %entry ], [ %hi1, %fill_hay ]
  %hp = getelementptr [144 x i16], ptr %hay, i64 0, i64 %hi
  store i16 97, ptr %hp, align 2 ; 'a'
  %hi1 = add i64 %hi, 1
  %hm = icmp ult i64 %hi1, 135
  br i1 %hm, label %fill_hay, label %fin_hay
fin_hay:
  %h135 = getelementptr [144 x i16], ptr %hay, i64 0, i64 135
  %h136 = getelementptr [144 x i16], ptr %hay, i64 0, i64 136
  %h137 = getelementptr [144 x i16], ptr %hay, i64 0, i64 137
  %h138 = getelementptr [144 x i16], ptr %hay, i64 0, i64 138
  store i16 88, ptr %h135, align 2 ; 'X'
  store i16 89, ptr %h136, align 2 ; 'Y'
  store i16 90, ptr %h137, align 2 ; 'Z'
  store i16 0, ptr %h138, align 2
  br label %fill_n1
fill_n1:
  %ni = phi i64 [ 0, %fin_hay ], [ %ni1, %fill_n1 ]
  %np = getelementptr [132 x i16], ptr %ndl1, i64 0, i64 %ni
  store i16 97, ptr %np, align 2
  %ni1 = add i64 %ni, 1
  %nm = icmp ult i64 %ni1, 127
  br i1 %nm, label %fill_n1, label %fin_n1
fin_n1:
  %n127 = getelementptr [132 x i16], ptr %ndl1, i64 0, i64 127
  %n128 = getelementptr [132 x i16], ptr %ndl1, i64 0, i64 128
  store i16 81, ptr %n127, align 2 ; 'Q'
  store i16 0, ptr %n128, align 2
  %q0 = getelementptr [4 x i16], ptr %ndl2, i64 0, i64 0
  %q1 = getelementptr [4 x i16], ptr %ndl2, i64 0, i64 1
  %q2 = getelementptr [4 x i16], ptr %ndl2, i64 0, i64 2
  %q3 = getelementptr [4 x i16], ptr %ndl2, i64 0, i64 3
  store i16 120, ptr %q0, align 2 ; 'x'
  store i16 121, ptr %q1, align 2 ; 'y'
  store i16 122, ptr %q2, align 2 ; 'z'
  store i16 0, ptr %q3, align 2
  %fi1 = call i32 @lml_wstr_find_icase(ptr %hay, ptr %ndl1)
  %fi2 = call i32 @lml_wstr_find_icase(ptr %hay, ptr %ndl2)
  %m2a = icmp eq i32 %fi1, -1
  %m2b = icmp eq i32 %fi2, 135
  %m2ok = and i1 %m2a, %m2b
  %m2i = zext i1 %m2ok to i32
  call void @lml_test_record(ptr @t_core_m2, i32 %m2i)

  ; M4 + XR-5 regression: bounded slice parsers, i64 overflow, f64 subnormals/NaN/Inf, sci fmt
  %p_null = call i32 @lml_parse_i64_n(ptr null, i64 5, ptr %endp, ptr %iv)
  %p_zlen = call i32 @lml_parse_i64_n(ptr @d_i64_slice, i64 0, ptr %endp, ptr %iv)
  %p_part = call i32 @lml_parse_i64_n(ptr @d_i64_slice, i64 3, ptr %endp, ptr %iv)
  %iv_part = load i64, ptr %iv, align 8
  %ep_part = load ptr, ptr %endp, align 8
  %exp_ep = getelementptr i8, ptr @d_i64_slice, i64 3
  %p_imax = call i32 @lml_parse_i64(ptr @d_i64_max, ptr null, ptr %iv)
  %iv_max = load i64, ptr %iv, align 8
  %p_iovf = call i32 @lml_parse_i64(ptr @d_i64_ovf, ptr null, ptr %iv)
  %p_imin = call i32 @lml_parse_i64(ptr @d_i64_min, ptr null, ptr %iv)
  %iv_min = load i64, ptr %iv, align 8
  %p_iunf = call i32 @lml_parse_i64(ptr @d_i64_unf, ptr null, ptr %iv)
  %p_sub = call i32 @lml_parse_f64(ptr @d_f64_sub, ptr null, ptr %dv)
  %dv_sub = load double, ptr %dv, align 8
  %dv_sub_b = bitcast double %dv_sub to i64
  %p_nan = call i32 @lml_parse_f64_n(ptr @d_f64_nan, i64 5, ptr %endp, ptr %dv)
  %dv_nan = load double, ptr %dv, align 8
  %p_inf = call i32 @lml_parse_f64_n(ptr @d_f64_inf, i64 9, ptr %endp, ptr %dv)
  %dv_inf = load double, ptr %dv, align 8
  call void @lml_buf_init(ptr %fbuf)
  call void @lml_fmt_f64(ptr %fbuf, double 9.999000e+20, i32 2)
  %fdp = getelementptr %struct.LmlByteBuf, ptr %fbuf, i64 0, i32 0
  %fstr = load ptr, ptr %fdp, align 8
  %fsci_eq = call i32 @lml_str_eq(ptr %fstr, ptr @d_f64_sci_ex)
  call void @lml_buf_free(ptr %fbuf)
  %f1 = icmp eq i32 %p_null, 0
  %f2 = icmp eq i32 %p_zlen, 0
  %f3 = icmp eq i32 %p_part, 1
  %f4 = icmp eq i64 %iv_part, 123
  %f5 = icmp eq ptr %ep_part, %exp_ep
  %f6 = icmp eq i32 %p_imax, 1
  %f7 = icmp eq i64 %iv_max, 9223372036854775807
  %f8 = icmp eq i32 %p_iovf, 0
  %f9 = icmp eq i32 %p_imin, 1
  %f10 = icmp eq i64 %iv_min, -9223372036854775808
  %f11 = icmp eq i32 %p_iunf, 0
  %f12 = icmp eq i32 %p_sub, 1
  %f13 = icmp eq i64 %dv_sub_b, 1
  %f14 = icmp eq i32 %p_nan, 1
  %f15 = fcmp uno double %dv_nan, %dv_nan
  %f16 = icmp eq i32 %p_inf, 1
  %f17 = fcmp oeq double %dv_inf, 0x7FF0000000000000
  %f18 = icmp ne i32 %fsci_eq, 0
  %fa1 = and i1 %f1, %f2
  %fa2 = and i1 %f3, %f4
  %fa3 = and i1 %f5, %f6
  %fa4 = and i1 %f7, %f8
  %fa5 = and i1 %f9, %f10
  %fa6 = and i1 %f11, %f12
  %fa7 = and i1 %f13, %f14
  %fa8 = and i1 %f15, %f16
  %fa9 = and i1 %f17, %f18
  %fb1 = and i1 %fa1, %fa2
  %fb2 = and i1 %fa3, %fa4
  %fb3 = and i1 %fa5, %fa6
  %fb4 = and i1 %fa7, %fa8
  %fc1 = and i1 %fb1, %fb2
  %fc2 = and i1 %fb3, %fb4
  %fc3 = and i1 %fc1, %fc2
  %fok = and i1 %fc3, %fa9
  %foki = zext i1 %fok to i32
  call void @lml_test_record(ptr @t_core_m4, i32 %foki)

  ; M5 (rng bound 0) + L1 (buf_push_bytes n<0, arena non-pow2 & align>64, hash)
  call void @lml_rng_init_default(ptr %rng)
  %rb0 = call i32 @lml_rng_uniform_u32_bound(ptr %rng, i32 0)
  %rb1 = call i32 @lml_rng_uniform_u32_bound(ptr %rng, i32 1)
  call void @lml_buf_init(ptr %buf)
  %pb_neg = call i32 @lml_buf_push_bytes(ptr %buf, ptr @d_val, i32 -5)
  %pb_z = call i32 @lml_buf_push_bytes(ptr %buf, ptr @d_val, i32 0)
  call void @lml_buf_free(ptr %buf)
  call void @lml_arena_init(ptr %arena, i64 4096)
  %ar_bad = call ptr @lml_arena_alloc(ptr %arena, i64 32, i64 3)
  %ar_256 = call ptr @lml_arena_alloc(ptr %arena, i64 64, i64 256)
  %ar_256_i = ptrtoint ptr %ar_256 to i64
  %ar_rem = and i64 %ar_256_i, 255
  call void @lml_arena_free(ptr %arena)
  %h64 = call i64 @lml_murmur_hash64a(ptr @d_val, i64 3, i64 0)
  %r1 = icmp eq i32 %rb0, 0
  %r2 = icmp eq i32 %rb1, 0
  %r3 = icmp eq i32 %pb_neg, 0
  %r4 = icmp eq i32 %pb_z, 1
  %r5 = icmp eq ptr %ar_bad, null
  %r6 = icmp ne ptr %ar_256, null
  %r7 = icmp eq i64 %ar_rem, 0
  %r8 = icmp ne i64 %h64, 0
  %ra1 = and i1 %r1, %r2
  %ra2 = and i1 %r3, %r4
  %ra3 = and i1 %r5, %r6
  %ra4 = and i1 %r7, %r8
  %rb_a = and i1 %ra1, %ra2
  %rb_b = and i1 %ra3, %ra4
  %rok = and i1 %rb_a, %rb_b
  %roki = zext i1 %rok to i32
  call void @lml_test_record(ptr @t_core_m5l1, i32 %roki)

  %wl = call i32 @lml_utf8_to_utf16_buf(ptr @d_utf8_emoji, i32 6, ptr %wbuf, i32 16)
  %u8l = call i32 @lml_utf16_to_utf8_buf(ptr %wbuf, i32 %wl, ptr %u8out, i32 16)
  %rt_eq = call i32 @lml_str_eq(ptr %u8out, ptr @d_utf8_emoji)
  %cut_len = call i32 @lml_wstr_copy(ptr %wcut, i32 4, ptr %wbuf)
  %u1 = icmp eq i32 %wl, 4
  %u2 = icmp ne i32 %rt_eq, 0
  %u3 = icmp eq i32 %cut_len, 2
  %ua = and i1 %u1, %u2
  %uok = and i1 %ua, %u3
  %uoki = zext i1 %uok to i32
  call void @lml_test_record(ptr @t_core_utf, i32 %uoki)

  %ov2n = call i32 @lml_utf8_to_utf16_buf(ptr @d_u8_over2, i32 2, ptr %wbuf, i32 16)
  %ov2_0 = load i16, ptr %wbuf, align 2
  %sr3n = call i32 @lml_utf8_to_utf16_buf(ptr @d_u8_surr3, i32 3, ptr %wbuf, i32 16)
  %sr3_0 = load i16, ptr %wbuf, align 2
  %ov4n = call i32 @lml_utf8_to_utf16_buf(ptr @d_u8_over4, i32 4, ptr %wbuf, i32 16)
  %ov4_0 = load i16, ptr %wbuf, align 2
  %bo1 = icmp eq i16 %ov2_0, -3 ; 0xFFFD
  %bo2 = icmp eq i16 %sr3_0, -3 ; 0xFFFD
  %bo3 = icmp eq i16 %ov4_0, -3 ; 0xFFFD
  %boa = and i1 %bo1, %bo2
  %bok = and i1 %boa, %bo3
  %boki = zext i1 %bok to i32
  call void @lml_test_record(ptr @t_core_bad, i32 %boki)

  ; STD1-H1 regression: LmlByteBuf slab + mmap self-append (base & interior slice)
  call void @lml_buf_init(ptr %sbuf_h1)
  %h1_p0 = call i32 @lml_buf_push_cstr(ptr %sbuf_h1, ptr @d_abcd)
  %h1_dp = getelementptr %struct.LmlByteBuf, ptr %sbuf_h1, i64 0, i32 0
  %h1_lp = getelementptr %struct.LmlByteBuf, ptr %sbuf_h1, i64 0, i32 1
  br label %h1_dbl
h1_dbl:
  %h1_k = phi i32 [ 0, %fin_n1 ], [ %h1_k1, %h1_dbl_next ]
  %h1_ok_acc = phi i32 [ %h1_p0, %fin_n1 ], [ %h1_ok_n, %h1_dbl_next ]
  %h1_cur = load ptr, ptr %h1_dp, align 8
  %h1_len = load i32, ptr %h1_lp, align 4
  %h1_odd = and i32 %h1_k, 1
  %h1_use_b = icmp ne i32 %h1_odd, 0
  br i1 %h1_use_b, label %h1_do_bytes, label %h1_do_cstr
h1_do_cstr:
  %h1_rc = call i32 @lml_buf_push_cstr(ptr %sbuf_h1, ptr %h1_cur)
  br label %h1_dbl_next
h1_do_bytes:
  %h1_rb = call i32 @lml_buf_push_bytes(ptr %sbuf_h1, ptr %h1_cur, i32 %h1_len)
  br label %h1_dbl_next
h1_dbl_next:
  %h1_r = phi i32 [ %h1_rc, %h1_do_cstr ], [ %h1_rb, %h1_do_bytes ]
  %h1_ok_n = and i32 %h1_ok_acc, %h1_r
  %h1_k1 = add i32 %h1_k, 1
  %h1_more = icmp slt i32 %h1_k1, 12
  br i1 %h1_more, label %h1_dbl, label %h1_interior
h1_interior:
  ; Length is now 4 * 2^12 = 16384 (mmap-backed). Append interior slice [data+2, +10000) triggering mremap.
  %h1_base1 = load ptr, ptr %h1_dp, align 8
  %h1_slice = getelementptr i8, ptr %h1_base1, i64 2
  %h1_ri = call i32 @lml_buf_push_bytes(ptr %sbuf_h1, ptr %h1_slice, i32 10000)
  %h1_fin_data = load ptr, ptr %h1_dp, align 8
  %h1_fin_len = load i32, ptr %h1_lp, align 4
  %h1_len_ok = icmp eq i32 %h1_fin_len, 26384
  br i1 %h1_len_ok, label %h1_chk_loop, label %h1_rec
h1_chk_loop:
  %h1_idx = phi i32 [ 0, %h1_interior ], [ %h1_idx1, %h1_chk_step ]
  %h1_bad = phi i32 [ 0, %h1_interior ], [ %h1_bad1, %h1_chk_step ]
  %h1_done = icmp sge i32 %h1_idx, 26384
  br i1 %h1_done, label %h1_rec, label %h1_chk_step
h1_chk_step:
  %h1_i64 = zext i32 %h1_idx to i64
  %h1_cp = getelementptr i8, ptr %h1_fin_data, i64 %h1_i64
  %h1_got = load i8, ptr %h1_cp, align 1
  %h1_in_tail = icmp sge i32 %h1_idx, 16384
  %h1_sh = select i1 %h1_in_tail, i32 2, i32 0
  %h1_adj = add i32 %h1_idx, %h1_sh
  %h1_mod = and i32 %h1_adj, 3
  %h1_exp32 = add i32 %h1_mod, 65 ; 'A'..'D'
  %h1_exp = trunc i32 %h1_exp32 to i8
  %h1_mis = icmp ne i8 %h1_got, %h1_exp
  %h1_misi = zext i1 %h1_mis to i32
  %h1_bad1 = or i32 %h1_bad, %h1_misi
  %h1_idx1 = add i32 %h1_idx, 1
  br label %h1_chk_loop
h1_rec:
  %h1_mism = phi i32 [ 1, %h1_interior ], [ %h1_bad, %h1_chk_loop ]
  call void @lml_buf_free(ptr %sbuf_h1)
  %h1_c1 = icmp ne i32 %h1_ok_n, 0
  %h1_c2 = icmp ne i32 %h1_ri, 0
  %h1_c3 = icmp eq i32 %h1_mism, 0
  %h1_ca = and i1 %h1_c1, %h1_c2
  %h1_ok = and i1 %h1_ca, %h1_c3
  %h1_oki = zext i1 %h1_ok to i32
  call void @lml_test_record(ptr @t_core_self, i32 %h1_oki)

  ; STD1-M1 + STD1-M5 + STD1-L3 regressions: null-pointer safe returns, wstr_from_u32(cap=1), fmt_f64 [1e12, 2^64)
  %g_u8w = call i32 @lml_utf8_to_utf16_buf(ptr @d_val, i32 3, ptr null, i32 16)
  %g_wu8 = call i32 @lml_utf16_to_utf8_buf(ptr %wbuf, i32 4, ptr null, i32 16)
  %g_sa = call i32 @lml_str_append(ptr null, i32 16, ptr @d_val)
  %g_wa = call i32 @lml_wstr_append(ptr null, i32 16, ptr %wbuf)
  %g_wac = call i32 @lml_wstr_append_ch(ptr null, i32 16, i16 65)
  %g_tl1 = call i32 @lml_wstr_tolower_buf(ptr null, i32 4, ptr %wbuf, i32 16)
  %g_tl2 = call i32 @lml_wstr_tolower_buf(ptr %wbuf, i32 4, ptr null, i32 16)
  %g_fi1 = call i32 @lml_wstr_find_icase(ptr null, ptr null)
  %g_fi2 = call i32 @lml_wstr_find_icase(ptr %wbuf, ptr null)
  %g_fi3 = call i32 @lml_wstr_find_icase(ptr null, ptr %wbuf)
  store i16 99, ptr %w1_l3, align 2
  %g_u32_1 = call i32 @lml_wstr_from_u32(ptr %w1_l3, i32 1, i32 12345)
  %g_w1_c0 = load i16, ptr %w1_l3, align 2
  %g_u32_n = call i32 @lml_wstr_from_u32(ptr null, i32 8, i32 123)
  call void @lml_buf_init(ptr %fbuf_l3)
  call void @lml_fmt_f64(ptr %fbuf_l3, double 1000000000000.0, i32 2)
  %fl3_p = getelementptr %struct.LmlByteBuf, ptr %fbuf_l3, i64 0, i32 0
  %fl3_s1 = load ptr, ptr %fl3_p, align 8
  %g_f1 = call i32 @lml_str_eq(ptr %fl3_s1, ptr @d_f64_e12_ex)
  call void @lml_buf_free(ptr %fbuf_l3)
  call void @lml_buf_init(ptr %fbuf_l3)
  call void @lml_fmt_f64(ptr %fbuf_l3, double 1000000000000.5, i32 1)
  %fl3_s2 = load ptr, ptr %fl3_p, align 8
  %g_f2 = call i32 @lml_str_eq(ptr %fl3_s2, ptr @d_f64_e12h_ex)
  call void @lml_buf_free(ptr %fbuf_l3)
  %gc1 = icmp eq i32 %g_u8w, 0
  %gc2 = icmp eq i32 %g_wu8, 0
  %gc3 = icmp eq i32 %g_sa, 0
  %gc4 = icmp eq i32 %g_wa, 0
  %gc5 = icmp eq i32 %g_wac, 0
  %gc6 = icmp eq i32 %g_tl1, 0
  %gc7 = icmp eq i32 %g_tl2, 0
  %gc8 = icmp eq i32 %g_fi1, -1
  %gc9 = icmp eq i32 %g_fi2, -1
  %gc10 = icmp eq i32 %g_fi3, -1
  %gc11 = icmp eq i32 %g_u32_1, 0
  %gc12 = icmp eq i16 %g_w1_c0, 0
  %gc13 = icmp eq i32 %g_u32_n, 0
  %gc14 = icmp ne i32 %g_f1, 0
  %gc15 = icmp ne i32 %g_f2, 0
  %ga1 = and i1 %gc1, %gc2
  %ga2 = and i1 %gc3, %gc4
  %ga3 = and i1 %gc5, %gc6
  %ga4 = and i1 %gc7, %gc8
  %ga5 = and i1 %gc9, %gc10
  %ga6 = and i1 %gc11, %gc12
  %ga7 = and i1 %gc13, %gc14
  %gb1 = and i1 %ga1, %ga2
  %gb2 = and i1 %ga3, %ga4
  %gb3 = and i1 %ga5, %ga6
  %gb4 = and i1 %ga7, %gc15
  %gd1 = and i1 %gb1, %gb2
  %gd2 = and i1 %gb3, %gb4
  %gok = and i1 %gd1, %gd2
  %goki = zext i1 %gok to i32
  call void @lml_test_record(ptr @t_core_grd, i32 %goki)
  ret void
}

define internal void @test_json() minsize optsize nounwind {
entry:
  %buf = alloca %struct.LmlByteBuf, align 8
  %jc = alloca %struct.LmlJsonCursor, align 8
  %kbuf = alloca %struct.LmlByteBuf, align 8
  %sbuf = alloca %struct.LmlByteBuf, align 8
  %bval = alloca i32, align 4
  %ival = alloca i64, align 8

  call void @lml_buf_init(ptr %buf)
  %er = call i32 @lml_json_append_escaped_string(ptr %buf, ptr @d_jesc_in, i32 7)
  %bp = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 0
  %bs = load ptr, ptr %bp, align 8
  %eeq = call i32 @lml_str_eq(ptr %bs, ptr @d_jesc_ex)
  call void @lml_test_record(ptr @t_json_esc, i32 %eeq)
  call void @lml_buf_free(ptr %buf)

  call void @lml_buf_init(ptr %kbuf)
  call void @lml_buf_init(ptr %sbuf)
  %jlen = call i32 @lml_str_len(ptr @d_jprs)
  call void @lml_json_init(ptr %jc, ptr @d_jprs, i32 %jlen)
  %o0 = call i32 @lml_json_expect_char(ptr %jc, i32 123)
  %o1 = call i32 @lml_json_parse_string(ptr %jc, ptr %kbuf)
  %o2 = call i32 @lml_json_expect_char(ptr %jc, i32 58)
  %o3 = call i32 @lml_json_parse_string(ptr %jc, ptr %sbuf)
  %o4 = call i32 @lml_json_expect_char(ptr %jc, i32 44)
  %o5 = call i32 @lml_json_parse_string(ptr %jc, ptr %kbuf)
  %o6 = call i32 @lml_json_expect_char(ptr %jc, i32 58)
  %o7 = call i32 @lml_json_parse_bool(ptr %jc, ptr %bval)
  %o8 = call i32 @lml_json_expect_char(ptr %jc, i32 44)
  %o9 = call i32 @lml_json_parse_string(ptr %jc, ptr %kbuf)
  %o10 = call i32 @lml_json_expect_char(ptr %jc, i32 58)
  %o11 = call i32 @lml_json_parse_i64(ptr %jc, ptr %ival)
  %o12 = call i32 @lml_json_expect_char(ptr %jc, i32 44)
  %o13 = call i32 @lml_json_parse_string(ptr %jc, ptr %kbuf)
  %o14 = call i32 @lml_json_expect_char(ptr %jc, i32 58)
  %o15 = call i32 @lml_json_skip_value(ptr %jc, i32 0)
  %o16 = call i32 @lml_json_expect_char(ptr %jc, i32 125)

  %sdp = getelementptr %struct.LmlByteBuf, ptr %sbuf, i64 0, i32 0
  %sstr = load ptr, ptr %sdp, align 8
  %seq = call i32 @lml_str_eq(ptr %sstr, ptr @d_jstr_ex)
  %bv = load i32, ptr %bval, align 4
  %iv = load i64, ptr %ival, align 8
  %c1 = icmp ne i32 %o0, 0
  %c2 = icmp ne i32 %o3, 0
  %c3 = icmp ne i32 %o7, 0
  %c4 = icmp ne i32 %o11, 0
  %c5 = icmp ne i32 %o15, 0
  %c6 = icmp ne i32 %o16, 0
  %c7 = icmp ne i32 %seq, 0
  %c8 = icmp eq i32 %bv, 1
  %c9 = icmp eq i64 %iv, -12345
  %a1 = and i1 %c1, %c2
  %a2 = and i1 %c3, %c4
  %a3 = and i1 %c5, %c6
  %a4 = and i1 %c7, %c8
  %b1 = and i1 %a1, %a2
  %b2 = and i1 %a3, %a4
  %b3 = and i1 %b1, %b2
  %ok = and i1 %b3, %c9
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_json_prs, i32 %oki)
  call void @lml_buf_free(ptr %kbuf)
  call void @lml_buf_free(ptr %sbuf)

  call void @lml_buf_init(ptr %sbuf)
  call void @lml_json_init(ptr %jc, ptr @d_jlsr_in, i32 15)
  %ls_ok = call i32 @lml_json_parse_string(ptr %jc, ptr %sbuf)
  %ls_str = load ptr, ptr %sdp, align 8
  %ls_eq = call i32 @lml_str_eq(ptr %ls_str, ptr @d_jlsr_ex)
  %ls_both = and i32 %ls_ok, %ls_eq
  call void @lml_test_record(ptr @t_json_lsr, i32 %ls_both)
  call void @lml_buf_free(ptr %sbuf)

  ; M6 regression: match_lit cursor preservation, raw controls, strict numbers, i64 overflow/leading-0
  %pos_p = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 2
  call void @lml_json_init(ptr %jc, ptr @d_j_trux, i32 4)
  %ml_r = call i32 @lml_json_match_lit(ptr %jc, ptr @d_j_true)
  %ml_pos = load i32, ptr %pos_p, align 4
  call void @lml_json_init(ptr %jc, ptr @d_j_ctrl_lf, i32 5)
  %ct_lf = call i32 @lml_json_parse_string(ptr %jc, ptr null)
  call void @lml_json_init(ptr %jc, ptr @d_j_ctrl_nul, i32 5)
  %ct_nul = call i32 @lml_json_parse_string(ptr %jc, ptr null)
  call void @lml_json_init(ptr %jc, ptr @d_j_badnum1, i32 9)
  %bn1 = call i32 @lml_json_skip_value(ptr %jc, i32 0)
  call void @lml_json_init(ptr %jc, ptr @d_j_badnum2, i32 2)
  %bn2 = call i32 @lml_json_skip_value(ptr %jc, i32 0)
  call void @lml_json_init(ptr %jc, ptr @d_j_badnum3, i32 2)
  %bn3 = call i32 @lml_json_skip_value(ptr %jc, i32 0)
  call void @lml_json_init(ptr %jc, ptr @d_j_ovf_i64, i32 20)
  %ji_ovf = call i32 @lml_json_parse_i64(ptr %jc, ptr %ival)
  call void @lml_json_init(ptr %jc, ptr @d_j_badnum2, i32 2)
  %ji_lz = call i32 @lml_json_parse_i64(ptr %jc, ptr %ival)
  call void @lml_json_init(ptr %jc, ptr @d_j_goodnum, i32 7)
  %gn_ok = call i32 @lml_json_skip_value(ptr %jc, i32 0)
  %m6_1 = icmp eq i32 %ml_r, 0
  %m6_2 = icmp eq i32 %ml_pos, 0
  %m6_3 = icmp eq i32 %ct_lf, 0
  %m6_4 = icmp eq i32 %ct_nul, 0
  %m6_5 = icmp eq i32 %bn1, 0
  %m6_6 = icmp eq i32 %bn2, 0
  %m6_7 = icmp eq i32 %bn3, 0
  %m6_8 = icmp eq i32 %ji_ovf, 0
  %m6_9 = icmp eq i32 %ji_lz, 0
  %m6_10 = icmp eq i32 %gn_ok, 1
  %q1 = and i1 %m6_1, %m6_2
  %q2 = and i1 %m6_3, %m6_4
  %q3 = and i1 %m6_5, %m6_6
  %q4 = and i1 %m6_7, %m6_8
  %q5 = and i1 %m6_9, %m6_10
  %qa = and i1 %q1, %q2
  %qb = and i1 %q3, %q4
  %qc = and i1 %qa, %qb
  %m6ok = and i1 %qc, %q5
  %m6i = zext i1 %m6ok to i32
  call void @lml_test_record(ptr @t_json_m6, i32 %m6i)
  ret void
}

define internal void @test_fs() minsize optsize nounwind {
entry:
  %cfg = alloca [1024 x i8], align 1
  %run = alloca [1024 x i8], align 1
  %exe = alloca [1024 x i8], align 1
  %exe_sm = alloca [16 x i8], align 1
  %exe_ex = alloca [1024 x i8], align 1
  %base = alloca [1024 x i8], align 1
  %dir = alloca [1024 x i8], align 1
  %fa = alloca [1024 x i8], align 1
  %fb = alloca [1024 x i8], align 1
  %fs = alloca [1024 x i8], align 1
  %sbuf = alloca [16 x i8], align 8
  %rbuf = alloca %struct.LmlByteBuf, align 8
  %rbuf2 = alloca %struct.LmlByteBuf, align 8
  %rbuf3 = alloca %struct.LmlByteBuf, align 8
  %err = alloca i32, align 4

  %rc = call i32 @lml_fs_user_config_dir(ptr %cfg, i32 1024)
  %rr = call i32 @lml_fs_user_runtime_dir(ptr %run, i32 1024)
  %re = call i32 @lml_fs_exe_path(ptr %exe, i32 1024)
  %ex_e = call i32 @lml_fs_exists(ptr %exe)
  %d1 = icmp ne i32 %rc, 0
  %d2 = icmp ne i32 %rr, 0
  %d3 = icmp ne i32 %re, 0
  %d4 = icmp ne i32 %ex_e, 0
  %da = and i1 %d1, %d2
  %db = and i1 %d3, %d4
  %dok = and i1 %da, %db
  %doki = zext i1 %dok to i32
  call void @lml_test_record(ptr @t_fs_dirs, i32 %doki)

  ; STD1-M2 regression: lml_fs_exe_path rejects small / exact-without-NUL caps cleanly
  store i8 88, ptr %exe_sm, align 1
  %re_sm = call i32 @lml_fs_exe_path(ptr %exe_sm, i32 4)
  %sm_c0 = load i8, ptr %exe_sm, align 1
  %re_c1 = call i32 @lml_fs_exe_path(ptr %exe_sm, i32 1)
  %re_nl = call i32 @lml_fs_exe_path(ptr null, i32 1024)
  %ex_len = call i32 @lml_str_len(ptr %exe)
  store i8 89, ptr %exe_ex, align 1
  %re_exact_no = call i32 @lml_fs_exe_path(ptr %exe_ex, i32 %ex_len)
  %ex_no_c0 = load i8, ptr %exe_ex, align 1
  %ex_cap_ok = add i32 %ex_len, 1
  %re_exact_ok = call i32 @lml_fs_exe_path(ptr %exe_ex, i32 %ex_cap_ok)
  %ex_match = call i32 @lml_str_eq(ptr %exe_ex, ptr %exe)
  %m2_1 = icmp eq i32 %re_sm, 0
  %m2_2 = icmp eq i8 %sm_c0, 0
  %m2_3 = icmp eq i32 %re_c1, 0
  %m2_4 = icmp eq i32 %re_nl, 0
  %m2_5 = icmp eq i32 %re_exact_no, 0
  %m2_6 = icmp eq i8 %ex_no_c0, 0
  %m2_7 = icmp ne i32 %re_exact_ok, 0
  %m2_8 = icmp ne i32 %ex_match, 0
  %m2a = and i1 %m2_1, %m2_2
  %m2b = and i1 %m2_3, %m2_4
  %m2c = and i1 %m2_5, %m2_6
  %m2d = and i1 %m2_7, %m2_8
  %m2e = and i1 %m2a, %m2b
  %m2f = and i1 %m2c, %m2d
  %m2ok = and i1 %m2e, %m2f
  %m2oki = zext i1 %m2ok to i32
  call void @lml_test_record(ptr @t_fs_exe, i32 %m2oki)

  %b0 = call i32 @lml_str_copy(ptr %base, i32 1024, ptr %run)
  %b1 = call i32 @lml_str_append(ptr %base, i32 1024, ptr @d_fs_base)
  %c1 = call i32 @lml_str_copy(ptr %dir, i32 1024, ptr %run)
  %c2 = call i32 @lml_str_append(ptr %dir, i32 1024, ptr @d_fs_sub)
  %mk = call i32 @lml_fs_mkdir_p(ptr %dir, i32 448)
  %isd = call i32 @lml_fs_is_dir(ptr %dir)

  %ca1 = call i32 @lml_str_copy(ptr %fa, i32 1024, ptr %dir)
  %ca2 = call i32 @lml_str_append(ptr %fa, i32 1024, ptr @d_fs_fa)
  %cb1 = call i32 @lml_str_copy(ptr %fb, i32 1024, ptr %dir)
  %cb2 = call i32 @lml_str_append(ptr %fb, i32 1024, ptr @d_fs_fb)
  %cs1 = call i32 @lml_str_copy(ptr %fs, i32 1024, ptr %dir)
  %cs2 = call i32 @lml_str_append(ptr %fs, i32 1024, ptr @d_fs_fs)

  %w1 = call i32 @lml_fs_write_file_atomic(ptr %fa, ptr @d_fs_p1, i32 13, i32 384, ptr %err)
  %e1 = load i32, ptr %err, align 4
  %exa = call i32 @lml_fs_exists(ptr %fa)
  %da0 = call i32 @lml_fs_is_dir(ptr %fa)

  call void @lml_buf_init(ptr %rbuf)
  %rd1 = call i32 @lml_fs_read_file(ptr %fa, ptr %rbuf, i32 64, ptr %err)
  %rp1 = getelementptr %struct.LmlByteBuf, ptr %rbuf, i64 0, i32 0
  %rs1 = load ptr, ptr %rp1, align 8
  %eq1 = call i32 @lml_str_eq(ptr %rs1, ptr @d_fs_p1)
  call void @lml_buf_free(ptr %rbuf)

  ; Verify max_bytes cap rejects oversized reads with non-zero error
  call void @lml_buf_init(ptr %rbuf2)
  %rd_cap = call i32 @lml_fs_read_file(ptr %fa, ptr %rbuf2, i32 4, ptr %err)
  %ecap = load i32, ptr %err, align 4
  call void @lml_buf_free(ptr %rbuf2)

  ; Atomic overwrite + rename + remove
  %w2 = call i32 @lml_fs_write_file_atomic(ptr %fa, ptr @d_fs_p2, i32 2, i32 384, ptr null)
  %rn = call i32 @lml_fs_rename(ptr %fa, ptr %fb)
  %exa2 = call i32 @lml_fs_exists(ptr %fa)
  %exb = call i32 @lml_fs_exists(ptr %fb)

  call void @lml_buf_init(ptr %rbuf3)
  %rd2 = call i32 @lml_fs_read_file(ptr %fb, ptr %rbuf3, i32 64, ptr null)
  %rp3 = getelementptr %struct.LmlByteBuf, ptr %rbuf3, i64 0, i32 0
  %rs3 = load ptr, ptr %rp3, align 8
  %eq2 = call i32 @lml_str_eq(ptr %rs3, ptr @d_fs_p2)
  call void @lml_buf_free(ptr %rbuf3)

  %rm = call i32 @lml_fs_remove(ptr %fb)
  %exb2 = call i32 @lml_fs_exists(ptr %fb)

  %k1 = icmp ne i32 %mk, 0
  %k2 = icmp ne i32 %isd, 0
  %k3 = icmp ne i32 %w1, 0
  %k4 = icmp eq i32 %e1, 0
  %k5 = icmp ne i32 %exa, 0
  %k6 = icmp eq i32 %da0, 0
  %k7 = icmp ne i32 %rd1, 0
  %k8 = icmp ne i32 %eq1, 0
  %k9 = icmp eq i32 %rd_cap, 0
  %k10 = icmp ne i32 %ecap, 0
  %k11 = icmp ne i32 %w2, 0
  %k12 = icmp ne i32 %rn, 0
  %k13 = icmp eq i32 %exa2, 0
  %k14 = icmp ne i32 %exb, 0
  %k15 = icmp ne i32 %rd2, 0
  %k16 = icmp ne i32 %eq2, 0
  %k17 = icmp ne i32 %rm, 0
  %k18 = icmp eq i32 %exb2, 0

  %g1 = and i1 %k1, %k2
  %g2 = and i1 %k3, %k4
  %g3 = and i1 %k5, %k6
  %g4 = and i1 %k7, %k8
  %g5 = and i1 %k9, %k10
  %g6 = and i1 %k11, %k12
  %g7 = and i1 %k13, %k14
  %g8 = and i1 %k15, %k16
  %g9 = and i1 %k17, %k18
  %h1 = and i1 %g1, %g2
  %h2 = and i1 %g3, %g4
  %h3 = and i1 %g5, %g6
  %h4 = and i1 %g7, %g8
  %i1 = and i1 %h1, %h2
  %i2 = and i1 %h3, %h4
  %i3 = and i1 %i1, %i2
  %fok = and i1 %i3, %g9
  %foki = zext i1 %fok to i32
  call void @lml_test_record(ptr @t_fs_io, i32 %foki)

  ; XR-6 + M7 + H1 cross-platform streaming FD API + atomic write bad-arg preservation
  %bad_fl = call i64 @lml_fs_open(ptr %fs, i32 999, i32 0)
  %fdw = call i64 @lml_fs_open(ptr %fs, i32 1, i32 0)
  %nw = call i64 @lml_fs_write(i64 %fdw, ptr @d_fs_digits, i64 10)
  %cw = call i32 @lml_fs_close(i64 %fdw)
  %fdr = call i64 @lml_fs_open(ptr %fs, i32 0, i32 0)
  %bad_wh = call i64 @lml_fs_seek(i64 %fdr, i64 0, i32 99)
  %sk = call i64 @lml_fs_seek(i64 %fdr, i64 4, i32 0)
  %nr = call i64 @lml_fs_read(i64 %fdr, ptr %sbuf, i64 6)
  %cr = call i32 @lml_fs_close(i64 %fdr)
  ; Failed atomic write (null data with len > 0) must fail & keep existing file intact
  %w_bad = call i32 @lml_fs_write_file_atomic(ptr %fs, ptr null, i32 10, i32 384, ptr %err)
  %e_bad = load i32, ptr %err, align 4
  %still_ex = call i32 @lml_fs_exists(ptr %fs)
  %rm_s = call i32 @lml_fs_remove(ptr %fs)
  ; L1 cleanup: remove temp directories lml_fs_test/sub and lml_fs_test
  %rm_sub = call i32 @lml_fs_remove(ptr %dir)
  %rm_base = call i32 @lml_fs_remove(ptr %base)
  %sb0 = load i8, ptr %sbuf, align 1
  %sp5 = getelementptr [16 x i8], ptr %sbuf, i64 0, i64 5
  %sb5 = load i8, ptr %sp5, align 1
  %st1 = icmp eq i64 %bad_fl, -22
  %st2 = icmp sge i64 %fdw, 0
  %st3 = icmp eq i64 %nw, 10
  %st4 = icmp eq i32 %cw, 0
  %st5 = icmp sge i64 %fdr, 0
  %st6 = icmp eq i64 %bad_wh, -22
  %st7 = icmp eq i64 %sk, 4
  %st8 = icmp eq i64 %nr, 6
  %st9 = icmp eq i32 %cr, 0
  %st10 = icmp eq i8 %sb0, 52 ; '4'
  %st11 = icmp eq i8 %sb5, 57 ; '9'
  %st12 = icmp eq i32 %w_bad, 0
  %st13 = icmp ne i32 %e_bad, 0
  %st14 = icmp ne i32 %still_ex, 0
  %st15 = icmp ne i32 %rm_s, 0
  %st16 = icmp ne i32 %rm_sub, 0
  %st17 = icmp ne i32 %rm_base, 0
  %sa1 = and i1 %st1, %st2
  %sa2 = and i1 %st3, %st4
  %sa3 = and i1 %st5, %st6
  %sa4 = and i1 %st7, %st8
  %sa5 = and i1 %st9, %st10
  %sa6 = and i1 %st11, %st12
  %sa7 = and i1 %st13, %st14
  %sa8 = and i1 %st15, %st16
  %sb_1 = and i1 %sa1, %sa2
  %sb_2 = and i1 %sa3, %sa4
  %sb_3 = and i1 %sa5, %sa6
  %sb_4 = and i1 %sa7, %sa8
  %sc_1 = and i1 %sb_1, %sb_2
  %sc_2 = and i1 %sb_3, %sb_4
  %sc_3 = and i1 %sc_1, %sc_2
  %stok = and i1 %sc_3, %st17
  %stoki = zext i1 %stok to i32
  call void @lml_test_record(ptr @t_fs_stream, i32 %stoki)
  ret void
}

define dso_local i32 @std_test_run() minsize optsize nounwind {
entry:
  call void @lml_test_reset()
  call void @test_core()
  call void @test_json()
  call void @test_fs()
  call void @test_math_compress_all()
  call void @test_std_platform_extra()
  %rc = call i32 @lml_test_finish()
  ret i32 %rc
}
