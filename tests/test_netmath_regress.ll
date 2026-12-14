; tests/test_netmath_regress.ll -- Comprehensive regression suite for lml/compress,
; lml/math (f64/f32), and lml/http (Linux backend: security, framing, loopback TCP).
; Standalone dynamic Linux executable (entry @main); links with lml/core, lml/math,
; lml/compress, lml/http, lml/test, -lssl, -lcrypto.

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlHttpSession = type { ptr }

; lml/test
declare void @lml_test_reset()
declare void @lml_test_record(ptr, i32)
declare i32 @lml_test_finish()

; lml/core
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare void @lml_free(ptr)
declare i32 @lml_str_eq(ptr, ptr)

; lml/compress
declare i32 @lml_crc32(ptr, i64, i32)
declare i32 @lml_adler32(ptr, i64)
declare i32 @lml_inflate_raw(ptr, i64, ptr, i64, ptr)
declare i32 @lml_deflate_raw(ptr, i64, ptr, i64, ptr)
declare i32 @lml_zlib_decompress(ptr, i64, ptr, i64, ptr)
declare i32 @lml_gzip_decompress(ptr, i64, ptr, ptr)
declare i32 @lml_gzip_decompress_capped(ptr, i64, i64, ptr, ptr)

; lml/math
declare double @lml_cbrt(double)
declare double @lml_hypot(double, double)
declare float @lml_hypotf(float, float)
declare double @lml_sin(double)
declare double @lml_cos(double)
declare double @lml_tan(double)
declare float @lml_sinf(float)
declare float @lml_cosf(float)
declare float @lml_tanf(float)
declare double @lml_pow(double, double)
declare double @lml_exp(double)
declare double @llvm.fabs.f64(double)

; lml/http
declare void @lml_http_session_init(ptr)
declare ptr @lml_http_session_get(ptr, ptr)
declare void @lml_http_session_close(ptr)
declare i32 @lml_http_request_u8(ptr, ptr, ptr, ptr, i16, i32, ptr, ptr, ptr, i32, i32, ptr, ptr, ptr)
declare i32 @lml_http_request(ptr, ptr, ptr, ptr, i16, i32, ptr, ptr, ptr, i32, i32, ptr, ptr, ptr)

; POSIX libc (for loopback mock HTTP server & SIGPIPE disposition verification)
declare ptr @memset(ptr, i32, i64)
declare i32 @socket(i32, i32, i32)
declare i32 @setsockopt(i32, i32, i32, ptr, i32)
declare i32 @bind(i32, ptr, i32)
declare i32 @getsockname(i32, ptr, ptr)
declare i32 @listen(i32, i32)
declare i32 @accept(i32, ptr, ptr)
declare i64 @recv(i32, ptr, i64, i32)
declare i64 @send(i32, ptr, i64, i32)
declare i32 @close(i32)
declare i32 @fork()
declare i32 @waitpid(i32, ptr, i32)
declare void @_exit(i32)
declare i32 @sigaction(i32, ptr, ptr)

; Test names
@t_gz_bomb    = private unnamed_addr constant [24 x i8] c"compress/gzip_4gib_bomb\00", align 1
@t_gz_isize0  = private unnamed_addr constant [25 x i8] c"compress/gzip_isize0_cap\00", align 1
@t_gz_isize   = private unnamed_addr constant [29 x i8] c"compress/gzip_isize_mismatch\00", align 1
@t_def_trunc  = private unnamed_addr constant [30 x i8] c"compress/deflate_trunc_stream\00", align 1
@t_huff_cinfo = private unnamed_addr constant [30 x i8] c"compress/cinfo_hlit_kraft_chk\00", align 1
@t_def_crc    = private unnamed_addr constant [27 x i8] c"compress/deflate_raw_crc32\00", align 1
@t_math_cbrt  = private unnamed_addr constant [20 x i8] c"math/cbrt_large_neg\00", align 1
@t_math_hypot = private unnamed_addr constant [19 x i8] c"math/hypot_nan_inf\00", align 1
@t_math_trig  = private unnamed_addr constant [29 x i8] c"math/trig_payne_hanek_negzer\00", align 1
@t_math_pow   = private unnamed_addr constant [26 x i8] c"math/pow_ieee754_accuracy\00", align 1
@t_math_exp   = private unnamed_addr constant [23 x i8] c"math/exp_edge_boundary\00", align 1
@t_http_crlf  = private unnamed_addr constant [27 x i8] c"http/crlf_and_param_reject\00", align 1
@t_http_proto = private unnamed_addr constant [30 x i8] c"http/loopback_cl_100_te_chunk\00", align 1
@t_http_u16   = private unnamed_addr constant [28 x i8] c"http/utf16_long_and_sigpipe\00", align 1

; Compress test vectors
@gz_bomb_4g = private unnamed_addr constant [19 x i8] [
  i8 31, i8 -117, i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3,
  i8 -1, i8 0, i8 0, i8 0, i8 0, i8 -1, i8 -1, i8 -1, i8 -1
], align 1
@gz_bomb_256m = private unnamed_addr constant [19 x i8] [
  i8 31, i8 -117, i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 3,
  i8 -1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 16
], align 1
@gz_isize0_64 = private unnamed_addr constant [24 x i8] [
  i8 31, i8 -117, i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 2, i8 -1,
  i8 115, i8 116, i8 -92, i8 12, i8 0, i8 0, i8 60, i8 98, i8 76, i8 65,
  i8 0, i8 0, i8 0, i8 0
], align 1
@gz_isize_bad = private unnamed_addr constant [25 x i8] [
  i8 31, i8 -117, i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 2, i8 -1,
  i8 -53, i8 72, i8 -51, i8 -55, i8 -55, i8 7, i8 0,
  i8 -122, i8 -90, i8 16, i8 54, i8 64, i8 66, i8 15, i8 0
], align 1
@gz_empty_ok = private unnamed_addr constant [20 x i8] [
  i8 31, i8 -117, i8 8, i8 0, i8 0, i8 0, i8 0, i8 0, i8 2, i8 -1,
  i8 3, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0
], align 1
@z_trunc_stored = private unnamed_addr constant [11 x i8] [
  i8 120, i8 1, i8 1, i8 5, i8 0, i8 -6, i8 -1, i8 0, i8 5, i8 0, i8 1
], align 1
@z_trunc_fixed = private unnamed_addr constant [7 x i8] [
  i8 120, i8 1, i8 3, i8 0, i8 0, i8 0, i8 1
], align 1
@z_cinfo8 = private unnamed_addr constant [13 x i8] [
  i8 -120, i8 28, i8 -53, i8 72, i8 -51, i8 -55, i8 -55, i8 7, i8 0, i8 6, i8 44, i8 2, i8 21
], align 1
@raw_hlit287 = private unnamed_addr constant [12 x i8] [
  i8 -11, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0
], align 1
@raw_hdist31 = private unnamed_addr constant [12 x i8] [
  i8 5, i8 30, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0
], align 1
@raw_kraft_ov = private unnamed_addr constant [12 x i8] [
  i8 5, i8 0, i8 -110, i8 4, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0
], align 1
@raw_kraft_in = private unnamed_addr constant [12 x i8] [
  i8 5, i8 0, i8 2, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0
], align 1
@s_raw_pay = private unnamed_addr constant [61 x i8] c"ABCDABCDABCDABCD01234567890123456789repeated_deflate_payload\00", align 1
@s_123456789 = private unnamed_addr constant [10 x i8] c"123456789\00", align 1

