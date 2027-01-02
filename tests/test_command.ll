; POSIX uses /bin/sh as a test executable. Windows re-enters this test image
; with the same counted argument vectors. The library does not run a shell.
%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlProcessResult = type { i32, i32, i32 }

declare void @lml_test_record(ptr, i32)
declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare i32 @lml_fs_write_pipe_all(i64, ptr, i64, ptr)
declare void @lml_buf_init(ptr)
declare void @lml_buf_clear(ptr)
declare void @lml_buf_free(ptr)
declare i1 @lml_buf_eq_cstr(ptr, ptr)
declare i32 @lml_process_run(ptr, i32, ptr, ptr, ptr, i32, i32, i32, ptr)
declare i64 @lml_process_spawn(ptr, i32, ptr, ptr, ptr)
declare i32 @lml_process_wait(i64, ptr)
declare i64 @lml_process_wait_any(ptr, i32, ptr)
declare i32 @lml_process_run_filter(ptr, ptr, i32, ptr)
declare hidden ptr @std_command_exe(ptr)
@std_temp = external global [1024 x i8]
@child_flag = hidden constant [3 x i8] c"-c\00"
@child_empty = hidden constant [1 x i8] c"\00"
@child_token = hidden constant [12 x i8] c"a b\22\ED\95\9C\EA\B8\80\5C\00"
@merged = private constant [13 x i8] c"a b\22\ED\95\9C\EA\B8\80\5CE\00"
@child_exit127 = hidden constant [9 x i8] c"exit 127\00"
@child_exit9 = hidden constant [7 x i8] c"exit 9\00"
@child_copy = hidden constant [14 x i8] c"exec /bin/cat\00"
@missing = private constant [34 x i8] c"./lml-missing-12345/no-executable\00"
@child_streams = hidden constant [82 x i8] c"[ -f x ] && [ \22$#\22 -eq 1 ] && [ -z \22$1\22 ] || exit 3; printf %s \22$0\22; printf E >&2\00"
@child_big = hidden constant [55 x i8] c"exec /bin/dd if=/dev/zero bs=4096 count=64 2>/dev/null\00"
@child_hang = hidden constant [20 x i8] c"while :; do :; done\00"
@body = private constant [12 x i8] c"filter text\00"
@sig = private constant [14 x i8] c"kill -TERM $$\00"
@name_exit = private constant [23 x i8] c"process/launch_vs_exit\00"
@name_args = private constant [25 x i8] c"process/cwd_argv_streams\00"
@name_limit = private constant [22 x i8] c"process/capture_limit\00"
@name_timeout = private constant [16 x i8] c"process/timeout\00"
@early = private constant [21 x i8] c"process/filter_early\00"
@name_filter = private constant [15 x i8] c"process/filter\00"
@name_wait = private constant [19 x i8] c"process/owned_wait\00"
@name_signal = private constant [15 x i8] c"process/signal\00"
@name_bad = private constant [16 x i8] c"process/invalid\00"

define internal void @record(ptr %name, i1 %pass) nounwind {
entry:
  %ok = zext i1 %pass to i32
  call void @lml_test_record(ptr %name, i32 %ok)
  ret void
}

