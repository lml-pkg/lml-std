; lml/core (Windows arch-independent backend) -- MSVC _fltused sentinel,
; ProcessHeap allocators, stdout/stderr and ExitProcess.
; Arch-specific __chkstk & identity live in core_win_x64.ll / core_win_arm64.ll.

; MSVC floating-point sentinel required when linking with /NODEFAULTLIB
@_fltused = dso_local global i32 0, align 4

@llvm.compiler.used = appending global [1 x ptr] [ptr @_fltused], section "llvm.metadata"

; Win32 kernel32 imports
declare dllimport ptr @GetProcessHeap()
declare dllimport ptr @HeapAlloc(ptr, i32, i64)
declare dllimport ptr @HeapReAlloc(ptr, i32, ptr, i64)
declare dllimport i32 @HeapFree(ptr, i32, ptr)
declare dllimport ptr @GetStdHandle(i32)
declare dllimport i32 @WriteFile(ptr, ptr, i32, ptr, ptr)
declare dllimport void @ExitProcess(i32)

; ============================================================================
; Process Heap Allocators
; ============================================================================

; API: Allocate a byte region or return null. Initialize before reading; release with `lml_free`.
define dso_local ptr @lml_alloc(i64 %bytes) nounwind {
entry:
  %is_z = icmp eq i64 %bytes, 0
  %sz = select i1 %is_z, i64 1, i64 %bytes
  %heap = call ptr @GetProcessHeap()
  %p = call ptr @HeapAlloc(ptr %heap, i32 0, i64 %sz)
  ret ptr %p
}

; API: Allocate zeroed bytes or return null. Release successful results with `lml_free`.
define dso_local ptr @lml_alloc_zero(i64 %bytes) nounwind {
entry:
  %is_z = icmp eq i64 %bytes, 0
  %sz = select i1 %is_z, i64 1, i64 %bytes
  %heap = call ptr @GetProcessHeap()
  %p = call ptr @HeapAlloc(ptr %heap, i32 8, i64 %sz) ; HEAP_ZERO_MEMORY = 8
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
  %heap = call ptr @GetProcessHeap()
  ; Matches POSIX/Linux/macOS realloc: newly grown bytes are uninitialized
  %p1 = call ptr @HeapReAlloc(ptr %heap, i32 0, ptr %old, i64 %sz)
  ret ptr %p1
}

; API: Release storage from the core allocator only, once. All derived pointers become invalid.
define dso_local void @lml_free(ptr %p) nounwind {
entry:
  %is_null = icmp eq ptr %p, null
  br i1 %is_null, label %done, label %do_free
do_free:
  %heap = call ptr @GetProcessHeap()
  %ok = call i32 @HeapFree(ptr %heap, i32 0, ptr %p)
  br label %done
done:
  ret void
}

; ============================================================================
; Standard Output / Error & Process Exit
; ============================================================================

define internal void @lml_win_write_std(i32 %std_id, ptr %buf, i32 %len) nounwind {
entry:
  %wr = alloca i32, align 4
  %bad1 = icmp sle i32 %len, 0
  %bad2 = icmp eq ptr %buf, null
  %bad = or i1 %bad1, %bad2
  br i1 %bad, label %done, label %get_h
get_h:
  %h = call ptr @GetStdHandle(i32 %std_id)
  %ok1 = icmp ne ptr %h, null
  %ok2 = icmp ne ptr %h, inttoptr (i64 -1 to ptr)
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %loop, label %done
loop:
  %off = phi i32 [ 0, %get_h ], [ %off_n, %adv ]
  %done_w = icmp sge i32 %off, %len
  br i1 %done_w, label %done, label %do_w
do_w:
  %o64 = zext i32 %off to i64
  %rem = sub i32 %len, %off
  %p = getelementptr i8, ptr %buf, i64 %o64
  store i32 0, ptr %wr, align 4
  %r = call i32 @WriteFile(ptr %h, ptr %p, i32 %rem, ptr %wr, ptr null)
  %w_ok = icmp ne i32 %r, 0
  br i1 %w_ok, label %chk_n, label %done
chk_n:
  %n = load i32, ptr %wr, align 4
  %pos = icmp sgt i32 %n, 0
  br i1 %pos, label %adv, label %done
adv:
  %off_n = add i32 %off, %n
  br label %loop
done:
  ret void
}

; API: Write the specified number of bytes to standard output without a trailing newline or NUL. No status returned.
define dso_local void @lml_stdout_write(ptr %buf, i32 %len) nounwind {
entry:
  call void @lml_win_write_std(i32 -11, ptr %buf, i32 %len)
  ret void
}

; API: Write the specified number of bytes to standard error without a trailing newline or NUL. No status returned.
define dso_local void @lml_stderr_write(ptr %buf, i32 %len) nounwind {
entry:
  call void @lml_win_write_std(i32 -12, ptr %buf, i32 %len)
  ret void
}

; API: Terminate the process with the supplied status. No caller cleanup runs afterwards.
define dso_local void @lml_exit(i32 %code) nounwind {
entry:
  call void @ExitProcess(i32 %code)
  unreachable
}

; Startup argc / argv captured from mainCRTStartup
@g_lml_argc = internal global i32 0, align 4
@g_lml_argv = internal global ptr null, align 8

; API: Record startup arguments before use. Keep the original storage alive for the process; do not race readers.
define dso_local void @lml_win_save_startup(i32 %argc, ptr %argv) nounwind {
entry:
  store i32 %argc, ptr @g_lml_argc, align 4
  store ptr %argv, ptr @g_lml_argv, align 8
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

; Transparent hugepage advice is optional.
; API: Best-effort large-page hint for a live region. Does not transfer ownership or promise a page size.
define dso_local void @lml_advise_hugepage(ptr captures(none) %p, i64 %bytes) nounwind memory(none) {
entry:
  ret void
}
