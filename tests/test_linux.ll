; tests/test_linux.ll -- Linux allocator, streaming fs I/O tests, and startup entry.

declare void @lml_test_record(ptr, i32)
declare ptr @lml_alloc_zero(i64)
declare ptr @lml_realloc(ptr, i64)
declare void @lml_free(ptr)
declare void @lml_linux_save_startup(i64, ptr, ptr)
declare void @lml_exit(i32)
declare i32 @std_test_run()
declare void @test_linux_arch_extra()

; lml/fs Linux streaming I/O
declare i64 @lml_fs_open(ptr, i32, i32)
declare i64 @lml_fs_read(i64, ptr, i64)
declare i64 @lml_fs_write(i64, ptr, i64)
declare i64 @lml_fs_seek(i64, i64, i32)
declare i32 @lml_fs_close(i64)
declare i32 @lml_fs_remove(ptr)

@t_lin_mem = private unnamed_addr constant [23 x i8] c"linux/alloc_slab_large\00", align 1
@t_lin_fs = private unnamed_addr constant [22 x i8] c"linux/fs_streaming_io\00", align 1
@std_temp = external global [1024 x i8]
@s_lin_tmp = private constant [7 x i8] c"stream\00"
declare ptr @lml_path_join_alloc(ptr, ptr)
declare i64 @lml_linux_syscall2_by_id(i32, i64, i64)
declare i64 @lml_linux_syscall3_by_id(i32, i64, i64, i64)

define i64 @std_temp_seed() nounwind {
entry:
  %ts = alloca [2 x i64], align 8
  store [2 x i64] zeroinitializer, ptr %ts, align 8
  %addr = ptrtoint ptr %ts to i64
  %rc = call i64 @lml_linux_syscall2_by_id(i32 28, i64 1, i64 %addr)
  %ns = getelementptr i64, ptr %ts, i64 1
  %sec = load i64, ptr %ts, align 8
  %subsec = load i64, ptr %ns, align 8
  %base = mul i64 %sec, 1000000000
  %seed = add i64 %base, %subsec
  ret i64 %seed
}

define i1 @std_mkdir_exclusive(ptr %path) nounwind {
entry:
  %addr = ptrtoint ptr %path to i64
  %rc = call i64 @lml_linux_syscall3_by_id(i32 14, i64 -100, i64 %addr, i64 448)
  %ok = icmp eq i64 %rc, 0
  ret i1 %ok
}

@s_lin_dat = private unnamed_addr constant [11 x i8] c"0123456789\00", align 1

define internal void @test_linux_fs_stream() nounwind {
entry:
  %buf = alloca [16 x i8], align 8
  %path = call ptr @lml_path_join_alloc(ptr @std_temp, ptr @s_lin_tmp)
  %valid = icmp ne ptr %path, null
  br i1 %valid, label %open, label %fail
open:
  %fdw = call i64 @lml_fs_open(ptr %path, i32 1, i32 0)
  %ok_w0 = icmp sge i64 %fdw, 0
  br i1 %ok_w0, label %do_wr, label %fail
do_wr:
  %nw = call i64 @lml_fs_write(i64 %fdw, ptr @s_lin_dat, i64 10)
  %cw = call i32 @lml_fs_close(i64 %fdw)
  %fdr = call i64 @lml_fs_open(ptr %path, i32 0, i32 0)
  %ok_r0 = icmp sge i64 %fdr, 0
  br i1 %ok_r0, label %do_rd, label %fail_rm
do_rd:
  %sk = call i64 @lml_fs_seek(i64 %fdr, i64 4, i32 0) ; SEEK_SET 4 -> "456789"
  %nr = call i64 @lml_fs_read(i64 %fdr, ptr %buf, i64 6)
  %cr = call i32 @lml_fs_close(i64 %fdr)
  %rm = call i32 @lml_fs_remove(ptr %path)
  %b0 = load i8, ptr %buf, align 1
  %p5 = getelementptr [16 x i8], ptr %buf, i64 0, i64 5
  %b5 = load i8, ptr %p5, align 1
  %k0 = icmp eq i64 %nw, 10
  %k1 = icmp eq i32 %cw, 0
  %k2 = icmp eq i64 %sk, 4
  %k3 = icmp eq i64 %nr, 6
  %k4 = icmp eq i32 %cr, 0
  %k5 = icmp eq i8 %b0, 52 ; '4'
  %k6 = icmp eq i8 %b5, 57 ; '9'
  %a0 = and i1 %k0, %k1
  %a1 = and i1 %k2, %k3
  %a2 = and i1 %k4, %k5
  %a3 = and i1 %a0, %a1
  %a4 = and i1 %a2, %k6
  %io = and i1 %a3, %a4
  %removed = icmp ne i32 %rm, 0
  %ok = and i1 %io, %removed
  %oki = zext i1 %ok to i32
  call void @lml_free(ptr %path)
  call void @lml_test_record(ptr @t_lin_fs, i32 %oki)
  ret void
fail_rm:
  %rm2 = call i32 @lml_fs_remove(ptr %path)
  br label %fail
fail:
  call void @lml_free(ptr %path)
  call void @lml_test_record(ptr @t_lin_fs, i32 0)
  ret void
}

