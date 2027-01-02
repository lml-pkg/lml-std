; Owned string vectors, sorted string-to-i32 map and ordered pairs.

%struct.LmlStrList = type { ptr, i32, i32 }
%struct.LmlStrI32Entry = type { ptr, i32 }
%struct.LmlStrI32Map = type { ptr, i32, i32 }
%struct.LmlStrPair = type { ptr, ptr }
%struct.LmlPairList = type { ptr, i32, i32 }

declare void @lml_free(ptr) nounwind
declare ptr @memmove(ptr, ptr, i64) nounwind
declare i32 @lml_str_cmp(ptr captures(none), ptr captures(none)) nounwind memory(read)
declare void @lml_str_free_slot(ptr captures(none) %slot) nounwind
declare ptr @lml_strdup(ptr) nounwind
declare i32 @lml_str_eq_ascii_icase(ptr captures(address_is_null), ptr captures(address_is_null)) nounwind memory(read)
declare i32 @lml_str_eq(ptr captures(address_is_null) %a, ptr captures(address_is_null) %b) nounwind memory(read)
declare i32 @lml_vec_reserve(ptr captures(none) %v, i32 %stride, i32 %additional) nounwind
declare ptr @lml_vec_insert(ptr captures(none) %v, i32 %stride, i32 %idx) nounwind
declare ptr @lml_vec_push(ptr captures(none) %v, i32 %stride) nounwind
declare ptr @lml_str_dup_or_empty(ptr %s) nounwind

@empty = private unnamed_addr constant [1 x i8] c"\00", align 1

; API: Append a deep copy (null means empty); return 1 on success, 0 on allocation failure.
define dso_local i32 @lml_str_list_push_dup(ptr captures(none) %list, ptr %s) nounwind {
entry:
  %a1 = call ptr @lml_str_dup_or_empty(ptr %s)
  %na = icmp eq ptr %a1, null
  br i1 %na, label %fail, label %reserve
reserve:
  %slot = call ptr @lml_vec_push(ptr %list, i32 8)
  %oom = icmp eq ptr %slot, null
  br i1 %oom, label %release, label %commit
commit:
  store ptr %a1, ptr %slot
  ret i32 1
release:
  call void @lml_free(ptr %a1)
  br label %fail
fail:
  ret i32 0
}

; API: Borrow the string at idx until removal or release. Return null outside the list.
define dso_local ptr @lml_str_list_get(ptr captures(none) %list, i32 %idx) nounwind memory(read) {
entry:
  %lp = getelementptr %struct.LmlStrList, ptr %list, i32 0, i32 1
  %len = load i32, ptr %lp, align 4
  %inside = icmp ult i32 %idx, %len
  br i1 %inside, label %read, label %miss
read:
  %arr = load ptr, ptr %list, align 8
  %slot = getelementptr ptr, ptr %arr, i32 %idx
  %s = load ptr, ptr %slot, align 8
  ret ptr %s
miss:
  ret ptr null
}

; API: Return the first match or -1. Null means empty. Nonzero icase folds ASCII only.
define dso_local i32 @lml_str_list_index_of(ptr captures(none) %list, ptr captures(address_is_null) %s, i32 %icase) nounwind memory(read) {
entry:
  %null = icmp eq ptr %s, null
  %needle = select i1 %null, ptr @empty, ptr %s
  %fold = icmp ne i32 %icase, 0
  %arr = load ptr, ptr %list, align 8
  %lp = getelementptr %struct.LmlStrList, ptr %list, i32 0, i32 1
  %len = load i32, ptr %lp, align 4
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %advance ]
  %more = icmp slt i32 %i, %len
  br i1 %more, label %check, label %miss
check:
  %ep = getelementptr ptr, ptr %arr, i32 %i
  %cur = load ptr, ptr %ep, align 8
  br i1 %fold, label %folded, label %exact
folded:
  %a = call i32 @lml_str_eq_ascii_icase(ptr %cur, ptr %needle)
  br label %match
