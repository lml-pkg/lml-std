; lml/thread (Linux backend) -- Zero-libc OS threads (clone + CLONE_CHILD_CLEARTID),
; futex wait/wake, CPU affinity count, monotonic clock, and sleep via @lml_linux_syscall{1..6}_by_id.

%struct.LmlThread = type { ptr, i64, i32, i32 }
; 0: stack_base (ptr), 1: stack_size (i64), 2: ctid_futex (i32), 3: ptid (i32)

declare i64 @lml_linux_syscall1_by_id(i32, i64)
declare i64 @lml_linux_syscall2_by_id(i32, i64, i64)
declare i64 @lml_linux_syscall3_by_id(i32, i64, i64, i64)
declare i64 @lml_linux_syscall6_by_id(i32, i64, i64, i64, i64, i64, i64)
declare i64 @lml_linux_clone_thread(i64, ptr, ptr, ptr, ptr, ptr)
declare i64 @llvm.ctpop.i64(i64)

; ---------------------------------------------------------------------------
; Monotonic clock & sleep (syscalls 28=clock_gettime, 29=nanosleep)
; ---------------------------------------------------------------------------

; API: Read the monotonic clock in nanoseconds, not a calendar or Unix timestamp.
define dso_local i64 @lml_time_monotonic_ns() nounwind {
entry:
  %ts = alloca [2 x i64], align 8
  %p0 = getelementptr [2 x i64], ptr %ts, i64 0, i64 0
  %p1 = getelementptr [2 x i64], ptr %ts, i64 0, i64 1
  store i64 0, ptr %p0, align 8
  store i64 0, ptr %p1, align 8
  %tp = ptrtoint ptr %ts to i64
  ; CLOCK_MONOTONIC = 1
  %r = call i64 @lml_linux_syscall2_by_id(i32 28, i64 1, i64 %tp)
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
  %reqi = ptrtoint ptr %req to i64
  br label %loop
loop:
  %left = phi i64 [ %ns, %prep ], [ %remaining, %interrupted ]
  %sec = udiv i64 %left, 1000000000
  %nsec = urem i64 %left, 1000000000
  store i64 %sec, ptr %req, align 8
  store i64 %nsec, ptr %p1, align 8
  %r = call i64 @lml_linux_syscall2_by_id(i32 29, i64 %reqi, i64 0)
  %eintr = icmp eq i64 %r, -4
  br i1 %eintr, label %interrupted, label %done
interrupted:
  ; Compare elapsed time to the original duration to avoid deadline overflow.
  %now = call i64 @lml_time_monotonic_ns()
  %elapsed = sub i64 %now, %start
  %remaining = sub i64 %ns, %elapsed
  %before_deadline = icmp ult i64 %elapsed, %ns
  br i1 %before_deadline, label %loop, label %done
done:
  ret void
}

; ---------------------------------------------------------------------------
; CPU count, yield, futex wait/wake (syscalls 25=sched_yield, 26=futex, 27=sched_getaffinity)
; ---------------------------------------------------------------------------

