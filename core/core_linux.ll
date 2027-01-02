; lml/core (Linux backend, arch-independent) -- Thread-safe mimalloc-inspired
; sharded 64 KiB page allocator + per-bucket medium cache + mmap allocator,
; stdout/stderr, exit_group, startup argv/envp storage.
; Uses @lml_linux_syscall{1..6}_by_id and @lml_cpu_relax from core_linux_x64/arm64.ll.

declare ptr @memset(ptr, i32, i64)
declare ptr @memcpy(ptr, ptr, i64)
declare i64 @llvm.ctlz.i64(i64, i1 immarg)

declare void @lml_cpu_relax()
declare hidden i64 @lml_linux_sys_getrandom(ptr, i64, i64) nounwind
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
; Zero-Libc Mimalloc-Inspired Sharded Heap Allocator (thread-safe, zero-TLS)
;
; Tagless O(1) pointer dispatch:
;   Small  (1..8192 B, 28 geometric 32B-multiple bins):
;     Carved from 64 KiB-aligned homogeneous pages (192B header + N * block_size).
;     Every returned pointer p satisfies (p & 31) == 0, and its page header is
;     at (p & -65536). Zero per-block headers; 32-byte aligned.
;   Medium (8193..131056 B, 4 buckets: 16, 32, 64, 128 KiB, tags 8..11) and
;   Large  (> 131056 B, tag 7):
;     Page-aligned mmap with 16-byte header at mmap_base:
;       [0]: i64 total_mapped_bytes
;       [8]: i64 tag (7 = large, 8..11 = medium bucket 0..3)
;     Returned pointer p = mmap_base + 16 always satisfies (p & 31) == 16
;     (16-byte aligned).
; ============================================================================

; 192-byte MiPage header split across 3 cache lines (64 bytes each):
;   CL0 (0..63,   owner-mutated): free(0), local_free(1), bump(2), bump_end(3),
;                                 used(4), in_full(5), prev(6), next(7), pad0(8)
;   CL1 (64..127, immutable):     block_size(9), capacity(10), shard_idx(11),
;                                 bin_idx(12), pad1_a(13), pad1_b(14)
;   CL2 (128..191, atomic):       xthread_free(15) = (head & -32) | (cnt & 31),
;                                 pad2(16)
%struct.MiPage = type {
  ptr, ptr, ptr, ptr, i32, i32, ptr, ptr, i64,
  i64, i32, i32, i32, i32, [5 x i64],
  i64, [7 x i64]
}

; 768-byte cache-line-aligned shard:
;   CL0 (0..63):     lock(0), lock_pad(1)
;   CL1.. (64..767): pages[28](2), full[28](3), full_tail[28](4), pad(5)
%struct.MiShard = type { i32, [15 x i32], [28 x ptr], [28 x ptr], [28 x ptr], [4 x i64] }

; 64-byte cache-line-aligned medium bucket:
;   lock(0), count(1), head(2), pad(3)
%struct.MedBucket = type { i32, i32, ptr, [6 x i64] }

@g_bin_sizes = private unnamed_addr constant [28 x i64] [
  i64 32,   i64 64,   i64 96,   i64 128,  i64 160,  i64 192,  i64 224,  i64 256,
  i64 320,  i64 384,  i64 448,  i64 512,
  i64 640,  i64 768,  i64 896,  i64 1024,
  i64 1280, i64 1536, i64 1792, i64 2048,
  i64 2560, i64 3072, i64 3584, i64 4096,
  i64 5120, i64 6144, i64 7168, i64 8192
], align 64

; floor((65536 - 192) / block_size) = floor(65344 / block_size)
@g_bin_caps = private unnamed_addr constant [28 x i32] [
  i32 2042, i32 1021, i32 680, i32 510, i32 408, i32 340, i32 291, i32 255,
  i32 204,  i32 170,  i32 145, i32 127,
  i32 102,  i32 85,   i32 72,  i32 63,
  i32 51,   i32 42,   i32 36,  i32 31,
  i32 25,   i32 21,   i32 18,  i32 15,
  i32 12,   i32 10,   i32 9,   i32 7
], align 64

; 32 sharded heaps indexed by stack-pointer Fibonacci hash (24 KiB .bss).
@g_shards = internal global [32 x %struct.MiShard] zeroinitializer, align 64

; 4 per-bucket medium caches (16K, 32K, 64K, 128K), each on its own cache line.
@g_med_buckets = internal global [4 x %struct.MedBucket] zeroinitializer, align 64

; Global purged 64 KiB page pool (MADV_DONTNEED'd / fresh untouched OS-zeroed VA).
@g_pool_lock = internal global [16 x i32] zeroinitializer, align 64
@g_purged_cnt = internal global i32 0, align 64
@g_purged_pages = internal global [64 x ptr] zeroinitializer, align 64

; ============================================================================
; Drepper 3-state futex mutex (0 = unlocked, 1 = locked, 2 = contended)
; ============================================================================

define internal void @lock_acquire_slow(ptr %lock) nounwind noinline {
entry:
  br label %spin_loop
spin_loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %spin_relax ]
  %v = load atomic i32, ptr %lock monotonic, align 4
  %is_free = icmp eq i32 %v, 0
  br i1 %is_free, label %spin_try, label %spin_relax
spin_try:
  %r = cmpxchg weak ptr %lock, i32 0, i32 1 acquire monotonic, align 4
  %ok = extractvalue { i32, i1 } %r, 1
  br i1 %ok, label %done, label %spin_relax
spin_relax:
  call void @lml_cpu_relax()
  %i1 = add i32 %i, 1
  %more = icmp ult i32 %i1, 64
  br i1 %more, label %spin_loop, label %futex_loop
futex_loop:
  %old = atomicrmw xchg ptr %lock, i32 2 acquire, align 4
  %got = icmp eq i32 %old, 0
  br i1 %got, label %done, label %do_wait
do_wait:
  %li = ptrtoint ptr %lock to i64
  ; sys id 26 = futex(lock, FUTEX_WAIT_PRIVATE=128, 2, NULL, NULL, 0)
  %fr = call i64 @lml_linux_syscall6_by_id(i32 26, i64 %li, i64 128, i64 2, i64 0, i64 0, i64 0)
  br label %futex_loop
done:
  ret void
}

define internal void @lock_acquire(ptr %lock) nounwind {
entry:
  %r = cmpxchg ptr %lock, i32 0, i32 1 acquire monotonic, align 4
  %ok = extractvalue { i32, i1 } %r, 1
  br i1 %ok, label %done, label %slow
slow:
  call void @lock_acquire_slow(ptr %lock)
  br label %done
done:
  ret void
}

define internal i1 @lock_try(ptr %lock) nounwind {
entry:
  %r = cmpxchg ptr %lock, i32 0, i32 1 acquire monotonic, align 4
  %ok = extractvalue { i32, i1 } %r, 1
  ret i1 %ok
}

define internal void @lock_wake(ptr %lock) nounwind noinline {
entry:
  %li = ptrtoint ptr %lock to i64
  ; sys id 26 = futex(lock, FUTEX_WAKE_PRIVATE=129, 1, NULL, NULL, 0)
  %fr = call i64 @lml_linux_syscall6_by_id(i32 26, i64 %li, i64 129, i64 1, i64 0, i64 0, i64 0)
  ret void
}

