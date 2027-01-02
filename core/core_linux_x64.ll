; lml/core (Linux x86_64 arch shim) -- Raw Linux x86_64 syscalls & arch metadata.
; Syscall table indices (shared with core_linux.ll and cli/01_os_linux.ll):
;  0:read(0), 1:write(1), 2:close(3), 3:mmap(9), 4:munmap(11), 5:mremap(25),
;  6:clone(56), 7:execve(59), 8:wait4(61), 9:getcwd(79), 10:chdir(80),
;  11:getdents64(217), 12:exit_group(231), 13:openat(257), 14:mkdirat(258),
;  15:unlinkat(263), 16:dup3(292), 17:pipe2(293), 18:renameat2(316), 19:statx(332),
;  20:fchmod(91), 21:readlinkat(267), 22:geteuid(107), 23:lseek(8),
;  24:mprotect(10), 25:sched_yield(24), 26:futex(202), 27:sched_getaffinity(204),
;  28:clock_gettime(228), 29:nanosleep(35)
;  30:madvise, 31:socket, 32:setsockopt, 33:connect, 34:sendto

@s_arch_x64 = private unnamed_addr constant [7 x i8] c"x86_64\00", align 1
@s_triple_lx64 = private unnamed_addr constant [25 x i8] c"x86_64-unknown-linux-gnu\00", align 1

@g_sys_nrs = private unnamed_addr constant [35 x i64] [
  i64 0, i64 1, i64 3, i64 9, i64 11, i64 25,
  i64 56, i64 59, i64 61, i64 79, i64 80,
  i64 217, i64 231, i64 257, i64 258,
  i64 263, i64 292, i64 293, i64 316, i64 332,
  i64 91, i64 267, i64 107, i64 8,
  i64 10, i64 24, i64 202, i64 204,
  i64 228, i64 35,
  i64 28, i64 41, i64 54, i64 42, i64 44
], align 8

; API: Borrow a static NUL-terminated CPU name for this build, not a runtime CPU model string.
define dso_local ptr @lml_arch_name() nounwind memory(none) {
entry:
  ret ptr @s_arch_x64
}

; API: Borrow this backend’s static target triple. Do not free it or assume that it describes a cross-compilation target.
define dso_local ptr @lml_arch_linux_triple() nounwind memory(none) {
entry:
  ret ptr @s_triple_lx64
}

; API: Return the current Linux target's O_DIRECTORY bit; this flag differs by architecture.
define dso_local i32 @lml_sys_o_directory() nounwind memory(none) {
entry:
  ret i32 65536 ; 0200000 on x86_64
}

; API: Issue a spin-loop hint. Not a memory barrier, mutex or scheduling guarantee.
define dso_local void @lml_cpu_relax() nounwind {
entry:
  call void asm sideeffect "pause", ""()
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
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},~{rcx},~{r11},~{memory}"(i64 %nr, i64 %a1)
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
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},~{rcx},~{r11},~{memory}"(i64 %nr, i64 %a1, i64 %a2)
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
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},{rdx},~{rcx},~{r11},~{memory}"(i64 %nr, i64 %a1, i64 %a2, i64 %a3)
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
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},{rdx},{r10},~{rcx},~{r11},~{memory}"(i64 %nr, i64 %a1, i64 %a2, i64 %a3, i64 %a4)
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
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},{rdx},{r10},{r8},~{rcx},~{r11},~{memory}"(i64 %nr, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5)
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
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},{rdx},{r10},{r8},{r9},~{rcx},~{r11},~{memory}"(i64 %nr, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6)
  ret i64 %r
enosys:
  ret i64 -38
}

; API: Return the current process ID. Operating systems can reuse IDs after a process exits.
define dso_local i32 @lml_os_pid() nounwind {
entry:
  ; __NR_getpid = 39 on x86_64
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},~{rcx},~{r11},~{memory}"(i64 39)
  %p = trunc i64 %r to i32
  ret i32 %p
}

define hidden i64 @lml_linux_sys_ppoll(i64 %fds, i64 %nfds, i64 %tmo, i64 %sigmask, i64 %sigsetsize) nounwind {
entry:
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},{rdx},{r10},{r8},~{rcx},~{r11},~{memory}"(i64 271, i64 %fds, i64 %nfds, i64 %tmo, i64 %sigmask, i64 %sigsetsize)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_getsockopt(i64 %fd, i64 %level, i64 %optname, i64 %optval, i64 %optlen_ptr) nounwind {
entry:
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},{rdx},{r10},{r8},~{rcx},~{r11},~{memory}"(i64 55, i64 %fd, i64 %level, i64 %optname, i64 %optval, i64 %optlen_ptr)
  ret i64 %r
}

define hidden i64 @lml_linux_sys_getrandom(ptr %buf, i64 %len, i64 %flags) nounwind {
entry:
  ; __NR_getrandom = 318 on x86_64
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},{rdx},~{rcx},~{r11},~{memory}"(i64 318, ptr %buf, i64 %len, i64 %flags)
  ret i64 %r
}
