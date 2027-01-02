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
declare i32 @lml_buf_push_u32_dec(ptr, i32)
declare i32 @lml_buf_push_cstr(ptr, ptr)
declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare i32 @lml_str_eq(ptr, ptr)
declare i32 @lml_str_find(ptr, ptr)

; lml/compress
declare i32 @lml_crc32(ptr, i64, i32)
declare i32 @lml_adler32(ptr, i64)
declare i32 @lml_inflate_raw(ptr, i64, ptr, i64, ptr)
declare i32 @lml_deflate_raw(ptr, i64, ptr, i64, ptr)
declare i32 @lml_zlib_decompress(ptr, i64, ptr, i64, ptr)
declare i32 @lml_gzip_decompress_alloc(ptr, i64, ptr, ptr)
declare i32 @lml_gzip_decompress_capped_alloc(ptr, i64, i64, ptr, ptr)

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
declare ptr @lml_http_session_borrow_handle(ptr, ptr)
declare void @lml_http_session_close(ptr)
declare i32 @lml_http_request_u8(ptr, ptr, ptr, ptr, i16, i32, ptr, ptr, ptr, i32, i32, ptr, ptr, ptr)
declare i32 @lml_http_request_w(ptr, ptr, ptr, ptr, i16, i32, ptr, ptr, ptr, i32, i32, ptr, ptr, ptr)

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
declare i32 @usleep(i32)
declare i64 @SSL_CTX_ctrl(ptr, i32, i64, ptr)
declare i64 @ERR_peek_error()

