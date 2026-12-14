; lml/fs (Linux backend) -- Zero-libc filesystem, atomic file I/O, environment,
; and standard user directories via direct Linux kernel syscalls (@lml_sys1..5).
; Works identically in both static zero-libc and dynamic allowCrt binaries
; (env lookup uses @lml_os_envp first, falling back to /proc/self/environ).

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlByteBuf64 = type { ptr, i64, i64 }

; lml/core imports
declare ptr @memset(ptr, i32, i64)
declare ptr @lml_alloc(i64)
declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare void @lml_buf_init(ptr)
declare void @lml_buf_clear(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_reserve(ptr, i32)
declare i32 @lml_buf_push_u8(ptr, i8)
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare i32 @lml_buf_push_cstr(ptr, ptr)
declare i32 @lml_buf_push_u32_dec(ptr, i32)
declare void @lml_buf64_init(ptr)
declare void @lml_buf64_free(ptr)
declare i32 @lml_buf64_reserve(ptr, i64)
declare i32 @lml_str_len(ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)
declare i32 @lml_str_append(ptr, i32, ptr)
declare ptr @lml_os_envp()
@environ = extern_weak global ptr
declare i32 @lml_sys_o_directory()
declare i64 @lml_sys1(i32, i64)
declare i64 @lml_sys2(i32, i64, i64)
declare i64 @lml_sys3(i32, i64, i64, i64)
declare i64 @lml_sys4(i32, i64, i64, i64, i64)
declare i64 @lml_sys5(i32, i64, i64, i64, i64, i64)

@g_fs_tmp_seq = internal global i32 0, align 4

@s_fs_tmp_pfx = private unnamed_addr constant [6 x i8] c".tmp.\00", align 1
@s_fs_proc_self = private unnamed_addr constant [11 x i8] c"/proc/self\00", align 1
@s_fs_proc_env = private unnamed_addr constant [19 x i8] c"/proc/self/environ\00", align 1
@s_fs_proc_exe = private unnamed_addr constant [15 x i8] c"/proc/self/exe\00", align 1
@s_fs_env_xdg_cfg = private unnamed_addr constant [16 x i8] c"XDG_CONFIG_HOME\00", align 1
@s_fs_env_xdg_run = private unnamed_addr constant [16 x i8] c"XDG_RUNTIME_DIR\00", align 1
@s_fs_env_home = private unnamed_addr constant [5 x i8] c"HOME\00", align 1
@s_fs_dot_cfg = private unnamed_addr constant [9 x i8] c"/.config\00", align 1
@s_fs_tmp_dir = private unnamed_addr constant [5 x i8] c"/tmp\00", align 1
@s_fs_empty = private unnamed_addr constant [1 x i8] c"\00", align 1

; ============================================================================
; Internal Helpers
; ============================================================================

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

; Populate buf with decimal PID via readlink("/proc/self"), falling back to "0".
define internal void @fs_pid_str(ptr %buf, i32 %cap) minsize optsize nounwind {
entry:
  %pi = ptrtoint ptr @s_fs_proc_self to i64
  %bi = ptrtoint ptr %buf to i64
  %m1 = sub i32 %cap, 1
  %m64 = zext i32 %m1 to i64
  ; sys 21 = readlinkat(AT_FDCWD=-100, "/proc/self", buf, cap-1)
  %n = call i64 @lml_sys4(i32 21, i64 -100, i64 %pi, i64 %bi, i64 %m64)
  %err = icmp ugt i64 %n, -4096
  %pos = icmp sgt i64 %n, 0
  %not_err = xor i1 %err, true
  %ok = and i1 %not_err, %pos
  br i1 %ok, label %term, label %fallback
term:
  %np = getelementptr i8, ptr %buf, i64 %n
  store i8 0, ptr %np, align 1
  ret void
fallback:
  store i8 48, ptr %buf, align 1
  %p1 = getelementptr i8, ptr %buf, i64 1
  store i8 0, ptr %p1, align 1
  ret void
}

; Matches NUL-terminated entry "KEY=VALUE" against key name_u8 of length nlen.
; Returns pointer to VALUE if matched and non-empty, else null.
define internal ptr @fs_match_env_entry(ptr %entry_s, ptr captures(none) %name_u8, i32 %nlen) minsize optsize nounwind memory(read) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %next ]
  %done = icmp sge i32 %i, %nlen
  br i1 %done, label %chk_eq, label %cmp
cmp:
  %i64 = zext i32 %i to i64
  %ep = getelementptr i8, ptr %entry_s, i64 %i64
  %np = getelementptr i8, ptr %name_u8, i64 %i64
  %ec = load i8, ptr %ep, align 1
  %nc = load i8, ptr %np, align 1
  %same = icmp eq i8 %ec, %nc
  br i1 %same, label %next, label %no
next:
  %i1 = add i32 %i, 1
  br label %loop
chk_eq:
  %n64 = zext i32 %nlen to i64
  %eqp = getelementptr i8, ptr %entry_s, i64 %n64
  %eqc = load i8, ptr %eqp, align 1
  %is_eq = icmp eq i8 %eqc, 61 ; '='
  br i1 %is_eq, label %chk_val, label %no
chk_val:
  %v64 = add i64 %n64, 1
  %vp = getelementptr i8, ptr %entry_s, i64 %v64
  %v0 = load i8, ptr %vp, align 1
  %has_v = icmp ne i8 %v0, 0
  br i1 %has_v, label %yes, label %no
yes:
  ret ptr %vp
no:
  ret ptr null
}

; ============================================================================
; Metadata & Directory Operations
; ============================================================================

