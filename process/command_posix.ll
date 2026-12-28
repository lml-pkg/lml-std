; One exec-status pipe per launch. The writer closes atomically at exec, so a
; program that exits 127 cannot be confused with chdir/dup/exec failure.
%struct.LmlProcessResult = type { i32, i32, i32 }
@empty_env = private constant [1 x ptr] zeroinitializer, align 8

declare ptr @lml_alloc(i64)
declare void @lml_free(ptr)
declare ptr @lml_os_envp()
declare void @lml_exit(i32)
declare i32 @lml_fs_close(i64)
declare i32 @lml_fs_write_all(i64, ptr, i64, ptr captures(address_is_null))
declare i32 @lml_fs_read_exact(i64, ptr, i64, ptr captures(address_is_null))
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare hidden i32 @lml_proc_pipe(ptr)
declare hidden i32 @lml_proc_fork()
declare hidden i32 @lml_proc_dup(i32, i32)
declare hidden i32 @lml_proc_null()
declare hidden i32 @lml_proc_chdir(ptr)
declare hidden i32 @lml_proc_exec(ptr, ptr, ptr)
declare hidden i32 @lml_proc_waitpid(i32, ptr, i32)
declare hidden void @lml_proc_terminate(i64)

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