; Test names
@t_gz_cap = private constant [27 x i8] c"compress/gzip_cap_boundary\00"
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
@t_http_std2_in = private unnamed_addr constant [28 x i8] c"http/std2_smug_host_port0\00\00\00", align 1
@t_http_std2_io = private unnamed_addr constant [29 x i8] c"http/std2_framing_ka_drip_cl\00", align 1
@t_http_std2_v6 = private unnamed_addr constant [28 x i8] c"http/std2_ipv6_host_tls_min\00", align 1
@t_http_send_ae = private unnamed_addr constant [29 x i8] c"http/send_timeout_accept_enc\00", align 1
@s2_hdr_ae1     = private unnamed_addr constant [24 x i8] c"Accept-Encoding: gzip\0D\0A\00", align 1
@s2_hdr_ae2     = private unnamed_addr constant [22 x i8] c"accept-encoding: br\0D\0A\00", align 1
@r_send_ok      = private unnamed_addr constant [40 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length: 2\0D\0A\0D\0AOK", align 1

; Compress test vectors
@gz64 = private constant [24 x i8] c"\1F\8B\08\00\00\00\00\00\00\FFst\A4\0C\00\00<bLA@\00\00\00"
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

; STD2 HTTP validation & protocol test vectors
@s2_hdr_host = private unnamed_addr constant [17 x i8] c"Host: evil.com\0D\0A\00", align 1
@s2_hdr_cl   = private unnamed_addr constant [20 x i8] c"Content-Length: 0\0D\0A\00", align 1
@s2_hdr_te   = private unnamed_addr constant [29 x i8] c"Transfer-Encoding: chunked\0D\0A\00", align 1
@s2_hdr_conn = private unnamed_addr constant [25 x i8] c"Connection: keep-alive\0D\0A\00", align 1
@s2_v_bad    = private unnamed_addr constant [6 x i8] c"GET/1\00", align 1
@s2_h_at     = private unnamed_addr constant [12 x i8] c"u@127.0.0.1\00", align 1
@s2_h_col    = private unnamed_addr constant [13 x i8] c"127.0.0.1:80\00", align 1
@s2_p_nonorg = private unnamed_addr constant [10 x i8] c"http://x/\00", align 1
@s2_pre      = private unnamed_addr constant [5 x i8] c"PRE:\00", align 1
@s2_cl0_ndl  = private unnamed_addr constant [20 x i8] c"Content-Length: 0\0D\0A\00", align 1
@s2_v6_host  = private unnamed_addr constant [4 x i8] c"::1\00", align 1
@s2_bracketed = private constant [6 x i8] c"[::1]\00"
@s2_crlf = private constant [3 x i8] c"\0D\0A\00"
@s2_v6_ndl   = private unnamed_addr constant [13 x i8] c"Host: [::1]:\00", align 1
@s2_exp_v6   = private unnamed_addr constant [3 x i8] c"V6\00", align 1
@s2_exp_cl0  = private unnamed_addr constant [4 x i8] c"CL0\00", align 1

@r2_0_te_gz   = private unnamed_addr constant [49 x i8] c"HTTP/1.1 200 OK\0D\0ATransfer-Encoding: gzip\0D\0A\0D\0Ahello", align 1
@r2_1_te_cg   = private unnamed_addr constant [58 x i8] c"HTTP/1.1 200 OK\0D\0ATransfer-Encoding: chunked, gzip\0D\0A\0D\0A0\0D\0A\0D\0A", align 1
@r2_2_te_cl   = private unnamed_addr constant [81 x i8] c"HTTP/1.1 200 OK\0D\0ATransfer-Encoding: chunked\0D\0AContent-Length: 5\0D\0A\0D\0A5\0D\0Ahello\0D\0A0\0D\0A\0D\0A", align 1
@r2_3_barelf  = private unnamed_addr constant [42 x i8] c"HTTP/1.1 200 OK\0AContent-Length: 5\0D\0A\0D\0Ahello", align 1
@r2_4_noname  = private unnamed_addr constant [50 x i8] c"HTTP/1.1 200 OK\0D\0A: val\0D\0AContent-Length: 5\0D\0A\0D\0Ahello", align 1
@r2_5_clsp    = private unnamed_addr constant [44 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length : 5\0D\0A\0D\0Ahello", align 1
@r2_6_fold    = private unnamed_addr constant [41 x i8] c"HTTP/1.1 200 OK\0D\0AX-A: 1\0D\0A folded\0D\0A\0D\0Ahello", align 1
@r2_7_st600   = private unnamed_addr constant [39 x i8] c"HTTP/1.1 600 Bad\0D\0AContent-Length: 0\0D\0A\0D\0A", align 1
@r2_8_trnc    = private unnamed_addr constant [63 x i8] c"HTTP/1.1 200 OK\0D\0ATransfer-Encoding: chunked\0D\0A\0D\0A5\0D\0Ahello\0D\0A3\0D\0Aabc", align 1
@r2_9_tr_bad  = private unnamed_addr constant [73 x i8] c"HTTP/1.1 200 OK\0D\0ATransfer-Encoding: chunked\0D\0A\0D\0A5\0D\0Ahello\0D\0A0\0D\0ANoColonTr\0D\0A\0D\0A", align 1
@r2_10_ka_cl  = private unnamed_addr constant [67 x i8] c"HTTP/1.1 200 OK\0D\0AConnection: keep-alive\0D\0AContent-Length: 5\0D\0A\0D\0Ahello", align 1
@r2_11_ka_ch  = private unnamed_addr constant [86 x i8] c"HTTP/1.1 200 OK\0D\0AConnection: keep-alive\0D\0ATransfer-Encoding: chunked\0D\0A\0D\0A5\0D\0Ahello\0D\0A0\0D\0A\0D\0A", align 1
@r2_12_ka_204 = private unnamed_addr constant [51 x i8] c"HTTP/1.1 204 No Content\0D\0AConnection: keep-alive\0D\0A\0D\0A", align 1
@r2_13_drip   = private unnamed_addr constant [59 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length: 20\0D\0A\0D\0A01234567890123456789", align 1
@r2_14_cl0_ok = private unnamed_addr constant [41 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length: 3\0D\0A\0D\0ACL0", align 1
@r2_15_v6_ok  = private unnamed_addr constant [40 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length: 2\0D\0A\0D\0AV6", align 1

; ============================================================================
; ULP comparison helpers (exact IEEE-754 ordered integer distance)
; ============================================================================

declare hidden i1 @test_ulp64_le(double, i64, i64) nounwind memory(none)
declare hidden i1 @test_ulp32_le(float, i32, i32) nounwind memory(none)

; ============================================================================
; 1. lml/compress Regression Tests (C1, C2, H5, L1)
; ============================================================================

define internal i1 @gzip_cap(i64 %cap, i32 %expected) nounwind {
entry:
  %data = alloca ptr, align 8
  %size = alloca i64, align 8
  %rc = call i32 @lml_gzip_decompress_capped_alloc(ptr @gz64, i64 24, i64 %cap, ptr %data, ptr %size)
  %p = load ptr, ptr %data, align 8
  %n = load i64, ptr %size, align 8
  %success = icmp ne i32 %expected, 0
  %len = select i1 %success, i64 64, i64 0
  %have = icmp ne ptr %p, null
  %allocated = icmp eq i1 %have, %success
  %complete = icmp eq i64 %n, %len
  %status = icmp eq i32 %rc, %expected
  %both = and i1 %status, %complete
  %ok = and i1 %both, %allocated
  call void @lml_free(ptr %p)
  ret i1 %ok
}

define internal void @test_compress_regress() nounwind {
entry:
  %out_p = alloca ptr, align 8
  %out_l = alloca i64, align 8
  %obuf = alloca [256 x i8], align 8
  %cbuf = alloca [256 x i8], align 8
  %clen = alloca i64, align 8

  ; Same valid 64-byte payload below, at and above the output limit.
  %below = call i1 @gzip_cap(i64 65, i32 1)
  %exact = call i1 @gzip_cap(i64 64, i32 1)
  %above = call i1 @gzip_cap(i64 63, i32 0)
  %gz_cap_1 = and i1 %below, %exact
  %gz_cap_2 = and i1 %gz_cap_1, %above
  %gz_cap_i = zext i1 %gz_cap_2 to i32
  call void @lml_test_record(ptr @t_gz_cap, i32 %gz_cap_i)
  ; C1c: ISIZE mismatch rejected + valid 0-byte empty gzip succeeds
  %r_mis = call i32 @lml_gzip_decompress_alloc(ptr @gz_isize_bad, i64 25, ptr %out_p, ptr %out_l)
  %mis_ok = icmp eq i32 %r_mis, 0
  store ptr null, ptr %out_p, align 8
  store i64 99, ptr %out_l, align 8
  %r_emp = call i32 @lml_gzip_decompress_alloc(ptr @gz_empty_ok, i64 20, ptr %out_p, ptr %out_l)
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

  ; C2b: Invalid CINFO=8, hlit>286, empty HDIST=31 tree, Kraft oversubscribed & incomplete rejected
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
  %compressed = icmp ne i32 %dc_ok, 0
  br i1 %compressed, label %inflate, label %failed
failed:
  call void @lml_test_record(ptr @t_def_crc, i32 0)
  ret void
inflate:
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
  %cb_m = call double @lml_cbrt(double f0x7FEFFFFFFFFFFFFF)
  %ck0 = call i1 @test_ulp64_le(double %cb_p, i64 6143072863556699625, i64 2)
  %cb_n_neg = fneg double %cb_n
  %ck1 = call i1 @test_ulp64_le(double %cb_n_neg, i64 6143072863556699625, i64 2)
  %ck2 = fcmp olt double %cb_n, 0.0
  %ck3 = call i1 @test_ulp64_le(double %cb_m, i64 6144080472076808843, i64 2)
  %ca0 = and i1 %ck0, %ck1
  %ca1 = and i1 %ck2, %ck3
  %cb_ok = and i1 %ca0, %ca1
  %cb_i = zext i1 %cb_ok to i32
  call void @lml_test_record(ptr @t_math_cbrt, i32 %cb_i)

  ; H6b: hypot(NaN, 0.0) == NaN, hypot(Inf, NaN) == +Inf, hypotf equivalents
  %hy1 = call double @lml_hypot(double f0x7FF8000000000000, double 0.0)
  %hy2 = call double @lml_hypot(double 0.0, double f0x7FF8000000000000)
  %hy3 = call double @lml_hypot(double f0x7FF0000000000000, double f0x7FF8000000000000)
  %hy4 = call double @lml_hypot(double f0x7FF8000000000000, double f0xFFF0000000000000)
  %hyf1 = call float @lml_hypotf(float f0x7FC00000, float 0.0)
  %hyf2 = call float @lml_hypotf(float f0x7F800000, float f0x7FC00000)
  %hk0 = fcmp uno double %hy1, %hy1
  %hk1 = fcmp uno double %hy2, %hy2
  %hk2 = fcmp oeq double %hy3, f0x7FF0000000000000
  %hk3 = fcmp oeq double %hy4, f0x7FF0000000000000
  %hk4 = fcmp uno float %hyf1, %hyf1
  %hk5 = fcmp oeq float %hyf2, f0x7F800000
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
  %sf_1e15 = call float @lml_sinf(float f0x58635FA9)
  %cf_1e15 = call float @lml_cosf(float f0x58635FA9)
  %tf_1e15 = call float @lml_tanf(float f0x58635FA9)
  %s_nz = call double @lml_sin(double -0.0)
  %t_nz = call double @lml_tan(double -0.0)
  %sf_nz = call float @lml_sinf(float -0.0)
  %tf_nz = call float @lml_tanf(float -0.0)
  %snz_b = bitcast double %s_nz to i64
  %tnz_b = bitcast double %t_nz to i64
  %sfnz_b = bitcast float %sf_nz to i32
  %tfnz_b = bitcast float %tf_nz to i32

  %tk0  = call i1 @test_ulp64_le(double %s_2p30, i64 -4619636435283964753, i64 2)
  %tk1  = call i1 @test_ulp64_le(double %c_2p30, i64 4605261247356731716, i64 2)
  %tk2  = call i1 @test_ulp64_le(double %t_2p30, i64 -4618128898558812909, i64 2)
  %tk3  = call i1 @test_ulp64_le(double %s_1e15, i64 4605905853608283834, i64 2)
  %tk4  = call i1 @test_ulp64_le(double %c_1e15, i64 -4620574379056966849, i64 2)
  %tk5  = call i1 @test_ulp64_le(double %t_1e15, i64 -4613161331092530204, i64 2)
  %tk6  = call i1 @test_ulp64_le(double %s_1e20, i64 -4619384910413732784, i64 2)
  %tk7  = call i1 @test_ulp64_le(double %c_1e20, i64 4605056453202808125, i64 2)
  %tk8  = call i1 @test_ulp32_le(float %sf_2p30, i32 -1088550629, i32 2)
  %tk9  = call i1 @test_ulp32_le(float %cf_2p30, i32 1061774755, i32 2)
  %tk10 = call i1 @test_ulp32_le(float %tf_2p30, i32 -1085742623, i32 2)
  %tk11 = call i1 @test_ulp32_le(float %sf_1e15, i32 1065259839, i32 2)
  %tk12 = call i1 @test_ulp32_le(float %cf_1e15, i32 1037551152, i32 2)
  %tk13 = call i1 @test_ulp32_le(float %tf_1e15, i32 1092027499, i32 2)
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
  %pw_m1p = call double @lml_pow(double -1.0, double f0x7FF0000000000000)
  %pw_m1n = call double @lml_pow(double -1.0, double f0xFFF0000000000000)
  %pw_nip = call double @lml_pow(double f0xFFF0000000000000, double 2.5)
  %pw_nin = call double @lml_pow(double f0xFFF0000000000000, double -2.5)
  %pw_ni3 = call double @lml_pow(double f0xFFF0000000000000, double 3.0)
  %pw_nz3 = call double @lml_pow(double -0.0, double 3.0)
  %pw_nzm3 = call double @lml_pow(double -0.0, double -3.0)
  %pw_nz2 = call double @lml_pow(double -0.0, double 2.0)
  %pw_2_1k = call double @lml_pow(double 2.0, double 1000.0)
  %pw_10_3 = call double @lml_pow(double 10.0, double 308.0)
  %pw_sq2 = call double @lml_pow(double f0x3FF6A09E667F3BCD, double 2000.0)

  %pw_nin_b = bitcast double %pw_nin to i64
  %pw_nz3_b = bitcast double %pw_nz3 to i64
  %pw_nz2_b = bitcast double %pw_nz2 to i64

  %pk0 = fcmp oeq double %pw_m1p, 1.0
  %pk1 = fcmp oeq double %pw_m1n, 1.0
  %pk2 = fcmp oeq double %pw_nip, f0x7FF0000000000000
  %pk3 = icmp eq i64 %pw_nin_b, 0 ; +0.0
  %pk4 = fcmp oeq double %pw_ni3, f0xFFF0000000000000
  %pk5 = icmp eq i64 %pw_nz3_b, -9223372036854775808 ; -0.0
  %pk6 = fcmp oeq double %pw_nzm3, f0xFFF0000000000000 ; -Inf
  %pk7 = icmp eq i64 %pw_nz2_b, 0 ; +0.0
  %pk8 = call i1 @test_ulp64_le(double %pw_2_1k, i64 9110782046170513408, i64 2)
  %pk9 = call i1 @test_ulp64_le(double %pw_10_3, i64 9214871658872686752, i64 2)
  %pk10 = call i1 @test_ulp64_le(double %pw_sq2, i64 9110782046170514024, i64 2)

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
  %ex_fin = call double @lml_exp(double f0x40862E42FEFA39EF)
  %ex_ovf = call double @lml_exp(double f0x40862E42FEFA39F0)
  %ek0 = call i1 @test_ulp64_le(double %ex_fin, i64 9218868437227405098, i64 2)
  %ek1 = fcmp oeq double %ex_ovf, f0x7FF0000000000000
  %exp_ok = and i1 %ek0, %ek1
  %exp_i = zext i1 %exp_ok to i32
  call void @lml_test_record(ptr @t_math_exp, i32 %exp_i)
  ret void
}

; ============================================================================
; 3. lml/http (Linux) Security & Loopback Protocol Regression Tests (H3, L1)
; ============================================================================

@resp_11 = private constant [47 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length: 4294967296\0D\0A\0D\0A"
@resp_12 = private constant [57 x i8] c"HTTP/1.1 304 Not Modified\0D\0AContent-Length: 4294967296\0D\0A\0D\0A"
@resp_13 = private constant [52 x i8] c"HTTP/1.0 200 OK\0D\0ATransfer-Encoding: chunked\0D\0A\0D\0A0\0D\0A\0D\0A"
@resp_14 = private constant [72 x i8] c"HTTP/1.1 101 Switching Protocols\0D\0AConnection: Upgrade\0D\0AUpgrade: test\0D\0A\0D\0A"
@resp_15 = private constant [94 x i8] c"HTTP/1.1 100 Continue\0D\0A\0D\0AHTTP/1.1 103 Early Hints\0D\0A\0D\0AHTTP/1.1 200 OK\0D\0AConnection: close\0D\0A\0D\0Aa\00b"
@binary = private constant [3 x i8] c"a\00b"
@head = private constant [5 x i8] c"HEAD\00"
@connect_verb = private constant [8 x i8] c"CONNECT\00"
@trace = private constant [6 x i8] c"TRACE\00"
@fragment = private constant [11 x i8] c"/path#frag\00"
@t_framing = private constant [31 x i8] c"http/bodyless_protocol_and_eof\00"

declare i16 @llvm.bswap.i16(i16)
declare i32 @poll(ptr, i64, i32)
declare i32 @alarm(i32)
declare i32 @clock_gettime(i32, ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare ptr @__errno_location()
declare i32 @pthread_sigmask(i32, ptr, ptr)
declare i32 @sigpending(ptr)
declare i32 @sigismember(ptr, i32)

define internal i1 @poll_ready(i32 %fd, i16 %events) nounwind {
entry:
  %pfd = alloca { i32, i16, i16 }, align 4
  store i32 %fd, ptr %pfd, align 4
  %ep = getelementptr i8, ptr %pfd, i64 4
  store i16 %events, ptr %ep, align 2
  %rc = call i32 @poll(ptr %pfd, i64 1, i32 5000)
  %ready = icmp eq i32 %rc, 1
  ret i1 %ready
}

; Each child also arms an overall alarm to bound a sequence of partial reads.
define internal void @mock_poll(i32 %fd, i16 %events) nounwind {
entry:
  %ready = call i1 @poll_ready(i32 %fd, i16 %events)
  br i1 %ready, label %done, label %fail
fail:
  call void @_exit(i32 2)
  unreachable
done:
  ret void
}

define internal i1 @child_ok(i32 %pid) nounwind {
entry:
  %status = alloca i32, align 4
  br label %wait
wait:
  %rc = call i32 @waitpid(i32 %pid, ptr %status, i32 0)
  %reaped = icmp eq i32 %rc, %pid
  br i1 %reaped, label %check, label %error
error:
  %ep = call ptr @__errno_location()
  %err = load i32, ptr %ep, align 4
  %intr = icmp eq i32 %err, 4
  br i1 %intr, label %wait, label %fail
check:
  %raw = load i32, ptr %status, align 4
  %ok = icmp eq i32 %raw, 0
  ret i1 %ok
fail:
  ret i1 false
}

define internal i64 @monotonic_ns() nounwind {
entry:
  %ts = alloca [2 x i64], align 8
  %rc = call i32 @clock_gettime(i32 1, ptr %ts)
  %ok = icmp eq i32 %rc, 0
  br i1 %ok, label %read, label %fail
read:
  %sec = load i64, ptr %ts, align 8
  %np = getelementptr i64, ptr %ts, i64 1
  %ns = load i64, ptr %np, align 8
  %base = mul i64 %sec, 1000000000
  %time = add i64 %base, %ns
  ret i64 %time
fail:
  ret i64 -1
}

; Compare the SIGPIPE disposition, mask and pending bit around real TLS I/O.
define internal i1 @pipe_state(ptr %snapshot) nounwind {
entry:
  %mask = alloca [128 x i8], align 8
  %pending = alloca [128 x i8], align 8
  %action = alloca [200 x i8], align 8
  store [16 x i8] zeroinitializer, ptr %snapshot, align 8
  %sa = call i32 @sigaction(i32 13, ptr null, ptr %action)
  %a = call i32 @pthread_sigmask(i32 0, ptr null, ptr %mask)
  %b = call i32 @sigpending(ptr %pending)
  %ab = or i32 %a, %b
  %all = or i32 %ab, %sa
  %ok = icmp eq i32 %all, 0
  br i1 %ok, label %save, label %fail
save:
  %handler = load ptr, ptr %action, align 8
  store ptr %handler, ptr %snapshot, align 8
  %m = call i32 @sigismember(ptr %mask, i32 13)
  %p = call i32 @sigismember(ptr %pending, i32 13)
  %mp = getelementptr i8, ptr %snapshot, i64 8
  %pp = getelementptr i8, ptr %snapshot, i64 12
  store i32 %m, ptr %mp, align 4
  store i32 %p, ptr %pp, align 4
  ret i1 true
fail:
  ret i1 false
}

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
  call void @mock_poll(i32 %fd, i16 4)
  %n = call i64 @send(i32 %fd, ptr %p, i64 %rem, i32 16448)
  %ok = icmp sgt i64 %n, 0
  br i1 %ok, label %adv, label %send_failed
send_failed:
  call void @_exit(i32 6)
  unreachable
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
  call void @mock_poll(i32 %fd, i16 1)
  %n = call i64 @recv(i32 %fd, ptr %p, i64 %r64, i32 64)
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
  call void @_exit(i32 3)
  unreachable
}

define internal void @run_mock_server_child(i32 %srv_fd) nounwind {
entry:
  %rbuf = alloca [4096 x i8], align 1
  %timer = call i32 @alarm(i32 30)
  br label %loop
loop:
  %idx = phi i32 [ 0, %entry ], [ %idx1, %next_conn ]
  %done = icmp sge i32 %idx, 16
  br i1 %done, label %exit_child, label %do_acc
do_acc:
  call void @mock_poll(i32 %srv_fd, i16 1)
  %cfd = call i32 @accept(i32 %srv_fd, ptr null, ptr null)
  %cok = icmp sge i32 %cfd, 0
  br i1 %cok, label %serve, label %accept_failed
accept_failed:
  call void @_exit(i32 4)
  unreachable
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
    i32 11, label %s11
    i32 12, label %s12
    i32 13, label %s13
    i32 14, label %s14
    i32 15, label %s15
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
s11:
  call void @mock_send_all(i32 %cfd, ptr @resp_11, i64 47)
  br label %close_c
s12:
  call void @mock_send_all(i32 %cfd, ptr @resp_12, i64 57)
  br label %close_c
s13:
  call void @mock_send_all(i32 %cfd, ptr @resp_13, i64 52)
  br label %close_c
s14:
  call void @mock_send_all(i32 %cfd, ptr @resp_14, i64 72)
  br label %close_c
s15:
  ; Separate the final binary byte from the headers and first body bytes.
  call void @mock_send_all(i32 %cfd, ptr @resp_15, i64 93)
  %pause = call i32 @usleep(i32 10000)
  %last = getelementptr i8, ptr @resp_15, i64 93
  call void @mock_send_all(i32 %cfd, ptr %last, i64 1)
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

define internal i1 @run_u8_expect(ptr %sess, i16 %port, ptr %host, ptr %method, ptr %exp_body, i32 %exp_len, i32 %exp_rc, i32 %exp_st, i32 %exp_err) nounwind {
entry:
  %buf = alloca %struct.LmlByteBuf, align 8
  %st = alloca i32, align 4
  %err = alloca i32, align 4
  call void @lml_buf_init(ptr %buf)
  %rc = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr %method, ptr %host, i16 %port, i32 0, ptr @s_p_ok, ptr null, ptr null, i32 0, i32 3000, ptr %buf, ptr %st, ptr %err)
  %stv = load i32, ptr %st, align 4
  %erv = load i32, ptr %err, align 4
  %k0 = icmp eq i32 %rc, %exp_rc
  %k1 = icmp eq i32 %stv, %exp_st
  %k2 = icmp eq i32 %erv, %exp_err
  %k01 = and i1 %k0, %k1
  %k02 = and i1 %k01, %k2
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 1
  %len = load i32, ptr %lp, align 4
  %size = icmp eq i32 %len, %exp_len
  %valid = and i1 %size, %k02
  br i1 %valid, label %check, label %done
check:
  %empty = icmp eq i32 %exp_len, 0
  br i1 %empty, label %done, label %body
body:
  %dp = load ptr, ptr %buf, align 8
  %have = icmp ne ptr %dp, null
  br i1 %have, label %cmp_body, label %done
cmp_body:
  %n = zext i32 %exp_len to i64
  %eq = call i32 @memcmp(ptr %dp, ptr %exp_body, i64 %n)
  %ok = icmp eq i32 %eq, 0
  br label %done
done:
  %res = phi i1 [ false, %entry ], [ true, %check ], [ false, %body ], [ %ok, %cmp_body ]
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
  %srv = call i32 @socket(i32 2, i32 2049, i32 0) ; AF_INET, SOCK_STREAM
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
  %li_ok_listen = icmp eq i32 %li_rc, 0
  %li_ok_name = icmp eq i32 %gn_rc, 0
  %li_ok = and i1 %li_ok_listen, %li_ok_name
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
  %t0 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr @s_127, ptr @s_get, ptr @s_exp_hello, i32 5, i32 1, i32 200, i32 0)
  %t1 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr @s_127, ptr @s_get, ptr null, i32 0, i32 0, i32 0, i32 12030)
  %t2 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr @s_127, ptr @s_get, ptr null, i32 0, i32 0, i32 0, i32 12030)
  %t3 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr @s_127, ptr @s_get, ptr @s_exp_plain, i32 5, i32 1, i32 200, i32 0)
  %t4 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr @s_127, ptr @s_get, ptr @s_exp_ok, i32 2, i32 1, i32 200, i32 0)
  %t5 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr @s_127, ptr @s_get, ptr @s_exp_hw, i32 11, i32 1, i32 200, i32 0)
  %t6 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr @s_127, ptr @s_get, ptr null, i32 0, i32 0, i32 0, i32 12030)
  %t7 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr @s_127, ptr @s_get, ptr null, i32 0, i32 0, i32 0, i32 12030)
  %t8 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr @s_127, ptr @s_get, ptr null, i32 0, i32 0, i32 0, i32 12030)
  %t9 = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr @s_127, ptr @s_get, ptr null, i32 0, i32 0, i32 0, i32 12030)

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

  ; 3. Long UTF-16 path (>1024 chars: "/" + 1100*'a' + "Z") via lml_http_request_w + SIGPIPE disposition check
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
  %r_u16 = call i32 @lml_http_request_w(ptr %sess, ptr @w_ua, ptr @w_get, ptr @w_127, i16 %port, i32 0, ptr %long_w, ptr null, ptr null, i32 0, i32 3000, ptr %buf, ptr %st, ptr %err)
  %st_u16 = load i32, ptr %st, align 4
  %dp_u16 = load ptr, ptr %buf, align 8
  %eq_u16 = call i32 @lml_str_eq(ptr %dp_u16, ptr @s_exp_long)
  call void @lml_buf_free(ptr %buf)

  %head = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr @s_127, ptr @head, ptr null, i32 0, i32 1, i32 200, i32 0)
  %cached = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr @s_127, ptr @s_get, ptr null, i32 0, i32 1, i32 304, i32 0)
  %te10 = call i1 @run_std2_fail_rollback(i16 %port)
  %upgrade = call i1 @run_std2_fail_rollback(i16 %port)
  %eof = call i1 @run_u8_expect(ptr %sess, i16 %port, ptr @s_127, ptr @s_get, ptr @binary, i32 3, i32 1, i32 200, i32 0)
  %framing_1 = and i1 %head, %cached
  %framing_2 = and i1 %framing_1, %te10
  %framing_3 = and i1 %framing_2, %upgrade
  %framing_4 = and i1 %framing_3, %eof
  %framing_i = zext i1 %framing_4 to i32
  call void @lml_test_record(ptr @t_framing, i32 %framing_i)
  %child_ok = call i1 @child_ok(i32 %pid)

  ; Initialize OpenSSL session & verify process-wide SIGPIPE disposition was NOT mutated
  %sctx = call ptr @lml_http_session_borrow_handle(ptr %sess, ptr null)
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
  %u_tls = and i1 %ua2, %u4
  %u_ok = and i1 %u_tls, %child_ok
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

