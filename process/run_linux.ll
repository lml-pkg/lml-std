; lml/process -- synchronous stdin/stdout filter (linux).

%struct.PollFd = type { i32, i16, i16 }
%struct.TimeSpec = type { i64, i64 }

declare ptr @lml_alloc(i64)
declare void @lml_free(ptr)
declare void @lml_exit(i32)
declare ptr @lml_os_envp()
declare void @lml_buf_clear(ptr captures(none))
declare i32 @lml_buf_push_bytes(ptr captures(none), ptr captures(address), i32)
declare i64 @lml_linux_syscall1_by_id(i32, i64)
declare i64 @lml_linux_syscall2_by_id(i32, i64, i64)
declare i64 @lml_linux_syscall3_by_id(i32, i64, i64, i64)
declare i64 @lml_linux_syscall4_by_id(i32, i64, i64, i64, i64)
declare i64 @lml_linux_syscall5_by_id(i32, i64, i64, i64, i64, i64)
declare i64 @lml_linux_sys_ppoll(i64, i64, i64, i64, i64)
declare i64 @lml_linux_sys_fcntl(i64, i64, i64)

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
  %ts = alloca %struct.TimeSpec, align 8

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

  ; Open 3 pipes with O_CLOEXEC (524288)
  %ip_i = ptrtoint ptr %in_pipe to i64
  %op_i = ptrtoint ptr %out_pipe to i64
  %ep_i = ptrtoint ptr %err_pipe to i64
  %r_ip = call i64 @lml_linux_syscall2_by_id(i32 17, i64 %ip_i, i64 524288)
  %ok_ip = icmp eq i64 %r_ip, 0
  br i1 %ok_ip, label %mk_op, label %ret0

mk_op:
  %r_op = call i64 @lml_linux_syscall2_by_id(i32 17, i64 %op_i, i64 524288)
  %ok_op = icmp eq i64 %r_op, 0
  br i1 %ok_op, label %mk_ep, label %fail_ip

mk_ep:
  %r_ep = call i64 @lml_linux_syscall2_by_id(i32 17, i64 %ep_i, i64 524288)
  %ok_ep = icmp eq i64 %r_ep, 0
  br i1 %ok_ep, label %load_fds, label %fail_op

load_fds:
  %in_rd_p = getelementptr [2 x i32], ptr %in_pipe, i64 0, i64 0
  %in_wr_p = getelementptr [2 x i32], ptr %in_pipe, i64 0, i64 1
  %out_rd_p = getelementptr [2 x i32], ptr %out_pipe, i64 0, i64 0
  %out_wr_p = getelementptr [2 x i32], ptr %out_pipe, i64 0, i64 1
  %err_rd_p = getelementptr [2 x i32], ptr %err_pipe, i64 0, i64 0
  %err_wr_p = getelementptr [2 x i32], ptr %err_pipe, i64 0, i64 1
  %in_rd32 = load i32, ptr %in_rd_p, align 4
  %in_wr32 = load i32, ptr %in_wr_p, align 4
  %out_rd32 = load i32, ptr %out_rd_p, align 4
  %out_wr32 = load i32, ptr %out_wr_p, align 4
  %err_rd32 = load i32, ptr %err_rd_p, align 4
  %err_wr32 = load i32, ptr %err_wr_p, align 4
  %in_rd = sext i32 %in_rd32 to i64
  %in_wr = sext i32 %in_wr32 to i64
  %out_rd = sext i32 %out_rd32 to i64
  %out_wr = sext i32 %out_wr32 to i64
  %err_rd = sext i32 %err_rd32 to i64
  %err_wr = sext i32 %err_wr32 to i64

  ; Fork via clone(SIGCHLD=17, 0, 0, 0, 0)
  %pid = call i64 @lml_linux_syscall5_by_id(i32 6, i64 17, i64 0, i64 0, i64 0, i64 0)
  %cl_err = icmp slt i64 %pid, 0
  br i1 %cl_err, label %fail_all_pipes, label %chk_child

chk_child:
  %is_child = icmp eq i64 %pid, 0
  br i1 %is_child, label %child, label %parent

child:
  %c1 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %in_wr)
  %c2 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %out_rd)
  %c3 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %err_rd)
  ; Avoid collision if out_wr == 0 before dup3(..., 0, 0)
  %ow_is0 = icmp eq i64 %out_wr, 0
  br i1 %ow_is0, label %move_ow, label %dup_in
move_ow:
  %ow_new = call i64 @lml_linux_sys_fcntl(i64 %out_wr, i64 0, i64 3) ; F_DUPFD=0, minfd=3
  %ow_bad = icmp slt i64 %ow_new, 0
  br i1 %ow_bad, label %child_fail, label %dup_in
