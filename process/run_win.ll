; lml/process -- synchronous stdin/stdout filter (windows).

declare void @lml_buf_clear(ptr captures(none))

; API: Run an argv vector on Linux/macOS, write input then read stdout into a cleared buffer. Use only filters that drain input first. Return 0 on failure or unsupported host.
define dso_local i32 @lml_process_run_filter(ptr %argv, ptr %body, i32 %body_len, ptr %out_body_buf) nounwind {
entry:
  call void @lml_buf_clear(ptr %out_body_buf)
  ret i32 0
}