; API: Return the available logical CPU count for this thread, not the number of physical cores.
define dso_local i32 @lml_thread_affinity_cpu_count() nounwind {
entry:
  %mask = alloca [128 x i64], align 8
  br label %zloop
zloop:
  %zi = phi i64 [ 0, %entry ], [ %zi1, %zloop ]
  %zp = getelementptr [128 x i64], ptr %mask, i64 0, i64 %zi
  store i64 0, ptr %zp, align 8
  %zi1 = add i64 %zi, 1
  %zmore = icmp ult i64 %zi1, 128
  br i1 %zmore, label %zloop, label %try_sys
try_sys:
  %sz = phi i64 [ 128, %zloop ], [ %sz2, %retry_sz ]
  %mp = ptrtoint ptr %mask to i64
  %r = call i64 @lml_linux_syscall3_by_id(i32 27, i64 0, i64 %sz, i64 %mp)
  %is_einval = icmp eq i64 %r, -22
  %can_grow = icmp ult i64 %sz, 1024
  %do_retry = and i1 %is_einval, %can_grow
  br i1 %do_retry, label %retry_sz, label %chk_res
retry_sz:
  %sz2 = shl i64 %sz, 1
  br label %try_sys
chk_res:
  %bad = icmp sle i64 %r, 0
  br i1 %bad, label %ret1, label %prep_cnt
prep_cnt:
  %r7 = add i64 %r, 7
  %nw0 = lshr i64 %r7, 3
  %over = icmp ugt i64 %nw0, 128
  %nw = select i1 %over, i64 128, i64 %nw0
  br label %loop
loop:
  %i = phi i64 [ 0, %prep_cnt ], [ %i1, %loop ]
  %sum = phi i64 [ 0, %prep_cnt ], [ %sum1, %loop ]
  %wp = getelementptr [128 x i64], ptr %mask, i64 0, i64 %i
  %w = load i64, ptr %wp, align 8
  %pc = call i64 @llvm.ctpop.i64(i64 %w)
  %sum1 = add i64 %sum, %pc
  %i1 = add i64 %i, 1
  %more = icmp ult i64 %i1, %nw
  br i1 %more, label %loop, label %finish
finish:
  %z = icmp sle i64 %sum1, 0
  %cnt = select i1 %z, i64 1, i64 %sum1
  %c32 = trunc i64 %cnt to i32
  ret i32 %c32
ret1:
  ret i32 1
}

; API: Yield to the scheduler. No memory ordering or fairness guarantee.
define dso_local void @lml_thread_yield() nounwind {
entry:
  %r = call i64 @lml_linux_syscall1_by_id(i32 25, i64 0)
  ret void
}

; API: Wait on an aligned i32 while it matches expected. Recheck the condition after every return.
define dso_local void @lml_futex_wait(ptr %addr, i32 %expected) nounwind {
entry:
  %ai = ptrtoint ptr %addr to i64
  %ev = zext i32 %expected to i64
  ; FUTEX_WAIT_PRIVATE = 128
  %r = call i64 @lml_linux_syscall6_by_id(i32 26, i64 %ai, i64 128, i64 %ev, i64 0, i64 0, i64 0)
  ret void
}

; API: Wake up to count waiters on an aligned futex word. Publish the condition separately with atomic ordering.
define dso_local void @lml_futex_wake(ptr %addr, i32 %count) nounwind {
entry:
  %nonpos = icmp sle i32 %count, 0
  br i1 %nonpos, label %done, label %wake
wake:
  %ai = ptrtoint ptr %addr to i64
  %cv = zext i32 %count to i64
  ; FUTEX_WAKE_PRIVATE = 129
  %r = call i64 @lml_linux_syscall6_by_id(i32 26, i64 %ai, i64 129, i64 %cv, i64 0, i64 0, i64 0)
  br label %done
done:
  ret void
}

; ---------------------------------------------------------------------------
; OS Threads: stack_bytes (<=0 -> 4 MiB) + 64 KiB guard region + clone()
; ---------------------------------------------------------------------------