; ============================================================================
; 4. Domain-2 HTTP Regression Tests (STD2-H2, H3, H4, M1, M3, L1, L2)
; ============================================================================

define internal void @run_std2_mock_child(i32 %srv_fd) nounwind {
entry:
  %rbuf = alloca [4096 x i8], align 1
  %timer = call i32 @alarm(i32 30)
  %tmp = alloca [16 x i8], align 1
  br label %loop
loop:
  %idx = phi i32 [ 0, %entry ], [ %idx1, %next_c ]
  %done = icmp sge i32 %idx, 16
  br i1 %done, label %exit_c, label %acc
acc:
  call void @mock_poll(i32 %srv_fd, i16 1)
  %cfd = call i32 @accept(i32 %srv_fd, ptr null, ptr null)
  %cok = icmp sge i32 %cfd, 0
  br i1 %cok, label %serve, label %accept_failed
accept_failed:
  call void @_exit(i32 4)
  unreachable
serve:
  %z = call ptr @memset(ptr %rbuf, i32 0, i64 4096)
  %tls = icmp eq i32 %idx, 15
  br i1 %tls, label %s15_tls, label %http
http:
  %rn = call i32 @mock_read_req(i32 %cfd, ptr %rbuf)
  switch i32 %idx, label %accept_failed [
    i32 0,  label %s0
    i32 1,  label %s1
    i32 2,  label %s2
    i32 3,  label %s3
    i32 4,  label %s4
    i32 5,  label %s5
    i32 6,  label %s6
    i32 7,  label %s7
    i32 8,  label %s8
    i32 9,  label %s9
    i32 10, label %s10_ka_cl
    i32 11, label %s11_ka_ch
    i32 12, label %s12_ka_204
    i32 13, label %s13_drip
    i32 14, label %s14_post_cl0
  ]
s0:  call void @mock_send_all(i32 %cfd, ptr @r2_0_te_gz, i64 49)
     br label %close_c
s1:  call void @mock_send_all(i32 %cfd, ptr @r2_1_te_cg, i64 58)
     br label %close_c
s2:  call void @mock_send_all(i32 %cfd, ptr @r2_2_te_cl, i64 81)
     br label %close_c
s3:  call void @mock_send_all(i32 %cfd, ptr @r2_3_barelf, i64 42)
     br label %close_c
s4:  call void @mock_send_all(i32 %cfd, ptr @r2_4_noname, i64 50)
     br label %close_c
s5:  call void @mock_send_all(i32 %cfd, ptr @r2_5_clsp, i64 44)
     br label %close_c
s6:  call void @mock_send_all(i32 %cfd, ptr @r2_6_fold, i64 41)
     br label %close_c
s7:  call void @mock_send_all(i32 %cfd, ptr @r2_7_st600, i64 39)
     br label %close_c
s8:  call void @mock_send_all(i32 %cfd, ptr @r2_8_trnc, i64 63)
     br label %close_c
s9:  call void @mock_send_all(i32 %cfd, ptr @r2_9_tr_bad, i64 73)
     br label %close_c
s10_ka_cl:
  call void @mock_send_all(i32 %cfd, ptr @r2_10_ka_cl, i64 67)
  call void @mock_poll(i32 %cfd, i16 1)
  %ka0 = call i64 @recv(i32 %cfd, ptr %tmp, i64 16, i32 64)
  %closed0 = icmp eq i64 %ka0, 0
  br i1 %closed0, label %close_c, label %accept_failed
s11_ka_ch:
  call void @mock_send_all(i32 %cfd, ptr @r2_11_ka_ch, i64 86)
  call void @mock_poll(i32 %cfd, i16 1)
  %ka1 = call i64 @recv(i32 %cfd, ptr %tmp, i64 16, i32 64)
  %closed1 = icmp eq i64 %ka1, 0
  br i1 %closed1, label %close_c, label %accept_failed
s12_ka_204:
  call void @mock_send_all(i32 %cfd, ptr @r2_12_ka_204, i64 51)
  call void @mock_poll(i32 %cfd, i16 1)
  %ka2 = call i64 @recv(i32 %cfd, ptr %tmp, i64 16, i32 64)
  %closed2 = icmp eq i64 %ka2, 0
  br i1 %closed2, label %close_c, label %accept_failed
s13_drip:
  br label %drip_loop
drip_loop:
  %di = phi i64 [ 0, %s13_drip ], [ %di1, %drip_step ]
  %ddone = icmp sge i64 %di, 59
  br i1 %ddone, label %close_c, label %drip_send
drip_send:
  %dp = getelementptr [59 x i8], ptr @r2_13_drip, i64 0, i64 %di
  call void @mock_poll(i32 %cfd, i16 4)
  %sn = call i64 @send(i32 %cfd, ptr %dp, i64 1, i32 16448)
  %sok = icmp sgt i64 %sn, 0
  br i1 %sok, label %drip_step, label %close_c
drip_step:
  %us = call i32 @usleep(i32 40000) ; 40ms per byte -> 2.3s total vs 200ms client timeout
  %di1 = add i64 %di, 1
  br label %drip_loop
s14_post_cl0:
  %has_cl0 = call i32 @lml_str_find(ptr %rbuf, ptr @s2_cl0_ndl)
  %cl0_ok = icmp sge i32 %has_cl0, 0
  br i1 %cl0_ok, label %s14_ok, label %s14_bad
s14_ok:
  call void @mock_send_all(i32 %cfd, ptr @r2_14_cl0_ok, i64 41)
  br label %close_c
s14_bad:
  call void @mock_send_all(i32 %cfd, ptr @resp_10_bad, i64 42)
  br label %close_c
s15_tls:
  ; Read the TLS record directly. A ClientHello has no HTTP terminator.
  br label %hello_read
hello_read:
  %offset = phi i64 [ 0, %s15_tls ], [ %total, %hello_read ]
  call void @mock_poll(i32 %cfd, i16 1)
  %dst = getelementptr i8, ptr %rbuf, i64 %offset
  %room = sub i64 4096, %offset
  %got = call i64 @recv(i32 %cfd, ptr %dst, i64 %room, i32 64)
  %positive = icmp sgt i64 %got, 0
  %total = add i64 %offset, %got
  ; The receive buffer was zeroed. Once the five-byte header is present,
  ; drain the advertised record before closing to avoid an unread-data RST.
  %lenp = getelementptr i8, ptr %rbuf, i64 3
  %network = load i16, ptr %lenp, align 1
  %host = call i16 @llvm.bswap.i16(i16 %network)
  %length = zext i16 %host to i64
  %target = add i64 %length, 5
  %short = icmp ult i64 %total, %target
  %more = and i1 %positive, %short
  br i1 %more, label %hello_read, label %hello_check
hello_check:
  %record = load i8, ptr %rbuf, align 1
  %hp = getelementptr i8, ptr %rbuf, i64 5
  %type = load i8, ptr %hp, align 1
  %handshake = icmp eq i8 %record, 22
  %hello = icmp eq i8 %type, 1
  %match = and i1 %hello, %handshake
  %valid = and i1 %match, %positive
  br i1 %valid, label %garbage, label %accept_failed
garbage:
  call void @mock_send_all(i32 %cfd, ptr @resp_10_bad, i64 42)
  br label %close_c
close_c:
  %cl = call i32 @close(i32 %cfd)
  br label %next_c
next_c:
  %idx1 = add i32 %idx, 1
  br label %loop
exit_c:
  %cl_s = call i32 @close(i32 %srv_fd)
  call void @_exit(i32 0)
  unreachable
}

