; tests/test_std.ll -- Cross-platform unit tests for
; lml-pkg/lml-std packages (core, json, fs, test), plus platform
; hook @test_std_platform_extra (tests/test_win.ll, tests/test_linux.ll, or tests/test_macos.ll).

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlJsonCursor = type { ptr, i32, i32 }
%struct.LmlArena = type { ptr, ptr, i64, i64 }
%struct.LmlRng = type { i64, i64 }

; lml/test
declare void @test_core_math()
declare void @test_collections()
declare void @test_streams()
declare void @test_values()
declare void @test_command()
declare void @test_file_ops(ptr, ptr, ptr)
declare void @test_missing_metadata(ptr)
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
declare i32 @lml_floor_f32_to_i32_saturating(float)
declare i32 @lml_ceil_f32_to_i32_saturating(float)
declare i32 @lml_round_f32_to_i32_saturating(float)
declare i64 @lml_pack_win32_point(i32, i32)
declare i32 @lml_str_len(ptr)
declare i32 @lml_str_eq(ptr, ptr)
declare i32 @lml_str_eq_ascii_icase(ptr, ptr)
declare i32 @lml_str_starts_with(ptr, ptr)
declare i32 @lml_str_ends_with(ptr, ptr)
declare i32 @lml_str_find(ptr, ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)
declare i32 @lml_str_append(ptr, i32, ptr)
declare void @lml_str_trim_inplace(ptr)
declare i32 @lml_wstr_copy(ptr, i32, ptr)
declare i32 @lml_wstr_append(ptr, i32, ptr)
declare i32 @lml_wstr_append_ch(ptr, i32, i16)
declare i32 @lml_wstr_format_u32_dec(ptr, i32, i32)
declare i32 @lml_wstr_lower_bmp_into(ptr, i32, ptr, i32)
declare i32 @lml_wstr_find_bmp_icase(ptr, ptr)
declare i32 @lml_utf8_to_utf16_buf(ptr, i32, ptr, i32)
declare i32 @lml_utf16_to_utf8_buf(ptr, i32, ptr, i32)
declare i32 @lml_parse_i64(ptr, ptr, ptr)
declare i32 @lml_parse_i64_slice(ptr, i64, ptr, ptr)
declare i32 @lml_parse_f64(ptr, ptr, ptr)
declare i32 @lml_parse_f64_slice(ptr, i64, ptr, ptr)
declare void @lml_fmt_f64(ptr, double, i32)
declare void @lml_fmt_f64_general(ptr, double, i32)
declare void @lml_rng_init_default(ptr)
declare i32 @lml_rng_uniform_u32_below(ptr, i32)
declare void @lml_arena_init(ptr, i64)
declare ptr @lml_arena_alloc(ptr, i64, i64)
declare void @lml_arena_free(ptr)
declare i64 @lml_murmur_hash64a(ptr, i64, i64)

; lml/json
declare i32 @lml_json_append_escaped_string(ptr, ptr, i32)
declare void @lml_json_init(ptr, ptr, i32)
declare i32 @lml_json_consume_if_byte(ptr, i32)
declare i32 @lml_json_match_literal(ptr, ptr)
declare i32 @lml_json_parse_string_append_to_buf(ptr, ptr)
declare i32 @lml_json_parse_bool(ptr, ptr)
declare i32 @lml_json_parse_i64(ptr, ptr)
declare i32 @lml_json_skip_value(ptr, i32)

; lml/fs
declare i32 @lml_fs_exists(ptr)
declare i32 @lml_fs_is_dir(ptr)
declare i32 @lml_fs_mkdir_p(ptr, i32)
declare i32 @lml_fs_remove(ptr)
declare i32 @lml_fs_rename(ptr, ptr)
declare i32 @lml_fs_read_file_append_to_buf(ptr, ptr, i32, ptr)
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
@t_find_repeat = private unnamed_addr constant [32 x i8] c"core/repeated prefix and period\00", align 1
@d_find_period = private unnamed_addr constant [19 x i8] c"aaaaaaaabaaaaaaaab\00", align 1
@d_find_late = private unnamed_addr constant [98 x i8] c"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaacaaaaaaabaaaaaaaabaaaaaaaab\00", align 1
@t_core_m2 = private unnamed_addr constant [21 x i8] c"core/m2_wstr_icase_n\00", align 1
@t_general = private constant [32 x i8] c"core/general significant digits\00"
@d_general = private constant [12 x i8] c"12,1.23e-05\00"
@d_comma = private constant [2 x i8] c",\00"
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

@std_temp = global [1024 x i8] zeroinitializer, align 8
@d_fs_base = private constant [10 x i8] c"/lml-std-\00"
@d_fs_sub = private constant [5 x i8] c"/sub\00"
@d_fs_fa = private unnamed_addr constant [7 x i8] c"/a.txt\00", align 1
@d_fs_fb = private unnamed_addr constant [7 x i8] c"/b.txt\00", align 1
@d_fs_fs = private unnamed_addr constant [7 x i8] c"/s.bin\00", align 1
@d_fs_p1 = private unnamed_addr constant [14 x i8] c"hello atomic!\00", align 1
@d_fs_p2 = private unnamed_addr constant [3 x i8] c"v2\00", align 1
@d_fs_digits = private unnamed_addr constant [11 x i8] c"0123456789\00", align 1

