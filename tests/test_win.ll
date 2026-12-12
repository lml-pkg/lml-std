; tests/test_win.ll -- Windows-specific stdlib tests + mainCRTStartup entry.

%struct.LmlRect = type { i32, i32, i32, i32 }
%struct.LmlWorkArea = type { i32, i32, i32, i32, float, i32 }
%struct.LmlDib = type { ptr, ptr, ptr, ptr, i32, i32 }
%struct.LmlFontSpec = type { ptr, float, i32 }
%struct.LmlFontSet = type { i32, [8 x ptr] }
%struct.LmlFontCache = type { i32, i32, [4 x %struct.LmlFontSet] }
%struct.LmlTray = type { ptr, i32, i32, i32, i32, ptr, [128 x i16] }
%struct.LmlHttpSession = type { ptr }

declare void @lml_test_record(ptr, i32)
declare void @lml_exit(i32)
declare i32 @std_test_run()
declare dllimport i32 @SetConsoleOutputCP(i32)

; lml/gfx (Windows GDI)
declare void @lml_dib_init(ptr)
declare i32 @lml_dib_ensure(ptr, i32, i32, i32)
declare void @lml_dib_destroy(ptr)
declare void @lml_font_cache_init(ptr)
declare ptr @lml_font_cache_get(ptr, ptr, i32, ptr, i32, i32)
declare void @lml_font_cache_destroy(ptr)

; lml/win
declare i32 @lml_single_instance_acquire(ptr, ptr)
declare void @lml_single_instance_release(ptr)
declare float @lml_system_scale()
declare void @lml_icon_sizes(ptr, ptr)
declare void @lml_place_center(ptr, i32, i32, ptr, ptr)
declare void @lml_place_near_point(ptr, i32, i32, i32, i32, i32, i32, ptr, ptr)
declare i32 @lml_theme_accent_rgb(i32)
declare i32 @lml_point_in_rect(i32, i32, ptr)

; lml/tray
declare void @lml_tray_init(ptr, ptr, i32, i32)
declare i32 @lml_tray_register_taskbar_msg(ptr)

; lml/http
declare void @lml_http_session_init(ptr)
declare ptr @lml_http_session_get(ptr, ptr)
declare void @lml_http_session_close(ptr)

@t_gfx_dib = private unnamed_addr constant [20 x i8] c"gfx/dib_and_fontset\00", align 1
@t_win_plc = private unnamed_addr constant [22 x i8] c"win/dpi_workarea_plac\00", align 1
@t_win_mtx = private unnamed_addr constant [20 x i8] c"win/single_instance\00", align 1
@t_tray = private unnamed_addr constant [20 x i8] c"tray/init_and_tbmsg\00", align 1
@t_http = private unnamed_addr constant [22 x i8] c"http/session_atomic_r\00", align 1

@w_test_mutex = private unnamed_addr constant [32 x i16] [
  i16 76, i16 111, i16 99, i16 97, i16 108, i16 92,
  i16 76, i16 109, i16 108, i16 83, i16 116, i16 100, i16 84,
  i16 101, i16 115, i16 116, i16 77, i16 117, i16 116, i16 101, i16 120, i16 46,
  i16 52, i16 55, i16 57, i16 54, i16 50, i16 98, i16 55, i16 98, i16 49, i16 0
], align 2

