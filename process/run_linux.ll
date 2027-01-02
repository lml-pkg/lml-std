; Linux command primitives. Kernel failures are already negative errno.
declare i64 @lml_linux_syscall1_by_id(i32, i64)
declare i64 @lml_linux_syscall2_by_id(i32, i64, i64)
declare i64 @lml_linux_syscall3_by_id(i32, i64, i64, i64)
declare i64 @lml_linux_syscall4_by_id(i32, i64, i64, i64, i64)
declare i64 @lml_linux_syscall5_by_id(i32, i64, i64, i64, i64, i64)
declare hidden i64 @lml_linux_sys_ppoll(i64, i64, i64, i64, i64)
declare hidden i64 @lml_linux_sys_fcntl(i64, i64, i64)
declare hidden i64 @lml_linux_sys_kill(i64, i64)
@dev_null = private unnamed_addr constant [10 x i8] c"/dev/null\00", align 1

define hidden i32 @lml_proc_pipe(ptr %fds) nounwind {
entry:
  %p = ptrtoint ptr %fds to i64
  %rc = call i64 @lml_linux_syscall2_by_id(i32 17, i64 %p, i64 524288)
  %r = trunc i64 %rc to i32
  ret i32 %r
}

define hidden i32 @lml_proc_fork() nounwind {
entry:
  %rc = call i64 @lml_linux_syscall5_by_id(i32 6, i64 17, i64 0, i64 0, i64 0, i64 0)
  %r = trunc i64 %rc to i32
  ret i32 %r
}

define hidden i32 @lml_proc_dup(i32 %from, i32 %to) nounwind {
entry:
  %fd = sext i32 %from to i64
  %same = icmp eq i32 %from, %to
  br i1 %same, label %clear, label %dup
clear:
  %flags = call i64 @lml_linux_sys_fcntl(i64 %fd, i64 2, i64 0)
  br label %end
dup:
  %dest = zext i32 %to to i64
  %copy = call i64 @lml_linux_syscall3_by_id(i32 16, i64 %fd, i64 %dest, i64 0)
  br label %end
end:
  %rc = phi i64 [ %flags, %clear ], [ %copy, %dup ]
  %r = trunc i64 %rc to i32
  ret i32 %r
}

define hidden i32 @lml_proc_null() nounwind {
entry:
  %name = ptrtoint ptr @dev_null to i64
  %rc = call i64 @lml_linux_syscall4_by_id(i32 13, i64 -100, i64 %name, i64 524289, i64 0)
  %r = trunc i64 %rc to i32
  ret i32 %r
}

define hidden i32 @lml_proc_chdir(ptr %cwd) nounwind {
entry:
  %name = ptrtoint ptr %cwd to i64
  %rc = call i64 @lml_linux_syscall1_by_id(i32 10, i64 %name)
  %r = trunc i64 %rc to i32
  ret i32 %r
}

define hidden i32 @lml_proc_exec(ptr %exe, ptr %argv, ptr %env) nounwind {
entry:
  %p = ptrtoint ptr %exe to i64
  %a = ptrtoint ptr %argv to i64
  %e = ptrtoint ptr %env to i64
  %rc = call i64 @lml_linux_syscall3_by_id(i32 7, i64 %p, i64 %a, i64 %e)
  %r = trunc i64 %rc to i32
  ret i32 %r
}

define hidden i32 @lml_proc_waitpid(i32 %pid, ptr %status, i32 %flags) nounwind {
entry:
  %child = zext i32 %pid to i64
  %s = ptrtoint ptr %status to i64
  %options = zext i32 %flags to i64
  %rc = call i64 @lml_linux_syscall4_by_id(i32 8, i64 %child, i64 %s, i64 %options, i64 0)
  %r = trunc i64 %rc to i32
  ret i32 %r
}

define hidden void @lml_proc_terminate(i64 %child) nounwind {
entry:
  %rc = call i64 @lml_linux_sys_kill(i64 %child, i64 9)
  ret void
}

define hidden i32 @lml_proc_ready(i64 %fd) nounwind {
entry:
  %pfd = alloca { i32, i16, i16 }, align 4
  %timeout = alloca [2 x i64], align 8
  store [2 x i64] zeroinitializer, ptr %timeout, align 8
  %fd32 = trunc i64 %fd to i32
  %events = getelementptr i32, ptr %pfd, i32 1
  store i32 %fd32, ptr %pfd, align 4
  store i32 1, ptr %events, align 4
  %p = ptrtoint ptr %pfd to i64
  %t = ptrtoint ptr %timeout to i64
  %rc = call i64 @lml_linux_sys_ppoll(i64 %p, i64 1, i64 %t, i64 0, i64 0)
  %again = icmp eq i64 %rc, -4
  %r = trunc i64 %rc to i32
  %ready = select i1 %again, i32 0, i32 %r
  ret i32 %ready
}

define hidden i32 @lml_proc_poll_wait(ptr %fds, i32 %nfds) nounwind {
entry:
  %p = ptrtoint ptr %fds to i64
  %n = zext i32 %nfds to i64
  br label %wait
wait:
  %rc = call i64 @lml_linux_sys_ppoll(i64 %p, i64 %n, i64 0, i64 0, i64 8)
  %again = icmp eq i64 %rc, -4
  br i1 %again, label %wait, label %done
done:
  %r = trunc i64 %rc to i32
  ret i32 %r
}

define hidden i64 @lml_proc_pipe_chunk() nounwind memory(none) {
entry:
  ret i64 4096
}
