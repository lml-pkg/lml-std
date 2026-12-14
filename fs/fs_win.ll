; lml/fs (Windows backend) -- Zero-CRT filesystem, atomic file I/O, streaming FD I/O,
; environment variables, and standard user directories using Win32 kernel32.lib only.

%struct.LmlByteBuf = type { ptr, i32, i32 }

; lml/core imports
declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare void @lml_buf_init(ptr)
declare void @lml_buf_clear(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_u8(ptr, i8)
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare i32 @lml_buf_push_cstr(ptr, ptr)
declare i32 @lml_buf_push_u32_dec(ptr, i32)
declare i32 @lml_str_len(ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)
declare i32 @lml_str_append(ptr, i32, ptr)
declare ptr @lml_utf8_to_utf16_alloc(ptr, i32)
declare i32 @lml_utf16_to_utf8_buf(ptr, i32, ptr, i32)
declare ptr @lml_utf16_to_utf8_alloc(ptr, ptr)

; Win32 kernel32.lib imports
declare dllimport i32 @GetLastError()
declare dllimport i32 @GetCurrentProcessId()
declare dllimport i32 @GetFileAttributesW(ptr)
declare dllimport i32 @CreateDirectoryW(ptr, ptr)
declare dllimport i32 @DeleteFileW(ptr)
declare dllimport i32 @RemoveDirectoryW(ptr)
declare dllimport i32 @MoveFileExW(ptr, ptr, i32)
declare dllimport ptr @CreateFileW(ptr, i32, i32, ptr, i32, i32, ptr)
declare dllimport i32 @ReadFile(ptr, ptr, i32, ptr, ptr)
declare dllimport i32 @WriteFile(ptr, ptr, i32, ptr, ptr)
declare dllimport i32 @SetFilePointerEx(ptr, i64, ptr, i32)
declare dllimport i32 @CloseHandle(ptr)
declare dllimport i32 @GetEnvironmentVariableW(ptr, ptr, i32)
declare dllimport i32 @GetModuleFileNameW(ptr, ptr, i32)

@g_fs_tmp_seq = internal global i32 0, align 4

@s_fs_tmp_pfx = private unnamed_addr constant [6 x i8] c".tmp.\00", align 1
@s_fs_env_appdata = private unnamed_addr constant [8 x i8] c"APPDATA\00", align 1
@s_fs_env_userprof = private unnamed_addr constant [12 x i8] c"USERPROFILE\00", align 1
@s_fs_env_localapp = private unnamed_addr constant [13 x i8] c"LOCALAPPDATA\00", align 1
@s_fs_env_temp = private unnamed_addr constant [5 x i8] c"TEMP\00", align 1

define internal void @fs_store_err(ptr captures(address_is_null) %out_err, i32 %err) minsize optsize nounwind memory(argmem: write) {
entry:
  %has = icmp ne ptr %out_err, null
  br i1 %has, label %do_st, label %done
do_st:
  store i32 %err, ptr %out_err, align 4
  br label %done
done:
  ret void
}

define internal i64 @win_err_to_neg_errno(i32 %e) minsize optsize nounwind memory(none) {
entry:
  switch i32 %e, label %def [
    i32 2,   label %enoent ; ERROR_FILE_NOT_FOUND
    i32 3,   label %enoent ; ERROR_PATH_NOT_FOUND
    i32 5,   label %eacces ; ERROR_ACCESS_DENIED
    i32 32,  label %eacces ; ERROR_SHARING_VIOLATION
    i32 6,   label %ebadf  ; ERROR_INVALID_HANDLE
    i32 8,   label %enomem ; ERROR_NOT_ENOUGH_MEMORY
    i32 14,  label %enomem ; ERROR_OUTOFMEMORY
    i32 80,  label %eexist ; ERROR_FILE_EXISTS
    i32 183, label %eexist ; ERROR_ALREADY_EXISTS
    i32 87,  label %einval ; ERROR_INVALID_PARAMETER
    i32 109, label %epipe  ; ERROR_BROKEN_PIPE
    i32 112, label %enospc ; ERROR_DISK_FULL
    i32 206, label %enamet ; ERROR_FILENAME_EXCED_RANGE
  ]
enoent: ret i64 -2
eacces: ret i64 -13
ebadf:  ret i64 -9
enomem: ret i64 -12
eexist: ret i64 -17
einval: ret i64 -22
epipe:  ret i64 -32
enospc: ret i64 -28
enamet: ret i64 -36
def:    ret i64 -5 ; -EIO
}

define internal void @fs_norm_slashes(ptr captures(none) %buf) minsize optsize nounwind memory(argmem: readwrite) {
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
  %okp = icmp ne ptr %path_u8, null
  br i1 %okp, label %do_chk, label %ret0
do_chk:
  %pw = call ptr @lml_utf8_to_utf16_alloc(ptr %path_u8, i32 -1)
  %pnull = icmp eq ptr %pw, null
  br i1 %pnull, label %ret0, label %stat
stat:
  %attr = call i32 @GetFileAttributesW(ptr %pw)
  call void @lml_free(ptr %pw)
  %ok = icmp ne i32 %attr, -1
  %res = zext i1 %ok to i32
  ret i32 %res
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_is_dir(ptr %path_u8) minsize optsize nounwind {
entry:
  %okp = icmp ne ptr %path_u8, null
  br i1 %okp, label %do_chk, label %ret0
do_chk:
  %pw = call ptr @lml_utf8_to_utf16_alloc(ptr %path_u8, i32 -1)
  %pnull = icmp eq ptr %pw, null
  br i1 %pnull, label %ret0, label %stat
stat:
  %attr = call i32 @GetFileAttributesW(ptr %pw)
  call void @lml_free(ptr %pw)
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
  %stk = alloca [1024 x i8], align 1
  %okp = icmp ne ptr %dir_u8, null
  br i1 %okp, label %chk0, label %ret0
chk0:
  %c0 = load i8, ptr %dir_u8, align 1
  %nz = icmp ne i8 %c0, 0
  br i1 %nz, label %chk_alr, label %ret0
chk_alr:
  %ex = call i32 @lml_fs_is_dir(ptr %dir_u8)
  %alr = icmp ne i32 %ex, 0
  br i1 %alr, label %ret1, label %prep_buf
prep_buf:
  %len = call i32 @lml_str_len(ptr %dir_u8)
  %need_heap = icmp sge i32 %len, 1024
  br i1 %need_heap, label %alloc_buf, label %use_stk
use_stk:
  %n_stk = call i32 @lml_str_copy(ptr %stk, i32 1024, ptr %dir_u8)
  br label %walk
alloc_buf:
  %cap_h = add i32 %len, 1
  %cap64 = zext i32 %cap_h to i64
  %hbuf = call ptr @lml_alloc_zero(i64 %cap64)
  %hnull = icmp eq ptr %hbuf, null
  br i1 %hnull, label %ret0, label %copy_heap
copy_heap:
  %n_hp = call i32 @lml_str_copy(ptr %hbuf, i32 %cap_h, ptr %dir_u8)
  br label %walk
walk:
  %buf = phi ptr [ %stk, %use_stk ], [ %hbuf, %copy_heap ]
  %is_heap = phi i1 [ false, %use_stk ], [ true, %copy_heap ]
  call void @fs_norm_slashes(ptr %buf)
  ; Only skip index <= 2 when a drive prefix ("X:") is present.
  %ge2 = icmp sge i32 %len, 2
  br i1 %ge2, label %chk_drive, label %set_min
chk_drive:
  %p1 = getelementptr i8, ptr %buf, i64 1
  %c1 = load i8, ptr %p1, align 1
  %is_colon = icmp eq i8 %c1, 58 ; ':'
  br label %set_min
set_min:
  %has_drive = phi i1 [ false, %walk ], [ %is_colon, %chk_drive ]
  %start_i = select i1 %has_drive, i32 3, i32 1
  br label %loop
loop:
  %i = phi i32 [ %start_i, %set_min ], [ %i1, %next ]
  %end = icmp sgt i32 %i, %len
  br i1 %end, label %chk_final, label %inspect
inspect:
  %i64 = zext i32 %i to i64
  %cp = getelementptr i8, ptr %buf, i64 %i64
  %c = load i8, ptr %cp, align 1
  %is_sep = icmp eq i8 %c, 92 ; '\'
  %is_end = icmp eq i8 %c, 0
  %at_b = or i1 %is_sep, %is_end
  br i1 %at_b, label %do_mk, label %next
do_mk:
  store i8 0, ptr %cp, align 1
  %pw = call ptr @lml_utf8_to_utf16_alloc(ptr %buf, i32 %i)
  %pw_ok = icmp ne ptr %pw, null
  br i1 %pw_ok, label %call_mk, label %restore_c
call_mk:
  %mk = call i32 @CreateDirectoryW(ptr %pw, ptr null)
  call void @lml_free(ptr %pw)
  br label %restore_c
restore_c:
  store i8 %c, ptr %cp, align 1
  br label %next
next:
  %i1 = add i32 %i, 1
  br label %loop
chk_final:
  %ok = call i32 @lml_fs_is_dir(ptr %buf)
  br i1 %is_heap, label %free_ret, label %done_fin
free_ret:
  call void @lml_free(ptr %buf)
  br label %done_fin
done_fin:
  ret i32 %ok
ret1:
  ret i32 1
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_remove(ptr %path_u8) minsize optsize nounwind {
entry:
  %okp = icmp ne ptr %path_u8, null
  br i1 %okp, label %do_del, label %ret0
do_del:
  %pw = call ptr @lml_utf8_to_utf16_alloc(ptr %path_u8, i32 -1)
  %pnull = icmp eq ptr %pw, null
  br i1 %pnull, label %ret0, label %del
del:
  %r = call i32 @DeleteFileW(ptr %pw)
  %ok = icmp ne i32 %r, 0
  br i1 %ok, label %free_ret1, label %try_rmdir
try_rmdir:
  %r2 = call i32 @RemoveDirectoryW(ptr %pw)
  call void @lml_free(ptr %pw)
  %ok2 = icmp ne i32 %r2, 0
  %res2 = zext i1 %ok2 to i32
  ret i32 %res2
free_ret1:
  call void @lml_free(ptr %pw)
  ret i32 1
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_rename(ptr %src_u8, ptr %dst_u8) minsize optsize nounwind {
entry:
  %ok1 = icmp ne ptr %src_u8, null
  %ok2 = icmp ne ptr %dst_u8, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %do_mv, label %ret0
do_mv:
  %sw = call ptr @lml_utf8_to_utf16_alloc(ptr %src_u8, i32 -1)
  %snull = icmp eq ptr %sw, null
  br i1 %snull, label %ret0, label %mk_dw
mk_dw:
  %dw = call ptr @lml_utf8_to_utf16_alloc(ptr %dst_u8, i32 -1)
  %dnull = icmp eq ptr %dw, null
  br i1 %dnull, label %free_sw_fail, label %mv
mv:
  %r = call i32 @MoveFileExW(ptr %sw, ptr %dw, i32 1) ; MOVEFILE_REPLACE_EXISTING
  call void @lml_free(ptr %dw)
  call void @lml_free(ptr %sw)
  %good = icmp ne i32 %r, 0
  %res = zext i1 %good to i32
  ret i32 %res
free_sw_fail:
  call void @lml_free(ptr %sw)
  br label %ret0
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_read_file(ptr %path_u8, ptr %out_buf, i32 %max_bytes, ptr captures(address_is_null) %out_err) minsize optsize nounwind {
entry:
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
  %pw = call ptr @lml_utf8_to_utf16_alloc(ptr %path_u8, i32 -1)
  %pnull = icmp eq ptr %pw, null
  br i1 %pnull, label %fail_oom_pre, label %open_h
fail_oom_pre:
  call void @fs_store_err(ptr %out_err, i32 8) ; ERROR_NOT_ENOUGH_MEMORY
  ret i32 0
open_h:
  %h = call ptr @CreateFileW(ptr %pw, i32 -2147483648, i32 7, ptr null, i32 3, i32 128, ptr null)
  call void @lml_free(ptr %pw)
  %bad = icmp eq ptr %h, inttoptr (i64 -1 to ptr)
  br i1 %bad, label %fail_open, label %rloop
fail_open:
  %eo = call i32 @GetLastError()
  call void @fs_store_err(ptr %out_err, i32 %eo)
  ret i32 0
rloop:
  %total = phi i32 [ 0, %open_h ], [ %total_next, %rpush_ok ]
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

define dso_local i32 @lml_fs_write_file_atomic(ptr %path_u8, ptr %data, i32 %len, i32 %mode, ptr captures(address_is_null) %out_err) minsize optsize nounwind {
entry:
  %tbuf = alloca %struct.LmlByteBuf, align 8
  %wn = alloca i32, align 4
  call void @fs_store_err(ptr %out_err, i32 0)
  %okp = icmp ne ptr %path_u8, null
  %okl = icmp sge i32 %len, 0
  %need_d = icmp sgt i32 %len, 0
  %bad_d0 = icmp eq ptr %data, null
  %bad_d = and i1 %need_d, %bad_d0
  %ok_d = xor i1 %bad_d, true
  %ok0 = and i1 %okp, %okl
  %ok = and i1 %ok0, %ok_d
  br i1 %ok, label %chk_nonempty, label %fail_inval
chk_nonempty:
  %p0c = load i8, ptr %path_u8, align 1
  %has_p = icmp ne i8 %p0c, 0
  br i1 %has_p, label %prep, label %fail_inval
fail_inval:
  call void @fs_store_err(ptr %out_err, i32 87) ; ERROR_INVALID_PARAMETER
  ret i32 0
prep:
  %dw = call ptr @lml_utf8_to_utf16_alloc(ptr %path_u8, i32 -1)
  %dwn = icmp eq ptr %dw, null
  br i1 %dwn, label %fail_oom_dw, label %prep_tmp
fail_oom_dw:
  call void @fs_store_err(ptr %out_err, i32 8)
  ret i32 0
prep_tmp:
  %pid = call i32 @GetCurrentProcessId()
  call void @lml_buf_init(ptr %tbuf)
  %tbp = getelementptr %struct.LmlByteBuf, ptr %tbuf, i64 0, i32 0
  br label %open_try
open_try:
  %attempt = phi i32 [ 0, %prep_tmp ], [ %att_next, %open_eexist ]
  call void @lml_buf_clear(ptr %tbuf)
  %seq = atomicrmw add ptr @g_fs_tmp_seq, i32 1 monotonic, align 4
  %b1 = call i32 @lml_buf_push_cstr(ptr %tbuf, ptr %path_u8)
  %b2 = call i32 @lml_buf_push_cstr(ptr %tbuf, ptr @s_fs_tmp_pfx)
  %b3 = call i32 @lml_buf_push_u32_dec(ptr %tbuf, i32 %pid)
  %b4 = call i32 @lml_buf_push_u8(ptr %tbuf, i8 46)
  %b5 = call i32 @lml_buf_push_u32_dec(ptr %tbuf, i32 %seq)
  %ba = and i32 %b1, %b2
  %bb = and i32 %b3, %b4
  %bc = and i32 %ba, %bb
  %bok = and i32 %bc, %b5
  %b_ok = icmp ne i32 %bok, 0
  br i1 %b_ok, label %mk_tw, label %fail_oom_open
mk_tw:
  %tmp = load ptr, ptr %tbp, align 8
  %tw = call ptr @lml_utf8_to_utf16_alloc(ptr %tmp, i32 -1)
  %twn = icmp eq ptr %tw, null
  br i1 %twn, label %fail_oom_open, label %do_create
fail_oom_open:
  call void @lml_buf_free(ptr %tbuf)
  call void @lml_free(ptr %dw)
  call void @fs_store_err(ptr %out_err, i32 8)
  ret i32 0
do_create:
  ; GENERIC_WRITE(0x40000000), share=0, CREATE_NEW(1),
  ; FILE_ATTRIBUTE_NORMAL(128)|FILE_FLAG_OPEN_REPARSE_POINT(0x200000) = 2097280
  %h = call ptr @CreateFileW(ptr %tw, i32 1073741824, i32 0, ptr null, i32 1, i32 2097280, ptr null)
  %bad = icmp eq ptr %h, inttoptr (i64 -1 to ptr)
  br i1 %bad, label %open_err, label %wloop
open_err:
  %eo = call i32 @GetLastError()
  call void @lml_free(ptr %tw)
  %is_ex1 = icmp eq i32 %eo, 80  ; ERROR_FILE_EXISTS
  %is_ex2 = icmp eq i32 %eo, 183 ; ERROR_ALREADY_EXISTS
  %is_ex = or i1 %is_ex1, %is_ex2
  %can_retry = icmp slt i32 %attempt, 63
  %do_retry = and i1 %is_ex, %can_retry
  br i1 %do_retry, label %open_eexist, label %fail_open
open_eexist:
  %att_next = add i32 %attempt, 1
  br label %open_try
fail_open:
  call void @lml_buf_free(ptr %tbuf)
  call void @lml_free(ptr %dw)
  call void @fs_store_err(ptr %out_err, i32 %eo)
  ret i32 0
wloop:
  %off = phi i32 [ 0, %do_create ], [ %off1, %w_adv ]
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
  br i1 %prog, label %wloop, label %fail_w0
fail_w0:
  %c_f0 = call i32 @CloseHandle(ptr %h)
  br label %del_fail
fail_wr:
  %ew = call i32 @GetLastError()
  %c_f = call i32 @CloseHandle(ptr %h)
  br label %del_fail
close_mv:
  %c_ok = call i32 @CloseHandle(ptr %h)
  %c_good = icmp ne i32 %c_ok, 0
  br i1 %c_good, label %do_mv, label %fail_close
fail_close:
  %ec = call i32 @GetLastError()
  br label %del_fail
do_mv:
  %mv = call i32 @MoveFileExW(ptr %tw, ptr %dw, i32 1)
  %mok = icmp ne i32 %mv, 0
  br i1 %mok, label %ret1, label %fail_mv
fail_mv:
  %em = call i32 @GetLastError()
  br label %del_fail
del_fail:
  %saved = phi i32 [ 112, %fail_w0 ], [ %ew, %fail_wr ], [ %ec, %fail_close ], [ %em, %fail_mv ]
  %dlf = call i32 @DeleteFileW(ptr %tw)
  call void @lml_free(ptr %tw)
  call void @lml_free(ptr %dw)
  call void @lml_buf_free(ptr %tbuf)
  call void @fs_store_err(ptr %out_err, i32 %saved)
  ret i32 0
ret1:
  call void @lml_free(ptr %tw)
  call void @lml_free(ptr %dw)
  call void @lml_buf_free(ptr %tbuf)
  ret i32 1
}

define dso_local i32 @lml_fs_get_env(ptr %name_u8, ptr %out_u8, i32 %cap) minsize optsize nounwind {
entry:
  %vw_stk = alloca [1024 x i16], align 2
  %ok1 = icmp ne ptr %name_u8, null
  %ok2 = icmp ne ptr %out_u8, null
  %ok3 = icmp sgt i32 %cap, 0
  %a1 = and i1 %ok1, %ok2
  %ok = and i1 %a1, %ok3
  br i1 %ok, label %do_get, label %ret0
do_get:
  store i8 0, ptr %out_u8, align 1
  %nw = call ptr @lml_utf8_to_utf16_alloc(ptr %name_u8, i32 -1)
  %nwn = icmp eq ptr %nw, null
  br i1 %nwn, label %ret0, label %try_stk
try_stk:
  %n = call i32 @GetEnvironmentVariableW(ptr %nw, ptr %vw_stk, i32 1024)
  %is_z = icmp eq i32 %n, 0
  br i1 %is_z, label %free_nw_fail, label %chk_fit
chk_fit:
  %fits = icmp ult i32 %n, 1024
  br i1 %fits, label %conv_stk, label %try_heap
conv_stk:
  %u8_s = call i32 @lml_utf16_to_utf8_buf(ptr %vw_stk, i32 %n, ptr %out_u8, i32 %cap)
  call void @lml_free(ptr %nw)
  ret i32 1
try_heap:
  ; n is required UTF-16 unit count including NUL terminator
  %n64 = zext i32 %n to i64
  %bytes = shl i64 %n64, 1
  %vw_hp = call ptr @lml_alloc_zero(i64 %bytes)
  %hnull = icmp eq ptr %vw_hp, null
  br i1 %hnull, label %free_nw_fail, label %get_heap
get_heap:
  %n2 = call i32 @GetEnvironmentVariableW(ptr %nw, ptr %vw_hp, i32 %n)
  %ok_n2a = icmp ugt i32 %n2, 0
  %ok_n2b = icmp ult i32 %n2, %n
  %ok_n2 = and i1 %ok_n2a, %ok_n2b
  br i1 %ok_n2, label %conv_heap, label %free_both_fail
conv_heap:
  %u8_h = call i32 @lml_utf16_to_utf8_buf(ptr %vw_hp, i32 %n2, ptr %out_u8, i32 %cap)
  call void @lml_free(ptr %vw_hp)
  call void @lml_free(ptr %nw)
  ret i32 1
free_both_fail:
  call void @lml_free(ptr %vw_hp)
  br label %free_nw_fail
free_nw_fail:
  call void @lml_free(ptr %nw)
  br label %ret0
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
  %need_p = alloca i32, align 4
  %ok1 = icmp ne ptr %out_u8, null
  %ok2 = icmp sgt i32 %cap, 1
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
  %n64 = zext i32 %n to i64
  %term_p = getelementptr [1024 x i16], ptr %ew, i64 0, i64 %n64
  store i16 0, ptr %term_p, align 2
  store i32 0, ptr %need_p, align 4
  %u8_s = call ptr @lml_utf16_to_utf8_alloc(ptr %ew, ptr %need_p)
  %u8_null = icmp eq ptr %u8_s, null
  br i1 %u8_null, label %ret0, label %chk_fit
chk_fit:
  %need = load i32, ptr %need_p, align 4
  %pos = icmp sgt i32 %need, 0
  %fits = icmp slt i32 %need, %cap
  %fit_ok = and i1 %pos, %fits
  br i1 %fit_ok, label %do_copy, label %free_ret0
do_copy:
  %copied = call i32 @lml_str_copy(ptr %out_u8, i32 %cap, ptr %u8_s)
  call void @lml_free(ptr %u8_s)
  ret i32 1
free_ret0:
  call void @lml_free(ptr %u8_s)
  store i8 0, ptr %out_u8, align 1
  ret i32 0
ret0:
  ret i32 0
}

; ============================================================================
; Streaming file descriptor I/O (Windows x64 & arm64, parity with Linux/macOS)
; flags: 0=read-only, 1=write|create|trunc, 2=rw|create, 3=append|create
; Returns Win32 HANDLE cast to positive i64 >= 0 on success, or negative -errno.
; ============================================================================

define dso_local i64 @lml_fs_open(ptr %path, i32 %flags, i32 %mode) nounwind {
entry:
  %null_p = icmp eq ptr %path, null
  %bad_f = icmp ugt i32 %flags, 3
  %bad = or i1 %null_p, %bad_f
  br i1 %bad, label %bad_arg, label %conv_path
bad_arg:
  ret i64 -22 ; -EINVAL
conv_path:
  %pw = call ptr @lml_utf8_to_utf16_alloc(ptr %path, i32 -1)
  %pnull = icmp eq ptr %pw, null
  br i1 %pnull, label %ret_oom, label %sel_flags
ret_oom:
  ret i64 -12 ; -ENOMEM
sel_flags:
  %is_w = icmp eq i32 %flags, 1
  %is_rw = icmp eq i32 %flags, 2
  %is_ap = icmp eq i32 %flags, 3
  ; Access: 0=GENERIC_READ(0x80000000), 1=GENERIC_WRITE(0x40000000),
  ;         2=GENERIC_READ|GENERIC_WRITE(0xC0000000), 3=FILE_APPEND_DATA(4)
  %a0 = select i1 %is_w, i32 1073741824, i32 -2147483648
  %a1 = select i1 %is_rw, i32 -1073741824, i32 %a0
  %access = select i1 %is_ap, i32 4, i32 %a1
  ; Share: 0=FILE_SHARE_READ|WRITE|DELETE(7), 1..3=FILE_SHARE_READ|WRITE(3)
  %is_r = icmp eq i32 %flags, 0
  %share = select i1 %is_r, i32 7, i32 3
  ; Disposition: 0=OPEN_EXISTING(3), 1=CREATE_ALWAYS(2), 2..3=OPEN_ALWAYS(4)
  %d0 = select i1 %is_w, i32 2, i32 3
  %rw_or_ap = or i1 %is_rw, %is_ap
  %disp = select i1 %rw_or_ap, i32 4, i32 %d0
  ; lpSecurityAttributes = null => non-inheritable handle (O_CLOEXEC equivalent)
  %h = call ptr @CreateFileW(ptr %pw, i32 %access, i32 %share, ptr null, i32 %disp, i32 128, ptr null)
  call void @lml_free(ptr %pw)
  %inv1 = icmp eq ptr %h, inttoptr (i64 -1 to ptr)
  %inv2 = icmp eq ptr %h, null
  %inv = or i1 %inv1, %inv2
  br i1 %inv, label %ret_err, label %ret_ok
ret_err:
  %we = call i32 @GetLastError()
  %ne = call i64 @win_err_to_neg_errno(i32 %we)
  ret i64 %ne
ret_ok:
  %hi = ptrtoint ptr %h to i64
  ret i64 %hi
}

define dso_local i64 @lml_fs_read(i64 %fd, ptr %buf, i64 %len) nounwind {
entry:
  %rn = alloca i32, align 4
  %bad_fd = icmp sle i64 %fd, 0
  %bad_buf = icmp eq ptr %buf, null
  %bad_len = icmp slt i64 %len, 0
  %b0 = or i1 %bad_fd, %bad_buf
  %b1 = or i1 %b0, %bad_len
  br i1 %b1, label %bad_arg, label %chk_zero
bad_arg:
  ret i64 -22 ; -EINVAL
chk_zero:
  %is_z = icmp eq i64 %len, 0
  br i1 %is_z, label %ret_z, label %do_rd
ret_z:
  ret i64 0
do_rd:
  %h = inttoptr i64 %fd to ptr
  %big = icmp sgt i64 %len, 1073741824
  %chunk64 = select i1 %big, i64 1073741824, i64 %len
  %chunk32 = trunc i64 %chunk64 to i32
  store i32 0, ptr %rn, align 4
  %ok = call i32 @ReadFile(ptr %h, ptr %buf, i32 %chunk32, ptr %rn, ptr null)
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %ret_n, label %chk_err
ret_n:
  %n = load i32, ptr %rn, align 4
  %n64 = zext i32 %n to i64
  ret i64 %n64
chk_err:
  %we = call i32 @GetLastError()
  ; ERROR_BROKEN_PIPE (109) on pipe read represents clean EOF
  %is_eof = icmp eq i32 %we, 109
  br i1 %is_eof, label %ret_z, label %ret_err
ret_err:
  %ne = call i64 @win_err_to_neg_errno(i32 %we)
  ret i64 %ne
}

define dso_local i64 @lml_fs_write(i64 %fd, ptr %buf, i64 %len) nounwind {
entry:
  %wn = alloca i32, align 4
  %bad_fd = icmp sle i64 %fd, 0
  %bad_buf = icmp eq ptr %buf, null
  %bad_len = icmp slt i64 %len, 0
  %b0 = or i1 %bad_fd, %bad_buf
  %b1 = or i1 %b0, %bad_len
  br i1 %b1, label %bad_arg, label %prep
bad_arg:
  ret i64 -22 ; -EINVAL
prep:
  %h = inttoptr i64 %fd to ptr
  br label %loop
loop:
  %off = phi i64 [ 0, %prep ], [ %off_n, %adv ]
  %done = icmp sge i64 %off, %len
  br i1 %done, label %ret_ok, label %do_wr
do_wr:
  %p = getelementptr i8, ptr %buf, i64 %off
  %rem = sub i64 %len, %off
  %big = icmp sgt i64 %rem, 1073741824
  %chunk64 = select i1 %big, i64 1073741824, i64 %rem
  %chunk32 = trunc i64 %chunk64 to i32
  store i32 0, ptr %wn, align 4
  %ok = call i32 @WriteFile(ptr %h, ptr %p, i32 %chunk32, ptr %wn, ptr null)
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %chk_n, label %ret_err
chk_n:
  %n = load i32, ptr %wn, align 4
  %is_z = icmp eq i32 %n, 0
  br i1 %is_z, label %ret_zero_wr, label %adv
ret_zero_wr:
  %has_prog = icmp sgt i64 %off, 0
  %zres = select i1 %has_prog, i64 %off, i64 -5 ; partial progress or -EIO
  ret i64 %zres
adv:
  %n64 = zext i32 %n to i64
  %off_n = add i64 %off, %n64
  br label %loop
ret_ok:
  ret i64 %len
ret_err:
  %we = call i32 @GetLastError()
  %ne = call i64 @win_err_to_neg_errno(i32 %we)
  ret i64 %ne
}

define dso_local i64 @lml_fs_seek(i64 %fd, i64 %offset, i32 %whence) nounwind {
entry:
  %new_pos = alloca i64, align 8
  %bad_fd = icmp sle i64 %fd, 0
  br i1 %bad_fd, label %bad_fd_ret, label %chk_whence
bad_fd_ret:
  ret i64 -9 ; -EBADF
chk_whence:
  %bad_w = icmp ugt i32 %whence, 2
  br i1 %bad_w, label %bad_w_ret, label %do_seek
bad_w_ret:
  ret i64 -22 ; -EINVAL
do_seek:
  %h = inttoptr i64 %fd to ptr
  store i64 0, ptr %new_pos, align 8
  ; FILE_BEGIN=0, FILE_CURRENT=1, FILE_END=2 match SEEK_SET/CUR/END
  %ok = call i32 @SetFilePointerEx(ptr %h, i64 %offset, ptr %new_pos, i32 %whence)
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %ret_pos, label %ret_err
ret_pos:
  %pos = load i64, ptr %new_pos, align 8
  ret i64 %pos
ret_err:
  %we = call i32 @GetLastError()
  %ne = call i64 @win_err_to_neg_errno(i32 %we)
  ret i64 %ne
}

define dso_local i32 @lml_fs_close(i64 %fd) nounwind {
entry:
  %bad = icmp sle i64 %fd, 0
  br i1 %bad, label %ret_bad, label %do_cl
ret_bad:
  ret i32 -9 ; -EBADF
do_cl:
  %h = inttoptr i64 %fd to ptr
  %ok = call i32 @CloseHandle(ptr %h)
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %ret0, label %ret_err
ret_err:
  %we = call i32 @GetLastError()
  %ne = call i64 @win_err_to_neg_errno(i32 %we)
  %ne32 = trunc i64 %ne to i32
  ret i32 %ne32
ret0:
  ret i32 0
}
