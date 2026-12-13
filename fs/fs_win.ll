; lml/fs (Windows backend) -- Zero-CRT filesystem, atomic file I/O, environment,
; and standard user directories using Win32 kernel32.lib only.

%struct.LmlByteBuf = type { ptr, i32, i32 }

; lml/core imports
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare i32 @lml_str_len(ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)
declare i32 @lml_str_append(ptr, i32, ptr)
declare i32 @lml_utf8_to_utf16_buf(ptr, i32, ptr, i32)
declare i32 @lml_utf16_to_utf8_buf(ptr, i32, ptr, i32)

; Win32 kernel32.lib imports
declare dllimport i32 @GetLastError()
declare dllimport i32 @GetFileAttributesW(ptr)
declare dllimport i32 @CreateDirectoryW(ptr, ptr)
declare dllimport i32 @DeleteFileW(ptr)
declare dllimport i32 @MoveFileExW(ptr, ptr, i32)
declare dllimport ptr @CreateFileW(ptr, i32, i32, ptr, i32, i32, ptr)
declare dllimport i32 @ReadFile(ptr, ptr, i32, ptr, ptr)
declare dllimport i32 @WriteFile(ptr, ptr, i32, ptr, ptr)
declare dllimport i32 @CloseHandle(ptr)
declare dllimport i32 @GetEnvironmentVariableW(ptr, ptr, i32)
declare dllimport i32 @GetModuleFileNameW(ptr, ptr, i32)

@s_fs_tmp_sfx = private unnamed_addr constant [5 x i8] c".tmp\00", align 1
@s_fs_env_appdata = private unnamed_addr constant [8 x i8] c"APPDATA\00", align 1
@s_fs_env_userprof = private unnamed_addr constant [12 x i8] c"USERPROFILE\00", align 1
@s_fs_env_localapp = private unnamed_addr constant [13 x i8] c"LOCALAPPDATA\00", align 1
@s_fs_env_temp = private unnamed_addr constant [5 x i8] c"TEMP\00", align 1

define internal void @fs_store_err(ptr %out_err, i32 %err) minsize optsize nounwind {
entry:
  %has = icmp ne ptr %out_err, null
  br i1 %has, label %do_st, label %done
do_st:
  store i32 %err, ptr %out_err, align 4
  br label %done
done:
  ret void
}

define internal void @fs_norm_slashes(ptr %buf) minsize optsize nounwind {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %p = getelementptr i8, ptr %buf, i64 %i
  %c = load i8, ptr %p, align 1
  %end = icmp eq i8 %c, 0
  br i1 %end, label %done, label %chk
chk:
  %is_sl = icmp eq i8 %c, 47 ; '/'
  br i1 %is_sl, label %rep, label %next
rep:
  store i8 92, ptr %p, align 1 ; '\'
  br label %next
next:
  %i1 = add i64 %i, 1
  br label %loop
done:
  ret void
}

