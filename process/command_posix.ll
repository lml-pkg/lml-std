; One exec-status pipe per launch. The writer closes atomically at exec, so a
; program that exits 127 cannot be confused with chdir/dup/exec failure.
%struct.LmlProcessResult = type { i32, i32, i32 }
@empty_env = private constant [1 x ptr] zeroinitializer, align 8

declare ptr @lml_alloc(i64)
declare void @lml_free(ptr)
declare ptr @lml_os_envp()
declare void @lml_exit(i32)
declare i32 @lml_fs_close(i64)
declare i64 @lml_fs_read(i64, ptr, i64) nounwind
declare i32 @lml_fs_write_all(i64, ptr, i64, ptr captures(address_is_null))
declare hidden i32 @lml_pipe_sigpipe_enter(ptr captures(none), ptr captures(none)) nounwind
declare hidden i32 @lml_pipe_sigpipe_leave(ptr captures(none), i32, i1) nounwind
declare i32 @lml_fs_read_exact(i64, ptr, i64, ptr captures(address_is_null))
declare i32 @lml_buf_push_bytes(ptr captures(none), ptr captures(address), i32) nounwind
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare hidden i32 @lml_proc_pipe(ptr)
declare hidden i32 @lml_proc_fork()
declare hidden i32 @lml_proc_dup(i32, i32)
declare hidden i32 @lml_proc_null()
declare hidden i32 @lml_proc_chdir(ptr)
declare hidden i32 @lml_proc_exec(ptr, ptr, ptr)
declare hidden i32 @lml_proc_waitpid(i32, ptr, i32)
declare hidden void @lml_proc_terminate(i64)
declare hidden i32 @lml_proc_poll_wait(ptr, i32) nounwind
declare hidden i64 @lml_proc_pipe_chunk() nounwind memory(none)

; Only the parent owns the slots. Invalidating before close also protects
; cleanup against another thread immediately reusing a descriptor number.
define internal i64 @take_fd(ptr captures(none) %slot) nounwind memory(argmem: readwrite) {
entry:
  %n = load i32, ptr %slot, align 4
  store i32 -1, ptr %slot, align 4
  %fd = sext i32 %n to i64
  ret i64 %fd
}

define internal void @close_slot(ptr captures(none) %slot) nounwind {
entry:
  %fd = call i64 @take_fd(ptr %slot)
  %live = icmp sge i64 %fd, 0
  br i1 %live, label %close, label %done
close:
  %unused = call i32 @lml_fs_close(i64 %fd)
  br label %done
done:
  ret void
}

; Pipe ends start CLOEXEC. Install stdin first, then stdout and stderr. This
; ordering also handles callers with a subset of descriptors 0, 1, 2 closed.
define internal i32 @redirect(i32 %mode, i32 %input, i32 %output) nounwind {
entry:
  %filter = icmp eq i32 %mode, 3
  br i1 %filter, label %stdin, label %check_out
stdin:
  %i = call i32 @lml_proc_dup(i32 %input, i32 0)
  %i_bad = icmp slt i32 %i, 0
  br i1 %i_bad, label %fail, label %stdout
check_out:
  %inherit = icmp eq i32 %mode, 0
  br i1 %inherit, label %done, label %stdout
stdout:
  %o = call i32 @lml_proc_dup(i32 %output, i32 1)
  %o_bad = icmp slt i32 %o, 0
  br i1 %o_bad, label %fail, label %check_err
check_err:
  %merge = icmp eq i32 %mode, 1
  br i1 %merge, label %stderr, label %open_null
open_null:
  %nullfd = call i32 @lml_proc_null()
  %n_bad = icmp slt i32 %nullfd, 0
  br i1 %n_bad, label %fail, label %stderr
stderr:
  %source = phi i32 [ 1, %check_err ], [ %nullfd, %open_null ]
  %e = call i32 @lml_proc_dup(i32 %source, i32 2)
  %e_bad = icmp slt i32 %e, 0
  br i1 %e_bad, label %fail, label %done
fail:
  %error = phi i32 [ %i, %stdin ], [ %o, %stdout ], [ %nullfd, %open_null ], [ %e, %stderr ]
  ret i32 %error
done:
  ret i32 0
}

