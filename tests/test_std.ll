; tests/test_std.ll -- Cross-platform unit tests for
; lml-pkg/lml-std packages (core, json, gfx portable canvas, test), plus platform
; hook @test_std_platform_extra (tests/test_win.ll, tests/test_linux.ll, or tests/test_macos.ll).

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlJsonCursor = type { ptr, i32, i32 }
%struct.LmlCanvas = type { ptr, i32, i32, i32, i32, i32, i32, i32 }

; lml/test
declare void @lml_test_reset()
declare void @lml_test_record(ptr, i32)
declare i32 @lml_test_finish()

; lml/core
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_cstr(ptr, ptr)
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
declare void @lml_str_trim_inplace(ptr)
declare i32 @lml_wstr_copy(ptr, i32, ptr)
declare i32 @lml_utf8_to_utf16_buf(ptr, i32, ptr, i32)
declare i32 @lml_utf16_to_utf8_buf(ptr, i32, ptr, i32)

; lml/json
declare i32 @lml_json_append_escaped_string(ptr, ptr, i32)
declare void @lml_json_init(ptr, ptr, i32)
declare i32 @lml_json_expect_char(ptr, i32)
declare i32 @lml_json_parse_string(ptr, ptr)
declare i32 @lml_json_parse_bool(ptr, ptr)
declare i32 @lml_json_parse_i64(ptr, ptr)
declare i32 @lml_json_skip_value(ptr, i32)

; lml/gfx (portable SDF canvas)
declare i32 @lml_color_to_colorref(i32)
declare i32 @lml_color_scaled(i32, float)
declare i32 @lml_color_over(i32, float, i32)
declare float @lml_relative_luminance(i32)
declare void @lml_canvas_init(ptr, ptr, i32, i32, i32)
declare void @lml_canvas_set_clip(ptr, i32, i32, i32, i32)
declare void @lml_canvas_clear(ptr, i32)
declare void @lml_canvas_fill_rect(ptr, float, float, float, float, i32, float)
declare void @lml_canvas_stroke_rrect(ptr, float, float, float, float, float, float, i32, float)

declare void @test_std_platform_extra()

@t_core_buf = private unnamed_addr constant [17 x i8] c"core/bytebuf_hex\00", align 1
@t_core_math = private unnamed_addr constant [15 x i8] c"core/math_pack\00", align 1
@t_core_str = private unnamed_addr constant [16 x i8] c"core/str_basics\00", align 1
@t_core_utf = private unnamed_addr constant [21 x i8] c"core/utf8_utf16_surr\00", align 1
@t_core_bad = private unnamed_addr constant [24 x i8] c"core/utf8_overlong_surr\00", align 1
@t_json_esc = private unnamed_addr constant [19 x i8] c"json/escape_string\00", align 1
@t_json_prs = private unnamed_addr constant [24 x i8] c"json/parse_surr_num_skp\00", align 1
@t_json_lsr = private unnamed_addr constant [25 x i8] c"json/lone_surrogate_fffd\00", align 1
@t_gfx_col = private unnamed_addr constant [19 x i8] c"gfx/color_lum_math\00", align 1
@t_gfx_sdf = private unnamed_addr constant [23 x i8] c"gfx/sdf_canvas_clipped\00", align 1
@t_gfx_r0  = private unnamed_addr constant [20 x i8] c"gfx/stroke_rrect_r0\00", align 1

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

define internal void @test_core() minsize optsize {
entry:
  %buf = alloca %struct.LmlByteBuf, align 8
  %sbuf = alloca [32 x i8], align 1
  %wbuf = alloca [16 x i16], align 2
  %wcut = alloca [4 x i16], align 2
  %u8out = alloca [16 x i8], align 1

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
  ret void
}

define internal void @test_json() minsize optsize {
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
  ret void
}

