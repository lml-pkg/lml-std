; Linux x86-64: timed futex wait, syscall bounds and filesystem regressions.

declare void @lml_test_record(ptr, i32)
declare ptr @lml_alloc(i64)
declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare ptr @memset(ptr, i32, i64)
declare i32 @lml_thread_spawn(ptr, ptr, ptr, i64)
declare void @lml_thread_join(ptr)
declare hidden i64 @test_linux_read_rss_pages()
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
  call void @test_alloc_mt_stress()
  call void @test_alloc_xthread_reclaim()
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

; ============================================================================
; Multi-threaded allocator stress & cross-thread reclamation tests (Zero-CRT)
; ============================================================================

%struct.LmlThreadX64 = type { ptr, i64, i32, i32 }
%struct.AllocMtArg = type { i32, ptr }
%struct.AllocPcArg = type { i32, ptr, ptr }

@t_alloc_mt = private unnamed_addr constant [23 x i8] c"thread/alloc_mt_stress\00", align 1
@t_alloc_xt = private unnamed_addr constant [29 x i8] c"thread/alloc_xthread_reclaim\00", align 1

@g_mt_sizes = private unnamed_addr constant [16 x i64] [
  i64 32,   i64 64,   i64 96,   i64 128,
  i64 192,  i64 256,  i64 384,  i64 512,
  i64 1024, i64 1536, i64 2048, i64 3072,
  i64 4096, i64 6144, i64 8192, i64 16384
], align 8

@g_pc_sizes = private unnamed_addr constant [8 x i64] [
  i64 32, i64 64, i64 256, i64 512, i64 1024, i64 4096, i64 8192, i64 16384
], align 8