define internal i1 @run_std2_fail_rollback(i16 %port) nounwind {
entry:
  %buf = alloca %struct.LmlByteBuf, align 8
  %st = alloca i32, align 4
  %err = alloca i32, align 4
  call void @lml_buf_init(ptr %buf)
  %p0 = call i32 @lml_buf_push_cstr(ptr %buf, ptr @s2_pre)
  %rc = call i32 @lml_http_request_u8(ptr null, ptr @s_ua_ok, ptr @s_get, ptr @s_127, i16 %port, i32 0, ptr @s_p_ok, ptr null, ptr null, i32 0, i32 2000, ptr %buf, ptr %st, ptr %err)
  %erv = load i32, ptr %err, align 4
  %dp = load ptr, ptr %buf, align 8
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 1
  %lv = load i32, ptr %lp, align 4
  %eq = call i32 @lml_str_eq(ptr %dp, ptr @s2_pre)
  call void @lml_buf_free(ptr %buf)
  %c0 = icmp eq i32 %rc, 0
  %c1 = icmp eq i32 %erv, 12030
  %c2 = icmp eq i32 %lv, 4
  %c3 = icmp ne i32 %eq, 0
  %a0 = and i1 %c0, %c1
  %a1 = and i1 %c2, %c3
  %ok = and i1 %a0, %a1
  ret i1 %ok
}

