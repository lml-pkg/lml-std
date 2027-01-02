; lml/thread (macOS arm64 backend) -- libSystem.B.dylib pthreads,
; lazy-init mutex+condvar hashed futex wait/wake, CLOCK_MONOTONIC, nanosleep.

%struct.LmlThread = type { ptr, i64, i32, i32 }
; 0: pthread_t, 1: stack_size (i64), 2: active (i32), 3: pad (i32)
%struct.MacThreadArgs = type { ptr, ptr }
%struct.MacFutexBucket = type { [16 x i64], [16 x i64], i32, i32, [56 x i8] }
; 0: pthread_mutex_t (128B >= 64B Darwin), 1: pthread_cond_t (128B >= 48B Darwin),
; 2: init_state (0=uninit, 1=initing, 2=ready), 3: waiters

declare ptr @lml_alloc(i64)
declare void @lml_free(ptr)
declare void @lml_cpu_relax()

declare i32 @clock_gettime(i32, ptr)
declare i32 @nanosleep(ptr, ptr)
declare i32 @sched_yield()
declare i64 @sysconf(i32)
declare i32 @pthread_threadid_np(ptr, ptr)
declare i32 @pthread_attr_init(ptr)
declare i32 @pthread_attr_setstacksize(ptr, i64)
declare i32 @pthread_attr_destroy(ptr)
declare i32 @pthread_create(ptr, ptr, ptr, ptr)
declare i32 @pthread_join(ptr, ptr)
declare i32 @pthread_mutex_init(ptr, ptr)
declare i32 @pthread_mutex_lock(ptr)
declare i32 @pthread_mutex_unlock(ptr)
declare i32 @pthread_cond_init(ptr, ptr)
declare i32 @pthread_cond_wait(ptr, ptr)
declare i32 @pthread_cond_broadcast(ptr)
declare ptr @__error()

@g_mac_futex = internal global [64 x %struct.MacFutexBucket] zeroinitializer, align 64

; API: Read the monotonic clock in nanoseconds, not a calendar or Unix timestamp.
define dso_local i64 @lml_time_monotonic_ns() nounwind {
entry:
  %ts = alloca [2 x i64], align 8
  %p0 = getelementptr [2 x i64], ptr %ts, i64 0, i64 0
  %p1 = getelementptr [2 x i64], ptr %ts, i64 0, i64 1
  store i64 0, ptr %p0, align 8
  store i64 0, ptr %p1, align 8
  ; Darwin CLOCK_MONOTONIC = 6
  %r = call i32 @clock_gettime(i32 6, ptr %ts)
  %sec = load i64, ptr %p0, align 8
  %nsec = load i64, ptr %p1, align 8
  %s_ns = mul i64 %sec, 1000000000
  %tot = add i64 %s_ns, %nsec
  ret i64 %tot
}

; API: Read the monotonic clock in fractional seconds. Use differences, not absolute dates.
define dso_local double @lml_time_monotonic_sec() nounwind {
entry:
  %ns = call i64 @lml_time_monotonic_ns()
  %d = sitofp i64 %ns to double
  %s = fmul double %d, f0x3E112E0BE826D695 ; 1e-9
  ret double %s
}

; API: Request a relative delay in nanoseconds. Scheduling can extend the elapsed time.
define dso_local void @lml_time_sleep_ns(i64 %ns) nounwind {
entry:
  %req = alloca [2 x i64], align 8
  %nonpos = icmp sle i64 %ns, 0
  br i1 %nonpos, label %done, label %prep
prep:
  %start = call i64 @lml_time_monotonic_ns()
  %p1 = getelementptr [2 x i64], ptr %req, i64 0, i64 1
  br label %loop
loop:
  %left = phi i64 [ %ns, %prep ], [ %remaining, %interrupted ]
  %sec = udiv i64 %left, 1000000000
  %nsec = urem i64 %left, 1000000000
  store i64 %sec, ptr %req, align 8
  store i64 %nsec, ptr %p1, align 8
  %r = call i32 @nanosleep(ptr %req, ptr null)
  %neg = icmp slt i32 %r, 0
  br i1 %neg, label %chk_eintr, label %done
chk_eintr:
  %ep = call ptr @__error()
  %ev = load i32, ptr %ep, align 4
  %eintr = icmp eq i32 %ev, 4 ; EINTR = 4 on Darwin
  br i1 %eintr, label %interrupted, label %done
interrupted:
  %now = call i64 @lml_time_monotonic_ns()
  %elapsed = sub i64 %now, %start
  %remaining = sub i64 %ns, %elapsed
  %before_deadline = icmp ult i64 %elapsed, %ns
  br i1 %before_deadline, label %loop, label %done
done:
  ret void
}

