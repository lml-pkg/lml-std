; tests/test_win.ll -- Windows-specific stdlib tests + mainCRTStartup entry.

%struct.LmlHttpSession = type { ptr }

declare void @lml_test_record(ptr, i32)
declare void @lml_exit(i32)
declare i32 @std_test_run()
declare i32 @lml_wstr_lower_bmp_into(ptr, i32, ptr, i32)
declare i32 @lml_fs_mkdir_p(ptr, i32)
declare i32 @lml_fs_is_dir(ptr)
declare i32 @lml_fs_remove(ptr)

@std_temp = external global [1024 x i8]
declare ptr @lml_utf8_to_utf16_alloc(ptr, i32)
declare void @lml_free(ptr)
declare ptr @lml_alloc_zero(i64)
declare dllimport i32 @GetCurrentProcessId()
declare dllimport i32 @CreateDirectoryW(ptr, ptr)
declare dllimport i32 @GetCurrentDirectoryW(i32, ptr)
declare dllimport i32 @SetCurrentDirectoryW(ptr)

define i64 @std_temp_seed() nounwind {
entry:
  %pid = call i32 @GetCurrentProcessId()
  %seed = zext i32 %pid to i64
  ret i64 %seed
}

define i1 @std_mkdir_exclusive(ptr %path) nounwind {
entry:
  %wide = call ptr @lml_utf8_to_utf16_alloc(ptr %path, i32 -1)
  %valid = icmp ne ptr %wide, null
  br i1 %valid, label %create, label %fail
create:
  %rc = call i32 @CreateDirectoryW(ptr %wide, ptr null)
  call void @lml_free(ptr %wide)
  %ok = icmp ne i32 %rc, 0
  ret i1 %ok
fail:
  ret i1 false
}

; lml/http
declare void @lml_http_session_init(ptr)
declare ptr @lml_http_session_borrow_handle(ptr, ptr)
declare void @lml_http_session_close(ptr)
declare i32 @lml_http_request_w(ptr, ptr, ptr, ptr, i16, i32, ptr, ptr, ptr, i32, i32, ptr, ptr, ptr)

@t_http = private unnamed_addr constant [22 x i8] c"http/session_atomic_r\00", align 1
@t_win_m7 = private unnamed_addr constant [23 x i8] c"win/m7_tolower_h7_mkdr\00", align 1
@w_abc = private unnamed_addr constant [4 x i16] [i16 65, i16 66, i16 67, i16 0], align 2
@s_rel_sub = private unnamed_addr constant [5 x i8] c"a/b\00\00", align 1
@s_rel_a = private unnamed_addr constant [2 x i8] c"a\00", align 1

declare void @test_thread_common()
declare void @lml_win_save_startup(i32, ptr)
declare i32 @lml_os_argc()
declare ptr @lml_os_argv()
declare i64 @lml_tcp_connect_ipv4(i32, i32, i32)
declare i32 @lml_tcp_send_all(i64, ptr, i64)

declare void @lml_path_normalize_separators_inplace(ptr)

@t_win_unc_norm = private unnamed_addr constant [25 x i8] c"win/unc_extended_norm\00\00\00\00", align 1
@s_win_unc_root = private unnamed_addr constant [9 x i8] c"\5C\5C?\5CUNC\5C\00", align 1
@s_win_unc_srv = private unnamed_addr constant [15 x i8] c"\5C\5C?\5CUNC\5Cserver\00", align 1

define internal void @win_unc_normalize() nounwind {
entry:
  %p1 = alloca [16 x i8], align 1
  %p2 = alloca [16 x i8], align 1
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p1, ptr align 1 @s_win_unc_root, i64 9, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p2, ptr align 1 @s_win_unc_srv, i64 15, i1 false)
  call void @lml_path_normalize_separators_inplace(ptr %p1)
  call void @lml_path_normalize_separators_inplace(ptr %p2)
  %eq1 = call i32 @lml_str_eq(ptr %p1, ptr @s_win_unc_root)
  %eq2 = call i32 @lml_str_eq(ptr %p2, ptr @s_win_unc_srv)
  %both = and i32 %eq1, %eq2
  call void @lml_test_record(ptr @t_win_unc_norm, i32 %both)
  ret void
}