define internal void @alloc_mt_worker(ptr %varg) nounwind {
entry:
  %live = alloca [32 x ptr], align 8
  %live_sz = alloca [32 x i64], align 8
  %live_tag = alloca [32 x i8], align 1
  %tid_p = getelementptr %struct.AllocMtArg, ptr %varg, i64 0, i32 0
  %err_pp = getelementptr %struct.AllocMtArg, ptr %varg, i64 0, i32 1
  %tid = load i32, ptr %tid_p, align 4
  %err_p = load ptr, ptr %err_pp, align 8
  %tid64 = zext i32 %tid to i64
  br label %init_loop
init_loop:
  %z = phi i64 [ 0, %entry ], [ %z1, %init_loop ]
  %zp = getelementptr [32 x ptr], ptr %live, i64 0, i64 %z
  store ptr null, ptr %zp, align 8
  %z1 = add i64 %z, 1
  %zmore = icmp ult i64 %z1, 32
  br i1 %zmore, label %init_loop, label %work_loop

work_loop:
  %i = phi i64 [ 0, %init_loop ], [ %i1, %work_next ]
  %done = icmp uge i64 %i, 4096
  br i1 %done, label %drain_loop, label %work_step
work_step:
  %slot = and i64 %i, 31
  %lp = getelementptr [32 x ptr], ptr %live, i64 0, i64 %slot
  %old = load ptr, ptr %lp, align 8
  %has_old = icmp ne ptr %old, null
  br i1 %has_old, label %verify_old, label %do_alloc
verify_old:
  %lsz_p = getelementptr [32 x i64], ptr %live_sz, i64 0, i64 %slot
  %ltg_p = getelementptr [32 x i8], ptr %live_tag, i64 0, i64 %slot
  %osz = load i64, ptr %lsz_p, align 8
  %otg = load i8, ptr %ltg_p, align 1
  %ob0 = load i8, ptr %old, align 1
  %olast_off = sub i64 %osz, 1
  %olast_p = getelementptr i8, ptr %old, i64 %olast_off
  %ob1 = load i8, ptr %olast_p, align 1
  %m0 = icmp eq i8 %ob0, %otg
  %m1 = icmp eq i8 %ob1, %otg
  %mok = and i1 %m0, %m1
  br i1 %mok, label %free_old, label %rec_old_err
rec_old_err:
  %eo0 = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %free_old
free_old:
  call void @lml_free(ptr %old)
  store ptr null, ptr %lp, align 8
  br label %do_alloc

do_alloc:
  %t5 = mul i64 %tid64, 5
  %mix = add i64 %i, %t5
  %sidx = and i64 %mix, 15
  %sz_p = getelementptr [16 x i64], ptr @g_mt_sizes, i64 0, i64 %sidx
  %sz = load i64, ptr %sz_p, align 8
  %is_odd = and i64 %i, 1
  %use_z = icmp ne i64 %is_odd, 0
  br i1 %use_z, label %call_z, label %call_a
call_z:
  %pz = call ptr @lml_alloc_zero(i64 %sz)
  br label %got_ptr
call_a:
  %pa = call ptr @lml_alloc(i64 %sz)
  br label %got_ptr
got_ptr:
  %p = phi ptr [ %pz, %call_z ], [ %pa, %call_a ]
  %nn = icmp ne ptr %p, null
  br i1 %nn, label %chk_new, label %rec_oom
rec_oom:
  %eo1 = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %work_next
chk_new:
  %p_addr = ptrtoaddr ptr %p to i64
  %low5 = and i64 %p_addr, 31
  %is_sm = icmp ule i64 %sz, 8192
  %exp_low = select i1 %is_sm, i64 0, i64 16
  %al_bad = icmp ne i64 %low5, %exp_low
  br i1 %al_bad, label %rec_al_err, label %chk_zero_opt
rec_al_err:
  %eo2 = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %chk_zero_opt
chk_zero_opt:
  br i1 %use_z, label %verify_z, label %stamp_blk
verify_z:
  %zb0 = load i8, ptr %p, align 1
  %zlast_off = sub i64 %sz, 1
  %zlast_p = getelementptr i8, ptr %p, i64 %zlast_off
  %zb1 = load i8, ptr %zlast_p, align 1
  %zor = or i8 %zb0, %zb1
  %zbad = icmp ne i8 %zor, 0
  br i1 %zbad, label %rec_z_err, label %stamp_blk
rec_z_err:
  %eo3 = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %stamp_blk
stamp_blk:
  %t31 = mul i64 %tid64, 31
  %tv = add i64 %t31, %i
  %t8 = trunc i64 %tv to i8
  %tag = xor i8 %t8, 90
  store i8 %tag, ptr %p, align 1
  %last_off = sub i64 %sz, 1
  %last_p = getelementptr i8, ptr %p, i64 %last_off
  store i8 %tag, ptr %last_p, align 1
  store ptr %p, ptr %lp, align 8
  %lsz_p2 = getelementptr [32 x i64], ptr %live_sz, i64 0, i64 %slot
  %ltg_p2 = getelementptr [32 x i8], ptr %live_tag, i64 0, i64 %slot
  store i64 %sz, ptr %lsz_p2, align 8
  store i8 %tag, ptr %ltg_p2, align 1
  br label %work_next
work_next:
  %i1 = add i64 %i, 1
  br label %work_loop

drain_loop:
  %d = phi i64 [ 0, %work_loop ], [ %d1, %drain_next ]
  %ddone = icmp uge i64 %d, 32
  br i1 %ddone, label %ret_w, label %drain_one
drain_one:
  %dp = getelementptr [32 x ptr], ptr %live, i64 0, i64 %d
  %dptr = load ptr, ptr %dp, align 8
  %dnn = icmp ne ptr %dptr, null
  br i1 %dnn, label %drain_chk, label %drain_next
drain_chk:
  %dsz_p = getelementptr [32 x i64], ptr %live_sz, i64 0, i64 %d
  %dtg_p = getelementptr [32 x i8], ptr %live_tag, i64 0, i64 %d
  %dsz = load i64, ptr %dsz_p, align 8
  %dtg = load i8, ptr %dtg_p, align 1
  %db0 = load i8, ptr %dptr, align 1
  %dlast_off = sub i64 %dsz, 1
  %dlast_p = getelementptr i8, ptr %dptr, i64 %dlast_off
  %db1 = load i8, ptr %dlast_p, align 1
  %dm0 = icmp eq i8 %db0, %dtg
  %dm1 = icmp eq i8 %db1, %dtg
  %dmok = and i1 %dm0, %dm1
  br i1 %dmok, label %drain_free, label %drain_err
drain_err:
  %eo4 = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %drain_free
drain_free:
  call void @lml_free(ptr %dptr)
  br label %drain_next
drain_next:
  %d1 = add i64 %d, 1
  br label %drain_loop
ret_w:
  ret void
}

