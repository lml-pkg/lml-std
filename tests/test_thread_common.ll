; tests/test_thread_common.ll -- Portable 5-target tests for lml/thread
; (threads, futex, monotonic clock, sleep, ParallelFor, ParallelFor2D, overflow/nested/cleanup/null-guard).

%struct.LmlThread = type { ptr, i64, i32, i32 }
%struct.NestedCtx = type { i32, ptr, ptr }
%struct.OuterCtx = type { ptr, ptr, ptr }
%struct.OvfCtx = type { ptr, ptr }
%struct.ExtCtx = type { ptr, ptr, ptr, i64 }

declare void @lml_test_record(ptr, i32)
declare i32 @lml_thread_affinity_cpu_count()
declare i64 @lml_time_monotonic_ns()
declare double @lml_time_monotonic_sec()
declare void @lml_time_sleep_ns(i64)
declare void @lml_thread_yield()
declare i64 @lml_thread_current_id()
declare i32 @lml_thread_spawn(ptr, ptr, ptr, i64)
declare void @lml_thread_join(ptr)
declare void @lml_futex_wait(ptr, i32)
declare void @lml_futex_wake(ptr, i32)
declare void @lml_parallel_init(i32)
declare void @lml_parallel_cleanup()
declare i32 @lml_parallel_num_threads()
declare void @lml_parallel_for(i64, i64, i64, ptr, ptr)
declare void @lml_parallel_for_2d(i32, i32, i32, i32, ptr, ptr)
declare void @lml_exit(i32)
declare i32 @lml_fs_remove(ptr)
@std_temp = external global [1024 x i8]

@tc_time = private unnamed_addr constant [25 x i8] c"thread/cpus_and_clock_ns\00", align 1
@tc_join = private unnamed_addr constant [24 x i8] c"thread/spawn_join_futex\00", align 1
@tc_par = private unnamed_addr constant [25 x i8] c"thread/parallel_for_1d2d\00", align 1
@tc_c3 = private unnamed_addr constant [24 x i8] c"thread/c3_ovf_i64_i322d\00", align 1
@tc_h2 = private unnamed_addr constant [25 x i8] c"thread/h2_nested_and_ext\00", align 1
@tc_wide = private unnamed_addr constant [24 x i8] c"thread/wide_and_cleanup\00", align 1
@tc_reinit = private unnamed_addr constant [23 x i8] c"thread/reinit_and_m5ng\00", align 1
@tc_contract = private unnamed_addr constant [26 x i8] c"thread/portable_contracts\00", align 1

define internal void @tc_worker_inc(ptr %arg) nounwind {
entry:
  call void @lml_thread_yield()
  %prev = atomicrmw add ptr %arg, i32 42 seq_cst, align 4
  call void @lml_futex_wake(ptr %arg, i32 1)
  ret void
}

