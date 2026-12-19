; tests/test_thread_x64.ll -- Linux x86_64 tests for lml/thread (threads, futex,
; monotonic clock, sleep, ParallelFor, ParallelFor2D) plus C3, H2, and L1 regressions.

%struct.LmlThread = type { ptr, i64, i32, i32 }
; Nested test context: { i32 expected_tid, ptr mismatches, ptr inner_count }
%struct.NestedCtx = type { i32, ptr, ptr }
; Outer test context: { ptr mismatches, ptr inner_count, ptr workers_seen }
%struct.OuterCtx = type { ptr, ptr, ptr }
; Overflow test context: { ptr total_count, ptr bad_count }
%struct.OvfCtx = type { ptr, ptr }
; Concurrent external test context: { ptr tid0_active, ptr tid0_coll, ptr work_sum }
%struct.ExtCtx = type { ptr, ptr, ptr, i64 } ; last field is the start barrier

declare void @lml_test_record(ptr, i32)
declare i32 @lml_thread_affinity_cpu_count()
declare i64 @lml_time_monotonic_ns()
declare double @lml_time_monotonic_sec()
declare void @lml_time_sleep_ns(i64)
declare void @lml_thread_yield()
declare i32 @lml_thread_spawn(ptr, ptr, ptr, i64)
declare void @lml_thread_join(ptr)
declare void @lml_exit(i32)
declare i64 @lml_linux_syscall4_by_id(i32, i64, i64, i64, i64)
declare void @lml_futex_wake(ptr, i32)
declare void @lml_parallel_init(i32)
declare void @lml_parallel_cleanup()
declare i32 @lml_parallel_num_threads()
declare void @lml_parallel_for(i64, i64, i64, ptr, ptr)
declare void @lml_parallel_for_2d(i32, i32, i32, i32, ptr, ptr)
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

@t_thr_time = private unnamed_addr constant [25 x i8] c"thread/cpus_and_clock_ns\00", align 1
@t_thr_join = private unnamed_addr constant [24 x i8] c"thread/spawn_join_futex\00", align 1
@t_thr_par = private unnamed_addr constant [25 x i8] c"thread/parallel_for_1d2d\00", align 1
@t_thr_c3 = private unnamed_addr constant [24 x i8] c"thread/c3_ovf_i64_i322d\00", align 1
@t_thr_h2 = private unnamed_addr constant [25 x i8] c"thread/h2_nested_and_ext\00", align 1
@t_thr_l1 = private unnamed_addr constant [27 x i8] c"thread/l1_yield_reinit_sys\00", align 1
@t_fs_h1 = private unnamed_addr constant [23 x i8] c"fs/h1_symlink_longpath\00", align 1
@t_fs_h2 = private unnamed_addr constant [23 x i8] c"fs/std1_h2_fd64_reject\00", align 1
@t_fs_h3 = private unnamed_addr constant [25 x i8] c"fs/std1_h3_umask_respect\00", align 1
@t_thr_m5 = private unnamed_addr constant [27 x i8] c"thread/std1_m5_null_guards\00", align 1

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

define internal void @worker_inc(ptr %arg) nounwind {
entry:
  call void @lml_thread_yield()
  %prev = atomicrmw add ptr %arg, i32 42 seq_cst, align 4
  call void @lml_futex_wake(ptr %arg, i32 1)
  ret void
}

define internal void @pf1d_cb(i64 %start, i64 %end, i32 %tid, ptr %ctx) nounwind {
entry:
  br label %loop
loop:
  %i = phi i64 [ %start, %entry ], [ %i1, %body ]
  %sum = phi i64 [ 0, %entry ], [ %sum1, %body ]
  %done = icmp sge i64 %i, %end
  br i1 %done, label %finish, label %body
body:
  %sum1 = add i64 %sum, %i
  %i1 = add i64 %i, 1
  br label %loop
finish:
  %old = atomicrmw add ptr %ctx, i64 %sum seq_cst, align 8
  ret void
}