; HTTP test strings & crafted server responses
@s_get        = private unnamed_addr constant [4 x i8] c"GET\00", align 1
@s_post       = private unnamed_addr constant [5 x i8] c"POST\00", align 1
@s_127        = private unnamed_addr constant [10 x i8] c"127.0.0.1\00", align 1
@s_ua         = private unnamed_addr constant [7 x i8] c"reg/1\0A\00", align 1
@s_ua_ok      = private unnamed_addr constant [6 x i8] c"reg/1\00", align 1
@s_p_ok       = private unnamed_addr constant [4 x i8] c"/ok\00", align 1
@s_p_crlf     = private unnamed_addr constant [21 x i8] c"/ok\0D\0AX-Injected: yes\00", align 1
@s_h_crlf     = private unnamed_addr constant [20 x i8] c"127.0.0.1\0D\0AX-Bad: 1\00", align 1
@s_v_crlf     = private unnamed_addr constant [6 x i8] c"GET\0D\0A\00", align 1
@s_hdr_smug   = private unnamed_addr constant [19 x i8] c"X-A: 1\0D\0A\0D\0ASMUGGLED\00", align 1
@s_hdr_barelf = private unnamed_addr constant [14 x i8] c"X-A: 1\0AX-B: 2\00", align 1
@s_hdr_nocol  = private unnamed_addr constant [11 x i8] c"BadNoColon\00", align 1
@s_body_abc   = private unnamed_addr constant [4 x i8] c"abc\00", align 1
@s_exp_hello  = private unnamed_addr constant [6 x i8] c"hello\00", align 1
@s_exp_plain  = private unnamed_addr constant [6 x i8] c"PLAIN\00", align 1
@s_exp_ok     = private unnamed_addr constant [3 x i8] c"OK\00", align 1
@s_exp_hw     = private unnamed_addr constant [12 x i8] c"hello world\00", align 1
@s_exp_long   = private unnamed_addr constant [5 x i8] c"LONG\00", align 1

@w_get  = private unnamed_addr constant [4 x i16] [i16 71, i16 69, i16 84, i16 0], align 2
@w_127  = private unnamed_addr constant [10 x i16] [i16 49, i16 50, i16 55, i16 46, i16 48, i16 46, i16 48, i16 46, i16 49, i16 0], align 2
@w_ua   = private unnamed_addr constant [6 x i16] [i16 114, i16 101, i16 103, i16 47, i16 49, i16 0], align 2

