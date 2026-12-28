; The harness supplies a private directory, a ten-byte file and an empty file.
%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlFileInfo = type { i32, i32, i64, i64 }
%struct.LmlFileReader = type { i64, i32, i32, [4096 x i8] }

declare void @lml_test_record(ptr, i32)
declare i32 @lml_fs_stat(ptr, i32, ptr, ptr)
declare i32 @lml_fs_fstat(i64, ptr, ptr)
declare i64 @lml_fs_open(ptr, i32, i32)
declare i64 @lml_fs_open_regular(ptr)
declare i32 @lml_fs_close(i64)
declare i32 @lml_fs_read_exact(i64, ptr, i64, ptr)
declare i32 @lml_fs_write_all(i64, ptr, i64, ptr)
declare void @lml_fs_reader_init(ptr, i64)
declare i32 @lml_fs_read_until(ptr, i8, i32, ptr)
declare i32 @lml_fs_read_regular_append_to_buf(ptr, ptr, i32)
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i1 @lml_buf_eq_cstr(ptr, ptr)

@digits = private constant [11 x i8] c"0123456789\00"
@first = private constant [4 x i8] c"012\00"
@second = private constant [3 x i8] c"34\00"
@third = private constant [6 x i8] c"56789\00"
@metadata = private constant [12 x i8] c"fs/metadata\00"
@missing = private constant [11 x i8] c"fs/missing\00"
@transfers = private constant [9 x i8] c"fs/exact\00"
@records = private constant [14 x i8] c"fs/read_until\00"
@exact_limit = private constant [19 x i8] c"fs/record_boundary\00"
@capped = private constant [18 x i8] c"fs/regular_append\00"

define dso_local void @test_missing_metadata(ptr %path) nounwind {
entry:
  %info = alloca %struct.LmlFileInfo, align 8
  %error = alloca i32, align 4
  store i32 123, ptr %info, align 4
  store i32 0, ptr %error, align 4
  %missing = call i32 @lml_fs_stat(ptr %path, i32 1, ptr %info, ptr %error)
  %err = load i32, ptr %error, align 4
  %bad = call i32 @lml_fs_fstat(i64 -1, ptr %info, ptr null)
  %unchanged = load i32, ptr %info, align 4
  %a = icmp eq i32 %missing, 0
  %b = icmp ne i32 %err, 0
  %c = icmp eq i32 %bad, -1
  %d = icmp eq i32 %unchanged, 123
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %ok = and i1 %ab, %cd
  %pass = zext i1 %ok to i32
  call void @lml_test_record(ptr @missing, i32 %pass)
  ret void
}

define internal void @check_metadata(ptr %file, ptr %empty, ptr %dir) nounwind {
entry:
  %info = alloca %struct.LmlFileInfo, align 8
  %err = alloca i32, align 4
  %np = getelementptr %struct.LmlFileInfo, ptr %info, i32 0, i32 1
  %sp = getelementptr %struct.LmlFileInfo, ptr %info, i32 0, i32 2
  %tp = getelementptr %struct.LmlFileInfo, ptr %info, i32 0, i32 3
  store %struct.LmlFileInfo zeroinitializer, ptr %info, align 8
  store i32 123, ptr %err, align 4
  %a = call i32 @lml_fs_stat(ptr %dir, i32 0, ptr %info, ptr %err)
  %e = load i32, ptr %err
  %dk = load i32, ptr %info
  %b = call i32 @lml_fs_stat(ptr %empty, i32 1, ptr %info, ptr null)
  %ek = load i32, ptr %info
  %ez = load i64, ptr %sp
  %c = call i32 @lml_fs_stat(ptr %file, i32 0, ptr %info, ptr null)
  %ns = load i32, ptr %np
  %sec = load i64, ptr %tp
  %fd = call i64 @lml_fs_open_regular(ptr %file)
  %d = call i32 @lml_fs_fstat(i64 %fd, ptr %info, ptr null)
  %fk = load i32, ptr %info
  %size = load i64, ptr %sp
  %n2 = load i32, ptr %np
  %t2 = load i64, ptr %tp
  %close = call i32 @lml_fs_close(i64 %fd)
  %ab = and i32 %a, %b
  %cd = and i32 %c, %d
  %all = and i32 %ab, %cd
  %success = icmp eq i32 %all, 1
  %clean = or i32 %close, %e
  %noerr = icmp eq i32 %clean, 0
  %isdir = icmp eq i32 %dk, 2
  %isempty = icmp eq i64 %ez, 0
  %ef = icmp eq i32 %ek, 1
  %ff = icmp eq i32 %fk, 1
  %sz = icmp eq i64 %size, 10
  %frac = icmp ult i32 %ns, 1000000000
  %same_ns = icmp eq i32 %n2, %ns
  %same_sec = icmp eq i64 %t2, %sec
  %types = and i1 %ef, %ff
  %sizes = and i1 %sz, %isempty
  %times = and i1 %same_ns, %same_sec
  %time = and i1 %times, %frac
  %files = and i1 %types, %sizes
  %kinds = and i1 %files, %isdir
  %status = and i1 %success, %noerr
  %vals = and i1 %kinds, %time
  %ok = and i1 %status, %vals
  %pass = zext i1 %ok to i32
  call void @lml_test_record(ptr @metadata, i32 %pass)
  ret void
}