define internal void @lock_release(ptr %lock) nounwind {
entry:
  %old = atomicrmw xchg ptr %lock, i32 0 release, align 4
  %contended = icmp ne i32 %old, 1
  br i1 %contended, label %wake, label %done
wake:
  call void @lock_wake(ptr %lock)
  br label %done
done:
  ret void
}

; ============================================================================
; OS mmap & 64 KiB-aligned page pool with eager MADV_DONTNEED purging
; ============================================================================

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

; Purge physical pages via MADV_DONTNEED and cache VA (never write after madvise).
; Falls back to munmap if madvise fails or the 64-entry VA cache is full.
define internal void @purge_64k_page(ptr %page) nounwind noinline {
entry:
  %pi = ptrtoint ptr %page to i64
  ; sys id 30 = madvise(page, 65536, MADV_DONTNEED=4)
  %mr = call i64 @lml_linux_syscall3_by_id(i32 30, i64 %pi, i64 65536, i64 4)
  %ok_mad = icmp eq i64 %mr, 0
  br i1 %ok_mad, label %try_cache, label %do_unmap
try_cache:
  call void @lock_acquire(ptr @g_pool_lock)
  %cnt = load i32, ptr @g_purged_cnt, align 4
  %has_room = icmp ult i32 %cnt, 64
  br i1 %has_room, label %push_pool, label %pool_full
push_pool:
  %idx64 = zext i32 %cnt to i64
  %slot = getelementptr [64 x ptr], ptr @g_purged_pages, i64 0, i64 %idx64
  store ptr %page, ptr %slot, align 8
  %cnt1 = add i32 %cnt, 1
  store i32 %cnt1, ptr @g_purged_cnt, align 4
  call void @lock_release(ptr @g_pool_lock)
  ret void
pool_full:
  call void @lock_release(ptr @g_pool_lock)
  br label %do_unmap
do_unmap:
  %ur = call i64 @lml_linux_syscall2_by_id(i32 4, i64 %pi, i64 65536)
  ret void
}

; Obtain a 64 KiB-aligned OS-zeroed page from the purged pool or a 320 KiB
; batch mmap trimmed to 4 aligned pages (falling back to 128 KiB single trim).
define internal ptr @alloc_64k_page() nounwind noinline {
entry:
  call void @lock_acquire(ptr @g_pool_lock)
  %cnt = load i32, ptr @g_purged_cnt, align 4
  %has_cached = icmp ugt i32 %cnt, 0
  br i1 %has_cached, label %pop_pool, label %miss_pool
pop_pool:
  %cnt1 = sub i32 %cnt, 1
  store i32 %cnt1, ptr @g_purged_cnt, align 4
  %idx64 = zext i32 %cnt1 to i64
  %slot = getelementptr [64 x ptr], ptr @g_purged_pages, i64 0, i64 %idx64
  %cached = load ptr, ptr %slot, align 8
  call void @lock_release(ptr @g_pool_lock)
  ret ptr %cached
miss_pool:
  call void @lock_release(ptr @g_pool_lock)
  %raw = call ptr @sys_mmap_anon(i64 327680)
  %raw_null = icmp eq ptr %raw, null
  br i1 %raw_null, label %fallback_single, label %trim_batch

trim_batch:
  %ri = ptrtoint ptr %raw to i64
  %rem = and i64 %ri, 65535
  %already = icmp eq i64 %rem, 0
  br i1 %already, label %batch_aligned, label %batch_unaligned
batch_aligned:
  %tail0 = add i64 %ri, 262144
  %u0 = call i64 @lml_linux_syscall2_by_id(i32 4, i64 %tail0, i64 65536)
  br label %stash_extras
batch_unaligned:
  %prefix = sub i64 65536, %rem
  %ai_un = add i64 %ri, %prefix
  %tail1 = add i64 %ai_un, 262144
  %u1 = call i64 @lml_linux_syscall2_by_id(i32 4, i64 %ri, i64 %prefix)
  %u2 = call i64 @lml_linux_syscall2_by_id(i32 4, i64 %tail1, i64 %rem)
  br label %stash_extras

stash_extras:
  %aligned_i = phi i64 [ %ri, %batch_aligned ], [ %ai_un, %batch_unaligned ]
  call void @lock_acquire(ptr @g_pool_lock)
  %c0 = load i32, ptr @g_purged_cnt, align 4
  %avail = sub i32 64, %c0
  %lt3 = icmp ult i32 %avail, 3
  %take = select i1 %lt3, i32 %avail, i32 3
  %any_take = icmp ugt i32 %take, 0
  br i1 %any_take, label %stash_loop, label %stash_unlock
stash_loop:
  %j = phi i32 [ 0, %stash_extras ], [ %j1, %stash_loop ]
  %j64 = zext i32 %j to i64
  %jp1 = add i64 %j64, 1
  %off = shl i64 %jp1, 16
  %pi_e = add i64 %aligned_i, %off
  %pe = inttoptr i64 %pi_e to ptr
  %dst_idx = add i32 %c0, %j
  %dst64 = zext i32 %dst_idx to i64
  %dst_slot = getelementptr [64 x ptr], ptr @g_purged_pages, i64 0, i64 %dst64
  store ptr %pe, ptr %dst_slot, align 8
  %j1 = add i32 %j, 1
  %more_st = icmp ult i32 %j1, %take
  br i1 %more_st, label %stash_loop, label %stash_set_cnt
stash_set_cnt:
  %c_new = add i32 %c0, %take
  store i32 %c_new, ptr @g_purged_cnt, align 4
  br label %stash_unlock
stash_unlock:
  call void @lock_release(ptr @g_pool_lock)
  %has_ovf = icmp ult i32 %take, 3
  br i1 %has_ovf, label %unmap_ovf, label %ret_batch
unmap_ovf:
  %k = phi i32 [ %take, %stash_unlock ], [ %k1, %unmap_ovf ]
  %k64 = zext i32 %k to i64
  %kp1 = add i64 %k64, 1
  %koff = shl i64 %kp1, 16
  %ki_u = add i64 %aligned_i, %koff
  %uk = call i64 @lml_linux_syscall2_by_id(i32 4, i64 %ki_u, i64 65536)
  %k1 = add i32 %k, 1
  %more_ovf = icmp ult i32 %k1, 3
  br i1 %more_ovf, label %unmap_ovf, label %ret_batch
ret_batch:
  %p0 = inttoptr i64 %aligned_i to ptr
  ret ptr %p0

fallback_single:
  %raw2 = call ptr @sys_mmap_anon(i64 131072)
  %r2_null = icmp eq ptr %raw2, null
  br i1 %r2_null, label %ret_null, label %trim_single
trim_single:
  %r2i = ptrtoint ptr %raw2 to i64
  %rem2 = and i64 %r2i, 65535
  %al2 = icmp eq i64 %rem2, 0
  br i1 %al2, label %single_aligned, label %single_unaligned
single_aligned:
  %t20 = add i64 %r2i, 65536
  %u20 = call i64 @lml_linux_syscall2_by_id(i32 4, i64 %t20, i64 65536)
  ret ptr %raw2
single_unaligned:
  %pref2 = sub i64 65536, %rem2
  %a2i = add i64 %r2i, %pref2
  %t21 = add i64 %a2i, 65536
  %u21 = call i64 @lml_linux_syscall2_by_id(i32 4, i64 %r2i, i64 %pref2)
  %u22 = call i64 @lml_linux_syscall2_by_id(i32 4, i64 %t21, i64 %rem2)
  %a2p = inttoptr i64 %a2i to ptr
  ret ptr %a2p
ret_null:
  ret ptr null
}

