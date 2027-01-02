; tests/test_linux.ll -- Linux allocator, streaming fs I/O tests, and startup entry.

declare void @lml_test_record(ptr, i32)
declare ptr @lml_alloc(i64)
declare ptr @lml_alloc_zero(i64)
declare ptr @lml_realloc(ptr, i64)
declare void @lml_free(ptr)
declare ptr @memset(ptr, i32, i64)
declare void @lml_linux_save_startup(i64, ptr, ptr)
declare void @lml_exit(i32)
declare i32 @std_test_run()
declare void @test_linux_arch_extra()
declare hidden void @test_linux_alloc_mt()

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
  call void @test_alloc_bins_and_align()
  call void @test_alloc_zero_fresh_reuse()
  call void @test_realloc_transitions()
  call void @test_alloc_rss_purge()
  call void @test_native_limits()
  call void @test_linux_fs_stream()
  call void @test_closed_pipe()
  call void @test_tcp_high_fd()
  call void @test_linux_alloc_mt()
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
declare void @lml_futex_wake(ptr, i32)

; Reject descriptors above INT32_MAX without truncating them onto live low fds (e.g. stdout=1),
; guard null buffers on tcp_recv/tcp_send_timeout, and no-op futex_wake(count <= 0).
define internal void @test_tcp_high_fd() nounwind {
entry:
  %byte = alloca i8, align 1
  %c_hi = call i64 @lml_tcp_close(i64 4294967297)
  %s_hi = call i32 @lml_tcp_send_all(i64 4294967297, ptr @s_lin_tmp, i64 1)
  %a_hi = call i64 @lml_tcp_accept_nonblock(i64 4294967297)
  %r_hi = call i32 @lml_tcp_recv(i64 4294967297, ptr %byte, i32 1, i32 0)
  %r_null = call i32 @lml_tcp_recv(i64 0, ptr null, i32 1, i32 0)
  %t_hi = call i32 @lml_tcp_send_timeout(i64 4294967297, ptr @s_lin_tmp, i32 1, i32 10)
  %t_hi0 = call i32 @lml_tcp_send_timeout(i64 4294967297, ptr @s_lin_tmp, i32 0, i32 10)
  %t_neg0 = call i32 @lml_tcp_send_timeout(i64 -1, ptr @s_lin_tmp, i32 0, i32 10)
  %t_null = call i32 @lml_tcp_send_timeout(i64 0, ptr null, i32 1, i32 10)
  %t_null0 = call i32 @lml_tcp_send_timeout(i64 0, ptr null, i32 0, i32 10)
  call void @lml_futex_wake(ptr null, i32 0)
  call void @lml_futex_wake(ptr null, i32 -1)
  %ok0 = icmp eq i64 %c_hi, -9
  %ok1 = icmp eq i32 %s_hi, 0
  %ok2 = icmp eq i64 %a_hi, -2
  %ok3 = icmp eq i32 %r_hi, -2
  %ok4 = icmp eq i32 %t_hi, 0
  %ok5 = icmp eq i32 %t_hi0, 0
  %ok6 = icmp eq i32 %t_neg0, 0
  %ok7 = icmp eq i32 %r_null, -2
  %ok8 = icmp eq i32 %t_null, 0
  %ok9 = icmp eq i32 %t_null0, 1
  %p0 = and i1 %ok0, %ok1
  %p1 = and i1 %ok2, %ok3
  %p2 = and i1 %p0, %p1
  %p3 = and i1 %ok4, %ok5
  %p4 = and i1 %p3, %ok6
  %p5 = and i1 %ok7, %ok8
  %p6 = and i1 %p5, %ok9
  %p7 = and i1 %p2, %p4
  %all = and i1 %p7, %p6
  %res = zext i1 %all to i32
  call void @lml_test_record(ptr @t_high_fd, i32 %res)
  ret void
}

; ============================================================================
; Linux allocator regression tests (28 bins, alignment, zero-fill, realloc, RSS purge)
; ============================================================================