; No allocation or normal process teardown in the forked child.
define internal void @exec_child(ptr %exe, ptr %args, ptr %env, ptr %cwd, i32 %mode, i32 %input, i32 %output, i32 %report) nounwind noreturn {
entry:
  %error = alloca i32, align 4
  %keep = icmp eq ptr %cwd, null
  br i1 %keep, label %stdio, label %change
change:
  %cd = call i32 @lml_proc_chdir(ptr %cwd)
  %bad_cd = icmp slt i32 %cd, 0
  br i1 %bad_cd, label %fail, label %stdio
stdio:
  %io = call i32 @redirect(i32 %mode, i32 %input, i32 %output)
  %bad_io = icmp slt i32 %io, 0
  br i1 %bad_io, label %fail, label %exec
exec:
  %rc = call i32 @lml_proc_exec(ptr %exe, ptr %args, ptr %env)
  br label %fail
fail:
  %err = phi i32 [ %cd, %change ], [ %io, %stdio ], [ %rc, %exec ]
  %code = sub i32 0, %err
  store i32 %code, ptr %error, align 4
  %fd = sext i32 %report to i64
  %sent = call i32 @lml_fs_write_all(i64 %fd, ptr %error, i64 4, ptr null)
  call void @lml_exit(i32 127)
  unreachable
}

define hidden i64 @lml_proc_start(ptr %exe, i32 %argc, ptr %argv, ptr %cwd, i32 %mode, ptr %pipes, ptr %error) nounwind {
entry:
  %fds = alloca [6 x i32], align 4
  %status = alloca %struct.LmlProcessResult, align 4
  %errnum = alloca i32, align 4
  %n = zext i32 %argc to i64
  %size = shl i64 %n, 3
  %total = add i64 %size, 8
  %args = call ptr @lml_alloc(i64 %total)
  %oom = icmp eq ptr %args, null
  br i1 %oom, label %no_memory, label %prepare
no_memory:
  store i32 12, ptr %error, align 4
  ret i64 0
prepare:
  call void @llvm.memcpy.p0.p0.i64(ptr %args, ptr %argv, i64 %size, i1 false)
  %last = getelementptr ptr, ptr %args, i64 %n
  store ptr null, ptr %last, align 8
  %raw = call ptr @lml_os_envp()
  %no_env = icmp eq ptr %raw, null
  %env = select i1 %no_env, ptr @empty_env, ptr %raw
  store [6 x i32] [i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1], ptr %fds, align 4
  %out_w = getelementptr i32, ptr %fds, i32 1
  %in_r = getelementptr i32, ptr %fds, i32 2
  %in_w = getelementptr i32, ptr %fds, i32 3
  %err_r = getelementptr i32, ptr %fds, i32 4
  %err_w = getelementptr i32, ptr %fds, i32 5
  %capture = icmp ne i32 %mode, 0
  %filter = icmp eq i32 %mode, 3
  br i1 %capture, label %output, label %report
output:
  %o = call i32 @lml_proc_pipe(ptr %fds)
  %o_bad = icmp slt i32 %o, 0
  br i1 %o_bad, label %setup_error, label %check_input
check_input:
  br i1 %filter, label %input, label %report
input:
  %i = call i32 @lml_proc_pipe(ptr %in_r)
  %i_bad = icmp slt i32 %i, 0
  br i1 %i_bad, label %setup_error, label %report
report:
  %e = call i32 @lml_proc_pipe(ptr %err_r)
  %e_bad = icmp slt i32 %e, 0
  br i1 %e_bad, label %setup_error, label %fork_child
fork_child:
  %pid = call i32 @lml_proc_fork()
  %failed = icmp slt i32 %pid, 0
  br i1 %failed, label %setup_error, label %branch
branch:
  %in_child = icmp eq i32 %pid, 0
  br i1 %in_child, label %child, label %parent
child:
  %stdin = load i32, ptr %in_r, align 4
  %stdout = load i32, ptr %out_w, align 4
  %notify = load i32, ptr %err_w, align 4
  call void @exec_child(ptr %exe, ptr %args, ptr %env, ptr %cwd, i32 %mode, i32 %stdin, i32 %stdout, i32 %notify)
  unreachable
parent:
  %token = zext i32 %pid to i64
  call void @close_slot(ptr %err_w)
  call void @close_slot(ptr %out_w)
  call void @close_slot(ptr %in_r)
  %channel = call i64 @take_fd(ptr %err_r)
  %rc = call i32 @lml_fs_read_exact(i64 %channel, ptr %errnum, i64 4, ptr null)
  %close = call i32 @lml_fs_close(i64 %channel)
  switch i32 %rc, label %report_error [ i32 0, label %started
                                        i32 1, label %launch_error ]
report_error:
  call void @lml_proc_terminate(i64 %token)
  %negative = icmp slt i32 %rc, 0
  %errno = sub i32 0, %rc
  %read_err = select i1 %negative, i32 %errno, i32 5
  br label %reap
launch_error:
  %child_err = load i32, ptr %errnum, align 4
  br label %reap
reap:
  %why = phi i32 [ %child_err, %launch_error ], [ %read_err, %report_error ]
  %joined = call i32 @lml_proc_join(i64 %token, i1 true, ptr %status)
  store i32 %why, ptr %error, align 4
  br label %cleanup
setup_error:
  %failure = phi i32 [ %o, %output ], [ %i, %input ], [ %e, %report ], [ %pid, %fork_child ]
  %positive = sub i32 0, %failure
  store i32 %positive, ptr %error, align 4
  br label %cleanup
cleanup:
  %idx = phi i32 [ 0, %setup_error ], [ 0, %reap ], [ %next, %cleanup ]
  %slot = getelementptr i32, ptr %fds, i32 %idx
  call void @close_slot(ptr %slot)
  %next = add i32 %idx, 1
  %done = icmp eq i32 %next, 6
  br i1 %done, label %fail, label %cleanup
fail:
  call void @lml_free(ptr %args)
  ret i64 0
started:
  br i1 %capture, label %give_pipes, label %success
give_pipes:
  %read = call i64 @take_fd(ptr %fds)
  %write = call i64 @take_fd(ptr %in_w)
  %second = getelementptr i64, ptr %pipes, i32 1
  store i64 %read, ptr %pipes, align 8
  store i64 %write, ptr %second, align 8
  br label %success
success:
  call void @lml_free(ptr %args)
  ret i64 %token
}

