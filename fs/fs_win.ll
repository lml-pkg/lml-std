; lml/fs (Windows backend) -- Zero-CRT filesystem, atomic file I/O, streaming FD I/O,
; environment variables, and standard user directories using Win32 kernel32.lib only.

%struct.LmlFileInfo = type { i32, i32, i64, i64 }
%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlByteBuf64 = type { ptr, i64, i64 }

; lml/core imports
declare ptr @lml_alloc(i64)
declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare void @lml_buf_init(ptr)
declare void @lml_buf_clear(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_reserve_additional(ptr, i32)
declare i32 @lml_buf_push_u8(ptr, i8)
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare i32 @lml_buf_push_cstr(ptr, ptr)
declare i32 @lml_buf_push_u32_dec(ptr, i32)
declare void @lml_buf64_init(ptr)
declare void @lml_buf64_free(ptr)
declare i32 @lml_buf64_push_u8(ptr, i8)
declare i32 @lml_buf64_reserve_additional(ptr, i64)
declare i32 @lml_str_len(ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)
declare ptr @lml_utf8_to_utf16_alloc(ptr, i32)
declare i32 @lml_utf16_to_utf8_buf(ptr, i32, ptr, i32)

; Win32 kernel32.lib imports
declare dllimport i32 @GetLastError()
declare dllimport i32 @GetCurrentProcessId()
declare dllimport i32 @GetFileAttributesW(ptr)
declare dllimport i32 @CreateDirectoryW(ptr, ptr)
declare dllimport i32 @DeleteFileW(ptr)
declare dllimport i32 @RemoveDirectoryW(ptr)
declare dllimport i32 @MoveFileExW(ptr, ptr, i32)
declare dllimport ptr @CreateFileW(ptr, i32, i32, ptr, i32, i32, ptr)
declare dllimport i32 @GetFileType(ptr)
declare dllimport i32 @GetFileInformationByHandle(ptr, ptr)
declare dllimport i32 @MultiByteToWideChar(i32, i32, ptr, i32, ptr, i32)
declare dllimport i32 @GetFileSizeEx(ptr, ptr)
declare dllimport i32 @ReadFile(ptr, ptr, i32, ptr, ptr)
declare dllimport i32 @WriteFile(ptr, ptr, i32, ptr, ptr)
declare dllimport i32 @SetFilePointerEx(ptr, i64, ptr, i32)
declare dllimport i32 @CloseHandle(ptr)
declare dllimport ptr @FindFirstFileW(ptr, ptr)
declare dllimport i32 @FindNextFileW(ptr, ptr)
declare dllimport i32 @FindClose(ptr)

declare dllimport i32 @GetFullPathNameW(ptr, i32, ptr, ptr)
declare void @llvm.memmove.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare i32 @lml_wstr_len(ptr)

@win_drive_prefix = private constant [4 x i16] [i16 92, i16 92, i16 63, i16 92]
@win_unc_prefix = private constant [8 x i16] [i16 92, i16 92, i16 63, i16 92, i16 85, i16 78, i16 67, i16 92]

; Expand only at the Win32 file boundary, not in logical paths, cache keys or
; command lines. The explicit namespace requires absolute, normalized paths.
; Both counts include NUL. Existing verbatim or device namespaces stay intact.
define hidden i32 @lml_win_expand_path(ptr %wide, i32 %units, ptr %out, i32 %cap) nounwind {
entry:
  %count = call i32 @fs_expand_path(ptr %wide, i32 %units, ptr %out, i32 %cap, ptr null)
  ret i32 %count
}

; Keep the driver's length-or-zero interface. File APIs additionally need
; the failure code before any temporary buffer is released.
define internal i32 @fs_expand_path(ptr %wide, i32 %units, ptr %out, i32 %cap, ptr captures(address_is_null) %out_err) nounwind {
entry:
  %enough = icmp sge i32 %units, 4
  br i1 %enough, label %prefix, label %invalid
prefix:
  %head = load i64, ptr %wide, align 2
  %literal = load i64, ptr @win_drive_prefix, align 2
  %verbatim = icmp eq i64 %head, %literal
  %device_head = xor i64 %literal, 73014444032 ; '?' -> '.' at UTF-16 index 2
  %device = icmp eq i64 %head, %device_head
  %as_is = or i1 %verbatim, %device
  br i1 %as_is, label %check_copy, label %capacity
check_copy:
  %fits = icmp sle i32 %units, %cap
  br i1 %fits, label %copy, label %too_long
copy:
  %len = zext i32 %units to i64
  %bytes = shl i64 %len, 1
  call void @llvm.memmove.p0.p0.i64(ptr %out, ptr %wide, i64 %bytes, i1 false)
  ret i32 %units
capacity:
  ; The shortest expanded drive root takes four prefix units, C:\ and NUL.
  %room = icmp sge i32 %cap, 8
  br i1 %room, label %normalize, label %too_long
normalize:
  ; Normalize directly into the final drive position. The normalized path
  ; determines whether we need the longer UNC prefix.
  %space = sub i32 %cap, 4
  %dst = getelementptr i16, ptr %out, i64 4
  %n = call i32 @GetFullPathNameW(ptr %wide, i32 %space, ptr %dst, ptr null)
  %zero = icmp eq i32 %n, 0
  br i1 %zero, label %os_error, label %check_size
check_size:
  %within = icmp ult i32 %n, %space
  br i1 %within, label %check_name, label %too_long
check_name:
  %full = icmp uge i32 %n, 3
  br i1 %full, label %kind, label %invalid
kind:
  %first = load i32, ptr %dst, align 2
  %unc = icmp eq i32 %first, 6029404 ; two backslashes
  br i1 %unc, label %network, label %drive
network:
  ; Replacing two separators with eight prefix units costs two more slots.
  %unc_space = sub i32 %space, 2
  %unc_fits = icmp ult i32 %n, %unc_space
  br i1 %unc_fits, label %shift, label %too_long
shift:
  ; Move the tail (n - 2 units plus NUL) before overwriting the prefix.
  %src = getelementptr i16, ptr %dst, i64 2
  %body = getelementptr i16, ptr %out, i64 8
  %with_nul = sub i32 %n, 1
  %size = zext i32 %with_nul to i64
  %count = shl i64 %size, 1
  call void @llvm.memmove.p0.p0.i64(ptr %body, ptr %src, i64 %count, i1 false)
  call void @llvm.memmove.p0.p0.i64(ptr %out, ptr @win_unc_prefix, i64 16, i1 false)
  %unc_units = add i32 %n, 7
  ret i32 %unc_units
drive:
  %after = getelementptr i16, ptr %dst, i64 1
  %slash = load i32, ptr %after, align 2
  %abs = icmp eq i32 %slash, 6029370 ; colon and backslash
  br i1 %abs, label %local, label %invalid
local:
  store i64 %literal, ptr %out, align 2
  %drive_units = add i32 %n, 5
  ret i32 %drive_units
os_error:
  %error = call i32 @GetLastError()
  %known = icmp ne i32 %error, 0
  br i1 %known, label %fail, label %invalid
invalid:
  br label %fail
too_long:
  br label %fail
fail:
  ; ERROR_INVALID_NAME or ERROR_FILENAME_EXCED_RANGE for local checks.
  %code = phi i32 [ %error, %os_error ], [ 123, %invalid ], [ 206, %too_long ]
  call void @fs_store_err(ptr %out_err, i32 %code)
  ret i32 0
}

; Reserve space for the absolute path only on the uncommon long path branch.
define internal ptr @fs_path_wide(ptr %path, i32 %len, ptr captures(address_is_null) %out_err) nounwind {
entry:
  %wide = call ptr @lml_utf8_to_utf16_alloc(ptr %path, i32 %len)
  %valid = icmp ne ptr %wide, null
  br i1 %valid, label %measure, label %oom
measure:
  %n = call i32 @lml_wstr_len(ptr %wide)
  %long = icmp uge i32 %n, 240
  br i1 %long, label %alloc, label %done
alloc:
  ; The UTF-16 length bounds the normalized absolute drive/UNC form
  ; plus its prefix. Relative names can grow by the working directory.
  %first = load i16, ptr %wide, align 2
  %slash = icmp eq i16 %first, 92
  %second = getelementptr i16, ptr %wide, i64 1
  %pair = load i32, ptr %second, align 2
  %drive = icmp eq i32 %pair, 6029370
  %next = load i16, ptr %second, align 2
  %slash2 = icmp eq i16 %next, 92
  %unc = and i1 %slash, %slash2
  %absolute = or i1 %drive, %unc
  %bound = add i32 %n, 8
  %small = icmp ult i32 %bound, 32768
  %sized = and i1 %absolute, %small
  %cap = select i1 %sized, i32 %bound, i32 32768
  %words = zext i32 %cap to i64
  %bytes = shl i64 %words, 1
  %out = call ptr @lml_alloc(i64 %bytes)
  %ok = icmp ne ptr %out, null
  br i1 %ok, label %convert, label %oom
oom:
  call void @fs_store_err(ptr %out_err, i32 8) ; ERROR_NOT_ENOUGH_MEMORY
  br label %free
convert:
  %units = add i32 %n, 1
  %used = call i32 @fs_expand_path(ptr %wide, i32 %units, ptr %out, i32 %cap, ptr %out_err)
  %valid_out = icmp ne i32 %used, 0
  br i1 %valid_out, label %free, label %fail
fail:
  call void @lml_free(ptr %out)
  br label %free
free:
  %result = phi ptr [ null, %oom ], [ %out, %convert ], [ null, %fail ]
  call void @lml_free(ptr %wide)
  ret ptr %result
done:
  ret ptr %wide
}

@g_fs_tmp_seq = internal global i32 0, align 4

@s_fs_tmp_pfx = private unnamed_addr constant [6 x i8] c".tmp.\00", align 1
@s_fs_env_appdata = private unnamed_addr constant [8 x i8] c"APPDATA\00", align 1
@s_fs_env_userprof = private unnamed_addr constant [12 x i8] c"USERPROFILE\00", align 1
@s_fs_env_localapp = private unnamed_addr constant [13 x i8] c"LOCALAPPDATA\00", align 1
@s_fs_env_temp = private unnamed_addr constant [5 x i8] c"TEMP\00", align 1

define internal void @fs_store_err(ptr captures(address_is_null) %out_err, i32 %err) nounwind memory(argmem: write) {
entry:
  %has = icmp ne ptr %out_err, null
  br i1 %has, label %do_st, label %done
do_st:
  store i32 %err, ptr %out_err, align 4
  br label %done
done:
  ret void
}

define internal i64 @win_err_to_neg_errno(i32 %e) nounwind memory(none) {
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
    i32 123, label %einval ; ERROR_INVALID_NAME
    i32 131, label %einval ; ERROR_NEGATIVE_SEEK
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

define internal void @fs_norm_slashes(ptr captures(none) %buf) nounwind memory(argmem: readwrite) {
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

; API: Return 1 if the UTF-8 path exists, 0 otherwise. Not an atomic precondition for a later open.
define dso_local i32 @lml_fs_exists(ptr %path_u8) nounwind {
entry:
  %okp = icmp ne ptr %path_u8, null
  br i1 %okp, label %do_chk, label %ret0
do_chk:
  %pw = call ptr @fs_path_wide(ptr %path_u8, i32 -1, ptr null)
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

define internal i32 @fs_is_kind(ptr %path_u8, i1 %directory) nounwind {
entry:
  %okp = icmp ne ptr %path_u8, null
  br i1 %okp, label %do_chk, label %ret0
do_chk:
  %pw = call ptr @fs_path_wide(ptr %path_u8, i32 -1, ptr null)
  %pnull = icmp eq ptr %pw, null
  br i1 %pnull, label %ret0, label %stat
stat:
  %attr = call i32 @GetFileAttributesW(ptr %pw)
  call void @lml_free(ptr %pw)
  %ok1 = icmp ne i32 %attr, -1
  %db = and i32 %attr, 16
  %dir = icmp ne i32 %db, 0
  %ok2 = icmp eq i1 %dir, %directory
  %ok = and i1 %ok1, %ok2
  %res = zext i1 %ok to i32
  ret i32 %res
ret0:
  ret i32 0
}

; API: Return 1 for a directory and 0 for a missing path or other kind of file.
define dso_local i32 @lml_fs_is_dir(ptr %path) nounwind {
entry:
  %r = call i32 @fs_is_kind(ptr %path, i1 true)
  ret i32 %r
}

; API: Return 1 for a file, 0 for directories or inaccessible paths. Use open_regular to obtain a descriptor.
define dso_local i32 @lml_fs_is_file(ptr %path) nounwind {
entry:
  %r = call i32 @fs_is_kind(ptr %path, i1 false)
  ret i32 %r
}

declare hidden i64 @lml_fs_path_root(ptr captures(none), i64) nounwind memory(argmem: read)

; API: Create missing parent directories and the leaf. Returns 1 on success; mode interpretation depends on the OS.
define dso_local i32 @lml_fs_mkdir_p(ptr %dir_u8, i32 %mode) nounwind {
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
  ; Only visit components below the drive or UNC share. This also skips
  ; the namespace in extended drive and extended UNC paths.
  %n = zext i32 %len to i64
  %root = call i64 @lml_fs_path_root(ptr %buf, i64 %n)
  %start = trunc i64 %root to i32
  %start_i = add i32 %start, 1
  br label %loop
loop:
  %i = phi i32 [ %start_i, %walk ], [ %i1, %next ]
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
  %pw = call ptr @fs_path_wide(ptr %buf, i32 %i, ptr null)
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

; API: Remove the specified UTF-8 path, not a recursive tree. Check for success (1).
define dso_local i32 @lml_fs_remove(ptr %path_u8) nounwind {
entry:
  %okp = icmp ne ptr %path_u8, null
  br i1 %okp, label %do_del, label %ret0
do_del:
  %pw = call ptr @fs_path_wide(ptr %path_u8, i32 -1, ptr null)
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

; API: Rename a UTF-8 path to its destination. Check for 1; cross-device moves can fail.
define dso_local i32 @lml_fs_rename(ptr %src_u8, ptr %dst_u8) nounwind {
entry:
  %ok1 = icmp ne ptr %src_u8, null
  %ok2 = icmp ne ptr %dst_u8, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %do_mv, label %ret0
do_mv:
  %sw = call ptr @fs_path_wide(ptr %src_u8, i32 -1, ptr null)
  %snull = icmp eq ptr %sw, null
  br i1 %snull, label %ret0, label %mk_dw
mk_dw:
  %dw = call ptr @fs_path_wide(ptr %dst_u8, i32 -1, ptr null)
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

define internal i64 @fs_size_hint(ptr %h) nounwind {
entry:
  %fsz_p = alloca i64, align 8
  store i64 0, ptr %fsz_p, align 8
  %got_sz = call i32 @GetFileSizeEx(ptr %h, ptr %fsz_p)
  %sz_ok = icmp ne i32 %got_sz, 0
  br i1 %sz_ok, label %chk_reg_sz, label %unknown

chk_reg_sz:
  %fsz = load i64, ptr %fsz_p, align 8
  %pos_sz = icmp sgt i64 %fsz, 0
  %hint = select i1 %pos_sz, i64 %fsz, i64 0
  ret i64 %hint
unknown:
  ret i64 0
}

; API: Append at most max_bytes to an initialized ByteBuf. Check for 1; on 0 inspect the optional OS error. Clear first to replace.
define dso_local i32 @lml_fs_read_file_append_to_buf(ptr %path_u8, ptr %out_buf, i32 %max_bytes, ptr captures(address_is_null) %out_err) nounwind {
entry:
  %rn = alloca i32, align 4
  %probe = alloca i8, align 1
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
  %pw = call ptr @fs_path_wide(ptr %path_u8, i32 -1, ptr %out_err)
  %pnull = icmp eq ptr %pw, null
  br i1 %pnull, label %fail_path, label %open_h
fail_path:
  ret i32 0
open_h:
  %h = call ptr @CreateFileW(ptr %pw, i32 -2147483648, i32 7, ptr null, i32 3, i32 128, ptr null)
  %eo = call i32 @GetLastError()
  call void @lml_free(ptr %pw)
  %bad = icmp eq ptr %h, inttoptr (i64 -1 to ptr)
  br i1 %bad, label %fail_open, label %stat_h
fail_open:
  call void @fs_store_err(ptr %out_err, i32 %eo)
  ret i32 0

stat_h:
  %fsz = call i64 @fs_size_hint(ptr %h)
  %known = icmp sgt i64 %fsz, 0
  br i1 %known, label %reg_chk_cap, label %rinit_stream

reg_chk_cap:
  %cap64 = zext i32 %cap to i64
  %too_big = icmp ugt i64 %fsz, %cap64
  br i1 %too_big, label %fail_big, label %reg_reserve

reg_reserve:
  %fsz32 = trunc i64 %fsz to i32
  %res_ok = call i32 @lml_buf_reserve_additional(ptr %out_buf, i32 %fsz32)
  %res_good = icmp ne i32 %res_ok, 0
  br i1 %res_good, label %rinit_reg, label %fail_oom

rinit_reg:
  br label %rinit
rinit_stream:
  br label %rinit

rinit:
  %chunk_lim = phi i32 [ 262144, %rinit_reg ], [ 65536, %rinit_stream ]
  %p_data = getelementptr %struct.LmlByteBuf, ptr %out_buf, i64 0, i32 0
  %p_len = getelementptr %struct.LmlByteBuf, ptr %out_buf, i64 0, i32 1
  %p_cap = getelementptr %struct.LmlByteBuf, ptr %out_buf, i64 0, i32 2
  br label %rloop

rloop:
  %total = phi i32 [ 0, %rinit ], [ %total_next, %r_adv ], [ %after_probe, %keep_probe ]
  %rem = sub i32 %cap, %total
  %at_cap = icmp sle i32 %rem, 0
  br i1 %at_cap, label %probe_eof, label %ensure_space

probe_eof:
  store i32 0, ptr %rn, align 4
  %pok = call i32 @ReadFile(ptr %h, ptr %probe, i32 1, ptr %rn, ptr null)
  %p_is_ok = icmp ne i32 %pok, 0
  br i1 %p_is_ok, label %probe_chk_n, label %probe_err
probe_chk_n:
  %pn = load i32, ptr %rn, align 4
  %p_eof = icmp eq i32 %pn, 0
  br i1 %p_eof, label %ok_close, label %probe_data
probe_err:
  %pe = call i32 @GetLastError()
  %p_pipe = icmp eq i32 %pe, 109 ; ERROR_BROKEN_PIPE
  br i1 %p_pipe, label %ok_close, label %fail_read_p

probe_data:
  br i1 %at_cap, label %fail_big, label %keep_probe
keep_probe:
  ; Only grow a full buffer once we know another byte exists.
  %byte = load i8, ptr %probe, align 1
  %pushed = call i32 @lml_buf_push_u8(ptr %out_buf, i8 %byte)
  %kept = icmp ne i32 %pushed, 0
  %after_probe = add i32 %total, 1
  br i1 %kept, label %rloop, label %fail_oom

ensure_space:
  %cur_len = load i32, ptr %p_len, align 4
  %buf_cap = load i32, ptr %p_cap, align 4
  %need_min = add i32 %cur_len, 1
  %has_sp = icmp sgt i32 %buf_cap, %need_min
  br i1 %has_sp, label %do_read, label %check_full
check_full:
  %full = icmp eq i32 %buf_cap, %need_min
  br i1 %full, label %probe_eof, label %grow_space

grow_space:
  %gt_rem = icmp sgt i32 %chunk_lim, %rem
  %want_g = select i1 %gt_rem, i32 %rem, i32 %chunk_lim
  %gok = call i32 @lml_buf_reserve_additional(ptr %out_buf, i32 %want_g)
  %ggood = icmp ne i32 %gok, 0
  br i1 %ggood, label %do_read, label %fail_oom

do_read:
  %data = load ptr, ptr %p_data, align 8
  %bcap2 = load i32, ptr %p_cap, align 4
  %avail0 = sub i32 %bcap2, %cur_len
  %avail = sub i32 %avail0, 1
  %c1_lt = icmp slt i32 %avail, %rem
  %c1_v = select i1 %c1_lt, i32 %avail, i32 %rem
  %c2_lt = icmp slt i32 %c1_v, %chunk_lim
  %to_read = select i1 %c2_lt, i32 %c1_v, i32 %chunk_lim
  %cl64 = sext i32 %cur_len to i64
  %dst = getelementptr i8, ptr %data, i64 %cl64
  store i32 0, ptr %rn, align 4
  %rok = call i32 @ReadFile(ptr %h, ptr %dst, i32 %to_read, ptr %rn, ptr null)
  %is_ok = icmp ne i32 %rok, 0
  br i1 %is_ok, label %chk_n, label %chk_rerr
chk_rerr:
  %er = call i32 @GetLastError()
  %r_pipe = icmp eq i32 %er, 109 ; ERROR_BROKEN_PIPE
  br i1 %r_pipe, label %eof_term, label %fail_read_r
chk_n:
  %n = load i32, ptr %rn, align 4
  %eof = icmp eq i32 %n, 0
  br i1 %eof, label %eof_term, label %r_adv
r_adv:
  %new_len = add i32 %cur_len, %n
  store i32 %new_len, ptr %p_len, align 4
  %nl64 = sext i32 %new_len to i64
  %nul_p = getelementptr i8, ptr %data, i64 %nl64
  store i8 0, ptr %nul_p, align 1
  %total_next = add i32 %total, %n
  br label %rloop

eof_term:
  store i8 0, ptr %dst, align 1
  br label %ok_close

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
fail_read_p:
  br label %fail_read
fail_read_r:
  br label %fail_read
fail_read:
  %er_fin = phi i32 [ %pe, %fail_read_p ], [ %er, %fail_read_r ]
  %c4 = call i32 @CloseHandle(ptr %h)
  call void @fs_store_err(ptr %out_err, i32 %er_fin)
  ret i32 0
}

; API: Replace via a temporary file. Returns 1 on success, 0 on failure; optional OS error is not a byte count.
define dso_local i32 @lml_fs_write_file_atomic(ptr %path_u8, ptr %data, i32 %len, i32 %mode, ptr captures(address_is_null) %out_err) nounwind {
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
  %dw = call ptr @fs_path_wide(ptr %path_u8, i32 -1, ptr %out_err)
  %dwn = icmp eq ptr %dw, null
  br i1 %dwn, label %fail_path, label %prep_tmp
fail_path:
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
  %tw = call ptr @fs_path_wide(ptr %tmp, i32 -1, ptr %out_err)
  %twn = icmp eq ptr %tw, null
  br i1 %twn, label %fail_tmp, label %do_create
fail_oom_open:
  call void @fs_store_err(ptr %out_err, i32 8)
  br label %fail_tmp
fail_tmp:
  call void @lml_buf_free(ptr %tbuf)
  call void @lml_free(ptr %dw)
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

declare hidden i32 @lml_win_read_value(ptr, ptr, i32)

; fs callers require the entire value; only absence allows directory fallback.
define internal i32 @fs_wide_value(ptr %name, ptr %out, i32 %cap) nounwind {
entry:
  %len = call i32 @lml_win_read_value(ptr %name, ptr %out, i32 %cap)
  %fits = icmp ult i32 %len, %cap
  %missing = icmp eq i32 %len, -2
  %failed = select i1 %missing, i32 -1, i32 0
  %status = select i1 %fits, i32 1, i32 %failed
  ret i32 %status
}

declare hidden i32 @lml_env_key_len(ptr captures(address_is_null)) nounwind memory(argmem: read)

define internal i32 @fs_env(ptr %name, ptr %out, i32 %cap) nounwind {
entry:
  %valid = icmp ne ptr %out, null
  %positive = icmp sgt i32 %cap, 0
  %can_write = and i1 %valid, %positive
  br i1 %can_write, label %lookup, label %fail
lookup:
  %len = call i32 @lml_env_key_len(ptr %name)
  %invalid = icmp eq i32 %len, 0
  br i1 %invalid, label %clear, label %convert
convert:
  %wide = call ptr @lml_utf8_to_utf16_alloc(ptr %name, i32 -1)
  %oom = icmp eq ptr %wide, null
  br i1 %oom, label %clear, label %get
get:
  %r = call i32 @fs_wide_value(ptr %wide, ptr %out, i32 %cap)
  call void @lml_free(ptr %wide)
  %success = icmp eq i32 %r, 1
  br i1 %success, label %ok, label %clear
ok:
  ret i32 1
clear:
  %status = phi i32 [ 0, %lookup ], [ 0, %convert ], [ %r, %get ]
  store i8 0, ptr %out, align 1
  ret i32 %status
fail:
  ret i32 0
}

; API: Copy a complete UTF-8 environment value including NUL, even when empty. Return 0 for an empty name, a name containing "=", a missing variable or insufficient space.
define dso_local i32 @lml_fs_get_env(ptr %name_u8, ptr %out_u8, i32 %cap) nounwind {
entry:
  %r = call i32 @fs_env(ptr %name_u8, ptr %out_u8, i32 %cap)
  %ok = icmp eq i32 %r, 1
  %result = zext i1 %ok to i32
  ret i32 %result
}

; Empty strings are valid environment values, but never directories. Only a
; missing primary variable permits fallback, not an empty or truncated value.
define internal i32 @fs_user_dir(ptr %primary, ptr %fallback, ptr %out, i32 %cap) nounwind {
entry:
  %first = call i32 @fs_env(ptr %primary, ptr %out, i32 %cap)
  %missing = icmp eq i32 %first, -1
  br i1 %missing, label %alternate, label %check
alternate:
  %second = call i32 @fs_env(ptr %fallback, ptr %out, i32 %cap)
  br label %check
check:
  %rc = phi i32 [ %first, %entry ], [ %second, %alternate ]
  %ok = icmp eq i32 %rc, 1
  br i1 %ok, label %inspect, label %fail
inspect:
  %c = load i8, ptr %out, align 1
  %nonempty = icmp ne i8 %c, 0
  %valid = zext i1 %nonempty to i32
  ret i32 %valid
fail:
  ret i32 0
}

; API: Write the user configuration directory to cap UTF-8 bytes including NUL. Returns 1 on success, not a descriptor.
define dso_local i32 @lml_fs_user_config_dir(ptr %out_u8, i32 %cap) nounwind {
entry:
  %rc = call i32 @fs_user_dir(ptr @s_fs_env_appdata, ptr @s_fs_env_userprof, ptr %out_u8, i32 %cap)
  ret i32 %rc
}

; API: Write the user runtime directory to cap UTF-8 bytes including NUL. Returns 0 if unavailable or too long.
define dso_local i32 @lml_fs_user_runtime_dir(ptr %out_u8, i32 %cap) nounwind {
entry:
  %rc = call i32 @fs_user_dir(ptr @s_fs_env_localapp, ptr @s_fs_env_temp, ptr %out_u8, i32 %cap)
  ret i32 %rc
}

declare dllimport i32 @GetCurrentDirectoryW(i32, ptr)
declare dllimport i32 @WideCharToMultiByte(i32, i32, ptr, i32, ptr, i32, ptr, ptr)

; Return UTF-8 byte count excluding NUL; clear writable output on failure.
; API: Copy the current working directory including NUL. Return the UTF-8 byte length excluding NUL, or 0 on failure.
define dso_local i32 @lml_fs_get_cwd(ptr %out_u8, i32 %cap) nounwind {
entry:
  %cw = alloca [32768 x i16], align 2
  %present = icmp ne ptr %out_u8, null
  br i1 %present, label %query, label %ret0
query:
  %r = call i32 @GetCurrentDirectoryW(i32 32768, ptr %cw)
  %ok1 = icmp ugt i32 %r, 0
  %ok2 = icmp ult i32 %r, 32768
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %conv, label %fail
conv:
  %room = icmp sgt i32 %cap, 0
  br i1 %room, label %convert, label %fail
convert:
  ; Include the terminator in the conversion. Insufficient space is an error.
  %bytes = call i32 @WideCharToMultiByte(i32 65001, i32 128, ptr %cw, i32 -1, ptr %out_u8, i32 %cap, ptr null, ptr null)
  %converted = icmp sgt i32 %bytes, 0
  br i1 %converted, label %done, label %fail
done:
  %n = sub i32 %bytes, 1
  ret i32 %n
fail:
  %has_c = icmp sgt i32 %cap, 0
  br i1 %has_c, label %z0, label %ret0
z0:
  store i8 0, ptr %out_u8, align 1
  br label %ret0
ret0:
  ret i32 0
}

; API: Copy this program's executable path into cap bytes including NUL. Check for 1 before reading it.
define dso_local i32 @lml_fs_exe_path(ptr %out_u8, i32 %cap) nounwind {
entry:
  %valid = icmp ne ptr %out_u8, null
  %positive = icmp sgt i32 %cap, 0
  %can_write = and i1 %valid, %positive
  br i1 %can_write, label %lookup, label %fail
lookup:
  %r = call i32 @fs_wide_value(ptr null, ptr %out_u8, i32 %cap)
  %success = icmp eq i32 %r, 1
  br i1 %success, label %ok, label %clear
ok:
  ret i32 1
clear:
  store i8 0, ptr %out_u8, align 1
  br label %fail
fail:
  ret i32 0
}

; ============================================================================
; Streaming file descriptor I/O (Windows x64 & arm64, parity with Linux/macOS)
; flags: 0=read-only, 1=write|create|trunc, 2=rw|create, 3=append|create
; Returns Win32 HANDLE cast to positive i64 >= 0 on success, or negative -errno.
; ============================================================================

; API: Use modes 0=read, 1=truncate, 2=read/write-create, 3=append. On success close the returned descriptor with `lml_fs_close`.
define dso_local i64 @lml_fs_open(ptr %path, i32 %flags, i32 %mode) nounwind {
entry:
  %path_err = alloca i32, align 4
  %null_p = icmp eq ptr %path, null
  %bad_f = icmp ugt i32 %flags, 3
  %bad = or i1 %null_p, %bad_f
  br i1 %bad, label %bad_arg, label %conv_path
bad_arg:
  ret i64 -22 ; -EINVAL
conv_path:
  %pw = call ptr @fs_path_wide(ptr %path, i32 -1, ptr %path_err)
  %pnull = icmp eq ptr %pw, null
  br i1 %pnull, label %path_failed, label %sel_flags
path_failed:
  %path_code = load i32, ptr %path_err, align 4
  %path_errno = call i64 @win_err_to_neg_errno(i32 %path_code)
  ret i64 %path_errno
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
  %we = call i32 @GetLastError()
  call void @lml_free(ptr %pw)
  %inv1 = icmp eq ptr %h, inttoptr (i64 -1 to ptr)
  %inv2 = icmp eq ptr %h, null
  %inv = or i1 %inv1, %inv2
  br i1 %inv, label %ret_err, label %ret_ok
ret_err:
  %ne = call i64 @win_err_to_neg_errno(i32 %we)
  ret i64 %ne
ret_ok:
  %hi = ptrtoint ptr %h to i64
  ret i64 %hi
}

; CreateFileW without FILE_FLAG_BACKUP_SEMANTICS excludes directories.
; Check the handle as well: devices and pipes are not disk files.
; API: Open a regular file for reading. Check failure before use and release the handle with `lml_fs_close`.
define dso_local i64 @lml_fs_open_regular(ptr %path) nounwind {
entry:
  %fd = call i64 @lml_fs_open(ptr %path, i32 0, i32 0)
  %bad = icmp slt i64 %fd, 0
  br i1 %bad, label %done, label %check
check:
  %h = inttoptr i64 %fd to ptr
  %kind = call i32 @GetFileType(ptr %h)
  %disk = icmp eq i32 %kind, 1
  br i1 %disk, label %done, label %reject
reject:
  %closed = call i32 @lml_fs_close(i64 %fd)
  ret i64 -22
done:
  ret i64 %fd
}

; API: Read up to len bytes; return bytes read, zero at EOF, or a negative error. A short read is not necessarily EOF.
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

; API: Write len bytes; return bytes transferred, possibly partial, or a negative error before progress. Caller retains the descriptor.
define dso_local i64 @lml_fs_write(i64 %fd, ptr %buf, i64 %len) nounwind {
entry:
  %result = call i64 @lml_fs_write_loop(i64 %fd, ptr %buf, i64 %len, i1 true, ptr null)
  ret i64 %result
}

; Whole-file callers need the terminal error, streaming callers need progress.
define hidden i64 @lml_fs_write_loop(i64 %fd, ptr %buf, i64 %len, i1 %partial, ptr captures(address_is_null) %progress) nounwind {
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
  br label %failed
failed:
  %error = phi i64 [ -5, %ret_zero_wr ], [ %ne, %ret_err ]
  %save = icmp ne ptr %progress, null
  br i1 %save, label %record, label %status
record:
  store i64 %off, ptr %progress, align 8
  br label %status
status:
  %has_prog = icmp sgt i64 %off, 0
  %report = and i1 %partial, %has_prog
  %result = select i1 %report, i64 %off, i64 %error
  ret i64 %result
adv:
  %n64 = zext i32 %n to i64
  %off_n = add i64 %off, %n64
  br label %loop
ret_ok:
  ret i64 %len
ret_err:
  %we = call i32 @GetLastError()
  %ne = call i64 @win_err_to_neg_errno(i32 %we)
  br label %failed
}

; API: Reposition by a signed byte offset relative to whence. Check for a negative result before using the position.
define dso_local i64 @lml_fs_seek(i64 %fd, i64 %offset, i32 %whence) nounwind {
entry:
  %new_pos = alloca i64, align 8
  %bad_fd = icmp sle i64 %fd, 0
  br i1 %bad_fd, label %bad_fd_ret, label %chk_whence
bad_fd_ret:
  ret i64 -9 ; -EBADF
chk_whence:
  %bad_w = icmp ugt i32 %whence, 2
  %absolute = icmp eq i32 %whence, 0
  %negative = icmp slt i64 %offset, 0
  %before_start = and i1 %absolute, %negative
  %invalid = or i1 %bad_w, %before_start
  br i1 %invalid, label %bad_w_ret, label %do_seek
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

; API: Release a descriptor once. Check the close status, including after successful writes.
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

; ============================================================================
; 64-Bit Whole-File I/O & Directory Listing (Windows)
; ============================================================================

; API: Read through EOF and NUL-terminate the result. Check null and free successful storage with `lml_free`. Use the length for binary files.
define dso_local ptr @lml_fs_read_file_alloc(ptr %path, ptr captures(address_is_null) %out_len) nounwind {
entry:
  %probe = alloca i8, align 1
  %buf64 = alloca %struct.LmlByteBuf64, align 8
  %has_ol0 = icmp ne ptr %out_len, null
  br i1 %has_ol0, label %zero_ol, label %chk_path
zero_ol:
  store i64 0, ptr %out_len, align 8
  br label %chk_path
chk_path:
  %path_null = icmp eq ptr %path, null
  br i1 %path_null, label %ret_null, label %open_f
open_f:
  %fd = call i64 @lml_fs_open(ptr %path, i32 0, i32 0)
  %bad = icmp slt i64 %fd, 0
  br i1 %bad, label %ret_null, label %get_sz
get_sz:
  ; Never seek. A hint can be stale, and the source may be a pipe.
  %h = inttoptr i64 %fd to ptr
  %hint = call i64 @fs_size_hint(ptr %h)
  call void @lml_buf64_init(ptr %buf64)
  %b64_dp = getelementptr %struct.LmlByteBuf64, ptr %buf64, i64 0, i32 0
  %b64_lp = getelementptr %struct.LmlByteBuf64, ptr %buf64, i64 0, i32 1
  %b64_cp = getelementptr %struct.LmlByteBuf64, ptr %buf64, i64 0, i32 2
  %positive = icmp sgt i64 %hint, 0
  %safe = icmp slt i64 %hint, 9223372036854775807
  %use_hint = and i1 %positive, %safe
  br i1 %use_hint, label %prealloc, label %small
prealloc:
  %bytes = add i64 %hint, 1
  %initial = call ptr @lml_alloc(i64 %bytes)
  %allocated = icmp ne ptr %initial, null
  br i1 %allocated, label %set_hint, label %small
set_hint:
  store ptr %initial, ptr %b64_dp, align 8
  store i64 %bytes, ptr %b64_cp, align 8
  br label %stream_loop
small:
  %r0 = call i32 @lml_buf64_reserve_additional(ptr %buf64, i64 4096)
  %r0_ok = icmp ne i32 %r0, 0
  br i1 %r0_ok, label %stream_loop, label %stream_fail
stream_loop:
  %sl = load i64, ptr %b64_lp, align 8
  %sc = load i64, ptr %b64_cp, align 8
  %sneed = add i64 %sl, 1
  %sd = load ptr, ptr %b64_dp, align 8
  %sdst = getelementptr i8, ptr %sd, i64 %sl
  %full = icmp eq i64 %sc, %sneed
  %savail = sub i64 %sc, %sneed
  %sbig = icmp sgt i64 %savail, 1048576
  %schunk = select i1 %sbig, i64 1048576, i64 %savail
  %dest = select i1 %full, ptr %probe, ptr %sdst
  %count = select i1 %full, i64 1, i64 %schunk
  %sn = call i64 @lml_fs_read(i64 %fd, ptr %dest, i64 %count)
  %s_err = icmp slt i64 %sn, 0
  br i1 %s_err, label %stream_fail, label %stream_chk_eof
stream_chk_eof:
  %s_eof = icmp eq i64 %sn, 0
  br i1 %s_eof, label %stream_done, label %check_probe
check_probe:
  br i1 %full, label %keep_probe, label %stream_adv
keep_probe:
  %byte = load i8, ptr %probe, align 1
  %pushed = call i32 @lml_buf64_push_u8(ptr %buf64, i8 %byte)
  %kept = icmp ne i32 %pushed, 0
  br i1 %kept, label %stream_loop, label %stream_fail
stream_adv:
  %sl1 = add i64 %sl, %sn
  store i64 %sl1, ptr %b64_lp, align 8
  br label %stream_loop
stream_done:
  store i8 0, ptr %sdst, align 1
  %cl_s = call i32 @lml_fs_close(i64 %fd)
  br i1 %has_ol0, label %st_ol_s, label %ret_s
st_ol_s:
  store i64 %sl, ptr %out_len, align 8
  br label %ret_s
ret_s:
  ret ptr %sd
stream_fail:
  call void @lml_buf64_free(ptr %buf64)
  br label %fail_close
fail_close:
  %cl2 = call i32 @lml_fs_close(i64 %fd)
  br label %ret_null
ret_null:
  ret ptr null
}

; Writes directly, not via replacement. Success is 0, unlike the atomic writer.
; API: Write without atomic replacement. Zero means the entire write and close succeeded. A negative error may leave a partial file.
define dso_local i32 @lml_fs_write_file_direct_status(ptr %path, ptr %data, i64 %len) nounwind {
entry:
  %path_null = icmp eq ptr %path, null
  %neg_len = icmp slt i64 %len, 0
  %need_data = icmp sgt i64 %len, 0
  %data_null = icmp eq ptr %data, null
  %bad_data = and i1 %need_data, %data_null
  %b0 = or i1 %path_null, %neg_len
  %bad_in = or i1 %b0, %bad_data
  br i1 %bad_in, label %ret_inval, label %do_open
ret_inval:
  ret i32 -22 ; -EINVAL
do_open:
  %fd = call i64 @lml_fs_open(ptr %path, i32 1, i32 420)
  %bad = icmp slt i64 %fd, 0
  br i1 %bad, label %ret_open_err, label %chk_zero
ret_open_err:
  %eo = trunc i64 %fd to i32
  ret i32 %eo
chk_zero:
  %is_z = icmp eq i64 %len, 0
  br i1 %is_z, label %do_close, label %do_wr
do_wr:
  %nw = call i64 @lml_fs_write_loop(i64 %fd, ptr %data, i64 %len, i1 false, ptr null)
  %w_neg = icmp slt i64 %nw, 0
  br i1 %w_neg, label %wr_err, label %do_close
wr_err:
  %cl_e = call i32 @lml_fs_close(i64 %fd)
  %ew = trunc i64 %nw to i32
  ret i32 %ew
do_close:
  %cl = call i32 @lml_fs_close(i64 %fd)
  ret i32 %cl
}

; API: Call cb for entries; nonzero stops successfully. Links are not directories. Negative errors indicate failed enumeration.
define dso_local i32 @lml_fs_list_dir(ptr %dir_path, ptr %cb, ptr %ctx) nounwind {
entry:
  %path_err = alloca i32, align 4
  %wfd = alloca [608 x i8], align 8
  %u8name = alloca [1024 x i8], align 1
  %pat = alloca %struct.LmlByteBuf, align 8
  %p_null = icmp eq ptr %dir_path, null
  %c_null = icmp eq ptr %cb, null
  %bad = or i1 %p_null, %c_null
  br i1 %bad, label %ret_inval, label %chk_empty
ret_inval:
  ret i32 -22 ; -EINVAL
chk_empty:
  %c0_d = load i8, ptr %dir_path, align 1
  %d_emp = icmp eq i8 %c0_d, 0
  br i1 %d_emp, label %ret_inval, label %build_pat
build_pat:
  call void @lml_buf_init(ptr %pat)
  %dlen = call i32 @lml_str_len(ptr %dir_path)
  %p1 = call i32 @lml_buf_push_bytes(ptr %pat, ptr %dir_path, i32 %dlen)
  %copied = icmp ne i32 %p1, 0
  br i1 %copied, label %check_sep, label %pat_oom
check_sep:
  %lm1 = sub i32 %dlen, 1
  %lm64 = zext i32 %lm1 to i64
  %lp = getelementptr i8, ptr %dir_path, i64 %lm64
  %lc = load i8, ptr %lp, align 1
  %ef = icmp eq i8 %lc, 47 ; '/'
  %eb = icmp eq i8 %lc, 92 ; '\'
  %has_sep = or i1 %ef, %eb
  br i1 %has_sep, label %add_star, label %add_bsl
add_bsl:
  %p2 = call i32 @lml_buf_push_u8(ptr %pat, i8 92)
  br label %add_star
add_star:
  %p2_phi = phi i32 [ 1, %check_sep ], [ %p2, %add_bsl ]
  %p3 = call i32 @lml_buf_push_u8(ptr %pat, i8 42) ; '*'
  %pb = and i32 %p2_phi, %p3
  %pok = icmp ne i32 %pb, 0
  br i1 %pok, label %to_w, label %pat_oom
pat_oom:
  call void @lml_buf_free(ptr %pat)
  ret i32 -12 ; -ENOMEM
to_w:
  %pdp = getelementptr %struct.LmlByteBuf, ptr %pat, i64 0, i32 0
  %pstr = load ptr, ptr %pdp, align 8
  %pw = call ptr @fs_path_wide(ptr %pstr, i32 -1, ptr %path_err)
  call void @lml_buf_free(ptr %pat)
  %pwn = icmp eq ptr %pw, null
  br i1 %pwn, label %path_failed, label %find_first
path_failed:
  %path_code = load i32, ptr %path_err, align 4
  %path_errno = call i64 @win_err_to_neg_errno(i32 %path_code)
  %path_status = trunc i64 %path_errno to i32
  ret i32 %path_status
find_first:
  %h = call ptr @FindFirstFileW(ptr %pw, ptr %wfd)
  %we = call i32 @GetLastError()
  call void @lml_free(ptr %pw)
  %inv = icmp eq ptr %h, inttoptr (i64 -1 to ptr)
  br i1 %inv, label %first_err, label %entry_loop
first_err:
  %is_fnf = icmp eq i32 %we, 2 ; ERROR_FILE_NOT_FOUND
  br i1 %is_fnf, label %chk_empty_dir, label %ret_we
chk_empty_dir:
  %isd = call i32 @lml_fs_is_dir(ptr %dir_path)
  %d_ok = icmp ne i32 %isd, 0
  br i1 %d_ok, label %ret_zero_early, label %ret_we
ret_zero_early:
  ret i32 0
ret_we:
  %ne64 = call i64 @win_err_to_neg_errno(i32 %we)
  %ne32 = trunc i64 %ne64 to i32
  ret i32 %ne32

entry_loop:
  ; WIN32_FIND_DATAW: dwFileAttributes (u32) @ 0, cFileName (WCHAR[260]) @ 44
  %attr = load i32, ptr %wfd, align 4
  %kind = and i32 %attr, 1040 ; DIRECTORY | REPARSE_POINT
  %is_d = icmp eq i32 %kind, 16
  %is_dir = zext i1 %is_d to i32
  %wname = getelementptr i8, ptr %wfd, i64 44
  %u8len = call i32 @lml_utf16_to_utf8_buf(ptr %wname, i32 -1, ptr %u8name, i32 1024)
  %nc0 = load i8, ptr %u8name, align 1
  %is_dot0 = icmp eq i8 %nc0, 46
  br i1 %is_dot0, label %chk_dot1, label %invoke_cb
chk_dot1:
  %np1 = getelementptr [1024 x i8], ptr %u8name, i64 0, i64 1
  %nc1 = load i8, ptr %np1, align 1
  %is_single = icmp eq i8 %nc1, 0
  br i1 %is_single, label %find_next, label %chk_dot2
chk_dot2:
  %is_d1 = icmp eq i8 %nc1, 46
  br i1 %is_d1, label %chk_dot3, label %invoke_cb
chk_dot3:
  %np2 = getelementptr [1024 x i8], ptr %u8name, i64 0, i64 2
  %nc2 = load i8, ptr %np2, align 1
  %is_double = icmp eq i8 %nc2, 0
  br i1 %is_double, label %find_next, label %invoke_cb
invoke_cb:
  %stop = call i32 %cb(ptr %u8name, i32 %is_dir, ptr %ctx)
  %do_stop = icmp ne i32 %stop, 0
  br i1 %do_stop, label %done_close, label %find_next
find_next:
  %nxt = call i32 @FindNextFileW(ptr %h, ptr %wfd)
  %more = icmp ne i32 %nxt, 0
  br i1 %more, label %entry_loop, label %find_end
find_end:
  %err = call i32 @GetLastError()
  %eof = icmp eq i32 %err, 18 ; ERROR_NO_MORE_FILES
  %mapped = call i64 @win_err_to_neg_errno(i32 %err)
  %error = trunc i64 %mapped to i32
  %status = select i1 %eof, i32 0, i32 %error
  br label %done_close
done_close:
  %result = phi i32 [ 0, %invoke_cb ], [ %status, %find_end ]
  %cl = call i32 @FindClose(ptr %h)
  ret i32 %result
}

; Null path selects a borrowed descriptor. Preserve the output on failure.
define hidden i32 @lml_fs_query(ptr %path, i64 %fd, i32 %follow, ptr %info, ptr captures(address_is_null) %os_error) nounwind {
entry:
  %raw = alloca [52 x i8], align 4
  %by_fd = icmp eq ptr %path, null
  %bad_fd = icmp sle i64 %fd, 0
  %invalid = and i1 %by_fd, %bad_fd
  %no_out = icmp eq ptr %info, null
  %bad = or i1 %invalid, %no_out
  br i1 %bad, label %reject, label %start
reject:
  call void @fs_store_err(ptr %os_error, i32 87)
  ret i32 -1
start:
  br i1 %by_fd, label %borrow, label %check
borrow:
  %handle = inttoptr i64 %fd to ptr
  br label %query
check:
  %wide = call ptr @lml_fs_path_wide_checked(ptr %path, ptr %os_error)
  %converted = icmp ne ptr %wide, null
  br i1 %converted, label %open, label %fail
fail:
  ret i32 -1
open:
  ; FILE_FLAG_BACKUP_SEMANTICS, optionally FILE_FLAG_OPEN_REPARSE_POINT.
  %nofollow = icmp eq i32 %follow, 0
  %flags = select i1 %nofollow, i32 35651584, i32 33554432
  %owned = call ptr @CreateFileW(ptr %wide, i32 0, i32 7, ptr null, i32 3, i32 %flags, ptr null)
  %open_err = call i32 @GetLastError()
  call void @lml_free(ptr %wide)
  %failed = icmp eq ptr %owned, inttoptr (i64 -1 to ptr)
  br i1 %failed, label %open_failed, label %query
open_failed:
  call void @fs_store_err(ptr %os_error, i32 %open_err)
  switch i32 %open_err, label %fail [
    i32 2, label %missing
    i32 3, label %missing
    i32 267, label %missing
  ]
missing:
  ret i32 0
query:
  %h = phi ptr [ %handle, %borrow ], [ %owned, %open ]
  %type = call i32 @GetFileType(ptr %h)
  %disk = icmp eq i32 %type, 1
  br i1 %disk, label %stat, label %other
other:
  %type_err = call i32 @GetLastError()
  %unknown = icmp eq i32 %type, 0
  %other_err = select i1 %unknown, i32 %type_err, i32 0
  br label %release
stat:
  %r = call i32 @GetFileInformationByHandle(ptr %h, ptr %raw)
  %query_err = call i32 @GetLastError()
  %ok = icmp ne i32 %r, 0
  %stat_err = select i1 %ok, i32 0, i32 %query_err
  br label %release
release:
  %err = phi i32 [ %other_err, %other ], [ %stat_err, %stat ]
  br i1 %by_fd, label %result, label %close
close:
  %closed = call i32 @CloseHandle(ptr %h)
  br label %result
result:
  %success = icmp eq i32 %err, 0
  br i1 %success, label %classify, label %report
report:
  call void @fs_store_err(ptr %os_error, i32 %err)
  ret i32 -1
classify:
  br i1 %disk, label %decode, label %commit
decode:
  %attrs = load i32, ptr %raw, align 4
  %dirbit = and i32 %attrs, 16
  %rpbit = and i32 %attrs, 1024
  %dir = icmp ne i32 %dirbit, 0
  %link = icmp ne i32 %rpbit, 0
  %plain = select i1 %dir, i32 2, i32 1
  %file_kind = select i1 %link, i32 3, i32 %plain
  %regular = icmp eq i32 %file_kind, 1
  %hi_ptr = getelementptr i8, ptr %raw, i32 32
  %lo_ptr = getelementptr i8, ptr %raw, i32 36
  %hi = load i32, ptr %hi_ptr, align 4
  %lo = load i32, ptr %lo_ptr, align 4
  %hi64 = zext i32 %hi to i64
  %lo64 = zext i32 %lo to i64
  %upper = shl i64 %hi64, 32
  %bytes = or i64 %upper, %lo64
  %file_size = select i1 %regular, i64 %bytes, i64 -1
  ; Divide the unsigned 100ns count before rebasing, including dates before 1970.
  %tp = getelementptr i8, ptr %raw, i32 20
  %ticks = load i64, ptr %tp, align 4
  %whole = udiv i64 %ticks, 10000000
  %part = urem i64 %ticks, 10000000
  %file_sec = sub i64 %whole, 11644473600
  %frac = trunc i64 %part to i32
  %file_ns = mul i32 %frac, 100
  br label %commit
commit:
  %kind = phi i32 [ 4, %classify ], [ %file_kind, %decode ]
  %ns = phi i32 [ -1, %classify ], [ %file_ns, %decode ]
  %sec = phi i64 [ 0, %classify ], [ %file_sec, %decode ]
  %size = phi i64 [ -1, %classify ], [ %file_size, %decode ]
  %r0 = insertvalue %struct.LmlFileInfo poison, i32 %kind, 0
  %r1 = insertvalue %struct.LmlFileInfo %r0, i32 %ns, 1
  %r2 = insertvalue %struct.LmlFileInfo %r1, i64 %size, 2
  %r3 = insertvalue %struct.LmlFileInfo %r2, i64 %sec, 3
  store %struct.LmlFileInfo %r3, ptr %info, align 8
  call void @fs_store_err(ptr %os_error, i32 0)
  ret i32 1
}

; Metadata and executable names must not silently replace malformed UTF-8.
define hidden ptr @lml_fs_path_wide_checked(ptr %path, ptr captures(address_is_null) %os_error) nounwind {
entry:
  %units = call i32 @MultiByteToWideChar(i32 65001, i32 8, ptr %path, i32 -1, ptr null, i32 0)
  %valid = icmp ne i32 %units, 0
  br i1 %valid, label %convert, label %encoding
encoding:
  %invalid_utf8 = call i32 @GetLastError()
  call void @fs_store_err(ptr %os_error, i32 %invalid_utf8)
  ret ptr null
convert:
  %wide = call ptr @fs_path_wide(ptr %path, i32 -1, ptr %os_error)
  ret ptr %wide
}
