; lml/core -- Cross-platform runtime primitives: no-builtins mem*,
; growable ByteBuf, math, ASCII/UTF-8/UTF-16 string utilities, and
; pure OS-independent UTF-8 <-> UTF-16 codec.
; Platform backends (core_win.ll / core_linux.ll / core_macos.ll) supply heap allocators,
; stdout/stderr, and exit. UTF-16 case mapping is shared by all platforms.

; Dynamic growable byte buffer (always NUL-terminated when data != null)
; 0: data (ptr), 1: len (i32), 2: cap (i32)
%struct.LmlByteBuf = type { ptr, i32, i32 }
; 64-bit dynamic growable byte buffer (always NUL-terminated when data != null)
; 0: data (ptr), 1: len (i64), 2: cap (i64)
%struct.LmlByteBuf64 = type { ptr, i64, i64 }

; Keep runtime builtins alive through LTO so codegen can emit libcalls to them
@llvm.compiler.used = appending global [3 x ptr] [ptr @memset, ptr @memcpy, ptr @memmove], section "llvm.metadata"

; Platform backend imports (core_win.ll / core_linux.ll / core_macos.ll)
declare ptr @lml_alloc(i64)
declare ptr @lml_alloc_zero(i64)
declare ptr @lml_realloc(ptr, i64)
declare void @lml_free(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare void @llvm.memmove.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare { i64, i1 } @llvm.uadd.with.overflow.i64(i64, i64)

; ============================================================================
; Zero-CRT Memory Primitives (marked no-builtins, vectorized 32B/128B loops)
; ============================================================================

define dso_local ptr @memset(ptr %dst, i32 %val, i64 %len) #0 {
entry:
  %b = trunc i32 %val to i8
  %ge32 = icmp uge i64 %len, 32
  br i1 %ge32, label %big, label %small

small:
  %ge16 = icmp uge i64 %len, 16
  br i1 %ge16, label %s16_31, label %chk8
s16_31:
  %v16_0 = insertelement <16 x i8> poison, i8 %b, i64 0
  %v16 = shufflevector <16 x i8> %v16_0, <16 x i8> poison, <16 x i32> zeroinitializer
  store <16 x i8> %v16, ptr %dst, align 1
  %off16 = sub nuw i64 %len, 16
  %p16 = getelementptr i8, ptr %dst, i64 %off16
  store <16 x i8> %v16, ptr %p16, align 1
  ret ptr %dst

chk8:
  %ge8 = icmp uge i64 %len, 8
  br i1 %ge8, label %s8_15, label %chk4
s8_15:
  %b64 = zext i8 %b to i64
  %w64 = mul nuw i64 %b64, 72340172838076673 ; 0x0101010101010101
  store i64 %w64, ptr %dst, align 1
  %off8 = sub nuw i64 %len, 8
  %p8 = getelementptr i8, ptr %dst, i64 %off8
  store i64 %w64, ptr %p8, align 1
  ret ptr %dst

chk4:
  %ge4 = icmp uge i64 %len, 4
  br i1 %ge4, label %s4_7, label %chk1
s4_7:
  %b32 = zext i8 %b to i32
  %w32 = mul nuw i32 %b32, 16843009 ; 0x01010101
  store i32 %w32, ptr %dst, align 1
  %off4 = sub nuw i64 %len, 4
  %p4 = getelementptr i8, ptr %dst, i64 %off4
  store i32 %w32, ptr %p4, align 1
  ret ptr %dst

chk1:
  %nz = icmp ne i64 %len, 0
  br i1 %nz, label %s1_3, label %done
s1_3:
  store i8 %b, ptr %dst, align 1
  %half = lshr i64 %len, 1
  %pm = getelementptr i8, ptr %dst, i64 %half
  store i8 %b, ptr %pm, align 1
  %last = sub nuw i64 %len, 1
  %pl = getelementptr i8, ptr %dst, i64 %last
  store i8 %b, ptr %pl, align 1
  ret ptr %dst

big:
  %v0 = insertelement <32 x i8> poison, i8 %b, i64 0
  %vec = shufflevector <32 x i8> %v0, <32 x i8> poison, <32 x i32> zeroinitializer
  %le64 = icmp ule i64 %len, 64
  br i1 %le64, label %s32_64, label %gt64

s32_64:
  store <32 x i8> %vec, ptr %dst, align 1
  %off32 = sub nuw i64 %len, 32
  %p32 = getelementptr i8, ptr %dst, i64 %off32
  store <32 x i8> %vec, ptr %p32, align 1
  ret ptr %dst

gt64:
  %ge128 = icmp uge i64 %len, 128
  br i1 %ge128, label %loop128_pre, label %tail_entry

loop128_pre:
  %lim128 = sub nuw i64 %len, 128
  br label %loop128
loop128:
  %off = phi i64 [ 0, %loop128_pre ], [ %off_n, %loop128 ]
  %q0 = getelementptr i8, ptr %dst, i64 %off
  %q1 = getelementptr i8, ptr %q0, i64 32
  %q2 = getelementptr i8, ptr %q0, i64 64
  %q3 = getelementptr i8, ptr %q0, i64 96
  store <32 x i8> %vec, ptr %q0, align 1
  store <32 x i8> %vec, ptr %q1, align 1
  store <32 x i8> %vec, ptr %q2, align 1
  store <32 x i8> %vec, ptr %q3, align 1
  %off_n = add nuw i64 %off, 128
  %more128 = icmp ule i64 %off_n, %lim128
  br i1 %more128, label %loop128, label %tail_entry

tail_entry:
  %toff = phi i64 [ 0, %gt64 ], [ %off_n, %loop128 ]
  %lim32 = sub nuw i64 %len, 32
  %has32 = icmp ult i64 %toff, %lim32
  br i1 %has32, label %loop32, label %tail_last

loop32:
  %o32 = phi i64 [ %toff, %tail_entry ], [ %o32_n, %loop32 ]
  %qt = getelementptr i8, ptr %dst, i64 %o32
  store <32 x i8> %vec, ptr %qt, align 1
  %o32_n = add nuw i64 %o32, 32
  %more32 = icmp ult i64 %o32_n, %lim32
  br i1 %more32, label %loop32, label %tail_last

tail_last:
  %qlast = getelementptr i8, ptr %dst, i64 %lim32
  store <32 x i8> %vec, ptr %qlast, align 1
  ret ptr %dst

done:
  ret ptr %dst
}

define dso_local ptr @memcpy(ptr noalias %dst, ptr noalias captures(none) %src, i64 %len) #0 {
entry:
  %ge32 = icmp uge i64 %len, 32
  br i1 %ge32, label %big, label %small

small:
  %ge16 = icmp uge i64 %len, 16
  br i1 %ge16, label %s16_31, label %chk8
s16_31:
  %x0 = load <16 x i8>, ptr %src, align 1
  %off16 = sub nuw i64 %len, 16
  %sp16 = getelementptr i8, ptr %src, i64 %off16
  %x1 = load <16 x i8>, ptr %sp16, align 1
  store <16 x i8> %x0, ptr %dst, align 1
  %dp16 = getelementptr i8, ptr %dst, i64 %off16
  store <16 x i8> %x1, ptr %dp16, align 1
  ret ptr %dst

chk8:
  %ge8 = icmp uge i64 %len, 8
  br i1 %ge8, label %s8_15, label %chk4
s8_15:
  %q0 = load i64, ptr %src, align 1
  %off8 = sub nuw i64 %len, 8
  %sp8 = getelementptr i8, ptr %src, i64 %off8
  %q1 = load i64, ptr %sp8, align 1
  store i64 %q0, ptr %dst, align 1
  %dp8 = getelementptr i8, ptr %dst, i64 %off8
  store i64 %q1, ptr %dp8, align 1
  ret ptr %dst

chk4:
  %ge4 = icmp uge i64 %len, 4
  br i1 %ge4, label %s4_7, label %chk1
s4_7:
  %w0 = load i32, ptr %src, align 1
  %off4 = sub nuw i64 %len, 4
  %sp4 = getelementptr i8, ptr %src, i64 %off4
  %w1 = load i32, ptr %sp4, align 1
  store i32 %w0, ptr %dst, align 1
  %dp4 = getelementptr i8, ptr %dst, i64 %off4
  store i32 %w1, ptr %dp4, align 1
  ret ptr %dst

chk1:
  %nz = icmp ne i64 %len, 0
  br i1 %nz, label %s1_3, label %done
s1_3:
  %b0 = load i8, ptr %src, align 1
  %half = lshr i64 %len, 1
  %sm = getelementptr i8, ptr %src, i64 %half
  %bm = load i8, ptr %sm, align 1
  %last = sub nuw i64 %len, 1
  %sl = getelementptr i8, ptr %src, i64 %last
  %bl = load i8, ptr %sl, align 1
  store i8 %b0, ptr %dst, align 1
  %dm = getelementptr i8, ptr %dst, i64 %half
  store i8 %bm, ptr %dm, align 1
  %dl = getelementptr i8, ptr %dst, i64 %last
  store i8 %bl, ptr %dl, align 1
  ret ptr %dst

big:
  %le64 = icmp ule i64 %len, 64
  br i1 %le64, label %s32_64, label %gt64

s32_64:
  %y0 = load <32 x i8>, ptr %src, align 1
  %off32 = sub nuw i64 %len, 32
  %sp32 = getelementptr i8, ptr %src, i64 %off32
  %y1 = load <32 x i8>, ptr %sp32, align 1
  store <32 x i8> %y0, ptr %dst, align 1
  %dp32 = getelementptr i8, ptr %dst, i64 %off32
  store <32 x i8> %y1, ptr %dp32, align 1
  ret ptr %dst

gt64:
  %ge128 = icmp uge i64 %len, 128
  br i1 %ge128, label %loop128_pre, label %tail_entry

loop128_pre:
  %lim128 = sub nuw i64 %len, 128
  br label %loop128
loop128:
  %off = phi i64 [ 0, %loop128_pre ], [ %off_n, %loop128 ]
  %s0 = getelementptr i8, ptr %src, i64 %off
  %s1 = getelementptr i8, ptr %s0, i64 32
  %s2 = getelementptr i8, ptr %s0, i64 64
  %s3 = getelementptr i8, ptr %s0, i64 96
  %v0 = load <32 x i8>, ptr %s0, align 1
  %v1 = load <32 x i8>, ptr %s1, align 1
  %v2 = load <32 x i8>, ptr %s2, align 1
  %v3 = load <32 x i8>, ptr %s3, align 1
  %d0 = getelementptr i8, ptr %dst, i64 %off
  %d1 = getelementptr i8, ptr %d0, i64 32
  %d2 = getelementptr i8, ptr %d0, i64 64
  %d3 = getelementptr i8, ptr %d0, i64 96
  store <32 x i8> %v0, ptr %d0, align 1
  store <32 x i8> %v1, ptr %d1, align 1
  store <32 x i8> %v2, ptr %d2, align 1
  store <32 x i8> %v3, ptr %d3, align 1
  %off_n = add nuw i64 %off, 128
  %more128 = icmp ule i64 %off_n, %lim128
  br i1 %more128, label %loop128, label %tail_entry

tail_entry:
  %toff = phi i64 [ 0, %gt64 ], [ %off_n, %loop128 ]
  %lim32 = sub nuw i64 %len, 32
  %has32 = icmp ult i64 %toff, %lim32
  br i1 %has32, label %loop32, label %tail_last

loop32:
  %o32 = phi i64 [ %toff, %tail_entry ], [ %o32_n, %loop32 ]
  %st = getelementptr i8, ptr %src, i64 %o32
  %dt = getelementptr i8, ptr %dst, i64 %o32
  %vt = load <32 x i8>, ptr %st, align 1
  store <32 x i8> %vt, ptr %dt, align 1
  %o32_n = add nuw i64 %o32, 32
  %more32 = icmp ult i64 %o32_n, %lim32
  br i1 %more32, label %loop32, label %tail_last

tail_last:
  %slast = getelementptr i8, ptr %src, i64 %lim32
  %dlast = getelementptr i8, ptr %dst, i64 %lim32
  %vlast = load <32 x i8>, ptr %slast, align 1
  store <32 x i8> %vlast, ptr %dlast, align 1
  ret ptr %dst

done:
  ret ptr %dst
}

define dso_local ptr @memmove(ptr %dst, ptr %src, i64 %len) #0 {
entry:
  %empty = icmp eq i64 %len, 0
  %same = icmp eq ptr %dst, %src
  %skip = or i1 %empty, %same
  br i1 %skip, label %done, label %chk_64

chk_64:
  %le64 = icmp ule i64 %len, 64
  br i1 %le64, label %small_le64, label %gt64

; All <= 64 byte paths load every source lane before storing any destination lane,
; so they are unconditionally overlap-safe in both directions.
small_le64:
  %ge32 = icmp uge i64 %len, 32
  br i1 %ge32, label %m32_64, label %chk16
m32_64:
  %y0 = load <32 x i8>, ptr %src, align 1
  %off32 = sub nuw i64 %len, 32
  %sp32 = getelementptr i8, ptr %src, i64 %off32
  %y1 = load <32 x i8>, ptr %sp32, align 1
  store <32 x i8> %y0, ptr %dst, align 1
  %dp32 = getelementptr i8, ptr %dst, i64 %off32
  store <32 x i8> %y1, ptr %dp32, align 1
  ret ptr %dst

chk16:
  %ge16 = icmp uge i64 %len, 16
  br i1 %ge16, label %m16_31, label %chk8
m16_31:
  %x0 = load <16 x i8>, ptr %src, align 1
  %off16 = sub nuw i64 %len, 16
  %sp16 = getelementptr i8, ptr %src, i64 %off16
  %x1 = load <16 x i8>, ptr %sp16, align 1
  store <16 x i8> %x0, ptr %dst, align 1
  %dp16 = getelementptr i8, ptr %dst, i64 %off16
  store <16 x i8> %x1, ptr %dp16, align 1
  ret ptr %dst

chk8:
  %ge8 = icmp uge i64 %len, 8
  br i1 %ge8, label %m8_15, label %chk4
m8_15:
  %q0 = load i64, ptr %src, align 1
  %off8 = sub nuw i64 %len, 8
  %sp8 = getelementptr i8, ptr %src, i64 %off8
  %q1 = load i64, ptr %sp8, align 1
  store i64 %q0, ptr %dst, align 1
  %dp8 = getelementptr i8, ptr %dst, i64 %off8
  store i64 %q1, ptr %dp8, align 1
  ret ptr %dst

chk4:
  %ge4 = icmp uge i64 %len, 4
  br i1 %ge4, label %m4_7, label %m1_3
m4_7:
  %w0 = load i32, ptr %src, align 1
  %off4 = sub nuw i64 %len, 4
  %sp4 = getelementptr i8, ptr %src, i64 %off4
  %w1 = load i32, ptr %sp4, align 1
  store i32 %w0, ptr %dst, align 1
  %dp4 = getelementptr i8, ptr %dst, i64 %off4
  store i32 %w1, ptr %dp4, align 1
  ret ptr %dst

m1_3:
  %b0 = load i8, ptr %src, align 1
  %half = lshr i64 %len, 1
  %sm = getelementptr i8, ptr %src, i64 %half
  %bm = load i8, ptr %sm, align 1
  %last = sub nuw i64 %len, 1
  %sl = getelementptr i8, ptr %src, i64 %last
  %bl = load i8, ptr %sl, align 1
  store i8 %b0, ptr %dst, align 1
  %dm = getelementptr i8, ptr %dst, i64 %half
  store i8 %bm, ptr %dm, align 1
  %dl = getelementptr i8, ptr %dst, i64 %last
  store i8 %bl, ptr %dl, align 1
  ret ptr %dst

gt64:
  %di = ptrtoaddr ptr %dst to i64
  %si = ptrtoaddr ptr %src to i64
  %diff = sub i64 %di, %si
  %fwd = icmp uge i64 %diff, %len
  br i1 %fwd, label %fwd_entry, label %bwd_entry

; Forward copy (dst < src or disjoint): pre-load final 32B before any writes
; so overlapping tail store never reads overwritten bytes.
fwd_entry:
  %lim32 = sub nuw i64 %len, 32
  %stail = getelementptr i8, ptr %src, i64 %lim32
  %tail_v = load <32 x i8>, ptr %stail, align 1
  %ge128_f = icmp uge i64 %len, 128
  br i1 %ge128_f, label %fwd128_pre, label %fwd32_entry

fwd128_pre:
  %lim128_f = sub nuw i64 %len, 128
  br label %fwd128
