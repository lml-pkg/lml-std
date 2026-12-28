; Portable command execution. Tokens represent owned children, never a global
; queue. A successful launch and a successful exit are separate observations.
%struct.LmlProcessResult = type { i32, i32, i32 }
%struct.LmlByteBuf = type { ptr, i32, i32 }

; Stream modes: inherit, merge, stdout only, stdin/stdout filter.
declare hidden void @lml_buf_restore(ptr captures(none), i32) nounwind
declare hidden i64 @lml_proc_start(ptr, i32, ptr, ptr, i32, ptr, ptr) nounwind
declare hidden i32 @lml_proc_join(i64, i1, ptr) nounwind
declare hidden void @lml_proc_terminate(i64) nounwind
declare hidden i32 @lml_proc_ready(i64) nounwind
declare i64 @lml_time_monotonic_ns() nounwind
declare void @lml_time_sleep_ns(i64) nounwind
declare i64 @lml_fs_read(i64, ptr, i64) nounwind
declare i32 @lml_fs_write_pipe_all(i64, ptr, i64, ptr captures(address_is_null)) nounwind
declare i32 @lml_fs_close(i64) nounwind
declare i32 @lml_buf_push_bytes(ptr captures(none), ptr captures(address), i32) nounwind
declare void @lml_buf_clear(ptr captures(none)) nounwind

define internal i1 @result_init(ptr captures(address_is_null) %result) nounwind memory(argmem: write) {
entry:
  %ok = icmp ne ptr %result, null
  br i1 %ok, label %init, label %done
init:
  store %struct.LmlProcessResult { i32 -1, i32 0, i32 0 }, ptr %result, align 4
  br label %done
done:
  ret i1 %ok
}

define internal i64 @launch(ptr %exe, i32 %argc, ptr %argv, ptr %cwd, i32 %mode, ptr %pipes, ptr %result) nounwind {
entry:
  %init = call i1 @result_init(ptr %result)
  %path = icmp ne ptr %exe, null
  %args = icmp ne ptr %argv, null
  %positive = icmp sgt i32 %argc, 0
  %a = and i1 %init, %path
  %b = and i1 %positive, %args
  %valid = and i1 %a, %b
  br i1 %valid, label %check_path, label %bad
check_path:
  %first = load i8, ptr %exe, align 1
  %empty = icmp eq i8 %first, 0
  br i1 %empty, label %bad, label %check_arg
check_arg:
  %i = phi i32 [ 0, %check_path ], [ %next, %advance ]
  %slot = getelementptr ptr, ptr %argv, i32 %i
  %arg = load ptr, ptr %slot, align 8
  %missing = icmp eq ptr %arg, null
  br i1 %missing, label %bad, label %advance
advance:
  %next = add i32 %i, 1
  %last = icmp eq i32 %next, %argc
  br i1 %last, label %start, label %check_arg
start:
  %err = getelementptr %struct.LmlProcessResult, ptr %result, i32 0, i32 2
  %child = call i64 @lml_proc_start(ptr %exe, i32 %argc, ptr %argv, ptr %cwd, i32 %mode, ptr %pipes, ptr %err)
  ret i64 %child
bad:
  ret i64 0
}

; API: Start an executable with counted argv including argv[0], optional cwd and inherited streams. Return an owned positive token or 0. Requires an LmlProcessResult.
define dso_local i64 @lml_process_spawn(ptr %exe, i32 %argc, ptr %argv, ptr %cwd, ptr %result) nounwind {
entry:
  %child = call i64 @launch(ptr %exe, i32 %argc, ptr %argv, ptr %cwd, i32 0, ptr null, ptr %result)
  ret i64 %child
}

; API: Wait for one owned child and consume its token. Return 1 for a collected exit code or signal in LmlProcessResult, 0 on error.
define dso_local i32 @lml_process_wait(i64 %child, ptr %result) nounwind {
entry:
  %init = call i1 @result_init(ptr %result)
  %positive = icmp sgt i64 %child, 0
  %ok = and i1 %init, %positive
  br i1 %ok, label %join, label %bad
join:
  %rc = call i32 @lml_proc_join(i64 %child, i1 true, ptr %result)
  %collected = icmp eq i32 %rc, 1
  %status = zext i1 %collected to i32
  ret i32 %status
bad:
  ret i32 0
}

