; lml/process -- fork/pipe worker pool (Linux).

%struct.LmlByteBuf = type { ptr, i32, i32 }

declare void @lml_exit(i32)
declare ptr @lml_alloc(i64) nounwind
declare ptr @lml_alloc_zero(i64) nounwind
declare void @lml_free(ptr) nounwind
declare i32 @lml_buf_push_bytes(ptr captures(none), ptr captures(address), i32) nounwind
declare i64 @lml_linux_syscall1_by_id(i32, i64) nounwind
declare i64 @lml_linux_syscall2_by_id(i32, i64, i64) nounwind
declare i64 @lml_linux_syscall3_by_id(i32, i64, i64, i64) nounwind
declare i64 @lml_linux_syscall4_by_id(i32, i64, i64, i64, i64) nounwind
declare i64 @lml_linux_syscall5_by_id(i32, i64, i64, i64, i64, i64) nounwind
declare i64 @lml_linux_sys_fcntl(i64, i64, i64) nounwind

; Write all %len bytes from %buf to %fd, handling partial writes and -EINTR.
; Returns 1 on success, 0 on error.
; API: Write all bytes to a Linux worker pipe. Return 1 on success or 0 on failure or unsupported host.
define dso_local i32 @lml_process_fd_write_all(i32 %fd, ptr %buf, i32 %len) nounwind {
entry:
  %bad_fd = icmp slt i32 %fd, 0
  %bad_len = icmp slt i32 %len, 0
  %bad0 = or i1 %bad_fd, %bad_len
  br i1 %bad0, label %ret0, label %chk_zero

chk_zero:
  %is0 = icmp eq i32 %len, 0
  br i1 %is0, label %ret1, label %chk_buf

chk_buf:
  %bnull = icmp eq ptr %buf, null
  br i1 %bnull, label %ret0, label %prep

prep:
  %fd64 = sext i32 %fd to i64
  br label %loop

loop:
  %off = phi i32 [ 0, %prep ], [ %off_n, %step ]
  %done = icmp sge i32 %off, %len
  br i1 %done, label %ret1, label %do_write

do_write:
  %o64 = zext i32 %off to i64
  %rem = sub i32 %len, %off
  %r64 = zext i32 %rem to i64
  %p = getelementptr i8, ptr %buf, i64 %o64
  %pi = ptrtoint ptr %p to i64
  %n = call i64 @lml_linux_syscall3_by_id(i32 1, i64 %fd64, i64 %pi, i64 %r64)
  %is_ei = icmp eq i64 %n, -4
  br i1 %is_ei, label %step, label %chk_pos

chk_pos:
  %pos = icmp sgt i64 %n, 0
  br i1 %pos, label %adv, label %ret0

adv:
  %n32 = trunc i64 %n to i32
  %off_adv = add i32 %off, %n32
  br label %step

step:
  %off_n = phi i32 [ %off, %do_write ], [ %off_adv, %adv ]
  br label %loop

ret1:
  ret i32 1

ret0:
  ret i32 0
}

; Read all bytes from %fd until EOF (handling -EINTR) and append them into %out_buf (%struct.LmlByteBuf*).
; Returns 1 on success, 0 on error.
; API: Append a Linux worker pipe to a ByteBuf through EOF. Return 1 on success or 0 on failure or unsupported host.
define dso_local i32 @lml_process_fd_read_all(i32 %fd, ptr %out_buf) nounwind {
entry:
  %bad_fd = icmp slt i32 %fd, 0
  %bad_buf = icmp eq ptr %out_buf, null
  %bad = or i1 %bad_fd, %bad_buf
  br i1 %bad, label %ret0, label %alloc_chunk

alloc_chunk:
  %chunk = call ptr @lml_alloc(i64 16384)
  %c_nn = icmp ne ptr %chunk, null
  br i1 %c_nn, label %prep, label %ret0

prep:
  %fd64 = sext i32 %fd to i64
  %chi = ptrtoint ptr %chunk to i64
  br label %loop

loop:
  %n = call i64 @lml_linux_syscall3_by_id(i32 0, i64 %fd64, i64 %chi, i64 16384)
  %is_ei = icmp eq i64 %n, -4
  br i1 %is_ei, label %loop, label %chk_eof

chk_eof:
  %is_eof = icmp eq i64 %n, 0
  br i1 %is_eof, label %done_ok, label %chk_pos

chk_pos:
  %pos = icmp sgt i64 %n, 0
  br i1 %pos, label %push, label %done_err

push:
  %n32 = trunc i64 %n to i32
  %pok = call i32 @lml_buf_push_bytes(ptr %out_buf, ptr %chunk, i32 %n32)
  %ok_b = icmp ne i32 %pok, 0
  br i1 %ok_b, label %loop, label %done_err

done_ok:
  call void @lml_free(ptr %chunk)
  ret i32 1

done_err:
  call void @lml_free(ptr %chunk)
  br label %ret0

ret0:
  ret i32 0
}