define internal void @tc_pf1d_cb(i64 %start, i64 %end, i32 %tid, ptr %ctx) nounwind {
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

define internal void @tc_pf2d_cb(i32 %x0, i32 %y0, i32 %x1, i32 %y1, i32 %tid, ptr %ctx) nounwind {
entry:
  %dx32 = sub i32 %x1, %x0
  %dy32 = sub i32 %y1, %y0
  %dx = sext i32 %dx32 to i64
  %dy = sext i32 %dy32 to i64
  %area = mul i64 %dx, %dy
  %old = atomicrmw add ptr %ctx, i64 %area seq_cst, align 8
  ret void
}

define internal void @tc_c3_1d_cb(i64 %s, i64 %e, i32 %tid, ptr %vctx) nounwind {
entry:
  %cp = getelementptr %struct.OvfCtx, ptr %vctx, i64 0, i32 0
  %bp = getelementptr %struct.OvfCtx, ptr %vctx, i64 0, i32 1
  %cnt_p = load ptr, ptr %cp, align 8
  %bad_p = load ptr, ptr %bp, align 8
  %b1 = icmp sle i64 %e, %s
  %b2 = icmp slt i64 %s, 9223372036854775797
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

define internal void @tc_c3_2d_cb(i32 %x0, i32 %y0, i32 %x1, i32 %y1, i32 %tid, ptr %vctx) nounwind {
entry:
  %cp = getelementptr %struct.OvfCtx, ptr %vctx, i64 0, i32 0
  %bp = getelementptr %struct.OvfCtx, ptr %vctx, i64 0, i32 1
  %cnt_p = load ptr, ptr %cp, align 8
  %bad_p = load ptr, ptr %bp, align 8
  %b1 = icmp sle i32 %x1, %x0
  %b2 = icmp sle i32 %y1, %y0
  %b3 = icmp slt i32 %x0, 2147483627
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

define internal i1 @tc_await_count(ptr %p, i64 %target) nounwind {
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

define internal void @tc_h2_inner_cb(i64 %s, i64 %e, i32 %tid, ptr %vctx) nounwind {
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

define internal void @tc_h2_outer_cb(i64 %s, i64 %e, i32 %tid, ptr %vctx) nounwind {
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
  %present = call i1 @tc_await_count(ptr %ws_p, i64 1)
  br i1 %present, label %do_nest, label %missed
missed:
  %miss = atomicrmw add ptr %mis_p, i64 1 seq_cst, align 8
  store atomic i64 -1, ptr %ws_p release, align 8
  ret void
inc_w:
  %wo = atomicrmw add ptr %ws_p, i64 1 seq_cst, align 8
  br label %do_nest
do_nest:
  call void @lml_parallel_cleanup()
  call void @lml_parallel_init(i32 1)
  %n0 = getelementptr %struct.NestedCtx, ptr %nc, i64 0, i32 0
  %n1 = getelementptr %struct.NestedCtx, ptr %nc, i64 0, i32 1
  %n2 = getelementptr %struct.NestedCtx, ptr %nc, i64 0, i32 2
  store i32 %tid, ptr %n0, align 4
  store ptr %mis_p, ptr %n1, align 8
  store ptr %ic_p, ptr %n2, align 8
  call void @lml_parallel_for(i64 0, i64 8, i64 2, ptr @tc_h2_inner_cb, ptr %nc)
  call void @lml_parallel_for(i64 0, i64 1, i64 1, ptr @tc_h2_inner_cb, ptr %nc)
  ret void
}

define internal void @tc_h2_ext_cb(i64 %s, i64 %e, i32 %tid, ptr %vctx) nounwind {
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

define internal void @tc_h2_ext_worker(ptr %vctx) nounwind {
entry:
  %gate = getelementptr %struct.ExtCtx, ptr %vctx, i64 0, i32 3
  %old = atomicrmw add ptr %gate, i64 1 acq_rel, align 8
  %ready = call i1 @tc_await_count(ptr %gate, i64 2)
  br i1 %ready, label %loop, label %done
loop:
  %r = phi i32 [ 0, %entry ], [ %r1, %loop ]
  call void @lml_parallel_for(i64 0, i64 64, i64 8, ptr @tc_h2_ext_cb, ptr %vctx)
  call void @lml_parallel_for(i64 0, i64 1, i64 1, ptr @tc_h2_ext_cb, ptr %vctx)
  %r1 = add i32 %r, 1
  %more = icmp slt i32 %r1, 20
  br i1 %more, label %loop, label %done
done:
  ret void
}

define internal void @tc_wide_cb(i64 %s, i64 %e, i32 %tid, ptr %mask) nounwind {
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
  call void @lml_test_record(ptr @tc_wide, i32 0)
  %removed = call i32 @lml_fs_remove(ptr @std_temp)
  call void @lml_exit(i32 1)
  unreachable
done:
  ret void
}

define internal void @tc_cleanup_worker(ptr %phase) nounwind {
entry:
  %active = call i1 @tc_await_count(ptr %phase, i64 1)
  br i1 %active, label %cleanup, label %done
cleanup:
  store atomic i64 2, ptr %phase release, align 8
  call void @lml_parallel_cleanup()
  %finished = cmpxchg ptr %phase, i64 3, i64 4 acq_rel acquire, align 8
  br label %done
done:
  ret void
}

define internal void @tc_cleanup_cb(i64 %s, i64 %e, i32 %tid, ptr %phase) nounwind {
entry:
  store atomic i64 1, ptr %phase release, align 8
  %started = call i1 @tc_await_count(ptr %phase, i64 2)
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

define dso_local void @test_thread_common() nounwind {
entry:
  call void @test_thread_with_wait(ptr null)
  ret void
}

; Linux x64 supplies a timed futex waiter so a stuck worker cannot hang CI.
define hidden void @test_thread_with_wait(ptr %timed_wait) nounwind {
entry:
  %th = alloca %struct.LmlThread, align 8
  %th_ext = alloca %struct.LmlThread, align 8
  %th_z = alloca %struct.LmlThread, align 8
  %val = alloca i32, align 4
  %word = alloca i32, align 4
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
  %mask = alloca i32, align 4
  %phase = alloca i64, align 8
  %ext_ctx = alloca %struct.ExtCtx, align 8

  ; 0. Portable contracts: mismatched futex_wait returns immediately, current_id > 0
  store atomic i32 1, ptr %word release, align 4
  call void @lml_futex_wait(ptr %word, i32 0)
  %after_w = load atomic i32, ptr %word acquire, align 4
  %w_unch = icmp eq i32 %after_w, 1
  %tid64 = call i64 @lml_thread_current_id()
  %tid_pos = icmp ne i64 %tid64, 0
  %c_ok0 = and i1 %w_unch, %tid_pos
  %c_i0 = zext i1 %c_ok0 to i32
  call void @lml_test_record(ptr @tc_contract, i32 %c_i0)

  ; 1. num_cpus + monotonic clock + sleep
  %nc = call i32 @lml_thread_affinity_cpu_count()
  %t0 = call i64 @lml_time_monotonic_ns()
  call void @lml_time_sleep_ns(i64 2000000)
  %t1 = call i64 @lml_time_monotonic_ns()
  %ts = call double @lml_time_monotonic_sec()
  %c_ok = icmp sge i32 %nc, 1
  %dt = sub i64 %t1, %t0
  %t_ok = icmp sgt i64 %dt, 0
  %s_ok = fcmp ogt double %ts, 0.0
  %ct0 = and i1 %c_ok, %t_ok
  %ct_ok = and i1 %ct0, %s_ok
  %ct_i = zext i1 %ct_ok to i32
  call void @lml_test_record(ptr @tc_time, i32 %ct_i)

  ; 2. spawn + futex_wait + wake + join
  store atomic i32 0, ptr %val release, align 4
  %sp = call i32 @lml_thread_spawn(ptr %th, ptr @tc_worker_inc, ptr %val, i64 0)
  %sp_ok = icmp ne i32 %sp, 0
  br i1 %sp_ok, label %choose_wait, label %spawn_failed
choose_wait:
  %timed = icmp ne ptr %timed_wait, null
  br i1 %timed, label %bounded, label %wait_val
bounded:
  call void %timed_wait(ptr %val)
  br label %after_wait
spawn_failed:
  call void @lml_test_record(ptr @tc_join, i32 0)
  br label %pool
wait_val:
  %cur_v = load atomic i32, ptr %val acquire, align 4
  %ready = icmp ne i32 %cur_v, 0
  br i1 %ready, label %after_wait, label %do_fwait
do_fwait:
  call void @lml_futex_wait(ptr %val, i32 0)
  br label %wait_val
after_wait:
  call void @lml_thread_join(ptr %th)
  %fv = load atomic i32, ptr %val acquire, align 4
  %fv_ok = icmp eq i32 %fv, 42
  %sj_i = zext i1 %fv_ok to i32
  call void @lml_test_record(ptr @tc_join, i32 %sj_i)
  br label %pool

pool:
  ; 3. ParallelFor (sum 0..999 = 499500) + ParallelFor2D (64x48 = 3072)
  call void @lml_parallel_init(i32 4)
  %nt = call i32 @lml_parallel_num_threads()
  store atomic i64 0, ptr %acc1 release, align 8
  store atomic i64 0, ptr %acc2 release, align 8
  call void @lml_parallel_for(i64 0, i64 1000, i64 17, ptr @tc_pf1d_cb, ptr %acc1)
  call void @lml_parallel_for_2d(i32 0, i32 0, i32 64, i32 48, ptr @tc_pf2d_cb, ptr %acc2)
  %v1 = load atomic i64, ptr %acc1 acquire, align 8
  %v2 = load atomic i64, ptr %acc2 acquire, align 8
  %nt_ok = icmp eq i32 %nt, 4
  %v1_ok = icmp eq i64 %v1, 499500
  %v2_ok = icmp eq i64 %v2, 3072
  %p0 = and i1 %nt_ok, %v1_ok
  %p_ok = and i1 %p0, %v2_ok
  %p_i = zext i1 %p_ok to i32
  call void @lml_test_record(ptr @tc_par, i32 %p_i)

  ; 4. C3 overflow bounds
  store atomic i64 0, ptr %ovf_cnt1 release, align 8
  store atomic i64 0, ptr %ovf_bad1 release, align 8
  %o10 = getelementptr %struct.OvfCtx, ptr %ovf_ctx1, i64 0, i32 0
  %o11 = getelementptr %struct.OvfCtx, ptr %ovf_ctx1, i64 0, i32 1
  store ptr %ovf_cnt1, ptr %o10, align 8
  store ptr %ovf_bad1, ptr %o11, align 8
  call void @lml_parallel_for(i64 9223372036854775797, i64 9223372036854775807, i64 4, ptr @tc_c3_1d_cb, ptr %ovf_ctx1)
  store atomic i64 0, ptr %ovf_cnt2 release, align 8
  store atomic i64 0, ptr %ovf_bad2 release, align 8
  %o20 = getelementptr %struct.OvfCtx, ptr %ovf_ctx2, i64 0, i32 0
  %o21 = getelementptr %struct.OvfCtx, ptr %ovf_ctx2, i64 0, i32 1
  store ptr %ovf_cnt2, ptr %o20, align 8
  store ptr %ovf_bad2, ptr %o21, align 8
  call void @lml_parallel_for_2d(i32 2147483627, i32 2147483627, i32 2147483647, i32 2147483647, ptr @tc_c3_2d_cb, ptr %ovf_ctx2)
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
  call void @lml_test_record(ptr @tc_c3, i32 %c3_i)

  ; 5. H2 nested + concurrent external callers
  store atomic i64 0, ptr %nest_mis release, align 8
  store atomic i64 0, ptr %nest_cnt release, align 8
  store atomic i64 0, ptr %nest_ws release, align 8
  %oc0 = getelementptr %struct.OuterCtx, ptr %out_ctx, i64 0, i32 0
  %oc1 = getelementptr %struct.OuterCtx, ptr %out_ctx, i64 0, i32 1
  %oc2 = getelementptr %struct.OuterCtx, ptr %out_ctx, i64 0, i32 2
  store ptr %nest_mis, ptr %oc0, align 8
  store ptr %nest_cnt, ptr %oc1, align 8
  store ptr %nest_ws, ptr %oc2, align 8
  call void @lml_parallel_for(i64 0, i64 32, i64 1, ptr @tc_h2_outer_cb, ptr %out_ctx)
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
  %sp2 = call i32 @lml_thread_spawn(ptr %th_ext, ptr @tc_h2_ext_worker, ptr %ext_ctx, i64 0)
  %spawned = icmp ne i32 %sp2, 0
  br i1 %spawned, label %compete, label %results
compete:
  call void @tc_h2_ext_worker(ptr %ext_ctx)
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
  %h2_2 = icmp eq i64 %ncnt, 288
  %h2_3 = and i1 %spawned, %participated
  %h2_4 = icmp eq i32 %ecol, 0
  %h2_5 = icmp eq i64 %esum, 2600
  %h2a = and i1 %h2_1, %h2_2
  %h2b = and i1 %h2_3, %h2_4
  %h2c = and i1 %h2a, %h2b
  %h2_ok = and i1 %h2c, %h2_5
  %h2_i = zext i1 %h2_ok to i32
  call void @lml_test_record(ptr @tc_h2, i32 %h2_i)

  ; 6. Wide span + concurrent cleanup
  store atomic i32 0, ptr %mask release, align 4
  call void @lml_parallel_for(i64 -9223372036854775808, i64 9223372036854775807, i64 9223372036854775807, ptr @tc_wide_cb, ptr %mask)
  store atomic i64 0, ptr %phase release, align 8
  %sp3 = call i32 @lml_thread_spawn(ptr %th_ext, ptr @tc_cleanup_worker, ptr %phase, i64 0)
  %launched = icmp ne i32 %sp3, 0
  br i1 %launched, label %race, label %cleanup
race:
  call void @lml_parallel_for(i64 0, i64 1, i64 1, ptr @tc_cleanup_cb, ptr %phase)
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
  call void @lml_test_record(ptr @tc_wide, i32 %wide_i)

  ; 7. Pool reinit + M5 null/overflow guards
  call void @lml_parallel_init(i32 2)
  %nt2 = call i32 @lml_parallel_num_threads()
  store atomic i64 0, ptr %acc1 release, align 8
  call void @lml_parallel_for(i64 0, i64 100, i64 10, ptr @tc_pf1d_cb, ptr %acc1)
  call void @lml_parallel_cleanup()
  %re_sum = load atomic i64, ptr %acc1 acquire, align 8
  %sp_no = call i32 @lml_thread_spawn(ptr null, ptr @tc_worker_inc, ptr null, i64 0)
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
  store ptr inttoptr (i64 4660 to ptr), ptr %tf0, align 8
  store i64 999, ptr %tf1, align 8
  %sp_ovf = call i32 @lml_thread_spawn(ptr %th_z, ptr @tc_worker_inc, ptr null, i64 9223372036854775807)
  %z4 = load ptr, ptr %tf0, align 8
  %z5 = load i64, ptr %tf1, align 8
  call void @lml_thread_join(ptr %th_z)
  %r1 = icmp eq i32 %nt2, 2
  %r2 = icmp eq i64 %re_sum, 4950
  %r3 = icmp eq i32 %sp_no, 0
  %r4 = icmp eq i32 %sp_nf, 0
  %r5 = icmp eq ptr %z0, null
  %r6 = icmp eq i64 %z1, 0
  %r7 = icmp eq i32 %z2, 0
  %r8 = icmp eq i32 %z3, 0
  %r9 = icmp eq i32 %sp_ovf, 0
  %r10 = icmp eq ptr %z4, null
  %r11 = icmp eq i64 %z5, 0
  %ra = and i1 %r1, %r2
  %rb = and i1 %r3, %r4
  %rc = and i1 %r5, %r6
  %rd = and i1 %r7, %r8
  %re = and i1 %r9, %r10
  %rab = and i1 %ra, %rb
  %rcd = and i1 %rc, %rd
  %re1 = and i1 %re, %r11
  %rabcd = and i1 %rab, %rcd
  %rm_ok = and i1 %rabcd, %re1
  %rm_i = zext i1 %rm_ok to i32
  call void @lml_test_record(ptr @tc_reinit, i32 %rm_i)
  ret void
}