define dso_local void @test_std_platform_extra() nounwind {
entry:
  call void @win_contract()
  call void @win_utf8_contract()
  call void @win_user_dirs()
  call void @win_path_limit()
  call void @win_path_capacity()
  call void @win_unc_normalize()
  call void @win_path_drive_root()
  call void @win_http_security()
  call void @win_socket_contract()
  call void @win_affinity_contract()
  call void @test_thread_common()
  %sess = alloca %struct.LmlHttpSession, align 8
  %wout = alloca [4 x i16], align 2

  call void @lml_http_session_init(ptr %sess)
  %hs1 = call ptr @lml_http_session_borrow_handle(ptr %sess, ptr null)
  %hs2 = call ptr @lml_http_session_borrow_handle(ptr %sess, ptr null)
  call void @lml_http_session_close(ptr %sess)
  %hp0 = getelementptr %struct.LmlHttpSession, ptr %sess, i64 0, i32 0
  %hs3 = load ptr, ptr %hp0, align 8
  %hc1 = icmp ne ptr %hs1, null
  %hc2 = icmp eq ptr %hs1, %hs2
  %hc3 = icmp eq ptr %hs3, null
  %hca = and i1 %hc1, %hc2
  %hok = and i1 %hca, %hc3
  %hoki = zext i1 %hok to i32
  call void @lml_test_record(ptr @t_http, i32 %hoki)

  ; M7: lml_wstr_lower_bmp_into cap==0 returns 0 and cap<len truncates cleanly
  ; H7: lml_fs_mkdir_p handles short 1-char relative paths ("a/b")
  %tl0 = call i32 @lml_wstr_lower_bmp_into(ptr @w_abc, i32 3, ptr %wout, i32 0)
  %tl2 = call i32 @lml_wstr_lower_bmp_into(ptr @w_abc, i32 3, ptr %wout, i32 2)
  %w0 = load i16, ptr %wout, align 2
  %wp1 = getelementptr [4 x i16], ptr %wout, i64 0, i64 1
  %w1 = load i16, ptr %wp1, align 2
  ; Only touch relative names inside the freshly created test directory.
  %cwd = call ptr @lml_alloc_zero(i64 65536)
  %wide = call ptr @lml_utf8_to_utf16_alloc(ptr @std_temp, i32 -1)
  %have1 = icmp ne ptr %cwd, null
  %have2 = icmp ne ptr %wide, null
  %have = and i1 %have1, %have2
  br i1 %have, label %save, label %fail
save:
  %n = call i32 @GetCurrentDirectoryW(i32 32768, ptr %cwd)
  %last = sub i32 %n, 1
  %fits = icmp ult i32 %last, 32767
  br i1 %fits, label %change, label %fail
change:
  %set = call i32 @SetCurrentDirectoryW(ptr %wide)
  %entered = icmp ne i32 %set, 0
  br i1 %entered, label %relative, label %fail
relative:
  %mk = call i32 @lml_fs_mkdir_p(ptr @s_rel_sub, i32 0)
  %isd = call i32 @lml_fs_is_dir(ptr @s_rel_sub)
  %created = icmp ne i32 %isd, 0
  br i1 %created, label %remove_b, label %check_a
remove_b:
  %rm1 = call i32 @lml_fs_remove(ptr @s_rel_sub)
  br label %check_a
check_a:
  %removed = phi i32 [ %rm1, %remove_b ], [ 0, %relative ]
  %a = call i32 @lml_fs_is_dir(ptr @s_rel_a)
  %parent = icmp ne i32 %a, 0
  br i1 %parent, label %remove_a, label %restore
remove_a:
  %rm2 = call i32 @lml_fs_remove(ptr @s_rel_a)
  br label %restore
restore:
  %removed_a = phi i32 [ %rm2, %remove_a ], [ 0, %check_a ]
  %restored = call i32 @SetCurrentDirectoryW(ptr %cwd)
  %back = icmp ne i32 %restored, 0
  br i1 %back, label %check, label %fail
check:
  %k1 = icmp eq i32 %tl0, 0
  %k2 = icmp eq i32 %tl2, 2
  %k3 = icmp eq i16 %w0, 97
  %k4 = icmp eq i16 %w1, 98
  %k5 = icmp ne i32 %mk, 0
  %k6 = icmp ne i32 %isd, 0
  %k7 = icmp ne i32 %removed, 0
  %k8 = icmp ne i32 %removed_a, 0
  %a1 = and i1 %k1, %k2
  %a2 = and i1 %k3, %k4
  %a3 = and i1 %k5, %k6
  %a4 = and i1 %k7, %k8
  %b1 = and i1 %a1, %a2
  %b2 = and i1 %a3, %a4
  %wok = and i1 %b1, %b2
  %woki = zext i1 %wok to i32
  br label %finish
fail:
  br label %finish
finish:
  %result = phi i32 [ 0, %fail ], [ %woki, %check ]
  call void @lml_free(ptr %wide)
  call void @lml_free(ptr %cwd)
  call void @lml_test_record(ptr @t_win_m7, i32 %result)
  ret void
}

define dso_local void @mainCRTStartup() nounwind {
entry:
  call void @command_child()
  call void @lml_win_save_startup(i32 0, ptr null)
  %rc = call i32 @std_test_run()
  call void @lml_exit(i32 %rc)
  unreachable
}

declare ptr @lml_arch_win_triple()
declare i32 @lml_str_find(ptr, ptr)
@t_win = private unnamed_addr constant [23 x i8] c"win/platform contracts\00"
@suffix = private unnamed_addr constant [17 x i8] c"-pc-windows-msvc\00"

define internal void @win_contract() nounwind {
entry:
  %triple = call ptr @lml_arch_win_triple()
  %index = call i32 @lml_str_find(ptr %triple, ptr @suffix)
  %ac = call i32 @lml_os_argc()
  %av = call ptr @lml_os_argv()
  %bad_tcp = call i64 @lml_tcp_connect_ipv4(i32 0, i32 0, i32 1)
  %bad_send = call i32 @lml_tcp_send_all(i64 -1, ptr null, i64 -1)
  %bad_send0 = call i32 @lml_tcp_send_all(i64 -1, ptr @suffix, i64 0)
  %c1 = icmp sgt i32 %index, 0
  %c2 = icmp eq i32 %ac, 0
  %c3 = icmp eq ptr %av, null
  %c4 = icmp eq i64 %bad_tcp, -1
  %c5 = icmp eq i32 %bad_send, 0
  %c6 = icmp eq i32 %bad_send0, 0
  %a0 = and i1 %c1, %c2
  %a1 = and i1 %c3, %c4
  %a2 = and i1 %a0, %a1
  %a3 = and i1 %c5, %c6
  %passed = and i1 %a2, %a3
  %result = zext i1 %passed to i32
  call void @lml_test_record(ptr @t_win, i32 %result)
  ret void
}

@u8_key = private unnamed_addr constant [16 x i8] c"LML_TEST_\ED\95\9C\EA\B8\80\00"
@u8_value = private unnamed_addr constant [8 x i8] c"\ED\95\9C\F0\9F\98\80\00"
@win_env_name = private unnamed_addr constant [48 x i8] c"win/unicode environment and extended drive root\00"
@win_tcp_name = private unnamed_addr constant [50 x i8] c"win/blocking socket poll and noninherited handles\00"
@win_affinity_name = private unnamed_addr constant [36 x i8] c"win/affinity follows calling thread\00"
@drive_root = private unnamed_addr constant [8 x i8] c"\5C\5C?\5CC:\5C\00"

