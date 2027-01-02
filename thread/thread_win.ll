; lml/thread (Windows backend, x64 & arm64) -- Zero-CRT kernel32.dll threads,
; SRWLOCK+CONDITION_VARIABLE hashed futex wait/wake, QPC monotonic clock, and Sleep.

%struct.LmlThread = type { ptr, i64, i32, i32 }
; 0: HANDLE, 1: tid (i64), 2: active (i32), 3: pad (i32)
%struct.WinThreadArgs = type { ptr, ptr }
%struct.WinFutexBucket = type { ptr, ptr, [48 x i8] } ; SRWLOCK, head, padding
%struct.WinWaiter = type { ptr, ptr, ptr, ptr } ; CV, address, next, link to this node

declare ptr @lml_alloc(i64)
declare void @lml_free(ptr)

declare dllimport i32 @QueryPerformanceCounter(ptr)
declare dllimport i32 @QueryPerformanceFrequency(ptr)
declare dllimport void @Sleep(i32)
declare dllimport i32 @SwitchToThread()
declare dllimport i32 @GetCurrentThreadId()
declare hidden i32 @lml_win_cpu_count()
declare dllimport ptr @CreateWaitableTimerExW(ptr, ptr, i32, i32)
declare dllimport i32 @SetWaitableTimer(ptr, ptr, i32, ptr, ptr, i32)
declare dllimport ptr @CreateThread(ptr, i64, ptr, ptr, i32, ptr)
declare dllimport i32 @WaitForSingleObject(ptr, i32)
declare dllimport i32 @CloseHandle(ptr)
declare dllimport void @AcquireSRWLockExclusive(ptr)
declare dllimport void @ReleaseSRWLockExclusive(ptr)
declare dllimport i32 @SleepConditionVariableSRW(ptr, ptr, i32, i32)
declare dllimport void @WakeConditionVariable(ptr)

@g_qpc_freq = internal global i64 0, align 8
@g_win_futex = internal global [64 x %struct.WinFutexBucket] zeroinitializer, align 64

define internal i64 @win_qpc_freq() nounwind {
entry:
  %tmp = alloca i64, align 8
  %cached = load atomic i64, ptr @g_qpc_freq acquire, align 8
  %ok = icmp sgt i64 %cached, 0
  br i1 %ok, label %ret_cached, label %query
ret_cached:
  ret i64 %cached
query:
  store i64 0, ptr %tmp, align 8
  %r = call i32 @QueryPerformanceFrequency(ptr %tmp)
  %f = load i64, ptr %tmp, align 8
  %valid = icmp sgt i64 %f, 0
  %freq = select i1 %valid, i64 %f, i64 10000000
  store atomic i64 %freq, ptr @g_qpc_freq release, align 8
  ret i64 %freq
}

; API: Read the monotonic clock in nanoseconds, not a calendar or Unix timestamp.
define dso_local i64 @lml_time_monotonic_ns() nounwind {
entry:
  %cnt_p = alloca i64, align 8
  %freq = call i64 @win_qpc_freq()
  store i64 0, ptr %cnt_p, align 8
  %r = call i32 @QueryPerformanceCounter(ptr %cnt_p)
  %cnt = load i64, ptr %cnt_p, align 8
  %sec = udiv i64 %cnt, %freq
  %rem = urem i64 %cnt, %freq
  %sec_ns = mul i64 %sec, 1000000000
  %rem_ns = mul i64 %rem, 1000000000
  %frac = udiv i64 %rem_ns, %freq
  %tot = add i64 %sec_ns, %frac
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
  %due = alloca i64, align 8
  %nonpos = icmp sle i64 %ns, 0
  br i1 %nonpos, label %done, label %prep
prep:
  %start = call i64 @lml_time_monotonic_ns()
  br label %loop
loop:
  %now = call i64 @lml_time_monotonic_ns()
  %elapsed = sub i64 %now, %start
  %reached = icmp uge i64 %elapsed, %ns
  br i1 %reached, label %done, label %wait
wait:
  %rem = sub i64 %ns, %elapsed
  %ms64 = udiv i64 %rem, 1000000
  %has_ms = icmp ugt i64 %ms64, 0
  br i1 %has_ms, label %do_sleep, label %fraction
do_sleep:
  %big = icmp ugt i64 %ms64, 100000
  %ms_cl = select i1 %big, i64 100000, i64 %ms64
  %ms32 = trunc i64 %ms_cl to i32
  call void @Sleep(i32 %ms32)
  br label %loop
fraction:
  ; A high-resolution relative timer avoids busy yielding for sub-ms tails.
  ; Older systems reject CREATE_WAITABLE_TIMER_HIGH_RESOLUTION (2).
  %timer = call ptr @CreateWaitableTimerExW(ptr null, ptr null, i32 2, i32 1048578)
  %exists = icmp ne ptr %timer, null
  br i1 %exists, label %arm, label %fallback
arm:
  %ceil = add i64 %rem, 99
  %ticks = udiv i64 %ceil, 100
  %relative = sub i64 0, %ticks
  store i64 %relative, ptr %due, align 8
  %set = call i32 @SetWaitableTimer(ptr %timer, ptr %due, i32 0, ptr null, ptr null, i32 0)
  %armed = icmp ne i32 %set, 0
  br i1 %armed, label %park, label %close
park:
  %wr = call i32 @WaitForSingleObject(ptr %timer, i32 -1)
  %fired = icmp eq i32 %wr, 0
  br label %close
close:
  %ok = phi i1 [ false, %arm ], [ %fired, %park ]
  %closed = call i32 @CloseHandle(ptr %timer)
  br i1 %ok, label %loop, label %fallback
fallback:
  call void @Sleep(i32 1)
  br label %loop
done:
  ret void
}