dup_in:
  %ow_eff = phi i64 [ %out_wr, %child ], [ %ow_new, %move_ow ]
  %in_is0 = icmp eq i64 %in_rd, 0
  br i1 %in_is0, label %in_clear_ce, label %in_dup3
in_clear_ce:
  %f0 = call i64 @lml_linux_sys_fcntl(i64 0, i64 2, i64 0) ; F_SETFD=2, 0
  br label %dup_out
in_dup3:
  %d0 = call i64 @lml_linux_syscall3_by_id(i32 16, i64 %in_rd, i64 0, i64 0)
  %d0_bad = icmp slt i64 %d0, 0
  br i1 %d0_bad, label %child_fail, label %dup_out
dup_out:
  %ow_is1 = icmp eq i64 %ow_eff, 1
  br i1 %ow_is1, label %out_clear_ce, label %out_dup3
out_clear_ce:
  %f1 = call i64 @lml_linux_sys_fcntl(i64 1, i64 2, i64 0)
  br label %dup_err
out_dup3:
  %d1 = call i64 @lml_linux_syscall3_by_id(i32 16, i64 %ow_eff, i64 1, i64 0)
  %d1_bad = icmp slt i64 %d1, 0
  br i1 %d1_bad, label %child_fail, label %dup_err
dup_err:
  ; Redirect stderr to /dev/null best-effort
  %dn_i = ptrtoint ptr @s_devnull to i64
  %nfd = call i64 @lml_linux_syscall4_by_id(i32 13, i64 -100, i64 %dn_i, i64 524289, i64 0)
  %nfd_ok = icmp sge i64 %nfd, 0
  br i1 %nfd_ok, label %dup_err_do, label %do_exec
dup_err_do:
  %nfd_is2 = icmp eq i64 %nfd, 2
  br i1 %nfd_is2, label %err_clear_ce, label %err_dup3
err_clear_ce:
  %f2 = call i64 @lml_linux_sys_fcntl(i64 2, i64 2, i64 0)
  br label %do_exec
err_dup3:
  %d2 = call i64 @lml_linux_syscall3_by_id(i32 16, i64 %nfd, i64 2, i64 0)
  br label %do_exec

do_exec:
  store ptr null, ptr %empty_env, align 8
  %env0 = call ptr @lml_os_envp()
  %env_null = icmp eq ptr %env0, null
  %env_use = select i1 %env_null, ptr %empty_env, ptr %env0
  %ex_i = ptrtoint ptr %path to i64
  %av_i = ptrtoint ptr %argv to i64
  %ev_i = ptrtoint ptr %env_use to i64
  %er = call i64 @lml_linux_syscall3_by_id(i32 7, i64 %ex_i, i64 %av_i, i64 %ev_i)
  br label %child_fail

child_fail:
  store i8 1, ptr %err_byte, align 1
  %eb_i = ptrtoint ptr %err_byte to i64
  %ew = call i64 @lml_linux_syscall3_by_id(i32 1, i64 %err_wr, i64 %eb_i, i64 1)
  call void @lml_exit(i32 127)
  unreachable

parent:
  %p1 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %in_rd)
  %p2 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %out_wr)
  %p3 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %err_wr)
  br label %read_exec_status

read_exec_status:
  %eb_pi = ptrtoint ptr %err_byte to i64
  %es = call i64 @lml_linux_syscall3_by_id(i32 0, i64 %err_rd, i64 %eb_pi, i64 1)
  %es_ei = icmp eq i64 %es, -4
  br i1 %es_ei, label %read_exec_status, label %exec_status_done

exec_status_done:
  %p4 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %err_rd)
  %exec_ok = icmp eq i64 %es, 0
  %need_write = icmp sgt i32 %body_len, 0
  %do_write = and i1 %exec_ok, %need_write
  br i1 %do_write, label %write_prep, label %close_in_wr

write_prep:
  %pf0 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 0
  %pf1 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %pf2 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  %ts0 = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 0
  %ts1 = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 1
  %pfd_i = ptrtoint ptr %pfd to i64
  %ts_i = ptrtoint ptr %ts to i64
  br label %write_loop

write_loop:
  %woff = phi i32 [ 0, %write_prep ], [ %woff_n, %write_adv ], [ %woff, %write_poll_eintr ]
  %wdone = icmp sge i32 %woff, %body_len
  br i1 %wdone, label %close_in_wr, label %write_poll

write_poll:
  ; Check POLLOUT without triggering SIGPIPE if child closed stdin early
  store i32 %in_wr32, ptr %pf0, align 4
  store i16 4, ptr %pf1, align 2 ; POLLOUT = 4
  store i16 0, ptr %pf2, align 2
  store i64 30, ptr %ts0, align 8
  store i64 0, ptr %ts1, align 8
  %wpr = call i64 @lml_linux_sys_ppoll(i64 %pfd_i, i64 1, i64 %ts_i, i64 0, i64 8)
  %wp_ei = icmp eq i64 %wpr, -4
  br i1 %wp_ei, label %write_poll_eintr, label %write_poll_chk