exact:
  %b = call i32 @lml_str_eq(ptr %cur, ptr %needle)
  br label %match
match:
  %eq = phi i32 [ %a, %folded ], [ %b, %exact ]
  %hit = icmp ne i32 %eq, 0
  br i1 %hit, label %found, label %advance
advance:
  %next = add i32 %i, 1
  br label %loop
found:
  ret i32 %i
miss:
  ret i32 -1
}

; API: Return 1 if a matching string exists, otherwise 0. Null means empty.
define dso_local i32 @lml_str_list_contains(ptr captures(none) %list, ptr captures(address_is_null) %s) nounwind memory(read) {
entry:
  %idx = call i32 @lml_str_list_index_of(ptr %list, ptr %s, i32 0)
  %present = icmp sge i32 %idx, 0
  %result = zext i1 %present to i32
  ret i32 %result
}

; API: Append an owned copy only if absent. Nonzero icase folds ASCII only. Return 1 for success including duplicates, 0 for allocation failure.
define dso_local i32 @lml_str_list_push_unique(ptr captures(none) %list, ptr %s, i32 %icase) nounwind {
entry:
  %idx = call i32 @lml_str_list_index_of(ptr %list, ptr %s, i32 %icase)
  %present = icmp sge i32 %idx, 0
  br i1 %present, label %done, label %append
done:
  ret i32 1
append:
  %ok = call i32 @lml_str_list_push_dup(ptr %list, ptr %s)
  ret i32 %ok
}

; API: Release entries after the first keep strings and retain capacity. Negative or oversized counts do nothing.
define dso_local void @lml_str_list_truncate(ptr captures(none) %list, i32 %keep) nounwind {
entry:
  %lp = getelementptr %struct.LmlStrList, ptr %list, i32 0, i32 1
  %len = load i32, ptr %lp, align 4
  %arr = load ptr, ptr %list, align 8
  %shrink = icmp ult i32 %keep, %len
  br i1 %shrink, label %drop, label %done
drop:
  %i = phi i32 [ %len, %entry ], [ %prev, %drop ]
  %prev = sub i32 %i, 1
  %slot = getelementptr ptr, ptr %arr, i32 %prev
  %item = load ptr, ptr %slot, align 8
  call void @lml_free(ptr %item)
  store ptr null, ptr %slot, align 8
  %more = icmp ugt i32 %prev, %keep
  br i1 %more, label %drop, label %commit
commit:
  store i32 %keep, ptr %lp, align 4
  br label %done
done:
  ret void
}

; API: Remove and release the matching entry if present, preserving order.
define dso_local void @lml_str_list_remove_at(ptr captures(none) %list, i32 %idx) nounwind {
entry:
  %lp = getelementptr %struct.LmlStrList, ptr %list, i64 0, i32 1
  %len = load i32, ptr %lp, align 4
  %ge0 = icmp sge i32 %idx, 0
  %ltl = icmp slt i32 %idx, %len
  %ok = and i1 %ge0, %ltl
  br i1 %ok, label %do_rm, label %done
do_rm:
  %arr = load ptr, ptr %list, align 8
  %i64 = sext i32 %idx to i64
  %ep = getelementptr ptr, ptr %arr, i64 %i64
  %old = load ptr, ptr %ep, align 8
  %hn = icmp ne ptr %old, null
  br i1 %hn, label %fr, label %shift
fr:
  call void @lml_free(ptr %old)
  br label %shift
shift:
  %nlen = sub i32 %len, 1
  %rem = sub i32 %nlen, %idx
  %has_r = icmp sgt i32 %rem, 0
  br i1 %has_r, label %do_mv, label %st_len
do_mv:
  %np1 = add i64 %i64, 1
  %src = getelementptr ptr, ptr %arr, i64 %np1
  %r64 = sext i32 %rem to i64
  %bytes = mul i64 %r64, 8
  %mv = call ptr @memmove(ptr %ep, ptr %src, i64 %bytes)
  br label %st_len
st_len:
  store i32 %nlen, ptr %lp, align 4
  br label %done
done:
  ret void
}

