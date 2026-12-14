; tests/test_win.ll -- Windows-specific stdlib tests + mainCRTStartup entry.

%struct.LmlHttpSession = type { ptr }

declare void @lml_test_record(ptr, i32)
declare void @lml_exit(i32)
declare i32 @std_test_run()
declare i32 @lml_wstr_tolower_buf(ptr, i32, ptr, i32)
declare i32 @lml_fs_mkdir_p(ptr, i32)
declare i32 @lml_fs_is_dir(ptr)
declare i32 @lml_fs_remove(ptr)
declare dllimport i32 @SetConsoleOutputCP(i32)

; lml/http
declare void @lml_http_session_init(ptr)
declare ptr @lml_http_session_get(ptr, ptr)
declare void @lml_http_session_close(ptr)

@t_http = private unnamed_addr constant [22 x i8] c"http/session_atomic_r\00", align 1
@t_win_m7 = private unnamed_addr constant [23 x i8] c"win/m7_tolower_h7_mkdr\00", align 1
@w_abc = private unnamed_addr constant [4 x i16] [i16 65, i16 66, i16 67, i16 0], align 2
@s_rel_sub = private unnamed_addr constant [5 x i8] c"a/b\00\00", align 1
@s_rel_a = private unnamed_addr constant [2 x i8] c"a\00", align 1

define dso_local void @test_std_platform_extra() minsize optsize nounwind {
entry:
  %sess = alloca %struct.LmlHttpSession, align 8
  %wout = alloca [4 x i16], align 2

  call void @lml_http_session_init(ptr %sess)
  %hs1 = call ptr @lml_http_session_get(ptr %sess, ptr null)
  %hs2 = call ptr @lml_http_session_get(ptr %sess, ptr null)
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

  ; M7: lml_wstr_tolower_buf cap==0 returns 0 and cap<len truncates cleanly
  ; H7: lml_fs_mkdir_p handles short 1-char relative paths ("a/b")
  %tl0 = call i32 @lml_wstr_tolower_buf(ptr @w_abc, i32 3, ptr %wout, i32 0)
  %tl2 = call i32 @lml_wstr_tolower_buf(ptr @w_abc, i32 3, ptr %wout, i32 2)
  %w0 = load i16, ptr %wout, align 2
  %wp1 = getelementptr [4 x i16], ptr %wout, i64 0, i64 1
  %w1 = load i16, ptr %wp1, align 2
  %mk = call i32 @lml_fs_mkdir_p(ptr @s_rel_sub, i32 0)
  %isd = call i32 @lml_fs_is_dir(ptr @s_rel_sub)
  %rm1 = call i32 @lml_fs_remove(ptr @s_rel_sub)
  %rm2 = call i32 @lml_fs_remove(ptr @s_rel_a)
  %k1 = icmp eq i32 %tl0, 0
  %k2 = icmp eq i32 %tl2, 2
  %k3 = icmp eq i16 %w0, 97
  %k4 = icmp eq i16 %w1, 98
  %k5 = icmp ne i32 %mk, 0
  %k6 = icmp ne i32 %isd, 0
  %k7 = icmp ne i32 %rm1, 0
  %k8 = icmp ne i32 %rm2, 0
  %a1 = and i1 %k1, %k2
  %a2 = and i1 %k3, %k4
  %a3 = and i1 %k5, %k6
  %a4 = and i1 %k7, %k8
  %b1 = and i1 %a1, %a2
  %b2 = and i1 %a3, %a4
  %wok = and i1 %b1, %b2
  %woki = zext i1 %wok to i32
  call void @lml_test_record(ptr @t_win_m7, i32 %woki)
  ret void
}

define dso_local void @mainCRTStartup() minsize optsize nounwind {
entry:
  %cp = call i32 @SetConsoleOutputCP(i32 65001)
  %rc = call i32 @std_test_run()
  call void @lml_exit(i32 %rc)
  unreachable
}
