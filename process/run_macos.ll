; Darwin command primitives. Normalize libSystem failures to negative errno.
declare ptr @__error()
declare i32 @fcntl(i32, i32, ...)
declare i32 @pipe(ptr)
declare i32 @fork()
declare i32 @dup2(i32, i32)
declare i32 @open(ptr, i32, ...)
declare i32 @chdir(ptr)
declare i32 @execve(ptr, ptr, ptr)
declare i32 @waitpid(i32, ptr, i32)
declare i32 @kill(i32, i32)
declare i32 @poll(ptr, i32, i32)
@dev_null = private unnamed_addr constant [10 x i8] c"/dev/null\00", align 1

define internal i32 @checked(i32 %rc) nounwind {
entry:
  %failed = icmp eq i32 %rc, -1
  br i1 %failed, label %error, label %ok
error:
  %p = call ptr @__error()
  %n = load i32, ptr %p, align 4
  %neg = sub i32 0, %n
  ret i32 %neg
ok:
  ret i32 %rc
}

; The caller owns all live pipe slots, including on a partial fcntl failure.
define hidden i32 @lml_proc_pipe(ptr %fds) nounwind {
entry:
  %rc = call i32 @pipe(ptr %fds)
  %ok = icmp eq i32 %rc, 0
  br i1 %ok, label %read_end, label %error
read_end:
  %r = load i32, ptr %fds, align 4
  %a = call i32 (i32, i32, ...) @fcntl(i32 %r, i32 2, i32 1)
  %good = icmp eq i32 %a, 0
  br i1 %good, label %write_end, label %error
write_end:
  %wp = getelementptr i32, ptr %fds, i32 1
  %w = load i32, ptr %wp, align 4
  %b = call i32 (i32, i32, ...) @fcntl(i32 %w, i32 2, i32 1)
  %status = call i32 @checked(i32 %b)
  ret i32 %status
error:
  %code = call i32 @checked(i32 -1)
  ret i32 %code
}

define hidden i32 @lml_proc_fork() nounwind {
entry:
  %rc = call i32 @fork()
  %r = call i32 @checked(i32 %rc)
  ret i32 %r
}

define hidden i32 @lml_proc_dup(i32 %from, i32 %to) nounwind {
entry:
  %same = icmp eq i32 %from, %to
  br i1 %same, label %clear, label %dup
clear:
  %flags = call i32 (i32, i32, ...) @fcntl(i32 %from, i32 2, i32 0)
  br label %end
dup:
  %copy = call i32 @dup2(i32 %from, i32 %to)
  br label %end
end:
  %rc = phi i32 [ %flags, %clear ], [ %copy, %dup ]
  %r = call i32 @checked(i32 %rc)
  ret i32 %r
}

define hidden i32 @lml_proc_null() nounwind {
entry:
  %rc = call i32 (ptr, i32, ...) @open(ptr @dev_null, i32 16777217)
  %r = call i32 @checked(i32 %rc)
  ret i32 %r
}

define hidden i32 @lml_proc_chdir(ptr %cwd) nounwind {
entry:
  %rc = call i32 @chdir(ptr %cwd)
  %r = call i32 @checked(i32 %rc)
  ret i32 %r
}

define hidden i32 @lml_proc_exec(ptr %exe, ptr %argv, ptr %env) nounwind {
entry:
  %rc = call i32 @execve(ptr %exe, ptr %argv, ptr %env)
  %r = call i32 @checked(i32 %rc)
  ret i32 %r
}

define hidden i32 @lml_proc_waitpid(i32 %pid, ptr %status, i32 %flags) nounwind {
entry:
  %rc = call i32 @waitpid(i32 %pid, ptr %status, i32 %flags)
  %r = call i32 @checked(i32 %rc)
  ret i32 %r
}

define hidden void @lml_proc_terminate(i64 %child) nounwind {
entry:
  %pid = trunc i64 %child to i32
  %rc = call i32 @kill(i32 %pid, i32 9)
  ret void
}

define hidden i32 @lml_proc_ready(i64 %fd) nounwind {
entry:
  %pfd = alloca { i32, i16, i16 }, align 4
  %fd32 = trunc i64 %fd to i32
  %events = getelementptr i32, ptr %pfd, i32 1
  store i32 %fd32, ptr %pfd, align 4
  store i32 1, ptr %events, align 4
  %rc = call i32 @poll(ptr %pfd, i32 1, i32 0)
  %r = call i32 @checked(i32 %rc)
  %again = icmp eq i32 %r, -4
  %ready = select i1 %again, i32 0, i32 %r
  ret i32 %ready
}

define hidden i32 @lml_proc_poll_wait(ptr %fds, i32 %nfds) nounwind {
entry:
  br label %wait
wait:
  %rc = call i32 @poll(ptr %fds, i32 %nfds, i32 -1)
  %r = call i32 @checked(i32 %rc)
  %again = icmp eq i32 %r, -4
  br i1 %again, label %wait, label %done
done:
  ret i32 %r
}

define hidden i64 @lml_proc_pipe_chunk() nounwind memory(none) {
entry:
  ret i64 512
}
