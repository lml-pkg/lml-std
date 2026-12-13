; lml/fs (macOS backend) -- Arch-independent libSystem.B.dylib filesystem,
; atomic file I/O, environment variables, and standard user directories.

%struct.LmlByteBuf = type { ptr, i32, i32 }

; lml/core imports
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare i32 @lml_str_len(ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)
declare i32 @lml_str_append(ptr, i32, ptr)

; libSystem.B.dylib POSIX / Darwin imports
declare ptr @__error()
declare ptr @getenv(ptr)
declare i32 @access(ptr, i32)
declare i32 @open(ptr, i32, ...)
declare i64 @read(i32, ptr, i64)
declare i64 @write(i32, ptr, i64)
declare i32 @close(i32)
declare i32 @mkdir(ptr, i16 zeroext)
declare i32 @fchmod(i32, i16 zeroext)
declare i32 @unlink(ptr)
declare i32 @rename(ptr, ptr)
declare i32 @_NSGetExecutablePath(ptr, ptr)

@s_fs_tmp_sfx = private unnamed_addr constant [5 x i8] c".tmp\00", align 1
@s_fs_env_home = private unnamed_addr constant [5 x i8] c"HOME\00", align 1
@s_fs_env_tmpdir = private unnamed_addr constant [7 x i8] c"TMPDIR\00", align 1
@s_fs_app_sup = private unnamed_addr constant [29 x i8] c"/Library/Application Support\00", align 1
@s_fs_tmp_dir = private unnamed_addr constant [5 x i8] c"/tmp\00", align 1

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

define internal i32 @fs_errno() minsize optsize nounwind {
entry:
  %ep = call ptr @__error()
  %ev = load i32, ptr %ep, align 4
  ret i32 %ev
}

