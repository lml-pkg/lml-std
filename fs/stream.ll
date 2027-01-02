; Checked transfers and buffered delimiter reads over a borrowed descriptor.
%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlFileReader = type { i64, i32, i32, [4096 x i8] }

declare hidden void @lml_buf_restore(ptr captures(none), i32) nounwind
declare i64 @lml_fs_read(i64, ptr, i64)
declare hidden i64 @lml_fs_write_loop(i64, ptr, i64, i1, ptr captures(address_is_null)) nounwind
declare i64 @lml_fs_open_regular(ptr)
declare i32 @lml_fs_close(i64)
declare i32 @lml_slice_index_byte(ptr captures(address_is_null), i32, i8) nounwind memory(argmem: read)
declare i32 @lml_buf_push_bytes(ptr captures(none), ptr captures(address), i32) nounwind
declare void @lml_buf_clear(ptr captures(none)) nounwind

define internal void @save_progress(ptr captures(address_is_null) %progress, i64 %n) nounwind memory(argmem: write) {
entry:
  %save = icmp ne ptr %progress, null
  br i1 %save, label %store, label %done
store:
  store i64 %n, ptr %progress, align 8
  br label %done
done:
  ret void
}

; API: Read len bytes. Return 1 for complete, 0 for initial EOF, 2 for partial EOF or negative errno. Optional i64 progress receives the transferred length.
define dso_local i32 @lml_fs_read_exact(i64 %fd, ptr %buf, i64 %len, ptr captures(address_is_null) %progress) nounwind {
entry:
  %bad_fd = icmp slt i64 %fd, 0
  %neg = icmp slt i64 %len, 0
  %null = icmp eq ptr %buf, null
  %empty = icmp eq i64 %len, 0
  %bad = or i1 %neg, %null
  %bad_io = select i1 %empty, i1 false, i1 %bad
  %invalid = or i1 %bad_fd, %bad_io
  br i1 %invalid, label %reject, label %loop
reject:
  call void @save_progress(ptr %progress, i64 0)
  ret i32 -22
loop:
  %off = phi i64 [ 0, %entry ], [ %next, %advance ]
  %done = icmp eq i64 %off, %len
  br i1 %done, label %full, label %read
read:
  %dst = getelementptr i8, ptr %buf, i64 %off
  %left = sub i64 %len, %off
  %n = call i64 @lml_fs_read(i64 %fd, ptr %dst, i64 %left)
  %more = icmp sgt i64 %n, 0
  br i1 %more, label %advance, label %short
advance:
  %next = add i64 %off, %n
  br label %loop
short:
  call void @save_progress(ptr %progress, i64 %off)
  %first = icmp eq i64 %off, 0
  %eof = select i1 %first, i32 0, i32 2
  %error = icmp slt i64 %n, 0
  %code = trunc i64 %n to i32
  %status = select i1 %error, i32 %code, i32 %eof
  ret i32 %status
full:
  call void @save_progress(ptr %progress, i64 %len)
  ret i32 1
}

; API: Write all len bytes. Return 1 on complete transfer or negative errno, even after a partial write. Optional i64 progress receives the transferred length.
define dso_local i32 @lml_fs_write_all(i64 %fd, ptr %buf, i64 %len, ptr captures(address_is_null) %progress) nounwind {
entry:
  call void @save_progress(ptr %progress, i64 0)
  %bad_fd = icmp slt i64 %fd, 0
  br i1 %bad_fd, label %bad_arg, label %chk_empty
bad_arg:
  ret i32 -22
chk_empty:
  %empty = icmp eq i64 %len, 0
  br i1 %empty, label %success, label %write
write:
  %n = call i64 @lml_fs_write_loop(i64 %fd, ptr %buf, i64 %len, i1 false, ptr %progress)
  %complete = icmp eq i64 %n, %len
  %valid = icmp sgt i64 %len, 0
  %ok = and i1 %complete, %valid
  br i1 %ok, label %success, label %error
error:
  %err = trunc i64 %n to i32
  ret i32 %err
success:
  call void @save_progress(ptr %progress, i64 %len)
  ret i32 1
}

; API: Initialize an LmlFileReader with a borrowed descriptor. Keep using the same reader while buffered bytes remain. The caller closes the descriptor.
define dso_local void @lml_fs_reader_init(ptr captures(none) %reader, i64 %fd) nounwind memory(argmem: write) {
entry:
  %pos = getelementptr %struct.LmlFileReader, ptr %reader, i32 0, i32 1
  %len = getelementptr %struct.LmlFileReader, ptr %reader, i32 0, i32 2
  store i64 %fd, ptr %reader, align 8
  store i32 0, ptr %pos, align 4
  store i32 0, ptr %len, align 4
  ret void
}

