; lml/thread (thread_pool.ll) -- Zero-CRT lock-free atomic-chunk worker pool.
; Provides ParallelFor(start, end, chunk, fn, ctx) and ParallelFor2D with
; range callbacks: void fn(i64 start, i64 end, i32 thread_id, ptr ctx).

%struct.LmlThread = type { ptr, i64, i32, i32 }
%struct.Pbrt2DCtx = type { ptr, ptr, i32, i32, i32, i32, i32 }

declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare i32 @lml_thread_num_cpus()
declare i32 @lml_thread_spawn(ptr, ptr, ptr, i64)
declare void @lml_thread_join(ptr)
declare void @lml_futex_wait(ptr, i32)
declare void @lml_futex_wake(ptr, i32)

; Global worker pool state (cache-line separated atomics)
@g_pool_nthreads = internal global i32 1, align 4
@g_pool_threads = internal global ptr null, align 8
@g_pool_worker_ids = internal global ptr null, align 8
@g_pool_shutdown = internal global i32 0, align 4
@g_pool_in_job = internal global i32 0, align 4

; Synchronization futexes (64-byte aligned to avoid false sharing)
@g_job_epoch = internal global i32 0, align 64
@g_job_active = internal global i32 0, align 64
@g_job_next = internal global i64 0, align 64

; Current job parameters (written before release-store of g_job_epoch)
@g_job_end = internal global i64 0, align 8
@g_job_chunk = internal global i64 1, align 8
@g_job_fn = internal global ptr null, align 8
@g_job_ctx = internal global ptr null, align 8

define internal void @run_job_chunks(i32 %tid) nounwind {
entry:
  %end = load i64, ptr @g_job_end, align 8
  %chunk = load i64, ptr @g_job_chunk, align 8
  %fn = load ptr, ptr @g_job_fn, align 8
  %ctx = load ptr, ptr @g_job_ctx, align 8
  br label %claim
claim:
  %s = atomicrmw add ptr @g_job_next, i64 %chunk monotonic, align 8
  %done = icmp sge i64 %s, %end
  br i1 %done, label %ret_done, label %exec
exec:
  %e0 = add i64 %s, %chunk
  %over = icmp sgt i64 %e0, %end
  %e = select i1 %over, i64 %end, i64 %e0
  call void %fn(i64 %s, i64 %e, i32 %tid, ptr %ctx)
  br label %claim
ret_done:
  ret void
}

