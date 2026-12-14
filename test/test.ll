; lml/test -- Cross-platform console test harness helpers.

%struct.LmlByteBuf = type { ptr, i32, i32 }

declare i32 @lml_str_len(ptr)
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_cstr(ptr, ptr)
declare i32 @lml_buf_push_u32_dec(ptr, i32)
declare void @lml_stdout_write(ptr, i32)

@g_lml_test_pass = internal global i32 0, align 4
@g_lml_test_fail = internal global i32 0, align 4

@s_pass = private unnamed_addr constant [8 x i8] c"  PASS \00", align 1
@s_fail = private unnamed_addr constant [8 x i8] c"  FAIL \00", align 1
@s_nl   = private unnamed_addr constant [2 x i8] c"\0A\00", align 1
@s_sum1 = private unnamed_addr constant [10 x i8] c"Summary: \00", align 1
@s_sum2 = private unnamed_addr constant [10 x i8] c" passed, \00", align 1
@s_sum3 = private unnamed_addr constant [9 x i8] c" failed\0A\00", align 1

define dso_local void @lml_test_print(ptr %s) minsize optsize nounwind {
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

define dso_local void @lml_test_reset() minsize optsize nounwind {
  store i32 0, ptr @g_lml_test_pass, align 4
  store i32 0, ptr @g_lml_test_fail, align 4
  ret void
}

define dso_local i32 @lml_test_passed() minsize optsize nounwind memory(read) {
  %v = load i32, ptr @g_lml_test_pass, align 4
  ret i32 %v
}

define dso_local i32 @lml_test_failed() minsize optsize nounwind memory(read) {
  %v = load i32, ptr @g_lml_test_fail, align 4
  ret i32 %v
}

define dso_local void @lml_test_record(ptr %name, i32 %ok) minsize optsize nounwind {
entry:
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %pass, label %fail
pass:
  %p = load i32, ptr @g_lml_test_pass, align 4
  %p1 = add i32 %p, 1
  store i32 %p1, ptr @g_lml_test_pass, align 4
  call void @lml_test_print(ptr @s_pass)
  call void @lml_test_print(ptr %name)
  call void @lml_test_print(ptr @s_nl)
  ret void
fail:
  %f = load i32, ptr @g_lml_test_fail, align 4
  %f1 = add i32 %f, 1
  store i32 %f1, ptr @g_lml_test_fail, align 4
  call void @lml_test_print(ptr @s_fail)
  call void @lml_test_print(ptr %name)
  call void @lml_test_print(ptr @s_nl)
  ret void
}

; Prints summary line and returns 0 if all tests passed, 1 otherwise.
define dso_local i32 @lml_test_finish() minsize optsize nounwind {
entry:
  %sb = alloca %struct.LmlByteBuf, align 8
  %p = load i32, ptr @g_lml_test_pass, align 4
  %f = load i32, ptr @g_lml_test_fail, align 4
  call void @lml_buf_init(ptr %sb)
  %a1 = call i32 @lml_buf_push_cstr(ptr %sb, ptr @s_sum1)
  %a2 = call i32 @lml_buf_push_u32_dec(ptr %sb, i32 %p)
  %a3 = call i32 @lml_buf_push_cstr(ptr %sb, ptr @s_sum2)
  %a4 = call i32 @lml_buf_push_u32_dec(ptr %sb, i32 %f)
  %a5 = call i32 @lml_buf_push_cstr(ptr %sb, ptr @s_sum3)
  %sp = load ptr, ptr %sb, align 8
  call void @lml_test_print(ptr %sp)
  call void @lml_buf_free(ptr %sb)
  %bad = icmp ne i32 %f, 0
  %code = select i1 %bad, i32 1, i32 0
  ret i32 %code
}
