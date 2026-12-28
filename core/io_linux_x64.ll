; Linux x64 -- direct I/O syscalls.
; Syscall numbers (arch/x86/entry/syscalls/syscall_64.tbl):
;   bind=49, listen=50, accept4=288, getsockname=51, recvfrom=45, ppoll=271, fcntl=72, kill=62

define hidden i64 @lml_linux_sys_bind(i64 %fd, i64 %addr, i64 %addrlen) nounwind {
entry:
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},{rdx},~{rcx},~{r11},~{memory}"(i64 49, i64 %fd, i64 %addr, i64 %addrlen)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_listen(i64 %fd, i64 %backlog) nounwind {
entry:
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},~{rcx},~{r11},~{memory}"(i64 50, i64 %fd, i64 %backlog)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_accept4(i64 %fd, i64 %addr, i64 %addrlen_ptr, i64 %flags) nounwind {
entry:
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},{rdx},{r10},~{rcx},~{r11},~{memory}"(i64 288, i64 %fd, i64 %addr, i64 %addrlen_ptr, i64 %flags)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_getsockname(i64 %fd, i64 %addr, i64 %addrlen_ptr) nounwind {
entry:
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},{rdx},~{rcx},~{r11},~{memory}"(i64 51, i64 %fd, i64 %addr, i64 %addrlen_ptr)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_recvfrom(i64 %fd, i64 %buf, i64 %len, i64 %flags, i64 %src_addr, i64 %addrlen_ptr) nounwind {
entry:
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},{rdx},{r10},{r8},{r9},~{rcx},~{r11},~{memory}"(i64 45, i64 %fd, i64 %buf, i64 %len, i64 %flags, i64 %src_addr, i64 %addrlen_ptr)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_ppoll(i64 %fds, i64 %nfds, i64 %tmo, i64 %sigmask, i64 %sigsetsize) nounwind {
entry:
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},{rdx},{r10},{r8},~{rcx},~{r11},~{memory}"(i64 271, i64 %fds, i64 %nfds, i64 %tmo, i64 %sigmask, i64 %sigsetsize)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_fcntl(i64 %fd, i64 %cmd, i64 %arg) nounwind {
entry:
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},{rdx},~{rcx},~{r11},~{memory}"(i64 72, i64 %fd, i64 %cmd, i64 %arg)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_kill(i64 %pid, i64 %signal) nounwind {
entry:
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},~{rcx},~{r11},~{memory}"(i64 62, i64 %pid, i64 %signal)
  ret i64 %r
}

; Signal syscalls use the kernel's 8-byte sigset on both architectures.
define hidden i64 @lml_pipe_sigmask(i64 %how, ptr %set, ptr %old) nounwind {
entry:
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},{rdx},{r10},~{rcx},~{r11},~{memory}"(i64 14, i64 %how, ptr %set, ptr %old, i64 8)
  ret i64 %r
}

define hidden i64 @lml_pipe_pending(ptr %set) nounwind {
entry:
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},~{rcx},~{r11},~{memory}"(i64 127, ptr %set, i64 8)
  ret i64 %r
}

define hidden i64 @lml_pipe_consume(ptr %set, ptr %timeout) nounwind {
entry:
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},{rdx},{r10},~{rcx},~{r11},~{memory}"(i64 128, ptr %set, ptr null, ptr %timeout, i64 8)
  ret i64 %r
}
