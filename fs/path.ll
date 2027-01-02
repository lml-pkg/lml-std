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

define hidden i1 @lml_fs_path_separator(i8 %c) nounwind memory(none) {
entry:
  %slash = icmp eq i8 %c, 47
  %back = icmp eq i8 %c, 92
  %sep = or i1 %slash, %back
  ret i1 %sep
}

; Build a native lexical path from complete components. Return the new length
; or -1 on overflow. A previous failure propagates without reading the prefix.
define hidden i32 @lml_fs_append_component(ptr captures(none) %dst, i32 %used, i32 %cap, ptr captures(none) %part, i32 %len, i8 %sep) nounwind memory(argmem: readwrite) {
entry:
  %valid = icmp ult i32 %used, %cap
  br i1 %valid, label %check, label %fail
check:
  %first = icmp eq i32 %used, 0
  %empty = icmp eq i32 %len, 0
  %skip = or i1 %first, %empty
  br i1 %skip, label %size, label %tail
tail:
  ; Windows accepts both slashes. On POSIX a backslash is part of a name.
  %last = sub i32 %used, 1
  %last_p = getelementptr i8, ptr %dst, i32 %last
  %c = load i8, ptr %last_p
  %native = icmp eq i8 %c, %sep
  %slash = icmp eq i8 %c, 47
  %present = or i1 %native, %slash
  %missing = xor i1 %present, true
  br label %size
size:
  %insert = phi i1 [ false, %check ], [ %missing, %tail ]
  %extra = zext i1 %insert to i32
  %offset = add i32 %used, %extra
  %available = sub i32 %cap, %offset
  %fits = icmp ult i32 %len, %available
  br i1 %fits, label %join, label %fail
join:
  br i1 %insert, label %put_sep, label %copy
put_sep:
  %at = getelementptr i8, ptr %dst, i32 %used
  store i8 %sep, ptr %at
  br label %copy
copy:
  %out = getelementptr i8, ptr %dst, i32 %offset
  %bytes = add i32 %len, 1
  %n = zext i32 %bytes to i64
  call void @llvm.memcpy.p0.p0.i64(ptr %out, ptr %part, i64 %n, i1 false)
  %total = add i32 %offset, %len
  ret i32 %total
fail:
  ret i32 -1
}

; Lowercase drive letter, or zero. Other colons are ordinary filename bytes.
define internal i8 @path_drive(ptr captures(none) %p) #0 {
entry:
  %c = load i8, ptr %p, align 1
  %lower = or i8 %c, 32
  %index = sub i8 %lower, 97
  %letter = icmp ult i8 %index, 26
  br i1 %letter, label %colon, label %none
colon:
  %second = getelementptr i8, ptr %p, i64 1
  %ch = load i8, ptr %second, align 1
  %drive = icmp eq i8 %ch, 58
  %result = select i1 %drive, i8 %lower, i8 0
  ret i8 %result
none:
  ret i8 0
}

define internal i1 @path_extended(ptr captures(none) %p, i64 %len) #0 {
entry:
  %long = icmp uge i64 %len, 4
  br i1 %long, label %prefix, label %no
prefix:
  ; All supported targets are little-endian. Match "\\?\".
  %word = load i32, ptr %p, align 1
  %ext = icmp eq i32 %word, 1547656284
  ret i1 %ext
no:
  ret i1 false
}

; Skip a server or share name, stopping on the separator or NUL.
define internal i64 @path_component_end(ptr captures(none) %p, i64 %start) #0 {
entry:
  br label %scan
scan:
  %i = phi i64 [ %start, %entry ], [ %next, %scan ]
  %at = getelementptr i8, ptr %p, i64 %i
  %c = load i8, ptr %at, align 1
  %nul = icmp eq i8 %c, 0
  %sep = call i1 @lml_fs_path_separator(i8 %c)
  %done = or i1 %nul, %sep
  %next = add i64 %i, 1
  br i1 %done, label %end, label %scan
end:
  ret i64 %i
}