declare dllimport i32 @SetEnvironmentVariableW(ptr, ptr)
declare dllimport i32 @GetHandleInformation(ptr, ptr)
declare dllimport ptr @GetCurrentThread()
declare dllimport i32 @GetThreadGroupAffinity(ptr, ptr)
declare dllimport i64 @SetThreadAffinityMask(ptr, i64)
declare i32 @lml_thread_affinity_cpu_count()
declare i32 @lml_cli_env_read(ptr, ptr, i32)
declare i32 @lml_str_eq(ptr, ptr)
declare i32 @lml_path_resolve_lexical(ptr, ptr, ptr, i32)
declare i64 @lml_tcp_listen_loopback(i32, ptr)
declare i64 @lml_tcp_close(i64)
declare hidden i64 @test_accept_peer(i64, i64)
declare i32 @lml_tcp_recv(i64, ptr, i32, i32)
@win_pressure = private unnamed_addr constant [34 x i8] c"win/timed send under backpressure\00"
declare i64 @lml_time_monotonic_ns()
declare i32 @lml_tcp_send_timeout(i64, ptr, i32, i32)
declare dllimport i32 @setsockopt(i64, i32, i32, ptr, i32)

define internal void @win_utf8_contract() nounwind {
entry:
  %buf = alloca [16 x i8], align 1
  %empty = alloca i16, align 2
  store [16 x i8] zeroinitializer, ptr %buf, align 1
  %key = call ptr @lml_utf8_to_utf16_alloc(ptr @u8_key, i32 -1)
  %value = call ptr @lml_utf8_to_utf16_alloc(ptr @u8_value, i32 -1)
  %put = call i32 @SetEnvironmentVariableW(ptr %key, ptr %value)
  %query = call i32 @lml_cli_env_read(ptr @u8_key, ptr null, i32 0)
  %short = call i32 @lml_cli_env_read(ptr @u8_key, ptr %buf, i32 4)
  %nul = getelementptr i8, ptr %buf, i64 3
  %end = load i8, ptr %nul, align 1
  %term = icmp eq i8 %end, 0
  %full = call i32 @lml_cli_env_read(ptr @u8_key, ptr %buf, i32 16)
  %same = call i32 @lml_str_eq(ptr %buf, ptr @u8_value)
  store i16 0, ptr %empty, align 2
  %reset = call i32 @SetEnvironmentVariableW(ptr %key, ptr %empty)
  %zero = call i32 @lml_cli_env_read(ptr @u8_key, ptr %buf, i32 16)
  %removed = call i32 @SetEnvironmentVariableW(ptr %key, ptr null)
  %absent = call i32 @lml_cli_env_read(ptr @u8_key, ptr null, i32 0)
  call void @lml_free(ptr %key)
  call void @lml_free(ptr %value)
  %a = icmp eq i32 %query, 7
  %b = icmp eq i32 %short, 7
  %c = icmp eq i32 %full, 7
  %d = icmp eq i32 %zero, 0
  %e = icmp eq i32 %absent, -1
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %abc = and i1 %ab, %cd
  %abcde = and i1 %abc, %e
  %len_ok = and i1 %abcde, %term
  %resolved = call i32 @lml_path_resolve_lexical(ptr null, ptr @drive_root, ptr %buf, i32 16)
  %root = call i32 @lml_str_eq(ptr %buf, ptr @drive_root)
  %paths = and i32 %resolved, %root
  %values = and i32 %paths, %same
  %ok = select i1 %len_ok, i32 %values, i32 0
  call void @lml_test_record(ptr @win_env_name, i32 %ok)
  ret void
}

define internal i1 @not_inherited(i64 %fd) nounwind {
entry:
  %flags = alloca i32, align 4
  store i32 1, ptr %flags, align 4
  %h = inttoptr i64 %fd to ptr
  %r = call i32 @GetHandleInformation(ptr %h, ptr %flags)
  %v = load i32, ptr %flags, align 4
  %bit = and i32 %v, 1
  %safe = icmp eq i32 %bit, 0
  %got = icmp ne i32 %r, 0
  %ok = and i1 %got, %safe
  ret i1 %ok
}

define internal void @win_socket_contract() nounwind {
entry:
  %port = alloca i32, align 4
  %limit = alloca i32, align 4
  %buf = alloca i8, align 1
  store i32 0, ptr %port, align 4
  %listener = call i64 @lml_tcp_listen_loopback(i32 0, ptr %port)
  %p = load i32, ptr %port, align 4
  %client = call i64 @lml_tcp_connect_ipv4(i32 16777343, i32 %p, i32 2)
  %peer = call i64 @test_accept_peer(i64 %listener, i64 1000000000)
  %a = call i1 @not_inherited(i64 %listener)
  %b = call i1 @not_inherited(i64 %client)
  %c = call i1 @not_inherited(i64 %peer)
  %both = and i1 %a, %b
  %all = and i1 %both, %c
  ; Bound even a regressed blocking recv. WSAETIMEDOUT is not would-block.
  store i32 200, ptr %limit, align 4
  %set = call i32 @setsockopt(i64 %client, i32 65535, i32 4102, ptr %limit, i32 4)
  %bounded = icmp eq i32 %set, 0
  br i1 %bounded, label %poll, label %close
poll:
  %read = call i32 @lml_tcp_recv(i64 %client, ptr %buf, i32 1, i32 0)
  %r_null = call i32 @lml_tcp_recv(i64 %client, ptr null, i32 1, i32 0)
  %s_null = call i32 @lml_tcp_send_timeout(i64 %client, ptr null, i32 1, i32 10)
  %s_null0 = call i32 @lml_tcp_send_timeout(i64 %client, ptr null, i32 0, i32 10)
  %empty = icmp eq i32 %read, -1
  %rn_ok = icmp eq i32 %r_null, -2
  %sn_ok = icmp eq i32 %s_null, 0
  %sn0_ok = icmp eq i32 %s_null0, 1
  %n0 = and i1 %rn_ok, %sn_ok
  %n1 = and i1 %n0, %sn0_ok
  %ok0 = and i1 %all, %empty
  %ok = and i1 %ok0, %n1
  br label %close
close:
  %pass = phi i1 [ false, %entry ], [ %ok, %poll ]
  %v = zext i1 %pass to i32
  call void @win_send_budget(i64 %client, i64 %peer)
  %r0 = call i64 @lml_tcp_close(i64 %peer)
  %r1 = call i64 @lml_tcp_close(i64 %client)
  %r2 = call i64 @lml_tcp_close(i64 %listener)
  call void @lml_test_record(ptr @win_tcp_name, i32 %v)
  ret void
}

