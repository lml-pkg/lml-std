; tests/test_thread_x64.ll -- Linux x86_64 tests for lml/thread (threads, futex,
; monotonic clock, sleep, ParallelFor, ParallelFor2D).

%struct.LmlThread = type { ptr, i64, i32, i32 }

declare void @lml_test_record(ptr, i32)
declare i32 @lml_thread_num_cpus()
declare i64 @lml_time_now_ns()
declare double @lml_time_now_sec()
declare void @lml_time_sleep_ns(i64)
declare i32 @lml_thread_spawn(ptr, ptr, ptr, i64)
declare void @lml_thread_join(ptr)
declare void @lml_futex_wait(ptr, i32)
declare void @lml_futex_wake(ptr, i32)
declare void @lml_parallel_init(i32)
declare void @lml_parallel_cleanup()
declare i32 @lml_parallel_num_threads()
declare void @lml_parallel_for(i64, i64, i64, ptr, ptr)
declare void @lml_parallel_for_2d(i32, i32, i32, i32, ptr, ptr)

@t_thr_time = private unnamed_addr constant [25 x i8] c"thread/cpus_and_clock_ns\00", align 1
@t_thr_join = private unnamed_addr constant [24 x i8] c"thread/spawn_join_futex\00", align 1
@t_thr_par = private unnamed_addr constant [25 x i8] c"thread/parallel_for_1d2d\00", align 1

define internal void @worker_inc(ptr %arg) nounwind {
entry:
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

define dso_local void @test_linux_arch_extra() nounwind {
entry:
  ; 1. num_cpus + monotonic clock + sleep
  %nc = call i32 @lml_thread_num_cpus()
  %t0 = call i64 @lml_time_now_ns()
  call void @lml_time_sleep_ns(i64 2000000) ; 2 ms
  %t1 = call i64 @lml_time_now_ns()
  %ts = call double @lml_time_now_sec()
  %c_ok = icmp sge i32 %nc, 1
  %dt = sub i64 %t1, %t0
  %t_ok = icmp sgt i64 %dt, 0
  %s_ok = fcmp ogt double %ts, 0.0
  %ct0 = and i1 %c_ok, %t_ok
  %ct_ok = and i1 %ct0, %s_ok
  %ct_i = zext i1 %ct_ok to i32
  call void @lml_test_record(ptr @t_thr_time, i32 %ct_i)

  ; 2. spawn + futex + join
  %th = alloca %struct.LmlThread, align 8
  %val = alloca i32, align 4
  store atomic i32 0, ptr %val release, align 4
  %sp = call i32 @lml_thread_spawn(ptr %th, ptr @worker_inc, ptr %val, i64 0)
  call void @lml_thread_join(ptr %th)
  %fv = load atomic i32, ptr %val acquire, align 4
  %sp_ok = icmp ne i32 %sp, 0
  %fv_ok = icmp eq i32 %fv, 42
  %sj_ok = and i1 %sp_ok, %fv_ok
  %sj_i = zext i1 %sj_ok to i32
  call void @lml_test_record(ptr @t_thr_join, i32 %sj_i)

  ; 3. ParallelFor (sum 0..999 = 499500) + ParallelFor2D (64x48 = 3072)
  call void @lml_parallel_init(i32 4)
  %nt = call i32 @lml_parallel_num_threads()
  %acc1 = alloca i64, align 8
  %acc2 = alloca i64, align 8
  store atomic i64 0, ptr %acc1 release, align 8
  store atomic i64 0, ptr %acc2 release, align 8
  call void @lml_parallel_for(i64 0, i64 1000, i64 17, ptr @pf1d_cb, ptr %acc1)
  call void @lml_parallel_for_2d(i32 0, i32 0, i32 64, i32 48, ptr @pf2d_cb, ptr %acc2)
  call void @lml_parallel_cleanup()
  %v1 = load atomic i64, ptr %acc1 acquire, align 8
  %v2 = load atomic i64, ptr %acc2 acquire, align 8
  %nt_ok = icmp eq i32 %nt, 4
  %v1_ok = icmp eq i64 %v1, 499500
  %v2_ok = icmp eq i64 %v2, 3072
  %p0 = and i1 %nt_ok, %v1_ok
  %p_ok = and i1 %p0, %v2_ok
  %p_i = zext i1 %p_ok to i32
  call void @lml_test_record(ptr @t_thr_par, i32 %p_i)
  ret void
}
