; lml/fs (macOS backend) -- Arch-independent libSystem.B.dylib filesystem,
; atomic file I/O, streaming FD I/O, environment variables, and standard user dirs.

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
declare i32 @lml_macos_stat(ptr, ptr)
declare i32 @lml_macos_fstat(i32, ptr)
declare ptr @lml_macos_opendir(ptr)
declare ptr @lml_macos_readdir(ptr)

; libSystem.B.dylib POSIX / Darwin imports
declare ptr @__error()
declare hidden i32 @lml_env_key_len(ptr captures(address_is_null)) nounwind memory(argmem: read)
declare ptr @getenv(ptr)
declare i32 @getpid()
declare i32 @access(ptr, i32)
declare i32 @open(ptr, i32, ...)
declare i64 @read(i32, ptr, i64)
declare i64 @write(i32, ptr, i64)
declare i64 @lseek(i32, i64, i32)
declare i32 @close(i32)
declare i32 @closedir(ptr)
declare i32 @dirfd(ptr)
declare i32 @lstat(ptr, ptr)
declare i32 @fstatat(i32, ptr, ptr, i32)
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

define internal i32 @fs_errno() nounwind {
entry:
  %ep = call ptr @__error()
  %ev = load i32, ptr %ep, align 4
  ret i32 %ev
}

