; lml/cli -- raw stdin and environment lookup (macos).

declare ptr @lml_os_envp()
declare i32 @lml_str_len(ptr captures(address_is_null))
declare i32 @lml_str_copy(ptr captures(none), i32, ptr captures(address_is_null)) nounwind memory(argmem: readwrite)
declare hidden i32 @lml_env_key_len(ptr captures(address_is_null)) nounwind memory(argmem: read)
declare hidden ptr @lml_env_find(ptr captures(none), ptr captures(address_is_null), i32) nounwind memory(read)
declare i64 @read(i32, ptr, i64)
declare ptr @__error()
declare ptr @getenv(ptr captures(none))

; API: Read up to cap bytes of standard input. Return byte count, 0 at EOF or -1 on failure.
define dso_local i32 @lml_cli_stdin_read(ptr captures(none) %buf, i32 %cap) nounwind {
entry:
  %bad = icmp sle i32 %cap, 0
  br i1 %bad, label %err, label %prep
prep:
  %cap64 = zext i32 %cap to i64
  br label %loop
loop:
  %n = call i64 @read(i32 0, ptr %buf, i64 %cap64)
  %ge0 = icmp sge i64 %n, 0
  br i1 %ge0, label %ok, label %chk_err
chk_err:
  %ep = call ptr @__error()
  %ev = load i32, ptr %ep, align 4
  %is_ei = icmp eq i32 %ev, 4
  br i1 %is_ei, label %loop, label %err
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
  %envp = call ptr @lml_os_envp()
  %has = icmp ne ptr %envp, null
  br i1 %has, label %vector, label %fallback
vector:
  %saved = call ptr @lml_env_find(ptr %envp, ptr %key, i32 %len)
  br label %check
fallback:
  %host = call ptr @getenv(ptr %key)
  br label %check
check:
  %value = phi ptr [ %saved, %vector ], [ %host, %fallback ]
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
