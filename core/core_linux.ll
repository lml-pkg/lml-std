; lml/core (Linux backend, arch-independent) -- Thread-safe slab + bounded
; medium-class cache + mmap heap allocator, stdout/stderr, exit_group, startup
; argv/envp storage. Uses @lml_linux_syscall{1..6}_by_id and @lml_cpu_relax
; from core_linux_x64/arm64.ll.

declare ptr @memset(ptr, i32, i64)
declare ptr @memcpy(ptr, ptr, i64)
declare i64 @llvm.ctlz.i64(i64, i1 immarg)

declare void @lml_cpu_relax()
declare i64 @lml_linux_syscall1_by_id(i32, i64)
declare i64 @lml_linux_syscall2_by_id(i32, i64, i64)
declare i64 @lml_linux_syscall3_by_id(i32, i64, i64, i64)
declare i64 @lml_linux_syscall5_by_id(i32, i64, i64, i64, i64, i64)
declare i64 @lml_linux_syscall6_by_id(i32, i64, i64, i64, i64, i64, i64)

; Startup argc / argv / envp captured from _start
@g_lml_argc = internal global i32 0, align 4
@g_lml_argv = internal global ptr null, align 8
@g_lml_envp = internal global ptr null, align 8

; API: Record startup arguments and environment before use. Keep the original storage alive for the process; do not race readers.
define dso_local void @lml_linux_save_startup(i64 %argc, ptr %argv, ptr %envp) nounwind {
entry:
  %ac32 = trunc i64 %argc to i32
  store i32 %ac32, ptr @g_lml_argc, align 4
  store ptr %argv, ptr @g_lml_argv, align 8
  store ptr %envp, ptr @g_lml_envp, align 8
  ret void
}

; API: Return the saved process argument count. Initialize startup state first.
define dso_local i32 @lml_os_argc() nounwind memory(read) {
entry:
  %v = load i32, ptr @g_lml_argc, align 4
  ret i32 %v
}

; API: Borrow the saved process argument vector, valid for the startup storage lifetime; do not free it.
define dso_local ptr @lml_os_argv() nounwind memory(read) {
entry:
  %v = load ptr, ptr @g_lml_argv, align 8
  ret ptr %v
}

; API: Borrow the startup environment vector. Do not free entries or assume later environment edits are reflected.
define dso_local ptr @lml_os_envp() nounwind memory(read) {
entry:
  %v = load ptr, ptr @g_lml_envp, align 8
  ret ptr %v
}

; ============================================================================
; Zero-Libc Slab + Bounded Medium Cache + mmap Allocator (16B-aligned, thread-safe)
; Header (16 bytes at ptr - 16):
;   [0]: i64 capacity (usable payload bytes for slab, OR total mapped bytes for medium/large)
;   [8]: i64 tag:
;        0..6  = slab bucket index (payload = 32 << tag: 32..2048 B)
;        7     = direct uncached mmap (> 128 KiB total)
;        8..13 = cached medium mmap (total = 4096 << (tag - 8): 4, 8, 16, 32, 64, 128 KiB)
; ============================================================================

; Dedicated 64-byte cache line for spinlock to eliminate false sharing with freelists.
@g_heap_lock = internal global [16 x i32] zeroinitializer, align 64
; Slab freelists (buckets 0..6, padded to 64 bytes)
@g_free_heads = internal global [8 x ptr] zeroinitializer, align 64
; Bounded medium recycle cache (buckets 0..5: 4..128 KiB total, max 16/8 blocks per bucket)
@g_med_heads = internal global [8 x ptr] zeroinitializer, align 64
@g_med_counts = internal global [8 x i32] zeroinitializer, align 64
; 64 KiB bump arena for slab carving
@g_arena_cur = internal global ptr null, align 64
@g_arena_rem = internal global i64 0, align 8