; Keep the peer connected but unread. The 2 s blocking send timeout must
; not swallow the much shorter 50 ms budget. Leave ample scheduling slack.
define internal void @win_send_budget(i64 %client, i64 %peer) nounwind {
entry:
  %size = alloca i32, align 4
  store i32 4096, ptr %size, align 4
  %snd = call i32 @setsockopt(i64 %client, i32 65535, i32 4097, ptr %size, i32 4)
  %rcv = call i32 @setsockopt(i64 %peer, i32 65535, i32 4098, ptr %size, i32 4)
  %status = or i32 %snd, %rcv
  %configured = icmp eq i32 %status, 0
  %data = call ptr @lml_alloc_zero(i64 4194304)
  %present = icmp ne ptr %data, null
  %ok = and i1 %configured, %present
  br i1 %ok, label %send, label %done
send:
  %start = call i64 @lml_time_monotonic_ns()
  %sent = call i32 @lml_tcp_send_timeout(i64 %client, ptr %data, i32 4194304, i32 50)
  %end = call i64 @lml_time_monotonic_ns()
  %ns = sub i64 %end, %start
  %blocked = icmp eq i32 %sent, 0
  ; A synchronous error is not a timeout. Allow modest timer jitter.
  %waited = icmp uge i64 %ns, 30000000
  %bounded = icmp ult i64 %ns, 1500000000
  %timely = and i1 %waited, %bounded
  %expected = and i1 %blocked, %timely
  br label %done
done:
  %test = phi i1 [ false, %entry ], [ %expected, %send ]
  %v = zext i1 %test to i32
  call void @lml_free(ptr %data)
  call void @lml_test_record(ptr @win_pressure, i32 %v)
  ret void
}

define internal void @win_affinity_contract() nounwind {
entry:
  %group = alloca [2 x i64], align 8
  %thread = call ptr @GetCurrentThread()
  %got = call i32 @GetThreadGroupAffinity(ptr %thread, ptr %group)
  %available = icmp ne i32 %got, 0
  br i1 %available, label %limit, label %finish
limit:
  %mask = load i64, ptr %group, align 8
  %neg = sub i64 0, %mask
  %first = and i64 %mask, %neg
  %old = call i64 @SetThreadAffinityMask(ptr %thread, i64 %first)
  %changed = icmp ne i64 %old, 0
  br i1 %changed, label %check, label %finish
check:
  %n = call i32 @lml_thread_affinity_cpu_count()
  %restore = call i64 @SetThreadAffinityMask(ptr %thread, i64 %old)
  %restored = icmp ne i64 %restore, 0
  %single = icmp eq i32 %n, 1
  %ok = and i1 %single, %restored
  br label %finish
finish:
  %passed = phi i1 [ false, %entry ], [ false, %limit ], [ %ok, %check ]
  %v = zext i1 %passed to i32
  call void @lml_test_record(ptr @win_affinity_name, i32 %v)
  ret void
}

@win_path_limit_name = private constant [39 x i8] c"win/overlong paths report ENAMETOOLONG\00"
@verbatim_drive = private constant [7 x i8] c"\5C\5C?\5CC:\5C"
@win_capacity_name = private constant [40 x i8] c"win/drive and UNC expansion at capacity\00"
@verbatim_share = private constant [19 x i8] c"\5C\5C?\5CUNC\5Chost\5Cshare\5C"

declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)
declare hidden i32 @lml_win_expand_path(ptr, i32, ptr, i32)
declare i32 @lml_wstr_eq(ptr, ptr)
declare i32 @lml_fs_read_file_append_to_buf(ptr, ptr, i32, ptr)
declare i32 @lml_fs_write_file_atomic(ptr, ptr, i32, i32, ptr)
declare i64 @lml_fs_open(ptr, i32, i32)
declare i32 @lml_fs_list_dir(ptr, ptr, ptr)
declare void @lml_buf_free(ptr)

define internal i32 @unexpected_entry(ptr %name, i32 %dir, ptr %ctx) nounwind {
entry:
  ret i32 1
}

