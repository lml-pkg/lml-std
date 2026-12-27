; lml/cli -- raw stdin and environment lookup (linux).

declare hidden ptr @lml_linux_environ() nounwind memory(read)
declare i32 @lml_str_len(ptr captures(address_is_null))
declare i32 @lml_str_copy(ptr captures(none), i32, ptr captures(address_is_null)) nounwind memory(argmem: readwrite)
declare hidden i32 @lml_env_key_len(ptr captures(address_is_null)) nounwind memory(argmem: read)
declare hidden ptr @lml_env_find(ptr captures(none), ptr captures(address_is_null), i32) nounwind memory(read)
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

; API: Read a nonempty environment name without "=". Return the full UTF-8 byte length (zero for an empty value), or -1 if unavailable. A short writable buffer receives a terminated prefix.
define dso_local i32 @lml_cli_env_read(ptr captures(address_is_null) %key, ptr captures(address_is_null) %out_buf, i32 %cap) nounwind {
entry:
  %len = call i32 @lml_env_key_len(ptr %key)
  %valid = icmp sgt i32 %len, 0
  br i1 %valid, label %lookup, label %missing
lookup:
  %envp = call ptr @lml_linux_environ()
  %has = icmp ne ptr %envp, null
  br i1 %has, label %vector, label %missing
vector:
  %value = call ptr @lml_env_find(ptr %envp, ptr %key, i32 %len)
  %found = icmp ne ptr %value, null
  br i1 %found, label %measure, label %missing
measure:
  %n = call i32 @lml_str_len(ptr %value)
  %output = icmp ne ptr %out_buf, null
  br i1 %output, label %copy, label %done
copy:
  %written = call i32 @lml_str_copy(ptr %out_buf, i32 %cap, ptr %value)
  br label %done
done:
  ret i32 %n
missing:
  ret i32 -1
}
