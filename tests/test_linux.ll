; tests/test_linux.ll -- Linux allocator, streaming fs I/O tests, and startup entry.

declare void @lml_test_record(ptr, i32)
declare ptr @lml_alloc_zero(i64)
declare ptr @lml_realloc(ptr, i64)
declare void @lml_free(ptr)
declare void @lml_linux_save_startup(i64, ptr, ptr)
declare void @lml_exit(i32)
declare i32 @std_test_run()
declare void @test_linux_arch_extra()

; lml/fs Linux streaming I/O
declare i64 @lml_fs_open(ptr, i32, i32)
declare i64 @lml_fs_read(i64, ptr, i64)
declare i64 @lml_fs_write(i64, ptr, i64)
declare i64 @lml_fs_seek(i64, i64, i32)
declare i32 @lml_fs_close(i64)
declare i32 @lml_fs_remove(ptr)

@t_lin_mem = private unnamed_addr constant [23 x i8] c"linux/alloc_slab_large\00", align 1
@t_lin_fs = private unnamed_addr constant [22 x i8] c"linux/fs_streaming_io\00", align 1
@s_lin_tmp = private unnamed_addr constant [28 x i8] c"/tmp/lml_std_stream_test.dt\00", align 1
@s_lin_dat = private unnamed_addr constant [11 x i8] c"0123456789\00", align 1

define internal void @test_linux_fs_stream() nounwind {
entry:
  %buf = alloca [16 x i8], align 8
  %fdw = call i64 @lml_fs_open(ptr @s_lin_tmp, i32 1, i32 0)
  %ok_w0 = icmp sge i64 %fdw, 0
  br i1 %ok_w0, label %do_wr, label %fail
do_wr:
  %nw = call i64 @lml_fs_write(i64 %fdw, ptr @s_lin_dat, i64 10)
  %cw = call i32 @lml_fs_close(i64 %fdw)
  %fdr = call i64 @lml_fs_open(ptr @s_lin_tmp, i32 0, i32 0)
  %ok_r0 = icmp sge i64 %fdr, 0
  br i1 %ok_r0, label %do_rd, label %fail_rm
do_rd:
  %sk = call i64 @lml_fs_seek(i64 %fdr, i64 4, i32 0) ; SEEK_SET 4 -> "456789"
  %nr = call i64 @lml_fs_read(i64 %fdr, ptr %buf, i64 6)
  %cr = call i32 @lml_fs_close(i64 %fdr)
  %rm = call i32 @lml_fs_remove(ptr @s_lin_tmp)
  %b0 = load i8, ptr %buf, align 1
  %p5 = getelementptr [16 x i8], ptr %buf, i64 0, i64 5
  %b5 = load i8, ptr %p5, align 1
  %k0 = icmp eq i64 %nw, 10
  %k1 = icmp eq i32 %cw, 0
  %k2 = icmp eq i64 %sk, 4
  %k3 = icmp eq i64 %nr, 6
  %k4 = icmp eq i32 %cr, 0
  %k5 = icmp eq i8 %b0, 52 ; '4'
  %k6 = icmp eq i8 %b5, 57 ; '9'
  %a0 = and i1 %k0, %k1
  %a1 = and i1 %k2, %k3
  %a2 = and i1 %k4, %k5
  %a3 = and i1 %a0, %a1
  %a4 = and i1 %a2, %k6
  %ok = and i1 %a3, %a4
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_lin_fs, i32 %oki)
  ret void
fail_rm:
  %rm2 = call i32 @lml_fs_remove(ptr @s_lin_tmp)
  br label %fail
fail:
  call void @lml_test_record(ptr @t_lin_fs, i32 0)
  ret void
}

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
  br label %after_mem
fail:
  call void @lml_test_record(ptr @t_lin_mem, i32 0)
  br label %after_mem
after_mem:
  call void @test_linux_fs_stream()
  call void @test_linux_arch_extra()
  ret void
}

define dso_local void @std_linux_start(i64 %argc, ptr %argv, ptr %envp) minsize optsize nounwind {
entry:
  call void @lml_linux_save_startup(i64 %argc, ptr %argv, ptr %envp)
  %rc = call i32 @std_test_run()
  call void @lml_exit(i32 %rc)
  unreachable
}