; The verbatim path exceeds the UTF-16 limit before any filesystem access.
; Native error outputs must get ERROR_FILENAME_EXCED_RANGE (206), whereas
; the descriptor and enumeration APIs use negative errno (-ENAMETOOLONG).
define internal void @win_path_limit() nounwind {
entry:
  %buf = alloca {ptr, i32, i32}, align 8
  %err = alloca i32, align 4
  %path = call ptr @lml_alloc_zero(i64 32769)
  %ok = icmp ne ptr %path, null
  br i1 %ok, label %test, label %finish
test:
  store {ptr, i32, i32} zeroinitializer, ptr %buf, align 8
  call void @llvm.memcpy.p0.p0.i64(ptr %path, ptr @verbatim_drive, i64 7, i1 false)
  %tail = getelementptr i8, ptr %path, i64 7
  call void @llvm.memset.p0.i64(ptr %tail, i8 97, i64 32761, i1 false)
  store i32 0, ptr %err, align 4
  %read = call i32 @lml_fs_read_file_append_to_buf(ptr %path, ptr %buf, i32 64, ptr %err)
  %er = load i32, ptr %err, align 4
  call void @lml_buf_free(ptr %buf)
  store i32 0, ptr %err, align 4
  %write = call i32 @lml_fs_write_file_atomic(ptr %path, ptr null, i32 0, i32 0, ptr %err)
  %ew = load i32, ptr %err, align 4
  %open = call i64 @lml_fs_open(ptr %path, i32 0, i32 0)
  %list = call i32 @lml_fs_list_dir(ptr %path, ptr @unexpected_entry, ptr null)
  ; A short leaf makes the destination fit exactly, but its longer staging
  ; sibling still exceeds the UTF-16 limit before either path is opened.
  %sep = getelementptr i8, ptr %path, i64 32762
  store i8 92, ptr %sep, align 1
  %end = getelementptr i8, ptr %path, i64 32767
  store i8 0, ptr %end, align 1
  store i32 0, ptr %err, align 4
  %tmp = call i32 @lml_fs_write_file_atomic(ptr %path, ptr null, i32 0, i32 0, ptr %err)
  %et = load i32, ptr %err, align 4
  %failed = or i32 %read, %write
  %all_failed = or i32 %failed, %tmp
  %a = icmp eq i32 %all_failed, 0
  %b = icmp eq i32 %er, 206
  %c = icmp eq i32 %ew, 206
  %d = icmp eq i64 %open, -36
  %e = icmp eq i32 %list, -36
  %bc = and i1 %b, %c
  %de = and i1 %d, %e
  %codes = and i1 %bc, %de
  %tmp_code = icmp eq i32 %et, 206
  %errors = and i1 %codes, %tmp_code
  %passed = and i1 %a, %errors
  call void @lml_free(ptr %path)
  br label %finish
finish:
  %pass = phi i1 [ false, %entry ], [ %passed, %test ]
  %result = zext i1 %pass to i32
  call void @lml_test_record(ptr @win_path_limit_name, i32 %result)
  ret void
}

; Construct normalized ASCII paths whose expanded forms occupy the driver's
; entire 1024-unit buffer. Keep each component short, without touching disk.
define internal i1 @check_path_capacity(i1 %unc) nounwind {
entry:
  %path = alloca [1024 x i8], align 1
  %out = alloca [1025 x i16], align 2
  call void @llvm.memset.p0.i64(ptr %path, i8 97, i64 1023, i1 false)
  %end = getelementptr i8, ptr %path, i64 1023
  store i8 0, ptr %end, align 1
  br label %split
split:
  %i = phi i64 [ 64, %entry ], [ %next, %split ]
  %sep = getelementptr i8, ptr %path, i64 %i
  store i8 92, ptr %sep, align 1
  %next = add i64 %i, 64
  %more = icmp ult i64 %next, 1024
  br i1 %more, label %split, label %prepare
prepare:
  %root = select i1 %unc, ptr @verbatim_share, ptr @verbatim_drive
  %len = select i1 %unc, i64 19, i64 7
  call void @llvm.memcpy.p0.p0.i64(ptr %path, ptr %root, i64 %len, i1 false)
  %expected = call ptr @lml_utf8_to_utf16_alloc(ptr %path, i32 -1)
  ; Strip the drive prefix or replace the UNC prefix with two separators.
  %drive = getelementptr i8, ptr %path, i64 4
  %share = getelementptr i8, ptr %path, i64 6
  br i1 %unc, label %network, label %convert
network:
  ; The 'C' of UNC is followed by the second separator already.
  store i8 92, ptr %share, align 1
  br label %convert
convert:
  %src = phi ptr [ %drive, %prepare ], [ %share, %network ]
  %wide = call ptr @lml_utf8_to_utf16_alloc(ptr %src, i32 -1)
  %units = select i1 %unc, i32 1018, i32 1020
  %a = icmp ne ptr %expected, null
  %b = icmp ne ptr %wide, null
  %ready = and i1 %a, %b
  br i1 %ready, label %test, label %finish
test:
  %last = getelementptr i16, ptr %out, i64 1023
  %guard = getelementptr i16, ptr %out, i64 1024
  store i16 -1, ptr %last, align 2
  %short = call i32 @lml_win_expand_path(ptr %wide, i32 %units, ptr %out, i32 1023)
  %saved = load i16, ptr %last, align 2
  %rejected = icmp eq i32 %short, 0
  %untouched = icmp eq i16 %saved, -1
  %bounded = and i1 %rejected, %untouched
  call void @llvm.memset.p0.i64(ptr %out, i8 -1, i64 2050, i1 false)
  %exact = call i32 @lml_win_expand_path(ptr %wide, i32 %units, ptr %out, i32 1024)
  %same = call i32 @lml_wstr_eq(ptr %expected, ptr %out)
  %after = load i16, ptr %guard, align 2
  %full = icmp eq i32 %exact, 1024
  %equal = icmp eq i32 %same, 1
  %intact = icmp eq i16 %after, -1
  %contents = and i1 %equal, %intact
  %fits = and i1 %full, %contents
  %ok = and i1 %bounded, %fits
  br label %finish
finish:
  %pass = phi i1 [ false, %convert ], [ %ok, %test ]
  call void @lml_free(ptr %wide)
  call void @lml_free(ptr %expected)
  ret i1 %pass
}

define internal void @win_path_capacity() nounwind {
entry:
  %drive = call i1 @check_path_capacity(i1 false)
  %unc = call i1 @check_path_capacity(i1 true)
  %ok = and i1 %drive, %unc
  %result = zext i1 %ok to i32
  call void @lml_test_record(ptr @win_capacity_name, i32 %result)
  ret void
}

@win_dirs_name = private constant [40 x i8] c"win/empty directory and fallback values\00"
@cfg_key = private constant [8 x i8] c"APPDATA\00"
@cfg_alt = private constant [12 x i8] c"USERPROFILE\00"
@run_key = private constant [13 x i8] c"LOCALAPPDATA\00"
@run_alt = private constant [5 x i8] c"TEMP\00"
@dir_value = private constant [4 x i16] [i16 67, i16 58, i16 92, i16 0]
@empty_value = private constant i16 0

declare dllimport i32 @GetEnvironmentVariableW(ptr, ptr, i32)
declare dllimport i32 @GetLastError()
declare dllimport void @SetLastError(i32)
declare i32 @lml_fs_get_env(ptr, ptr, i32)
declare i32 @lml_fs_user_config_dir(ptr, i32)
declare i32 @lml_fs_user_runtime_dir(ptr, i32)