; API: Wait for one of count owned i64 tokens, ignoring zero slots. Return the consumed token to remove from the array, or 0 for an empty set or error. Never reap unrelated children.
define dso_local i64 @lml_process_wait_any(ptr captures(address_is_null) %tokens, i32 %count, ptr %result) nounwind {
entry:
  %init = call i1 @result_init(ptr %result)
  %array = icmp ne ptr %tokens, null
  %positive = icmp sgt i32 %count, 0
  %ok0 = and i1 %init, %array
  %ok = and i1 %ok0, %positive
  br i1 %ok, label %scan, label %fail
scan:
  %i = phi i32 [ 0, %entry ], [ %next, %advance ], [ 0, %pause ]
  %seen = phi i64 [ 0, %entry ], [ %active, %advance ], [ 0, %pause ]
  %slot = getelementptr i64, ptr %tokens, i32 %i
  %child = load i64, ptr %slot, align 8
  %skip = icmp eq i64 %child, 0
  br i1 %skip, label %advance, label %check
check:
  %valid = icmp sgt i64 %child, 0
  br i1 %valid, label %poll, label %fail
poll:
  %rc = call i32 @lml_proc_join(i64 %child, i1 false, ptr %result)
  switch i32 %rc, label %fail [ i32 1, label %collected
                                i32 0, label %pending ]
collected:
  ret i64 %child
pending:
  %first = icmp eq i64 %seen, 0
  %state = select i1 %first, i64 %child, i64 -1
  br label %advance
advance:
  %active = phi i64 [ %seen, %scan ], [ %state, %pending ]
  %next = add i32 %i, 1
  %last = icmp eq i32 %next, %count
  br i1 %last, label %finish, label %scan
finish:
  switch i64 %active, label %single [ i64 0, label %fail
                                     i64 -1, label %pause ]
single:
  %joined = call i32 @lml_proc_join(i64 %active, i1 true, ptr %result)
  %done = icmp eq i32 %joined, 1
  %token = select i1 %done, i64 %active, i64 0
  ret i64 %token
pause:
  call void @lml_time_sleep_ns(i64 1000000)
  br label %scan
fail:
  ret i64 0
}

; Check the deadline before each read, even when the pipe never goes idle.
; Blocking reads are reserved for callers without a time limit.
define internal i32 @drain(i64 %fd, ptr %out, i32 %limit, i64 %start, i64 %budget) nounwind {
entry:
  %chunk = alloca [8192 x i8], align 16
  %timed = icmp ne i64 %budget, 0
  br label %loop
loop:
  %room = phi i32 [ %limit, %entry ], [ %left, %append ], [ %room, %pause ]
  br i1 %timed, label %clock, label %read
clock:
  %now = call i64 @lml_time_monotonic_ns()
  %elapsed = sub i64 %now, %start
  %expired = icmp uge i64 %elapsed, %budget
  br i1 %expired, label %timeout, label %poll
poll:
  %ready = call i32 @lml_proc_ready(i64 %fd)
  switch i32 %ready, label %error [ i32 1, label %read
                                    i32 0, label %pause ]
pause:
  call void @lml_time_sleep_ns(i64 1000000)
  br label %loop
read:
  %bytes = call i64 @lml_fs_read(i64 %fd, ptr %chunk, i64 8192)
  %n = trunc i64 %bytes to i32
  %positive = icmp sgt i32 %n, 0
  br i1 %positive, label %check, label %end
check:
  %over = icmp ugt i32 %n, %room
  br i1 %over, label %limit_hit, label %append
append:
  %left = sub i32 %room, %n
  %pushed = call i32 @lml_buf_push_bytes(ptr %out, ptr %chunk, i32 %n)
  %ok = icmp ne i32 %pushed, 0
  br i1 %ok, label %loop, label %error
end:
  %eof = icmp eq i32 %n, 0
  %status = select i1 %eof, i32 1, i32 -1
  ret i32 %status
limit_hit:
  ret i32 -3
timeout:
  ret i32 -2
error:
  ret i32 -1
}

; After EOF the program may still be running. Keep using the original deadline.
define internal i32 @finish_child(i64 %child, ptr %result, i64 %start, i64 %budget, i32 %transfer) nounwind {
entry:
  %ok = icmp eq i32 %transfer, 1
  %block = icmp eq i64 %budget, 0
  br i1 %ok, label %wait, label %abort
wait:
  %rc = call i32 @lml_proc_join(i64 %child, i1 %block, ptr %result)
  %pending = icmp eq i32 %rc, 0
  br i1 %pending, label %clock, label %done
clock:
  %now = call i64 @lml_time_monotonic_ns()
  %elapsed = sub i64 %now, %start
  %expired = icmp uge i64 %elapsed, %budget
  br i1 %expired, label %abort, label %pause
pause:
  call void @lml_time_sleep_ns(i64 1000000)
  br label %wait
abort:
  %failure = phi i32 [ %transfer, %entry ], [ -2, %clock ]
  call void @lml_proc_terminate(i64 %child)
  %reaped = call i32 @lml_proc_join(i64 %child, i1 true, ptr %result)
  ret i32 %failure
done:
  ret i32 %rc
}

