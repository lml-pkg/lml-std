; lml/fs (macOS backend) -- Arch-independent libSystem.B.dylib filesystem,
; atomic file I/O, streaming FD I/O, environment variables, and standard user dirs.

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
declare i32 @lml_macos_stat(ptr, ptr)

; libSystem.B.dylib POSIX / Darwin imports
declare ptr @__error()
declare ptr @getenv(ptr)
declare i32 @getpid()
declare i32 @access(ptr, i32)
declare i32 @open(ptr, i32, ...)
declare i64 @read(i32, ptr, i64)
declare i64 @write(i32, ptr, i64)
declare i64 @lseek(i32, i64, i32)
declare i32 @close(i32)
declare i32 @mkdir(ptr, i16 zeroext)
declare i32 @fchmod(i32, i16 zeroext)
declare i32 @unlink(ptr)
declare i32 @rmdir(ptr)
declare i32 @rename(ptr, ptr)
declare i32 @_NSGetExecutablePath(ptr, ptr)

@g_fs_tmp_seq = internal global i32 0, align 4

@s_fs_tmp_pfx = private unnamed_addr constant [6 x i8] c".tmp.\00", align 1
@s_fs_env_home = private unnamed_addr constant [5 x i8] c"HOME\00", align 1
@s_fs_env_tmpdir = private unnamed_addr constant [7 x i8] c"TMPDIR\00", align 1
@s_fs_app_sup = private unnamed_addr constant [29 x i8] c"/Library/Application Support\00", align 1
@s_fs_tmp_dir = private unnamed_addr constant [5 x i8] c"/tmp\00", align 1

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
  ; __DARWIN_STRUCT_STAT64 is 144 bytes; allocate 160 bytes aligned to 8.
  %st = alloca [160 x i8], align 8
  %okp = icmp ne ptr %path_u8, null
  br i1 %okp, label %do_stat, label %ret0
do_stat:
  %r = call i32 @lml_macos_stat(ptr %path_u8, ptr %st)
  %ok = icmp eq i32 %r, 0
  br i1 %ok, label %chk_mode, label %ret0
chk_mode:
  ; st_dev(i32) @ 0, st_mode(u16) @ 4 on both x86_64 ($INODE64) and arm64
  %mp = getelementptr i8, ptr %st, i64 4
  %mode = load i16, ptr %mp, align 2
  %ft = and i16 %mode, -4096 ; S_IFMT = 0xF000
  %is_d = icmp eq i16 %ft, 16384 ; S_IFDIR = 0x4000
  %res = zext i1 %is_d to i32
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
  %has_m = icmp sgt i32 %mode, 0
  %use_m32 = select i1 %has_m, i32 %mode, i32 493
  %use_m = trunc i32 %use_m32 to i16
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
  br i1 %is_heap, label %free_ret, label %done_fin
free_ret:
  call void @lml_free(ptr %buf)
  br label %done_fin
done_fin:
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
  br i1 %ok, label %ret1, label %chk_dir
chk_dir:
  ; Darwin unlink() returns EPERM (1) or EISDIR (21) on directories; fall back to rmdir()
  %ev = call i32 @fs_errno()
  %e1 = icmp eq i32 %ev, 1
  %e21 = icmp eq i32 %ev, 21
  %try_rd = or i1 %e1, %e21
  br i1 %try_rd, label %do_rmdir, label %ret0
do_rmdir:
  %r2 = call i32 @rmdir(ptr %path_u8)
  %ok2 = icmp eq i32 %r2, 0
  %res2 = zext i1 %ok2 to i32
  ret i32 %res2
ret1:
  ret i32 1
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

