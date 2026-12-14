; lml/core -- Cross-platform runtime primitives: no-builtins mem*,
; growable ByteBuf, math, ASCII/UTF-8/UTF-16 string utilities, and
; pure OS-independent UTF-8 <-> UTF-16 codec.
; Platform backends (core_win.ll / core_linux.ll / core_macos.ll) supply heap allocators,
; stdout/stderr, exit, and case folding.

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
declare i32 @lml_wstr_tolower_buf(ptr, i32, ptr, i32)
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

define dso_local void @lml_buf_init(ptr captures(none) %buf) nounwind memory(argmem: write) {
  %p0 = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 0
  %p1 = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  %p2 = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 2
  store ptr null, ptr %p0, align 8
  store i32 0, ptr %p1, align 4
  store i32 0, ptr %p2, align 4
  ret void
}

define dso_local void @lml_buf_clear(ptr captures(none) %buf) nounwind {
entry:
  %p0 = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 0
  %p1 = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  store i32 0, ptr %p1, align 4
  %data = load ptr, ptr %p0, align 8
  %has = icmp ne ptr %data, null
  br i1 %has, label %nul, label %done
nul:
  store i8 0, ptr %data, align 1
  br label %done
done:
  ret void
}

define dso_local void @lml_buf_free(ptr captures(none) %buf) nounwind {
  %p0 = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 0
  %data = load ptr, ptr %p0, align 8
  call void @lml_free(ptr %data)
  call void @lml_buf_init(ptr %buf)
  ret void
}

