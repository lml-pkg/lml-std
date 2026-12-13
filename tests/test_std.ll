; tests/test_std.ll -- Cross-platform unit tests for
; lml-pkg/lml-std packages (core, json, fs, test), plus platform
; hook @test_std_platform_extra (tests/test_win.ll, tests/test_linux.ll, or tests/test_macos.ll).

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlJsonCursor = type { ptr, i32, i32 }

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
declare i32 @lml_str_append(ptr, i32, ptr)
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

declare void @test_std_platform_extra()
declare void @test_math_compress_all()

@t_core_buf = private unnamed_addr constant [17 x i8] c"core/bytebuf_hex\00", align 1
@t_core_math = private unnamed_addr constant [15 x i8] c"core/math_pack\00", align 1
@t_core_str = private unnamed_addr constant [16 x i8] c"core/str_basics\00", align 1
@t_core_utf = private unnamed_addr constant [21 x i8] c"core/utf8_utf16_surr\00", align 1
@t_core_bad = private unnamed_addr constant [24 x i8] c"core/utf8_overlong_surr\00", align 1
@t_json_esc = private unnamed_addr constant [19 x i8] c"json/escape_string\00", align 1
@t_json_prs = private unnamed_addr constant [24 x i8] c"json/parse_surr_num_skp\00", align 1
@t_json_lsr = private unnamed_addr constant [25 x i8] c"json/lone_surrogate_fffd\00", align 1
@t_fs_dirs = private unnamed_addr constant [16 x i8] c"fs/env_and_dirs\00", align 1
@t_fs_io = private unnamed_addr constant [24 x i8] c"fs/mkdir_atomic_read_io\00", align 1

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

@d_fs_sub = private unnamed_addr constant [17 x i8] c"/lml_fs_test/sub\00", align 1
@d_fs_fa = private unnamed_addr constant [7 x i8] c"/a.txt\00", align 1
@d_fs_fb = private unnamed_addr constant [7 x i8] c"/b.txt\00", align 1
@d_fs_p1 = private unnamed_addr constant [14 x i8] c"hello atomic!\00", align 1
@d_fs_p2 = private unnamed_addr constant [3 x i8] c"v2\00", align 1

define internal void @test_core() minsize optsize nounwind {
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
  ret void
}

define internal void @test_fs() minsize optsize nounwind {
entry:
  %cfg = alloca [1024 x i8], align 1
  %run = alloca [1024 x i8], align 1
  %exe = alloca [1024 x i8], align 1
  %dir = alloca [1024 x i8], align 1
  %fa = alloca [1024 x i8], align 1
  %fb = alloca [1024 x i8], align 1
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

  %c1 = call i32 @lml_str_copy(ptr %dir, i32 1024, ptr %run)
  %c2 = call i32 @lml_str_append(ptr %dir, i32 1024, ptr @d_fs_sub)
  %mk = call i32 @lml_fs_mkdir_p(ptr %dir, i32 448)
  %isd = call i32 @lml_fs_is_dir(ptr %dir)

  %ca1 = call i32 @lml_str_copy(ptr %fa, i32 1024, ptr %dir)
  %ca2 = call i32 @lml_str_append(ptr %fa, i32 1024, ptr @d_fs_fa)
  %cb1 = call i32 @lml_str_copy(ptr %fb, i32 1024, ptr %dir)
  %cb2 = call i32 @lml_str_append(ptr %fb, i32 1024, ptr @d_fs_fb)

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