; API: Return the available logical CPU count for this thread, not the number of physical cores.
define dso_local i32 @lml_thread_affinity_cpu_count() nounwind {
entry:
  %n = call i32 @lml_win_cpu_count()
  ret i32 %n
}

; API: Yield to the scheduler. No memory ordering or fairness guarantee.
define dso_local void @lml_thread_yield() nounwind {
entry:
  %r = call i32 @SwitchToThread()
  ret void
}

; API: Return the calling thread's OS thread identifier as an i64, not a pool worker index.
define dso_local i64 @lml_thread_current_id() nounwind {
entry:
  %id = call i32 @GetCurrentThreadId()
  %id64 = zext i32 %id to i64
  ret i64 %id64
}

define internal ptr @win_futex_bucket(ptr %addr) nounwind memory(none) {
entry:
  %ai = ptrtoaddr ptr %addr to i64
  %mix = mul i64 %ai, -7046029254386353131 ; 0x9E3779B97F4A7C15
  %idx = lshr i64 %mix, 58
  %b = getelementptr [64 x %struct.WinFutexBucket], ptr @g_win_futex, i64 0, i64 %idx
  ret ptr %b
}

; API: Wait on an aligned i32 while it matches expected. Recheck the condition after every return.
define dso_local void @lml_futex_wait(ptr %addr, i32 %expected) nounwind {
entry:
  %b = call ptr @win_futex_bucket(ptr %addr)
  %lock = getelementptr %struct.WinFutexBucket, ptr %b, i64 0, i32 0
  ; Each waiter owns its CV. Registration, notification and unlinking are
  ; serialized by the bucket lock; no wake can outlive a waiter's stack.
  %node = alloca %struct.WinWaiter, align 8
  %head = getelementptr %struct.WinFutexBucket, ptr %b, i64 0, i32 1
  %key = getelementptr %struct.WinWaiter, ptr %node, i64 0, i32 1
  %next = getelementptr %struct.WinWaiter, ptr %node, i64 0, i32 2
  %link = getelementptr %struct.WinWaiter, ptr %node, i64 0, i32 3
  call void @AcquireSRWLockExclusive(ptr %lock)
  %cur = load atomic i32, ptr %addr acquire, align 4
  %match = icmp eq i32 %cur, %expected
  br i1 %match, label %insert, label %unlock
insert:
  %old = load ptr, ptr %head, align 8
  store ptr null, ptr %node, align 8
  store ptr %addr, ptr %key, align 8
  store ptr %old, ptr %next, align 8
  store ptr %head, ptr %link, align 8
  store ptr %node, ptr %head, align 8
  %any = icmp ne ptr %old, null
  br i1 %any, label %relink, label %sleep
relink:
  %prev = getelementptr %struct.WinWaiter, ptr %old, i64 0, i32 3
  store ptr %next, ptr %prev, align 8
  br label %sleep
sleep:
  %sr = call i32 @SleepConditionVariableSRW(ptr %node, ptr %lock, i32 -1, i32 0)
  ; Spurious wakes and OS errors also remove this entry; callers recheck.
  %dest = load ptr, ptr %link, align 8
  %after = load ptr, ptr %next, align 8
  store ptr %after, ptr %dest, align 8
  %more = icmp ne ptr %after, null
  br i1 %more, label %repair, label %unlock
repair:
  %back = getelementptr %struct.WinWaiter, ptr %after, i64 0, i32 3
  store ptr %dest, ptr %back, align 8
  br label %unlock
unlock:
  call void @ReleaseSRWLockExclusive(ptr %lock)
  ret void
}