define internal void @test_alloc_mt_stress() nounwind {
entry:
  %threads = alloca [8 x %struct.LmlThreadX64], align 8
  %args = alloca [8 x %struct.AllocMtArg], align 8
  %errs = alloca i32, align 4
  store atomic i32 0, ptr %errs release, align 4
  br label %spawn_loop
spawn_loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %spawn_loop ]
  %ok_sp = phi i1 [ true, %entry ], [ %ok_sp2, %spawn_loop ]
  %ap = getelementptr [8 x %struct.AllocMtArg], ptr %args, i64 0, i64 %i
  %a_tid = getelementptr %struct.AllocMtArg, ptr %ap, i64 0, i32 0
  %a_err = getelementptr %struct.AllocMtArg, ptr %ap, i64 0, i32 1
  %i32 = trunc i64 %i to i32
  store i32 %i32, ptr %a_tid, align 4
  store ptr %errs, ptr %a_err, align 8
  %tp = getelementptr [8 x %struct.LmlThreadX64], ptr %threads, i64 0, i64 %i
  %rc = call i32 @lml_thread_spawn(ptr %tp, ptr @alloc_mt_worker, ptr %ap, i64 0)
  %sp_ok = icmp ne i32 %rc, 0
  %ok_sp2 = and i1 %ok_sp, %sp_ok
  %i1 = add i64 %i, 1
  %more = icmp ult i64 %i1, 8
  br i1 %more, label %spawn_loop, label %join_loop
join_loop:
  %j = phi i64 [ 0, %spawn_loop ], [ %j1, %join_loop ]
  %tp2 = getelementptr [8 x %struct.LmlThreadX64], ptr %threads, i64 0, i64 %j
  call void @lml_thread_join(ptr %tp2)
  %j1 = add i64 %j, 1
  %jmore = icmp ult i64 %j1, 8
  br i1 %jmore, label %join_loop, label %done
done:
  %ec = load atomic i32, ptr %errs acquire, align 4
  %no_err = icmp eq i32 %ec, 0
  %all = and i1 %ok_sp2, %no_err
  %res = zext i1 %all to i32
  call void @lml_test_record(ptr @t_alloc_mt, i32 %res)
  ret void
}

define internal void @pc_prod_worker(ptr %varg) nounwind {
entry:
  %id_p = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 0
  %arr_pp = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 1
  %err_pp = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 2
  %id = load i32, ptr %id_p, align 4
  %arr = load ptr, ptr %arr_pp, align 8
  %err_p = load ptr, ptr %err_pp, align 8
  %id64 = zext i32 %id to i64
  %base = mul i64 %id64, 1024
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %done = icmp uge i64 %i, 1024
  br i1 %done, label %ret_p, label %one
one:
  %sidx = and i64 %i, 7
  %sz_p = getelementptr [8 x i64], ptr @g_pc_sizes, i64 0, i64 %sidx
  %sz = load i64, ptr %sz_p, align 8
  %p = call ptr @lml_alloc(i64 %sz)
  %idx = add i64 %base, %i
  %sl = getelementptr ptr, ptr %arr, i64 %idx
  store ptr %p, ptr %sl, align 8
  %nn = icmp ne ptr %p, null
  br i1 %nn, label %stamp, label %oom
oom:
  %eo = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %next
stamp:
  %m0 = mul i64 %id64, 37
  %m1 = add i64 %m0, %i
  %t8 = trunc i64 %m1 to i8
  %tag = xor i8 %t8, -91
  store i8 %tag, ptr %p, align 1
  %loff = sub i64 %sz, 1
  %lp = getelementptr i8, ptr %p, i64 %loff
  store i8 %tag, ptr %lp, align 1
  br label %next
next:
  %i1 = add i64 %i, 1
  br label %loop
ret_p:
  ret void
}