; API: Release all owned entries and reset length.
define dso_local void @lml_str_list_clear(ptr captures(none) %list) nounwind {
entry:
  call void @lml_str_list_free(ptr %list)
  ret void
}

; API: Deep-copy into a distinct unowned header. Return 1 or reset the destination and return 0 on failure.
define dso_local i32 @lml_str_list_copy(ptr captures(none) %dst, ptr captures(none) %src) nounwind {
entry:
  call void @lml_str_list_init(ptr %dst)
  %arr = load ptr, ptr %src, align 8
  %lp = getelementptr %struct.LmlStrList, ptr %src, i64 0, i32 1
  %len = load i32, ptr %lp, align 4
  %reserved = call i32 @lml_vec_reserve(ptr %dst, i32 8, i32 %len)
  %ok_res = icmp ne i32 %reserved, 0
  br i1 %ok_res, label %loop, label %fail
loop:
  %i = phi i32 [ 0, %entry ], [ %ni, %next ]
  %lt = icmp slt i32 %i, %len
  br i1 %lt, label %body, label %done
body:
  %i64 = sext i32 %i to i64
  %ep = getelementptr ptr, ptr %arr, i64 %i64
  %s = load ptr, ptr %ep, align 8
  %ok = call i32 @lml_str_list_push_dup(ptr %dst, ptr %s)
  %bad = icmp eq i32 %ok, 0
  br i1 %bad, label %fail, label %next
fail:
  call void @lml_str_list_free(ptr %dst)
  ret i32 0
next:
  %ni = add i32 %i, 1
  br label %loop
done:
  ret i32 1
}

; API: Initialize an unowned header to empty.
define dso_local void @lml_str_i32_map_init(ptr captures(none) %m) nounwind memory(argmem: write) {
entry:
  store %struct.LmlStrI32Map zeroinitializer, ptr %m, align 8
  ret void
}

; API: Free all owned strings and backing storage and reset the header.
define dso_local void @lml_str_i32_map_free(ptr captures(none) %m) nounwind {
entry:
  %arr = load ptr, ptr %m, align 8
  %lp = getelementptr %struct.LmlStrI32Map, ptr %m, i64 0, i32 1
  %len = load i32, ptr %lp, align 4
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %ni, %next ]
  %lt = icmp slt i32 %i, %len
  br i1 %lt, label %body, label %fr_arr
body:
  %i64 = sext i32 %i to i64
  %ep = getelementptr %struct.LmlStrI32Entry, ptr %arr, i64 %i64, i32 0
  %k = load ptr, ptr %ep, align 8
  %hn = icmp ne ptr %k, null
  br i1 %hn, label %fr_k, label %next
fr_k:
  call void @lml_free(ptr %k)
  br label %next
next:
  %ni = add i32 %i, 1
  br label %loop
fr_arr:
  %an = icmp ne ptr %arr, null
  br i1 %an, label %do_fa, label %zero
do_fa:
  call void @lml_free(ptr %arr)
  br label %zero
zero:
  store %struct.LmlStrI32Map zeroinitializer, ptr %m, align 8
  ret void
}