@t_posix = private constant [20 x i8] c"linux/native_limits\00"
@dev_null = private constant [10 x i8] c"/dev/null\00"
@literal_leaf = private constant [9 x i8] c"a\5Cb/../c\00"
@literal_base = private constant [6 x i8] c"/a\5Cb/\00"
@literal_result = private constant [7 x i8] c"/a\5Cb/c\00"
declare i64 @lml_fs_open_regular(ptr)
declare i32 @lml_path_resolve_lexical(ptr, ptr, ptr, i32)
declare i32 @lml_str_eq(ptr, ptr)

define internal void @test_native_limits() nounwind {
entry:
  %deep = alloca [260 x i8], align 1
  %out = alloca [260 x i8], align 1
  %fd = call i64 @lml_fs_open_regular(ptr @dev_null)
  %reject = icmp slt i64 %fd, 0
  br i1 %reject, label %path, label %close
close:
  %r = call i32 @lml_fs_close(i64 %fd)
  br label %path
path:
  %literal = call i32 @lml_path_resolve_lexical(ptr @literal_base, ptr @literal_leaf, ptr %out, i32 7)
  %same = call i32 @lml_str_eq(ptr %out, ptr @literal_result)
  br label %loop
loop:
  %i = phi i32 [ 0, %path ], [ %next, %loop ]
  %slot = getelementptr i8, ptr %deep, i32 %i
  store i16 30767, ptr %slot, align 1 ; "/x" on all supported targets
  %next = add i32 %i, 2
  %more = icmp ult i32 %next, 258
  br i1 %more, label %loop, label %limits
limits:
  %end = getelementptr i8, ptr %deep, i32 258
  store i8 0, ptr %end
  %over = call i32 @lml_path_resolve_lexical(ptr null, ptr %deep, ptr %out, i32 260)
  %first = load i8, ptr %out
  %nul = icmp eq i8 %first, 0
  %cut = getelementptr i8, ptr %deep, i32 256
  store i8 0, ptr %cut
  %exact = call i32 @lml_path_resolve_lexical(ptr null, ptr %deep, ptr %out, i32 257)
  %identical = call i32 @lml_str_eq(ptr %out, ptr %deep)
  %ok = icmp eq i32 %over, 0
  %test = and i1 %ok, %nul
  %safe = and i1 %test, %reject
  %a = and i32 %literal, %same
  %b = and i32 %exact, %identical
  %c = and i32 %a, %b
  %result = select i1 %safe, i32 %c, i32 0
  call void @lml_test_record(ptr @t_posix, i32 %result)
  ret void
}

@t_invalid_id = private unnamed_addr constant [30 x i8] c"linux/syscall_id_out_of_range\00"
declare i64 @lml_linux_syscall6_by_id(i32, i64, i64, i64, i64, i64, i64)

define dso_local void @test_std_platform_extra() nounwind {
entry:
  call void @linux_contract()
  call void @test_environment()
  %bad_id = call i64 @lml_linux_syscall6_by_id(i32 -1, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0)
  %enosys = icmp eq i64 %bad_id, -38
  %id_rc = zext i1 %enosys to i32
  call void @lml_test_record(ptr @t_invalid_id, i32 %id_rc)
  %p_sm = call ptr @lml_alloc_zero(i64 48)
  %sm_ok = icmp ne ptr %p_sm, null
  br i1 %sm_ok, label %grow1, label %fail
grow1:
  store i8 90, ptr %p_sm, align 1
  %p_lg = call ptr @lml_realloc(ptr %p_sm, i64 4096)
  %lg_ok = icmp ne ptr %p_lg, null
  br i1 %lg_ok, label %grow2, label %fail
grow2:
  %v1 = load i8, ptr %p_lg, align 1
  %p_xl = call ptr @lml_realloc(ptr %p_lg, i64 16384)
  %xl_ok = icmp ne ptr %p_xl, null
  br i1 %xl_ok, label %done, label %fail
done:
  %v2 = load i8, ptr %p_xl, align 1
  call void @lml_free(ptr %p_xl)
  %p_ovf = call ptr @lml_alloc_zero(i64 -16)
  %m1 = icmp eq i8 %v1, 90
  %m2 = icmp eq i8 %v2, 90
  %m3 = icmp eq ptr %p_ovf, null
  %m12 = and i1 %m1, %m2
  %mok = and i1 %m12, %m3
  %moki = zext i1 %mok to i32
  call void @lml_test_record(ptr @t_lin_mem, i32 %moki)
  br label %after_mem
fail:
  call void @lml_test_record(ptr @t_lin_mem, i32 0)
  br label %after_mem
after_mem:
  call void @test_native_limits()
  call void @test_linux_fs_stream()
  call void @test_closed_pipe()
  call void @test_tcp_high_fd()
  call void @test_linux_arch_extra()
  ret void
}

