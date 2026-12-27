; lml/fs -- bounded, host-native lexical path resolution. Not a symlink check.

declare i32 @lml_str_len(ptr captures(address_is_null)) nounwind memory(argmem: read)
declare i32 @lml_str_copy(ptr captures(none), i32, ptr captures(address_is_null)) nounwind memory(argmem: readwrite)
declare hidden i32 @lml_fs_append_component(ptr captures(none), i32, i32, ptr captures(none), i32, i8) nounwind memory(argmem: readwrite)
declare i32 @lml_fs_get_cwd(ptr, i32)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)

@s_slash = private constant [2 x i8] c"/\00"

; A backslash is an ordinary POSIX filename byte.
; API: Rewrite separators in writable UTF-8 storage according to the target OS, not the filesystem contents.
define dso_local void @lml_path_normalize_separators_inplace(ptr captures(none) %p) nounwind memory(argmem: readwrite) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %advance ]
  %n = phi i64 [ 0, %entry ], [ %used, %advance ]
  %prev = phi i1 [ false, %entry ], [ %slash, %advance ]
  %src = getelementptr i8, ptr %p, i64 %i
  %c = load i8, ptr %src
  %end = icmp eq i8 %c, 0
  br i1 %end, label %finish, label %check
check:
  %slash = icmp eq i8 %c, 47
  %duplicate = and i1 %slash, %prev
  br i1 %duplicate, label %advance, label %copy
copy:
  %dst = getelementptr i8, ptr %p, i64 %n
  store i8 %c, ptr %dst
  %inc = add i64 %n, 1
  br label %advance
advance:
  %used = phi i64 [ %n, %check ], [ %inc, %copy ]
  %next = add i64 %i, 1
  br label %loop
finish:
  %long = icmp ugt i64 %n, 1
  %trim = and i1 %long, %prev
  %cut = zext i1 %trim to i64
  %len = sub i64 %n, %cut
  %z = getelementptr i8, ptr %p, i64 %len
  store i8 0, ptr %z
  ret void
}

; API: Return 1 for an absolute path under the target's lexical rules, 0 otherwise. Does not check existence.
define dso_local i32 @lml_path_is_absolute(ptr captures(none) %p) nounwind memory(argmem: read) {
entry:
  %c0 = load i8, ptr %p, align 1
  %is_fs = icmp eq i8 %c0, 47
  %res = zext i1 %is_fs to i32
  ret i32 %res
}