define dso_local i32 @lml_buf_reserve(ptr captures(none) %buf, i32 %additional) nounwind {
entry:
  %p_data = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 0
  %p_len = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  %p_cap = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 2
  %len = load i32, ptr %p_len, align 4
  %cap = load i32, ptr %p_cap, align 4
  %neg = icmp slt i32 %additional, 0
  br i1 %neg, label %fail, label %calc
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

define dso_local i32 @lml_buf_push_u8(ptr captures(none) %buf, i8 %b) nounwind {
entry:
  %p_data = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 0
  %p_len = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 1
  %p_cap = getelementptr %struct.LmlByteBuf, ptr %buf, i32 0, i32 2
  %len = load i32, ptr %p_len, align 4
  %cap = load i32, ptr %p_cap, align 4
  %need = add i32 %len, 2
  %fits = icmp sle i32 %need, %cap
  %nonneg = icmp sge i32 %len, 0
  %fast = and i1 %fits, %nonneg
  br i1 %fast, label %write_fast, label %slow
slow:
  %ok = call i32 @lml_buf_reserve(ptr %buf, i32 1)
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
  %ok = call i32 @lml_buf_reserve(ptr %buf, i32 %n)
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

define dso_local void @lml_buf64_free(ptr captures(none) %buf) nounwind {
entry:
  %p0 = getelementptr %struct.LmlByteBuf64, ptr %buf, i64 0, i32 0
  %data = load ptr, ptr %p0, align 8
  call void @lml_free(ptr %data)
  call void @lml_buf64_init(ptr %buf)
  ret void
}

define dso_local i32 @lml_buf64_reserve(ptr captures(none) %buf, i64 %additional) nounwind {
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
  %ok = call i32 @lml_buf64_reserve(ptr %buf, i64 1)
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
  %ok = call i32 @lml_buf64_reserve(ptr %buf, i64 %n)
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

define dso_local float @lml_fmin(float %a, float %b) nounwind memory(none) {
  %lt = fcmp olt float %a, %b
  %r = select i1 %lt, float %a, float %b
  ret float %r
}

define dso_local float @lml_fmax(float %a, float %b) nounwind memory(none) {
  %gt = fcmp ogt float %a, %b
  %r = select i1 %gt, float %a, float %b
  ret float %r
}

define dso_local float @lml_fclamp(float %v, float %lo, float %hi) nounwind memory(none) {
  %a = call float @lml_fmax(float %v, float %lo)
  %b = call float @lml_fmin(float %a, float %hi)
  ret float %b
}

define dso_local i32 @lml_iclamp(i32 %v, i32 %lo, i32 %hi) nounwind memory(none) {
  %lt = icmp slt i32 %v, %lo
  %a = select i1 %lt, i32 %lo, i32 %v
  %gt = icmp sgt i32 %a, %hi
  %b = select i1 %gt, i32 %hi, i32 %a
  ret i32 %b
}

define dso_local i32 @lml_floor_i32(float %x) nounwind memory(none) {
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

define dso_local i32 @lml_ceil_i32(float %x) nounwind memory(none) {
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

define dso_local i32 @lml_round_i32(float %x) nounwind memory(none) {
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
define dso_local i64 @lml_pack_point(i32 %x, i32 %y) nounwind memory(none) {
  %x64 = zext i32 %x to i64
  %y64 = zext i32 %y to i64
  %ys = shl i64 %y64, 32
  %pt = or i64 %x64, %ys
  ret i64 %pt
}

; ============================================================================
; ASCII / UTF-8 String Helpers (NUL-terminated i8*)
; ============================================================================

define dso_local i8 @lml_ascii_lower(i8 %c) nounwind memory(none) {
  %ge = icmp uge i8 %c, 65
  %le = icmp ule i8 %c, 90
  %is_up = and i1 %ge, %le
  %lo = add i8 %c, 32
  %r = select i1 %is_up, i8 %lo, i8 %c
  ret i8 %r
}

define dso_local i8 @lml_ascii_upper(i8 %c) nounwind memory(none) {
  %ge = icmp uge i8 %c, 97
  %le = icmp ule i8 %c, 122
  %is_lo = and i1 %ge, %le
  %up = sub i8 %c, 32
  %r = select i1 %is_lo, i8 %up, i8 %c
  ret i8 %r
}

define dso_local i32 @lml_str_len(ptr captures(address_is_null) %s) #1 {
entry:
  %is_null = icmp eq ptr %s, null
  br i1 %is_null, label %zero, label %loop
zero:
  ret i32 0
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %loop ]
  %idx = zext i32 %i to i64
  %p = getelementptr i8, ptr %s, i64 %idx
  %c = load i8, ptr %p, align 1
  %end = icmp eq i8 %c, 0
  %next = add i32 %i, 1
  br i1 %end, label %done, label %loop
done:
  ret i32 %i
}

define dso_local i64 @lml_strnlen(ptr captures(address_is_null) %s, i64 %max_len) #1 {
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

define dso_local i32 @lml_str_eq_icase(ptr captures(address_is_null) %a, ptr captures(address_is_null) %b) nounwind memory(read) {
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

define dso_local i32 @lml_str_cmp_icase(ptr captures(none) %a, ptr captures(none) %b) nounwind memory(read) {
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

define dso_local i32 @lml_str_ends_with(ptr captures(address_is_null) %s, ptr captures(address_is_null) %sfx) nounwind memory(read) {
entry:
  %sn = icmp eq ptr %s, null
  %xn = icmp eq ptr %sfx, null
  %bad = or i1 %sn, %xn
  br i1 %bad, label %ret0, label %meas
meas:
  %sl = call i32 @lml_str_len(ptr %s)
  %xl = call i32 @lml_str_len(ptr %sfx)
  %lt = icmp slt i32 %sl, %xl
  br i1 %lt, label %ret0, label %cmp
cmp:
  %off = sub i32 %sl, %xl
  %off64 = sext i32 %off to i64
  %tail = getelementptr i8, ptr %s, i64 %off64
  %eq = call i32 @lml_str_eq(ptr %tail, ptr %sfx)
  ret i32 %eq
ret0:
  ret i32 0
}

define dso_local i32 @lml_str_find(ptr captures(address_is_null) %hay, ptr captures(address_is_null) %needle) nounwind memory(read) {
entry:
  %hn = icmp eq ptr %hay, null
  %nn = icmp eq ptr %needle, null
  %bad = or i1 %hn, %nn
  br i1 %bad, label %not_found, label %meas
meas:
  %hl = call i32 @lml_str_len(ptr %hay)
  %nl = call i32 @lml_str_len(ptr %needle)
  %n0 = icmp eq i32 %nl, 0
  br i1 %n0, label %ret0, label %chk
chk:
  %lt = icmp slt i32 %hl, %nl
  br i1 %lt, label %not_found, label %prep
prep:
  %lim = sub i32 %hl, %nl
  br label %outer
outer:
  %i = phi i32 [ 0, %prep ], [ %i1, %outer_next ]
  %over = icmp sgt i32 %i, %lim
  br i1 %over, label %not_found, label %inner
inner:
  %j = phi i32 [ 0, %outer ], [ %j1, %inner_ok ]
  %done_j = icmp sge i32 %j, %nl
  br i1 %done_j, label %found, label %cmp
cmp:
  %hi = add i32 %i, %j
  %h64 = sext i32 %hi to i64
  %n64 = sext i32 %j to i64
  %hp = getelementptr i8, ptr %hay, i64 %h64
  %np = getelementptr i8, ptr %needle, i64 %n64
  %hc = load i8, ptr %hp, align 1
  %nc = load i8, ptr %np, align 1
  %eq = icmp eq i8 %hc, %nc
  br i1 %eq, label %inner_ok, label %outer_next
inner_ok:
  %j1 = add i32 %j, 1
  br label %inner
outer_next:
  %i1 = add i32 %i, 1
  br label %outer
found:
  ret i32 %i
ret0:
  ret i32 0
not_found:
  ret i32 -1
}

define dso_local i32 @lml_str_copy(ptr captures(none) %dst, i32 %cap, ptr captures(address_is_null) %src) nounwind memory(argmem: readwrite) {
entry:
  %bad = icmp sle i32 %cap, 0
  br i1 %bad, label %ret0, label %chk_src
chk_src:
  %is_null = icmp eq ptr %src, null
  br i1 %is_null, label %nul0, label %loop
nul0:
  store i8 0, ptr %dst, align 1
  ret i32 0
loop:
  %i = phi i32 [ 0, %chk_src ], [ %next, %store_c ]
  %max = sub i32 %cap, 1
  %at_max = icmp sge i32 %i, %max
  br i1 %at_max, label %finish, label %read_c
read_c:
  %idx = zext i32 %i to i64
  %sp = getelementptr i8, ptr %src, i64 %idx
  %c = load i8, ptr %sp, align 1
  %end = icmp eq i8 %c, 0
  br i1 %end, label %finish, label %store_c
store_c:
  %dp = getelementptr i8, ptr %dst, i64 %idx
  store i8 %c, ptr %dp, align 1
  %next = add i32 %i, 1
  br label %loop
finish:
  %fidx = zext i32 %i to i64
  %fp = getelementptr i8, ptr %dst, i64 %fidx
  store i8 0, ptr %fp, align 1
  ret i32 %i
ret0:
  ret i32 0
}

define dso_local i32 @lml_str_append(ptr captures(address_is_null) %dst, i32 %cap, ptr captures(address_is_null) %src) nounwind memory(argmem: readwrite) {
entry:
  %dst_null = icmp eq ptr %dst, null
  br i1 %dst_null, label %ret0, label %go
go:
  %cur = call i32 @lml_str_len(ptr %dst)
  %rem = sub i32 %cap, %cur
  %bad = icmp sle i32 %rem, 0
  br i1 %bad, label %done, label %append
append:
  %idx = zext i32 %cur to i64
  %dp = getelementptr i8, ptr %dst, i64 %idx
  %added = call i32 @lml_str_copy(ptr %dp, i32 %rem, ptr %src)
  %tot = add i32 %cur, %added
  ret i32 %tot
done:
  ret i32 %cur
ret0:
  ret i32 0
}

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

define dso_local i32 @lml_wstr_len(ptr captures(address_is_null) %s) minsize optsize nounwind memory(read) {
entry:
  %is_null = icmp eq ptr %s, null
  br i1 %is_null, label %zero, label %loop
zero:
  ret i32 0
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %loop ]
  %idx = zext i32 %i to i64
  %p = getelementptr i16, ptr %s, i64 %idx
  %c = load i16, ptr %p, align 2
  %end = icmp eq i16 %c, 0
  %next = add i32 %i, 1
  br i1 %end, label %done, label %loop
done:
  ret i32 %i
}

define dso_local i32 @lml_wstr_eq(ptr captures(address_is_null) %a, ptr captures(address_is_null) %b) minsize optsize nounwind memory(read) {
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

define dso_local i16 @lml_wch_upper_ascii(i16 %c) minsize optsize nounwind memory(none) {
  %ge = icmp uge i16 %c, 97
  %le = icmp ule i16 %c, 122
  %is_lo = and i1 %ge, %le
  %up = sub i16 %c, 32
  %r = select i1 %is_lo, i16 %up, i16 %c
  ret i16 %r
}

define dso_local i32 @lml_wstr_eq_icase(ptr captures(address_is_null) %a, ptr captures(address_is_null) %b) minsize optsize nounwind memory(read) {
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
  %ca = call i16 @lml_wch_upper_ascii(i16 %ca0)
  %cb = call i16 @lml_wch_upper_ascii(i16 %cb0)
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

define dso_local i32 @lml_wstr_cmp(ptr captures(none) %a, ptr captures(none) %b) minsize optsize nounwind memory(read) {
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

; Surrogate-safe UTF-16 copy (never leaves an unpaired high surrogate if truncated)
define dso_local i32 @lml_wstr_copy(ptr captures(none) %dst, i32 %cap, ptr captures(address_is_null) %src) minsize optsize nounwind memory(argmem: readwrite) {
entry:
  %bad = icmp sle i32 %cap, 0
  br i1 %bad, label %ret0, label %chk_src
chk_src:
  %is_null = icmp eq ptr %src, null
  br i1 %is_null, label %nul0, label %loop_init
nul0:
  store i16 0, ptr %dst, align 2
  ret i32 0
loop_init:
  %max = sub i32 %cap, 1
  br label %loop
loop:
  %i = phi i32 [ 0, %loop_init ], [ %next, %store_c ]
  %at_max = icmp sge i32 %i, %max
  br i1 %at_max, label %chk_surr, label %read_c
read_c:
  %idx = zext i32 %i to i64
  %sp = getelementptr i16, ptr %src, i64 %idx
  %c = load i16, ptr %sp, align 2
  %end = icmp eq i16 %c, 0
  br i1 %end, label %finish, label %store_c
store_c:
  %dp = getelementptr i16, ptr %dst, i64 %idx
  store i16 %c, ptr %dp, align 2
  %next = add i32 %i, 1
  br label %loop
chk_surr:
  %has_prev = icmp sgt i32 %i, 0
  br i1 %has_prev, label %chk_trunc, label %finish
chk_trunc:
  %tidx = zext i32 %i to i64
  %tsp = getelementptr i16, ptr %src, i64 %tidx
  %tch = load i16, ptr %tsp, align 2
  %was_trunc = icmp ne i16 %tch, 0
  br i1 %was_trunc, label %chk_hi, label %finish
chk_hi:
  %pm1 = sub i32 %i, 1
  %pidx = zext i32 %pm1 to i64
  %pdp = getelementptr i16, ptr %dst, i64 %pidx
  %pch = load i16, ptr %pdp, align 2
  %hi_lo = icmp uge i16 %pch, -10240 ; 0xD800
  %hi_hi = icmp ule i16 %pch, -9217  ; 0xDBFF
  %is_hi = and i1 %hi_lo, %hi_hi
  %adj = select i1 %is_hi, i32 %pm1, i32 %i
  br label %finish
finish:
  %fin_i = phi i32 [ %i, %read_c ], [ %i, %chk_surr ], [ %i, %chk_trunc ], [ %adj, %chk_hi ]
  %fidx = zext i32 %fin_i to i64
  %fp = getelementptr i16, ptr %dst, i64 %fidx
  store i16 0, ptr %fp, align 2
  ret i32 %fin_i
ret0:
  ret i32 0
}

define dso_local i32 @lml_wstr_append(ptr captures(address_is_null) %dst, i32 %cap, ptr captures(address_is_null) %src) minsize optsize nounwind memory(argmem: readwrite) {
entry:
  %dst_null = icmp eq ptr %dst, null
  br i1 %dst_null, label %ret0, label %go
go:
  %cur = call i32 @lml_wstr_len(ptr %dst)
  %rem = sub i32 %cap, %cur
  %bad = icmp sle i32 %rem, 0
  br i1 %bad, label %done, label %append
append:
  %idx = zext i32 %cur to i64
  %dp = getelementptr i16, ptr %dst, i64 %idx
  %added = call i32 @lml_wstr_copy(ptr %dp, i32 %rem, ptr %src)
  %tot = add i32 %cur, %added
  ret i32 %tot
done:
  ret i32 %cur
ret0:
  ret i32 0
}

define dso_local i32 @lml_wstr_append_ch(ptr captures(address_is_null) %dst, i32 %cap, i16 %ch) minsize optsize nounwind memory(argmem: readwrite) {
entry:
  %dst_null = icmp eq ptr %dst, null
  br i1 %dst_null, label %ret0, label %go
go:
  %cur = call i32 @lml_wstr_len(ptr %dst)
  %no_room = icmp sle i32 %cap, 1
  br i1 %no_room, label %done, label %chk
chk:
  %max = sub i32 %cap, 1
  %ok = icmp slt i32 %cur, %max
  br i1 %ok, label %write, label %done
write:
  %idx = zext i32 %cur to i64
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

define dso_local i32 @lml_wstr_from_u32(ptr captures(address_is_null) %dst, i32 %cap, i32 %v) minsize optsize nounwind memory(argmem: write) {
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

define dso_local void @lml_wstr_trim_inplace(ptr %s) minsize optsize nounwind memory(argmem: readwrite) {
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

define dso_local i32 @lml_wstr_is_blank(ptr captures(address_is_null) %s) minsize optsize nounwind memory(read) {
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

define dso_local i32 @lml_wstr_find_icase(ptr %haystack, ptr %needle) minsize optsize nounwind {
entry:
  %hstk = alloca [128 x i16], align 2
  %nstk = alloca [128 x i16], align 2
  %hn = icmp eq ptr %haystack, null
  %nn = icmp eq ptr %needle, null
  %bad_p = or i1 %hn, %nn
  br i1 %bad_p, label %ret_nf_early, label %meas
meas:
  %hlen0 = call i32 @lml_wstr_len(ptr %haystack)
  %nlen0 = call i32 @lml_wstr_len(ptr %needle)
  %n_empty = icmp eq i32 %nlen0, 0
  br i1 %n_empty, label %ret_zero, label %chk_len
ret_zero:
  ret i32 0
chk_len:
  %lt_h = icmp slt i32 %hlen0, %nlen0
  br i1 %lt_h, label %ret_nf_early, label %prep_h
ret_nf_early:
  ret i32 -1
prep_h:
  %h_big = icmp sgt i32 %hlen0, 128
  br i1 %h_big, label %alloc_h, label %prep_n
alloc_h:
  %h64 = zext i32 %hlen0 to i64
  %hbytes = shl i64 %h64, 1
  %hhp = call ptr @lml_alloc_zero(i64 %hbytes)
  %h_null = icmp eq ptr %hhp, null
  br i1 %h_null, label %ret_nf_early, label %prep_n
prep_n:
  %hbuf = phi ptr [ %hstk, %prep_h ], [ %hhp, %alloc_h ]
  %h_is_heap = phi i1 [ false, %prep_h ], [ true, %alloc_h ]
  %n_big = icmp sgt i32 %nlen0, 128
  br i1 %n_big, label %alloc_n, label %do_lower
alloc_n:
  %n64 = zext i32 %nlen0 to i64
  %nbytes = shl i64 %n64, 1
  %nhp = call ptr @lml_alloc_zero(i64 %nbytes)
  %n_null = icmp eq ptr %nhp, null
  br i1 %n_null, label %cleanup_nf, label %do_lower
do_lower:
  %nbuf = phi ptr [ %nstk, %prep_n ], [ %nhp, %alloc_n ]
  %n_is_heap = phi i1 [ false, %prep_n ], [ true, %alloc_n ]
  %hlen = call i32 @lml_wstr_tolower_buf(ptr %haystack, i32 %hlen0, ptr %hbuf, i32 %hlen0)
  %nlen = call i32 @lml_wstr_tolower_buf(ptr %needle, i32 %nlen0, ptr %nbuf, i32 %nlen0)
  %bad1 = icmp sle i32 %nlen, 0
  %bad2 = icmp slt i32 %hlen, %nlen
  %bad = or i1 %bad1, %bad2
  br i1 %bad, label %cleanup, label %prep_search
prep_search:
  %limit = sub i32 %hlen, %nlen
  br label %outer
outer:
  %i = phi i32 [ 0, %prep_search ], [ %i1, %outer_next ]
  %over = icmp sgt i32 %i, %limit
  br i1 %over, label %cleanup, label %inner
inner:
  %j = phi i32 [ 0, %outer ], [ %j1, %inner_match ]
  %done_j = icmp sge i32 %j, %nlen
  br i1 %done_j, label %cleanup, label %cmp_ch
cmp_ch:
  %hi = add i32 %i, %j
  %hidx = sext i32 %hi to i64
  %nidx = sext i32 %j to i64
  %hp = getelementptr i16, ptr %hbuf, i64 %hidx
  %np = getelementptr i16, ptr %nbuf, i64 %nidx
  %hc = load i16, ptr %hp, align 2
  %nc = load i16, ptr %np, align 2
  %eq = icmp eq i16 %hc, %nc
  br i1 %eq, label %inner_match, label %outer_next
inner_match:
  %j1 = add i32 %j, 1
  br label %inner
outer_next:
  %i1 = add i32 %i, 1
  br label %outer
cleanup_nf:
  br i1 %h_is_heap, label %free_h_only, label %ret_nf_only
free_h_only:
  call void @lml_free(ptr %hbuf)
  br label %ret_nf_only
ret_nf_only:
  ret i32 -1
cleanup:
  %res = phi i32 [ -1, %do_lower ], [ -1, %outer ], [ %i, %inner ]
  br i1 %h_is_heap, label %free_h, label %chk_free_n
free_h:
  call void @lml_free(ptr %hbuf)
  br label %chk_free_n
chk_free_n:
  br i1 %n_is_heap, label %free_n, label %ret_res
free_n:
  call void @lml_free(ptr %nbuf)
  br label %ret_res
ret_res:
  ret i32 %res
}

; ============================================================================
; Pure OS-Independent UTF-8 <-> UTF-16 Conversions (RFC 3629, surrogate-safe)
; ============================================================================

; Internal UTF-8 -> UTF-16 converter.
; When out_w == null, returns exact UTF-16 unit count needed (does not write).
; When out_w != null, writes up to out_max units (never splitting a surrogate pair).
define internal i32 @lml_utf8_to_utf16_raw(ptr captures(none) %u8, i32 %u8_len, ptr captures(address_is_null) %out_w, i32 %out_max) minsize optsize nounwind memory(argmem: readwrite) {
entry:
  %measuring = icmp eq ptr %out_w, null
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i_next, %step ]
  %o = phi i32 [ 0, %entry ], [ %o_next, %step ]
  %done_in = icmp sge i32 %i, %u8_len
  br i1 %done_in, label %done, label %decode
decode:
  %i64 = zext i32 %i to i64
  %p0 = getelementptr i8, ptr %u8, i64 %i64
  %b0_8 = load i8, ptr %p0, align 1
  %b0 = zext i8 %b0_8 to i32
  %is1 = icmp ult i32 %b0, 128
  br i1 %is1, label %dec1, label %chk2
dec1:
  br label %emit
chk2:
  %rem_in = sub i32 %u8_len, %i
  %m2 = and i32 %b0, 224
  %h2 = icmp eq i32 %m2, 192
  %r2 = icmp sge i32 %rem_in, 2
  %ok2 = and i1 %h2, %r2
  br i1 %ok2, label %dec2, label %chk3
dec2:
  %i_p1 = add i32 %i, 1
  %i1_64 = zext i32 %i_p1 to i64
  %p1 = getelementptr i8, ptr %u8, i64 %i1_64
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
  %r3 = icmp sge i32 %rem_in, 3
  %ok3 = and i1 %h3, %r3
  br i1 %ok3, label %dec3, label %chk4
dec3:
  %p3_1 = getelementptr i8, ptr %u8, i64 %i64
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
  %r4 = icmp sge i32 %rem_in, 4
  %ok4 = and i1 %h4, %r4
  br i1 %ok4, label %dec4, label %dec_bad
dec4:
  %p4_0 = getelementptr i8, ptr %u8, i64 %i64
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
  %adv = phi i32 [ 1, %dec1 ], [ 2, %dec2_ok ], [ 3, %dec3_ok ], [ 4, %dec4_ok ], [ 1, %dec_bad ]
  %is_bmp = icmp ule i32 %cp, 65535
  %need_u = select i1 %is_bmp, i32 1, i32 2
  br i1 %measuring, label %meas_step, label %chk_cap
meas_step:
  %m_rem = sub i32 2147483647, %o
  %m_fits = icmp sge i32 %m_rem, %need_u
  %o_m0 = add i32 %o, %need_u
  %o_m = select i1 %m_fits, i32 %o_m0, i32 2147483647
  br label %step
chk_cap:
  %rem = sub i32 %out_max, %o
  %fits = icmp sge i32 %rem, %need_u
  br i1 %fits, label %write_cp, label %done
write_cp:
  %o_end = add i32 %o, %need_u
  %o64 = zext i32 %o to i64
  br i1 %is_bmp, label %write_bmp, label %write_surr
write_bmp:
  %u16 = trunc i32 %cp to i16
  %wp = getelementptr i16, ptr %out_w, i64 %o64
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
  %wp1 = getelementptr i16, ptr %out_w, i64 %o64
  %wp2 = getelementptr i16, ptr %wp1, i64 1
  store i16 %hi16, ptr %wp1, align 2
  store i16 %lo16, ptr %wp2, align 2
  br label %step
step:
  %o_next = phi i32 [ %o_m, %meas_step ], [ %o_end, %write_bmp ], [ %o_end, %write_surr ]
  %i_next = add i32 %i, %adv
  br label %loop
done:
  ret i32 %o
}

define dso_local i32 @lml_utf8_to_utf16_buf(ptr captures(address_is_null) %utf8, i32 %utf8_len, ptr captures(address_is_null) %out_w, i32 %out_cap) minsize optsize nounwind memory(argmem: readwrite) {
entry:
  %bad_cap = icmp sle i32 %out_cap, 0
  %bad_out = icmp eq ptr %out_w, null
  %bad = or i1 %bad_cap, %bad_out
  br i1 %bad, label %ret0, label %chk
chk:
  %is_null = icmp eq ptr %utf8, null
  br i1 %is_null, label %empty_out, label %get_len
get_len:
  %neg = icmp slt i32 %utf8_len, 0
  br i1 %neg, label %calc_len, label %have_len
calc_len:
  %sl = call i32 @lml_str_len(ptr %utf8)
  br label %have_len
have_len:
  %elen = phi i32 [ %utf8_len, %get_len ], [ %sl, %calc_len ]
  %is_z = icmp sle i32 %elen, 0
  br i1 %is_z, label %empty_out, label %convert
empty_out:
  store i16 0, ptr %out_w, align 2
  ret i32 0
convert:
  %max = sub i32 %out_cap, 1
  %n = call i32 @lml_utf8_to_utf16_raw(ptr %utf8, i32 %elen, ptr %out_w, i32 %max)
  %idx = zext i32 %n to i64
  %nul_p = getelementptr i16, ptr %out_w, i64 %idx
  store i16 0, ptr %nul_p, align 2
  ret i32 %n
ret0:
  ret i32 0
}

define dso_local ptr @lml_utf8_to_utf16_alloc(ptr captures(address_is_null) %utf8, i32 %utf8_len) minsize optsize nounwind {
entry:
  %is_null = icmp eq ptr %utf8, null
  br i1 %is_null, label %alloc_empty, label %get_len
get_len:
  %neg = icmp slt i32 %utf8_len, 0
  br i1 %neg, label %calc_len, label %have_len
calc_len:
  %sl = call i32 @lml_str_len(ptr %utf8)
  br label %have_len
have_len:
  %elen = phi i32 [ %utf8_len, %get_len ], [ %sl, %calc_len ]
  %is_z = icmp sle i32 %elen, 0
  br i1 %is_z, label %alloc_empty, label %measure
alloc_empty:
  %e = call ptr @lml_alloc_zero(i64 2)
  ret ptr %e
measure:
  %need = call i32 @lml_utf8_to_utf16_raw(ptr %utf8, i32 %elen, ptr null, i32 0)
  %sat = icmp eq i32 %need, 2147483647
  br i1 %sat, label %ret_null, label %chk_need
chk_need:
  %ok = icmp sgt i32 %need, 0
  br i1 %ok, label %alloc, label %alloc_empty
alloc:
  %units = add i32 %need, 1
  %units64 = zext i32 %units to i64
  %bytes = mul i64 %units64, 2
  %buf = call ptr @lml_alloc_zero(i64 %bytes)
  %bn = icmp eq ptr %buf, null
  br i1 %bn, label %ret_null, label %fill
fill:
  %w = call i32 @lml_utf8_to_utf16_raw(ptr %utf8, i32 %elen, ptr %buf, i32 %need)
  %widx = zext i32 %w to i64
  %np = getelementptr i16, ptr %buf, i64 %widx
  store i16 0, ptr %np, align 2
  ret ptr %buf
ret_null:
  ret ptr null
}

; Internal UTF-16 -> UTF-8 converter.
; When out_u8 == null, returns exact UTF-8 byte count needed.
define internal i32 @lml_utf16_to_utf8_raw(ptr captures(none) %wstr, i32 %wlen, ptr captures(address_is_null) %out_u8, i32 %out_max) minsize optsize nounwind memory(argmem: readwrite) {
entry:
  %measuring = icmp eq ptr %out_u8, null
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i_next, %step ]
  %o = phi i32 [ 0, %entry ], [ %o_next, %step ]
  %done_in = icmp sge i32 %i, %wlen
  br i1 %done_in, label %done, label %decode
decode:
  %i64 = zext i32 %i to i64
  %p0 = getelementptr i16, ptr %wstr, i64 %i64
  %u0_16 = load i16, ptr %p0, align 2
  %u0 = zext i16 %u0_16 to i32
  %hs1 = icmp uge i32 %u0, 55296 ; 0xD800
  %hs2 = icmp ule i32 %u0, 56319 ; 0xDBFF
  %is_hi = and i1 %hs1, %hs2
  %ip1 = add i32 %i, 1
  %has_next = icmp slt i32 %ip1, %wlen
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
  %adv = phi i32 [ 2, %dec_pair ], [ 1, %single ]
  %lt80 = icmp ult i32 %cp, 128
  %lt800 = icmp ult i32 %cp, 2048
  %lt10000 = icmp ult i32 %cp, 65536
  %n34 = select i1 %lt10000, i32 3, i32 4
  %n234 = select i1 %lt800, i32 2, i32 %n34
  %need_b = select i1 %lt80, i32 1, i32 %n234
  br i1 %measuring, label %meas_step, label %chk_cap
meas_step:
  %m_rem = sub i32 2147483647, %o
  %m_fits = icmp sge i32 %m_rem, %need_b
  %o_m0 = add i32 %o, %need_b
  %o_m = select i1 %m_fits, i32 %o_m0, i32 2147483647
  br label %step
chk_cap:
  %rem = sub i32 %out_max, %o
  %fits = icmp sge i32 %rem, %need_b
  br i1 %fits, label %write_cp, label %done
write_cp:
  %o_end = add i32 %o, %need_b
  %o64 = zext i32 %o to i64
  %dst = getelementptr i8, ptr %out_u8, i64 %o64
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
  %o_next = phi i32 [ %o_m, %meas_step ], [ %o_end, %w1 ], [ %o_end, %w2 ], [ %o_end, %w3 ], [ %o_end, %w4 ]
  %i_next = add i32 %i, %adv
  br label %loop
done:
  ret i32 %o
}

define dso_local i32 @lml_utf16_to_utf8_buf(ptr captures(address_is_null) %wstr, i32 %wlen, ptr captures(address_is_null) %out_u8, i32 %out_cap) minsize optsize nounwind memory(argmem: readwrite) {
entry:
  %bad_cap = icmp sle i32 %out_cap, 0
  %bad_out = icmp eq ptr %out_u8, null
  %bad = or i1 %bad_cap, %bad_out
  br i1 %bad, label %ret0, label %chk
chk:
  %is_null = icmp eq ptr %wstr, null
  br i1 %is_null, label %empty_out, label %get_len
get_len:
  %neg = icmp slt i32 %wlen, 0
  br i1 %neg, label %calc_len, label %have_len
calc_len:
  %wl = call i32 @lml_wstr_len(ptr %wstr)
  br label %have_len
have_len:
  %elen = phi i32 [ %wlen, %get_len ], [ %wl, %calc_len ]
  %is_z = icmp sle i32 %elen, 0
  br i1 %is_z, label %empty_out, label %convert
empty_out:
  store i8 0, ptr %out_u8, align 1
  ret i32 0
convert:
  %max = sub i32 %out_cap, 1
  %n = call i32 @lml_utf16_to_utf8_raw(ptr %wstr, i32 %elen, ptr %out_u8, i32 %max)
  %idx = zext i32 %n to i64
  %nul_p = getelementptr i8, ptr %out_u8, i64 %idx
  store i8 0, ptr %nul_p, align 1
  ret i32 %n
ret0:
  ret i32 0
}

define dso_local ptr @lml_utf16_to_utf8_alloc(ptr captures(address_is_null) %wstr, ptr captures(address_is_null) %out_len) minsize optsize nounwind {
entry:
  %wlen = call i32 @lml_wstr_len(ptr %wstr)
  %is_z = icmp sle i32 %wlen, 0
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
  %need = call i32 @lml_utf16_to_utf8_raw(ptr %wstr, i32 %wlen, ptr null, i32 0)
  %sat = icmp eq i32 %need, 2147483647
  br i1 %sat, label %ret_null, label %chk_need
chk_need:
  %ok = icmp sgt i32 %need, 0
  br i1 %ok, label %alloc, label %alloc_empty
alloc:
  %bytes0 = add i32 %need, 1
  %bytes = zext i32 %bytes0 to i64
  %buf = call ptr @lml_alloc_zero(i64 %bytes)
  %bn = icmp eq ptr %buf, null
  br i1 %bn, label %ret_null, label %fill
fill:
  %w = call i32 @lml_utf16_to_utf8_raw(ptr %wstr, i32 %wlen, ptr %buf, i32 %need)
  %idx = zext i32 %w to i64
  %np = getelementptr i8, ptr %buf, i64 %idx
  store i8 0, ptr %np, align 1
  %has_o = icmp ne ptr %out_len, null
  br i1 %has_o, label %set_o, label %ret_b
set_o:
  store i32 %w, ptr %out_len, align 4
  br label %ret_b
ret_b:
  ret ptr %buf
ret_null:
  ret ptr null
}

attributes #0 = { nounwind "no-builtins" }
attributes #1 = { nounwind memory(read) "no-builtins" }
