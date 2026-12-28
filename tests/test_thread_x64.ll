; Linux x86-64: timed futex wait, syscall bounds and filesystem regressions.

declare void @lml_test_record(ptr, i32)
declare i64 @lml_time_monotonic_ns()
declare void @lml_exit(i32)
declare i64 @lml_linux_syscall4_by_id(i32, i64, i64, i64, i64)
declare void @lml_parallel_for(i64, i64, i64, ptr, ptr)
declare i64 @lml_linux_syscall1_by_id(i32, i64)
declare i64 @lml_linux_syscall5_by_id(i32, i64, i64, i64, i64, i64)
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)
declare i32 @lml_str_append(ptr, i32, ptr)
declare i32 @lml_str_len(ptr)
declare i32 @lml_str_eq(ptr, ptr)
@std_temp = external global [1024 x i8]
declare i32 @lml_fs_mkdir_p(ptr, i32)
declare i32 @lml_fs_exists(ptr)
declare i32 @lml_fs_remove(ptr)
declare i32 @lml_fs_read_file_append_to_buf(ptr, ptr, i32, ptr)
declare i32 @lml_fs_write_file_atomic(ptr, ptr, i32, i32, ptr)
declare i64 @lml_fs_open(ptr, i32, i32)
declare i64 @lml_fs_read(i64, ptr, i64)
declare i64 @lml_fs_write(i64, ptr, i64)
declare i64 @lml_fs_seek(i64, i64, i32)
declare i32 @lml_fs_close(i64)

%struct.LmlByteBuf = type { ptr, i32, i32 }

@t_thr_join = private unnamed_addr constant [24 x i8] c"thread/spawn_join_futex\00", align 1
@t_thr_l1 = private unnamed_addr constant [27 x i8] c"thread/syscall_id_bounds64\00", align 1
%struct.LmlFileInfo = type { i32, i32, i64, i64 }
declare i32 @lml_fs_stat(ptr, i32, ptr, ptr)
@t_stat_link = private constant [13 x i8] c"fs/stat_link\00"
@t_fs_h1 = private unnamed_addr constant [23 x i8] c"fs/h1_symlink_longpath\00", align 1
@t_fs_h2 = private unnamed_addr constant [23 x i8] c"fs/std1_h2_fd64_reject\00", align 1
@t_fs_h3 = private unnamed_addr constant [25 x i8] c"fs/std1_h3_umask_respect\00", align 1

@s_h1_dir = private unnamed_addr constant [13 x i8] c"/lml_h1_test\00", align 1
@s_h2_f = private unnamed_addr constant [17 x i8] c"/lml_std1_h2.bin\00", align 1
@s_h3_u = private unnamed_addr constant [17 x i8] c"/lml_std1_h3u.dt\00", align 1
@s_h3_m = private unnamed_addr constant [17 x i8] c"/lml_std1_h3m.dt\00", align 1
@s_h2_hi = private unnamed_addr constant [6 x i8] c"HELLO\00", align 1
@s_h2_bad = private unnamed_addr constant [4 x i8] c"BAD\00", align 1
@s_h1_v = private unnamed_addr constant [7 x i8] c"/v.txt\00", align 1
@s_h1_t = private unnamed_addr constant [7 x i8] c"/t.txt\00", align 1
@s_h1_tl = private unnamed_addr constant [11 x i8] c"/t.txt.tmp\00", align 1
@s_h1_seg = private unnamed_addr constant [22 x i8] c"/dddddddddddddddddddd\00", align 1
@s_h1_k = private unnamed_addr constant [7 x i8] c"/k.txt\00", align 1
@s_h1_orig = private unnamed_addr constant [5 x i8] c"ORIG\00", align 1
@s_h1_safe = private unnamed_addr constant [5 x i8] c"SAFE\00", align 1
@s_h1_keep = private unnamed_addr constant [5 x i8] c"KEEP\00", align 1