define dso_local i32 @lml_fs_exists(ptr %path_u8) minsize optsize nounwind {
entry:
  %stx = alloca [256 x i8], align 8
  %okp = icmp ne ptr %path_u8, null
  br i1 %okp, label %do_stat, label %ret0
do_stat:
  %z = call ptr @memset(ptr %stx, i32 0, i64 256)
  %pi = ptrtoint ptr %path_u8 to i64
  %si = ptrtoint ptr %stx to i64
  ; sys 19 = statx(AT_FDCWD=-100, path, flags=0, mask=STATX_TYPE(1), stx)
  %r = call i64 @lml_sys5(i32 19, i64 -100, i64 %pi, i64 0, i64 1, i64 %si)
  %ok = icmp eq i64 %r, 0
  %res = zext i1 %ok to i32
  ret i32 %res
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_is_dir(ptr %path_u8) minsize optsize nounwind {
entry:
  %stx = alloca [256 x i8], align 8
  %okp = icmp ne ptr %path_u8, null
  br i1 %okp, label %do_stat, label %ret0
do_stat:
  %z = call ptr @memset(ptr %stx, i32 0, i64 256)
  %pi = ptrtoint ptr %path_u8 to i64
  %si = ptrtoint ptr %stx to i64
  %r = call i64 @lml_sys5(i32 19, i64 -100, i64 %pi, i64 0, i64 1, i64 %si)
  %ok = icmp eq i64 %r, 0
  br i1 %ok, label %chk_mode, label %ret0
chk_mode:
  ; struct statx.stx_mode (u16) @ offset 28
  %mp = getelementptr i8, ptr %stx, i64 28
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
  %use_m32 = select i1 %has_m, i32 %mode, i32 493 ; 0755
  %use_m = zext i32 %use_m32 to i64
  %bi = ptrtoint ptr %buf to i64
  br label %loop
loop:
  %i = phi i32 [ 1, %walk ], [ %i1, %next ]
  %end = icmp sgt i32 %i, %len
  br i1 %end, label %chk_final, label %inspect
inspect:
  %i64 = zext i32 %i to i64
  %cp = getelementptr i8, ptr %buf, i64 %i64
  %c = load i8, ptr %cp, align 1
  %is_sl = icmp eq i8 %c, 47 ; '/'
  %is_nul = icmp eq i8 %c, 0
  %at_b = or i1 %is_sl, %is_nul
  br i1 %at_b, label %do_mk, label %next
do_mk:
  store i8 0, ptr %cp, align 1
  ; sys 14 = mkdirat(AT_FDCWD=-100, path, mode)
  %mr = call i64 @lml_sys3(i32 14, i64 -100, i64 %bi, i64 %use_m)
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
  %pi = ptrtoint ptr %path_u8 to i64
  ; sys 15 = unlinkat(AT_FDCWD=-100, path, flags=0)
  %r = call i64 @lml_sys3(i32 15, i64 -100, i64 %pi, i64 0)
  %ok = icmp eq i64 %r, 0
  br i1 %ok, label %ret1, label %chk_dir
chk_dir:
  ; If EISDIR (-21), retry with AT_REMOVEDIR (0x200 = 512) matching POSIX remove()
  %is_dir = icmp eq i64 %r, -21
  br i1 %is_dir, label %do_rmdir, label %ret0
do_rmdir:
  %r2 = call i64 @lml_sys3(i32 15, i64 -100, i64 %pi, i64 512)
  %ok2 = icmp eq i64 %r2, 0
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
  %si = ptrtoint ptr %src_u8 to i64
  %di = ptrtoint ptr %dst_u8 to i64
  ; sys 18 = renameat2(AT_FDCWD, src, AT_FDCWD, dst, flags=0)
  %r = call i64 @lml_sys5(i32 18, i64 -100, i64 %si, i64 -100, i64 %di, i64 0)
  %good = icmp eq i64 %r, 0
  %res = zext i1 %good to i32
  ret i32 %res
ret0:
  ret i32 0
}

; ============================================================================
; File I/O (Capped Read + Atomic Write + 64-bit Whole-File & Dir Listing)
; ============================================================================

define dso_local i32 @lml_fs_read_file(ptr %path_u8, ptr %out_buf, i32 %max_bytes, ptr captures(address_is_null) %out_err) nounwind {
entry:
  %stx = alloca [256 x i8], align 8
  %probe = alloca i8, align 1
  call void @fs_store_err(ptr %out_err, i32 0)
  %ok1 = icmp ne ptr %path_u8, null
  %ok2 = icmp ne ptr %out_buf, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %do_open, label %fail_inval
fail_inval:
  call void @fs_store_err(ptr %out_err, i32 22) ; EINVAL
  ret i32 0
do_open:
  %has_cap = icmp sgt i32 %max_bytes, 0
  %cap = select i1 %has_cap, i32 %max_bytes, i32 67108864 ; 64 MiB default
  %pi = ptrtoint ptr %path_u8 to i64
  br label %open_loop
open_loop:
  ; sys 13 = openat(AT_FDCWD=-100, path, O_RDONLY|O_CLOEXEC=524288, 0)
  %fdr = call i64 @lml_sys4(i32 13, i64 -100, i64 %pi, i64 524288, i64 0)
  %is_oin = icmp eq i64 %fdr, -4 ; -EINTR
  br i1 %is_oin, label %open_loop, label %open_chk
open_chk:
  %bad_fd = icmp ugt i64 %fdr, -4096
  br i1 %bad_fd, label %fail_open, label %stat_fd
fail_open:
  %eo64 = sub i64 0, %fdr
  %eo = trunc i64 %eo64 to i32
  call void @fs_store_err(ptr %out_err, i32 %eo)
  ret i32 0

stat_fd:
  ; Query file size on open fd: statx(fd, "", AT_EMPTY_PATH=4096, STATX_TYPE|STATX_SIZE=513, &stx)
  %zst = call ptr @memset(ptr %stx, i32 0, i64 256)
  %ei = ptrtoint ptr @s_fs_empty to i64
  %si = ptrtoint ptr %stx to i64
  %sr = call i64 @lml_sys5(i32 19, i64 %fdr, i64 %ei, i64 4096, i64 513, i64 %si)
  %sr_ok = icmp eq i64 %sr, 0
  br i1 %sr_ok, label %chk_reg, label %rinit_stream

chk_reg:
  %mask = load i32, ptr %stx, align 4
  %has_ms = and i32 %mask, 513
  %ms_ok = icmp eq i32 %has_ms, 513
  %mp = getelementptr i8, ptr %stx, i64 28
  %mode = load i16, ptr %mp, align 2
  %ft = and i16 %mode, -4096 ; S_IFMT = 0xF000
  %is_reg = icmp eq i16 %ft, -32768 ; S_IFREG = 0x8000
  %szp = getelementptr i8, ptr %stx, i64 40
  %fsz = load i64, ptr %szp, align 8
  %pos_sz = icmp sgt i64 %fsz, 0
  %r0 = and i1 %ms_ok, %is_reg
  %use_reg = and i1 %r0, %pos_sz
  br i1 %use_reg, label %reg_chk_cap, label %rinit_stream

reg_chk_cap:
  %cap64 = zext i32 %cap to i64
  %too_big = icmp ugt i64 %fsz, %cap64
  br i1 %too_big, label %fail_big, label %reg_reserve

reg_reserve:
  %fsz32 = trunc i64 %fsz to i32
  %res_ok = call i32 @lml_buf_reserve(ptr %out_buf, i32 %fsz32)
  %res_good = icmp ne i32 %res_ok, 0
  br i1 %res_good, label %rinit_reg, label %fail_oom

rinit_reg:
  br label %rinit
rinit_stream:
  br label %rinit

rinit:
  ; Regular files read directly in 256 KiB chunks; pipes /proc/0-size files fall back to 64 KiB chunks.
  %chunk_lim = phi i32 [ 262144, %rinit_reg ], [ 65536, %rinit_stream ]
  %p_data = getelementptr %struct.LmlByteBuf, ptr %out_buf, i64 0, i32 0
  %p_len = getelementptr %struct.LmlByteBuf, ptr %out_buf, i64 0, i32 1
  %p_cap = getelementptr %struct.LmlByteBuf, ptr %out_buf, i64 0, i32 2
  %probe_i = ptrtoint ptr %probe to i64
  br label %rloop

rloop:
  %total = phi i32 [ 0, %rinit ], [ %total_next, %r_adv ]
  %rem = sub i32 %cap, %total
  %at_cap = icmp sle i32 %rem, 0
  br i1 %at_cap, label %probe_eof, label %ensure_space

probe_eof:
  %pn = call i64 @lml_sys3(i32 0, i64 %fdr, i64 %probe_i, i64 1)
  %p_eof = icmp eq i64 %pn, 0
  br i1 %p_eof, label %ok_close, label %chk_perr
chk_perr:
  %p_err = icmp ugt i64 %pn, -4096
  br i1 %p_err, label %chk_pintr, label %fail_big
chk_pintr:
  %pe64 = sub i64 0, %pn
  %pe = trunc i64 %pe64 to i32
  %p_in = icmp eq i32 %pe, 4
  br i1 %p_in, label %probe_eof, label %fail_read_p

ensure_space:
  %cur_len = load i32, ptr %p_len, align 4
  %buf_cap = load i32, ptr %p_cap, align 4
  %need_min = add i32 %cur_len, 1
  %has_sp = icmp sgt i32 %buf_cap, %need_min
  br i1 %has_sp, label %do_read_prep, label %grow_space

grow_space:
  %gt_rem = icmp sgt i32 %chunk_lim, %rem
  %want_g = select i1 %gt_rem, i32 %rem, i32 %chunk_lim
  %gok = call i32 @lml_buf_reserve(ptr %out_buf, i32 %want_g)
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
  %di = ptrtoint ptr %dst to i64
  %tr64 = zext i32 %to_read to i64
  br label %read_retry

read_retry:
  %nr = call i64 @lml_sys3(i32 0, i64 %fdr, i64 %di, i64 %tr64)
  %is_eof = icmp eq i64 %nr, 0
  br i1 %is_eof, label %eof_term, label %chk_rerr
chk_rerr:
  %is_err = icmp ugt i64 %nr, -4096
  br i1 %is_err, label %chk_intr, label %r_adv
chk_intr:
  %er64 = sub i64 0, %nr
  %er = trunc i64 %er64 to i32
  %is_in = icmp eq i32 %er, 4 ; EINTR
  br i1 %is_in, label %read_retry, label %fail_read_r
r_adv:
  %n32 = trunc i64 %nr to i32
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
  %c1 = call i64 @lml_sys1(i32 2, i64 %fdr)
  ret i32 1
fail_big:
  %c2 = call i64 @lml_sys1(i32 2, i64 %fdr)
  call void @fs_store_err(ptr %out_err, i32 27) ; EFBIG
  ret i32 0
fail_oom:
  %c3 = call i64 @lml_sys1(i32 2, i64 %fdr)
  call void @fs_store_err(ptr %out_err, i32 12) ; ENOMEM
  ret i32 0
fail_read_p:
  br label %fail_read
fail_read_r:
  br label %fail_read
fail_read:
  %er_fin = phi i32 [ %pe, %fail_read_p ], [ %er, %fail_read_r ]
  %c4 = call i64 @lml_sys1(i32 2, i64 %fdr)
  call void @fs_store_err(ptr %out_err, i32 %er_fin)
  ret i32 0
}

define dso_local i32 @lml_fs_write_file_atomic(ptr %path_u8, ptr %data, i32 %len, i32 %mode, ptr captures(address_is_null) %out_err) nounwind {
entry:
  %tbuf = alloca %struct.LmlByteBuf, align 8
  %pid_s = alloca [32 x i8], align 1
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
  call void @fs_store_err(ptr %out_err, i32 22) ; EINVAL
  ret i32 0
prep:
  %has_m = icmp sgt i32 %mode, 0
  %use_m32 = select i1 %has_m, i32 %mode, i32 420 ; 0644
  %use_m = zext i32 %use_m32 to i64
  ; On Linux x86_64: O_DIRECTORY=0200000, O_NOFOLLOW=0400000 (= O_DIRECTORY << 1).
  ; On Linux aarch64: O_DIRECTORY=040000, O_NOFOLLOW=0100000 (= O_DIRECTORY << 1).
  %odir32 = call i32 @lml_sys_o_directory()
  %odir64 = zext i32 %odir32 to i64
  %onofollow = shl i64 %odir64, 1
  ; O_WRONLY(1)|O_CREAT(64)|O_EXCL(128)|O_CLOEXEC(524288) = 524481
  %oflags = or i64 524481, %onofollow
  call void @fs_pid_str(ptr %pid_s, i32 32)
  call void @lml_buf_init(ptr %tbuf)
  %tbp = getelementptr %struct.LmlByteBuf, ptr %tbuf, i64 0, i32 0
  br label %open_try
open_try:
  %attempt = phi i32 [ 0, %prep ], [ %att_next, %open_eexist ]
  call void @lml_buf_clear(ptr %tbuf)
  %seq = atomicrmw add ptr @g_fs_tmp_seq, i32 1 monotonic, align 4
  %b1 = call i32 @lml_buf_push_cstr(ptr %tbuf, ptr %path_u8)
  %b2 = call i32 @lml_buf_push_cstr(ptr %tbuf, ptr @s_fs_tmp_pfx)
  %b3 = call i32 @lml_buf_push_cstr(ptr %tbuf, ptr %pid_s)
  %b4 = call i32 @lml_buf_push_u8(ptr %tbuf, i8 46) ; '.'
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
  %ti = ptrtoint ptr %tmp to i64
  br label %open_eintr
open_eintr:
  %fdr = call i64 @lml_sys4(i32 13, i64 -100, i64 %ti, i64 %oflags, i64 %use_m)
  %is_oin = icmp eq i64 %fdr, -4 ; -EINTR
  br i1 %is_oin, label %open_eintr, label %open_chk
open_chk:
  %bad_fd = icmp ugt i64 %fdr, -4096
  br i1 %bad_fd, label %open_err, label %chk_chmod
open_err:
  %eo64 = sub i64 0, %fdr
  %eo = trunc i64 %eo64 to i32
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
  ; sys 20 = fchmod(fd, mode)
  %cm = call i64 @lml_sys2(i32 20, i64 %fdr, i64 %use_m)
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
  %di = ptrtoint ptr %dp to i64
  ; sys 1 = write(fd, ptr, rem)
  %wr = call i64 @lml_sys3(i32 1, i64 %fdr, i64 %di, i64 %r64)
  %w_err = icmp ugt i64 %wr, -4096
  br i1 %w_err, label %chk_werr, label %chk_wpos
chk_wpos:
  %w_pos = icmp sgt i64 %wr, 0
  br i1 %w_pos, label %adv, label %fail_w0
adv:
  %w32 = trunc i64 %wr to i32
  %off_a = add i32 %off, %w32
  br label %wstep
chk_werr:
  %ew64 = sub i64 0, %wr
  %ew = trunc i64 %ew64 to i32
  %is_in = icmp eq i32 %ew, 4 ; EINTR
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
  %w_code = phi i32 [ 28, %fail_w0 ], [ %ew, %fail_wr ] ; ENOSPC = 28
  %c_f = call i64 @lml_sys1(i32 2, i64 %fdr)
  br label %unlink_fail
close_mv:
  %c_ok = call i64 @lml_sys1(i32 2, i64 %fdr)
  %c_bad = icmp ugt i64 %c_ok, -4096
  br i1 %c_bad, label %fail_close, label %do_rename
fail_close:
  %ec64 = sub i64 0, %c_ok
  %ec = trunc i64 %ec64 to i32
  br label %unlink_fail
do_rename:
  %pi = ptrtoint ptr %path_u8 to i64
  ; sys 18 = renameat2(AT_FDCWD, tmp, AT_FDCWD, path, 0)
  %rn = call i64 @lml_sys5(i32 18, i64 -100, i64 %ti, i64 -100, i64 %pi, i64 0)
  %rok = icmp eq i64 %rn, 0
  br i1 %rok, label %ret1, label %fail_rn
fail_rn:
  %er64 = sub i64 0, %rn
  %er = trunc i64 %er64 to i32
  br label %unlink_fail
unlink_fail:
  %saved = phi i32 [ %w_code, %fail_wr_close ], [ %ec, %fail_close ], [ %er, %fail_rn ]
  %ul = call i64 @lml_sys3(i32 15, i64 -100, i64 %ti, i64 0)
  call void @lml_buf_free(ptr %tbuf)
  call void @fs_store_err(ptr %out_err, i32 %saved)
  ret i32 0
ret1:
  call void @lml_buf_free(ptr %tbuf)
  ret i32 1
}

; ============================================================================
; Environment & Standard User Directories
; ============================================================================

define dso_local i32 @lml_fs_get_env(ptr %name_u8, ptr %out_u8, i32 %cap) minsize optsize nounwind {
entry:
  %ebuf = alloca %struct.LmlByteBuf, align 8
  %ok1 = icmp ne ptr %name_u8, null
  %ok2 = icmp ne ptr %out_u8, null
  %ok3 = icmp sgt i32 %cap, 0
  %a1 = and i1 %ok1, %ok2
  %ok = and i1 %a1, %ok3
  br i1 %ok, label %prep, label %ret0
prep:
  store i8 0, ptr %out_u8, align 1
  %nlen = call i32 @lml_str_len(ptr %name_u8)
  %npos = icmp sgt i32 %nlen, 0
  br i1 %npos, label %chk_envp, label %ret0
chk_envp:
  %envp0 = call ptr @lml_os_envp()
  %has_ep0 = icmp ne ptr %envp0, null
  br i1 %has_ep0, label %ep_loop, label %chk_weak_env
chk_weak_env:
  %has_w = icmp ne ptr @environ, null
  br i1 %has_w, label %load_weak_env, label %read_proc
load_weak_env:
  %w_envp = load ptr, ptr @environ, align 8
  %has_we = icmp ne ptr %w_envp, null
  br i1 %has_we, label %ep_loop, label %read_proc
ep_loop:
  %envp = phi ptr [ %envp0, %chk_envp ], [ %w_envp, %load_weak_env ], [ %envp, %ep_next ]
  %idx = phi i64 [ 0, %chk_envp ], [ 0, %load_weak_env ], [ %idx1, %ep_next ]
  %slot = getelementptr ptr, ptr %envp, i64 %idx
  %es = load ptr, ptr %slot, align 8
  %has_e = icmp ne ptr %es, null
  br i1 %has_e, label %ep_cmp, label %ret0
ep_cmp:
  %vp = call ptr @fs_match_env_entry(ptr %es, ptr %name_u8, i32 %nlen)
  %hit = icmp ne ptr %vp, null
  br i1 %hit, label %copy_hit, label %ep_next
copy_hit:
  %cp = call i32 @lml_str_copy(ptr %out_u8, i32 %cap, ptr %vp)
  ret i32 1
ep_next:
  %idx1 = add i64 %idx, 1
  br label %ep_loop

read_proc:
  ; Fallback for allowCrt dynamic binaries where glibc _start ran instead of lml_linux_start
  call void @lml_buf_init(ptr %ebuf)
  %rok = call i32 @lml_fs_read_file(ptr @s_fs_proc_env, ptr %ebuf, i32 1048576, ptr null)
  %r_good = icmp ne i32 %rok, 0
  br i1 %r_good, label %scan_init, label %free_ret0
scan_init:
  %dp = getelementptr %struct.LmlByteBuf, ptr %ebuf, i64 0, i32 0
  %lp = getelementptr %struct.LmlByteBuf, ptr %ebuf, i64 0, i32 1
  %data = load ptr, ptr %dp, align 8
  %dlen = load i32, ptr %lp, align 4
  %has_d = icmp sgt i32 %dlen, 0
  br i1 %has_d, label %scan_loop, label %free_ret0
scan_loop:
  %off = phi i32 [ 0, %scan_init ], [ %off_next, %scan_adv ]
  %at_end = icmp sge i32 %off, %dlen
  br i1 %at_end, label %free_ret0, label %scan_chk
scan_chk:
  %o64 = zext i32 %off to i64
  %cur = getelementptr i8, ptr %data, i64 %o64
  %vp2 = call ptr @fs_match_env_entry(ptr %cur, ptr %name_u8, i32 %nlen)
  %hit2 = icmp ne ptr %vp2, null
  br i1 %hit2, label %proc_hit, label %scan_adv
proc_hit:
  %cp2 = call i32 @lml_str_copy(ptr %out_u8, i32 %cap, ptr %vp2)
  call void @lml_buf_free(ptr %ebuf)
  ret i32 1
scan_adv:
  %elen = call i32 @lml_str_len(ptr %cur)
  %e1 = add i32 %elen, 1
  %off_next = add i32 %off, %e1
  br label %scan_loop
free_ret0:
  call void @lml_buf_free(ptr %ebuf)
  br label %ret0
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_user_config_dir(ptr %out_u8, i32 %cap) minsize optsize nounwind {
entry:
  %ok1 = icmp ne ptr %out_u8, null
  %ok2 = icmp sgt i32 %cap, 0
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %try_xdg, label %ret0
try_xdg:
  %x = call i32 @lml_fs_get_env(ptr @s_fs_env_xdg_cfg, ptr %out_u8, i32 %cap)
  %hx = icmp ne i32 %x, 0
  br i1 %hx, label %ret1, label %try_home
try_home:
  %h = call i32 @lml_fs_get_env(ptr @s_fs_env_home, ptr %out_u8, i32 %cap)
  %hh = icmp ne i32 %h, 0
  br i1 %hh, label %add_cfg, label %ret0
add_cfg:
  %a = call i32 @lml_str_append(ptr %out_u8, i32 %cap, ptr @s_fs_dot_cfg)
  br label %ret1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

define dso_local i32 @lml_fs_user_runtime_dir(ptr %out_u8, i32 %cap) minsize optsize nounwind {
entry:
  %ok1 = icmp ne ptr %out_u8, null
  %ok2 = icmp sgt i32 %cap, 0
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %try_xdg, label %ret0
try_xdg:
  %x = call i32 @lml_fs_get_env(ptr @s_fs_env_xdg_run, ptr %out_u8, i32 %cap)
  %hx = icmp ne i32 %x, 0
  br i1 %hx, label %ret1, label %use_tmp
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
  %ok1 = icmp ne ptr %out_u8, null
  %ok2 = icmp sgt i32 %cap, 1
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %do_rl, label %ret0
do_rl:
  store i8 0, ptr %out_u8, align 1
  %pi = ptrtoint ptr @s_fs_proc_exe to i64
  %oi = ptrtoint ptr %out_u8 to i64
  %cap64 = zext i32 %cap to i64
  ; sys 21 = readlinkat(AT_FDCWD=-100, "/proc/self/exe", out, cap)
  %n = call i64 @lml_sys4(i32 21, i64 -100, i64 %pi, i64 %oi, i64 %cap64)
  %bad = icmp ugt i64 %n, -4096
  %pos = icmp sgt i64 %n, 0
  %fits = icmp slt i64 %n, %cap64
  %not_bad = xor i1 %bad, true
  %ok_a = and i1 %not_bad, %pos
  %good = and i1 %ok_a, %fits
  br i1 %good, label %term, label %fail_clr
term:
  %np = getelementptr i8, ptr %out_u8, i64 %n
  store i8 0, ptr %np, align 1
  ret i32 1
fail_clr:
  store i8 0, ptr %out_u8, align 1
  ret i32 0
ret0:
  ret i32 0
}

; ---------------------------------------------------------------------------
; Streaming file descriptor I/O (Linux x86_64 & aarch64)
; flags: 0=O_RDONLY, 1=O_WRONLY|O_CREAT|O_TRUNC, 2=O_RDWR|O_CREAT,
;        3=O_WRONLY|O_CREAT|O_APPEND (all opened with O_CLOEXEC)
; mode <= 0 defaults to 0644 (420). Returns fd >= 0 or negative -errno.
; ---------------------------------------------------------------------------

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
  ; All modes include O_CLOEXEC (524288 = 02000000)
  %f0 = select i1 %is_w, i64 524865, i64 524288 ; O_WRONLY|O_CREAT|O_TRUNC|O_CLOEXEC vs O_RDONLY|O_CLOEXEC
  %f1 = select i1 %is_rw, i64 524354, i64 %f0   ; O_RDWR|O_CREAT|O_CLOEXEC
  %of = select i1 %is_ap, i64 525377, i64 %f1   ; O_WRONLY|O_CREAT|O_APPEND|O_CLOEXEC
  %def_m = icmp sle i32 %mode, 0
  %m32 = select i1 %def_m, i32 420, i32 %mode ; 0644
  %m64 = zext i32 %m32 to i64
  %pi = ptrtoint ptr %path to i64
  br label %retry
retry:
  ; 13 = openat(AT_FDCWD=-100, path, oflags, mode)
  %r = call i64 @lml_sys4(i32 13, i64 -100, i64 %pi, i64 %of, i64 %m64)
  %eintr = icmp eq i64 %r, -4
  br i1 %eintr, label %retry, label %done
done:
  ret i64 %r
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
  %bi = ptrtoint ptr %buf to i64
  br label %loop
loop:
  %r = call i64 @lml_sys3(i32 0, i64 %fd, i64 %bi, i64 %len)
  %eintr = icmp eq i64 %r, -4
  br i1 %eintr, label %loop, label %done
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
  br i1 %bad, label %bad_arg, label %loop
bad_arg:
  ret i64 -22 ; -EINVAL
loop:
  %off = phi i64 [ 0, %entry ], [ %off_n, %next ]
  %done = icmp sge i64 %off, %len
  br i1 %done, label %ret_ok, label %do_wr
do_wr:
  %p = getelementptr i8, ptr %buf, i64 %off
  %pi = ptrtoint ptr %p to i64
  %rem = sub i64 %len, %off
  %r = call i64 @lml_sys3(i32 1, i64 %fd, i64 %pi, i64 %rem)
  %eintr = icmp eq i64 %r, -4
  br i1 %eintr, label %retry, label %chk_err
retry:
  br label %next
chk_err:
  %is_neg = icmp slt i64 %r, 0
  br i1 %is_neg, label %ret_err, label %chk_zero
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
ret_err:
  ret i64 %r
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
  %w64 = sext i32 %whence to i64
  ; 23 = lseek
  %r = call i64 @lml_sys3(i32 23, i64 %fd, i64 %offset, i64 %w64)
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
  %r = call i64 @lml_sys1(i32 2, i64 %fd)
  %r32 = trunc i64 %r to i32
  ret i32 %r32
}

; ============================================================================
; 64-Bit Whole-File I/O & Directory Listing (Linux)
; ============================================================================

; Read entire file of arbitrary 64-bit size into a heap-allocated NUL-terminated buffer.
; Sets *out_len (if non-null) to exact byte length; returns null (and *out_len=0) on error.
define dso_local ptr @lml_fs_read_file_alloc(ptr captures(address_is_null) %path, ptr captures(address_is_null) %out_len) nounwind {
entry:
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
  %sz = call i64 @lml_fs_seek(i64 %fd, i64 0, i32 2)
  %s0 = call i64 @lml_fs_seek(i64 %fd, i64 0, i32 0)
  %pos_sz = icmp sgt i64 %sz, 0
  %lt_max = icmp slt i64 %sz, 9223372036854775807
  %ok_s0 = icmp sge i64 %s0, 0
  %ok_a = and i1 %pos_sz, %lt_max
  %fast_ok = and i1 %ok_a, %ok_s0
  br i1 %fast_ok, label %alloc_fast, label %stream_init

alloc_fast:
  %alloc_sz = add nuw i64 %sz, 1
  %buf = call ptr @lml_alloc(i64 %alloc_sz)
  %null_b = icmp eq ptr %buf, null
  br i1 %null_b, label %fail_close, label %rd_loop
rd_loop:
  %pos = phi i64 [ 0, %alloc_fast ], [ %pos1, %rd_adv ]
  %done = icmp sge i64 %pos, %sz
  br i1 %done, label %finish_fast, label %rd_step
rd_step:
  %rem0 = sub i64 %sz, %pos
  %big_c = icmp sgt i64 %rem0, 1073741824
  %rem = select i1 %big_c, i64 1073741824, i64 %rem0
  %dp = getelementptr i8, ptr %buf, i64 %pos
  %n = call i64 @lml_fs_read(i64 %fd, ptr %dp, i64 %rem)
  %is_err = icmp slt i64 %n, 0
  br i1 %is_err, label %fail_free_fast, label %rd_chk_eof
rd_chk_eof:
  %is_eof = icmp eq i64 %n, 0
  br i1 %is_eof, label %finish_fast, label %rd_adv
rd_adv:
  %pos1 = add i64 %pos, %n
  br label %rd_loop
finish_fast:
  %actual = phi i64 [ %pos, %rd_loop ], [ %pos, %rd_chk_eof ]
  %cl1 = call i32 @lml_fs_close(i64 %fd)
  %nul_p = getelementptr i8, ptr %buf, i64 %actual
  store i8 0, ptr %nul_p, align 1
  br i1 %has_ol0, label %st_ol_fast, label %ret_fast
st_ol_fast:
  store i64 %actual, ptr %out_len, align 8
  br label %ret_fast
ret_fast:
  ret ptr %buf
fail_free_fast:
  call void @lml_free(ptr %buf)
  br label %fail_close

; Streaming fallback for 0-size /proc files, empty files, or non-seekable pipes.
stream_init:
  call void @lml_buf64_init(ptr %buf64)
  %b64_dp = getelementptr %struct.LmlByteBuf64, ptr %buf64, i64 0, i32 0
  %b64_lp = getelementptr %struct.LmlByteBuf64, ptr %buf64, i64 0, i32 1
  %b64_cp = getelementptr %struct.LmlByteBuf64, ptr %buf64, i64 0, i32 2
  %r0 = call i32 @lml_buf64_reserve(ptr %buf64, i64 4096)
  %r0_ok = icmp ne i32 %r0, 0
  br i1 %r0_ok, label %stream_loop, label %stream_fail
stream_loop:
  %sl = load i64, ptr %b64_lp, align 8
  %sc = load i64, ptr %b64_cp, align 8
  %sneed = add i64 %sl, 1
  %shas = icmp sgt i64 %sc, %sneed
  br i1 %shas, label %stream_read, label %stream_grow
stream_grow:
  %sg = call i32 @lml_buf64_reserve(ptr %buf64, i64 65536)
  %sg_ok = icmp ne i32 %sg, 0
  br i1 %sg_ok, label %stream_read, label %stream_fail
stream_read:
  %sd = load ptr, ptr %b64_dp, align 8
  %sc2 = load i64, ptr %b64_cp, align 8
  %savail0 = sub i64 %sc2, %sl
  %savail = sub i64 %savail0, 1
  %sbig = icmp sgt i64 %savail, 65536
  %schunk = select i1 %sbig, i64 65536, i64 %savail
  %sdst = getelementptr i8, ptr %sd, i64 %sl
  %sn = call i64 @lml_fs_read(i64 %fd, ptr %sdst, i64 %schunk)
  %s_err = icmp slt i64 %sn, 0
  br i1 %s_err, label %stream_fail, label %stream_chk_eof
stream_chk_eof:
  %s_eof = icmp eq i64 %sn, 0
  br i1 %s_eof, label %stream_done, label %stream_adv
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

; Write arbitrary 64-bit buffer to file (truncating/creating with 0644).
; Returns 0 on success, negative -errno on failure.
define dso_local i32 @lml_fs_write_file_raw(ptr captures(address_is_null) %path, ptr captures(address_is_null) %data, i64 %len) nounwind {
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
  %nw = call i64 @lml_fs_write(i64 %fd, ptr %data, i64 %len)
  %w_neg = icmp slt i64 %nw, 0
  br i1 %w_neg, label %wr_err, label %chk_short
wr_err:
  %cl_e = call i32 @lml_fs_close(i64 %fd)
  %ew = trunc i64 %nw to i32
  ret i32 %ew
chk_short:
  %short = icmp ne i64 %nw, %len
  br i1 %short, label %short_err, label %do_close
short_err:
  %cl_s = call i32 @lml_fs_close(i64 %fd)
  ret i32 -5 ; -EIO
do_close:
  %cl = call i32 @lml_fs_close(i64 %fd)
  ret i32 %cl
}

; List directory entries (skipping "." and "..") via callback i32 %cb(ptr %name, i32 %is_dir, ptr %ctx).
; Returning non-zero from %cb stops iteration early. Returns 0 on success, negative -errno on error.
define dso_local i32 @lml_fs_list_dir(ptr %dir_path, ptr %cb, ptr %ctx) nounwind {
entry:
  %stx = alloca [256 x i8], align 8
  %p_null = icmp eq ptr %dir_path, null
  %c_null = icmp eq ptr %cb, null
  %bad = or i1 %p_null, %c_null
  br i1 %bad, label %ret_inval, label %open_prep
ret_inval:
  ret i32 -22 ; -EINVAL
open_prep:
  %odir32 = call i32 @lml_sys_o_directory()
  %odir64 = zext i32 %odir32 to i64
  %oflags = or i64 %odir64, 524288 ; O_RDONLY | O_DIRECTORY | O_CLOEXEC
  %pi = ptrtoint ptr %dir_path to i64
  br label %open_retry
open_retry:
  %fd = call i64 @lml_sys4(i32 13, i64 -100, i64 %pi, i64 %oflags, i64 0)
  %oin = icmp eq i64 %fd, -4
  br i1 %oin, label %open_retry, label %open_chk
open_chk:
  %bad_fd = icmp ugt i64 %fd, -4096
  br i1 %bad_fd, label %ret_open_err, label %alloc_buf
ret_open_err:
  %eo = trunc i64 %fd to i32
  ret i32 %eo
alloc_buf:
  %dbuf = call ptr @lml_alloc(i64 32768)
  %db_null = icmp eq ptr %dbuf, null
  br i1 %db_null, label %oom_close, label %gd_prep
oom_close:
  %cl_o = call i64 @lml_sys1(i32 2, i64 %fd)
  ret i32 -12 ; -ENOMEM
gd_prep:
  %dbi = ptrtoint ptr %dbuf to i64
  %si = ptrtoint ptr %stx to i64
  br label %gd_loop
gd_loop:
  ; sys 11 = getdents64(fd, dbuf, 32768)
  %nread = call i64 @lml_sys3(i32 11, i64 %fd, i64 %dbi, i64 32768)
  %is_eintr = icmp eq i64 %nread, -4
  br i1 %is_eintr, label %gd_loop, label %gd_chk
gd_chk:
  %is_eof = icmp eq i64 %nread, 0
  br i1 %is_eof, label %done_ok, label %gd_chk_err
gd_chk_err:
  %is_err = icmp ugt i64 %nread, -4096
  br i1 %is_err, label %done_err, label %ent_loop
ent_loop:
  %bpos = phi i64 [ 0, %gd_chk_err ], [ %bpos_n, %ent_next ]
  %more = icmp slt i64 %bpos, %nread
  br i1 %more, label %parse_ent, label %gd_loop
parse_ent:
  ; struct linux_dirent64: d_ino(8), d_off(8), d_reclen(u16 @16), d_type(u8 @18), d_name(@19)
  %rl_off = add nuw i64 %bpos, 16
  %rlp = getelementptr i8, ptr %dbuf, i64 %rl_off
  %rl16 = load i16, ptr %rlp, align 1
  %rl_z = icmp eq i16 %rl16, 0
  br i1 %rl_z, label %gd_loop, label %parse_ok
parse_ok:
  %reclen = zext i16 %rl16 to i64
  %bpos_n = add nuw i64 %bpos, %reclen
  %oob = icmp sgt i64 %bpos_n, %nread
  br i1 %oob, label %gd_loop, label %chk_dots
chk_dots:
  %nm_off = add nuw i64 %bpos, 19
  %dname = getelementptr i8, ptr %dbuf, i64 %nm_off
  %c0 = load i8, ptr %dname, align 1
  %is_dot0 = icmp eq i8 %c0, 46 ; '.'
  br i1 %is_dot0, label %chk_dot1, label %get_type
chk_dot1:
  %p1 = getelementptr i8, ptr %dname, i64 1
  %c1 = load i8, ptr %p1, align 1
  %is_single = icmp eq i8 %c1, 0
  br i1 %is_single, label %ent_next, label %chk_dot2
chk_dot2:
  %is_d1 = icmp eq i8 %c1, 46
  br i1 %is_d1, label %chk_dot3, label %get_type
chk_dot3:
  %p2 = getelementptr i8, ptr %dname, i64 2
  %c2 = load i8, ptr %p2, align 1
  %is_double = icmp eq i8 %c2, 0
  br i1 %is_double, label %ent_next, label %get_type
get_type:
  %dt_off = add nuw i64 %bpos, 18
  %dtp = getelementptr i8, ptr %dbuf, i64 %dt_off
  %dtype = load i8, ptr %dtp, align 1
  %is_unk = icmp eq i8 %dtype, 0 ; DT_UNKNOWN
  br i1 %is_unk, label %stat_unk, label %known_type
known_type:
  %is_d_k = icmp eq i8 %dtype, 4 ; DT_DIR
  %isdir_k = zext i1 %is_d_k to i32
  br label %invoke_cb
stat_unk:
  ; Fallback statx(dirfd, dname, AT_SYMLINK_NOFOLLOW=256, STATX_TYPE=1, &stx)
  %zs = call ptr @memset(ptr %stx, i32 0, i64 256)
  %ni = ptrtoint ptr %dname to i64
  %sr = call i64 @lml_sys5(i32 19, i64 %fd, i64 %ni, i64 256, i64 1, i64 %si)
  %sr_ok = icmp eq i64 %sr, 0
  br i1 %sr_ok, label %stat_unk_ok, label %invoke_cb
stat_unk_ok:
  %mp = getelementptr i8, ptr %stx, i64 28
  %mode = load i16, ptr %mp, align 2
  %ft = and i16 %mode, -4096
  %is_d_u = icmp eq i16 %ft, 16384 ; S_IFDIR
  %isdir_u = zext i1 %is_d_u to i32
  br label %invoke_cb
invoke_cb:
  %is_dir = phi i32 [ %isdir_k, %known_type ], [ 0, %stat_unk ], [ %isdir_u, %stat_unk_ok ]
  %stop = call i32 %cb(ptr %dname, i32 %is_dir, ptr %ctx)
  %do_stop = icmp ne i32 %stop, 0
  br i1 %do_stop, label %done_ok, label %ent_next
ent_next:
  br label %ent_loop
done_ok:
  call void @lml_free(ptr %dbuf)
  %cl_ok = call i64 @lml_sys1(i32 2, i64 %fd)
  ret i32 0
done_err:
  %er32 = trunc i64 %nread to i32
  call void @lml_free(ptr %dbuf)
  %cl_er = call i64 @lml_sys1(i32 2, i64 %fd)
  ret i32 %er32
}