define internal void @test_core() nounwind {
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

  %fl1 = call i32 @lml_floor_f32_to_i32_saturating(float -1.5)
  %cl1 = call i32 @lml_ceil_f32_to_i32_saturating(float 1.25)
  %rd1 = call i32 @lml_round_f32_to_i32_saturating(float 2.5)
  %ic1 = call i32 @lml_iclamp(i32 50, i32 0, i32 10)
  %pk = call i64 @lml_pack_win32_point(i32 -1, i32 2)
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
  %r_nan1 = call i32 @lml_floor_f32_to_i32_saturating(float %fnan)
  %r_nan2 = call i32 @lml_ceil_f32_to_i32_saturating(float %fnan)
  %r_nan3 = call i32 @lml_round_f32_to_i32_saturating(float %fnan)
  %r_inf = call i32 @lml_floor_f32_to_i32_saturating(float %finf)
  %r_ninf = call i32 @lml_ceil_f32_to_i32_saturating(float %fninf)
  %r_499 = call i32 @lml_round_f32_to_i32_saturating(float %f499)
  %r_n499 = call i32 @lml_round_f32_to_i32_saturating(float %fn499)
  %r_odd = call i32 @lml_round_f32_to_i32_saturating(float 8388609.0)
  %r_nodd = call i32 @lml_round_f32_to_i32_saturating(float -8388609.0)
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
  %s2 = call i32 @lml_str_eq_ascii_icase(ptr %sbuf, ptr @d_hello_lo)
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

  ; M2 regression: arbitrary-length wstr_find_bmp_icase (> 127 UTF-16 units)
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
  %fi1 = call i32 @lml_wstr_find_bmp_icase(ptr %hay, ptr %ndl1)
  %fi2 = call i32 @lml_wstr_find_bmp_icase(ptr %hay, ptr %ndl2)
  %m2a = icmp eq i32 %fi1, -1
  %m2b = icmp eq i32 %fi2, 135
  %m2ok = and i1 %m2a, %m2b
  %m2i = zext i1 %m2ok to i32
  call void @lml_test_record(ptr @t_core_m2, i32 %m2i)

  ; The first right-half match has a different leading byte. A shift
  ; by one period reuses its suffix and finds the match at byte 79.
  %late = call i32 @lml_str_find(ptr @d_find_late, ptr @d_find_period)
  %late_ok = icmp eq i32 %late, 79
  ; Reuse the long UTF-16 fixture with a folded match at the last 'a' run.
  store i16 120, ptr %n127, align 2
  %wide_late = call i32 @lml_wstr_find_bmp_icase(ptr %hay, ptr %ndl1)
  %wide_ok = icmp eq i32 %wide_late, 8
  %repeat_ok = and i1 %late_ok, %wide_ok
  %repeat_pass = zext i1 %repeat_ok to i32
  call void @lml_test_record(ptr @t_find_repeat, i32 %repeat_pass)

  ; M4 + XR-5 regression: bounded slice parsers, i64 overflow, f64 subnormals/NaN/Inf, sci fmt
  %p_null = call i32 @lml_parse_i64_slice(ptr null, i64 5, ptr %endp, ptr %iv)
  %p_zlen = call i32 @lml_parse_i64_slice(ptr @d_i64_slice, i64 0, ptr %endp, ptr %iv)
  %p_part = call i32 @lml_parse_i64_slice(ptr @d_i64_slice, i64 3, ptr %endp, ptr %iv)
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
  %p_nan = call i32 @lml_parse_f64_slice(ptr @d_f64_nan, i64 5, ptr %endp, ptr %dv)
  %dv_nan = load double, ptr %dv, align 8
  %p_inf = call i32 @lml_parse_f64_slice(ptr @d_f64_inf, i64 9, ptr %endp, ptr %dv)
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
  %f17 = fcmp oeq double %dv_inf, f0x7FF0000000000000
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

  ; Round a halfway case to even, then append in scientific notation.
  call void @lml_buf_init(ptr %fbuf)
  call void @lml_fmt_f64_general(ptr %fbuf, double 12.5, i32 2)
  %comma = call i32 @lml_buf_push_cstr(ptr %fbuf, ptr @d_comma)
  call void @lml_fmt_f64_general(ptr %fbuf, double 1.23e-5, i32 6)
  %general_str = load ptr, ptr %fdp, align 8
  %general_eq = call i32 @lml_str_eq(ptr %general_str, ptr @d_general)
  call void @lml_buf_free(ptr %fbuf)
  call void @lml_test_record(ptr @t_general, i32 %general_eq)

  ; M5 (rng bound 0) + L1 (buf_push_bytes n<0, arena non-pow2 & align>64, hash)
  call void @lml_rng_init_default(ptr %rng)
  %rb0 = call i32 @lml_rng_uniform_u32_below(ptr %rng, i32 0)
  %rb1 = call i32 @lml_rng_uniform_u32_below(ptr %rng, i32 1)
  %rb10 = call i32 @lml_rng_uniform_u32_below(ptr %rng, i32 10)
  call void @lml_buf_init(ptr %buf)
  %pb_neg = call i32 @lml_buf_push_bytes(ptr %buf, ptr @d_val, i32 -5)
  %pb_z = call i32 @lml_buf_push_bytes(ptr %buf, ptr @d_val, i32 0)
  call void @lml_buf_free(ptr %buf)
  call void @lml_arena_init(ptr %arena, i64 4096)
  %ar_bad = call ptr @lml_arena_alloc(ptr %arena, i64 32, i64 3)
  %ar_256 = call ptr @lml_arena_alloc(ptr %arena, i64 64, i64 256)
  %ar_256_i = ptrtoaddr ptr %ar_256 to i64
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
  ; Bounds 0 and 1 must not consume the first default PCG32 draw (355248013).
  %r10 = icmp eq i32 %rb10, 3
  %degenerate = and i1 %r1, %r2
  %ra1 = and i1 %degenerate, %r10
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
  %h1_k = phi i32 [ 0, %fin_n1 ], [ %h1_k1, %h1_count ]
  %h1_ok_acc = phi i32 [ %h1_p0, %fin_n1 ], [ %h1_ok_n, %h1_count ]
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
  %h1_continue = icmp ne i32 %h1_ok_n, 0
  br i1 %h1_continue, label %h1_count, label %h1_failed
h1_failed:
  call void @lml_buf_free(ptr %sbuf_h1)
  call void @lml_test_record(ptr @t_core_self, i32 0)
  br label %after_self
h1_count:
  %h1_more = icmp slt i32 %h1_k1, 12
  br i1 %h1_more, label %h1_dbl, label %h1_interior
h1_interior:
  ; Fill to 24576 before appending 10000 interior bytes across the 32768 boundary.
  %prefix = load ptr, ptr %h1_dp, align 8
  %padded = call i32 @lml_buf_push_bytes(ptr %sbuf_h1, ptr %prefix, i32 8192)
  %pad_ok = icmp ne i32 %padded, 0
  br i1 %pad_ok, label %h1_append, label %h1_failed
h1_append:
  %cap_ptr = getelementptr %struct.LmlByteBuf, ptr %sbuf_h1, i64 0, i32 2
  %old_cap = load i32, ptr %cap_ptr, align 4
  %h1_base1 = load ptr, ptr %h1_dp, align 8
  %h1_slice = getelementptr i8, ptr %h1_base1, i64 2
  %h1_ri = call i32 @lml_buf_push_bytes(ptr %sbuf_h1, ptr %h1_slice, i32 10000)
  %h1_fin_data = load ptr, ptr %h1_dp, align 8
  %h1_fin_len = load i32, ptr %h1_lp, align 4
  %full = icmp eq i32 %h1_fin_len, 34576
  %grew = icmp uge i32 %h1_fin_len, %old_cap
  %h1_len_ok = and i1 %full, %grew
  br i1 %h1_len_ok, label %h1_chk_loop, label %h1_rec
h1_chk_loop:
  %h1_idx = phi i32 [ 0, %h1_append ], [ %h1_idx1, %h1_chk_step ]
  %h1_bad = phi i32 [ 0, %h1_append ], [ %h1_bad1, %h1_chk_step ]
  %h1_done = icmp sge i32 %h1_idx, 34576
  br i1 %h1_done, label %h1_rec, label %h1_chk_step
h1_chk_step:
  %h1_i64 = zext i32 %h1_idx to i64
  %h1_cp = getelementptr i8, ptr %h1_fin_data, i64 %h1_i64
  %h1_got = load i8, ptr %h1_cp, align 1
  %h1_in_tail = icmp sge i32 %h1_idx, 24576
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
  %h1_mism = phi i32 [ 1, %h1_append ], [ %h1_bad, %h1_chk_loop ]
  call void @lml_buf_free(ptr %sbuf_h1)
  %h1_c1 = icmp ne i32 %h1_ok_n, 0
  %h1_c2 = icmp ne i32 %h1_ri, 0
  %h1_c3 = icmp eq i32 %h1_mism, 0
  %h1_ca = and i1 %h1_c1, %h1_c2
  %h1_ok = and i1 %h1_ca, %h1_c3
  %h1_oki = zext i1 %h1_ok to i32
  call void @lml_test_record(ptr @t_core_self, i32 %h1_oki)
  br label %after_self
after_self:

  ; STD1-M1 + STD1-M5 + STD1-L3 regressions: null-pointer safe returns, wstr_format_u32_dec(cap=1), fmt_f64 [1e12, 2^64)
  %g_u8w = call i32 @lml_utf8_to_utf16_buf(ptr @d_val, i32 3, ptr null, i32 16)
  %g_wu8 = call i32 @lml_utf16_to_utf8_buf(ptr %wbuf, i32 4, ptr null, i32 16)
  %g_sa = call i32 @lml_str_append(ptr null, i32 16, ptr @d_val)
  %g_wa = call i32 @lml_wstr_append(ptr null, i32 16, ptr %wbuf)
  %g_wac = call i32 @lml_wstr_append_ch(ptr null, i32 16, i16 65)
  %g_tl1 = call i32 @lml_wstr_lower_bmp_into(ptr null, i32 4, ptr %wbuf, i32 16)
  %g_tl2 = call i32 @lml_wstr_lower_bmp_into(ptr %wbuf, i32 4, ptr null, i32 16)
  %g_fi1 = call i32 @lml_wstr_find_bmp_icase(ptr null, ptr null)
  %g_fi2 = call i32 @lml_wstr_find_bmp_icase(ptr %wbuf, ptr null)
  %g_fi3 = call i32 @lml_wstr_find_bmp_icase(ptr null, ptr %wbuf)
  store i16 99, ptr %w1_l3, align 2
  %g_u32_1 = call i32 @lml_wstr_format_u32_dec(ptr %w1_l3, i32 1, i32 12345)
  %g_w1_c0 = load i16, ptr %w1_l3, align 2
  %g_u32_n = call i32 @lml_wstr_format_u32_dec(ptr null, i32 8, i32 123)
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

define internal void @test_json() nounwind {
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
  %o0 = call i32 @lml_json_consume_if_byte(ptr %jc, i32 123)
  %o1 = call i32 @lml_json_parse_string_append_to_buf(ptr %jc, ptr %kbuf)
  %o2 = call i32 @lml_json_consume_if_byte(ptr %jc, i32 58)
  %o3 = call i32 @lml_json_parse_string_append_to_buf(ptr %jc, ptr %sbuf)
  %o4 = call i32 @lml_json_consume_if_byte(ptr %jc, i32 44)
  %o5 = call i32 @lml_json_parse_string_append_to_buf(ptr %jc, ptr %kbuf)
  %o6 = call i32 @lml_json_consume_if_byte(ptr %jc, i32 58)
  %o7 = call i32 @lml_json_parse_bool(ptr %jc, ptr %bval)
  %o8 = call i32 @lml_json_consume_if_byte(ptr %jc, i32 44)
  %o9 = call i32 @lml_json_parse_string_append_to_buf(ptr %jc, ptr %kbuf)
  %o10 = call i32 @lml_json_consume_if_byte(ptr %jc, i32 58)
  %o11 = call i32 @lml_json_parse_i64(ptr %jc, ptr %ival)
  %o12 = call i32 @lml_json_consume_if_byte(ptr %jc, i32 44)
  %o13 = call i32 @lml_json_parse_string_append_to_buf(ptr %jc, ptr %kbuf)
  %o14 = call i32 @lml_json_consume_if_byte(ptr %jc, i32 58)
  %o15 = call i32 @lml_json_skip_value(ptr %jc, i32 0)
  %o16 = call i32 @lml_json_consume_if_byte(ptr %jc, i32 125)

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
  %ls_ok = call i32 @lml_json_parse_string_append_to_buf(ptr %jc, ptr %sbuf)
  %ls_str = load ptr, ptr %sdp, align 8
  %ls_eq = call i32 @lml_str_eq(ptr %ls_str, ptr @d_jlsr_ex)
  %ls_both = and i32 %ls_ok, %ls_eq
  call void @lml_test_record(ptr @t_json_lsr, i32 %ls_both)
  call void @lml_buf_free(ptr %sbuf)

  ; M6 regression: match_literal cursor preservation, raw controls, strict numbers, i64 overflow/leading-0
  %pos_p = getelementptr %struct.LmlJsonCursor, ptr %jc, i32 0, i32 2
  call void @lml_json_init(ptr %jc, ptr @d_j_trux, i32 4)
  %ml_r = call i32 @lml_json_match_literal(ptr %jc, ptr @d_j_true)
  %ml_pos = load i32, ptr %pos_p, align 4
  call void @lml_json_init(ptr %jc, ptr @d_j_ctrl_lf, i32 5)
  %ct_lf = call i32 @lml_json_parse_string_append_to_buf(ptr %jc, ptr null)
  call void @lml_json_init(ptr %jc, ptr @d_j_ctrl_nul, i32 5)
  %ct_nul = call i32 @lml_json_parse_string_append_to_buf(ptr %jc, ptr null)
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

define internal void @test_fs() nounwind {
entry:
  %cfg = alloca [1024 x i8], align 1
  %run = alloca [1024 x i8], align 1
  %exe = alloca [1024 x i8], align 1
  %exe_sm = alloca [16 x i8], align 1
  %exe_ex = alloca [1024 x i8], align 1
  %dir = alloca [1024 x i8], align 1
  %fa = alloca [1024 x i8], align 1
  %fb = alloca [1024 x i8], align 1
  %fs = alloca [1024 x i8], align 1
  %saved_len = alloca i64, align 8
  %sbuf = alloca [16 x i8], align 8
  %rbuf = alloca %struct.LmlByteBuf, align 8
  %rbuf2 = alloca %struct.LmlByteBuf, align 8
  %rbuf3 = alloca %struct.LmlByteBuf, align 8
  %err = alloca i32, align 4

  %rc = call i32 @lml_fs_user_config_dir(ptr %cfg, i32 1024)
  %rr = call i32 @lml_fs_user_runtime_dir(ptr %run, i32 1024)
  %re = call i32 @lml_fs_exe_path(ptr %exe, i32 1024)
  %got_exe = icmp ne i32 %re, 0
  br i1 %got_exe, label %dirs, label %invalid
invalid:
  call void @lml_test_record(ptr @t_fs_dirs, i32 0)
  ret void
dirs:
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

  ; Setup limits the root to 924 bytes, leaving room for every suffix.
  %c1 = call i32 @lml_str_copy(ptr %dir, i32 1024, ptr @std_temp)
  %c2 = call i32 @lml_str_append(ptr %dir, i32 1024, ptr @d_fs_sub)
  %mk = call i32 @lml_fs_mkdir_p(ptr %dir, i32 448)
  %created = icmp ne i32 %mk, 0
  br i1 %created, label %ready, label %fail
fail:
  call void @lml_test_record(ptr @t_fs_io, i32 0)
  ret void
ready:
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
  %rd1 = call i32 @lml_fs_read_file_append_to_buf(ptr %fa, ptr %rbuf, i32 64, ptr %err)
  %rp1 = getelementptr %struct.LmlByteBuf, ptr %rbuf, i64 0, i32 0
  %rs1 = load ptr, ptr %rp1, align 8
  %eq1 = call i32 @lml_str_eq(ptr %rs1, ptr @d_fs_p1)
  call void @lml_buf_free(ptr %rbuf)

  ; Verify max_bytes cap rejects oversized reads with non-zero error
  call void @lml_buf_init(ptr %rbuf2)
  %rd_cap = call i32 @lml_fs_read_file_append_to_buf(ptr %fa, ptr %rbuf2, i32 4, ptr %err)
  %ecap = load i32, ptr %err, align 4
  call void @lml_buf_free(ptr %rbuf2)

  ; Atomic overwrite + rename + remove
  %w2 = call i32 @lml_fs_write_file_atomic(ptr %fa, ptr @d_fs_p2, i32 2, i32 384, ptr null)
  %rn = call i32 @lml_fs_rename(ptr %fa, ptr %fb)
  %exa2 = call i32 @lml_fs_exists(ptr %fa)
  %exb = call i32 @lml_fs_exists(ptr %fb)

  call void @lml_buf_init(ptr %rbuf3)
  %rd2 = call i32 @lml_fs_read_file_append_to_buf(ptr %fb, ptr %rbuf3, i32 64, ptr null)
  %rp3 = getelementptr %struct.LmlByteBuf, ptr %rbuf3, i64 0, i32 0
  %rs3 = load ptr, ptr %rp3, align 8
  %eq2 = call i32 @lml_str_eq(ptr %rs3, ptr @d_fs_p2)
  call void @lml_buf_free(ptr %rbuf3)

  %renamed = icmp ne i32 %rn, 0
  %owned = select i1 %renamed, ptr %fb, ptr %fa
  %rm = call i32 @lml_fs_remove(ptr %owned)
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
  %saved = call ptr @lml_fs_read_file_alloc(ptr %fs, ptr %saved_len)
  %bytes = load i64, ptr %saved_len, align 8
  %same_size = icmp eq i64 %bytes, 10
  %same = call i32 @lml_str_eq(ptr %saved, ptr @d_fs_digits)
  call void @lml_free(ptr %saved)
  %rm_s = call i32 @lml_fs_remove(ptr %fs)
  %rm_sub = call i32 @lml_fs_remove(ptr %dir)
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
  %st14 = icmp ne i32 %same, 0
  %st15 = icmp ne i32 %rm_s, 0
  %st16 = icmp ne i32 %rm_sub, 0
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
  %stok = and i1 %sc_3, %same_size
  %stoki = zext i1 %stok to i32
  call void @lml_test_record(ptr @t_fs_stream, i32 %stoki)
  ret void
}

declare i64 @std_temp_seed()
declare i1 @std_mkdir_exclusive(ptr)
declare i32 @lml_cli_match_flag(ptr, ptr, ptr)
declare i32 @lml_cli_arg_str(i32, ptr, ptr, ptr, ptr)
declare i32 @lml_cli_arg_i32(i32, ptr, ptr, ptr, ptr)
declare i32 @lml_cli_arg_f32(i32, ptr, ptr, ptr, ptr)
declare i32 @lml_cli_arg_bool(i32, ptr, ptr, ptr, ptr)
declare i32 @lml_cli_parse_csv_i32s(ptr, ptr, i32)
declare i32 @lml_cli_parse_csv_f32s(ptr, ptr, i32)
declare ptr @lml_path_dirname_alloc(ptr)
declare ptr @lml_path_join_alloc(ptr, ptr)
declare ptr @lml_fs_read_file_alloc(ptr, ptr)
declare i32 @lml_fs_write_file_direct_status(ptr, ptr, i64)
declare i32 @lml_fs_list_dir(ptr, ptr, ptr)
declare i32 @lml_fs_get_env(ptr, ptr, i32)
declare void @lml_free(ptr)
declare i32 @lml_parse_f32(ptr, ptr, ptr)
declare void @lml_fmt_f32(ptr, float, i32)
declare void @lml_buf_clear(ptr)
declare i32 @lml_wstr_eq_bmp_icase(ptr, ptr)

@t_temp = private constant [21 x i8] c"fs/private_directory\00"
@t_cli = private constant [14 x i8] c"cli/flags_csv\00"
@t_path = private constant [8 x i8] c"fs/path\00"
@t_ext = private constant [18 x i8] c"fs/raw_alloc_list\00"
@t_num = private constant [19 x i8] c"core/exact_decimal\00"
@t_utf = private constant [19 x i8] c"core/truncate_fold\00"
@t_alias = private constant [24 x i8] c"json/overlapping_buffer\00"
@flag = private constant [4 x i8] c"--N\00"
@name = private constant [2 x i8] c"n\00"
@number = private constant [4 x i8] c"-42\00"
@frac = private constant [7 x i8] c"-n=1.5\00"
@boolean = private constant [10 x i8] c"--n=false\00"
@over = private constant [11 x i8] c"2147483648\00"
@ints = private constant [6 x i8] c"-42,7\00"
@floats = private constant [7 x i8] c"1.5,-2\00"
@badcsv = private constant [3 x i8] c"1,\00"
@root = private constant [4 x i8] c"C:/\00"
@leaf = private constant [2 x i8] c"x\00"
@joined = private constant [5 x i8] c"C:/x\00"
@env = private constant [5 x i8] c"PATH\00"
@maxdbl = private constant [23 x i8] c"1.7976931348623158e308\00"
@tiny = private constant [24 x i8] c"2.4703282292062328e-324\00"
@midpoint = private constant [19 x i8] c"1.0000000596046448\00"
@fmt64 = private constant [4 x i8] c"0.1\00"
@fmt32 = private constant [19 x i8] c"1.845563692376e+19\00"
@utf = private constant [6 x i8] c"a\F0\9F\98\80\00"
@payload = private constant [63 x i8] c"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789\00"

; Reserve enough room for a 9-byte prefix, 16 hex digits and all fixture names.
define internal i1 @setup_temp() nounwind {
entry:
  %run = alloca [900 x i8], align 1
  %buf = alloca %struct.LmlByteBuf, align 8
  %seed = call i64 @std_temp_seed()
  %rc = call i32 @lml_fs_user_runtime_dir(ptr %run, i32 900)
  %valid = icmp ne i32 %rc, 0
  br i1 %valid, label %attempt, label %fail
attempt:
  %i = phi i64 [ 0, %entry ], [ %next, %retry ]
  call void @lml_buf_init(ptr %buf)
  %suffix = add i64 %seed, %i
  %a = call i32 @lml_buf_push_cstr(ptr %buf, ptr %run)
  %b = call i32 @lml_buf_push_cstr(ptr %buf, ptr @d_fs_base)
  %c = call i32 @lml_buf_push_u64_hex16(ptr %buf, i64 %suffix)
  %ab = and i32 %a, %b
  %abc = and i32 %ab, %c
  %built = icmp ne i32 %abc, 0
  br i1 %built, label %create, label %oom
create:
  %path = load ptr, ptr %buf, align 8
  %length = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 1
  %expected = load i32, ptr %length, align 4
  %len = call i32 @lml_str_copy(ptr @std_temp, i32 1024, ptr %path)
  %whole = icmp eq i32 %len, %expected
  call void @lml_buf_free(ptr %buf)
  br i1 %whole, label %mkdir, label %fail
mkdir:
  %owned = call i1 @std_mkdir_exclusive(ptr @std_temp)
  br i1 %owned, label %done, label %retry
retry:
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 64
  br i1 %more, label %attempt, label %fail
oom:
  call void @lml_buf_free(ptr %buf)
  br label %fail
fail:
  ret i1 false
done:
  ret i1 true
}

@args = private constant [6 x ptr] [ptr @flag, ptr @number, ptr @frac, ptr @boolean, ptr @flag, ptr @over]

%struct.LmlCliOption = type { ptr, i32, i32 }
declare i32 @lml_cli_next_option(i32, ptr, ptr, ptr, i32, ptr)
declare i32 @lml_cli_quote_windows(i32, ptr, ptr)
declare i32 @lml_cli_split_windows(ptr, ptr, ptr)

@t_opts = private constant [18 x i8] c"cli/exact_options\00"
@t_quotes = private constant [19 x i8] c"cli/windows_quotes\00"
@switch = private constant [3 x i8] c"-s\00"
@jobs = private constant [3 x i8] c"-j\00"
@attached = private constant [4 x i8] c"-j7\00"
@seven = private constant [2 x i8] c"7\00"
@wrong_case = private constant [4 x i8] c"--n\00"
@blank = private constant [1 x i8] zeroinitializer
@opts = private constant [3 x %struct.LmlCliOption] [
  %struct.LmlCliOption { ptr @switch, i32 1, i32 0 },
  %struct.LmlCliOption { ptr @flag, i32 2, i32 1 },
  %struct.LmlCliOption { ptr @jobs, i32 3, i32 2 }
]
@words = private constant [9 x ptr] [ptr @switch, ptr @flag, ptr @blank, ptr @attached, ptr @jobs, ptr @number, ptr @wrong_case, ptr @boolean, ptr @flag]

define internal i1 @check_option(i32 %argc, i32 %start, i32 %expect, i32 %end, ptr %value) nounwind {
entry:
  %idx = alloca i32, align 4
  %out = alloca ptr, align 8
  store i32 %start, ptr %idx
  store ptr @leaf, ptr %out
  %id = call i32 @lml_cli_next_option(i32 %argc, ptr @words, ptr %idx, ptr @opts, i32 3, ptr %out)
  %pos = load i32, ptr %idx
  %actual = load ptr, ptr %out
  %a = icmp eq i32 %id, %expect
  %b = icmp eq i32 %pos, %end
  %eq = call i32 @lml_str_eq(ptr %actual, ptr %value)
  %c = icmp eq i32 %eq, 1
  %ab = and i1 %a, %b
  %ok = and i1 %ab, %c
  ret i1 %ok
}

define internal void @test_options() nounwind {
entry:
  %a = call i1 @check_option(i32 9, i32 0, i32 1, i32 1, ptr null)
  %b = call i1 @check_option(i32 9, i32 1, i32 2, i32 3, ptr @blank)
  %c = call i1 @check_option(i32 9, i32 3, i32 3, i32 4, ptr @seven)
  %d = call i1 @check_option(i32 9, i32 4, i32 3, i32 6, ptr @number)
  %e = call i1 @check_option(i32 9, i32 6, i32 -1, i32 6, ptr @leaf)
  %f = call i1 @check_option(i32 9, i32 7, i32 -1, i32 7, ptr @leaf)
  %g = call i1 @check_option(i32 9, i32 8, i32 -2, i32 8, ptr @leaf)
  %h = call i1 @check_option(i32 9, i32 9, i32 0, i32 9, ptr @leaf)
  %i = call i1 @check_option(i32 9, i32 -1, i32 -3, i32 -1, ptr @leaf)
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %ef = and i1 %e, %f
  %gh = and i1 %g, %h
  %abcd = and i1 %ab, %cd
  %efgh = and i1 %ef, %gh
  %all = and i1 %abcd, %efgh
  %ok = and i1 %all, %i
  %r = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_opts, i32 %r)
  ret void
}

@q_path = private constant [6 x i8] c"a b\5C\5C\00"
@q_embedded = private constant [6 x i8] c"x\5C\22\09y\00"
@q_words = private constant [5 x ptr] [ptr @q_path, ptr @blank, ptr @q_embedded, ptr @utf, ptr @blank]

define internal i32 @expect_word(ptr captures(none) %index, ptr captures(address_is_null) %word) nounwind {
entry:
  %i = load i32, ptr %index, align 4
  %room = icmp ult i32 %i, 5
  br i1 %room, label %compare, label %stop
compare:
  %slot = getelementptr ptr, ptr @q_words, i32 %i
  %expected = load ptr, ptr %slot, align 8
  %same = call i32 @lml_str_eq(ptr %expected, ptr %word)
  %next = add i32 %i, 1
  store i32 %next, ptr %index, align 4
  ret i32 %same
stop:
  ret i32 0
}

define internal void @test_quotes() nounwind {
entry:
  %buf = alloca %struct.LmlByteBuf, align 8
  %index = alloca i32, align 4
  call void @lml_buf_init(ptr %buf)
  %quoted = call i32 @lml_cli_quote_windows(i32 5, ptr @q_words, ptr %buf)
  %data = load ptr, ptr %buf
  store i32 0, ptr %index
  %split = call i32 @lml_cli_split_windows(ptr %data, ptr @expect_word, ptr %index)
  %count = load i32, ptr %index
  %stop = call i32 @lml_cli_split_windows(ptr %data, ptr @expect_word, ptr %index)
  call void @lml_buf_free(ptr %buf)
  %ok1 = icmp eq i32 %count, 5
  %ok2 = icmp eq i32 %stop, 0
  %both = and i1 %ok1, %ok2
  %success = and i32 %quoted, %split
  %result = select i1 %both, i32 %success, i32 0
  call void @lml_test_record(ptr @t_quotes, i32 %result)
  ret void
}

define internal void @test_cli() nounwind {
entry:
  %idx = alloca i32, align 4
  %out = alloca ptr, align 8
  %arr = alloca [2 x i32], align 4
  store [2 x i32] zeroinitializer, ptr %arr, align 4
  %second = getelementptr i32, ptr %arr, i64 1
  store ptr null, ptr %out, align 8
  %match = call i32 @lml_cli_match_flag(ptr @frac, ptr @name, ptr %out)
  %value = load ptr, ptr %out, align 8
  %expected = getelementptr i8, ptr @frac, i64 3
  %inline = call i32 @lml_str_eq(ptr %value, ptr %expected)
  store i32 0, ptr %idx, align 4
  %str_rc = call i32 @lml_cli_arg_str(i32 6, ptr @args, ptr %idx, ptr @name, ptr %out)
  %arg = load ptr, ptr %out, align 8
  %text = call i32 @lml_str_eq(ptr %arg, ptr @number)
  store i32 0, ptr %idx, align 4
  %i32_rc = call i32 @lml_cli_arg_i32(i32 6, ptr @args, ptr %idx, ptr @name, ptr %out)
  %num = load i32, ptr %out, align 4
  %consumed = load i32, ptr %idx, align 4
  store i32 2, ptr %idx, align 4
  %f32_rc = call i32 @lml_cli_arg_f32(i32 6, ptr @args, ptr %idx, ptr @name, ptr %out)
  %real = load float, ptr %out, align 4
  store i32 3, ptr %idx, align 4
  %bool_rc = call i32 @lml_cli_arg_bool(i32 6, ptr @args, ptr %idx, ptr @name, ptr %out)
  %bit = load i32, ptr %out, align 4
  store i32 4, ptr %idx, align 4
  %invalid_rc = call i32 @lml_cli_arg_i32(i32 6, ptr @args, ptr %idx, ptr @name, ptr %out)
  %unchanged = load i32, ptr %idx, align 4
  %ci = call i32 @lml_cli_parse_csv_i32s(ptr @ints, ptr %arr, i32 2)
  %i0 = load i32, ptr %arr, align 4
  %i1 = load i32, ptr %second, align 4
  %cf = call i32 @lml_cli_parse_csv_f32s(ptr @floats, ptr %arr, i32 2)
  %f0 = load float, ptr %arr, align 4
  %f1 = load float, ptr %second, align 4
  %extra = call i32 @lml_cli_parse_csv_i32s(ptr @ints, ptr %arr, i32 1)
  %short = call i32 @lml_cli_parse_csv_f32s(ptr @badcsv, ptr %arr, i32 2)
  %check0 = icmp eq i32 %match, 2
  %check1 = icmp eq i32 %inline, 1
  %pass1 = and i1 %check0, %check1
  %check2 = icmp eq i32 %str_rc, 1
  %pass2 = and i1 %pass1, %check2
  %check3 = icmp eq i32 %text, 1
  %pass3 = and i1 %pass2, %check3
  %check4 = icmp eq i32 %i32_rc, 1
  %pass4 = and i1 %pass3, %check4
  %check5 = icmp eq i32 %num, -42
  %pass5 = and i1 %pass4, %check5
  %check6 = icmp eq i32 %consumed, 1
  %pass6 = and i1 %pass5, %check6
  %check7 = icmp eq i32 %f32_rc, 1
  %pass7 = and i1 %pass6, %check7
  %check8 = fcmp oeq float %real, 1.5
  %pass8 = and i1 %pass7, %check8
  %check9 = icmp eq i32 %bool_rc, 1
  %pass9 = and i1 %pass8, %check9
  %check10 = icmp eq i32 %bit, 0
  %pass10 = and i1 %pass9, %check10
  %check11 = icmp eq i32 %invalid_rc, -1
  %pass11 = and i1 %pass10, %check11
  %check12 = icmp eq i32 %unchanged, 4
  %pass12 = and i1 %pass11, %check12
  %check13 = icmp eq i32 %ci, 1
  %pass13 = and i1 %pass12, %check13
  %check14 = icmp eq i32 %i0, -42
  %pass14 = and i1 %pass13, %check14
  %check15 = icmp eq i32 %i1, 7
  %pass15 = and i1 %pass14, %check15
  %check16 = icmp eq i32 %cf, 1
  %pass16 = and i1 %pass15, %check16
  %check17 = fcmp oeq float %f0, 1.5
  %pass17 = and i1 %pass16, %check17
  %check18 = fcmp oeq float %f1, -2.0
  %pass18 = and i1 %pass17, %check18
  %check19 = icmp eq i32 %extra, 0
  %pass19 = and i1 %pass18, %check19
  %check20 = icmp eq i32 %short, 0
  %pass20 = and i1 %pass19, %check20
  %ok = zext i1 %pass20 to i32
  call void @lml_test_record(ptr @t_cli, i32 %ok)
  ret void
}

@unc_ext_root = private unnamed_addr constant [9 x i8] c"\5C\5C?\5CUNC\5C\00", align 1
@unc_ext_srv = private unnamed_addr constant [15 x i8] c"\5C\5C?\5CUNC\5Cserver\00", align 1
@unc_ext_file = private unnamed_addr constant [26 x i8] c"\5C\5C?\5CUNC\5Cserver\5Cshare\5Cfile\00", align 1
@unc_ext_share = private unnamed_addr constant [21 x i8] c"\5C\5C?\5CUNC\5Cserver\5Cshare\00", align 1

define internal void @test_path() nounwind {
entry:
  %p = call ptr @lml_path_join_alloc(ptr @root, ptr @leaf)
  %d = call ptr @lml_path_dirname_alloc(ptr @joined)
  %absolute = call ptr @lml_path_join_alloc(ptr @leaf, ptr @joined)
  %u0 = call ptr @lml_path_dirname_alloc(ptr @unc_ext_root)
  %u1 = call ptr @lml_path_dirname_alloc(ptr @unc_ext_srv)
  %u2 = call ptr @lml_path_dirname_alloc(ptr @unc_ext_file)
  %a = call i32 @lml_str_eq(ptr %p, ptr @joined)
  %b = call i32 @lml_str_eq(ptr %d, ptr @root)
  %c = call i32 @lml_str_eq(ptr %absolute, ptr @joined)
  %ue0 = call i32 @lml_str_eq(ptr %u0, ptr @unc_ext_root)
  %ue1 = call i32 @lml_str_eq(ptr %u1, ptr @unc_ext_srv)
  %ue2 = call i32 @lml_str_eq(ptr %u2, ptr @unc_ext_share)
  call void @lml_free(ptr %u2)
  call void @lml_free(ptr %u1)
  call void @lml_free(ptr %u0)
  call void @lml_free(ptr %absolute)
  call void @lml_free(ptr %d)
  call void @lml_free(ptr %p)
  %check0 = icmp eq i32 %a, 1
  %check1 = icmp eq i32 %b, 1
  %pass1 = and i1 %check0, %check1
  %check2 = icmp eq i32 %c, 1
  %pass2 = and i1 %pass1, %check2
  %check3 = icmp eq i32 %ue0, 1
  %check4 = icmp eq i32 %ue1, 1
  %check5 = icmp eq i32 %ue2, 1
  %u34 = and i1 %check3, %check4
  %u35 = and i1 %u34, %check5
  %pass_all = and i1 %pass2, %u35
  %ok = zext i1 %pass_all to i32
  call void @lml_test_record(ptr @t_path, i32 %ok)
  ret void
}

define internal i32 @stop_first(ptr %name, i32 %dir, ptr captures(none) %ctx) nounwind memory(argmem: readwrite) {
entry:
  %n = load i32, ptr %ctx, align 4
  %next = add i32 %n, 1
  %file = icmp eq i32 %dir, 0
  %count = select i1 %file, i32 %next, i32 -1
  store i32 %count, ptr %ctx, align 4
  ret i32 1
}

declare i32 @lml_fs_is_file(ptr)
declare i64 @lml_fs_open_regular(ptr)
declare i32 @lml_fs_get_cwd(ptr, i32)
declare i32 @lml_path_is_absolute(ptr)
declare i32 @lml_path_resolve_lexical(ptr, ptr, ptr, i32)
declare void @lml_path_basename_into(ptr, ptr, i32)
declare void @lml_path_stem_into(ptr, ptr, i32)

@t_native = private constant [15 x i8] c"fs/native_path\00"
@t_regular = private constant [16 x i8] c"fs/regular_only\00"
@relative = private constant [12 x i8] c"dir/../x.ll\00"
@file_leaf = private constant [5 x i8] c"x.ll\00"
@t_join_limit = private constant [14 x i8] c"fs/join_limit\00"
@join_posix = private constant [2 x i8] c"/\00"
@join_win = private constant [8 x i8] c"\5C\5C?\5CC:\5C\00"

; A root already ends in a separator. Fill the native input buffer exactly,
; with short components, and then exceed the limit by one byte.
define internal void @test_join_limit() nounwind {
entry:
  %rel = alloca [2048 x i8], align 1
  %out = alloca [2049 x i8], align 1
  %absolute = call i32 @lml_path_is_absolute(ptr @join_posix)
  %posix = icmp ne i32 %absolute, 0
  %root = select i1 %posix, ptr @join_posix, ptr @join_win
  %sep = select i1 %posix, i8 47, i8 92
  %max = select i1 %posix, i32 2047, i32 1023
  %start = call i32 @lml_str_len(ptr %root)
  %len = sub i32 %max, %start
  br label %fill
fill:
  %i = phi i32 [ 0, %entry ], [ %next, %fill ]
  %mod = urem i32 %i, 100
  %break = icmp eq i32 %mod, 99
  %byte = select i1 %break, i8 %sep, i8 97
  %p = getelementptr i8, ptr %rel, i32 %i
  store i8 %byte, ptr %p
  %next = add i32 %i, 1
  %more = icmp ult i32 %next, %len
  br i1 %more, label %fill, label %check
check:
  %end = getelementptr i8, ptr %rel, i32 %len
  store i8 0, ptr %end
  %fit = call i32 @lml_path_resolve_lexical(ptr %root, ptr %rel, ptr %out, i32 2049)
  %ok = icmp eq i32 %fit, 1
  br i1 %ok, label %compare, label %finish
compare:
  %tail = getelementptr i8, ptr %out, i32 %start
  %same = call i32 @lml_str_eq(ptr %tail, ptr %rel)
  store i8 97, ptr %end
  %z = getelementptr i8, ptr %end, i32 1
  store i8 0, ptr %z
  %over = call i32 @lml_path_resolve_lexical(ptr %root, ptr %rel, ptr %out, i32 2049)
  %first = load i8, ptr %out
  %cleared = icmp eq i8 %first, 0
  %rejected = icmp eq i32 %over, 0
  %safe = and i1 %cleared, %rejected
  %both = select i1 %safe, i32 %same, i32 0
  br label %finish
finish:
  %pass = phi i32 [ 0, %check ], [ %both, %compare ]
  call void @lml_test_record(ptr @t_join_limit, i32 %pass)
  ret void
}

@t_utf8_leaf = private constant [13 x i8] c"fs/utf8_leaf\00"
@utf8_path = private constant [18 x i8] c"/x/A\C3\A9\ED\95\9C\F0\9F\99\82.ll/\00"
@prefix1 = private constant [2 x i8] c"A\00"
@prefix3 = private constant [4 x i8] c"A\C3\A9\00"
@prefix6 = private constant [7 x i8] c"A\C3\A9\ED\95\9C\00"
@prefix10 = private constant [11 x i8] c"A\C3\A9\ED\95\9C\F0\9F\99\82\00"

define internal i32 @check_leaf_prefix(i32 %cap, ptr %expected) nounwind {
entry:
  %name = alloca [16 x i8], align 1
  %guard = getelementptr i8, ptr %name, i32 %cap
  store i8 42, ptr %guard
  call void @lml_path_basename_into(ptr @utf8_path, ptr %name, i32 %cap)
  %base = call i32 @lml_str_eq(ptr %name, ptr %expected)
  call void @lml_path_stem_into(ptr @utf8_path, ptr %name, i32 %cap)
  %stem = call i32 @lml_str_eq(ptr %name, ptr %expected)
  %g = load i8, ptr %guard
  %safe = icmp eq i8 %g, 42
  %both = and i32 %base, %stem
  %ok = select i1 %safe, i32 %both, i32 0
  ret i32 %ok
}

define internal void @test_utf8_leaf() nounwind {
entry:
  ; Leave a partial 2-, 3- or 4-byte character, then fit the last one exactly.
  %a = call i32 @check_leaf_prefix(i32 3, ptr @prefix1)
  %b = call i32 @check_leaf_prefix(i32 6, ptr @prefix3)
  %c = call i32 @check_leaf_prefix(i32 10, ptr @prefix6)
  %d = call i32 @check_leaf_prefix(i32 11, ptr @prefix10)
  %ab = and i32 %a, %b
  %cd = and i32 %c, %d
  %ok = and i32 %ab, %cd
  call void @lml_test_record(ptr @t_utf8_leaf, i32 %ok)
  ret void
}

define internal void @test_native_path() nounwind {
entry:
  %cwd = alloca [1024 x i8], align 1
  %path = alloca [1024 x i8], align 1
  %name = alloca [16 x i8], align 1
  %short = alloca [2 x i8], align 1
  %n = call i32 @lml_fs_get_cwd(ptr %cwd, i32 1024)
  %len = call i32 @lml_str_len(ptr %cwd)
  %size = icmp eq i32 %n, %len
  %absolute = call i32 @lml_path_is_absolute(ptr %cwd)
  %resolved = call i32 @lml_path_resolve_lexical(ptr %cwd, ptr @relative, ptr %path, i32 1024)
  call void @lml_path_basename_into(ptr %path, ptr %name, i32 16)
  %base = call i32 @lml_str_eq(ptr %name, ptr @file_leaf)
  call void @lml_path_stem_into(ptr %path, ptr %name, i32 16)
  %stem = call i32 @lml_str_eq(ptr %name, ptr @leaf)
  store i8 88, ptr %short
  %too_small = call i32 @lml_path_resolve_lexical(ptr %cwd, ptr @relative, ptr %short, i32 2)
  %z = load i8, ptr %short
  store i8 88, ptr %short
  %no_cwd = call i32 @lml_fs_get_cwd(ptr %short, i32 1)
  %z2 = load i8, ptr %short
  %cleared = or i8 %z, %z2
  %nul = icmp eq i8 %cleared, 0
  %bad = or i32 %too_small, %no_cwd
  %rejected = icmp eq i32 %bad, 0
  %valid = and i1 %size, %nul
  %checks = and i1 %valid, %rejected
  %names = and i32 %base, %stem
  %paths = and i32 %absolute, %resolved
  %ok = and i32 %names, %paths
  %result = select i1 %checks, i32 %ok, i32 0
  call void @lml_test_record(ptr @t_native, i32 %result)
  ret void
}

define internal void @test_regular(ptr %file, ptr %empty) nounwind {
entry:
  %byte = alloca i8
  %dir = call i32 @lml_fs_is_file(ptr @std_temp)
  %is_file = call i32 @lml_fs_is_file(ptr %file)
  %bad = call i64 @lml_fs_open_regular(ptr @std_temp)
  %rejected = icmp slt i64 %bad, 0
  br i1 %rejected, label %read, label %unexpected
unexpected:
  %closed = call i32 @lml_fs_close(i64 %bad)
  br label %read
read:
  %fd = call i64 @lml_fs_open_regular(ptr %file)
  %got = call i64 @lml_fs_read(i64 %fd, ptr %byte, i64 1)
  %close = call i32 @lml_fs_close(i64 %fd)
  %zero = call i64 @lml_fs_open_regular(ptr %empty)
  %eof = call i64 @lml_fs_read(i64 %zero, ptr %byte, i64 1)
  %close2 = call i32 @lml_fs_close(i64 %zero)
  %a = or i32 %dir, %close
  %b = or i32 %a, %close2
  %no_error = icmp eq i32 %b, 0
  %pass = and i1 %no_error, %rejected
  %full = icmp eq i64 %got, 1
  %blank = icmp eq i64 %eof, 0
  %data = and i1 %full, %blank
  %ok = and i1 %pass, %data
  %result = select i1 %ok, i32 %is_file, i32 0
  call void @lml_test_record(ptr @t_regular, i32 %result)
  ret void
}

define internal void @test_fs_extended() nounwind {
entry:
  %len = alloca i64, align 8
  %count = alloca i32, align 4
  %tiny = alloca i8, align 1
  store i8 88, ptr %tiny, align 1
  %env = call i32 @lml_fs_get_env(ptr @env, ptr %tiny, i32 1)
  %first = load i8, ptr %tiny, align 1
  %cleared = zext i8 %first to i32
  %a = call ptr @lml_path_join_alloc(ptr @std_temp, ptr @leaf)
  %b = call ptr @lml_path_join_alloc(ptr @std_temp, ptr @name)
  %av = icmp ne ptr %a, null
  %bv = icmp ne ptr %b, null
  %ready = and i1 %av, %bv
  br i1 %ready, label %run, label %fail
run:
  store i32 0, ptr %count, align 4
  %missing = call i32 @lml_fs_list_dir(ptr %a, ptr @stop_first, ptr %count)
  %negative = icmp slt i32 %missing, 0
  %error = zext i1 %negative to i32
  %w = call i32 @lml_fs_write_file_direct_status(ptr %a, ptr @d_fs_digits, i64 10)
  %empty = call i32 @lml_fs_write_file_direct_status(ptr %b, ptr @leaf, i64 0)
  call void @test_regular(ptr %a, ptr %b)
  call void @test_file_ops(ptr %a, ptr %b, ptr @std_temp)
  call void @test_command()
  %data = call ptr @lml_fs_read_file_alloc(ptr %a, ptr %len)
  %n = load i64, ptr %len, align 8
  %size = icmp eq i64 %n, 10
  %full = zext i1 %size to i32
  %same = call i32 @lml_str_eq(ptr %data, ptr @d_fs_digits)
  call void @lml_free(ptr %data)
  %zero = call ptr @lml_fs_read_file_alloc(ptr %b, ptr %len)
  %z = load i64, ptr %len, align 8
  %iszero = icmp eq i64 %z, 0
  %zlen = zext i1 %iszero to i32
  %nul = getelementptr i8, ptr @leaf, i64 1
  %blank = call i32 @lml_str_eq(ptr %zero, ptr %nul)
  call void @lml_free(ptr %zero)
  %list = call i32 @lml_fs_list_dir(ptr @std_temp, ptr @stop_first, ptr %count)
  %calls = load i32, ptr %count, align 4
  %rb = call i32 @lml_fs_remove(ptr %b)
  call void @test_missing_metadata(ptr %b)
  %ra = call i32 @lml_fs_remove(ptr %a)
  %check0 = icmp eq i32 %env, 0
  %check1 = icmp eq i32 %cleared, 0
  %pass1 = and i1 %check0, %check1
  %check2 = icmp eq i32 %error, 1
  %pass2 = and i1 %pass1, %check2
  %check3 = icmp eq i32 %w, 0
  %pass3 = and i1 %pass2, %check3
  %check4 = icmp eq i32 %empty, 0
  %pass4 = and i1 %pass3, %check4
  %check5 = icmp eq i32 %full, 1
  %pass5 = and i1 %pass4, %check5
  %check6 = icmp eq i32 %same, 1
  %pass6 = and i1 %pass5, %check6
  %check7 = icmp eq i32 %zlen, 1
  %pass7 = and i1 %pass6, %check7
  %check8 = icmp eq i32 %blank, 1
  %pass8 = and i1 %pass7, %check8
  %check9 = icmp eq i32 %list, 0
  %pass9 = and i1 %pass8, %check9
  %check10 = icmp eq i32 %calls, 1
  %pass10 = and i1 %pass9, %check10
  %check11 = icmp eq i32 %ra, 1
  %pass11 = and i1 %pass10, %check11
  %check12 = icmp eq i32 %rb, 1
  %pass12 = and i1 %pass11, %check12
  %ok = zext i1 %pass12 to i32
  call void @lml_test_record(ptr @t_ext, i32 %ok)
  br label %free
fail:
  call void @lml_test_record(ptr @t_ext, i32 0)
  br label %free
free:
  call void @lml_free(ptr %b)
  call void @lml_free(ptr %a)
  ret void
}

define internal void @test_decimal() nounwind {
entry:
  %out = alloca i64, align 8
  %buf = alloca %struct.LmlByteBuf, align 8
  %p1 = call i32 @lml_parse_f64(ptr @maxdbl, ptr null, ptr %out)
  %d1 = load i64, ptr %out, align 8
  %max = icmp eq i64 %d1, 9218868437227405311
  %a = zext i1 %max to i32
  %p2 = call i32 @lml_parse_f64(ptr @tiny, ptr null, ptr %out)
  %d2 = load i64, ptr %out, align 8
  %sub = icmp eq i64 %d2, 1
  %b = zext i1 %sub to i32
  %p3 = call i32 @lml_parse_f32(ptr @midpoint, ptr null, ptr %out)
  %single = load i32, ptr %out, align 4
  call void @lml_buf_init(ptr %buf)
  call void @lml_fmt_f64(ptr %buf, double 1.5e-1, i32 1)
  %s1 = load ptr, ptr %buf, align 8
  %f1 = call i32 @lml_str_eq(ptr %s1, ptr @fmt64)
  call void @lml_buf_clear(ptr %buf)
  %x = bitcast i32 1602228172 to float
  call void @lml_fmt_f32(ptr %buf, float %x, i32 12)
  %s2 = load ptr, ptr %buf, align 8
  %f2 = call i32 @lml_str_eq(ptr %s2, ptr @fmt32)
  call void @lml_buf_free(ptr %buf)
  %check0 = icmp eq i32 %p1, 1
  %check1 = icmp eq i32 %a, 1
  %pass1 = and i1 %check0, %check1
  %check2 = icmp eq i32 %p2, 1
  %pass2 = and i1 %pass1, %check2
  %check3 = icmp eq i32 %b, 1
  %pass3 = and i1 %pass2, %check3
  %check4 = icmp eq i32 %p3, 1
  %pass4 = and i1 %pass3, %check4
  %check5 = icmp eq i32 %single, 1065353217
  %pass5 = and i1 %pass4, %check5
  %check6 = icmp eq i32 %f1, 1
  %pass6 = and i1 %pass5, %check6
  %check7 = icmp eq i32 %f2, 1
  %pass7 = and i1 %pass6, %check7
  %ok = zext i1 %pass7 to i32
  call void @lml_test_record(ptr @t_num, i32 %ok)
  ret void
}

@pair = private constant [4 x i16] [i16 97, i16 55357, i16 56832, i16 0]
@upper = private constant [2 x i16] [i16 937, i16 0]
@lower = private constant [2 x i16] [i16 969, i16 0]

@t_utf_size = private constant [15 x i8] c"core/utf_sizes\00"

define internal void @test_utf_sizes() nounwind {
entry:
  %out = alloca [4 x i16], align 2
  ; The same scalar pair needs five bytes or three wide units before NUL.
  %q8 = call i32 @lml_utf16_to_utf8_buf(ptr @pair, i32 -1, ptr null, i32 0)
  %q16 = call i32 @lml_utf8_to_utf16_buf(ptr @utf, i32 -1, ptr null, i32 0)
  %n8 = call i32 @lml_utf16_to_utf8_buf(ptr @pair, i32 3, ptr %out, i32 6)
  %n16 = call i32 @lml_utf8_to_utf16_buf(ptr @utf, i32 5, ptr %out, i32 4)
  %e8 = icmp eq i32 %q8, 5
  %e16 = icmp eq i32 %q16, 3
  %s8 = icmp eq i32 %n8, %q8
  %s16 = icmp eq i32 %n16, %q16
  %expected = and i1 %e8, %e16
  %actual = and i1 %s8, %s16
  %sizes = and i1 %expected, %actual
  ; Each slice stops inside the second scalar and needs a replacement.
  %short8 = call i32 @lml_utf16_to_utf8_buf(ptr @pair, i32 2, ptr null, i32 0)
  %short16 = call i32 @lml_utf8_to_utf16_buf(ptr @utf, i32 2, ptr null, i32 0)
  %r8 = icmp eq i32 %short8, 4
  %r16 = icmp eq i32 %short16, 2
  %replaced = and i1 %r8, %r16
  %checked = and i1 %sizes, %replaced
  store i16 77, ptr %out, align 2
  %zero8 = call i32 @lml_utf16_to_utf8_buf(ptr @pair, i32 3, ptr %out, i32 0)
  %zero16 = call i32 @lml_utf8_to_utf16_buf(ptr @utf, i32 5, ptr %out, i32 0)
  %guard = load i16, ptr %out, align 2
  %unchanged = icmp eq i16 %guard, 77
  %zero = or i32 %zero8, %zero16
  %empty = icmp eq i32 %zero, 0
  %guarded = and i1 %unchanged, %empty
  %all = and i1 %checked, %guarded
  %ok = zext i1 %all to i32
  call void @lml_test_record(ptr @t_utf_size, i32 %ok)
  ret void
}

define internal void @test_unicode() nounwind {
entry:
  %out = alloca [4 x i16], align 2
  %n = call i32 @lml_str_copy(ptr %out, i32 5, ptr @utf)
  %terminator = getelementptr i8, ptr %out, i64 1
  %tail = load i8, ptr %terminator, align 1
  %t = zext i8 %tail to i32
  %m = call i32 @lml_wstr_copy(ptr %out, i32 3, ptr @pair)
  %wide_end = getelementptr i16, ptr %out, i64 1
  %end = load i16, ptr %wide_end, align 2
  %w = zext i16 %end to i32
  %to8 = call i32 @lml_utf16_to_utf8_buf(ptr @pair, i32 3, ptr %out, i32 5)
  %to16 = call i32 @lml_utf8_to_utf16_buf(ptr @utf, i32 5, ptr %out, i32 3)
  %cut8 = icmp eq i32 %to8, 1
  %cut16 = icmp eq i32 %to16, 1
  %codec = and i1 %cut8, %cut16
  %eq = call i32 @lml_wstr_eq_bmp_icase(ptr @upper, ptr @lower)
  %find = call i32 @lml_wstr_find_bmp_icase(ptr @upper, ptr @lower)
  %len = call i32 @lml_wstr_lower_bmp_into(ptr @upper, i32 1, ptr %out, i32 1)
  %ch = load i16, ptr %out, align 2
  %omega = zext i16 %ch to i32
  %check0 = icmp eq i32 %n, 1
  %check1 = icmp eq i32 %t, 0
  %pass1 = and i1 %check0, %check1
  %check2 = icmp eq i32 %m, 1
  %pass2 = and i1 %pass1, %check2
  %check3 = icmp eq i32 %w, 0
  %pass3 = and i1 %pass2, %check3
  %check4 = icmp eq i32 %eq, 1
  %pass4 = and i1 %pass3, %check4
  %check5 = icmp eq i32 %find, 0
  %pass5 = and i1 %pass4, %check5
  %check6 = icmp eq i32 %len, 1
  %pass6 = and i1 %pass5, %check6
  %check7 = icmp eq i32 %omega, 969
  %pass7 = and i1 %pass6, %check7
  %valid = and i1 %pass7, %codec
  %ok = zext i1 %valid to i32
  call void @lml_test_record(ptr @t_utf, i32 %ok)
  ret void
}

; 62 -> 126 -> 188 bytes, crossing both 64 and 128 byte capacities.
define internal void @test_json_alias() nounwind {
entry:
  %buf = alloca %struct.LmlByteBuf, align 8
  %cur = alloca %struct.LmlJsonCursor, align 8
  call void @lml_buf_init(ptr %buf)
  %push = call i32 @lml_buf_push_cstr(ptr %buf, ptr @payload)
  %filled = icmp ne i32 %push, 0
  br i1 %filled, label %encode, label %fail
encode:
  %data = load ptr, ptr %buf, align 8
  %escape = call i32 @lml_json_append_escaped_string(ptr %buf, ptr %data, i32 62)
  %escaped = icmp ne i32 %escape, 0
  br i1 %escaped, label %parse, label %fail
parse:
  %base = load ptr, ptr %buf, align 8
  %quoted = getelementptr i8, ptr %base, i64 62
  call void @lml_json_init(ptr %cur, ptr %quoted, i32 64)
  %rc = call i32 @lml_json_parse_string_append_to_buf(ptr %cur, ptr %buf)
  %final = load ptr, ptr %buf, align 8
  %expected = getelementptr i8, ptr %final, i64 62
  %actual = load ptr, ptr %cur, align 8
  %rebased = icmp eq ptr %actual, %expected
  %lenp = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 1
  %len = load i32, ptr %lenp, align 4
  %full = icmp eq i32 %len, 188
  %valid = and i1 %rebased, %full
  br i1 %valid, label %compare, label %fail
compare:
  %tail = getelementptr i8, ptr %final, i64 126
  %eq = call i32 @lml_str_eq(ptr %tail, ptr @payload)
  %good = and i32 %eq, %rc
  br label %done
fail:
  br label %done
done:
  %ok = phi i32 [ 0, %fail ], [ %good, %compare ]
  call void @lml_buf_free(ptr %buf)
  call void @lml_test_record(ptr @t_alias, i32 %ok)
  ret void
}

@t_reserve = private unnamed_addr constant [24 x i8] c"core/reserve_additional\00"
@t_ascii_path = private unnamed_addr constant [20 x i8] c"core/ascii_and_path\00"
@t_counts = private unnamed_addr constant [14 x i8] c"test/counters\00"

%struct.LmlByteBuf64 = type { ptr, i64, i64 }
declare i32 @lml_buf_reserve_additional(ptr, i32)
declare void @lml_buf64_init(ptr)
declare i32 @lml_buf64_push_u8(ptr, i8)
declare i32 @lml_buf64_reserve_additional(ptr, i64)
declare void @lml_buf64_free(ptr)
declare i32 @lml_str_cmp_ascii_icase(ptr, ptr)
declare void @lml_path_normalize_separators_inplace(ptr)
declare i32 @lml_test_passed_count()
declare i32 @lml_test_failed_count()

; Asking for exactly the old capacity must still leave room for the prefix and NUL.
define internal void @test_reserve_additional() nounwind {
entry:
  %small = alloca %struct.LmlByteBuf, align 8
  %large = alloca %struct.LmlByteBuf64, align 8
  call void @lml_buf_init(ptr %small)
  call void @lml_buf64_init(ptr %large)
  %s0 = call i32 @lml_buf_push_cstr(ptr %small, ptr @d_abcd)
  %l0 = call i32 @lml_buf64_push_u8(ptr %large, i8 42)
  %sc = getelementptr %struct.LmlByteBuf, ptr %small, i32 0, i32 2
  %lc = getelementptr %struct.LmlByteBuf64, ptr %large, i32 0, i32 2
  %sn = load i32, ptr %sc, align 4
  %ln = load i64, ptr %lc, align 8
  %s1 = call i32 @lml_buf_reserve_additional(ptr %small, i32 %sn)
  %l1 = call i32 @lml_buf64_reserve_additional(ptr %large, i64 %ln)
  %start = and i32 %s0, %l0
  %grow = and i32 %s1, %l1
  %both = and i32 %start, %grow
  %ok = icmp eq i32 %both, 1
  br i1 %ok, label %check, label %done
check:
  %sx = call i32 @lml_buf_reserve_additional(ptr %small, i32 -1)
  %lx = call i32 @lml_buf64_reserve_additional(ptr %large, i64 9223372036854775807)
  %any = or i32 %sx, %lx
  %reject = icmp eq i32 %any, 0
  %s2 = load i32, ptr %sc, align 4
  %l2 = load i64, ptr %lc, align 8
  %smin = add i32 %sn, 5
  %lmin = add i64 %ln, 2
  %sok = icmp uge i32 %s2, %smin
  %lok = icmp uge i64 %l2, %lmin
  %room = and i1 %sok, %lok
  %sp = load ptr, ptr %small, align 8
  %lp = load ptr, ptr %large, align 8
  %match = call i32 @lml_str_eq(ptr %sp, ptr @d_abcd)
  %prefix = icmp eq i32 %match, 1
  %b = load i8, ptr %lp, align 1
  %same = icmp eq i8 %b, 42
  %bytes = and i1 %prefix, %same
  %valid = and i1 %room, %reject
  %pass = and i1 %bytes, %valid
  br label %done
done:
  %result = phi i1 [ false, %entry ], [ %pass, %check ]
  call void @lml_buf_free(ptr %small)
  call void @lml_buf64_free(ptr %large)
  %rc = zext i1 %result to i32
  call void @lml_test_record(ptr @t_reserve, i32 %rc)
  ret void
}

@cmp_lower = private constant [4 x i8] c"a\C3\A9\00"
@cmp_upper = private constant [4 x i8] c"A\C3\89\00"
@cmp_same = private constant [4 x i8] c"A\C3\A9\00"

define internal void @test_ascii_path() nounwind {
entry:
  %path = alloca [5 x i8], align 1
  store [5 x i8] c"abc/\00", ptr %path, align 1
  call void @lml_path_normalize_separators_inplace(ptr %path)
  %end = getelementptr i8, ptr %path, i32 3
  %c = load i8, ptr %end, align 1
  %trimmed = icmp eq i8 %c, 0
  %eq = call i32 @lml_str_cmp_ascii_icase(ptr @cmp_lower, ptr @cmp_same)
  %gt = call i32 @lml_str_cmp_ascii_icase(ptr @cmp_lower, ptr @cmp_upper)
  %ascii = icmp eq i32 %eq, 0
  %utf8 = icmp sgt i32 %gt, 0
  %cmp = and i1 %ascii, %utf8
  %ok = and i1 %trimmed, %cmp
  %rc = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_ascii_path, i32 %rc)
  ret void
}

