; lml/core (macOS Apple Silicon / arm64 arch backend).

declare i32 @stat(ptr, ptr)

@s_arch_name = private unnamed_addr constant [8 x i8] c"aarch64\00", align 1
@s_macos_triple = private unnamed_addr constant [20 x i8] c"arm64-apple-macos11\00", align 1

define dso_local ptr @lml_arch_name() minsize optsize nounwind memory(none) {
entry:
  ret ptr @s_arch_name
}

define dso_local ptr @lml_arch_macos_triple() minsize optsize nounwind memory(none) {
entry:
  ret ptr @s_macos_triple
}

; Arch-uniform 64-bit inode stat (st_mode u16 at offset 4).
define dso_local i32 @lml_macos_stat(ptr %path, ptr %st64) minsize optsize nounwind {
entry:
  %r = call i32 @stat(ptr %path, ptr %st64)
  ret i32 %r
}
