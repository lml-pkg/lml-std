; lml/cli -- raw stdin and environment lookup (windows).

declare void @lml_free(ptr)
declare dllimport ptr @GetStdHandle(i32)
declare dllimport i32 @ReadFile(ptr, ptr, i32, ptr, ptr)
declare dllimport i32 @GetLastError()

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

declare ptr @lml_utf8_to_utf16_alloc(ptr, i32)
declare hidden i32 @lml_win_read_value(ptr, ptr, i32)

declare hidden i32 @lml_env_key_len(ptr captures(address_is_null)) nounwind memory(argmem: read)

; API: Read a nonempty environment name without "=". Return the full UTF-8 byte length (zero for an empty value), or -1 if unavailable. A short writable buffer receives a terminated prefix.
define dso_local i32 @lml_cli_env_read(ptr captures(address_is_null) %key, ptr captures(address_is_null) %out_buf, i32 %cap) nounwind {
entry:
  %len_key = call i32 @lml_env_key_len(ptr %key)
  %valid = icmp sgt i32 %len_key, 0
  br i1 %valid, label %convert, label %fail
convert:
  %name = call ptr @lml_utf8_to_utf16_alloc(ptr %key, i32 -1)
  %ok = icmp ne ptr %name, null
  br i1 %ok, label %query, label %fail
query:
  %len = call i32 @lml_win_read_value(ptr %name, ptr %out_buf, i32 %cap)
  call void @lml_free(ptr %name)
  %bad = icmp slt i32 %len, 0
  %ret = select i1 %bad, i32 -1, i32 %len
  ret i32 %ret
fail:
  ret i32 -1
}
