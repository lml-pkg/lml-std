; lml/thread (Linux aarch64 arch shim) -- Raw clone() thread trampoline
; with CONFIG_CLONE_BACKWARDS register order and 16-byte AAPCS64 stack alignment.

; i64 @lml_linux_clone_thread(i64 flags, ptr stack_top, ptr ptid, ptr ctid, ptr fn, ptr arg)
; AAPCS64 regs: x0=flags, x1=stack_top (16B aligned), x2=ptid, x3=ctid, x4=fn, x5=arg.
; Linux aarch64 clone syscall: x8=220, x0=flags, x1=child_stack, x2=ptid, x3=tls(0), x4=ctid.
module asm ".text"
module asm ".globl lml_linux_clone_thread"
module asm ".hidden lml_linux_clone_thread"
module asm ".type lml_linux_clone_thread, @function"
module asm ".p2align 2"
module asm "lml_linux_clone_thread:"
module asm "  sub x1, x1, #16"
module asm "  stp x4, x5, [x1]"
module asm "  mov x4, x3"
module asm "  mov x3, #0"
module asm "  mov x8, #220"
module asm "  svc #0"
module asm "  cbnz x0, 1f"
module asm "  ldp x9, x0, [sp], #16"
module asm "  mov x29, #0"
module asm "  mov x30, #0"
module asm "  blr x9"
module asm "  mov x0, #0"
module asm "  mov x8, #93"
module asm "  svc #0"
module asm "  brk #0"
module asm "1:"
module asm "  ret"

; Linux aarch64 gettid() syscall (nr=178) for identifying thread-pool callers.
; API: Return the calling thread's OS thread identifier as an i64, not a pool worker index.
define dso_local i64 @lml_thread_current_id() nounwind {
entry:
  %r = call i64 asm sideeffect "svc #0", "={x0},{x8},~{memory}"(i64 178)
  ret i64 %r
}