; Minimum prefix preserved by dirname, including a drive's root separator
; or the full server/share pair for UNC and extended UNC paths.
define hidden i64 @lml_fs_path_root(ptr captures(none) %p, i64 %len) #0 {
entry:
  %ext = call i1 @path_extended(ptr %p, i64 %len)
  %base = select i1 %ext, i64 4, i64 0
  %body = getelementptr i8, ptr %p, i64 %base
  %letter = call i8 @path_drive(ptr %body)
  %drive = icmp ne i8 %letter, 0
  br i1 %drive, label %drive_root, label %other
drive_root:
  %after = add i64 %base, 2
  %third = getelementptr i8, ptr %p, i64 %after
  %c = load i8, ptr %third, align 1
  %rooted = call i1 @lml_fs_path_separator(i8 %c)
  %extra = zext i1 %rooted to i64
  %size = add i64 %after, %extra
  ret i64 %size
other:
  br i1 %ext, label %extended, label %simple
extended:
  %long = icmp uge i64 %len, 8
  br i1 %long, label %check_unc, label %plain
check_unc:
  %word = load i32, ptr %body, align 1
  %lower = or i32 %word, 2105376
  %unc = icmp eq i32 %lower, 1550020213 ; "unc\"
  br i1 %unc, label %server, label %plain
simple:
  %first = load i8, ptr %p, align 1
  %abs = call i1 @lml_fs_path_separator(i8 %first)
  br i1 %abs, label %second, label %plain
second:
  %sp = getelementptr i8, ptr %p, i64 1
  %ch = load i8, ptr %sp, align 1
  %double = icmp eq i8 %ch, %first
  br i1 %double, label %server, label %single
server:
  %start = phi i64 [ 8, %check_unc ], [ 2, %second ]
  %end = call i64 @path_component_end(ptr %p, i64 %start)
  %nonempty = icmp ugt i64 %end, %start
  %more = icmp ult i64 %end, %len
  %valid = and i1 %nonempty, %more
  br i1 %valid, label %share, label %incomplete
incomplete:
  ; Preserve incomplete extended UNC prefixes ("\\?\UNC\", "\\?\UNC\server").
  %fallback = select i1 %ext, i64 %end, i64 1
  ret i64 %fallback
share:
  %next = add i64 %end, 1
  %limit = call i64 @path_component_end(ptr %p, i64 %next)
  ret i64 %limit
single:
  ret i64 1
plain:
  ret i64 %base
}

; Return a heap-allocated parent, preserving roots and bare drive prefixes.
; API: Allocate the directory part of a UTF-8 path. Check null and release the independent result with `lml_free`.
define dso_local ptr @lml_path_dirname_alloc(ptr captures(address_is_null) %path) #1 {
entry:
  %l = call i64 @path_strlen64(ptr %path)
  %empty = icmp eq i64 %l, 0
  br i1 %empty, label %ret_dot, label %root
root:
  %prefix = call i64 @lml_fs_path_root(ptr %path, i64 %l)
  br label %scan
scan:
  %i = phi i64 [ %l, %root ], [ %im1, %scan_step ]
  %at_root = icmp eq i64 %i, %prefix
  br i1 %at_root, label %no_parent, label %scan_step
no_parent:
  %relative = icmp eq i64 %prefix, 0
  br i1 %relative, label %ret_dot, label %use_len
scan_step:
  %im1 = sub nuw i64 %i, 1
  %cp = getelementptr i8, ptr %path, i64 %im1
  %ch = load i8, ptr %cp, align 1
  %sep = call i1 @lml_fs_path_separator(i8 %ch)
  br i1 %sep, label %use_len, label %scan
use_len:
  %dlen = phi i64 [ %prefix, %no_parent ], [ %im1, %scan_step ]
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

; Rooted paths replace the base. A drive-relative component can be joined
; to its own drive, but cannot be resolved relative to a different drive.
; API: Join components respecting drive and rooted paths. Check null and free the independent result with `lml_free`.
define dso_local ptr @lml_path_join_alloc(ptr captures(address_is_null) %dir, ptr captures(address_is_null) %rel) #1 {
entry:
  %no_rel = icmp eq ptr %rel, null
  br i1 %no_rel, label %ret_null, label %chk_abs
