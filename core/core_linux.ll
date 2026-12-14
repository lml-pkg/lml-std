; lml/core (Linux backend, arch-independent) -- Thread-safe slab + mmap
; heap allocator, stdout/stderr, exit_group, startup argv/envp storage, and
; UTF-16 case folding. Uses @lml_sys1..6 from core_linux_x64/arm64.ll.

declare ptr @memset(ptr, i32, i64)
declare ptr @memcpy(ptr, ptr, i64)

declare i64 @lml_sys1(i32, i64)
declare i64 @lml_sys2(i32, i64, i64)
declare i64 @lml_sys3(i32, i64, i64, i64)
declare i64 @lml_sys5(i32, i64, i64, i64, i64, i64)
declare i64 @lml_sys6(i32, i64, i64, i64, i64, i64, i64)

; Startup argc / argv / envp captured from _start
@g_lml_argc = internal global i32 0, align 4
@g_lml_argv = internal global ptr null, align 8
@g_lml_envp = internal global ptr null, align 8

define dso_local void @lml_linux_save_startup(i64 %argc, ptr %argv, ptr %envp) minsize optsize nounwind {
entry:
  %ac32 = trunc i64 %argc to i32
  store i32 %ac32, ptr @g_lml_argc, align 4
  store ptr %argv, ptr @g_lml_argv, align 8
  store ptr %envp, ptr @g_lml_envp, align 8
  ret void
}

define dso_local i32 @lml_os_argc() minsize optsize nounwind memory(read) {
entry:
  %v = load i32, ptr @g_lml_argc, align 4
  ret i32 %v
}

define dso_local ptr @lml_os_argv() minsize optsize nounwind memory(read) {
entry:
  %v = load ptr, ptr @g_lml_argv, align 8
  ret ptr %v
}

define dso_local ptr @lml_os_envp() minsize optsize nounwind memory(read) {
entry:
  %v = load ptr, ptr @g_lml_envp, align 8
  ret ptr %v
}

; ============================================================================
; Zero-Libc Slab + mmap Allocator (16-byte aligned, thread-safe)
; Header (16 bytes at ptr - 16):
;   [0]: i64 capacity (usable payload bytes for slab, OR total mapped bytes for large)
;   [8]: i64 tag (0..6 = slab bucket index, 7 = direct mmap)
; Slab payload sizes: 32, 64, 128, 256, 512, 1024, 2048
; ============================================================================

@g_heap_lock = internal global i32 0, align 4
@g_free_heads = internal global [7 x ptr] zeroinitializer, align 8
@g_arena_cur = internal global ptr null, align 8
@g_arena_rem = internal global i64 0, align 8

@g_bucket_sz = private unnamed_addr constant [7 x i64] [
  i64 32, i64 64, i64 128, i64 256, i64 512, i64 1024, i64 2048
], align 8

define internal void @heap_lock() minsize optsize nounwind {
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
  %need_yield = icmp uge i32 %w1, 64
  br i1 %need_yield, label %do_yield, label %spin_read
spin_read:
  %v = load atomic i32, ptr @g_heap_lock monotonic, align 4
  %free = icmp eq i32 %v, 0
  br i1 %free, label %wait_done, label %spin_cont
spin_cont:
  br label %spin_wait
do_yield:
  ; sys id 25 = sched_yield
  %yr = call i64 @lml_sys1(i32 25, i64 0)
  br label %wait_done
wait_done:
  %spins_n = phi i32 [ %w1, %spin_read ], [ 0, %do_yield ]
  br label %try_lock
done:
  ret void
}

define internal void @heap_unlock() minsize optsize nounwind {
entry:
  store atomic i32 0, ptr @g_heap_lock release, align 4
  ret void
}

; Carve remaining arena bytes (>= 48) into slab freelists while holding @heap_lock.
define internal void @recycle_arena_locked() minsize optsize nounwind {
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
  %sp = getelementptr [7 x i64], ptr @g_bucket_sz, i64 0, i64 %k
  %bsz = load i64, ptr %sp, align 8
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
  %hp = getelementptr [7 x ptr], ptr @g_free_heads, i64 0, i64 %k
  %old_h = load ptr, ptr %hp, align 8
  store ptr %old_h, ptr %pay, align 8
  store ptr %pay, ptr %hp, align 8
  %cur_next = getelementptr i8, ptr %cur, i64 %blk_sz
  %rem_next = sub i64 %rem, %blk_sz
  br label %outer
done:
  ret void
}

define internal ptr @sys_mmap_anon(i64 %total_bytes) minsize optsize nounwind {
entry:
  ; sys id 3 = mmap(0, len, PROT_READ|PROT_WRITE(3), MAP_PRIVATE|MAP_ANONYMOUS(34), -1, 0)
  %r = call i64 @lml_sys6(i32 3, i64 0, i64 %total_bytes, i64 3, i64 34, i64 -1, i64 0)
  %bad = icmp ugt i64 %r, -4096
  br i1 %bad, label %fail, label %ok
ok:
  %p = inttoptr i64 %r to ptr
  ret ptr %p
fail:
  ret ptr null
}