; ============================================================================
; Branchless O(1) size-class mapping
; ============================================================================

; Map bytes in [1, 8192] to bin index in [0, 27].
; All bin sizes are multiples of 32 bytes with <= 25% internal fragmentation.
define internal i64 @pick_bin(i64 %bytes) nounwind memory(none) {
entry:
  %bm1 = sub i64 %bytes, 1
  %w = lshr i64 %bm1, 5
  %w_nz = or i64 %w, 4
  %lz = call i64 @llvm.ctlz.i64(i64 %w_nz, i1 true)
  %b = sub i64 63, %lz
  %sh = sub i64 %b, 2
  %hi = shl i64 %sh, 2
  %lo = lshr i64 %w, %sh
  %geo = add i64 %hi, %lo
  %is_lin = icmp ult i64 %w, 4
  %bin = select i1 %is_lin, i64 %w, i64 %geo
  ret i64 %bin
}

; Map total_need = bytes + 16 in [8209, 131072] to medium bucket 0..3
; (16 KiB, 32 KiB, 64 KiB, 128 KiB).
define internal i64 @pick_med_bucket(i64 %total_need) nounwind memory(none) {
entry:
  %tm1 = sub i64 %total_need, 1
  %cl = or i64 %tm1, 16383
  %lz = call i64 @llvm.ctlz.i64(i64 %cl, i1 true)
  %mbkt = sub i64 50, %lz
  ret i64 %mbkt
}

; ============================================================================
; Doubly-linked MiPage list & freelist collection helpers (shard lock held)
; ============================================================================

define internal void @list_push(ptr %head_slot, ptr %page) nounwind {
entry:
  %old = load ptr, ptr %head_slot, align 8
  %prev_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 6
  %next_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 7
  store ptr null, ptr %prev_p, align 8
  store ptr %old, ptr %next_p, align 8
  %has_old = icmp ne ptr %old, null
  br i1 %has_old, label %fix_old, label %set_head
fix_old:
  %old_prev = getelementptr %struct.MiPage, ptr %old, i64 0, i32 6
  store ptr %page, ptr %old_prev, align 8
  br label %set_head
set_head:
  store ptr %page, ptr %head_slot, align 8
  ret void
}

define internal void @list_unlink(ptr %head_slot, ptr %page) nounwind {
entry:
  %prev_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 6
  %next_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 7
  %prev = load ptr, ptr %prev_p, align 8
  %next = load ptr, ptr %next_p, align 8
  %has_prev = icmp ne ptr %prev, null
  br i1 %has_prev, label %link_prev, label %link_head
link_prev:
  %pp_next = getelementptr %struct.MiPage, ptr %prev, i64 0, i32 7
  store ptr %next, ptr %pp_next, align 8
  br label %chk_next
link_head:
  store ptr %next, ptr %head_slot, align 8
  br label %chk_next
chk_next:
  %has_next = icmp ne ptr %next, null
  br i1 %has_next, label %link_next, label %clear_self
link_next:
  %nn_prev = getelementptr %struct.MiPage, ptr %next, i64 0, i32 6
  store ptr %prev, ptr %nn_prev, align 8
  br label %clear_self
clear_self:
  store ptr null, ptr %prev_p, align 8
  store ptr null, ptr %next_p, align 8
  ret void
}

define internal void @list_push_full(ptr %head_slot, ptr %tail_slot, ptr %page) nounwind {
entry:
  %old = load ptr, ptr %head_slot, align 8
  %prev_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 6
  %next_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 7
  store ptr null, ptr %prev_p, align 8
  store ptr %old, ptr %next_p, align 8
  %has_old = icmp ne ptr %old, null
  br i1 %has_old, label %fix_old, label %set_tail
fix_old:
  %old_prev = getelementptr %struct.MiPage, ptr %old, i64 0, i32 6
  store ptr %page, ptr %old_prev, align 8
  br label %set_head
set_tail:
  store ptr %page, ptr %tail_slot, align 8
  br label %set_head
set_head:
  store ptr %page, ptr %head_slot, align 8
  ret void
}

define internal void @list_unlink_full(ptr %head_slot, ptr %tail_slot, ptr %page) nounwind {
entry:
  %prev_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 6
  %next_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 7
  %prev = load ptr, ptr %prev_p, align 8
  %next = load ptr, ptr %next_p, align 8
  %has_prev = icmp ne ptr %prev, null
  br i1 %has_prev, label %link_prev, label %link_head
link_prev:
  %pp_next = getelementptr %struct.MiPage, ptr %prev, i64 0, i32 7
  store ptr %next, ptr %pp_next, align 8
  br label %chk_next
link_head:
  store ptr %next, ptr %head_slot, align 8
  br label %chk_next
chk_next:
  %has_next = icmp ne ptr %next, null
  br i1 %has_next, label %link_next, label %link_tail
link_next:
  %nn_prev = getelementptr %struct.MiPage, ptr %next, i64 0, i32 6
  store ptr %prev, ptr %nn_prev, align 8
  br label %clear_self
link_tail:
  store ptr %prev, ptr %tail_slot, align 8
  br label %clear_self
clear_self:
  store ptr null, ptr %prev_p, align 8
  store ptr null, ptr %next_p, align 8
  ret void
}

; Atomically drain page->xthread_free onto page->free and decrement page->used.
; Caller MUST hold shard_lock(page->shard_idx).
define internal i32 @page_drain_xthread(ptr %page) nounwind {
entry:
  %xf_ptr = getelementptr %struct.MiPage, ptr %page, i64 0, i32 15
  %peek = load atomic i64, ptr %xf_ptr monotonic, align 8
  %peek_p = and i64 %peek, -32
  %has_xf = icmp ne i64 %peek_p, 0
  br i1 %has_xf, label %do_xchg, label %chk_stale_bias
chk_stale_bias:
  ; Clear stale (0 | cnt) bias so 32-block remote batching is never permanently disabled.
  %has_bias = icmp ne i64 %peek, 0
  br i1 %has_bias, label %clear_bias, label %ret_zero
clear_bias:
  %clr = cmpxchg weak ptr %xf_ptr, i64 %peek, i64 0 monotonic monotonic, align 8
  br label %ret_zero
do_xchg:
  %w = atomicrmw xchg ptr %xf_ptr, i64 0 acq_rel, align 8
  %head_i = and i64 %w, -32
  %head = inttoptr i64 %head_i to ptr
  %is_null = icmp eq ptr %head, null
  br i1 %is_null, label %ret_zero, label %walk_tail
walk_tail:
  %cur = phi ptr [ %head, %do_xchg ], [ %nxt, %walk_tail ]
  %cnt = phi i32 [ 1, %do_xchg ], [ %cnt1, %walk_tail ]
  %nxt = load ptr, ptr %cur, align 8
  %at_tail = icmp eq ptr %nxt, null
  %cnt1 = add i32 %cnt, 1
  br i1 %at_tail, label %splice, label %walk_tail
splice:
  %old_free = load ptr, ptr %page, align 8
  store ptr %old_free, ptr %cur, align 8
  store ptr %head, ptr %page, align 8
  %used_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 4
  %u0 = load i32, ptr %used_p, align 4
  %u1 = sub i32 %u0, %cnt
  store i32 %u1, ptr %used_p, align 4
  ret i32 %cnt
ret_zero:
  ret i32 0
}

