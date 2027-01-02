; lml/core (Linux aarch64 arch shim) -- Raw Linux aarch64 syscalls & arch metadata.
; Syscall table indices (asm-generic/unistd.h):
;  0:read(63), 1:write(64), 2:close(57), 3:mmap(222), 4:munmap(215), 5:mremap(216),
;  6:clone(220), 7:execve(221), 8:wait4(260), 9:getcwd(17), 10:chdir(49),
;  11:getdents64(61), 12:exit_group(94), 13:openat(56), 14:mkdirat(34),
;  15:unlinkat(35), 16:dup3(24), 17:pipe2(59), 18:renameat2(276), 19:statx(291),
;  20:fchmod(52), 21:readlinkat(78), 22:geteuid(175), 23:lseek(62),
;  24:mprotect(226), 25:sched_yield(124), 26:futex(98), 27:sched_getaffinity(123),
;  28:clock_gettime(113), 29:nanosleep(101)
;  30:madvise, 31:socket, 32:setsockopt, 33:connect, 34:sendto

@s_arch_arm64 = private unnamed_addr constant [8 x i8] c"aarch64\00", align 1
@s_triple_larm64 = private unnamed_addr constant [26 x i8] c"aarch64-unknown-linux-gnu\00", align 1

@g_sys_nrs = private unnamed_addr constant [35 x i64] [
  i64 63, i64 64, i64 57, i64 222, i64 215, i64 216,
  i64 220, i64 221, i64 260, i64 17, i64 49,
  i64 61, i64 94, i64 56, i64 34,
  i64 35, i64 24, i64 59, i64 276, i64 291,
  i64 52, i64 78, i64 175, i64 62,
  i64 226, i64 124, i64 98, i64 123,
  i64 113, i64 101,
  i64 233, i64 198, i64 208, i64 203, i64 206
], align 8

; API: Borrow a static NUL-terminated CPU name for this build, not a runtime CPU model string.
define dso_local ptr @lml_arch_name() nounwind memory(none) {
entry:
  ret ptr @s_arch_arm64
}

; API: Borrow this backend’s static target triple. Do not free it or assume that it describes a cross-compilation target.
define dso_local ptr @lml_arch_linux_triple() nounwind memory(none) {
entry:
  ret ptr @s_triple_larm64
}

; API: Return the current Linux target's O_DIRECTORY bit; this flag differs by architecture.
define dso_local i32 @lml_sys_o_directory() nounwind memory(none) {
entry:
  ret i32 16384 ; 040000 on aarch64
}

; API: Issue a spin-loop hint. Not a memory barrier, mutex or scheduling guarantee.
define dso_local void @lml_cpu_relax() nounwind {
entry:
  call void asm sideeffect "yield", ""()
  ret void
}

; API: Dispatch an LML table ID (not a raw syscall number) with 1 machine arguments. Returns the kernel result or -ENOSYS for unknown IDs.
define dso_local i64 @lml_linux_syscall1_by_id(i32 %id, i64 %a1) nounwind {
entry:
  %ok = icmp ult i32 %id, 35
  br i1 %ok, label %do_sys, label %enosys
do_sys:
  %idx = zext i32 %id to i64
  %p = getelementptr [35 x i64], ptr @g_sys_nrs, i64 0, i64 %idx
  %nr = load i64, ptr %p, align 8
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},~{memory}"(i64 %nr, i64 %a1)
  ret i64 %r
enosys:
  ret i64 -38
}

; API: Dispatch an LML table ID (not a raw syscall number) with 2 machine arguments. Returns the kernel result or -ENOSYS for unknown IDs.
define dso_local i64 @lml_linux_syscall2_by_id(i32 %id, i64 %a1, i64 %a2) nounwind {
entry:
  %ok = icmp ult i32 %id, 35
  br i1 %ok, label %do_sys, label %enosys
do_sys:
  %idx = zext i32 %id to i64
  %p = getelementptr [35 x i64], ptr @g_sys_nrs, i64 0, i64 %idx
  %nr = load i64, ptr %p, align 8
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},~{memory}"(i64 %nr, i64 %a1, i64 %a2)
  ret i64 %r
enosys:
  ret i64 -38
}

; API: Dispatch an LML table ID (not a raw syscall number) with 3 machine arguments. Returns the kernel result or -ENOSYS for unknown IDs.
define dso_local i64 @lml_linux_syscall3_by_id(i32 %id, i64 %a1, i64 %a2, i64 %a3) nounwind {
entry:
  %ok = icmp ult i32 %id, 35
  br i1 %ok, label %do_sys, label %enosys
do_sys:
  %idx = zext i32 %id to i64
  %p = getelementptr [35 x i64], ptr @g_sys_nrs, i64 0, i64 %idx
  %nr = load i64, ptr %p, align 8
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},{x2},~{memory}"(i64 %nr, i64 %a1, i64 %a2, i64 %a3)
  ret i64 %r