define internal void @worker_entry(ptr %arg) nounwind {
entry:
  %tid_i64 = ptrtoint ptr %arg to i64
  %tid = trunc i64 %tid_i64 to i32
  br label %wait_epoch
wait_epoch:
  %seen = phi i32 [ 0, %entry ], [ %seen_n, %after_job ], [ %seen, %sleep ]
  %cur = load atomic i32, ptr @g_job_epoch acquire, align 4
  %same = icmp eq i32 %cur, %seen
  br i1 %same, label %chk_shut, label %do_job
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

define dso_local void @lml_parallel_init(i32 %nthreads_req) nounwind {
entry:
  ; Tear down existing pool if re-initialized
  call void @lml_parallel_cleanup()
  %auto = icmp sle i32 %nthreads_req, 0
  br i1 %auto, label %detect_cpu, label %have_n
detect_cpu:
  %ncpu = call i32 @lml_thread_num_cpus()
  br label %have_n
have_n:
  %nt0 = phi i32 [ %nthreads_req, %entry ], [ %ncpu, %detect_cpu ]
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
  %tarr = call ptr @lml_alloc_zero(i64 %bytes)
  %ok_m = icmp ne ptr %tarr, null
  br i1 %ok_m, label %sp_loop, label %fallback_1
sp_loop:
  %i = phi i32 [ 0, %spawn_bg ], [ %i1, %sp_ok ]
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
  ; Keep only threads successfully spawned (1 + i total)
  %nt_part = add i32 %i, 1
  store i32 %nt_part, ptr @g_pool_nthreads, align 4
  br label %save_arr
save_arr:
  store ptr %tarr, ptr @g_pool_threads, align 8
  br label %done
fallback_1:
  store i32 1, ptr @g_pool_nthreads, align 4
  br label %done
done:
  ret void
}

define dso_local void @lml_parallel_cleanup() nounwind {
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
  store ptr null, ptr @g_pool_threads, align 8
  store i32 1, ptr @g_pool_nthreads, align 4
  store atomic i32 0, ptr @g_pool_shutdown release, align 4
  br label %done
done:
  ret void
}

define dso_local i32 @lml_parallel_num_threads() nounwind {
entry:
  %n = load i32, ptr @g_pool_nthreads, align 4
  ret i32 %n
}

; Executes fn(chunk_start, chunk_end, thread_id, ctx) across [start, end).
define dso_local void @lml_parallel_for(i64 %start, i64 %end, i64 %chunk_req, ptr %fn, ptr %ctx) nounwind {
entry:
  %empty = icmp sge i64 %start, %end
  br i1 %empty, label %done, label %chk_serial
chk_serial:
  %nt = load i32, ptr @g_pool_nthreads, align 4
  %count = sub i64 %end, %start
  %c_le0 = icmp sle i64 %chunk_req, 0
  %chunk = select i1 %c_le0, i64 1, i64 %chunk_req
  %is_one_t = icmp sle i32 %nt, 1
  %is_small = icmp sle i64 %count, %chunk
  %serial1 = or i1 %is_one_t, %is_small
  br i1 %serial1, label %run_inline, label %try_lock
try_lock:
  %lk = cmpxchg ptr @g_pool_in_job, i32 0, i32 1 acquire monotonic
  %got = extractvalue { i32, i1 } %lk, 1
  br i1 %got, label %run_parallel, label %run_inline

run_inline:
  call void %fn(i64 %start, i64 %end, i32 0, ptr %ctx)
  br label %done

run_parallel:
  %nbg = sub i32 %nt, 1
  store i64 %end, ptr @g_job_end, align 8
  store i64 %chunk, ptr @g_job_chunk, align 8
  store ptr %fn, ptr @g_job_fn, align 8
  store ptr %ctx, ptr @g_job_ctx, align 8
  store atomic i64 %start, ptr @g_job_next release, align 8
  store atomic i32 %nbg, ptr @g_job_active release, align 4
  %ep = atomicrmw add ptr @g_job_epoch, i32 1 acq_rel, align 4
  call void @lml_futex_wake(ptr @g_job_epoch, i32 2147483647)
  ; Main thread participates as thread 0
  call void @run_job_chunks(i32 0)
  br label %wait_bg
wait_bg:
  %rem = load atomic i32, ptr @g_job_active acquire, align 4
  %all_done = icmp eq i32 %rem, 0
  br i1 %all_done, label %unlock, label %sleep_bg
sleep_bg:
  call void @lml_futex_wait(ptr @g_job_active, i32 %rem)
  br label %wait_bg
unlock:
  store atomic i32 0, ptr @g_pool_in_job release, align 4
  br label %done
done:
  ret void
}

; Tile-based ParallelFor2D: invokes fn(x0, y0, x1, y1, thread_id, ctx) per tile.
define internal void @p2d_trampoline(i64 %ts, i64 %te, i32 %tid, ptr %vctx) nounwind {
entry:
  %f0 = getelementptr %struct.Pbrt2DCtx, ptr %vctx, i64 0, i32 0
  %f1 = getelementptr %struct.Pbrt2DCtx, ptr %vctx, i64 0, i32 1
  %f2 = getelementptr %struct.Pbrt2DCtx, ptr %vctx, i64 0, i32 2
  %f3 = getelementptr %struct.Pbrt2DCtx, ptr %vctx, i64 0, i32 3
  %f4 = getelementptr %struct.Pbrt2DCtx, ptr %vctx, i64 0, i32 4
  %f5 = getelementptr %struct.Pbrt2DCtx, ptr %vctx, i64 0, i32 5
  %f6 = getelementptr %struct.Pbrt2DCtx, ptr %vctx, i64 0, i32 6
  %fn = load ptr, ptr %f0, align 8
  %uctx = load ptr, ptr %f1, align 8
  %x0 = load i32, ptr %f2, align 4
  %y0 = load i32, ptr %f3, align 4
  %x1 = load i32, ptr %f4, align 4
  %y1 = load i32, ptr %f5, align 4
  %nxt = load i32, ptr %f6, align 4
  %nxt64 = sext i32 %nxt to i64
  br label %loop
loop:
  %t = phi i64 [ %ts, %entry ], [ %t1, %loop ]
  %ty64 = sdiv i64 %t, %nxt64
  %tx64 = srem i64 %t, %nxt64
  %tx = trunc i64 %tx64 to i32
  %ty = trunc i64 %ty64 to i32
  %sx = shl i32 %tx, 4 ; 16x16 tiles
  %sy = shl i32 %ty, 4
  %bx0 = add i32 %x0, %sx
  %by0 = add i32 %y0, %sy
  %bx1_r = add i32 %bx0, 16
  %by1_r = add i32 %by0, 16
  %cx = icmp sgt i32 %bx1_r, %x1
  %cy = icmp sgt i32 %by1_r, %y1
  %bx1 = select i1 %cx, i32 %x1, i32 %bx1_r
  %by1 = select i1 %cy, i32 %y1, i32 %by1_r
  call void %fn(i32 %bx0, i32 %by0, i32 %bx1, i32 %by1, i32 %tid, ptr %uctx)
  %t1 = add i64 %t, 1
  %more = icmp slt i64 %t1, %te
  br i1 %more, label %loop, label %done
done:
  ret void
}

define dso_local void @lml_parallel_for_2d(i32 %x0, i32 %y0, i32 %x1, i32 %y1, ptr %fn, ptr %ctx) nounwind {
entry:
  %p2d = alloca %struct.Pbrt2DCtx, align 8
  %w = sub i32 %x1, %x0
  %h = sub i32 %y1, %y0
  %badw = icmp sle i32 %w, 0
  %badh = icmp sle i32 %h, 0
  %empty = or i1 %badw, %badh
  br i1 %empty, label %done, label %run
run:
  %w15 = add i32 %w, 15
  %h15 = add i32 %h, 15
  %nxt = sdiv i32 %w15, 16
  %nyt = sdiv i32 %h15, 16
  %nxt64 = sext i32 %nxt to i64
  %nyt64 = sext i32 %nyt to i64
  %ntiles = mul i64 %nxt64, %nyt64
  %f0 = getelementptr %struct.Pbrt2DCtx, ptr %p2d, i64 0, i32 0
  %f1 = getelementptr %struct.Pbrt2DCtx, ptr %p2d, i64 0, i32 1
  %f2 = getelementptr %struct.Pbrt2DCtx, ptr %p2d, i64 0, i32 2
  %f3 = getelementptr %struct.Pbrt2DCtx, ptr %p2d, i64 0, i32 3
  %f4 = getelementptr %struct.Pbrt2DCtx, ptr %p2d, i64 0, i32 4
  %f5 = getelementptr %struct.Pbrt2DCtx, ptr %p2d, i64 0, i32 5
  %f6 = getelementptr %struct.Pbrt2DCtx, ptr %p2d, i64 0, i32 6
  store ptr %fn, ptr %f0, align 8
  store ptr %ctx, ptr %f1, align 8
  store i32 %x0, ptr %f2, align 4
  store i32 %y0, ptr %f3, align 4
  store i32 %x1, ptr %f4, align 4
  store i32 %y1, ptr %f5, align 4
  store i32 %nxt, ptr %f6, align 4
  call void @lml_parallel_for(i64 0, i64 %ntiles, i64 1, ptr @p2d_trampoline, ptr %p2d)
  br label %done
done:
  ret void
}