; Unique sorted keys: return the entry index on hit, ~insertion_index on miss.
; Use half-open bounds, so a zero-length map never loads a key.
define internal i32 @map_search(ptr captures(none) %m, ptr captures(none) %key) nounwind memory(read) {
entry:
  %arr = load ptr, ptr %m, align 8
  %lp = getelementptr %struct.LmlStrI32Map, ptr %m, i64 0, i32 1
  %len = load i32, ptr %lp, align 4
  br label %loop
loop:
  %lo = phi i32 [ 0, %entry ], [ %newlo, %step ]
  %hi = phi i32 [ %len, %entry ], [ %newhi, %step ]
  %more = icmp slt i32 %lo, %hi
  br i1 %more, label %compare, label %miss
compare:
  %span = sub i32 %hi, %lo
  %half = lshr i32 %span, 1
  %mid = add i32 %lo, %half
  %ep = getelementptr %struct.LmlStrI32Entry, ptr %arr, i32 %mid
  %cur = load ptr, ptr %ep, align 8
  %cmp = call i32 @lml_str_cmp(ptr %cur, ptr %key)
  %eq = icmp eq i32 %cmp, 0
  br i1 %eq, label %hit, label %step
step:
  %lt = icmp slt i32 %cmp, 0
  %next = add i32 %mid, 1
  %newlo = select i1 %lt, i32 %next, i32 %lo
  %newhi = select i1 %lt, i32 %hi, i32 %mid
  br label %loop
hit:
  ret i32 %mid
miss:
  %encoded = xor i32 %lo, -1
  ret i32 %encoded
}

; API: Return sorted index or -1 if absent; null means empty.
define dso_local i32 @lml_str_i32_map_find(ptr captures(none) %m, ptr captures(address_is_null) %key) nounwind memory(read) {
entry:
  %kn = icmp eq ptr %key, null
  %kp = select i1 %kn, ptr @empty, ptr %key
  %idx = call i32 @map_search(ptr %m, ptr %kp)
  %found = icmp sge i32 %idx, 0
  %result = select i1 %found, i32 %idx, i32 -1
  ret i32 %result
}

; API: Return value or zero if absent; null means empty.
define dso_local i32 @lml_str_i32_map_get(ptr captures(none) %m, ptr captures(address_is_null) %key) nounwind memory(read) {
entry:
  %idx = call i32 @lml_str_i32_map_find(ptr %m, ptr %key)
  %ok = icmp sge i32 %idx, 0
  br i1 %ok, label %hit, label %miss
hit:
  %arr = load ptr, ptr %m, align 8
  %i64 = sext i32 %idx to i64
  %vp = getelementptr %struct.LmlStrI32Entry, ptr %arr, i64 %i64, i32 1
  %v = load i32, ptr %vp, align 4
  ret i32 %v
miss:
  ret i32 0
}

define internal i32 @map_update(ptr captures(none) %m, ptr %key, i32 %val, i1 %add) nounwind {
entry:
  %kn = icmp eq ptr %key, null
  %kp = select i1 %kn, ptr @empty, ptr %key
  %idx = call i32 @map_search(ptr %m, ptr %kp)
  %found = icmp sge i32 %idx, 0
  br i1 %found, label %upd, label %need_ins
upd:
  %arr = load ptr, ptr %m, align 8
  %evp = getelementptr %struct.LmlStrI32Entry, ptr %arr, i32 %idx, i32 1
  %old = load i32, ptr %evp, align 4
  %sum = add i32 %old, %val
  %new = select i1 %add, i32 %sum, i32 %val
  store i32 %new, ptr %evp, align 4
  ret i32 1
need_ins:
  %pos = xor i32 %idx, -1
  %dup = call ptr @lml_strdup(ptr %kp)
  %bad = icmp eq ptr %dup, null
  br i1 %bad, label %fail, label %reserve
reserve:
  %p = call ptr @lml_vec_insert(ptr %m, i32 16, i32 %pos)
  %oom = icmp eq ptr %p, null
  br i1 %oom, label %undo, label %commit
commit:
  store ptr %dup, ptr %p
  %vptr = getelementptr %struct.LmlStrI32Entry, ptr %p, i64 0, i32 1
  store i32 %val, ptr %vptr
  ret i32 1
undo:
  call void @lml_free(ptr %dup)
  br label %fail
fail:
  ret i32 0
}

; API: Insert in bytewise key order or replace value. Null means empty. Return 1 or 0 on allocation failure.
define dso_local i32 @lml_str_i32_map_set(ptr captures(none) %m, ptr %key, i32 %val) nounwind {
entry:
  %ok = call i32 @map_update(ptr %m, ptr %key, i32 %val, i1 false)
  ret i32 %ok
}