; Collect page->local_free (O(1) swap when page->free is empty) and xthread_free.
; Caller MUST hold shard_lock(page->shard_idx).
define internal void @page_collect(ptr %page) nounwind {
entry:
  %lf_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 1
  %lf = load ptr, ptr %lf_p, align 8
  %has_lf = icmp ne ptr %lf, null
  br i1 %has_lf, label %move_lf, label %drain_xf
move_lf:
  store ptr null, ptr %lf_p, align 8
  %cur_f = load ptr, ptr %page, align 8
  %f_empty = icmp eq ptr %cur_f, null
  br i1 %f_empty, label %swap_lf, label %splice_lf
swap_lf:
  store ptr %lf, ptr %page, align 8
  br label %drain_xf
splice_lf:
  %it = phi ptr [ %lf, %move_lf ], [ %it_n, %splice_lf ]
  %it_n = load ptr, ptr %it, align 8
  %tail = icmp eq ptr %it_n, null
  br i1 %tail, label %splice_lf_done, label %splice_lf
splice_lf_done:
  store ptr %cur_f, ptr %it, align 8
  store ptr %lf, ptr %page, align 8
  br label %drain_xf
drain_xf:
  %dc = call i32 @page_drain_xthread(ptr %page)
  ret void
}

; Bias xthread_free low 5-bit trigger counter when 0 < used < min(32, cap) so that
; freeing the final live block remotely reliably triggers O(1) page reclamation
; without over-triggering %hit_small on small-capacity bins (19..27).
; Caller MUST hold shard_lock(page->shard_idx). Returns updated page->used.
define internal i32 @page_seed_bias(ptr %page, i32 %used_in) nounwind {
entry:
  %xf_ptr = getelementptr %struct.MiPage, ptr %page, i64 0, i32 15
  %used_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 4
  %cap_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 10
  %cap = load i32, ptr %cap_p, align 4
  %cap_lt32 = icmp slt i32 %cap, 32
  %target = select i1 %cap_lt32, i32 %cap, i32 32
  br label %outer
outer:
  %used = phi i32 [ %used_in, %entry ], [ %u_after, %re_drain ]
  %in_lo = icmp sgt i32 %used, 0
  %in_hi = icmp slt i32 %used, %target
  %need = and i1 %in_lo, %in_hi
  br i1 %need, label %prep, label %done
prep:
  %bias32 = sub i32 %target, %used
  %bias = zext i32 %bias32 to i64
  %w0 = load atomic i64, ptr %xf_ptr monotonic, align 8
  br label %cas_loop
cas_loop:
  %w = phi i64 [ %w0, %prep ], [ %fail_w, %cas_try ]
  %w_ptr = and i64 %w, -32
  %has_ptr = icmp ne i64 %w_ptr, 0
  ; Caller holds shard_lock: always drain any queued remote frees before seeding bias
  ; so a contended xf_cas reset (cnt=0) cannot strand a 0-live page.
  br i1 %has_ptr, label %re_drain, label %chk_same
chk_same:
  %already = icmp eq i64 %w, %bias
  br i1 %already, label %done, label %cas_try
cas_try:
  %r = cmpxchg weak ptr %xf_ptr, i64 %w, i64 %bias monotonic monotonic, align 8
  %fail_w = extractvalue { i64, i1 } %r, 0
  %ok = extractvalue { i64, i1 } %r, 1
  br i1 %ok, label %done, label %cas_loop
re_drain:
  %dc = call i32 @page_drain_xthread(ptr %page)
  %u_after = load i32, ptr %used_p, align 4
  br label %outer
done:
  ret i32 %used
}

; ============================================================================
; Small allocation slow path (called with shard lock held; releases it)
; ============================================================================

