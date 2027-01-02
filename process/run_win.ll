; Win64 command primitives. STARTUPINFOEXW restricts inheritance to the
; selected standard streams, including when other children run concurrently.
%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlProcessResult = type { i32, i32, i32 }
@nul_w = private constant [4 x i16] [i16 78, i16 85, i16 76, i16 0]

declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare void @lml_buf_init(ptr captures(none))
declare void @lml_buf_free(ptr captures(none))
declare i32 @lml_cli_quote_windows(i32, ptr captures(address_is_null), ptr)
declare i32 @lml_utf8_validate(ptr captures(address_is_null), i32, ptr captures(address_is_null))
declare ptr @lml_utf8_to_utf16_alloc(ptr captures(address_is_null), i32)
declare hidden ptr @lml_fs_path_wide_checked(ptr, ptr captures(address_is_null))
declare i32 @lml_fs_write_pipe_all(i64, ptr, i64, ptr captures(address_is_null)) nounwind
declare i32 @lml_fs_close(i64) nounwind
declare hidden i32 @lml_proc_drain(i64, ptr, i32, i64, i64) nounwind
declare dllimport ptr @GetCurrentProcess()
declare dllimport ptr @GetStdHandle(i32)
declare dllimport i32 @GetLastError()
declare dllimport i32 @DuplicateHandle(ptr, ptr, ptr, ptr, i32, i32, i32)
declare dllimport ptr @CreateFileW(ptr, i32, i32, ptr, i32, i32, ptr)
declare dllimport i32 @CreatePipe(ptr, ptr, ptr, i32)
declare dllimport i32 @SetHandleInformation(ptr, i32, i32)
declare dllimport i32 @CloseHandle(ptr)
declare dllimport i32 @InitializeProcThreadAttributeList(ptr, i32, i32, ptr)
declare dllimport i32 @UpdateProcThreadAttribute(ptr, i32, i64, ptr, i64, ptr, ptr)
declare dllimport void @DeleteProcThreadAttributeList(ptr)
declare dllimport i32 @CreateProcessW(ptr, ptr, ptr, ptr, i32, i32, ptr, ptr, ptr, ptr)
declare dllimport i32 @PeekNamedPipe(ptr, ptr, i32, ptr, ptr, ptr)
declare dllimport i32 @WaitForSingleObject(ptr, i32)
declare dllimport i32 @GetExitCodeProcess(ptr, ptr)
declare dllimport i32 @TerminateProcess(ptr, i32)

define internal void @close_handle(ptr captures(none) %slot) nounwind {
entry:
  %handle = load ptr, ptr %slot, align 8
  %open = icmp ne ptr %handle, null
  br i1 %open, label %close, label %done
close:
  %rc = call i32 @CloseHandle(ptr %handle)
  br label %done
done:
  ret void
}

; Use a private inheritable copy. Missing standard streams get NUL. Never
; change the flags of a borrowed handle in the parent.
define internal i32 @stream_handle(i32 %id, ptr %sa, ptr captures(none) %out) nounwind {
entry:
  %copy = alloca ptr, align 8
  %silence = icmp eq i32 %id, 0
  br i1 %silence, label %fallback, label %standard
standard:
  %std = call ptr @GetStdHandle(i32 %id)
  %missing = icmp eq ptr %std, null
  %invalid = icmp eq ptr %std, inttoptr (i64 -1 to ptr)
  %absent = or i1 %missing, %invalid
  br i1 %absent, label %fallback, label %dup
dup:
  %self = call ptr @GetCurrentProcess()
  %ok = call i32 @DuplicateHandle(ptr %self, ptr %std, ptr %self, ptr %copy, i32 0, i32 1, i32 2)
  %copied = icmp ne i32 %ok, 0
  br i1 %copied, label %save, label %fail
save:
  %handle = load ptr, ptr %copy, align 8
  store ptr %handle, ptr %out, align 8
  ret i32 1
fallback:
  %read = icmp eq i32 %id, -10
  %access = select i1 %read, i32 -2147483648, i32 1073741824
  %nul = call ptr @CreateFileW(ptr @nul_w, i32 %access, i32 3, ptr %sa, i32 3, i32 128, ptr null)
  %failed = icmp eq ptr %nul, inttoptr (i64 -1 to ptr)
  br i1 %failed, label %fail, label %use_null
use_null:
  store ptr %nul, ptr %out, align 8
  ret i32 1
fail:
  ret i32 0
}