; API: Add with wrapping arithmetic, starting at zero for absent keys. Return 1 or 0 on allocation failure.
define dso_local i32 @lml_str_i32_map_add(ptr captures(none) %m, ptr %key, i32 %delta) nounwind {
entry:
  %ok = call i32 @map_update(ptr %m, ptr %key, i32 %delta, i1 true)
  ret i32 %ok
}

; API: Remove and release the matching entry if present, preserving order.
define dso_local void @lml_str_i32_map_remove(ptr captures(none) %m, ptr captures(address_is_null) %key) nounwind {
entry:
  %idx = call i32 @lml_str_i32_map_find(ptr %m, ptr %key)
  %ok = icmp sge i32 %idx, 0
  br i1 %ok, label %do_rm, label %done
do_rm:
  %arr = load ptr, ptr %m, align 8
  %lp = getelementptr %struct.LmlStrI32Map, ptr %m, i64 0, i32 1
  %len = load i32, ptr %lp, align 4
  %i64 = sext i32 %idx to i64
  %ep = getelementptr %struct.LmlStrI32Entry, ptr %arr, i64 %i64
  %k = load ptr, ptr %ep, align 8
  %hn = icmp ne ptr %k, null
  br i1 %hn, label %fr, label %shift
fr:
  call void @lml_free(ptr %k)
  br label %shift
shift:
  %nlen = sub i32 %len, 1
  %rem = sub i32 %nlen, %idx
  %has_r = icmp sgt i32 %rem, 0
  br i1 %has_r, label %do_mv, label %st_len
do_mv:
  %np1 = add i64 %i64, 1
  %src = getelementptr %struct.LmlStrI32Entry, ptr %arr, i64 %np1
  %sz_e = ptrtoaddr ptr getelementptr (%struct.LmlStrI32Entry, ptr null, i64 1) to i64
  %r64 = sext i32 %rem to i64
  %bytes = mul i64 %r64, %sz_e
  %mv = call ptr @memmove(ptr %ep, ptr %src, i64 %bytes)
  br label %st_len
st_len:
  store i32 %nlen, ptr %lp, align 4
  br label %done
done:
  ret void
}

; API: Deep-copy into a distinct unowned header. Return 1 or reset the destination and return 0 on failure.
define dso_local i32 @lml_str_i32_map_copy(ptr captures(none) %dst, ptr captures(none) %src) nounwind {
entry:
  call void @lml_str_i32_map_init(ptr %dst)
  %arr = load ptr, ptr %src, align 8
  %lp = getelementptr %struct.LmlStrI32Map, ptr %src, i64 0, i32 1
  %len = load i32, ptr %lp, align 4
  ; Source keys are already unique and sorted. Reserve once, then copy in
  ; that order without doing a binary search or moving any earlier entries.
  %reserved = call i32 @lml_vec_reserve(ptr %dst, i32 16, i32 %len)
  %ok = icmp ne i32 %reserved, 0
  br i1 %ok, label %start, label %fail
start:
  %entries = load ptr, ptr %dst, align 8
  %count = getelementptr %struct.LmlStrI32Map, ptr %dst, i64 0, i32 1
  br label %loop
loop:
  %i = phi i32 [ 0, %start ], [ %ni, %commit ]
  %more = icmp slt i32 %i, %len
  br i1 %more, label %body, label %done
body:
  %kp = getelementptr %struct.LmlStrI32Entry, ptr %arr, i32 %i, i32 0
  %k = load ptr, ptr %kp, align 8
  %dup = call ptr @lml_str_dup_or_empty(ptr %k)
  %oom = icmp eq ptr %dup, null
  br i1 %oom, label %fail, label %commit
commit:
  %vp = getelementptr %struct.LmlStrI32Entry, ptr %arr, i32 %i, i32 1
  %v = load i32, ptr %vp, align 4
  %key = getelementptr %struct.LmlStrI32Entry, ptr %entries, i32 %i, i32 0
  %value = getelementptr %struct.LmlStrI32Entry, ptr %entries, i32 %i, i32 1
  store ptr %dup, ptr %key, align 8
  store i32 %v, ptr %value, align 4
  ; Cleanup must see only the prefix that owns initialized keys.
  %ni = add i32 %i, 1
  store i32 %ni, ptr %count, align 4
  br label %loop
fail:
  call void @lml_str_i32_map_free(ptr %dst)
  ret i32 0
done:
  ret i32 1
}

