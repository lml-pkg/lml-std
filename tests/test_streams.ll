%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlUtf8Step = type { i32, i32 }
%struct.LmlStdinReader = type { [1024 x i8], i32, i32, i32 }
declare i32 @lml_buf_push_cstr(ptr captures(none) %buf, ptr captures(address) %s) nounwind
declare void @lml_buf_clear(ptr captures(none) %buf) nounwind
declare i32 @lml_json_append_escaped_string(ptr captures(none) %buf, ptr %utf8, i32 %len) nounwind
declare void @lml_buf_drain_prefix(ptr captures(none) %buf, i32 %drop_n) nounwind
declare i1 @lml_buf_eq_cstr(ptr captures(none) %buf, ptr captures(address_is_null) %lit) nounwind memory(read)
declare i32 @lml_buf_find_nl(ptr captures(none) %buf) nounwind memory(read)
declare void @lml_buf_free(ptr captures(none) %buf) nounwind
declare void @lml_buf_init(ptr captures(none) %buf) nounwind memory(argmem: write)
declare i32 @lml_cli_env_read(ptr captures(address_is_null) %key, ptr captures(address_is_null) %out_buf, i32 %cap) nounwind
declare i32 @lml_cli_stdin_read(ptr %buf, i32 %cap) nounwind
declare hidden i32 @lml_cli_read_line_with(ptr, ptr captures(none), ptr captures(none)) nounwind
declare i32 @lml_cli_stdin_read_line(ptr %ctx, ptr captures(none) %line_buf) nounwind
declare i32 @lml_http1_decode_chunked(ptr captures(address) %data, i32 %len, ptr captures(none) %out_buf, i1 %do_write) nounwind
declare i32 @lml_http1_header_end(ptr captures(none) %data, i32 %len) nounwind memory(argmem: read)
declare i32 @lml_http1_parse_headers(ptr captures(none) %data, i32 %hdr_end, ptr captures(none) %out_status, ptr captures(none) %out_cl, ptr captures(none) %out_chunked) nounwind
declare i32 @lml_http1_post_json(ptr captures(address) %url, ptr captures(address) %body, i32 %body_len, ptr captures(address) %hdr1, ptr captures(address) %hdr2, ptr captures(address_is_null) %out_body_buf) nounwind
declare i32 @lml_ipv4_parse_host(ptr captures(address_is_null) %host, ptr captures(address_is_null) %out_ip_be) nounwind memory(argmem: readwrite)
declare i32 @lml_ipv4_parse_endpoint(ptr, ptr, ptr) nounwind
declare i32 @lml_json_arr_get_raw(ptr %arr, i32 %arr_len, i32 %target_idx, ptr captures(none) %out_ptr, ptr captures(none) %out_len) nounwind
declare i32 @lml_json_array_len(ptr %s, i32 %len) nounwind
declare i32 @lml_json_obj_get_raw(ptr %obj, i32 %obj_len, ptr captures(address_is_null) %key, ptr captures(none) %out_ptr, ptr captures(none) %out_len) nounwind
declare i32 @lml_json_slice_is_object(ptr %s, i32 %len) nounwind
declare i32 @lml_json_slice_parse_bool(ptr %s, i32 %len, ptr captures(address_is_null) %out_b) nounwind
declare i32 @lml_json_slice_parse_f64(ptr %s, i32 %len, ptr captures(none) %out_v) nounwind
declare i32 @lml_json_slice_parse_i64(ptr %s, i32 %len, ptr captures(address_is_null) %out_v) nounwind
declare i32 @lml_json_slice_parse_u64(ptr %s, i32 %len, ptr captures(none) %out) nounwind
declare i32 @lml_json_slice_unquote(ptr %s, i32 %len, ptr captures(address_is_null) %out_buf) nounwind
declare i32 @lml_json_validate(ptr %s, i32 %len) nounwind
declare i1 @lml_json_validate_object(ptr %s, i32 %len) nounwind
declare i32 @lml_parse_u64_digits(ptr captures(address_is_null) %s, i32 %len, i32 %allow_plus, ptr captures(none) %out_val) nounwind memory(argmem: readwrite)
declare i32 @lml_process_fd_read_all(i32 %fd, ptr %out_buf) nounwind
declare i32 @lml_process_fd_write_all(i32 %fd, ptr %buf, i32 %len) nounwind
declare i32 @lml_process_fork_workers(i32 %workers, ptr %child_fn, ptr %parent_fn, ptr %ctx) nounwind
declare i32 @lml_process_run_filter(ptr %argv, ptr %body, i32 %body_len, ptr %out_body_buf) nounwind
declare i64 @lml_time_monotonic_ns() nounwind
declare void @lml_time_sleep_ns(i64) nounwind
declare i64 @lml_tcp_accept_nonblock(i64 %lfd) nounwind
declare i64 @lml_tcp_close(i64 %fd) nounwind
declare i64 @lml_tcp_connect_host(ptr captures(address_is_null) %host, i32 %port, i32 %timeout_ms) nounwind
declare i64 @lml_tcp_listen_loopback(i32 %port, ptr captures(address_is_null) %out_bound_port) nounwind
declare i32 @lml_tcp_recv(i64 %fd, ptr %buf, i32 %cap, i32 %timeout_ms) nounwind
declare i32 @lml_tcp_send_timeout(i64 %fd, ptr %buf, i32 %len, i32 %timeout_ms) nounwind
declare void @lml_test_record(ptr %name, i32 %ok) nounwind
declare %struct.LmlUtf8Step @lml_utf8_next(ptr captures(none) %s, i32 %len, i32 %pos) nounwind memory(argmem: read)
declare i32 @lml_utf8_prefix_bytes(ptr captures(address_is_null) %s, i32 %len, i32 %max_chars) nounwind memory(read)
declare void @lml_utf8_trim_slice(ptr %s, i32 %len, ptr captures(none) %out_ptr, ptr captures(none) %out_len) nounwind memory(argmem: readwrite)