define internal void @test_linux_fs_h1() nounwind {
entry:
  %base = alloca [1100 x i8], align 1
  %info = alloca %struct.LmlFileInfo, align 8
  %vic = alloca [1120 x i8], align 1
  %tgt = alloca [1120 x i8], align 1
  %lnk = alloca [1120 x i8], align 1
  %ldir = alloca [2400 x i8], align 1
  %lfile = alloca [2420 x i8], align 1
  %rb1 = alloca %struct.LmlByteBuf, align 8
  %rb2 = alloca %struct.LmlByteBuf, align 8
  %err = alloca i32, align 4

  %c0 = call i32 @lml_str_copy(ptr %base, i32 1100, ptr @std_temp)
  %c1 = call i32 @lml_str_append(ptr %base, i32 1100, ptr @s_h1_dir)
  %mk0 = call i32 @lml_fs_mkdir_p(ptr %base, i32 448)
  %created = icmp ne i32 %mk0, 0
  br i1 %created, label %paths, label %fail
fail:
  call void @lml_test_record(ptr @t_fs_h1, i32 0)
  ret void
paths:

  %cv0 = call i32 @lml_str_copy(ptr %vic, i32 1120, ptr %base)
  %cv1 = call i32 @lml_str_append(ptr %vic, i32 1120, ptr @s_h1_v)
  %ct0 = call i32 @lml_str_copy(ptr %tgt, i32 1120, ptr %base)
  %ct1 = call i32 @lml_str_append(ptr %tgt, i32 1120, ptr @s_h1_t)
  %cl0 = call i32 @lml_str_copy(ptr %lnk, i32 1120, ptr %base)
  %cl1 = call i32 @lml_str_append(ptr %lnk, i32 1120, ptr @s_h1_tl)

  %wv = call i32 @lml_fs_write_file_atomic(ptr %vic, ptr @s_h1_orig, i32 4, i32 384, ptr %err)
  ; symlinkat(vic, AT_FDCWD=-100, lnk) on x86_64 (syscall 266)
  %vi = ptrtoint ptr %vic to i64
  %li = ptrtoint ptr %lnk to i64
  %sr = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},{rsi},{rdx},~{rcx},~{r11},~{memory}"(i64 266, i64 %vi, i64 -100, i64 %li)
  store %struct.LmlFileInfo zeroinitializer, ptr %info, align 8
  %lstat = call i32 @lml_fs_stat(ptr %lnk, i32 0, ptr %info, ptr null)
  %lk = load i32, ptr %info, align 4
  %stat = call i32 @lml_fs_stat(ptr %lnk, i32 1, ptr %info, ptr null)
  %fk = load i32, ptr %info, align 4
  %islink = icmp eq i32 %lk, 3
  %isfile = icmp eq i32 %fk, 1
  %kinds = and i1 %islink, %isfile
  %both = and i32 %stat, %lstat
  %queries = icmp eq i32 %both, 1
  %matched = and i1 %kinds, %queries
  %stat_ok = zext i1 %matched to i32
  call void @lml_test_record(ptr @t_stat_link, i32 %stat_ok)
  %wt = call i32 @lml_fs_write_file_atomic(ptr %tgt, ptr @s_h1_safe, i32 4, i32 384, ptr %err)

  call void @lml_buf_init(ptr %rb1)
  %rv = call i32 @lml_fs_read_file_append_to_buf(ptr %vic, ptr %rb1, i32 64, ptr null)
  %p1 = getelementptr %struct.LmlByteBuf, ptr %rb1, i64 0, i32 0
  %s1 = load ptr, ptr %p1, align 8
  %v_intact = call i32 @lml_str_eq(ptr %s1, ptr @s_h1_orig)
  call void @lml_buf_free(ptr %rb1)

  %rmt = call i32 @lml_fs_remove(ptr %tgt)
  %rml = call i32 @lml_fs_remove(ptr %lnk)
  %rmv = call i32 @lml_fs_remove(ptr %vic)

  ; Build long nested directory path (> 1040 bytes)
  %blen = call i32 @lml_str_copy(ptr %ldir, i32 2400, ptr %base)
  br label %add_segs
add_segs:
  %si = phi i32 [ 0, %paths ], [ %si1, %add_segs ]
  %ca = call i32 @lml_str_append(ptr %ldir, i32 2400, ptr @s_h1_seg)
  %si1 = add i32 %si, 1
  %smore = icmp slt i32 %si1, 52
  br i1 %smore, label %add_segs, label %do_long