@t_alloc_bins = private unnamed_addr constant [23 x i8] c"linux/alloc_bins_align\00", align 1
@t_alloc_zero = private unnamed_addr constant [29 x i8] c"linux/alloc_zero_fresh_reuse\00", align 1
@t_realloc_tr = private unnamed_addr constant [26 x i8] c"linux/realloc_transitions\00", align 1
@t_rss_purge = private unnamed_addr constant [22 x i8] c"linux/alloc_rss_purge\00", align 1
@s_proc_statm = private unnamed_addr constant [17 x i8] c"/proc/self/statm\00", align 1

; Boundary & representative sizes across all 28 small bins, 4 medium buckets, and large mmap.
@g_test_sizes = private unnamed_addr constant [48 x i64] [
  i64 0,      i64 1,      i64 32,     i64 33,     i64 64,     i64 65,
  i64 96,     i64 128,    i64 160,    i64 192,    i64 224,    i64 256,
  i64 257,    i64 320,    i64 384,    i64 448,    i64 512,    i64 513,
  i64 640,    i64 768,    i64 896,    i64 1024,   i64 1025,   i64 1280,
  i64 1536,   i64 1792,   i64 2048,   i64 2049,   i64 2560,   i64 3072,
  i64 3584,   i64 4096,   i64 4097,   i64 5120,   i64 6144,   i64 7168,
  i64 8192,   i64 8193,   i64 16368,  i64 16369,  i64 16384,  i64 32752,
  i64 32753,  i64 65520,  i64 65521,  i64 131056, i64 131057, i64 262144
], align 8

; Read resident page count (2nd field of /proc/self/statm), or -1 on error.
define hidden i64 @test_linux_read_rss_pages() nounwind {
entry:
  %buf = alloca [128 x i8], align 8
  %fd = call i64 @lml_fs_open(ptr @s_proc_statm, i32 0, i32 0)
  %bad_fd = icmp slt i64 %fd, 0
  br i1 %bad_fd, label %fail, label %do_read
do_read:
  %nr = call i64 @lml_fs_read(i64 %fd, ptr %buf, i64 127)
  %cl = call i32 @lml_fs_close(i64 %fd)
  %bad_r = icmp sle i64 %nr, 0
  br i1 %bad_r, label %fail, label %skip_first
skip_first:
  %i = phi i64 [ 0, %do_read ], [ %i1, %skip_first_next ]
  %in_b = icmp slt i64 %i, %nr
  br i1 %in_b, label %skip_first_chk, label %fail
skip_first_chk:
  %p1 = getelementptr [128 x i8], ptr %buf, i64 0, i64 %i
  %c1 = load i8, ptr %p1, align 1
  %is_sp = icmp eq i8 %c1, 32
  br i1 %is_sp, label %skip_ws, label %skip_first_next
skip_first_next:
  %i1 = add i64 %i, 1
  br label %skip_first
skip_ws:
  %j = phi i64 [ %i, %skip_first_chk ], [ %j1, %skip_ws_next ]
  %in_w = icmp slt i64 %j, %nr
  br i1 %in_w, label %skip_ws_chk, label %fail
skip_ws_chk:
  %p2 = getelementptr [128 x i8], ptr %buf, i64 0, i64 %j
  %c2 = load i8, ptr %p2, align 1
  %sp2 = icmp eq i8 %c2, 32
  br i1 %sp2, label %skip_ws_next, label %parse_num
skip_ws_next:
  %j1 = add i64 %j, 1
  br label %skip_ws
parse_num:
  %k = phi i64 [ %j, %skip_ws_chk ], [ %k1, %parse_digit ]
  %val = phi i64 [ 0, %skip_ws_chk ], [ %val1, %parse_digit ]
  %any = phi i1 [ false, %skip_ws_chk ], [ true, %parse_digit ]
  %in_n = icmp slt i64 %k, %nr
  br i1 %in_n, label %parse_chk, label %parse_done
parse_chk:
  %p3 = getelementptr [128 x i8], ptr %buf, i64 0, i64 %k
  %c3 = load i8, ptr %p3, align 1
  %ge0 = icmp uge i8 %c3, 48
  %le9 = icmp ule i8 %c3, 57
  %dig = and i1 %ge0, %le9
  br i1 %dig, label %parse_digit, label %parse_done
parse_digit:
  %d8 = sub i8 %c3, 48
  %d64 = zext i8 %d8 to i64
  %v10 = mul i64 %val, 10
  %val1 = add i64 %v10, %d64
  %k1 = add i64 %k, 1
  br label %parse_num
parse_done:
  %res = select i1 %any, i64 %val, i64 -1
  ret i64 %res
fail:
  ret i64 -1
}