; Resolve a relative base against the working directory. Absolute paths
; ignore the base. No partial result is returned on failure.
; API: Write an absolute path to caller storage without resolving symlinks or checking existence. Not a containment check.
define dso_local i32 @lml_path_resolve_lexical(ptr %base, ptr %rel, ptr %out, i32 %cap) nounwind {
entry:
  %raw = alloca [2048 x i8], align 1
  %seg_off = alloca [128 x i32], align 4
  %seg_len = alloca [128 x i32], align 4

  %no_out = icmp eq ptr %out, null
  br i1 %no_out, label %ret0, label %validate
validate:
  %short = icmp sle i32 %cap, 1
  %no_rel = icmp eq ptr %rel, null
  %bad_cap = or i1 %short, %no_rel
  br i1 %bad_cap, label %fail, label %check_rel

check_rel:
  %rel_len = call i32 @lml_str_len(ptr %rel)
  %rel_abs = call i32 @lml_path_is_absolute(ptr %rel)
  %is_rabs = icmp ne i32 %rel_abs, 0
  br i1 %is_rabs, label %append_rel, label %chk_base
chk_base:
  %blen = call i32 @lml_str_len(ptr %base)
  %has_b = icmp ne i32 %blen, 0
  br i1 %has_b, label %chk_babs, label %cwd
chk_babs:
  %b_abs = call i32 @lml_path_is_absolute(ptr %base)
  %is_babs = icmp ne i32 %b_abs, 0
  br i1 %is_babs, label %append_base, label %cwd
cwd:
  %cw = call i32 @lml_fs_get_cwd(ptr %raw, i32 1024)
  %got = icmp sgt i32 %cw, 0
  br i1 %got, label %have_cwd, label %fail
have_cwd:
  br i1 %has_b, label %append_base, label %append_rel
append_base:
  %start = phi i32 [ 0, %chk_babs ], [ %cw, %have_cwd ]
  %used = call i32 @lml_fs_append_component(ptr %raw, i32 %start, i32 2048, ptr %base, i32 %blen, i8 47)
  br label %append_rel
append_rel:
  %prefix = phi i32 [ 0, %check_rel ], [ %cw, %have_cwd ], [ %used, %append_base ]
  %total = call i32 @lml_fs_append_component(ptr %raw, i32 %prefix, i32 2048, ptr %rel, i32 %rel_len, i8 47)
  %fits_input = icmp sge i32 %total, 0
  br i1 %fits_input, label %norm_raw, label %fail

norm_raw:
  call void @lml_path_normalize_separators_inplace(ptr %raw)
  %rlen = call i32 @lml_str_len(ptr %raw)
  br label %scan_loop

scan_loop:
  %pos = phi i32 [ 0, %norm_raw ], [ %pos_next, %seg_done ]
  %depth = phi i32 [ 0, %norm_raw ], [ %depth_next, %seg_done ]
  %at_end = icmp sge i32 %pos, %rlen
  br i1 %at_end, label %emit_prep, label %skip_sl
skip_sl:
  %p0 = phi i32 [ %pos, %scan_loop ], [ %p1, %skip_sl_adv ]
  %eof0 = icmp sge i32 %p0, %rlen
  br i1 %eof0, label %emit_prep, label %chk_sl0
chk_sl0:
  %p0_64 = zext i32 %p0 to i64
  %cp0 = getelementptr i8, ptr %raw, i64 %p0_64
  %c0 = load i8, ptr %cp0, align 1
  %is_sl0 = icmp eq i8 %c0, 47
  br i1 %is_sl0, label %skip_sl_adv, label %find_seg_end
skip_sl_adv:
  %p1 = add i32 %p0, 1
  br label %skip_sl
find_seg_end:
  %q = phi i32 [ %p0, %chk_sl0 ], [ %q1, %seg_adv ]
  %eof1 = icmp sge i32 %q, %rlen
  br i1 %eof1, label %eval_seg, label %chk_q
chk_q:
  %q64 = zext i32 %q to i64
  %qp = getelementptr i8, ptr %raw, i64 %q64
  %qc = load i8, ptr %qp, align 1
  %is_sl1 = icmp eq i8 %qc, 47
  br i1 %is_sl1, label %eval_seg, label %seg_adv
seg_adv:
  %q1 = add i32 %q, 1
  br label %find_seg_end
eval_seg:
  %slen = sub i32 %q, %p0
  ; Check "."
  %is_1 = icmp eq i32 %slen, 1
  br i1 %is_1, label %chk_dot1, label %chk_2
chk_dot1:
  %d1c = load i8, ptr %cp0, align 1
  %is_d1 = icmp eq i8 %d1c, 46
  br i1 %is_d1, label %seg_done, label %push_seg
chk_2:
  %is_2 = icmp eq i32 %slen, 2
  br i1 %is_2, label %chk_dot2, label %push_seg
chk_dot2:
  %d2a = load i8, ptr %cp0, align 1
  %cp1 = getelementptr i8, ptr %cp0, i64 1
  %d2b = load i8, ptr %cp1, align 1
  %ia = icmp eq i8 %d2a, 46
  %ib = icmp eq i8 %d2b, 46
  %is_dd = and i1 %ia, %ib
  br i1 %is_dd, label %pop_seg, label %push_seg
pop_seg:
  %can_pop = icmp sgt i32 %depth, 0
  %dm1 = sub i32 %depth, 1
  %d_pop = select i1 %can_pop, i32 %dm1, i32 0
  br label %seg_done
push_seg:
  %room = icmp slt i32 %depth, 128
  br i1 %room, label %do_push, label %fail
do_push:
  %d64 = zext i32 %depth to i64
  %op = getelementptr [128 x i32], ptr %seg_off, i64 0, i64 %d64
  %lp = getelementptr [128 x i32], ptr %seg_len, i64 0, i64 %d64
  store i32 %p0, ptr %op, align 4
  store i32 %slen, ptr %lp, align 4
  %d_push = add i32 %depth, 1
  br label %seg_done
seg_done:
  %depth_next = phi i32 [ %depth, %chk_dot1 ], [ %d_pop, %pop_seg ], [ %d_push, %do_push ]
  %pos_next = add i32 %q, 0
  br label %scan_loop

emit_prep:
  %final_depth = phi i32 [ %depth, %scan_loop ], [ %depth, %skip_sl ]
  %is_root = icmp eq i32 %final_depth, 0
  br i1 %is_root, label %emit_root, label %emit_loop
emit_root:
  %cr = call i32 @lml_str_copy(ptr %out, i32 %cap, ptr @s_slash)
  ret i32 1
emit_loop:
  %k = phi i32 [ 0, %emit_prep ], [ %k1, %emit_next ]
  %out_pos = phi i32 [ 0, %emit_prep ], [ %out_pos2, %emit_next ]
  %max_out = sub i32 %cap, 1
  %has_sl_room = icmp slt i32 %out_pos, %max_out
  br i1 %has_sl_room, label %put_sl, label %fail
put_sl:
  %op64 = zext i32 %out_pos to i64
  %osp = getelementptr i8, ptr %out, i64 %op64
  store i8 47, ptr %osp, align 1
  %out_pos1 = add i32 %out_pos, 1
  %k64 = zext i32 %k to i64
  %sop = getelementptr [128 x i32], ptr %seg_off, i64 0, i64 %k64
  %slp = getelementptr [128 x i32], ptr %seg_len, i64 0, i64 %k64
  %soff = load i32, ptr %sop, align 4
  %sl = load i32, ptr %slp, align 4
  %rem = sub i32 %max_out, %out_pos1
  %fits = icmp sle i32 %sl, %rem
  br i1 %fits, label %chk_cpy, label %fail
chk_cpy:
  %cpy_pos = icmp sgt i32 %sl, 0
  br i1 %cpy_pos, label %do_cpy, label %emit_next
do_cpy:
  %s64 = zext i32 %soff to i64
  %d64_o = zext i32 %out_pos1 to i64
  %cn64 = zext i32 %sl to i64
  %src_p = getelementptr i8, ptr %raw, i64 %s64
  %dst_p = getelementptr i8, ptr %out, i64 %d64_o
  call void @llvm.memcpy.p0.p0.i64(ptr %dst_p, ptr %src_p, i64 %cn64, i1 false)
  br label %emit_next
emit_next:
  %out_pos2 = add i32 %out_pos1, %sl
  %k1 = add i32 %k, 1
  %more_k = icmp slt i32 %k1, %final_depth
  br i1 %more_k, label %emit_loop, label %emit_term
emit_term:
  %ep64 = zext i32 %out_pos2 to i64
  %ep = getelementptr i8, ptr %out, i64 %ep64
  store i8 0, ptr %ep, align 1
  ret i32 1
fail:
  %has_c = icmp sgt i32 %cap, 0
  br i1 %has_c, label %fail_nul, label %ret0
fail_nul:
  store i8 0, ptr %out, align 1
  br label %ret0
ret0:
  ret i32 0
}