; Slots 0..2 belong to the child, 3..4 to the parent. Every initialized
; slot belongs to the caller, even if the next operation fails.
define internal i32 @streams(ptr %slots, i32 %mode) nounwind {
entry:
  %sa = alloca { i32, ptr, i32 }, align 8
  %r = alloca ptr, align 8
  %w = alloca ptr, align 8
  store { i32, ptr, i32 } { i32 24, ptr null, i32 1 }, ptr %sa, align 8
  %out = getelementptr ptr, ptr %slots, i32 1
  %err = getelementptr ptr, ptr %slots, i32 2
  %reader = getelementptr ptr, ptr %slots, i32 3
  %writer = getelementptr ptr, ptr %slots, i32 4
  %filter = icmp eq i32 %mode, 3
  br i1 %filter, label %pipe_in, label %copy_in
pipe_in:
  %ip = call i32 @CreatePipe(ptr %r, ptr %w, ptr %sa, i32 0)
  %created = icmp ne i32 %ip, 0
  br i1 %created, label %own_in, label %fail
own_in:
  %ir = load ptr, ptr %r, align 8
  %iw = load ptr, ptr %w, align 8
  store ptr %ir, ptr %slots, align 8
  store ptr %iw, ptr %writer, align 8
  %in_rc = call i32 @SetHandleInformation(ptr %iw, i32 1, i32 0)
  %in_ok = icmp ne i32 %in_rc, 0
  br i1 %in_ok, label %pipe_out, label %fail
copy_in:
  %i = call i32 @stream_handle(i32 -10, ptr %sa, ptr %slots)
  %valid_in = icmp ne i32 %i, 0
  br i1 %valid_in, label %choose, label %fail
choose:
  %inherit = icmp eq i32 %mode, 0
  br i1 %inherit, label %copy_out, label %pipe_out
copy_out:
  %o = call i32 @stream_handle(i32 -11, ptr %sa, ptr %out)
  %valid_out = icmp ne i32 %o, 0
  br i1 %valid_out, label %copy_err, label %fail
pipe_out:
  %op = call i32 @CreatePipe(ptr %r, ptr %w, ptr %sa, i32 0)
  %made = icmp ne i32 %op, 0
  br i1 %made, label %own_out, label %fail
own_out:
  %rd = load ptr, ptr %r, align 8
  %wr = load ptr, ptr %w, align 8
  store ptr %rd, ptr %reader, align 8
  store ptr %wr, ptr %out, align 8
  %out_rc = call i32 @SetHandleInformation(ptr %rd, i32 1, i32 0)
  %out_ok = icmp ne i32 %out_rc, 0
  br i1 %out_ok, label %choose_err, label %fail
choose_err:
  %merged = icmp eq i32 %mode, 1
  br i1 %merged, label %share, label %copy_err
share:
  store ptr %wr, ptr %err, align 8
  ret i32 1
copy_err:
  %id = phi i32 [ -12, %copy_out ], [ 0, %choose_err ]
  %e = call i32 @stream_handle(i32 %id, ptr %sa, ptr %err)
  ret i32 %e
fail:
  ret i32 0
}