fwd128:
  %fo = phi i64 [ 0, %fwd128_pre ], [ %fo_n, %fwd128 ]
  %fs0 = getelementptr i8, ptr %src, i64 %fo
  %fs1 = getelementptr i8, ptr %fs0, i64 32
  %fs2 = getelementptr i8, ptr %fs0, i64 64
  %fs3 = getelementptr i8, ptr %fs0, i64 96
  %fv0 = load <32 x i8>, ptr %fs0, align 1
  %fv1 = load <32 x i8>, ptr %fs1, align 1
  %fv2 = load <32 x i8>, ptr %fs2, align 1
  %fv3 = load <32 x i8>, ptr %fs3, align 1
  %fd0 = getelementptr i8, ptr %dst, i64 %fo
  %fd1 = getelementptr i8, ptr %fd0, i64 32
  %fd2 = getelementptr i8, ptr %fd0, i64 64
  %fd3 = getelementptr i8, ptr %fd0, i64 96
  store <32 x i8> %fv0, ptr %fd0, align 1
  store <32 x i8> %fv1, ptr %fd1, align 1
  store <32 x i8> %fv2, ptr %fd2, align 1
  store <32 x i8> %fv3, ptr %fd3, align 1
  %fo_n = add nuw i64 %fo, 128
  %fmore128 = icmp ule i64 %fo_n, %lim128_f
  br i1 %fmore128, label %fwd128, label %fwd32_entry

fwd32_entry:
  %fo32_0 = phi i64 [ 0, %fwd_entry ], [ %fo_n, %fwd128 ]
  %fhas32 = icmp ult i64 %fo32_0, %lim32
  br i1 %fhas32, label %fwd32, label %fwd_tail
fwd32:
  %fo32 = phi i64 [ %fo32_0, %fwd32_entry ], [ %fo32_n, %fwd32 ]
  %fst = getelementptr i8, ptr %src, i64 %fo32
  %fdt = getelementptr i8, ptr %dst, i64 %fo32
  %fvt = load <32 x i8>, ptr %fst, align 1
  store <32 x i8> %fvt, ptr %fdt, align 1
  %fo32_n = add nuw i64 %fo32, 32
  %fmore32 = icmp ult i64 %fo32_n, %lim32
  br i1 %fmore32, label %fwd32, label %fwd_tail

fwd_tail:
  %dtail = getelementptr i8, ptr %dst, i64 %lim32
  store <32 x i8> %tail_v, ptr %dtail, align 1
  ret ptr %dst

; Backward copy (src < dst < src + len): pre-load first 32B before any writes
; so overlapping head store never reads overwritten bytes.
bwd_entry:
  %head_v = load <32 x i8>, ptr %src, align 1
  %ge128_b = icmp uge i64 %len, 128
  br i1 %ge128_b, label %bwd128, label %bwd32_entry

bwd128:
  %brem = phi i64 [ %len, %bwd_entry ], [ %brem_n, %bwd128 ]
  %brem_n = sub nuw i64 %brem, 128
  %bs0 = getelementptr i8, ptr %src, i64 %brem_n
  %bs1 = getelementptr i8, ptr %bs0, i64 32
  %bs2 = getelementptr i8, ptr %bs0, i64 64
  %bs3 = getelementptr i8, ptr %bs0, i64 96
  %bv3 = load <32 x i8>, ptr %bs3, align 1
  %bv2 = load <32 x i8>, ptr %bs2, align 1
  %bv1 = load <32 x i8>, ptr %bs1, align 1
  %bv0 = load <32 x i8>, ptr %bs0, align 1
  %bd0 = getelementptr i8, ptr %dst, i64 %brem_n
  %bd1 = getelementptr i8, ptr %bd0, i64 32
  %bd2 = getelementptr i8, ptr %bd0, i64 64
  %bd3 = getelementptr i8, ptr %bd0, i64 96
  store <32 x i8> %bv3, ptr %bd3, align 1
  store <32 x i8> %bv2, ptr %bd2, align 1
  store <32 x i8> %bv1, ptr %bd1, align 1
  store <32 x i8> %bv0, ptr %bd0, align 1
  %bmore128 = icmp uge i64 %brem_n, 128
  br i1 %bmore128, label %bwd128, label %bwd32_entry

bwd32_entry:
  %brem32_0 = phi i64 [ %len, %bwd_entry ], [ %brem_n, %bwd128 ]
  %bhas32 = icmp ugt i64 %brem32_0, 32
  br i1 %bhas32, label %bwd32, label %bwd_head
bwd32:
  %brem32 = phi i64 [ %brem32_0, %bwd32_entry ], [ %brem32_n, %bwd32 ]
  %brem32_n = sub nuw i64 %brem32, 32
  %bst = getelementptr i8, ptr %src, i64 %brem32_n
  %bdt = getelementptr i8, ptr %dst, i64 %brem32_n
  %bvt = load <32 x i8>, ptr %bst, align 1
  store <32 x i8> %bvt, ptr %bdt, align 1
  %bmore32 = icmp ugt i64 %brem32_n, 32
  br i1 %bmore32, label %bwd32, label %bwd_head

bwd_head:
  store <32 x i8> %head_v, ptr %dst, align 1
  ret ptr %dst

done:
  ret ptr %dst
}

; ============================================================================
; Dynamic ByteBuf
; ============================================================================

; API: Initialize fresh ByteBuf state, not a live allocation. Release with `lml_buf_free`.
define dso_local void @lml_buf_init(ptr captures(none) %buf) nounwind memory(argmem: write) {
  %p0 = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 0
  %p1 = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  %p2 = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 2
  store ptr null, ptr %p0, align 8
  store i32 0, ptr %p1, align 4
  store i32 0, ptr %p2, align 4
  ret void
}

; API: Set length to zero, preserving capacity and a terminator when allocated.
define dso_local void @lml_buf_clear(ptr captures(none) %buf) nounwind {
entry:
  call void @lml_buf_restore(ptr %buf, i32 0)
  ret void
}

; Restore a saved length after a failed append. The data pointer may have
; changed during growth. Only pass a length previously held by this buffer.
define hidden void @lml_buf_restore(ptr captures(none) %buf, i32 %len) nounwind {
entry:
  %p0 = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 0
  %p1 = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  store i32 %len, ptr %p1, align 4
  %data = load ptr, ptr %p0, align 8
  %has = icmp ne ptr %data, null
  br i1 %has, label %nul, label %done
nul:
  %end = getelementptr i8, ptr %data, i32 %len
  store i8 0, ptr %end, align 1
  br label %done
done:
  ret void
}

; API: Release ByteBuf storage, not the caller-owned descriptor. Existing data pointers become invalid.
define dso_local void @lml_buf_free(ptr captures(none) %buf) nounwind {
  %p0 = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 0
  %data = load ptr, ptr %p0, align 8
  call void @lml_free(ptr %data)
  call void @lml_buf_init(ptr %buf)
  ret void
}

; Reserve len + additional + 1 (NUL); never advance len. Reload data after growth.
; API: Reserve length + additional + one NUL, at most 128 MiB. Returns 1 without extending length or 0 on failure. Reload data after growth.
define dso_local i32 @lml_buf_reserve_additional(ptr captures(none) %buf, i32 %additional) nounwind {
entry:
  %p_data = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 0
  %p_len = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  %p_cap = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 2
  %len = load i32, ptr %p_len, align 4
  %cap = load i32, ptr %p_cap, align 4
  %neg = icmp slt i32 %additional, 0
  %cap_ok = icmp sge i32 %cap, 0
  %initial = icmp eq i32 %cap, 0
  %empty = icmp eq i32 %len, 0
  ; With a nonnegative cap, unsigned comparison also rejects negative lengths.
  %in_bounds = icmp ult i32 %len, %cap
  %valid_len = select i1 %initial, i1 %empty, i1 %in_bounds
  %valid = and i1 %cap_ok, %valid_len
  %proceed = select i1 %neg, i1 false, i1 %valid
  br i1 %proceed, label %calc, label %fail
calc:
  %len64 = sext i32 %len to i64
  %add64 = sext i32 %additional to i64
  %need0 = add i64 %len64, %add64
  %need = add i64 %need0, 1
  %too_big = icmp sgt i64 %need, 134217728 ; 128 MB hard cap
  br i1 %too_big, label %fail, label %check_cap
check_cap:
  %cap64 = sext i32 %cap to i64
  %fits = icmp ule i64 %need, %cap64
  br i1 %fits, label %ok, label %grow
grow:
  %cap0 = icmp eq i64 %cap64, 0
  %start_cap = select i1 %cap0, i64 64, i64 %cap64
  br label %grow_loop
grow_loop:
  %nc = phi i64 [ %start_cap, %grow ], [ %nc2, %grow_loop ]
  %enough = icmp uge i64 %nc, %need
  %nc2 = shl i64 %nc, 1
  br i1 %enough, label %do_realloc, label %grow_loop
do_realloc:
  %old = load ptr, ptr %p_data, align 8
  %newp = call ptr @lml_realloc(ptr %old, i64 %nc)
  %nullp = icmp eq ptr %newp, null
  br i1 %nullp, label %fail, label %store_new
store_new:
  store ptr %newp, ptr %p_data, align 8
  %nc32 = trunc i64 %nc to i32
  store i32 %nc32, ptr %p_cap, align 4
  br label %ok
ok:
  ret i32 1
fail:
  ret i32 0
}

; API: Append a single byte and maintain a trailing NUL. Check for 1 before using the new data; growth may invalidate pointers.
define dso_local i32 @lml_buf_push_u8(ptr captures(none) %buf, i8 %b) nounwind {
entry:
  %p_data = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 0
  %p_len = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  %p_cap = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 2
  %len = load i32, ptr %p_len, align 4
  %cap = load i32, ptr %p_cap, align 4
  %space = icmp sge i32 %cap, 2
  %limit = sub i32 %cap, 2
  %fits = icmp ule i32 %len, %limit
  %fast = and i1 %space, %fits
  br i1 %fast, label %write_fast, label %slow
slow:
  %ok = call i32 @lml_buf_reserve_additional(ptr %buf, i32 1)
  %fail = icmp eq i32 %ok, 0
  br i1 %fail, label %ret0, label %write_slow
write_fast:
  %data_f = load ptr, ptr %p_data, align 8
  br label %write
write_slow:
  %data_s = load ptr, ptr %p_data, align 8
  %len_s = load i32, ptr %p_len, align 4
  br label %write
write:
  %data = phi ptr [ %data_f, %write_fast ], [ %data_s, %write_slow ]
  %cur = phi i32 [ %len, %write_fast ], [ %len_s, %write_slow ]
  %idx = sext i32 %cur to i64
  %dst = getelementptr i8, ptr %data, i64 %idx
  store i8 %b, ptr %dst, align 1
  %next = add i32 %cur, 1
  store i32 %next, ptr %p_len, align 4
  %nidx = sext i32 %next to i64
  %nul = getelementptr i8, ptr %data, i64 %nidx
  store i8 0, ptr %nul, align 1
  ret i32 1
ret0:
  ret i32 0
}

; API: Append the given byte span and maintain a trailing NUL. Check for 1 before using the new data; growth may invalidate pointers.
define dso_local i32 @lml_buf_push_bytes(ptr captures(none) %buf, ptr captures(address) %src, i32 %n) nounwind {
entry:
  %neg = icmp slt i32 %n, 0
  br i1 %neg, label %ret0, label %chk_zero
chk_zero:
  %empty = icmp eq i32 %n, 0
  br i1 %empty, label %ret1, label %chk_src
chk_src:
  %src_null = icmp eq ptr %src, null
  br i1 %src_null, label %ret0, label %chk_alias
chk_alias:
  %p_data = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 0
  %p_cap = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 2
  %old_data = load ptr, ptr %p_data, align 8
  %old_cap = load i32, ptr %p_cap, align 4
  %has_old = icmp ne ptr %old_data, null
  %pos_cap = icmp sgt i32 %old_cap, 0
  %can_alias = and i1 %has_old, %pos_cap
  br i1 %can_alias, label %calc_alias, label %res
calc_alias:
  %src_a = ptrtoaddr ptr %src to i64
  %old_a = ptrtoaddr ptr %old_data to i64
  %rel0 = sub i64 %src_a, %old_a
  %old_cap64 = zext i32 %old_cap to i64
  %in_buf = icmp ult i64 %rel0, %old_cap64
  br label %res
res:
  %aliased = phi i1 [ false, %chk_alias ], [ %in_buf, %calc_alias ]
  %rel = phi i64 [ 0, %chk_alias ], [ %rel0, %calc_alias ]
  %ok = call i32 @lml_buf_reserve_additional(ptr %buf, i32 %n)
  %fail = icmp eq i32 %ok, 0
  br i1 %fail, label %ret0, label %write
write:
  %p_len = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  %data = load ptr, ptr %p_data, align 8
  %len = load i32, ptr %p_len, align 4
  %idx = sext i32 %len to i64
  %n64 = sext i32 %n to i64
  %dst = getelementptr i8, ptr %data, i64 %idx
  %src_re = getelementptr i8, ptr %data, i64 %rel
  %src_eff = select i1 %aliased, ptr %src_re, ptr %src
  call void @llvm.memmove.p0.p0.i64(ptr align 1 %dst, ptr align 1 %src_eff, i64 %n64, i1 false)
  %next = add i32 %len, %n
  store i32 %next, ptr %p_len, align 4
  %nidx = sext i32 %next to i64
  %nul = getelementptr i8, ptr %data, i64 %nidx
  store i8 0, ptr %nul, align 1
  br label %ret1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; API: Append a string without its NUL and maintain a trailing NUL. Check for 1 before using the new data; growth may invalidate pointers.
define dso_local i32 @lml_buf_push_cstr(ptr captures(none) %buf, ptr captures(address) %s) nounwind {
entry:
  %is_null = icmp eq ptr %s, null
  br i1 %is_null, label %ret1, label %go
go:
  %n = call i32 @lml_str_len(ptr %s)
  %r = call i32 @lml_buf_push_bytes(ptr %buf, ptr %s, i32 %n)
  ret i32 %r
ret1:
  ret i32 1
}

; API: Append unsigned decimal digits and maintain a trailing NUL. Check for 1 before using the new data; growth may invalidate pointers.
define dso_local i32 @lml_buf_push_u32_dec(ptr captures(none) %buf, i32 %v) nounwind {
entry:
  %tmp = alloca [16 x i8], align 1
  %is_z = icmp eq i32 %v, 0
  br i1 %is_z, label %zero, label %loop
zero:
  %r0 = call i32 @lml_buf_push_u8(ptr %buf, i8 48)
  ret i32 %r0
loop:
  %cur = phi i32 [ %v, %entry ], [ %q, %loop ]
  %pos = phi i32 [ 16, %entry ], [ %pos1, %loop ]
  %q = udiv i32 %cur, 10
  %rem = urem i32 %cur, 10
  %d = add i32 %rem, 48
  %d8 = trunc i32 %d to i8
  %pos1 = sub i32 %pos, 1
  %idx = zext i32 %pos1 to i64
  %p = getelementptr [16 x i8], ptr %tmp, i64 0, i64 %idx
  store i8 %d8, ptr %p, align 1
  %more = icmp ne i32 %q, 0
  br i1 %more, label %loop, label %emit
emit:
  %cnt = sub i32 16, %pos1
  %start = getelementptr [16 x i8], ptr %tmp, i64 0, i64 %idx
  %ok = call i32 @lml_buf_push_bytes(ptr %buf, ptr %start, i32 %cnt)
  ret i32 %ok
}

; API: Append exactly sixteen hex digits and maintain a trailing NUL. Check for 1 before using the new data; growth may invalidate pointers.
define dso_local i32 @lml_buf_push_u64_hex16(ptr captures(none) %buf, i64 %v) nounwind {
entry:
  %hex = alloca [16 x i8], align 1
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %loop ]
  %sh0 = sub i32 15, %i
  %sh = mul i32 %sh0, 4
  %sh64 = zext i32 %sh to i64
  %nib0 = lshr i64 %v, %sh64
  %nib = and i64 %nib0, 15
  %nib8 = trunc i64 %nib to i8
  %is_d = icmp ult i8 %nib8, 10
  %c_d = add i8 %nib8, 48
  %c_a = add i8 %nib8, 55 ; 'A' - 10 = 55
  %ch = select i1 %is_d, i8 %c_d, i8 %c_a
  %i64 = zext i32 %i to i64
  %p = getelementptr [16 x i8], ptr %hex, i64 0, i64 %i64
  store i8 %ch, ptr %p, align 1
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, 16
  br i1 %more, label %loop, label %emit
emit:
  %r = call i32 @lml_buf_push_bytes(ptr %buf, ptr %hex, i32 16)
  ret i32 %r
}

; ============================================================================
; 64-Bit Dynamic Growable Byte Buffer (checked overflow, no i32 cap)
; ============================================================================

; API: Initialize fresh ByteBuf64 state for i64 byte counts. Release with `lml_buf64_free`.
define dso_local void @lml_buf64_init(ptr captures(none) %buf) nounwind memory(argmem: write) {
entry:
  %p0 = getelementptr %struct.LmlByteBuf64, ptr %buf, i64 0, i32 0
  %p1 = getelementptr %struct.LmlByteBuf64, ptr %buf, i64 0, i32 1
  %p2 = getelementptr %struct.LmlByteBuf64, ptr %buf, i64 0, i32 2
  store ptr null, ptr %p0, align 8
  store i64 0, ptr %p1, align 8
  store i64 0, ptr %p2, align 8
  ret void
}