define dso_local i32 @lml_fs_exists(ptr %path_u8) minsize optsize nounwind {
entry:
  %okp = icmp ne ptr %path_u8, null
  br i1 %okp, label %do_acc, label %ret0
do_acc:
  %r = call i32 @access(ptr %path_u8, i32 0)
  %ok = icmp eq i32 %r, 0
  %res = zext i1 %ok to i32
  ret i32 %res
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_is_dir(ptr %path_u8) minsize optsize nounwind {
entry:
  %okp = icmp ne ptr %path_u8, null
  br i1 %okp, label %do_open, label %ret0
do_open:
  ; Darwin: O_RDONLY(0) | O_DIRECTORY(0x100000) | O_CLOEXEC(0x1000000) = 17825792
  %fd = call i32 (ptr, i32, ...) @open(ptr %path_u8, i32 17825792)
  %ok = icmp sge i32 %fd, 0
  br i1 %ok, label %is_d, label %ret0
is_d:
  %cl = call i32 @close(i32 %fd)
  ret i32 1
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_mkdir_p(ptr %dir_u8, i32 %mode) minsize optsize nounwind {
entry:
  %buf = alloca [1024 x i8], align 1
  %okp = icmp ne ptr %dir_u8, null
  br i1 %okp, label %chk0, label %ret0
chk0:
  %c0 = load i8, ptr %dir_u8, align 1
  %nz = icmp ne i8 %c0, 0
  br i1 %nz, label %prep, label %ret0
prep:
  %n = call i32 @lml_str_copy(ptr %buf, i32 1024, ptr %dir_u8)
  %ex = call i32 @lml_fs_is_dir(ptr %buf)
  %alr = icmp ne i32 %ex, 0
  br i1 %alr, label %ret1, label %walk
walk:
  %has_m = icmp sgt i32 %mode, 0
  %use_m32 = select i1 %has_m, i32 %mode, i32 493
  %use_m = trunc i32 %use_m32 to i16
  %len = call i32 @lml_str_len(ptr %buf)
  br label %loop
loop:
  %i = phi i32 [ 1, %walk ], [ %i1, %next ]
  %end = icmp sgt i32 %i, %len
  br i1 %end, label %chk_final, label %inspect
inspect:
  %i64 = zext i32 %i to i64
  %cp = getelementptr i8, ptr %buf, i64 %i64
  %c = load i8, ptr %cp, align 1
  %is_sl = icmp eq i8 %c, 47
  %is_nul = icmp eq i8 %c, 0
  %at_b = or i1 %is_sl, %is_nul
  br i1 %at_b, label %do_mk, label %next
do_mk:
  store i8 0, ptr %cp, align 1
  %mk = call i32 @mkdir(ptr %buf, i16 zeroext %use_m)
  store i8 %c, ptr %cp, align 1
  br label %next
next:
  %i1 = add i32 %i, 1
  br label %loop
chk_final:
  %fin = call i32 @lml_fs_is_dir(ptr %buf)
  ret i32 %fin
ret1:
  ret i32 1
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_remove(ptr %path_u8) minsize optsize nounwind {
entry:
  %okp = icmp ne ptr %path_u8, null
  br i1 %okp, label %do_ul, label %ret0
do_ul:
  %r = call i32 @unlink(ptr %path_u8)
  %ok = icmp eq i32 %r, 0
  %res = zext i1 %ok to i32
  ret i32 %res
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_rename(ptr %src_u8, ptr %dst_u8) minsize optsize nounwind {
entry:
  %ok1 = icmp ne ptr %src_u8, null
  %ok2 = icmp ne ptr %dst_u8, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %do_rn, label %ret0
do_rn:
  %r = call i32 @rename(ptr %src_u8, ptr %dst_u8)
  %good = icmp eq i32 %r, 0
  %res = zext i1 %good to i32
  ret i32 %res
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_read_file(ptr %path_u8, ptr %out_buf, i32 %max_bytes, ptr %out_err) minsize optsize nounwind {
entry:
  %chunk = alloca [4096 x i8], align 1
  call void @fs_store_err(ptr %out_err, i32 0)
  %ok1 = icmp ne ptr %path_u8, null
  %ok2 = icmp ne ptr %out_buf, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %do_open, label %fail_inval
fail_inval:
  call void @fs_store_err(ptr %out_err, i32 22)
  ret i32 0
do_open:
  %has_cap = icmp sgt i32 %max_bytes, 0
  %cap = select i1 %has_cap, i32 %max_bytes, i32 67108864
  ; Darwin: O_RDONLY(0) | O_CLOEXEC(0x1000000) = 16777216
  %fd = call i32 (ptr, i32, ...) @open(ptr %path_u8, i32 16777216)
  %bad = icmp slt i32 %fd, 0
  br i1 %bad, label %fail_open, label %rloop
fail_open:
  %eo = call i32 @fs_errno()
  call void @fs_store_err(ptr %out_err, i32 %eo)
  ret i32 0
rloop:
  %total = phi i32 [ 0, %do_open ], [ %total_next, %rpush_ok ], [ %total, %r_eintr ]
  %n = call i64 @read(i32 %fd, ptr %chunk, i64 4096)
  %eof = icmp eq i64 %n, 0
  br i1 %eof, label %ok_close, label %chk_err
chk_err:
  %neg = icmp slt i64 %n, 0
  br i1 %neg, label %chk_intr, label %chk_cap
chk_intr:
  %er = call i32 @fs_errno()
  %is_in = icmp eq i32 %er, 4
  br i1 %is_in, label %r_eintr, label %fail_read
r_eintr:
  br label %rloop
chk_cap:
  %n32 = trunc i64 %n to i32
  %rem = sub i32 %cap, %total
  %over = icmp sgt i32 %n32, %rem
  br i1 %over, label %fail_big, label %do_push
do_push:
  %pb = call i32 @lml_buf_push_bytes(ptr %out_buf, ptr %chunk, i32 %n32)
  %pb_ok = icmp ne i32 %pb, 0
  br i1 %pb_ok, label %rpush_ok, label %fail_oom
rpush_ok:
  %total_next = add i32 %total, %n32
  br label %rloop
ok_close:
  %c1 = call i32 @close(i32 %fd)
  ret i32 1
fail_big:
  %c2 = call i32 @close(i32 %fd)
  call void @fs_store_err(ptr %out_err, i32 27)
  ret i32 0
fail_oom:
  %c3 = call i32 @close(i32 %fd)
  call void @fs_store_err(ptr %out_err, i32 12)
  ret i32 0
fail_read:
  %c4 = call i32 @close(i32 %fd)
  call void @fs_store_err(ptr %out_err, i32 %er)
  ret i32 0
}

define dso_local i32 @lml_fs_write_file_atomic(ptr %path_u8, ptr %data, i32 %len, i32 %mode, ptr %out_err) minsize optsize nounwind {
entry:
  %tmp = alloca [1040 x i8], align 1
  call void @fs_store_err(ptr %out_err, i32 0)
  %okp = icmp ne ptr %path_u8, null
  %okl = icmp sge i32 %len, 0
  %ok = and i1 %okp, %okl
  br i1 %ok, label %prep, label %fail_inval
fail_inval:
  call void @fs_store_err(ptr %out_err, i32 22)
  ret i32 0
prep:
  %c1 = call i32 @lml_str_copy(ptr %tmp, i32 1040, ptr %path_u8)
  %c2 = call i32 @lml_str_append(ptr %tmp, i32 1040, ptr @s_fs_tmp_sfx)
  %has_m = icmp sgt i32 %mode, 0
  %use_m32 = select i1 %has_m, i32 %mode, i32 420
  %use_m16 = trunc i32 %use_m32 to i16
  ; Darwin: O_WRONLY(1)|O_CREAT(512)|O_TRUNC(1024)|O_CLOEXEC(16777216) = 16778753
  %fd = call i32 (ptr, i32, ...) @open(ptr %tmp, i32 16778753, i32 %use_m32)
  %bad = icmp slt i32 %fd, 0
  br i1 %bad, label %fail_open, label %do_chmod
fail_open:
  %eo = call i32 @fs_errno()
  call void @fs_store_err(ptr %out_err, i32 %eo)
  ret i32 0
do_chmod:
  %cm = call i32 @fchmod(i32 %fd, i16 zeroext %use_m16)
  br label %wloop
wloop:
  %off = phi i32 [ 0, %do_chmod ], [ %off_n, %wstep ]
  %done = icmp sge i32 %off, %len
  br i1 %done, label %close_mv, label %do_wr
do_wr:
  %o64 = zext i32 %off to i64
  %rem = sub i32 %len, %off
  %r64 = zext i32 %rem to i64
  %dp = getelementptr i8, ptr %data, i64 %o64
  %wr = call i64 @write(i32 %fd, ptr %dp, i64 %r64)
  %pos = icmp sgt i64 %wr, 0
  br i1 %pos, label %adv, label %chk_werr
adv:
  %w32 = trunc i64 %wr to i32
  %off_a = add i32 %off, %w32
  br label %wstep
chk_werr:
  %neg = icmp slt i64 %wr, 0
  br i1 %neg, label %chk_intr, label %fail_w0
chk_intr:
  %ew = call i32 @fs_errno()
  %is_in = icmp eq i32 %ew, 4
  br i1 %is_in, label %w_eintr, label %fail_wr
w_eintr:
  br label %wstep
wstep:
  %off_n = phi i32 [ %off_a, %adv ], [ %off, %w_eintr ]
  br label %wloop
fail_w0:
  br label %fail_wr_close
fail_wr:
  br label %fail_wr_close
fail_wr_close:
  %w_code = phi i32 [ 28, %fail_w0 ], [ %ew, %fail_wr ]
  %c_f = call i32 @close(i32 %fd)
  br label %unlink_fail
close_mv:
  %c_ok = call i32 @close(i32 %fd)
  %rn = call i32 @rename(ptr %tmp, ptr %path_u8)
  %rok = icmp eq i32 %rn, 0
  br i1 %rok, label %ret1, label %fail_rn
fail_rn:
  %er = call i32 @fs_errno()
  br label %unlink_fail
unlink_fail:
  %saved = phi i32 [ %w_code, %fail_wr_close ], [ %er, %fail_rn ]
  %ul = call i32 @unlink(ptr %tmp)
  call void @fs_store_err(ptr %out_err, i32 %saved)
  ret i32 0
ret1:
  ret i32 1
}

define dso_local i32 @lml_fs_get_env(ptr %name_u8, ptr %out_u8, i32 %cap) minsize optsize nounwind {
entry:
  %ok1 = icmp ne ptr %name_u8, null
  %ok2 = icmp ne ptr %out_u8, null
  %ok3 = icmp sgt i32 %cap, 0
  %a1 = and i1 %ok1, %ok2
  %ok = and i1 %a1, %ok3
  br i1 %ok, label %do_get, label %ret0
do_get:
  store i8 0, ptr %out_u8, align 1
  %v = call ptr @getenv(ptr %name_u8)
  %hv = icmp ne ptr %v, null
  br i1 %hv, label %chk0, label %ret0
chk0:
  %c0 = load i8, ptr %v, align 1
  %nz = icmp ne i8 %c0, 0
  br i1 %nz, label %cp, label %ret0
cp:
  %r = call i32 @lml_str_copy(ptr %out_u8, i32 %cap, ptr %v)
  ret i32 1
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_user_config_dir(ptr %out_u8, i32 %cap) minsize optsize nounwind {
entry:
  %h = call i32 @lml_fs_get_env(ptr @s_fs_env_home, ptr %out_u8, i32 %cap)
  %hh = icmp ne i32 %h, 0
  br i1 %hh, label %add_as, label %ret0
add_as:
  %a = call i32 @lml_str_append(ptr %out_u8, i32 %cap, ptr @s_fs_app_sup)
  ret i32 1
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_user_runtime_dir(ptr %out_u8, i32 %cap) minsize optsize nounwind {
entry:
  %ok1 = icmp ne ptr %out_u8, null
  %ok2 = icmp sgt i32 %cap, 0
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %try_td, label %ret0
try_td:
  %t = call i32 @lml_fs_get_env(ptr @s_fs_env_tmpdir, ptr %out_u8, i32 %cap)
  %ht = icmp ne i32 %t, 0
  br i1 %ht, label %trim_sl, label %use_tmp
trim_sl:
  %len = call i32 @lml_str_len(ptr %out_u8)
  %gt1 = icmp sgt i32 %len, 1
  br i1 %gt1, label %chk_last, label %ret1
chk_last:
  %l1 = sub i32 %len, 1
  %l64 = zext i32 %l1 to i64
  %lp = getelementptr i8, ptr %out_u8, i64 %l64
  %lc = load i8, ptr %lp, align 1
  %is_sl = icmp eq i8 %lc, 47
  br i1 %is_sl, label %drop_sl, label %ret1
drop_sl:
  store i8 0, ptr %lp, align 1
  br label %ret1
use_tmp:
  %c = call i32 @lml_str_copy(ptr %out_u8, i32 %cap, ptr @s_fs_tmp_dir)
  br label %ret1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_exe_path(ptr %out_u8, i32 %cap) minsize optsize nounwind {
entry:
  %sz = alloca i32, align 4
  %ok1 = icmp ne ptr %out_u8, null
  %ok2 = icmp sgt i32 %cap, 1
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %do_get, label %ret0
do_get:
  store i8 0, ptr %out_u8, align 1
  store i32 %cap, ptr %sz, align 4
  %r = call i32 @_NSGetExecutablePath(ptr %out_u8, ptr %sz)
  %ok_r = icmp eq i32 %r, 0
  %res = zext i1 %ok_r to i32
  ret i32 %res
ret0:
  ret i32 0
}