define internal void @heap_lock() nounwind {
entry:
  br label %try_lock
try_lock:
  %spins = phi i32 [ 0, %entry ], [ %spins_n, %wait_done ]
  %res = cmpxchg ptr @g_heap_lock, i32 0, i32 1 acquire monotonic
  %ok = extractvalue { i32, i1 } %res, 1
  br i1 %ok, label %done, label %spin_wait
spin_wait:
  %w = phi i32 [ %spins, %try_lock ], [ %w1, %spin_cont ]
  %w1 = add i32 %w, 1
  %need_yield = icmp uge i32 %w1, 512
  br i1 %need_yield, label %do_yield, label %spin_read
spin_read:
  call void @lml_cpu_relax()
  %v = load atomic i32, ptr @g_heap_lock monotonic, align 4
  %free = icmp eq i32 %v, 0
  br i1 %free, label %wait_done, label %spin_cont
spin_cont:
  br label %spin_wait
do_yield:
  ; sys id 25 = sched_yield
  %yr = call i64 @lml_linux_syscall1_by_id(i32 25, i64 0)
  br label %wait_done
wait_done:
  %spins_n = phi i32 [ %w1, %spin_read ], [ 0, %do_yield ]
  br label %try_lock
done:
  ret void
}

define internal void @heap_unlock() nounwind {
entry:
  store atomic i32 0, ptr @g_heap_lock release, align 4
  ret void
}

; Carve remaining arena bytes (>= 48) into slab freelists while holding @heap_lock.
define internal void @recycle_arena_locked() nounwind {
entry:
  %cur0 = load ptr, ptr @g_arena_cur, align 8
  %rem0 = load i64, ptr @g_arena_rem, align 8
  store ptr null, ptr @g_arena_cur, align 8
  store i64 0, ptr @g_arena_rem, align 8
  br label %outer
outer:
  %cur = phi ptr [ %cur0, %entry ], [ %cur_next, %push_blk ]
  %rem = phi i64 [ %rem0, %entry ], [ %rem_next, %push_blk ]
  %enough = icmp uge i64 %rem, 48
  br i1 %enough, label %bkt_loop, label %done
bkt_loop:
  %k = phi i64 [ 6, %outer ], [ %k_prev, %bkt_next ]
  %bsz = shl i64 32, %k
  %blk_sz = add i64 %bsz, 16
  %fits = icmp uge i64 %rem, %blk_sz
  br i1 %fits, label %push_blk, label %bkt_next
bkt_next:
  %k_prev = sub i64 %k, 1
  br label %bkt_loop
push_blk:
  store i64 %bsz, ptr %cur, align 8
  %tp = getelementptr i8, ptr %cur, i64 8
  store i64 %k, ptr %tp, align 8
  %pay = getelementptr i8, ptr %cur, i64 16
  %hp = getelementptr [8 x ptr], ptr @g_free_heads, i64 0, i64 %k
  %old_h = load ptr, ptr %hp, align 8
  store ptr %old_h, ptr %pay, align 8
  store ptr %pay, ptr %hp, align 8
  %cur_next = getelementptr i8, ptr %cur, i64 %blk_sz
  %rem_next = sub i64 %rem, %blk_sz
  br label %outer
done:
  ret void
}

define internal ptr @sys_mmap_anon(i64 %total_bytes) nounwind {
entry:
  ; sys id 3 = mmap(0, len, PROT_READ|PROT_WRITE(3), MAP_PRIVATE|MAP_ANONYMOUS(34), -1, 0)
  %r = call i64 @lml_linux_syscall6_by_id(i32 3, i64 0, i64 %total_bytes, i64 3, i64 34, i64 -1, i64 0)
  %bad = icmp ugt i64 %r, -4096
  br i1 %bad, label %fail, label %ok
ok:
  %p = inttoptr i64 %r to ptr
  ret ptr %p
fail:
  ret ptr null
}

; O(1) branchless slab bucket index 0..6 for bytes in [1, 2048].
; 1..32 -> 0, 33..64 -> 1, ..., 1025..2048 -> 6.
define internal i64 @pick_slab_bucket(i64 %bytes) nounwind memory(none) {
entry:
  %bm1 = sub i64 %bytes, 1
  %cl = or i64 %bm1, 31
  %lz = call i64 @llvm.ctlz.i64(i64 %cl, i1 true)
  %bkt = sub i64 59, %lz
  ret i64 %bkt
}

; O(1) branchless medium bucket index 0..5 for total_need = bytes + 16 in [2065, 131072].
; <=4096 -> 0 (4 KiB), <=8192 -> 1 (8 KiB), ..., <=131072 -> 5 (128 KiB).
define internal i64 @pick_med_bucket(i64 %total_need) nounwind memory(none) {
entry:
  %tm1 = sub i64 %total_need, 1
  %cl = or i64 %tm1, 4095
  %lz = call i64 @llvm.ctlz.i64(i64 %cl, i1 true)
  %mbkt = sub i64 52, %lz
  ret i64 %mbkt
}

