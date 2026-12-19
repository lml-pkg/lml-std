; lml/fs -- bounded, host-native lexical path resolution. Not a symlink check.

declare i32 @lml_str_len(ptr captures(address_is_null)) nounwind memory(argmem: read)
declare i32 @lml_str_copy(ptr, i32, ptr)
declare i32 @lml_str_append(ptr, i32, ptr)
declare dllimport i32 @GetFullPathNameW(ptr, i32, ptr, ptr)
declare dllimport i32 @MultiByteToWideChar(i32, i32, ptr, i32, ptr, i32)
declare dllimport i32 @WideCharToMultiByte(i32, i32, ptr, i32, ptr, i32, ptr, ptr)

@s_bs = private constant [2 x i8] c"\5C\00"

; API: Rewrite separators in writable UTF-8 storage according to the target OS, not the filesystem contents.
define dso_local void @lml_path_normalize_separators_inplace(ptr captures(none) %p) nounwind memory(argmem: readwrite) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %cp = getelementptr i8, ptr %p, i64 %i
  %c = load i8, ptr %cp, align 1
  %end = icmp eq i8 %c, 0
  br i1 %end, label %trim, label %chk_sl
chk_sl:
  %is_sl = icmp eq i8 %c, 47 ; '/'
  br i1 %is_sl, label %rep, label %next
rep:
  store i8 92, ptr %cp, align 1 ; '\'
  br label %next
next:
  %i1 = add nuw i64 %i, 1
  br label %loop
trim:
  %len = trunc i64 %i to i32
  ; Preserve drive root "X:\" (min_k = 3) only when len >= 2 and p[1] == ':'
  %has2 = icmp sge i32 %len, 2
  br i1 %has2, label %chk_drv, label %set_min1
chk_drv:
  %p1 = getelementptr i8, ptr %p, i64 1
  %c1 = load i8, ptr %p1, align 1
  %is_drv = icmp eq i8 %c1, 58 ; ':'
  %min_d = select i1 %is_drv, i32 3, i32 1
  br label %tloop
set_min1:
  br label %tloop
tloop:
  %min_k = phi i32 [ %min_d, %chk_drv ], [ 1, %set_min1 ], [ %min_k, %tchop ]
  %k = phi i32 [ %len, %chk_drv ], [ %len, %set_min1 ], [ %km1, %tchop ]
  %gt_m = icmp sgt i32 %k, %min_k
  br i1 %gt_m, label %tchk, label %done
tchk:
  %km1 = sub i32 %k, 1
  %k64 = zext i32 %km1 to i64
  %tp = getelementptr i8, ptr %p, i64 %k64
  %tc = load i8, ptr %tp, align 1
  %is_bs = icmp eq i8 %tc, 92
  br i1 %is_bs, label %tchop, label %done
tchop:
  store i8 0, ptr %tp, align 1
  br label %tloop
done:
  ret void
}

define internal i1 @win_sep(i8 %c) nounwind memory(none) {
entry:
  %a = icmp eq i8 %c, 47
  %b = icmp eq i8 %c, 92
  %r = or i1 %a, %b
  ret i1 %r
}

; API: Return 1 for an absolute path under the target's lexical rules, 0 otherwise. Does not check existence.
define dso_local i32 @lml_path_is_absolute(ptr captures(none) %p) nounwind memory(argmem: read) {
entry:
  %c = load i8, ptr %p
  %empty = icmp eq i8 %c, 0
  br i1 %empty, label %no, label %check
check:
  %p1 = getelementptr i8, ptr %p, i64 1
  %c1 = load i8, ptr %p1
  %p2 = getelementptr i8, ptr %p, i64 2
  %colon = icmp eq i8 %c1, 58
  br i1 %colon, label %drive, label %unc
drive:
  %lc = or i8 %c, 32
  %letter = sub i8 %lc, 97
  %alpha = icmp ult i8 %letter, 26
  %c2 = load i8, ptr %p2
  %root = call i1 @win_sep(i8 %c2)
  %full = and i1 %alpha, %root
  %r = zext i1 %full to i32
  ret i32 %r
unc:
  %a = call i1 @win_sep(i8 %c)
  %b = call i1 @win_sep(i8 %c1)
  %pair = and i1 %a, %b
  br i1 %pair, label %server, label %no
server:
  %q = phi ptr [ %p2, %unc ], [ %next, %check_sep ]
  %ch = load i8, ptr %q
  %end = icmp eq i8 %ch, 0
  br i1 %end, label %no, label %check_sep
check_sep:
  %sep = call i1 @win_sep(i8 %ch)
  %next = getelementptr i8, ptr %q, i64 1
  br i1 %sep, label %share, label %server
share:
  %nonempty = icmp ne ptr %q, %p2
  %first = load i8, ptr %next
  %blank = icmp eq i8 %first, 0
  %slash = call i1 @win_sep(i8 %first)
  %bad = or i1 %blank, %slash
  %valid = select i1 %bad, i1 false, i1 %nonempty
  %res = zext i1 %valid to i32
  ret i32 %res
no:
  ret i32 0
}