define internal void @pf2d_cb(i32 %x0, i32 %y0, i32 %x1, i32 %y1, i32 %tid, ptr %ctx) nounwind {
entry:
  %dx32 = sub i32 %x1, %x0
  %dy32 = sub i32 %y1, %y0
  %dx = sext i32 %dx32 to i64
  %dy = sext i32 %dy32 to i64
  %area = mul i64 %dx, %dy
  %old = atomicrmw add ptr %ctx, i64 %area seq_cst, align 8
  ret void
}

; C3: 1D range near INT64_MAX
define internal void @c3_1d_cb(i64 %s, i64 %e, i32 %tid, ptr %vctx) nounwind {
entry:
  %cp = getelementptr %struct.OvfCtx, ptr %vctx, i64 0, i32 0
  %bp = getelementptr %struct.OvfCtx, ptr %vctx, i64 0, i32 1
  %cnt_p = load ptr, ptr %cp, align 8
  %bad_p = load ptr, ptr %bp, align 8
  %b1 = icmp sle i64 %e, %s
  %b2 = icmp slt i64 %s, 9223372036854775797 ; INT64_MAX - 10
  %bad = or i1 %b1, %b2
  br i1 %bad, label %mark_bad, label %add_ok
mark_bad:
  %bo = atomicrmw add ptr %bad_p, i64 1 seq_cst, align 8
  br label %add_ok
add_ok:
  %d = sub i64 %e, %s
  %co = atomicrmw add ptr %cnt_p, i64 %d seq_cst, align 8
  ret void
}

; C3: 2D range near INT32_MAX
define internal void @c3_2d_cb(i32 %x0, i32 %y0, i32 %x1, i32 %y1, i32 %tid, ptr %vctx) nounwind {
entry:
  %cp = getelementptr %struct.OvfCtx, ptr %vctx, i64 0, i32 0
  %bp = getelementptr %struct.OvfCtx, ptr %vctx, i64 0, i32 1
  %cnt_p = load ptr, ptr %cp, align 8
  %bad_p = load ptr, ptr %bp, align 8
  %b1 = icmp sle i32 %x1, %x0
  %b2 = icmp sle i32 %y1, %y0
  %b3 = icmp slt i32 %x0, 2147483627 ; INT32_MAX - 20
  %b4 = icmp slt i32 %y0, 2147483627
  %ba = or i1 %b1, %b2
  %bb = or i1 %b3, %b4
  %bad = or i1 %ba, %bb
  br i1 %bad, label %mark_bad, label %add_ok
mark_bad:
  %bo = atomicrmw add ptr %bad_p, i64 1 seq_cst, align 8
  br label %add_ok
add_ok:
  %dx32 = sub i32 %x1, %x0
  %dy32 = sub i32 %y1, %y0
  %dx = sext i32 %dx32 to i64
  %dy = sext i32 %dy32 to i64
  %area = mul i64 %dx, %dy
  %co = atomicrmw add ptr %cnt_p, i64 %area seq_cst, align 8
  ret void
}

; H2: nested ParallelFor inner callback
define internal void @h2_inner_cb(i64 %s, i64 %e, i32 %tid, ptr %vctx) nounwind {
entry:
  %ep = getelementptr %struct.NestedCtx, ptr %vctx, i64 0, i32 0
  %mp = getelementptr %struct.NestedCtx, ptr %vctx, i64 0, i32 1
  %ip = getelementptr %struct.NestedCtx, ptr %vctx, i64 0, i32 2
  %exp = load i32, ptr %ep, align 4
  %mis_p = load ptr, ptr %mp, align 8
  %ic_p = load ptr, ptr %ip, align 8
  %wrong = icmp ne i32 %tid, %exp
  br i1 %wrong, label %rec_mis, label %add_cnt
rec_mis:
  %mo = atomicrmw add ptr %mis_p, i64 1 seq_cst, align 8
  br label %add_cnt
add_cnt:
  %d = sub i64 %e, %s
  %co = atomicrmw add ptr %ic_p, i64 %d seq_cst, align 8
  ret void
}

