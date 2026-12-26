; lml/process -- fork workers unavailable; caller may fall back to threads.

; API: Write all bytes to a Linux worker pipe. Return 1 on success or 0 on failure or unsupported host.
define dso_local i32 @lml_process_fd_write_all(i32 %fd, ptr captures(none) %buf, i32 %len) nounwind {
entry:
  ret i32 0
}

; API: Append a Linux worker pipe to a ByteBuf through EOF. Return 1 on success or 0 on failure or unsupported host.
define dso_local i32 @lml_process_fd_read_all(i32 %fd, ptr captures(none) %out_buf) nounwind {
entry:
  ret i32 0
}

; API: Fork at least two Linux workers from a single-threaded parent, drain and reap. See README for callback ABI. Return 0 if unsupported or failed.
define dso_local i32 @lml_process_fork_workers(i32 %workers, ptr %child_fn, ptr %parent_fn, ptr %ctx) nounwind {
entry:
  ret i32 0
}
