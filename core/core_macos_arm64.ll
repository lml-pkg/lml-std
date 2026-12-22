; lml/core (macOS Apple Silicon / arm64 arch backend).

declare i32 @stat(ptr, ptr)
declare i32 @fstat(i32, ptr)
declare ptr @opendir(ptr)
declare ptr @readdir(ptr)

@s_arch_name = private unnamed_addr constant [8 x i8] c"aarch64\00", align 1
@s_macos_triple = private unnamed_addr constant [20 x i8] c"arm64-apple-macos11\00", align 1

; API: Borrow a static NUL-terminated CPU name for this build, not a runtime CPU model string.
define dso_local ptr @lml_arch_name() nounwind memory(none) {
entry:
  ret ptr @s_arch_name
}

; API: Borrow this backend’s static target triple. Do not free it or assume that it describes a cross-compilation target.
define dso_local ptr @lml_arch_macos_triple() nounwind memory(none) {
entry:
  ret ptr @s_macos_triple
}

; API: Issue a spin-loop hint. Not a memory barrier, mutex or scheduling guarantee.
define dso_local void @lml_cpu_relax() nounwind {
entry:
  call void asm sideeffect "yield", ""()
  ret void
}

; Arch-uniform 64-bit inode stat/fstat (st_mode u16 @ 4, st_size i64 @ 96).
; API: Query path metadata using the Darwin stat ABI. Supply writable native storage and check for return 0.
define dso_local i32 @lml_macos_stat(ptr %path, ptr %st64) nounwind {
entry:
  %r = call i32 @stat(ptr %path, ptr %st64)
  ret i32 %r
}

; API: Query descriptor metadata into native Darwin stat storage. Return 0 on success, without closing the descriptor.
define dso_local i32 @lml_macos_fstat(i32 %fd, ptr %st64) nounwind {
entry:
  %r = call i32 @fstat(i32 %fd, ptr %st64)
  ret i32 %r
}

; Arch-uniform 64-bit inode opendir/readdir (d_type u8 @ 20, d_name @ 21).
; API: Open a Darwin directory stream. On success call closedir after enumeration; null means failure.
define dso_local ptr @lml_macos_opendir(ptr %path) nounwind {
entry:
  %r = call ptr @opendir(ptr %path)
  ret ptr %r
}

; API: Borrow the next directory entry until the next read or close; null signals end or error.
define dso_local ptr @lml_macos_readdir(ptr %dirp) nounwind {
entry:
  %r = call ptr @readdir(ptr %dirp)
  ret ptr %r
}