; Wait for a participant without making a missing worker hang the suite.
define internal i1 @await_count(ptr %p, i64 %target) nounwind {
entry:
  %start = call i64 @lml_time_monotonic_ns()
  br label %check
check:
  %seen = load atomic i64, ptr %p acquire, align 8
  %ready = icmp uge i64 %seen, %target
  br i1 %ready, label %done, label %pause
pause:
  call void @lml_thread_yield()
  %now = call i64 @lml_time_monotonic_ns()
  %elapsed = sub i64 %now, %start
  %expired = icmp uge i64 %elapsed, 2000000000
  br i1 %expired, label %done, label %check
done:
  ret i1 %ready
}

; The unsigned span is UINT64_MAX. Only three reservations are valid.
@t_wide = private constant [24 x i8] c"thread/wide_and_cleanup\00"
define internal void @wide_cb(i64 %s, i64 %e, i32 %tid, ptr %mask) nounwind {
entry:
  %a = icmp eq i64 %s, -9223372036854775808
  %b = icmp eq i64 %s, -1
  %c = icmp eq i64 %s, 9223372036854775806
  %ab_end = select i1 %a, i64 -1, i64 9223372036854775806
  %expected = select i1 %c, i64 9223372036854775807, i64 %ab_end
  %valid = icmp eq i64 %expected, %e
  %bc = select i1 %b, i32 2, i32 0
  %ab = select i1 %a, i32 1, i32 %bc
  %bit = select i1 %c, i32 4, i32 %ab
  %prev = atomicrmw or ptr %mask, i32 %bit acq_rel, align 4
  %again = and i32 %prev, %bit
  %new = icmp eq i32 %again, 0
  %known = icmp ne i32 %bit, 0
  %unique = and i1 %new, %known
  %ok = and i1 %unique, %valid
  br i1 %ok, label %done, label %wrapped
wrapped:
  ; A wrapping scheduler may otherwise issue duplicate chunks forever.
  call void @lml_test_record(ptr @t_wide, i32 0)
  %removed = call i32 @lml_fs_remove(ptr @std_temp)
  call void @lml_exit(i32 1)
  unreachable
done:
  ret void
}

; A second external caller starts cleanup while the caller callback is live.
; Phase 1 = callback entered, 2 = cleanup starting, 3 = callback leaving,
; 4 = cleanup returned after the callback. A timeout leaves the phase short.
define internal void @cleanup_worker(ptr %phase) nounwind {
entry:
  %active = call i1 @await_count(ptr %phase, i64 1)
  br i1 %active, label %cleanup, label %done
cleanup:
  store atomic i64 2, ptr %phase release, align 8
  call void @lml_parallel_cleanup()
  %finished = cmpxchg ptr %phase, i64 3, i64 4 acq_rel acquire, align 8
  br label %done
done:
  ret void
}

define internal void @cleanup_cb(i64 %s, i64 %e, i32 %tid, ptr %phase) nounwind {
entry:
  store atomic i64 1, ptr %phase release, align 8
  %started = call i1 @await_count(ptr %phase, i64 2)
  br i1 %started, label %check, label %done
check:
  call void @lml_parallel_cleanup()
  call void @lml_parallel_init(i32 1)
  %nt = call i32 @lml_parallel_num_threads()
  %intact = icmp eq i32 %nt, 4
  br i1 %intact, label %leave, label %done
leave:
  store atomic i64 3, ptr %phase release, align 8
  br label %done
done:
  ret void
}