define internal void @check_launch(ptr %exe, ptr %args, ptr %script, ptr %result) nounwind {
entry:
  store ptr @child_exit127, ptr %script, align 8
  %errp = getelementptr %struct.LmlProcessResult, ptr %result, i32 0, i32 2
  %bad = call i32 @lml_process_run(ptr @missing, i32 3, ptr %args, ptr null, ptr null, i32 0, i32 0, i32 0, ptr %result)
  %err = load i32, ptr %errp, align 4
  %absent = icmp eq i32 %bad, 0
  %reported = icmp ne i32 %err, 0
  %miss = and i1 %absent, %reported
  %bad_dir = call i64 @lml_process_spawn(ptr %exe, i32 3, ptr %args, ptr @missing, ptr %result)
  %no_dir = icmp eq i64 %bad_dir, 0
  %failed = and i1 %miss, %no_dir
  %ran = call i32 @lml_process_run(ptr %exe, i32 3, ptr %args, ptr null, ptr null, i32 0, i32 0, i32 0, ptr %result)
  %code = load i32, ptr %result, align 4
  %no_error = load i32, ptr %errp, align 4
  %ok = icmp eq i32 %ran, 1
  %expected = icmp eq i32 %code, 127
  %clear = icmp eq i32 %no_error, 0
  %exit = and i1 %ok, %expected
  %complete = and i1 %exit, %clear
  %pass = and i1 %complete, %failed
  call void @record(ptr @name_exit, i1 %pass)
  %empty = call i64 @lml_process_spawn(ptr %exe, i32 0, ptr %args, ptr null, ptr %result)
  %invalid = call i32 @lml_process_run(ptr %exe, i32 6, ptr %args, ptr null, ptr null, i32 0, i32 0, i32 0, ptr %result)
  %negative = call i32 @lml_process_run(ptr %exe, i32 3, ptr %args, ptr null, ptr null, i32 0, i32 0, i32 -1, ptr %result)
  %a = icmp eq i64 %empty, 0
  %b = or i32 %invalid, %negative
  %c = icmp eq i32 %b, 0
  %reject = and i1 %a, %c
  call void @record(ptr @name_bad, i1 %reject)
  ret void
}

define internal void @check_capture(ptr %exe, ptr %args, ptr %script, ptr %result) nounwind {
entry:
  %buf = alloca %struct.LmlByteBuf, align 8
  %len = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  call void @lml_buf_init(ptr %buf)
  store ptr @child_streams, ptr %script, align 8
  %both = call i32 @lml_process_run(ptr %exe, i32 5, ptr %args, ptr @std_temp, ptr %buf, i32 0, i32 12, i32 0, ptr %result)
  %a = call i1 @lml_buf_eq_cstr(ptr %buf, ptr @merged)
  call void @lml_buf_clear(ptr %buf)
  %one = call i32 @lml_process_run(ptr %exe, i32 5, ptr %args, ptr @std_temp, ptr %buf, i32 1, i32 11, i32 10000, ptr %result)
  %b = call i1 @lml_buf_eq_cstr(ptr %buf, ptr @child_token)
  %r = and i32 %both, %one
  %ran = icmp eq i32 %r, 1
  %outputs = and i1 %a, %b
  %args_ok = and i1 %ran, %outputs
  call void @record(ptr @name_args, i1 %args_ok)
  store ptr @child_big, ptr %script, align 8
  %over = call i32 @lml_process_run(ptr %exe, i32 3, ptr %args, ptr null, ptr %buf, i32 0, i32 8192, i32 10000, ptr %result)
  %original = call i1 @lml_buf_eq_cstr(ptr %buf, ptr @child_token)
  %limited = icmp eq i32 %over, -3
  %safe = and i1 %limited, %original
  %large = call i32 @lml_process_run(ptr %exe, i32 3, ptr %args, ptr null, ptr %buf, i32 1, i32 262144, i32 15000, ptr %result)
  %total = load i32, ptr %len, align 4
  %size = icmp eq i32 %total, 262155
  %complete = icmp eq i32 %large, 1
  %full = and i1 %size, %complete
  %bounds = and i1 %safe, %full
  call void @record(ptr @name_limit, i1 %bounds)
  store ptr @child_hang, ptr %script, align 8
  %timed = call i32 @lml_process_run(ptr %exe, i32 3, ptr %args, ptr null, ptr %buf, i32 0, i32 1, i32 25, ptr %result)
  %silent = call i32 @lml_process_run(ptr %exe, i32 3, ptr %args, ptr null, ptr null, i32 0, i32 0, i32 25, ptr %result)
  %t0 = icmp eq i32 %timed, -2
  %t1 = icmp eq i32 %silent, -2
  %timeouts = and i1 %t0, %t1
  call void @record(ptr @name_timeout, i1 %timeouts)
  store ptr @child_copy, ptr %script, align 8
  %in = getelementptr ptr, ptr %args, i32 3
  store ptr null, ptr %in, align 8
  %cat = call i32 @lml_process_run_filter(ptr %args, ptr @body, i32 11, ptr %buf)
  %text = call i1 @lml_buf_eq_cstr(ptr %buf, ptr @body)
  %cat_ok = icmp eq i32 %cat, 1
  %filter = and i1 %cat_ok, %text
  call void @record(ptr @name_filter, i1 %filter)
  ; The child exits before draining stdin. Exceed the pipe capacity so
  ; this exercises the failed write even when the parent runs first.
  store ptr @child_exit9, ptr %script, align 8
  %input = call ptr @lml_alloc_zero(i64 2097152)
  %allocated = icmp ne ptr %input, null
  %early_rc = call i32 @lml_process_run_filter(ptr %args, ptr %input, i32 2097152, ptr %buf)
  call void @lml_free(ptr %input)
  %early_rejected = icmp eq i32 %early_rc, 0
  %size_after = load i32, ptr %len, align 4
  %cleared = icmp eq i32 %size_after, 0
  %filter_both = and i1 %early_rejected, %cleared
  %bad_fd = call i32 @lml_fs_write_pipe_all(i64 -1, ptr @body, i64 1, ptr null)
  %pipe_error = icmp slt i32 %bad_fd, 0
  %early_checks = and i1 %allocated, %pipe_error
  %early_passed = and i1 %early_checks, %filter_both
  call void @record(ptr @early, i1 %early_passed)
  call void @lml_buf_free(ptr %buf)
  ret void
}

