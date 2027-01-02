; lml/core (arena) -- Portable Zero-CRT 64-byte aligned bump Arena allocator.
; Blocks are recycled on @lml_arena_reset and released on @lml_arena_free.

; 0: next (ptr), 1: size (i64), 2: used (i64), 3: raw (ptr), 4: is_fresh (i64: 1 if OS-zeroed & never reset)
%struct.LmlArenaBlock = type { ptr, i64, i64, ptr, i64 }
%struct.LmlArena = type { ptr, ptr, i64, i64 }

declare ptr @memset(ptr, i32, i64)
declare ptr @lml_alloc(i64)
declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)

; Each allocated buffer is over-allocated by 64 + blk_align bytes so the LmlArenaBlock
; header (40 B) sits at payload - 64 (64B-aligned) and payload is blk_align-aligned.

; API: Initialize fresh arena state before allocation; use `lml_arena_free` after the last use.
define dso_local void @lml_arena_init(ptr captures(none) %arena, i64 %block_size) nounwind memory(argmem: write) {
entry:
  %use_def = icmp sle i64 %block_size, 0
  %bsz = select i1 %use_def, i64 262144, i64 %block_size
  %f0 = getelementptr %struct.LmlArena, ptr %arena, i64 0, i32 0
  %f1 = getelementptr %struct.LmlArena, ptr %arena, i64 0, i32 1
  %f2 = getelementptr %struct.LmlArena, ptr %arena, i64 0, i32 2
  %f3 = getelementptr %struct.LmlArena, ptr %arena, i64 0, i32 3
  store ptr null, ptr %f0, align 8
  store ptr null, ptr %f1, align 8
  store i64 %bsz, ptr %f2, align 8
  store i64 0, ptr %f3, align 8
  ret void
}

; Link nblk into arena's active list. When cur has more remaining space than
; nblk, insert nblk behind cur so cur's remaining space stays available until reset.
define internal void @arena_link_block(ptr captures(none) %arena, ptr %cur, i64 %cur_rem, ptr %nblk, i64 %nblk_rem) nounwind memory(argmem: readwrite) {
entry:
  %has_cur = icmp ne ptr %cur, null
  %keep_cur = icmp ult i64 %nblk_rem, %cur_rem
  %behind = and i1 %has_cur, %keep_cur
  br i1 %behind, label %link_behind, label %link_head
link_behind:
  %cur_nxt = load ptr, ptr %cur, align 8
  store ptr %cur_nxt, ptr %nblk, align 8
  store ptr %nblk, ptr %cur, align 8
  ret void
link_head:
  store ptr %cur, ptr %nblk, align 8
  store ptr %nblk, ptr %arena, align 8
  ret void
}