; H2: nested ParallelFor outer callback
define internal void @h2_outer_cb(i64 %s, i64 %e, i32 %tid, ptr %vctx) nounwind {
entry:
  %nc = alloca %struct.NestedCtx, align 8
  %mp = getelementptr %struct.OuterCtx, ptr %vctx, i64 0, i32 0
  %ip = getelementptr %struct.OuterCtx, ptr %vctx, i64 0, i32 1
  %wp = getelementptr %struct.OuterCtx, ptr %vctx, i64 0, i32 2
  %mis_p = load ptr, ptr %mp, align 8
  %ic_p = load ptr, ptr %ip, align 8
  %ws_p = load ptr, ptr %wp, align 8
  %is_w = icmp sgt i32 %tid, 0
  br i1 %is_w, label %inc_w, label %wait_worker
wait_worker:
  %present = call i1 @await_count(ptr %ws_p, i64 1)
  br i1 %present, label %do_nest, label %missed
missed:
  %miss = atomicrmw add ptr %mis_p, i64 1 seq_cst, align 8
  store atomic i64 -1, ptr %ws_p release, align 8
  ret void
inc_w:
  %wo = atomicrmw add ptr %ws_p, i64 1 seq_cst, align 8
  br label %do_nest
do_nest:
  ; Lifecycle operations are ignored for both caller and worker callbacks.
  call void @lml_parallel_cleanup()
  call void @lml_parallel_init(i32 1)
  %n0 = getelementptr %struct.NestedCtx, ptr %nc, i64 0, i32 0
  %n1 = getelementptr %struct.NestedCtx, ptr %nc, i64 0, i32 1
  %n2 = getelementptr %struct.NestedCtx, ptr %nc, i64 0, i32 2
  store i32 %tid, ptr %n0, align 4
  store ptr %mis_p, ptr %n1, align 8
  store ptr %ic_p, ptr %n2, align 8
  call void @lml_parallel_for(i64 0, i64 8, i64 2, ptr @h2_inner_cb, ptr %nc)
  call void @lml_parallel_for(i64 0, i64 1, i64 1, ptr @h2_inner_cb, ptr %nc)
  ret void
}

; H2: concurrent external callers verifying zero tid=0 collision
define internal void @h2_ext_cb(i64 %s, i64 %e, i32 %tid, ptr %vctx) nounwind {
entry:
  %ap = getelementptr %struct.ExtCtx, ptr %vctx, i64 0, i32 0
  %cp = getelementptr %struct.ExtCtx, ptr %vctx, i64 0, i32 1
  %sp = getelementptr %struct.ExtCtx, ptr %vctx, i64 0, i32 2
  %act_p = load ptr, ptr %ap, align 8
  %col_p = load ptr, ptr %cp, align 8
  %sum_p = load ptr, ptr %sp, align 8
  %is0 = icmp eq i32 %tid, 0
  br i1 %is0, label %chk0, label %add_sum
chk0:
  %prev = atomicrmw add ptr %act_p, i32 1 seq_cst, align 4
  %coll = icmp ne i32 %prev, 0
  br i1 %coll, label %rec_coll, label %spin
rec_coll:
  %co = atomicrmw add ptr %col_p, i32 1 seq_cst, align 4
  br label %spin
spin:
  call void @lml_thread_yield()
  %sub = atomicrmw sub ptr %act_p, i32 1 seq_cst, align 4
  br label %add_sum
add_sum:
  %d = sub i64 %e, %s
  %so = atomicrmw add ptr %sum_p, i64 %d seq_cst, align 8
  ret void
}

define internal void @h2_ext_worker(ptr %vctx) nounwind {
entry:
  %gate = getelementptr %struct.ExtCtx, ptr %vctx, i64 0, i32 3
  %old = atomicrmw add ptr %gate, i64 1 acq_rel, align 8
  %ready = call i1 @await_count(ptr %gate, i64 2)
  br i1 %ready, label %loop, label %done
loop:
  %r = phi i32 [ 0, %entry ], [ %r1, %loop ]
  call void @lml_parallel_for(i64 0, i64 64, i64 8, ptr @h2_ext_cb, ptr %vctx)
  call void @lml_parallel_for(i64 0, i64 1, i64 1, ptr @h2_ext_cb, ptr %vctx)
  %r1 = add i32 %r, 1
  %more = icmp slt i32 %r1, 20
  br i1 %more, label %loop, label %done
done:
  ret void
}