; API: Release ByteBuf64 storage, not the descriptor. Existing data pointers become invalid.
define dso_local void @lml_buf64_free(ptr captures(none) %buf) nounwind {
entry:
  %p0 = getelementptr %struct.LmlByteBuf64, ptr %buf, i64 0, i32 0
  %data = load ptr, ptr %p0, align 8
  call void @lml_free(ptr %data)
  call void @lml_buf64_init(ptr %buf)
  ret void
}

; Same append contract as the 32-bit buffer, with checked i64 lengths.
; API: Reserve length + additional + one NUL with checked i64 arithmetic. Returns 1 without extending length, 0 on failure. Reload data after growth.
define dso_local i32 @lml_buf64_reserve_additional(ptr captures(none) %buf, i64 %additional) nounwind {
entry:
  %p_data = getelementptr %struct.LmlByteBuf64, ptr %buf, i64 0, i32 0
  %p_len = getelementptr %struct.LmlByteBuf64, ptr %buf, i64 0, i32 1
  %p_cap = getelementptr %struct.LmlByteBuf64, ptr %buf, i64 0, i32 2
  %len = load i64, ptr %p_len, align 8
  %cap = load i64, ptr %p_cap, align 8
  %neg_a = icmp slt i64 %additional, 0
  %neg_l = icmp slt i64 %len, 0
  %neg_c = icmp slt i64 %cap, 0
  %bad0 = or i1 %neg_a, %neg_l
  %bad = or i1 %bad0, %neg_c
  br i1 %bad, label %fail, label %calc
calc:
  %a0 = call { i64, i1 } @llvm.uadd.with.overflow.i64(i64 %len, i64 %additional)
  %need0 = extractvalue { i64, i1 } %a0, 0
  %ov0 = extractvalue { i64, i1 } %a0, 1
  %a1 = call { i64, i1 } @llvm.uadd.with.overflow.i64(i64 %need0, i64 1)
  %need = extractvalue { i64, i1 } %a1, 0
  %ov1 = extractvalue { i64, i1 } %a1, 1
  %neg_need = icmp slt i64 %need, 0
  %ova = or i1 %ov0, %ov1
  %ov = or i1 %ova, %neg_need
  br i1 %ov, label %fail, label %check_cap
check_cap:
  %fits = icmp ule i64 %need, %cap
  br i1 %fits, label %ok, label %grow
grow:
  %cap0 = icmp eq i64 %cap, 0
  %start_cap = select i1 %cap0, i64 64, i64 %cap
  br label %grow_loop
grow_loop:
  %nc = phi i64 [ %start_cap, %grow ], [ %nc_next, %grow_step ]
  %enough = icmp uge i64 %nc, %need
  br i1 %enough, label %do_realloc, label %grow_step
grow_step:
  ; Guard doubling against signed i64 overflow (> 2^62 - 1)
  %can_dbl = icmp ule i64 %nc, 4611686018427387903
  %nc2 = shl i64 %nc, 1
  %nc_next = select i1 %can_dbl, i64 %nc2, i64 %need
  br label %grow_loop
do_realloc:
  %old = load ptr, ptr %p_data, align 8
  %newp = call ptr @lml_realloc(ptr %old, i64 %nc)
  %nullp = icmp eq ptr %newp, null
  br i1 %nullp, label %fail, label %store_new
store_new:
  store ptr %newp, ptr %p_data, align 8
  store i64 %nc, ptr %p_cap, align 8
  br label %ok
ok:
  ret i32 1
fail:
  ret i32 0
}

; API: Append a single byte and maintain a trailing NUL. Check for 1 before using the new data; growth may invalidate pointers.
define dso_local i32 @lml_buf64_push_u8(ptr captures(none) %buf, i8 %b) nounwind {
entry:
  %p_data = getelementptr %struct.LmlByteBuf64, ptr %buf, i64 0, i32 0
  %p_len = getelementptr %struct.LmlByteBuf64, ptr %buf, i64 0, i32 1
  %p_cap = getelementptr %struct.LmlByteBuf64, ptr %buf, i64 0, i32 2
  %len = load i64, ptr %p_len, align 8
  %cap = load i64, ptr %p_cap, align 8
  %nonneg = icmp sge i64 %len, 0
  %sub_cap = sub i64 %cap, 2
  %fits = icmp sle i64 %len, %sub_cap
  %has_cap = icmp sge i64 %cap, 2
  %fast0 = and i1 %nonneg, %has_cap
  %fast = and i1 %fast0, %fits
  br i1 %fast, label %write_fast, label %slow
slow:
  %ok = call i32 @lml_buf64_reserve_additional(ptr %buf, i64 1)
  %fail = icmp eq i32 %ok, 0
  br i1 %fail, label %ret0, label %write_slow
write_fast:
  %data_f = load ptr, ptr %p_data, align 8
  br label %write
write_slow:
  %data_s = load ptr, ptr %p_data, align 8
  %len_s = load i64, ptr %p_len, align 8
  br label %write
write:
  %data = phi ptr [ %data_f, %write_fast ], [ %data_s, %write_slow ]
  %cur = phi i64 [ %len, %write_fast ], [ %len_s, %write_slow ]
  %dst = getelementptr i8, ptr %data, i64 %cur
  store i8 %b, ptr %dst, align 1
  %next = add i64 %cur, 1
  store i64 %next, ptr %p_len, align 8
  %nul = getelementptr i8, ptr %data, i64 %next
  store i8 0, ptr %nul, align 1
  ret i32 1
ret0:
  ret i32 0
}

; API: Append the given byte span and maintain a trailing NUL. Check for 1 before using the new data; growth may invalidate pointers.
define dso_local i32 @lml_buf64_push_bytes(ptr captures(none) %buf, ptr captures(address) %src, i64 %n) nounwind {
entry:
  %neg = icmp slt i64 %n, 0
  br i1 %neg, label %ret0, label %chk_zero
chk_zero:
  %empty = icmp eq i64 %n, 0
  br i1 %empty, label %ret1, label %chk_src
chk_src:
  %src_null = icmp eq ptr %src, null
  br i1 %src_null, label %ret0, label %chk_alias
chk_alias:
  %p_data = getelementptr %struct.LmlByteBuf64, ptr %buf, i64 0, i32 0
  %p_cap = getelementptr %struct.LmlByteBuf64, ptr %buf, i64 0, i32 2
  %old_data = load ptr, ptr %p_data, align 8
  %old_cap = load i64, ptr %p_cap, align 8
  %has_old = icmp ne ptr %old_data, null
  %pos_cap = icmp sgt i64 %old_cap, 0
  %can_alias = and i1 %has_old, %pos_cap
  br i1 %can_alias, label %calc_alias, label %res
calc_alias:
  %src_a = ptrtoaddr ptr %src to i64
  %old_a = ptrtoaddr ptr %old_data to i64
  %rel0 = sub i64 %src_a, %old_a
  %in_buf = icmp ult i64 %rel0, %old_cap
  br label %res
res:
  %aliased = phi i1 [ false, %chk_alias ], [ %in_buf, %calc_alias ]
  %rel = phi i64 [ 0, %chk_alias ], [ %rel0, %calc_alias ]
  %ok = call i32 @lml_buf64_reserve_additional(ptr %buf, i64 %n)
  %fail = icmp eq i32 %ok, 0
  br i1 %fail, label %ret0, label %write
write:
  %p_len = getelementptr %struct.LmlByteBuf64, ptr %buf, i64 0, i32 1
  %data = load ptr, ptr %p_data, align 8
  %len = load i64, ptr %p_len, align 8
  %dst = getelementptr i8, ptr %data, i64 %len
  %src_re = getelementptr i8, ptr %data, i64 %rel
  %src_eff = select i1 %aliased, ptr %src_re, ptr %src
  call void @llvm.memmove.p0.p0.i64(ptr align 1 %dst, ptr align 1 %src_eff, i64 %n, i1 false)
  %next = add i64 %len, %n
  store i64 %next, ptr %p_len, align 8
  %nul = getelementptr i8, ptr %data, i64 %next
  store i8 0, ptr %nul, align 1
  br label %ret1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; ============================================================================
; CRT-Free Math & Point Helpers
; ============================================================================

; API: Return the numeric minimum, preferring a number over one NaN and negative zero on a zero tie.
define dso_local float @lml_fmin(float %a, float %b) nounwind memory(none) {
entry:
  %better = fcmp olt float %a, %b
  %bnan = fcmp uno float %b, %b
  %take_a = or i1 %better, %bnan
  %ordinary = select i1 %take_a, float %a, float %b
  ; Equal nonzero numbers have identical bits. For zeros combine the signs.
  %eq = fcmp oeq float %a, %b
  %ai = bitcast float %a to i32
  %bi = bitcast float %b to i32
  %bits = or i32 %ai, %bi
  %tie = bitcast i32 %bits to float
  %r = select i1 %eq, float %tie, float %ordinary
  ret float %r
}

; API: Return the numeric maximum, preferring a number over one NaN and positive zero on a zero tie.
define dso_local float @lml_fmax(float %a, float %b) nounwind memory(none) {
entry:
  %better = fcmp ogt float %a, %b
  %bnan = fcmp uno float %b, %b
  %take_a = or i1 %better, %bnan
  %ordinary = select i1 %take_a, float %a, float %b
  ; Equal nonzero numbers have identical bits. For zeros combine the signs.
  %eq = fcmp oeq float %a, %b
  %ai = bitcast float %a to i32
  %bi = bitcast float %b to i32
  %bits = and i32 %ai, %bi
  %tie = bitcast i32 %bits to float
  %r = select i1 %eq, float %tie, float %ordinary
  ret float %r
}

; Ignore a lone NaN at each step. A NaN value selects the lower bound first.
; API: Clamp a float between ordered inclusive bounds; pass finite values for ordinary saturation.
define dso_local float @lml_fclamp(float %v, float %lo, float %hi) nounwind memory(none) {
  %a = call float @lml_fmax(float %v, float %lo)
  %b = call float @lml_fmin(float %a, float %hi)
  ret float %b
}

; API: FP64: Return the numeric minimum, preferring a number over one NaN and negative zero on a zero tie.
define dso_local double @lml_dmin(double %a, double %b) nounwind memory(none) {
entry:
  %better = fcmp olt double %a, %b
  %bnan = fcmp uno double %b, %b
  %take_a = or i1 %better, %bnan
  %ordinary = select i1 %take_a, double %a, double %b
  %eq = fcmp oeq double %a, %b
  %ai = bitcast double %a to i64
  %bi = bitcast double %b to i64
  %bits = or i64 %ai, %bi
  %tie = bitcast i64 %bits to double
  %r = select i1 %eq, double %tie, double %ordinary
  ret double %r
}

; API: FP64: Return the numeric maximum, preferring a number over one NaN and positive zero on a zero tie.
define dso_local double @lml_dmax(double %a, double %b) nounwind memory(none) {
entry:
  %better = fcmp ogt double %a, %b
  %bnan = fcmp uno double %b, %b
  %take_a = or i1 %better, %bnan
  %ordinary = select i1 %take_a, double %a, double %b
  %eq = fcmp oeq double %a, %b
  %ai = bitcast double %a to i64
  %bi = bitcast double %b to i64
  %bits = and i64 %ai, %bi
  %tie = bitcast i64 %bits to double
  %r = select i1 %eq, double %tie, double %ordinary
  ret double %r
}

; API: FP64: Clamp a double between ordered inclusive bounds; pass finite values for ordinary saturation.
define dso_local double @lml_dclamp(double %v, double %lo, double %hi) nounwind memory(none) {
  %a = call double @lml_dmax(double %v, double %lo)
  %b = call double @lml_dmin(double %a, double %hi)
  ret double %b
}

; API: Clamp a signed i32 to ordered inclusive limits.
define dso_local i32 @lml_iclamp(i32 %v, i32 %lo, i32 %hi) nounwind memory(none) {
  %lt = icmp slt i32 %v, %lo
  %a = select i1 %lt, i32 %lo, i32 %v
  %gt = icmp sgt i32 %a, %hi
  %b = select i1 %gt, i32 %hi, i32 %a
  ret i32 %b
}

; API: Round toward negative infinity; clamp overflow to signed i32 endpoints and map NaN to zero.
define dso_local i32 @lml_floor_f32_to_i32_saturating(float %x) nounwind memory(none) {
entry:
  %is_nan = fcmp uno float %x, %x
  br i1 %is_nan, label %ret_zero, label %chk_lo
ret_zero:
  ret i32 0
chk_lo:
  %le_min = fcmp ole float %x, -2147483648.0
  br i1 %le_min, label %ret_min, label %chk_hi
ret_min:
  ret i32 -2147483648
chk_hi:
  %ge_max = fcmp oge float %x, 2147483648.0
  br i1 %ge_max, label %ret_max, label %do_floor
ret_max:
  ret i32 2147483647
do_floor:
  %ti = fptosi float %x to i32
  %tf = sitofp i32 %ti to float
  %gt = fcmp ogt float %tf, %x
  %adj = select i1 %gt, i32 -1, i32 0
  %r = add i32 %ti, %adj
  ret i32 %r
}

; API: Round toward positive infinity; clamp overflow to signed i32 endpoints and map NaN to zero.
define dso_local i32 @lml_ceil_f32_to_i32_saturating(float %x) nounwind memory(none) {
entry:
  %is_nan = fcmp uno float %x, %x
  br i1 %is_nan, label %ret_zero, label %chk_lo
ret_zero:
  ret i32 0
chk_lo:
  %le_min = fcmp ole float %x, -2147483648.0
  br i1 %le_min, label %ret_min, label %chk_hi
ret_min:
  ret i32 -2147483648
chk_hi:
  %ge_max = fcmp oge float %x, 2147483648.0
  br i1 %ge_max, label %ret_max, label %do_ceil
ret_max:
  ret i32 2147483647
do_ceil:
  %ti = fptosi float %x to i32
  %tf = sitofp i32 %ti to float
  %lt = fcmp olt float %tf, %x
  %adj = select i1 %lt, i32 1, i32 0
  %r = add i32 %ti, %adj
  ret i32 %r
}

; API: Round ties away from zero; clamp overflow to signed i32 endpoints and map NaN to zero.
define dso_local i32 @lml_round_f32_to_i32_saturating(float %x) nounwind memory(none) {
entry:
  %is_nan = fcmp uno float %x, %x
  br i1 %is_nan, label %ret_zero, label %chk_lo
ret_zero:
  ret i32 0
chk_lo:
  %le_min = fcmp ole float %x, -2147483648.0
  br i1 %le_min, label %ret_min, label %chk_hi
ret_min:
  ret i32 -2147483648
chk_hi:
  %ge_max = fcmp oge float %x, 2147483648.0
  br i1 %ge_max, label %ret_max, label %do_round
ret_max:
  ret i32 2147483647
do_round:
  ; Exact fractional comparison avoids 0.49999997f + 0.5f == 1.0f and
  ; odd-integer + 0.5f rounding errors in [2^23, 2^24).
  %ti = fptosi float %x to i32
  %tf = sitofp i32 %ti to float
  %frac = fsub float %x, %tf
  %up = fcmp oge float %frac, 5.000000e-01
  %dn = fcmp ole float %frac, -5.000000e-01
  %a1 = select i1 %up, i32 1, i32 0
  %adj = select i1 %dn, i32 -1, i32 %a1
  %r = add i32 %ti, %adj
  ret i32 %r
}

; Packs two i32 coordinates into an x64 Win32 POINT passed by value as i64.
; API: Pack two signed i32 coordinates into the Win32 POINT ABI: x low, y high. Not a pointer or an LPARAM of two 16-bit fields.
define dso_local i64 @lml_pack_win32_point(i32 %x, i32 %y) nounwind memory(none) {
  %x64 = zext i32 %x to i64
  %y64 = zext i32 %y to i64
  %ys = shl i64 %y64, 32
  %pt = or i64 %x64, %ys
  ret i64 %pt
}

; ============================================================================
; ASCII / UTF-8 String Helpers (NUL-terminated i8*)
; ============================================================================

; API: Map ASCII A-Z to a-z; other bytes, including UTF-8 continuation bytes, pass through.
define dso_local i8 @lml_ascii_lower(i8 %c) nounwind memory(none) {
  %ge = icmp uge i8 %c, 65
  %le = icmp ule i8 %c, 90
  %is_up = and i1 %ge, %le
  %lo = add i8 %c, 32
  %r = select i1 %is_up, i8 %lo, i8 %c
  ret i8 %r
}

; API: Map ASCII a-z to A-Z and leave every other byte unchanged.
define dso_local i8 @lml_ascii_upper(i8 %c) nounwind memory(none) {
  %ge = icmp uge i8 %c, 97
  %le = icmp ule i8 %c, 122
  %is_lo = and i1 %ge, %le
  %up = sub i8 %c, 32
  %r = select i1 %is_lo, i8 %up, i8 %c
  ret i8 %r
}

; API: Count bytes up to but excluding NUL. Supply a terminated string.
define dso_local i32 @lml_str_len(ptr captures(address_is_null) %s) #2 {
entry:
  ; One extra unit distinguishes INT32_MAX from an unrepresentable length.
  %n = call i64 @lml_strnlen(ptr %s, i64 2147483648)
  %overflow = icmp ugt i64 %n, 2147483647
  %len = trunc i64 %n to i32
  %result = select i1 %overflow, i32 -1, i32 %len
  ret i32 %result
}