define dso_local i32 @std_test_run() nounwind {
entry:
  %stdio_rc = call i32 @stdio_probe()
  %child = icmp sge i32 %stdio_rc, 0
  br i1 %child, label %child_exit, label %suite
child_exit:
  ret i32 %stdio_rc
suite:
  call void @lml_test_reset()
  call void @test_reserve_additional()
  call void @test_ascii_path()
  %passed = call i32 @lml_test_passed_count()
  %failed = call i32 @lml_test_failed_count()
  %sum = add i32 %passed, %failed
  %two = icmp eq i32 %sum, 2
  %counts = zext i1 %two to i32
  call void @lml_test_record(ptr @t_counts, i32 %counts)
  call void @test_core()
  call void @test_arena_oversized_retain()
  call void @test_os_random_bytes()
  call void @test_decimal()
  call void @test_utf_sizes()
  call void @test_unicode()
  call void @test_json()
  call void @test_json_alias()
  call void @test_collections()
  call void @test_streams()
  call void @check_std_handles()
  call void @test_values()
  call void @test_cli()
  call void @test_options()
  call void @test_quotes()
  call void @test_path()
  call void @test_native_path()
  call void @test_join_limit()
  call void @test_utf8_leaf()
  call void @test_core_math()
  call void @test_math_compress_all()
  %created = call i1 @setup_temp()
  br i1 %created, label %run, label %finish
run:
  call void @test_fs()
  call void @test_fs_extended()
  call void @test_std_platform_extra()
  %removed = call i32 @lml_fs_remove(ptr @std_temp)
  br label %finish
finish:
  %ok = phi i32 [ 0, %suite ], [ %removed, %run ]
  call void @lml_test_record(ptr @t_temp, i32 %ok)
  %rc = call i32 @lml_test_finish()
  ret i32 %rc
}