define dso_local i32 @lml_fs_exists(ptr %path_u8) minsize optsize nounwind {
entry:
  %pw = alloca [1024 x i16], align 2
  %okp = icmp ne ptr %path_u8, null
  br i1 %okp, label %do_chk, label %ret0
do_chk:
  %len = call i32 @lml_str_len(ptr %path_u8)
  %w = call i32 @lml_utf8_to_utf16_buf(ptr %path_u8, i32 %len, ptr %pw, i32 1024)
  %attr = call i32 @GetFileAttributesW(ptr %pw)
  %ok = icmp ne i32 %attr, -1
  %res = zext i1 %ok to i32
  ret i32 %res
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_is_dir(ptr %path_u8) minsize optsize nounwind {
entry:
  %pw = alloca [1024 x i16], align 2
  %okp = icmp ne ptr %path_u8, null
  br i1 %okp, label %do_chk, label %ret0
do_chk:
  %len = call i32 @lml_str_len(ptr %path_u8)
  %w = call i32 @lml_utf8_to_utf16_buf(ptr %path_u8, i32 %len, ptr %pw, i32 1024)
  %attr = call i32 @GetFileAttributesW(ptr %pw)
  %ok1 = icmp ne i32 %attr, -1
  %db = and i32 %attr, 16
  %ok2 = icmp ne i32 %db, 0
  %ok = and i1 %ok1, %ok2
  %res = zext i1 %ok to i32
  ret i32 %res
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_mkdir_p(ptr %dir_u8, i32 %mode) minsize optsize nounwind {
entry:
  %buf = alloca [1024 x i8], align 1
  %pw = alloca [1024 x i16], align 2
  %okp = icmp ne ptr %dir_u8, null
  br i1 %okp, label %prep, label %ret0
prep:
  %n = call i32 @lml_str_copy(ptr %buf, i32 1024, ptr %dir_u8)
  call void @fs_norm_slashes(ptr %buf)
  %ex = call i32 @lml_fs_is_dir(ptr %buf)
  %alr = icmp ne i32 %ex, 0
  br i1 %alr, label %ret1, label %walk
walk:
  %len = call i32 @lml_str_len(ptr %buf)
  br label %loop
loop:
  %i = phi i32 [ 0, %walk ], [ %i1, %next ]
  %end = icmp sgt i32 %i, %len
  br i1 %end, label %chk_final, label %inspect
inspect:
  %i64 = zext i32 %i to i64
  %cp = getelementptr i8, ptr %buf, i64 %i64
  %c = load i8, ptr %cp, align 1
  %is_sep = icmp eq i8 %c, 92 ; '\'
  %is_end = icmp eq i8 %c, 0
  %at_b = or i1 %is_sep, %is_end
  %gt2 = icmp sgt i32 %i, 2
  %try_mk = and i1 %at_b, %gt2
  br i1 %try_mk, label %do_mk, label %next
do_mk:
  store i8 0, ptr %cp, align 1
  %w = call i32 @lml_utf8_to_utf16_buf(ptr %buf, i32 %i, ptr %pw, i32 1024)
  %mk = call i32 @CreateDirectoryW(ptr %pw, ptr null)
  store i8 %c, ptr %cp, align 1
  br label %next
next:
  %i1 = add i32 %i, 1
  br label %loop
chk_final:
  %ok = call i32 @lml_fs_is_dir(ptr %buf)
  ret i32 %ok
ret1:
  ret i32 1
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_remove(ptr %path_u8) minsize optsize nounwind {
entry:
  %pw = alloca [1024 x i16], align 2
  %okp = icmp ne ptr %path_u8, null
  br i1 %okp, label %do_del, label %ret0
do_del:
  %len = call i32 @lml_str_len(ptr %path_u8)
  %w = call i32 @lml_utf8_to_utf16_buf(ptr %path_u8, i32 %len, ptr %pw, i32 1024)
  %r = call i32 @DeleteFileW(ptr %pw)
  %ok = icmp ne i32 %r, 0
  %res = zext i1 %ok to i32
  ret i32 %res
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_rename(ptr %src_u8, ptr %dst_u8) minsize optsize nounwind {
entry:
  %sw = alloca [1024 x i16], align 2
  %dw = alloca [1024 x i16], align 2
  %ok1 = icmp ne ptr %src_u8, null
  %ok2 = icmp ne ptr %dst_u8, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %do_mv, label %ret0
do_mv:
  %sl = call i32 @lml_str_len(ptr %src_u8)
  %dl = call i32 @lml_str_len(ptr %dst_u8)
  %w1 = call i32 @lml_utf8_to_utf16_buf(ptr %src_u8, i32 %sl, ptr %sw, i32 1024)
  %w2 = call i32 @lml_utf8_to_utf16_buf(ptr %dst_u8, i32 %dl, ptr %dw, i32 1024)
  %r = call i32 @MoveFileExW(ptr %sw, ptr %dw, i32 1) ; MOVEFILE_REPLACE_EXISTING
  %good = icmp ne i32 %r, 0
  %res = zext i1 %good to i32
  ret i32 %res
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_read_file(ptr %path_u8, ptr %out_buf, i32 %max_bytes, ptr %out_err) minsize optsize nounwind {
entry:
  %pw = alloca [1024 x i16], align 2
  %chunk = alloca [4096 x i8], align 1
  %rn = alloca i32, align 4
  call void @fs_store_err(ptr %out_err, i32 0)
  %ok1 = icmp ne ptr %path_u8, null
  %ok2 = icmp ne ptr %out_buf, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %do_open, label %fail_inval
fail_inval:
  call void @fs_store_err(ptr %out_err, i32 87) ; ERROR_INVALID_PARAMETER
  ret i32 0
do_open:
  %has_cap = icmp sgt i32 %max_bytes, 0
  %cap = select i1 %has_cap, i32 %max_bytes, i32 67108864
  %len = call i32 @lml_str_len(ptr %path_u8)
  %w = call i32 @lml_utf8_to_utf16_buf(ptr %path_u8, i32 %len, ptr %pw, i32 1024)
  %h = call ptr @CreateFileW(ptr %pw, i32 -2147483648, i32 1, ptr null, i32 3, i32 128, ptr null)
  %bad = icmp eq ptr %h, inttoptr (i64 -1 to ptr)
  br i1 %bad, label %fail_open, label %rloop
fail_open:
  %eo = call i32 @GetLastError()
  call void @fs_store_err(ptr %out_err, i32 %eo)
  ret i32 0
rloop:
  %total = phi i32 [ 0, %do_open ], [ %total_next, %rpush_ok ]
  store i32 0, ptr %rn, align 4
  %rok = call i32 @ReadFile(ptr %h, ptr %chunk, i32 4096, ptr %rn, ptr null)
  %is_ok = icmp ne i32 %rok, 0
  br i1 %is_ok, label %chk_n, label %fail_read
chk_n:
  %n = load i32, ptr %rn, align 4
  %eof = icmp eq i32 %n, 0
  br i1 %eof, label %ok_close, label %chk_cap
chk_cap:
  %rem = sub i32 %cap, %total
  %over = icmp sgt i32 %n, %rem
  br i1 %over, label %fail_big, label %do_push
do_push:
  %pb = call i32 @lml_buf_push_bytes(ptr %out_buf, ptr %chunk, i32 %n)
  %pb_ok = icmp ne i32 %pb, 0
  br i1 %pb_ok, label %rpush_ok, label %fail_oom
rpush_ok:
  %total_next = add i32 %total, %n
  br label %rloop
ok_close:
  %c1 = call i32 @CloseHandle(ptr %h)
  ret i32 1
fail_big:
  %c2 = call i32 @CloseHandle(ptr %h)
  call void @fs_store_err(ptr %out_err, i32 223) ; ERROR_FILE_TOO_LARGE
  ret i32 0
fail_oom:
  %c3 = call i32 @CloseHandle(ptr %h)
  call void @fs_store_err(ptr %out_err, i32 8) ; ERROR_NOT_ENOUGH_MEMORY
  ret i32 0
fail_read:
  %er = call i32 @GetLastError()
  %c4 = call i32 @CloseHandle(ptr %h)
  call void @fs_store_err(ptr %out_err, i32 %er)
  ret i32 0
}

define dso_local i32 @lml_fs_write_file_atomic(ptr %path_u8, ptr %data, i32 %len, i32 %mode, ptr %out_err) minsize optsize nounwind {
entry:
  %tmp = alloca [1040 x i8], align 1
  %tw = alloca [1040 x i16], align 2
  %dw = alloca [1024 x i16], align 2
  %wn = alloca i32, align 4
  call void @fs_store_err(ptr %out_err, i32 0)
  %okp = icmp ne ptr %path_u8, null
  %okl = icmp sge i32 %len, 0
  %ok = and i1 %okp, %okl
  br i1 %ok, label %prep, label %fail_inval
fail_inval:
  call void @fs_store_err(ptr %out_err, i32 87)
  ret i32 0
prep:
  %c1 = call i32 @lml_str_copy(ptr %tmp, i32 1040, ptr %path_u8)
  %c2 = call i32 @lml_str_append(ptr %tmp, i32 1040, ptr @s_fs_tmp_sfx)
  %tl = call i32 @lml_str_len(ptr %tmp)
  %w1 = call i32 @lml_utf8_to_utf16_buf(ptr %tmp, i32 %tl, ptr %tw, i32 1040)
  %h = call ptr @CreateFileW(ptr %tw, i32 1073741824, i32 0, ptr null, i32 2, i32 128, ptr null)
  %bad = icmp eq ptr %h, inttoptr (i64 -1 to ptr)
  br i1 %bad, label %fail_open, label %wloop
fail_open:
  %eo = call i32 @GetLastError()
  call void @fs_store_err(ptr %out_err, i32 %eo)
  ret i32 0
wloop:
  %off = phi i32 [ 0, %prep ], [ %off1, %w_adv ]
  %done = icmp sge i32 %off, %len
  br i1 %done, label %close_mv, label %do_wr
do_wr:
  %rem = sub i32 %len, %off
  %o64 = zext i32 %off to i64
  %dp = getelementptr i8, ptr %data, i64 %o64
  store i32 0, ptr %wn, align 4
  %wok = call i32 @WriteFile(ptr %h, ptr %dp, i32 %rem, ptr %wn, ptr null)
  %is_ok = icmp ne i32 %wok, 0
  br i1 %is_ok, label %w_adv, label %fail_wr
w_adv:
  %n = load i32, ptr %wn, align 4
  %prog = icmp sgt i32 %n, 0
  %off1 = add i32 %off, %n
  br i1 %prog, label %wloop, label %fail_wr
fail_wr:
  %ew = call i32 @GetLastError()
  %c_f = call i32 @CloseHandle(ptr %h)
  br label %del_fail
close_mv:
  %c_ok = call i32 @CloseHandle(ptr %h)
  %dl = call i32 @lml_str_len(ptr %path_u8)
  %w2 = call i32 @lml_utf8_to_utf16_buf(ptr %path_u8, i32 %dl, ptr %dw, i32 1024)
  %mv = call i32 @MoveFileExW(ptr %tw, ptr %dw, i32 1)
  %mok = icmp ne i32 %mv, 0
  br i1 %mok, label %ret1, label %fail_mv
fail_mv:
  %em = call i32 @GetLastError()
  br label %del_fail
del_fail:
  %saved = phi i32 [ %ew, %fail_wr ], [ %em, %fail_mv ]
  %dlf = call i32 @DeleteFileW(ptr %tw)
  call void @fs_store_err(ptr %out_err, i32 %saved)
  ret i32 0
ret1:
  ret i32 1
}

define dso_local i32 @lml_fs_get_env(ptr %name_u8, ptr %out_u8, i32 %cap) minsize optsize nounwind {
entry:
  %nw = alloca [128 x i16], align 2
  %vw = alloca [1024 x i16], align 2
  %ok1 = icmp ne ptr %name_u8, null
  %ok2 = icmp ne ptr %out_u8, null
  %ok3 = icmp sgt i32 %cap, 0
  %a1 = and i1 %ok1, %ok2
  %ok = and i1 %a1, %ok3
  br i1 %ok, label %do_get, label %ret0
do_get:
  store i8 0, ptr %out_u8, align 1
  %nl = call i32 @lml_str_len(ptr %name_u8)
  %w = call i32 @lml_utf8_to_utf16_buf(ptr %name_u8, i32 %nl, ptr %nw, i32 128)
  %n = call i32 @GetEnvironmentVariableW(ptr %nw, ptr %vw, i32 1024)
  %ok_n1 = icmp sgt i32 %n, 0
  %ok_n2 = icmp slt i32 %n, 1024
  %good = and i1 %ok_n1, %ok_n2
  br i1 %good, label %conv, label %ret0
conv:
  %u8 = call i32 @lml_utf16_to_utf8_buf(ptr %vw, i32 %n, ptr %out_u8, i32 %cap)
  ret i32 1
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_user_config_dir(ptr %out_u8, i32 %cap) minsize optsize nounwind {
entry:
  %a = call i32 @lml_fs_get_env(ptr @s_fs_env_appdata, ptr %out_u8, i32 %cap)
  %ha = icmp ne i32 %a, 0
  br i1 %ha, label %ret1, label %try_up
try_up:
  %u = call i32 @lml_fs_get_env(ptr @s_fs_env_userprof, ptr %out_u8, i32 %cap)
  ret i32 %u
ret1:
  ret i32 1
}

define dso_local i32 @lml_fs_user_runtime_dir(ptr %out_u8, i32 %cap) minsize optsize nounwind {
entry:
  %a = call i32 @lml_fs_get_env(ptr @s_fs_env_localapp, ptr %out_u8, i32 %cap)
  %ha = icmp ne i32 %a, 0
  br i1 %ha, label %ret1, label %try_tmp
try_tmp:
  %t = call i32 @lml_fs_get_env(ptr @s_fs_env_temp, ptr %out_u8, i32 %cap)
  ret i32 %t
ret1:
  ret i32 1
}

define dso_local i32 @lml_fs_exe_path(ptr %out_u8, i32 %cap) minsize optsize nounwind {
entry:
  %ew = alloca [1024 x i16], align 2
  %ok1 = icmp ne ptr %out_u8, null
  %ok2 = icmp sgt i32 %cap, 0
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %do_get, label %ret0
do_get:
  store i8 0, ptr %out_u8, align 1
  %n = call i32 @GetModuleFileNameW(ptr null, ptr %ew, i32 1024)
  %ok1n = icmp sgt i32 %n, 0
  %ok2n = icmp slt i32 %n, 1024
  %good = and i1 %ok1n, %ok2n
  br i1 %good, label %conv, label %ret0
conv:
  %u8 = call i32 @lml_utf16_to_utf8_buf(ptr %ew, i32 %n, ptr %out_u8, i32 %cap)
  ret i32 1
ret0:
  ret i32 0
}