define internal ptr @lml_alloc_impl(i64 %bytes_in, i1 %want_zero) nounwind {
entry:
  %is_z = icmp eq i64 %bytes_in, 0
  %bytes = select i1 %is_z, i64 1, i64 %bytes_in
  %is_slab = icmp ule i64 %bytes, 2048
  br i1 %is_slab, label %alloc_slab, label %chk_med

chk_med:
  ; Medium cache covers usable payloads up to 131072 - 16 = 131056 bytes (4..128 KiB total).
  %is_med = icmp ule i64 %bytes, 131056
  br i1 %is_med, label %alloc_med, label %alloc_large

alloc_large:
  %ovf_a = icmp ugt i64 %bytes, -4112
  br i1 %ovf_a, label %ret_null, label %do_large
do_large:
  ; Page-align (bytes + 16) to 4096; fresh anonymous mmap pages are OS-zeroed.
  %raw = add i64 %bytes, 4111 ; + 16 + 4095
  %total = and i64 %raw, -4096
  %hdr = call ptr @sys_mmap_anon(i64 %total)
  %null_h = icmp eq ptr %hdr, null
  br i1 %null_h, label %ret_null, label %init_large
init_large:
  store i64 %total, ptr %hdr, align 8
  %tagp = getelementptr i8, ptr %hdr, i64 8
  store i64 7, ptr %tagp, align 8
  %pay = getelementptr i8, ptr %hdr, i64 16
  ret ptr %pay

alloc_med:
  %med_need = add nuw i64 %bytes, 16
  %mbkt = call i64 @pick_med_bucket(i64 %med_need)
  %med_total = shl i64 4096, %mbkt
  call void @heap_lock()
  %mhp = getelementptr [8 x ptr], ptr @g_med_heads, i64 0, i64 %mbkt
  %mnode = load ptr, ptr %mhp, align 8
  %has_med = icmp ne ptr %mnode, null
  br i1 %has_med, label %pop_med, label %miss_med

pop_med:
  %mnxt = load ptr, ptr %mnode, align 8
  store ptr %mnxt, ptr %mhp, align 8
  %mcp = getelementptr [8 x i32], ptr @g_med_counts, i64 0, i64 %mbkt
  %mc = load i32, ptr %mcp, align 4
  %mc1 = sub i32 %mc, 1
  store i32 %mc1, ptr %mcp, align 4
  call void @heap_unlock()
  br i1 %want_zero, label %zero_med, label %ret_med
zero_med:
  ; Zero only requested byte count (not full medium bucket size).
  %zm = call ptr @memset(ptr %mnode, i32 0, i64 %bytes)
  br label %ret_med
ret_med:
  ret ptr %mnode

miss_med:
  call void @heap_unlock()
  %mhdr = call ptr @sys_mmap_anon(i64 %med_total)
  %null_mh = icmp eq ptr %mhdr, null
  br i1 %null_mh, label %ret_null, label %init_med
init_med:
  ; Fresh OS-zeroed pages: no memset needed even when want_zero == true.
  store i64 %med_total, ptr %mhdr, align 8
  %mtagp = getelementptr i8, ptr %mhdr, i64 8
  %mtag = add nuw i64 %mbkt, 8
  store i64 %mtag, ptr %mtagp, align 8
  %mpay = getelementptr i8, ptr %mhdr, i64 16
  ret ptr %mpay

alloc_slab:
  %b64 = call i64 @pick_slab_bucket(i64 %bytes)
  %psz = shl i64 32, %b64
  call void @heap_lock()
  %hp = getelementptr [8 x ptr], ptr @g_free_heads, i64 0, i64 %b64
  %node = load ptr, ptr %hp, align 8
  %has_free = icmp ne ptr %node, null
  br i1 %has_free, label %pop_free, label %carve_arena

pop_free:
  %nxt = load ptr, ptr %node, align 8
  store ptr %nxt, ptr %hp, align 8
  call void @heap_unlock()
  br i1 %want_zero, label %zero_slab, label %ret_slab
zero_slab:
  ; Zero only requested byte count (not full bucket capacity).
  %zs = call ptr @memset(ptr %node, i32 0, i64 %bytes)
  br label %ret_slab
ret_slab:
  ret ptr %node

carve_arena:
  %need = add nuw i64 %psz, 16
  %rem = load i64, ptr @g_arena_rem, align 8
  %fits = icmp uge i64 %rem, %need
  br i1 %fits, label %take_chunk, label %new_arena

new_arena:
  ; Unlock before mmap so contending threads are not blocked across syscalls.
  call void @heap_unlock()
  %chunk = call ptr @sys_mmap_anon(i64 65536)
  %cn = icmp eq ptr %chunk, null
  br i1 %cn, label %ret_null, label %relock_arena
relock_arena:
  call void @heap_lock()
  %rem_re = load i64, ptr @g_arena_rem, align 8
  %fits_re = icmp uge i64 %rem_re, %need
  br i1 %fits_re, label %take_existing_unmap, label %install_chunk
take_existing_unmap:
  %cur_re = load ptr, ptr @g_arena_cur, align 8
  %cur_re_n = getelementptr i8, ptr %cur_re, i64 %need
  %rem_re_n = sub i64 %rem_re, %need
  store ptr %cur_re_n, ptr @g_arena_cur, align 8
  store i64 %rem_re_n, ptr @g_arena_rem, align 8
  call void @heap_unlock()
  %ci = ptrtoint ptr %chunk to i64
  %ur = call i64 @lml_linux_syscall2_by_id(i32 4, i64 %ci, i64 65536) ; munmap redundant chunk
  br label %init_slab
install_chunk:
  call void @recycle_arena_locked()
  %chunk_n = getelementptr i8, ptr %chunk, i64 %need
  %chunk_rem = sub i64 65536, %need
  store ptr %chunk_n, ptr @g_arena_cur, align 8
  store i64 %chunk_rem, ptr @g_arena_rem, align 8
  call void @heap_unlock()
  br label %init_slab

take_chunk:
  %cur = load ptr, ptr @g_arena_cur, align 8
  %cur_n = getelementptr i8, ptr %cur, i64 %need
  %rem_n = sub i64 %rem, %need
  store ptr %cur_n, ptr @g_arena_cur, align 8
  store i64 %rem_n, ptr @g_arena_rem, align 8
  call void @heap_unlock()
  br label %init_slab

init_slab:
  ; Newly carved arena pages come directly from fresh anonymous mmap (OS-zeroed).
  %slab_hdr = phi ptr [ %cur, %take_chunk ], [ %cur_re, %take_existing_unmap ], [ %chunk, %install_chunk ]
  store i64 %psz, ptr %slab_hdr, align 8
  %tp2 = getelementptr i8, ptr %slab_hdr, i64 8
  store i64 %b64, ptr %tp2, align 8
  %pay2 = getelementptr i8, ptr %slab_hdr, i64 16
  ret ptr %pay2

ret_null:
  ret ptr null
}