; API: Return the available logical CPU count for this thread, not the number of physical cores.
define dso_local i32 @lml_thread_affinity_cpu_count() nounwind {
entry:
  ; Darwin _SC_NPROCESSORS_ONLN = 58
  %n = call i64 @sysconf(i32 58)
  %ok = icmp sgt i64 %n, 0
  %cl = select i1 %ok, i64 %n, i64 1
  %cap = icmp sgt i64 %cl, 2147483647
  %res = select i1 %cap, i64 2147483647, i64 %cl
  %r32 = trunc i64 %res to i32
  ret i32 %r32
}

; API: Yield to the scheduler. No memory ordering or fairness guarantee.
define dso_local void @lml_thread_yield() nounwind {
entry:
  %r = call i32 @sched_yield()
  ret void
}

; API: Return the calling thread's OS thread identifier as an i64, not a pool worker index.
define dso_local i64 @lml_thread_current_id() nounwind {
entry:
  %tid_p = alloca i64, align 8
  store i64 0, ptr %tid_p, align 8
  %r = call i32 @pthread_threadid_np(ptr null, ptr %tid_p)
  %tid = load i64, ptr %tid_p, align 8
  ret i64 %tid
}

define internal ptr @mac_futex_bucket(ptr %addr) nounwind {
entry:
  %ai = ptrtoaddr ptr %addr to i64
  %mix = mul i64 %ai, -7046029254386353131 ; 0x9E3779B97F4A7C15
  %idx = lshr i64 %mix, 58
  %b = getelementptr [64 x %struct.MacFutexBucket], ptr @g_mac_futex, i64 0, i64 %idx
  %st_p = getelementptr %struct.MacFutexBucket, ptr %b, i64 0, i32 2
  %st = load atomic i32, ptr %st_p acquire, align 4
  %ready = icmp eq i32 %st, 2
  br i1 %ready, label %done, label %try_init
try_init:
  %lk = cmpxchg ptr %st_p, i32 0, i32 1 acq_rel acquire, align 4
  %won = extractvalue { i32, i1 } %lk, 1
  br i1 %won, label %do_init, label %spin
do_init:
  %mx = getelementptr %struct.MacFutexBucket, ptr %b, i64 0, i32 0
  %cv = getelementptr %struct.MacFutexBucket, ptr %b, i64 0, i32 1
  %r1 = call i32 @pthread_mutex_init(ptr %mx, ptr null)
  %r2 = call i32 @pthread_cond_init(ptr %cv, ptr null)
  store atomic i32 2, ptr %st_p release, align 4
  br label %done
spin:
  call void @lml_cpu_relax()
  %s2 = load atomic i32, ptr %st_p acquire, align 4
  %ok2 = icmp eq i32 %s2, 2
  br i1 %ok2, label %done, label %spin
done:
  ret ptr %b
}

; API: Wait on an aligned i32 while it matches expected. Recheck the condition after every return.
define dso_local void @lml_futex_wait(ptr %addr, i32 %expected) nounwind {
entry:
  %b = call ptr @mac_futex_bucket(ptr %addr)
  %mx = getelementptr %struct.MacFutexBucket, ptr %b, i64 0, i32 0
  %cv = getelementptr %struct.MacFutexBucket, ptr %b, i64 0, i32 1
  %wp = getelementptr %struct.MacFutexBucket, ptr %b, i64 0, i32 3
  %lr = call i32 @pthread_mutex_lock(ptr %mx)
  %cur = load atomic i32, ptr %addr acquire, align 4
  %match = icmp eq i32 %cur, %expected
  br i1 %match, label %sleep, label %unlock
sleep:
  %w0 = load i32, ptr %wp, align 4
  %w1 = add i32 %w0, 1
  store i32 %w1, ptr %wp, align 4
  %wr = call i32 @pthread_cond_wait(ptr %cv, ptr %mx)
  %w2 = load i32, ptr %wp, align 4
  %w3 = sub i32 %w2, 1
  store i32 %w3, ptr %wp, align 4
  br label %unlock
unlock:
  %ur = call i32 @pthread_mutex_unlock(ptr %mx)
  ret void
}

; API: Wake up to count waiters on an aligned futex word. Publish the condition separately with atomic ordering.
define dso_local void @lml_futex_wake(ptr %addr, i32 %count) nounwind {
entry:
  %nonpos = icmp sle i32 %count, 0
  br i1 %nonpos, label %done, label %lookup
lookup:
  %b = call ptr @mac_futex_bucket(ptr %addr)
  %mx = getelementptr %struct.MacFutexBucket, ptr %b, i64 0, i32 0
  %cv = getelementptr %struct.MacFutexBucket, ptr %b, i64 0, i32 1
  %wp = getelementptr %struct.MacFutexBucket, ptr %b, i64 0, i32 3
  %lr = call i32 @pthread_mutex_lock(ptr %mx)
  %w = load i32, ptr %wp, align 4
  %ur = call i32 @pthread_mutex_unlock(ptr %mx)
  %any = icmp sgt i32 %w, 0
  br i1 %any, label %wake, label %done
wake:
  %br = call i32 @pthread_cond_broadcast(ptr %cv)
  br label %done
done:
  ret void
}

