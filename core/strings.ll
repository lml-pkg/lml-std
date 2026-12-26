; Owned strings and borrowed byte-buffer views.

%struct.LmlByteBuf = type { ptr, i32, i32 }

declare ptr @lml_alloc(i64) nounwind
declare void @lml_free(ptr) nounwind
declare ptr @memcpy(ptr, ptr, i64) nounwind
declare i32 @lml_str_eq(ptr captures(address_is_null), ptr captures(address_is_null)) nounwind memory(read)
declare ptr @lml_strdup(ptr) nounwind

@empty = private unnamed_addr constant [1 x i8] c"\00", align 1

; API: Borrow the input C string, substituting a static empty string for null.
define dso_local ptr @lml_str_or_empty(ptr %s) nounwind memory(none) {
entry:
  %null = icmp eq ptr %s, null
  %value = select i1 %null, ptr @empty, ptr %s
  ret ptr %value
}

; API: Copy len bytes plus NUL. Null is valid only at length zero. Free with lml_free; null means invalid length or allocation failure.
define dso_local ptr @lml_str_dup_slice(ptr %s, i32 %len) nounwind {
entry:
  %null = icmp eq ptr %s, null
  %empty = icmp eq i32 %len, 0
  %neg = icmp slt i32 %len, 0
  %bad = select i1 %null, i1 true, i1 %neg
  br i1 %empty, label %copy_empty, label %check
copy_empty:
  %e = call ptr @lml_strdup(ptr @empty)
  ret ptr %e
check:
  br i1 %bad, label %fail, label %alloc
alloc:
  %n = zext i32 %len to i64
  %size = add i64 %n, 1
  %dst = call ptr @lml_alloc(i64 %size)
  %oom = icmp eq ptr %dst, null
  br i1 %oom, label %fail, label %copy
copy:
  call ptr @memcpy(ptr %dst, ptr %s, i64 %n)
  %end = getelementptr i8, ptr %dst, i64 %n
  store i8 0, ptr %end
  ret ptr %dst
fail:
  ret ptr null
}

; API: Borrow the NUL-terminated data of an initialized ByteBuf until mutation. Empty buffers return a static empty string.
define dso_local ptr @lml_buf_as_cstr(ptr captures(none) %buf) nounwind memory(read) {
entry:
  %data = load ptr, ptr %buf
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 1
  %len = load i32, ptr %lp
  %empty = icmp eq i32 %len, 0
  %s = select i1 %empty, ptr @empty, ptr %data
  ret ptr %s
}

; API: Transfer a terminated ByteBuf allocation to the caller and reset the buffer. Free with lml_free. An unallocated empty buffer can return null on allocation failure.
define dso_local ptr @lml_buf_take_cstr(ptr captures(none) %buf) nounwind {
entry:
  %data = load ptr, ptr %buf
  %none = icmp eq ptr %data, null
  br i1 %none, label %empty, label %take
empty:
  %e = call ptr @lml_strdup(ptr @empty)
  ret ptr %e
take:
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 1
  %len = load i32, ptr %lp
  %end = getelementptr i8, ptr %data, i32 %len
  store i8 0, ptr %end
  store %struct.LmlByteBuf zeroinitializer, ptr %buf
  ret ptr %data
}

; API: Duplicate a nullable string, treating null as empty. Free with lml_free; null result means allocation failure.
define dso_local ptr @lml_str_dup_or_empty(ptr %s) nounwind {
entry:
  %v = call ptr @lml_str_or_empty(ptr %s)
  %r = call ptr @lml_strdup(ptr %v)
  ret ptr %r
}

; API: Replace an owned nullable string slot with a copy (null means empty); return 1 or leave the slot unchanged and return 0 on allocation failure.
define dso_local i32 @lml_str_set(ptr captures(none) %slot, ptr %val) nounwind {
entry:
  %dup = call ptr @lml_str_dup_or_empty(ptr %val)
  %oom = icmp eq ptr %dup, null
  br i1 %oom, label %fail, label %swap
swap:
  %old = load ptr, ptr %slot
  store ptr %dup, ptr %slot
  call void @lml_free(ptr %old)
  ret i32 1
fail:
  ret i32 0
}

; API: Free an owned nullable string and reset its slot to null.
define dso_local void @lml_str_free_slot(ptr captures(none) %slot) nounwind {
entry:
  %old = load ptr, ptr %slot, align 8
  %hn = icmp ne ptr %old, null
  br i1 %hn, label %fr, label %done
fr:
  call void @lml_free(ptr %old)
  store ptr null, ptr %slot, align 8
  br label %done
done:
  ret void
}

; API: Return 1 for equal C strings treating null as empty; otherwise 0.
define dso_local i32 @lml_str_eq_or_empty(ptr captures(address_is_null) %a, ptr captures(address_is_null) %b) nounwind memory(read) {
entry:
  %an = icmp eq ptr %a, null
  %ap = select i1 %an, ptr @empty, ptr %a
  %bn = icmp eq ptr %b, null
  %bp = select i1 %bn, ptr @empty, ptr %b
  %r = call i32 @lml_str_eq(ptr %ap, ptr %bp)
  ret i32 %r
}

; API: Return 1 for null or an empty C string, otherwise 0.
define dso_local i32 @lml_str_is_empty(ptr captures(address_is_null) %s) nounwind memory(read) {
entry:
  %sn = icmp eq ptr %s, null
  br i1 %sn, label %yes, label %chk
chk:
  %c = load i8, ptr %s, align 1
  %z = icmp eq i8 %c, 0
  %r = zext i1 %z to i32
  ret i32 %r
yes:
  ret i32 1
}

; API: Count non-continuation bytes in a NUL-terminated UTF-8 string (null gives zero); does not validate.
define dso_local i32 @lml_utf8_char_count(ptr captures(address_is_null) %s) nounwind memory(read) {
entry:
  %sn = icmp eq ptr %s, null
  br i1 %sn, label %ret0, label %loop
ret0:
  ret i32 0
loop:
  %i = phi i64 [ 0, %entry ], [ %ni, %step ]
  %cnt = phi i32 [ 0, %entry ], [ %ncnt, %step ]
  %p = getelementptr i8, ptr %s, i64 %i
  %b = load i8, ptr %p, align 1
  %z = icmp eq i8 %b, 0
  br i1 %z, label %done, label %step
step:
  %m = and i8 %b, 192
  %is_cont = icmp eq i8 %m, 128
  %not_cont = xor i1 %is_cont, true
  %add = zext i1 %not_cont to i32
  %ncnt = add i32 %cnt, %add
  %ni = add i64 %i, 1
  br label %loop
done:
  ret i32 %cnt
}
