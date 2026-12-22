; lml/core (Windows ARM64 arch backend) -- AArch64 __chkstk stack probe
; (x15 = 16-byte unit count; preserves sp and x15) and arch identity helpers.

@s_arch_name = private unnamed_addr constant [8 x i8] c"aarch64\00", align 1
@s_win_triple = private unnamed_addr constant [24 x i8] c"aarch64-pc-windows-msvc\00", align 1

; Standard Windows ARM64 stack probe (__chkstk) for stack frames >= 4 KB
module asm ".text"
module asm ".globl __chkstk"
module asm ".p2align 2"
module asm "__chkstk:"
; Count 16-byte units to avoid overflow even before conversion to bytes.
module asm "  cbz x15, .Llml_chkstk_done"
module asm "  mov x16, x15"
module asm "  mov x17, sp"
module asm ".Llml_chkstk_loop:"
module asm "  cmp x16, #256"
module asm "  b.ls .Llml_chkstk_tail"
module asm "  sub x16, x16, #256"
module asm "  sub x17, x17, #4096"
module asm "  ldr xzr, [x17]"
module asm "  b .Llml_chkstk_loop"
module asm ".Llml_chkstk_tail:"
module asm "  sub x17, x17, x16, lsl #4"
module asm "  ldr xzr, [x17]"
module asm ".Llml_chkstk_done:"
module asm "  ret"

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
  call void asm sideeffect "yield", ""()
  ret void
}