; Spawn %workers isolated child processes via zero-CRT pipe2(O_CLOEXEC) + clone(SIGCHLD, 0, 0, 0, 0).
; Each child gets its own uncontended heap and runs:
;   void %child_fn(i32 %w, i32 %workers, i32 %write_fd, ptr %ctx)
; After spawning all children, parent sequentially drains each child's pipe via:
;   void %parent_fn(i32 %w, i32 %workers, i32 %read_fd, ptr %ctx)
; closes the read fd, then reaps every child via wait4.
; Returns 1 if all children ran and exited 0, else 0 (caller falls back to threads).
; API: Fork at least two Linux workers from a single-threaded parent, drain and reap. See README for callback ABI. Return 0 if unsupported or failed.
define dso_local i32 @lml_process_fork_workers(i32 %workers, ptr %child_fn, ptr %parent_fn, ptr %ctx) nounwind {
entry:
  %fds = alloca [2 x i32], align 4
  %wstatus = alloca i32, align 4

  %cf_null = icmp eq ptr %child_fn, null
  %pf_null = icmp eq ptr %parent_fn, null
  %bad_fn = or i1 %cf_null, %pf_null
  br i1 %bad_fn, label %ret0, label %clamp

clamp:
  %lt2 = icmp slt i32 %workers, 2
  %nw = select i1 %lt2, i32 2, i32 %workers
  %nw64 = sext i32 %nw to i64
  %rfds_bytes = mul i64 %nw64, 4
  %pids_bytes = mul i64 %nw64, 8
  %rfds = call ptr @lml_alloc_zero(i64 %rfds_bytes)
  %pids = call ptr @lml_alloc_zero(i64 %pids_bytes)
  %r_ok = icmp ne ptr %rfds, null
  %p_ok = icmp ne ptr %pids, null
  %alloc_ok = and i1 %r_ok, %p_ok
  br i1 %alloc_ok, label %spawn_prep, label %fail_alloc

fail_alloc:
  call void @lml_free(ptr %rfds)
  call void @lml_free(ptr %pids)
  br label %ret0

spawn_prep:
  %fds_i = ptrtoint ptr %fds to i64
  %fd0_p = getelementptr [2 x i32], ptr %fds, i64 0, i64 0
  %fd1_p = getelementptr [2 x i32], ptr %fds, i64 0, i64 1
  br label %spawn_loop

spawn_loop:
  %w = phi i32 [ 0, %spawn_prep ], [ %wn, %parent_rec ]
  %w_lt = icmp slt i32 %w, %nw
  br i1 %w_lt, label %spawn_pipe, label %drain_prep

spawn_pipe:
  ; sys id 17 = pipe2(&fds, O_CLOEXEC=524288)
  %pr = call i64 @lml_linux_syscall2_by_id(i32 17, i64 %fds_i, i64 524288)
  %p_good = icmp eq i64 %pr, 0
  br i1 %p_good, label %spawn_clone, label %spawn_fail_pipe

spawn_fail_pipe:
  br label %spawn_fail

spawn_clone:
  %rfd32 = load i32, ptr %fd0_p, align 4
  %wfd32 = load i32, ptr %fd1_p, align 4
  %rfd64 = sext i32 %rfd32 to i64
  %wfd64 = sext i32 %wfd32 to i64
  ; Best-effort bump pipe buffer to 256 KiB (F_SETPIPE_SZ=1031) to prevent write stalls.
  %ps_rc = call i64 @lml_linux_sys_fcntl(i64 %wfd64, i64 1031, i64 262144)
  ; sys id 6 = clone(SIGCHLD=17, 0, 0, 0, 0) -- exact fork semantics
  %pid = call i64 @lml_linux_syscall5_by_id(i32 6, i64 17, i64 0, i64 0, i64 0, i64 0)
  %cl_err = icmp slt i64 %pid, 0
  br i1 %cl_err, label %spawn_fail_clone, label %chk_child

spawn_fail_clone:
  %fc0 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %rfd64)
  %fc1 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %wfd64)
  br label %spawn_fail

chk_child:
  %is_child = icmp eq i64 %pid, 0
  br i1 %is_child, label %child_entry, label %parent_rec

child_entry:
  ; Close own read end and every read end inherited from earlier iterations.
  %cc0 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %rfd64)
  br label %child_close_prev

child_close_prev:
  %ck = phi i32 [ 0, %child_entry ], [ %ckn, %child_close_body ]
  %ck_lt = icmp slt i32 %ck, %w
  br i1 %ck_lt, label %child_close_body, label %child_run

child_close_body:
  %ck64 = sext i32 %ck to i64
  %ck_p = getelementptr i32, ptr %rfds, i64 %ck64
  %prev_rfd = load i32, ptr %ck_p, align 4
  %prev_rfd64 = sext i32 %prev_rfd to i64
  %cc_prev = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %prev_rfd64)
  %ckn = add i32 %ck, 1
  br label %child_close_prev

child_run:
  call void %child_fn(i32 %w, i32 %nw, i32 %wfd32, ptr %ctx)
  %cc_w = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %wfd64)
  call void @lml_exit(i32 0)
  unreachable