do_long:
  %mkl = call i32 @lml_fs_mkdir_p(ptr %ldir, i32 448)
  %lf0 = call i32 @lml_str_copy(ptr %lfile, i32 2420, ptr %ldir)
  %lf1 = call i32 @lml_str_append(ptr %lfile, i32 2420, ptr @s_h1_k)
  %llen = call i32 @lml_str_len(ptr %lfile)
  %wk = call i32 @lml_fs_write_file_atomic(ptr %lfile, ptr @s_h1_keep, i32 4, i32 384, ptr %err)
  ; Failed write (EFAULT on bad pointer) must NOT delete original longfile
  %wfail = call i32 @lml_fs_write_file_atomic(ptr %lfile, ptr inttoptr (i64 16 to ptr), i32 4, i32 384, ptr %err)
  %efault = load i32, ptr %err, align 4
  call void @lml_buf_init(ptr %rb2)
  %rk = call i32 @lml_fs_read_file_append_to_buf(ptr %lfile, ptr %rb2, i32 64, ptr null)
  %p2 = getelementptr %struct.LmlByteBuf, ptr %rb2, i64 0, i32 0
  %s2 = load ptr, ptr %p2, align 8
  %k_intact = call i32 @lml_str_eq(ptr %s2, ptr @s_h1_keep)
  call void @lml_buf_free(ptr %rb2)
  %rmk = call i32 @lml_fs_remove(ptr %lfile)
  br label %rm_segs
rm_segs:
  %ri = phi i32 [ 52, %do_long ], [ %ri1, %rm_segs ]
  %rmd = call i32 @lml_fs_remove(ptr %ldir)
  %ri1 = sub i32 %ri, 1
  %off_seg = mul i32 %ri1, 21
  %cut = add i32 %blen, %off_seg
  %cut64 = zext i32 %cut to i64
  %cutp = getelementptr [2400 x i8], ptr %ldir, i64 0, i64 %cut64
  store i8 0, ptr %cutp, align 1
  %rmore = icmp sgt i32 %ri1, 0
  br i1 %rmore, label %rm_segs, label %fin
fin:
  %rmb = call i32 @lml_fs_remove(ptr %base)
  %exb = call i32 @lml_fs_exists(ptr %base)
  %h1 = icmp ne i32 %mk0, 0
  %h2 = icmp eq i64 %sr, 0
  %h3 = icmp ne i32 %wt, 0
  %h4 = icmp ne i32 %v_intact, 0
  %h5 = icmp ne i32 %mkl, 0
  %h6 = icmp sge i32 %llen, 1040
  %h7 = icmp ne i32 %wk, 0
  %h8 = icmp eq i32 %wfail, 0
  %h9 = icmp eq i32 %efault, 14 ; EFAULT
  %h10 = icmp ne i32 %k_intact, 0
  %h11 = icmp eq i32 %exb, 0
  %a1 = and i1 %h1, %h2
  %a2 = and i1 %h3, %h4
  %a3 = and i1 %h5, %h6
  %a4 = and i1 %h7, %h8
  %a5 = and i1 %h9, %h10
  %b1 = and i1 %a1, %a2
  %b2 = and i1 %a3, %a4
  %b3 = and i1 %b1, %b2
  %b4 = and i1 %b3, %a5
  %ok = and i1 %b4, %h11
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_fs_h1, i32 %oki)
  ret void
}