define internal void @test_alloc_bins_and_align() nounwind {
entry:
  %ptrs = alloca [48 x ptr], align 8
  br label %alloc_loop
alloc_loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %alloc_next ]
  %ok_a = phi i1 [ true, %entry ], [ %ok_a2, %alloc_next ]
  %done_a = icmp uge i64 %i, 48
  br i1 %done_a, label %verify_loop, label %alloc_one
alloc_one:
  %sz_p = getelementptr [48 x i64], ptr @g_test_sizes, i64 0, i64 %i
  %sz = load i64, ptr %sz_p, align 8
  %p = call ptr @lml_alloc(i64 %sz)
  %slot = getelementptr [48 x ptr], ptr %ptrs, i64 0, i64 %i
  store ptr %p, ptr %slot, align 8
  %nonnull = icmp ne ptr %p, null
  br i1 %nonnull, label %check_align, label %alloc_fail
check_align:
  %pa = ptrtoaddr ptr %p to i64
  %low5 = and i64 %pa, 31
  %is_small = icmp ule i64 %sz, 8192
  %exp_low = select i1 %is_small, i64 0, i64 16
  %al_ok = icmp eq i64 %low5, %exp_low
  %tag_b = trunc i64 %i to i8
  %mark0 = xor i8 %tag_b, 90
  %mark1 = xor i8 %tag_b, -91
  store i8 %mark0, ptr %p, align 1
  %has_tail = icmp ugt i64 %sz, 1
  br i1 %has_tail, label %write_tail, label %alloc_next
write_tail:
  %last_off = sub i64 %sz, 1
  %last_p = getelementptr i8, ptr %p, i64 %last_off
  store i8 %mark1, ptr %last_p, align 1
  br label %alloc_next
alloc_fail:
  br label %alloc_next
alloc_next:
  %step_ok = phi i1 [ %al_ok, %check_align ], [ %al_ok, %write_tail ], [ false, %alloc_fail ]
  %ok_a2 = and i1 %ok_a, %step_ok
  %i1 = add i64 %i, 1
  br label %alloc_loop

verify_loop:
  %j = phi i64 [ 0, %alloc_loop ], [ %j1, %verify_next ]
  %ok_v = phi i1 [ %ok_a, %alloc_loop ], [ %ok_v2, %verify_next ]
  %done_v = icmp uge i64 %j, 48
  br i1 %done_v, label %finish, label %verify_one
verify_one:
  %vp_slot = getelementptr [48 x ptr], ptr %ptrs, i64 0, i64 %j
  %vp = load ptr, ptr %vp_slot, align 8
  %v_nn = icmp ne ptr %vp, null
  br i1 %v_nn, label %verify_bytes, label %verify_next
verify_bytes:
  %vsz_p = getelementptr [48 x i64], ptr @g_test_sizes, i64 0, i64 %j
  %vsz = load i64, ptr %vsz_p, align 8
  %vtag = trunc i64 %j to i8
  %vexp0 = xor i8 %vtag, 90
  %vexp1 = xor i8 %vtag, -91
  %vb0 = load i8, ptr %vp, align 1
  %vm0 = icmp eq i8 %vb0, %vexp0
  %vhas_t = icmp ugt i64 %vsz, 1
  br i1 %vhas_t, label %verify_tail, label %verify_free