define internal void @test_http_std2_regress() nounwind {
entry:
  %sess = alloca %struct.LmlHttpSession, align 8
  %buf = alloca %struct.LmlByteBuf, align 8
  %st = alloca i32, align 4
  %err = alloca i32, align 4
  %addr = alloca [16 x i8], align 4
  %addr6 = alloca [28 x i8], align 4
  %alen = alloca i32, align 4
  %one = alloca i32, align 4
  %prior = alloca [16 x i8], align 8
  %post = alloca [16 x i8], align 8
  %needle = alloca %struct.LmlByteBuf, align 8
  %rbuf6 = alloca [4096 x i8], align 1

  call void @lml_http_session_init(ptr %sess)

  ; 1. STD2-H2 & L1: forbidden headers, port==0, bad verb/host/path
  call void @lml_buf_init(ptr %buf)
  %r0 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_get, ptr @s_127, i16 80, i32 0, ptr @s_p_ok, ptr @s2_hdr_host, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e0 = load i32, ptr %err, align 4
  %r1 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_get, ptr @s_127, i16 80, i32 0, ptr @s_p_ok, ptr @s2_hdr_cl, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e1 = load i32, ptr %err, align 4
  %r2 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_get, ptr @s_127, i16 80, i32 0, ptr @s_p_ok, ptr @s2_hdr_te, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e2 = load i32, ptr %err, align 4
  %r3 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_get, ptr @s_127, i16 80, i32 0, ptr @s_p_ok, ptr @s2_hdr_conn, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e3 = load i32, ptr %err, align 4
  %r4 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_get, ptr @s_127, i16 0, i32 0, ptr @s_p_ok, ptr null, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e4 = load i32, ptr %err, align 4
  %r5 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s2_v_bad, ptr @s_127, i16 80, i32 0, ptr @s_p_ok, ptr null, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e5 = load i32, ptr %err, align 4
  %r6 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_get, ptr @s2_h_at, i16 80, i32 0, ptr @s_p_ok, ptr null, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e6 = load i32, ptr %err, align 4
  %r7 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_get, ptr @s2_h_col, i16 80, i32 0, ptr @s_p_ok, ptr null, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e7 = load i32, ptr %err, align 4
  %r8 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_get, ptr @s_127, i16 80, i32 0, ptr @s2_p_nonorg, ptr null, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e8 = load i32, ptr %err, align 4
  %r9 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @connect_verb, ptr @s_127, i16 80, i32 0, ptr @s_p_ok, ptr null, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e9 = load i32, ptr %err, align 4
  %rc9 = icmp eq i32 %r9, 0
  %ie9 = icmp eq i32 %e9, 87
  %invalid9 = and i1 %rc9, %ie9
  %r10 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @trace, ptr @s_127, i16 80, i32 0, ptr @s_p_ok, ptr null, ptr @binary, i32 3, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e10 = load i32, ptr %err, align 4
  %rc10 = icmp eq i32 %r10, 0
  %ie10 = icmp eq i32 %e10, 87
  %invalid10 = and i1 %rc10, %ie10
  %r11 = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_get, ptr @s_127, i16 80, i32 0, ptr @fragment, ptr null, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e11 = load i32, ptr %err, align 4
  %rc11 = icmp eq i32 %r11, 0
  %ie11 = icmp eq i32 %e11, 87
  %invalid11 = and i1 %rc11, %ie11
  call void @lml_buf_free(ptr %buf)

  %ro0 = or i32 %r0, %r1
  %ro1 = or i32 %r2, %r3
  %ro2 = or i32 %r4, %r5
  %ro3 = or i32 %r6, %r7
  %ro4 = or i32 %ro0, %ro1
  %ro5 = or i32 %ro2, %ro3
  %ro6 = or i32 %ro4, %ro5
  %ro7 = or i32 %ro6, %r8
  %in_r0 = icmp eq i32 %ro7, 0
  %ie0 = icmp eq i32 %e0, 87
  %ie1 = icmp eq i32 %e1, 87
  %ie2 = icmp eq i32 %e2, 87
  %ie3 = icmp eq i32 %e3, 87
  %ie4 = icmp eq i32 %e4, 87
  %ie5 = icmp eq i32 %e5, 87
  %ie6 = icmp eq i32 %e6, 87
  %ie7 = icmp eq i32 %e7, 87
  %ie8 = icmp eq i32 %e8, 87
  %ia0 = and i1 %in_r0, %ie0
  %ia1 = and i1 %ie1, %ie2
  %ia2 = and i1 %ie3, %ie4
  %ia3 = and i1 %ie5, %ie6
  %ia4 = and i1 %ie7, %ie8
  %ib0 = and i1 %ia0, %ia1
  %ib1 = and i1 %ia2, %ia3
  %ib2 = and i1 %ib0, %ib1
  %basic = and i1 %ib2, %ia4
  %methods = and i1 %invalid9, %invalid10
  %extra = and i1 %methods, %invalid11
  %in_ok = and i1 %basic, %extra
  %in_i = zext i1 %in_ok to i32
  call void @lml_test_record(ptr @t_http_std2_in, i32 %in_i)

  ; 2. STD2-H3, H4, M3, L1, L2 loopback server tests
  %srv = call i32 @socket(i32 2, i32 2049, i32 0)
  %srv_ok = icmp sge i32 %srv, 0
  br i1 %srv_ok, label %s2_bind, label %s2_fail
s2_bind:
  store i32 1, ptr %one, align 4
  %so = call i32 @setsockopt(i32 %srv, i32 1, i32 2, ptr %one, i32 4)
  %za = call ptr @memset(ptr %addr, i32 0, i64 16)
  store i16 2, ptr %addr, align 2
  %ap4 = getelementptr [16 x i8], ptr %addr, i64 0, i64 4
  store i32 16777343, ptr %ap4, align 4
  %brc = call i32 @bind(i32 %srv, ptr %addr, i32 16)
  %bok = icmp eq i32 %brc, 0
  br i1 %bok, label %s2_listen, label %s2_fail_cl
s2_listen:
  store i32 16, ptr %alen, align 4
  %gn = call i32 @getsockname(i32 %srv, ptr %addr, ptr %alen)
  %lrc = call i32 @listen(i32 %srv, i32 32)
  %lok_listen = icmp eq i32 %lrc, 0
  %lok_name = icmp eq i32 %gn, 0
  %lok = and i1 %lok_listen, %lok_name
  br i1 %lok, label %s2_fork, label %s2_fail_cl
s2_fork:
  %ph_p = getelementptr [16 x i8], ptr %addr, i64 0, i64 2
  %pl_p = getelementptr [16 x i8], ptr %addr, i64 0, i64 3
  %ph8 = load i8, ptr %ph_p, align 1
  %pl8 = load i8, ptr %pl_p, align 1
  %ph16 = zext i8 %ph8 to i16
  %pl16 = zext i8 %pl8 to i16
  %psh = shl i16 %ph16, 8
  %port = or i16 %psh, %pl16
  %pid = call i32 @fork()
  %is_ch = icmp eq i32 %pid, 0
  br i1 %is_ch, label %s2_child, label %s2_parent
s2_child:
  call void @run_std2_mock_child(i32 %srv)
  unreachable
s2_parent:
  %cl_ps = call i32 @close(i32 %srv)
  %fok = icmp sgt i32 %pid, 0
  br i1 %fok, label %s2_run, label %s2_fail
s2_run:
  ; Cases 0..9: H3/L1 malformed responses + chunked rollback on case 8
  %k0 = call i1 @run_std2_fail_rollback(i16 %port)
  %k1 = call i1 @run_std2_fail_rollback(i16 %port)
  %k2 = call i1 @run_std2_fail_rollback(i16 %port)
  %k3 = call i1 @run_std2_fail_rollback(i16 %port)
  %k4 = call i1 @run_std2_fail_rollback(i16 %port)
  %k5 = call i1 @run_std2_fail_rollback(i16 %port)
  %k6 = call i1 @run_std2_fail_rollback(i16 %port)
  %k7 = call i1 @run_std2_fail_rollback(i16 %port)
  %k8 = call i1 @run_std2_fail_rollback(i16 %port)
  %k9 = call i1 @run_std2_fail_rollback(i16 %port)
  ; Cases 10..12: H4 Keep-Alive CL, chunked, 204
  %k10 = call i1 @run_u8_expect(ptr null, i16 %port, ptr @s_127, ptr @s_get, ptr @s_exp_hello, i32 5, i32 1, i32 200, i32 0)
  %k11 = call i1 @run_u8_expect(ptr null, i16 %port, ptr @s_127, ptr @s_get, ptr @s_exp_hello, i32 5, i32 1, i32 200, i32 0)
  %k12 = call i1 @run_u8_expect(ptr null, i16 %port, ptr @s_127, ptr @s_get, ptr null, i32 0, i32 1, i32 204, i32 0)
  ; Case 13: H4 slow-drip 40ms/byte with 200ms timeout -> 12002
  call void @lml_buf_init(ptr %buf)
  %rc_dr = call i32 @lml_http_request_u8(ptr null, ptr @s_ua_ok, ptr @s_get, ptr @s_127, i16 %port, i32 0, ptr @s_p_ok, ptr null, ptr null, i32 0, i32 200, ptr %buf, ptr %st, ptr %err)
  %er_dr = load i32, ptr %err, align 4
  call void @lml_buf_free(ptr %buf)
  %k13a = icmp eq i32 %rc_dr, 0
  %k13b = icmp eq i32 %er_dr, 12002
  %k13 = and i1 %k13a, %k13b
  ; Case 14: M3 empty POST emits Content-Length: 0
  call void @lml_buf_init(ptr %buf)
  %rc_p0 = call i32 @lml_http_request_u8(ptr null, ptr @s_ua_ok, ptr @s_post, ptr @s_127, i16 %port, i32 0, ptr @s_p_ok, ptr null, ptr null, i32 0, i32 2000, ptr %buf, ptr %st, ptr %err)
  %st_p0 = load i32, ptr %st, align 4
  %dp_p0 = load ptr, ptr %buf, align 8
  %eq_p0 = call i32 @lml_str_eq(ptr %dp_p0, ptr @s2_exp_cl0)
  call void @lml_buf_free(ptr %buf)
  %k14a = icmp eq i32 %rc_p0, 1
  %k14b = icmp eq i32 %st_p0, 200
  %k14c = icmp ne i32 %eq_p0, 0
  %k14ab = and i1 %k14a, %k14b
  %k14 = and i1 %k14ab, %k14c
  ; Case 15: L2 TLS failure leaves OpenSSL error queue empty (ERR_clear_error) & min_proto == 0x0303
  call void @lml_buf_init(ptr %buf)
  %sig0 = call i1 @pipe_state(ptr %prior)
  %begin = call i64 @monotonic_ns()
  %rc_tl = call i32 @lml_http_request_u8(ptr %sess, ptr @s_ua_ok, ptr @s_get, ptr @s_127, i16 %port, i32 1, ptr @s_p_ok, ptr null, ptr null, i32 0, i32 2000, ptr %buf, ptr %st, ptr %err)
  %end = call i64 @monotonic_ns()
  %elapsed = sub i64 %end, %begin
  %fast = icmp ult i64 %elapsed, 1000000000
  %clock_ok = icmp sge i64 %begin, 0
  %quick = and i1 %fast, %clock_ok
  %sig1 = call i1 @pipe_state(ptr %post)
  %signals = and i1 %sig0, %sig1
  %sigcmp = call i32 @memcmp(ptr %prior, ptr %post, i64 16)
  %unchanged = icmp eq i32 %sigcmp, 0
  %signal_ok = and i1 %signals, %unchanged
  %er_tl = load i32, ptr %err, align 4
  %ssl_q = call i64 @ERR_peek_error()
  call void @lml_buf_free(ptr %buf)
  %child_ok = call i1 @child_ok(i32 %pid)

  %pa0 = and i1 %k0, %k1
  %pa1 = and i1 %k2, %k3
  %pa2 = and i1 %k4, %k5
  %pa3 = and i1 %k6, %k7
  %pa4 = and i1 %k8, %k9
  %pa5 = and i1 %k10, %k11
  %pa6 = and i1 %k12, %k13
  %pb0 = and i1 %pa0, %pa1
  %pb1 = and i1 %pa2, %pa3
  %pb2 = and i1 %pa4, %pa5
  %pb3 = and i1 %pa6, %k14
  %pc0 = and i1 %pb0, %pb1
  %pc1 = and i1 %pb2, %pb3
  %responses = and i1 %pc0, %pc1
  %io_ok = and i1 %responses, %child_ok
  %io_i = zext i1 %io_ok to i32
  call void @lml_test_record(ptr @t_http_std2_io, i32 %io_i)

  ; 3. STD2-L2 TLS min proto version == 0x0303 + ERR_peek_error == 0 + STD2-M1 IPv6 Host brackets
  %ctx = call ptr @lml_http_session_borrow_handle(ptr %sess, ptr null)
  %ctx_ok = icmp ne ptr %ctx, null
  br i1 %ctx_ok, label %protocol, label %no_ctx
no_ctx:
  call void @lml_http_session_close(ptr %sess)
  call void @lml_test_record(ptr @t_http_std2_v6, i32 0)
  ret void
protocol:
  %min_p = call i64 @SSL_CTX_ctrl(ptr %ctx, i32 130, i64 0, ptr null) ; SSL_CTRL_GET_MIN_PROTO_VERSION
  call void @lml_http_session_close(ptr %sess)
  %t_tl0 = icmp eq i32 %rc_tl, 0
  %t_tl1 = icmp eq i32 %er_tl, 12175
  %t_tl2 = icmp eq i64 %ssl_q, 0
  %t_tl3 = icmp eq i64 %min_p, 771 ; TLS1_2_VERSION = 0x0303
  %tl_01 = and i1 %t_tl0, %t_tl1
  %tl_23 = and i1 %t_tl2, %t_tl3
  %tls_error = and i1 %tl_01, %tl_23
  %tls_io = and i1 %signal_ok, %quick
  %tls_ok = and i1 %tls_error, %tls_io

  ; IPv6 loopback Host: [::1]:port test
  %s6 = call i32 @socket(i32 10, i32 2049, i32 0) ; AF_INET6 = 10
  %s6_ok = icmp sge i32 %s6, 0
  br i1 %s6_ok, label %v6_bind, label %v6_skip
v6_bind:
  store i32 1, ptr %one, align 4
  %so6 = call i32 @setsockopt(i32 %s6, i32 1, i32 2, ptr %one, i32 4)
  %z6 = call ptr @memset(ptr %addr6, i32 0, i64 28)
  store i16 10, ptr %addr6, align 2 ; AF_INET6
  %a6_lo = getelementptr [28 x i8], ptr %addr6, i64 0, i64 23 ; sin6_addr[15] = 1 (::1)
  store i8 1, ptr %a6_lo, align 1
  %b6 = call i32 @bind(i32 %s6, ptr %addr6, i32 28)
  %b6_ok = icmp eq i32 %b6, 0
  br i1 %b6_ok, label %v6_listen, label %v6_close_skip
v6_listen:
  store i32 28, ptr %alen, align 4
  %gn6 = call i32 @getsockname(i32 %s6, ptr %addr6, ptr %alen)
  %l6 = call i32 @listen(i32 %s6, i32 8)
  %l6_ok_listen = icmp eq i32 %l6, 0
  %l6_ok_name = icmp eq i32 %gn6, 0
  %l6_ok = and i1 %l6_ok_listen, %l6_ok_name
  br i1 %l6_ok, label %v6_fork, label %v6_fail
v6_fork:
  %p6h_p = getelementptr [28 x i8], ptr %addr6, i64 0, i64 2
  %p6l_p = getelementptr [28 x i8], ptr %addr6, i64 0, i64 3
  %p6h8 = load i8, ptr %p6h_p, align 1
  %p6l8 = load i8, ptr %p6l_p, align 1
  %p6h16 = zext i8 %p6h8 to i16
  %p6l16 = zext i8 %p6l8 to i16
  %p6sh = shl i16 %p6h16, 8
  %port6 = or i16 %p6sh, %p6l16
  %pid6 = call i32 @fork()
  %forked = icmp sge i32 %pid6, 0
  br i1 %forked, label %v6_dispatch, label %v6_fail
v6_fail:
  %close6 = call i32 @close(i32 %s6)
  br label %v6_done
v6_dispatch:
  %ch6 = icmp eq i32 %pid6, 0
  br i1 %ch6, label %v6_child, label %v6_parent
v6_child:
  %timer = call i32 @alarm(i32 15)
  call void @lml_buf_init(ptr %needle)
  %port32 = zext i16 %port6 to i32
  %prefix = call i32 @lml_buf_push_cstr(ptr %needle, ptr @s2_v6_ndl)
  %digits = call i32 @lml_buf_push_u32_dec(ptr %needle, i32 %port32)
  %suffix = call i32 @lml_buf_push_cstr(ptr %needle, ptr @s2_crlf)
  %partial = and i32 %prefix, %digits
  %full = and i32 %partial, %suffix
  %built = icmp ne i32 %full, 0
  br i1 %built, label %v6_accept, label %v6_bad
v6_accept:
  %second = phi i1 [ false, %v6_child ], [ true, %v6_cl_c ]
  call void @mock_poll(i32 %s6, i16 1)
  %c6 = call i32 @accept(i32 %s6, ptr null, ptr null)
  %c6_ok = icmp sge i32 %c6, 0
  br i1 %c6_ok, label %v6_serve, label %v6_bad
v6_bad:
  call void @_exit(i32 5)
  unreachable
v6_serve:
  %z6r = call ptr @memset(ptr %rbuf6, i32 0, i64 4096)
  %rn6 = call i32 @mock_read_req(i32 %c6, ptr %rbuf6)
  %expected_host = load ptr, ptr %needle, align 8
  %f6 = call i32 @lml_str_find(ptr %rbuf6, ptr %expected_host)
  %f6_ok = icmp sge i32 %f6, 0
  br i1 %f6_ok, label %v6_send_ok, label %v6_send_bad
v6_send_ok:
  call void @mock_send_all(i32 %c6, ptr @r2_15_v6_ok, i64 40)
  br label %v6_cl_c
v6_send_bad:
  call void @mock_send_all(i32 %c6, ptr @resp_10_bad, i64 42)
  br label %v6_cl_c
v6_cl_c:
  %cl_c6 = call i32 @close(i32 %c6)
  br i1 %second, label %v6_ch_exit, label %v6_accept
v6_ch_exit:
  call void @lml_buf_free(ptr %needle)
  %cl_s6c = call i32 @close(i32 %s6)
  call void @_exit(i32 0)
  unreachable
v6_parent:
  %cl_s6p = call i32 @close(i32 %s6)
  %bare = call i1 @run_u8_expect(ptr null, i16 %port6, ptr @s2_v6_host, ptr @s_get, ptr @s2_exp_v6, i32 2, i32 1, i32 200, i32 0)
  %bracketed = call i1 @run_u8_expect(ptr null, i16 %port6, ptr @s2_bracketed, ptr @s_get, ptr @s2_exp_v6, i32 2, i32 1, i32 200, i32 0)
  %wp6 = call i1 @child_ok(i32 %pid6)
  %v6_body = and i1 %bare, %bracketed
  %v6_ok = and i1 %v6_body, %wp6
  br label %v6_done
v6_close_skip:
  %cl_s6k = call i32 @close(i32 %s6)
  br label %v6_skip
v6_skip:
  br label %v6_done
v6_done:
  %v6_res = phi i1 [ %v6_ok, %v6_parent ], [ true, %v6_skip ], [ false, %v6_fail ]
  %all_v6_tls = and i1 %tls_ok, %v6_res
  %v6_i = zext i1 %all_v6_tls to i32
  call void @lml_test_record(ptr @t_http_std2_v6, i32 %v6_i)
  ret void

s2_fail_cl:
  %cl_sf = call i32 @close(i32 %srv)
  br label %s2_fail
s2_fail:
  call void @lml_http_session_close(ptr %sess)
  call void @lml_test_record(ptr @t_http_std2_io, i32 0)
  call void @lml_test_record(ptr @t_http_std2_v6, i32 0)
  ret void
}