; API: Count up to the byte limit, stopping before the first NUL. Does not require a terminator within the bound.
define dso_local i64 @lml_strnlen(ptr captures(address_is_null) %s, i64 %max_len) #2 {
entry:
  %is_null = icmp eq ptr %s, null
  %bad_len = icmp sle i64 %max_len, 0
  %skip = or i1 %is_null, %bad_len
  br i1 %skip, label %zero, label %loop
zero:
  ret i64 0
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %step ]
  %p = getelementptr i8, ptr %s, i64 %i
  %c = load i8, ptr %p, align 1
  %end = icmp eq i8 %c, 0
  br i1 %end, label %done, label %step
step:
  %next = add nuw i64 %i, 1
  %more = icmp slt i64 %next, %max_len
  br i1 %more, label %loop, label %ret_max
done:
  ret i64 %i
ret_max:
  ret i64 %max_len
}

; API: Duplicate a terminated byte string. On success release the independent copy with `lml_free`; null means failure.
define dso_local ptr @lml_strdup(ptr captures(address_is_null) %s) #0 {
entry:
  %is_null = icmp eq ptr %s, null
  br i1 %is_null, label %ret_null, label %measure
measure:
  %i = phi i64 [ 0, %entry ], [ %next, %measure ]
  %p = getelementptr i8, ptr %s, i64 %i
  %c = load i8, ptr %p, align 1
  %end = icmp eq i8 %c, 0
  %next = add nuw i64 %i, 1
  br i1 %end, label %do_alloc, label %measure
do_alloc:
  %dst = call ptr @lml_alloc(i64 %next)
  %oom = icmp eq ptr %dst, null
  br i1 %oom, label %ret_null, label %do_copy
do_copy:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dst, ptr align 1 %s, i64 %next, i1 false)
  ret ptr %dst
ret_null:
  ret ptr null
}

; API: Return 1 for byte-equal terminated strings and 0 otherwise. No Unicode normalization.
define dso_local i32 @lml_str_eq(ptr captures(address_is_null) %a, ptr captures(address_is_null) %b) #1 {
entry:
  %an = icmp eq ptr %a, null
  %bn = icmp eq ptr %b, null
  %both = and i1 %an, %bn
  br i1 %both, label %ret1, label %chk
chk:
  %either = or i1 %an, %bn
  br i1 %either, label %ret0, label %loop
loop:
  %i = phi i64 [ 0, %chk ], [ %next, %cont ]
  %pa = getelementptr i8, ptr %a, i64 %i
  %pb = getelementptr i8, ptr %b, i64 %i
  %ca = load i8, ptr %pa, align 1
  %cb = load i8, ptr %pb, align 1
  %same = icmp eq i8 %ca, %cb
  br i1 %same, label %chk_end, label %ret0
chk_end:
  %end = icmp eq i8 %ca, 0
  br i1 %end, label %ret1, label %cont
cont:
  %next = add nuw i64 %i, 1
  br label %loop
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; API: Compare terminated bytes with ASCII case folding; 1 for equal and 0 otherwise. Not Unicode case folding.
define dso_local i32 @lml_str_eq_ascii_icase(ptr captures(address_is_null) %a, ptr captures(address_is_null) %b) nounwind memory(read) {
entry:
  %an = icmp eq ptr %a, null
  %bn = icmp eq ptr %b, null
  %both = and i1 %an, %bn
  br i1 %both, label %ret1, label %chk
chk:
  %either = or i1 %an, %bn
  br i1 %either, label %ret0, label %loop
loop:
  %i = phi i64 [ 0, %chk ], [ %next, %cont ]
  %pa = getelementptr i8, ptr %a, i64 %i
  %pb = getelementptr i8, ptr %b, i64 %i
  %ca0 = load i8, ptr %pa, align 1
  %cb0 = load i8, ptr %pb, align 1
  %ca = call i8 @lml_ascii_lower(i8 %ca0)
  %cb = call i8 @lml_ascii_lower(i8 %cb0)
  %same = icmp eq i8 %ca, %cb
  br i1 %same, label %chk_end, label %ret0
chk_end:
  %end = icmp eq i8 %ca, 0
  br i1 %end, label %ret1, label %cont
cont:
  %next = add nuw i64 %i, 1
  br label %loop
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; API: Compare terminated byte strings lexicographically; only the sign of the result is significant.
define dso_local i32 @lml_str_cmp(ptr captures(none) %a, ptr captures(none) %b) #1 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %cont ]
  %pa = getelementptr i8, ptr %a, i64 %i
  %pb = getelementptr i8, ptr %b, i64 %i
  %ca = load i8, ptr %pa, align 1
  %cb = load i8, ptr %pb, align 1
  %same = icmp eq i8 %ca, %cb
  br i1 %same, label %chk_end, label %diff
chk_end:
  %end = icmp eq i8 %ca, 0
  br i1 %end, label %ret_eq, label %cont
cont:
  %next = add nuw i64 %i, 1
  br label %loop
diff:
  %lt = icmp ult i8 %ca, %cb
  %r = select i1 %lt, i32 -1, i32 1
  ret i32 %r
ret_eq:
  ret i32 0
}

; API: Compare terminated bytes lexicographically after ASCII-only case folding. Zero denotes equality.
define dso_local i32 @lml_str_cmp_ascii_icase(ptr captures(none) %a, ptr captures(none) %b) nounwind memory(read) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %cont ]
  %pa = getelementptr i8, ptr %a, i64 %i
  %pb = getelementptr i8, ptr %b, i64 %i
  %ca0 = load i8, ptr %pa, align 1
  %cb0 = load i8, ptr %pb, align 1
  %ca = call i8 @lml_ascii_lower(i8 %ca0)
  %cb = call i8 @lml_ascii_lower(i8 %cb0)
  %same = icmp eq i8 %ca, %cb
  br i1 %same, label %chk_end, label %diff
chk_end:
  %end = icmp eq i8 %ca, 0
  br i1 %end, label %ret_eq, label %cont
cont:
  %next = add nuw i64 %i, 1
  br label %loop
diff:
  %lt = icmp ult i8 %ca, %cb
  %r = select i1 %lt, i32 -1, i32 1
  ret i32 %r
ret_eq:
  ret i32 0
}

; API: Return 1 when the terminated byte prefix matches, 0 otherwise. No case folding.
define dso_local i32 @lml_str_starts_with(ptr captures(address_is_null) %s, ptr captures(address_is_null) %pfx) nounwind memory(read) {
entry:
  %sn = icmp eq ptr %s, null
  %pn = icmp eq ptr %pfx, null
  %bad = or i1 %sn, %pn
  br i1 %bad, label %ret0, label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %pp = getelementptr i8, ptr %pfx, i64 %i
  %pc = load i8, ptr %pp, align 1
  %end = icmp eq i8 %pc, 0
  br i1 %end, label %ret1, label %cmp
cmp:
  %sp = getelementptr i8, ptr %s, i64 %i
  %sc = load i8, ptr %sp, align 1
  %same = icmp eq i8 %sc, %pc
  br i1 %same, label %next, label %ret0
next:
  %i1 = add nuw i64 %i, 1
  br label %loop
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; API: Return 1 when the terminated byte suffix matches, 0 otherwise. No case folding.
define dso_local i32 @lml_str_ends_with(ptr captures(address_is_null) %s, ptr captures(address_is_null) %sfx) nounwind memory(read) {
entry:
  %sn = icmp eq ptr %s, null
  %xn = icmp eq ptr %sfx, null
  %bad = or i1 %sn, %xn
  br i1 %bad, label %ret0, label %meas
meas:
  %sl = call i64 @lml_strnlen(ptr %s, i64 2147483648)
  %xl = call i64 @lml_strnlen(ptr %sfx, i64 2147483648)
  %lt = icmp ult i64 %sl, %xl
  %overflow = icmp ugt i64 %sl, 2147483647
  %reject = or i1 %lt, %overflow
  br i1 %reject, label %ret0, label %cmp
cmp:
  %off64 = sub i64 %sl, %xl
  %tail = getelementptr i8, ptr %s, i64 %off64
  %eq = call i32 @lml_str_eq(ptr %tail, ptr %sfx)
  ret i32 %eq
ret0:
  ret i32 0
}

; Compare exactly the same units during factorization and matching. The
; mode is constant at each public entry point, including the byte path.
define internal i16 @find_unit(ptr captures(none) %s, i64 %i, i1 %wide) nounwind memory(read) alwaysinline {
entry:
  br i1 %wide, label %utf16, label %bytes
bytes:
  %bp = getelementptr i8, ptr %s, i64 %i
  %byte = load i8, ptr %bp, align 1
  %value = zext i8 %byte to i16
  ret i16 %value
utf16:
  %wp = getelementptr i16, ptr %s, i64 %i
  %unit = load i16, ptr %wp, align 2
  %folded = call i16 @fold_bmp(i16 %unit)
  ret i16 %folded
}

; Maximal suffix and its period for one of the two alphabet orders.
; Compare the suffix at cut with the candidate at j, starting at offset k.
define internal { i64, i64 } @maximal_suffix(ptr captures(none) %s, i64 %n, i1 %wide, i1 %reverse) nounwind memory(read) {
entry:
  br label %loop
loop:
  %cut = phi i64 [ 0, %entry ], [ %cut, %equal ], [ %cut, %skip ], [ %j, %replace ]
  %j = phi i64 [ 1, %entry ], [ %next_j, %equal ], [ %beyond, %skip ], [ %succ, %replace ]
  %k = phi i64 [ 0, %entry ], [ %next_k, %equal ], [ 0, %skip ], [ 0, %replace ]
  %period = phi i64 [ 1, %entry ], [ %period, %equal ], [ %span, %skip ], [ 1, %replace ]
  %right = add i64 %j, %k
  %more = icmp ult i64 %right, %n
  br i1 %more, label %compare, label %done
compare:
  %left = add i64 %cut, %k
  %a = call i16 @find_unit(ptr %s, i64 %left, i1 %wide)
  %b = call i16 @find_unit(ptr %s, i64 %right, i1 %wide)
  %same = icmp eq i16 %a, %b
  br i1 %same, label %equal, label %different
equal:
  %matched = add i64 %k, 1
  %cycle = icmp eq i64 %matched, %period
  %after = add i64 %j, %period
  %next_j = select i1 %cycle, i64 %after, i64 %j
  %next_k = select i1 %cycle, i64 0, i64 %matched
  br label %loop
different:
  %smaller = icmp ult i16 %b, %a
  %keep = xor i1 %smaller, %reverse
  br i1 %keep, label %skip, label %replace
skip:
  %beyond = add i64 %right, 1
  %span = sub i64 %beyond, %cut
  br label %loop
replace:
  %succ = add i64 %j, 1
  br label %loop
done:
  %r0 = insertvalue { i64, i64 } poison, i64 %cut, 0
  %r = insertvalue { i64, i64 } %r0, i64 %period, 1
  ret { i64, i64 } %r
}

; Start with a direct scan. Switch to Crochemore-Perrin Two-Way search
; once unsuccessful comparisons have matched more than hl units in total.
; The scan visits at most hl windows and overshoots by at most nl units.
define internal i32 @find_units(ptr captures(none) %hay, i64 %hl, ptr captures(none) %needle, i64 %nl, i1 %wide) nounwind memory(read) alwaysinline {
entry:
  %overflow = icmp ugt i64 %hl, 2147483647
  %longer = icmp ugt i64 %nl, %hl
  %invalid = or i1 %overflow, %longer
  br i1 %invalid, label %not_found, label %choose
choose:
  %limit = sub i64 %hl, %nl
  %empty = icmp eq i64 %nl, 0
  br i1 %empty, label %zero, label %start
zero:
  ret i32 0
start:
  %first = call i16 @find_unit(ptr %needle, i64 0, i1 %wide)
  br label %scan
scan:
  %base = phi i64 [ 0, %start ], [ %succ, %advance ]
  %spent = phi i64 [ 0, %start ], [ %total, %advance ]
  %candidate = call i16 @find_unit(ptr %hay, i64 %base, i1 %wide)
  %hit = icmp eq i16 %candidate, %first
  br i1 %hit, label %test, label %advance
test:
  %offset = phi i64 [ 1, %scan ], [ %inc, %compare ]
  %all = icmp eq i64 %offset, %nl
  br i1 %all, label %direct, label %compare
compare:
  %abs = add i64 %base, %offset
  %hc = call i16 @find_unit(ptr %hay, i64 %abs, i1 %wide)
  %nc = call i16 @find_unit(ptr %needle, i64 %offset, i1 %wide)
  %match = icmp eq i16 %hc, %nc
  %inc = add i64 %offset, 1
  br i1 %match, label %test, label %charge
direct:
  %result = trunc i64 %base to i32
  ret i32 %result
charge:
  %cost = add i64 %spent, %offset
  %expensive = icmp ugt i64 %cost, %hl
  br i1 %expensive, label %factor, label %advance
advance:
  %total = phi i64 [ %spent, %scan ], [ %cost, %charge ]
  %succ = add i64 %base, 1
  %more = icmp ule i64 %succ, %limit
  br i1 %more, label %scan, label %not_found
factor:
  %resume = add i64 %base, 1
  %a = call { i64, i64 } @maximal_suffix(ptr %needle, i64 %nl, i1 %wide, i1 false)
  %b = call { i64, i64 } @maximal_suffix(ptr %needle, i64 %nl, i1 %wide, i1 true)
  %ca = extractvalue { i64, i64 } %a, 0
  %cb = extractvalue { i64, i64 } %b, 0
  %later = icmp ugt i64 %cb, %ca
  %chosen = select i1 %later, { i64, i64 } %b, { i64, i64 } %a
  %split = extractvalue { i64, i64 } %chosen, 0
  %period = extractvalue { i64, i64 } %chosen, 1
  %overlap = sub i64 %nl, %period
  br label %prefix
prefix:
  %t = phi i64 [ 0, %factor ], [ %t1, %check ]
  %complete = icmp eq i64 %t, %split
  br i1 %complete, label %ready, label %check
check:
  %shifted = add i64 %t, %period
  %u = call i16 @find_unit(ptr %needle, i64 %t, i1 %wide)
  %v = call i16 @find_unit(ptr %needle, i64 %shifted, i1 %wide)
  %same = icmp eq i16 %u, %v
  %t1 = add i64 %t, 1
  br i1 %same, label %prefix, label %aperiodic
aperiodic:
  ; The right-hand period does not extend to the whole pattern.
  %suffix = sub i64 %nl, %split
  %after = add i64 %suffix, 1
  %left_longer = icmp ugt i64 %split, %after
  %skip = select i1 %left_longer, i64 %split, i64 %after
  br label %ready
ready:
  %step = phi i64 [ %period, %prefix ], [ %skip, %aperiodic ]
  %reuse = phi i64 [ %overlap, %prefix ], [ 0, %aperiodic ]
  br label %window
window:
  %i = phi i64 [ %resume, %ready ], [ %next, %mismatch ], [ %slide, %shift ]
  %known = phi i64 [ 0, %ready ], [ 0, %mismatch ], [ %reuse, %shift ]
  %in_range = icmp ule i64 %i, %limit
  %past = icmp ugt i64 %known, %split
  %begin = select i1 %past, i64 %known, i64 %split
  br i1 %in_range, label %forward, label %not_found
forward:
  %j = phi i64 [ %begin, %window ], [ %j1, %right ]
  %matched = icmp eq i64 %j, %nl
  br i1 %matched, label %backward, label %right
right:
  %pos = add i64 %i, %j
  %h = call i16 @find_unit(ptr %hay, i64 %pos, i1 %wide)
  %n = call i16 @find_unit(ptr %needle, i64 %j, i1 %wide)
  %eq = icmp eq i16 %h, %n
  %j1 = add i64 %j, 1
  br i1 %eq, label %forward, label %mismatch
mismatch:
  %delta = sub i64 %j1, %split
  %next = add i64 %i, %delta
  br label %window
backward:
  %k = phi i64 [ %split, %forward ], [ %prev, %left ]
  %done = icmp ule i64 %k, %known
  br i1 %done, label %found, label %left
left:
  %prev = sub i64 %k, 1
  %at = add i64 %i, %prev
  %hv = call i16 @find_unit(ptr %hay, i64 %at, i1 %wide)
  %nv = call i16 @find_unit(ptr %needle, i64 %prev, i1 %wide)
  %equal = icmp eq i16 %hv, %nv
  br i1 %equal, label %backward, label %shift
shift:
  %slide = add i64 %i, %step
  br label %window
found:
  %index = trunc i64 %i to i32
  ret i32 %index
not_found:
  ret i32 -1
}

; API: Locate the first exact byte substring. Return a byte offset or -1 when absent.
define dso_local i32 @lml_str_find(ptr captures(address_is_null) %hay, ptr captures(address_is_null) %needle) nounwind memory(read) {
entry:
  %hn = icmp eq ptr %hay, null
  %nn = icmp eq ptr %needle, null
  %bad = or i1 %hn, %nn
  br i1 %bad, label %not_found, label %meas
meas:
  %hl = call i64 @lml_strnlen(ptr %hay, i64 2147483648)
  %nl = call i64 @lml_strnlen(ptr %needle, i64 2147483648)
  %result = call i32 @find_units(ptr %hay, i64 %hl, ptr %needle, i64 %nl, i1 false)
  ret i32 %result
not_found:
  ret i32 -1
}

; API: Copy a terminated string into caller-owned storage. Capacity counts bytes including room for the NUL. Allow for truncation.
define dso_local i32 @lml_str_copy(ptr captures(none) %dst, i32 %cap, ptr captures(address_is_null) %src) nounwind memory(argmem: readwrite) {
entry:
  %bad = icmp sle i32 %cap, 0
  br i1 %bad, label %ret0, label %measure
measure:
  %bound = zext i32 %cap to i64
  %n = call i64 @lml_strnlen(ptr %src, i64 %bound)
  %cut = icmp eq i64 %n, %bound
  %max = sub i64 %bound, 1
  br i1 %cut, label %boundary, label %copy
boundary:
  ; A continuation byte at the cut belongs to the preceding code point.
  %i = phi i64 [ %max, %measure ], [ %prev, %boundary ]
  %p = getelementptr i8, ptr %src, i64 %i
  %c = load i8, ptr %p, align 1
  %prefix = and i8 %c, -64
  %cont = icmp eq i8 %prefix, -128
  %more = icmp ne i64 %i, 0
  %back = and i1 %cont, %more
  %prev = sub i64 %i, 1
  br i1 %back, label %boundary, label %copy
copy:
  %count = phi i64 [ %n, %measure ], [ %i, %boundary ]
  call void @llvm.memmove.p0.p0.i64(ptr %dst, ptr %src, i64 %count, i1 false)
  %end = getelementptr i8, ptr %dst, i64 %count
  store i8 0, ptr %end, align 1
  %result = trunc i64 %count to i32
  ret i32 %result
ret0:
  ret i32 0
}

; API: Append a terminated string into caller-owned storage. Capacity counts bytes including room for the NUL. Allow for truncation.
define dso_local i32 @lml_str_append(ptr captures(address_is_null) %dst, i32 %cap, ptr captures(address_is_null) %src) nounwind memory(argmem: readwrite) {
entry:
  %invalid = icmp sle i32 %cap, 0
  %null = icmp eq ptr %dst, null
  %bad = or i1 %invalid, %null
  br i1 %bad, label %ret0, label %measure
measure:
  %bound = zext i32 %cap to i64
  %idx = call i64 @lml_strnlen(ptr %dst, i64 %bound)
  %cur = trunc i64 %idx to i32
  %terminated = icmp ult i32 %cur, %cap
  br i1 %terminated, label %append, label %done
append:
  %rem = sub i32 %cap, %cur
  %dp = getelementptr i8, ptr %dst, i64 %idx
  %added = call i32 @lml_str_copy(ptr %dp, i32 %rem, ptr %src)
  %tot = add i32 %cur, %added
  ret i32 %tot
done:
  ret i32 %cur
ret0:
  ret i32 0
}

; API: Remove surrounding whitespace in a writable terminated byte string; the contents may move.
define dso_local void @lml_str_trim_inplace(ptr %s) nounwind memory(argmem: readwrite) {
entry:
  %len = call i32 @lml_str_len(ptr %s)
  %empty = icmp sle i32 %len, 0
  br i1 %empty, label %done, label %find_s
find_s:
  %st = phi i32 [ 0, %entry ], [ %st1, %skip_s ]
  %at_end = icmp sge i32 %st, %len
  br i1 %at_end, label %clear, label %chk_s
chk_s:
  %sidx = sext i32 %st to i64
  %sp = getelementptr i8, ptr %s, i64 %sidx
  %c = load i8, ptr %sp, align 1
  %ws = icmp ule i8 %c, 32
  br i1 %ws, label %skip_s, label %find_e
skip_s:
  %st1 = add i32 %st, 1
  br label %find_s
clear:
  store i8 0, ptr %s, align 1
  ret void
find_e:
  %en = phi i32 [ %len, %chk_s ], [ %en1, %skip_e ]
  %en1 = sub i32 %en, 1
  %eidx = sext i32 %en1 to i64
  %ep = getelementptr i8, ptr %s, i64 %eidx
  %ec = load i8, ptr %ep, align 1
  %ews = icmp ule i8 %ec, 32
  %gt = icmp sgt i32 %en1, %st
  %keep = and i1 %ews, %gt
  br i1 %keep, label %skip_e, label %finish
skip_e:
  br label %find_e
finish:
  %newlen = sub i32 %en, %st
  %need_mv = icmp sgt i32 %st, 0
  br i1 %need_mv, label %do_mv, label %term
do_mv:
  %st64 = sext i32 %st to i64
  %nl64 = sext i32 %newlen to i64
  %src = getelementptr i8, ptr %s, i64 %st64
  %mv = call ptr @memmove(ptr %s, ptr %src, i64 %nl64)
  br label %term
term:
  %tidx = sext i32 %newlen to i64
  %tp = getelementptr i8, ptr %s, i64 %tidx
  store i8 0, ptr %tp, align 1
  br label %done
done:
  ret void
}

; ============================================================================
; UTF-16 String Helpers (NUL-terminated i16*, surrogate-safe copy)
; ============================================================================

define internal i64 @lml_wstrnlen(ptr captures(address_is_null) %s, i64 %max_len) #1 {
entry:
  %is_null = icmp eq ptr %s, null
  %bad_len = icmp sle i64 %max_len, 0
  %skip = or i1 %is_null, %bad_len
  br i1 %skip, label %zero, label %loop
zero:
  ret i64 0
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %step ]
  %p = getelementptr i16, ptr %s, i64 %i
  %c = load i16, ptr %p, align 2
  %end = icmp eq i16 %c, 0
  br i1 %end, label %done, label %step