; Preserve unset, empty and nonempty variables across the test. Keep the
; snapshot in UTF-16 so restoration is independent of the API under test.
define internal i1 @snapshot_var(ptr %key, ptr %storage, ptr %saved) nounwind {
entry:
  call void @SetLastError(i32 0)
  %n = call i32 @GetEnvironmentVariableW(ptr %key, ptr %storage, i32 32768)
  %err = call i32 @GetLastError()
  %zero = icmp eq i32 %n, 0
  %not_found = icmp eq i32 %err, 203
  %absent = and i1 %zero, %not_found
  %value = select i1 %absent, ptr null, ptr %storage
  store ptr %value, ptr %saved, align 8
  %fits = icmp ult i32 %n, 32768
  %success = icmp eq i32 %err, 0
  %valid = or i1 %success, %absent
  %ok = select i1 %zero, i1 %valid, i1 %fits
  ret i1 %ok
}

define internal i1 @check_user_dir(ptr %primary, ptr %alternate, ptr %query) nounwind {
entry:
  %out = alloca [8 x i8], align 1
  %a = alloca ptr, align 8
  %b = alloca ptr, align 8
  %key = call ptr @lml_utf8_to_utf16_alloc(ptr %primary, i32 -1)
  %alt = call ptr @lml_utf8_to_utf16_alloc(ptr %alternate, i32 -1)
  %storage = call ptr @lml_alloc_zero(i64 131072)
  %ka = icmp ne ptr %key, null
  %kb = icmp ne ptr %alt, null
  %allocated = icmp ne ptr %storage, null
  %keys = and i1 %ka, %kb
  %ready = and i1 %keys, %allocated
  br i1 %ready, label %snapshot, label %done
snapshot:
  %other = getelementptr i16, ptr %storage, i64 32768
  %sa = call i1 @snapshot_var(ptr %key, ptr %storage, ptr %a)
  %sb = call i1 @snapshot_var(ptr %alt, ptr %other, ptr %b)
  %saved = and i1 %sa, %sb
  br i1 %saved, label %test, label %done
test:
  %set_alt = call i32 @SetEnvironmentVariableW(ptr %alt, ptr @dir_value)
  %empty = call i32 @SetEnvironmentVariableW(ptr %key, ptr @empty_value)
  %env = call i32 @lml_fs_get_env(ptr %primary, ptr %out, i32 8)
  %first = load i8, ptr %out, align 1
  %blank = icmp eq i8 %first, 0
  store i8 88, ptr %out, align 1
  %bad = call i32 %query(ptr %out, i32 8)
  %c = load i8, ptr %out, align 1
  %clear = icmp eq i8 %c, 0
  %unset = call i32 @SetEnvironmentVariableW(ptr %key, ptr null)
  %fallback = call i32 %query(ptr %out, i32 8)
  %drive = load i32, ptr %out, align 1
  %found = icmp eq i32 %drive, 6044227 ; "C:\" and NUL
  %empty_alt = call i32 @SetEnvironmentVariableW(ptr %alt, ptr @empty_value)
  %bad_alt = call i32 %query(ptr %out, i32 8)
  %last = load i8, ptr %out, align 1
  %cleared = icmp eq i8 %last, 0
  %av = load ptr, ptr %a, align 8
  %bv = load ptr, ptr %b, align 8
  %ra = call i32 @SetEnvironmentVariableW(ptr %key, ptr %av)
  %rb = call i32 @SetEnvironmentVariableW(ptr %alt, ptr %bv)
  %r1 = icmp ne i32 %set_alt, 0
  %r2 = icmp ne i32 %empty, 0
  %r3 = icmp ne i32 %unset, 0
  %r4 = icmp ne i32 %empty_alt, 0
  %r5 = icmp ne i32 %rb, 0
  %not_set = icmp eq ptr %av, null
  %restored = icmp ne i32 %ra, 0
  %r6 = or i1 %not_set, %restored
  %set1 = and i1 %r1, %r2
  %set2 = and i1 %r3, %r4
  %set3 = and i1 %r5, %r6
  %changed = and i1 %set1, %set2
  %safe = and i1 %changed, %set3
  %successes = and i32 %env, %fallback
  %accepted = icmp eq i32 %successes, 1
  %failures = or i32 %bad, %bad_alt
  %rejected = icmp eq i32 %failures, 0
  %status = and i1 %accepted, %rejected
  %before = and i1 %blank, %clear
  %after = and i1 %found, %cleared
  %values = and i1 %before, %after
  %correct = and i1 %status, %values
  %pass = and i1 %safe, %correct
  br label %done
done:
  %ok = phi i1 [ false, %entry ], [ false, %snapshot ], [ %pass, %test ]
  call void @lml_free(ptr %key)
  call void @lml_free(ptr %alt)
  call void @lml_free(ptr %storage)
  ret i1 %ok
}

@t_win_drive_root = private constant [25 x i8] c"win/path_drive_root_rej\00\00"
@s_win_base_dir = private constant [7 x i8] c"C:\5Cdir\00"
@s_win_root_bs = private constant [5 x i8] c"\5Cfoo\00"
@s_win_root_fs = private constant [5 x i8] c"/foo\00"
@s_win_inc_unc = private constant [6 x i8] c"\5C\5Csrv\00"
@s_win_drv_rel = private constant [6 x i8] c"C:foo\00"

