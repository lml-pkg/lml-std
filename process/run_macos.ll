; lml/process -- synchronous stdin/stdout filter (macos).

%struct.PollFd = type { i32, i16, i16 }

declare ptr @lml_alloc(i64)
declare void @lml_free(ptr)
declare void @lml_exit(i32)
declare ptr @lml_os_envp()
declare void @lml_buf_clear(ptr captures(none))
declare i32 @lml_buf_push_bytes(ptr captures(none), ptr captures(address), i32)
declare i32 @fcntl(i32, i32, ...)
declare i32 @poll(ptr, i32, i32)
declare i64 @read(i32, ptr, i64)
declare i64 @write(i32, ptr, i64)
declare i32 @close(i32)
declare ptr @__error()
declare i32 @pipe(ptr)
declare i32 @fork()
declare i32 @dup2(i32, i32)
declare i32 @open(ptr, i32, ...)
declare i32 @execve(ptr, ptr, ptr)
declare i32 @waitpid(i32, ptr, i32)

@s_devnull    = private unnamed_addr constant [10 x i8] c"/dev/null\00", align 1

; API: Run an argv vector on Linux/macOS, write input then read stdout into a cleared buffer. Use only filters that drain input first. Return 0 on failure or unsupported host.
define dso_local i32 @lml_process_run_filter(ptr %argv, ptr %body, i32 %body_len, ptr %out_body_buf) nounwind {
entry:
  %empty_env = alloca [1 x ptr], align 8
  %in_pipe = alloca [2 x i32], align 4
  %out_pipe = alloca [2 x i32], align 4
  %err_pipe = alloca [2 x i32], align 4
  %wstatus = alloca i32, align 4
  %err_byte = alloca i8, align 1
  %pfd = alloca %struct.PollFd, align 4

  call void @lml_buf_clear(ptr %out_body_buf)
  %bad_argv = icmp eq ptr %argv, null
  %bad_len = icmp slt i32 %body_len, 0
  %missing = icmp eq ptr %body, null
  %nonempty = icmp ne i32 %body_len, 0
  %bad_input = and i1 %missing, %nonempty
  %bad_args = or i1 %bad_argv, %bad_len
  %invalid = or i1 %bad_args, %bad_input
  br i1 %invalid, label %ret0, label %check_path
check_path:
  %path = load ptr, ptr %argv, align 8
  %no_path = icmp eq ptr %path, null
  br i1 %no_path, label %ret0, label %open_pipes
open_pipes:

  %r_ip = call i32 @pipe(ptr %in_pipe)
  %ok_ip = icmp eq i32 %r_ip, 0
  br i1 %ok_ip, label %mk_op, label %ret0

mk_op:
  %r_op = call i32 @pipe(ptr %out_pipe)
  %ok_op = icmp eq i32 %r_op, 0
  br i1 %ok_op, label %mk_ep, label %fail_ip

mk_ep:
  %r_ep = call i32 @pipe(ptr %err_pipe)
  %ok_ep = icmp eq i32 %r_ep, 0
  br i1 %ok_ep, label %load_fds, label %fail_op

load_fds:
  %in_rd_p = getelementptr [2 x i32], ptr %in_pipe, i64 0, i64 0
  %in_wr_p = getelementptr [2 x i32], ptr %in_pipe, i64 0, i64 1
  %out_rd_p = getelementptr [2 x i32], ptr %out_pipe, i64 0, i64 0
  %out_wr_p = getelementptr [2 x i32], ptr %out_pipe, i64 0, i64 1
  %err_rd_p = getelementptr [2 x i32], ptr %err_pipe, i64 0, i64 0
  %err_wr_p = getelementptr [2 x i32], ptr %err_pipe, i64 0, i64 1
  %in_rd = load i32, ptr %in_rd_p, align 4
  %in_wr = load i32, ptr %in_wr_p, align 4
  %out_rd = load i32, ptr %out_rd_p, align 4
  %out_wr = load i32, ptr %out_wr_p, align 4
  %err_rd = load i32, ptr %err_rd_p, align 4
  %err_wr = load i32, ptr %err_wr_p, align 4
  ; Set FD_CLOEXEC (F_SETFD=2, FD_CLOEXEC=1) on all pipe ends and F_SETNOSIGPIPE(73)=1 on in_wr
  %ce1 = call i32 (i32, i32, ...) @fcntl(i32 %in_rd, i32 2, i32 1)
  %ce2 = call i32 (i32, i32, ...) @fcntl(i32 %in_wr, i32 2, i32 1)
  %ce3 = call i32 (i32, i32, ...) @fcntl(i32 %out_rd, i32 2, i32 1)
  %ce4 = call i32 (i32, i32, ...) @fcntl(i32 %out_wr, i32 2, i32 1)
  %ce5 = call i32 (i32, i32, ...) @fcntl(i32 %err_rd, i32 2, i32 1)
  %ce6 = call i32 (i32, i32, ...) @fcntl(i32 %err_wr, i32 2, i32 1)
  %nsp = call i32 (i32, i32, ...) @fcntl(i32 %in_wr, i32 73, i32 1)

  %pid = call i32 @fork()
  %fk_err = icmp slt i32 %pid, 0
  br i1 %fk_err, label %fail_all_pipes, label %chk_child

chk_child:
  %is_child = icmp eq i32 %pid, 0
  br i1 %is_child, label %child, label %parent

child:
  %c1 = call i32 @close(i32 %in_wr)
  %c2 = call i32 @close(i32 %out_rd)
  %c3 = call i32 @close(i32 %err_rd)
  %ow_is0 = icmp eq i32 %out_wr, 0
  br i1 %ow_is0, label %move_ow, label %dup_in
move_ow:
  %ow_new = call i32 (i32, i32, ...) @fcntl(i32 %out_wr, i32 0, i32 3)
  %ow_bad = icmp slt i32 %ow_new, 0
  br i1 %ow_bad, label %child_fail, label %dup_in
dup_in:
  %ow_eff = phi i32 [ %out_wr, %child ], [ %ow_new, %move_ow ]
  %in_is0 = icmp eq i32 %in_rd, 0
  br i1 %in_is0, label %in_clear_ce, label %in_dup2
in_clear_ce:
  %f0 = call i32 (i32, i32, ...) @fcntl(i32 0, i32 2, i32 0)
  br label %dup_out
in_dup2:
  %d0 = call i32 @dup2(i32 %in_rd, i32 0)
  %d0_bad = icmp slt i32 %d0, 0
  br i1 %d0_bad, label %child_fail, label %dup_out
dup_out:
  %ow_is1 = icmp eq i32 %ow_eff, 1
  br i1 %ow_is1, label %out_clear_ce, label %out_dup2
out_clear_ce:
  %f1 = call i32 (i32, i32, ...) @fcntl(i32 1, i32 2, i32 0)
  br label %dup_err
out_dup2:
  %d1 = call i32 @dup2(i32 %ow_eff, i32 1)
  %d1_bad = icmp slt i32 %d1, 0
  br i1 %d1_bad, label %child_fail, label %dup_err
dup_err:
  %nfd = call i32 (ptr, i32, ...) @open(ptr @s_devnull, i32 1)
  %nfd_ok = icmp sge i32 %nfd, 0
  br i1 %nfd_ok, label %dup_err_do, label %do_exec
dup_err_do:
  %d2 = call i32 @dup2(i32 %nfd, i32 2)
  %nfd_extra = icmp sgt i32 %nfd, 2
  br i1 %nfd_extra, label %close_nfd, label %do_exec
close_nfd:
  %cn = call i32 @close(i32 %nfd)
  br label %do_exec

do_exec:
  store ptr null, ptr %empty_env, align 8
  %env0 = call ptr @lml_os_envp()
  %env_null = icmp eq ptr %env0, null
  %env_use = select i1 %env_null, ptr %empty_env, ptr %env0
  %er = call i32 @execve(ptr %path, ptr %argv, ptr %env_use)
  br label %child_fail

child_fail:
  store i8 1, ptr %err_byte, align 1
  %ew = call i64 @write(i32 %err_wr, ptr %err_byte, i64 1)
  call void @lml_exit(i32 127)
  unreachable

parent:
  %p1 = call i32 @close(i32 %in_rd)
  %p2 = call i32 @close(i32 %out_wr)
  %p3 = call i32 @close(i32 %err_wr)
  br label %read_exec_status

read_exec_status:
  %es = call i64 @read(i32 %err_rd, ptr %err_byte, i64 1)
  %es_neg = icmp slt i64 %es, 0
  br i1 %es_neg, label %es_chk_ei, label %exec_status_done
es_chk_ei:
  %ep_es = call ptr @__error()
  %ev_es = load i32, ptr %ep_es, align 4
  %es_ei = icmp eq i32 %ev_es, 4
  br i1 %es_ei, label %read_exec_status, label %exec_status_done

exec_status_done:
  %p4 = call i32 @close(i32 %err_rd)
  %exec_ok = icmp eq i64 %es, 0
  %need_write = icmp sgt i32 %body_len, 0
  %do_write = and i1 %exec_ok, %need_write
  br i1 %do_write, label %write_prep, label %close_in_wr

write_prep:
  %pf0 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 0
  %pf1 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %pf2 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  br label %write_loop

write_loop:
  %woff = phi i32 [ 0, %write_prep ], [ %woff_n, %write_adv ], [ %woff, %write_poll_eintr ]
  %wdone = icmp sge i32 %woff, %body_len
  br i1 %wdone, label %close_in_wr, label %write_poll

write_poll:
  store i32 %in_wr, ptr %pf0, align 4
  store i16 4, ptr %pf1, align 2 ; POLLOUT = 4
  store i16 0, ptr %pf2, align 2
  %wpr = call i32 @poll(ptr %pfd, i32 1, i32 30000)
  %wp_neg = icmp slt i32 %wpr, 0
  br i1 %wp_neg, label %wp_chk_ei, label %write_poll_chk
wp_chk_ei:
  %ep_wp = call ptr @__error()
  %ev_wp = load i32, ptr %ep_wp, align 4
  %wp_ei = icmp eq i32 %ev_wp, 4
  br i1 %wp_ei, label %write_poll_eintr, label %close_in_wr_fail
write_poll_eintr:
  br label %write_loop
write_poll_chk:
  %wp_pos = icmp sgt i32 %wpr, 0
  br i1 %wp_pos, label %write_chk_rev, label %close_in_wr_fail
write_chk_rev:
  %wrev = load i16, ptr %pf2, align 2
  %wbad = and i16 %wrev, 56 ; POLLERR(8) | POLLHUP(16) | POLLNVAL(32)
  %has_wbad = icmp ne i16 %wbad, 0
  br i1 %has_wbad, label %close_in_wr_fail, label %write_do
write_do:
  %wo64 = zext i32 %woff to i64
  %wp = getelementptr i8, ptr %body, i64 %wo64
  %wrem = sub i32 %body_len, %woff
  %wrem64 = zext i32 %wrem to i64
  %wn = call i64 @write(i32 %in_wr, ptr %wp, i64 %wrem64)
  %wn_pos = icmp sgt i64 %wn, 0
  br i1 %wn_pos, label %write_adv, label %write_chk_neg
write_chk_neg:
  %wn_neg = icmp slt i64 %wn, 0
  br i1 %wn_neg, label %wn_chk_ei, label %close_in_wr_fail
wn_chk_ei:
  %ep_wn = call ptr @__error()
  %ev_wn = load i32, ptr %ep_wn, align 4
  %wn_ei = icmp eq i32 %ev_wn, 4
  br i1 %wn_ei, label %write_poll_eintr, label %close_in_wr_fail
write_adv:
  %wn32 = trunc i64 %wn to i32
  %woff_n = add i32 %woff, %wn32
  br label %write_loop

close_in_wr_fail:
  br label %close_in_wr

close_in_wr:
  %write_ok = phi i1 [ %exec_ok, %exec_status_done ], [ true, %write_loop ], [ false, %close_in_wr_fail ]
  %p5 = call i32 @close(i32 %in_wr)
  %chunk = call ptr @lml_alloc(i64 4096)
  %ch_ok = icmp ne ptr %chunk, null
  %do_read = and i1 %exec_ok, %ch_ok
  br i1 %do_read, label %read_loop, label %read_skip

read_skip:
  br label %close_out_rd

read_loop:
  %rok_phi = phi i1 [ true, %close_in_wr ], [ %rok_phi, %read_chk_ei ], [ %rok_n, %read_push_done ]
  %rn = call i64 @read(i32 %out_rd, ptr %chunk, i64 4096)
  %rn_pos = icmp sgt i64 %rn, 0
  br i1 %rn_pos, label %read_push, label %read_chk_neg
read_chk_neg:
  %rn_neg = icmp slt i64 %rn, 0
  br i1 %rn_neg, label %read_chk_ei, label %read_end
read_chk_ei:
  %ep_rn = call ptr @__error()
  %ev_rn = load i32, ptr %ep_rn, align 4
  %rn_ei = icmp eq i32 %ev_rn, 4
  br i1 %rn_ei, label %read_loop, label %read_end
read_push:
  br i1 %rok_phi, label %read_push_do, label %read_push_done
read_push_do:
  %rn32 = trunc i64 %rn to i32
  %pb = call i32 @lml_buf_push_bytes(ptr %out_body_buf, ptr %chunk, i32 %rn32)
  %pb_ok = icmp ne i32 %pb, 0
  br label %read_push_done
read_push_done:
  %rok_n = phi i1 [ false, %read_push ], [ %pb_ok, %read_push_do ]
  br label %read_loop
read_end:
  %rn_eof = icmp eq i64 %rn, 0
  %rok_final = and i1 %rok_phi, %rn_eof
  br label %close_out_rd

close_out_rd:
  %read_ok = phi i1 [ false, %read_skip ], [ %rok_final, %read_end ]
  %p6 = call i32 @close(i32 %out_rd)
  call void @lml_free(ptr %chunk)
  store i32 0, ptr %wstatus, align 4
  br label %wait_loop

wait_loop:
  %wr = call i32 @waitpid(i32 %pid, ptr %wstatus, i32 0)
  %wr_neg = icmp slt i32 %wr, 0
  br i1 %wr_neg, label %wait_chk_ei, label %wait_done
wait_chk_ei:
  %ep_w = call ptr @__error()
  %ev_w = load i32, ptr %ep_w, align 4
  %wr_ei = icmp eq i32 %ev_w, 4
  br i1 %wr_ei, label %wait_loop, label %wait_done

wait_done:
  %wr_ok = icmp eq i32 %wr, %pid
  %ws = load i32, ptr %wstatus, align 4
  %ws_masked = and i32 %ws, 65535
  %exit0 = icmp eq i32 %ws_masked, 0
  %ok0 = and i1 %exec_ok, %write_ok
  %ok1 = and i1 %read_ok, %wr_ok
  %ok2 = and i1 %ok0, %ok1
  %all_ok = and i1 %ok2, %exit0
  br i1 %all_ok, label %ret1, label %fail_clear

fail_clear:
  call void @lml_buf_clear(ptr %out_body_buf)
  ret i32 0

ret1:
  ret i32 1

fail_all_pipes:
  %ca1 = call i32 @close(i32 %err_rd)
  %ca2 = call i32 @close(i32 %err_wr)
  br label %fail_op

fail_op:
  %fop0 = getelementptr [2 x i32], ptr %out_pipe, i64 0, i64 0
  %fop1 = getelementptr [2 x i32], ptr %out_pipe, i64 0, i64 1
  %fo0 = load i32, ptr %fop0, align 4
  %fo1 = load i32, ptr %fop1, align 4
  %co1 = call i32 @close(i32 %fo0)
  %co2 = call i32 @close(i32 %fo1)
  br label %fail_ip

fail_ip:
  %fip0 = getelementptr [2 x i32], ptr %in_pipe, i64 0, i64 0
  %fip1 = getelementptr [2 x i32], ptr %in_pipe, i64 0, i64 1
  %fi0 = load i32, ptr %fip0, align 4
  %fi1 = load i32, ptr %fip1, align 4
  %ci1 = call i32 @close(i32 %fi0)
  %ci2 = call i32 @close(i32 %fi1)
  br label %ret0

ret0:
  ret i32 0
}
