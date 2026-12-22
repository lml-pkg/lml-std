; lml/thread (thread_pool.ll) -- Zero-CRT worker pool with lock-free chunk allocation.
; Provides ParallelFor(start, end, chunk, fn, ctx) and ParallelFor2D with
; range callbacks: void fn(i64 start, i64 end, i32 thread_id, ptr ctx).

%struct.LmlThread = type { ptr, i64, i32, i32 }
%struct.Lml2DCtx = type { ptr, ptr, i64, i64, i64, i64, i64 }
; Read-mostly job parameters grouped onto a dedicated 64-byte cache line
%struct.LmlJobParams = type { i64, i64, i64, ptr, ptr, [24 x i8] }

declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare i32 @lml_thread_affinity_cpu_count()
declare i32 @lml_thread_spawn(ptr, ptr, ptr, i64)
declare void @lml_thread_join(ptr)
declare void @lml_futex_wait(ptr, i32)
declare void @lml_futex_wake(ptr, i32)
declare i64 @lml_thread_current_id()
declare void @lml_cpu_relax()

; Global worker pool state (full 64-byte cache-line isolation for hot atomics)
@g_pool_nthreads = internal global i32 1, align 4
@g_pool_threads = internal global ptr null, align 8
@g_pool_worker_ids = internal global ptr null, align 8
@g_pool_starting = internal global [16 x i32] zeroinitializer, align 64
@g_pool_shutdown = internal global i32 0, align 4
; 3-state futex mutex: 0=unlocked, 1=locked uncontended, 2=locked contended
@g_pool_lock = internal global [16 x i32] zeroinitializer, align 64
; A nonzero owner pins the pool while callbacks run with the mutex released.
@g_pool_owner_ktid = internal global i64 0, align 8
; Wait on the waiter flag itself. A late waiter can only sleep through a
; change of owner if the new job also owes a wake.
@g_pool_waiters = internal global i32 0, align 4

; Synchronization futexes & lock-free work counter (each padded to a full 64-byte cache line)
@g_job_epoch = internal global [16 x i32] zeroinitializer, align 64
@g_job_active = internal global [16 x i32] zeroinitializer, align 64
@g_job_next = internal global [8 x i64] zeroinitializer, align 64

; Current job parameters (written before release-store of g_job_epoch; isolated from @g_job_next)
@g_job_params = internal global %struct.LmlJobParams zeroinitializer, align 64

define internal void @pool_lock() nounwind {
entry:
  %lk = cmpxchg ptr @g_pool_lock, i32 0, i32 1 acquire monotonic
  %got = extractvalue { i32, i1 } %lk, 1
  br i1 %got, label %done, label %contended
contended:
  %old = atomicrmw xchg ptr @g_pool_lock, i32 2 acquire, align 4
  %free = icmp eq i32 %old, 0
  br i1 %free, label %done, label %sleep
sleep:
  call void @lml_futex_wait(ptr @g_pool_lock, i32 2)
  br label %contended
done:
  ret void
}

define internal void @pool_unlock() nounwind {
entry:
  %old = atomicrmw xchg ptr @g_pool_lock, i32 0 release, align 4
  %contended = icmp eq i32 %old, 2
  br i1 %contended, label %wake, label %done
wake:
  call void @lml_futex_wake(ptr @g_pool_lock, i32 1)
  br label %done
done:
  ret void
}

; Only called under the lifecycle mutex during a job. Each worker publishes
; its OS thread ID (i64) before lml_parallel_init returns.
define internal i32 @find_worker_tid(i64 %ktid) nounwind memory(read) {
entry:
  %idarr = load ptr, ptr @g_pool_worker_ids, align 8
  %nt = load i32, ptr @g_pool_nthreads, align 4
  %no_arr = icmp eq ptr %idarr, null
  br i1 %no_arr, label %not_worker, label %prep
prep:
  %nbg = sub i32 %nt, 1
  br label %loop
loop:
  %i = phi i32 [ 0, %prep ], [ %tid, %scan ]
  %more = icmp ult i32 %i, %nbg
  br i1 %more, label %scan, label %not_worker
scan:
  %idx = zext i32 %i to i64
  %idp = getelementptr i64, ptr %idarr, i64 %idx
  %worker = load atomic i64, ptr %idp acquire, align 8
  %match = icmp eq i64 %worker, %ktid
  %tid = add i32 %i, 1
  br i1 %match, label %found, label %loop
found:
  ret i32 %tid
not_worker:
  ret i32 0
}

