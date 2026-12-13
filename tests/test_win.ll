; tests/test_win.ll -- Windows-specific stdlib tests + mainCRTStartup entry.

%struct.LmlHttpSession = type { ptr }

declare void @lml_test_record(ptr, i32)
declare void @lml_exit(i32)
declare i32 @std_test_run()
declare dllimport i32 @SetConsoleOutputCP(i32)

; lml/http
declare void @lml_http_session_init(ptr)
declare ptr @lml_http_session_get(ptr, ptr)
declare void @lml_http_session_close(ptr)

@t_http = private unnamed_addr constant [22 x i8] c"http/session_atomic_r\00", align 1

define dso_local void @test_std_platform_extra() minsize optsize nounwind {
entry:
  %sess = alloca %struct.LmlHttpSession, align 8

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
  ret void
}

define dso_local void @mainCRTStartup() minsize optsize nounwind {
entry:
  %cp = call i32 @SetConsoleOutputCP(i32 65001)
  %rc = call i32 @std_test_run()
  call void @lml_exit(i32 %rc)
  unreachable
}
