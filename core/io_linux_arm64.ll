; Linux arm64 -- direct I/O syscalls.
; Syscall numbers (include/uapi/asm-generic/unistd.h):
;   bind=200, listen=201, accept4=242, getsockname=204, recvfrom=207, ppoll=73, fcntl=25, kill=129

define hidden i64 @lml_linux_sys_bind(i64 %fd, i64 %addr, i64 %addrlen) nounwind {
entry:
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},{x2},~{memory}"(i64 200, i64 %fd, i64 %addr, i64 %addrlen)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_listen(i64 %fd, i64 %backlog) nounwind {
entry:
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},~{memory}"(i64 201, i64 %fd, i64 %backlog)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_accept4(i64 %fd, i64 %addr, i64 %addrlen_ptr, i64 %flags) nounwind {
entry:
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},{x2},{x3},~{memory}"(i64 242, i64 %fd, i64 %addr, i64 %addrlen_ptr, i64 %flags)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_getsockname(i64 %fd, i64 %addr, i64 %addrlen_ptr) nounwind {
entry:
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},{x2},~{memory}"(i64 204, i64 %fd, i64 %addr, i64 %addrlen_ptr)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_recvfrom(i64 %fd, i64 %buf, i64 %len, i64 %flags, i64 %src_addr, i64 %addrlen_ptr) nounwind {
entry:
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},{x2},{x3},{x4},{x5},~{memory}"(i64 207, i64 %fd, i64 %buf, i64 %len, i64 %flags, i64 %src_addr, i64 %addrlen_ptr)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_ppoll(i64 %fds, i64 %nfds, i64 %tmo, i64 %sigmask, i64 %sigsetsize) nounwind {
entry:
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},{x2},{x3},{x4},~{memory}"(i64 73, i64 %fds, i64 %nfds, i64 %tmo, i64 %sigmask, i64 %sigsetsize)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_fcntl(i64 %fd, i64 %cmd, i64 %arg) nounwind {
entry:
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},{x2},~{memory}"(i64 25, i64 %fd, i64 %cmd, i64 %arg)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_kill(i64 %pid, i64 %signal) nounwind {
entry:
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},~{memory}"(i64 129, i64 %pid, i64 %signal)
  ret i64 %r
}

; Signal syscalls use the kernel's 8-byte sigset on both architectures.
define hidden i64 @lml_pipe_sigmask(i64 %how, ptr %set, ptr %old) nounwind {
entry:
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},{x2},{x3},~{memory}"(i64 135, i64 %how, ptr %set, ptr %old, i64 8)
  ret i64 %r
}

define hidden i64 @lml_pipe_pending(ptr %set) nounwind {
entry:
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},~{memory}"(i64 136, ptr %set, i64 8)
  ret i64 %r
}

define hidden i64 @lml_pipe_consume(ptr %set, ptr %timeout) nounwind {
entry:
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},{x2},{x3},~{memory}"(i64 137, ptr %set, ptr null, ptr %timeout, i64 8)
  ret i64 %r
}