define hidden i32 @lml_proc_join(i64 %child, i1 %block, ptr captures(none) %result) nounwind {
entry:
  %status = alloca i32, align 4
  %invalid = icmp ugt i64 %child, 2147483647
  %pid = trunc i64 %child to i32
  %flags = select i1 %block, i32 0, i32 1
  br i1 %invalid, label %bad, label %wait
wait:
  %rc = call i32 @lml_proc_waitpid(i32 %pid, ptr %status, i32 %flags)
  %again = icmp eq i32 %rc, -4
  br i1 %again, label %wait, label %check
check:
  %collected = icmp eq i32 %rc, %pid
  br i1 %collected, label %decode, label %other
other:
  %pending = icmp eq i32 %rc, 0
  br i1 %pending, label %running, label %bad
running:
  ret i32 0
bad:
  %error = phi i32 [ -22, %entry ], [ %rc, %other ]
  %errno = sub i32 0, %error
  %error_ptr = getelementptr %struct.LmlProcessResult, ptr %result, i32 0, i32 2
  store i32 %errno, ptr %error_ptr, align 4
  ret i32 -1
decode:
  %bits = load i32, ptr %status, align 4
  %signal = and i32 %bits, 127
  %stopped = icmp eq i32 %signal, 127
  br i1 %stopped, label %wait, label %save
save:
  %code_bits = lshr i32 %bits, 8
  %exit = and i32 %code_bits, 255
  %normal = icmp eq i32 %signal, 0
  %code = select i1 %normal, i32 %exit, i32 -1
  %signal_ptr = getelementptr %struct.LmlProcessResult, ptr %result, i32 0, i32 1
  store i32 %code, ptr %result, align 4
  store i32 %signal, ptr %signal_ptr, align 4
  ret i32 1
}