define dso_local void @test_std_platform_extra() minsize optsize {
entry:
  %dib = alloca %struct.LmlDib, align 8
  %fc = alloca %struct.LmlFontCache, align 8
  %specs = alloca [2 x %struct.LmlFontSpec], align 8
  %sm = alloca i32, align 4
  %lg = alloca i32, align 4
  %wa = alloca %struct.LmlWorkArea, align 4
  %ox = alloca i32, align 4
  %oy = alloca i32, align 4
  %ox2 = alloca i32, align 4
  %oy2 = alloca i32, align 4
  %rc = alloca %struct.LmlRect, align 4
  %hm1 = alloca ptr, align 8
  %hm2 = alloca ptr, align 8
  %tray = alloca %struct.LmlTray, align 8
  %sess = alloca %struct.LmlHttpSession, align 8

  call void @lml_dib_init(ptr %dib)
  %d1 = call i32 @lml_dib_ensure(ptr %dib, i32 64, i32 48, i32 1)
  %d2 = call i32 @lml_dib_ensure(ptr %dib, i32 32, i32 32, i32 1)
  %dwp = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 4
  %dw = load i32, ptr %dwp, align 4
  call void @lml_dib_destroy(ptr %dib)

  call void @lml_font_cache_init(ptr %fc)
  %sp0_0 = getelementptr [2 x %struct.LmlFontSpec], ptr %specs, i64 0, i64 0, i32 0
  %sp0_1 = getelementptr [2 x %struct.LmlFontSpec], ptr %specs, i64 0, i64 0, i32 1
  %sp0_2 = getelementptr [2 x %struct.LmlFontSpec], ptr %specs, i64 0, i64 0, i32 2
  store ptr null, ptr %sp0_0, align 8
  store float 1.400000e+01, ptr %sp0_1, align 4
  store i32 400, ptr %sp0_2, align 4
  %sp1_0 = getelementptr [2 x %struct.LmlFontSpec], ptr %specs, i64 0, i64 1, i32 0
  %sp1_1 = getelementptr [2 x %struct.LmlFontSpec], ptr %specs, i64 0, i64 1, i32 1
  %sp1_2 = getelementptr [2 x %struct.LmlFontSpec], ptr %specs, i64 0, i64 1, i32 2
  store ptr inttoptr (i64 1 to ptr), ptr %sp1_0, align 8
  store float 1.600000e+01, ptr %sp1_1, align 4
  store i32 400, ptr %sp1_2, align 4
  %hf0 = call ptr @lml_font_cache_get(ptr %fc, ptr null, i32 96, ptr %specs, i32 1, i32 0)
  %hf1 = call ptr @lml_font_cache_get(ptr %fc, ptr null, i32 96, ptr %specs, i32 2, i32 0)
  %hf2 = call ptr @lml_font_cache_get(ptr %fc, ptr null, i32 96, ptr %specs, i32 2, i32 0)
  %hf_s1 = call ptr @lml_font_cache_get(ptr %fc, ptr null, i32 96, ptr %specs, i32 2, i32 1)
  %hf3 = call ptr @lml_font_cache_get(ptr %fc, ptr null, i32 144, ptr %specs, i32 2, i32 1)
  call void @lml_font_cache_destroy(ptr %fc)

  %df1 = icmp ne i32 %d1, 0
  %df2 = icmp eq i32 %dw, 64
  %df3 = icmp ne ptr %hf1, null
  %df4 = icmp eq ptr %hf1, %hf2
  %df5 = icmp ne ptr %hf3, null
  %df6 = icmp ne ptr %hf1, %hf3
  %df7 = icmp ne ptr %hf0, null
  %df8 = icmp ne ptr %hf_s1, null
  %dfa = and i1 %df1, %df2
  %dfb = and i1 %df3, %df4
  %dfc = and i1 %df5, %df6
  %dfd = and i1 %df7, %df8
  %dfab = and i1 %dfa, %dfb
  %dfcd = and i1 %dfc, %dfd
  %dfok = and i1 %dfab, %dfcd
  %dfoki = zext i1 %dfok to i32
  call void @lml_test_record(ptr @t_gfx_dib, i32 %dfoki)

  %sc = call float @lml_system_scale()
  call void @lml_icon_sizes(ptr %sm, ptr %lg)
  %smv = load i32, ptr %sm, align 4
  %lgv = load i32, ptr %lg, align 4
  %w0 = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 0
  %w1 = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 1
  %w2 = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 2
  %w3 = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 3
  store i32 0, ptr %w0, align 4
  store i32 0, ptr %w1, align 4
  store i32 1000, ptr %w2, align 4
  store i32 600, ptr %w3, align 4
  call void @lml_place_center(ptr %wa, i32 200, i32 100, ptr %ox, ptr %oy)
  call void @lml_place_near_point(ptr %wa, i32 500, i32 580, i32 200, i32 100, i32 10, i32 10, ptr %ox2, ptr %oy2)
  %r0 = getelementptr %struct.LmlRect, ptr %rc, i64 0, i32 0
  %r1 = getelementptr %struct.LmlRect, ptr %rc, i64 0, i32 1
  %r2 = getelementptr %struct.LmlRect, ptr %rc, i64 0, i32 2
  %r3 = getelementptr %struct.LmlRect, ptr %rc, i64 0, i32 3
  store i32 10, ptr %r0, align 4
  store i32 20, ptr %r1, align 4
  store i32 30, ptr %r2, align 4
  store i32 40, ptr %r3, align 4
  %pin1 = call i32 @lml_point_in_rect(i32 10, i32 20, ptr %rc)
  %pin2 = call i32 @lml_point_in_rect(i32 30, i32 20, ptr %rc)
  %acc = call i32 @lml_theme_accent_rgb(i32 1)
  %cx = load i32, ptr %ox, align 4
  %cy = load i32, ptr %oy, align 4
  %ny = load i32, ptr %oy2, align 4
  %p1 = fcmp ogt float %sc, 0.0
  %p2 = icmp sge i32 %smv, 16
  %p3 = icmp sge i32 %lgv, 32
  %p4 = icmp eq i32 %cx, 400
  %p5 = icmp eq i32 %cy, 250
  %p6 = icmp eq i32 %ny, 470
  %p7 = icmp eq i32 %pin1, 1
  %p8 = icmp eq i32 %pin2, 0
  %p9 = icmp ne i32 %acc, 0
  %pa = and i1 %p1, %p2
  %pb = and i1 %p3, %p4
  %pc = and i1 %p5, %p6
  %pd = and i1 %p7, %p8
  %pab = and i1 %pa, %pb
  %pcd = and i1 %pc, %pd
  %pe = and i1 %pab, %pcd
  %pok = and i1 %pe, %p9
  %poki = zext i1 %pok to i32
  call void @lml_test_record(ptr @t_win_plc, i32 %poki)

  %a1 = call i32 @lml_single_instance_acquire(ptr @w_test_mutex, ptr %hm1)
  %a2 = call i32 @lml_single_instance_acquire(ptr @w_test_mutex, ptr %hm2)
  %h1 = load ptr, ptr %hm1, align 8
  call void @lml_single_instance_release(ptr %h1)
  %a3 = call i32 @lml_single_instance_acquire(ptr @w_test_mutex, ptr %hm2)
  %h2 = load ptr, ptr %hm2, align 8
  call void @lml_single_instance_release(ptr %h2)
  %m1 = icmp eq i32 %a1, 1
  %m2 = icmp eq i32 %a2, 0
  %m3 = icmp eq i32 %a3, 1
  %ma = and i1 %m1, %m2
  %mok = and i1 %ma, %m3
  %moki = zext i1 %mok to i32
  call void @lml_test_record(ptr @t_win_mtx, i32 %moki)

  call void @lml_tray_init(ptr %tray, ptr null, i32 1, i32 32769)
  %tmsg = call i32 @lml_tray_register_taskbar_msg(ptr null)
  %tok = icmp ne i32 %tmsg, 0
  %toki = zext i1 %tok to i32
  call void @lml_test_record(ptr @t_tray, i32 %toki)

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

define dso_local void @mainCRTStartup() minsize optsize {
entry:
  %cp = call i32 @SetConsoleOutputCP(i32 65001)
  %rc = call i32 @std_test_run()
  call void @lml_exit(i32 %rc)
  unreachable
}
