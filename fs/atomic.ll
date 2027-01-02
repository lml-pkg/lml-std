; File publication. Resolve paths using the host syntax and keep staging
; names independent of the destination length, even at NAME_MAX.
@sequence = internal global i32 0, align 4
@prefix = private unnamed_addr constant [5 x i8] c".lml-", align 1

declare i32 @lml_os_pid() nounwind
declare i32 @lml_str_len(ptr captures(address_is_null)) nounwind memory(argmem: read)
declare i32 @lml_str_eq_ascii_icase(ptr captures(address_is_null), ptr captures(address_is_null)) nounwind memory(read)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare hidden i32 @lml_fs_publish(ptr, ptr, i32, i32, i1) nounwind

; API: Replace via a temporary file. Returns 1 on success, 0 on failure; optional OS error is not a byte count.
define dso_local i32 @lml_fs_write_file_atomic(ptr %path_u8, ptr %data, i32 %len, i32 %mode, ptr captures(address_is_null) %out_err) nounwind {
entry:
  %err = call i32 @lml_fs_publish(ptr %path_u8, ptr %data, i32 %len, i32 %mode, i1 false)
  %status = call i32 @report(i32 %err, ptr %out_err)
  ret i32 %status
}

; API: Create and write a new file without replacing an existing entry. Return 1 on success, 0 on failure and optionally report the native error. Readers may see a partial file until close.
define dso_local i32 @lml_fs_write_file_exclusive(ptr %path_u8, ptr %data, i32 %len, i32 %mode, ptr captures(address_is_null) %out_err) nounwind {
entry:
  %err = call i32 @lml_fs_publish(ptr %path_u8, ptr %data, i32 %len, i32 %mode, i1 true)
  %status = call i32 @report(i32 %err, ptr %out_err)
  ret i32 %status
}

define internal i32 @report(i32 %err, ptr captures(address_is_null) %out) nounwind memory(argmem: write) {
entry:
  %have = icmp ne ptr %out, null
  br i1 %have, label %save, label %done
save:
  store i32 %err, ptr %out, align 4
  br label %done
done:
  %ok = icmp eq i32 %err, 0
  %r = zext i1 %ok to i32
  ret i32 %r
}

; Byte index of the final component. Preserve the exact parent prefix,
; including drive-relative names and literal backslashes on POSIX.
define hidden i32 @lml_fs_write_leaf(ptr captures(address_is_null) %path, ptr captures(address_is_null) %data, i32 %len, i1 %windows) nounwind memory(read) {
entry:
  %no_path = icmp eq ptr %path, null
  %negative = icmp slt i32 %len, 0
  %missing = icmp eq ptr %data, null
  %needed = icmp ne i32 %len, 0
  %bad_data = and i1 %needed, %missing
  %invalid = or i1 %negative, %no_path
  %bad = or i1 %invalid, %bad_data
  br i1 %bad, label %fail, label %measure
measure:
  %n = call i32 @lml_str_len(ptr %path)
  %nonempty = icmp sgt i32 %n, 0
  br i1 %nonempty, label %scan, label %fail
scan:
  %i = phi i32 [ %n, %measure ], [ %prev, %advance ]
  %prev = sub i32 %i, 1
  %p = getelementptr i8, ptr %path, i32 %prev
  %c = load i8, ptr %p, align 1
  %slash = icmp eq i8 %c, 47
  %bs = icmp eq i8 %c, 92
  %colon = icmp eq i8 %c, 58
  %second = icmp eq i32 %i, 2
  %drive = and i1 %second, %colon
  %alt = or i1 %bs, %drive
  %win_sep = and i1 %alt, %windows
  %sep = or i1 %slash, %win_sep
  br i1 %sep, label %found, label %advance
advance:
  %first = icmp eq i32 %prev, 0
  br i1 %first, label %bare, label %scan
found:
  %trailing = icmp eq i32 %i, %n
  %offset = select i1 %trailing, i32 -1, i32 %i
  ret i32 %offset
bare:
  ret i32 0
fail:
  ret i32 -1
}

; Generate into 22 bytes, skipping the destination itself even on a
; case-insensitive volume. Exclusive creation arbitrates actual collisions.
define hidden void @lml_fs_temp_name(ptr captures(address_is_null) %out, ptr captures(address_is_null) %leaf) nounwind {
entry:
  call void @llvm.memcpy.p0.p0.i64(ptr %out, ptr @prefix, i64 5, i1 false)
  %nul = getelementptr i8, ptr %out, i64 21
  store i8 0, ptr %nul, align 1
  %pid = call i32 @lml_os_pid()
  %hi = zext i32 %pid to i64
  %shift = shl i64 %hi, 32
  br label %next
next:
  %serial = atomicrmw add ptr @sequence, i32 1 monotonic, align 4
  %lo = zext i32 %serial to i64
  %id = or i64 %shift, %lo
  br label %loop
loop:
  %v = phi i64 [ %id, %next ], [ %rest, %loop ]
  %i = phi i64 [ 20, %next ], [ %prev, %loop ]
  %byte = trunc i64 %v to i8
  %n = and i8 %byte, 15
  %digit = icmp ult i8 %n, 10
  %offset = select i1 %digit, i8 48, i8 87
  %ch = add i8 %n, %offset
  %p = getelementptr i8, ptr %out, i64 %i
  store i8 %ch, ptr %p, align 1
  %rest = lshr i64 %v, 4
  %prev = sub i64 %i, 1
  %more = icmp uge i64 %prev, 5
  br i1 %more, label %loop, label %check
check:
  %same = call i32 @lml_str_eq_ascii_icase(ptr %leaf, ptr %out)
  %conflict = icmp ne i32 %same, 0
  br i1 %conflict, label %next, label %done
done:
  ret void
}