enosys:
  ret i64 -38
}

; API: Dispatch an LML table ID (not a raw syscall number) with 4 machine arguments. Returns the kernel result or -ENOSYS for unknown IDs.
define dso_local i64 @lml_linux_syscall4_by_id(i32 %id, i64 %a1, i64 %a2, i64 %a3, i64 %a4) nounwind {
entry:
  %ok = icmp ult i32 %id, 35
  br i1 %ok, label %do_sys, label %enosys
do_sys:
  %idx = zext i32 %id to i64
  %p = getelementptr [35 x i64], ptr @g_sys_nrs, i64 0, i64 %idx
  %nr = load i64, ptr %p, align 8
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},{x2},{x3},~{memory}"(i64 %nr, i64 %a1, i64 %a2, i64 %a3, i64 %a4)
  ret i64 %r
enosys:
  ret i64 -38
}

; API: Dispatch an LML table ID (not a raw syscall number) with 5 machine arguments. Returns the kernel result or -ENOSYS for unknown IDs.
define dso_local i64 @lml_linux_syscall5_by_id(i32 %id, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5) nounwind {
entry:
  ; clone with a new child stack cannot return through this frame.
  ; Use an architecture-specific trampoline. Fork-like clone keeps a2 zero.
  %clone = icmp eq i32 %id, 6
  %new_stack = icmp ne i64 %a2, 0
  %unsupported = and i1 %clone, %new_stack
  br i1 %unsupported, label %einval, label %check_id
einval:
  ret i64 -22
check_id:
  %ok = icmp ult i32 %id, 35
  br i1 %ok, label %do_sys, label %enosys
do_sys:
  %idx = zext i32 %id to i64
  %p = getelementptr [35 x i64], ptr @g_sys_nrs, i64 0, i64 %idx
  %nr = load i64, ptr %p, align 8
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},{x2},{x3},{x4},~{memory}"(i64 %nr, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5)
  ret i64 %r
enosys:
  ret i64 -38
}

; API: Dispatch an LML table ID (not a raw syscall number) with 6 machine arguments. Returns the kernel result or -ENOSYS for unknown IDs.
define dso_local i64 @lml_linux_syscall6_by_id(i32 %id, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6) nounwind {
entry:
  ; clone with a new child stack cannot return through this frame.
  ; Use an architecture-specific trampoline. Fork-like clone keeps a2 zero.
  %clone = icmp eq i32 %id, 6
  %new_stack = icmp ne i64 %a2, 0
  %unsupported = and i1 %clone, %new_stack
  br i1 %unsupported, label %einval, label %check_id
einval:
  ret i64 -22
check_id:
  %ok = icmp ult i32 %id, 35
  br i1 %ok, label %do_sys, label %enosys
do_sys:
  %idx = zext i32 %id to i64
  %p = getelementptr [35 x i64], ptr @g_sys_nrs, i64 0, i64 %idx
  %nr = load i64, ptr %p, align 8
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},{x2},{x3},{x4},{x5},~{memory}"(i64 %nr, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6)
  ret i64 %r
enosys:
  ret i64 -38
}

; API: Return the current process ID. Operating systems can reuse IDs after a process exits.
define dso_local i32 @lml_os_pid() nounwind {
entry:
  ; __NR_getpid = 172 on aarch64
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},~{memory}"(i64 172)
  %p = trunc i64 %r to i32
  ret i32 %p
}

define hidden i64 @lml_linux_sys_ppoll(i64 %fds, i64 %nfds, i64 %tmo, i64 %sigmask, i64 %sigsetsize) nounwind {
entry:
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},{x2},{x3},{x4},~{memory}"(i64 73, i64 %fds, i64 %nfds, i64 %tmo, i64 %sigmask, i64 %sigsetsize)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_getsockopt(i64 %fd, i64 %level, i64 %optname, i64 %optval, i64 %optlen_ptr) nounwind {
entry:
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},{x2},{x3},{x4},~{memory}"(i64 209, i64 %fd, i64 %level, i64 %optname, i64 %optval, i64 %optlen_ptr)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_getrandom(ptr %buf, i64 %len, i64 %flags) nounwind {
entry:
  ; __NR_getrandom = 278 on aarch64
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},{x0},{x1},{x2},~{memory}"(i64 278, ptr %buf, i64 %len, i64 %flags)
  ret i64 %r
}