define internal void @check_wait(ptr %exe, ptr %args, ptr %script, ptr %result) nounwind {
entry:
  %slots = alloca [3 x i64], align 8
  store [3 x i64] zeroinitializer, ptr %slots, align 8
  %tail = getelementptr i64, ptr %slots, i32 2
  store ptr @child_exit127, ptr %script, align 8
  %unrelated = call i64 @lml_process_spawn(ptr %exe, i32 3, ptr %args, ptr null, ptr %result)
  store ptr @child_exit9, ptr %script, align 8
  %a = call i64 @lml_process_spawn(ptr %exe, i32 3, ptr %args, ptr null, ptr %result)
  %b = call i64 @lml_process_spawn(ptr %exe, i32 3, ptr %args, ptr null, ptr %result)
  store i64 %a, ptr %slots, align 8
  store i64 %b, ptr %tail, align 8
  %first = call i64 @lml_process_wait_any(ptr %slots, i32 3, ptr %result)
  %c1 = load i32, ptr %result, align 4
  %a_first = icmp eq i64 %first, %a
  %chosen = select i1 %a_first, ptr %slots, ptr %tail
  %other = select i1 %a_first, i64 %b, i64 %a
  store i64 0, ptr %chosen, align 8
  %second = call i64 @lml_process_wait_any(ptr %slots, i32 3, ptr %result)
  %c2 = load i32, ptr %result, align 4
  %both = icmp eq i64 %other, %second
  %first_ok = icmp eq i32 %c1, 9
  %second_ok = icmp eq i32 %c2, 9
  %two = and i1 %first_ok, %second_ok
  %owned = and i1 %both, %two
  %last = call i32 @lml_process_wait(i64 %unrelated, ptr %result)
  %c3 = load i32, ptr %result, align 4
  %joined = icmp eq i32 %last, 1
  %correct = icmp eq i32 %c3, 127
  %third = and i1 %joined, %correct
  %ok = and i1 %owned, %third
  call void @record(ptr @name_wait, i1 %ok)
  ret void
}

