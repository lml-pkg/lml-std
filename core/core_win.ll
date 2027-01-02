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

declare dllimport i32 @GetConsoleMode(ptr, ptr)
declare dllimport i32 @WriteConsoleW(ptr, ptr, i32, ptr, ptr)
declare dllimport i32 @MultiByteToWideChar(i32, i32, ptr, i32, ptr, i32)

; Console output is UTF-16. Never mutate the parent's shared output code page.
; Pipes and files receive the original bytes, including embedded NULs.
define hidden i32 @lml_win_write_std(i32 %std_id, ptr %buf, i32 %len) nounwind {
entry:
  %wr = alloca i32, align 4
  %wide = alloca [1024 x i16], align 2
  %zero = icmp eq i32 %len, 0
  br i1 %zero, label %done, label %check
check:
  %h = call ptr @GetStdHandle(i32 %std_id)
  %ok1 = icmp ne ptr %h, null
  %ok2 = icmp ne ptr %h, inttoptr (i64 -1 to ptr)
  %ok3 = icmp sgt i32 %len, 0
  %ok4 = icmp ne ptr %buf, null
  %valid = and i1 %ok1, %ok2
  %input = and i1 %ok3, %ok4
  %ok = and i1 %valid, %input
  br i1 %ok, label %mode, label %fail
mode:
  %mode_ok = call i32 @GetConsoleMode(ptr %h, ptr %wr)
  %console = icmp ne i32 %mode_ok, 0
  br label %loop
loop:
  %off = phi i32 [ 0, %mode ], [ %next, %advance ]
  %p = getelementptr i8, ptr %buf, i32 %off
  %rem = sub i32 %len, %off
  br i1 %console, label %chunk, label %bytes
bytes:
  %r = call i32 @WriteFile(ptr %h, ptr %p, i32 %rem, ptr %wr, ptr null)
  %n = load i32, ptr %wr, align 4
  %wrote = icmp ne i32 %r, 0
  %positive = icmp sgt i32 %n, 0
  %progress = and i1 %wrote, %positive
  br i1 %progress, label %advance, label %fail
chunk:
  %long = icmp ugt i32 %rem, 1024
  br i1 %long, label %boundary, label %convert
boundary:
  ; Never split a UTF-8 sequence, but keep making progress on malformed input.
  %end = phi i32 [ 1024, %chunk ], [ %prev, %boundary ]
  %at = getelementptr i8, ptr %p, i32 %end
  %ch = load i8, ptr %at, align 1
  %tag = and i8 %ch, -64
  %trail = icmp eq i8 %tag, -128
  %more = icmp ugt i32 %end, 1021
  %back = and i1 %trail, %more
  %prev = sub i32 %end, 1
  br i1 %back, label %boundary, label %convert
convert:
  %size = phi i32 [ %rem, %chunk ], [ %end, %boundary ]
  %units = call i32 @MultiByteToWideChar(i32 65001, i32 0, ptr %p, i32 %size, ptr %wide, i32 1024)
  %converted = icmp sgt i32 %units, 0
  br i1 %converted, label %write, label %fail
write:
  %pos = phi i32 [ 0, %convert ], [ %after, %check_count ]
  %ptr = getelementptr i16, ptr %wide, i32 %pos
  %left = sub i32 %units, %pos
  %cr = call i32 @WriteConsoleW(ptr %h, ptr %ptr, i32 %left, ptr %wr, ptr null)
  %cw = load i32, ptr %wr, align 4
  %succeeded = icmp ne i32 %cr, 0
  %some = icmp sgt i32 %cw, 0
  %good = and i1 %succeeded, %some
  br i1 %good, label %check_count, label %fail
check_count:
  %after = add i32 %pos, %cw
  %complete = icmp eq i32 %after, %units
  br i1 %complete, label %advance, label %write
advance:
  %used = phi i32 [ %n, %bytes ], [ %size, %check_count ]
  %next = add i32 %off, %used
  %finished = icmp eq i32 %next, %len
  br i1 %finished, label %done, label %loop
done:
  ret i32 1
fail:
  ret i32 0
}

; API: Write the specified number of bytes to standard output without a trailing newline or NUL. No status returned.
define dso_local void @lml_stdout_write(ptr %buf, i32 %len) nounwind {
entry:
  call i32 @lml_win_write_std(i32 -11, ptr %buf, i32 %len)
  ret void
}

