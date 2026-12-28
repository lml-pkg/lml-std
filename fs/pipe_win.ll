; Windows reports a disconnected pipe through the ordinary write status.
declare i32 @lml_fs_write_all(i64, ptr, i64, ptr captures(address_is_null)) nounwind

; API: Write a pipe completely, returning 1 or negative errno and optional i64 progress. On POSIX suppress the write's SIGPIPE on this thread and restore the caller's mask.
define dso_local i32 @lml_fs_write_pipe_all(i64 %fd, ptr %data, i64 %len, ptr captures(address_is_null) %progress) nounwind {
entry:
  %r = call i32 @lml_fs_write_all(i64 %fd, ptr %data, i64 %len, ptr %progress)
  ret i32 %r
}

declare dllimport ptr @GetStdHandle(i32)

; API: Borrow standard input (0), output (1), or error (2) for file I/O. Reject other selectors with -22. Do not close the result. Check for a negative handle and for transfer errors.
define dso_local i64 @lml_fs_std_handle(i32 %stream) nounwind {
entry:
  %valid = icmp ult i32 %stream, 3
  br i1 %valid, label %lookup, label %invalid
invalid:
  ret i64 -22
lookup:
  ; STD_INPUT_HANDLE, STD_OUTPUT_HANDLE, STD_ERROR_HANDLE are -10, -11, -12.
  ; Look up the borrowed handle on every call to follow process redirection.
  %which = sub i32 -10, %stream
  %h = call ptr @GetStdHandle(i32 %which)
  %missing = icmp eq ptr %h, null
  %error = icmp eq ptr %h, inttoptr (i64 -1 to ptr)
  %bad = or i1 %missing, %error
  %fd = ptrtoint ptr %h to i64
  %result = select i1 %bad, i64 -9, i64 %fd
  ret i64 %result
}
