%struct.LmlVec = type { ptr, i32, i32 }

declare ptr @lml_realloc(ptr, i64) nounwind
declare void @lml_free(ptr) nounwind
declare ptr @memmove(ptr, ptr, i64) nounwind
declare i32 @llvm.smax.i32(i32, i32) nounwind memory(none)

; API: Reserve additional slots of a fixed positive stride in bytes. Return 1 or 0 without changing the vector on failure. Start with a zero header.
define dso_local i32 @lml_vec_reserve(ptr captures(none) %v, i32 %stride, i32 %additional) nounwind {
entry:
  %lp = getelementptr %struct.LmlVec, ptr %v, i64 0, i32 1
  %cp = getelementptr %struct.LmlVec, ptr %v, i64 0, i32 2
  %len = load i32, ptr %lp
  %cap = load i32, ptr %cp
  %ok = icmp sgt i32 %stride, 0
  %a = icmp sge i32 %additional, 0
  %b = icmp sge i32 %cap, 0
  %c = icmp ule i32 %len, %cap
  %ab = and i1 %a, %b
  %cd = and i1 %c, %ok
  %valid = and i1 %ab, %cd
  %need = add i32 %len, %additional
  %fits = icmp sge i32 %need, 0
  %go = and i1 %fits, %valid
  br i1 %go, label %check, label %fail
check:
  %enough = icmp ule i32 %need, %cap
  br i1 %enough, label %done, label %grow
grow:
  ; If doubling wraps, signed max falls back to the exact required count.
  %twice = shl i32 %cap, 1
  %base = call i32 @llvm.smax.i32(i32 %need, i32 4)
  %new = call i32 @llvm.smax.i32(i32 %base, i32 %twice)
  %n = zext i32 %new to i64
  %s = zext i32 %stride to i64
  %bytes = mul nuw i64 %n, %s
  %old = load ptr, ptr %v
  %mem = call ptr @lml_realloc(ptr %old, i64 %bytes)
  %oom = icmp eq ptr %mem, null
  br i1 %oom, label %fail, label %commit
commit:
  store ptr %mem, ptr %v
  store i32 %new, ptr %cp
  br label %done
done:
  ret i32 1
fail:
  ret i32 0
}

; API: Open one uninitialized slot at idx in [0,len], preserving order. Return its pointer or null on failure. Growth invalidates old pointers.
define dso_local ptr @lml_vec_insert(ptr captures(none) %v, i32 %stride, i32 %idx) nounwind {
entry:
  %lp = getelementptr %struct.LmlVec, ptr %v, i64 0, i32 1
  %len = load i32, ptr %lp
  %valid = icmp ule i32 %idx, %len
  br i1 %valid, label %reserve, label %fail
reserve:
  %ok = call i32 @lml_vec_reserve(ptr %v, i32 %stride, i32 1)
  %ready = icmp ne i32 %ok, 0
  br i1 %ready, label %insert, label %fail
insert:
  %data = load ptr, ptr %v
  %s = zext i32 %stride to i64
  %i = zext i32 %idx to i64
  %off = mul i64 %s, %i
  %slot = getelementptr i8, ptr %data, i64 %off
  %tail = sub i32 %len, %idx
  %move = icmp ne i32 %tail, 0
  br i1 %move, label %shift, label %commit
shift:
  %dst = getelementptr i8, ptr %slot, i64 %s
  %n = zext i32 %tail to i64
  %bytes = mul i64 %n, %s
  call ptr @memmove(ptr %dst, ptr %slot, i64 %bytes)
  br label %commit
commit:
  %next = add i32 %len, 1
  store i32 %next, ptr %lp
  ret ptr %slot
fail:
  ret ptr null
}

; API: Append an uninitialized slot, returning its pointer or null on failure. Growth invalidates old pointers.
define dso_local ptr @lml_vec_push(ptr captures(none) %v, i32 %stride) nounwind {
entry:
  %lp = getelementptr %struct.LmlVec, ptr %v, i64 0, i32 1
  %len = load i32, ptr %lp
  %p = call ptr @lml_vec_insert(ptr %v, i32 %stride, i32 %len)
  ret ptr %p
}

; API: Remove an in-range slot preserving order, without destructors. Return 1 on success, 0 for invalid index or nonpositive stride.
define dso_local i32 @lml_vec_remove(ptr captures(none) %v, i32 %stride, i32 %idx) nounwind {
entry:
  %lp = getelementptr %struct.LmlVec, ptr %v, i64 0, i32 1
  %len = load i32, ptr %lp
  %valid = icmp ult i32 %idx, %len
  %size = icmp sgt i32 %stride, 0
  %ok = and i1 %valid, %size
  br i1 %ok, label %shift, label %fail
shift:
  %data = load ptr, ptr %v
  %s = zext i32 %stride to i64
  %i = zext i32 %idx to i64
  %off = mul i64 %s, %i
  %slot = getelementptr i8, ptr %data, i64 %off
  %src = getelementptr i8, ptr %slot, i64 %s
  %new = sub i32 %len, 1
  %tail = sub i32 %new, %idx
  %has_tail = icmp ne i32 %tail, 0
  br i1 %has_tail, label %move_tail, label %commit
move_tail:
  %n = zext i32 %tail to i64
  %bytes = mul i64 %n, %s
  call ptr @memmove(ptr %slot, ptr %src, i64 %bytes)
  br label %commit
commit:
  store i32 %new, ptr %lp
  ret i32 1
fail:
  ret i32 0
}

; API: Reset length only. Caller releases any element resources first.
define dso_local void @lml_vec_clear(ptr captures(none) %v) nounwind memory(argmem: write) {
entry:
  %lp = getelementptr %struct.LmlVec, ptr %v, i64 0, i32 1
  store i32 0, ptr %lp
  ret void
}

; API: Release backing storage and zero the header. Caller releases any element resources first.
define dso_local void @lml_vec_free(ptr captures(none) %v) nounwind {
entry:
  %data = load ptr, ptr %v
  call void @lml_free(ptr %data)
  store %struct.LmlVec zeroinitializer, ptr %v
  ret void
}
