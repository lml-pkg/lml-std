; tests/test_win.ll -- Windows-specific stdlib tests + mainCRTStartup entry.

%struct.LmlHttpSession = type { ptr }

declare void @lml_test_record(ptr, i32)
declare void @lml_exit(i32)
declare i32 @std_test_run()
declare i32 @lml_wstr_lower_bmp_into(ptr, i32, ptr, i32)
declare i32 @lml_fs_mkdir_p(ptr, i32)
declare i32 @lml_fs_is_dir(ptr)
declare i32 @lml_fs_remove(ptr)
declare dllimport i32 @SetConsoleOutputCP(i32)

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
  %cp = call i32 @SetConsoleOutputCP(i32 65001)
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