define internal ptr @alloc_small_slow(ptr %shard, i64 %shard_idx, i64 %bin, i64 %bytes, i1 %want_zero) nounwind noinline {
entry:
  %pages_slot = getelementptr %struct.MiShard, ptr %shard, i64 0, i32 2, i64 %bin
  %full_slot = getelementptr %struct.MiShard, ptr %shard, i64 0, i32 3, i64 %bin
  %full_tail_slot = getelementptr %struct.MiShard, ptr %shard, i64 0, i32 4, i64 %bin
  %p0 = load ptr, ptr %pages_slot, align 8
  br label %scan_pages

scan_pages:
  %cur = phi ptr [ %p0, %entry ], [ %nxt, %move_to_full ]
  %has_cur = icmp ne ptr %cur, null
  br i1 %has_cur, label %check_page, label %start_full

check_page:
  %nxt_p = getelementptr %struct.MiPage, ptr %cur, i64 0, i32 7
  %nxt = load ptr, ptr %nxt_p, align 8
  call void @page_collect(ptr %cur)
  %f_blk = load ptr, ptr %cur, align 8
  %has_f = icmp ne ptr %f_blk, null
  br i1 %has_f, label %take_from_page_free, label %check_page_bump

check_page_bump:
  %bp_p = getelementptr %struct.MiPage, ptr %cur, i64 0, i32 2
  %be_p = getelementptr %struct.MiPage, ptr %cur, i64 0, i32 3
  %bp = load ptr, ptr %bp_p, align 8
  %be = load ptr, ptr %be_p, align 8
  %has_b = icmp ult ptr %bp, %be
  br i1 %has_b, label %take_from_page_bump, label %move_to_full

move_to_full:
  call void @list_unlink(ptr %pages_slot, ptr %cur)
  %inf_p = getelementptr %struct.MiPage, ptr %cur, i64 0, i32 5
  store i32 1, ptr %inf_p, align 4
  call void @list_push_full(ptr %full_slot, ptr %full_tail_slot, ptr %cur)
  br label %scan_pages

take_from_page_free:
  ; Promote page to head of pages[bin] if not already head.
  %cur_prev_p = getelementptr %struct.MiPage, ptr %cur, i64 0, i32 6
  %cur_prev = load ptr, ptr %cur_prev_p, align 8
  %not_head = icmp ne ptr %cur_prev, null
  br i1 %not_head, label %promote_free, label %pop_found_free
promote_free:
  call void @list_unlink(ptr %pages_slot, ptr %cur)
  call void @list_push(ptr %pages_slot, ptr %cur)
  br label %pop_found_free
pop_found_free:
  %f_nxt = load ptr, ptr %f_blk, align 8
  store ptr %f_nxt, ptr %cur, align 8
  %u_pf = getelementptr %struct.MiPage, ptr %cur, i64 0, i32 4
  %uf0 = load i32, ptr %u_pf, align 4
  %uf1 = add i32 %uf0, 1
  store i32 %uf1, ptr %u_pf, align 4
  call void @lock_release(ptr %shard)
  br i1 %want_zero, label %zero_found, label %ret_found
zero_found:
  %zf = call ptr @memset(ptr %f_blk, i32 0, i64 %bytes)
  br label %ret_found
ret_found:
  ret ptr %f_blk

take_from_page_bump:
  %cur_prev_pb = getelementptr %struct.MiPage, ptr %cur, i64 0, i32 6
  %cur_prev_b = load ptr, ptr %cur_prev_pb, align 8
  %not_head_b = icmp ne ptr %cur_prev_b, null
  br i1 %not_head_b, label %promote_bump, label %pop_found_bump
promote_bump:
  call void @list_unlink(ptr %pages_slot, ptr %cur)
  call void @list_push(ptr %pages_slot, ptr %cur)
  br label %pop_found_bump
pop_found_bump:
  %bsz_pb = getelementptr %struct.MiPage, ptr %cur, i64 0, i32 9
  %bsz_b = load i64, ptr %bsz_pb, align 8
  %bp_n = getelementptr i8, ptr %bp, i64 %bsz_b
  store ptr %bp_n, ptr %bp_p, align 8
  %u_pb = getelementptr %struct.MiPage, ptr %cur, i64 0, i32 4
  %ub0 = load i32, ptr %u_pb, align 4
  %ub1 = add i32 %ub0, 1
  store i32 %ub1, ptr %u_pb, align 4
  call void @lock_release(ptr %shard)
  ; Virgin bump memory is guaranteed OS-zeroed.
  ret ptr %bp

start_full:
  %f0 = load ptr, ptr %full_slot, align 8
  br label %sweep_full

sweep_full:
  %fcur = phi ptr [ %f0, %start_full ], [ %fnxt, %sweep_next ]
  %flast = phi ptr [ null, %start_full ], [ %fcur, %sweep_next ]
  %sc = phi i32 [ 0, %start_full ], [ %sc1, %sweep_next ]
  %has_fc = icmp ne ptr %fcur, null
  %under_lim = icmp ult i32 %sc, 16
  %keep_sw = and i1 %has_fc, %under_lim
  br i1 %keep_sw, label %check_full_page, label %sweep_done

check_full_page:
  %fnxt_p = getelementptr %struct.MiPage, ptr %fcur, i64 0, i32 7
  %fnxt = load ptr, ptr %fnxt_p, align 8
  call void @page_collect(ptr %fcur)
  %ff_blk = load ptr, ptr %fcur, align 8
  %got_ff = icmp ne ptr %ff_blk, null
  br i1 %got_ff, label %revive_full, label %sweep_next

sweep_next:
  %sc1 = add i32 %sc, 1
  br label %sweep_full

sweep_done:
  ; If full[bin] has pages past depth 16, rotate the scanned prefix [f0..flast]
  ; to the back in O(1) using full_tail[bin] so deeper full pages are visited
  ; round-robin without walking the full list under shard_lock.
  br i1 %has_fc, label %rot_splice, label %alloc_new_page

rot_splice:
  %rt_tail = load ptr, ptr %full_tail_slot, align 8
  %rt_np = getelementptr %struct.MiPage, ptr %rt_tail, i64 0, i32 7
  %fcur_pp = getelementptr %struct.MiPage, ptr %fcur, i64 0, i32 6
  %f0_pp = getelementptr %struct.MiPage, ptr %f0, i64 0, i32 6
  %flast_np = getelementptr %struct.MiPage, ptr %flast, i64 0, i32 7
  store ptr %fcur, ptr %full_slot, align 8
  store ptr null, ptr %fcur_pp, align 8
  store ptr %f0, ptr %rt_np, align 8
  store ptr %rt_tail, ptr %f0_pp, align 8
  store ptr null, ptr %flast_np, align 8
  store ptr %flast, ptr %full_tail_slot, align 8
  br label %alloc_new_page

revive_full:
  call void @list_unlink_full(ptr %full_slot, ptr %full_tail_slot, ptr %fcur)
  %finf_p = getelementptr %struct.MiPage, ptr %fcur, i64 0, i32 5
  store i32 0, ptr %finf_p, align 4
  call void @list_push(ptr %pages_slot, ptr %fcur)
  %ff_nxt = load ptr, ptr %ff_blk, align 8
  store ptr %ff_nxt, ptr %fcur, align 8
  %fu_p = getelementptr %struct.MiPage, ptr %fcur, i64 0, i32 4
  %fu0 = load i32, ptr %fu_p, align 4
  %fu1 = add i32 %fu0, 1
  store i32 %fu1, ptr %fu_p, align 4
  call void @lock_release(ptr %shard)
  br i1 %want_zero, label %zero_revived, label %ret_revived
zero_revived:
  %zr = call ptr @memset(ptr %ff_blk, i32 0, i64 %bytes)
  br label %ret_revived
ret_revived:
  ret ptr %ff_blk

alloc_new_page:
  ; Release shard lock before mmap/pool acquisition.
  call void @lock_release(ptr %shard)
  %np = call ptr @alloc_64k_page()
  %np_null = icmp eq ptr %np, null
  br i1 %np_null, label %ret_null, label %init_new_page

init_new_page:
  %bsz_slot = getelementptr [28 x i64], ptr @g_bin_sizes, i64 0, i64 %bin
  %cap_slot = getelementptr [28 x i32], ptr @g_bin_caps, i64 0, i64 %bin
  %bsz = load i64, ptr %bsz_slot, align 8
  %cap = load i32, ptr %cap_slot, align 4
  %cap64 = zext i32 %cap to i64
  %span = mul i64 %cap64, %bsz
  %first_blk = getelementptr i8, ptr %np, i64 192
  %second_blk = getelementptr i8, ptr %first_blk, i64 %bsz
  %bend_new = getelementptr i8, ptr %first_blk, i64 %span
  ; Initialize CL0 (free/local_free/in_full/prev/next/xthread_free are OS-zeroed).
  %np_bump = getelementptr %struct.MiPage, ptr %np, i64 0, i32 2
  %np_bend = getelementptr %struct.MiPage, ptr %np, i64 0, i32 3
  %np_used = getelementptr %struct.MiPage, ptr %np, i64 0, i32 4
  store ptr %second_blk, ptr %np_bump, align 8
  store ptr %bend_new, ptr %np_bend, align 8
  store i32 1, ptr %np_used, align 4
  ; Initialize immutable CL1 metadata before publishing page.
  %np_bsz = getelementptr %struct.MiPage, ptr %np, i64 0, i32 9
  %np_cap = getelementptr %struct.MiPage, ptr %np, i64 0, i32 10
  %np_sh = getelementptr %struct.MiPage, ptr %np, i64 0, i32 11
  %np_bin = getelementptr %struct.MiPage, ptr %np, i64 0, i32 12
  %sh32 = trunc i64 %shard_idx to i32
  %bin32 = trunc i64 %bin to i32
  store i64 %bsz, ptr %np_bsz, align 8
  store i32 %cap, ptr %np_cap, align 4
  store i32 %sh32, ptr %np_sh, align 4
  store i32 %bin32, ptr %np_bin, align 4
  ; Link new page into shard->pages[bin].
  call void @lock_acquire(ptr %shard)
  call void @list_push(ptr %pages_slot, ptr %np)
  call void @lock_release(ptr %shard)
  ; First carved block is virgin OS-zeroed memory.
  ret ptr %first_blk

ret_null:
  ret ptr null
}

