; tests/test_linux_arm64.ll -- Linux aarch64 _start for lml-std test runner.

declare void @std_linux_start(i64, ptr, ptr)
declare void @test_thread_common()

module asm ".text"
module asm ".globl _start"
module asm "_start:"
module asm "  ldr x0, [sp]"
module asm "  add x1, sp, #8"
module asm "  add x2, x1, x0, lsl #3"
module asm "  add x2, x2, #8"
module asm "  mov x29, #0"
module asm "  mov x30, #0"
module asm "  bl std_linux_start"
module asm "  brk #0"

define dso_local void @test_linux_arch_extra() nounwind {
entry:
  call void @test_thread_common()
  ret void
}
