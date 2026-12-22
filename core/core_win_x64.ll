; lml/core (Windows x86_64 arch backend) -- x64 __chkstk stack probe and
; architecture identity helpers.

@s_arch_name = private unnamed_addr constant [7 x i8] c"x86_64\00", align 1
@s_win_triple = private unnamed_addr constant [23 x i8] c"x86_64-pc-windows-msvc\00", align 1

; Standard Win64 x86_64 stack probe (__chkstk) for stack frames >= 4 KB
module asm ".text"
module asm ".globl __chkstk"
module asm "__chkstk:"
module asm "  pushq %rcx"
module asm "  pushq %rax"
module asm "  cmpq $0x1000, %rax"
module asm "  leaq 24(%rsp), %rcx"
module asm "  jb .Llml_chkstk_done"
module asm ".Llml_chkstk_loop:"
module asm "  subq $0x1000, %rcx"
module asm "  testq %rcx, (%rcx)"
module asm "  subq $0x1000, %rax"
module asm "  cmpq $0x1000, %rax"
module asm "  ja .Llml_chkstk_loop"
module asm ".Llml_chkstk_done:"
module asm "  subq %rax, %rcx"
module asm "  testq %rcx, (%rcx)"
module asm "  popq %rax"
module asm "  popq %rcx"
module asm "  retq"

; API: Borrow a static NUL-terminated CPU name for this build, not a runtime CPU model string.
define dso_local ptr @lml_arch_name() nounwind memory(none) {
entry:
  ret ptr @s_arch_name
}

; API: Borrow this backend’s static target triple. Do not free it or assume that it describes a cross-compilation target.
define dso_local ptr @lml_arch_win_triple() nounwind memory(none) {
entry:
  ret ptr @s_win_triple
}

; API: Issue a spin-loop hint. Not a memory barrier, mutex or scheduling guarantee.
define dso_local void @lml_cpu_relax() nounwind {
entry:
  call void asm sideeffect "pause", ""()
  ret void
}