define internal void @pc_cons_worker(ptr %varg) nounwind {
entry:
  %id_p = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 0
  %arr_pp = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 1
  %err_pp = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 2
  %id = load i32, ptr %id_p, align 4
  %arr = load ptr, ptr %arr_pp, align 8
  %err_p = load ptr, ptr %err_pp, align 8
  ; Free a different producer's slice: (id + 1) & 3
  %id1 = add i32 %id, 1
  %src_id = and i32 %id1, 3
  %src64 = zext i32 %src_id to i64
  %base = mul i64 %src64, 1024
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %done = icmp uge i64 %i, 1024
  br i1 %done, label %ret_c, label %one
one:
  %idx = add i64 %base, %i
  %sl = getelementptr ptr, ptr %arr, i64 %idx
  %p = load ptr, ptr %sl, align 8
  %nn = icmp ne ptr %p, null
  br i1 %nn, label %verify, label %next
verify:
  %sidx = and i64 %i, 7
  %sz_p = getelementptr [8 x i64], ptr @g_pc_sizes, i64 0, i64 %sidx
  %sz = load i64, ptr %sz_p, align 8
  %m0 = mul i64 %src64, 37
  %m1 = add i64 %m0, %i
  %t8 = trunc i64 %m1 to i8
  %exp = xor i8 %t8, -91
  %b0 = load i8, ptr %p, align 1
  %loff = sub i64 %sz, 1
  %lp = getelementptr i8, ptr %p, i64 %loff
  %b1 = load i8, ptr %lp, align 1
  %ok0 = icmp eq i8 %b0, %exp
  %ok1 = icmp eq i8 %b1, %exp
  %ok = and i1 %ok0, %ok1
  br i1 %ok, label %do_free, label %bad
bad:
  %eo = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %do_free
do_free:
  call void @lml_free(ptr %p)
  br label %next
next:
  %i1 = add i64 %i, 1
  br label %loop
ret_c:
  ret void
}

define internal void @burst_prod_worker_x64(ptr %varg) nounwind {
entry:
  %id_p = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 0
  %arr_pp = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 1
  %err_pp = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 2
  %id = load i32, ptr %id_p, align 4
  %arr = load ptr, ptr %arr_pp, align 8
  %err_p = load ptr, ptr %err_pp, align 8
  %id64 = zext i32 %id to i64
  %base = mul i64 %id64, 32768
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %done = icmp uge i64 %i, 32768
  br i1 %done, label %ret_b, label %one
one:
  %p = call ptr @lml_alloc(i64 64)
  %idx = add i64 %base, %i
  %sl = getelementptr ptr, ptr %arr, i64 %idx
  store ptr %p, ptr %sl, align 8
  %nn = icmp ne ptr %p, null
  br i1 %nn, label %touch, label %oom
oom:
  %eo = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %next
touch:
  %b = trunc i64 %i to i8
  store i8 %b, ptr %p, align 1
  %p63 = getelementptr i8, ptr %p, i64 63
  store i8 %b, ptr %p63, align 1
  br label %next
next:
  %i1 = add i64 %i, 1
  br label %loop
ret_b:
  ret void
}

