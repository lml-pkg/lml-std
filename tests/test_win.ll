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

define dso_local void @test_std_platform_extra() nounwind {
entry:
  call void @win_contract()
  call void @win_utf8_contract()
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
  %c1 = icmp sgt i32 %index, 0
  %c2 = icmp eq i32 %ac, 0
  %c3 = icmp eq ptr %av, null
  %c4 = icmp eq i64 %bad_tcp, -1
  %c5 = icmp eq i32 %bad_send, 0
  %a0 = and i1 %c1, %c2
  %a1 = and i1 %c3, %c4
  %a2 = and i1 %a0, %a1
  %passed = and i1 %a2, %c5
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
declare i64 @lml_tcp_accept_nonblock(i64)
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
  %peer = call i64 @lml_tcp_accept_nonblock(i64 %listener)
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
  %empty = icmp eq i32 %read, -1
  %ok = and i1 %all, %empty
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