; Return -1 holding the mutex with the pool idle, or a nested callback's
; thread_id with the mutex released. External callers wait outside the mutex.
define internal i32 @pool_enter(i64 %me) nounwind {
entry:
  br label %retry
retry:
  call void @pool_lock()
  %owner = load i64, ptr @g_pool_owner_ktid, align 8
  %idle = icmp eq i64 %owner, 0
  br i1 %idle, label %acquired, label %busy
acquired:
  ret i32 -1
busy:
  %caller = icmp eq i64 %owner, %me
  br i1 %caller, label %nested, label %check_worker
check_worker:
  %worker = call i32 @find_worker_tid(i64 %me)
  %found = icmp ne i32 %worker, 0
  br i1 %found, label %nested, label %wait_job
nested:
  %tid = phi i32 [ 0, %busy ], [ %worker, %check_worker ]
  call void @pool_unlock()
  ret i32 %tid
wait_job:
  store atomic i32 1, ptr @g_pool_waiters monotonic, align 4
  call void @pool_unlock()
  call void @lml_futex_wait(ptr @g_pool_waiters, i32 1)
  br label %retry
}

; Clamp the reservation itself so even a total of UINT64_MAX cannot wrap.
define internal void @run_job_chunks(i32 %tid) nounwind {
entry:
  %p_start = getelementptr %struct.LmlJobParams, ptr @g_job_params, i64 0, i32 0
  %p_total = getelementptr %struct.LmlJobParams, ptr @g_job_params, i64 0, i32 1
  %p_chunk = getelementptr %struct.LmlJobParams, ptr @g_job_params, i64 0, i32 2
  %p_fn = getelementptr %struct.LmlJobParams, ptr @g_job_params, i64 0, i32 3
  %p_ctx = getelementptr %struct.LmlJobParams, ptr @g_job_params, i64 0, i32 4
  %start = load i64, ptr %p_start, align 8
  %total = load i64, ptr %p_total, align 8
  %chunk = load i64, ptr %p_chunk, align 8
  %fn = load ptr, ptr %p_fn, align 8
  %ctx = load ptr, ptr %p_ctx, align 8
  br label %claim
claim:
  %off = load atomic i64, ptr @g_job_next monotonic, align 8
  %done = icmp uge i64 %off, %total
  br i1 %done, label %ret_done, label %reserve
reserve:
  %rem = sub i64 %total, %off
  %gt = icmp ugt i64 %chunk, %rem
  %take = select i1 %gt, i64 %rem, i64 %chunk
  %next = add nuw i64 %off, %take
  %res = cmpxchg ptr @g_job_next, i64 %off, i64 %next monotonic monotonic, align 8
  %won = extractvalue { i64, i1 } %res, 1
  br i1 %won, label %exec, label %claim
exec:
  %s = add i64 %start, %off
  %e = add i64 %s, %take
  call void %fn(i64 %s, i64 %e, i32 %tid, ptr %ctx)
  br label %claim
ret_done:
  ret void
}

