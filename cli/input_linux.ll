; lml/cli -- raw stdin and environment lookup (linux).

declare ptr @lml_os_envp()
declare i32 @lml_str_len(ptr captures(address_is_null))
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare i64 @lml_linux_syscall3_by_id(i32, i64, i64, i64)

; API: Read up to cap bytes of standard input. Return byte count, 0 at EOF or -1 on failure.
define dso_local i32 @lml_cli_stdin_read(ptr %buf, i32 %cap) nounwind {
entry:
  %bad = icmp sle i32 %cap, 0
  br i1 %bad, label %err, label %prep
prep:
  %buf_i = ptrtoint ptr %buf to i64
  %cap64 = zext i32 %cap to i64
  br label %loop
loop:
  ; sys id 0 = read(0, buf, cap)
  %n = call i64 @lml_linux_syscall3_by_id(i32 0, i64 0, i64 %buf_i, i64 %cap64)
  %is_eintr = icmp eq i64 %n, -4
  br i1 %is_eintr, label %loop, label %chk
chk:
  %neg = icmp slt i64 %n, 0
  br i1 %neg, label %err, label %ok
ok:
  %n32 = trunc i64 %n to i32
  ret i32 %n32
err:
  ret i32 -1
}

; API: Read an environment variable into a bounded NUL-terminated buffer. Return length or -1 for unavailable input.
define dso_local i32 @lml_cli_env_read(ptr captures(address_is_null) %key, ptr captures(address_is_null) %out_buf, i32 %cap) nounwind {
entry:
  %null_k = icmp eq ptr %key, null
  br i1 %null_k, label %not_found, label %chk_klen

chk_klen:
  %klen = call i32 @lml_str_len(ptr %key)
  %kpos = icmp sgt i32 %klen, 0
  br i1 %kpos, label %get_envp, label %not_found

get_envp:
  %envp = call ptr @lml_os_envp()
  %has_ep = icmp ne ptr %envp, null
  br i1 %has_ep, label %ep_loop, label %not_found

ep_loop:
  %idx = phi i64 [ 0, %get_envp ], [ %idx1, %ep_next ]
  %slot = getelementptr ptr, ptr %envp, i64 %idx
  %ent = load ptr, ptr %slot, align 8
  %end = icmp eq ptr %ent, null
  br i1 %end, label %not_found, label %cmp_key

cmp_key:
  %ci = phi i32 [ 0, %ep_loop ], [ %ci1, %cmp_next ]
  %cdone = icmp sge i32 %ci, %klen
  br i1 %cdone, label %chk_eq, label %cmp_byte
cmp_byte:
  %ci64 = zext i32 %ci to i64
  %ep_c = getelementptr i8, ptr %ent, i64 %ci64
  %kp_c = getelementptr i8, ptr %key, i64 %ci64
  %ec = load i8, ptr %ep_c, align 1
  %kc = load i8, ptr %kp_c, align 1
  %eq = icmp eq i8 %ec, %kc
  br i1 %eq, label %cmp_next, label %ep_next
cmp_next:
  %ci1 = add i32 %ci, 1
  br label %cmp_key

chk_eq:
  %klen64 = zext i32 %klen to i64
  %eqp = getelementptr i8, ptr %ent, i64 %klen64
  %eqc = load i8, ptr %eqp, align 1
  %is_eq = icmp eq i8 %eqc, 61 ; '='
  br i1 %is_eq, label %found, label %ep_next

ep_next:
  %idx1 = add i64 %idx, 1
  br label %ep_loop

found:
  %val = getelementptr i8, ptr %eqp, i64 1
  %vlen = call i32 @lml_str_len(ptr %val)
  %has_out = icmp ne ptr %out_buf, null
  %cap_pos = icmp sgt i32 %cap, 0
  %do_copy = and i1 %has_out, %cap_pos
  br i1 %do_copy, label %copy_val, label %ret_vlen

copy_val:
  %max_cp = sub i32 %cap, 1
  %trunc = icmp sgt i32 %vlen, %max_cp
  %cp = select i1 %trunc, i32 %max_cp, i32 %vlen
  %cp_pos = icmp sgt i32 %cp, 0
  br i1 %cp_pos, label %do_memcpy, label %write_nul
do_memcpy:
  %cp64 = zext i32 %cp to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %out_buf, ptr align 1 %val, i64 %cp64, i1 false)
  br label %write_nul
write_nul:
  %cp64_n = zext i32 %cp to i64
  %np = getelementptr i8, ptr %out_buf, i64 %cp64_n
  store i8 0, ptr %np, align 1
  br label %ret_vlen

ret_vlen:
  ret i32 %vlen

not_found:
  ret i32 -1
}