@t_arena_retain = private constant [25 x i8] c"core/arena_retain_cur\00\00\00\00"
@t_os_random = private constant [21 x i8] c"core/os_random_bytes\00"
declare void @lml_arena_reset(ptr)
declare i32 @lml_os_random_bytes(ptr, i64)

; Verify oversized allocations (both fresh alloc_new and recycled fl_take) link
; behind arena->current when cur has more remaining space, avoiding extra blocks.
define internal void @test_arena_oversized_retain() nounwind {
entry:
  %ar = alloca %struct.LmlArena, align 8
  %ar2 = alloca %struct.LmlArena, align 8
  %totp = getelementptr %struct.LmlArena, ptr %ar, i64 0, i32 3
  %totp2 = getelementptr %struct.LmlArena, ptr %ar2, i64 0, i32 3

  ; Path 1: alloc_new oversized allocation between two small allocations.
  call void @lml_arena_init(ptr %ar, i64 4096)
  %p1 = call ptr @lml_arena_alloc(ptr %ar, i64 64, i64 16)
  %big = call ptr @lml_arena_alloc(ptr %ar, i64 8192, i64 16)
  %t_mid = load i64, ptr %totp, align 8
  %p2 = call ptr @lml_arena_alloc(ptr %ar, i64 64, i64 16)
  %t_end = load i64, ptr %totp, align 8
  %a1 = ptrtoaddr ptr %p1 to i64
  %a2 = ptrtoaddr ptr %p2 to i64
  %diff1 = sub i64 %a2, %a1
  call void @lml_arena_free(ptr %ar)

  ; Path 2: fl_take recycled block with 0 remaining space preserves cur.
  call void @lml_arena_init(ptr %ar2, i64 4096)
  %x1 = call ptr @lml_arena_alloc(ptr %ar2, i64 64, i64 16)
  %x2 = call ptr @lml_arena_alloc(ptr %ar2, i64 4096, i64 16)
  %t2_base = load i64, ptr %totp2, align 8
  call void @lml_arena_reset(ptr %ar2)
  %q1 = call ptr @lml_arena_alloc(ptr %ar2, i64 64, i64 16)
  %qbig = call ptr @lml_arena_alloc(ptr %ar2, i64 4096, i64 16)
  %q2 = call ptr @lml_arena_alloc(ptr %ar2, i64 64, i64 16)
  %t2_end = load i64, ptr %totp2, align 8
  %qa1 = ptrtoaddr ptr %q1 to i64
  %qa2 = ptrtoaddr ptr %q2 to i64
  %diff2 = sub i64 %qa2, %qa1
  call void @lml_arena_free(ptr %ar2)

  %nn0 = icmp ne ptr %p1, null
  %nn1 = icmp ne ptr %big, null
  %nn2 = icmp ne ptr %p2, null
  %nn3 = icmp ne ptr %q1, null
  %nn4 = icmp ne ptr %qbig, null
  %nn5 = icmp ne ptr %q2, null
  %c_tot1 = icmp eq i64 %t_mid, %t_end
  %c_d1 = icmp eq i64 %diff1, 64
  %c_tot2 = icmp eq i64 %t2_base, %t2_end
  %c_d2 = icmp eq i64 %diff2, 64
  %k0 = and i1 %nn0, %nn1
  %k1 = and i1 %nn2, %nn3
  %k2 = and i1 %nn4, %nn5
  %k3 = and i1 %c_tot1, %c_d1
  %k4 = and i1 %c_tot2, %c_d2
  %k01 = and i1 %k0, %k1
  %k23 = and i1 %k2, %k3
  %k03 = and i1 %k01, %k23
  %all = and i1 %k03, %k4
  %res = zext i1 %all to i32
  call void @lml_test_record(ptr @t_arena_retain, i32 %res)
  ret void
}