ret_null:
  ret ptr null
ret_rel:
  %r = call ptr @lml_strdup(ptr %rel)
  ret ptr %r
chk_abs:
  %dl = call i64 @path_strlen64(ptr %dir)
  %empty = icmp eq i64 %dl, 0
  %c0 = load i8, ptr %rel, align 1
  %abs = call i1 @lml_fs_path_separator(i8 %c0)
  %replace = or i1 %empty, %abs
  br i1 %replace, label %ret_rel, label %check_drive
check_drive:
  %ext = call i1 @path_extended(ptr %dir, i64 %dl)
  %base = select i1 %ext, i64 4, i64 0
  %body = getelementptr i8, ptr %dir, i64 %base
  %drive = call i8 @path_drive(ptr %body)
  %has_drive = icmp ne i8 %drive, 0
  %other = call i8 @path_drive(ptr %rel)
  %has_other = icmp ne i8 %other, 0
  br i1 %has_other, label %drive_rel, label %join
drive_rel:
  %tail = getelementptr i8, ptr %rel, i64 2
  %third = load i8, ptr %tail, align 1
  %rooted = call i1 @lml_fs_path_separator(i8 %third)
  %different = icmp ne i8 %drive, %other
  %foreign = and i1 %has_drive, %different
  %reset = or i1 %rooted, %foreign
  br i1 %reset, label %ret_rel, label %relative
relative:
  %part = select i1 %has_drive, ptr %tail, ptr %rel
  br label %join
join:
  %component = phi ptr [ %rel, %check_drive ], [ %part, %relative ]
  %rl = call i64 @path_strlen64(ptr %component)
  %drive_len = add i64 %base, 2
  %bare = icmp eq i64 %dl, %drive_len
  %bare_drive = and i1 %bare, %has_drive
  %last_i = sub nuw i64 %dl, 1
  %last_p = getelementptr i8, ptr %dir, i64 %last_i
  %last_c = load i8, ptr %last_p, align 1
  %ends_sep = call i1 @lml_fs_path_separator(i8 %last_c)
  %has_sep = or i1 %ends_sep, %bare_drive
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
  %separator = select i1 %ext, i8 92, i8 47
  store i8 %separator, ptr %slp, align 1
  br label %cp_rel
cp_rel:
  %rp = getelementptr i8, ptr %buf, i64 %tot0
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %rp, ptr align 1 %component, i64 %rl, i1 false)
  br i1 %ext, label %normalize, label %finish
normalize:
  %i = phi i64 [ 0, %cp_rel ], [ %next, %step ]
  %done = icmp eq i64 %i, %tot1
  br i1 %done, label %finish, label %step
step:
  %cp = getelementptr i8, ptr %buf, i64 %i
  %ch = load i8, ptr %cp, align 1
  %slash = icmp eq i8 %ch, 47
  %fixed = select i1 %slash, i8 92, i8 %ch
  store i8 %fixed, ptr %cp, align 1
  %next = add i64 %i, 1
  br label %normalize
finish:
  %np = getelementptr i8, ptr %buf, i64 %tot1
  store i8 0, ptr %np, align 1
  ret ptr %buf
}

declare i32 @lml_str_len(ptr captures(address_is_null)) nounwind memory(argmem: read)
declare i32 @lml_str_copy(ptr captures(none), i32, ptr captures(address_is_null)) nounwind memory(argmem: readwrite)

