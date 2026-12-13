; tests/test_linux.ll -- Linux allocator test + startup entry.

declare void @lml_test_record(ptr, i32)
declare ptr @lml_alloc_zero(i64)
declare ptr @lml_realloc(ptr, i64)
declare void @lml_free(ptr)
declare void @lml_linux_save_startup(i64, ptr, ptr)
declare void @lml_exit(i32)
declare i32 @std_test_run()

@t_lin_mem = private unnamed_addr constant [23 x i8] c"linux/alloc_slab_large\00", align 1

define dso_local void @test_std_platform_extra() minsize optsize nounwind {
entry:
  %p_sm = call ptr @lml_alloc_zero(i64 48)
  %sm_ok = icmp ne ptr %p_sm, null
  br i1 %sm_ok, label %grow1, label %fail
grow1:
  store i8 90, ptr %p_sm, align 1
  %p_lg = call ptr @lml_realloc(ptr %p_sm, i64 4096)
  %lg_ok = icmp ne ptr %p_lg, null
  br i1 %lg_ok, label %grow2, label %fail
grow2:
  %v1 = load i8, ptr %p_lg, align 1
  %p_xl = call ptr @lml_realloc(ptr %p_lg, i64 16384)
  %xl_ok = icmp ne ptr %p_xl, null
  br i1 %xl_ok, label %done, label %fail
done:
  %v2 = load i8, ptr %p_xl, align 1
  call void @lml_free(ptr %p_xl)
  %p_ovf = call ptr @lml_alloc_zero(i64 -16)
  %m1 = icmp eq i8 %v1, 90
  %m2 = icmp eq i8 %v2, 90
  %m3 = icmp eq ptr %p_ovf, null
  %m12 = and i1 %m1, %m2
  %mok = and i1 %m12, %m3
  %moki = zext i1 %mok to i32
  call void @lml_test_record(ptr @t_lin_mem, i32 %moki)
  ret void
fail:
  call void @lml_test_record(ptr @t_lin_mem, i32 0)
  ret void
}

define dso_local void @std_linux_start(i64 %argc, ptr %argv, ptr %envp) minsize optsize nounwind {
entry:
  call void @lml_linux_save_startup(i64 %argc, ptr %argv, ptr %envp)
  %rc = call i32 @std_test_run()
  call void @lml_exit(i32 %rc)
  unreachable
}