; Resolve a relative base against the working directory. Absolute paths
; ignore the base. No partial result is returned on failure.
; API: Write an absolute path to caller storage without resolving symlinks or checking existence. Not a containment check.
define dso_local i32 @lml_path_resolve_lexical(ptr %base, ptr %rel, ptr %out, i32 %cap) nounwind {
entry:
  %tmp = alloca [1024 x i8], align 1
  %tw = alloca [1024 x i16], align 2
  %fw = alloca [1024 x i16], align 2
  %u8tmp = alloca [3072 x i8], align 1
  %no_out = icmp eq ptr %out, null
  br i1 %no_out, label %ret0, label %validate
validate:
  %short = icmp sle i32 %cap, 1
  %no_rel = icmp eq ptr %rel, null
  %bad_cap = or i1 %short, %no_rel
  br i1 %bad_cap, label %fail, label %check_rel
check_rel:
  %rlen = call i32 @lml_str_len(ptr %rel)
  %is_a = call i32 @lml_path_is_absolute(ptr %rel)
  %abs = icmp ne i32 %is_a, 0
  br i1 %abs, label %use_rel, label %check_drive
check_drive:
  ; Never concatenate a drive-relative path into another directory.
  %two = icmp uge i32 %rlen, 2
  br i1 %two, label %check_colon, label %do_join
check_colon:
  %second = getelementptr i8, ptr %rel, i64 1
  %ch = load i8, ptr %second
  %drive_relative = icmp eq i8 %ch, 58
  br i1 %drive_relative, label %fail, label %do_join
use_rel:
  %ur_ok = icmp ult i32 %rlen, 1024
  br i1 %ur_ok, label %use_rel_cp, label %fail
use_rel_cp:
  %c0 = call i32 @lml_str_copy(ptr %tmp, i32 1024, ptr %rel)
  br label %canon
do_join:
  %blen = call i32 @lml_str_len(ptr %base)
  %bempty = icmp eq i32 %blen, 0
  br i1 %bempty, label %use_rel, label %join2
join2:
  %jb_b64 = zext i32 %blen to i64
  %jb_r64 = zext i32 %rlen to i64
  %jb_t1 = add i64 %jb_b64, 1
  %jb_tot = add i64 %jb_t1, %jb_r64
  %jb_ok = icmp ult i64 %jb_tot, 1024
  br i1 %jb_ok, label %join2_cp, label %fail
join2_cp:
  %c1 = call i32 @lml_str_copy(ptr %tmp, i32 1024, ptr %base)
  %c2 = call i32 @lml_str_append(ptr %tmp, i32 1024, ptr @s_bs)
  %c3 = call i32 @lml_str_append(ptr %tmp, i32 1024, ptr %rel)
  br label %canon
canon:
  call void @lml_path_normalize_separators_inplace(ptr %tmp)
  %wlen = call i32 @MultiByteToWideChar(i32 65001, i32 8, ptr %tmp, i32 -1, ptr %tw, i32 1024)
  %valid = icmp sgt i32 %wlen, 0
  br i1 %valid, label %full, label %fail
full:
  %fr = call i32 @GetFullPathNameW(ptr %tw, i32 1024, ptr %fw, ptr null)
  %ok1 = icmp ugt i32 %fr, 0
  %ok2 = icmp ult i32 %fr, 1024
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %to_u8, label %fail
to_u8:
  %un = call i32 @WideCharToMultiByte(i32 65001, i32 128, ptr %fw, i32 -1, ptr %u8tmp, i32 3072, ptr null, ptr null)
  %complete = icmp sgt i32 %un, 0
  br i1 %complete, label %normalize, label %fail
normalize:
  call void @lml_path_normalize_separators_inplace(ptr %u8tmp)
  %ulen = call i32 @lml_str_len(ptr %u8tmp)
  %fits = icmp slt i32 %ulen, %cap
  br i1 %fits, label %copy_out, label %fail
copy_out:
  %co = call i32 @lml_str_copy(ptr %out, i32 %cap, ptr %u8tmp)
  ret i32 1
fail:
  %has_c = icmp sgt i32 %cap, 0
  br i1 %has_c, label %fail_nul, label %ret0
fail_nul:
  store i8 0, ptr %out, align 1
  br label %ret0
ret0:
  ret i32 0
}