define internal ptr @mac_thread_trampoline(ptr %raw) nounwind {
entry:
  %fp = getelementptr %struct.MacThreadArgs, ptr %raw, i64 0, i32 0
  %ap = getelementptr %struct.MacThreadArgs, ptr %raw, i64 0, i32 1
  %fn = load ptr, ptr %fp, align 8
  %arg = load ptr, ptr %ap, align 8
  call void @lml_free(ptr %raw)
  call void %fn(ptr %arg)
  ret ptr null
}

; API: Start a callback on a separate stack. Keep the output handle and argument alive through join; stack size is bytes.
define dso_local i32 @lml_thread_spawn(ptr %out_thread, ptr %fn_ptr, ptr %arg_ptr, i64 %stack_bytes) nounwind {
entry:
  %attr = alloca [16 x i64], align 8
  %th_p = alloca ptr, align 8
  %out_null = icmp eq ptr %out_thread, null
  br i1 %out_null, label %fail, label %init_out
init_out:
  %f0 = getelementptr %struct.LmlThread, ptr %out_thread, i64 0, i32 0
  %f1 = getelementptr %struct.LmlThread, ptr %out_thread, i64 0, i32 1
  %f2 = getelementptr %struct.LmlThread, ptr %out_thread, i64 0, i32 2
  %f3 = getelementptr %struct.LmlThread, ptr %out_thread, i64 0, i32 3
  store ptr null, ptr %f0, align 8
  store i64 0, ptr %f1, align 8
  store atomic i32 0, ptr %f2 release, align 4
  store i32 0, ptr %f3, align 4
  %fn_null = icmp eq ptr %fn_ptr, null
  br i1 %fn_null, label %fail, label %check_stack
check_stack:
  %use_def = icmp sle i64 %stack_bytes, 0
  %req0 = select i1 %use_def, i64 4194304, i64 %stack_bytes
  %too_big = icmp ugt i64 %req0, 268435456
  br i1 %too_big, label %fail, label %round_stack
round_stack:
  ; Apple Silicon uses 16 KiB pages (PTHREAD_STACK_MIN = 16384).
  %r1 = add i64 %req0, 16383
  %req = and i64 %r1, -16384
  %pair = call ptr @lml_alloc(i64 16)
  %pair_null = icmp eq ptr %pair, null
  br i1 %pair_null, label %fail, label %init_attr
init_attr:
  %p0 = getelementptr %struct.MacThreadArgs, ptr %pair, i64 0, i32 0
  %p1 = getelementptr %struct.MacThreadArgs, ptr %pair, i64 0, i32 1
  store ptr %fn_ptr, ptr %p0, align 8
  store ptr %arg_ptr, ptr %p1, align 8
  %ar = call i32 @pthread_attr_init(ptr %attr)
  %ar_ok = icmp eq i32 %ar, 0
  br i1 %ar_ok, label %set_stack, label %fail_free
set_stack:
  %sr = call i32 @pthread_attr_setstacksize(ptr %attr, i64 %req)
  %sr_ok = icmp eq i32 %sr, 0
  br i1 %sr_ok, label %do_create, label %fail_attr
do_create:
  store ptr null, ptr %th_p, align 8
  %cr = call i32 @pthread_create(ptr %th_p, ptr %attr, ptr @mac_thread_trampoline, ptr %pair)
  %dr = call i32 @pthread_attr_destroy(ptr %attr)
  %cr_ok = icmp eq i32 %cr, 0
  br i1 %cr_ok, label %ok, label %fail_free
fail_attr:
  %dr_f = call i32 @pthread_attr_destroy(ptr %attr)
  br label %fail_free
ok:
  %th = load ptr, ptr %th_p, align 8
  store ptr %th, ptr %f0, align 8
  store i64 %req, ptr %f1, align 8
  store atomic i32 1, ptr %f2 release, align 4
  ret i32 1
fail_free:
  call void @lml_free(ptr %pair)
  br label %fail
fail:
  ret i32 0
}

; API: Wait for a spawned thread and reclaim its stack. Join once, never from the target thread itself.
define dso_local void @lml_thread_join(ptr %handle) nounwind {
entry:
  %h_null = icmp eq ptr %handle, null
  br i1 %h_null, label %done, label %take
take:
  %f0 = getelementptr %struct.LmlThread, ptr %handle, i64 0, i32 0
  %f1 = getelementptr %struct.LmlThread, ptr %handle, i64 0, i32 1
  %f2 = getelementptr %struct.LmlThread, ptr %handle, i64 0, i32 2
  %th = atomicrmw xchg ptr %f0, ptr null acq_rel, align 8
  %is_null = icmp eq ptr %th, null
  br i1 %is_null, label %done, label %wait
wait:
  %jr = call i32 @pthread_join(ptr %th, ptr null)
  store i64 0, ptr %f1, align 8
  store atomic i32 0, ptr %f2 release, align 4
  br label %done
done:
  ret void
}
