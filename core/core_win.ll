; lml/core (Windows arch-independent backend) -- MSVC _fltused sentinel,
; ProcessHeap allocators, stdout/stderr, ExitProcess, and LCMapStringW case folding.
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
declare dllimport i32 @LCMapStringW(i32, i32, ptr, i32, ptr, i32)

; ============================================================================
; Process Heap Allocators
; ============================================================================

define dso_local ptr @lml_alloc_zero(i64 %bytes) minsize optsize nounwind {
entry:
  %is_z = icmp eq i64 %bytes, 0
  %sz = select i1 %is_z, i64 1, i64 %bytes
  %heap = call ptr @GetProcessHeap()
  %p = call ptr @HeapAlloc(ptr %heap, i32 8, i64 %sz) ; HEAP_ZERO_MEMORY = 8
  ret ptr %p
}

define dso_local ptr @lml_realloc(ptr %old, i64 %bytes) minsize optsize nounwind {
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

define dso_local void @lml_free(ptr %p) minsize optsize nounwind {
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

define internal void @lml_win_write_std(i32 %std_id, ptr %buf, i32 %len) minsize optsize nounwind {
entry:
  %wr = alloca i32, align 4
  %bad = icmp sle i32 %len, 0
  br i1 %bad, label %done, label %get_h
get_h:
  %h = call ptr @GetStdHandle(i32 %std_id)
  %ok1 = icmp ne ptr %h, null
  %ok2 = icmp ne ptr %h, inttoptr (i64 -1 to ptr)
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %do_w, label %done
do_w:
  store i32 0, ptr %wr, align 4
  %r = call i32 @WriteFile(ptr %h, ptr %buf, i32 %len, ptr %wr, ptr null)
  br label %done
done:
  ret void
}

define dso_local void @lml_stdout_write(ptr %buf, i32 %len) minsize optsize nounwind {
entry:
  call void @lml_win_write_std(i32 -11, ptr %buf, i32 %len)
  ret void
}

define dso_local void @lml_stderr_write(ptr %buf, i32 %len) minsize optsize nounwind {
entry:
  call void @lml_win_write_std(i32 -12, ptr %buf, i32 %len)
  ret void
}

define dso_local void @lml_exit(i32 %code) minsize optsize nounwind {
entry:
  call void @ExitProcess(i32 %code)
  unreachable
}

; ============================================================================
; Unicode Case Folding (LCMapStringW)
; ============================================================================

define dso_local i32 @lml_wstr_tolower_buf(ptr %src, i32 %len, ptr %dst, i32 %cap) minsize optsize nounwind {
entry:
  ; LOCALE_INVARIANT = 0x7F (127), LCMAP_LOWERCASE = 0x100 (256)
  %n = call i32 @LCMapStringW(i32 127, i32 256, ptr %src, i32 %len, ptr %dst, i32 %cap)
  ret i32 %n
}
