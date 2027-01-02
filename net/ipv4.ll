; SPDX-License-Identifier: Apache-2.0 (see LICENSES/Apache-2.0.txt)
; Adapted and modified from pbrt-ports/ll/lib/io/display.ll.
; pbrt is Copyright(c) 1998-2020 Matt Pharr, Wenzel Jakob, and Greg Humphreys.

@s_localhost = private unnamed_addr constant [10 x i8] c"localhost\00", align 1

; The last host character must be followed by exactly NUL or ':', according
; to the caller. Do not publish either result until the entire input matches.
define internal i32 @parse_ipv4(ptr captures(address_is_null) %text, ptr captures(address_is_null) %out_ip, ptr captures(address_is_null) %out_port) nounwind memory(argmem: readwrite) {
entry:
  %missing = icmp eq ptr %text, null
  %no_ip = icmp eq ptr %out_ip, null
  %bad = or i1 %missing, %no_ip
  br i1 %bad, label %fail, label %dispatch
dispatch:
  %first = load i8, ptr %text
  %lower = or i8 %first, 32
  %local = icmp eq i8 %lower, 108
  br i1 %local, label %localhost, label %octet
localhost:
  ; Only letters occur in "localhost". A short input stops at the first NUL.
  %i = phi i64 [ 1, %dispatch ], [ %next_i, %matched ]
  %at = getelementptr i8, ptr %text, i64 %i
  %c = load i8, ptr %at
  %folded = or i8 %c, 32
  %ref = getelementptr i8, ptr @s_localhost, i64 %i
  %want = load i8, ptr %ref
  %same = icmp eq i8 %folded, %want
  br i1 %same, label %matched, label %fail
matched:
  %next_i = add i64 %i, 1
  %done = icmp eq i64 %next_i, 9
  %after_local = getelementptr i8, ptr %text, i64 9
  br i1 %done, label %host_end, label %localhost

octet:
  %start = phi ptr [ %text, %dispatch ], [ %following, %dot ]
  %ip = phi i32 [ 0, %dispatch ], [ %packed, %dot ]
  %shift = phi i32 [ 0, %dispatch ], [ %next_shift, %dot ]
  br label %digit
digit:
  %p = phi ptr [ %start, %octet ], [ %next, %accumulate ]
  %n = phi i32 [ 0, %octet ], [ %value, %accumulate ]
  %ch = load i8, ptr %p
  %d = sub i8 %ch, 48
  %decimal = icmp ult i8 %d, 10
  br i1 %decimal, label %accumulate, label %pack
accumulate:
  ; Reject leading zeroes in multi-digit octets (e.g. "0177.0.0.1", "127.00.0.1").
  %first_d = icmp eq ptr %p, %start
  %nz = icmp ne i32 %n, 0
  %canonical = or i1 %first_d, %nz
  %base = mul i32 %n, 10
  %v = zext i8 %d to i32
  %value = add i32 %base, %v
  %fits = icmp ule i32 %value, 255
  %ok_d = and i1 %canonical, %fits
  %next = getelementptr i8, ptr %p, i64 1
  br i1 %ok_d, label %digit, label %fail
pack:
  %empty = icmp eq ptr %p, %start
  br i1 %empty, label %fail, label %combine
combine:
  ; Network byte order in memory on the supported little-endian targets.
  %byte = shl i32 %n, %shift
  %packed = or i32 %ip, %byte
  %last = icmp eq i32 %shift, 24
  br i1 %last, label %host_end, label %dot
dot:
  %sep = icmp eq i8 %ch, 46
  %following = getelementptr i8, ptr %p, i64 1
  %next_shift = add i32 %shift, 8
  br i1 %sep, label %octet, label %fail

host_end:
  %end = phi ptr [ %after_local, %matched ], [ %p, %combine ]
  %address = phi i32 [ 16777343, %matched ], [ %packed, %combine ]
  %stop = load i8, ptr %end
  %endpoint = icmp ne ptr %out_port, null
  %delimiter = select i1 %endpoint, i8 58, i8 0
  %valid = icmp eq i8 %stop, %delimiter
  br i1 %valid, label %check_port, label %fail
check_port:
  %port_start = getelementptr i8, ptr %end, i64 1
  br i1 %endpoint, label %port, label %success
port:
  %q = phi ptr [ %port_start, %check_port ], [ %q1, %add_digit ]
  %number = phi i32 [ 0, %check_port ], [ %number1, %add_digit ]
  %pc = load i8, ptr %q
  %pd = sub i8 %pc, 48
  %is_digit = icmp ult i8 %pd, 10
  br i1 %is_digit, label %add_digit, label %port_end
add_digit:
  %pv = zext i8 %pd to i32
  %tens = mul i32 %number, 10
  %number1 = add i32 %tens, %pv
  %in_range = icmp ule i32 %number1, 65535
  %q1 = getelementptr i8, ptr %q, i64 1
  br i1 %in_range, label %port, label %fail
port_end:
  %nul = icmp eq i8 %pc, 0
  %positive = icmp ne i32 %number, 0
  %ok = and i1 %nul, %positive
  br i1 %ok, label %store_port, label %fail
store_port:
  store i32 %number, ptr %out_port, align 4
  br label %success
success:
  store i32 %address, ptr %out_ip, align 4
  ret i32 1
fail:
  ret i32 0
}

; API: Parse dotted decimal or ASCII case-insensitive localhost plus port. On 1 write network-order address and host-order port. On 0 leave both untouched.
define dso_local i32 @lml_ipv4_parse_endpoint(ptr captures(address_is_null) %hp, ptr captures(address_is_null) %out_ip_be, ptr captures(address_is_null) %out_port) nounwind memory(argmem: readwrite) {
entry:
  %missing = icmp eq ptr %out_port, null
  br i1 %missing, label %fail, label %parse
parse:
  %ok = call i32 @parse_ipv4(ptr %hp, ptr %out_ip_be, ptr %out_port)
  ret i32 %ok
fail:
  ret i32 0
}

; API: Parse ASCII case-insensitive localhost or dotted IPv4 without a port. On 1 write the network-order address. On 0 leave the output untouched.
define dso_local i32 @lml_ipv4_parse_host(ptr captures(address_is_null) %host, ptr captures(address_is_null) %out_ip_be) nounwind memory(argmem: readwrite) {
entry:
  %ok = call i32 @parse_ipv4(ptr %host, ptr %out_ip_be, ptr null)
  ret i32 %ok
}