; ============================================================================
; Remote-free O(1) locked reclaim (called with owner shard lock held; releases it)
; ============================================================================

define internal void @remote_reclaim_locked(ptr %shard, ptr %page, ptr %p, i32 %bin) nounwind noinline {
entry:
  ; Prepend block p directly onto page->free so owner fast path hits immediately.
  %old_f = load ptr, ptr %page, align 8
  store ptr %old_f, ptr %p, align 8
  store ptr %p, ptr %page, align 8
  %used_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 4
  %u0 = load i32, ptr %used_p, align 4
  %u1 = sub i32 %u0, 1
  store i32 %u1, ptr %used_p, align 4
  %dc = call i32 @page_drain_xthread(ptr %page)
  %u2 = load i32, ptr %used_p, align 4
  %low_rem = icmp sgt i32 %u2, 0
  %lt32 = icmp slt i32 %u2, 32
  %do_bias = and i1 %low_rem, %lt32
  br i1 %do_bias, label %seed_bias, label %check_empty
seed_bias:
  %u3 = call i32 @page_seed_bias(ptr %page, i32 %u2)
  br label %check_empty
check_empty:
  %u_fin = phi i32 [ %u2, %entry ], [ %u3, %seed_bias ]
  %bin64 = zext i32 %bin to i64
  %pages_slot = getelementptr %struct.MiShard, ptr %shard, i64 0, i32 2, i64 %bin64
  %full_slot = getelementptr %struct.MiShard, ptr %shard, i64 0, i32 3, i64 %bin64
  %full_tail_slot = getelementptr %struct.MiShard, ptr %shard, i64 0, i32 4, i64 %bin64
  %inf_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 5
  %inf = load i32, ptr %inf_p, align 4
  %is_empty = icmp eq i32 %u_fin, 0
  br i1 %is_empty, label %handle_empty, label %handle_nonempty
handle_empty:
  %not_full = icmp eq i32 %inf, 0
  %prev_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 6
  %next_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 7
  %pv = load ptr, ptr %prev_p, align 8
  %nx = load ptr, ptr %next_p, align 8
  %no_prev = icmp eq ptr %pv, null
  %no_next = icmp eq ptr %nx, null
  %no_sibs = and i1 %no_prev, %no_next
  %keep_warm = and i1 %not_full, %no_sibs
  br i1 %keep_warm, label %unlock_done, label %unlink_purge
unlink_purge:
  br i1 %not_full, label %unlink_pages_purge, label %unlink_full_purge
unlink_pages_purge:
  call void @list_unlink(ptr %pages_slot, ptr %page)
  br label %do_remote_purge
unlink_full_purge:
  call void @list_unlink_full(ptr %full_slot, ptr %full_tail_slot, ptr %page)
  br label %do_remote_purge
do_remote_purge:
  call void @lock_release(ptr %shard)
  call void @purge_64k_page(ptr %page)
  ret void
handle_nonempty:
  %was_full = icmp ne i32 %inf, 0
  br i1 %was_full, label %move_active, label %unlock_done
move_active:
  call void @list_unlink_full(ptr %full_slot, ptr %full_tail_slot, ptr %page)
  store i32 0, ptr %inf_p, align 4
  call void @list_push(ptr %pages_slot, ptr %page)
  br label %unlock_done
unlock_done:
  call void @lock_release(ptr %shard)
  ret void
}

; ============================================================================
; Core Allocation / Free / Realloc Entrypoints
; ============================================================================