; API: Write the specified number of bytes to standard error without a trailing newline or NUL. No status returned.
define dso_local void @lml_stderr_write(ptr %buf, i32 %len) nounwind {
entry:
  call i32 @lml_win_write_std(i32 -12, ptr %buf, i32 %len)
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

declare dllimport i32 @GetLastError()
declare dllimport void @SetLastError(i32)
declare dllimport i32 @GetModuleFileNameW(ptr, ptr, i32)
declare dllimport i32 @GetEnvironmentVariableW(ptr, ptr, i32)
declare ptr @lml_utf16_to_utf8_alloc(ptr, ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)

; Shared by fs and cli. A null name selects the module path. Return the full
; UTF-8 length, -2 for an absent variable and -1 for any other failure.
define hidden i32 @lml_win_read_value(ptr %name, ptr %out, i32 %cap) nounwind {
entry:
  %stack = alloca [1024 x i16], align 2
  %len_p = alloca i32, align 4
  %exe = icmp eq ptr %name, null
  br label %loop
loop:
  %heap = phi ptr [ null, %entry ], [ %next, %grow ]
  %size = phi i32 [ 1024, %entry ], [ %larger, %grow ]
  %first = icmp eq ptr %heap, null
  %wide = select i1 %first, ptr %stack, ptr %heap
  br i1 %exe, label %module, label %env
module:
  %path_len = call i32 @GetModuleFileNameW(ptr null, ptr %wide, i32 %size)
  br label %check
env:
  call void @SetLastError(i32 0)
  %value_len = call i32 @GetEnvironmentVariableW(ptr %name, ptr %wide, i32 %size)
  br label %check
check:
  %n = phi i32 [ %path_len, %module ], [ %value_len, %env ]
  %zero = icmp eq i32 %n, 0
  br i1 %zero, label %empty, label %check_size
empty:
  %error = call i32 @GetLastError()
  %absent = icmp eq i32 %error, 203 ; ERROR_ENVVAR_NOT_FOUND
  %no_error = icmp eq i32 %error, 0
  %env_lookup = xor i1 %exe, true
  %blank = and i1 %no_error, %env_lookup
  %status = select i1 %absent, i32 -2, i32 -1
  br i1 %blank, label %terminate, label %done
terminate:
  store i16 0, ptr %wide, align 2
  br label %convert
check_size:
  %fits = icmp ult i32 %n, %size
  br i1 %fits, label %convert, label %retry
retry:
  %can_grow = icmp ult i32 %size, 32768
  br i1 %can_grow, label %grow, label %done
grow:
  %larger = shl i32 %size, 1
  %units = zext i32 %larger to i64
  %bytes = shl i64 %units, 1
  %next = call ptr @lml_alloc(i64 %bytes)
  call void @lml_free(ptr %heap)
  %oom = icmp eq ptr %next, null
  br i1 %oom, label %fail, label %loop
convert:
  %utf8 = call ptr @lml_utf16_to_utf8_alloc(ptr %wide, ptr %len_p)
  %null = icmp eq ptr %utf8, null
  br i1 %null, label %done, label %measure
measure:
  %len = load i32, ptr %len_p, align 4
  %present = icmp ne ptr %out, null
  %positive = icmp sgt i32 %cap, 0
  %room = and i1 %present, %positive
  br i1 %room, label %copy, label %release
copy:
  %written = call i32 @lml_str_copy(ptr %out, i32 %cap, ptr %utf8)
  br label %release
release:
  call void @lml_free(ptr %utf8)
  br label %done
done:
  %result = phi i32 [ %status, %empty ], [ -1, %retry ], [ -1, %convert ], [ %len, %release ]
  call void @lml_free(ptr %heap)
  ret i32 %result
fail:
  ret i32 -1
}

declare dllimport ptr @GetCurrentThread()
declare dllimport ptr @GetCurrentProcess()
declare dllimport i32 @GetThreadGroupAffinity(ptr, ptr)
declare dllimport i32 @GetProcessAffinityMask(ptr, ptr, ptr)
declare dllimport i32 @GetActiveProcessorCount(i16)
declare i64 @llvm.ctpop.i64(i64)

; GROUP_AFFINITY.Mask reflects thread and process restrictions within the
; calling thread's group. A process-wide mask can be zero on multi-group hosts.
define hidden i32 @lml_win_cpu_count() nounwind {
entry:
  %group = alloca [2 x i64], align 8
  %proc = alloca i64, align 8
  %system = alloca i64, align 8
  %t = call ptr @GetCurrentThread()
  %ok = call i32 @GetThreadGroupAffinity(ptr %t, ptr %group)
  %exists = icmp ne i32 %ok, 0
  br i1 %exists, label %thread, label %process
thread:
  %tm = load i64, ptr %group, align 8
  %valid = icmp ne i64 %tm, 0
  br i1 %valid, label %count, label %process
process:
  %p = call ptr @GetCurrentProcess()
  %r = call i32 @GetProcessAffinityMask(ptr %p, ptr %proc, ptr %system)
  %got = icmp ne i32 %r, 0
  br i1 %got, label %mask, label %fallback
mask:
  %pm = load i64, ptr %proc, align 8
  %any = icmp ne i64 %pm, 0
  br i1 %any, label %count, label %fallback
count:
  %bits = phi i64 [ %tm, %thread ], [ %pm, %mask ]
  %cpus = call i64 @llvm.ctpop.i64(i64 %bits)
  %n = trunc i64 %cpus to i32
  ret i32 %n
fallback:
  %active = call i32 @GetActiveProcessorCount(i16 -1)
  %positive = icmp sgt i32 %active, 0
  %num = select i1 %positive, i32 %active, i32 1
  ret i32 %num
}

declare dllimport i32 @GetCurrentProcessId()
declare dllimport ptr @LoadLibraryExW(ptr, ptr, i32)
declare dllimport ptr @GetProcAddress(ptr, ptr)
declare dllimport i32 @FreeLibrary(ptr)

; API: Return the current process ID. Operating systems can reuse IDs after a process exits.
define dso_local i32 @lml_os_pid() nounwind {
entry:
  %p = call i32 @GetCurrentProcessId()
  ret i32 %p
}

; "bcryptprimitives.dll\0" in UTF-16LE
@w_bcryptprimitives = private unnamed_addr constant [21 x i16] [
  i16 98, i16 99, i16 114, i16 121, i16 112, i16 116, i16 112, i16 114,
  i16 105, i16 109, i16 105, i16 116, i16 105, i16 118, i16 101, i16 115,
  i16 46, i16 100, i16 108, i16 108, i16 0
], align 2
@s_process_prng = private unnamed_addr constant [12 x i8] c"ProcessPrng\00", align 1
@g_process_prng = internal global ptr null, align 8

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
  br i1 %is_null, label %fail, label %get_fn
get_fn:
  %cached = load atomic ptr, ptr @g_process_prng acquire, align 8
  %have_fn = icmp ne ptr %cached, null
  br i1 %have_fn, label %invoke, label %resolve
resolve:
  ; LOAD_LIBRARY_SEARCH_SYSTEM32 = 0x00000800 (2048)
  %mod = call ptr @LoadLibraryExW(ptr @w_bcryptprimitives, ptr null, i32 2048)
  %mod_ok = icmp ne ptr %mod, null
  br i1 %mod_ok, label %lookup, label %fail
lookup:
  %sym = call ptr @GetProcAddress(ptr %mod, ptr @s_process_prng)
  %sym_ok = icmp ne ptr %sym, null
  br i1 %sym_ok, label %publish, label %free_fail
publish:
  %cas = cmpxchg ptr @g_process_prng, ptr null, ptr %sym acq_rel acquire, align 8
  %prev = extractvalue { ptr, i1 } %cas, 0
  %won = extractvalue { ptr, i1 } %cas, 1
  br i1 %won, label %invoke, label %drop_dup
drop_dup:
  %ig1 = call i32 @FreeLibrary(ptr %mod)
  br label %invoke
free_fail:
  %ig0 = call i32 @FreeLibrary(ptr %mod)
  br label %fail
invoke:
  %fn = phi ptr [ %cached, %get_fn ], [ %sym, %publish ], [ %prev, %drop_dup ]
  %rc = call i32 %fn(ptr %buf, i64 %len)
  %rc_ok = icmp ne i32 %rc, 0
  br i1 %rc_ok, label %ok, label %fail
ok:
  ret i32 1
fail:
  ret i32 0
}
