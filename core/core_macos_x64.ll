; lml/core (macOS Intel / x86_64 arch backend).

@s_arch_name = private unnamed_addr constant [7 x i8] c"x86_64\00", align 1
@s_macos_triple = private unnamed_addr constant [21 x i8] c"x86_64-apple-macos11\00", align 1

define dso_local ptr @lml_arch_name() minsize optsize nounwind {
entry:
  ret ptr @s_arch_name
}

define dso_local ptr @lml_arch_macos_triple() minsize optsize nounwind {
entry:
  ret ptr @s_macos_triple
}