define internal void @check_transfers(ptr %file) nounwind {
entry:
  %data = alloca [16 x i8], align 8
  %n = alloca i64, align 8
  store [16 x i8] zeroinitializer, ptr %data
  %zero = call i32 @lml_fs_write_all(i64 -1, ptr null, i64 0, ptr %n)
  %invalid = call i32 @lml_fs_write_all(i64 -1, ptr @digits, i64 -22, ptr %n)
  %w = call i64 @lml_fs_open(ptr %file, i32 1, i32 0)
  %written = call i32 @lml_fs_write_all(i64 %w, ptr @digits, i64 10, ptr %n)
  %wn = load i64, ptr %n, align 8
  %cw = call i32 @lml_fs_close(i64 %w)
  %r = call i64 @lml_fs_open_regular(ptr %file)
  %full = call i32 @lml_fs_read_exact(i64 %r, ptr %data, i64 4, ptr null)
  %tail = getelementptr i8, ptr %data, i32 4
  %partial = call i32 @lml_fs_read_exact(i64 %r, ptr %tail, i64 7, ptr %n)
  %rn = load i64, ptr %n, align 8
  %eof = call i32 @lml_fs_read_exact(i64 %r, ptr %tail, i64 1, ptr %n)
  %en = load i64, ptr %n, align 8
  %cr = call i32 @lml_fs_close(i64 %r)
  %ch = load i8, ptr %tail, align 1
  %match = icmp eq i8 %ch, 52
  %p = icmp eq i32 %partial, 2
  %bad = icmp slt i32 %invalid, 0
  %closes = or i32 %cw, %cr
  %clean = or i32 %closes, %eof
  %complete = icmp eq i32 %clean, 0
  %written_all = icmp eq i64 %wn, 10
  %read_all = icmp eq i64 %rn, 6
  %none = icmp eq i64 %en, 0
  %counts = and i1 %written_all, %read_all
  %progress = and i1 %counts, %none
  %partial_ok = and i1 %p, %match
  %valid = and i1 %partial_ok, %progress
  %failure = and i1 %complete, %bad
  %ok = and i1 %valid, %failure
  %a = and i32 %zero, %written
  %b = and i32 %a, %full
  %pass = select i1 %ok, i32 %b, i32 0
  call void @lml_test_record(ptr @transfers, i32 %pass)
  ret void
}

define internal void @check_records(ptr %file) nounwind {
entry:
  %buf = alloca %struct.LmlByteBuf, align 8
  %reader = alloca %struct.LmlFileReader, align 8
  call void @lml_buf_init(ptr %buf)
  %fd = call i64 @lml_fs_open_regular(ptr %file)
  call void @lml_fs_reader_init(ptr %reader, i64 %fd)
  %a = call i32 @lml_fs_read_until(ptr %reader, i8 50, i32 3, ptr %buf)
  %x = call i1 @lml_buf_eq_cstr(ptr %buf, ptr @first)
  %b = call i32 @lml_fs_read_until(ptr %reader, i8 10, i32 2, ptr %buf)
  %y = call i1 @lml_buf_eq_cstr(ptr %buf, ptr @second)
  %c = call i32 @lml_fs_read_until(ptr %reader, i8 10, i32 7, ptr %buf)
  %z = call i1 @lml_buf_eq_cstr(ptr %buf, ptr @third)
  %d = call i32 @lml_fs_read_until(ptr %reader, i8 10, i32 7, ptr %buf)
  %close = call i32 @lml_fs_close(i64 %fd)
  %delim = icmp eq i32 %a, 1
  %limit = icmp eq i32 %b, -75
  %partial = icmp eq i32 %c, 2
  %errors = or i32 %d, %close
  %end = icmp eq i32 %errors, 0
  %one = and i1 %delim, %x
  %two = and i1 %limit, %y
  %three = and i1 %partial, %z
  %front = and i1 %one, %two
  %tail = and i1 %three, %end
  %ok = and i1 %front, %tail
  %pass = zext i1 %ok to i32
  call void @lml_test_record(ptr @records, i32 %pass)
  %again = call i64 @lml_fs_open_regular(ptr %file)
  call void @lml_fs_reader_init(ptr %reader, i64 %again)
  %max = call i32 @lml_fs_read_until(ptr %reader, i8 10, i32 10, ptr %buf)
  %matched = call i1 @lml_buf_eq_cstr(ptr %buf, ptr @digits)
  %next = call i32 @lml_fs_read_until(ptr %reader, i8 10, i32 1, ptr %buf)
  %closed = call i32 @lml_fs_close(i64 %again)
  %boundary = icmp eq i32 %max, -75
  %read_ok = and i1 %boundary, %matched
  %rest = or i32 %next, %closed
  %eof = icmp eq i32 %rest, 0
  %unblocked = and i1 %read_ok, %eof
  %passed = zext i1 %unblocked to i32
  call void @lml_test_record(ptr @exact_limit, i32 %passed)
  %added = call i32 @lml_fs_read_regular_append_to_buf(ptr %file, ptr %buf, i32 10)
  %too_big = call i32 @lml_fs_read_regular_append_to_buf(ptr %file, ptr %buf, i32 9)
  %kept = call i1 @lml_buf_eq_cstr(ptr %buf, ptr @digits)
  %rejected = icmp eq i32 %too_big, 0
  %rollback = and i1 %kept, %rejected
  %result = select i1 %rollback, i32 %added, i32 0
  call void @lml_test_record(ptr @capped, i32 %result)
  call void @lml_buf_free(ptr %buf)
  ret void
}

define dso_local void @test_file_ops(ptr %file, ptr %empty, ptr %dir) nounwind {
entry:
  call void @check_metadata(ptr %file, ptr %empty, ptr %dir)
  call void @check_transfers(ptr %file)
  call void @check_records(ptr %file)
  ret void
}
