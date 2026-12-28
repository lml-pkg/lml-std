; Windows reports a disconnected pipe through the ordinary write status.
declare i32 @lml_fs_write_all(i64, ptr, i64, ptr captures(address_is_null)) nounwind

; API: Write a pipe completely, returning 1 or negative errno and optional i64 progress. On POSIX suppress the write's SIGPIPE on this thread and restore the caller's mask.
define dso_local i32 @lml_fs_write_pipe_all(i64 %fd, ptr %data, i64 %len, ptr captures(address_is_null) %progress) nounwind {
entry:
  %r = call i32 @lml_fs_write_all(i64 %fd, ptr %data, i64 %len, ptr %progress)
  ret i32 %r
}