; Duplex stdin/stdout pipe transfer without changing O_NONBLOCK on the pipe's
; open file description (which is shared with the child). Writing <= PIPE_BUF
; bytes on POLLOUT and reading on POLLIN avoids blocking either direction.
; Hoists SIGPIPE masking once around the poll loop so chunked writes do not
; pay 3 signal syscalls per PIPE_BUF chunk. Always closes %wr before returning;
; caller closes %rd.
define hidden i32 @lml_proc_filter_io(i64 %wr, i64 %rd, ptr %body, i64 %body_len, ptr %out_buf, i32 %max_bytes) nounwind {
entry:
  %chunk = alloca [8192 x i8], align 16
  %pfds = alloca [2 x { i32, i16, i16 }], align 4
  %sig_old = alloca i64, align 8
  %sig_fresh = alloca i32, align 4
  store i32 0, ptr %sig_fresh, align 4
  %pipe_chunk = call i64 @lml_proc_pipe_chunk()
  %rd32 = trunc i64 %rd to i32
  %wr32 = trunc i64 %wr to i32
  %rd_fdp = getelementptr [2 x { i32, i16, i16 }], ptr %pfds, i64 0, i64 0, i32 0
  %rd_evp = getelementptr [2 x { i32, i16, i16 }], ptr %pfds, i64 0, i64 0, i32 1
  %rd_revp = getelementptr [2 x { i32, i16, i16 }], ptr %pfds, i64 0, i64 0, i32 2
  %wr_fdp = getelementptr [2 x { i32, i16, i16 }], ptr %pfds, i64 0, i64 1, i32 0
  %wr_evp = getelementptr [2 x { i32, i16, i16 }], ptr %pfds, i64 0, i64 1, i32 1
  %wr_revp = getelementptr [2 x { i32, i16, i16 }], ptr %pfds, i64 0, i64 1, i32 2
  store i16 1, ptr %rd_evp, align 2
  store i16 4, ptr %wr_evp, align 2
  %empty = icmp sle i64 %body_len, 0
  br i1 %empty, label %close_empty_wr, label %enter_sigpipe
close_empty_wr:
  %cw0 = call i32 @lml_fs_close(i64 %wr)
  %cw0_ok = icmp eq i32 %cw0, 0
  br i1 %cw0_ok, label %loop, label %ret_err_unmasked
enter_sigpipe:
  %sig_rc = call i32 @lml_pipe_sigpipe_enter(ptr %sig_old, ptr %sig_fresh)
  %sig_ok = icmp eq i32 %sig_rc, 0
  br i1 %sig_ok, label %loop, label %enter_sig_fail
enter_sig_fail:
  %cw_sig = call i32 @lml_fs_close(i64 %wr)
  br label %ret_err_unmasked
loop:
  %off = phi i64 [ 0, %enter_sigpipe ], [ 0, %close_empty_wr ], [ %off_next, %loop_next ]
  %wr_open = phi i1 [ true, %enter_sigpipe ], [ false, %close_empty_wr ], [ %wr_open_next, %loop_next ]
  %rd_done = phi i1 [ false, %enter_sigpipe ], [ false, %close_empty_wr ], [ %rd_done_next, %loop_next ]
  %room = phi i32 [ %max_bytes, %enter_sigpipe ], [ %max_bytes, %close_empty_wr ], [ %room_next, %loop_next ]
  %sig_masked = phi i1 [ true, %enter_sigpipe ], [ false, %close_empty_wr ], [ %sig_masked, %loop_next ]
  %wr_done = xor i1 %wr_open, true
  %all_done = and i1 %wr_done, %rd_done
  br i1 %all_done, label %done, label %do_poll
do_poll:
  %cur_rd_fd = select i1 %rd_done, i32 -1, i32 %rd32
  %cur_wr_fd = select i1 %wr_open, i32 %wr32, i32 -1
  store i32 %cur_rd_fd, ptr %rd_fdp, align 4
  store i16 0, ptr %rd_revp, align 2
  store i32 %cur_wr_fd, ptr %wr_fdp, align 4
  store i16 0, ptr %wr_revp, align 2
  %prc = call i32 @lml_proc_poll_wait(ptr %pfds, i32 2)
  %poll_ok = icmp sgt i32 %prc, 0
  br i1 %poll_ok, label %chk_rd, label %fail_close_wr
chk_rd:
  br i1 %rd_done, label %chk_wr, label %rd_inspect
rd_inspect:
  %rd_rev = load i16, ptr %rd_revp, align 2
  %rd_nval = and i16 %rd_rev, 32
  %rd_bad = icmp ne i16 %rd_nval, 0
  br i1 %rd_bad, label %fail_close_wr, label %rd_chk_ready
rd_chk_ready:
  %rd_ev = and i16 %rd_rev, 25
  %rd_ready = icmp ne i16 %rd_ev, 0
  br i1 %rd_ready, label %do_read, label %chk_wr
do_read:
  %bytes = call i64 @lml_fs_read(i64 %rd, ptr %chunk, i64 8192)
  %n = trunc i64 %bytes to i32
  %pos = icmp sgt i32 %n, 0
  br i1 %pos, label %rd_check_limit, label %rd_end
rd_check_limit:
  %over = icmp ugt i32 %n, %room
  br i1 %over, label %limit_close_wr, label %rd_append
rd_append:
  %left = sub i32 %room, %n
  %pushed = call i32 @lml_buf_push_bytes(ptr %out_buf, ptr %chunk, i32 %n)
  %push_ok = icmp ne i32 %pushed, 0
  br i1 %push_ok, label %chk_wr, label %fail_close_wr
rd_end:
  %eof = icmp eq i32 %n, 0
  br i1 %eof, label %chk_wr, label %fail_close_wr
chk_wr:
  %rd_done_next = phi i1 [ true, %chk_rd ], [ false, %rd_chk_ready ], [ false, %rd_append ], [ true, %rd_end ]
  %room_next = phi i32 [ %room, %chk_rd ], [ %room, %rd_chk_ready ], [ %left, %rd_append ], [ %room, %rd_end ]
  br i1 %wr_open, label %wr_inspect, label %loop_next
wr_inspect:
  %wr_rev = load i16, ptr %wr_revp, align 2
  %wr_err_bits = and i16 %wr_rev, 56
  %wr_broken = icmp ne i16 %wr_err_bits, 0
  br i1 %wr_broken, label %fail_close_wr, label %wr_chk_ready
wr_chk_ready:
  %wr_out = and i16 %wr_rev, 4
  %wr_ready = icmp ne i16 %wr_out, 0
  br i1 %wr_ready, label %do_write, label %loop_next
do_write:
  %rem = sub i64 %body_len, %off
  %gt_chunk = icmp ugt i64 %rem, %pipe_chunk
  %to_write = select i1 %gt_chunk, i64 %pipe_chunk, i64 %rem
  %src_p = getelementptr i8, ptr %body, i64 %off
  ; SIGPIPE is already masked on this thread for the duration of the loop.
  %written = call i32 @lml_fs_write_all(i64 %wr, ptr %src_p, i64 %to_write, ptr null)
  %sent = icmp eq i32 %written, 1
  br i1 %sent, label %wr_advance, label %wr_fail
wr_fail:
  %is_epipe = icmp eq i32 %written, -32
  br label %fail_close_wr
wr_advance:
  %off_adv = add i64 %off, %to_write
  %wr_fin = icmp eq i64 %off_adv, %body_len
  br i1 %wr_fin, label %wr_close, label %loop_next
wr_close:
  %cw = call i32 @lml_fs_close(i64 %wr)
  %cw_ok = icmp eq i32 %cw, 0
  br i1 %cw_ok, label %loop_next, label %leave_err
loop_next:
  %off_next = phi i64 [ %off, %chk_wr ], [ %off, %wr_chk_ready ], [ %off_adv, %wr_advance ], [ %off_adv, %wr_close ]
  %wr_open_next = phi i1 [ false, %chk_wr ], [ true, %wr_chk_ready ], [ true, %wr_advance ], [ false, %wr_close ]
  br label %loop
done:
  br i1 %sig_masked, label %done_leave, label %ret_ok
done_leave:
  %fv_ok = load i32, ptr %sig_fresh, align 4
  %lv_ok = call i32 @lml_pipe_sigpipe_leave(ptr %sig_old, i32 %fv_ok, i1 false)
  %lv_good = icmp eq i32 %lv_ok, 0
  br i1 %lv_good, label %ret_ok, label %ret_err_unmasked
ret_ok:
  ret i32 1
limit_close_wr:
  br i1 %wr_open, label %limit_do_close, label %limit_leave_chk
limit_do_close:
  %cl_lim = call i32 @lml_fs_close(i64 %wr)
  br label %limit_leave_chk
limit_leave_chk:
  br i1 %sig_masked, label %limit_leave, label %ret_limit
limit_leave:
  %fv_lim = load i32, ptr %sig_fresh, align 4
  %lv_lim = call i32 @lml_pipe_sigpipe_leave(ptr %sig_old, i32 %fv_lim, i1 false)
  br label %ret_limit
ret_limit:
  ret i32 -3
fail_close_wr:
  %saw_epipe = phi i1 [ false, %do_poll ], [ false, %rd_inspect ], [ false, %rd_append ], [ false, %rd_end ], [ false, %wr_inspect ], [ %is_epipe, %wr_fail ]
  br i1 %wr_open, label %fail_do_close, label %leave_err
fail_do_close:
  %cl_err = call i32 @lml_fs_close(i64 %wr)
  br label %leave_err
leave_err:
  %epipe_fin = phi i1 [ %saw_epipe, %fail_close_wr ], [ %saw_epipe, %fail_do_close ], [ false, %wr_close ]
  br i1 %sig_masked, label %fail_leave, label %ret_err_unmasked
fail_leave:
  %fv_err = load i32, ptr %sig_fresh, align 4
  %lv_err = call i32 @lml_pipe_sigpipe_leave(ptr %sig_old, i32 %fv_err, i1 %epipe_fin)
  br label %ret_err_unmasked
ret_err_unmasked:
  ret i32 -1
}