; API: Allocate a byte region or return null. Initialize before reading; release with `lml_free`.
define dso_local ptr @lml_alloc(i64 %bytes_in) nounwind {
entry:
  %p = tail call ptr @lml_alloc_impl(i64 %bytes_in, i1 false)
  ret ptr %p
}

; API: Allocate zeroed bytes or return null. Release successful results with `lml_free`.
define dso_local ptr @lml_alloc_zero(i64 %bytes_in) nounwind {
entry:
  %p = tail call ptr @lml_alloc_impl(i64 %bytes_in, i1 true)
  ret ptr %p
}

; API: Release storage from the core allocator only, once. All derived pointers become invalid.
define dso_local void @lml_free(ptr %p) nounwind {
entry:
  %is_null = icmp eq ptr %p, null
  br i1 %is_null, label %done, label %inspect
inspect:
  %hdr = getelementptr i8, ptr %p, i64 -16
  %cap = load i64, ptr %hdr, align 8
  %tp = getelementptr i8, ptr %hdr, i64 8
  %tag = load i64, ptr %tp, align 8
  %is_slab = icmp ult i64 %tag, 7
  br i1 %is_slab, label %free_slab, label %chk_med

chk_med:
  %med_idx = sub i64 %tag, 8
  %is_med = icmp ult i64 %med_idx, 6
  br i1 %is_med, label %free_med, label %free_large

free_med:
  ; Cache up to 16 blocks for 4..64 KiB buckets and 8 blocks for 128 KiB bucket.
  %is_128k = icmp eq i64 %med_idx, 5
  %max_c = select i1 %is_128k, i32 8, i32 16
  call void @heap_lock()
  %mcp = getelementptr [8 x i32], ptr @g_med_counts, i64 0, i64 %med_idx
  %mc = load i32, ptr %mcp, align 4
  %has_room = icmp slt i32 %mc, %max_c
  br i1 %has_room, label %cache_med, label %unmap_med

cache_med:
  %mhp = getelementptr [8 x ptr], ptr @g_med_heads, i64 0, i64 %med_idx
  %old_mh = load ptr, ptr %mhp, align 8
  store ptr %old_mh, ptr %p, align 8
  store ptr %p, ptr %mhp, align 8
  %mc1 = add i32 %mc, 1
  store i32 %mc1, ptr %mcp, align 4
  call void @heap_unlock()
  br label %done

unmap_med:
  call void @heap_unlock()
  br label %free_large

free_large:
  %hi = ptrtoint ptr %hdr to i64
  %r = call i64 @lml_linux_syscall2_by_id(i32 4, i64 %hi, i64 %cap) ; munmap
  br label %done

free_slab:
  call void @heap_lock()
  %hp = getelementptr [8 x ptr], ptr @g_free_heads, i64 0, i64 %tag
  %old_head = load ptr, ptr %hp, align 8
  store ptr %old_head, ptr %p, align 8
  store ptr %p, ptr %hp, align 8
  call void @heap_unlock()
  br label %done

done:
  ret void
}