verify_tail:
  %vlast_off = sub i64 %vsz, 1
  %vlast_p = getelementptr i8, ptr %vp, i64 %vlast_off
  %vb1 = load i8, ptr %vlast_p, align 1
  %vm1 = icmp eq i8 %vb1, %vexp1
  %vboth = and i1 %vm0, %vm1
  br label %verify_free
verify_free:
  %vok = phi i1 [ %vm0, %verify_bytes ], [ %vboth, %verify_tail ]
  call void @lml_free(ptr %vp)
  br label %verify_next
verify_next:
  %vstep = phi i1 [ false, %verify_one ], [ %vok, %verify_free ]
  %ok_v2 = and i1 %ok_v, %vstep
  %j1 = add i64 %j, 1
  br label %verify_loop

finish:
  %res = zext i1 %ok_v to i32
  call void @lml_test_record(ptr @t_alloc_bins, i32 %res)
  ret void
}

define internal i1 @check_all_zero(ptr %p, i64 %len) nounwind {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %done = icmp uge i64 %i, %len
  br i1 %done, label %ok, label %chk
chk:
  %bp = getelementptr i8, ptr %p, i64 %i
  %b = load i8, ptr %bp, align 1
  %is_z = icmp eq i8 %b, 0
  br i1 %is_z, label %next, label %bad
next:
  %i1 = add i64 %i, 1
  br label %loop
ok:
  ret i1 true
bad:
  ret i1 false
}

