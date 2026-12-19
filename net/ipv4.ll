; SPDX-License-Identifier: Apache-2.0 (see LICENSES/Apache-2.0.txt)
; Adapted and modified from pbrt-ports/ll/lib/io/display.ll.
; pbrt is Copyright(c) 1998-2020 Matt Pharr, Wenzel Jakob, and Greg Humphreys.

@s_localhost = private unnamed_addr constant [10 x i8] c"localhost\00", align 1

; Parse "host:port" (supports "localhost:port" and dotted IPv4 "a.b.c.d:port")
; Outputs network-order IPv4 (u32) and host-order port (i32) ONLY on success; returns 1 on success.
; API: Parse dotted decimal or localhost plus port. On 1 write network-order address and host-order port; on 0 leave both untouched.
define dso_local i32 @lml_ipv4_parse_endpoint(ptr captures(address_is_null) %hp, ptr captures(address_is_null) %out_ip_be, ptr captures(address_is_null) %out_port) nounwind memory(argmem: readwrite) {
entry:
  %octs = alloca [4 x i32], align 4
  %null_h = icmp eq ptr %hp, null
  %null_i = icmp eq ptr %out_ip_be, null
  %null_p = icmp eq ptr %out_port, null
  %n01 = or i1 %null_h, %null_i
  %any_null = or i1 %n01, %null_p
  br i1 %any_null, label %fail, label %find_colon

find_colon:
  %p = phi ptr [ %hp, %entry ], [ %p1, %fc_next ]
  %ch = load i8, ptr %p, align 1
  %is_z = icmp eq i8 %ch, 0
  br i1 %is_z, label %fail, label %fc_chk
fc_chk:
  %is_col = icmp eq i8 %ch, 58 ; ':'
  br i1 %is_col, label %parse_port, label %fc_next
fc_next:
  %p1 = getelementptr i8, ptr %p, i64 1
  br label %find_colon

parse_port:
  %port_s = getelementptr i8, ptr %p, i64 1
  br label %pp_loop
pp_loop:
  %pp = phi ptr [ %port_s, %parse_port ], [ %pp1, %pp_step ]
  %pv = phi i32 [ 0, %parse_port ], [ %pv1, %pp_step ]
  %pd_cnt = phi i32 [ 0, %parse_port ], [ %pd_cnt1, %pp_step ]
  %pc = load i8, ptr %pp, align 1
  %is_d0 = icmp uge i8 %pc, 48
  %is_d1 = icmp ule i8 %pc, 57
  %is_d = and i1 %is_d0, %is_d1
  br i1 %is_d, label %pp_step, label %pp_done
pp_step:
  %d = sub i8 %pc, 48
  %d32 = zext i8 %d to i32
  %pv10 = mul i32 %pv, 10
  %pv1 = add i32 %pv10, %d32
  %pd_cnt1 = add i32 %pd_cnt, 1
  %too_big = icmp sgt i32 %pv1, 65535
  %pp1 = getelementptr i8, ptr %pp, i64 1
  br i1 %too_big, label %fail, label %pp_loop

pp_done:
  %end_nul = icmp eq i8 %pc, 0
  %has_pd = icmp sgt i32 %pd_cnt, 0
  %p_pos = icmp sgt i32 %pv, 0
  %p_le = icmp sle i32 %pv, 65535
  %p_ok0 = and i1 %end_nul, %has_pd
  %p_ok1 = and i1 %p_pos, %p_le
  %p_ok = and i1 %p_ok0, %p_ok1
  br i1 %p_ok, label %parse_ip, label %fail

parse_ip:
  ; Check exact "localhost" prefix (9 bytes before ':'); defer storing *out_port until IP succeeds
  %hlen = ptrtoaddr ptr %p to i64
  %h0 = ptrtoaddr ptr %hp to i64
  %diff = sub i64 %hlen, %h0
  %is_lh_len = icmp eq i64 %diff, 9
  br i1 %is_lh_len, label %chk_lh_loop, label %parse_dots

chk_lh_loop:
  %lhi = phi i64 [ 0, %parse_ip ], [ %lhi1, %chk_lh_next ]
  %lh_done = icmp sge i64 %lhi, 9
  br i1 %lh_done, label %set_loopback, label %chk_lh_step
chk_lh_step:
  %lhp = getelementptr i8, ptr %hp, i64 %lhi
  %lhc = load i8, ptr %lhp, align 1
  %lhr = getelementptr [10 x i8], ptr @s_localhost, i64 0, i64 %lhi
  %lhexp = load i8, ptr %lhr, align 1
  %lh_eq = icmp eq i8 %lhc, %lhexp
  br i1 %lh_eq, label %chk_lh_next, label %parse_dots
chk_lh_next:
  %lhi1 = add i64 %lhi, 1
  br label %chk_lh_loop

set_loopback:
  ; 127.0.0.1 in network byte order (big-endian bytes: 127, 0, 0, 1 -> little-endian u32 = 0x0100007F)
  store i32 16777343, ptr %out_ip_be, align 4
  store i32 %pv, ptr %out_port, align 4
  ret i32 1

parse_dots:
  br label %oct_loop
oct_loop:
  %oi = phi i32 [ 0, %parse_dots ], [ %oi1, %oct_next ]
  %op = phi ptr [ %hp, %parse_dots ], [ %op_n, %oct_next ]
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
  %is_dot = icmp eq i8 %nc, 46 ; '.'
  %is_col_e = icmp eq i8 %nc, 58 ; ':'
  %sep_ok = select i1 %is_last, i1 %is_col_e, i1 %is_dot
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
  store i32 %pv, ptr %out_port, align 4
  ret i32 1

fail:
  ret i32 0
}