; API: Resize a core allocation. On successful growth use the new pointer; retain the old one until success for nonzero sizes.
define dso_local ptr @lml_realloc(ptr %old, i64 %bytes_in) nounwind {
entry:
  %is_null = icmp eq ptr %old, null
  br i1 %is_null, label %fresh, label %inspect
fresh:
  %p0 = call ptr @lml_alloc_zero(i64 %bytes_in)
  ret ptr %p0
inspect:
  %is_z = icmp eq i64 %bytes_in, 0
  %bytes = select i1 %is_z, i64 1, i64 %bytes_in
  %hdr = getelementptr i8, ptr %old, i64 -16
  %h0 = load i64, ptr %hdr, align 8
  %tp = getelementptr i8, ptr %hdr, i64 8
  %tag = load i64, ptr %tp, align 8
  %is_slab = icmp ult i64 %tag, 7
  br i1 %is_slab, label %slab_path, label %mmap_path

slab_path:
  %fits_same = icmp ule i64 %bytes, %h0
  br i1 %fits_same, label %ret_old, label %alloc_copy

mmap_path:
  %usable_l = sub i64 %h0, 16
  %fits_l = icmp ule i64 %bytes, %usable_l
  br i1 %fits_l, label %ret_old, label %try_mremap

try_mremap:
  %ovf_r = icmp ugt i64 %bytes, -4112
  br i1 %ovf_r, label %ret_null, label %calc_mremap
calc_mremap:
  %to_med = icmp ule i64 %bytes, 131056
  br i1 %to_med, label %mremap_med, label %mremap_large
mremap_med:
  %mneed = add nuw i64 %bytes, 16
  %mbkt_n = call i64 @pick_med_bucket(i64 %mneed)
  %ntot_m = shl i64 4096, %mbkt_n
  %ntag_m = add nuw i64 %mbkt_n, 8
  br label %do_mremap
mremap_large:
  %raw = add i64 %bytes, 4111
  %ntot_l = and i64 %raw, -4096
  br label %do_mremap
do_mremap:
  %new_total = phi i64 [ %ntot_m, %mremap_med ], [ %ntot_l, %mremap_large ]
  %new_tag = phi i64 [ %ntag_m, %mremap_med ], [ 7, %mremap_large ]
  %hi = ptrtoint ptr %hdr to i64
  ; sys id 5 = mremap(old_addr, old_size, new_size, MREMAP_MAYMOVE=1, 0)
  %mr = call i64 @lml_linux_syscall5_by_id(i32 5, i64 %hi, i64 %h0, i64 %new_total, i64 1, i64 0)
  %bad = icmp ugt i64 %mr, -4096
  br i1 %bad, label %ret_null, label %mremap_ok
mremap_ok:
  %nhdr = inttoptr i64 %mr to ptr
  store i64 %new_total, ptr %nhdr, align 8
  %ntgp = getelementptr i8, ptr %nhdr, i64 8
  store i64 %new_tag, ptr %ntgp, align 8
  %npay = getelementptr i8, ptr %nhdr, i64 16
  ret ptr %npay

alloc_copy:
  ; Preserve the old payload. The newly grown tail is uninitialized.
  %np = call ptr @lml_alloc(i64 %bytes)
  %np_null = icmp eq ptr %np, null
  br i1 %np_null, label %ret_null, label %do_copy
do_copy:
  %cm = call ptr @memcpy(ptr %np, ptr %old, i64 %h0)
  call void @lml_free(ptr %old)
  ret ptr %np

ret_old:
  ret ptr %old
ret_null:
  ret ptr null
}