define dso_local void @std_linux_start(i64 %argc, ptr %argv, ptr %envp) nounwind {
entry:
  call void @lml_linux_save_startup(i64 %argc, ptr %argv, ptr %envp)
  %rc = call i32 @std_test_run()
  call void @lml_exit(i32 %rc)
  unreachable
}

declare ptr @lml_arch_linux_triple()
declare void @lml_cpu_relax()
declare i32 @lml_os_argc()
declare ptr @lml_os_argv()
declare ptr @lml_os_envp()
declare i32 @lml_str_find(ptr, ptr)
declare i32 @lml_sys_o_directory()
@t_linux = private unnamed_addr constant [25 x i8] c"linux/platform contracts\00"
@suffix = private unnamed_addr constant [19 x i8] c"-unknown-linux-gnu\00"

define internal void @linux_contract() nounwind {
entry:
  %triple = call ptr @lml_arch_linux_triple()
  %index = call i32 @lml_str_find(ptr %triple, ptr @suffix)
  %abi = icmp sgt i32 %index, 0
  %count = call i32 @lml_os_argc()
  %args = call ptr @lml_os_argv()
  %env = call ptr @lml_os_envp()
  %started = icmp sgt i32 %count, 0
  %argv = icmp ne ptr %args, null
  %envp = icmp ne ptr %env, null
  %a = and i1 %started, %argv
  %b = and i1 %envp, %abi
  %startup = and i1 %a, %b
  %flag = call i32 @lml_sys_o_directory()
  %arm = icmp eq i32 %flag, 16384
  %x64 = icmp eq i32 %flag, 65536
  %known = or i1 %arm, %x64
  call void @lml_cpu_relax()
  %passed = and i1 %startup, %known
  %result = zext i1 %passed to i32
  call void @lml_test_record(ptr @t_linux, i32 %result)
  ret void
}

declare i32 @lml_cli_env_read(ptr, ptr, i32) nounwind
declare i32 @lml_fs_get_env(ptr, ptr, i32) nounwind
declare i32 @lml_fs_user_config_dir(ptr, i32) nounwind
@env_test = private constant [41 x i8] c"linux/environment names and empty values\00"
@env_item = private constant [8 x i8] c"KEY=a=b\00"
@env_blank = private constant [6 x i8] c"HOME=\00"
@env_wide = private constant [11 x i8] c"UTF=\ED\95\9C\EA\B8\80\00"
@env_name = private constant [4 x i8] c"KEY\00"
@env_bad = private constant [6 x i8] c"KEY=a\00"
@env_empty = private constant [5 x i8] c"HOME\00"
@env_expected = private constant [4 x i8] c"a=b\00"
@env_utf = private constant [4 x i8] c"UTF\00"
@env_fixture = private constant [4 x ptr] [ptr @env_item, ptr @env_blank, ptr @env_wide, ptr null]

define internal void @test_environment() nounwind {
entry:
  %buf = alloca [16 x i8], align 1
  %n = call i32 @lml_os_argc()
  %argc = zext i32 %n to i64
  %argv = call ptr @lml_os_argv()
  %saved = call ptr @lml_os_envp()
  call void @lml_linux_save_startup(i64 %argc, ptr %argv, ptr @env_fixture)
  %full = call i32 @lml_fs_get_env(ptr @env_name, ptr %buf, i32 4)
  %match = call i32 @lml_str_eq(ptr %buf, ptr @env_expected)
  %alias = call i32 @lml_fs_get_env(ptr @env_bad, ptr %buf, i32 16)
  %absent = call i32 @lml_cli_env_read(ptr @env_bad, ptr %buf, i32 16)
  %length = call i32 @lml_cli_env_read(ptr @env_utf, ptr %buf, i32 3)
  %cut = load i8, ptr %buf, align 1
  %empty = call i32 @lml_fs_get_env(ptr @env_empty, ptr %buf, i32 1)
  %config = call i32 @lml_fs_user_config_dir(ptr %buf, i32 16)
  call void @lml_linux_save_startup(i64 %argc, ptr %argv, ptr %saved)
  %ok_name = and i32 %full, %match
  %values = and i32 %ok_name, %empty
  %failures = or i32 %alias, %config
  %rejected = icmp eq i32 %failures, 0
  %not_found = icmp eq i32 %absent, -1
  %len_ok = icmp eq i32 %length, 6
  %boundary = icmp eq i8 %cut, 0
  %invalid = and i1 %rejected, %not_found
  %utf = and i1 %len_ok, %boundary
  %checks = and i1 %invalid, %utf
  %flags = zext i1 %checks to i32
  %ok = and i32 %values, %flags
  call void @lml_test_record(ptr @env_test, i32 %ok)
  ret void
}