define internal void @worker_entry(ptr %arg) nounwind {
entry:
  %tid_i64 = ptrtoint ptr %arg to i64
  %tid = trunc i64 %tid_i64 to i32
  %my_os_id = call i64 @lml_thread_current_id()
  %idarr = load ptr, ptr @g_pool_worker_ids, align 8
  %slot_idx = sub i64 %tid_i64, 1
  %slot_p = getelementptr i64, ptr %idarr, i64 %slot_idx
  store atomic i64 %my_os_id, ptr %slot_p release, align 8
  %st_prev = atomicrmw sub ptr @g_pool_starting, i32 1 acq_rel, align 4
  %st_last = icmp eq i32 %st_prev, 1
  br i1 %st_last, label %wake_init, label %wait_init
wake_init:
  call void @lml_futex_wake(ptr @g_pool_starting, i32 2147483647)
  br label %wait_init
wait_init:
  br label %wait_epoch
wait_epoch:
  %seen = phi i32 [ 0, %wait_init ], [ %seen_n, %after_job ], [ %seen, %sleep ]
  br label %spin_epoch
spin_epoch:
  %sp_i = phi i32 [ 0, %wait_epoch ], [ %sp_n, %spin_pause ]
  %cur = load atomic i32, ptr @g_job_epoch acquire, align 4
  %same = icmp eq i32 %cur, %seen
  br i1 %same, label %spin_chk, label %do_job
spin_chk:
  %sp_more = icmp ult i32 %sp_i, 1024
  br i1 %sp_more, label %spin_pause, label %chk_shut
spin_pause:
  call void @lml_cpu_relax()
  %sp_n = add i32 %sp_i, 1
  br label %spin_epoch
chk_shut:
  %sd = load atomic i32, ptr @g_pool_shutdown acquire, align 4
  %is_sd = icmp ne i32 %sd, 0
  br i1 %is_sd, label %exit_worker, label %sleep
sleep:
  call void @lml_futex_wait(ptr @g_job_epoch, i32 %seen)
  br label %wait_epoch
do_job:
  %sd2 = load atomic i32, ptr @g_pool_shutdown acquire, align 4
  %is_sd2 = icmp ne i32 %sd2, 0
  br i1 %is_sd2, label %exit_worker, label %run_it
run_it:
  call void @run_job_chunks(i32 %tid)
  %prev = atomicrmw sub ptr @g_job_active, i32 1 acq_rel, align 4
  %is_last = icmp eq i32 %prev, 1
  br i1 %is_last, label %wake_main, label %after_job
wake_main:
  call void @lml_futex_wake(ptr @g_job_active, i32 2147483647)
  br label %after_job
after_job:
  %seen_n = add i32 %cur, 0
  br label %wait_epoch
exit_worker:
  ret void
}

; API: Set up the shared worker pool before concurrent work. Request a count including the calling thread; clean up after use.
define dso_local void @lml_parallel_init(i32 %nthreads_req) nounwind {
entry:
  %me = call i64 @lml_thread_current_id()
  %tid = call i32 @pool_enter(i64 %me)
  %idle = icmp eq i32 %tid, -1
  br i1 %idle, label %reinit, label %ret
reinit:
  call void @pool_cleanup_locked()
  %auto = icmp sle i32 %nthreads_req, 0
  br i1 %auto, label %detect_cpu, label %have_n
detect_cpu:
  %ncpu = call i32 @lml_thread_affinity_cpu_count()
  br label %have_n
have_n:
  %nt0 = phi i32 [ %nthreads_req, %reinit ], [ %ncpu, %detect_cpu ]
  %lt1 = icmp slt i32 %nt0, 1
  %nt = select i1 %lt1, i32 1, i32 %nt0
  store i32 %nt, ptr @g_pool_nthreads, align 4
  store atomic i32 0, ptr @g_pool_shutdown release, align 4
  store atomic i32 0, ptr @g_job_epoch release, align 4
  store atomic i32 0, ptr @g_job_active release, align 4
  %need_bg = icmp sgt i32 %nt, 1
  br i1 %need_bg, label %spawn_bg, label %done
spawn_bg:
  %nbg = sub i32 %nt, 1
  %nbg64 = zext i32 %nbg to i64
  %bytes = mul i64 %nbg64, 24
  %id_bytes = mul i64 %nbg64, 8
  %tarr = call ptr @lml_alloc_zero(i64 %bytes)
  %idarr = call ptr @lml_alloc_zero(i64 %id_bytes)
  %ok_m1 = icmp ne ptr %tarr, null
  %ok_m2 = icmp ne ptr %idarr, null
  %ok_m = and i1 %ok_m1, %ok_m2
  br i1 %ok_m, label %prep_sp, label %fallback_1
prep_sp:
  store ptr %idarr, ptr @g_pool_worker_ids, align 8
  store atomic i32 %nbg, ptr @g_pool_starting release, align 4
  br label %sp_loop
sp_loop:
  %i = phi i32 [ 0, %prep_sp ], [ %i1, %sp_ok ]
  %i64 = zext i32 %i to i64
  %tp = getelementptr %struct.LmlThread, ptr %tarr, i64 %i64
  %wid = add i64 %i64, 1
  %warg = inttoptr i64 %wid to ptr
  %ok_s = call i32 @lml_thread_spawn(ptr %tp, ptr @worker_entry, ptr %warg, i64 4194304)
  %good_s = icmp ne i32 %ok_s, 0
  br i1 %good_s, label %sp_ok, label %sp_partial
sp_ok:
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, %nbg
  br i1 %more, label %sp_loop, label %save_arr
sp_partial:
  ; Keep only threads successfully spawned (1 + i total) and adjust starting counter
  %failed_cnt = sub i32 %nbg, %i
  %old_st = atomicrmw sub ptr @g_pool_starting, i32 %failed_cnt acq_rel, align 4
  %nt_part = add i32 %i, 1
  store i32 %nt_part, ptr @g_pool_nthreads, align 4
  br label %save_arr
save_arr:
  store ptr %tarr, ptr @g_pool_threads, align 8
  br label %wait_start
wait_start:
  %st_rem = load atomic i32, ptr @g_pool_starting acquire, align 4
  %st_done = icmp sle i32 %st_rem, 0
  br i1 %st_done, label %done, label %sleep_start
sleep_start:
  call void @lml_futex_wait(ptr @g_pool_starting, i32 %st_rem)
  br label %wait_start
fallback_1:
  call void @lml_free(ptr %tarr)
  call void @lml_free(ptr %idarr)
  store i32 1, ptr @g_pool_nthreads, align 4
  br label %done
done:
  call void @pool_unlock()
  br label %ret
ret:
  ret void
}