; Display helpers for either path syntax. A short buffer receives a terminated
; prefix. The input must not overlap the output. Do not use for confinement.
; API: Extract the final component into caller-owned UTF-8 storage. Allow room for the NUL within cap bytes.
define dso_local void @lml_path_basename_into(ptr captures(address_is_null) %path, ptr captures(address_is_null) %out, i32 %cap) nounwind memory(argmem: readwrite) {
entry:
  %invalid = icmp sle i32 %cap, 0
  %missing = icmp eq ptr %out, null
  %bad_cap = or i1 %invalid, %missing
  br i1 %bad_cap, label %done, label %init
init:
  store i8 0, ptr %out, align 1
  %len = call i32 @lml_str_len(ptr %path)
  %is_emp = icmp sle i32 %len, 0
  br i1 %is_emp, label %done, label %trim_loop
trim_loop:
  %end = phi i32 [ %len, %init ], [ %em1, %trim_chk ]
  %e_gt0 = icmp sgt i32 %end, 0
  br i1 %e_gt0, label %trim_chk, label %all_sep
trim_chk:
  %em1 = sub i32 %end, 1
  %e64 = zext i32 %em1 to i64
  %ep = getelementptr i8, ptr %path, i64 %e64
  %ec = load i8, ptr %ep, align 1
  %esep = call i1 @lml_fs_path_separator(i8 %ec)
  br i1 %esep, label %trim_loop, label %scan
all_sep:
  %has2 = icmp sge i32 %cap, 2
  br i1 %has2, label %put_root, label %done
put_root:
  %r0 = load i8, ptr %path, align 1
  store i8 %r0, ptr %out, align 1
  %op1 = getelementptr i8, ptr %out, i64 1
  store i8 0, ptr %op1, align 1
  ret void
scan:
  %i = phi i32 [ %end, %trim_chk ], [ %im1, %chk ]
  %gt0 = icmp sgt i32 %i, 0
  br i1 %gt0, label %chk, label %copy_from
chk:
  %im1 = sub i32 %i, 1
  %i64 = zext i32 %im1 to i64
  %cp = getelementptr i8, ptr %path, i64 %i64
  %c = load i8, ptr %cp, align 1
  %sep = call i1 @lml_fs_path_separator(i8 %c)
  br i1 %sep, label %copy_from, label %scan
copy_from:
  %start = phi i32 [ 0, %scan ], [ %i, %chk ]
  %raw_n = sub i32 %end, %start
  %s64 = zext i32 %start to i64
  %sp = getelementptr i8, ptr %path, i64 %s64
  %fits = icmp slt i32 %raw_n, %cap
  br i1 %fits, label %do_cpy, label %truncate
truncate:
  ; cap lies within the component, so the bounded copy cannot include a separator.
  call i32 @lml_str_copy(ptr %out, i32 %cap, ptr %sp)
  ret void
do_cpy:
  %cn64 = zext i32 %raw_n to i64
  call void @llvm.memcpy.p0.p0.i64(ptr %out, ptr %sp, i64 %cn64, i1 false)
  %zp = getelementptr i8, ptr %out, i64 %cn64
  store i8 0, ptr %zp, align 1
  br label %done
done:
  ret void
}

; API: Copy the final component without its extension to caller storage. Capacity counts UTF-8 bytes including NUL.
define dso_local void @lml_path_stem_into(ptr captures(address_is_null) %path, ptr captures(address_is_null) %out, i32 %cap) nounwind memory(argmem: readwrite) {
entry:
  %valid = icmp sgt i32 %cap, 0
  %present = icmp ne ptr %out, null
  %positive = and i1 %valid, %present
  br i1 %positive, label %start, label %no_space
no_space:
  ret void
start:
  call void @lml_path_basename_into(ptr %path, ptr %out, i32 %cap)
  %len = call i32 @lml_str_len(ptr %out)
  br label %scan
scan:
  %i = phi i32 [ %len, %start ], [ %im1, %chk ]
  %gt0 = icmp sgt i32 %i, 0
  br i1 %gt0, label %chk, label %done
chk:
  %im1 = sub i32 %i, 1
  %i64 = zext i32 %im1 to i64
  %cp = getelementptr i8, ptr %out, i64 %i64
  %c = load i8, ptr %cp, align 1
  %is_dot = icmp eq i8 %c, 46
  br i1 %is_dot, label %cut, label %scan
cut:
  store i8 0, ptr %cp, align 1
  br label %done
done:
  ret void
}

attributes #0 = { nounwind memory(argmem: read) "no-builtins" }
attributes #1 = { nounwind "no-builtins" }