; Scan each byte at most once. A limit or allocation failure leaves the
; unconsumed portion in the reader. A whole-file read never scans for a byte.
define internal i32 @read_record(ptr %reader, i8 %delim, i32 %limit, ptr %buf, i1 %whole) nounwind {
entry:
  %fd = load i64, ptr %reader, align 8
  %pp = getelementptr %struct.LmlFileReader, ptr %reader, i32 0, i32 1
  %lp = getelementptr %struct.LmlFileReader, ptr %reader, i32 0, i32 2
  %input = getelementptr %struct.LmlFileReader, ptr %reader, i32 0, i32 3
  br label %loop
loop:
  %used = phi i32 [ 0, %entry ], [ %total, %continue ]
  %pos = load i32, ptr %pp, align 4
  %len = load i32, ptr %lp, align 4
  %buffered = icmp ult i32 %pos, %len
  br i1 %buffered, label %scan, label %refill
refill:
  %read = call i64 @lml_fs_read(i64 %fd, ptr %input, i64 4096)
  %n = trunc i64 %read to i32
  %positive = icmp sgt i32 %n, 0
  br i1 %positive, label %filled, label %end
filled:
  store i32 0, ptr %pp, align 4
  store i32 %n, ptr %lp, align 4
  br label %scan
end:
  %error = icmp slt i32 %n, 0
  %empty = icmp eq i32 %used, 0
  %status = select i1 %empty, i32 0, i32 2
  %result = select i1 %error, i32 %n, i32 %status
  ret i32 %result
scan:
  %start = phi i32 [ %pos, %loop ], [ 0, %filled ]
  %endpos = phi i32 [ %len, %loop ], [ %n, %filled ]
  %available = sub i32 %endpos, %start
  %remaining = sub i32 %limit, %used
  %excess = icmp ugt i32 %available, %remaining
  %span = select i1 %excess, i32 %remaining, i32 %available
  %src = getelementptr i8, ptr %input, i32 %start
  %full = icmp eq i32 %span, 0
  br i1 %full, label %overflow, label %choose
overflow:
  ret i32 -75
choose:
  br i1 %whole, label %append, label %locate
locate:
  %offset = call i32 @lml_slice_index_byte(ptr %src, i32 %span, i8 %delim)
  br label %append
append:
  %found = phi i32 [ -1, %choose ], [ %offset, %locate ]
  %hit = icmp sge i32 %found, 0
  %inclusive = add i32 %found, 1
  %count = select i1 %hit, i32 %inclusive, i32 %span
  %pushed = call i32 @lml_buf_push_bytes(ptr %buf, ptr %src, i32 %count)
  %ok = icmp ne i32 %pushed, 0
  br i1 %ok, label %commit, label %oom
commit:
  %next = add i32 %start, %count
  %total = add i32 %used, %count
  store i32 %next, ptr %pp, align 4
  br i1 %hit, label %done, label %continue
continue:
  ; A writer may wait for a response with the pipe still open. Do not
  ; perform an extra blocking read once a record consumes the entire limit.
  %boundary = icmp eq i32 %total, %limit
  %stop = select i1 %whole, i1 false, i1 %boundary
  br i1 %stop, label %overflow, label %loop
done:
  ret i32 1
oom:
  ret i32 -12
}

; API: Replace a ByteBuf with up to limit bytes including delim. Return 1 for a delimiter, 0 at EOF, 2 for an unterminated final record or negative errno. At the limit without a delimiter return -75 immediately. Continue with the same reader.
define dso_local i32 @lml_fs_read_until(ptr %reader, i8 %delim, i32 %limit, ptr %buf) nounwind {
entry:
  %bad_lim = icmp sle i32 %limit, 0
  %no_reader = icmp eq ptr %reader, null
  %no_buf = icmp eq ptr %buf, null
  %no_ptr = or i1 %no_reader, %no_buf
  %bad = or i1 %bad_lim, %no_ptr
  br i1 %bad, label %reject, label %read
reject:
  ret i32 -22
read:
  call void @lml_buf_clear(ptr %buf)
  %status = call i32 @read_record(ptr %reader, i8 %delim, i32 %limit, ptr %buf, i1 false)
  ret i32 %status
}

; API: Open a regular file and append at most limit bytes to an initialized ByteBuf. Return 1 on success or 0 with original contents on failure. A zero limit accepts only empty files.
define dso_local i32 @lml_fs_read_regular_append_to_buf(ptr %path, ptr %buf, i32 %limit) nounwind {
entry:
  %reader = alloca %struct.LmlFileReader, align 8
  %negative = icmp slt i32 %limit, 0
  %null = icmp eq ptr %buf, null
  %bad = or i1 %negative, %null
  br i1 %bad, label %fail, label %open
open:
  %fd = call i64 @lml_fs_open_regular(ptr %path)
  %invalid = icmp slt i64 %fd, 0
  br i1 %invalid, label %fail, label %read
read:
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  %old = load i32, ptr %lp, align 4
  call void @lml_fs_reader_init(ptr %reader, i64 %fd)
  %r = call i32 @read_record(ptr %reader, i8 0, i32 %limit, ptr %buf, i1 true)
  %c = call i32 @lml_fs_close(i64 %fd)
  %closed = icmp eq i32 %c, 0
  %complete = icmp sge i32 %r, 0
  %ok = and i1 %complete, %closed
  br i1 %ok, label %success, label %rollback
success:
  ret i32 1
rollback:
  call void @lml_buf_restore(ptr %buf, i32 %old)
  br label %fail
fail:
  ret i32 0
}