define internal void @test_alloc_zero_fresh_reuse() nounwind {
entry:
  %ptrs = alloca [64 x ptr], align 8
  ; Phase 1: 64 fresh 64B blocks via lml_alloc_zero -> verify all zero, dirty to 0xA5, free
  br label %p1_alloc
p1_alloc:
  %i = phi i64 [ 0, %entry ], [ %i1, %p1_next ]
  %ok1 = phi i1 [ true, %entry ], [ %ok1_n, %p1_next ]
  %done1 = icmp uge i64 %i, 64
  br i1 %done1, label %p1_free, label %p1_one
p1_one:
  %p = call ptr @lml_alloc_zero(i64 64)
  %sl = getelementptr [64 x ptr], ptr %ptrs, i64 0, i64 %i
  store ptr %p, ptr %sl, align 8
  %nn = icmp ne ptr %p, null
  br i1 %nn, label %p1_chk, label %p1_next
p1_chk:
  %z = call i1 @check_all_zero(ptr %p, i64 64)
  %dm = call ptr @memset(ptr %p, i32 165, i64 64)
  br label %p1_next
p1_next:
  %st1 = phi i1 [ false, %p1_one ], [ %z, %p1_chk ]
  %ok1_n = and i1 %ok1, %st1
  %i1 = add i64 %i, 1
  br label %p1_alloc

p1_free:
  %fi = phi i64 [ 0, %p1_alloc ], [ %fi1, %p1_free ]
  %fsl = getelementptr [64 x ptr], ptr %ptrs, i64 0, i64 %fi
  %fp = load ptr, ptr %fsl, align 8
  call void @lml_free(ptr %fp)
  %fi1 = add i64 %fi, 1
  %fmore = icmp ult i64 %fi1, 64
  br i1 %fmore, label %p1_free, label %p2_alloc

; Phase 2: Reallocate 64 blocks of 64B (hits reused freelist & bump) -> verify all zero
p2_alloc:
  %j = phi i64 [ 0, %p1_free ], [ %j1, %p2_next ]
  %ok2 = phi i1 [ %ok1, %p1_free ], [ %ok2_n, %p2_next ]
  %done2 = icmp uge i64 %j, 64
  br i1 %done2, label %p2_free, label %p2_one
p2_one:
  %p2 = call ptr @lml_alloc_zero(i64 64)
  %sl2 = getelementptr [64 x ptr], ptr %ptrs, i64 0, i64 %j
  store ptr %p2, ptr %sl2, align 8
  %nn2 = icmp ne ptr %p2, null
  br i1 %nn2, label %p2_chk, label %p2_next
p2_chk:
  %z2 = call i1 @check_all_zero(ptr %p2, i64 64)
  br label %p2_next
p2_next:
  %st2 = phi i1 [ false, %p2_one ], [ %z2, %p2_chk ]
  %ok2_n = and i1 %ok2, %st2
  %j1 = add i64 %j, 1
  br label %p2_alloc

p2_free:
  %fj = phi i64 [ 0, %p2_alloc ], [ %fj1, %p2_free ]
  %fsl2 = getelementptr [64 x ptr], ptr %ptrs, i64 0, i64 %fj
  %fp2 = load ptr, ptr %fsl2, align 8
  call void @lml_free(ptr %fp2)
  %fj1 = add i64 %fj, 1
  %fmore2 = icmp ult i64 %fj1, 64
  br i1 %fmore2, label %p2_free, label %p3_med

; Phase 3: Medium bucket (16368 B) dirty -> free -> lml_alloc_zero reuse
p3_med:
  %m1 = call ptr @lml_alloc_zero(i64 16368)
  %m1_nn = icmp ne ptr %m1, null
  br i1 %m1_nn, label %p3_dirty, label %fail_zero
p3_dirty:
  %zm1 = call i1 @check_all_zero(ptr %m1, i64 16368)
  %dm1 = call ptr @memset(ptr %m1, i32 90, i64 16368)
  call void @lml_free(ptr %m1)
  %m2 = call ptr @lml_alloc_zero(i64 16368)
  %m2_nn = icmp ne ptr %m2, null
  br i1 %m2_nn, label %p3_chk2, label %fail_zero
p3_chk2:
  %zm2 = call i1 @check_all_zero(ptr %m2, i64 16368)
  call void @lml_free(ptr %m2)
  ; Phase 4: Large allocation (140000 B)
  %lg = call ptr @lml_alloc_zero(i64 140000)
  %lg_nn = icmp ne ptr %lg, null
  br i1 %lg_nn, label %p4_chk, label %fail_zero
p4_chk:
  %zlg = call i1 @check_all_zero(ptr %lg, i64 140000)
  call void @lml_free(ptr %lg)
  %a0 = and i1 %ok2, %zm1
  %a1 = and i1 %zm2, %zlg
  %all = and i1 %a0, %a1
  %res = zext i1 %all to i32
  call void @lml_test_record(ptr @t_alloc_zero, i32 %res)
  ret void
fail_zero:
  call void @lml_test_record(ptr @t_alloc_zero, i32 0)
  ret void
}