; API: Return 1 if the UTF-8 path exists, 0 otherwise. Not an atomic precondition for a later open.
define dso_local i32 @lml_fs_exists(ptr %path_u8) nounwind {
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

define internal i32 @fs_is_kind(ptr %path_u8, i1 %directory) nounwind {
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
  ; st_dev(i32) @ 0, st_mode(u16) @ 4 on arm64 macOS
  %mp = getelementptr i8, ptr %st, i64 4
  %mode = load i16, ptr %mp, align 2
  %ft = and i16 %mode, -4096 ; S_IFMT = 0xF000
  %want = select i1 %directory, i16 16384, i16 -32768 ; S_IFDIR or S_IFREG
  %is_d = icmp eq i16 %ft, %want
  %res = zext i1 %is_d to i32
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

; API: Remove the specified UTF-8 path, not a recursive tree. Check for success (1).
define dso_local i32 @lml_fs_remove(ptr %path_u8) nounwind {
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

; API: Rename a UTF-8 path to its destination. Check for 1; cross-device moves can fail.
define dso_local i32 @lml_fs_rename(ptr %src_u8, ptr %dst_u8) nounwind {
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

; Negative: not known to be a regular file. Zero: regular, no size hint.
; Generic readers accept both and stream until EOF.
define internal i64 @fs_size_hint(i32 %fd) nounwind {
entry:
  %st = alloca [160 x i8], align 8
  ; __DARWIN_STRUCT_STAT64: st_mode (u16) @ 4, st_size (i64) @ 96
  %sr = call i32 @lml_macos_fstat(i32 %fd, ptr %st)
  %sr_ok = icmp eq i32 %sr, 0
  br i1 %sr_ok, label %chk_reg, label %unknown

chk_reg:
  %mp = getelementptr i8, ptr %st, i64 4
  %mode = load i16, ptr %mp, align 2
  %ft = and i16 %mode, -4096 ; S_IFMT = 0xF000
  %is_reg = icmp eq i16 %ft, -32768 ; S_IFREG = 0x8000
  %szp = getelementptr i8, ptr %st, i64 96
  %fsz = load i64, ptr %szp, align 8
  %pos_sz = icmp sgt i64 %fsz, 0
  %use_reg = and i1 %is_reg, %pos_sz
  %hint = select i1 %use_reg, i64 %fsz, i64 0
  %result = select i1 %is_reg, i64 %hint, i64 -1
  ret i64 %result
unknown:
  ret i64 -1
}

; API: Append at most max_bytes to an initialized ByteBuf. Check for 1; on 0 inspect the optional OS error. Clear first to replace.
define dso_local i32 @lml_fs_read_file_append_to_buf(ptr %path_u8, ptr %out_buf, i32 %max_bytes, ptr captures(address_is_null) %out_err) nounwind {
entry:
  %probe = alloca i8, align 1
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
  br i1 %bad, label %open_err, label %stat_fd
open_err:
  %eo = call i32 @fs_errno()
  %is_oin = icmp eq i32 %eo, 4 ; EINTR
  br i1 %is_oin, label %open_loop, label %fail_open
fail_open:
  call void @fs_store_err(ptr %out_err, i32 %eo)
  ret i32 0

stat_fd:
  %fsz = call i64 @fs_size_hint(i32 %fd)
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
  %pn = call i64 @read(i32 %fd, ptr %probe, i64 1)
  %p_eof = icmp eq i64 %pn, 0
  br i1 %p_eof, label %ok_close, label %chk_perr
chk_perr:
  %p_neg = icmp slt i64 %pn, 0
  br i1 %p_neg, label %chk_pintr, label %probe_data
chk_pintr:
  %pe = call i32 @fs_errno()
  %p_in = icmp eq i32 %pe, 4
  br i1 %p_in, label %probe_eof, label %fail_read_p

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
  br i1 %has_sp, label %do_read_prep, label %check_full
check_full:
  %full = icmp eq i32 %buf_cap, %need_min
  br i1 %full, label %probe_eof, label %grow_space

grow_space:
  %gt_rem = icmp sgt i32 %chunk_lim, %rem
  %want_g = select i1 %gt_rem, i32 %rem, i32 %chunk_lim
  %gok = call i32 @lml_buf_reserve_additional(ptr %out_buf, i32 %want_g)
  %ggood = icmp ne i32 %gok, 0
  br i1 %ggood, label %do_read_prep, label %fail_oom

do_read_prep:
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
  %tr64 = zext i32 %to_read to i64
  br label %read_retry

read_retry:
  %n = call i64 @read(i32 %fd, ptr %dst, i64 %tr64)
  %eof = icmp eq i64 %n, 0
  br i1 %eof, label %eof_term, label %chk_err
chk_err:
  %neg = icmp slt i64 %n, 0
  br i1 %neg, label %chk_intr, label %r_adv
chk_intr:
  %er = call i32 @fs_errno()
  %is_in = icmp eq i32 %er, 4
  br i1 %is_in, label %read_retry, label %fail_read_r
r_adv:
  %n32 = trunc i64 %n to i32
  %new_len = add i32 %cur_len, %n32
  store i32 %new_len, ptr %p_len, align 4
  %nl64 = sext i32 %new_len to i64
  %nul_p = getelementptr i8, ptr %data, i64 %nl64
  store i8 0, ptr %nul_p, align 1
  %total_next = add i32 %total, %n32
  br label %rloop

eof_term:
  store i8 0, ptr %dst, align 1
  br label %ok_close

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
fail_read_p:
  br label %fail_read
fail_read_r:
  br label %fail_read
fail_read:
  %er_fin = phi i32 [ %pe, %fail_read_p ], [ %er, %fail_read_r ]
  %c4 = call i32 @close(i32 %fd)
  call void @fs_store_err(ptr %out_err, i32 %er_fin)
  ret i32 0
}

; API: Replace via a temporary file. Returns 1 on success, 0 on failure; optional OS error is not a byte count.
define dso_local i32 @lml_fs_write_file_atomic(ptr %path_u8, ptr %data, i32 %len, i32 %mode, ptr captures(address_is_null) %out_err) nounwind {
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
  br i1 %bad, label %open_err, label %wloop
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
wloop:
  %off = phi i32 [ 0, %open_eintr ], [ %off_n, %wstep ]
  %done = icmp sge i32 %off, %len
  br i1 %done, label %chk_chmod, label %do_wr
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
chk_chmod:
  br i1 %has_m, label %do_chmod, label %close_mv
do_chmod:
  %cm = call i32 @fchmod(i32 %fd, i16 zeroext %use_m16)
  %cm_ok = icmp eq i32 %cm, 0
  br i1 %cm_ok, label %close_mv, label %fail_chmod
fail_chmod:
  %cm_err = call i32 @fs_errno()
  br label %fail_wr_close
fail_w0:
  br label %fail_wr_close
fail_wr:
  br label %fail_wr_close
fail_wr_close:
  %w_code = phi i32 [ 28, %fail_w0 ], [ %ew, %fail_wr ], [ %cm_err, %fail_chmod ]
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

declare hidden i32 @lml_fs_copy_env(ptr captures(address_is_null), i32, ptr captures(address_is_null), ptr captures(address_is_null), i1) nounwind memory(argmem: readwrite)

; API: Copy a complete UTF-8 environment value including NUL, even when empty. Return 0 for an empty name, a name containing "=", a missing variable or insufficient space.
define dso_local i32 @lml_fs_get_env(ptr %name_u8, ptr %out_u8, i32 %cap) nounwind {
entry:
  %len = call i32 @lml_env_key_len(ptr %name_u8)
  %valid = icmp sgt i32 %len, 0
  br i1 %valid, label %lookup, label %copy
lookup:
  %value = call ptr @getenv(ptr %name_u8)
  br label %copy
copy:
  %v = phi ptr [ null, %entry ], [ %value, %lookup ]
  %r = call i32 @lml_fs_copy_env(ptr %out_u8, i32 %cap, ptr %v, ptr null, i1 false)
  ret i32 %r
}

; API: Write the user configuration directory to cap UTF-8 bytes including NUL. Returns 1 on success, not a descriptor.
define dso_local i32 @lml_fs_user_config_dir(ptr %out_u8, i32 %cap) nounwind {
entry:
  %home = call ptr @getenv(ptr @s_fs_env_home)
  %r = call i32 @lml_fs_copy_env(ptr %out_u8, i32 %cap, ptr %home, ptr @s_fs_app_sup, i1 false)
  ret i32 %r
}

; API: Write the user runtime directory to cap UTF-8 bytes including NUL. Returns 0 if unavailable or too long.
define dso_local i32 @lml_fs_user_runtime_dir(ptr %out_u8, i32 %cap) nounwind {
entry:
  %tmp = call ptr @getenv(ptr @s_fs_env_tmpdir)
  %len = call i32 @lml_str_len(ptr %tmp)
  %empty = icmp eq i32 %len, 0
  %v = select i1 %empty, ptr @s_fs_tmp_dir, ptr %tmp
  %r = call i32 @lml_fs_copy_env(ptr %out_u8, i32 %cap, ptr %v, ptr null, i1 true)
  ret i32 %r
}

declare ptr @getcwd(ptr, i64)

; Return UTF-8 byte count excluding NUL; clear writable output on failure.
; API: Copy the current working directory including NUL. Return the UTF-8 byte length excluding NUL, or 0 on failure.
define dso_local i32 @lml_fs_get_cwd(ptr %out_u8, i32 %cap) nounwind {
entry:
  %present = icmp ne ptr %out_u8, null
  br i1 %present, label %query, label %ret0
query:
  %bad = icmp sle i32 %cap, 1
  br i1 %bad, label %fail, label %do_call
do_call:
  %c64 = zext i32 %cap to i64
  %r = call ptr @getcwd(ptr %out_u8, i64 %c64)
  %ok = icmp ne ptr %r, null
  br i1 %ok, label %good, label %fail
good:
  %n = call i32 @lml_str_len(ptr %out_u8)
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
; Streaming file descriptor I/O (macOS arm64, parity with Linux)
; flags: 0=O_RDONLY, 1=O_WRONLY|O_CREAT|O_TRUNC, 2=O_RDWR|O_CREAT,
;        3=O_WRONLY|O_CREAT|O_APPEND (all opened with O_CLOEXEC)
; mode <= 0 defaults to 0644 (420). Returns fd >= 0 or negative -errno.
; ============================================================================

define internal i64 @fs_open(ptr %path, i32 %flags, i32 %mode, i1 %regular) nounwind {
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
  %flags0 = select i1 %is_ap, i32 16777737, i32 %f1     ; O_WRONLY|O_CREAT|O_APPEND|O_CLOEXEC
  %of = select i1 %regular, i32 16777220, i32 %flags0 ; O_RDONLY | O_NONBLOCK | O_CLOEXEC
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

; API: Use modes 0=read, 1=truncate, 2=read/write-create, 3=append. On success close the returned descriptor with `lml_fs_close`.
define dso_local i64 @lml_fs_open(ptr %path, i32 %flags, i32 %mode) nounwind {
entry:
  %fd = call i64 @fs_open(ptr %path, i32 %flags, i32 %mode, i1 false)
  ret i64 %fd
}

; Never wait for a FIFO writer. Check the open descriptor, not the path.
; API: Open a regular file for reading. Check failure before use and release the handle with `lml_fs_close`.
define dso_local i64 @lml_fs_open_regular(ptr %path) nounwind {
entry:
  %fd = call i64 @fs_open(ptr %path, i32 0, i32 0, i1 true)
  %bad = icmp slt i64 %fd, 0
  br i1 %bad, label %done, label %check
check:
  %fd32 = trunc i64 %fd to i32
  %hint = call i64 @fs_size_hint(i32 %fd32)
  %regular = icmp sge i64 %hint, 0
  br i1 %regular, label %done, label %reject
reject:
  %closed = call i32 @lml_fs_close(i64 %fd)
  ret i64 -22
done:
  ret i64 %fd
}

; API: Read up to len bytes; return bytes read, zero at EOF, or a negative error. A short read is not necessarily EOF.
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

; API: Write len bytes; return bytes transferred, possibly partial, or a negative error before progress. Caller retains the descriptor.
define dso_local i64 @lml_fs_write(i64 %fd, ptr %buf, i64 %len) nounwind {
entry:
  %result = call i64 @lml_fs_write_loop(i64 %fd, ptr %buf, i64 %len, i1 true, ptr null)
  ret i64 %result
}

; Whole-file callers need the terminal error, streaming callers need progress.
define hidden i64 @lml_fs_write_loop(i64 %fd, ptr %buf, i64 %len, i1 %partial, ptr captures(address_is_null) %progress) nounwind {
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
  br label %failed
chk_zero:
  %is_z = icmp eq i64 %r, 0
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
  %off_adv = add i64 %off, %r
  br label %next
next:
  %off_n = phi i64 [ %off, %retry ], [ %off_adv, %adv ]
  br label %loop
ret_ok:
  ret i64 %len
}

; API: Reposition by a signed byte offset relative to whence. Check for a negative result before using the position.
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

; API: Release a descriptor once. Check the close status, including after successful writes.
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

; ============================================================================
; 64-Bit Whole-File I/O & Directory Listing (macOS)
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
  %fd32 = trunc i64 %fd to i32
  %hint = call i64 @fs_size_hint(i32 %fd32)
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
  %st = alloca [160 x i8], align 8
  %p_null = icmp eq ptr %dir_path, null
  %c_null = icmp eq ptr %cb, null
  %bad = or i1 %p_null, %c_null
  br i1 %bad, label %ret_inval, label %open_d
ret_inval:
  ret i32 -22 ; -EINVAL
open_d:
  %dirp = call ptr @lml_macos_opendir(ptr %dir_path)
  %dnull = icmp eq ptr %dirp, null
  br i1 %dnull, label %ret_open_err, label %loop
ret_open_err:
  %eo = call i32 @fs_errno()
  %neo = sub i32 0, %eo
  ret i32 %neo
loop:
  %errno_p = call ptr @__error()
  store i32 0, ptr %errno_p, align 4
  %ent = call ptr @lml_macos_readdir(ptr %dirp)
  %enull = icmp eq ptr %ent, null
  br i1 %enull, label %read_end, label %chk_dots
chk_dots:
  ; __DARWIN_STRUCT_DIRENTRY: d_type(u8) @ 20, d_name @ 21
  %dname = getelementptr i8, ptr %ent, i64 21
  %c0 = load i8, ptr %dname, align 1
  %is_dot0 = icmp eq i8 %c0, 46
  br i1 %is_dot0, label %chk_dot1, label %get_type
chk_dot1:
  %p1 = getelementptr i8, ptr %dname, i64 1
  %c1 = load i8, ptr %p1, align 1
  %is_single = icmp eq i8 %c1, 0
  br i1 %is_single, label %loop, label %chk_dot2
chk_dot2:
  %is_d1 = icmp eq i8 %c1, 46
  br i1 %is_d1, label %chk_dot3, label %get_type
chk_dot3:
  %p2 = getelementptr i8, ptr %dname, i64 2
  %c2 = load i8, ptr %p2, align 1
  %is_double = icmp eq i8 %c2, 0
  br i1 %is_double, label %loop, label %get_type
get_type:
  %dtp = getelementptr i8, ptr %ent, i64 20
  %dtype = load i8, ptr %dtp, align 1
  %is_unk = icmp eq i8 %dtype, 0 ; DT_UNKNOWN
  br i1 %is_unk, label %stat_unk, label %known_type
known_type:
  %is_d_k = icmp eq i8 %dtype, 4 ; DT_DIR
  %isdir_k = zext i1 %is_d_k to i32
  br label %invoke_cb
stat_unk:
  %dfd = call i32 @dirfd(ptr %dirp)
  %invalid = icmp slt i32 %dfd, 0
  br i1 %invalid, label %stat_error, label %stat_at
stat_at:
  %sr = call i32 @fstatat(i32 %dfd, ptr %dname, ptr %st, i32 32) ; AT_SYMLINK_NOFOLLOW
  %failed = icmp ne i32 %sr, 0
  br i1 %failed, label %stat_error, label %stat_ok
stat_ok:
  %mp = getelementptr i8, ptr %st, i64 4
  %mode = load i16, ptr %mp, align 2
  %type = and i16 %mode, -4096
  %is_d_u = icmp eq i16 %type, 16384
  %isdir_u = zext i1 %is_d_u to i32
  br label %invoke_cb
invoke_cb:
  %is_dir = phi i32 [ %isdir_k, %known_type ], [ %isdir_u, %stat_ok ]
  %stop = call i32 %cb(ptr %dname, i32 %is_dir, ptr %ctx)
  %do_stop = icmp ne i32 %stop, 0
  br i1 %do_stop, label %done, label %loop
read_end:
  ; Zero means EOF, otherwise preserve the error across closedir.
  %read_errno = load i32, ptr %errno_p, align 4
  %read_result = sub i32 0, %read_errno
  br label %done
stat_error:
  %stat_errno = call i32 @fs_errno()
  %stat_result = sub i32 0, %stat_errno
  br label %done
done:
  %result = phi i32 [ 0, %invoke_cb ], [ %read_result, %read_end ], [ %stat_result, %stat_error ]
  %cl = call i32 @closedir(ptr %dirp)
  ret i32 %result
}

; Null path selects a borrowed descriptor. Preserve the output on failure.
define hidden i32 @lml_fs_query(ptr %path, i64 %fd, i32 %follow, ptr %info, ptr captures(address_is_null) %os_error) nounwind {
entry:
  %st = alloca [256 x i8], align 8
  %by_fd = icmp eq ptr %path, null
  %bad_fd = icmp ugt i64 %fd, 2147483647
  %invalid = and i1 %by_fd, %bad_fd
  %no_out = icmp eq ptr %info, null
  %bad = or i1 %invalid, %no_out
  %nofollow = icmp eq i32 %follow, 0
  br i1 %bad, label %reject, label %query
reject:
  call void @fs_store_err(ptr %os_error, i32 22)
  ret i32 -1
query:
  %fd32 = trunc i64 %fd to i32
  br label %retry
retry:
  br i1 %by_fd, label %handle, label %name
handle:
  %fr = call i32 @lml_macos_fstat(i32 %fd32, ptr %st)
  br label %check
name:
  br i1 %nofollow, label %link, label %target
link:
  %lr = call i32 @lstat(ptr %path, ptr %st)
  br label %check
target:
  %sr = call i32 @lml_macos_stat(ptr %path, ptr %st)
  br label %check
check:
  %r = phi i32 [ %fr, %handle ], [ %lr, %link ], [ %sr, %target ]
  %ok = icmp eq i32 %r, 0
  br i1 %ok, label %decode, label %error
error:
  %err = call i32 @fs_errno()
  %intr = icmp eq i32 %err, 4
  br i1 %intr, label %retry, label %failed
failed:
  call void @fs_store_err(ptr %os_error, i32 %err)
  %missing = icmp eq i32 %err, 2
  %notdir = icmp eq i32 %err, 20
  %absent = or i1 %missing, %notdir
  %use_missing = select i1 %by_fd, i1 false, i1 %absent
  %result = select i1 %use_missing, i32 0, i32 -1
  ret i32 %result
decode:
  %mp = getelementptr i8, ptr %st, i32 4
  %mode = load i16, ptr %mp, align 2
  %type = and i16 %mode, -4096
  %regular = icmp eq i16 %type, -32768
  %dir = icmp eq i16 %type, 16384
  %link_type = icmp eq i16 %type, -24576
  %other = select i1 %link_type, i32 3, i32 4
  %nonfile = select i1 %dir, i32 2, i32 %other
  %kind = select i1 %regular, i32 1, i32 %nonfile
  %sp = getelementptr i8, ptr %st, i32 96
  %tp = getelementptr i8, ptr %st, i32 48
  %np = getelementptr i8, ptr %st, i32 56
  %bytes = load i64, ptr %sp, align 8
  %seconds = load i64, ptr %tp, align 8
  %nanos = load i32, ptr %np, align 4
  %size = select i1 %regular, i64 %bytes, i64 -1
  %r0 = insertvalue %struct.LmlFileInfo poison, i32 %kind, 0
  %r1 = insertvalue %struct.LmlFileInfo %r0, i32 %nanos, 1
  %r2 = insertvalue %struct.LmlFileInfo %r1, i64 %size, 2
  %r3 = insertvalue %struct.LmlFileInfo %r2, i64 %seconds, 3
  store %struct.LmlFileInfo %r3, ptr %info, align 8
  call void @fs_store_err(ptr %os_error, i32 0)
  ret i32 1
}