; 11 sequential mock server HTTP/1.1 responses
@resp_0_ok      = private unnamed_addr constant [43 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length: 5\0D\0A\0D\0Ahello", align 1
@resp_1_trunc   = private unnamed_addr constant [47 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length: 10000\0D\0A\0D\0Ahello", align 1
@resp_2_trunc0  = private unnamed_addr constant [38 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length: 5\0D\0A\0D\0A", align 1
@resp_3_xte     = private unnamed_addr constant [73 x i8] c"HTTP/1.1 200 OK\0D\0AX-Transfer-Encoding: chunked\0D\0AContent-Length: 5\0D\0A\0D\0APLAIN", align 1
@resp_4_100     = private unnamed_addr constant [65 x i8] c"HTTP/1.1 100 Continue\0D\0A\0D\0AHTTP/1.1 200 OK\0D\0AContent-Length: 2\0D\0A\0D\0AOK", align 1
@resp_5_chk_ok  = private unnamed_addr constant [87 x i8] c"HTTP/1.1 200 OK\0D\0ATransfer-Encoding: chunked\0D\0A\0D\0A5;ext=1\0D\0Ahello\0D\0A6\0D\0A world\0D\0A0\0D\0AX-T: 1\0D\0A\0D\0A", align 1
@resp_6_chk_b1  = private unnamed_addr constant [72 x i8] c"HTTP/1.1 200 OK\0D\0ATransfer-Encoding: chunked\0D\0A\0D\0A5garbage\0Ahello\0D\0A0garbage\0A", align 1
@resp_7_chk_b2  = private unnamed_addr constant [60 x i8] c"HTTP/1.1 200 OK\0D\0ATransfer-Encoding: chunked\0D\0A\0D\0A5\0D\0Ahello\0D\0A0\0D\0A", align 1
@resp_8_chk_b3  = private unnamed_addr constant [61 x i8] c"HTTP/1.1 200 OK\0D\0ATransfer-Encoding: chunked\0D\0A\0D\0A5\0D\0Ahello\0A0\0D\0A\0D\0A", align 1
@resp_9_dup_cl  = private unnamed_addr constant [62 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length: 5\0D\0AContent-Length: 6\0D\0A\0D\0Ahello", align 1
@resp_10_long   = private unnamed_addr constant [42 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length: 4\0D\0A\0D\0ALONG", align 1
@resp_10_bad    = private unnamed_addr constant [42 x i8] c"HTTP/1.1 400 Bad\0D\0AContent-Length: 3\0D\0A\0D\0ABAD", align 1

; ============================================================================
; ULP comparison helpers (exact IEEE-754 ordered integer distance)
; ============================================================================

define internal i1 @ulp64_le(double %got, i64 %exp_bits, i64 %max_ulp) nounwind {
entry:
  %is_nan = fcmp uno double %got, %got
  br i1 %is_nan, label %ret_f, label %cmp
cmp:
  %gb = bitcast double %got to i64
  %gn = icmp slt i64 %gb, 0
  %en = icmp slt i64 %exp_bits, 0
  %g_flip = sub i64 -9223372036854775808, %gb
  %e_flip = sub i64 -9223372036854775808, %exp_bits
  %go = select i1 %gn, i64 %g_flip, i64 %gb
  %eo = select i1 %en, i64 %e_flip, i64 %exp_bits
  %d1 = sub i64 %go, %eo
  %d2 = sub i64 %eo, %go
  %ge = icmp sge i64 %go, %eo
  %dist = select i1 %ge, i64 %d1, i64 %d2
  %ok = icmp ule i64 %dist, %max_ulp
  ret i1 %ok
ret_f:
  ret i1 false
}

define internal i1 @ulp32_le(float %got, i32 %exp_bits, i32 %max_ulp) nounwind {
entry:
  %is_nan = fcmp uno float %got, %got
  br i1 %is_nan, label %ret_f, label %cmp
cmp:
  %gb = bitcast float %got to i32
  %gn = icmp slt i32 %gb, 0
  %en = icmp slt i32 %exp_bits, 0
  %g_flip = sub i32 -2147483648, %gb
  %e_flip = sub i32 -2147483648, %exp_bits
  %go = select i1 %gn, i32 %g_flip, i32 %gb
  %eo = select i1 %en, i32 %e_flip, i32 %exp_bits
  %d1 = sub i32 %go, %eo
  %d2 = sub i32 %eo, %go
  %ge = icmp sge i32 %go, %eo
  %dist = select i1 %ge, i32 %d1, i32 %d2
  %ok = icmp ule i32 %dist, %max_ulp
  ret i1 %ok
ret_f:
  ret i1 false
}

; ============================================================================
; 1. lml/compress Regression Tests (C1, C2, H5, L1)
; ============================================================================

define internal void @test_compress_regress() nounwind {
entry:
  %out_p = alloca ptr, align 8
  %out_l = alloca i64, align 8
  %obuf = alloca [256 x i8], align 8
  %cbuf = alloca [256 x i8], align 8
  %clen = alloca i64, align 8

  ; C1a: Gzip 19-byte 4 GiB bomb & 256 MiB ISIZE bomb rejected immediately
  store ptr null, ptr %out_p, align 8
  store i64 0, ptr %out_l, align 8
  %r_b4g = call i32 @lml_gzip_decompress(ptr @gz_bomb_4g, i64 19, ptr %out_p, ptr %out_l)
  %r_b256 = call i32 @lml_gzip_decompress_capped(ptr @gz_bomb_256m, i64 19, i64 268435456, ptr %out_p, ptr %out_l)
  %b0 = icmp eq i32 %r_b4g, 0
  %b1 = icmp eq i32 %r_b256, 0
  %bomb_ok = and i1 %b0, %b1
  %bomb_i = zext i1 %bomb_ok to i32
  call void @lml_test_record(ptr @t_gz_bomb, i32 %bomb_i)

  ; C1b: ISIZE=0 64-byte payload cannot bypass max_out=10
  %r_is0 = call i32 @lml_gzip_decompress_capped(ptr @gz_isize0_64, i64 24, i64 10, ptr %out_p, ptr %out_l)
  %is0_ok = icmp eq i32 %r_is0, 0
  %is0_i = zext i1 %is0_ok to i32
  call void @lml_test_record(ptr @t_gz_isize0, i32 %is0_i)

  ; C1c: ISIZE mismatch rejected + valid 0-byte empty gzip succeeds
  %r_mis = call i32 @lml_gzip_decompress(ptr @gz_isize_bad, i64 25, ptr %out_p, ptr %out_l)
  %mis_ok = icmp eq i32 %r_mis, 0
  store ptr null, ptr %out_p, align 8
  store i64 99, ptr %out_l, align 8
  %r_emp = call i32 @lml_gzip_decompress(ptr @gz_empty_ok, i64 20, ptr %out_p, ptr %out_l)
  %emp_p = load ptr, ptr %out_p, align 8
  %emp_l = load i64, ptr %out_l, align 8
  %emp_ok0 = icmp ne i32 %r_emp, 0
  %emp_ok1 = icmp eq i64 %emp_l, 0
  %emp_ok2 = icmp ne ptr %emp_p, null
  call void @lml_free(ptr %emp_p)
  %ie0 = and i1 %mis_ok, %emp_ok0
  %ie1 = and i1 %emp_ok1, %emp_ok2
  %ie_ok = and i1 %ie0, %ie1
  %ie_i = zext i1 %ie_ok to i32
  call void @lml_test_record(ptr @t_gz_isize, i32 %ie_i)

  ; C2a: Truncated stored block, truncated fixed-Huffman, empty/1-byte raw deflate rejected
  %r_ts = call i32 @lml_zlib_decompress(ptr @z_trunc_stored, i64 11, ptr %obuf, i64 256, ptr %out_l)
  %r_tf = call i32 @lml_zlib_decompress(ptr @z_trunc_fixed, i64 7, ptr %obuf, i64 256, ptr %out_l)
  %r_re = call i32 @lml_inflate_raw(ptr @z_trunc_fixed, i64 0, ptr %obuf, i64 256, ptr %out_l)
  %r_r1 = call i32 @lml_inflate_raw(ptr @z_trunc_fixed, i64 1, ptr %obuf, i64 256, ptr %out_l)
  %tr0 = icmp eq i32 %r_ts, 0
  %tr1 = icmp eq i32 %r_tf, 0
  %tr2 = icmp eq i32 %r_re, 0
  %tr3 = icmp eq i32 %r_r1, 0
  %tr01 = and i1 %tr0, %tr1
  %tr23 = and i1 %tr2, %tr3
  %tr_ok = and i1 %tr01, %tr23
  %tr_i = zext i1 %tr_ok to i32
  call void @lml_test_record(ptr @t_def_trunc, i32 %tr_i)

  ; C2b: Invalid CINFO=8, hlit>286, hdist>30, Kraft oversubscribed & incomplete rejected
  %r_ci = call i32 @lml_zlib_decompress(ptr @z_cinfo8, i64 13, ptr %obuf, i64 256, ptr %out_l)
  %r_hl = call i32 @lml_inflate_raw(ptr @raw_hlit287, i64 12, ptr %obuf, i64 256, ptr %out_l)
  %r_hd = call i32 @lml_inflate_raw(ptr @raw_hdist31, i64 12, ptr %obuf, i64 256, ptr %out_l)
  %r_ko = call i32 @lml_inflate_raw(ptr @raw_kraft_ov, i64 12, ptr %obuf, i64 256, ptr %out_l)
  %r_ki = call i32 @lml_inflate_raw(ptr @raw_kraft_in, i64 12, ptr %obuf, i64 256, ptr %out_l)
  %hk0 = icmp eq i32 %r_ci, 0
  %hk1 = icmp eq i32 %r_hl, 0
  %hk2 = icmp eq i32 %r_hd, 0
  %hk3 = icmp eq i32 %r_ko, 0
  %hk4 = icmp eq i32 %r_ki, 0
  %hk01 = and i1 %hk0, %hk1
  %hk23 = and i1 %hk2, %hk3
  %hk03 = and i1 %hk01, %hk23
  %hk_ok = and i1 %hk03, %hk4
  %hk_i = zext i1 %hk_ok to i32
  call void @lml_test_record(ptr @t_huff_cinfo, i32 %hk_i)

  ; H5: deflate_raw roundtrip (normal + empty) and .rodata CRC32 (direct + chained)
  %dc_ok = call i32 @lml_deflate_raw(ptr @s_raw_pay, i64 60, ptr %cbuf, i64 256, ptr %clen)
  %cl = load i64, ptr %clen, align 8
  %di_ok = call i32 @lml_inflate_raw(ptr %cbuf, i64 %cl, ptr %obuf, i64 256, ptr %out_l)
  %ol = load i64, ptr %out_l, align 8
  %term_p = getelementptr [256 x i8], ptr %obuf, i64 0, i64 60
  store i8 0, ptr %term_p, align 1
  %eq_pay = call i32 @lml_str_eq(ptr %obuf, ptr @s_raw_pay)
  %crc1 = call i32 @lml_crc32(ptr @s_123456789, i64 9, i32 0)
  %crc_a = call i32 @lml_crc32(ptr @s_123456789, i64 4, i32 0)
  %p_56789 = getelementptr i8, ptr @s_123456789, i64 4
  %crc_b = call i32 @lml_crc32(ptr %p_56789, i64 5, i32 %crc_a)
  %d0 = icmp ne i32 %dc_ok, 0
  %d1 = icmp ne i32 %di_ok, 0
  %d2 = icmp eq i64 %ol, 60
  %d3 = icmp ne i32 %eq_pay, 0
  %d4 = icmp eq i32 %crc1, -873187034 ; 0xCBF43926
  %d5 = icmp eq i32 %crc_b, -873187034
  %da0 = and i1 %d0, %d1
  %da1 = and i1 %d2, %d3
  %da2 = and i1 %d4, %d5
  %da01 = and i1 %da0, %da1
  %da_ok = and i1 %da01, %da2
  %da_i = zext i1 %da_ok to i32
  call void @lml_test_record(ptr @t_def_crc, i32 %da_i)
  ret void
}

; ============================================================================
; 2. lml/math Regression Tests (H6, M3, L1)
; ============================================================================

define internal void @test_math_regress() nounwind {
entry:
  ; H6a: cbrt(1e308), cbrt(-1e308), cbrt(DBL_MAX)
  %cb_p = call double @lml_cbrt(double 1.0e+308)
  %cb_n = call double @lml_cbrt(double -1.0e+308)
  %cb_m = call double @lml_cbrt(double 0x7FEFFFFFFFFFFFFF)
  %ck0 = call i1 @ulp64_le(double %cb_p, i64 6143072863556699626, i64 2)
  %cb_n_neg = fneg double %cb_n
  %ck1 = call i1 @ulp64_le(double %cb_n_neg, i64 6143072863556699626, i64 2)
  %ck2 = fcmp olt double %cb_n, 0.0
  %ck3 = call i1 @ulp64_le(double %cb_m, i64 6144080472076808843, i64 2)
  %ca0 = and i1 %ck0, %ck1
  %ca1 = and i1 %ck2, %ck3
  %cb_ok = and i1 %ca0, %ca1
  %cb_i = zext i1 %cb_ok to i32
  call void @lml_test_record(ptr @t_math_cbrt, i32 %cb_i)

  ; H6b: hypot(NaN, 0.0) == NaN, hypot(Inf, NaN) == +Inf, hypotf equivalents
  %hy1 = call double @lml_hypot(double 0x7FF8000000000000, double 0.0)
  %hy2 = call double @lml_hypot(double 0.0, double 0x7FF8000000000000)
  %hy3 = call double @lml_hypot(double 0x7FF0000000000000, double 0x7FF8000000000000)
  %hy4 = call double @lml_hypot(double 0x7FF8000000000000, double 0xFFF0000000000000)
  %hyf1 = call float @lml_hypotf(float 0x7FF8000000000000, float 0.0)
  %hyf2 = call float @lml_hypotf(float 0x7FF0000000000000, float 0x7FF8000000000000)
  %hk0 = fcmp uno double %hy1, %hy1
  %hk1 = fcmp uno double %hy2, %hy2
  %hk2 = fcmp oeq double %hy3, 0x7FF0000000000000
  %hk3 = fcmp oeq double %hy4, 0x7FF0000000000000
  %hk4 = fcmp uno float %hyf1, %hyf1
  %hk5 = fcmp oeq float %hyf2, 0x7FF0000000000000
  %ha0 = and i1 %hk0, %hk1
  %ha1 = and i1 %hk2, %hk3
  %ha2 = and i1 %hk4, %hk5
  %ha01 = and i1 %ha0, %ha1
  %hy_ok = and i1 %ha01, %ha2
  %hy_i = zext i1 %hy_ok to i32
  call void @lml_test_record(ptr @t_math_hypot, i32 %hy_i)

  ; H6c + M3: Payne-Hanek trig at 2^30, 1e15, 1e20 (f64 & f32) + -0.0 sign preservation
  %s_2p30 = call double @lml_sin(double 1073741824.0)
  %c_2p30 = call double @lml_cos(double 1073741824.0)
  %t_2p30 = call double @lml_tan(double 1073741824.0)
  %s_1e15 = call double @lml_sin(double 1.0e+15)
  %c_1e15 = call double @lml_cos(double 1.0e+15)
  %t_1e15 = call double @lml_tan(double 1.0e+15)
  %s_1e20 = call double @lml_sin(double 1.0e+20)
  %c_1e20 = call double @lml_cos(double 1.0e+20)
  %sf_2p30 = call float @lml_sinf(float 1073741824.0)
  %cf_2p30 = call float @lml_cosf(float 1073741824.0)
  %tf_2p30 = call float @lml_tanf(float 1073741824.0)
  %sf_1e15 = call float @lml_sinf(float 0x430C6BF520000000)
  %cf_1e15 = call float @lml_cosf(float 0x430C6BF520000000)
  %tf_1e15 = call float @lml_tanf(float 0x430C6BF520000000)
  %s_nz = call double @lml_sin(double -0.0)
  %t_nz = call double @lml_tan(double -0.0)
  %sf_nz = call float @lml_sinf(float -0.0)
  %tf_nz = call float @lml_tanf(float -0.0)
  %snz_b = bitcast double %s_nz to i64
  %tnz_b = bitcast double %t_nz to i64
  %sfnz_b = bitcast float %sf_nz to i32
  %tfnz_b = bitcast float %tf_nz to i32

  %tk0  = call i1 @ulp64_le(double %s_2p30, i64 -4619636435283964753, i64 2)
  %tk1  = call i1 @ulp64_le(double %c_2p30, i64 4605261247356731716, i64 2)
  %tk2  = call i1 @ulp64_le(double %t_2p30, i64 -4618128898558812909, i64 2)
  %tk3  = call i1 @ulp64_le(double %s_1e15, i64 4605905853608283834, i64 2)
  %tk4  = call i1 @ulp64_le(double %c_1e15, i64 -4620574379056966849, i64 2)
  %tk5  = call i1 @ulp64_le(double %t_1e15, i64 -4613161331092530204, i64 2)
  %tk6  = call i1 @ulp64_le(double %s_1e20, i64 -4619384910413732784, i64 2)
  %tk7  = call i1 @ulp64_le(double %c_1e20, i64 4605056453202808125, i64 2)
  %tk8  = call i1 @ulp32_le(float %sf_2p30, i32 -1088550629, i32 2)
  %tk9  = call i1 @ulp32_le(float %cf_2p30, i32 1061774755, i32 2)
  %tk10 = call i1 @ulp32_le(float %tf_2p30, i32 -1085742623, i32 2)
  %tk11 = call i1 @ulp32_le(float %sf_1e15, i32 1065259839, i32 2)
  %tk12 = call i1 @ulp32_le(float %cf_1e15, i32 1037551152, i32 2)
  %tk13 = call i1 @ulp32_le(float %tf_1e15, i32 1092027499, i32 2)
  %tk14 = icmp eq i64 %snz_b, -9223372036854775808
  %tk15 = icmp eq i64 %tnz_b, -9223372036854775808
  %tk16 = icmp eq i32 %sfnz_b, -2147483648
  %tk17 = icmp eq i32 %tfnz_b, -2147483648

  %ta0 = and i1 %tk0, %tk1
  %ta1 = and i1 %tk2, %tk3
  %ta2 = and i1 %tk4, %tk5
  %ta3 = and i1 %tk6, %tk7
  %ta4 = and i1 %tk8, %tk9
  %ta5 = and i1 %tk10, %tk11
  %ta6 = and i1 %tk12, %tk13
  %ta7 = and i1 %tk14, %tk15
  %ta8 = and i1 %tk16, %tk17
  %tb0 = and i1 %ta0, %ta1
  %tb1 = and i1 %ta2, %ta3
  %tb2 = and i1 %ta4, %ta5
  %tb3 = and i1 %ta6, %ta7
  %tc0 = and i1 %tb0, %tb1
  %tc1 = and i1 %tb2, %tb3
  %tc2 = and i1 %tc0, %tc1
  %trig_ok = and i1 %tc2, %ta8
  %trig_i = zext i1 %trig_ok to i32
  call void @lml_test_record(ptr @t_math_trig, i32 %trig_i)

  ; M3a: pow IEEE-754 edge cases & <= 2 ULP accuracy on pow(2,1000), pow(10,308), pow(sqrt2,2000)
  %pw_m1p = call double @lml_pow(double -1.0, double 0x7FF0000000000000)
  %pw_m1n = call double @lml_pow(double -1.0, double 0xFFF0000000000000)
  %pw_nip = call double @lml_pow(double 0xFFF0000000000000, double 2.5)
  %pw_nin = call double @lml_pow(double 0xFFF0000000000000, double -2.5)
  %pw_ni3 = call double @lml_pow(double 0xFFF0000000000000, double 3.0)
  %pw_nz3 = call double @lml_pow(double -0.0, double 3.0)
  %pw_nzm3 = call double @lml_pow(double -0.0, double -3.0)
  %pw_nz2 = call double @lml_pow(double -0.0, double 2.0)
  %pw_2_1k = call double @lml_pow(double 2.0, double 1000.0)
  %pw_10_3 = call double @lml_pow(double 10.0, double 308.0)
  %pw_sq2 = call double @lml_pow(double 0x3FF6A09E667F3BCD, double 2000.0)

  %pw_nin_b = bitcast double %pw_nin to i64
  %pw_nz3_b = bitcast double %pw_nz3 to i64
  %pw_nz2_b = bitcast double %pw_nz2 to i64

  %pk0 = fcmp oeq double %pw_m1p, 1.0
  %pk1 = fcmp oeq double %pw_m1n, 1.0
  %pk2 = fcmp oeq double %pw_nip, 0x7FF0000000000000
  %pk3 = icmp eq i64 %pw_nin_b, 0 ; +0.0
  %pk4 = fcmp oeq double %pw_ni3, 0xFFF0000000000000
  %pk5 = icmp eq i64 %pw_nz3_b, -9223372036854775808 ; -0.0
  %pk6 = fcmp oeq double %pw_nzm3, 0xFFF0000000000000 ; -Inf
  %pk7 = icmp eq i64 %pw_nz2_b, 0 ; +0.0
  %pk8 = call i1 @ulp64_le(double %pw_2_1k, i64 9110782046170513408, i64 2)
  %pk9 = call i1 @ulp64_le(double %pw_10_3, i64 9214871658872686752, i64 2)
  %pk10 = call i1 @ulp64_le(double %pw_sq2, i64 9110782046170514024, i64 2)

  %pa0 = and i1 %pk0, %pk1
  %pa1 = and i1 %pk2, %pk3
  %pa2 = and i1 %pk4, %pk5
  %pa3 = and i1 %pk6, %pk7
  %pa4 = and i1 %pk8, %pk9
  %pb0 = and i1 %pa0, %pa1
  %pb1 = and i1 %pa2, %pa3
  %pb2 = and i1 %pb0, %pb1
  %pb3 = and i1 %pb2, %pa4
  %pow_ok = and i1 %pb3, %pk10
  %pow_i = zext i1 %pow_ok to i32
  call void @lml_test_record(ptr @t_math_pow, i32 %pow_i)

  ; M3b: lml_exp(0x40862E42FEFA39EF) finite (<= 2 ULP), next double overflows to +Inf
  %ex_fin = call double @lml_exp(double 0x40862E42FEFA39EF)
  %ex_ovf = call double @lml_exp(double 0x40862E42FEFA39F0)
  %ek0 = call i1 @ulp64_le(double %ex_fin, i64 9218868437227405098, i64 2)
  %ek1 = fcmp oeq double %ex_ovf, 0x7FF0000000000000
  %exp_ok = and i1 %ek0, %ek1
  %exp_i = zext i1 %exp_ok to i32
  call void @lml_test_record(ptr @t_math_exp, i32 %exp_i)
  ret void
}

; ============================================================================
; 3. lml/http (Linux) Security & Loopback Protocol Regression Tests (H3, L1)
; ============================================================================

define internal void @mock_send_all(i32 %fd, ptr %data, i64 %len) nounwind {
entry:
  br label %loop
loop:
  %off = phi i64 [ 0, %entry ], [ %off1, %adv ]
  %done = icmp sge i64 %off, %len
  br i1 %done, label %ret_done, label %do_s
do_s:
  %rem = sub i64 %len, %off
  %p = getelementptr i8, ptr %data, i64 %off
  %n = call i64 @send(i32 %fd, ptr %p, i64 %rem, i32 16384)
  %ok = icmp sgt i64 %n, 0
  br i1 %ok, label %adv, label %ret_done
adv:
  %off1 = add i64 %off, %n
  br label %loop
ret_done:
  ret void
}

; Reads request until \r\n\r\n (up to 4095 bytes) and returns total bytes read.
define internal i32 @mock_read_req(i32 %fd, ptr %buf) nounwind {
entry:
  br label %loop
loop:
  %tot = phi i32 [ 0, %entry ], [ %tot1, %chk ], [ %tot1, %scan ]
  %full = icmp sge i32 %tot, 4095
  br i1 %full, label %done, label %rd
rd:
  %t64 = zext i32 %tot to i64
  %p = getelementptr i8, ptr %buf, i64 %t64
  %rem = sub i32 4095, %tot
  %r64 = zext i32 %rem to i64
  %n = call i64 @recv(i32 %fd, ptr %p, i64 %r64, i32 0)
  %pos = icmp sgt i64 %n, 0
  br i1 %pos, label %chk, label %done
chk:
  %n32 = trunc i64 %n to i32
  %tot1 = add i32 %tot, %n32
  ; Scan for \r\n\r\n
  %ge4 = icmp sge i32 %tot1, 4
  br i1 %ge4, label %scan_init, label %loop
scan_init:
  %lim = sub i32 %tot1, 3
  br label %scan
scan:
  %i = phi i32 [ 0, %scan_init ], [ %i1, %scan_next ]
  %sdone = icmp sge i32 %i, %lim
  br i1 %sdone, label %loop, label %scmp
scmp:
  %i64 = zext i32 %i to i64
  %q0 = getelementptr i8, ptr %buf, i64 %i64
  %q1 = getelementptr i8, ptr %q0, i64 1
  %q2 = getelementptr i8, ptr %q0, i64 2
  %q3 = getelementptr i8, ptr %q0, i64 3
  %b0 = load i8, ptr %q0, align 1
  %b1 = load i8, ptr %q1, align 1
  %b2 = load i8, ptr %q2, align 1
  %b3 = load i8, ptr %q3, align 1
  %m0 = icmp eq i8 %b0, 13
  %m1 = icmp eq i8 %b1, 10
  %m2 = icmp eq i8 %b2, 13
  %m3 = icmp eq i8 %b3, 10
  %m01 = and i1 %m0, %m1
  %m23 = and i1 %m2, %m3
  %found = and i1 %m01, %m23
  br i1 %found, label %done_found, label %scan_next
scan_next:
  %i1 = add i32 %i, 1
  br label %scan
done_found:
  ret i32 %tot1
done:
  ret i32 %tot
}

define internal void @run_mock_server_child(i32 %srv_fd) nounwind {
entry:
  %rbuf = alloca [4096 x i8], align 1
  br label %loop
loop:
  %idx = phi i32 [ 0, %entry ], [ %idx1, %next_conn ]
  %done = icmp sge i32 %idx, 11
  br i1 %done, label %exit_child, label %do_acc
do_acc:
  %cfd = call i32 @accept(i32 %srv_fd, ptr null, ptr null)
  %cok = icmp sge i32 %cfd, 0
  br i1 %cok, label %serve, label %exit_child
serve:
  %rn = call i32 @mock_read_req(i32 %cfd, ptr %rbuf)
  switch i32 %idx, label %send_10 [
    i32 0, label %s0
    i32 1, label %s1
    i32 2, label %s2
    i32 3, label %s3
    i32 4, label %s4
    i32 5, label %s5
    i32 6, label %s6
    i32 7, label %s7
    i32 8, label %s8
    i32 9, label %s9
  ]
s0:
  call void @mock_send_all(i32 %cfd, ptr @resp_0_ok, i64 43)
  br label %close_c
s1:
  call void @mock_send_all(i32 %cfd, ptr @resp_1_trunc, i64 47)
  br label %close_c
s2:
  call void @mock_send_all(i32 %cfd, ptr @resp_2_trunc0, i64 38)
  br label %close_c
s3:
  call void @mock_send_all(i32 %cfd, ptr @resp_3_xte, i64 73)
  br label %close_c
s4:
  call void @mock_send_all(i32 %cfd, ptr @resp_4_100, i64 65)
  br label %close_c
s5:
  call void @mock_send_all(i32 %cfd, ptr @resp_5_chk_ok, i64 87)
  br label %close_c
s6:
  call void @mock_send_all(i32 %cfd, ptr @resp_6_chk_b1, i64 72)
  br label %close_c
s7:
  call void @mock_send_all(i32 %cfd, ptr @resp_7_chk_b2, i64 60)
  br label %close_c
s8:
  call void @mock_send_all(i32 %cfd, ptr @resp_8_chk_b3, i64 61)
  br label %close_c
s9:
  call void @mock_send_all(i32 %cfd, ptr @resp_9_dup_cl, i64 62)
  br label %close_c
send_10:
  ; Request 10 is "GET /" + 1100*'a' + "Z HTTP/1.1..." -> 'Z' is at offset 4 + 1 + 1100 = 1105!
  %has_1106 = icmp sge i32 %rn, 1106
  br i1 %has_1106, label %chk_z, label %send_10_fail
chk_z:
  %zp = getelementptr [4096 x i8], ptr %rbuf, i64 0, i64 1105
  %zc = load i8, ptr %zp, align 1
  %is_z = icmp eq i8 %zc, 90 ; 'Z'
  br i1 %is_z, label %send_10_ok, label %send_10_fail
send_10_ok:
  call void @mock_send_all(i32 %cfd, ptr @resp_10_long, i64 42)
  br label %close_c
send_10_fail:
  call void @mock_send_all(i32 %cfd, ptr @resp_10_bad, i64 42)
  br label %close_c
close_c:
  %cl = call i32 @close(i32 %cfd)
  br label %next_conn
next_conn:
  %idx1 = add i32 %idx, 1
  br label %loop
exit_child:
  %cl_s = call i32 @close(i32 %srv_fd)
  call void @_exit(i32 0)
  unreachable
}

define internal i1 @run_u8_expect(ptr %sess, i16 %port, ptr %exp_body, i32 %exp_rc, i32 %exp_st, i32 %exp_err) nounwind {
entry:
  %buf = alloca %struct.LmlByteBuf, align 8
  %st = alloca i32, align 4
  %err = alloca i32, align 4
  call void @lml_buf_init(ptr %buf)
  %rc = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_get, ptr @s_127, i16 %port, i32 0, ptr @s_p_ok, ptr null, ptr null, i32 0, i32 3000, ptr %buf, ptr %st, ptr %err)
  %stv = load i32, ptr %st, align 4
  %erv = load i32, ptr %err, align 4
  %k0 = icmp eq i32 %rc, %exp_rc
  %k1 = icmp eq i32 %stv, %exp_st
  %k2 = icmp eq i32 %erv, %exp_err
  %k01 = and i1 %k0, %k1
  %k02 = and i1 %k01, %k2
  %has_eb = icmp ne ptr %exp_body, null
  br i1 %has_eb, label %chk_body, label %done
chk_body:
  %dp = load ptr, ptr %buf, align 8
  %nn = icmp ne ptr %dp, null
  br i1 %nn, label %cmp_body, label %body_fail
cmp_body:
  %eq = call i32 @lml_str_eq(ptr %dp, ptr %exp_body)
  %eq_b = icmp ne i32 %eq, 0
  %ok_b = and i1 %k02, %eq_b
  br label %done
body_fail:
  br label %done
done:
  %res = phi i1 [ %k02, %entry ], [ %ok_b, %cmp_body ], [ false, %body_fail ]
  call void @lml_buf_free(ptr %buf)
  ret i1 %res
}

define internal void @test_http_regress() nounwind {
entry:
  %sess = alloca %struct.LmlHttpSession, align 8
  %buf = alloca %struct.LmlByteBuf, align 8
  %st = alloca i32, align 4
  %err = alloca i32, align 4
  %sa_before = alloca [200 x i8], align 8
  %sa_after = alloca [200 x i8], align 8
  %addr = alloca [16 x i8], align 4
  %alen = alloca i32, align 4
  %one = alloca i32, align 4
  %wstat = alloca i32, align 4
  %long_w = alloca [1110 x i16], align 2

  call void @lml_http_session_init(ptr %sess)

  ; Record original SIGPIPE disposition before any lml/http calls
  %z_sb = call ptr @memset(ptr %sa_before, i32 0, i64 200)
  %sg0 = call i32 @sigaction(i32 13, ptr null, ptr %sa_before)
  %h_before = load ptr, ptr %sa_before, align 8

  ; 1. CRLF injection & req_body/req_len validation (all rejected with err == 87 before connecting)
  call void @lml_buf_init(ptr %buf)
  %r1 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_get, ptr @s_127, i16 80, i32 0, ptr @s_p_crlf, ptr null, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e1 = load i32, ptr %err, align 4
  %r2 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_get, ptr @s_h_crlf, i16 80, i32 0, ptr @s_p_ok, ptr null, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e2 = load i32, ptr %err, align 4
  %r3 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_v_crlf, ptr @s_127, i16 80, i32 0, ptr @s_p_ok, ptr null, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e3 = load i32, ptr %err, align 4
  %r4 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua, ptr @s_get, ptr @s_127, i16 80, i32 0, ptr @s_p_ok, ptr null, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e4 = load i32, ptr %err, align 4
  %r5 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_get, ptr @s_127, i16 80, i32 0, ptr @s_p_ok, ptr @s_hdr_smug, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e5 = load i32, ptr %err, align 4
  %r6 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_get, ptr @s_127, i16 80, i32 0, ptr @s_p_ok, ptr @s_hdr_barelf, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e6 = load i32, ptr %err, align 4
  %r7 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_get, ptr @s_127, i16 80, i32 0, ptr @s_p_ok, ptr @s_hdr_nocol, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e7 = load i32, ptr %err, align 4
  %r8 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_post, ptr @s_127, i16 80, i32 0, ptr @s_p_ok, ptr null, ptr null, i32 10, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e8 = load i32, ptr %err, align 4
  %r9 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_post, ptr @s_127, i16 80, i32 0, ptr @s_p_ok, ptr null, ptr @s_body_abc, i32 -5, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e9 = load i32, ptr %err, align 4
  call void @lml_buf_free(ptr %buf)

  %rc_or0 = or i32 %r1, %r2
  %rc_or1 = or i32 %r3, %r4
  %rc_or2 = or i32 %r5, %r6
  %rc_or3 = or i32 %r7, %r8
  %rc_or4 = or i32 %rc_or0, %rc_or1
  %rc_or5 = or i32 %rc_or2, %rc_or3
  %rc_or6 = or i32 %rc_or4, %rc_or5
  %rc_all = or i32 %rc_or6, %r9
  %all_r0 = icmp eq i32 %rc_all, 0
  %c1 = icmp eq i32 %e1, 87
  %c2 = icmp eq i32 %e2, 87
  %c3 = icmp eq i32 %e3, 87
  %c4 = icmp eq i32 %e4, 87
  %c5 = icmp eq i32 %e5, 87
  %c6 = icmp eq i32 %e6, 87
  %c7 = icmp eq i32 %e7, 87
  %c8 = icmp eq i32 %e8, 87
  %c9 = icmp eq i32 %e9, 87
  %ca0 = and i1 %all_r0, %c1
  %ca1 = and i1 %c2, %c3
  %ca2 = and i1 %c4, %c5
  %ca3 = and i1 %c6, %c7
  %ca4 = and i1 %c8, %c9
  %cb0 = and i1 %ca0, %ca1
  %cb1 = and i1 %ca2, %ca3
  %cb2 = and i1 %cb0, %cb1
  %crlf_ok = and i1 %cb2, %ca4
  %crlf_i = zext i1 %crlf_ok to i32
  call void @lml_test_record(ptr @t_http_crlf, i32 %crlf_i)

  ; 2. Start ephemeral loopback TCP server on 127.0.0.1:0 via fork()
  %srv = call i32 @socket(i32 2, i32 1, i32 0) ; AF_INET, SOCK_STREAM
  %srv_ok = icmp sge i32 %srv, 0
  br i1 %srv_ok, label %do_bind, label %fail_srv

do_bind:
  store i32 1, ptr %one, align 4
  %sr_opt = call i32 @setsockopt(i32 %srv, i32 1, i32 2, ptr %one, i32 4)
  %za = call ptr @memset(ptr %addr, i32 0, i64 16)
  ; sin_family = AF_INET (2), sin_port = 0, sin_addr = 127.0.0.1 (0x0100007F)
  store i16 2, ptr %addr, align 2
  %ap4 = getelementptr [16 x i8], ptr %addr, i64 0, i64 4
  store i32 16777343, ptr %ap4, align 4
  %br_rc = call i32 @bind(i32 %srv, ptr %addr, i32 16)
  %br_ok = icmp eq i32 %br_rc, 0
  br i1 %br_ok, label %do_listen, label %fail_srv_cl

do_listen:
  store i32 16, ptr %alen, align 4
  %gn_rc = call i32 @getsockname(i32 %srv, ptr %addr, ptr %alen)
  %li_rc = call i32 @listen(i32 %srv, i32 32)
  %li_ok = icmp eq i32 %li_rc, 0
  br i1 %li_ok, label %do_fork, label %fail_srv_cl

do_fork:
  %p_hi_p = getelementptr [16 x i8], ptr %addr, i64 0, i64 2
  %p_lo_p = getelementptr [16 x i8], ptr %addr, i64 0, i64 3
  %p_hi8 = load i8, ptr %p_hi_p, align 1
  %p_lo8 = load i8, ptr %p_lo_p, align 1
  %p_hi16 = zext i8 %p_hi8 to i16
  %p_lo16 = zext i8 %p_lo8 to i16
  %p_sh = shl i16 %p_hi16, 8
  %port = or i16 %p_sh, %p_lo16

  %pid = call i32 @fork()
  %is_child = icmp eq i32 %pid, 0
  br i1 %is_child, label %child_path, label %parent_chk

child_path:
  call void @run_mock_server_child(i32 %srv)
  unreachable

parent_chk:
  %cl_psrv = call i32 @close(i32 %srv)
  %fork_ok = icmp sgt i32 %pid, 0
  br i1 %fork_ok, label %run_client, label %fail_srv

run_client:
  %t0 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr @s_exp_hello, i32 1, i32 200, i32 0)
  %t1 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr null, i32 0, i32 0, i32 12030)
  %t2 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr null, i32 0, i32 0, i32 12030)
  %t3 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr @s_exp_plain, i32 1, i32 200, i32 0)
  %t4 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr @s_exp_ok, i32 1, i32 200, i32 0)
  %t5 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr @s_exp_hw, i32 1, i32 200, i32 0)
  %t6 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr null, i32 0, i32 0, i32 12030)
  %t7 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr null, i32 0, i32 0, i32 12030)
  %t8 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr null, i32 0, i32 0, i32 12030)
  %t9 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr null, i32 0, i32 0, i32 12030)

  %p01 = and i1 %t0, %t1
  %p23 = and i1 %t2, %t3
  %p45 = and i1 %t4, %t5
  %p67 = and i1 %t6, %t7
  %p89 = and i1 %t8, %t9
  %q01 = and i1 %p01, %p23
  %q23 = and i1 %p45, %p67
  %q03 = and i1 %q01, %q23
  %proto_ok = and i1 %q03, %p89
  %proto_i = zext i1 %proto_ok to i32
  call void @lml_test_record(ptr @t_http_proto, i32 %proto_i)

  ; 3. Long UTF-16 path (>1024 chars: "/" + 1100*'a' + "Z") via lml_http_request + SIGPIPE disposition check
  store i16 47, ptr %long_w, align 2 ; '/'
  br label %fill_w