define internal void @test_linux_std1_regress() nounwind {
entry:
  %f_h2 = alloca [1120 x i8], align 1
  %f_h3u = alloca [1120 x i8], align 1
  %f_h3m = alloca [1120 x i8], align 1
  %rbuf = alloca [16 x i8], align 1
  %stx1 = alloca [256 x i8], align 8
  %stx2 = alloca [256 x i8], align 8
  %err = alloca i32, align 4


  ; STD1-H2: Reject 64-bit fd > INT32_MAX (e.g. 0x100000000 | live_fd) without touching live_fd
  %c20 = call i32 @lml_str_copy(ptr %f_h2, i32 1120, ptr @std_temp)
  %c21 = call i32 @lml_str_append(ptr %f_h2, i32 1120, ptr @s_h2_f)
  %fd = call i64 @lml_fs_open(ptr %f_h2, i32 2, i32 384)
  %nw0 = call i64 @lml_fs_write(i64 %fd, ptr @s_h2_hi, i64 5)
  %bad_fd = or i64 %fd, 4294967296
  %r_rd = call i64 @lml_fs_read(i64 %bad_fd, ptr %rbuf, i64 4)
  %r_wr = call i64 @lml_fs_write(i64 %bad_fd, ptr @s_h2_bad, i64 3)
  %r_sk = call i64 @lml_fs_seek(i64 %bad_fd, i64 0, i32 0)
  %r_cl = call i32 @lml_fs_close(i64 %bad_fd)
  ; Live fd must still be open and contain untouched "HELLO"
  %sk0 = call i64 @lml_fs_seek(i64 %fd, i64 0, i32 0)
  %nr0 = call i64 @lml_fs_read(i64 %fd, ptr %rbuf, i64 5)
  %p5 = getelementptr [16 x i8], ptr %rbuf, i64 0, i64 5
  store i8 0, ptr %p5, align 1
  %cl0 = call i32 @lml_fs_close(i64 %fd)
  %rm2 = call i32 @lml_fs_remove(ptr %f_h2)
  %eq_hi = call i32 @lml_str_eq(ptr %rbuf, ptr @s_h2_hi)
  %h2_1 = icmp sge i64 %fd, 0
  %h2_2 = icmp eq i64 %nw0, 5
  %h2_3 = icmp eq i64 %r_rd, -22
  %h2_4 = icmp eq i64 %r_wr, -22
  %h2_5 = icmp eq i64 %r_sk, -9
  %h2_6 = icmp eq i32 %r_cl, -9
  %h2_7 = icmp eq i64 %sk0, 0
  %h2_8 = icmp eq i64 %nr0, 5
  %h2_9 = icmp eq i32 %cl0, 0
  %h2_10 = icmp ne i32 %eq_hi, 0
  %h2a = and i1 %h2_1, %h2_2
  %h2b = and i1 %h2_3, %h2_4
  %h2c = and i1 %h2_5, %h2_6
  %h2d = and i1 %h2_7, %h2_8
  %h2e = and i1 %h2_9, %h2_10
  %h2f = and i1 %h2a, %h2b
  %h2g = and i1 %h2c, %h2d
  %h2h = and i1 %h2f, %h2g
  %h2_ok = and i1 %h2h, %h2e
  %h2_oki = zext i1 %h2_ok to i32
  call void @lml_test_record(ptr @t_fs_h2, i32 %h2_oki)

  ; STD1-H3: write_file_atomic respects umask 0077 when mode <= 0, honors explicit mode > 0
  %c30 = call i32 @lml_str_copy(ptr %f_h3u, i32 1120, ptr @std_temp)
  %c31 = call i32 @lml_str_append(ptr %f_h3u, i32 1120, ptr @s_h3_u)
  %c32 = call i32 @lml_str_copy(ptr %f_h3m, i32 1120, ptr @std_temp)
  %c33 = call i32 @lml_str_append(ptr %f_h3m, i32 1120, ptr @s_h3_m)
  ; x86_64 umask(0077 = 63) syscall nr = 95
  %old_um = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},~{rcx},~{r11},~{memory}"(i64 95, i64 63)
  %wu = call i32 @lml_fs_write_file_atomic(ptr %f_h3u, ptr @s_h1_safe, i32 4, i32 0, ptr %err)
  %wm = call i32 @lml_fs_write_file_atomic(ptr %f_h3m, ptr @s_h1_safe, i32 4, i32 420, ptr %err)
  %rest_um = call i64 asm sideeffect "syscall", "={rax},{rax},{rdi},~{rcx},~{r11},~{memory}"(i64 95, i64 %old_um)
  %ui = ptrtoint ptr %f_h3u to i64
  %mi = ptrtoint ptr %f_h3m to i64
  %s1i = ptrtoint ptr %stx1 to i64
  %s2i = ptrtoint ptr %stx2 to i64
  ; sys 19 = statx(AT_FDCWD=-100, path, 0, STATX_MODE=2, stx)
  %sr1 = call i64 @lml_linux_syscall5_by_id(i32 19, i64 -100, i64 %ui, i64 0, i64 2, i64 %s1i)
  %sr2 = call i64 @lml_linux_syscall5_by_id(i32 19, i64 -100, i64 %mi, i64 0, i64 2, i64 %s2i)
  %mp1 = getelementptr i8, ptr %stx1, i64 28
  %mp2 = getelementptr i8, ptr %stx2, i64 28
  %m1_raw = load i16, ptr %mp1, align 2
  %m2_raw = load i16, ptr %mp2, align 2
  %m1_perm = and i16 %m1_raw, 511
  %m2_perm = and i16 %m2_raw, 511
  %rm3m = call i32 @lml_fs_remove(ptr %f_h3m)
  %rm3u = call i32 @lml_fs_remove(ptr %f_h3u)
  %h3_1 = icmp ne i32 %wu, 0
  %h3_2 = icmp ne i32 %wm, 0
  %h3_3 = icmp eq i64 %sr1, 0
  %h3_4 = icmp eq i64 %sr2, 0
  %h3_5 = icmp eq i16 %m1_perm, 384 ; 0600 (0644 & ~0077)
  %h3_6 = icmp eq i16 %m2_perm, 420 ; 0644 (explicit mode > 0)
  %h3a = and i1 %h3_1, %h3_2
  %h3b = and i1 %h3_3, %h3_4
  %h3c = and i1 %h3_5, %h3_6
  %h3d = and i1 %h3a, %h3b
  %h3_ok = and i1 %h3d, %h3c
  %h3_oki = zext i1 %h3_ok to i32
  call void @lml_test_record(ptr @t_fs_h3, i32 %h3_oki)

  ret void
}