step:
  %next = add nuw i64 %i, 1
  %more = icmp slt i64 %next, %max_len
  br i1 %more, label %loop, label %ret_max
done:
  ret i64 %i
ret_max:
  ret i64 %max_len
}

; API: Count UTF-16 code units before NUL, not bytes or Unicode scalar values.
define dso_local i32 @lml_wstr_len(ptr captures(address_is_null) %s) nounwind memory(read) {
entry:
  ; One extra unit distinguishes INT32_MAX from an unrepresentable length.
  %n = call i64 @lml_wstrnlen(ptr %s, i64 2147483648)
  %overflow = icmp ugt i64 %n, 2147483647
  %len = trunc i64 %n to i32
  %result = select i1 %overflow, i32 -1, i32 %len
  ret i32 %result
}

; API: Return 1 for equal terminated UTF-16 sequences, 0 otherwise. No normalization.
define dso_local i32 @lml_wstr_eq(ptr captures(address_is_null) %a, ptr captures(address_is_null) %b) nounwind memory(read) {
entry:
  %an = icmp eq ptr %a, null
  %bn = icmp eq ptr %b, null
  %both = and i1 %an, %bn
  br i1 %both, label %ret1, label %chk
chk:
  %either = or i1 %an, %bn
  br i1 %either, label %ret0, label %loop
loop:
  %i = phi i64 [ 0, %chk ], [ %next, %cont ]
  %pa = getelementptr i16, ptr %a, i64 %i
  %pb = getelementptr i16, ptr %b, i64 %i
  %ca = load i16, ptr %pa, align 2
  %cb = load i16, ptr %pb, align 2
  %same = icmp eq i16 %ca, %cb
  br i1 %same, label %chk_end, label %ret0
chk_end:
  %end = icmp eq i16 %ca, 0
  br i1 %end, label %ret1, label %cont
cont:
  %next = add nuw i64 %i, 1
  br label %loop
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; API: Uppercase a single ASCII letter stored in i16. Non-ASCII code units are unchanged.
define dso_local i16 @lml_wch_upper_ascii(i16 %c) nounwind memory(none) {
  %ge = icmp uge i16 %c, 97
  %le = icmp ule i16 %c, 122
  %is_lo = and i1 %ge, %le
  %up = sub i16 %c, 32
  %r = select i1 %is_lo, i16 %up, i16 %c
  ret i16 %r
}

; Unicode 17 BMP mappings derived from Python str.lower and str.casefold.
; bmp_lower contains single-unit lowercase changes outside ASCII.
; bmp_fold_extra contains single-unit folds of already lowercase characters.
; Expanding folds keep the lowercase unit, preserving source offsets.
; Rows are inclusive first, last, signed delta (mod 65536), stride minus one.
@bmp_lower = private unnamed_addr constant [172 x [4 x i16]] [
  [4 x i16] [i16 192, i16 214, i16 32, i16 0],
  [4 x i16] [i16 216, i16 222, i16 32, i16 0],
  [4 x i16] [i16 256, i16 302, i16 1, i16 1],
  [4 x i16] [i16 306, i16 310, i16 1, i16 1],
  [4 x i16] [i16 313, i16 327, i16 1, i16 1],
  [4 x i16] [i16 330, i16 374, i16 1, i16 1],
  [4 x i16] [i16 376, i16 376, i16 -121, i16 0],
  [4 x i16] [i16 377, i16 381, i16 1, i16 1],
  [4 x i16] [i16 385, i16 385, i16 210, i16 0],
  [4 x i16] [i16 386, i16 388, i16 1, i16 1],
  [4 x i16] [i16 390, i16 390, i16 206, i16 0],
  [4 x i16] [i16 391, i16 391, i16 1, i16 0],
  [4 x i16] [i16 393, i16 394, i16 205, i16 0],
  [4 x i16] [i16 395, i16 395, i16 1, i16 0],
  [4 x i16] [i16 398, i16 398, i16 79, i16 0],
  [4 x i16] [i16 399, i16 399, i16 202, i16 0],
  [4 x i16] [i16 400, i16 400, i16 203, i16 0],
  [4 x i16] [i16 401, i16 401, i16 1, i16 0],
  [4 x i16] [i16 403, i16 403, i16 205, i16 0],
  [4 x i16] [i16 404, i16 404, i16 207, i16 0],
  [4 x i16] [i16 406, i16 406, i16 211, i16 0],
  [4 x i16] [i16 407, i16 407, i16 209, i16 0],
  [4 x i16] [i16 408, i16 408, i16 1, i16 0],
  [4 x i16] [i16 412, i16 412, i16 211, i16 0],
  [4 x i16] [i16 413, i16 413, i16 213, i16 0],
  [4 x i16] [i16 415, i16 415, i16 214, i16 0],
  [4 x i16] [i16 416, i16 420, i16 1, i16 1],
  [4 x i16] [i16 422, i16 422, i16 218, i16 0],
  [4 x i16] [i16 423, i16 423, i16 1, i16 0],
  [4 x i16] [i16 425, i16 425, i16 218, i16 0],
  [4 x i16] [i16 428, i16 428, i16 1, i16 0],
  [4 x i16] [i16 430, i16 430, i16 218, i16 0],
  [4 x i16] [i16 431, i16 431, i16 1, i16 0],
  [4 x i16] [i16 433, i16 434, i16 217, i16 0],
  [4 x i16] [i16 435, i16 437, i16 1, i16 1],
  [4 x i16] [i16 439, i16 439, i16 219, i16 0],
  [4 x i16] [i16 440, i16 440, i16 1, i16 0],
  [4 x i16] [i16 444, i16 444, i16 1, i16 0],
  [4 x i16] [i16 452, i16 452, i16 2, i16 0],
  [4 x i16] [i16 453, i16 453, i16 1, i16 0],
  [4 x i16] [i16 455, i16 455, i16 2, i16 0],
  [4 x i16] [i16 456, i16 456, i16 1, i16 0],
  [4 x i16] [i16 458, i16 458, i16 2, i16 0],
  [4 x i16] [i16 459, i16 475, i16 1, i16 1],
  [4 x i16] [i16 478, i16 494, i16 1, i16 1],
  [4 x i16] [i16 497, i16 497, i16 2, i16 0],
  [4 x i16] [i16 498, i16 500, i16 1, i16 1],
  [4 x i16] [i16 502, i16 502, i16 -97, i16 0],
  [4 x i16] [i16 503, i16 503, i16 -56, i16 0],
  [4 x i16] [i16 504, i16 542, i16 1, i16 1],
  [4 x i16] [i16 544, i16 544, i16 -130, i16 0],
  [4 x i16] [i16 546, i16 562, i16 1, i16 1],
  [4 x i16] [i16 570, i16 570, i16 10795, i16 0],
  [4 x i16] [i16 571, i16 571, i16 1, i16 0],
  [4 x i16] [i16 573, i16 573, i16 -163, i16 0],
  [4 x i16] [i16 574, i16 574, i16 10792, i16 0],
  [4 x i16] [i16 577, i16 577, i16 1, i16 0],
  [4 x i16] [i16 579, i16 579, i16 -195, i16 0],
  [4 x i16] [i16 580, i16 580, i16 69, i16 0],
  [4 x i16] [i16 581, i16 581, i16 71, i16 0],
  [4 x i16] [i16 582, i16 590, i16 1, i16 1],
  [4 x i16] [i16 880, i16 882, i16 1, i16 1],
  [4 x i16] [i16 886, i16 886, i16 1, i16 0],
  [4 x i16] [i16 895, i16 895, i16 116, i16 0],
  [4 x i16] [i16 902, i16 902, i16 38, i16 0],
  [4 x i16] [i16 904, i16 906, i16 37, i16 0],
  [4 x i16] [i16 908, i16 908, i16 64, i16 0],
  [4 x i16] [i16 910, i16 911, i16 63, i16 0],
  [4 x i16] [i16 913, i16 929, i16 32, i16 0],
  [4 x i16] [i16 931, i16 939, i16 32, i16 0],
  [4 x i16] [i16 975, i16 975, i16 8, i16 0],
  [4 x i16] [i16 984, i16 1006, i16 1, i16 1],
  [4 x i16] [i16 1012, i16 1012, i16 -60, i16 0],
  [4 x i16] [i16 1015, i16 1015, i16 1, i16 0],
  [4 x i16] [i16 1017, i16 1017, i16 -7, i16 0],
  [4 x i16] [i16 1018, i16 1018, i16 1, i16 0],
  [4 x i16] [i16 1021, i16 1023, i16 -130, i16 0],
  [4 x i16] [i16 1024, i16 1039, i16 80, i16 0],
  [4 x i16] [i16 1040, i16 1071, i16 32, i16 0],
  [4 x i16] [i16 1120, i16 1152, i16 1, i16 1],
  [4 x i16] [i16 1162, i16 1214, i16 1, i16 1],
  [4 x i16] [i16 1216, i16 1216, i16 15, i16 0],
  [4 x i16] [i16 1217, i16 1229, i16 1, i16 1],
  [4 x i16] [i16 1232, i16 1326, i16 1, i16 1],
  [4 x i16] [i16 1329, i16 1366, i16 48, i16 0],
  [4 x i16] [i16 4256, i16 4293, i16 7264, i16 0],
  [4 x i16] [i16 4295, i16 4295, i16 7264, i16 0],
  [4 x i16] [i16 4301, i16 4301, i16 7264, i16 0],
  [4 x i16] [i16 5024, i16 5103, i16 -26672, i16 0],
  [4 x i16] [i16 5104, i16 5109, i16 8, i16 0],
  [4 x i16] [i16 7305, i16 7305, i16 1, i16 0],
  [4 x i16] [i16 7312, i16 7354, i16 -3008, i16 0],
  [4 x i16] [i16 7357, i16 7359, i16 -3008, i16 0],
  [4 x i16] [i16 7680, i16 7828, i16 1, i16 1],
  [4 x i16] [i16 7838, i16 7838, i16 -7615, i16 0],
  [4 x i16] [i16 7840, i16 7934, i16 1, i16 1],
  [4 x i16] [i16 7944, i16 7951, i16 -8, i16 0],
  [4 x i16] [i16 7960, i16 7965, i16 -8, i16 0],
  [4 x i16] [i16 7976, i16 7983, i16 -8, i16 0],
  [4 x i16] [i16 7992, i16 7999, i16 -8, i16 0],
  [4 x i16] [i16 8008, i16 8013, i16 -8, i16 0],
  [4 x i16] [i16 8025, i16 8031, i16 -8, i16 1],
  [4 x i16] [i16 8040, i16 8047, i16 -8, i16 0],
  [4 x i16] [i16 8072, i16 8079, i16 -8, i16 0],
  [4 x i16] [i16 8088, i16 8095, i16 -8, i16 0],
  [4 x i16] [i16 8104, i16 8111, i16 -8, i16 0],
  [4 x i16] [i16 8120, i16 8121, i16 -8, i16 0],
  [4 x i16] [i16 8122, i16 8123, i16 -74, i16 0],
  [4 x i16] [i16 8124, i16 8124, i16 -9, i16 0],
  [4 x i16] [i16 8136, i16 8139, i16 -86, i16 0],
  [4 x i16] [i16 8140, i16 8140, i16 -9, i16 0],
  [4 x i16] [i16 8152, i16 8153, i16 -8, i16 0],
  [4 x i16] [i16 8154, i16 8155, i16 -100, i16 0],
  [4 x i16] [i16 8168, i16 8169, i16 -8, i16 0],
  [4 x i16] [i16 8170, i16 8171, i16 -112, i16 0],
  [4 x i16] [i16 8172, i16 8172, i16 -7, i16 0],
  [4 x i16] [i16 8184, i16 8185, i16 -128, i16 0],
  [4 x i16] [i16 8186, i16 8187, i16 -126, i16 0],
  [4 x i16] [i16 8188, i16 8188, i16 -9, i16 0],
  [4 x i16] [i16 8486, i16 8486, i16 -7517, i16 0],
  [4 x i16] [i16 8490, i16 8490, i16 -8383, i16 0],
  [4 x i16] [i16 8491, i16 8491, i16 -8262, i16 0],
  [4 x i16] [i16 8498, i16 8498, i16 28, i16 0],
  [4 x i16] [i16 8544, i16 8559, i16 16, i16 0],
  [4 x i16] [i16 8579, i16 8579, i16 1, i16 0],
  [4 x i16] [i16 9398, i16 9423, i16 26, i16 0],
  [4 x i16] [i16 11264, i16 11311, i16 48, i16 0],
  [4 x i16] [i16 11360, i16 11360, i16 1, i16 0],
  [4 x i16] [i16 11362, i16 11362, i16 -10743, i16 0],
  [4 x i16] [i16 11363, i16 11363, i16 -3814, i16 0],
  [4 x i16] [i16 11364, i16 11364, i16 -10727, i16 0],
  [4 x i16] [i16 11367, i16 11371, i16 1, i16 1],
  [4 x i16] [i16 11373, i16 11373, i16 -10780, i16 0],
  [4 x i16] [i16 11374, i16 11374, i16 -10749, i16 0],
  [4 x i16] [i16 11375, i16 11375, i16 -10783, i16 0],
  [4 x i16] [i16 11376, i16 11376, i16 -10782, i16 0],
  [4 x i16] [i16 11378, i16 11378, i16 1, i16 0],
  [4 x i16] [i16 11381, i16 11381, i16 1, i16 0],
  [4 x i16] [i16 11390, i16 11391, i16 -10815, i16 0],
  [4 x i16] [i16 11392, i16 11490, i16 1, i16 1],
  [4 x i16] [i16 11499, i16 11501, i16 1, i16 1],
  [4 x i16] [i16 11506, i16 11506, i16 1, i16 0],
  [4 x i16] [i16 42560, i16 42604, i16 1, i16 1],
  [4 x i16] [i16 42624, i16 42650, i16 1, i16 1],
  [4 x i16] [i16 42786, i16 42798, i16 1, i16 1],
  [4 x i16] [i16 42802, i16 42862, i16 1, i16 1],
  [4 x i16] [i16 42873, i16 42875, i16 1, i16 1],
  [4 x i16] [i16 42877, i16 42877, i16 30204, i16 0],
  [4 x i16] [i16 42878, i16 42886, i16 1, i16 1],
  [4 x i16] [i16 42891, i16 42891, i16 1, i16 0],
  [4 x i16] [i16 42893, i16 42893, i16 23256, i16 0],
  [4 x i16] [i16 42896, i16 42898, i16 1, i16 1],
  [4 x i16] [i16 42902, i16 42920, i16 1, i16 1],
  [4 x i16] [i16 42922, i16 42922, i16 23228, i16 0],
  [4 x i16] [i16 42923, i16 42923, i16 23217, i16 0],
  [4 x i16] [i16 42924, i16 42924, i16 23221, i16 0],
  [4 x i16] [i16 42925, i16 42925, i16 23231, i16 0],
  [4 x i16] [i16 42926, i16 42926, i16 23228, i16 0],
  [4 x i16] [i16 42928, i16 42928, i16 23278, i16 0],
  [4 x i16] [i16 42929, i16 42929, i16 23254, i16 0],
  [4 x i16] [i16 42930, i16 42930, i16 23275, i16 0],
  [4 x i16] [i16 42931, i16 42931, i16 928, i16 0],
  [4 x i16] [i16 42932, i16 42946, i16 1, i16 1],
  [4 x i16] [i16 42948, i16 42948, i16 -48, i16 0],
  [4 x i16] [i16 42949, i16 42949, i16 23229, i16 0],
  [4 x i16] [i16 42950, i16 42950, i16 30152, i16 0],
  [4 x i16] [i16 42951, i16 42953, i16 1, i16 1],
  [4 x i16] [i16 42955, i16 42955, i16 23193, i16 0],
  [4 x i16] [i16 42956, i16 42970, i16 1, i16 1],
  [4 x i16] [i16 42972, i16 42972, i16 22975, i16 0],
  [4 x i16] [i16 42997, i16 42997, i16 1, i16 0],
  [4 x i16] [i16 65313, i16 65338, i16 32, i16 0]
], align 2

@bmp_fold_extra = private unnamed_addr constant [23 x [4 x i16]] [
  [4 x i16] [i16 181, i16 181, i16 775, i16 0],
  [4 x i16] [i16 383, i16 383, i16 -268, i16 0],
  [4 x i16] [i16 837, i16 837, i16 116, i16 0],
  [4 x i16] [i16 962, i16 962, i16 1, i16 0],
  [4 x i16] [i16 976, i16 976, i16 -30, i16 0],
  [4 x i16] [i16 977, i16 977, i16 -25, i16 0],
  [4 x i16] [i16 981, i16 981, i16 -15, i16 0],
  [4 x i16] [i16 982, i16 982, i16 -22, i16 0],
  [4 x i16] [i16 1008, i16 1008, i16 -54, i16 0],
  [4 x i16] [i16 1009, i16 1009, i16 -48, i16 0],
  [4 x i16] [i16 1013, i16 1013, i16 -64, i16 0],
  [4 x i16] [i16 5112, i16 5117, i16 -8, i16 0],
  [4 x i16] [i16 7296, i16 7296, i16 -6222, i16 0],
  [4 x i16] [i16 7297, i16 7297, i16 -6221, i16 0],
  [4 x i16] [i16 7298, i16 7298, i16 -6212, i16 0],
  [4 x i16] [i16 7299, i16 7300, i16 -6210, i16 0],
  [4 x i16] [i16 7301, i16 7301, i16 -6211, i16 0],
  [4 x i16] [i16 7302, i16 7302, i16 -6204, i16 0],
  [4 x i16] [i16 7303, i16 7303, i16 -6180, i16 0],
  [4 x i16] [i16 7304, i16 7304, i16 -30269, i16 0],
  [4 x i16] [i16 7835, i16 7835, i16 -58, i16 0],
  [4 x i16] [i16 8126, i16 8126, i16 -7173, i16 0],
  [4 x i16] [i16 43888, i16 43967, i16 26672, i16 0]
], align 2

define internal i16 @map_bmp(i16 %c, ptr captures(none) %rows, i32 %count) nounwind memory(read) {
entry:
  br label %search
search:
  %lo = phi i32 [ 0, %entry ], [ %next, %advance ]
  %hi = phi i32 [ %count, %entry ], [ %end, %advance ]
  %empty = icmp eq i32 %lo, %hi
  br i1 %empty, label %same, label %check
check:
  %sum = add i32 %lo, %hi
  %mid = lshr i32 %sum, 1
  %row = getelementptr [4 x i16], ptr %rows, i32 %mid
  %first = load i16, ptr %row, align 2
  %p1 = getelementptr i16, ptr %row, i32 1
  %last = load i16, ptr %p1, align 2
  %left = icmp ult i16 %c, %first
  %right = icmp ugt i16 %c, %last
  %outside = or i1 %left, %right
  br i1 %outside, label %advance, label %match
advance:
  %after = add i32 %mid, 1
  %next = select i1 %left, i32 %lo, i32 %after
  %end = select i1 %left, i32 %mid, i32 %hi
  br label %search
match:
  %p2 = getelementptr i16, ptr %row, i32 2
  %p3 = getelementptr i16, ptr %row, i32 3
  %delta = load i16, ptr %p2, align 2
  %mask = load i16, ptr %p3, align 2
  %offset = sub i16 %c, %first
  %skip = and i16 %offset, %mask
  %hit = icmp eq i16 %skip, 0
  %mapped = add i16 %c, %delta
  %result = select i1 %hit, i16 %mapped, i16 %c
  ret i16 %result
same:
  ret i16 %c
}

define internal i16 @lower_bmp(i16 %c) nounwind memory(none) {
entry:
  %ascii = icmp ult i16 %c, 128
  br i1 %ascii, label %fast, label %lookup
fast:
  %offset = sub i16 %c, 65
  %upper = icmp ult i16 %offset, 26
  %lower = add i16 %c, 32
  %out = select i1 %upper, i16 %lower, i16 %c
  ret i16 %out
lookup:
  %mapped = call i16 @map_bmp(i16 %c, ptr @bmp_lower, i32 172)
  ret i16 %mapped
}

define internal i16 @fold_bmp(i16 %c) nounwind memory(none) {
entry:
  %lower = call i16 @lower_bmp(i16 %c)
  %ascii = icmp ult i16 %c, 128
  br i1 %ascii, label %done, label %extra
extra:
  %fold = call i16 @map_bmp(i16 %lower, ptr @bmp_fold_extra, i32 23)
  ret i16 %fold
done:
  ret i16 %lower
}

; API: Lowercase UTF-16 units into bounded storage. Use the returned length; no trailing NUL is appended.
define dso_local i32 @lml_wstr_lower_bmp_into(ptr captures(address_is_null) %src, i32 %len, ptr captures(address_is_null) %dst, i32 %cap) nounwind memory(argmem: readwrite) {
entry:
  %bad1 = icmp sle i32 %len, 0
  %bad2 = icmp sle i32 %cap, 0
  %bad3 = icmp eq ptr %src, null
  %bad4 = icmp eq ptr %dst, null
  %ba = or i1 %bad1, %bad2
  %bb = or i1 %bad3, %bad4
  %bad = or i1 %ba, %bb
  br i1 %bad, label %zero, label %check
check:
  %truncated = icmp sgt i32 %len, %cap
  %length = zext i32 %len to i64
  br i1 %truncated, label %adjust, label %start
adjust:
  %limit = zext i32 %cap to i64
  %safe = call i64 @wide_prefix(ptr %src, i64 %limit)
  br label %start
start:
  %count = phi i64 [ %length, %check ], [ %safe, %adjust ]
  br label %loop
loop:
  %i = phi i64 [ 0, %start ], [ %next, %convert ]
  %end = icmp eq i64 %i, %count
  br i1 %end, label %done, label %convert
convert:
  %sp = getelementptr i16, ptr %src, i64 %i
  %c = load i16, ptr %sp, align 2
  %lower = call i16 @lower_bmp(i16 %c)
  %dp = getelementptr i16, ptr %dst, i64 %i
  store i16 %lower, ptr %dp, align 2
  %next = add i64 %i, 1
  br label %loop
done:
  %result = trunc i64 %count to i32
  ret i32 %result
zero:
  ret i32 0
}

; API: Return 1 on case-insensitive UTF-16 equality, folding one BMP unit at a time without expanding characters.
define dso_local i32 @lml_wstr_eq_bmp_icase(ptr captures(address_is_null) %a, ptr captures(address_is_null) %b) nounwind memory(read) {
entry:
  %an = icmp eq ptr %a, null
  %bn = icmp eq ptr %b, null
  %both = and i1 %an, %bn
  br i1 %both, label %ret1, label %chk
chk:
  %either = or i1 %an, %bn
  br i1 %either, label %ret0, label %loop
loop:
  %i = phi i64 [ 0, %chk ], [ %next, %cont ]
  %pa = getelementptr i16, ptr %a, i64 %i
  %pb = getelementptr i16, ptr %b, i64 %i
  %ca0 = load i16, ptr %pa, align 2
  %cb0 = load i16, ptr %pb, align 2
  %ca = call i16 @fold_bmp(i16 %ca0)
  %cb = call i16 @fold_bmp(i16 %cb0)
  %same = icmp eq i16 %ca, %cb
  br i1 %same, label %chk_end, label %ret0
chk_end:
  %end = icmp eq i16 %ca, 0
  br i1 %end, label %ret1, label %cont
cont:
  %next = add nuw i64 %i, 1
  br label %loop
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; API: Lexicographically compare UTF-16 code units. Zero denotes equality; use the sign for ordering.
define dso_local i32 @lml_wstr_cmp(ptr captures(none) %a, ptr captures(none) %b) nounwind memory(read) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %cont ]
  %pa = getelementptr i16, ptr %a, i64 %i
  %pb = getelementptr i16, ptr %b, i64 %i
  %ca = load i16, ptr %pa, align 2
  %cb = load i16, ptr %pb, align 2
  %same = icmp eq i16 %ca, %cb
  br i1 %same, label %chk_end, label %diff
chk_end:
  %end = icmp eq i16 %ca, 0
  br i1 %end, label %ret_eq, label %cont
cont:
  %next = add nuw i64 %i, 1
  br label %loop
diff:
  %lt = icmp ult i16 %ca, %cb
  %r = select i1 %lt, i32 -1, i32 1
  ret i32 %r
ret_eq:
  ret i32 0
}