define internal void @test_os_random_bytes() nounwind {
entry:
  %a = alloca [16 x i8], align 8
  %b = alloca [16 x i8], align 8
  store [16 x i8] zeroinitializer, ptr %a, align 8
  store [16 x i8] zeroinitializer, ptr %b, align 8
  %z_null = call i32 @lml_os_random_bytes(ptr null, i64 0)
  %z_buf = call i32 @lml_os_random_bytes(ptr %a, i64 0)
  %neg = call i32 @lml_os_random_bytes(ptr %a, i64 -1)
  %null_pos = call i32 @lml_os_random_bytes(ptr null, i64 16)
  %r1 = call i32 @lml_os_random_bytes(ptr %a, i64 16)
  %r2 = call i32 @lml_os_random_bytes(ptr %b, i64 16)
  %a0 = load i64, ptr %a, align 8
  %ap1 = getelementptr i64, ptr %a, i64 1
  %a1 = load i64, ptr %ap1, align 8
  %b0 = load i64, ptr %b, align 8
  %bp1 = getelementptr i64, ptr %b, i64 1
  %b1 = load i64, ptr %bp1, align 8
  %a_or = or i64 %a0, %a1
  %b_or = or i64 %b0, %b1
  %x0 = xor i64 %a0, %b0
  %x1 = xor i64 %a1, %b1
  %diff = or i64 %x0, %x1
  %a_nz = icmp ne i64 %a_or, 0
  %b_nz = icmp ne i64 %b_or, 0
  %dist = icmp ne i64 %diff, 0
  %ok_z = and i32 %z_null, %z_buf
  %ok_r = and i32 %r1, %r2
  %ok_pos = and i32 %ok_z, %ok_r
  %bad_or = or i32 %neg, %null_pos
  %c_ok = icmp eq i32 %ok_pos, 1
  %c_bad = icmp eq i32 %bad_or, 0
  %p0 = and i1 %c_ok, %c_bad
  %p1 = and i1 %a_nz, %b_nz
  %p2 = and i1 %p0, %p1
  %all = and i1 %p2, %dist
  %res = zext i1 %all to i32
  call void @lml_test_record(ptr @t_os_random, i32 %res)
  ret void
}