; Returns bucket index 0..6 for bytes <= 2048, or 7 for large mmap.
define internal i32 @pick_bucket(i64 %bytes) minsize optsize nounwind memory(none) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %next ]
  %i64 = zext i32 %i to i64
  %sp = getelementptr [7 x i64], ptr @g_bucket_sz, i64 0, i64 %i64
  %bsz = load i64, ptr %sp, align 8
  %fits = icmp ule i64 %bytes, %bsz
  br i1 %fits, label %found, label %next
found:
  ret i32 %i
next:
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, 7
  br i1 %more, label %loop, label %large
large:
  ret i32 7
}

define dso_local ptr @lml_alloc_zero(i64 %bytes_in) minsize optsize nounwind {
entry:
  %is_z = icmp eq i64 %bytes_in, 0
  %bytes = select i1 %is_z, i64 1, i64 %bytes_in
  %bkt = call i32 @pick_bucket(i64 %bytes)
  %is_large = icmp eq i32 %bkt, 7
  br i1 %is_large, label %alloc_large, label %alloc_slab

alloc_large:
  %ovf_a = icmp ugt i64 %bytes, -4112
  br i1 %ovf_a, label %ret_null, label %do_large
do_large:
  ; Page-align (bytes + 16) to 4096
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

alloc_slab:
  call void @heap_lock()
  %b64 = zext i32 %bkt to i64
  %hp = getelementptr [7 x ptr], ptr @g_free_heads, i64 0, i64 %b64
  %node = load ptr, ptr %hp, align 8
  %has_free = icmp ne ptr %node, null
  br i1 %has_free, label %pop_free, label %carve_arena

pop_free:
  %nxt = load ptr, ptr %node, align 8
  store ptr %nxt, ptr %hp, align 8
  call void @heap_unlock()
  %szp = getelementptr [7 x i64], ptr @g_bucket_sz, i64 0, i64 %b64
  %psz = load i64, ptr %szp, align 8
  %z = call ptr @memset(ptr %node, i32 0, i64 %psz)
  ret ptr %node

carve_arena:
  %szp2 = getelementptr [7 x i64], ptr @g_bucket_sz, i64 0, i64 %b64
  %psz2 = load i64, ptr %szp2, align 8
  %need = add i64 %psz2, 16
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
  %ur = call i64 @lml_sys2(i32 4, i64 %ci, i64 65536) ; munmap redundant chunk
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
  %rem2 = load i64, ptr @g_arena_rem, align 8
  %cur_n = getelementptr i8, ptr %cur, i64 %need
  %rem_n = sub i64 %rem2, %need
  store ptr %cur_n, ptr @g_arena_cur, align 8
  store i64 %rem_n, ptr @g_arena_rem, align 8
  call void @heap_unlock()
  br label %init_slab

init_slab:
  %slab_hdr = phi ptr [ %cur, %take_chunk ], [ %cur_re, %take_existing_unmap ], [ %chunk, %install_chunk ]
  store i64 %psz2, ptr %slab_hdr, align 8
  %tp2 = getelementptr i8, ptr %slab_hdr, i64 8
  store i64 %b64, ptr %tp2, align 8
  %pay2 = getelementptr i8, ptr %slab_hdr, i64 16
  ret ptr %pay2

ret_null:
  ret ptr null
}

define dso_local void @lml_free(ptr %p) minsize optsize nounwind {
entry:
  %is_null = icmp eq ptr %p, null
  br i1 %is_null, label %done, label %inspect
inspect:
  %hdr = getelementptr i8, ptr %p, i64 -16
  %cap = load i64, ptr %hdr, align 8
  %tp = getelementptr i8, ptr %hdr, i64 8
  %tag = load i64, ptr %tp, align 8
  %is_large = icmp uge i64 %tag, 7
  br i1 %is_large, label %free_large, label %free_slab
free_large:
  %hi = ptrtoint ptr %hdr to i64
  %r = call i64 @lml_sys2(i32 4, i64 %hi, i64 %cap) ; munmap
  br label %done
free_slab:
  call void @heap_lock()
  %hp = getelementptr [7 x ptr], ptr @g_free_heads, i64 0, i64 %tag
  %old_head = load ptr, ptr %hp, align 8
  store ptr %old_head, ptr %p, align 8
  store ptr %p, ptr %hp, align 8
  call void @heap_unlock()
  br label %done
done:
  ret void
}