define internal ptr @arena_alloc_impl(ptr captures(none) %arena, i64 %size, i64 %align, i1 %want_zero) nounwind {
entry:
  %bad_sz = icmp slt i64 %size, 0
  br i1 %bad_sz, label %oom, label %chk_align
chk_align:
  ; Reject negative, > 1 GiB, or non-power-of-two alignments; 0 defaults to 16.
  %is_a0 = icmp eq i64 %align, 0
  %a_in = select i1 %is_a0, i64 16, i64 %align
  %a_neg = icmp slt i64 %a_in, 1
  %a_huge = icmp sgt i64 %a_in, 1073741824 ; 1 GiB max alignment
  %a_m1 = sub i64 %a_in, 1
  %a_and = and i64 %a_in, %a_m1
  %not_pow2 = icmp ne i64 %a_and, 0
  %bad_a0 = or i1 %a_neg, %a_huge
  %bad_a = or i1 %bad_a0, %not_pow2
  br i1 %bad_a, label %oom, label %norm_align
norm_align:
  %min_a = icmp ult i64 %a_in, 16
  %a = select i1 %min_a, i64 16, i64 %a_in
  %am1 = sub i64 %a, 1
  %not_am1 = xor i64 %am1, -1
  %f0 = getelementptr %struct.LmlArena, ptr %arena, i64 0, i32 0
  %cur = load ptr, ptr %f0, align 8
  %has_cur = icmp ne ptr %cur, null
  br i1 %has_cur, label %try_cur, label %need_blk
try_cur:
  %used_p = getelementptr %struct.LmlArenaBlock, ptr %cur, i64 0, i32 2
  %sz_p = getelementptr %struct.LmlArenaBlock, ptr %cur, i64 0, i32 1
  %used = load i64, ptr %used_p, align 8
  %bsz = load i64, ptr %sz_p, align 8
  %cur_base = getelementptr i8, ptr %cur, i64 64
  %base_i = ptrtoaddr ptr %cur_base to i64
  %cur_i = add i64 %base_i, %used
  %cur_p = add i64 %cur_i, %am1
  %aln_i = and i64 %cur_p, %not_am1
  %no_wrap0 = icmp uge i64 %aln_i, %cur_i
  %aligned_u = sub i64 %aln_i, %base_i
  %end_u = add i64 %aligned_u, %size
  %no_wrap1 = icmp uge i64 %end_u, %aligned_u
  %le_cap = icmp ule i64 %end_u, %bsz
  %nw = and i1 %no_wrap0, %no_wrap1
  %fits = and i1 %nw, %le_cap
  %cur_rem_val = sub i64 %bsz, %used
  br i1 %fits, label %bump_cur, label %need_blk
bump_cur:
  store i64 %end_u, ptr %used_p, align 8
  %res = getelementptr i8, ptr %cur_base, i64 %aligned_u
  br i1 %want_zero, label %chk_fresh_cur, label %ret_cur
chk_fresh_cur:
  %fr_p = getelementptr %struct.LmlArenaBlock, ptr %cur, i64 0, i32 4
  %fr = load i64, ptr %fr_p, align 8
  %need_z = icmp eq i64 %fr, 0
  br i1 %need_z, label %zero_cur, label %ret_cur
zero_cur:
  %zc = call ptr @memset(ptr %res, i32 0, i64 %size)
  br label %ret_cur
ret_cur:
  ret ptr %res

need_blk:
  %cur_rem = phi i64 [ 0, %norm_align ], [ %cur_rem_val, %try_cur ]
  %f1 = getelementptr %struct.LmlArena, ptr %arena, i64 0, i32 1
  br label %fl_loop
fl_loop:
  %prev_pp = phi ptr [ %f1, %need_blk ], [ %next_pp, %fl_next ]
  %blk = load ptr, ptr %prev_pp, align 8
  %has_fl = icmp ne ptr %blk, null
  br i1 %has_fl, label %fl_chk, label %alloc_new
fl_chk:
  %fsz_p = getelementptr %struct.LmlArenaBlock, ptr %blk, i64 0, i32 1
  %fsz = load i64, ptr %fsz_p, align 8
  %fbase = getelementptr i8, ptr %blk, i64 64
  %fbase_i = ptrtoaddr ptr %fbase to i64
  %fbase_p = add i64 %fbase_i, %am1
  %faln_i = and i64 %fbase_p, %not_am1
  %fnw0 = icmp uge i64 %faln_i, %fbase_i
  %fpad = sub i64 %faln_i, %fbase_i
  %fend = add i64 %fpad, %size
  %fnw1 = icmp uge i64 %fend, %fpad
  %fle = icmp ule i64 %fend, %fsz
  %fnw = and i1 %fnw0, %fnw1
  %ffits = and i1 %fnw, %fle
  br i1 %ffits, label %fl_take, label %fl_next
fl_next:
  %next_pp = getelementptr %struct.LmlArenaBlock, ptr %blk, i64 0, i32 0
  br label %fl_loop
fl_take:
  %fl_nxt_p = getelementptr %struct.LmlArenaBlock, ptr %blk, i64 0, i32 0
  %fl_nxt = load ptr, ptr %fl_nxt_p, align 8
  store ptr %fl_nxt, ptr %prev_pp, align 8
  %fu_p = getelementptr %struct.LmlArenaBlock, ptr %blk, i64 0, i32 2
  store i64 %fend, ptr %fu_p, align 8
  %fl_rem = sub i64 %fsz, %fend
  call void @arena_link_block(ptr %arena, ptr %cur, i64 %cur_rem, ptr %blk, i64 %fl_rem)
  %fres = getelementptr i8, ptr %fbase, i64 %fpad
  br i1 %want_zero, label %zero_fl, label %ret_fl
zero_fl:
  ; Recycled blocks have is_fresh == 0, so zero only the requested slice.
  %zf = call ptr @memset(ptr %fres, i32 0, i64 %size)
  br label %ret_fl
ret_fl:
  ret ptr %fres

alloc_new:
  %f2 = getelementptr %struct.LmlArena, ptr %arena, i64 0, i32 2
  %def_sz = load i64, ptr %f2, align 8
  %bigger = icmp ugt i64 %size, %def_sz
  %want_pay = select i1 %bigger, i64 %size, i64 %def_sz
  %need_ba = icmp ugt i64 %a, 64
  %blk_align = select i1 %need_ba, i64 %a, i64 64
  %too_big = icmp ugt i64 %want_pay, 4611686018427387904 ; 2^62
  br i1 %too_big, label %oom, label %do_alloc
do_alloc:
  ; Reserve 64B header + blk_align alignment slack so payload is blk_align-aligned
  ; and header sits at payload - 64 (always 64B-aligned since blk_align >= 64).
  %alloc0 = add i64 %want_pay, 64
  %alloc_tot = add i64 %alloc0, %blk_align
  br i1 %want_zero, label %alloc_z, label %alloc_u
alloc_z:
  %raw_z = call ptr @lml_alloc_zero(i64 %alloc_tot)
  br label %chk_raw
alloc_u:
  %raw_u = call ptr @lml_alloc(i64 %alloc_tot)
  br label %chk_raw
chk_raw:
  %raw = phi ptr [ %raw_z, %alloc_z ], [ %raw_u, %alloc_u ]
  %fresh_flag = phi i64 [ 1, %alloc_z ], [ 0, %alloc_u ]
  %ok = icmp ne ptr %raw, null
  br i1 %ok, label %init_new, label %oom
init_new:
  %raw_i = ptrtoaddr ptr %raw to i64
  %ba_m1 = sub i64 %blk_align, 1
  %not_bam1 = xor i64 %ba_m1, -1
  %raw_h = add i64 %raw_i, 64
  %raw_p = add i64 %raw_h, %ba_m1
  %pay_i = and i64 %raw_p, %not_bam1
  %hdr_i = sub i64 %pay_i, 64
  %hdr_off = sub i64 %hdr_i, %raw_i
  %nblk = getelementptr i8, ptr %raw, i64 %hdr_off
  %np1 = getelementptr %struct.LmlArenaBlock, ptr %nblk, i64 0, i32 1
  %np2 = getelementptr %struct.LmlArenaBlock, ptr %nblk, i64 0, i32 2
  %np3 = getelementptr %struct.LmlArenaBlock, ptr %nblk, i64 0, i32 3
  %np4 = getelementptr %struct.LmlArenaBlock, ptr %nblk, i64 0, i32 4
  store i64 %want_pay, ptr %np1, align 8
  store i64 %size, ptr %np2, align 8
  store ptr %raw, ptr %np3, align 8
  store i64 %fresh_flag, ptr %np4, align 8
  %nblk_rem = sub i64 %want_pay, %size
  call void @arena_link_block(ptr %arena, ptr %cur, i64 %cur_rem, ptr %nblk, i64 %nblk_rem)
  %f3 = getelementptr %struct.LmlArena, ptr %arena, i64 0, i32 3
  %old_tot = load i64, ptr %f3, align 8
  %new_tot = add i64 %old_tot, %alloc_tot
  store i64 %new_tot, ptr %f3, align 8
  %nres = getelementptr i8, ptr %nblk, i64 64
  ret ptr %nres
oom:
  ret ptr null
}