define internal ptr @lml_alloc_impl(i64 %bytes_in, i1 %want_zero) nounwind {
entry:
  %sp_slot = alloca i8, align 1
  %is_z = icmp eq i64 %bytes_in, 0
  %bytes = select i1 %is_z, i64 1, i64 %bytes_in
  %is_small = icmp ule i64 %bytes, 8192
  br i1 %is_small, label %alloc_small, label %chk_med

alloc_small:
  %bin = call i64 @pick_bin(i64 %bytes)
  %sp_a = ptrtoaddr ptr %sp_slot to i64
  %sp_s = lshr i64 %sp_a, 20
  %sp_h = mul i64 %sp_s, -7046029254386353131 ; 0x9e3779b97f4a7c15
  %shard_idx = lshr i64 %sp_h, 59
  %shard = getelementptr [32 x %struct.MiShard], ptr @g_shards, i64 0, i64 %shard_idx
  call void @lock_acquire(ptr %shard)
  %head_slot = getelementptr %struct.MiShard, ptr %shard, i64 0, i32 2, i64 %bin
  %page = load ptr, ptr %head_slot, align 8
  %has_page = icmp ne ptr %page, null
  br i1 %has_page, label %try_free, label %small_slow

try_free:
  %blk = load ptr, ptr %page, align 8
  %has_free = icmp ne ptr %blk, null
  br i1 %has_free, label %pop_free, label %try_bump

pop_free:
  %nxt = load ptr, ptr %blk, align 8
  store ptr %nxt, ptr %page, align 8
  %used_pf = getelementptr %struct.MiPage, ptr %page, i64 0, i32 4
  %uf0 = load i32, ptr %used_pf, align 4
  %uf1 = add i32 %uf0, 1
  store i32 %uf1, ptr %used_pf, align 4
  call void @lock_release(ptr %shard)
  br i1 %want_zero, label %zero_small, label %ret_small
zero_small:
  %zs = call ptr @memset(ptr %blk, i32 0, i64 %bytes)
  br label %ret_small
ret_small:
  ret ptr %blk

try_bump:
  %bump_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 2
  %bend_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 3
  %bump = load ptr, ptr %bump_p, align 8
  %bend = load ptr, ptr %bend_p, align 8
  %can_bump = icmp ult ptr %bump, %bend
  br i1 %can_bump, label %do_bump, label %small_slow

do_bump:
  %bsz_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 9
  %bsz = load i64, ptr %bsz_p, align 8
  %bump_n = getelementptr i8, ptr %bump, i64 %bsz
  store ptr %bump_n, ptr %bump_p, align 8
  %used_pb = getelementptr %struct.MiPage, ptr %page, i64 0, i32 4
  %ub0 = load i32, ptr %used_pb, align 4
  %ub1 = add i32 %ub0, 1
  store i32 %ub1, ptr %used_pb, align 4
  call void @lock_release(ptr %shard)
  ; Bump cursor points strictly to virgin OS-zeroed memory; no memset needed.
  ret ptr %bump

small_slow:
  %sp_res = call ptr @alloc_small_slow(ptr %shard, i64 %shard_idx, i64 %bin, i64 %bytes, i1 %want_zero)
  ret ptr %sp_res

chk_med:
  ; Medium cache covers usable payloads 8193..131056 B (16, 32, 64, 128 KiB total).
  %is_med = icmp ule i64 %bytes, 131056
  br i1 %is_med, label %alloc_med, label %alloc_large

alloc_med:
  %med_need = add nuw i64 %bytes, 16
  %mbkt = call i64 @pick_med_bucket(i64 %med_need)
  %med_total = shl i64 16384, %mbkt
  %mb = getelementptr [4 x %struct.MedBucket], ptr @g_med_buckets, i64 0, i64 %mbkt
  call void @lock_acquire(ptr %mb)
  %mhp = getelementptr %struct.MedBucket, ptr %mb, i64 0, i32 2
  %mnode = load ptr, ptr %mhp, align 8
  %has_med = icmp ne ptr %mnode, null
  br i1 %has_med, label %pop_med, label %miss_med

pop_med:
  %mnxt = load ptr, ptr %mnode, align 8
  store ptr %mnxt, ptr %mhp, align 8
  %mcp = getelementptr %struct.MedBucket, ptr %mb, i64 0, i32 1
  %mc = load i32, ptr %mcp, align 4
  %mc1 = sub i32 %mc, 1
  store i32 %mc1, ptr %mcp, align 4
  call void @lock_release(ptr %mb)
  br i1 %want_zero, label %zero_med, label %ret_med
zero_med:
  %zm = call ptr @memset(ptr %mnode, i32 0, i64 %bytes)
  br label %ret_med
ret_med:
  ret ptr %mnode

miss_med:
  call void @lock_release(ptr %mb)
  %mhdr = call ptr @sys_mmap_anon(i64 %med_total)
  %null_mh = icmp eq ptr %mhdr, null
  br i1 %null_mh, label %ret_null, label %init_med
init_med:
  ; Fresh OS-zeroed pages; returned pointer is mmap_base + 16 ((p & 31) == 16).
  store i64 %med_total, ptr %mhdr, align 8
  %mtagp = getelementptr i8, ptr %mhdr, i64 8
  %mtag = add nuw i64 %mbkt, 8
  store i64 %mtag, ptr %mtagp, align 8
  %mpay = getelementptr i8, ptr %mhdr, i64 16
  ret ptr %mpay

alloc_large:
  %ovf_a = icmp ugt i64 %bytes, -4112
  br i1 %ovf_a, label %ret_null, label %do_large
do_large:
  ; Page-align (bytes + 16) to 4096; fresh anonymous mmap pages are OS-zeroed.
  %raw = add i64 %bytes, 4111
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
  %sp_slot = alloca i8, align 1
  %is_null = icmp eq ptr %p, null
  br i1 %is_null, label %done, label %dispatch

dispatch:
  %pi = ptrtoint ptr %p to i64
  %low5 = and i64 %pi, 31
  %is_small = icmp eq i64 %low5, 0
  br i1 %is_small, label %free_small, label %free_hdr

free_small:
  %page_i = and i64 %pi, -65536
  %page = inttoptr i64 %page_i to ptr
  ; Read immutable CL1 metadata while p is still live (page cannot be purged).
  %cap_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 10
  %own_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 11
  %bin_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 12
  %cap = load i32, ptr %cap_p, align 4
  %owner = load i32, ptr %own_p, align 4
  %bin = load i32, ptr %bin_p, align 4
  %sp_a = ptrtoaddr ptr %sp_slot to i64
  %sp_s = lshr i64 %sp_a, 20
  %sp_h = mul i64 %sp_s, -7046029254386353131 ; 0x9e3779b97f4a7c15
  %my_sh64 = lshr i64 %sp_h, 59
  %my_sh = trunc i64 %my_sh64 to i32
  %is_local = icmp eq i32 %owner, %my_sh
  br i1 %is_local, label %free_local, label %free_remote

free_local:
  %own64 = zext i32 %owner to i64
  %bin64 = zext i32 %bin to i64
  %shard = getelementptr [32 x %struct.MiShard], ptr @g_shards, i64 0, i64 %own64
  call void @lock_acquire(ptr %shard)
  %lf_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 1
  %old_lf = load ptr, ptr %lf_p, align 8
  store ptr %old_lf, ptr %p, align 8
  store ptr %p, ptr %lf_p, align 8
  %used_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 4
  %u0 = load i32, ptr %used_p, align 4
  %u1 = sub i32 %u0, 1
  store i32 %u1, ptr %used_p, align 4
  %is_empty = icmp eq i32 %u1, 0
  br i1 %is_empty, label %local_empty, label %local_chk_full

local_chk_full:
  %inf_pf = getelementptr %struct.MiPage, ptr %page, i64 0, i32 5
  %inf_f = load i32, ptr %inf_pf, align 4
  %was_full = icmp ne i32 %inf_f, 0
  br i1 %was_full, label %local_unfull, label %local_chk_bias

local_unfull:
  %pages_sl2 = getelementptr %struct.MiShard, ptr %shard, i64 0, i32 2, i64 %bin64
  %full_sl2 = getelementptr %struct.MiShard, ptr %shard, i64 0, i32 3, i64 %bin64
  %full_tail_sl2 = getelementptr %struct.MiShard, ptr %shard, i64 0, i32 4, i64 %bin64
  call void @list_unlink_full(ptr %full_sl2, ptr %full_tail_sl2, ptr %page)
  store i32 0, ptr %inf_pf, align 4
  ; Move local_free to free if free is empty so the next fast-path alloc hits immediately.
  %cur_fr = load ptr, ptr %page, align 8
  %fr_null = icmp eq ptr %cur_fr, null
  br i1 %fr_null, label %unfull_swap, label %unfull_push
unfull_swap:
  %cur_lf = load ptr, ptr %lf_p, align 8
  store ptr %cur_lf, ptr %page, align 8
  store ptr null, ptr %lf_p, align 8
  br label %unfull_push
unfull_push:
  call void @list_push(ptr %pages_sl2, ptr %page)
  br label %local_chk_bias

local_chk_bias:
  ; If remaining used count is in 1..31, seed xthread_free bias (and drain any queued
  ; remote frees) so freeing the remaining blocks remotely reliably reclaims this page.
  %u_small = icmp slt i32 %u1, 32
  br i1 %u_small, label %local_seed_bias, label %local_unlock

local_seed_bias:
  %u_fin = call i32 @page_seed_bias(ptr %page, i32 %u1)
  %now_empty = icmp eq i32 %u_fin, 0
  br i1 %now_empty, label %local_empty, label %local_unlock

local_empty:
  %inf_pe = getelementptr %struct.MiPage, ptr %page, i64 0, i32 5
  %inf_e = load i32, ptr %inf_pe, align 4
  %prev_pe = getelementptr %struct.MiPage, ptr %page, i64 0, i32 6
  %next_pe = getelementptr %struct.MiPage, ptr %page, i64 0, i32 7
  %pv_e = load ptr, ptr %prev_pe, align 8
  %nx_e = load ptr, ptr %next_pe, align 8
  %not_full = icmp eq i32 %inf_e, 0
  %no_prev = icmp eq ptr %pv_e, null
  %no_next = icmp eq ptr %nx_e, null
  %no_sibs = and i1 %no_prev, %no_next
  %keep_warm = and i1 %not_full, %no_sibs
  br i1 %keep_warm, label %local_unlock, label %local_purge

local_purge:
  %pages_sl = getelementptr %struct.MiShard, ptr %shard, i64 0, i32 2, i64 %bin64
  %full_sl = getelementptr %struct.MiShard, ptr %shard, i64 0, i32 3, i64 %bin64
  %full_tail_sl = getelementptr %struct.MiShard, ptr %shard, i64 0, i32 4, i64 %bin64
  br i1 %not_full, label %local_purge_pages, label %local_purge_full
local_purge_pages:
  call void @list_unlink(ptr %pages_sl, ptr %page)
  br label %do_local_purge
local_purge_full:
  call void @list_unlink_full(ptr %full_sl, ptr %full_tail_sl, ptr %page)
  br label %do_local_purge
do_local_purge:
  call void @lock_release(ptr %shard)
  call void @purge_64k_page(ptr %page)
  ret void

local_unlock:
  call void @lock_release(ptr %shard)
  ret void

free_remote:
  %xf_ptr = getelementptr %struct.MiPage, ptr %page, i64 0, i32 15
  %cap64 = sext i32 %cap to i64
  %cap_lt32 = icmp slt i32 %cap, 32
  %cur_w0 = load atomic i64, ptr %xf_ptr monotonic, align 8
  br label %xf_check

xf_check:
  %cur_w = phi i64 [ %cur_w0, %free_remote ], [ %fail_w, %xf_cas ]
  %tried = phi i1 [ false, %free_remote ], [ %tried_next, %xf_cas ]
  %old_cnt = and i64 %cur_w, 31
  %next_cnt = add i64 %old_cnt, 1
  %hit_32 = icmp eq i64 %old_cnt, 31
  %hit_cap = icmp uge i64 %next_cnt, %cap64
  %hit_small = and i1 %cap_lt32, %hit_cap
  %trigger = or i1 %hit_32, %hit_small
  %not_tried = xor i1 %tried, true
  %do_try = and i1 %trigger, %not_tried
  br i1 %do_try, label %xf_try_lock, label %xf_cas

xf_try_lock:
  ; Safe: p is still live (not yet pushed to xthread_free), so page cannot be freed.
  %r_own64 = zext i32 %owner to i64
  %r_shard = getelementptr [32 x %struct.MiShard], ptr @g_shards, i64 0, i64 %r_own64
  %got_lock = call i1 @lock_try(ptr %r_shard)
  br i1 %got_lock, label %xf_locked, label %xf_cas

xf_locked:
  call void @remote_reclaim_locked(ptr %r_shard, ptr %page, ptr %p, i32 %bin)
  ret void

xf_cas:
  %tried_next = phi i1 [ %tried, %xf_check ], [ true, %xf_try_lock ]
  %new_cnt = select i1 %trigger, i64 0, i64 %next_cnt
  %old_p_i = and i64 %cur_w, -32
  %old_p = inttoptr i64 %old_p_i to ptr
  store ptr %old_p, ptr %p, align 8
  %new_w = or i64 %pi, %new_cnt
  %res = cmpxchg weak ptr %xf_ptr, i64 %cur_w, i64 %new_w acq_rel monotonic, align 8
  %fail_w = extractvalue { i64, i1 } %res, 0
  %ok = extractvalue { i64, i1 } %res, 1
  ; Never touch %page after %ok succeeds.
  br i1 %ok, label %done, label %xf_check

free_hdr:
  %hdr = getelementptr i8, ptr %p, i64 -16
  %h_cap = load i64, ptr %hdr, align 8
  %tp = getelementptr i8, ptr %hdr, i64 8
  %tag = load i64, ptr %tp, align 8
  %med_idx = sub i64 %tag, 8
  %is_med = icmp ult i64 %med_idx, 4
  br i1 %is_med, label %free_med, label %free_large

free_med:
  ; Cache up to 16 blocks for 16..64 KiB buckets and 8 blocks for 128 KiB bucket.
  %is_128k = icmp eq i64 %med_idx, 3
  %max_c = select i1 %is_128k, i32 8, i32 16
  %mb = getelementptr [4 x %struct.MedBucket], ptr @g_med_buckets, i64 0, i64 %med_idx
  call void @lock_acquire(ptr %mb)
  %mcp = getelementptr %struct.MedBucket, ptr %mb, i64 0, i32 1
  %mc = load i32, ptr %mcp, align 4
  %has_room = icmp slt i32 %mc, %max_c
  br i1 %has_room, label %cache_med, label %unmap_med

cache_med:
  %mhp = getelementptr %struct.MedBucket, ptr %mb, i64 0, i32 2
  %old_mh = load ptr, ptr %mhp, align 8
  store ptr %old_mh, ptr %p, align 8
  store ptr %p, ptr %mhp, align 8
  %mc1 = add i32 %mc, 1
  store i32 %mc1, ptr %mcp, align 4
  call void @lock_release(ptr %mb)
  ret void

unmap_med:
  call void @lock_release(ptr %mb)
  br label %free_large

free_large:
  %hi = ptrtoint ptr %hdr to i64
  %ur = call i64 @lml_linux_syscall2_by_id(i32 4, i64 %hi, i64 %h_cap) ; munmap
  ret void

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
  %oi = ptrtoint ptr %old to i64
  %low5 = and i64 %oi, 31
  %is_small = icmp eq i64 %low5, 0
  br i1 %is_small, label %small_path, label %mmap_path

small_path:
  %page_i = and i64 %oi, -65536
  %page = inttoptr i64 %page_i to ptr
  %bsz_p = getelementptr %struct.MiPage, ptr %page, i64 0, i32 9
  %bsz = load i64, ptr %bsz_p, align 8
  %fits_same = icmp ule i64 %bytes, %bsz
  br i1 %fits_same, label %ret_old, label %alloc_copy

alloc_copy:
  ; Preserve the old payload. The newly grown tail is uninitialized.
  %np = call ptr @lml_alloc(i64 %bytes)
  %np_null = icmp eq ptr %np, null
  br i1 %np_null, label %ret_null, label %do_copy
do_copy:
  %cm = call ptr @memcpy(ptr %np, ptr %old, i64 %bsz)
  call void @lml_free(ptr %old)
  ret ptr %np

mmap_path:
  %hdr = getelementptr i8, ptr %old, i64 -16
  %h0 = load i64, ptr %hdr, align 8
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
  %ntot_m = shl i64 16384, %mbkt_n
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

; API: Fill len bytes with OS cryptographic randomness. Return 1 on success or 0 on invalid arguments or OS CSPRNG failure.
define dso_local i32 @lml_os_random_bytes(ptr captures(address_is_null) %buf, i64 %len) nounwind {
entry:
  %neg = icmp slt i64 %len, 0
  br i1 %neg, label %fail, label %chk_zero
chk_zero:
  %zero = icmp eq i64 %len, 0
  br i1 %zero, label %ok, label %chk_buf
chk_buf:
  %is_null = icmp eq ptr %buf, null
  br i1 %is_null, label %fail, label %loop
loop:
  %off = phi i64 [ 0, %chk_buf ], [ %off_next, %step ]
  %p = getelementptr i8, ptr %buf, i64 %off
  %rem = sub i64 %len, %off
  %n = call i64 @lml_linux_sys_getrandom(ptr %p, i64 %rem, i64 0)
  %pos = icmp sgt i64 %n, 0
  br i1 %pos, label %adv, label %chk_eintr
chk_eintr:
  %eintr = icmp eq i64 %n, -4
  br i1 %eintr, label %step, label %fail
adv:
  %off_adv = add i64 %off, %n
  %done = icmp uge i64 %off_adv, %len
  br i1 %done, label %ok, label %step
step:
  %off_next = phi i64 [ %off, %chk_eintr ], [ %off_adv, %adv ]
  br label %loop
ok:
  ret i32 1
fail:
  ret i32 0
}