; API: Wake up to count waiters on an aligned futex word. Publish the condition separately with atomic ordering.
define dso_local void @lml_futex_wake(ptr %addr, i32 %count) nounwind {
entry:
  %positive = icmp sgt i32 %count, 0
  br i1 %positive, label %begin, label %done
begin:
  %lock = call ptr @win_futex_bucket(ptr %addr)
  %head = getelementptr %struct.WinFutexBucket, ptr %lock, i64 0, i32 1
  call void @AcquireSRWLockExclusive(ptr %lock)
  %first = load ptr, ptr %head, align 8
  br label %scan
scan:
  %node = phi ptr [ %first, %begin ], [ %next, %advance ]
  %left = phi i32 [ %count, %begin ], [ %rem, %advance ]
  %end = icmp eq ptr %node, null
  br i1 %end, label %unlock, label %compare
compare:
  %key = getelementptr %struct.WinWaiter, ptr %node, i64 0, i32 1
  %waiting = load ptr, ptr %key, align 8
  %match = icmp eq ptr %waiting, %addr
  br i1 %match, label %wake, label %advance
wake:
  ; Do not count this waiter again before it has reacquired the lock.
  store ptr null, ptr %key, align 8
  call void @WakeConditionVariable(ptr %node)
  %dec = sub i32 %left, 1
  %last = icmp eq i32 %dec, 0
  br i1 %last, label %unlock, label %advance
advance:
  %rem = phi i32 [ %dec, %wake ], [ %left, %compare ]
  %np = getelementptr %struct.WinWaiter, ptr %node, i64 0, i32 2
  %next = load ptr, ptr %np, align 8
  br label %scan
unlock:
  call void @ReleaseSRWLockExclusive(ptr %lock)
  br label %done
done:
  ret void
}

define internal i32 @win_thread_trampoline(ptr %raw) nounwind {
entry:
  %fp = getelementptr %struct.WinThreadArgs, ptr %raw, i64 0, i32 0
  %ap = getelementptr %struct.WinThreadArgs, ptr %raw, i64 0, i32 1
  %fn = load ptr, ptr %fp, align 8
  %arg = load ptr, ptr %ap, align 8
  call void @lml_free(ptr %raw)
  call void %fn(ptr %arg)
  ret i32 0
}

; API: Start a callback on a separate stack. Keep the output handle and argument alive through join; stack size is bytes.
define dso_local i32 @lml_thread_spawn(ptr %out_thread, ptr %fn_ptr, ptr %arg_ptr, i64 %stack_bytes) nounwind {
entry:
  %tid_p = alloca i32, align 4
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
  %req = select i1 %use_def, i64 4194304, i64 %stack_bytes
  %too_big = icmp ugt i64 %req, 268435456
  br i1 %too_big, label %fail, label %alloc_args
alloc_args:
  %pair = call ptr @lml_alloc(i64 ptrtoint (ptr getelementptr (%struct.WinThreadArgs, ptr null, i64 1) to i64))
  %pair_null = icmp eq ptr %pair, null
  br i1 %pair_null, label %fail, label %do_create
do_create:
  %p0 = getelementptr %struct.WinThreadArgs, ptr %pair, i64 0, i32 0
  %p1 = getelementptr %struct.WinThreadArgs, ptr %pair, i64 0, i32 1
  store ptr %fn_ptr, ptr %p0, align 8
  store ptr %arg_ptr, ptr %p1, align 8
  store i32 0, ptr %tid_p, align 4
  %h = call ptr @CreateThread(ptr null, i64 %req, ptr @win_thread_trampoline, ptr %pair, i32 0, ptr %tid_p)
  %h_null = icmp eq ptr %h, null
  br i1 %h_null, label %fail_free, label %ok
ok:
  %tid32 = load i32, ptr %tid_p, align 4
  %tid64 = zext i32 %tid32 to i64
  store ptr %h, ptr %f0, align 8
  store i64 %tid64, ptr %f1, align 8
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
  %h = atomicrmw xchg ptr %f0, ptr null acq_rel, align 8
  %is_null = icmp eq ptr %h, null
  br i1 %is_null, label %done, label %wait
wait:
  %wr = call i32 @WaitForSingleObject(ptr %h, i32 -1)
  %cr = call i32 @CloseHandle(ptr %h)
  store i64 0, ptr %f1, align 8
  store atomic i32 0, ptr %f2 release, align 4
  br label %done
done:
  ret void
}
