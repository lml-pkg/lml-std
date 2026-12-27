; lml/cli -- buffered line reader; zero-initialize the reader before first use.

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlStdinReader = type { [1024 x i8], i32, i32, i32 }

declare void @lml_buf_clear(ptr captures(none)) nounwind
declare i32 @lml_buf_push_bytes(ptr captures(none), ptr captures(address), i32) nounwind
declare i32 @lml_cli_stdin_read(ptr, i32) nounwind

; API: Start with a zeroed LmlStdinReader and an initialized ByteBuf. Return 1 for a line including LF or a final line at clean EOF. On failure discard partial input. EOF and failure return 0 with an empty buffer and stop the reader.
define dso_local i32 @lml_cli_stdin_read_line(ptr %ctx, ptr captures(none) %line_buf) nounwind {
entry:
  %ok = call i32 @lml_cli_read_line_with(ptr %ctx, ptr %line_buf, ptr @lml_cli_stdin_read)
  ret i32 %ok
}

; The refill function returns a byte count, zero at EOF or -1 on error.
define hidden i32 @lml_cli_read_line_with(ptr %ctx, ptr captures(none) %line_buf, ptr captures(none) %read) nounwind {
entry:
  call void @lml_buf_clear(ptr %line_buf)
  %p_buf = getelementptr %struct.LmlStdinReader, ptr %ctx, i64 0, i32 0, i64 0
  %p_pos = getelementptr %struct.LmlStdinReader, ptr %ctx, i64 0, i32 1
  %p_len = getelementptr %struct.LmlStdinReader, ptr %ctx, i64 0, i32 2
  %p_eof = getelementptr %struct.LmlStdinReader, ptr %ctx, i64 0, i32 3
  %lb_lp = getelementptr %struct.LmlByteBuf, ptr %line_buf, i64 0, i32 1
  br label %loop

loop:
  %pos = load i32, ptr %p_pos, align 4
  %len = load i32, ptr %p_len, align 4
  %has_b = icmp slt i32 %pos, %len
  br i1 %has_b, label %scan_loop, label %chk_eof

scan_loop:
  %i = phi i32 [ %pos, %loop ], [ %ni, %scan_next ]
  %lt = icmp slt i32 %i, %len
  br i1 %lt, label %scan_chk, label %push_chunk
scan_chk:
  %i64 = zext i32 %i to i64
  %cp = getelementptr i8, ptr %p_buf, i64 %i64
  %ch = load i8, ptr %cp, align 1
  %is_nl = icmp eq i8 %ch, 10
  br i1 %is_nl, label %found_nl, label %scan_next
scan_next:
  %ni = add i32 %i, 1
  br label %scan_loop

found_nl:
  %pos64 = zext i32 %pos to i64
  %src_p = getelementptr i8, ptr %p_buf, i64 %pos64
  %end_p = add i32 %i, 1
  %cnt = sub i32 %end_p, %pos
  %w0 = call i32 @lml_buf_push_bytes(ptr %line_buf, ptr %src_p, i32 %cnt)
  %stored = icmp ne i32 %w0, 0
  br i1 %stored, label %complete, label %fail
complete:
  store i32 %end_p, ptr %p_pos, align 4
  ret i32 1

push_chunk:
  %pos64_c = zext i32 %pos to i64
  %src_c = getelementptr i8, ptr %p_buf, i64 %pos64_c
  %cnt_c = sub i32 %len, %pos
  %w1 = call i32 @lml_buf_push_bytes(ptr %line_buf, ptr %src_c, i32 %cnt_c)
  store i32 0, ptr %p_pos, align 4
  store i32 0, ptr %p_len, align 4
  %wok = icmp ne i32 %w1, 0
  br i1 %wok, label %chk_eof, label %fail
fail:
  ; A retry must not turn the tail of a failed line into a new record.
  store i32 0, ptr %p_pos, align 4
  store i32 0, ptr %p_len, align 4
  store i32 1, ptr %p_eof, align 4
  call void @lml_buf_clear(ptr %line_buf)
  ret i32 0

chk_eof:
  %eof = load i32, ptr %p_eof, align 4
  %is_eof = icmp ne i32 %eof, 0
  br i1 %is_eof, label %ret_eof_chk, label %refill

refill:
  %n = call i32 %read(ptr %p_buf, i32 1024)
  %gt0 = icmp sgt i32 %n, 0
  br i1 %gt0, label %got_read, label %check_end
check_end:
  %clean = icmp eq i32 %n, 0
  br i1 %clean, label %set_eof, label %fail
got_read:
  store i32 0, ptr %p_pos, align 4
  store i32 %n, ptr %p_len, align 4
  br label %loop

set_eof:
  store i32 1, ptr %p_eof, align 4
  br label %ret_eof_chk

ret_eof_chk:
  %cur_l = load i32, ptr %lb_lp, align 4
  %any = icmp sgt i32 %cur_l, 0
  %retv = zext i1 %any to i32
  ret i32 %retv
}