define internal void @test_realloc_transitions() nounwind {
entry:
  ; null -> alloc_zero(64)
  %p0 = call ptr @lml_realloc(ptr null, i64 64)
  %nn0 = icmp ne ptr %p0, null
  br i1 %nn0, label %step1, label %fail
step1:
  %z0 = call i1 @check_all_zero(ptr %p0, i64 64)
  store i8 17, ptr %p0, align 1
  %p0_63 = getelementptr i8, ptr %p0, i64 63
  store i8 99, ptr %p0_63, align 1
  ; size 0 -> returns old pointer
  %p1 = call ptr @lml_realloc(ptr %p0, i64 0)
  %same0 = icmp eq ptr %p1, %p0
  ; small -> same bin (48 <= 64) -> returns old pointer in-place
  %p2 = call ptr @lml_realloc(ptr %p1, i64 48)
  %same1 = icmp eq ptr %p2, %p0
  ; small (64) -> larger small (8192)
  %p3 = call ptr @lml_realloc(ptr %p2, i64 8192)
  %nn3 = icmp ne ptr %p3, null
  br i1 %nn3, label %step2, label %fail_p0
step2:
  %p3_a = ptrtoaddr ptr %p3 to i64
  %p3_low = and i64 %p3_a, 31
  %p3_sm = icmp eq i64 %p3_low, 0
  %b3_0 = load i8, ptr %p3, align 1
  %p3_63 = getelementptr i8, ptr %p3, i64 63
  %b3_63 = load i8, ptr %p3_63, align 1
  %p3_8191 = getelementptr i8, ptr %p3, i64 8191
  store i8 77, ptr %p3_8191, align 1
  ; small (8192) -> medium (16368)
  %p4 = call ptr @lml_realloc(ptr %p3, i64 16368)
  %nn4 = icmp ne ptr %p4, null
  br i1 %nn4, label %step3, label %fail_p3
step3:
  %p4_a = ptrtoaddr ptr %p4 to i64
  %p4_low = and i64 %p4_a, 31
  %p4_med = icmp eq i64 %p4_low, 16
  %b4_0 = load i8, ptr %p4, align 1
  %p4_8191 = getelementptr i8, ptr %p4, i64 8191
  %b4_8191 = load i8, ptr %p4_8191, align 1
  %p4_end = getelementptr i8, ptr %p4, i64 16367
  store i8 55, ptr %p4_end, align 1
  ; medium (16368) -> larger medium (65520) via mremap
  %p5 = call ptr @lml_realloc(ptr %p4, i64 65520)
  %nn5 = icmp ne ptr %p5, null
  br i1 %nn5, label %step4, label %fail_p4
step4:
  %p5_a = ptrtoaddr ptr %p5 to i64
  %p5_low = and i64 %p5_a, 31
  %p5_med = icmp eq i64 %p5_low, 16
  %b5_0 = load i8, ptr %p5, align 1
  %p5_16367 = getelementptr i8, ptr %p5, i64 16367
  %b5_16367 = load i8, ptr %p5_16367, align 1
  ; medium (65520) -> large (140000) via mremap
  %p6 = call ptr @lml_realloc(ptr %p5, i64 140000)
  %nn6 = icmp ne ptr %p6, null
  br i1 %nn6, label %step5, label %fail_p5
step5:
  %p6_a = ptrtoaddr ptr %p6 to i64
  %p6_low = and i64 %p6_a, 31
  %p6_lg = icmp eq i64 %p6_low, 16
  ; Overflow realloc must return null and keep p6 intact
  %p_ovf = call ptr @lml_realloc(ptr %p6, i64 -16)
  %ovf_null = icmp eq ptr %p_ovf, null
  %b6_0 = load i8, ptr %p6, align 1
  %p6_16367 = getelementptr i8, ptr %p6, i64 16367
  %b6_16367 = load i8, ptr %p6_16367, align 1
  call void @lml_free(ptr %p6)
  %k0 = and i1 %z0, %same0
  %k1 = and i1 %same1, %p3_sm
  %k2 = icmp eq i8 %b3_0, 17
  %k3 = icmp eq i8 %b3_63, 99
  %k4 = and i1 %p4_med, %p5_med
  %k5 = icmp eq i8 %b4_0, 17
  %k6 = icmp eq i8 %b4_8191, 77
  %k7 = icmp eq i8 %b5_0, 17
  %k8 = icmp eq i8 %b5_16367, 55
  %k9 = and i1 %p6_lg, %ovf_null
  %k10 = icmp eq i8 %b6_0, 17
  %k11 = icmp eq i8 %b6_16367, 55
  %c0 = and i1 %k0, %k1
  %c1 = and i1 %k2, %k3
  %c2 = and i1 %k4, %k5
  %c3 = and i1 %k6, %k7
  %c4 = and i1 %k8, %k9
  %c5 = and i1 %k10, %k11
  %d0 = and i1 %c0, %c1
  %d1 = and i1 %c2, %c3
  %d2 = and i1 %c4, %c5
  %d3 = and i1 %d0, %d1
  %all = and i1 %d3, %d2
  %res = zext i1 %all to i32
  call void @lml_test_record(ptr @t_realloc_tr, i32 %res)
  ret void
fail_p0:
  call void @lml_free(ptr %p0)
  br label %fail
fail_p3:
  call void @lml_free(ptr %p3)
  br label %fail
fail_p4:
  call void @lml_free(ptr %p4)
  br label %fail
fail_p5:
  call void @lml_free(ptr %p5)
  br label %fail
fail:
  call void @lml_test_record(ptr @t_realloc_tr, i32 0)
  ret void
}