; ============================================================================
; Standard Output / Error & Process Exit (write / exit_group syscalls)
; ============================================================================

define internal void @lml_linux_write_fd(i64 %fd, ptr %buf, i32 %len) nounwind {
entry:
  %bad = icmp sle i32 %len, 0
  br i1 %bad, label %done, label %loop
loop:
  %off = phi i32 [ 0, %entry ], [ %off_n, %step ]
  %done_w = icmp sge i32 %off, %len
  br i1 %done_w, label %done, label %do_w
do_w:
  %o64 = zext i32 %off to i64
  %rem = sub i32 %len, %off
  %r64 = zext i32 %rem to i64
  %p = getelementptr i8, ptr %buf, i64 %o64
  %pi = ptrtoint ptr %p to i64
  %n = call i64 @lml_linux_syscall3_by_id(i32 1, i64 %fd, i64 %pi, i64 %r64) ; write
  %is_eintr = icmp eq i64 %n, -4
  br i1 %is_eintr, label %step, label %chk_pos
chk_pos:
  %pos = icmp sgt i64 %n, 0
  br i1 %pos, label %adv, label %done
adv:
  %n32 = trunc i64 %n to i32
  %off_adv = add i32 %off, %n32
  br label %step
step:
  %off_n = phi i32 [ %off, %do_w ], [ %off_adv, %adv ]
  br label %loop
done:
  ret void
}

; API: Write the specified number of bytes to standard output without a trailing newline or NUL. No status returned.
define dso_local void @lml_stdout_write(ptr %buf, i32 %len) nounwind {
entry:
  call void @lml_linux_write_fd(i64 1, ptr %buf, i32 %len)
  ret void
}

; API: Write the specified number of bytes to standard error without a trailing newline or NUL. No status returned.
define dso_local void @lml_stderr_write(ptr %buf, i32 %len) nounwind {
entry:
  call void @lml_linux_write_fd(i64 2, ptr %buf, i32 %len)
  ret void
}

; API: Terminate the process with the supplied status. No caller cleanup runs afterwards.
define dso_local void @lml_exit(i32 %code) nounwind {
entry:
  %c64 = sext i32 %code to i64
  %r = call i64 @lml_linux_syscall1_by_id(i32 12, i64 %c64) ; exit_group
  unreachable
}

; Best-effort transparent hugepage hint. Include a possible header in the
; initial 4 KiB page. On kernels using larger pages, unaligned ranges simply
; fail with EINVAL; never extend the advice into another allocation.
; API: Best-effort large-page hint for a live region. Does not transfer ownership or promise a page size.
define dso_local void @lml_advise_hugepage(ptr %p, i64 %bytes) nounwind {
entry:
  %null = icmp eq ptr %p, null
  %small = icmp ult i64 %bytes, 2097152
  %skip = or i1 %null, %small
  br i1 %skip, label %done, label %hint
hint:
  %addr = ptrtoint ptr %p to i64
  %base = and i64 %addr, -4096
  %offset = and i64 %addr, 4095
  %span = add i64 %bytes, %offset
  %fits = icmp uge i64 %span, %bytes
  br i1 %fits, label %advise, label %done
advise:
  %rc = call i64 @lml_linux_syscall3_by_id(i32 30, i64 %base, i64 %span, i64 14)
  br label %done
done:
  ret void
}

; Static entry points save envp. A hosted program can instead supply
; environ through its C runtime, without adding a runtime dependency.
@environ = extern_weak global ptr

define hidden ptr @lml_linux_environ() nounwind memory(read) {
entry:
  %saved = call ptr @lml_os_envp()
  %known = icmp ne ptr %saved, null
  %absent = icmp eq ptr @environ, null
  %use_saved = or i1 %known, %absent
  br i1 %use_saved, label %startup, label %host
startup:
  ret ptr %saved
host:
  %vector = load ptr, ptr @environ, align 8
  ret ptr %vector
}