; Use only when truncating. Drop a trailing high surrogate before writing.
define internal i64 @wide_prefix(ptr captures(none) %src, i64 %limit) nounwind memory(read) {
entry:
  %empty = icmp eq i64 %limit, 0
  br i1 %empty, label %zero, label %check
zero:
  ret i64 0
check:
  %prev = sub i64 %limit, 1
  %p = getelementptr i16, ptr %src, i64 %prev
  %c = load i16, ptr %p, align 2
  %tag = and i16 %c, -1024
  %high = icmp eq i16 %tag, -10240
  %n = select i1 %high, i64 %prev, i64 %limit
  ret i64 %n
}

; Surrogate-safe UTF-16 copy (never leaves an unpaired high surrogate if truncated)
; API: Copy a terminated string into caller-owned storage. Capacity counts UTF-16 units including room for the NUL. Allow for truncation.
define dso_local i32 @lml_wstr_copy(ptr captures(none) %dst, i32 %cap, ptr captures(address_is_null) %src) nounwind memory(argmem: readwrite) {
entry:
  %bad = icmp sle i32 %cap, 0
  br i1 %bad, label %ret0, label %measure
measure:
  %bound = zext i32 %cap to i64
  %n = call i64 @lml_wstrnlen(ptr %src, i64 %bound)
  %cut = icmp eq i64 %n, %bound
  %max = sub i64 %bound, 1
  br i1 %cut, label %boundary, label %copy
boundary:
  %safe = call i64 @wide_prefix(ptr %src, i64 %max)
  br label %copy
copy:
  %count = phi i64 [ %n, %measure ], [ %safe, %boundary ]
  %bytes = shl i64 %count, 1
  call void @llvm.memmove.p0.p0.i64(ptr %dst, ptr %src, i64 %bytes, i1 false)
  %end = getelementptr i16, ptr %dst, i64 %count
  store i16 0, ptr %end, align 2
  %result = trunc i64 %count to i32
  ret i32 %result
ret0:
  ret i32 0
}

; API: Append a terminated string into caller-owned storage. Capacity counts UTF-16 units including room for the NUL. Allow for truncation.
define dso_local i32 @lml_wstr_append(ptr captures(address_is_null) %dst, i32 %cap, ptr captures(address_is_null) %src) nounwind memory(argmem: readwrite) {
entry:
  %invalid = icmp sle i32 %cap, 0
  %null = icmp eq ptr %dst, null
  %bad = or i1 %invalid, %null
  br i1 %bad, label %ret0, label %measure
measure:
  %bound = zext i32 %cap to i64
  %idx = call i64 @lml_wstrnlen(ptr %dst, i64 %bound)
  %cur = trunc i64 %idx to i32
  %terminated = icmp ult i32 %cur, %cap
  br i1 %terminated, label %append, label %done
append:
  %rem = sub i32 %cap, %cur
  %dp = getelementptr i16, ptr %dst, i64 %idx
  %added = call i32 @lml_wstr_copy(ptr %dp, i32 %rem, ptr %src)
  %tot = add i32 %cur, %added
  ret i32 %tot
done:
  ret i32 %cur
ret0:
  ret i32 0
}

