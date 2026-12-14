; lml/fs (path) -- Cross-platform zero-CRT path manipulation helpers.

declare ptr @lml_alloc(i64)
declare ptr @lml_strdup(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)

@s_path_dot = private unnamed_addr constant [2 x i8] c".\00", align 1

; Measure NUL-terminated string length as i64 (returns 0 if null).
define internal i64 @path_strlen64(ptr captures(address_is_null) %s) #0 {
entry:
  %is_null = icmp eq ptr %s, null
  br i1 %is_null, label %ret0, label %loop
ret0:
  ret i64 0
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %loop ]
  %p = getelementptr i8, ptr %s, i64 %i
  %c = load i8, ptr %p, align 1
  %end = icmp eq i8 %c, 0
  %i1 = add nuw i64 %i, 1
  br i1 %end, label %done, label %loop
done:
  ret i64 %i
}

; Return heap-allocated directory component of %path (caller frees via @lml_free).
; Recognizes both '/' and '\' separators; returns "." when no separator is present.
define dso_local ptr @lml_path_dirname(ptr captures(address_is_null) %path) #1 {
entry:
  %p_null = icmp eq ptr %path, null
  br i1 %p_null, label %ret_dot, label %do_len
do_len:
  %l = call i64 @path_strlen64(ptr %path)
  %empty = icmp eq i64 %l, 0
  br i1 %empty, label %ret_dot, label %scan
scan:
  %i = phi i64 [ %l, %do_len ], [ %im1, %scan_step ]
  %at0 = icmp eq i64 %i, 0
  br i1 %at0, label %ret_dot, label %scan_step
scan_step:
  %im1 = sub nuw i64 %i, 1
  %cp = getelementptr i8, ptr %path, i64 %im1
  %ch = load i8, ptr %cp, align 1
  %is_fsl = icmp eq i8 %ch, 47 ; '/'
  %is_bsl = icmp eq i8 %ch, 92 ; '\'
  %is_sep = or i1 %is_fsl, %is_bsl
  br i1 %is_sep, label %found, label %scan
found:
  %is_root = icmp eq i64 %im1, 0
  br i1 %is_root, label %use_len, label %chk_drv
chk_drv:
  ; Preserve Windows drive root "X:/" or "X:\" when separator is at index 2.
  %at2 = icmp eq i64 %im1, 2
  br i1 %at2, label %chk_colon, label %use_len
chk_colon:
  %p1 = getelementptr i8, ptr %path, i64 1
  %c1 = load i8, ptr %p1, align 1
  %is_col = icmp eq i8 %c1, 58 ; ':'
  %dlen_drv = select i1 %is_col, i64 3, i64 2
  br label %use_len
use_len:
  %dlen = phi i64 [ 1, %found ], [ %im1, %chk_drv ], [ %dlen_drv, %chk_colon ]
  %ap = add nuw i64 %dlen, 1
  %dst = call ptr @lml_alloc(i64 %ap)
  %oom = icmp eq ptr %dst, null
  br i1 %oom, label %ret_null, label %cp_dir
cp_dir:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dst, ptr align 1 %path, i64 %dlen, i1 false)
  %np = getelementptr i8, ptr %dst, i64 %dlen
  store i8 0, ptr %np, align 1
  ret ptr %dst
ret_null:
  ret ptr null
ret_dot:
  %dot = call ptr @lml_strdup(ptr @s_path_dot)
  ret ptr %dot
}

; Return heap-allocated joined path "%dir/%rel" (caller frees via @lml_free).
; If %rel is absolute ('/', '\', or "X:..."), or %dir is null/empty, returns a duplicate of %rel.
; Avoids inserting a duplicate '/' when %dir already ends with '/' or '\'.
define dso_local ptr @lml_path_join(ptr captures(address_is_null) %dir, ptr captures(address_is_null) %rel) #1 {
entry:
  %no_rel = icmp eq ptr %rel, null
  br i1 %no_rel, label %ret_null, label %chk_abs
ret_null:
  ret ptr null
chk_abs:
  %c0 = load i8, ptr %rel, align 1
  %is_fsl = icmp eq i8 %c0, 47 ; '/'
  %is_bsl = icmp eq i8 %c0, 92 ; '\'
  %is_sl = or i1 %is_fsl, %is_bsl
  br i1 %is_sl, label %ret_rel, label %chk_drv
chk_drv:
  %nz_r = icmp ne i8 %c0, 0
  br i1 %nz_r, label %chk_r1, label %chk_dir
chk_r1:
  %r1p = getelementptr i8, ptr %rel, i64 1
  %r1 = load i8, ptr %r1p, align 1
  %is_col = icmp eq i8 %r1, 58 ; ':'
  br i1 %is_col, label %ret_rel, label %chk_dir
chk_dir:
  %no_dir = icmp eq ptr %dir, null
  br i1 %no_dir, label %ret_rel, label %chk_dir_empty
chk_dir_empty:
  %d0 = load i8, ptr %dir, align 1
  %d_empty = icmp eq i8 %d0, 0
  br i1 %d_empty, label %ret_rel, label %join
ret_rel:
  %r = call ptr @lml_strdup(ptr %rel)
  ret ptr %r
join:
  %dl = call i64 @path_strlen64(ptr %dir)
  %rl = call i64 @path_strlen64(ptr %rel)
  %last_i = sub nuw i64 %dl, 1
  %last_p = getelementptr i8, ptr %dir, i64 %last_i
  %last_c = load i8, ptr %last_p, align 1
  %end_f = icmp eq i8 %last_c, 47
  %end_b = icmp eq i8 %last_c, 92
  %has_sep = or i1 %end_f, %end_b
  %sep_n = select i1 %has_sep, i64 0, i64 1
  %tot0 = add nuw i64 %dl, %sep_n
  %tot1 = add nuw i64 %tot0, %rl
  %tot = add nuw i64 %tot1, 1
  %buf = call ptr @lml_alloc(i64 %tot)
  %oom = icmp eq ptr %buf, null
  br i1 %oom, label %ret_null, label %cp_join
cp_join:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %buf, ptr align 1 %dir, i64 %dl, i1 false)
  br i1 %has_sep, label %cp_rel, label %put_sep
put_sep:
  %slp = getelementptr i8, ptr %buf, i64 %dl
  store i8 47, ptr %slp, align 1
  br label %cp_rel
cp_rel:
  %rp = getelementptr i8, ptr %buf, i64 %tot0
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %rp, ptr align 1 %rel, i64 %rl, i1 false)
  %np = getelementptr i8, ptr %buf, i64 %tot1
  store i8 0, ptr %np, align 1
  ret ptr %buf
}

attributes #0 = { nounwind memory(read) "no-builtins" }
attributes #1 = { nounwind "no-builtins" }