fill_w:
  %wi = phi i64 [ 1, %run_client ], [ %wi1, %fill_w ]
  %wp = getelementptr [1110 x i16], ptr %long_w, i64 0, i64 %wi
  store i16 97, ptr %wp, align 2 ; 'a'
  %wi1 = add i64 %wi, 1
  %wmore = icmp sle i64 %wi1, 1100
  br i1 %wmore, label %fill_w, label %fin_w
fin_w:
  %wp_z = getelementptr [1110 x i16], ptr %long_w, i64 0, i64 1101
  %wp_0 = getelementptr [1110 x i16], ptr %long_w, i64 0, i64 1102
  store i16 90, ptr %wp_z, align 2 ; 'Z'
  store i16 0, ptr %wp_0, align 2

  call void @lml_buf_init(ptr %buf)
  %r_u16 = call i32 @lml_http_request(ptr %sess, ptr @w_ua, ptr @w_get, ptr @w_127, i16 %port, i32 0, ptr %long_w, ptr null, ptr null, i32 0, i32 3000, ptr %buf, ptr %st, ptr %err)
  %st_u16 = load i32, ptr %st, align 4
  %dp_u16 = load ptr, ptr %buf, align 8
  %eq_u16 = call i32 @lml_str_eq(ptr %dp_u16, ptr @s_exp_long)
  call void @lml_buf_free(ptr %buf)

  %wp_rc = call i32 @waitpid(i32 %pid, ptr %wstat, i32 0)

  ; Initialize OpenSSL session & verify process-wide SIGPIPE disposition was NOT mutated
  %sctx = call ptr @lml_http_session_get(ptr %sess, ptr null)
  call void @lml_http_session_close(ptr %sess)
  %z_sa = call ptr @memset(ptr %sa_after, i32 0, i64 200)
  %sg1 = call i32 @sigaction(i32 13, ptr null, ptr %sa_after)
  %h_after = load ptr, ptr %sa_after, align 8

  %u0 = icmp eq i32 %r_u16, 1
  %u1 = icmp eq i32 %st_u16, 200
  %u2 = icmp ne i32 %eq_u16, 0
  %u3 = icmp ne ptr %sctx, null
  %u4 = icmp eq ptr %h_before, %h_after
  %ua0 = and i1 %u0, %u1
  %ua1 = and i1 %u2, %u3
  %ua2 = and i1 %ua0, %ua1
  %u_ok = and i1 %ua2, %u4
  %u_i = zext i1 %u_ok to i32
  call void @lml_test_record(ptr @t_http_u16, i32 %u_i)
  ret void

fail_srv_cl:
  %cl_f = call i32 @close(i32 %srv)
  br label %fail_srv
fail_srv:
  call void @lml_http_session_close(ptr %sess)
  call void @lml_test_record(ptr @t_http_proto, i32 0)
  call void @lml_test_record(ptr @t_http_u16, i32 0)
  ret void
}

define dso_local i32 @main() nounwind {
entry:
  call void @lml_test_reset()
  call void @test_compress_regress()
  call void @test_math_regress()
  call void @test_http_regress()
  %rc = call i32 @lml_test_finish()
  ret i32 %rc
}