; API: Stop shared workers. Call only after jobs finish and before releasing worker resources.
define dso_local void @lml_parallel_cleanup() nounwind {
entry:
  %me = call i64 @lml_thread_current_id()
  %tid = call i32 @pool_enter(i64 %me)
  %idle = icmp eq i32 %tid, -1
  br i1 %idle, label %cleanup, label %done
cleanup:
  call void @pool_cleanup_locked()
  call void @pool_unlock()
  br label %done
done:
  ret void
}

; No active job, so workers may exit without owing a completion decrement.
define internal void @pool_cleanup_locked() nounwind {
entry:
  %tarr = load ptr, ptr @g_pool_threads, align 8
  %has = icmp ne ptr %tarr, null
  br i1 %has, label %do_stop, label %done
do_stop:
  %nt = load i32, ptr @g_pool_nthreads, align 4
  %nbg = sub i32 %nt, 1
  store atomic i32 1, ptr @g_pool_shutdown release, align 4
  %e = atomicrmw add ptr @g_job_epoch, i32 1 acq_rel, align 4
  call void @lml_futex_wake(ptr @g_job_epoch, i32 2147483647)
  %any = icmp sgt i32 %nbg, 0
  br i1 %any, label %jloop, label %free_arr
jloop:
  %i = phi i32 [ 0, %do_stop ], [ %i1, %jloop ]
  %i64 = zext i32 %i to i64
  %tp = getelementptr %struct.LmlThread, ptr %tarr, i64 %i64
  call void @lml_thread_join(ptr %tp)
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, %nbg
  br i1 %more, label %jloop, label %free_arr
free_arr:
  call void @lml_free(ptr %tarr)
  %idarr = load ptr, ptr @g_pool_worker_ids, align 8
  call void @lml_free(ptr %idarr)
  store ptr null, ptr @g_pool_threads, align 8
  store ptr null, ptr @g_pool_worker_ids, align 8
  store i32 1, ptr @g_pool_nthreads, align 4
  store atomic i32 0, ptr @g_pool_shutdown release, align 4
  br label %done
done:
  ret void
}

; API: Return the configured thread count including the caller, not the maximum OS CPU count.
define dso_local i32 @lml_parallel_num_threads() nounwind {
entry:
  call void @pool_lock()
  %n = load i32, ptr @g_pool_nthreads, align 4
  call void @pool_unlock()
  ret i32 %n
}

