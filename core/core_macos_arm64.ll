; lml/core (macOS Apple Silicon / arm64 arch backend).

@s_arch_name = private unnamed_addr constant [8 x i8] c"aarch64\00", align 1
@s_macos_triple = private unnamed_addr constant [20 x i8] c"arm64-apple-macos11\00", align 1

define dso_local ptr @lml_arch_name() minsize optsize nounwind {
entry:
  ret ptr @s_arch_name
}

define dso_local ptr @lml_arch_macos_triple() minsize optsize nounwind {
entry:
  ret ptr @s_macos_triple
}