; API: Initialize an unowned header to empty.
define dso_local void @lml_pair_list_init(ptr captures(none) %pl) nounwind memory(argmem: write) {
entry:
  store %struct.LmlPairList zeroinitializer, ptr %pl, align 8
  ret void
}

; API: Free all owned strings and backing storage and reset the header.
define dso_local void @lml_pair_list_free(ptr captures(none) %pl) nounwind {
entry:
  %arr = load ptr, ptr %pl, align 8
  %lp = getelementptr %struct.LmlPairList, ptr %pl, i64 0, i32 1
  %len = load i32, ptr %lp, align 4
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %ni, %next ]
  %lt = icmp slt i32 %i, %len
  br i1 %lt, label %body, label %fr_arr
body:
  %i64 = sext i32 %i to i64
  %p0 = getelementptr %struct.LmlStrPair, ptr %arr, i64 %i64, i32 0
  %p1 = getelementptr %struct.LmlStrPair, ptr %arr, i64 %i64, i32 1
  call void @lml_str_free_slot(ptr %p0)
  call void @lml_str_free_slot(ptr %p1)
  br label %next
next:
  %ni = add i32 %i, 1
  br label %loop
fr_arr:
  %an = icmp ne ptr %arr, null
  br i1 %an, label %do_fa, label %zero
do_fa:
  call void @lml_free(ptr %arr)
  br label %zero
zero:
  store %struct.LmlPairList zeroinitializer, ptr %pl, align 8
  ret void
}

; API: Append a deep copy (null means empty); return 1 on success, 0 on allocation failure.
define dso_local i32 @lml_pair_list_push_dup(ptr captures(none) %pl, ptr %a, ptr %b) nounwind {
entry:
  %a1 = call ptr @lml_str_dup_or_empty(ptr %a)
  %na = icmp eq ptr %a1, null
  br i1 %na, label %fail, label %second
second:
  %a2 = call ptr @lml_str_dup_or_empty(ptr %b)
  %nb = icmp eq ptr %a2, null
  br i1 %nb, label %undo, label %reserve
reserve:
  %slot = call ptr @lml_vec_push(ptr %pl, i32 16)
  %oom = icmp eq ptr %slot, null
  br i1 %oom, label %release, label %commit
commit:
  store ptr %a1, ptr %slot
  %next = getelementptr ptr, ptr %slot, i64 1
  store ptr %a2, ptr %next
  ret i32 1
release:
  call void @lml_free(ptr %a2)
  br label %undo
undo:
  call void @lml_free(ptr %a1)
  br label %fail
fail:
  ret i32 0
}

; API: Initialize an unowned header to empty.
define dso_local void @lml_str_list_init(ptr captures(none) %list) nounwind memory(argmem: write) {
entry:
  %p0 = getelementptr %struct.LmlStrList, ptr %list, i32 0, i32 0
  %p1 = getelementptr %struct.LmlStrList, ptr %list, i32 0, i32 1
  %p2 = getelementptr %struct.LmlStrList, ptr %list, i32 0, i32 2
  store ptr null, ptr %p0, align 8
  store i32 0, ptr %p1, align 4
  store i32 0, ptr %p2, align 4
  ret void
}

; API: Free all owned strings and backing storage and reset the header.
define dso_local void @lml_str_list_free(ptr captures(none) %list) nounwind {
entry:
  call void @lml_str_list_truncate(ptr %list, i32 0)
  %arr = load ptr, ptr %list, align 8
  call void @lml_free(ptr %arr)
  call void @lml_str_list_init(ptr %list)
  ret void
}