; API: Run counted argv with optional cwd and optional append capture (stdout_only or merged). Return 1 on completion, 0 on launch failure, -1 on I/O or wait error, -2 on timeout, -3 on output limit. Zero timeout_ms disables the deadline.
define dso_local i32 @lml_process_run(ptr %exe, i32 %argc, ptr %argv, ptr %cwd, ptr %capture, i32 %stdout_only, i32 %max_bytes, i32 %timeout_ms, ptr %result) nounwind {
entry:
  %pipes = alloca [2 x i64], align 8
  %no_cap = icmp eq ptr %capture, null
  %only = icmp ne i32 %stdout_only, 0
  %choice = select i1 %only, i32 2, i32 1
  %mode = select i1 %no_cap, i32 0, i32 %choice
  %negative = or i32 %max_bytes, %timeout_ms
  %invalid = icmp slt i32 %negative, 0
  br i1 %invalid, label %reject, label %launch_child
reject:
  %ignored = call i1 @result_init(ptr %result)
  ret i32 0
launch_child:
  %child = call i64 @launch(ptr %exe, i32 %argc, ptr %argv, ptr %cwd, i32 %mode, ptr %pipes, ptr %result)
  %started = icmp ne i64 %child, 0
  br i1 %started, label %run, label %failed
failed:
  ret i32 0
run:
  %ms = zext i32 %timeout_ms to i64
  %budget = mul i64 %ms, 1000000
  %start = call i64 @lml_time_monotonic_ns()
  br i1 %no_cap, label %inherit, label %collect
inherit:
  %status = call i32 @finish_child(i64 %child, ptr %result, i64 %start, i64 %budget, i32 1)
  ret i32 %status
collect:
  %len = getelementptr %struct.LmlByteBuf, ptr %capture, i32 0, i32 1
  %old = load i32, ptr %len, align 4
  %fd = load i64, ptr %pipes, align 8
  %read = call i32 @drain(i64 %fd, ptr %capture, i32 %max_bytes, i64 %start, i64 %budget)
  %closed = call i32 @lml_fs_close(i64 %fd)
  %bad = icmp slt i32 %closed, 0
  %transfer = select i1 %bad, i32 -1, i32 %read
  %rc = call i32 @finish_child(i64 %child, ptr %result, i64 %start, i64 %budget, i32 %transfer)
  %success = icmp eq i32 %rc, 1
  br i1 %success, label %done, label %restore
restore:
  call void @lml_buf_restore(ptr %capture, i32 %old)
  br label %done
done:
  ret i32 %rc
}

; API: Run a null-terminated argv, write input then read stdout into a cleared buffer. Use only filters that drain input first. Return 1 on exit zero and complete transfer, 0 on failure.
define dso_local i32 @lml_process_run_filter(ptr %argv, ptr %body, i32 %body_len, ptr %out_body_buf) nounwind {
entry:
  %result = alloca %struct.LmlProcessResult, align 4
  %pipes = alloca [2 x i64], align 8
  %no_buf = icmp eq ptr %out_body_buf, null
  br i1 %no_buf, label %reject, label %check
check:
  call void @lml_buf_clear(ptr %out_body_buf)
  %no_args = icmp eq ptr %argv, null
  %neg = icmp slt i32 %body_len, 0
  %no_body = icmp eq ptr %body, null
  %nonempty = icmp ne i32 %body_len, 0
  %missing = and i1 %no_body, %nonempty
  %invalid = or i1 %no_args, %neg
  %bad = or i1 %invalid, %missing
  br i1 %bad, label %reject, label %count
count:
  %argc = phi i32 [ 0, %check ], [ %next, %advance ]
  %slot = getelementptr ptr, ptr %argv, i32 %argc
  %arg = load ptr, ptr %slot, align 8
  %last = icmp eq ptr %arg, null
  br i1 %last, label %start, label %advance
advance:
  %next = add i32 %argc, 1
  %overflow = icmp slt i32 %next, 0
  br i1 %overflow, label %reject, label %count
start:
  %exe = load ptr, ptr %argv, align 8
  %child = call i64 @launch(ptr %exe, i32 %argc, ptr %argv, ptr null, i32 3, ptr %pipes, ptr %result)
  %started = icmp ne i64 %child, 0
  br i1 %started, label %write, label %reject
write:
  %input = getelementptr i64, ptr %pipes, i32 1
  %wr = load i64, ptr %input, align 8
  %rd = load i64, ptr %pipes, align 8
  %len = zext i32 %body_len to i64
  %written = call i32 @lml_fs_write_pipe_all(i64 %wr, ptr %body, i64 %len, ptr null)
  %cw = call i32 @lml_fs_close(i64 %wr)
  %sent = icmp eq i32 %written, 1
  %closed = icmp eq i32 %cw, 0
  %ok = and i1 %sent, %closed
  br i1 %ok, label %collect, label %finish
collect:
  %read = call i32 @drain(i64 %rd, ptr %out_body_buf, i32 2147483646, i64 0, i64 0)
  br label %finish
finish:
  %transfer = phi i32 [ -1, %write ], [ %read, %collect ]
  %cr = call i32 @lml_fs_close(i64 %rd)
  %status = call i32 @finish_child(i64 %child, ptr %result, i64 0, i64 0, i32 %transfer)
  %ran = icmp eq i32 %status, 1
  %code = load i32, ptr %result, align 4
  %zero = icmp eq i32 %code, 0
  %eof = icmp eq i32 %cr, 0
  %exited = and i1 %ran, %zero
  %successful = and i1 %exited, %eof
  br i1 %successful, label %success, label %clear
clear:
  call void @lml_buf_clear(ptr %out_body_buf)
  br label %reject
reject:
  ret i32 0
success:
  ret i32 1
}