define internal i64 @spawn_windows(ptr %exe, ptr %cmd, ptr %cwd, i32 %mode, ptr %pipes, ptr %error) nounwind {
entry:
  %handles = alloca [5 x ptr], align 8
  %si = alloca [112 x i8], align 8
  %pi = alloca [24 x i8], align 8
  %size = alloca i64, align 8
  store [5 x ptr] zeroinitializer, ptr %handles, align 8
  %merged = icmp eq i32 %mode, 1
  %out = getelementptr ptr, ptr %handles, i32 1
  %err = getelementptr ptr, ptr %handles, i32 2
  %reader = getelementptr ptr, ptr %handles, i32 3
  %writer = getelementptr ptr, ptr %handles, i32 4
  %rc = call i32 @streams(ptr %handles, i32 %mode)
  %ready = icmp ne i32 %rc, 0
  br i1 %ready, label %measure, label %fail
measure:
  store i64 0, ptr %size, align 8
  %query = call i32 @InitializeProcThreadAttributeList(ptr null, i32 1, i32 0, ptr %size)
  %needed = load i64, ptr %size, align 8
  %nonzero = icmp ne i64 %needed, 0
  br i1 %nonzero, label %allocate, label %fail
allocate:
  %attrs = call ptr @lml_alloc_zero(i64 %needed)
  %allocated = icmp ne ptr %attrs, null
  br i1 %allocated, label %init, label %oom
init:
  %init_rc = call i32 @InitializeProcThreadAttributeList(ptr %attrs, i32 1, i32 0, ptr %size)
  %initialized = icmp ne i32 %init_rc, 0
  br i1 %initialized, label %update, label %init_fail
update:
  ; PROC_THREAD_ATTRIBUTE_HANDLE_LIST contains each inherited handle once.
  %length = select i1 %merged, i64 16, i64 24
  %updated = call i32 @UpdateProcThreadAttribute(ptr %attrs, i32 0, i64 131074, ptr %handles, i64 %length, ptr null, ptr null)
  %set = icmp ne i32 %updated, 0
  br i1 %set, label %create, label %creation_fail
create:
  store [112 x i8] zeroinitializer, ptr %si, align 8
  store i32 112, ptr %si, align 4
  %flags = getelementptr i8, ptr %si, i64 60
  store i32 256, ptr %flags, align 4
  %std = getelementptr i8, ptr %si, i64 80
  %list = load [3 x ptr], ptr %handles, align 8
  store [3 x ptr] %list, ptr %std, align 8
  %ap = getelementptr i8, ptr %si, i64 104
  store ptr %attrs, ptr %ap, align 8
  %created = call i32 @CreateProcessW(ptr %exe, ptr %cmd, ptr null, ptr null, i32 1, i32 524288, ptr null, ptr %cwd, ptr %si, ptr %pi)
  %ok = icmp ne i32 %created, 0
  br i1 %ok, label %success, label %creation_fail
success:
  %process = load ptr, ptr %pi, align 8
  %thread_p = getelementptr ptr, ptr %pi, i32 1
  call void @close_handle(ptr %thread_p)
  %token = ptrtoint ptr %process to i64
  %capture = icmp ne i32 %mode, 0
  br i1 %capture, label %transfer, label %release
transfer:
  %parents = load [2 x ptr], ptr %reader, align 8
  store [2 x ptr] %parents, ptr %pipes, align 8
  br label %release
creation_fail:
  %creation_code = call i32 @GetLastError()
  store i32 %creation_code, ptr %error, align 4
  br label %release
release:
  %child = phi i64 [ %token, %success ], [ %token, %transfer ], [ 0, %creation_fail ]
  call void @DeleteProcThreadAttributeList(ptr %attrs)
  call void @lml_free(ptr %attrs)
  %started = icmp ne i64 %child, 0
  br i1 %started, label %finish, label %cleanup
init_fail:
  %init_code = call i32 @GetLastError()
  store i32 %init_code, ptr %error, align 4
  call void @lml_free(ptr %attrs)
  br label %cleanup
oom:
  store i32 8, ptr %error, align 4
  br label %cleanup
fail:
  %code = call i32 @GetLastError()
  store i32 %code, ptr %error, align 4
  br label %cleanup
cleanup:
  call void @close_handle(ptr %reader)
  call void @close_handle(ptr %writer)
  br label %finish
finish:
  %result = phi i64 [ 0, %cleanup ], [ %child, %release ]
  call void @close_handle(ptr %handles)
  call void @close_handle(ptr %out)
  br i1 %merged, label %done, label %close_err
close_err:
  call void @close_handle(ptr %err)
  br label %done
done:
  ret i64 %result
}

