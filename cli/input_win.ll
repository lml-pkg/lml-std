; lml/cli -- raw stdin and environment lookup (windows).

declare ptr @lml_alloc(i64)
declare void @lml_free(ptr)
declare i32 @lml_str_len(ptr captures(address_is_null))
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare dllimport ptr @GetStdHandle(i32)
declare dllimport i32 @ReadFile(ptr, ptr, i32, ptr, ptr)
declare dllimport i32 @GetEnvironmentVariableA(ptr, ptr, i32)
declare dllimport i32 @GetLastError()
declare dllimport void @SetLastError(i32)

; API: Read up to cap bytes of standard input. Return byte count, 0 at EOF or -1 on failure.
define dso_local i32 @lml_cli_stdin_read(ptr captures(none) %buf, i32 %cap) nounwind {
entry:
  %rd = alloca i32, align 4
  %bad = icmp sle i32 %cap, 0
  br i1 %bad, label %err, label %get_h

get_h:
  %h = call ptr @GetStdHandle(i32 -10) ; STD_INPUT_HANDLE = -10
  %ok1 = icmp ne ptr %h, null
  %ok2 = icmp ne ptr %h, inttoptr (i64 -1 to ptr)
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %do_read, label %err

do_read:
  store i32 0, ptr %rd, align 4
  %r = call i32 @ReadFile(ptr %h, ptr %buf, i32 %cap, ptr %rd, ptr null)
  %r_ok = icmp ne i32 %r, 0
  br i1 %r_ok, label %got_n, label %chk_eof

got_n:
  %n = load i32, ptr %rd, align 4
  ret i32 %n

chk_eof:
  %le = call i32 @GetLastError()
  %is_pipe = icmp eq i32 %le, 109 ; ERROR_BROKEN_PIPE
  %is_eof = icmp eq i32 %le, 38   ; ERROR_HANDLE_EOF
  %clean_eof = or i1 %is_pipe, %is_eof
  br i1 %clean_eof, label %ret0, label %err

ret0:
  ret i32 0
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
  br i1 %kpos, label %prep, label %not_found

prep:
  call void @SetLastError(i32 0)
  %has_out = icmp ne ptr %out_buf, null
  %cap_pos = icmp sgt i32 %cap, 0
  %want_copy = and i1 %has_out, %cap_pos
  br i1 %want_copy, label %query_direct, label %query_len_only

query_len_only:
  %r0 = call i32 @GetEnvironmentVariableA(ptr %key, ptr null, i32 0)
  %r0_z = icmp eq i32 %r0, 0
  br i1 %r0_z, label %chk_empty_len, label %ret_r0_m1
chk_empty_len:
  %le0 = call i32 @GetLastError()
  %nf0 = icmp eq i32 %le0, 203 ; ERROR_ENVVAR_NOT_FOUND
  br i1 %nf0, label %not_found, label %ret_zero
ret_r0_m1:
  %len0 = sub i32 %r0, 1
  ret i32 %len0

query_direct:
  %r1 = call i32 @GetEnvironmentVariableA(ptr %key, ptr %out_buf, i32 %cap)
  %r1_z = icmp eq i32 %r1, 0
  br i1 %r1_z, label %chk_empty_dir, label %chk_fit
chk_empty_dir:
  %le1 = call i32 @GetLastError()
  %nf1 = icmp eq i32 %le1, 203
  br i1 %nf1, label %not_found, label %write_empty
write_empty:
  store i8 0, ptr %out_buf, align 1
  br label %ret_zero

chk_fit:
  %fits = icmp ult i32 %r1, %cap
  br i1 %fits, label %ret_r1, label %trunc_copy
ret_r1:
  ret i32 %r1

trunc_copy:
  ; r1 is required buffer size INCLUDING NUL -> actual_len = r1 - 1
  %actual = sub i32 %r1, 1
  %r1_64 = zext i32 %r1 to i64
  %tmp = call ptr @lml_alloc(i64 %r1_64)
  %tmp_ok = icmp ne ptr %tmp, null
  br i1 %tmp_ok, label %do_trunc_read, label %trunc_oom

trunc_oom:
  store i8 0, ptr %out_buf, align 1
  ret i32 %actual

do_trunc_read:
  %r2 = call i32 @GetEnvironmentVariableA(ptr %key, ptr %tmp, i32 %r1)
  %max_cp = sub i32 %cap, 1
  %r2_valid = icmp ult i32 %r2, %r1
  %eff_len = select i1 %r2_valid, i32 %r2, i32 %actual
  %over = icmp sgt i32 %eff_len, %max_cp
  %cp = select i1 %over, i32 %max_cp, i32 %eff_len
  %cp_pos = icmp sgt i32 %cp, 0
  br i1 %cp_pos, label %do_cp, label %write_tnul
do_cp:
  %cp64 = zext i32 %cp to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %out_buf, ptr align 1 %tmp, i64 %cp64, i1 false)
  br label %write_tnul
write_tnul:
  %cp64_n = zext i32 %cp to i64
  %np = getelementptr i8, ptr %out_buf, i64 %cp64_n
  store i8 0, ptr %np, align 1
  call void @lml_free(ptr %tmp)
  ret i32 %actual

ret_zero:
  ret i32 0
not_found:
  ret i32 -1
}