parent_rec:
  %pc_w = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %wfd64)
  %w64 = sext i32 %w to i64
  %r_slot = getelementptr i32, ptr %rfds, i64 %w64
  %p_slot = getelementptr i64, ptr %pids, i64 %w64
  store i32 %rfd32, ptr %r_slot, align 4
  store i64 %pid, ptr %p_slot, align 8
  %wn = add i32 %w, 1
  br label %spawn_loop

; Drain every child pipe sequentially to EOF BEFORE wait4 so children never block on full pipes.
drain_prep:
  br label %drain_loop

drain_loop:
  %d = phi i32 [ 0, %drain_prep ], [ %dn, %drain_body ]
  %d_lt = icmp slt i32 %d, %nw
  br i1 %d_lt, label %drain_body, label %wait_prep

drain_body:
  %d64 = sext i32 %d to i64
  %dr_p = getelementptr i32, ptr %rfds, i64 %d64
  %drfd = load i32, ptr %dr_p, align 4
  call void %parent_fn(i32 %d, i32 %nw, i32 %drfd, ptr %ctx)
  %drfd64 = sext i32 %drfd to i64
  %dc = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %drfd64)
  %dn = add i32 %d, 1
  br label %drain_loop

wait_prep:
  %ws_i = ptrtoint ptr %wstatus to i64
  br label %wait_outer

wait_outer:
  %j = phi i32 [ 0, %wait_prep ], [ %jn, %wait_done_one ]
  %all_ok = phi i1 [ true, %wait_prep ], [ %ok_next, %wait_done_one ]
  %j_lt = icmp slt i32 %j, %nw
  br i1 %j_lt, label %wait_start_one, label %finish

wait_start_one:
  %j64 = sext i32 %j to i64
  %jp_p = getelementptr i64, ptr %pids, i64 %j64
  %jpid = load i64, ptr %jp_p, align 8
  store i32 0, ptr %wstatus, align 4
  br label %wait_retry

wait_retry:
  ; sys id 8 = wait4(pid, &wstatus, 0, NULL)
  %wr = call i64 @lml_linux_syscall4_by_id(i32 8, i64 %jpid, i64 %ws_i, i64 0, i64 0)
  %wr_ei = icmp eq i64 %wr, -4
  br i1 %wr_ei, label %wait_retry, label %wait_done_one

wait_done_one:
  %wr_eq = icmp eq i64 %wr, %jpid
  %ws = load i32, ptr %wstatus, align 4
  %ws_m = and i32 %ws, 65535
  %ex0 = icmp eq i32 %ws_m, 0
  %one_ok = and i1 %wr_eq, %ex0
  %ok_next = and i1 %all_ok, %one_ok
  %jn = add i32 %j, 1
  br label %wait_outer

finish:
  call void @lml_free(ptr %rfds)
  call void @lml_free(ptr %pids)
  %retv = zext i1 %all_ok to i32
  ret i32 %retv

; Partial spawn failure: close all open read fds first (unblocking children), then reap all spawned children.
spawn_fail:
  %spawned = phi i32 [ %w, %spawn_fail_pipe ], [ %w, %spawn_fail_clone ]
  %fws_i = ptrtoint ptr %wstatus to i64
  br label %sf_close_loop

sf_close_loop:
  %sc_i = phi i32 [ 0, %spawn_fail ], [ %sc_n, %sf_close_body ]
  %sc_lt = icmp slt i32 %sc_i, %spawned
  br i1 %sc_lt, label %sf_close_body, label %sf_wait_outer

sf_close_body:
  %sc64 = sext i32 %sc_i to i64
  %sr_p = getelementptr i32, ptr %rfds, i64 %sc64
  %srfd = load i32, ptr %sr_p, align 4
  %srfd64 = sext i32 %srfd to i64
  %scc = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %srfd64)
  %sc_n = add i32 %sc_i, 1
  br label %sf_close_loop

sf_wait_outer:
  %sw_i = phi i32 [ 0, %sf_close_loop ], [ %sw_n, %sf_wait_done ]
  %sw_lt = icmp slt i32 %sw_i, %spawned
  br i1 %sw_lt, label %sf_wait_start, label %sf_free

sf_wait_start:
  %sw64 = sext i32 %sw_i to i64
  %sp_p = getelementptr i64, ptr %pids, i64 %sw64
  %spid = load i64, ptr %sp_p, align 8
  br label %sf_wait_retry

sf_wait_retry:
  %swr = call i64 @lml_linux_syscall4_by_id(i32 8, i64 %spid, i64 %fws_i, i64 0, i64 0)
  %swr_ei = icmp eq i64 %swr, -4
  br i1 %swr_ei, label %sf_wait_retry, label %sf_wait_done

sf_wait_done:
  %sw_n = add i32 %sw_i, 1
  br label %sf_wait_outer

sf_free:
  call void @lml_free(ptr %rfds)
  call void @lml_free(ptr %pids)
  br label %ret0

ret0:
  ret i32 0
}
