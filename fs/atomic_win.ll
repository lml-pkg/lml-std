; Keep the destination and staging paths independent. Conversion and write
; failures must retain the native status across handle and buffer cleanup.
declare hidden i32 @lml_fs_write_leaf(ptr, ptr, i32, i1) nounwind memory(read)
declare hidden void @lml_fs_temp_name(ptr, ptr) nounwind
declare hidden ptr @lml_fs_path_wide_checked(ptr, ptr) nounwind
declare hidden i64 @lml_win_write_loop(i64, ptr, i64, i1, ptr, ptr) nounwind
declare ptr @lml_alloc(i64) nounwind
declare void @lml_free(ptr) nounwind
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare dllimport ptr @CreateFileW(ptr, i32, i32, ptr, i32, i32, ptr)
declare dllimport i32 @GetLastError()
declare dllimport i32 @CloseHandle(ptr)
declare dllimport i32 @DeleteFileW(ptr)
declare dllimport i32 @MoveFileExW(ptr, ptr, i32)

define hidden i32 @lml_fs_publish(ptr %path, ptr %data, i32 %len, i32 %mode, i1 %exclusive) nounwind {
entry:
  %error = alloca i32, align 4
  %offset = call i32 @lml_fs_write_leaf(ptr %path, ptr %data, i32 %len, i1 true)
  %invalid = icmp slt i32 %offset, 0
  br i1 %invalid, label %reject, label %convert
reject:
  ret i32 87
convert:
  %dest = call ptr @lml_fs_path_wide_checked(ptr %path, ptr %error)
  %bad = icmp eq ptr %dest, null
  br i1 %bad, label %invalid_name, label %choose
invalid_name:
  %path_error = load i32, ptr %error, align 4
  ret i32 %path_error
choose:
  %prefix = zext i32 %offset to i64
  %leaf = getelementptr i8, ptr %path, i64 %prefix
  br i1 %exclusive, label %create, label %stage
stage:
  %size = add i64 %prefix, 22
  %buffer = call ptr @lml_alloc(i64 %size)
  %oom = icmp eq ptr %buffer, null
  br i1 %oom, label %no_mem, label %prepare
no_mem:
  call void @lml_free(ptr %dest)
  ret i32 8
prepare:
  call void @llvm.memcpy.p0.p0.i64(ptr %buffer, ptr %path, i64 %prefix, i1 false)
  br label %temporary
temporary:
  %attempt = phi i32 [ 0, %prepare ], [ %next, %retry ]
  %tmp = phi ptr [ %buffer, %prepare ], [ %staging, %retry ]
  %suffix = getelementptr i8, ptr %tmp, i64 %prefix
  call void @lml_fs_temp_name(ptr %suffix, ptr %leaf)
  %wide = call ptr @lml_fs_path_wide_checked(ptr %tmp, ptr %error)
  %failed = icmp eq ptr %wide, null
  br i1 %failed, label %invalid_tmp, label %create
invalid_tmp:
  %tmp_error = load i32, ptr %error, align 4
  call void @lml_free(ptr %dest)
  call void @lml_free(ptr %tmp)
  ret i32 %tmp_error
create:
  %tries = phi i32 [ 0, %choose ], [ %attempt, %temporary ]
  %name = phi ptr [ %dest, %choose ], [ %wide, %temporary ]
  %allocated = phi ptr [ null, %choose ], [ %wide, %temporary ]
  %staging = phi ptr [ null, %choose ], [ %tmp, %temporary ]
  ; GENERIC_WRITE, CREATE_NEW, FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT
  %h = call ptr @CreateFileW(ptr %name, i32 1073741824, i32 0, ptr null, i32 1, i32 2097280, ptr null)
  %bad_handle = icmp eq ptr %h, inttoptr (i64 -1 to ptr)
  br i1 %bad_handle, label %open_error, label %opened
open_error:
  %eo = call i32 @GetLastError()
  %exists = icmp eq i32 %eo, 80
  %already = icmp eq i32 %eo, 183
  %collision = or i1 %exists, %already
  %candidate = select i1 %exclusive, i1 false, i1 %collision
  %next = add i32 %tries, 1
  %more = icmp ult i32 %next, 64
  %again = and i1 %candidate, %more
  br i1 %again, label %retry, label %finish
retry:
  call void @lml_free(ptr %allocated)
  br label %temporary
opened:
  %empty = icmp eq i32 %len, 0
  br i1 %empty, label %close, label %write
write:
  %fd = ptrtoint ptr %h to i64
  %n = zext i32 %len to i64
  %written = call i64 @lml_win_write_loop(i64 %fd, ptr %data, i64 %n, i1 false, ptr null, ptr %error)
  %ok = icmp eq i64 %written, %n
  br i1 %ok, label %close, label %write_error
write_error:
  %ew = load i32, ptr %error, align 4
  %discard = call i32 @CloseHandle(ptr %h)
  br label %cleanup
close:
  %rc = call i32 @CloseHandle(ptr %h)
  %closed = icmp ne i32 %rc, 0
  br i1 %closed, label %publish, label %close_error
close_error:
  %ec = call i32 @GetLastError()
  br label %cleanup
publish:
  br i1 %exclusive, label %finish, label %replace
replace:
  %mv = call i32 @MoveFileExW(ptr %name, ptr %dest, i32 1)
  %moved = icmp ne i32 %mv, 0
  br i1 %moved, label %finish, label %move_error
move_error:
  %em = call i32 @GetLastError()
  br label %cleanup
cleanup:
  %saved = phi i32 [ %ew, %write_error ], [ %ec, %close_error ], [ %em, %move_error ]
  %removed = call i32 @DeleteFileW(ptr %name)
  br label %finish
finish:
  %status = phi i32 [ %eo, %open_error ], [ 0, %publish ], [ 0, %replace ], [ %saved, %cleanup ]
  call void @lml_free(ptr %allocated)
  call void @lml_free(ptr %staging)
  call void @lml_free(ptr %dest)
  ret i32 %status
}