define hidden i64 @lml_proc_start(ptr %exe, i32 %argc, ptr %argv, ptr %cwd, i32 %mode, ptr %pipes, ptr %error) nounwind {
entry:
  %buf = alloca %struct.LmlByteBuf, align 8
  %name = call ptr @lml_fs_path_wide_checked(ptr %exe, ptr %error)
  %has_name = icmp ne ptr %name, null
  br i1 %has_name, label %check_dir, label %fail
check_dir:
  %use_cwd = icmp ne ptr %cwd, null
  br i1 %use_cwd, label %convert_dir, label %quote
convert_dir:
  %dir_w = call ptr @lml_fs_path_wide_checked(ptr %cwd, ptr %error)
  %has_dir = icmp ne ptr %dir_w, null
  br i1 %has_dir, label %quote, label %release_name
quote:
  %dir = phi ptr [ null, %check_dir ], [ %dir_w, %convert_dir ]
  call void @lml_buf_init(ptr %buf)
  %quoted = call i32 @lml_cli_quote_windows(i32 %argc, ptr %argv, ptr %buf)
  %ok = icmp ne i32 %quoted, 0
  br i1 %ok, label %validate, label %oom
validate:
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  %len = load i32, ptr %lp, align 4
  %text = load ptr, ptr %buf, align 8
  %valid = call i32 @lml_utf8_validate(ptr %text, i32 %len, ptr null)
  %utf8 = icmp ne i32 %valid, 0
  br i1 %utf8, label %convert, label %encoding
convert:
  %cmd = call ptr @lml_utf8_to_utf16_alloc(ptr %text, i32 %len)
  %converted = icmp ne ptr %cmd, null
  br i1 %converted, label %launch, label %oom
launch:
  %token = call i64 @spawn_windows(ptr %name, ptr %cmd, ptr %dir, i32 %mode, ptr %pipes, ptr %error)
  call void @lml_free(ptr %cmd)
  br label %finish
encoding:
  store i32 1113, ptr %error, align 4
  br label %finish
oom:
  store i32 8, ptr %error, align 4
  br label %finish
finish:
  %r = phi i64 [ %token, %launch ], [ 0, %encoding ], [ 0, %oom ]
  call void @lml_buf_free(ptr %buf)
  call void @lml_free(ptr %dir)
  br label %release_name
release_name:
  %result = phi i64 [ 0, %convert_dir ], [ %r, %finish ]
  call void @lml_free(ptr %name)
  ret i64 %result
fail:
  ret i64 0
}

define hidden i32 @lml_proc_join(i64 %child, i1 %block, ptr %result) nounwind {
entry:
  %process = inttoptr i64 %child to ptr
  %timeout = select i1 %block, i32 -1, i32 0
  %rc = call i32 @WaitForSingleObject(ptr %process, i32 %timeout)
  switch i32 %rc, label %fail [ i32 0, label %status
                                i32 258, label %pending ]
pending:
  ret i32 0
status:
  %read = call i32 @GetExitCodeProcess(ptr %process, ptr %result)
  %ok = icmp ne i32 %read, 0
  br i1 %ok, label %done, label %fail
fail:
  %code = call i32 @GetLastError()
  %err = getelementptr %struct.LmlProcessResult, ptr %result, i32 0, i32 2
  store i32 %code, ptr %err, align 4
  br label %done
done:
  %success = phi i32 [ -1, %fail ], [ 1, %status ]
  %closed = call i32 @CloseHandle(ptr %process)
  ret i32 %success
}

define hidden void @lml_proc_terminate(i64 %child) nounwind {
entry:
  %process = inttoptr i64 %child to ptr
  %terminated = call i32 @TerminateProcess(ptr %process, i32 1)
  ret void
}

define hidden i32 @lml_proc_ready(i64 %fd) nounwind {
entry:
  %bytes = alloca i32, align 4
  %handle = inttoptr i64 %fd to ptr
  %rc = call i32 @PeekNamedPipe(ptr %handle, ptr null, i32 0, ptr null, ptr %bytes, ptr null)
  %ok = icmp ne i32 %rc, 0
  br i1 %ok, label %available, label %error
available:
  %n = load i32, ptr %bytes, align 4
  %data = icmp ne i32 %n, 0
  %ready = zext i1 %data to i32
  ret i32 %ready
error:
  %code = call i32 @GetLastError()
  %eof = icmp eq i32 %code, 109
  %result = select i1 %eof, i32 1, i32 -1
  ret i32 %result
}

define hidden i32 @lml_proc_filter_io(i64 %wr, i64 %rd, ptr %body, i64 %body_len, ptr %out_buf, i32 %max_bytes) nounwind {
entry:
  %written = call i32 @lml_fs_write_pipe_all(i64 %wr, ptr %body, i64 %body_len, ptr null)
  %cw = call i32 @lml_fs_close(i64 %wr)
  %sent = icmp eq i32 %written, 1
  %closed = icmp eq i32 %cw, 0
  %ok = and i1 %sent, %closed
  br i1 %ok, label %collect, label %fail
collect:
  %read = call i32 @lml_proc_drain(i64 %rd, ptr %out_buf, i32 %max_bytes, i64 0, i64 0)
  ret i32 %read
fail:
  ret i32 -1
}
