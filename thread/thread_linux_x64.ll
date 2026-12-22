; lml/thread (Linux x86_64 arch shim) -- Raw clone() thread trampoline
; with 16-byte SysV ABI stack alignment.

; i64 @lml_x64_clone_thread(i64 flags, ptr stack_top, ptr ptid, ptr ctid, ptr fn, ptr arg)
; SysV regs: rdi=flags, rsi=stack_top (16B aligned), rdx=ptid, rcx=ctid, r8=fn, r9=arg.
; Linux clone syscall: rax=56, rdi=flags, rsi=child_stack, rdx=ptid, r10=ctid, r8=tls(0).
module asm ".text"
module asm ".globl lml_x64_clone_thread"
module asm ".type lml_x64_clone_thread, @function"
module asm "lml_x64_clone_thread:"
module asm "  subq $16, %rsi"
module asm "  movq %r8, 0(%rsi)"
module asm "  movq %r9, 8(%rsi)"
module asm "  movq %rcx, %r10"
module asm "  xorq %r8, %r8"
module asm "  movq $56, %rax"
module asm "  syscall"
module asm "  testq %rax, %rax"
module asm "  jnz 1f"
module asm "  popq %rax"
module asm "  popq %rdi"
module asm "  xorl %ebp, %ebp"
module asm "  callq *%rax"
module asm "  movq $60, %rax"
module asm "  xorq %rdi, %rdi"
module asm "  syscall"
module asm "  ud2"
module asm "1:"
module asm "  ret"

declare i64 @lml_x64_clone_thread(i64, ptr, ptr, ptr, ptr, ptr)

; Linux x86_64 gettid() syscall (nr=186) for identifying thread-pool callers.
; API: Return the kernel thread ID, not a process handle or worker index.
define dso_local i32 @lml_x64_gettid() nounwind {
entry:
  %r = call i64 asm sideeffect "syscall", "={rax},{rax},~{rcx},~{r11},~{memory}"(i64 186)
  %t = trunc i64 %r to i32
  ret i32 %t
}

; API: Spawn a Linux clone() thread on a new stack via architecture trampoline.
define hidden i64 @lml_linux_clone_thread(i64 %flags, ptr %stack_top, ptr %ptid, ptr %ctid, ptr %fn, ptr %arg) nounwind {
entry:
  %r = call i64 @lml_x64_clone_thread(i64 %flags, ptr %stack_top, ptr %ptid, ptr %ctid, ptr %fn, ptr %arg)
  ret i64 %r
}

; API: Return the calling thread's OS thread identifier as an i64, not a pool worker index.
define dso_local i64 @lml_thread_current_id() nounwind {
entry:
  %t = call i32 @lml_x64_gettid()
  %t64 = zext i32 %t to i64
  ret i64 %t64
}