define dso_local i32 @main() nounwind {
entry:
  call void @lml_test_reset()
  call void @test_compress_regress()
  call void @test_math_regress()
  call void @test_tcp_loopback()
  call void @test_http_regress()
  call void @test_http_std2_regress()
  call void @test_http_send_and_ae()
  %rc = call i32 @lml_test_finish()
  ret i32 %rc
}

; Verify caller-supplied Accept-Encoding is rejected and http_write_all uses its
; dedicated 15s upload deadline instead of sharing a short recv_timeout_ms.
define internal void @test_http_send_and_ae() nounwind {
entry:
  %buf = alloca %struct.LmlByteBuf, align 8
  %st = alloca i32, align 4
  %err = alloca i32, align 4
  %addr = alloca [16 x i8], align 4
  %alen = alloca i32, align 4
  %one = alloca i32, align 4
  %rcvsz = alloca i32, align 4
  %drain = alloca [8192 x i8], align 1

  ; 1. Reject caller-supplied Accept-Encoding (case-insensitive) with ERROR_INVALID_PARAMETER (87).
  call void @lml_buf_init(ptr %buf)
  %r_ae1 = call i32 @lml_http_request_u8(ptr null, ptr @s_ua_ok, ptr @s_get, ptr @s_127, i16 80, i32 0, ptr @s_p_ok, ptr @s2_hdr_ae1, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e_ae1 = load i32, ptr %err, align 4
  %r_ae2 = call i32 @lml_http_request_u8(ptr null, ptr @s_ua_ok, ptr @s_get, ptr @s_127, i16 80, i32 0, ptr @s_p_ok, ptr @s2_hdr_ae2, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e_ae2 = load i32, ptr %err, align 4
  call void @lml_buf_free(ptr %buf)
  %ae_r = or i32 %r_ae1, %r_ae2
  %ae_r0 = icmp eq i32 %ae_r, 0
  %ae_e1 = icmp eq i32 %e_ae1, 87
  %ae_e2 = icmp eq i32 %e_ae2, 87
  %ae_ea = and i1 %ae_e1, %ae_e2
  %ae_ok = and i1 %ae_r0, %ae_ea

  ; 2. Dedicated 15s upload deadline: server sets small SO_RCVBUF and delays 200ms
  ; before draining a 2 MiB POST while client recv_timeout_ms is only 120ms.
  %srv = call i32 @socket(i32 2, i32 2049, i32 0)
  %srv_ok = icmp sge i32 %srv, 0
  br i1 %srv_ok, label %do_bind, label %fail_early
do_bind:
  store i32 1, ptr %one, align 4
  %so1 = call i32 @setsockopt(i32 %srv, i32 1, i32 2, ptr %one, i32 4)
  store i32 4096, ptr %rcvsz, align 4
  %so2 = call i32 @setsockopt(i32 %srv, i32 1, i32 8, ptr %rcvsz, i32 4) ; SO_RCVBUF
  %za = call ptr @memset(ptr %addr, i32 0, i64 16)
  store i16 2, ptr %addr, align 2
  %ap4 = getelementptr [16 x i8], ptr %addr, i64 0, i64 4
  store i32 16777343, ptr %ap4, align 4
  %brc = call i32 @bind(i32 %srv, ptr %addr, i32 16)
  %bok = icmp eq i32 %brc, 0
  br i1 %bok, label %do_listen, label %fail_srv
do_listen:
  store i32 16, ptr %alen, align 4
  %gn = call i32 @getsockname(i32 %srv, ptr %addr, ptr %alen)
  %lrc = call i32 @listen(i32 %srv, i32 4)
  %bl = or i32 %gn, %lrc
  %lok = icmp eq i32 %bl, 0
  br i1 %lok, label %do_fork, label %fail_srv
do_fork:
  %ph_p = getelementptr [16 x i8], ptr %addr, i64 0, i64 2
  %pl_p = getelementptr [16 x i8], ptr %addr, i64 0, i64 3
  %ph8 = load i8, ptr %ph_p, align 1
  %pl8 = load i8, ptr %pl_p, align 1
  %ph16 = zext i8 %ph8 to i16
  %pl16 = zext i8 %pl8 to i16
  %psh = shl i16 %ph16, 8
  %port = or i16 %psh, %pl16
  %pid = call i32 @fork()
  %is_ch = icmp eq i32 %pid, 0
  br i1 %is_ch, label %child, label %parent
child:
  %tm = call i32 @alarm(i32 15)
  call void @mock_poll(i32 %srv, i16 1)
  %cfd = call i32 @accept(i32 %srv, ptr null, ptr null)
  %cok = icmp sge i32 %cfd, 0
  br i1 %cok, label %ch_delay, label %ch_bad
ch_delay:
  ; Hold off reading for 200ms (> 120ms recv_timeout_ms) so client send blocks past recv_timeout_ms.
  %slp = call i32 @usleep(i32 200000)
  ; Read first chunk containing the HTTP request headers to compute exact total request length.
  call void @mock_poll(i32 %cfd, i16 1)
  %nr0 = call i64 @recv(i32 %cfd, ptr %drain, i64 8192, i32 64)
  %nr0_ok = icmp sgt i64 %nr0, 4
  br i1 %nr0_ok, label %ch_find_hdr, label %ch_bad
ch_find_hdr:
  %hi = phi i64 [ 0, %ch_delay ], [ %hi1, %ch_fh_next ]
  %hlim = sub i64 %nr0, 3
  %hdn = icmp sge i64 %hi, %hlim
  br i1 %hdn, label %ch_bad, label %ch_fh_chk
ch_fh_chk:
  %hp0 = getelementptr [8192 x i8], ptr %drain, i64 0, i64 %hi
  %hp1 = getelementptr i8, ptr %hp0, i64 1
  %hp2 = getelementptr i8, ptr %hp0, i64 2
  %hp3 = getelementptr i8, ptr %hp0, i64 3
  %hc0 = load i8, ptr %hp0, align 1
  %hc1 = load i8, ptr %hp1, align 1
  %hc2 = load i8, ptr %hp2, align 1
  %hc3 = load i8, ptr %hp3, align 1
  %hm0 = icmp eq i8 %hc0, 13
  %hm1 = icmp eq i8 %hc1, 10
  %hm2 = icmp eq i8 %hc2, 13
  %hm3 = icmp eq i8 %hc3, 10
  %hm01 = and i1 %hm0, %hm1
  %hm23 = and i1 %hm2, %hm3
  %hm = and i1 %hm01, %hm23
  br i1 %hm, label %ch_got_hdr, label %ch_fh_next
ch_fh_next:
  %hi1 = add i64 %hi, 1
  br label %ch_find_hdr
ch_got_hdr:
  %hdr_n = add i64 %hi, 4
  %target = add i64 %hdr_n, 4194304
  br label %ch_drain
ch_drain:
  %tot = phi i64 [ %nr0, %ch_got_hdr ], [ %tot1, %ch_adv ]
  %done_d = icmp sge i64 %tot, %target
  br i1 %done_d, label %ch_reply, label %ch_read
ch_read:
  call void @mock_poll(i32 %cfd, i16 1)
  %nr = call i64 @recv(i32 %cfd, ptr %drain, i64 8192, i32 64)
  %nr_pos = icmp sgt i64 %nr, 0
  br i1 %nr_pos, label %ch_adv, label %ch_bad
ch_adv:
  %tot1 = add i64 %tot, %nr
  br label %ch_drain
ch_reply:
  call void @mock_send_all(i32 %cfd, ptr @r_send_ok, i64 40)
  %cl_c = call i32 @close(i32 %cfd)
  %cl_s = call i32 @close(i32 %srv)
  call void @_exit(i32 0)
  unreachable
ch_bad:
  call void @_exit(i32 6)
  unreachable
parent:
  %cl_p = call i32 @close(i32 %srv)
  %fok = icmp sgt i32 %pid, 0
  br i1 %fok, label %run_post, label %fail_early
run_post:
  %payload = call ptr @lml_alloc_zero(i64 4194304)
  %p_nn = icmp ne ptr %payload, null
  br i1 %p_nn, label %do_post, label %fail_wait
do_post:
  call void @lml_buf_init(ptr %buf)
  %rc = call i32 @lml_http_request_u8(ptr null, ptr @s_ua_ok, ptr @s_post, ptr @s_127, i16 %port, i32 0, ptr @s_p_ok, ptr null, ptr %payload, i32 4194304, i32 120, ptr %buf, ptr %st, ptr %err)
  call void @lml_free(ptr %payload)
  %stv = load i32, ptr %st, align 4
  %dp = load ptr, ptr %buf, align 8
  %eq = call i32 @lml_str_eq(ptr %dp, ptr @s_exp_ok)
  call void @lml_buf_free(ptr %buf)
  %ch_ok = call i1 @child_ok(i32 %pid)
  %p0 = icmp eq i32 %rc, 1
  %p1 = icmp eq i32 %stv, 200
  %p2 = icmp ne i32 %eq, 0
  %pa = and i1 %p0, %p1
  %pb = and i1 %p2, %ch_ok
  %post_ok = and i1 %pa, %pb
  %all = and i1 %ae_ok, %post_ok
  %res = zext i1 %all to i32
  call void @lml_test_record(ptr @t_http_send_ae, i32 %res)
  ret void
fail_wait:
  %ig_ch = call i1 @child_ok(i32 %pid)
  br label %fail_early
fail_srv:
  %cl_f = call i32 @close(i32 %srv)
  br label %fail_early
fail_early:
  call void @lml_test_record(ptr @t_http_send_ae, i32 0)
  ret void
}

@t_raw_tcp = private unnamed_addr constant [17 x i8] c"net/tcp_loopback\00", align 1
declare i64 @lml_tcp_connect_ipv4(i32, i32, i32)
declare i32 @lml_tcp_send_all(i64, ptr, i64)
declare i64 @lml_tcp_close(i64)

define internal void @test_tcp_loopback() nounwind {
entry:
  %addr = alloca [16 x i8], align 8
  %alen = alloca i32, align 4
  %byte = alloca i8, align 1
  %srv = call i32 @socket(i32 2, i32 2049, i32 0)
  store [16 x i8] zeroinitializer, ptr %addr, align 8
  store i16 2, ptr %addr, align 2
  %ip = getelementptr i8, ptr %addr, i64 4
  store i32 16777343, ptr %ip, align 4
  store i32 16, ptr %alen, align 4
  %b = call i32 @bind(i32 %srv, ptr %addr, i32 16)
  %l = call i32 @listen(i32 %srv, i32 1)
  %n = call i32 @getsockname(i32 %srv, ptr %addr, ptr %alen)
  %bl = or i32 %b, %l
  %all = or i32 %bl, %n
  %ready = icmp eq i32 %all, 0
  br i1 %ready, label %connect, label %done
connect:
  %p = getelementptr i8, ptr %addr, i64 2
  %be = load i16, ptr %p, align 2
  %port = call i16 @llvm.bswap.i16(i16 %be)
  %num = zext i16 %port to i32
  %fd = call i64 @lml_tcp_connect_ipv4(i32 16777343, i32 %num, i32 2)
  %connected = icmp sge i64 %fd, 0
  br i1 %connected, label %send, label %done
send:
  %sent = call i32 @lml_tcp_send_all(i64 %fd, ptr @t_raw_tcp, i64 1)
  %cl = call i64 @lml_tcp_close(i64 %fd)
  %closed = icmp eq i64 %cl, 0
  %wrote = icmp eq i32 %sent, 1
  %sent_ok = and i1 %wrote, %closed
  br i1 %sent_ok, label %wait_accept, label %done
wait_accept:
  %pending = call i1 @poll_ready(i32 %srv, i16 1)
  br i1 %pending, label %accept, label %done
accept:
  %client = call i32 @accept(i32 %srv, ptr null, ptr null)
  %accepted = icmp sge i32 %client, 0
  br i1 %accepted, label %wait_read, label %done
wait_read:
  %readable = call i1 @poll_ready(i32 %client, i16 1)
  br i1 %readable, label %receive, label %close
receive:
  store i8 0, ptr %byte, align 1
  %count = call i64 @recv(i32 %client, ptr %byte, i64 1, i32 64)
  %one = icmp eq i64 %count, 1
  %v = load i8, ptr %byte, align 1
  %byteok = icmp eq i8 %v, 110
  %pass = and i1 %one, %byteok
  %ok = zext i1 %pass to i32
  br label %close
close:
  %outcome = phi i32 [ 0, %wait_read ], [ %ok, %receive ]
  %rc = call i32 @close(i32 %client)
  br label %done
done:
  %result = phi i32 [ 0, %entry ], [ 0, %connect ], [ 0, %send ], [ 0, %wait_accept ], [ 0, %accept ], [ %outcome, %close ]
  %release = call i32 @close(i32 %srv)
  call void @lml_test_record(ptr @t_raw_tcp, i32 %result)
  ret void
}