define internal void @test_linux_fs_h1() nounwind {
entry:
  %base = alloca [1100 x i8], align 1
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
  %th_z = alloca %struct.LmlThread, align 8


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

  ; STD1-M5: lml_thread_spawn/join null guards + zeroing out_thread on early/mmap failure
  %sp_no = call i32 @lml_thread_spawn(ptr null, ptr @worker_inc, ptr null, i64 0)
  call void @lml_thread_join(ptr null)
  %tf0 = getelementptr %struct.LmlThread, ptr %th_z, i64 0, i32 0
  %tf1 = getelementptr %struct.LmlThread, ptr %th_z, i64 0, i32 1
  %tf2 = getelementptr %struct.LmlThread, ptr %th_z, i64 0, i32 2
  %tf3 = getelementptr %struct.LmlThread, ptr %th_z, i64 0, i32 3
  store ptr inttoptr (i64 4660 to ptr), ptr %tf0, align 8
  store i64 999, ptr %tf1, align 8
  store i32 77, ptr %tf2, align 4
  store i32 88, ptr %tf3, align 4
  %sp_nf = call i32 @lml_thread_spawn(ptr %th_z, ptr null, ptr null, i64 0)
  %z0 = load ptr, ptr %tf0, align 8
  %z1 = load i64, ptr %tf1, align 8
  %z2 = load i32, ptr %tf2, align 4
  %z3 = load i32, ptr %tf3, align 4
  call void @lml_thread_join(ptr %th_z)
  ; Also verify huge stack_bytes failure leaves out_thread cleanly zeroed
  store ptr inttoptr (i64 4660 to ptr), ptr %tf0, align 8
  store i64 999, ptr %tf1, align 8
  %sp_ovf = call i32 @lml_thread_spawn(ptr %th_z, ptr @worker_inc, ptr null, i64 9223372036854775807)
  %z4 = load ptr, ptr %tf0, align 8
  %z5 = load i64, ptr %tf1, align 8
  call void @lml_thread_join(ptr %th_z)
  %m5_1 = icmp eq i32 %sp_no, 0
  %m5_2 = icmp eq i32 %sp_nf, 0
  %m5_3 = icmp eq ptr %z0, null
  %m5_4 = icmp eq i64 %z1, 0
  %m5_5 = icmp eq i32 %z2, 0
  %m5_6 = icmp eq i32 %z3, 0
  %m5_7 = icmp eq i32 %sp_ovf, 0
  %m5_8 = icmp eq ptr %z4, null
  %m5_9 = icmp eq i64 %z5, 0
  %m5a = and i1 %m5_1, %m5_2
  %m5b = and i1 %m5_3, %m5_4
  %m5c = and i1 %m5_5, %m5_6
  %m5d = and i1 %m5_7, %m5_8
  %m5e = and i1 %m5a, %m5b
  %m5f = and i1 %m5c, %m5d
  %m5g = and i1 %m5e, %m5f
  %m5_ok = and i1 %m5g, %m5_9
  %m5_oki = zext i1 %m5_ok to i32
  call void @lml_test_record(ptr @t_thr_m5, i32 %m5_oki)
  ret void
}