; Executes fn(chunk_start, chunk_end, thread_id, ctx) across [start, end).
; Nested calls from worker threads preserve caller's thread_id (1..N-1).
; Nested calls from the active outer caller preserve thread_id 0.
; Concurrent external OS threads serialize cleanly via the pool futex mutex.
; API: Divide [start,end) into callback ranges; keep context alive until completion. Scheduling order is unspecified.
define dso_local void @lml_parallel_for(i64 %start, i64 %end, i64 %chunk_req, ptr %fn, ptr %ctx) nounwind {
entry:
  %empty = icmp sge i64 %start, %end
  br i1 %empty, label %done, label %enter
enter:
  %me = call i64 @lml_thread_current_id()
  %tid = call i32 @pool_enter(i64 %me)
  %idle = icmp eq i32 %tid, -1
  br i1 %idle, label %acquired, label %nested
nested:
  call void %fn(i64 %start, i64 %end, i32 %tid, ptr %ctx)
  br label %done
acquired:
  store i64 %me, ptr @g_pool_owner_ktid, align 8
  %nt = load i32, ptr @g_pool_nthreads, align 4
  call void @pool_unlock()
  %total = sub i64 %end, %start
  %c_le0 = icmp sle i64 %chunk_req, 0
  %chunk = select i1 %c_le0, i64 1, i64 %chunk_req
  %is_one_t = icmp sle i32 %nt, 1
  %is_small = icmp ule i64 %total, %chunk
  %serial = or i1 %is_one_t, %is_small
  br i1 %serial, label %run_serial, label %run_parallel
run_serial:
  call void %fn(i64 %start, i64 %end, i32 0, ptr %ctx)
  br label %unlock
run_parallel:
  %nbg = sub i32 %nt, 1
  %jp_start = getelementptr %struct.LmlJobParams, ptr @g_job_params, i64 0, i32 0
  %jp_total = getelementptr %struct.LmlJobParams, ptr @g_job_params, i64 0, i32 1
  %jp_chunk = getelementptr %struct.LmlJobParams, ptr @g_job_params, i64 0, i32 2
  %jp_fn = getelementptr %struct.LmlJobParams, ptr @g_job_params, i64 0, i32 3
  %jp_ctx = getelementptr %struct.LmlJobParams, ptr @g_job_params, i64 0, i32 4
  store i64 %start, ptr %jp_start, align 8
  store i64 %total, ptr %jp_total, align 8
  store i64 %chunk, ptr %jp_chunk, align 8
  store ptr %fn, ptr %jp_fn, align 8
  store ptr %ctx, ptr %jp_ctx, align 8
  store atomic i64 0, ptr @g_job_next release, align 8
  store atomic i32 %nbg, ptr @g_job_active release, align 4
  %ep = atomicrmw add ptr @g_job_epoch, i32 1 acq_rel, align 4
  call void @lml_futex_wake(ptr @g_job_epoch, i32 2147483647)
  ; Main caller participates as thread 0
  call void @run_job_chunks(i32 0)
  br label %wait_bg
wait_bg:
  br label %spin_bg
spin_bg:
  %bg_i = phi i32 [ 0, %wait_bg ], [ %bg_n, %spin_bg_pause ]
  %rem = load atomic i32, ptr @g_job_active acquire, align 4
  %all_done = icmp eq i32 %rem, 0
  br i1 %all_done, label %unlock, label %spin_bg_chk
spin_bg_chk:
  %bg_more = icmp ult i32 %bg_i, 1024
  br i1 %bg_more, label %spin_bg_pause, label %sleep_bg
spin_bg_pause:
  call void @lml_cpu_relax()
  %bg_n = add i32 %bg_i, 1
  br label %spin_bg
sleep_bg:
  call void @lml_futex_wait(ptr @g_job_active, i32 %rem)
  br label %wait_bg
unlock:
  call void @pool_lock()
  store i64 0, ptr @g_pool_owner_ktid, align 8
  %waiters = load atomic i32, ptr @g_pool_waiters monotonic, align 4
  %waiting = icmp ne i32 %waiters, 0
  store atomic i32 0, ptr @g_pool_waiters monotonic, align 4
  call void @pool_unlock()
  br i1 %waiting, label %wake_waiters, label %done
wake_waiters:
  call void @lml_futex_wake(ptr @g_pool_waiters, i32 2147483647)
  br label %done
done:
  ret void
}

