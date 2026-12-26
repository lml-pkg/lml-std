; lml/net -- parse localhost or dotted IPv4 without an endpoint port.

declare i32 @lml_str_eq_ascii_icase(ptr captures(address_is_null), ptr captures(address_is_null))

@s_localhost  = private unnamed_addr constant [10 x i8] c"localhost\00", align 1

; API: Parse localhost or dotted IPv4 without a port. On success write the network-order address and return 1.
define dso_local i32 @lml_ipv4_parse_host(ptr captures(address_is_null) %host, ptr captures(none) %out_ip_be) nounwind {
entry:
  %octs = alloca [4 x i32], align 4
  %is_null = icmp eq ptr %host, null
  br i1 %is_null, label %fail, label %chk_lh

chk_lh:
  %is_lh = call i32 @lml_str_eq_ascii_icase(ptr %host, ptr @s_localhost)
  %lh_ok = icmp ne i32 %is_lh, 0
  br i1 %lh_ok, label %set_lh, label %parse_dots

set_lh:
  ; 127.0.0.1 in network byte order (LE u32 = 0x0100007F = 16777343)
  store i32 16777343, ptr %out_ip_be, align 4
  ret i32 1

parse_dots:
  br label %oct_loop

oct_loop:
  %oi = phi i32 [ 0, %parse_dots ], [ %oi1, %oct_next ]
  %op = phi ptr [ %host, %parse_dots ], [ %op_n, %oct_next ]
  %odone = icmp sge i32 %oi, 4
  br i1 %odone, label %pack_ip, label %oct_num

oct_num:
  %np = phi ptr [ %op, %oct_loop ], [ %np1, %oct_d ]
  %nv = phi i32 [ 0, %oct_loop ], [ %nv1, %oct_d ]
  %nd_cnt = phi i32 [ 0, %oct_loop ], [ %nd_cnt1, %oct_d ]
  %nc = load i8, ptr %np, align 1
  %nd0 = icmp uge i8 %nc, 48
  %nd1 = icmp ule i8 %nc, 57
  %nd = and i1 %nd0, %nd1
  br i1 %nd, label %oct_d, label %oct_end

oct_d:
  %ndv = sub i8 %nc, 48
  %nd32 = zext i8 %ndv to i32
  %nv10 = mul i32 %nv, 10
  %nv1 = add i32 %nv10, %nd32
  %nd_cnt1 = add i32 %nd_cnt, 1
  %oct_ovf = icmp sgt i32 %nv1, 255
  %np1 = getelementptr i8, ptr %np, i64 1
  br i1 %oct_ovf, label %fail, label %oct_num

oct_end:
  %has_od = icmp sgt i32 %nd_cnt, 0
  %is_last = icmp eq i32 %oi, 3
  %is_dot = icmp eq i8 %nc, 46
  %is_nul = icmp eq i8 %nc, 0
  %sep_ok = select i1 %is_last, i1 %is_nul, i1 %is_dot
  %oct_ok = and i1 %has_od, %sep_ok
  br i1 %oct_ok, label %oct_store, label %fail

oct_store:
  %oi64 = sext i32 %oi to i64
  %dest = getelementptr [4 x i32], ptr %octs, i64 0, i64 %oi64
  store i32 %nv, ptr %dest, align 4
  %np_dot = getelementptr i8, ptr %np, i64 1
  %op_n = select i1 %is_dot, ptr %np_dot, ptr %np
  br label %oct_next

oct_next:
  %oi1 = add i32 %oi, 1
  br label %oct_loop

pack_ip:
  %q0p = getelementptr [4 x i32], ptr %octs, i64 0, i64 0
  %q1p = getelementptr [4 x i32], ptr %octs, i64 0, i64 1
  %q2p = getelementptr [4 x i32], ptr %octs, i64 0, i64 2
  %q3p = getelementptr [4 x i32], ptr %octs, i64 0, i64 3
  %b0 = load i32, ptr %q0p, align 4
  %b1 = load i32, ptr %q1p, align 4
  %b2 = load i32, ptr %q2p, align 4
  %b3 = load i32, ptr %q3p, align 4
  %s1 = shl i32 %b1, 8
  %s2 = shl i32 %b2, 16
  %s3 = shl i32 %b3, 24
  %ip0 = or i32 %b0, %s1
  %ip1 = or i32 %s2, %s3
  %ip = or i32 %ip0, %ip1
  store i32 %ip, ptr %out_ip_be, align 4
  ret i32 1

fail:
  ret i32 0
}
