; Hold one parent descriptor for every create, cleanup and rename operation.
; Native hooks return a descriptor or negative errno, or 0 / negative errno.
@dot = private unnamed_addr constant [2 x i8] c".\00", align 1

declare hidden i32 @lml_fs_write_leaf(ptr, ptr, i32, i1) nounwind memory(read)
declare hidden void @lml_fs_temp_name(ptr, ptr) nounwind
declare hidden i64 @lml_fs_parent(ptr) nounwind
declare hidden i64 @lml_fs_create_at(i64, ptr, i32) nounwind
declare hidden i32 @lml_fs_chmod(i64, i32) nounwind
declare hidden i32 @lml_fs_replace_at(i64, ptr, ptr) nounwind
declare hidden void @lml_fs_unlink_at(i64, ptr) nounwind
declare ptr @lml_str_dup_slice(ptr, i32) nounwind
declare void @lml_free(ptr) nounwind
declare i32 @lml_fs_write_all(i64, ptr, i64, ptr) nounwind
declare i32 @lml_fs_close(i64) nounwind

define hidden i32 @lml_fs_publish(ptr %path, ptr %data, i32 %len, i32 %mode, i1 %exclusive) nounwind {
entry:
  %tmp = alloca [22 x i8], align 1
  %offset = call i32 @lml_fs_write_leaf(ptr %path, ptr %data, i32 %len, i1 false)
  %invalid = icmp slt i32 %offset, 0
  br i1 %invalid, label %reject, label %parent
reject:
  ret i32 22
parent:
  %base = getelementptr i8, ptr %path, i32 %offset
  %bare = icmp eq i32 %offset, 0
  br i1 %bare, label %open, label %copy
copy:
  %prefix = call ptr @lml_str_dup_slice(ptr %path, i32 %offset)
  %oom = icmp eq ptr %prefix, null
  br i1 %oom, label %no_mem, label %open
no_mem:
  ret i32 12
open:
  %dir = phi ptr [ @dot, %parent ], [ %prefix, %copy ]
  %owned = phi ptr [ null, %parent ], [ %prefix, %copy ]
  br label %lookup
lookup:
  %dfd = call i64 @lml_fs_parent(ptr %dir)
  %again = icmp eq i64 %dfd, -4
  br i1 %again, label %lookup, label %ready
ready:
  call void @lml_free(ptr %owned)
  %bad = icmp slt i64 %dfd, 0
  br i1 %bad, label %failed, label %choose
failed:
  %negative = trunc i64 %dfd to i32
  %error = sub i32 0, %negative
  ret i32 %error
choose:
  %explicit = icmp sgt i32 %mode, 0
  %permissions = select i1 %explicit, i32 %mode, i32 420
  br i1 %exclusive, label %create, label %temporary
temporary:
  %attempt = phi i32 [ 0, %choose ], [ %next, %collision ]
  call void @lml_fs_temp_name(ptr %tmp, ptr %base)
  br label %create
create:
  %tries = phi i32 [ 0, %choose ], [ %attempt, %temporary ]
  %name = phi ptr [ %base, %choose ], [ %tmp, %temporary ]
  br label %retry
retry:
  %fd = call i64 @lml_fs_create_at(i64 %dfd, ptr %name, i32 %permissions)
  %intr = icmp eq i64 %fd, -4
  br i1 %intr, label %retry, label %check
check:
  %opened = icmp sge i64 %fd, 0
  br i1 %opened, label %write, label %open_error
open_error:
  %exists = icmp eq i64 %fd, -17
  %retryable = select i1 %exclusive, i1 false, i1 %exists
  br i1 %retryable, label %collision, label %give_up
collision:
  %next = add i32 %tries, 1
  %more = icmp ult i32 %next, 64
  br i1 %more, label %temporary, label %give_up
give_up:
  %rc = trunc i64 %fd to i32
  br label %finish
write:
  %size = zext i32 %len to i64
  %written = call i32 @lml_fs_write_all(i64 %fd, ptr %data, i64 %size, ptr null)
  %complete = icmp eq i32 %written, 1
  br i1 %complete, label %check_mode, label %close
check_mode:
  ; For implicit 0644, leave the process umask in effect.
  br i1 %explicit, label %chmod, label %close
chmod:
  %mode_rc = call i32 @lml_fs_chmod(i64 %fd, i32 %permissions)
  br label %close
close:
  %first = phi i32 [ %written, %write ], [ 0, %check_mode ], [ %mode_rc, %chmod ]
  %closed = call i32 @lml_fs_close(i64 %fd)
  %ok = icmp eq i32 %first, 0
  %status = select i1 %ok, i32 %closed, i32 %first
  %done = icmp eq i32 %status, 0
  br i1 %done, label %publish, label %cleanup
publish:
  br i1 %exclusive, label %finish, label %rename
rename:
  %moved = call i32 @lml_fs_replace_at(i64 %dfd, ptr %name, ptr %base)
  %success = icmp eq i32 %moved, 0
  br i1 %success, label %finish, label %cleanup
cleanup:
  %saved = phi i32 [ %status, %close ], [ %moved, %rename ]
  call void @lml_fs_unlink_at(i64 %dfd, ptr %name)
  br label %finish
finish:
  %result = phi i32 [ %rc, %give_up ], [ 0, %publish ], [ 0, %rename ], [ %saved, %cleanup ]
  %dc = call i32 @lml_fs_close(i64 %dfd)
  %errno = sub i32 0, %result
  ret i32 %errno
}
