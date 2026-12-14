; lml/core (macOS arch-independent backend) -- libSystem runtime:
; startup argc/argv/envp storage, calloc/realloc/free heap allocators,
; stdout/stderr write (EINTR-safe), _exit, and ASCII/Latin-1 UTF-16 case folding.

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

define dso_local void @lml_macos_save_startup(i32 %argc, ptr %argv, ptr %envp) minsize optsize nounwind {
entry:
  store i32 %argc, ptr @g_lml_argc, align 4
  store ptr %argv, ptr @g_lml_argv, align 8
  store ptr %envp, ptr @g_lml_envp, align 8
  ret void
}

define dso_local i32 @lml_os_argc() minsize optsize nounwind memory(read) {
entry:
  %v = load i32, ptr @g_lml_argc, align 4
  ret i32 %v
}

define dso_local ptr @lml_os_argv() minsize optsize nounwind memory(read) {
entry:
  %v = load ptr, ptr @g_lml_argv, align 8
  ret ptr %v
}

define dso_local ptr @lml_os_envp() minsize optsize nounwind memory(read) {
entry:
  %v = load ptr, ptr @g_lml_envp, align 8
  ret ptr %v
}

; ============================================================================
; Heap Allocators (libSystem.B.dylib)
; ============================================================================

define dso_local ptr @lml_alloc(i64 %bytes) nounwind {
entry:
  %is_z = icmp eq i64 %bytes, 0
  %sz = select i1 %is_z, i64 1, i64 %bytes
  %p = call ptr @malloc(i64 %sz)
  ret ptr %p
}

define dso_local ptr @lml_alloc_zero(i64 %bytes) nounwind {
entry:
  %is_z = icmp eq i64 %bytes, 0
  %sz = select i1 %is_z, i64 1, i64 %bytes
  %p = call ptr @calloc(i64 1, i64 %sz)
  ret ptr %p
}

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

define internal void @lml_macos_write_fd(i32 %fd, ptr %buf, i32 %len) minsize optsize nounwind {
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

define dso_local void @lml_stdout_write(ptr %buf, i32 %len) minsize optsize nounwind {
entry:
  call void @lml_macos_write_fd(i32 1, ptr %buf, i32 %len)
  ret void
}

define dso_local void @lml_stderr_write(ptr %buf, i32 %len) minsize optsize nounwind {
entry:
  call void @lml_macos_write_fd(i32 2, ptr %buf, i32 %len)
  ret void
}

define dso_local void @lml_exit(i32 %code) minsize optsize nounwind {
entry:
  call void @_exit(i32 %code)
  unreachable
}

; ============================================================================
; UTF-16 Case Folding (ASCII + Latin-1 Supplement)
; ============================================================================

define dso_local i32 @lml_wstr_tolower_buf(ptr %src, i32 %len, ptr %dst, i32 %cap) minsize optsize nounwind {
entry:
  %bad1 = icmp sle i32 %len, 0
  %bad2 = icmp sle i32 %cap, 0
  %bad3 = icmp eq ptr %src, null
  %bad4 = icmp eq ptr %dst, null
  %ba = or i1 %bad1, %bad2
  %bb = or i1 %bad3, %bad4
  %bad = or i1 %ba, %bb
  br i1 %bad, label %ret0, label %calc
calc:
  %lt = icmp slt i32 %len, %cap
  %cnt = select i1 %lt, i32 %len, i32 %cap
  br label %loop
loop:
  %i = phi i32 [ 0, %calc ], [ %i1, %store_u ]
  %i64 = zext i32 %i to i64
  %sp = getelementptr i16, ptr %src, i64 %i64
  %u = load i16, ptr %sp, align 2
  %a1 = icmp uge i16 %u, 65
  %a2 = icmp ule i16 %u, 90
  %is_ascii = and i1 %a1, %a2
  %l1 = icmp uge i16 %u, 192
  %l2 = icmp ule i16 %u, 222
  %l3 = icmp ne i16 %u, 215
  %la = and i1 %l1, %l2
  %is_lat = and i1 %la, %l3
  %fold = or i1 %is_ascii, %is_lat
  %lo = add i16 %u, 32
  %out_u = select i1 %fold, i16 %lo, i16 %u
  br label %store_u
store_u:
  %dp = getelementptr i16, ptr %dst, i64 %i64
  store i16 %out_u, ptr %dp, align 2
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, %cnt
  br i1 %more, label %loop, label %done
done:
  ret i32 %cnt
ret0:
  ret i32 0
}