; API: Append one code unit into caller-owned storage. Capacity counts UTF-16 units including room for the NUL. Allow for truncation.
define dso_local i32 @lml_wstr_append_ch(ptr captures(address_is_null) %dst, i32 %cap, i16 %ch) nounwind memory(argmem: readwrite) {
entry:
  %invalid = icmp sle i32 %cap, 0
  %null = icmp eq ptr %dst, null
  %bad = or i1 %invalid, %null
  br i1 %bad, label %ret0, label %measure
measure:
  %bound = zext i32 %cap to i64
  %idx = call i64 @lml_wstrnlen(ptr %dst, i64 %bound)
  %cur = trunc i64 %idx to i32
  %terminated = icmp ult i32 %cur, %cap
  br i1 %terminated, label %append, label %done
append:
  %rem = sub i32 %cap, %cur
  %room = icmp uge i32 %rem, 2
  br i1 %room, label %write, label %done
write:
  %p = getelementptr i16, ptr %dst, i64 %idx
  store i16 %ch, ptr %p, align 2
  %nidx = add i64 %idx, 1
  %np = getelementptr i16, ptr %dst, i64 %nidx
  store i16 0, ptr %np, align 2
  %nl = add i32 %cur, 1
  ret i32 %nl
done:
  ret i32 %cur
ret0:
  ret i32 0
}

; API: Write unsigned decimal digits to bounded UTF-16 storage. Capacity counts i16 units, not bytes.
define dso_local i32 @lml_wstr_format_u32_dec(ptr captures(address_is_null) %dst, i32 %cap, i32 %v) nounwind memory(argmem: write) {
entry:
  %tmp = alloca [16 x i16], align 2
  %dst_null = icmp eq ptr %dst, null
  %bad_cap = icmp sle i32 %cap, 0
  %bad = or i1 %dst_null, %bad_cap
  br i1 %bad, label %ret0, label %chk_one
chk_one:
  %is_one = icmp eq i32 %cap, 1
  br i1 %is_one, label %nul0, label %chk_zero
nul0:
  store i16 0, ptr %dst, align 2
  ret i32 0
chk_zero:
  %is_z = icmp eq i32 %v, 0
  br i1 %is_z, label %zero, label %loop
zero:
  store i16 48, ptr %dst, align 2
  %p1 = getelementptr i16, ptr %dst, i64 1
  store i16 0, ptr %p1, align 2
  ret i32 1
loop:
  %cur = phi i32 [ %v, %chk_zero ], [ %q, %loop ]
  %cnt = phi i32 [ 0, %chk_zero ], [ %cnt1, %loop ]
  %q = udiv i32 %cur, 10
  %rem = urem i32 %cur, 10
  %ch = add i32 %rem, 48
  %ch16 = trunc i32 %ch to i16
  %idx = sext i32 %cnt to i64
  %tp = getelementptr i16, ptr %tmp, i64 %idx
  store i16 %ch16, ptr %tp, align 2
  %cnt1 = add i32 %cnt, 1
  %more = icmp ne i32 %q, 0
  br i1 %more, label %loop, label %rev
rev:
  %max = sub i32 %cap, 1
  br label %rev_loop
rev_loop:
  %out_i = phi i32 [ 0, %rev ], [ %out1, %rev_store ]
  %in_i = phi i32 [ %cnt1, %rev ], [ %in_prev, %rev_store ]
  %done_in = icmp sle i32 %in_i, 0
  %done_out = icmp sge i32 %out_i, %max
  %stop = or i1 %done_in, %done_out
  br i1 %stop, label %finish, label %rev_store
rev_store:
  %in_prev = sub i32 %in_i, 1
  %in_idx = sext i32 %in_prev to i64
  %out_idx = sext i32 %out_i to i64
  %sp = getelementptr i16, ptr %tmp, i64 %in_idx
  %dp = getelementptr i16, ptr %dst, i64 %out_idx
  %cv = load i16, ptr %sp, align 2
  store i16 %cv, ptr %dp, align 2
  %out1 = add i32 %out_i, 1
  br label %rev_loop
finish:
  %fidx = sext i32 %out_i to i64
  %fp = getelementptr i16, ptr %dst, i64 %fidx
  store i16 0, ptr %fp, align 2
  ret i32 %out_i
ret0:
  ret i32 0
}

; API: Trim whitespace in a writable NUL-terminated UTF-16 array. The first retained unit may move.
define dso_local void @lml_wstr_trim_inplace(ptr %s) nounwind memory(argmem: readwrite) {
entry:
  %len = call i32 @lml_wstr_len(ptr %s)
  %empty = icmp sle i32 %len, 0
  br i1 %empty, label %done, label %find_s
find_s:
  %st = phi i32 [ 0, %entry ], [ %st1, %skip_s ]
  %at_end = icmp sge i32 %st, %len
  br i1 %at_end, label %clear, label %chk_s
chk_s:
  %sidx = sext i32 %st to i64
  %sp = getelementptr i16, ptr %s, i64 %sidx
  %c = load i16, ptr %sp, align 2
  %ws = icmp ule i16 %c, 32
  br i1 %ws, label %skip_s, label %find_e
skip_s:
  %st1 = add i32 %st, 1
  br label %find_s
clear:
  store i16 0, ptr %s, align 2
  ret void
find_e:
  %en = phi i32 [ %len, %chk_s ], [ %en1, %skip_e ]
  %en1 = sub i32 %en, 1
  %eidx = sext i32 %en1 to i64
  %ep = getelementptr i16, ptr %s, i64 %eidx
  %ec = load i16, ptr %ep, align 2
  %ews = icmp ule i16 %ec, 32
  %gt = icmp sgt i32 %en1, %st
  %keep = and i1 %ews, %gt
  br i1 %keep, label %skip_e, label %finish
skip_e:
  br label %find_e
finish:
  %newlen = sub i32 %en, %st
  %need_mv = icmp sgt i32 %st, 0
  br i1 %need_mv, label %do_mv, label %term
do_mv:
  %st64 = sext i32 %st to i64
  %nl64 = sext i32 %newlen to i64
  %bytes = mul i64 %nl64, 2
  %src = getelementptr i16, ptr %s, i64 %st64
  %mv = call ptr @memmove(ptr %s, ptr %src, i64 %bytes)
  br label %term
term:
  %tidx = sext i32 %newlen to i64
  %tp = getelementptr i16, ptr %s, i64 %tidx
  store i16 0, ptr %tp, align 2
  br label %done
done:
  ret void
}

; API: Return 1 for blank UTF-16 input and 0 on a non-whitespace code unit.
define dso_local i32 @lml_wstr_is_blank(ptr captures(address_is_null) %s) nounwind memory(read) {
entry:
  %is_null = icmp eq ptr %s, null
  br i1 %is_null, label %blank, label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop_next ]
  %p = getelementptr i16, ptr %s, i64 %i
  %c = load i16, ptr %p, align 2
  %end = icmp eq i16 %c, 0
  br i1 %end, label %blank, label %check_ws
check_ws:
  %is_sp = icmp eq i16 %c, 32
  %is_tab = icmp eq i16 %c, 9
  %is_nl = icmp eq i16 %c, 10
  %is_cr = icmp eq i16 %c, 13
  %is_nbsp = icmp eq i16 %c, 160
  %is_ideog = icmp eq i16 %c, 12288
  %w1 = or i1 %is_sp, %is_tab
  %w2 = or i1 %is_nl, %is_cr
  %w3 = or i1 %is_nbsp, %is_ideog
  %w12 = or i1 %w1, %w2
  %ws = or i1 %w12, %w3
  br i1 %ws, label %loop_next, label %non_blank
loop_next:
  %next = add nuw i64 %i, 1
  br label %loop
blank:
  ret i32 1
non_blank:
  ret i32 0
}

; API: Find a substring with per-unit BMP folding; return its UTF-16 offset or -1, not a byte index.
define dso_local i32 @lml_wstr_find_bmp_icase(ptr captures(address_is_null) %haystack, ptr captures(address_is_null) %needle) nounwind memory(read) {
entry:
  %hn = icmp eq ptr %haystack, null
  %nn = icmp eq ptr %needle, null
  %bad = or i1 %hn, %nn
  br i1 %bad, label %not_found, label %meas
meas:
  %hl = call i64 @lml_wstrnlen(ptr %haystack, i64 2147483648)
  %nl = call i64 @lml_wstrnlen(ptr %needle, i64 2147483648)
  %result = call i32 @find_units(ptr %haystack, i64 %hl, ptr %needle, i64 %nl, i1 true)
  ret i32 %result
not_found:
  ret i32 -1
}

; ============================================================================
; Pure OS-Independent UTF-8 <-> UTF-16 Conversions (RFC 3629, surrogate-safe)
; ============================================================================

; Internal UTF-8 -> UTF-16 converter.
; When out_w == null, returns exact UTF-16 unit count needed (does not write).
; When out_w != null, writes up to out_max units (never splitting a surrogate pair).
define internal i64 @lml_utf8_to_utf16_raw(ptr captures(none) %u8, i64 %u8_len, ptr captures(address_is_null) %out_w, i64 %out_max) nounwind memory(argmem: readwrite) {
entry:
  %measuring = icmp eq ptr %out_w, null
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i_next, %step ]
  %o = phi i64 [ 0, %entry ], [ %o_end, %step ]
  %done_in = icmp sge i64 %i, %u8_len
  br i1 %done_in, label %done, label %decode
decode:
  %p0 = getelementptr i8, ptr %u8, i64 %i
  %b0_8 = load i8, ptr %p0, align 1
  %b0 = zext i8 %b0_8 to i32
  %is1 = icmp ult i32 %b0, 128
  br i1 %is1, label %dec1, label %chk2
dec1:
  br label %emit
chk2:
  %rem_in = sub i64 %u8_len, %i
  %m2 = and i32 %b0, 224
  %h2 = icmp eq i32 %m2, 192
  %r2 = icmp sge i64 %rem_in, 2
  %ok2 = and i1 %h2, %r2
  br i1 %ok2, label %dec2, label %chk3
dec2:
  %i_p1 = add i64 %i, 1
  %p1 = getelementptr i8, ptr %u8, i64 %i_p1
  %b1_8 = load i8, ptr %p1, align 1
  %b1 = zext i8 %b1_8 to i32
  %c1m = and i32 %b1, 192
  %c1ok = icmp eq i32 %c1m, 128
  br i1 %c1ok, label %dec2_ok, label %dec_bad
dec2_ok:
  %hi2 = and i32 %b0, 31
  %hi2s = shl i32 %hi2, 6
  %lo2 = and i32 %b1, 63
  %cp2 = or i32 %hi2s, %lo2
  %over2 = icmp ult i32 %cp2, 128
  br i1 %over2, label %dec_bad, label %emit
chk3:
  %m3 = and i32 %b0, 240
  %h3 = icmp eq i32 %m3, 224
  %r3 = icmp sge i64 %rem_in, 3
  %ok3 = and i1 %h3, %r3
  br i1 %ok3, label %dec3, label %chk4
dec3:
  %p3_1 = getelementptr i8, ptr %u8, i64 %i
  %p3a = getelementptr i8, ptr %p3_1, i64 1
  %p3b = getelementptr i8, ptr %p3_1, i64 2
  %v3a8 = load i8, ptr %p3a, align 1
  %v3b8 = load i8, ptr %p3b, align 1
  %v3a = zext i8 %v3a8 to i32
  %v3b = zext i8 %v3b8 to i32
  %c3a = and i32 %v3a, 192
  %c3b = and i32 %v3b, 192
  %ok3a = icmp eq i32 %c3a, 128
  %ok3b = icmp eq i32 %c3b, 128
  %ok3ab = and i1 %ok3a, %ok3b
  br i1 %ok3ab, label %dec3_ok, label %dec_bad
dec3_ok:
  %t3a = and i32 %b0, 15
  %t3as = shl i32 %t3a, 12
  %t3b = and i32 %v3a, 63
  %t3bs = shl i32 %t3b, 6
  %t3c = and i32 %v3b, 63
  %t3ab = or i32 %t3as, %t3bs
  %cp3 = or i32 %t3ab, %t3c
  %over3 = icmp ult i32 %cp3, 2048
  %s3a = icmp uge i32 %cp3, 55296 ; 0xD800
  %s3b = icmp ule i32 %cp3, 57343 ; 0xDFFF
  %is_s3 = and i1 %s3a, %s3b
  %bad3 = or i1 %over3, %is_s3
  br i1 %bad3, label %dec_bad, label %emit
chk4:
  %m4 = and i32 %b0, 248
  %h4 = icmp eq i32 %m4, 240
  %r4 = icmp sge i64 %rem_in, 4
  %ok4 = and i1 %h4, %r4
  br i1 %ok4, label %dec4, label %dec_bad
dec4:
  %p4_0 = getelementptr i8, ptr %u8, i64 %i
  %p4a = getelementptr i8, ptr %p4_0, i64 1
  %p4b = getelementptr i8, ptr %p4_0, i64 2
  %p4c = getelementptr i8, ptr %p4_0, i64 3
  %v4a8 = load i8, ptr %p4a, align 1
  %v4b8 = load i8, ptr %p4b, align 1
  %v4c8 = load i8, ptr %p4c, align 1
  %v4a = zext i8 %v4a8 to i32
  %v4b = zext i8 %v4b8 to i32
  %v4c = zext i8 %v4c8 to i32
  %c4a = and i32 %v4a, 192
  %c4b = and i32 %v4b, 192
  %c4c = and i32 %v4c, 192
  %ok4a = icmp eq i32 %c4a, 128
  %ok4b = icmp eq i32 %c4b, 128
  %ok4c = icmp eq i32 %c4c, 128
  %ok4ab = and i1 %ok4a, %ok4b
  %ok4abc = and i1 %ok4ab, %ok4c
  br i1 %ok4abc, label %dec4_ok, label %dec_bad
dec4_ok:
  %t4a = and i32 %b0, 7
  %t4as = shl i32 %t4a, 18
  %t4b = and i32 %v4a, 63
  %t4bs = shl i32 %t4b, 12
  %t4c = and i32 %v4b, 63
  %t4cs = shl i32 %t4c, 6
  %t4d = and i32 %v4c, 63
  %t4ab = or i32 %t4as, %t4bs
  %t4cd = or i32 %t4cs, %t4d
  %cp4 = or i32 %t4ab, %t4cd
  %over4 = icmp ult i32 %cp4, 65536
  %too_hi = icmp ugt i32 %cp4, 1114111 ; 0x10FFFF
  %bad4 = or i1 %over4, %too_hi
  br i1 %bad4, label %dec_bad, label %emit
dec_bad:
  br label %emit
emit:
  %cp = phi i32 [ %b0, %dec1 ], [ %cp2, %dec2_ok ], [ %cp3, %dec3_ok ], [ %cp4, %dec4_ok ], [ 65533, %dec_bad ]
  %adv = phi i64 [ 1, %dec1 ], [ 2, %dec2_ok ], [ 3, %dec3_ok ], [ 4, %dec4_ok ], [ 1, %dec_bad ]
  %is_bmp = icmp ule i32 %cp, 65535
  %need_u = select i1 %is_bmp, i64 1, i64 2
  %o_end = add i64 %o, %need_u
  br i1 %measuring, label %step, label %chk_cap
chk_cap:
  %fits = icmp ule i64 %o_end, %out_max
  br i1 %fits, label %write_cp, label %done
write_cp:
  br i1 %is_bmp, label %write_bmp, label %write_surr
write_bmp:
  %u16 = trunc i32 %cp to i16
  %wp = getelementptr i16, ptr %out_w, i64 %o
  store i16 %u16, ptr %wp, align 2
  br label %step
write_surr:
  %sv = sub i32 %cp, 65536
  %hi_s = lshr i32 %sv, 10
  %hi_v = add i32 %hi_s, 55296 ; 0xD800
  %lo_s = and i32 %sv, 1023
  %lo_v = add i32 %lo_s, 56320 ; 0xDC00
  %hi16 = trunc i32 %hi_v to i16
  %lo16 = trunc i32 %lo_v to i16
  %wp1 = getelementptr i16, ptr %out_w, i64 %o
  %wp2 = getelementptr i16, ptr %wp1, i64 1
  store i16 %hi16, ptr %wp1, align 2
  store i16 %lo16, ptr %wp2, align 2
  br label %step
step:
  %i_next = add i64 %i, %adv
  br label %loop