define dso_local void @test_linux_arch_extra() nounwind {
entry:
  call void @thread_x64_contract()
  %th = alloca %struct.LmlThread, align 8
  %th_ext = alloca %struct.LmlThread, align 8
  %val = alloca i32, align 4
  %acc1 = alloca i64, align 8
  %acc2 = alloca i64, align 8
  %ovf_cnt1 = alloca i64, align 8
  %ovf_bad1 = alloca i64, align 8
  %ovf_cnt2 = alloca i64, align 8
  %ovf_bad2 = alloca i64, align 8
  %ovf_ctx1 = alloca %struct.OvfCtx, align 8
  %ovf_ctx2 = alloca %struct.OvfCtx, align 8
  %nest_mis = alloca i64, align 8
  %nest_cnt = alloca i64, align 8
  %nest_ws = alloca i64, align 8
  %out_ctx = alloca %struct.OuterCtx, align 8
  %ext_act = alloca i32, align 4
  %ext_col = alloca i32, align 4
  %ext_sum = alloca i64, align 8
  %timeout = alloca [2 x i64], align 8
  %mask = alloca i32, align 4
  %phase = alloca i64, align 8
  %ext_ctx = alloca %struct.ExtCtx, align 8

  ; 1. num_cpus + monotonic clock + sleep
  %nc = call i32 @lml_thread_affinity_cpu_count()
  %t0 = call i64 @lml_time_monotonic_ns()
  call void @lml_time_sleep_ns(i64 2000000) ; 2 ms
  %t1 = call i64 @lml_time_monotonic_ns()
  %ts = call double @lml_time_monotonic_sec()
  %c_ok = icmp sge i32 %nc, 1
  %dt = sub i64 %t1, %t0
  %t_ok = icmp sgt i64 %dt, 0
  %s_ok = fcmp ogt double %ts, 0.0
  %ct0 = and i1 %c_ok, %t_ok
  %ct_ok = and i1 %ct0, %s_ok
  %ct_i = zext i1 %ct_ok to i32
  call void @lml_test_record(ptr @t_thr_time, i32 %ct_i)

  ; 2. spawn + futex_wait + yield + join
  store atomic i32 0, ptr %val release, align 4
  %sp = call i32 @lml_thread_spawn(ptr %th, ptr @worker_inc, ptr %val, i64 0)
  %start_wait = call i64 @lml_time_monotonic_ns()
  %sp_ok = icmp ne i32 %sp, 0
  br i1 %sp_ok, label %wait_val, label %spawn_failed
spawn_failed:
  call void @lml_test_record(ptr @t_thr_join, i32 0)
  br label %pool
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
  call void @lml_thread_join(ptr %th)
  %fv = load atomic i32, ptr %val acquire, align 4
  %fv_ok = icmp eq i32 %fv, 42
  %sj_ok = and i1 %sp_ok, %fv_ok
  %sj_i = zext i1 %sj_ok to i32
  call void @lml_test_record(ptr @t_thr_join, i32 %sj_i)

  br label %pool
pool:
  ; 3. ParallelFor (sum 0..999 = 499500) + ParallelFor2D (64x48 = 3072)
  call void @lml_parallel_init(i32 4)
  %nt = call i32 @lml_parallel_num_threads()
  store atomic i64 0, ptr %acc1 release, align 8
  store atomic i64 0, ptr %acc2 release, align 8
  call void @lml_parallel_for(i64 0, i64 1000, i64 17, ptr @pf1d_cb, ptr %acc1)
  call void @lml_parallel_for_2d(i32 0, i32 0, i32 64, i32 48, ptr @pf2d_cb, ptr %acc2)
  %v1 = load atomic i64, ptr %acc1 acquire, align 8
  %v2 = load atomic i64, ptr %acc2 acquire, align 8
  %nt_ok = icmp eq i32 %nt, 4
  %v1_ok = icmp eq i64 %v1, 499500
  %v2_ok = icmp eq i64 %v2, 3072
  %p0 = and i1 %nt_ok, %v1_ok
  %p_ok = and i1 %p0, %v2_ok
  %p_i = zext i1 %p_ok to i32
  call void @lml_test_record(ptr @t_thr_par, i32 %p_i)

  ; 4. C3 regression: INT64_MAX 1D & INT32_MAX 2D overflow bounds
  store atomic i64 0, ptr %ovf_cnt1 release, align 8
  store atomic i64 0, ptr %ovf_bad1 release, align 8
  %o10 = getelementptr %struct.OvfCtx, ptr %ovf_ctx1, i64 0, i32 0
  %o11 = getelementptr %struct.OvfCtx, ptr %ovf_ctx1, i64 0, i32 1
  store ptr %ovf_cnt1, ptr %o10, align 8
  store ptr %ovf_bad1, ptr %o11, align 8
  call void @lml_parallel_for(i64 9223372036854775797, i64 9223372036854775807, i64 4, ptr @c3_1d_cb, ptr %ovf_ctx1)

  store atomic i64 0, ptr %ovf_cnt2 release, align 8
  store atomic i64 0, ptr %ovf_bad2 release, align 8
  %o20 = getelementptr %struct.OvfCtx, ptr %ovf_ctx2, i64 0, i32 0
  %o21 = getelementptr %struct.OvfCtx, ptr %ovf_ctx2, i64 0, i32 1
  store ptr %ovf_cnt2, ptr %o20, align 8
  store ptr %ovf_bad2, ptr %o21, align 8
  call void @lml_parallel_for_2d(i32 2147483627, i32 2147483627, i32 2147483647, i32 2147483647, ptr @c3_2d_cb, ptr %ovf_ctx2)

  %c3c1 = load atomic i64, ptr %ovf_cnt1 acquire, align 8
  %c3b1 = load atomic i64, ptr %ovf_bad1 acquire, align 8
  %c3c2 = load atomic i64, ptr %ovf_cnt2 acquire, align 8
  %c3b2 = load atomic i64, ptr %ovf_bad2 acquire, align 8
  %k_c1 = icmp eq i64 %c3c1, 10
  %k_b1 = icmp eq i64 %c3b1, 0
  %k_c2 = icmp eq i64 %c3c2, 400
  %k_b2 = icmp eq i64 %c3b2, 0
  %ka = and i1 %k_c1, %k_b1
  %kb = and i1 %k_c2, %k_b2
  %c3_ok = and i1 %ka, %kb
  %c3_i = zext i1 %c3_ok to i32
  call void @lml_test_record(ptr @t_thr_c3, i32 %c3_i)

  ; 5. H2 regression: nested ParallelFor preserves worker tid + external callers serialize tid=0
  store atomic i64 0, ptr %nest_mis release, align 8
  store atomic i64 0, ptr %nest_cnt release, align 8
  store atomic i64 0, ptr %nest_ws release, align 8
  %oc0 = getelementptr %struct.OuterCtx, ptr %out_ctx, i64 0, i32 0
  %oc1 = getelementptr %struct.OuterCtx, ptr %out_ctx, i64 0, i32 1
  %oc2 = getelementptr %struct.OuterCtx, ptr %out_ctx, i64 0, i32 2
  store ptr %nest_mis, ptr %oc0, align 8
  store ptr %nest_cnt, ptr %oc1, align 8
  store ptr %nest_ws, ptr %oc2, align 8
  call void @lml_parallel_for(i64 0, i64 32, i64 1, ptr @h2_outer_cb, ptr %out_ctx)

  store atomic i32 0, ptr %ext_act release, align 4
  store atomic i32 0, ptr %ext_col release, align 4
  store atomic i64 0, ptr %ext_sum release, align 8
  %ec0 = getelementptr %struct.ExtCtx, ptr %ext_ctx, i64 0, i32 0
  %ec1 = getelementptr %struct.ExtCtx, ptr %ext_ctx, i64 0, i32 1
  %ec2 = getelementptr %struct.ExtCtx, ptr %ext_ctx, i64 0, i32 2
  store ptr %ext_act, ptr %ec0, align 8
  store ptr %ext_col, ptr %ec1, align 8
  store ptr %ext_sum, ptr %ec2, align 8
  %gate = getelementptr %struct.ExtCtx, ptr %ext_ctx, i64 0, i32 3
  store atomic i64 0, ptr %gate release, align 8
  %sp2 = call i32 @lml_thread_spawn(ptr %th_ext, ptr @h2_ext_worker, ptr %ext_ctx, i64 0)
  %spawned = icmp ne i32 %sp2, 0
  br i1 %spawned, label %compete, label %results
compete:
  call void @h2_ext_worker(ptr %ext_ctx)
  call void @lml_thread_join(ptr %th_ext)

  br label %results
results:
  %workers = load atomic i64, ptr %nest_ws acquire, align 8
  %participated = icmp ugt i64 %workers, 0
  %nmis = load atomic i64, ptr %nest_mis acquire, align 8
  %ncnt = load atomic i64, ptr %nest_cnt acquire, align 8
  %ecol = load atomic i32, ptr %ext_col acquire, align 4
  %esum = load atomic i64, ptr %ext_sum acquire, align 8
  %h2_1 = icmp eq i64 %nmis, 0
  %h2_2 = icmp eq i64 %ncnt, 288 ; 32 * (8 + 1)
  %h2_3 = and i1 %spawned, %participated
  %h2_4 = icmp eq i32 %ecol, 0
  %h2_5 = icmp eq i64 %esum, 2600 ; 2 threads * 20 rounds * (64 + 1)
  %h2a = and i1 %h2_1, %h2_2
  %h2b = and i1 %h2_3, %h2_4
  %h2c = and i1 %h2a, %h2b
  %h2_ok = and i1 %h2c, %h2_5
  %h2_i = zext i1 %h2_ok to i32
  call void @lml_test_record(ptr @t_thr_h2, i32 %h2_i)

  store atomic i32 0, ptr %mask release, align 4
  call void @lml_parallel_for(i64 -9223372036854775808, i64 9223372036854775807, i64 9223372036854775807, ptr @wide_cb, ptr %mask)
  store atomic i64 0, ptr %phase release, align 8
  %sp3 = call i32 @lml_thread_spawn(ptr %th_ext, ptr @cleanup_worker, ptr %phase, i64 0)
  %launched = icmp ne i32 %sp3, 0
  br i1 %launched, label %race, label %cleanup
race:
  ; A one-chunk job always runs on ID 0.
  call void @lml_parallel_for(i64 0, i64 1, i64 1, ptr @cleanup_cb, ptr %phase)
  call void @lml_thread_join(ptr %th_ext)
  br label %cleanup
cleanup:
  %state = load atomic i64, ptr %phase acquire, align 8
  %final = call i32 @lml_parallel_num_threads()
  %stopped = icmp eq i32 %final, 1
  call void @lml_parallel_cleanup()
  %after = call i32 @lml_parallel_num_threads()
  %bits = load atomic i32, ptr %mask acquire, align 4
  %all = icmp eq i32 %bits, 7
  %ordered = icmp eq i64 %state, 4
  %intact = and i1 %ordered, %stopped
  %clean = icmp eq i32 %after, 1
  %safe = and i1 %intact, %clean
  %wide = and i1 %safe, %all
  %wide_i = zext i1 %wide to i32
  call void @lml_test_record(ptr @t_wide, i32 %wide_i)

  ; 6. L1 regression: pool re-init + Linux syscall bounds check (id >= 30 / id < 0 -> -ENOSYS)
  call void @lml_parallel_init(i32 2)
  %nt2 = call i32 @lml_parallel_num_threads()
  store atomic i64 0, ptr %acc1 release, align 8
  call void @lml_parallel_for(i64 0, i64 100, i64 10, ptr @pf1d_cb, ptr %acc1)
  call void @lml_parallel_cleanup()
  %re_sum = load atomic i64, ptr %acc1 acquire, align 8
  %sys_hi = call i64 @lml_linux_syscall1_by_id(i32 35, i64 0)
  %sys_neg = call i64 @lml_linux_syscall1_by_id(i32 -1, i64 0)
  %l1_1 = icmp eq i32 %nt2, 2
  %l1_2 = icmp eq i64 %re_sum, 4950
  %l1_3 = icmp eq i64 %sys_hi, -38
  %l1_4 = icmp eq i64 %sys_neg, -38
  %l1a = and i1 %l1_1, %l1_2
  %l1b = and i1 %l1_3, %l1_4
  %l1_ok = and i1 %l1a, %l1b
  %l1_i = zext i1 %l1_ok to i32
  call void @lml_test_record(ptr @t_thr_l1, i32 %l1_i)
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