; Tile-based ParallelFor2D: invokes fn(x0, y0, x1, y1, thread_id, ctx) per tile.
; All coordinate and tile-bound arithmetic is performed in i64 to avoid i32 overflow.
define internal void @p2d_trampoline(i64 %ts, i64 %te, i32 %tid, ptr %vctx) nounwind {
entry:
  %f0 = getelementptr %struct.Lml2DCtx, ptr %vctx, i64 0, i32 0
  %f1 = getelementptr %struct.Lml2DCtx, ptr %vctx, i64 0, i32 1
  %f2 = getelementptr %struct.Lml2DCtx, ptr %vctx, i64 0, i32 2
  %f3 = getelementptr %struct.Lml2DCtx, ptr %vctx, i64 0, i32 3
  %f4 = getelementptr %struct.Lml2DCtx, ptr %vctx, i64 0, i32 4
  %f5 = getelementptr %struct.Lml2DCtx, ptr %vctx, i64 0, i32 5
  %f6 = getelementptr %struct.Lml2DCtx, ptr %vctx, i64 0, i32 6
  %fn = load ptr, ptr %f0, align 8
  %uctx = load ptr, ptr %f1, align 8
  %x0 = load i64, ptr %f2, align 8
  %y0 = load i64, ptr %f3, align 8
  %x1 = load i64, ptr %f4, align 8
  %y1 = load i64, ptr %f5, align 8
  %nxt = load i64, ptr %f6, align 8
  br label %loop
loop:
  %t = phi i64 [ %ts, %entry ], [ %t1, %loop ]
  %ty64 = udiv i64 %t, %nxt
  %tx64 = urem i64 %t, %nxt
  %sx = shl i64 %tx64, 4 ; 16x16 tiles
  %sy = shl i64 %ty64, 4
  %bx0_64 = add i64 %x0, %sx
  %by0_64 = add i64 %y0, %sy
  %bx1_r = add i64 %bx0_64, 16
  %by1_r = add i64 %by0_64, 16
  %cx = icmp sgt i64 %bx1_r, %x1
  %cy = icmp sgt i64 %by1_r, %y1
  %bx1_64 = select i1 %cx, i64 %x1, i64 %bx1_r
  %by1_64 = select i1 %cy, i64 %y1, i64 %by1_r
  %bx0 = trunc i64 %bx0_64 to i32
  %by0 = trunc i64 %by0_64 to i32
  %bx1 = trunc i64 %bx1_64 to i32
  %by1 = trunc i64 %by1_64 to i32
  call void %fn(i32 %bx0, i32 %by0, i32 %bx1, i32 %by1, i32 %tid, ptr %uctx)
  %t1 = add i64 %t, 1
  %more = icmp slt i64 %t1, %te
  br i1 %more, label %loop, label %done
done:
  ret void
}

; API: Dispatch the half-open rectangle to workers. Synchronize shared outputs and keep the context live until return.
define dso_local void @lml_parallel_for_2d(i32 %x0, i32 %y0, i32 %x1, i32 %y1, ptr %fn, ptr %ctx) nounwind {
entry:
  %p2d = alloca %struct.Lml2DCtx, align 8
  %badw = icmp sge i32 %x0, %x1
  %badh = icmp sge i32 %y0, %y1
  %empty = or i1 %badw, %badh
  br i1 %empty, label %done, label %run
run:
  %x0_64 = sext i32 %x0 to i64
  %y0_64 = sext i32 %y0 to i64
  %x1_64 = sext i32 %x1 to i64
  %y1_64 = sext i32 %y1 to i64
  %w64 = sub i64 %x1_64, %x0_64
  %h64 = sub i64 %y1_64, %y0_64
  %w15 = add i64 %w64, 15
  %h15 = add i64 %h64, 15
  %nxt64 = lshr i64 %w15, 4
  %nyt64 = lshr i64 %h15, 4
  %ntiles = mul i64 %nxt64, %nyt64
  %f0 = getelementptr %struct.Lml2DCtx, ptr %p2d, i64 0, i32 0
  %f1 = getelementptr %struct.Lml2DCtx, ptr %p2d, i64 0, i32 1
  %f2 = getelementptr %struct.Lml2DCtx, ptr %p2d, i64 0, i32 2
  %f3 = getelementptr %struct.Lml2DCtx, ptr %p2d, i64 0, i32 3
  %f4 = getelementptr %struct.Lml2DCtx, ptr %p2d, i64 0, i32 4
  %f5 = getelementptr %struct.Lml2DCtx, ptr %p2d, i64 0, i32 5
  %f6 = getelementptr %struct.Lml2DCtx, ptr %p2d, i64 0, i32 6
  store ptr %fn, ptr %f0, align 8
  store ptr %ctx, ptr %f1, align 8
  store i64 %x0_64, ptr %f2, align 8
  store i64 %y0_64, ptr %f3, align 8
  store i64 %x1_64, ptr %f4, align 8
  store i64 %y1_64, ptr %f5, align 8
  store i64 %nxt64, ptr %f6, align 8
  call void @lml_parallel_for(i64 0, i64 %ntiles, i64 1, ptr @p2d_trampoline, ptr %p2d)
  br label %done
done:
  ret void
}