define internal void @test_alloc_xthread_reclaim() nounwind {
entry:
  %th = alloca [4 x %struct.LmlThreadX64], align 8
  %args = alloca [4 x %struct.AllocPcArg], align 8
  %errs = alloca i32, align 4
  store atomic i32 0, ptr %errs release, align 4
  ; Part A: 4 producers (4096 mixed blocks) -> join -> 4 consumers free remotely
  %arr1 = call ptr @lml_alloc_zero(i64 32768) ; 4096 * 8
  %a1_nn = icmp ne ptr %arr1, null
  br i1 %a1_nn, label %sp_prod1, label %fail
sp_prod1:
  %p1 = phi i64 [ 0, %entry ], [ %p1_n, %sp_prod1 ]
  %ok_p1 = phi i1 [ true, %entry ], [ %ok_p1_n, %sp_prod1 ]
  %ap1 = getelementptr [4 x %struct.AllocPcArg], ptr %args, i64 0, i64 %p1
  %ap1_0 = getelementptr %struct.AllocPcArg, ptr %ap1, i64 0, i32 0
  %ap1_1 = getelementptr %struct.AllocPcArg, ptr %ap1, i64 0, i32 1
  %ap1_2 = getelementptr %struct.AllocPcArg, ptr %ap1, i64 0, i32 2
  %p1_32 = trunc i64 %p1 to i32
  store i32 %p1_32, ptr %ap1_0, align 4
  store ptr %arr1, ptr %ap1_1, align 8
  store ptr %errs, ptr %ap1_2, align 8
  %tp1 = getelementptr [4 x %struct.LmlThreadX64], ptr %th, i64 0, i64 %p1
  %rc1 = call i32 @lml_thread_spawn(ptr %tp1, ptr @pc_prod_worker, ptr %ap1, i64 0)
  %r1_ok = icmp ne i32 %rc1, 0
  %ok_p1_n = and i1 %ok_p1, %r1_ok
  %p1_n = add i64 %p1, 1
  %m_p1 = icmp ult i64 %p1_n, 4
  br i1 %m_p1, label %sp_prod1, label %jn_prod1
jn_prod1:
  %j1 = phi i64 [ 0, %sp_prod1 ], [ %j1_n, %jn_prod1 ]
  %tp1j = getelementptr [4 x %struct.LmlThreadX64], ptr %th, i64 0, i64 %j1
  call void @lml_thread_join(ptr %tp1j)
  %j1_n = add i64 %j1, 1
  %m_j1 = icmp ult i64 %j1_n, 4
  br i1 %m_j1, label %jn_prod1, label %sp_cons1
sp_cons1:
  %c1 = phi i64 [ 0, %jn_prod1 ], [ %c1_n, %sp_cons1 ]
  %ok_c1 = phi i1 [ %ok_p1_n, %jn_prod1 ], [ %ok_c1_n, %sp_cons1 ]
  %ac1 = getelementptr [4 x %struct.AllocPcArg], ptr %args, i64 0, i64 %c1
  %tc1 = getelementptr [4 x %struct.LmlThreadX64], ptr %th, i64 0, i64 %c1
  %rcc1 = call i32 @lml_thread_spawn(ptr %tc1, ptr @pc_cons_worker, ptr %ac1, i64 0)
  %rc1_ok = icmp ne i32 %rcc1, 0
  %ok_c1_n = and i1 %ok_c1, %rc1_ok
  %c1_n = add i64 %c1, 1
  %m_c1 = icmp ult i64 %c1_n, 4
  br i1 %m_c1, label %sp_cons1, label %jn_cons1
jn_cons1:
  %jc1 = phi i64 [ 0, %sp_cons1 ], [ %jc1_n, %jn_cons1 ]
  %tc1j = getelementptr [4 x %struct.LmlThreadX64], ptr %th, i64 0, i64 %jc1
  call void @lml_thread_join(ptr %tc1j)
  %jc1_n = add i64 %jc1, 1
  %m_jc1 = icmp ult i64 %jc1_n, 4
  br i1 %m_jc1, label %jn_cons1, label %part_b

part_b:
  call void @lml_free(ptr %arr1)
  ; Part B: 4 producers allocate 4*32768*64B = 8 MiB and exit; main frees all remotely.
  %arr2 = call ptr @lml_alloc(i64 1048576) ; 131072 * 8
  %a2_nn = icmp ne ptr %arr2, null
  br i1 %a2_nn, label %fault_arr2, label %fail
fault_arr2:
  %fm = call ptr @memset(ptr %arr2, i32 1, i64 1048576)
  %rss0 = call i64 @test_linux_read_rss_pages()
  br label %sp_prod2
sp_prod2:
  %p2 = phi i64 [ 0, %fault_arr2 ], [ %p2_n, %sp_prod2 ]
  %ok_p2 = phi i1 [ %ok_c1_n, %fault_arr2 ], [ %ok_p2_n, %sp_prod2 ]
  %ap2 = getelementptr [4 x %struct.AllocPcArg], ptr %args, i64 0, i64 %p2
  %ap2_0 = getelementptr %struct.AllocPcArg, ptr %ap2, i64 0, i32 0
  %ap2_1 = getelementptr %struct.AllocPcArg, ptr %ap2, i64 0, i32 1
  %ap2_2 = getelementptr %struct.AllocPcArg, ptr %ap2, i64 0, i32 2
  %p2_32 = trunc i64 %p2 to i32
  store i32 %p2_32, ptr %ap2_0, align 4
  store ptr %arr2, ptr %ap2_1, align 8
  store ptr %errs, ptr %ap2_2, align 8
  %tp2 = getelementptr [4 x %struct.LmlThreadX64], ptr %th, i64 0, i64 %p2
  %rc2 = call i32 @lml_thread_spawn(ptr %tp2, ptr @burst_prod_worker_x64, ptr %ap2, i64 0)
  %r2_ok = icmp ne i32 %rc2, 0
  %ok_p2_n = and i1 %ok_p2, %r2_ok
  %p2_n = add i64 %p2, 1
  %m_p2 = icmp ult i64 %p2_n, 4
  br i1 %m_p2, label %sp_prod2, label %jn_prod2
jn_prod2:
  %j2 = phi i64 [ 0, %sp_prod2 ], [ %j2_n, %jn_prod2 ]
  %tp2j = getelementptr [4 x %struct.LmlThreadX64], ptr %th, i64 0, i64 %j2
  call void @lml_thread_join(ptr %tp2j)
  %j2_n = add i64 %j2, 1
  %m_j2 = icmp ult i64 %j2_n, 4
  br i1 %m_j2, label %jn_prod2, label %snap_peak
snap_peak:
  %rss_peak = call i64 @test_linux_read_rss_pages()
  br label %free_all2
free_all2:
  %f2 = phi i64 [ 0, %snap_peak ], [ %f2_n, %free_all2 ]
  %fsl2 = getelementptr ptr, ptr %arr2, i64 %f2
  %fp2 = load ptr, ptr %fsl2, align 8
  call void @lml_free(ptr %fp2)
  %f2_n = add i64 %f2, 1
  %m_f2 = icmp ult i64 %f2_n, 131072
  br i1 %m_f2, label %free_all2, label %snap_after
snap_after:
  %rss_after = call i64 @test_linux_read_rss_pages()
  call void @lml_free(ptr %arr2)
  %ec = load atomic i32, ptr %errs acquire, align 4
  %no_err = icmp eq i32 %ec, 0
  %base_ok = and i1 %ok_p2_n, %no_err
  %has_proc = icmp sgt i64 %rss0, 0
  br i1 %has_proc, label %chk_rss, label %fin_no_proc
chk_rss:
  %peak_d = sub i64 %rss_peak, %rss0
  %after_d = sub i64 %rss_after, %rss0
  %grew = icmp sgt i64 %peak_d, 64
  %after_le = icmp sle i64 %after_d, 0
  %after_4x = mul i64 %after_d, 4
  %reclaimed = icmp slt i64 %after_4x, %peak_d
  %low_after = or i1 %after_le, %reclaimed
  %rss_ok = and i1 %grew, %low_after
  %all = and i1 %base_ok, %rss_ok
  %res = zext i1 %all to i32
  call void @lml_test_record(ptr @t_alloc_xt, i32 %res)
  ret void
fin_no_proc:
  %res_np = zext i1 %base_ok to i32
  call void @lml_test_record(ptr @t_alloc_xt, i32 %res_np)
  ret void
fail:
  call void @lml_test_record(ptr @t_alloc_xt, i32 0)
  ret void
}
