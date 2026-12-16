; tests/test_macos.ll -- macOS allocator test + main entry.

declare void @lml_test_record(ptr, i32)
declare ptr @lml_alloc_zero(i64)
declare ptr @lml_realloc(ptr, i64)
declare void @lml_free(ptr)
declare void @lml_macos_save_startup(i32, ptr, ptr)
declare void @lml_exit(i32)
declare i32 @std_test_run()

@t_mac_mem = private unnamed_addr constant [23 x i8] c"macos/alloc_realloc_ok\00", align 1

define dso_local void @test_std_platform_extra() nounwind {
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
  %m1 = icmp eq i8 %v1, 90
  %m2 = icmp eq i8 %v2, 90
  %mok = and i1 %m1, %m2
  %moki = zext i1 %mok to i32
  call void @lml_test_record(ptr @t_mac_mem, i32 %moki)
  ret void
fail:
  call void @lml_test_record(ptr @t_mac_mem, i32 0)
  ret void
}

define dso_local i32 @main(i32 %argc, ptr %argv, ptr %envp) nounwind {
entry:
  call void @lml_macos_save_startup(i32 %argc, ptr %argv, ptr %envp)
  %rc = call i32 @std_test_run()
  call void @lml_exit(i32 %rc)
  unreachable
}

declare i32 @getpid()
declare i32 @mkdir(ptr, i16 zeroext)

define i64 @std_temp_seed() nounwind {
entry:
  %pid = call i32 @getpid()
  %seed = zext i32 %pid to i64
  ret i64 %seed
}

define i1 @std_mkdir_exclusive(ptr %path) nounwind {
entry:
  %rc = call i32 @mkdir(ptr %path, i16 zeroext 448)
  %ok = icmp eq i32 %rc, 0
  ret i1 %ok
}