; Use the host shell as a known executable, including under user-mode QEMU.
@command_sh = private constant [8 x i8] c"/bin/sh\00"

define hidden ptr @std_command_exe(ptr captures(none) %scratch) nounwind memory(none) {
entry:
  ret ptr @command_sh
}

@closed_pipe = private constant [18 x i8] c"linux/closed_pipe\00"
declare i32 @lml_fs_write_pipe_all(i64, ptr, i64, ptr)
declare i32 @lml_process_fd_write_all(i32, ptr, i32)

; No process-wide handler is installed. An ordinary failed write here
; would terminate the test runner under the default signal disposition.
define internal void @test_closed_pipe() nounwind {
entry:
  %fds = alloca [2 x i32], align 4
  %progress = alloca i64, align 8
  %addr = ptrtoint ptr %fds to i64
  %created = call i64 @lml_linux_syscall2_by_id(i32 17, i64 %addr, i64 524288)
  %ok = icmp eq i64 %created, 0
  br i1 %ok, label %close, label %finish
close:
  %read = load i32, ptr %fds, align 4
  %wp = getelementptr i32, ptr %fds, i32 1
  %write = load i32, ptr %wp, align 4
  %rd = zext i32 %read to i64
  %wr = zext i32 %write to i64
  %c0 = call i32 @lml_fs_close(i64 %rd)
  store i64 99, ptr %progress, align 8
  %rc = call i32 @lml_fs_write_pipe_all(i64 %wr, ptr @s_lin_tmp, i64 1, ptr %progress)
  %n = load i64, ptr %progress, align 8
  %worker = call i32 @lml_process_fd_write_all(i32 %write, ptr @s_lin_tmp, i32 1)
  %c1 = call i32 @lml_fs_close(i64 %wr)
  %both = or i32 %c0, %c1
  %status = or i32 %both, %worker
  %failed = icmp eq i32 %status, 0
  %zero = icmp eq i64 %n, 0
  %broken = icmp eq i32 %rc, -32
  %reported = and i1 %broken, %zero
  %pass = and i1 %reported, %failed
  br label %finish
finish:
  %passed = phi i1 [ false, %entry ], [ %pass, %close ]
  %r = zext i1 %passed to i32
  call void @lml_test_record(ptr @closed_pipe, i32 %r)
  ret void
}

@t_high_fd = private constant [20 x i8] c"linux/tcp_fd_bounds\00"
declare i64 @lml_tcp_close(i64)
declare i32 @lml_tcp_send_all(i64, ptr, i64)
declare i64 @lml_tcp_accept_nonblock(i64)
declare i32 @lml_tcp_recv(i64, ptr, i32, i32)
declare i32 @lml_tcp_send_timeout(i64, ptr, i32, i32)

; Reject descriptors above INT32_MAX without truncating them onto live low fds (e.g. stdout=1).
define internal void @test_tcp_high_fd() nounwind {
entry:
  %byte = alloca i8, align 1
  %c_hi = call i64 @lml_tcp_close(i64 4294967297)
  %s_hi = call i32 @lml_tcp_send_all(i64 4294967297, ptr @s_lin_tmp, i64 1)
  %a_hi = call i64 @lml_tcp_accept_nonblock(i64 4294967297)
  %r_hi = call i32 @lml_tcp_recv(i64 4294967297, ptr %byte, i32 1, i32 0)
  %t_hi = call i32 @lml_tcp_send_timeout(i64 4294967297, ptr @s_lin_tmp, i32 1, i32 10)
  %ok0 = icmp eq i64 %c_hi, -9
  %ok1 = icmp eq i32 %s_hi, 0
  %ok2 = icmp eq i64 %a_hi, -2
  %ok3 = icmp eq i32 %r_hi, -2
  %ok4 = icmp eq i32 %t_hi, 0
  %p0 = and i1 %ok0, %ok1
  %p1 = and i1 %ok2, %ok3
  %p2 = and i1 %p0, %p1
  %all = and i1 %p2, %ok4
  %res = zext i1 %all to i32
  call void @lml_test_record(ptr @t_high_fd, i32 %res)
  ret void
}