; API: Obtain aligned uninitialized storage or null. The arena owns the pointer; reset and free invalidate it.
define dso_local ptr @lml_arena_alloc(ptr captures(none) %arena, i64 %size, i64 %align) nounwind {
entry:
  %p = tail call ptr @arena_alloc_impl(ptr %arena, i64 %size, i64 %align, i1 false)
  ret ptr %p
}

; API: As for arena_alloc, but zero the requested bytes. Returns null on failure; never free the result individually.
define dso_local ptr @lml_arena_alloc_zero(ptr captures(none) %arena, i64 %size, i64 %align) nounwind {
entry:
  %p = tail call ptr @arena_alloc_impl(ptr %arena, i64 %size, i64 %align, i1 true)
  ret ptr %p
}

; API: Rewind for reuse. All outstanding arena allocations become invalid even if the backing storage remains mapped.
define dso_local void @lml_arena_reset(ptr captures(none) %arena) nounwind {
entry:
  %f0 = getelementptr %struct.LmlArena, ptr %arena, i64 0, i32 0
  %f1 = getelementptr %struct.LmlArena, ptr %arena, i64 0, i32 1
  br label %loop
loop:
  %blk = load ptr, ptr %f0, align 8
  %has = icmp ne ptr %blk, null
  br i1 %has, label %move_blk, label %done
move_blk:
  %np = getelementptr %struct.LmlArenaBlock, ptr %blk, i64 0, i32 0
  %up = getelementptr %struct.LmlArenaBlock, ptr %blk, i64 0, i32 2
  %fp = getelementptr %struct.LmlArenaBlock, ptr %blk, i64 0, i32 4
  %nxt = load ptr, ptr %np, align 8
  store ptr %nxt, ptr %f0, align 8
  store i64 0, ptr %up, align 8
  store i64 0, ptr %fp, align 8
  %fl = load ptr, ptr %f1, align 8
  store ptr %fl, ptr %np, align 8
  store ptr %blk, ptr %f1, align 8
  br label %loop
done:
  ret void
}