@doc = private unnamed_addr constant [36 x i8] c"{\22x\22:0,\22x\22:[true,\22ok\22],\22x\5Cu0000\22:9}\00"
@bad = private unnamed_addr constant [9 x i8] c"{\22x\22:0}?\00"
@key = private unnamed_addr constant [2 x i8] c"x\00"
@num = private unnamed_addr constant [21 x i8] c"18446744073709551615\00"
@big = private unnamed_addr constant [21 x i8] c"18446744073709551616\00"
@ascii = private unnamed_addr constant [3 x i8] c"ok\00"
@line = private unnamed_addr constant [6 x i8] c"ok\0A\C3\A9\00"
@space = private unnamed_addr constant [8 x i8] c"\09 ok\E3\80\80\00"
@float = private unnamed_addr constant [6 x i8] c"-0.75\00"
@hdr = private unnamed_addr constant [39 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length: 2\0D\0A\0D\0A\00"
@chunk = private unnamed_addr constant [13 x i8] c"2\0D\0Aok\0D\0A0\0D\0A\0D\0A\00"
@badurl = private unnamed_addr constant [25 x i8] c"http://127.0.0.1/\0D\0Aextra\00"
@badurl_sp = private unnamed_addr constant [21 x i8] c"http://127.0.0.1/a b\00"
@badurl_del = private unnamed_addr constant [20 x i8] c"http://127.0.0.1/\7Fa\00"
@badhdr_del = private unnamed_addr constant [12 x i8] c"X-Test: a\7Fb\00"
@okurl_ref = private unnamed_addr constant [19 x i8] c"http://127.0.0.1:1\00"
@host = private unnamed_addr constant [10 x i8] c"localhost\00"
@mixed_host = private constant [10 x i8] c"LocalHOST\00"
@mixed_endpoint = private constant [13 x i8] c"LocalHOST:80\00"
@bad_host = private constant [14 x i8] c"localhostx:80\00"
@bad_port = private constant [12 x i8] c"LOCALHOST:0\00"
@ip_zero = private constant [8 x i8] c"0.0.0.0\00"
@ip_norm = private constant [17 x i8] c"10.20.100.205:80\00"
@ip_lz1 = private constant [11 x i8] c"0177.0.0.1\00"
@ip_lz2 = private constant [11 x i8] c"127.00.0.1\00"
@ip_lz3 = private constant [11 x i8] c"127.0.0.01\00"
@ip_lz4 = private constant [12 x i8] c"00.0.0.0:80\00"
@name_ipv4 = private constant [19 x i8] c"net/localhost_case\00"

define internal void @test_localhost() nounwind {
entry:
  %ip = alloca i32, align 4
  %port = alloca i32, align 4
  store i32 0, ptr %ip
  store i32 0, ptr %port
  %a = call i32 @lml_ipv4_parse_host(ptr @mixed_host, ptr %ip)
  %host_ip = load i32, ptr %ip
  store i32 0, ptr %ip
  %b = call i32 @lml_ipv4_parse_endpoint(ptr @mixed_endpoint, ptr %ip, ptr %port)
  %endpoint_ip = load i32, ptr %ip
  %endpoint_port = load i32, ptr %port
  %z0 = call i32 @lml_ipv4_parse_host(ptr @ip_zero, ptr %ip)
  %z0_v = load i32, ptr %ip
  %n0 = call i32 @lml_ipv4_parse_endpoint(ptr @ip_norm, ptr %ip, ptr %port)
  %loopback = icmp eq i32 %host_ip, 16777343
  %equal = icmp eq i32 %host_ip, %endpoint_ip
  %http = icmp eq i32 %endpoint_port, 80
  %z0_ok = icmp eq i32 %z0_v, 0
  %addr = and i1 %loopback, %equal
  %valid0 = and i1 %addr, %http
  %valid = and i1 %valid0, %z0_ok
  store i32 123, ptr %ip
  store i32 456, ptr %port
  %c = call i32 @lml_ipv4_parse_endpoint(ptr @bad_host, ptr %ip, ptr %port)
  %d = call i32 @lml_ipv4_parse_endpoint(ptr @bad_port, ptr %ip, ptr %port)
  %e = call i32 @lml_ipv4_parse_host(ptr @mixed_endpoint, ptr %ip)
  %l1 = call i32 @lml_ipv4_parse_host(ptr @ip_lz1, ptr %ip)
  %l2 = call i32 @lml_ipv4_parse_host(ptr @ip_lz2, ptr %ip)
  %l3 = call i32 @lml_ipv4_parse_host(ptr @ip_lz3, ptr %ip)
  %l4 = call i32 @lml_ipv4_parse_endpoint(ptr @ip_lz4, ptr %ip, ptr %port)
  %left = load i32, ptr %ip
  %right = load i32, ptr %port
  %ip_ok = icmp eq i32 %left, 123
  %port_ok = icmp eq i32 %right, 456
  %same = and i1 %ip_ok, %port_ok
  %cd = or i32 %c, %d
  %l12 = or i32 %l1, %l2
  %l34 = or i32 %l3, %l4
  %lz_all = or i32 %l12, %l34
  %bad0 = or i32 %cd, %e
  %bad = or i32 %bad0, %lz_all
  %rejected = icmp eq i32 %bad, 0
  %safe = and i1 %same, %rejected
  %checks = and i1 %safe, %valid
  %ab0 = and i32 %a, %b
  %ab1 = and i32 %z0, %n0
  %ab = and i32 %ab0, %ab1
  %pass = select i1 %checks, i32 %ab, i32 0
  call void @lml_test_record(ptr @name_ipv4, i32 %pass)
  ret void
}
@name_stream = private unnamed_addr constant [24 x i8] c"streams: slice and JSON\00"
@name_wire = private unnamed_addr constant [25 x i8] c"streams: framing and I/O\00"
@name_socket = private unnamed_addr constant [22 x i8] c"streams: TCP loopback\00"

define dso_local void @test_streams() nounwind {
entry:
  %buf = alloca %struct.LmlByteBuf, align 8
  %p = alloca ptr, align 8
  %n = alloca i32, align 4
  %i = alloca i32, align 4
  %j = alloca i32, align 4
  %v = alloca i64, align 8
  %line_state = alloca %struct.LmlStdinReader, align 8
  %byte = alloca i8, align 1
  call void @test_localhost()
  call void @lml_buf_init(ptr %buf)
  call void @lml_utf8_trim_slice(ptr @space, i32 7, ptr %p, ptr %n)
  %len = load i32, ptr %n, align 4
  %trim = icmp eq i32 %len, 2
  %end = call i32 @lml_utf8_prefix_bytes(ptr @line, i32 5, i32 4)
  %cp = call %struct.LmlUtf8Step @lml_utf8_next(ptr @line, i32 5, i32 3)
  %code = extractvalue %struct.LmlUtf8Step %cp, 0
  %utf = icmp eq i32 %code, 233
  %all = icmp eq i32 %end, 5
  %too_big = call i32 @lml_parse_u64_digits(ptr @big, i32 20, i32 0, ptr %v)
  %overflow = icmp eq i32 %too_big, 0
  %un = call i32 @lml_json_slice_parse_u64(ptr @num, i32 20, ptr %v)
  %u = load i64, ptr %v, align 8
  %max = icmp eq i64 %u, -1
  %signed = call i32 @lml_json_slice_parse_i64(ptr @num, i32 20, ptr %v)
  %range = icmp eq i32 %signed, 0
  %fp = call i32 @lml_json_slice_parse_f64(ptr @float, i32 5, ptr %v)
  %fv = load double, ptr %v, align 8
  %fixed = fcmp oeq double %fv, -0.75
  %obj = call i1 @lml_json_validate_object(ptr @doc, i32 35)
  %kind = call i32 @lml_json_slice_is_object(ptr @doc, i32 35)
  %trailing = call i32 @lml_json_validate(ptr @bad, i32 8)
  %invalid = icmp eq i32 %trailing, 0
  %miss = call i32 @lml_json_obj_get_raw(ptr @bad, i32 8, ptr @key, ptr %p, ptr %n)
  %rejected = icmp eq i32 %miss, 0
  %found = call i32 @lml_json_obj_get_raw(ptr @doc, i32 35, ptr @key, ptr %p, ptr %n)
  %a = load ptr, ptr %p, align 8
  %al = load i32, ptr %n, align 4
  %count = call i32 @lml_json_array_len(ptr %a, i32 %al)
  %two = icmp eq i32 %count, 2
  %get0 = call i32 @lml_json_arr_get_raw(ptr %a, i32 %al, i32 0, ptr %p, ptr %n)
  %b = load ptr, ptr %p, align 8
  %bl = load i32, ptr %n, align 4
  %bool = call i32 @lml_json_slice_parse_bool(ptr %b, i32 %bl, ptr %i)
  %get1 = call i32 @lml_json_arr_get_raw(ptr %a, i32 %al, i32 1, ptr %p, ptr %n)
  %q = load ptr, ptr %p, align 8
  %ql = load i32, ptr %n, align 4
  %text = call i32 @lml_json_slice_unquote(ptr %q, i32 %ql, ptr %buf)
  %eq = call i1 @lml_buf_eq_cstr(ptr %buf, ptr @ascii)
  ; nkeys == 0 with null slices/keys must not pass null to memset.
  %scan0 = call i32 @lml_json_obj_scan_keys(ptr @doc, i32 35, ptr null, ptr null, i32 0)
  %scan0_ok = icmp eq i32 %scan0, 1
  %name_stream0 = and i1 %scan0_ok, %trim
  %name_stream1 = and i1 %name_stream0, %utf
  %name_stream2 = and i1 %name_stream1, %all
  %name_stream3 = and i1 %name_stream2, %overflow
  %name_stream4 = and i1 %name_stream3, %max
  %name_stream5 = and i1 %name_stream4, %range
  %name_stream6 = and i1 %name_stream5, %fixed
  %name_stream7 = and i1 %name_stream6, %obj
  %name_stream8 = and i1 %name_stream7, %invalid
  %name_stream9 = and i1 %name_stream8, %rejected
  %name_stream10 = and i1 %name_stream9, %two
  %name_stream11 = and i1 %name_stream10, %eq
  %name_streamflag = zext i1 %name_stream11 to i32
  %name_streamok0 = and i32 %name_streamflag, %un
  %name_streamok1 = and i32 %name_streamok0, %fp
  %name_streamok2 = and i32 %name_streamok1, %kind
  %name_streamok3 = and i32 %name_streamok2, %found
  %name_streamok4 = and i32 %name_streamok3, %get0
  %name_streamok5 = and i32 %name_streamok4, %bool
  %name_streamok6 = and i32 %name_streamok5, %get1
  %name_streamok7 = and i32 %name_streamok6, %text
  call void @lml_test_record(ptr @name_stream, i32 %name_streamok7)
  call void @test_line_end(ptr %line_state, ptr %buf)
  store %struct.LmlStdinReader zeroinitializer, ptr %line_state, align 8
  store i32 682863, ptr %line_state, align 4
  %state_len = getelementptr %struct.LmlStdinReader, ptr %line_state, i32 0, i32 2
  store i32 3, ptr %state_len, align 4
  %read = call i32 @lml_cli_stdin_read_line(ptr %line_state, ptr %buf)
  %nl = call i32 @lml_buf_find_nl(ptr %buf)
  %lf = icmp eq i32 %nl, 2
  call void @lml_buf_drain_prefix(ptr %buf, i32 2)
  %first = call i32 @lml_buf_find_nl(ptr %buf)
  %drop = icmp eq i32 %first, 0
  %zero = call i32 @lml_cli_stdin_read(ptr %byte, i32 0)
  %badread = icmp slt i32 %zero, 0
  %env = call i32 @lml_cli_env_read(ptr null, ptr %byte, i32 1)
  %missing = icmp slt i32 %env, 0
  %filter = call i32 @lml_process_run_filter(ptr null, ptr null, i32 0, ptr %buf)
  %unsupported = icmp eq i32 %filter, 0
  %pool = call i32 @lml_process_fork_workers(i32 2, ptr null, ptr null, ptr null)
  %reject = icmp eq i32 %pool, 0
  %wr = call i32 @lml_process_fd_write_all(i32 -1, ptr %byte, i32 1)
  %rd = call i32 @lml_process_fd_read_all(i32 -1, ptr %buf)
  %io = icmp eq i32 %wr, %rd
  call void @test_post_headers()
  %post = call i32 @lml_http1_post_json(ptr @badurl, ptr null, i32 0, ptr null, ptr null, ptr %buf)
  %post_sp = call i32 @lml_http1_post_json(ptr @badurl_sp, ptr null, i32 0, ptr null, ptr null, ptr %buf)
  %post_del = call i32 @lml_http1_post_json(ptr @badurl_del, ptr null, i32 0, ptr null, ptr null, ptr %buf)
  %post_hdel = call i32 @lml_http1_post_json(ptr @okurl_ref, ptr null, i32 0, ptr @badhdr_del, ptr null, ptr %buf)
  %post_null = call i32 @lml_http1_post_json(ptr @okurl_ref, ptr null, i32 0, ptr null, ptr null, ptr null)
  %post_bad0 = or i32 %post, %post_sp
  %post_bad1 = or i32 %post_del, %post_hdel
  %post_bad2 = or i32 %post_bad0, %post_bad1
  %post_bad = or i32 %post_bad2, %post_null
  %no_post = icmp eq i32 %post_bad, 0
  %h = call i32 @lml_http1_header_end(ptr @hdr, i32 38)
  %parse = call i32 @lml_http1_parse_headers(ptr @hdr, i32 %h, ptr %i, ptr %j, ptr %n)
  %st = load i32, ptr %i, align 4
  %ok = icmp eq i32 %st, 200
  %partial = call i32 @lml_http1_decode_chunked(ptr @chunk, i32 4, ptr %buf, i1 false)
  %more = icmp eq i32 %partial, 0
  %chunked = call i32 @lml_http1_decode_chunked(ptr @chunk, i32 12, ptr %buf, i1 true)
  %payload = call i1 @lml_buf_eq_cstr(ptr %buf, ptr @ascii)
  %name_wire0 = and i1 true, %lf
  %name_wire1 = and i1 %name_wire0, %drop
  %name_wire2 = and i1 %name_wire1, %badread
  %name_wire3 = and i1 %name_wire2, %missing
  %name_wire4 = and i1 %name_wire3, %unsupported
  %name_wire5 = and i1 %name_wire4, %reject
  %name_wire6 = and i1 %name_wire5, %io
  %name_wire7 = and i1 %name_wire6, %no_post
  %name_wire8 = and i1 %name_wire7, %ok
  %name_wire9 = and i1 %name_wire8, %more
  %name_wire10 = and i1 %name_wire9, %payload
  %name_wireflag = zext i1 %name_wire10 to i32
  %name_wireok0 = and i32 %name_wireflag, %read
  %name_wireok1 = and i32 %name_wireok0, %parse
  %name_wireok2 = and i32 %name_wireok1, %chunked
  call void @lml_test_record(ptr @name_wire, i32 %name_wireok2)
  call void @lml_buf_free(ptr %buf)
  call void @test_tcp_loopback()
  call void @test_json_containers()
  call void @test_json_slice_hardening()
  call void @test_http1_rfc9112()
  ret void
}

@tcp_listen = private constant [27 x i8] c"streams: TCP listen failed\00"
@tcp_connect = private constant [28 x i8] c"streams: TCP connect failed\00"
@tcp_send = private constant [25 x i8] c"streams: TCP send failed\00"
@tcp_timeout = private constant [30 x i8] c"streams: TCP accept timed out\00"
@tcp_accept = private constant [27 x i8] c"streams: TCP accept failed\00"
@tcp_recv = private constant [28 x i8] c"streams: TCP receive failed\00"
@tcp_empty = private constant [51 x i8] c"streams: TCP empty listener and invalid descriptor\00"

; A client can finish connecting before the listener reports a queued peer.
; Retry only would-block (-1), with a clock-independent cap for a failed timer.
define hidden i64 @test_accept_peer(i64 %listener, i64 %budget_ns) nounwind {
entry:
  %start = call i64 @lml_time_monotonic_ns()
  br label %attempt
attempt:
  %tries = phi i32 [ 0, %entry ], [ %next, %pause ]
  %peer = call i64 @lml_tcp_accept_nonblock(i64 %listener)
  %pending = icmp eq i64 %peer, -1
  br i1 %pending, label %check, label %done
check:
  %now = call i64 @lml_time_monotonic_ns()
  %elapsed = sub i64 %now, %start
  %expired = icmp uge i64 %elapsed, %budget_ns
  %limit = icmp uge i32 %tries, 1000
  %stop = or i1 %expired, %limit
  br i1 %stop, label %done, label %pause
pause:
  call void @lml_time_sleep_ns(i64 1000000)
  %next = add nuw nsw i32 %tries, 1
  br label %attempt
done:
  ret i64 %peer
}

; Exercise the retry path deterministically before creating a client.
define internal void @test_empty_listener(i64 %listener) nounwind {
entry:
  %invalid = call i64 @test_accept_peer(i64 -1, i64 0)
  %error = icmp eq i64 %invalid, -2
  %start = call i64 @lml_time_monotonic_ns()
  %fd = call i64 @test_accept_peer(i64 %listener, i64 1000000)
  %end = call i64 @lml_time_monotonic_ns()
  %elapsed = sub i64 %end, %start
  %waited = icmp uge i64 %elapsed, 1000000
  %empty = icmp eq i64 %fd, -1
  %both = and i1 %error, %empty
  %ok = and i1 %both, %waited
  %pass = zext i1 %ok to i32
  call void @lml_test_record(ptr @tcp_empty, i32 %pass)
  %unexpected = icmp sge i64 %fd, 0
  br i1 %unexpected, label %close, label %done
close:
  call i64 @lml_tcp_close(i64 %fd)
  br label %done
done:
  ret void
}

define internal void @test_tcp_loopback() nounwind {
entry:
  %bound = alloca i32, align 4
  %byte = alloca i8, align 1
  store i32 0, ptr %bound, align 4
  %listener = call i64 @lml_tcp_listen_loopback(i32 0, ptr %bound)
  %listening = icmp sge i64 %listener, 0
  br i1 %listening, label %connect, label %done
connect:
  call void @test_empty_listener(i64 %listener)
  %port = load i32, ptr %bound, align 4
  %client = call i64 @lml_tcp_connect_host(ptr @host, i32 %port, i32 1000)
  %connected = icmp sge i64 %client, 0
  br i1 %connected, label %send, label %close_listener
send:
  %sent = call i32 @lml_tcp_send_timeout(i64 %client, ptr @ascii, i32 1, i32 1000)
  %wrote = icmp eq i32 %sent, 1
  br i1 %wrote, label %accept, label %close_client
accept:
  %peer = call i64 @test_accept_peer(i64 %listener, i64 1000000000)
  %timeout = icmp eq i64 %peer, -1
  %why = select i1 %timeout, ptr @tcp_timeout, ptr @tcp_accept
  %accepted = icmp sge i64 %peer, 0
  br i1 %accepted, label %receive, label %close_client
receive:
  store i8 0, ptr %byte, align 1
  %count = call i32 @lml_tcp_recv(i64 %peer, ptr %byte, i32 1, i32 1000)
  %data = load i8, ptr %byte, align 1
  %letter = icmp eq i8 %data, 111
  %one = icmp eq i32 %count, 1
  %match = and i1 %one, %letter
  %result = select i1 %match, ptr null, ptr @tcp_recv
  call i64 @lml_tcp_close(i64 %peer)
  br label %close_client
close_client:
  %client_error = phi ptr [ @tcp_send, %send ], [ %why, %accept ], [ %result, %receive ]
  call i64 @lml_tcp_close(i64 %client)
  br label %close_listener
close_listener:
  %failure = phi ptr [ @tcp_connect, %connect ], [ %client_error, %close_client ]
  call i64 @lml_tcp_close(i64 %listener)
  br label %done
done:
  %reason = phi ptr [ @tcp_listen, %entry ], [ %failure, %close_listener ]
  %ok = icmp eq ptr %reason, null
  %name = select i1 %ok, ptr @name_socket, ptr %reason
  %pass = zext i1 %ok to i32
  call void @lml_test_record(ptr %name, i32 %pass)
  ret void
}

declare i32 @lml_json_obj_scan_keys(ptr, i32, ptr, ptr, i32) nounwind
@containers = private constant [26 x i8] c"json/container_boundaries\00"
@at_depth = private constant [69 x i8] c"{\22x\22:[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[0]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]}"
@past_depth = private constant [71 x i8] c"{\22x\22:[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[0]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]}"
@array_tail = private constant [7 x i8] c"[1,2] x"
@array_comma = private constant [4 x i8] c"[1,]"

define internal void @test_json_containers() nounwind {
entry:
  %keys = alloca ptr, align 8
  %slice = alloca [3 x i32], align 4
  %p = alloca ptr, align 8
  %n = alloca i32, align 4
  store ptr @key, ptr %keys, align 8
  ; The object consumes one level. Its innermost number may be at depth 32.
  %a = call i32 @lml_json_obj_scan_keys(ptr @at_depth, i32 69, ptr %slice, ptr %keys, i32 1)
  %b = call i32 @lml_json_obj_get_raw(ptr @at_depth, i32 69, ptr @key, ptr %p, ptr %n)
  %c = call i32 @lml_json_obj_scan_keys(ptr @past_depth, i32 71, ptr %slice, ptr %keys, i32 1)
  %d = call i32 @lml_json_obj_get_raw(ptr @past_depth, i32 71, ptr @key, ptr %p, ptr %n)
  ; A hit must not be committed before the rest of the array is validated.
  %e = call i32 @lml_json_arr_get_raw(ptr @array_tail, i32 7, i32 0, ptr %p, ptr %n)
  %f = call i32 @lml_json_array_len(ptr @array_tail, i32 7)
  %g = call i32 @lml_json_arr_get_raw(ptr @array_comma, i32 4, i32 0, ptr %p, ptr %n)
  %h = call i32 @lml_json_array_len(ptr @array_comma, i32 4)
  %data = load ptr, ptr %p, align 8
  %len = load i32, ptr %n, align 4
  %none = icmp eq ptr %data, null
  %obj = or i32 %c, %d
  %tail = or i32 %e, %f
  %comma = or i32 %g, %h
  %arr = or i32 %tail, %comma
  %all = or i32 %obj, %arr
  %bad = or i32 %all, %len
  %rejected = icmp eq i32 %bad, 0
  %clear = and i1 %none, %rejected
  %checked = zext i1 %clear to i32
  %valid = and i32 %a, %b
  %result = and i32 %valid, %checked
  call void @lml_test_record(ptr @containers, i32 %result)
  ret void
}

@name_line_end = private unnamed_addr constant [37 x i8] c"cli/unterminated_line_and_read_error\00"

define internal i32 @read_eof(ptr captures(none) %data, i32 %cap) nounwind memory(none) {
entry:
  ret i32 0
}

define internal i32 @read_error(ptr captures(none) %data, i32 %cap) nounwind memory(none) {
entry:
  ret i32 -1
}

define internal void @test_line_end(ptr %state, ptr captures(none) %buf) nounwind {
entry:
  %len = getelementptr %struct.LmlStdinReader, ptr %state, i32 0, i32 2
  %size = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  store %struct.LmlStdinReader zeroinitializer, ptr %state, align 4
  store i8 65, ptr %state
  store i32 1, ptr %len, align 4
  %last = call i32 @lml_cli_read_line_with(ptr %state, ptr %buf, ptr @read_eof)
  %n = load i32, ptr %size, align 4
  %once = call i32 @lml_cli_read_line_with(ptr %state, ptr %buf, ptr @read_eof)
  store %struct.LmlStdinReader zeroinitializer, ptr %state, align 4
  store i8 65, ptr %state
  store i32 1, ptr %len, align 4
  %failed = call i32 @lml_cli_read_line_with(ptr %state, ptr %buf, ptr @read_error)
  %left = load i32, ptr %size, align 4
  %unexpected = or i32 %once, %failed
  %error = or i32 %unexpected, %left
  %clean = icmp eq i32 %error, 0
  %one = icmp eq i32 %n, 1
  %both = and i1 %one, %clean
  %flags = zext i1 %both to i32
  %ok = and i32 %flags, %last
  call void @lml_test_record(ptr @name_line_end, i32 %ok)
  ret void
}

@post_name = private unnamed_addr constant [42 x i8] c"http1/interim and bodyless POST responses\00"
@post_seq = private unnamed_addr constant [112 x i8] c"HTTP/1.1 100 Continue\0D\0A\0D\0AHTTP/1.1 103 Early Hints\0D\0ALink: </a>\0D\0A\0D\0AHTTP/1.1 200 OK\0D\0ATransfer-Encoding: chunked\0D\0A\0D\0A"
@post_empty = private unnamed_addr constant [27 x i8] c"HTTP/1.1 204 No Content\0D\0A\0D\0A"
@post_switch = private unnamed_addr constant [83 x i8] c"HTTP/1.1 101 Switching Protocols\0D\0A\0D\0AHTTP/1.1 200 OK\0D\0ATransfer-Encoding: chunked\0D\0A\0D\0A"
@post_bad = private unnamed_addr constant [49 x i8] c"HTTP/1.1 100 Continue\0D\0A\0D\0AHTTP/1.1 404 Missing\0D\0A\0D\0A"
@one_100 = private unnamed_addr constant [25 x i8] c"HTTP/1.1 100 Continue\0D\0A\0D\0A"
@fin_200 = private unnamed_addr constant [19 x i8] c"HTTP/1.1 200 OK\0D\0A\0D\0A"

declare hidden i32 @http1_decode_from(ptr, i32, ptr, i1, ptr) nounwind
declare hidden i32 @http1_post_headers(ptr, i32, i32, ptr, ptr, ptr, ptr) nounwind

define internal void @test_post_headers() nounwind {
entry:
  %cursor = alloca i32, align 4
  %interim = alloca i32, align 4
  %cl = alloca i32, align 4
  %chunked = alloca i32, align 4
  %many = alloca [512 x i8], align 1
  store i32 0, ptr %cursor, align 4
  store i32 0, ptr %interim, align 4
  br label %byte
byte:
  ; Simulate one byte per read, including all splits of CRLF CRLF.
  %old = phi i32 [ 0, %entry ], [ %n, %partial ]
  %n = add i32 %old, 1
  %end = call i32 @http1_post_headers(ptr @post_seq, i32 %n, i32 %old, ptr %cursor, ptr %interim, ptr %cl, ptr %chunked)
  %last = icmp eq i32 %n, 112
  br i1 %last, label %check, label %partial
partial:
  %pending = icmp eq i32 %end, 0
  br i1 %pending, label %byte, label %fail
check:
  %flag = load i32, ptr %chunked, align 4
  %framed = icmp eq i32 %flag, 1
  %offset = icmp eq i32 %end, 112
  store i32 0, ptr %cursor, align 4
  store i32 0, ptr %interim, align 4
  %all = call i32 @http1_post_headers(ptr @post_seq, i32 112, i32 0, ptr %cursor, ptr %interim, ptr %cl, ptr %chunked)
  %batch = icmp eq i32 %all, 112
  store i32 0, ptr %cursor, align 4
  store i32 0, ptr %interim, align 4
  %no_content = call i32 @http1_post_headers(ptr @post_empty, i32 27, i32 0, ptr %cursor, ptr %interim, ptr %cl, ptr %chunked)
  %size = load i32, ptr %cl, align 4
  %empty = icmp eq i32 %size, 0
  %done = icmp eq i32 %no_content, 27
  store i32 0, ptr %cursor, align 4
  store i32 0, ptr %interim, align 4
  %upgrade = call i32 @http1_post_headers(ptr @post_switch, i32 83, i32 0, ptr %cursor, ptr %interim, ptr %cl, ptr %chunked)
  %reject = icmp eq i32 %upgrade, -1
  store i32 0, ptr %cursor, align 4
  store i32 0, ptr %interim, align 4
  %bad = call i32 @http1_post_headers(ptr @post_bad, i32 49, i32 0, ptr %cursor, ptr %interim, ptr %cl, ptr %chunked)
  %status = icmp eq i32 %bad, -1
  ; Build 16 interim 100 responses + 200 OK (16*25 + 19 = 419 bytes) -> allowed.
  br label %fill16
fill16:
  %fi = phi i32 [ 0, %check ], [ %fi1, %fill16 ]
  %foff = mul i32 %fi, 25
  %fdst = getelementptr [512 x i8], ptr %many, i32 0, i32 %foff
  call void @llvm.memcpy.p0.p0.i64(ptr %fdst, ptr @one_100, i64 25, i1 false)
  %fi1 = add i32 %fi, 1
  %fmore = icmp ult i32 %fi1, 16
  br i1 %fmore, label %fill16, label %chk16
chk16:
  %fin16 = getelementptr [512 x i8], ptr %many, i32 0, i32 400
  call void @llvm.memcpy.p0.p0.i64(ptr %fin16, ptr @fin_200, i64 19, i1 false)
  store i32 0, ptr %cursor, align 4
  store i32 0, ptr %interim, align 4
  %ok16 = call i32 @http1_post_headers(ptr %many, i32 419, i32 0, ptr %cursor, ptr %interim, ptr %cl, ptr %chunked)
  %c16_ok = icmp eq i32 %ok16, 419
  ; Build 17 interim 100 responses + 200 OK (17*25 + 19 = 444 bytes) -> rejected in batch and incremental.
  call void @llvm.memcpy.p0.p0.i64(ptr %fin16, ptr @one_100, i64 25, i1 false)
  %fin17 = getelementptr [512 x i8], ptr %many, i32 0, i32 425
  call void @llvm.memcpy.p0.p0.i64(ptr %fin17, ptr @fin_200, i64 19, i1 false)
  store i32 0, ptr %cursor, align 4
  store i32 0, ptr %interim, align 4
  %bad17 = call i32 @http1_post_headers(ptr %many, i32 444, i32 0, ptr %cursor, ptr %interim, ptr %cl, ptr %chunked)
  %c17_rej = icmp eq i32 %bad17, -1
  ; Also verify 17 interims fed one response at a time across calls still fails at #17.
  store i32 0, ptr %cursor, align 4
  store i32 0, ptr %interim, align 4
  br label %inc17
inc17:
  %ii = phi i32 [ 0, %chk16 ], [ %ii1, %inc17_next ]
  %iold = mul i32 %ii, 25
  %ilen = add i32 %iold, 25
  %ires = call i32 @http1_post_headers(ptr %many, i32 %ilen, i32 %iold, ptr %cursor, ptr %interim, ptr %cl, ptr %chunked)
  %ii1 = add i32 %ii, 1
  %at17 = icmp eq i32 %ii1, 17
  br i1 %at17, label %inc17_done, label %inc17_chk
inc17_chk:
  %istill = icmp eq i32 %ires, 0
  br i1 %istill, label %inc17_next, label %inc17_done
inc17_next:
  br label %inc17
inc17_done:
  %c17_inc_ok = and i1 %at17, %c17_rej
  %c17_inc_r = icmp eq i32 %ires, -1
  %cap1xx_0 = and i1 %c16_ok, %c17_inc_ok
  %cap1xx = and i1 %cap1xx_0, %c17_inc_r
  ; A split final chunk resumes after the validated data chunk.
  store i32 0, ptr %cursor, align 4
  %part = call i32 @http1_decode_from(ptr @chunk, i32 9, ptr null, i1 false, ptr %cursor)
  %pos = load i32, ptr %cursor, align 4
  %rest = call i32 @http1_decode_from(ptr @chunk, i32 12, ptr null, i1 false, ptr %cursor)
  %resume = icmp eq i32 %pos, 7
  %waiting = icmp eq i32 %part, 0
  %complete = icmp eq i32 %rest, 1
  %split = and i1 %resume, %waiting
  %chunks = and i1 %split, %complete
  %a = and i1 %framed, %offset
  %b = and i1 %a, %batch
  %c = and i1 %empty, %done
  %d = and i1 %reject, %status
  %e = and i1 %b, %c
  %headers0 = and i1 %e, %d
  %headers = and i1 %headers0, %cap1xx
  %ok = and i1 %headers, %chunks
  br label %record
fail:
  br label %record
record:
  %passed = phi i1 [ false, %fail ], [ %ok, %inc17_done ]
  %result = zext i1 %passed to i32
  call void @lml_test_record(ptr @post_name, i32 %result)
  ret void
}

@rfc9112_name = private unnamed_addr constant [28 x i8] c"http1/rfc9112_parser_harden\00"
; Valid headers
@h_ok_10 = private unnamed_addr constant [42 x i8] c"HTTP/1.0 200 OK\0D\0AContent-Length:  42 \09\0D\0A\0D\0A"
@h_ok_204 = private unnamed_addr constant [16 x i8] c"HTTP/1.1 204\0D\0A\0D\0A"
@h_ok_599 = private unnamed_addr constant [46 x i8] c"HTTP/1.1 599 Hi\0D\0AContent-Length: 134217728\0D\0A\0D\0A"
@h_ok_te = private unnamed_addr constant [50 x i8] c"HTTP/1.1 200 OK\0D\0ATransfer-Encoding: \09 ChUnKeD \0D\0A\0D\0A"
; Rejected status lines
@h_bad_v2 = private unnamed_addr constant [19 x i8] c"HTTP/2.0 200 OK\0D\0A\0D\0A"
@h_bad_2000 = private unnamed_addr constant [17 x i8] c"HTTP/1.1 2000\0D\0A\0D\0A"
@h_bad_000 = private unnamed_addr constant [19 x i8] c"HTTP/1.1 000 OK\0D\0A\0D\0A"
@h_bad_999 = private unnamed_addr constant [19 x i8] c"HTTP/1.1 999 OK\0D\0A\0D\0A"
@h_bad_sp2 = private unnamed_addr constant [20 x i8] c"HTTP/1.1  200 OK\0D\0A\0D\0A"
; Rejected Content-Length & smuggling
@h_bad_cl_abc = private unnamed_addr constant [41 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length: 5abc\0D\0A\0D\0A"
@h_bad_cl_emp = private unnamed_addr constant [37 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length: \0D\0A\0D\0A"
@h_bad_cl_big = private unnamed_addr constant [46 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length: 134217729\0D\0A\0D\0A"
@h_bad_cl_ovf = private unnamed_addr constant [58 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length: 999999999999999999999\0D\0A\0D\0A"
@h_bad_cl_dup = private unnamed_addr constant [57 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length: 5\0D\0AContent-Length: 5\0D\0A\0D\0A"
@h_bad_te_cl1 = private unnamed_addr constant [66 x i8] c"HTTP/1.1 200 OK\0D\0ATransfer-Encoding: chunked\0D\0AContent-Length: 5\0D\0A\0D\0A"
@h_bad_te_cl2 = private unnamed_addr constant [66 x i8] c"HTTP/1.1 200 OK\0D\0AContent-Length: 5\0D\0ATransfer-Encoding: chunked\0D\0A\0D\0A"
; Rejected Transfer-Encoding
@h_bad_te_un = private unnamed_addr constant [49 x i8] c"HTTP/1.1 200 OK\0D\0ATransfer-Encoding: unchunked\0D\0A\0D\0A"
@h_bad_te_gz = private unnamed_addr constant [53 x i8] c"HTTP/1.1 200 OK\0D\0ATransfer-Encoding: gzip, chunked\0D\0A\0D\0A"
@h_bad_te_dup = private unnamed_addr constant [75 x i8] c"HTTP/1.1 200 OK\0D\0ATransfer-Encoding: chunked\0D\0ATransfer-Encoding: chunked\0D\0A\0D\0A"
; Chunk-ext cases
@ch_ext_ok1 = private unnamed_addr constant [18 x i8] c"2;ext=1\0D\0Aok\0D\0A0\0D\0A\0D\0A"
@ch_ext_ok2 = private unnamed_addr constant [22 x i8] c"2 \09;foo=bar\0D\0Aok\0D\0A0\0D\0A\0D\0A"
@ch_ext_bad1 = private unnamed_addr constant [15 x i8] c"2xyz\0D\0Aok\0D\0A0\0D\0A\0D\0A"
@ch_ext_bad2 = private unnamed_addr constant [13 x i8] c"2 \0D\0Aok\0D\0A0\0D\0A\0D\0A"
@ch_ext_bad3 = private unnamed_addr constant [11 x i8] c"2\0Aok\0D\0A0\0D\0A\0D\0A"
@ch_ext_bad4 = private unnamed_addr constant [16 x i8] c"2;a\0Ab\0D\0Aok\0D\0A0\0D\0A\0D\0A"
@ch_ext_bad5 = private unnamed_addr constant [16 x i8] c"2;a\00b\0D\0Aok\0D\0A0\0D\0A\0D\0A"
; Additional RFC 9112 round-3 hardening fixtures:
; Non-CL/TE header validation, HTTP/1.0 chunked rejection, trailer validation & trailing bytes
@h_bad_nocol = private unnamed_addr constant [30 x i8] c"HTTP/1.1 200 OK\0D\0ABadHeader\0D\0A\0D\0A"
@h_bad_spcol = private unnamed_addr constant [32 x i8] c"HTTP/1.1 200 OK\0D\0AX-Bad : val\0D\0A\0D\0A"
@h_bad_fold  = private unnamed_addr constant [33 x i8] c"HTTP/1.1 200 OK\0D\0A Folded: val\0D\0A\0D\0A"
@h_bad_val0  = private unnamed_addr constant [30 x i8] c"HTTP/1.1 200 OK\0D\0AX-Ok: a\00b\0D\0A\0D\0A"
@h_bad_val7f = private unnamed_addr constant [30 x i8] c"HTTP/1.1 200 OK\0D\0AX-Ok: a\7Fb\0D\0A\0D\0A"
@h_bad_tchar = private unnamed_addr constant [30 x i8] c"HTTP/1.1 200 OK\0D\0AX(Bad): 1\0D\0A\0D\0A"
@h_bad_10_te = private unnamed_addr constant [47 x i8] c"HTTP/1.0 200 OK\0D\0ATransfer-Encoding: chunked\0D\0A\0D\0A"
@ch_tr_ok    = private unnamed_addr constant [22 x i8] c"2\0D\0Aok\0D\0A0\0D\0AX-Tr: ok\0D\0A\0D\0A"
@ch_tr_inc   = private unnamed_addr constant [20 x i8] c"2\0D\0Aok\0D\0A0\0D\0AX-Tr: ok\0D\0A"
@ch_tr_bad1  = private unnamed_addr constant [24 x i8] c"2\0D\0Aok\0D\0A0\0D\0ABadTrailer\0D\0A\0D\0A"
@ch_tr_bad2  = private unnamed_addr constant [22 x i8] c"2\0D\0Aok\0D\0A0\0D\0AX-Tr : 1\0D\0A\0D\0A"
@ch_tr_bad3  = private unnamed_addr constant [23 x i8] c"2\0D\0Aok\0D\0A0\0D\0AX-Tr: a\00b\0D\0A\0D\0A"
@ch_trail1   = private unnamed_addr constant [17 x i8] c"2\0D\0Aok\0D\0A0\0D\0A\0D\0AEXTRA"
@ch_trail2   = private unnamed_addr constant [23 x i8] c"2\0D\0Aok\0D\0A0\0D\0AX-Tr: ok\0D\0A\0D\0AX"

declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)

define internal void @test_http1_rfc9112() nounwind {
entry:
  %st = alloca i32, align 4
  %cl = alloca i32, align 4
  %ch = alloca i32, align 4
  %buf = alloca %struct.LmlByteBuf, align 8
  call void @lml_buf_init(ptr %buf)

  ; Valid status/CL/TE forms
  %v0 = call i32 @lml_http1_parse_headers(ptr @h_ok_10, i32 42, ptr %st, ptr %cl, ptr %ch)
  %s0 = load i32, ptr %st, align 4
  %c0 = load i32, ptr %cl, align 4
  %v1 = call i32 @lml_http1_parse_headers(ptr @h_ok_204, i32 16, ptr %st, ptr %cl, ptr %ch)
  %s1 = load i32, ptr %st, align 4
  %v2 = call i32 @lml_http1_parse_headers(ptr @h_ok_599, i32 46, ptr %st, ptr %cl, ptr %ch)
  %s2 = load i32, ptr %st, align 4
  %c2 = load i32, ptr %cl, align 4
  %v3 = call i32 @lml_http1_parse_headers(ptr @h_ok_te, i32 50, ptr %st, ptr %cl, ptr %ch)
  %k3 = load i32, ptr %ch, align 4

  ; Rejected status lines
  %b0 = call i32 @lml_http1_parse_headers(ptr @h_bad_v2, i32 19, ptr %st, ptr %cl, ptr %ch)
  %b1 = call i32 @lml_http1_parse_headers(ptr @h_bad_2000, i32 17, ptr %st, ptr %cl, ptr %ch)
  %b2 = call i32 @lml_http1_parse_headers(ptr @h_bad_000, i32 19, ptr %st, ptr %cl, ptr %ch)
  %b3 = call i32 @lml_http1_parse_headers(ptr @h_bad_999, i32 19, ptr %st, ptr %cl, ptr %ch)
  %b4 = call i32 @lml_http1_parse_headers(ptr @h_bad_sp2, i32 20, ptr %st, ptr %cl, ptr %ch)

  ; Rejected CL / overflow / duplicate / TE+CL / invalid TE
  %b5 = call i32 @lml_http1_parse_headers(ptr @h_bad_cl_abc, i32 41, ptr %st, ptr %cl, ptr %ch)
  %b6 = call i32 @lml_http1_parse_headers(ptr @h_bad_cl_emp, i32 37, ptr %st, ptr %cl, ptr %ch)
  %b7 = call i32 @lml_http1_parse_headers(ptr @h_bad_cl_big, i32 46, ptr %st, ptr %cl, ptr %ch)
  %b8 = call i32 @lml_http1_parse_headers(ptr @h_bad_cl_ovf, i32 58, ptr %st, ptr %cl, ptr %ch)
  %b9 = call i32 @lml_http1_parse_headers(ptr @h_bad_cl_dup, i32 57, ptr %st, ptr %cl, ptr %ch)
  %b10 = call i32 @lml_http1_parse_headers(ptr @h_bad_te_cl1, i32 66, ptr %st, ptr %cl, ptr %ch)
  %b11 = call i32 @lml_http1_parse_headers(ptr @h_bad_te_cl2, i32 66, ptr %st, ptr %cl, ptr %ch)
  %b12 = call i32 @lml_http1_parse_headers(ptr @h_bad_te_un, i32 49, ptr %st, ptr %cl, ptr %ch)
  %b13 = call i32 @lml_http1_parse_headers(ptr @h_bad_te_gz, i32 53, ptr %st, ptr %cl, ptr %ch)
  %b14 = call i32 @lml_http1_parse_headers(ptr @h_bad_te_dup, i32 75, ptr %st, ptr %cl, ptr %ch)
  ; Rejected generic header syntax & HTTP/1.0 Transfer-Encoding
  %b15 = call i32 @lml_http1_parse_headers(ptr @h_bad_nocol, i32 30, ptr %st, ptr %cl, ptr %ch)
  %b16 = call i32 @lml_http1_parse_headers(ptr @h_bad_spcol, i32 32, ptr %st, ptr %cl, ptr %ch)
  %b17 = call i32 @lml_http1_parse_headers(ptr @h_bad_fold, i32 33, ptr %st, ptr %cl, ptr %ch)
  %b18 = call i32 @lml_http1_parse_headers(ptr @h_bad_val0, i32 30, ptr %st, ptr %cl, ptr %ch)
  %b19 = call i32 @lml_http1_parse_headers(ptr @h_bad_val7f, i32 30, ptr %st, ptr %cl, ptr %ch)
  %b20 = call i32 @lml_http1_parse_headers(ptr @h_bad_tchar, i32 30, ptr %st, ptr %cl, ptr %ch)
  %b21 = call i32 @lml_http1_parse_headers(ptr @h_bad_10_te, i32 47, ptr %st, ptr %cl, ptr %ch)

  ; Valid & invalid chunk-ext, trailer validation, and unexpected trailing bytes
  %e0 = call i32 @lml_http1_decode_chunked(ptr @ch_ext_ok1, i32 18, ptr %buf, i1 true)
  %e0_eq = call i1 @lml_buf_eq_cstr(ptr %buf, ptr @ascii)
  call void @lml_buf_drain_prefix(ptr %buf, i32 2)
  %e1 = call i32 @lml_http1_decode_chunked(ptr @ch_ext_ok2, i32 22, ptr %buf, i1 true)
  %e1_eq = call i1 @lml_buf_eq_cstr(ptr %buf, ptr @ascii)
  call void @lml_buf_drain_prefix(ptr %buf, i32 2)
  %e2 = call i32 @lml_http1_decode_chunked(ptr @ch_tr_ok, i32 22, ptr %buf, i1 true)
  %e2_eq = call i1 @lml_buf_eq_cstr(ptr %buf, ptr @ascii)
  %e3 = call i32 @lml_http1_decode_chunked(ptr @ch_tr_inc, i32 20, ptr %buf, i1 false)
  %eb1 = call i32 @lml_http1_decode_chunked(ptr @ch_ext_bad1, i32 15, ptr %buf, i1 false)
  %eb2 = call i32 @lml_http1_decode_chunked(ptr @ch_ext_bad2, i32 13, ptr %buf, i1 false)
  %eb3 = call i32 @lml_http1_decode_chunked(ptr @ch_ext_bad3, i32 11, ptr %buf, i1 false)
  %eb4 = call i32 @lml_http1_decode_chunked(ptr @ch_ext_bad4, i32 16, ptr %buf, i1 false)
  %eb5 = call i32 @lml_http1_decode_chunked(ptr @ch_ext_bad5, i32 16, ptr %buf, i1 false)
  %eb6 = call i32 @lml_http1_decode_chunked(ptr @ch_tr_bad1, i32 24, ptr %buf, i1 false)
  %eb7 = call i32 @lml_http1_decode_chunked(ptr @ch_tr_bad2, i32 22, ptr %buf, i1 false)
  %eb8 = call i32 @lml_http1_decode_chunked(ptr @ch_tr_bad3, i32 23, ptr %buf, i1 false)
  %eb9 = call i32 @lml_http1_decode_chunked(ptr @ch_trail1, i32 17, ptr %buf, i1 false)
  %eb10 = call i32 @lml_http1_decode_chunked(ptr @ch_trail2, i32 23, ptr %buf, i1 false)
  call void @lml_buf_free(ptr %buf)

  %va0 = and i32 %v0, %v1
  %va1 = and i32 %v2, %v3
  %va = and i32 %va0, %va1
  %val_ok = icmp eq i32 %va, 1
  %sv0 = icmp eq i32 %s0, 200
  %cv0 = icmp eq i32 %c0, 42
  %sv1 = icmp eq i32 %s1, 204
  %sv2 = icmp eq i32 %s2, 599
  %cv2 = icmp eq i32 %c2, 134217728
  %kv3 = icmp eq i32 %k3, 1
  %f01 = and i1 %sv0, %cv0
  %f23 = and i1 %sv1, %sv2
  %f45 = and i1 %cv2, %kv3
  %f03 = and i1 %f01, %f23
  %f05 = and i1 %f03, %f45
  %valid_hdrs = and i1 %val_ok, %f05

  %o0 = or i32 %b0, %b1
  %o1 = or i32 %b2, %b3
  %o2 = or i32 %b4, %b5
  %o3 = or i32 %b6, %b7
  %o4 = or i32 %b8, %b9
  %o5 = or i32 %b10, %b11
  %o6 = or i32 %b12, %b13
  %o14 = or i32 %b14, %b15
  %o15 = or i32 %b16, %b17
  %o16 = or i32 %b18, %b19
  %o17 = or i32 %b20, %b21
  %o7 = or i32 %o0, %o1
  %o8 = or i32 %o2, %o3
  %o9 = or i32 %o4, %o5
  %o10 = or i32 %o6, %o14
  %o18 = or i32 %o15, %o16
  %o19 = or i32 %o17, %o18
  %o11 = or i32 %o7, %o8
  %o12 = or i32 %o9, %o10
  %o13a = or i32 %o11, %o12
  %o13 = or i32 %o13a, %o19
  %rej_hdrs = icmp eq i32 %o13, 0

  %ce0 = icmp eq i32 %e0, 1
  %ce1 = icmp eq i32 %e1, 1
  %ce2 = icmp eq i32 %e2, 1
  %ce3 = icmp eq i32 %e3, 0
  %cb1 = icmp eq i32 %eb1, -1
  %cb2 = icmp eq i32 %eb2, -1
  %cb3 = icmp eq i32 %eb3, -1
  %cb4 = icmp eq i32 %eb4, -1
  %cb5 = icmp eq i32 %eb5, -1
  %cb6 = icmp eq i32 %eb6, -1
  %cb7 = icmp eq i32 %eb7, -1
  %cb8 = icmp eq i32 %eb8, -1
  %cb9 = icmp eq i32 %eb9, -1
  %cb10 = icmp eq i32 %eb10, -1
  %c_ok0 = and i1 %ce0, %e0_eq
  %c_ok1 = and i1 %ce1, %e1_eq
  %c_ok2 = and i1 %ce2, %e2_eq
  %c_ok3 = and i1 %c_ok2, %ce3
  %c_b0 = and i1 %cb1, %cb2
  %c_b1 = and i1 %cb3, %cb4
  %c_b2 = and i1 %c_b0, %c_b1
  %c_b3 = and i1 %c_b2, %cb5
  %c_b4 = and i1 %cb6, %cb7
  %c_b5 = and i1 %cb8, %cb9
  %c_b6 = and i1 %c_b4, %c_b5
  %c_b7 = and i1 %c_b6, %cb10
  %c_ball = and i1 %c_b3, %c_b7
  %c_oka = and i1 %c_ok0, %c_ok1
  %c_ok = and i1 %c_oka, %c_ok3
  %chunks_ok = and i1 %c_ok, %c_ball

  %all0 = and i1 %valid_hdrs, %rej_hdrs
  %all = and i1 %all0, %chunks_ok
  %res = zext i1 %all to i32
  call void @lml_test_record(ptr @rfc9112_name, i32 %res)
  ret void
}

@name_jslice_h = private unnamed_addr constant [32 x i8] c"json/slice_alias_single_escape\00\00", align 1
@js_in_ok = private unnamed_addr constant [19 x i8] c"  \22hello\5Cnworld\22  \00"
@js_exp_ok = private unnamed_addr constant [12 x i8] c"hello\0Aworld\00"
@js_in_trail = private unnamed_addr constant [11 x i8] c"\22ok\22 extra\00"
@js_bool_tr = private unnamed_addr constant [11 x i8] c"true false\00"
@js_i64_tr = private unnamed_addr constant [6 x i8] c"42 99\00"
@js_f64_lz = private unnamed_addr constant [3 x i8] c"01\00"
@js_f64_dot = private unnamed_addr constant [3 x i8] c".5\00"
@js_f64_tdot = private unnamed_addr constant [3 x i8] c"1.\00"
@js_f64_plus = private unnamed_addr constant [5 x i8] c"+1.5\00"
@js_f64_tr = private unnamed_addr constant [6 x i8] c"1.5 2\00"
@js_f64_nan = private unnamed_addr constant [4 x i8] c"NaN\00"
@js_u64_lz = private unnamed_addr constant [3 x i8] c"01\00"
@js_u64_zz = private unnamed_addr constant [3 x i8] c"00\00"
@js_u64_neg0 = private unnamed_addr constant [3 x i8] c"-0\00"
@js_u64_tr = private unnamed_addr constant [4 x i8] c"1 2\00"
@js_u64_zero = private unnamed_addr constant [4 x i8] c" 0 \00"
@js_esc_in = private unnamed_addr constant [19 x i8] c"\22abc\5Cdef\0A\01xyz\C3\A9end\00"
@js_esc_exp = private unnamed_addr constant [29 x i8] c"\22\5C\22abc\5C\5Cdef\5Cn\5Cu0001xyz\C3\A9end\22\00"

define internal void @test_json_slice_hardening() nounwind {
entry:
  %buf = alloca %struct.LmlByteBuf, align 8
  %bv = alloca i32, align 4
  %iv = alloca i64, align 8
  %dv = alloca double, align 8
  %uv = alloca i64, align 8
  call void @lml_buf_init(ptr %buf)
  %dp = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 0
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1

  ; 1. In-place aliased lml_json_slice_unquote (valid string with whitespace & escape)
  %p0 = call i32 @lml_buf_push_cstr(ptr %buf, ptr @js_in_ok)
  %d0 = load ptr, ptr %dp, align 8
  %l0 = load i32, ptr %lp, align 4
  %uq_ok = call i32 @lml_json_slice_unquote(ptr %d0, i32 %l0, ptr %buf)
  %uq_eq = call i1 @lml_buf_eq_cstr(ptr %buf, ptr @js_exp_ok)

  ; 2. In-place aliased lml_json_slice_unquote with trailing garbage -> returns 0 and clears buf
  call void @lml_buf_clear(ptr %buf)
  %p1 = call i32 @lml_buf_push_cstr(ptr %buf, ptr @js_in_trail)
  %d1 = load ptr, ptr %dp, align 8
  %l1 = load i32, ptr %lp, align 4
  %uq_bad = call i32 @lml_json_slice_unquote(ptr %d1, i32 %l1, ptr %buf)
  %l1_after = load i32, ptr %lp, align 4

  ; 3. Null out_buf validation
  %uq_null_ok = call i32 @lml_json_slice_unquote(ptr @js_in_ok, i32 18, ptr null)
  %uq_null_bad = call i32 @lml_json_slice_unquote(ptr @js_in_trail, i32 10, ptr null)

  ; 4. Single-pass bool/i64/f64/u64 trailing & syntax edge rejections
  store i32 99, ptr %bv, align 4
  %b_tr = call i32 @lml_json_slice_parse_bool(ptr @js_bool_tr, i32 10, ptr %bv)
  %bv_a = load i32, ptr %bv, align 4
  store i64 99, ptr %iv, align 8
  %i_tr = call i32 @lml_json_slice_parse_i64(ptr @js_i64_tr, i32 5, ptr %iv)
  %iv_a = load i64, ptr %iv, align 8
  store double 9.0, ptr %dv, align 8
  %f0 = call i32 @lml_json_slice_parse_f64(ptr @js_f64_lz, i32 2, ptr %dv)
  %f1 = call i32 @lml_json_slice_parse_f64(ptr @js_f64_dot, i32 2, ptr %dv)
  %f2 = call i32 @lml_json_slice_parse_f64(ptr @js_f64_tdot, i32 2, ptr %dv)
  %f3 = call i32 @lml_json_slice_parse_f64(ptr @js_f64_plus, i32 4, ptr %dv)
  %f4 = call i32 @lml_json_slice_parse_f64(ptr @js_f64_tr, i32 5, ptr %dv)
  %f5 = call i32 @lml_json_slice_parse_f64(ptr @js_f64_nan, i32 3, ptr %dv)
  %dv_a = load double, ptr %dv, align 8
  store i64 777, ptr %uv, align 8
  %u0 = call i32 @lml_json_slice_parse_u64(ptr @js_u64_lz, i32 2, ptr %uv)
  %u1 = call i32 @lml_json_slice_parse_u64(ptr @js_u64_zz, i32 2, ptr %uv)
  %u2 = call i32 @lml_json_slice_parse_u64(ptr @js_u64_neg0, i32 2, ptr %uv)
  %u3 = call i32 @lml_json_slice_parse_u64(ptr @js_u64_tr, i32 3, ptr %uv)
  %uv_kept = load i64, ptr %uv, align 8
  %u_z = call i32 @lml_json_slice_parse_u64(ptr @js_u64_zero, i32 3, ptr %uv)
  %uv_z = load i64, ptr %uv, align 8

  ; 5. Batched ASCII/UTF-8 run escaping
  call void @lml_buf_clear(ptr %buf)
  %esc_ok = call i32 @lml_json_append_escaped_string(ptr %buf, ptr @js_esc_in, i32 18)
  %esc_eq = call i1 @lml_buf_eq_cstr(ptr %buf, ptr @js_esc_exp)
  call void @lml_buf_free(ptr %buf)

  %pos_ok0 = and i32 %uq_ok, %uq_null_ok
  %pos_ok1 = and i32 %u_z, %esc_ok
  %pos_ok = and i32 %pos_ok0, %pos_ok1
  %c_pos = icmp eq i32 %pos_ok, 1

  %r0 = or i32 %uq_bad, %uq_null_bad
  %r1 = or i32 %b_tr, %i_tr
  %r2 = or i32 %f0, %f1
  %r3 = or i32 %f2, %f3
  %r4 = or i32 %f4, %f5
  %r5 = or i32 %u0, %u1
  %r6 = or i32 %u2, %u3
  %ra = or i32 %r0, %r1
  %rb = or i32 %r2, %r3
  %rc = or i32 %r4, %r5
  %rd = or i32 %ra, %rb
  %re = or i32 %rc, %r6
  %rall = or i32 %rd, %re
  %c_rej = icmp eq i32 %rall, 0

  %c_l1 = icmp eq i32 %l1_after, 0
  %c_bv = icmp eq i32 %bv_a, 0
  %c_iv = icmp eq i64 %iv_a, 0
  %c_dv = fcmp oeq double %dv_a, 0.0
  %c_uk = icmp eq i64 %uv_kept, 777
  %c_uz = icmp eq i64 %uv_z, 0

  %x0 = and i1 %c_pos, %c_rej
  %x1 = and i1 %uq_eq, %esc_eq
  %x2 = and i1 %c_l1, %c_bv
  %x3 = and i1 %c_iv, %c_dv
  %x4 = and i1 %c_uk, %c_uz
  %y0 = and i1 %x0, %x1
  %y1 = and i1 %x2, %x3
  %y2 = and i1 %y0, %y1
  %all = and i1 %y2, %x4
  %res = zext i1 %all to i32
  call void @lml_test_record(ptr @name_jslice_h, i32 %res)
  ret void
}