; Copy the complete POSIX environment value or derived directory, with
; optional trailing slash trimming. Clear writable output on failure.
define hidden i32 @lml_fs_copy_env(ptr captures(address_is_null) %out, i32 %cap, ptr captures(address_is_null) %v, ptr captures(address_is_null) %suffix, i1 %trim) nounwind memory(argmem: readwrite) {
entry:
  %valid = icmp ne ptr %out, null
  %positive = icmp sgt i32 %cap, 0
  %can_write = and i1 %valid, %positive
  br i1 %can_write, label %lookup, label %fail
lookup:
  %missing = icmp eq ptr %v, null
  br i1 %missing, label %clear, label %measure
measure:
  %len = call i32 @lml_str_len(ptr %v)
  %empty = icmp eq i32 %len, 0
  ; Empty variables are valid, but an empty HOME cannot anchor a suffix.
  %append = icmp ne ptr %suffix, null
  %no_base = and i1 %empty, %append
  br i1 %no_base, label %clear, label %check_trim
check_trim:
  %long = icmp sgt i32 %len, 1
  %check = and i1 %trim, %long
  br i1 %check, label %last, label %size
last:
  %prev = sub i32 %len, 1
  %lp = getelementptr i8, ptr %v, i32 %prev
  %lc = load i8, ptr %lp, align 1
  %slash = icmp eq i8 %lc, 47
  %trimmed = select i1 %slash, i32 %prev, i32 %len
  br label %size
size:
  %base = phi i32 [ %len, %check_trim ], [ %trimmed, %last ]
  %extra = call i32 @lml_str_len(ptr %suffix)
  ; Widen before adding so an unrepresentable length cannot wrap to a fit.
  %base64 = zext i32 %base to i64
  %suffix64 = zext i32 %extra to i64
  %size64 = add i64 %base64, %suffix64
  %required = add i64 %size64, 1
  %limit = zext i32 %cap to i64
  %fits = icmp ule i64 %required, %limit
  br i1 %fits, label %copy, label %clear
copy:
  %base_cap = add i32 %base, 1
  %n = call i32 @lml_str_copy(ptr %out, i32 %base_cap, ptr %v)
  %tail = getelementptr i8, ptr %out, i32 %n
  %remaining = sub i32 %cap, %n
  %m = call i32 @lml_str_copy(ptr %tail, i32 %remaining, ptr %suffix)
  ret i32 1
clear:
  store i8 0, ptr %out, align 1
  br label %fail
fail:
  ret i32 0
}