define dso_local void @test_command() nounwind {
entry:
  %scratch = alloca [4096 x i8], align 8
  %args = alloca [6 x ptr], align 8
  %result = alloca %struct.LmlProcessResult, align 4
  %exe = call ptr @std_command_exe(ptr %scratch)
  store [6 x ptr] [ ptr null, ptr @child_flag, ptr null, ptr @child_token, ptr @child_empty, ptr null ], ptr %args, align 8
  store ptr %exe, ptr %args, align 8
  %script = getelementptr ptr, ptr %args, i32 2
  call void @check_launch(ptr %exe, ptr %args, ptr %script, ptr %result)
  call void @check_capture(ptr %exe, ptr %args, ptr %script, ptr %result)
  call void @check_wait(ptr %exe, ptr %args, ptr %script, ptr %result)
  %posix = icmp ne ptr %exe, %scratch
  br i1 %posix, label %signal, label %done
signal:
  store ptr @sig, ptr %script, align 8
  %rc = call i32 @lml_process_run(ptr %exe, i32 3, ptr %args, ptr null, ptr null, i32 0, i32 0, i32 0, ptr %result)
  %sp = getelementptr %struct.LmlProcessResult, ptr %result, i32 0, i32 1
  %signo = load i32, ptr %sp, align 4
  %code = load i32, ptr %result, align 4
  %ran = icmp eq i32 %rc, 1
  %term = icmp eq i32 %signo, 15
  %absent = icmp eq i32 %code, -1
  %a = and i1 %term, %absent
  %ok = and i1 %ran, %a
  call void @record(ptr @name_signal, i1 %ok)
  call void @check_duplex_filter(ptr %args, ptr %script)
  br label %done
done:
  ret void
}

@name_duplex = private constant [22 x i8] c"process/filter_duplex\00"

; Feed 200 KiB (> OS pipe buffer) through /bin/cat on POSIX to verify duplex
; stdin/stdout transfer completes without deadlocking and preserves every byte.
define internal void @check_duplex_filter(ptr %args, ptr %script) nounwind {
entry:
  %buf = alloca %struct.LmlByteBuf, align 8
  call void @lml_buf_init(ptr %buf)
  %input = call ptr @lml_alloc_zero(i64 204800)
  %allocated = icmp ne ptr %input, null
  br i1 %allocated, label %fill, label %fail
fill:
  %i = phi i64 [ 0, %entry ], [ %i1, %fill ]
  %m = mul i64 %i, 37
  %v = add i64 %m, 13
  %b = trunc i64 %v to i8
  %p = getelementptr i8, ptr %input, i64 %i
  store i8 %b, ptr %p, align 1
  %i1 = add i64 %i, 1
  %more = icmp ult i64 %i1, 204800
  br i1 %more, label %fill, label %run
run:
  store ptr @child_copy, ptr %script, align 8
  %term = getelementptr ptr, ptr %args, i32 3
  store ptr null, ptr %term, align 8
  %rc = call i32 @lml_process_run_filter(ptr %args, ptr %input, i32 204800, ptr %buf)
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  %out_len = load i32, ptr %lp, align 4
  %out_data = load ptr, ptr %buf, align 8
  %rc_ok = icmp eq i32 %rc, 1
  %len_ok = icmp eq i32 %out_len, 204800
  %data_ok = icmp ne ptr %out_data, null
  %a0 = and i1 %rc_ok, %len_ok
  %can_cmp = and i1 %a0, %data_ok
  br i1 %can_cmp, label %cmp, label %fail
cmp:
  %j = phi i64 [ 0, %run ], [ %j1, %cmp_next ]
  %ip = getelementptr i8, ptr %input, i64 %j
  %op = getelementptr i8, ptr %out_data, i64 %j
  %ib = load i8, ptr %ip, align 1
  %ob = load i8, ptr %op, align 1
  %eq = icmp eq i8 %ib, %ob
  br i1 %eq, label %cmp_next, label %fail
cmp_next:
  %j1 = add i64 %j, 1
  %cmore = icmp ult i64 %j1, 204800
  br i1 %cmore, label %cmp, label %check_empty
check_empty:
  %rc0 = call i32 @lml_process_run_filter(ptr %args, ptr null, i32 0, ptr %buf)
  %len0 = load i32, ptr %lp, align 4
  %e0 = icmp eq i32 %rc0, 1
  %e1 = icmp eq i32 %len0, 0
  %empty_ok = and i1 %e0, %e1
  br label %done
fail:
  br label %done
done:
  %pass = phi i1 [ false, %fail ], [ %empty_ok, %check_empty ]
  call void @lml_free(ptr %input)
  call void @lml_buf_free(ptr %buf)
  call void @record(ptr @name_duplex, i1 %pass)
  ret void
}