; API: Start a callback on a separate stack. Keep the output handle and argument alive through join; stack size is bytes.
define dso_local i32 @lml_thread_spawn(ptr %out_thread, ptr %fn_ptr, ptr %arg_ptr, i64 %stack_bytes) nounwind {
entry:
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
  br i1 %fn_null, label %fail, label %prep_stack
prep_stack:
  %use_def = icmp sle i64 %stack_bytes, 0
  %req = select i1 %use_def, i64 4194304, i64 %stack_bytes
  ; Align stack and guard page to 64 KiB so 4K, 16K, and 64K Linux page-size kernels all work safely
  %ovf = icmp ugt i64 %req, -131072
  br i1 %ovf, label %fail, label %do_mmap
do_mmap:
  %req1 = add i64 %req, 65535
  %req_pg = and i64 %req1, -65536
  %total = add i64 %req_pg, 65536
  ; 3 = mmap(0, total, PROT_READ|PROT_WRITE=3, MAP_PRIVATE|MAP_ANONYMOUS=34, -1, 0)
  %raw = call i64 @lml_linux_syscall6_by_id(i32 3, i64 0, i64 %total, i64 3, i64 34, i64 -1, i64 0)
  %bad_m = icmp ugt i64 %raw, -4096
  br i1 %bad_m, label %fail, label %got_stack
got_stack:
  %stk = inttoptr i64 %raw to ptr
  ; 24 = mprotect(stk, 65536, PROT_NONE=0) guard page
  %mp = call i64 @lml_linux_syscall3_by_id(i32 24, i64 %raw, i64 65536, i64 0)
  %guard_ok = icmp eq i64 %mp, 0
  br i1 %guard_ok, label %spawn, label %fail_unmap
spawn:
  store ptr %stk, ptr %f0, align 8
  store i64 %total, ptr %f1, align 8
  store atomic i32 1, ptr %f2 release, align 4
  store i32 0, ptr %f3, align 4
  %stk_top = getelementptr i8, ptr %stk, i64 %total
  ; CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD|CLONE_SYSVSEM|
  ; CLONE_PARENT_SETTID|CLONE_CHILD_CLEARTID|CLONE_CHILD_SETTID = 0x01350F00 = 20254464
  %tid = call i64 @lml_linux_clone_thread(i64 20254464, ptr %stk_top, ptr %f3, ptr %f2, ptr %fn_ptr, ptr %arg_ptr)
  %ok = icmp sgt i64 %tid, 0
  br i1 %ok, label %ret_ok, label %fail_unmap
ret_ok:
  ret i32 1
fail_unmap:
  %u = call i64 @lml_linux_syscall2_by_id(i32 4, i64 %raw, i64 %total)
  store ptr null, ptr %f0, align 8
  store i64 0, ptr %f1, align 8
  store atomic i32 0, ptr %f2 release, align 4
  store i32 0, ptr %f3, align 4
  ret i32 0
fail:
  ret i32 0
}

; API: Wait for a spawned thread and reclaim its stack. Join once, never from the target thread itself.
define dso_local void @lml_thread_join(ptr %handle) nounwind {
entry:
  %h_null = icmp eq ptr %handle, null
  br i1 %h_null, label %done, label %check_stk
check_stk:
  %f0 = getelementptr %struct.LmlThread, ptr %handle, i64 0, i32 0
  %f1 = getelementptr %struct.LmlThread, ptr %handle, i64 0, i32 1
  %f2 = getelementptr %struct.LmlThread, ptr %handle, i64 0, i32 2
  ; Claim the sole kernel wake and the mapping before waiting for exit.
  %stk0 = atomicrmw xchg ptr %f0, ptr null acq_rel, align 8
  %is_null = icmp eq ptr %stk0, null
  br i1 %is_null, label %done, label %wait_loop
wait_loop:
  %cur = load atomic i32, ptr %f2 acquire, align 4
  %exited = icmp eq i32 %cur, 0
  br i1 %exited, label %cleanup, label %do_wait
do_wait:
  ; Kernel CLONE_CHILD_CLEARTID wakes using shared FUTEX_WAKE (non-private),
  ; so join MUST wait with FUTEX_WAIT (op=0), not FUTEX_WAIT_PRIVATE (128).
  %ct_addr = ptrtoint ptr %f2 to i64
  %ct_val = zext i32 %cur to i64
  %fw = call i64 @lml_linux_syscall6_by_id(i32 26, i64 %ct_addr, i64 0, i64 %ct_val, i64 0, i64 0, i64 0)
  br label %wait_loop
cleanup:
  %sz = load i64, ptr %f1, align 8
  %si = ptrtoint ptr %stk0 to i64
  %u = call i64 @lml_linux_syscall2_by_id(i32 4, i64 %si, i64 %sz)
  store i64 0, ptr %f1, align 8
  br label %done
done:
  ret void
}