define internal void @win_path_drive_root() nounwind {
entry:
  %out = alloca [64 x i8], align 1
  store i8 88, ptr %out, align 1
  %r1 = call i32 @lml_path_resolve_lexical(ptr @s_win_base_dir, ptr @s_win_root_bs, ptr %out, i32 64)
  %z1 = load i8, ptr %out, align 1
  store i8 88, ptr %out, align 1
  %r2 = call i32 @lml_path_resolve_lexical(ptr @s_win_base_dir, ptr @s_win_root_fs, ptr %out, i32 64)
  %z2 = load i8, ptr %out, align 1
  store i8 88, ptr %out, align 1
  %r3 = call i32 @lml_path_resolve_lexical(ptr @s_win_base_dir, ptr @s_win_inc_unc, ptr %out, i32 64)
  %z3 = load i8, ptr %out, align 1
  store i8 88, ptr %out, align 1
  %r4 = call i32 @lml_path_resolve_lexical(ptr @s_win_base_dir, ptr @s_win_drv_rel, ptr %out, i32 64)
  %z4 = load i8, ptr %out, align 1
  %ro0 = or i32 %r1, %r2
  %ro1 = or i32 %r3, %r4
  %ro = or i32 %ro0, %ro1
  %zo0 = or i8 %z1, %z2
  %zo1 = or i8 %z3, %z4
  %zo = or i8 %zo0, %zo1
  %ok_r = icmp eq i32 %ro, 0
  %ok_z = icmp eq i8 %zo, 0
  %ok = and i1 %ok_r, %ok_z
  %res = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_win_drive_root, i32 %res)
  ret void
}

@t_win_http_sec = private constant [26 x i8] c"win/http_security_parity\00\00"
@w_http_get = private unnamed_addr constant [4 x i16] [i16 71, i16 69, i16 84, i16 0], align 2
@w_http_host = private unnamed_addr constant [10 x i16] [i16 49, i16 50, i16 55, i16 46, i16 48, i16 46, i16 48, i16 46, i16 49, i16 0], align 2
@w_http_path = private unnamed_addr constant [2 x i16] [i16 47, i16 0], align 2
; "Accept-Encoding: gzip"
@w_hdr_ae1 = private unnamed_addr constant [22 x i16] [
  i16 65, i16 99, i16 99, i16 101, i16 112, i16 116, i16 45, i16 69, i16 110, i16 99,
  i16 111, i16 100, i16 105, i16 110, i16 103, i16 58, i16 32, i16 103, i16 122, i16 105, i16 112, i16 0
], align 2
; "aCcEpT-eNcOdInG: identity"
@w_hdr_ae2 = private unnamed_addr constant [26 x i16] [
  i16 97, i16 67, i16 99, i16 69, i16 112, i16 84, i16 45, i16 101, i16 78, i16 99,
  i16 79, i16 100, i16 73, i16 110, i16 71, i16 58, i16 32, i16 105, i16 100, i16 101,
  i16 110, i16 116, i16 105, i16 116, i16 121, i16 0
], align 2
; User-Agent with U+010A (> 255)
@w_ua_hi = private unnamed_addr constant [4 x i16] [i16 117, i16 266, i16 97, i16 0], align 2
; "X-Test: a\u010Ab"
@w_hdr_hi = private unnamed_addr constant [12 x i16] [
  i16 88, i16 45, i16 84, i16 101, i16 115, i16 116, i16 58, i16 32, i16 97, i16 266, i16 98, i16 0
], align 2
; "X-Test: a\u007Fb" (DEL 127)
@w_hdr_del = private unnamed_addr constant [12 x i16] [
  i16 88, i16 45, i16 84, i16 101, i16 115, i16 116, i16 58, i16 32, i16 97, i16 127, i16 98, i16 0
], align 2