define internal void @test_gfx() minsize optsize {
entry:
  %pixels = alloca [1024 x i32], align 4
  %cv = alloca %struct.LmlCanvas, align 8

  %cr = call i32 @lml_color_to_colorref(i32 1122867)
  %sc = call i32 @lml_color_scaled(i32 8405024, float 5.000000e-01)
  %ov = call i32 @lml_color_over(i32 16777215, float 5.000000e-01, i32 0)
  %l0 = call float @lml_relative_luminance(i32 0)
  %l1 = call float @lml_relative_luminance(i32 16777215)
  %k1 = icmp eq i32 %cr, 3351057
  %k2 = icmp eq i32 %sc, 4202512
  %k3 = icmp eq i32 %ov, 8421504
  %k4 = fcmp oeq float %l0, 0.0
  %k5 = fcmp ogt float %l1, 0x3FEE666660000000
  %ka = and i1 %k1, %k2
  %kb = and i1 %k3, %k4
  %kc = and i1 %ka, %kb
  %kok = and i1 %kc, %k5
  %koki = zext i1 %kok to i32
  call void @lml_test_record(ptr @t_gfx_col, i32 %koki)

  call void @lml_canvas_init(ptr %cv, ptr %pixels, i32 24, i32 24, i32 32)
  call void @lml_canvas_clear(ptr %cv, i32 0)
  call void @lml_canvas_stroke_rrect(ptr %cv, float 2.0, float 2.0, float 22.0, float 22.0, float 4.0, float 2.0, i32 16777215, float 1.0)
  %p_ctr = getelementptr i32, ptr %pixels, i64 396
  %v_ctr = load i32, ptr %p_ctr, align 4
  %p_edg = getelementptr i32, ptr %pixels, i64 76
  %v_edg = load i32, ptr %p_edg, align 4
  call void @lml_canvas_set_clip(ptr %cv, i32 0, i32 0, i32 8, i32 8)
  call void @lml_canvas_fill_rect(ptr %cv, float 0.0, float 0.0, float 24.0, float 24.0, i32 16711680, float 1.0)
  %v_ctr2 = load i32, ptr %p_ctr, align 4
  %p_in = getelementptr i32, ptr %pixels, i64 33
  %v_in = load i32, ptr %p_in, align 4
  %g1 = icmp eq i32 %v_ctr, -16777216
  %g2 = icmp eq i32 %v_edg, -1
  %g3 = icmp eq i32 %v_ctr2, -16777216
  %g4 = icmp eq i32 %v_in, -65536
  %ga = and i1 %g1, %g2
  %gb = and i1 %g3, %g4
  %gok = and i1 %ga, %gb
  %goki = zext i1 %gok to i32
  call void @lml_test_record(ptr @t_gfx_sdf, i32 %goki)

  ; Regression: stroke_rrect with r=0 (< margin) must draw top & bottom edge centers
  call void @lml_canvas_init(ptr %cv, ptr %pixels, i32 24, i32 24, i32 32)
  call void @lml_canvas_clear(ptr %cv, i32 0)
  call void @lml_canvas_stroke_rrect(ptr %cv, float 2.0, float 2.0, float 22.0, float 22.0, float 0.0, float 2.0, i32 16777215, float 1.0)
  %r0_top = load i32, ptr %p_edg, align 4 ; (12, 2)
  %p_bot = getelementptr i32, ptr %pixels, i64 684 ; (12, 21)
  %r0_bot = load i32, ptr %p_bot, align 4
  %r0_mid = load i32, ptr %p_ctr, align 4 ; (12, 12)
  %rk1 = icmp eq i32 %r0_top, -1
  %rk2 = icmp eq i32 %r0_bot, -1
  %rk3 = icmp eq i32 %r0_mid, -16777216
  %rka = and i1 %rk1, %rk2
  %rkok = and i1 %rka, %rk3
  %rkoki = zext i1 %rkok to i32
  call void @lml_test_record(ptr @t_gfx_r0, i32 %rkoki)
  ret void
}

define dso_local i32 @std_test_run() minsize optsize {
entry:
  call void @lml_test_reset()
  call void @test_core()
  call void @test_json()
  call void @test_gfx()
  call void @test_std_platform_extra()
  %rc = call i32 @lml_test_finish()
  ret i32 %rc
}