done:
  ret i64 %o
}

; Reserve the trailing NUL only when writing. The raw converters use a null
; destination to count complete output units, including replacements.
define internal i32 @transcode_buf(ptr captures(address_is_null) %src, i32 %len, ptr captures(address_is_null) %out, i32 %cap, i1 %to_wide) nounwind memory(argmem: readwrite) {
entry:
  %measure = icmp eq ptr %out, null
  %zero = icmp eq i32 %cap, 0
  %positive = icmp sgt i32 %cap, 0
  %valid = select i1 %measure, i1 %zero, i1 %positive
  br i1 %valid, label %check_src, label %ret0
check_src:
  %empty = icmp eq ptr %src, null
  br i1 %empty, label %finish, label %get_len
get_len:
  %explicit = zext i32 %len to i64
  %neg = icmp slt i32 %len, 0
  br i1 %neg, label %scan, label %have_len
scan:
  br i1 %to_wide, label %scan8, label %scan16
scan8:
  %bytes = call i64 @lml_strnlen(ptr %src, i64 2147483648)
  br label %have_len
scan16:
  %units = call i64 @lml_wstrnlen(ptr %src, i64 2147483648)
  br label %have_len
have_len:
  %size = phi i64 [ %explicit, %get_len ], [ %bytes, %scan8 ], [ %units, %scan16 ]
  %too_long = icmp ugt i64 %size, 2147483647
  br i1 %too_long, label %overflow, label %convert
convert:
  %capacity = zext i32 %cap to i64
  %room = sub i64 %capacity, 1
  %max = select i1 %measure, i64 0, i64 %room
  br i1 %to_wide, label %to16, label %to8
to16:
  %n16 = call i64 @lml_utf8_to_utf16_raw(ptr %src, i64 %size, ptr %out, i64 %max)
  br label %finish
to8:
  %n8 = call i64 @lml_utf16_to_utf8_raw(ptr %src, i64 %size, ptr %out, i64 %max)
  %too_many = icmp ugt i64 %n8, 2147483647
  br i1 %too_many, label %overflow, label %finish
finish:
  %n = phi i64 [ 0, %check_src ], [ %n16, %to16 ], [ %n8, %to8 ]
  %result = trunc i64 %n to i32
  br i1 %measure, label %done, label %terminate
terminate:
  br i1 %to_wide, label %end16, label %end8
end16:
  %w = getelementptr i16, ptr %out, i64 %n
  store i16 0, ptr %w, align 2
  br label %done
end8:
  %p = getelementptr i8, ptr %out, i64 %n
  store i8 0, ptr %p, align 1
  br label %done
done:
  ret i32 %result
overflow:
  ret i32 -1
ret0:
  ret i32 0
}

; API: Transcode a slice or NUL-terminated input (negative length). Pass null output and zero capacity to query UTF-16 units excluding the terminator. Reserve one extra unit when writing. Returns -1 on length overflow.
define dso_local i32 @lml_utf8_to_utf16_buf(ptr captures(address_is_null) %utf8, i32 %utf8_len, ptr captures(address_is_null) %out_w, i32 %out_cap) nounwind memory(argmem: readwrite) {
entry:
  %n = call i32 @transcode_buf(ptr %utf8, i32 %utf8_len, ptr %out_w, i32 %out_cap, i1 true)
  ret i32 %n
}

; API: Transcode into a new terminated allocation. Length counts UTF-16 units; on success free with `lml_free`. Null means failure.
define dso_local ptr @lml_utf8_to_utf16_alloc(ptr captures(address_is_null) %utf8, i32 %utf8_len) nounwind {
entry:
  %is_null = icmp eq ptr %utf8, null
  br i1 %is_null, label %alloc_empty, label %get_len
get_len:
  %explicit = zext i32 %utf8_len to i64
  %neg = icmp slt i32 %utf8_len, 0
  br i1 %neg, label %calc_len, label %have_len
calc_len:
  %sl = call i64 @lml_strnlen(ptr %utf8, i64 2147483648)
  br label %have_len
have_len:
  %elen = phi i64 [ %explicit, %get_len ], [ %sl, %calc_len ]
  %too_long = icmp ugt i64 %elen, 2147483647
  br i1 %too_long, label %ret_null, label %check_empty
check_empty:
  %is_z = icmp eq i64 %elen, 0
  br i1 %is_z, label %alloc_empty, label %measure
alloc_empty:
  %e = call ptr @lml_alloc_zero(i64 2)
  ret ptr %e
measure:
  %need = call i64 @lml_utf8_to_utf16_raw(ptr %utf8, i64 %elen, ptr null, i64 0)
  %overflow = icmp ugt i64 %need, 2147483647
  br i1 %overflow, label %ret_null, label %alloc
alloc:
  %units64 = add i64 %need, 1
  %bytes = mul i64 %units64, 2
  %buf = call ptr @lml_alloc_zero(i64 %bytes)
  %bn = icmp eq ptr %buf, null
  br i1 %bn, label %ret_null, label %fill
fill:
  %w = call i64 @lml_utf8_to_utf16_raw(ptr %utf8, i64 %elen, ptr %buf, i64 %need)
  %np = getelementptr i16, ptr %buf, i64 %w
  store i16 0, ptr %np, align 2
  ret ptr %buf
ret_null:
  ret ptr null
}

; Internal UTF-16 -> UTF-8 converter.
; When out_u8 == null, returns exact UTF-8 byte count needed.
define internal i64 @lml_utf16_to_utf8_raw(ptr captures(none) %wstr, i64 %wlen, ptr captures(address_is_null) %out_u8, i64 %out_max) nounwind memory(argmem: readwrite) {
entry:
  %measuring = icmp eq ptr %out_u8, null
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i_next, %step ]
  %o = phi i64 [ 0, %entry ], [ %o_end, %step ]
  %done_in = icmp sge i64 %i, %wlen
  br i1 %done_in, label %done, label %decode
decode:
  %p0 = getelementptr i16, ptr %wstr, i64 %i
  %u0_16 = load i16, ptr %p0, align 2
  %u0 = zext i16 %u0_16 to i32
  %hs1 = icmp uge i32 %u0, 55296 ; 0xD800
  %hs2 = icmp ule i32 %u0, 56319 ; 0xDBFF
  %is_hi = and i1 %hs1, %hs2
  %ip1 = add i64 %i, 1
  %has_next = icmp slt i64 %ip1, %wlen
  %try_pair = and i1 %is_hi, %has_next
  br i1 %try_pair, label %chk_lo, label %single
chk_lo:
  %p1 = getelementptr i16, ptr %p0, i64 1
  %u1_16 = load i16, ptr %p1, align 2
  %u1 = zext i16 %u1_16 to i32
  %ls1 = icmp uge i32 %u1, 56320 ; 0xDC00
  %ls2 = icmp ule i32 %u1, 57343 ; 0xDFFF
  %is_lo = and i1 %ls1, %ls2
  br i1 %is_lo, label %dec_pair, label %single
dec_pair:
  %hv = sub i32 %u0, 55296
  %hvs = shl i32 %hv, 10
  %lv = sub i32 %u1, 56320
  %hl = add i32 %hvs, %lv
  %cp_p = add i32 %hl, 65536
  br label %emit
single:
  ; Unpaired surrogate -> U+FFFD
  %bs1 = icmp uge i32 %u0, 55296
  %bs2 = icmp ule i32 %u0, 57343
  %bad_s = and i1 %bs1, %bs2
  %cp_s = select i1 %bad_s, i32 65533, i32 %u0
  br label %emit
emit:
  %cp = phi i32 [ %cp_p, %dec_pair ], [ %cp_s, %single ]
  %adv = phi i64 [ 2, %dec_pair ], [ 1, %single ]
  %lt80 = icmp ult i32 %cp, 128
  %lt800 = icmp ult i32 %cp, 2048
  %lt10000 = icmp ult i32 %cp, 65536
  %n34 = select i1 %lt10000, i64 3, i64 4
  %n234 = select i1 %lt800, i64 2, i64 %n34
  %need_b = select i1 %lt80, i64 1, i64 %n234
  %o_end = add i64 %o, %need_b
  br i1 %measuring, label %step, label %chk_cap
chk_cap:
  %fits = icmp ule i64 %o_end, %out_max
  br i1 %fits, label %write_cp, label %done
write_cp:
  %dst = getelementptr i8, ptr %out_u8, i64 %o
  br i1 %lt80, label %w1, label %chk_w2
w1:
  %b1_0 = trunc i32 %cp to i8
  store i8 %b1_0, ptr %dst, align 1
  br label %step
chk_w2:
  br i1 %lt800, label %w2, label %chk_w3
w2:
  %w2a0 = lshr i32 %cp, 6
  %w2a1 = or i32 %w2a0, 192
  %w2b0 = and i32 %cp, 63
  %w2b1 = or i32 %w2b0, 128
  %w2a = trunc i32 %w2a1 to i8
  %w2b = trunc i32 %w2b1 to i8
  store i8 %w2a, ptr %dst, align 1
  %dst2 = getelementptr i8, ptr %dst, i64 1
  store i8 %w2b, ptr %dst2, align 1
  br label %step
chk_w3:
  br i1 %lt10000, label %w3, label %w4
w3:
  %w3a0 = lshr i32 %cp, 12
  %w3a1 = or i32 %w3a0, 224
  %w3b0 = lshr i32 %cp, 6
  %w3b1 = and i32 %w3b0, 63
  %w3b2 = or i32 %w3b1, 128
  %w3c0 = and i32 %cp, 63
  %w3c1 = or i32 %w3c0, 128
  %w3a = trunc i32 %w3a1 to i8
  %w3b = trunc i32 %w3b2 to i8
  %w3c = trunc i32 %w3c1 to i8
  store i8 %w3a, ptr %dst, align 1
  %dst3b = getelementptr i8, ptr %dst, i64 1
  %dst3c = getelementptr i8, ptr %dst, i64 2
  store i8 %w3b, ptr %dst3b, align 1
  store i8 %w3c, ptr %dst3c, align 1
  br label %step
w4:
  %w4a0 = lshr i32 %cp, 18
  %w4a1 = or i32 %w4a0, 240
  %w4b0 = lshr i32 %cp, 12
  %w4b1 = and i32 %w4b0, 63
  %w4b2 = or i32 %w4b1, 128
  %w4c0 = lshr i32 %cp, 6
  %w4c1 = and i32 %w4c0, 63
  %w4c2 = or i32 %w4c1, 128
  %w4d0 = and i32 %cp, 63
  %w4d1 = or i32 %w4d0, 128
  %w4a = trunc i32 %w4a1 to i8
  %w4b = trunc i32 %w4b2 to i8
  %w4c = trunc i32 %w4c2 to i8
  %w4d = trunc i32 %w4d1 to i8
  store i8 %w4a, ptr %dst, align 1
  %dst4b = getelementptr i8, ptr %dst, i64 1
  %dst4c = getelementptr i8, ptr %dst, i64 2
  %dst4d = getelementptr i8, ptr %dst, i64 3
  store i8 %w4b, ptr %dst4b, align 1
  store i8 %w4c, ptr %dst4c, align 1
  store i8 %w4d, ptr %dst4d, align 1
  br label %step
step:
  %i_next = add i64 %i, %adv
  br label %loop
done:
  ret i64 %o
}

; API: Transcode a slice or NUL-terminated input (negative length). Pass null output and zero capacity to query UTF-8 bytes excluding the terminator. Reserve one extra unit when writing. Returns -1 on length overflow.
define dso_local i32 @lml_utf16_to_utf8_buf(ptr captures(address_is_null) %wstr, i32 %wlen, ptr captures(address_is_null) %out_u8, i32 %out_cap) nounwind memory(argmem: readwrite) {
entry:
  %n = call i32 @transcode_buf(ptr %wstr, i32 %wlen, ptr %out_u8, i32 %out_cap, i1 false)
  ret i32 %n
}

; API: Transcode into a new terminated allocation. Length counts UTF-8 bytes; on success free with `lml_free`. Null means failure.
define dso_local ptr @lml_utf16_to_utf8_alloc(ptr captures(address_is_null) %wstr, ptr captures(address_is_null) %out_len) nounwind {
entry:
  %wlen = call i64 @lml_wstrnlen(ptr %wstr, i64 2147483648)
  %too_long = icmp ugt i64 %wlen, 2147483647
  br i1 %too_long, label %ret_null, label %check_empty
check_empty:
  %is_z = icmp eq i64 %wlen, 0
  br i1 %is_z, label %alloc_empty, label %measure
alloc_empty:
  %e = call ptr @lml_alloc_zero(i64 1)
  %has_o0 = icmp ne ptr %out_len, null
  br i1 %has_o0, label %set_o0, label %ret_e
set_o0:
  store i32 0, ptr %out_len, align 4
  br label %ret_e
ret_e:
  ret ptr %e
measure:
  %need = call i64 @lml_utf16_to_utf8_raw(ptr %wstr, i64 %wlen, ptr null, i64 0)
  %overflow = icmp ugt i64 %need, 2147483647
  br i1 %overflow, label %ret_null, label %alloc
alloc:
  %bytes = add i64 %need, 1
  %buf = call ptr @lml_alloc_zero(i64 %bytes)
  %bn = icmp eq ptr %buf, null
  br i1 %bn, label %ret_null, label %fill
fill:
  %w = call i64 @lml_utf16_to_utf8_raw(ptr %wstr, i64 %wlen, ptr %buf, i64 %need)
  %np = getelementptr i8, ptr %buf, i64 %w
  store i8 0, ptr %np, align 1
  %has_o = icmp ne ptr %out_len, null
  br i1 %has_o, label %set_o, label %ret_b
set_o:
  %result = trunc i64 %w to i32
  store i32 %result, ptr %out_len, align 4
  br label %ret_b
ret_b:
  ret ptr %buf
ret_null:
  ret ptr null
}

attributes #0 = { nounwind "no-builtins" }
attributes #1 = { nounwind memory(read) "no-builtins" }
attributes #2 = { nounwind memory(argmem: read) "no-builtins" }

; Dense, sequentially populated buffers. The hint cannot change ownership.
declare void @lml_advise_hugepage(ptr, i64)

; API: Allocate zeroed bytes or return null. Huge pages are advisory, not guaranteed. Free with `lml_free`.
define dso_local ptr @lml_alloc_zero_with_hugepage_hint(i64 %bytes) nounwind {
entry:
  %p = call ptr @lml_alloc_zero(i64 %bytes)
  call void @lml_advise_hugepage(ptr %p, i64 %bytes)
  ret ptr %p
}

; Environment names are nonempty and end before the first '='. Return
; zero for an invalid name so fallback providers use the same rule.
define hidden i32 @lml_env_key_len(ptr captures(address_is_null) %name) nounwind memory(argmem: read) {
entry:
  %null = icmp eq ptr %name, null
  br i1 %null, label %invalid, label %scan
scan:
  %i = phi i32 [ 0, %entry ], [ %next, %advance ]
  %p = getelementptr i8, ptr %name, i32 %i
  %c = load i8, ptr %p, align 1
  %end = icmp eq i8 %c, 0
  br i1 %end, label %done, label %advance
advance:
  %separator = icmp eq i8 %c, 61
  %limit = icmp eq i32 %i, 2147483647
  %bad = or i1 %separator, %limit
  %next = add i32 %i, 1
  br i1 %bad, label %invalid, label %scan
done:
  ret i32 %i
invalid:
  ret i32 0
}

; A validated name can only be followed by the first separator. Return
; the borrowed value including an empty one, or null for no match.
define hidden ptr @lml_env_match(ptr %entry_s, ptr captures(address_is_null) %name, i32 %len) nounwind memory(argmem: read) {
entry:
  %prefix = call i32 @lml_str_starts_with(ptr %entry_s, ptr %name)
  %same = icmp ne i32 %prefix, 0
  br i1 %same, label %delimiter, label %missing
delimiter:
  %p = getelementptr i8, ptr %entry_s, i32 %len
  %c = load i8, ptr %p, align 1
  %eq = icmp eq i8 %c, 61
  %value = getelementptr i8, ptr %p, i32 1
  %result = select i1 %eq, ptr %value, ptr null
  ret ptr %result
missing:
  ret ptr null
}

define hidden ptr @lml_env_find(ptr captures(none) %envp, ptr captures(address_is_null) %name, i32 %len) nounwind memory(read) {
entry:
  br label %scan
scan:
  %p = phi ptr [ %envp, %entry ], [ %next, %compare ]
  %item = load ptr, ptr %p, align 8
  %end = icmp eq ptr %item, null
  br i1 %end, label %missing, label %compare
compare:
  %value = call ptr @lml_env_match(ptr %item, ptr %name, i32 %len)
  %hit = icmp ne ptr %value, null
  %next = getelementptr ptr, ptr %p, i32 1
  br i1 %hit, label %found, label %scan
found:
  ret ptr %value
missing:
  ret ptr null
}