define internal void @win_http_security() nounwind {
entry:
  %buf = alloca { ptr, i32, i32 }, align 8
  %st = alloca i32, align 4
  %err = alloca i32, align 4
  store { ptr, i32, i32 } zeroinitializer, ptr %buf, align 8
  %r1 = call i32 @lml_http_request_w(ptr null, ptr null, ptr @w_http_get, ptr @w_http_host, i16 80, i32 0, ptr @w_http_path, ptr @w_hdr_ae1, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e1 = load i32, ptr %err, align 4
  %r2 = call i32 @lml_http_request_w(ptr null, ptr null, ptr @w_http_get, ptr @w_http_host, i16 80, i32 0, ptr @w_http_path, ptr @w_hdr_ae2, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e2 = load i32, ptr %err, align 4
  %r3 = call i32 @lml_http_request_w(ptr null, ptr @w_ua_hi, ptr @w_http_get, ptr @w_http_host, i16 80, i32 0, ptr @w_http_path, ptr null, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e3 = load i32, ptr %err, align 4
  %r4 = call i32 @lml_http_request_w(ptr null, ptr null, ptr @w_http_get, ptr @w_http_host, i16 80, i32 0, ptr @w_http_path, ptr @w_hdr_hi, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e4 = load i32, ptr %err, align 4
  %r5 = call i32 @lml_http_request_w(ptr null, ptr null, ptr @w_http_get, ptr @w_http_host, i16 80, i32 0, ptr @w_http_path, ptr @w_hdr_del, ptr null, i32 0, i32 1000, ptr %buf, ptr %st, ptr %err)
  %e5 = load i32, ptr %err, align 4
  %ro0 = or i32 %r1, %r2
  %ro1 = or i32 %r3, %r4
  %ro2 = or i32 %ro0, %ro1
  %ro = or i32 %ro2, %r5
  %c_r = icmp eq i32 %ro, 0
  %c1 = icmp eq i32 %e1, 87
  %c2 = icmp eq i32 %e2, 87
  %c3 = icmp eq i32 %e3, 87
  %c4 = icmp eq i32 %e4, 87
  %c5 = icmp eq i32 %e5, 87
  %a0 = and i1 %c1, %c2
  %a1 = and i1 %c3, %c4
  %a2 = and i1 %a0, %a1
  %a3 = and i1 %a2, %c5
  %ok = and i1 %c_r, %a3
  %res = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_win_http_sec, i32 %res)
  ret void
}

define internal void @win_user_dirs() nounwind {
entry:
  %cfg = call i1 @check_user_dir(ptr @cfg_key, ptr @cfg_alt, ptr @lml_fs_user_config_dir)
  %run = call i1 @check_user_dir(ptr @run_key, ptr @run_alt, ptr @lml_fs_user_runtime_dir)
  %ok = and i1 %cfg, %run
  %result = zext i1 %ok to i32
  call void @lml_test_record(ptr @win_dirs_name, i32 %result)
  ret void
}

; Exercise the installed command-line quoting, inherited handle list and
; working directory using this image as the child. No external tools required.
%struct.LmlStrList = type { ptr, i32, i32 }
declare dllimport ptr @GetCommandLineW()
declare dllimport void @Sleep(i32)
declare ptr @lml_utf16_to_utf8_alloc(ptr, ptr)
declare i32 @lml_fs_exe_path(ptr, i32)
declare i32 @lml_fs_is_file(ptr)
declare i32 @lml_cli_split_windows(ptr, ptr, ptr)
declare i32 @lml_cli_stdin_read(ptr, i32)
declare void @lml_str_list_init(ptr)
declare void @lml_str_list_free(ptr)
declare i32 @lml_str_list_push_dup(ptr, ptr)
declare ptr @lml_str_list_get(ptr, i32)
declare void @lml_stdout_write(ptr, i32)
declare void @lml_stderr_write(ptr, i32)
@child_flag = external hidden constant [3 x i8]
@child_exit127 = external hidden constant [9 x i8]
@child_exit9 = external hidden constant [7 x i8]
@child_copy = external hidden constant [14 x i8]
@child_streams = external hidden constant [82 x i8]
@child_big = external hidden constant [55 x i8]
@child_hang = external hidden constant [20 x i8]
@child_token = external hidden constant [12 x i8]
@child_empty = external hidden constant [1 x i8]
@child_file = private constant [2 x i8] c"x\00"
@child_err = private constant [2 x i8] c"E\00"
@child_block = private constant [4096 x i8] zeroinitializer

define hidden ptr @std_command_exe(ptr %scratch) nounwind {
entry:
  %found = call i32 @lml_fs_exe_path(ptr %scratch, i32 4096)
  ret ptr %scratch
}

define internal void @command_child() nounwind {
entry:
  %args = alloca %struct.LmlStrList, align 8
  %buf = alloca [64 x i8], align 8
  %command = call ptr @GetCommandLineW()
  %u8 = call ptr @lml_utf16_to_utf8_alloc(ptr %command, ptr null)
  %ok = icmp ne ptr %u8, null
  br i1 %ok, label %parse, label %failed
parse:
  call void @lml_str_list_init(ptr %args)
  %split = call i32 @lml_cli_split_windows(ptr %u8, ptr @lml_str_list_push_dup, ptr %args)
  call void @lml_free(ptr %u8)
  %parsed = icmp ne i32 %split, 0
  br i1 %parsed, label %check, label %failed
check:
  %flag = call ptr @lml_str_list_get(ptr %args, i32 1)
  %child = call i32 @lml_str_eq(ptr %flag, ptr @child_flag)
  %run = icmp ne i32 %child, 0
  br i1 %run, label %action, label %parent
parent:
  call void @lml_str_list_free(ptr %args)
  ret void
action:
  %script = call ptr @lml_str_list_get(ptr %args, i32 2)
  %a = call i32 @lml_str_eq(ptr %script, ptr @child_exit127)
  %exit127 = icmp ne i32 %a, 0
  br i1 %exit127, label %return127, label %check9
return127:
  call void @lml_exit(i32 127)
  unreachable
check9:
  %b = call i32 @lml_str_eq(ptr %script, ptr @child_exit9)
  %exit9 = icmp ne i32 %b, 0
  br i1 %exit9, label %return9, label %check_hang
return9:
  call void @lml_exit(i32 9)
  unreachable
check_hang:
  %c = call i32 @lml_str_eq(ptr %script, ptr @child_hang)
  %hang = icmp ne i32 %c, 0
  br i1 %hang, label %sleep, label %check_big
sleep:
  call void @Sleep(i32 30000)
  br label %failed
check_big:
  %d = call i32 @lml_str_eq(ptr %script, ptr @child_big)
  %big = icmp ne i32 %d, 0
  br i1 %big, label %write, label %check_copy
write:
  %i = phi i32 [ 0, %check_big ], [ %next, %write ]
  call void @lml_stdout_write(ptr @child_block, i32 4096)
  %next = add i32 %i, 1
  %finished = icmp eq i32 %next, 64
  br i1 %finished, label %success, label %write
check_copy:
  %e = call i32 @lml_str_eq(ptr %script, ptr @child_copy)
  %cat = icmp ne i32 %e, 0
  br i1 %cat, label %read, label %check_args
read:
  %n = call i32 @lml_cli_stdin_read(ptr %buf, i32 64)
  %more = icmp sgt i32 %n, 0
  br i1 %more, label %echo, label %end
echo:
  call void @lml_stdout_write(ptr %buf, i32 %n)
  br label %read
end:
  %eof = icmp eq i32 %n, 0
  br i1 %eof, label %success, label %failed
check_args:
  %f = call i32 @lml_str_eq(ptr %script, ptr @child_streams)
  %arg = call ptr @lml_str_list_get(ptr %args, i32 3)
  %blank = call ptr @lml_str_list_get(ptr %args, i32 4)
  %present = icmp ne ptr %blank, null
  %x = call i32 @lml_str_eq(ptr %arg, ptr @child_token)
  %y = call i32 @lml_str_eq(ptr %blank, ptr @child_empty)
  %z = call i32 @lml_fs_is_file(ptr @child_file)
  %xy = and i32 %x, %y
  %fz = and i32 %f, %z
  %all = and i32 %xy, %fz
  %match = icmp eq i32 %all, 1
  %accepted = and i1 %present, %match
  br i1 %accepted, label %print, label %failed
print:
  call void @lml_stdout_write(ptr %arg, i32 11)
  call void @lml_stderr_write(ptr @child_err, i32 1)
  br label %success
success:
  call void @lml_exit(i32 0)
  unreachable
failed:
  call void @lml_exit(i32 3)
  unreachable
}
