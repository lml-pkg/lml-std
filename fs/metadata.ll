; Kind (1 regular, 2 directory, 3 link/reparse point, 4 other), fractional
; nanoseconds, byte length and signed Unix seconds. Native layouts stay private.
%struct.LmlFileInfo = type { i32, i32, i64, i64 }

declare hidden i32 @lml_fs_query(ptr, i64, i32, ptr, ptr) nounwind
declare void @lml_path_normalize_separators_inplace(ptr captures(none)) nounwind memory(argmem: readwrite)
declare i32 @lml_str_len(ptr)
declare ptr @lml_str_dup_slice(ptr, i32)
declare void @lml_free(ptr)

; API: Fill LmlFileInfo on 1. Return 0 for a missing path, -1 for other errors. Set follow=0 to inspect the final link. Optional os_error receives the native error or zero.
define dso_local i32 @lml_fs_stat(ptr %path, i32 %follow, ptr %info, ptr %os_error) nounwind {
entry:
  %null = icmp eq ptr %path, null
  %no_out = icmp eq ptr %info, null
  %bad = or i1 %null, %no_out
  br i1 %bad, label %invalid, label %check
check:
  %nofollow = icmp eq i32 %follow, 0
  br i1 %nofollow, label %measure, label %native
measure:
  ; A trailing separator normally forces a directory lookup, even with
  ; AT_SYMLINK_NOFOLLOW. Strip it on a private copy, preserving roots.
  %len = call i32 @lml_str_len(ptr %path)
  %long = icmp slt i32 %len, 0
  br i1 %long, label %invalid, label %size
size:
  %has_tail = icmp sgt i32 %len, 1
  br i1 %has_tail, label %tail, label %native
tail:
  %last = sub i32 %len, 1
  %p = getelementptr i8, ptr %path, i32 %last
  %c = load i8, ptr %p, align 1
  %slash = icmp eq i8 %c, 47
  %backslash = icmp eq i8 %c, 92
  %trim = or i1 %slash, %backslash
  br i1 %trim, label %copy, label %native
copy:
  %tmp = call ptr @lml_str_dup_slice(ptr %path, i32 %len)
  %oom = icmp eq ptr %tmp, null
  br i1 %oom, label %invalid, label %normalize
normalize:
  call void @lml_path_normalize_separators_inplace(ptr %tmp)
  %r = call i32 @lml_fs_query(ptr %tmp, i64 -1, i32 0, ptr %info, ptr %os_error)
  call void @lml_free(ptr %tmp)
  ret i32 %r
native:
  %status = call i32 @lml_fs_query(ptr %path, i64 -1, i32 %follow, ptr %info, ptr %os_error)
  ret i32 %status
invalid:
  %report = icmp ne ptr %os_error, null
  br i1 %report, label %clear, label %fail
clear:
  store i32 0, ptr %os_error, align 4
  br label %fail
fail:
  ret i32 -1
}

; API: Query a borrowed file descriptor without changing its position. Return 1 with LmlFileInfo, or -1 and preserve the output. Optional os_error receives the native error or zero.
define dso_local i32 @lml_fs_fstat(i64 %fd, ptr %info, ptr %os_error) nounwind {
entry:
  %status = call i32 @lml_fs_query(ptr null, i64 %fd, i32 1, ptr %info, ptr %os_error)
  ret i32 %status
}