define dso_local ptr @lml_realloc(ptr %old, i64 %bytes_in) minsize optsize nounwind {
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
  %is_large = icmp uge i64 %tag, 7
  br i1 %is_large, label %large_path, label %slab_path

slab_path:
  %fits_same = icmp ule i64 %bytes, %h0
  br i1 %fits_same, label %ret_old, label %alloc_copy

large_path:
  %usable_l = sub i64 %h0, 16
  %fits_l = icmp ule i64 %bytes, %usable_l
  br i1 %fits_l, label %ret_old, label %try_mremap

try_mremap:
  %ovf_r = icmp ugt i64 %bytes, -4112
  br i1 %ovf_r, label %ret_null, label %do_mremap
do_mremap:
  %raw = add i64 %bytes, 4111
  %new_total = and i64 %raw, -4096
  %hi = ptrtoint ptr %hdr to i64
  ; sys id 5 = mremap(old_addr, old_size, new_size, MREMAP_MAYMOVE=1, 0)
  %mr = call i64 @lml_sys5(i32 5, i64 %hi, i64 %h0, i64 %new_total, i64 1, i64 0)
  %bad = icmp ugt i64 %mr, -4096
  br i1 %bad, label %ret_null, label %mremap_ok
mremap_ok:
  %nhdr = inttoptr i64 %mr to ptr
  store i64 %new_total, ptr %nhdr, align 8
  %npay = getelementptr i8, ptr %nhdr, i64 16
  ret ptr %npay

alloc_copy:
  %np = call ptr @lml_alloc_zero(i64 %bytes)
  %np_null = icmp eq ptr %np, null
  br i1 %np_null, label %ret_null, label %do_copy
do_copy:
  %lt = icmp ult i64 %h0, %bytes
  %cp_n = select i1 %lt, i64 %h0, i64 %bytes
  %cm = call ptr @memcpy(ptr %np, ptr %old, i64 %cp_n)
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

define internal void @lml_linux_write_fd(i64 %fd, ptr %buf, i32 %len) minsize optsize nounwind {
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
  %n = call i64 @lml_sys3(i32 1, i64 %fd, i64 %pi, i64 %r64) ; write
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

define dso_local void @lml_stdout_write(ptr %buf, i32 %len) minsize optsize nounwind {
entry:
  call void @lml_linux_write_fd(i64 1, ptr %buf, i32 %len)
  ret void
}

define dso_local void @lml_stderr_write(ptr %buf, i32 %len) minsize optsize nounwind {
entry:
  call void @lml_linux_write_fd(i64 2, ptr %buf, i32 %len)
  ret void
}

define dso_local void @lml_exit(i32 %code) minsize optsize nounwind {
entry:
  %c64 = sext i32 %code to i64
  %r = call i64 @lml_sys1(i32 12, i64 %c64) ; exit_group
  unreachable
}

; ============================================================================
; UTF-16 Case Folding (ASCII + Latin-1)
; ============================================================================

define dso_local i32 @lml_wstr_tolower_buf(ptr %src, i32 %len, ptr %dst, i32 %cap) minsize optsize nounwind {
entry:
  %bad1 = icmp sle i32 %len, 0
  %bad2 = icmp sle i32 %cap, 0
  %bad3 = icmp eq ptr %src, null
  %bad4 = icmp eq ptr %dst, null
  %ba = or i1 %bad1, %bad2
  %bb = or i1 %bad3, %bad4
  %bad = or i1 %ba, %bb
  br i1 %bad, label %ret0, label %calc
calc:
  %gt = icmp sgt i32 %len, %cap
  %cnt = select i1 %gt, i32 %cap, i32 %len
  br label %loop
loop:
  %i = phi i32 [ 0, %calc ], [ %i1, %loop ]
  %i64 = zext i32 %i to i64
  %sp = getelementptr i16, ptr %src, i64 %i64
  %c = load i16, ptr %sp, align 2
  ; ASCII 'A'..'Z' (65..90)
  %a1 = icmp uge i16 %c, 65
  %a2 = icmp ule i16 %c, 90
  %is_au = and i1 %a1, %a2
  ; Latin-1 0xC0..0xD6 (192..214) & 0xD8..0xDE (216..222)
  %l1 = icmp uge i16 %c, 192
  %l2 = icmp ule i16 %c, 214
  %is_l1 = and i1 %l1, %l2
  %l3 = icmp uge i16 %c, 216
  %l4 = icmp ule i16 %c, 222
  %is_l2 = and i1 %l3, %l4
  %lu1 = or i1 %is_au, %is_l1
  %is_up = or i1 %lu1, %is_l2
  %lo = add i16 %c, 32
  %out = select i1 %is_up, i16 %lo, i16 %c
  %dp = getelementptr i16, ptr %dst, i64 %i64
  store i16 %out, ptr %dp, align 2
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, %cnt
  br i1 %more, label %loop, label %done
done:
  ret i32 %cnt
ret0:
  ret i32 0
}
