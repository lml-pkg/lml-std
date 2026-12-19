; lml/test -- Cross-platform console test harness helpers.

%struct.LmlByteBuf = type { ptr, i32, i32 }

declare i32 @lml_str_len(ptr)
declare ptr @lml_alloc(i64)
declare void @lml_free(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare void @lml_stdout_write(ptr, i32)

@g_lml_test_pass = internal global i32 0, align 4
@g_lml_test_fail = internal global i32 0, align 4

@s_pass = private unnamed_addr constant [8 x i8] c"  PASS \00", align 1
@s_fail = private unnamed_addr constant [8 x i8] c"  FAIL \00", align 1
@s_sum1 = private unnamed_addr constant [10 x i8] c"Summary: \00", align 1
@s_sum2 = private unnamed_addr constant [10 x i8] c" passed, \00", align 1
@s_sum3 = private unnamed_addr constant [9 x i8] c" failed\0A\00", align 1

; API: Print a terminated test message without modifying the pass/fail counters.
define dso_local void @lml_test_print(ptr %s) nounwind {
entry:
  %n = call i32 @lml_str_len(ptr %s)
  %ok = icmp sgt i32 %n, 0
  br i1 %ok, label %write, label %done
write:
  call void @lml_stdout_write(ptr %s, i32 %n)
  br label %done
done:
  ret void
}

; API: Clear global test counters. Call before recording tests, not while workers report.
define dso_local void @lml_test_reset() nounwind {
  store atomic i32 0, ptr @g_lml_test_pass monotonic, align 4
  store atomic i32 0, ptr @g_lml_test_fail monotonic, align 4
  ret void
}

; API: Return the number of successes since reset, not a boolean success flag.
define dso_local i32 @lml_test_passed_count() nounwind {
  %v = load atomic i32, ptr @g_lml_test_pass monotonic, align 4
  ret i32 %v
}

; API: Return the number of failures since reset. Does not reset the counters.
define dso_local i32 @lml_test_failed_count() nounwind {
  %v = load atomic i32, ptr @g_lml_test_fail monotonic, align 4
  ret i32 %v
}

; API: Print a named verdict and update global counters. Nonzero means success. Serialize reporting.
define dso_local void @lml_test_record(ptr %name, i32 %ok) nounwind {
entry:
  %stack = alloca [4096 x i8], align 16
  %is_ok = icmp ne i32 %ok, 0
  %counter = select i1 %is_ok, ptr @g_lml_test_pass, ptr @g_lml_test_fail
  %prefix = select i1 %is_ok, ptr @s_pass, ptr @s_fail
  %old = atomicrmw add ptr %counter, i32 1 monotonic, align 4
  %len = call i32 @lml_str_len(ptr %name)
  %n = zext i32 %len to i64
  %bytes = add i64 %n, 8
  %large = icmp ugt i64 %bytes, 4096
  br i1 %large, label %long_name, label %format
long_name:
  ; Preserve long names without unbounded stack use.
  %representable = icmp ule i64 %bytes, 2147483647
  br i1 %representable, label %allocate, label %limited
allocate:
  %extra = call ptr @lml_alloc(i64 %bytes)
  %oom = icmp eq ptr %extra, null
  br i1 %oom, label %limited, label %format
limited:
  br label %format
format:
  %line = phi ptr [ %stack, %entry ], [ %extra, %allocate ], [ %stack, %limited ]
  %count = phi i64 [ %n, %entry ], [ %n, %allocate ], [ 4088, %limited ]
  call void @llvm.memcpy.p0.p0.i64(ptr %line, ptr %prefix, i64 7, i1 false)
  %dst = getelementptr i8, ptr %line, i64 7
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %name, i64 %count, i1 false)
  %end = getelementptr i8, ptr %dst, i64 %count
  store i8 10, ptr %end, align 1
  %size = trunc i64 %count to i32
  %total = add i32 %size, 8
  call void @lml_stdout_write(ptr %line, i32 %total)
  %dynamic = icmp ne ptr %line, %stack
  br i1 %dynamic, label %release, label %done
release:
  call void @lml_free(ptr %line)
  br label %done
done:
  ret void
}

; Prepend unsigned decimal digits to a suffix ending at a fixed buffer boundary.
define internal i32 @test_prepend_u32(ptr captures(none) %line, i32 %end, i32 %value) nounwind memory(argmem: write) {
entry:
  br label %digit
digit:
  %v = phi i32 [ %value, %entry ], [ %q, %digit ]
  %i = phi i32 [ %end, %entry ], [ %pos, %digit ]
  %q = udiv i32 %v, 10
  %rem = urem i32 %v, 10
  %d = trunc i32 %rem to i8
  %ch = add i8 %d, 48
  %pos = sub i32 %i, 1
  %dst = getelementptr i8, ptr %line, i32 %pos
  store i8 %ch, ptr %dst, align 1
  %more = icmp ne i32 %q, 0
  br i1 %more, label %digit, label %done
done:
  ret i32 %pos
}

; 9 + 10 + 9 + 10 + 8 bytes at most, including the newline.
; API: Print the summary and return an exit status, 0 for no failures. Does not terminate the process.
define dso_local i32 @lml_test_finish() nounwind {
entry:
  %line = alloca [46 x i8], align 1
  %p = load atomic i32, ptr @g_lml_test_pass monotonic, align 4
  %f = load atomic i32, ptr @g_lml_test_fail monotonic, align 4
  %suffix = getelementptr i8, ptr %line, i32 38
  call void @llvm.memcpy.p0.p0.i64(ptr %suffix, ptr @s_sum3, i64 8, i1 false)
  %fi = call i32 @test_prepend_u32(ptr %line, i32 38, i32 %f)
  %mid = sub i32 %fi, 9
  %middle = getelementptr i8, ptr %line, i32 %mid
  call void @llvm.memcpy.p0.p0.i64(ptr %middle, ptr @s_sum2, i64 9, i1 false)
  %pi = call i32 @test_prepend_u32(ptr %line, i32 %mid, i32 %p)
  %start = sub i32 %pi, 9
  %prefix = getelementptr i8, ptr %line, i32 %start
  call void @llvm.memcpy.p0.p0.i64(ptr %prefix, ptr @s_sum1, i64 9, i1 false)
  %len = sub i32 46, %start
  call void @lml_stdout_write(ptr %prefix, i32 %len)
  %bad = icmp ne i32 %f, 0
  %code = select i1 %bad, i32 1, i32 0
  ret i32 %code
}
