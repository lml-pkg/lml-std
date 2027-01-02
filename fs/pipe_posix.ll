; Do not install a process-wide SIGPIPE disposition. Save the caller's
; thread mask and pending bit around a complete (possibly partial) transfer.
declare i32 @lml_fs_write_all(i64, ptr, i64, ptr captures(address_is_null)) nounwind
declare hidden i64 @lml_pipe_sigmask(i64, ptr, ptr) nounwind
declare hidden i64 @lml_pipe_pending(ptr) nounwind
declare hidden i64 @lml_pipe_consume(ptr, ptr) nounwind

; Block SIGPIPE on the calling thread and record whether SIGPIPE was absent
; from pending signals before entry. Return 0 on success or negative errno.
define hidden i32 @lml_pipe_sigpipe_enter(ptr captures(none) %old_mask, ptr captures(none) %fresh_out) nounwind {
entry:
  ; The kernel uses 64 bits on Linux. Darwin uses the low 32 bits.
  %set = alloca i64, align 8
  %pending = alloca i64, align 8
  store i64 4096, ptr %set, align 8
  %rc = call i64 @lml_pipe_sigmask(i64 0, ptr %set, ptr %old_mask)
  %blocked = icmp eq i64 %rc, 0
  br i1 %blocked, label %inspect, label %fail
fail:
  %err = trunc i64 %rc to i32
  ret i32 %err
inspect:
  store i64 0, ptr %pending, align 8
  %pr = call i64 @lml_pipe_pending(ptr %pending)
  %valid = icmp eq i64 %pr, 0
  br i1 %valid, label %record, label %undo
record:
  %bits = load i64, ptr %pending, align 8
  %bit = and i64 %bits, 4096
  %fresh = icmp eq i64 %bit, 0
  %fresh32 = zext i1 %fresh to i32
  store i32 %fresh32, ptr %fresh_out, align 4
  ret i32 0
undo:
  %ig = call i64 @lml_pipe_sigmask(i64 2, ptr %old_mask, ptr null)
  %perr = trunc i64 %pr to i32
  ret i32 %perr
}

; Consume a newly raised SIGPIPE when requested and restore the saved mask.
; Return 0 on success or negative errno from restoring the signal mask.
define hidden i32 @lml_pipe_sigpipe_leave(ptr captures(none) %old_mask, i32 %fresh, i1 %consume_sig) nounwind {
entry:
  %set = alloca i64, align 8
  %zero = alloca [2 x i64], align 8
  %is_fresh = icmp ne i32 %fresh, 0
  %do_consume = and i1 %consume_sig, %is_fresh
  br i1 %do_consume, label %prep_consume, label %restore
prep_consume:
  store i64 4096, ptr %set, align 8
  br label %consume
consume:
  ; An ignored signal may never become pending. Never wait for a future one.
  store [2 x i64] zeroinitializer, ptr %zero, align 8
  %sig = call i64 @lml_pipe_consume(ptr %set, ptr %zero)
  %intr = icmp eq i64 %sig, -4
  br i1 %intr, label %consume, label %restore
restore:
  %restored = call i64 @lml_pipe_sigmask(i64 2, ptr %old_mask, ptr null)
  %rc = trunc i64 %restored to i32
  ret i32 %rc
}

; API: Write a pipe completely, returning 1 or negative errno and optional i64 progress. On POSIX suppress the write's SIGPIPE on this thread and restore the caller's mask.
define dso_local i32 @lml_fs_write_pipe_all(i64 %fd, ptr %data, i64 %len, ptr captures(address_is_null) %progress) nounwind {
entry:
  %old = alloca i64, align 8
  %fresh = alloca i32, align 4
  %has_progress = icmp ne ptr %progress, null
  br i1 %has_progress, label %init, label %check
init:
  store i64 0, ptr %progress, align 8
  br label %check
check:
  %empty = icmp sle i64 %len, 0
  br i1 %empty, label %direct, label %block
direct:
  %status = call i32 @lml_fs_write_all(i64 %fd, ptr %data, i64 %len, ptr %progress)
  ret i32 %status
block:
  %enter = call i32 @lml_pipe_sigpipe_enter(ptr %old, ptr %fresh)
  %blocked = icmp eq i32 %enter, 0
  br i1 %blocked, label %write, label %fail
fail:
  ret i32 %enter
write:
  %fresh_v = load i32, ptr %fresh, align 4
  %written = call i32 @lml_fs_write_all(i64 %fd, ptr %data, i64 %len, ptr %progress)
  %broken = icmp eq i32 %written, -32
  %leave = call i32 @lml_pipe_sigpipe_leave(ptr %old, i32 %fresh_v, i1 %broken)
  %ok = icmp eq i32 %leave, 0
  %final = select i1 %ok, i32 %written, i32 %leave
  ret i32 %final
}

; API: Borrow standard input (0), output (1), or error (2) for file I/O. Reject other selectors with -22. Do not close the result. Check for a negative handle and for transfer errors.
define dso_local i64 @lml_fs_std_handle(i32 %stream) nounwind memory(none) {
entry:
  %valid = icmp ult i32 %stream, 3
  %fd = zext i32 %stream to i64
  %result = select i1 %valid, i64 %fd, i64 -22
  ret i64 %result
}
