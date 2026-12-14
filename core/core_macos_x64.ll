; lml/core (macOS Intel / x86_64 arch backend).

declare i32 @"stat$INODE64"(ptr, ptr)
declare i32 @"fstat$INODE64"(i32, ptr)
declare ptr @"opendir$INODE64"(ptr)
declare ptr @"readdir$INODE64"(ptr)

@s_arch_name = private unnamed_addr constant [7 x i8] c"x86_64\00", align 1
@s_macos_triple = private unnamed_addr constant [21 x i8] c"x86_64-apple-macos11\00", align 1

define dso_local ptr @lml_arch_name() minsize optsize nounwind memory(none) {
entry:
  ret ptr @s_arch_name
}

define dso_local ptr @lml_arch_macos_triple() minsize optsize nounwind memory(none) {
entry:
  ret ptr @s_macos_triple
}

; Arch-uniform 64-bit inode stat/fstat (st_mode u16 @ 4, st_size i64 @ 96).
define dso_local i32 @lml_macos_stat(ptr %path, ptr %st64) minsize optsize nounwind {
entry:
  %r = call i32 @"stat$INODE64"(ptr %path, ptr %st64)
  ret i32 %r
}

define dso_local i32 @lml_macos_fstat(i32 %fd, ptr %st64) nounwind {
entry:
  %r = call i32 @"fstat$INODE64"(i32 %fd, ptr %st64)
  ret i32 %r
}

; Arch-uniform 64-bit inode opendir/readdir (d_type u8 @ 20, d_name @ 21).
define dso_local ptr @lml_macos_opendir(ptr %path) nounwind {
entry:
  %r = call ptr @"opendir$INODE64"(ptr %path)
  ret ptr %r
}

define dso_local ptr @lml_macos_readdir(ptr %dirp) nounwind {
entry:
  %r = call ptr @"readdir$INODE64"(ptr %dirp)
  ret ptr %r
}