define dso_local i32 @lml_fs_read_file(ptr %path_u8, ptr %out_buf, i32 %max_bytes, ptr captures(address_is_null) %out_err) minsize optsize nounwind {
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
  br label %open_loop
open_loop:
  ; Darwin: O_RDONLY(0) | O_CLOEXEC(0x1000000) = 16777216
  %fd = call i32 (ptr, i32, ...) @open(ptr %path_u8, i32 16777216)
  %bad = icmp slt i32 %fd, 0
  br i1 %bad, label %open_err, label %rloop
open_err:
  %eo = call i32 @fs_errno()
  %is_oin = icmp eq i32 %eo, 4 ; EINTR
  br i1 %is_oin, label %open_loop, label %fail_open
fail_open:
  call void @fs_store_err(ptr %out_err, i32 %eo)
  ret i32 0
rloop:
  %total = phi i32 [ 0, %open_loop ], [ %total_next, %rpush_ok ], [ %total, %r_eintr ]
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

define dso_local i32 @lml_fs_write_file_atomic(ptr %path_u8, ptr %data, i32 %len, i32 %mode, ptr captures(address_is_null) %out_err) minsize optsize nounwind {
entry:
  %tbuf = alloca %struct.LmlByteBuf, align 8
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
  call void @fs_store_err(ptr %out_err, i32 22)
  ret i32 0
prep:
  %has_m = icmp sgt i32 %mode, 0
  %use_m32 = select i1 %has_m, i32 %mode, i32 420
  %use_m16 = trunc i32 %use_m32 to i16
  %pid = call i32 @getpid()
  call void @lml_buf_init(ptr %tbuf)
  %tbp = getelementptr %struct.LmlByteBuf, ptr %tbuf, i64 0, i32 0
  br label %open_try
open_try:
  %attempt = phi i32 [ 0, %prep ], [ %att_next, %open_eexist ]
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
  br i1 %b_ok, label %open_go, label %fail_oom
fail_oom:
  call void @lml_buf_free(ptr %tbuf)
  call void @fs_store_err(ptr %out_err, i32 12) ; ENOMEM
  ret i32 0
open_go:
  %tmp = load ptr, ptr %tbp, align 8
  br label %open_eintr
open_eintr:
  ; Darwin: O_WRONLY(1)|O_NOFOLLOW(256)|O_CREAT(512)|O_EXCL(2048)|O_CLOEXEC(16777216) = 16780033
  %fd = call i32 (ptr, i32, ...) @open(ptr %tmp, i32 16780033, i32 %use_m32)
  %bad = icmp slt i32 %fd, 0
  br i1 %bad, label %open_err, label %chk_chmod
open_err:
  %eo = call i32 @fs_errno()
  %is_in = icmp eq i32 %eo, 4 ; EINTR
  br i1 %is_in, label %open_eintr, label %open_chk_ex
open_chk_ex:
  %is_ex = icmp eq i32 %eo, 17 ; EEXIST
  %can_retry = icmp slt i32 %attempt, 63
  %do_retry = and i1 %is_ex, %can_retry
  br i1 %do_retry, label %open_eexist, label %fail_open
open_eexist:
  %att_next = add i32 %attempt, 1
  br label %open_try
fail_open:
  call void @lml_buf_free(ptr %tbuf)
  call void @fs_store_err(ptr %out_err, i32 %eo)
  ret i32 0
chk_chmod:
  br i1 %has_m, label %do_chmod, label %wloop
do_chmod:
  %cm = call i32 @fchmod(i32 %fd, i16 zeroext %use_m16)
  br label %wloop
wloop:
  %off = phi i32 [ 0, %chk_chmod ], [ 0, %do_chmod ], [ %off_n, %wstep ]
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
  %is_win = icmp eq i32 %ew, 4
  br i1 %is_win, label %w_eintr, label %fail_wr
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
  %c_bad = icmp ne i32 %c_ok, 0
  br i1 %c_bad, label %fail_close, label %do_rename
fail_close:
  %ec = call i32 @fs_errno()
  br label %unlink_fail
do_rename:
  %rn = call i32 @rename(ptr %tmp, ptr %path_u8)
  %rok = icmp eq i32 %rn, 0
  br i1 %rok, label %ret1, label %fail_rn
fail_rn:
  %er = call i32 @fs_errno()
  br label %unlink_fail
unlink_fail:
  %saved = phi i32 [ %w_code, %fail_wr_close ], [ %ec, %fail_close ], [ %er, %fail_rn ]
  %ul = call i32 @unlink(ptr %tmp)
  call void @lml_buf_free(ptr %tbuf)
  call void @fs_store_err(ptr %out_err, i32 %saved)
  ret i32 0
ret1:
  call void @lml_buf_free(ptr %tbuf)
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

; ============================================================================
; Streaming file descriptor I/O (macOS x86_64 & arm64, parity with Linux)
; flags: 0=O_RDONLY, 1=O_WRONLY|O_CREAT|O_TRUNC, 2=O_RDWR|O_CREAT,
;        3=O_WRONLY|O_CREAT|O_APPEND (all opened with O_CLOEXEC)
; mode <= 0 defaults to 0644 (420). Returns fd >= 0 or negative -errno.
; ============================================================================

define dso_local i64 @lml_fs_open(ptr %path, i32 %flags, i32 %mode) nounwind {
entry:
  %null_p = icmp eq ptr %path, null
  %bad_f = icmp ugt i32 %flags, 3
  %bad = or i1 %null_p, %bad_f
  br i1 %bad, label %bad_arg, label %sel_flags
bad_arg:
  ret i64 -22 ; -EINVAL
sel_flags:
  %is_w = icmp eq i32 %flags, 1
  %is_rw = icmp eq i32 %flags, 2
  %is_ap = icmp eq i32 %flags, 3
  ; Darwin: O_CLOEXEC=16777216, O_CREAT=512, O_TRUNC=1024, O_APPEND=8
  %f0 = select i1 %is_w, i32 16778753, i32 16777216 ; O_WRONLY|O_CREAT|O_TRUNC|O_CLOEXEC vs O_RDONLY|O_CLOEXEC
  %f1 = select i1 %is_rw, i32 16777730, i32 %f0     ; O_RDWR|O_CREAT|O_CLOEXEC
  %of = select i1 %is_ap, i32 16777737, i32 %f1     ; O_WRONLY|O_CREAT|O_APPEND|O_CLOEXEC
  %def_m = icmp sle i32 %mode, 0
  %m32 = select i1 %def_m, i32 420, i32 %mode ; 0644
  br label %retry
retry:
  %fd = call i32 (ptr, i32, ...) @open(ptr %path, i32 %of, i32 %m32)
  %neg = icmp slt i32 %fd, 0
  br i1 %neg, label %chk_err, label %ret_ok
chk_err:
  %ev = call i32 @fs_errno()
  %eintr = icmp eq i32 %ev, 4
  br i1 %eintr, label %retry, label %ret_err
ret_err:
  %e64 = zext i32 %ev to i64
  %ne = sub i64 0, %e64
  ret i64 %ne
ret_ok:
  %fd64 = zext i32 %fd to i64
  ret i64 %fd64
}

define dso_local i64 @lml_fs_read(i64 %fd, ptr %buf, i64 %len) nounwind {
entry:
  %bad_fd1 = icmp slt i64 %fd, 0
  %bad_fd2 = icmp sgt i64 %fd, 2147483647
  %bad_buf = icmp eq ptr %buf, null
  %bad_len = icmp slt i64 %len, 0
  %b0 = or i1 %bad_fd1, %bad_fd2
  %b1 = or i1 %bad_buf, %bad_len
  %bad = or i1 %b0, %b1
  br i1 %bad, label %bad_arg, label %chk_zero
bad_arg:
  ret i64 -22 ; -EINVAL
chk_zero:
  %is_z = icmp eq i64 %len, 0
  br i1 %is_z, label %ret_z, label %prep
ret_z:
  ret i64 0
prep:
  %fd32 = trunc i64 %fd to i32
  %big = icmp sgt i64 %len, 1073741824
  %chunk = select i1 %big, i64 1073741824, i64 %len
  br label %loop
loop:
  %r = call i64 @read(i32 %fd32, ptr %buf, i64 %chunk)
  %neg = icmp slt i64 %r, 0
  br i1 %neg, label %chk_err, label %done
chk_err:
  %ev = call i32 @fs_errno()
  %eintr = icmp eq i32 %ev, 4
  br i1 %eintr, label %loop, label %ret_err
ret_err:
  %e64 = zext i32 %ev to i64
  %ne = sub i64 0, %e64
  ret i64 %ne
done:
  ret i64 %r
}

define dso_local i64 @lml_fs_write(i64 %fd, ptr %buf, i64 %len) nounwind {
entry:
  %bad_fd1 = icmp slt i64 %fd, 0
  %bad_fd2 = icmp sgt i64 %fd, 2147483647
  %bad_buf = icmp eq ptr %buf, null
  %bad_len = icmp slt i64 %len, 0
  %b0 = or i1 %bad_fd1, %bad_fd2
  %b1 = or i1 %bad_buf, %bad_len
  %bad = or i1 %b0, %b1
  br i1 %bad, label %bad_arg, label %prep
bad_arg:
  ret i64 -22 ; -EINVAL
prep:
  %fd32 = trunc i64 %fd to i32
  br label %loop
loop:
  %off = phi i64 [ 0, %prep ], [ %off_n, %next ]
  %done = icmp sge i64 %off, %len
  br i1 %done, label %ret_ok, label %do_wr
do_wr:
  %p = getelementptr i8, ptr %buf, i64 %off
  %rem = sub i64 %len, %off
  %big = icmp sgt i64 %rem, 1073741824
  %chunk = select i1 %big, i64 1073741824, i64 %rem
  %r = call i64 @write(i32 %fd32, ptr %p, i64 %chunk)
  %neg = icmp slt i64 %r, 0
  br i1 %neg, label %chk_err, label %chk_zero
chk_err:
  %ev = call i32 @fs_errno()
  %eintr = icmp eq i32 %ev, 4
  br i1 %eintr, label %retry, label %ret_err
retry:
  br label %next
ret_err:
  %e64 = zext i32 %ev to i64
  %ne = sub i64 0, %e64
  ret i64 %ne
chk_zero:
  %is_z = icmp eq i64 %r, 0
  br i1 %is_z, label %ret_zero_wr, label %adv
ret_zero_wr:
  %has_prog = icmp sgt i64 %off, 0
  %zres = select i1 %has_prog, i64 %off, i64 -5 ; partial progress or -EIO
  ret i64 %zres
adv:
  %off_adv = add i64 %off, %r
  br label %next
next:
  %off_n = phi i64 [ %off, %retry ], [ %off_adv, %adv ]
  br label %loop
ret_ok:
  ret i64 %len
}

define dso_local i64 @lml_fs_seek(i64 %fd, i64 %offset, i32 %whence) nounwind {
entry:
  %bad_fd1 = icmp slt i64 %fd, 0
  %bad_fd2 = icmp sgt i64 %fd, 2147483647
  %bad_fd = or i1 %bad_fd1, %bad_fd2
  br i1 %bad_fd, label %bad_fd_ret, label %chk_whence
bad_fd_ret:
  ret i64 -9 ; -EBADF
chk_whence:
  %bad_w = icmp ugt i32 %whence, 2
  br i1 %bad_w, label %bad_w_ret, label %do_seek
bad_w_ret:
  ret i64 -22 ; -EINVAL
do_seek:
  %fd32 = trunc i64 %fd to i32
  %r = call i64 @lseek(i32 %fd32, i64 %offset, i32 %whence)
  %neg = icmp slt i64 %r, 0
  br i1 %neg, label %ret_err, label %done
ret_err:
  %ev = call i32 @fs_errno()
  %e64 = zext i32 %ev to i64
  %ne = sub i64 0, %e64
  ret i64 %ne
done:
  ret i64 %r
}

define dso_local i32 @lml_fs_close(i64 %fd) nounwind {
entry:
  %bad1 = icmp slt i64 %fd, 0
  %bad2 = icmp sgt i64 %fd, 2147483647
  %bad = or i1 %bad1, %bad2
  br i1 %bad, label %ret_bad, label %do_cl
ret_bad:
  ret i32 -9 ; -EBADF
do_cl:
  %fd32 = trunc i64 %fd to i32
  %r = call i32 @close(i32 %fd32)
  %ok = icmp eq i32 %r, 0
  br i1 %ok, label %ret0, label %ret_err
ret_err:
  %ev = call i32 @fs_errno()
  %ne = sub i32 0, %ev
  ret i32 %ne
ret0:
  ret i32 0
}