write_poll_eintr:
  br label %write_loop
write_poll_chk:
  %wp_pos = icmp sgt i64 %wpr, 0
  br i1 %wp_pos, label %write_chk_rev, label %close_in_wr_fail
write_chk_rev:
  %wrev = load i16, ptr %pf2, align 2
  %wbad = and i16 %wrev, 56 ; POLLERR(8) | POLLHUP(16) | POLLNVAL(32)
  %has_wbad = icmp ne i16 %wbad, 0
  br i1 %has_wbad, label %close_in_wr_fail, label %write_do
write_do:
  %wo64 = zext i32 %woff to i64
  %wp = getelementptr i8, ptr %body, i64 %wo64
  %wpi = ptrtoint ptr %wp to i64
  %wrem = sub i32 %body_len, %woff
  %wrem64 = zext i32 %wrem to i64
  %wn = call i64 @lml_linux_syscall3_by_id(i32 1, i64 %in_wr, i64 %wpi, i64 %wrem64)
  %wn_ei = icmp eq i64 %wn, -4
  br i1 %wn_ei, label %write_poll_eintr, label %write_chk_n
write_chk_n:
  %wn_pos = icmp sgt i64 %wn, 0
  br i1 %wn_pos, label %write_adv, label %close_in_wr_fail
write_adv:
  %wn32 = trunc i64 %wn to i32
  %woff_n = add i32 %woff, %wn32
  br label %write_loop

close_in_wr_fail:
  br label %close_in_wr

close_in_wr:
  %write_ok = phi i1 [ %exec_ok, %exec_status_done ], [ true, %write_loop ], [ false, %close_in_wr_fail ]
  %p5 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %in_wr)
  %chunk = call ptr @lml_alloc(i64 4096)
  %ch_ok = icmp ne ptr %chunk, null
  %do_read = and i1 %exec_ok, %ch_ok
  br i1 %do_read, label %read_loop, label %read_skip

read_skip:
  br label %close_out_rd

read_loop:
  %rok_phi = phi i1 [ true, %close_in_wr ], [ %rok_phi, %read_loop ], [ %rok_n, %read_push_done ]
  %chi = ptrtoint ptr %chunk to i64
  %rn = call i64 @lml_linux_syscall3_by_id(i32 0, i64 %out_rd, i64 %chi, i64 4096)
  %rn_ei = icmp eq i64 %rn, -4
  br i1 %rn_ei, label %read_loop, label %read_chk
read_chk:
  %rn_pos = icmp sgt i64 %rn, 0
  br i1 %rn_pos, label %read_push, label %read_end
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
  %p6 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %out_rd)
  call void @lml_free(ptr %chunk)
  store i32 0, ptr %wstatus, align 4
  %ws_i = ptrtoint ptr %wstatus to i64
  br label %wait_loop

wait_loop:
  ; sys id 8 = wait4(pid, &wstatus, 0, NULL)
  %wr = call i64 @lml_linux_syscall4_by_id(i32 8, i64 %pid, i64 %ws_i, i64 0, i64 0)
  %wr_ei = icmp eq i64 %wr, -4
  br i1 %wr_ei, label %wait_loop, label %wait_done

wait_done:
  %wr_ok = icmp eq i64 %wr, %pid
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
  %ca1 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %err_rd)
  %ca2 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %err_wr)
  br label %fail_op

fail_op:
  %fop0 = getelementptr [2 x i32], ptr %out_pipe, i64 0, i64 0
  %fop1 = getelementptr [2 x i32], ptr %out_pipe, i64 0, i64 1
  %fo0 = load i32, ptr %fop0, align 4
  %fo1 = load i32, ptr %fop1, align 4
  %fo0_64 = sext i32 %fo0 to i64
  %fo1_64 = sext i32 %fo1 to i64
  %co1 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %fo0_64)
  %co2 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %fo1_64)
  br label %fail_ip

fail_ip:
  %fip0 = getelementptr [2 x i32], ptr %in_pipe, i64 0, i64 0
  %fip1 = getelementptr [2 x i32], ptr %in_pipe, i64 0, i64 1
  %fi0 = load i32, ptr %fip0, align 4
  %fi1 = load i32, ptr %fip1, align 4
  %fi0_64 = sext i32 %fi0 to i64
  %fi1_64 = sext i32 %fi1 to i64
  %ci1 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %fi0_64)
  %ci2 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %fi1_64)
  br label %ret0

ret0:
  ret i32 0
}