define internal void @free_block_list(ptr %head) nounwind {
entry:
  br label %loop
loop:
  %blk = phi ptr [ %head, %entry ], [ %nxt, %do_free ]
  %has = icmp ne ptr %blk, null
  br i1 %has, label %do_free, label %done
do_free:
  %np = getelementptr %struct.LmlArenaBlock, ptr %blk, i64 0, i32 0
  %rp = getelementptr %struct.LmlArenaBlock, ptr %blk, i64 0, i32 3
  %nxt = load ptr, ptr %np, align 8
  %raw = load ptr, ptr %rp, align 8
  call void @lml_free(ptr %raw)
  br label %loop
done:
  ret void
}

; API: Release all blocks; no arena-derived pointers may remain in use.
define dso_local void @lml_arena_free(ptr captures(none) %arena) nounwind {
entry:
  %f0 = getelementptr %struct.LmlArena, ptr %arena, i64 0, i32 0
  %f1 = getelementptr %struct.LmlArena, ptr %arena, i64 0, i32 1
  %f3 = getelementptr %struct.LmlArena, ptr %arena, i64 0, i32 3
  %l0 = load ptr, ptr %f0, align 8
  %l1 = load ptr, ptr %f1, align 8
  call void @free_block_list(ptr %l0)
  call void @free_block_list(ptr %l1)
  store ptr null, ptr %f0, align 8
  store ptr null, ptr %f1, align 8
  store i64 0, ptr %f3, align 8
  ret void
}