; Run the redirected child only when the external test explicitly requests it.
@stdio_env = private constant [15 x i8] c"LML_TEST_STDIO\00"
@stdio_err = private constant [4 x i8] c"S\00E\0A"
@stdio_test = private constant [15 x i8] c"fs/std_handles\00"
declare i64 @lml_fs_std_handle(i32)

define internal void @check_std_handles() nounwind {
entry:
  %lo = call i64 @lml_fs_std_handle(i32 -1)
  %hi = call i64 @lml_fs_std_handle(i32 3)
  %large = call i64 @lml_fs_std_handle(i32 -2147483648)
  %a = icmp eq i64 %lo, -22
  %b = icmp eq i64 %hi, -22
  %c = icmp eq i64 %large, -22
  %ab = and i1 %a, %b
  %ok = and i1 %ab, %c
  %pass = zext i1 %ok to i32
  call void @lml_test_record(ptr @stdio_test, i32 %pass)
  ret void
}

define internal i32 @stdio_probe() nounwind {
entry:
  %env_buf = alloca [2 x i8], align 1
  %bytes = alloca [257 x i8], align 1
  %present = call i32 @lml_fs_get_env(ptr @stdio_env, ptr %env_buf, i32 2)
  %set = icmp ne i32 %present, 0
  br i1 %set, label %check, label %skip
check:
  %value = load i8, ptr %env_buf
  %enabled = icmp eq i8 %value, 49
  br i1 %enabled, label %start, label %skip
skip:
  ret i32 -1
start:
  %in = call i64 @lml_fs_std_handle(i32 0)
  %out = call i64 @lml_fs_std_handle(i32 1)
  %err = call i64 @lml_fs_std_handle(i32 2)
  %io = or i64 %in, %out
  %all = or i64 %io, %err
  %failed = icmp slt i64 %all, 0
  br i1 %failed, label %bad, label %read
read:
  %n = call i64 @lml_fs_read(i64 %in, ptr %bytes, i64 257)
  %eof = icmp eq i64 %n, 0
  br i1 %eof, label %finish, label %status
status:
  %bad_read = icmp ugt i64 %n, 257
  br i1 %bad_read, label %bad, label %write
write:
  %sent = call i64 @lml_fs_write(i64 %out, ptr %bytes, i64 %n)
  %full = icmp eq i64 %sent, %n
  br i1 %full, label %read, label %bad
finish:
  %marker = call i64 @lml_fs_write(i64 %err, ptr @stdio_err, i64 4)
  %short = icmp ne i64 %marker, 4
  %rc = zext i1 %short to i32
  ret i32 %rc
bad:
  ret i32 1
}