define internal void @test_alloc_rss_purge() nounwind {
entry:
  ; Allocate & fault pointer array (65536 * 8 = 512 KiB) BEFORE baseline RSS snapshot.
  %arr = call ptr @lml_alloc(i64 524288)
  %arr_nn = icmp ne ptr %arr, null
  br i1 %arr_nn, label %fault_arr, label %fail
fault_arr:
  %zm = call ptr @memset(ptr %arr, i32 1, i64 524288)
  %rss0 = call i64 @test_linux_read_rss_pages()
  br label %burst_alloc
burst_alloc:
  %i = phi i64 [ 0, %fault_arr ], [ %i1, %burst_alloc_next ]
  %done_a = icmp uge i64 %i, 65536
  br i1 %done_a, label %measure_peak, label %burst_one
burst_one:
  ; 65536 * 256 B = 16 MiB payload across ~257 64 KiB pages
  %p = call ptr @lml_alloc(i64 256)
  %p_nn = icmp ne ptr %p, null
  br i1 %p_nn, label %burst_touch, label %burst_fail
burst_touch:
  %b = trunc i64 %i to i8
  store i8 %b, ptr %p, align 1
  %p_end = getelementptr i8, ptr %p, i64 255
  store i8 %b, ptr %p_end, align 1
  %slot = getelementptr ptr, ptr %arr, i64 %i
  store ptr %p, ptr %slot, align 8
  br label %burst_alloc_next
burst_alloc_next:
  %i1 = add i64 %i, 1
  br label %burst_alloc
burst_fail:
  ; Free already allocated prefix on OOM
  %k = phi i64 [ 0, %burst_one ], [ %k1, %burst_fail_step ]
  %k_done = icmp uge i64 %k, %i
  br i1 %k_done, label %fail_arr, label %burst_fail_step
burst_fail_step:
  %ksl = getelementptr ptr, ptr %arr, i64 %k
  %kp = load ptr, ptr %ksl, align 8
  call void @lml_free(ptr %kp)
  %k1 = add i64 %k, 1
  br label %burst_fail
measure_peak:
  %rss_peak = call i64 @test_linux_read_rss_pages()
  br label %burst_free
burst_free:
  %j = phi i64 [ 0, %measure_peak ], [ %j1, %burst_free ]
  %fsl = getelementptr ptr, ptr %arr, i64 %j
  %fp = load ptr, ptr %fsl, align 8
  call void @lml_free(ptr %fp)
  %j1 = add i64 %j, 1
  %fmore = icmp ult i64 %j1, 65536
  br i1 %fmore, label %burst_free, label %measure_after
measure_after:
  %rss_after = call i64 @test_linux_read_rss_pages()
  call void @lml_free(ptr %arr)
  %has_proc = icmp sgt i64 %rss0, 0
  br i1 %has_proc, label %check_rss, label %pass_no_proc
check_rss:
  %peak_delta = sub i64 %rss_peak, %rss0
  %after_delta = sub i64 %rss_after, %rss0
  %grew = icmp sgt i64 %peak_delta, 100
  %after_le = icmp sle i64 %after_delta, 0
  %after_4x = mul i64 %after_delta, 4
  %reclaimed = icmp slt i64 %after_4x, %peak_delta
  %low_after = or i1 %after_le, %reclaimed
  %ok = and i1 %grew, %low_after
  %res = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_rss_purge, i32 %res)
  ret void
pass_no_proc:
  call void @lml_test_record(ptr @t_rss_purge, i32 1)
  ret void
fail_arr:
  call void @lml_free(ptr %arr)
  br label %fail
fail:
  call void @lml_test_record(ptr @t_rss_purge, i32 0)
  ret void
}