declare hidden void @test_thread_with_wait(ptr) nounwind

define internal void @wait_bounded(ptr %val) nounwind {
entry:
  %timeout = alloca [2 x i64], align 8
  %start_wait = call i64 @lml_time_monotonic_ns()
  br label %wait_val
wait_val:
  %cur_v = load atomic i32, ptr %val acquire, align 4
  %ready = icmp ne i32 %cur_v, 0
  br i1 %ready, label %after_wait, label %check_time
check_time:
  %now = call i64 @lml_time_monotonic_ns()
  %elapsed = sub i64 %now, %start_wait
  %late = icmp uge i64 %elapsed, 2000000000
  br i1 %late, label %timed_out, label %do_fwait
do_fwait:
  ; Bound each FUTEX_WAIT_PRIVATE, including retries after spurious wakes.
  store [2 x i64] [i64 0, i64 100000000], ptr %timeout, align 8
  %addr = ptrtoint ptr %val to i64
  %ts_addr = ptrtoint ptr %timeout to i64
  %wait = call i64 @lml_linux_syscall4_by_id(i32 26, i64 %addr, i64 128, i64 0, i64 %ts_addr)
  br label %wait_val
timed_out:
  ; The handle and argument are still live. Do not unwind or join a stuck thread.
  call void @lml_test_record(ptr @t_thr_join, i32 0)
  %removed = call i32 @lml_fs_remove(ptr @std_temp)
  call void @lml_exit(i32 1)
  unreachable
after_wait:
  ret void
}

define dso_local void @test_linux_arch_extra() nounwind {
entry:
  call void @thread_x64_contract()
  call void @test_thread_with_wait(ptr @wait_bounded)
  %sys_hi = call i64 @lml_linux_syscall1_by_id(i32 35, i64 0)
  %sys_neg = call i64 @lml_linux_syscall1_by_id(i32 -1, i64 0)
  %hi = icmp eq i64 %sys_hi, -38
  %neg = icmp eq i64 %sys_neg, -38
  %both = and i1 %hi, %neg
  %passed = zext i1 %both to i32
  call void @lml_test_record(ptr @t_thr_l1, i32 %passed)
  call void @test_linux_fs_h1()
  call void @test_linux_std1_regress()
  ret void
}

declare void @lml_futex_wait(ptr, i32)
declare i32 @lml_x64_gettid()
@t_thread_x64 = private unnamed_addr constant [30 x i8] c"thread_x64/platform contracts\00"

define internal void @thread_x64_contract() nounwind {
entry:
  %word = alloca i32, align 4
  store atomic i32 1, ptr %word release, align 4
  ; Mismatched expected value must return without a waker or a timeout.
  call void @lml_futex_wait(ptr %word, i32 0)
  %after = load atomic i32, ptr %word acquire, align 4
  %unchanged = icmp eq i32 %after, 1
  %tid = call i32 @lml_x64_gettid()
  %positive = icmp sgt i32 %tid, 0
  %passed = and i1 %unchanged, %positive
  %result = zext i1 %passed to i32
  call void @lml_test_record(ptr @t_thread_x64, i32 %result)
  ret void
}
