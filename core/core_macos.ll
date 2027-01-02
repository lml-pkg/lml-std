; lml/core (macOS arch-independent backend) -- libSystem runtime:
; startup argc/argv/envp storage, calloc/realloc/free heap allocators,
; stdout/stderr write (EINTR-safe) and _exit.

declare ptr @malloc(i64)
declare ptr @calloc(i64, i64)
declare ptr @realloc(ptr, i64)
declare void @free(ptr)
declare i64 @write(i32, ptr, i64)
declare void @_exit(i32)
declare ptr @__error()

; Startup argc / argv / envp captured from main
@g_lml_argc = internal global i32 0, align 4
@g_lml_argv = internal global ptr null, align 8
@g_lml_envp = internal global ptr null, align 8

; API: Record startup arguments and environment before use. Keep the original storage alive for the process; do not race readers.
define dso_local void @lml_macos_save_startup(i32 %argc, ptr %argv, ptr %envp) nounwind {
entry:
  store i32 %argc, ptr @g_lml_argc, align 4
  store ptr %argv, ptr @g_lml_argv, align 8
  store ptr %envp, ptr @g_lml_envp, align 8
  ret void
}

; API: Return the saved process argument count. Initialize startup state first.
define dso_local i32 @lml_os_argc() nounwind memory(read) {
entry:
  %v = load i32, ptr @g_lml_argc, align 4
  ret i32 %v
}

; API: Borrow the saved process argument vector, valid for the startup storage lifetime; do not free it.
define dso_local ptr @lml_os_argv() nounwind memory(read) {
entry:
  %v = load ptr, ptr @g_lml_argv, align 8
  ret ptr %v
}

; API: Borrow the startup environment vector. Do not free entries or assume later environment edits are reflected.
define dso_local ptr @lml_os_envp() nounwind memory(read) {
entry:
  %v = load ptr, ptr @g_lml_envp, align 8
  ret ptr %v
}

; ============================================================================
; Heap Allocators (libSystem.B.dylib)
; ============================================================================

; API: Allocate a byte region or return null. Initialize before reading; release with `lml_free`.
define dso_local ptr @lml_alloc(i64 %bytes) nounwind {
entry:
  %is_z = icmp eq i64 %bytes, 0
  %sz = select i1 %is_z, i64 1, i64 %bytes
  %p = call ptr @malloc(i64 %sz)
  ret ptr %p
}

; API: Allocate zeroed bytes or return null. Release successful results with `lml_free`.
define dso_local ptr @lml_alloc_zero(i64 %bytes) nounwind {
entry:
  %is_z = icmp eq i64 %bytes, 0
  %sz = select i1 %is_z, i64 1, i64 %bytes
  %p = call ptr @calloc(i64 1, i64 %sz)
  ret ptr %p
}

; API: Resize a core allocation. On successful growth use the new pointer; retain the old one until success for nonzero sizes.
define dso_local ptr @lml_realloc(ptr %old, i64 %bytes) nounwind {
entry:
  %is_null = icmp eq ptr %old, null
  br i1 %is_null, label %fresh, label %grow
fresh:
  %p0 = call ptr @lml_alloc_zero(i64 %bytes)
  ret ptr %p0
grow:
  %is_z = icmp eq i64 %bytes, 0
  %sz = select i1 %is_z, i64 1, i64 %bytes
  %p1 = call ptr @realloc(ptr %old, i64 %sz)
  ret ptr %p1
}

; API: Release storage from the core allocator only, once. All derived pointers become invalid.
define dso_local void @lml_free(ptr %p) nounwind {
entry:
  %is_null = icmp eq ptr %p, null
  br i1 %is_null, label %done, label %do_free
do_free:
  call void @free(ptr %p)
  br label %done
done:
  ret void
}

; ============================================================================
; Standard Output / Error & Process Exit
; ============================================================================

define internal void @lml_macos_write_fd(i32 %fd, ptr %buf, i32 %len) nounwind {
entry:
  %bad = icmp sle i32 %len, 0
  br i1 %bad, label %done, label %loop
loop:
  %off = phi i32 [ 0, %entry ], [ %off_next, %adv ], [ %off, %chk_eintr ]
  %rem = sub i32 %len, %off
  %o64 = zext i32 %off to i64
  %r64 = zext i32 %rem to i64
  %dp = getelementptr i8, ptr %buf, i64 %o64
  %n = call i64 @write(i32 %fd, ptr %dp, i64 %r64)
  %pos = icmp sgt i64 %n, 0
  br i1 %pos, label %adv, label %chk_err
chk_err:
  %neg = icmp slt i64 %n, 0
  br i1 %neg, label %chk_eintr, label %done
chk_eintr:
  %ep = call ptr @__error()
  %ev = load i32, ptr %ep, align 4
  %eintr = icmp eq i32 %ev, 4 ; EINTR = 4 on Darwin
  br i1 %eintr, label %loop, label %done
adv:
  %n32 = trunc i64 %n to i32
  %off_next = add i32 %off, %n32
  %more = icmp slt i32 %off_next, %len
  br i1 %more, label %loop, label %done
done:
  ret void
}

; API: Write the specified number of bytes to standard output without a trailing newline or NUL. No status returned.
define dso_local void @lml_stdout_write(ptr %buf, i32 %len) nounwind {
entry:
  call void @lml_macos_write_fd(i32 1, ptr %buf, i32 %len)
  ret void
}

; API: Write the specified number of bytes to standard error without a trailing newline or NUL. No status returned.
define dso_local void @lml_stderr_write(ptr %buf, i32 %len) nounwind {
entry:
  call void @lml_macos_write_fd(i32 2, ptr %buf, i32 %len)
  ret void
}

; API: Terminate the process with the supplied status. No caller cleanup runs afterwards.
define dso_local void @lml_exit(i32 %code) nounwind {
entry:
  call void @_exit(i32 %code)
  unreachable
}

; Transparent hugepage advice is optional.
; API: Best-effort large-page hint for a live region. Does not transfer ownership or promise a page size.
define dso_local void @lml_advise_hugepage(ptr captures(none) %p, i64 %bytes) nounwind memory(none) {
entry:
  ret void
}

declare i32 @getpid()
declare void @arc4random_buf(ptr, i64)

; API: Return the current process ID. Operating systems can reuse IDs after a process exits.
define dso_local i32 @lml_os_pid() nounwind {
entry:
  %p = call i32 @getpid()
  ret i32 %p
}

; API: Fill len bytes with OS cryptographic randomness. Return 1 on success or 0 on invalid arguments or OS CSPRNG failure.
define dso_local i32 @lml_os_random_bytes(ptr captures(address_is_null) %buf, i64 %len) nounwind {
entry:
  %neg = icmp slt i64 %len, 0
  br i1 %neg, label %fail, label %chk_zero
chk_zero:
  %zero = icmp eq i64 %len, 0
  br i1 %zero, label %ok, label %chk_buf
chk_buf:
  %is_null = icmp eq ptr %buf, null
  br i1 %is_null, label %fail, label %fill
fill:
  call void @arc4random_buf(ptr %buf, i64 %len)
  br label %ok
ok:
  ret i32 1
fail:
  ret i32 0
}
