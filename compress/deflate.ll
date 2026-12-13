; lml/compress (deflate.ll) -- Zero-CRT pure LLVM IR implementation of:
;   - IEEE 802.3 CRC32 (@lml_crc32)
;   - Adler-32 (@lml_adler32)
;   - Full RFC 1951 DEFLATE Inflate (stored, fixed Huffman, dynamic Huffman)
;   - RFC 1950 zlib decompress & compress (LZ77 hash-chain + fixed Huffman / stored)
;   - RFC 1952 gzip decompress

declare ptr @lml_alloc_zero(i64)
declare ptr @lml_realloc(ptr, i64)
declare void @lml_free(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)

; Bit reader state: { ptr src, i64 len, i64 pos, i64 bitbuf, i32 bitcnt }
%struct.BitReader = type { ptr, i64, i64, i64, i32 }

; Canonical Huffman decoder: max 15-bit codes, up to 288 symbols
; { [16 x i32] counts, [288 x i16] symbols }
%struct.HuffTable = type { [16 x i32], [288 x i16] }

; Bit writer state: { ptr dst, i64 cap, i64 pos, i64 bitbuf, i32 bitcnt, i32 err }
%struct.BitWriter = type { ptr, i64, i64, i64, i32, i32 }

; RFC 1951 Static Tables
@c_len_base = private constant [29 x i16] [
  i16 3, i16 4, i16 5, i16 6, i16 7, i16 8, i16 9, i16 10,
  i16 11, i16 13, i16 15, i16 17, i16 19, i16 23, i16 27, i16 31,
  i16 35, i16 43, i16 51, i16 59, i16 67, i16 83, i16 99, i16 115,
  i16 131, i16 163, i16 195, i16 227, i16 258
], align 2

@c_len_extra = private constant [29 x i8] [
  i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0,
  i8 1, i8 1, i8 1, i8 1, i8 2, i8 2, i8 2, i8 2,
  i8 3, i8 3, i8 3, i8 3, i8 4, i8 4, i8 4, i8 4,
  i8 5, i8 5, i8 5, i8 5, i8 0
], align 1

@c_dist_base = private constant [30 x i16] [
  i16 1, i16 2, i16 3, i16 4, i16 5, i16 7, i16 9, i16 13,
  i16 17, i16 25, i16 33, i16 49, i16 65, i16 97, i16 129, i16 193,
  i16 257, i16 385, i16 513, i16 769, i16 1025, i16 1537, i16 2049, i16 3073,
  i16 4097, i16 6145, i16 8193, i16 12289, i16 16385, i16 24577
], align 2

@c_dist_extra = private constant [30 x i8] [
  i8 0, i8 0, i8 0, i8 0, i8 1, i8 1, i8 2, i8 2,
  i8 3, i8 3, i8 4, i8 4, i8 5, i8 5, i8 6, i8 6,
  i8 7, i8 7, i8 8, i8 8, i8 9, i8 9, i8 10, i8 10,
  i8 11, i8 11, i8 12, i8 12, i8 13, i8 13
], align 1

@c_clen_order = private constant [19 x i8] [
  i8 16, i8 17, i8 18, i8 0, i8 8, i8 7, i8 9, i8 6,
  i8 10, i8 5, i8 11, i8 4, i8 12, i8 3, i8 13, i8 2,
  i8 14, i8 1, i8 15
], align 1

; ============================================================================
; CRC32 (IEEE 802.3, reflected polynomial 0xEDB88320) & Adler-32
; ============================================================================

@g_crc_table = internal global [256 x i32] zeroinitializer, align 16
@g_crc_ready = internal global i32 0, align 4

define internal void @crc32_init() nounwind {
entry:
  %r = load atomic i32, ptr @g_crc_ready acquire, align 4
  %done = icmp ne i32 %r, 0
  br i1 %done, label %ret_ok, label %build
build:
  br label %outer
outer:
  %n = phi i32 [ 0, %build ], [ %n1, %outer_next ]
  br label %inner
inner:
  %k = phi i32 [ 0, %outer ], [ %k1, %inner ]
  %c = phi i32 [ %n, %outer ], [ %cn, %inner ]
  %bit = and i32 %c, 1
  %shr = lshr i32 %c, 1
  %x = xor i32 %shr, -306674912 ; 0xEDB88320
  %is1 = icmp ne i32 %bit, 0
  %cn = select i1 %is1, i32 %x, i32 %shr
  %k1 = add i32 %k, 1
  %more_k = icmp slt i32 %k1, 8
  br i1 %more_k, label %inner, label %outer_next
outer_next:
  %n64 = zext i32 %n to i64
  %tp = getelementptr [256 x i32], ptr @g_crc_table, i64 0, i64 %n64
  store i32 %cn, ptr %tp, align 4
  %n1 = add i32 %n, 1
  %more_n = icmp slt i32 %n1, 256
  br i1 %more_n, label %outer, label %finish
finish:
  store atomic i32 1, ptr @g_crc_ready release, align 4
  ret void
ret_ok:
  ret void
}

define dso_local i32 @lml_crc32(ptr %data, i64 %len, i32 %init_crc) nounwind {
entry:
  call void @crc32_init()
  %c0 = xor i32 %init_crc, -1
  %empty = icmp sle i64 %len, 0
  br i1 %empty, label %done, label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %loop ]
  %c = phi i32 [ %c0, %entry ], [ %cn, %loop ]
  %bp = getelementptr i8, ptr %data, i64 %i
  %b = load i8, ptr %bp, align 1
  %b32 = zext i8 %b to i32
  %x0 = xor i32 %c, %b32
  %idx = and i32 %x0, 255
  %idx64 = zext i32 %idx to i64
  %tp = getelementptr [256 x i32], ptr @g_crc_table, i64 0, i64 %idx64
  %tv = load i32, ptr %tp, align 4
  %shr = lshr i32 %c, 8
  %cn = xor i32 %tv, %shr
  %i1 = add i64 %i, 1
  %more = icmp slt i64 %i1, %len
  br i1 %more, label %loop, label %done
done:
  %cf = phi i32 [ %c0, %entry ], [ %cn, %loop ]
  %res = xor i32 %cf, -1
  ret i32 %res
}

define dso_local i32 @lml_adler32(ptr %data, i64 %len) nounwind readonly {
entry:
  %empty = icmp sle i64 %len, 0
  br i1 %empty, label %done, label %outer
outer:
  %pos = phi i64 [ 0, %entry ], [ %next_pos, %mod_step ]
  %s1 = phi i32 [ 1, %entry ], [ %s1m, %mod_step ]
  %s2 = phi i32 [ 0, %entry ], [ %s2m, %mod_step ]
  %rem = sub i64 %len, %pos
  %gt = icmp sgt i64 %rem, 5552
  %chunk = select i1 %gt, i64 5552, i64 %rem
  %end = add i64 %pos, %chunk
  br label %inner
inner:
  %i = phi i64 [ %pos, %outer ], [ %i1, %inner ]
  %a = phi i32 [ %s1, %outer ], [ %an, %inner ]
  %b = phi i32 [ %s2, %outer ], [ %bn, %inner ]
  %bp = getelementptr i8, ptr %data, i64 %i
  %byte = load i8, ptr %bp, align 1
  %bv = zext i8 %byte to i32
  %an = add i32 %a, %bv
  %bn = add i32 %b, %an
  %i1 = add i64 %i, 1
  %imore = icmp slt i64 %i1, %end
  br i1 %imore, label %inner, label %mod_step
mod_step:
  %s1m = urem i32 %an, 65521
  %s2m = urem i32 %bn, 65521
  %next_pos = add i64 %pos, %chunk
  %omore = icmp slt i64 %next_pos, %len
  br i1 %omore, label %outer, label %done
done:
  %f1 = phi i32 [ 1, %entry ], [ %s1m, %mod_step ]
  %f2 = phi i32 [ 0, %entry ], [ %s2m, %mod_step ]
  %hi = shl i32 %f2, 16
  %res = or i32 %hi, %f1
  ret i32 %res
}

; ============================================================================
; BitReader & Canonical Huffman Decoder (RFC 1951 Inflate)
; ============================================================================

define internal void @br_refill(ptr %br, i32 %need) nounwind {
entry:
  %srcp = getelementptr %struct.BitReader, ptr %br, i64 0, i32 0
  %lenp = getelementptr %struct.BitReader, ptr %br, i64 0, i32 1
  %posp = getelementptr %struct.BitReader, ptr %br, i64 0, i32 2
  %bufp = getelementptr %struct.BitReader, ptr %br, i64 0, i32 3
  %cntp = getelementptr %struct.BitReader, ptr %br, i64 0, i32 4
  %src = load ptr, ptr %srcp, align 8
  %len = load i64, ptr %lenp, align 8
  %pos0 = load i64, ptr %posp, align 8
  %buf0 = load i64, ptr %bufp, align 8
  %cnt0 = load i32, ptr %cntp, align 4
  br label %loop
loop:
  %pos = phi i64 [ %pos0, %entry ], [ %pos1, %take ]
  %buf = phi i64 [ %buf0, %entry ], [ %buf1, %take ]
  %cnt = phi i32 [ %cnt0, %entry ], [ %cnt1, %take ]
  %need_more = icmp slt i32 %cnt, %need
  %has_byte = icmp slt i64 %pos, %len
  %go = and i1 %need_more, %has_byte
  br i1 %go, label %take, label %done
take:
  %bp = getelementptr i8, ptr %src, i64 %pos
  %b = load i8, ptr %bp, align 1
  %b64 = zext i8 %b to i64
  %sh = zext i32 %cnt to i64
  %bs = shl i64 %b64, %sh
  %buf1 = or i64 %buf, %bs
  %pos1 = add i64 %pos, 1
  %cnt1 = add i32 %cnt, 8
  br label %loop
done:
  store i64 %pos, ptr %posp, align 8
  store i64 %buf, ptr %bufp, align 8
  store i32 %cnt, ptr %cntp, align 4
  ret void
}

define internal i32 @br_read_bits(ptr %br, i32 %n) nounwind {
entry:
  %z = icmp sle i32 %n, 0
  br i1 %z, label %ret0, label %do_read
ret0:
  ret i32 0
do_read:
  call void @br_refill(ptr %br, i32 %n)
  %bufp = getelementptr %struct.BitReader, ptr %br, i64 0, i32 3
  %cntp = getelementptr %struct.BitReader, ptr %br, i64 0, i32 4
  %buf = load i64, ptr %bufp, align 8
  %cnt = load i32, ptr %cntp, align 4
  %n64 = zext i32 %n to i64
  %one = shl i64 1, %n64
  %mask = sub i64 %one, 1
  %val64 = and i64 %buf, %mask
  %nbuf = lshr i64 %buf, %n64
  %ncnt = sub i32 %cnt, %n
  store i64 %nbuf, ptr %bufp, align 8
  store i32 %ncnt, ptr %cntp, align 4
  %val = trunc i64 %val64 to i32
  ret i32 %val
}

define internal void @br_align_byte(ptr %br) nounwind {
entry:
  %bufp = getelementptr %struct.BitReader, ptr %br, i64 0, i32 3
  %cntp = getelementptr %struct.BitReader, ptr %br, i64 0, i32 4
  %buf = load i64, ptr %bufp, align 8
  %cnt = load i32, ptr %cntp, align 4
  %rem = and i32 %cnt, 7
  %r64 = zext i32 %rem to i64
  %nbuf = lshr i64 %buf, %r64
  %ncnt = sub i32 %cnt, %rem
  store i64 %nbuf, ptr %bufp, align 8
  store i32 %ncnt, ptr %cntp, align 4
  ret void
}

; Build canonical Huffman table from lengths[0..nsyms-1] (0..15)
define internal i32 @huff_build(ptr %ht, ptr %lens, i32 %nsyms) nounwind {
entry:
  %offs = alloca [16 x i32], align 4
  ; Zero counts[0..15]
  %cnt_base = getelementptr %struct.HuffTable, ptr %ht, i64 0, i32 0, i64 0
  call void @llvm.memset.p0.i8.i64(ptr %cnt_base, i8 0, i64 64, i1 false)
  br label %cnt_loop

cnt_loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %cnt_loop ]
  %i64 = sext i32 %i to i64
  %lp = getelementptr i8, ptr %lens, i64 %i64
  %lv = load i8, ptr %lp, align 1
  %l64 = zext i8 %lv to i64
  %cp = getelementptr %struct.HuffTable, ptr %ht, i64 0, i32 0, i64 %l64
  %cv = load i32, ptr %cp, align 4
  %cv1 = add i32 %cv, 1
  store i32 %cv1, ptr %cp, align 4
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, %nsyms
  br i1 %more, label %cnt_loop, label %chk_counts

chk_counts:
  store i32 0, ptr %cnt_base, align 4 ; ignore 0-length symbols in count
  ; Compute offsets[1..15]
  %o0 = getelementptr [16 x i32], ptr %offs, i64 0, i64 0
  store i32 0, ptr %o0, align 4
  %o1 = getelementptr [16 x i32], ptr %offs, i64 0, i64 1
  store i32 0, ptr %o1, align 4
  br label %off_loop

off_loop:
  %len = phi i64 [ 1, %chk_counts ], [ %len1, %off_loop ]
  %acc = phi i32 [ 0, %chk_counts ], [ %acc1, %off_loop ]
  %cp2 = getelementptr %struct.HuffTable, ptr %ht, i64 0, i32 0, i64 %len
  %c2 = load i32, ptr %cp2, align 4
  %acc1 = add i32 %acc, %c2
  %len1 = add i64 %len, 1
  %op = getelementptr [16 x i32], ptr %offs, i64 0, i64 %len1
  store i32 %acc1, ptr %op, align 4
  %omore = icmp slt i64 %len1, 15
  br i1 %omore, label %off_loop, label %fill_loop

fill_loop:
  %si = phi i32 [ 0, %off_loop ], [ %si1, %fill_next ]
  %si64 = sext i32 %si to i64
  %slp = getelementptr i8, ptr %lens, i64 %si64
  %slv = load i8, ptr %slp, align 1
  %nz = icmp ne i8 %slv, 0
  br i1 %nz, label %fill_store, label %fill_next

fill_store:
  %sl64 = zext i8 %slv to i64
  %fop = getelementptr [16 x i32], ptr %offs, i64 0, i64 %sl64
  %fo = load i32, ptr %fop, align 4
  %fo1 = add i32 %fo, 1
  store i32 %fo1, ptr %fop, align 4
  %fo64 = sext i32 %fo to i64
  %symp = getelementptr %struct.HuffTable, ptr %ht, i64 0, i32 1, i64 %fo64
  %si16 = trunc i32 %si to i16
  store i16 %si16, ptr %symp, align 2
  br label %fill_next

fill_next:
  %si1 = add i32 %si, 1
  %fmore = icmp slt i32 %si1, %nsyms
  br i1 %fmore, label %fill_loop, label %done

done:
  ret i32 1
}

; Decode one canonical Huffman symbol from BitReader (returns symbol or -1 on error)
define internal i32 @huff_decode(ptr %br, ptr %ht) nounwind {
entry:
  call void @br_refill(ptr %br, i32 15)
  %bufp = getelementptr %struct.BitReader, ptr %br, i64 0, i32 3
  %cntp = getelementptr %struct.BitReader, ptr %br, i64 0, i32 4
  %buf0 = load i64, ptr %bufp, align 8
  %cnt0 = load i32, ptr %cntp, align 4
  br label %loop

loop:
  %len = phi i32 [ 1, %entry ], [ %len1, %next ]
  %code = phi i32 [ 0, %entry ], [ %code1, %next ]
  %first = phi i32 [ 0, %entry ], [ %first1, %next ]
  %index = phi i32 [ 0, %entry ], [ %index1, %next ]
  %buf = phi i64 [ %buf0, %entry ], [ %buf1, %next ]
  %bit64 = and i64 %buf, 1
  %bit = trunc i64 %bit64 to i32
  %buf1 = lshr i64 %buf, 1
  %code_b = or i32 %code, %bit
  %l64 = zext i32 %len to i64
  %cp = getelementptr %struct.HuffTable, ptr %ht, i64 0, i32 0, i64 %l64
  %count = load i32, ptr %cp, align 4
  %diff = sub i32 %code_b, %count
  %hit = icmp slt i32 %diff, %first
  br i1 %hit, label %found, label %next

found:
  store i64 %buf1, ptr %bufp, align 8
  %ncnt = sub i32 %cnt0, %len
  store i32 %ncnt, ptr %cntp, align 4
  %rel = sub i32 %code_b, %first
  %sym_idx = add i32 %index, %rel
  %si64 = sext i32 %sym_idx to i64
  %sp = getelementptr %struct.HuffTable, ptr %ht, i64 0, i32 1, i64 %si64
  %sym16 = load i16, ptr %sp, align 2
  %sym = zext i16 %sym16 to i32
  ret i32 %sym

next:
  %index1 = add i32 %index, %count
  %f_add = add i32 %first, %count
  %first1 = shl i32 %f_add, 1
  %code1 = shl i32 %code_b, 1
  %len1 = add i32 %len, 1
  %more = icmp sle i32 %len1, 15
  br i1 %more, label %loop, label %fail

fail:
  ret i32 -1
}

; Build RFC 1951 fixed Huffman tables
define internal void @build_fixed_tables(ptr %lt, ptr %dt) nounwind {
entry:
  %ll = alloca [288 x i8], align 1
  %dl = alloca [32 x i8], align 1
  br label %l1
l1:
  %i = phi i64 [ 0, %entry ], [ %i1, %l1 ]
  %p = getelementptr [288 x i8], ptr %ll, i64 0, i64 %i
  %lt144 = icmp slt i64 %i, 144
  %lt256 = icmp slt i64 %i, 256
  %lt280 = icmp slt i64 %i, 280
  %v0 = select i1 %lt280, i8 7, i8 8
  %v1 = select i1 %lt256, i8 9, i8 %v0
  %v = select i1 %lt144, i8 8, i8 %v1
  store i8 %v, ptr %p, align 1
  %i1 = add i64 %i, 1
  %m1 = icmp slt i64 %i1, 288
  br i1 %m1, label %l1, label %d1
d1:
  %dp0 = getelementptr [32 x i8], ptr %dl, i64 0, i64 0
  call void @llvm.memset.p0.i8.i64(ptr %dp0, i8 5, i64 32, i1 false)
  %lp0 = getelementptr [288 x i8], ptr %ll, i64 0, i64 0
  %ok1 = call i32 @huff_build(ptr %lt, ptr %lp0, i32 288)
  %ok2 = call i32 @huff_build(ptr %dt, ptr %dp0, i32 32)
  ret void
}

; Raw RFC 1951 DEFLATE inflate into caller buffer.
; Returns 1 on success, 0 on error/overflow. Writes decompressed length to *out_len.
define dso_local i32 @lml_inflate_raw(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr %out_len) nounwind {
entry:
  %br = alloca %struct.BitReader, align 8
  %lt = alloca %struct.HuffTable, align 4
  %dt = alloca %struct.HuffTable, align 4
  %ct = alloca %struct.HuffTable, align 4
  %clens = alloca [19 x i8], align 1
  %all_lens = alloca [320 x i8], align 1
  %out_pos = alloca i64, align 8

  %br0 = getelementptr %struct.BitReader, ptr %br, i64 0, i32 0
  %br1 = getelementptr %struct.BitReader, ptr %br, i64 0, i32 1
  %br2 = getelementptr %struct.BitReader, ptr %br, i64 0, i32 2
  %br3 = getelementptr %struct.BitReader, ptr %br, i64 0, i32 3
  %br4 = getelementptr %struct.BitReader, ptr %br, i64 0, i32 4
  store ptr %src, ptr %br0, align 8
  store i64 %src_len, ptr %br1, align 8
  store i64 0, ptr %br2, align 8
  store i64 0, ptr %br3, align 8
  store i32 0, ptr %br4, align 4
  store i64 0, ptr %out_pos, align 8
  br label %block_loop

block_loop:
  %bfinal = call i32 @br_read_bits(ptr %br, i32 1)
  %btype = call i32 @br_read_bits(ptr %br, i32 2)
  %is_stored = icmp eq i32 %btype, 0
  br i1 %is_stored, label %do_stored, label %chk_fixed

do_stored:
  call void @br_align_byte(ptr %br)
  %s_lo = call i32 @br_read_bits(ptr %br, i32 8)
  %s_hi = call i32 @br_read_bits(ptr %br, i32 8)
  %ns_lo = call i32 @br_read_bits(ptr %br, i32 8)
  %ns_hi = call i32 @br_read_bits(ptr %br, i32 8)
  %shi = shl i32 %s_hi, 8
  %slen = or i32 %s_lo, %shi
  %nshi = shl i32 %ns_hi, 8
  %nslen = or i32 %ns_lo, %nshi
  %xchk = xor i32 %slen, %nslen
  %chk_ok = icmp eq i32 %xchk, 65535
  br i1 %chk_ok, label %stored_copy, label %fail

stored_copy:
  %slen64 = zext i32 %slen to i64
  %op_s = load i64, ptr %out_pos, align 8
  %end_s = add i64 %op_s, %slen64
  %fit_s = icmp sle i64 %end_s, %dst_cap
  br i1 %fit_s, label %stored_loop_chk, label %fail

stored_loop_chk:
  %sz_zero = icmp eq i64 %slen64, 0
  br i1 %sz_zero, label %block_done, label %stored_loop

stored_loop:
  %si = phi i64 [ 0, %stored_loop_chk ], [ %si1, %stored_loop ]
  %sb32 = call i32 @br_read_bits(ptr %br, i32 8)
  %sb = trunc i32 %sb32 to i8
  %dp_i = add i64 %op_s, %si
  %dp = getelementptr i8, ptr %dst, i64 %dp_i
  store i8 %sb, ptr %dp, align 1
  %si1 = add i64 %si, 1
  %smore = icmp slt i64 %si1, %slen64
  br i1 %smore, label %stored_loop, label %stored_done

stored_done:
  store i64 %end_s, ptr %out_pos, align 8
  br label %block_done

chk_fixed:
  %is_fixed = icmp eq i32 %btype, 1
  br i1 %is_fixed, label %do_fixed, label %chk_dyn

do_fixed:
  call void @build_fixed_tables(ptr %lt, ptr %dt)
  br label %huff_loop

chk_dyn:
  %is_dyn = icmp eq i32 %btype, 2
  br i1 %is_dyn, label %do_dyn, label %fail

do_dyn:
  %hlit0 = call i32 @br_read_bits(ptr %br, i32 5)
  %hdist0 = call i32 @br_read_bits(ptr %br, i32 5)
  %hclen0 = call i32 @br_read_bits(ptr %br, i32 4)
  %hlit = add i32 %hlit0, 257
  %hdist = add i32 %hdist0, 1
  %hclen = add i32 %hclen0, 4
  %cl0 = getelementptr [19 x i8], ptr %clens, i64 0, i64 0
  call void @llvm.memset.p0.i8.i64(ptr %cl0, i8 0, i64 19, i1 false)
  br label %cl_loop

cl_loop:
  %ci = phi i32 [ 0, %do_dyn ], [ %ci1, %cl_loop ]
  %cv32 = call i32 @br_read_bits(ptr %br, i32 3)
  %cv = trunc i32 %cv32 to i8
  %ci64 = sext i32 %ci to i64
  %ordp = getelementptr [19 x i8], ptr @c_clen_order, i64 0, i64 %ci64
  %ord = load i8, ptr %ordp, align 1
  %ord64 = zext i8 %ord to i64
  %clp = getelementptr [19 x i8], ptr %clens, i64 0, i64 %ord64
  store i8 %cv, ptr %clp, align 1
  %ci1 = add i32 %ci, 1
  %cmore = icmp slt i32 %ci1, %hclen
  br i1 %cmore, label %cl_loop, label %cl_build

cl_build:
  %cb_ok = call i32 @huff_build(ptr %ct, ptr %cl0, i32 19)
  %tot_syms = add i32 %hlit, %hdist
  %tot_ok = icmp sle i32 %tot_syms, 320
  br i1 %tot_ok, label %al_loop, label %fail

al_loop:
  %ai = phi i32 [ 0, %cl_build ], [ %ai_n, %al_next ]
  %adone = icmp sge i32 %ai, %tot_syms
  br i1 %adone, label %al_build, label %al_step

al_step:
  %csym = call i32 @huff_decode(ptr %br, ptr %ct)
  %c_err = icmp slt i32 %csym, 0
  br i1 %c_err, label %fail, label %al_chk16

al_chk16:
  %is_lit = icmp slt i32 %csym, 16
  br i1 %is_lit, label %al_lit, label %al_rep

al_lit:
  %ai64 = sext i32 %ai to i64
  %ap = getelementptr [320 x i8], ptr %all_lens, i64 0, i64 %ai64
  %cb = trunc i32 %csym to i8
  store i8 %cb, ptr %ap, align 1
  %ai_l = add i32 %ai, 1
  br label %al_next

al_rep:
  %is16 = icmp eq i32 %csym, 16
  br i1 %is16, label %rep16, label %chk17

rep16:
  %has_prev = icmp sgt i32 %ai, 0
  br i1 %has_prev, label %rep16_ok, label %fail
rep16_ok:
  %pm1 = sub i32 %ai, 1
  %pm1_64 = sext i32 %pm1 to i64
  %prevp = getelementptr [320 x i8], ptr %all_lens, i64 0, i64 %pm1_64
  %prev_v = load i8, ptr %prevp, align 1
  %e16 = call i32 @br_read_bits(ptr %br, i32 2)
  %cnt16 = add i32 %e16, 3
  br label %do_rep

chk17:
  %is17 = icmp eq i32 %csym, 17
  br i1 %is17, label %rep17, label %rep18

rep17:
  %e17 = call i32 @br_read_bits(ptr %br, i32 3)
  %cnt17 = add i32 %e17, 3
  br label %do_rep

rep18:
  %e18 = call i32 @br_read_bits(ptr %br, i32 7)
  %cnt18 = add i32 %e18, 11
  br label %do_rep

do_rep:
  %rep_v = phi i8 [ %prev_v, %rep16_ok ], [ 0, %rep17 ], [ 0, %rep18 ]
  %rep_n = phi i32 [ %cnt16, %rep16_ok ], [ %cnt17, %rep17 ], [ %cnt18, %rep18 ]
  %ai_end = add i32 %ai, %rep_n
  %rep_fit = icmp sle i32 %ai_end, %tot_syms
  br i1 %rep_fit, label %rep_fill, label %fail

rep_fill:
  %ri = phi i32 [ %ai, %do_rep ], [ %ri1, %rep_fill ]
  %ri64 = sext i32 %ri to i64
  %rp = getelementptr [320 x i8], ptr %all_lens, i64 0, i64 %ri64
  store i8 %rep_v, ptr %rp, align 1
  %ri1 = add i32 %ri, 1
  %rmore = icmp slt i32 %ri1, %ai_end
  br i1 %rmore, label %rep_fill, label %al_next

al_next:
  %ai_n = phi i32 [ %ai_l, %al_lit ], [ %ai_end, %rep_fill ]
  br label %al_loop

al_build:
  %al0 = getelementptr [320 x i8], ptr %all_lens, i64 0, i64 0
  %hlit64 = sext i32 %hlit to i64
  %dl0 = getelementptr [320 x i8], ptr %all_lens, i64 0, i64 %hlit64
  %bl_ok = call i32 @huff_build(ptr %lt, ptr %al0, i32 %hlit)
  %bd_ok = call i32 @huff_build(ptr %dt, ptr %dl0, i32 %hdist)
  br label %huff_loop

; Main symbol decoding loop (fixed & dynamic blocks)
huff_loop:
  %sym = call i32 @huff_decode(ptr %br, ptr %lt)
  %s_err = icmp slt i32 %sym, 0
  br i1 %s_err, label %fail, label %sym_chk

sym_chk:
  %is_lit_b = icmp slt i32 %sym, 256
  br i1 %is_lit_b, label %emit_lit, label %chk_eob

emit_lit:
  %op_l = load i64, ptr %out_pos, align 8
  %fit_l = icmp slt i64 %op_l, %dst_cap
  br i1 %fit_l, label %store_lit, label %fail

store_lit:
  %lp_d = getelementptr i8, ptr %dst, i64 %op_l
  %sb_l = trunc i32 %sym to i8
  store i8 %sb_l, ptr %lp_d, align 1
  %op_l1 = add i64 %op_l, 1
  store i64 %op_l1, ptr %out_pos, align 8
  br label %huff_loop

chk_eob:
  %is_eob = icmp eq i32 %sym, 256
  br i1 %is_eob, label %block_done, label %do_match

do_match:
  %lidx = sub i32 %sym, 257
  %lidx_ok = icmp ult i32 %lidx, 29
  br i1 %lidx_ok, label %match_len, label %fail

match_len:
  %li64 = zext i32 %lidx to i64
  %lbp = getelementptr [29 x i16], ptr @c_len_base, i64 0, i64 %li64
  %lep = getelementptr [29 x i8], ptr @c_len_extra, i64 0, i64 %li64
  %lb16 = load i16, ptr %lbp, align 2
  %le8 = load i8, ptr %lep, align 1
  %lb = zext i16 %lb16 to i32
  %le = zext i8 %le8 to i32
  %lex = call i32 @br_read_bits(ptr %br, i32 %le)
  %mlen = add i32 %lb, %lex

  %dsym = call i32 @huff_decode(ptr %br, ptr %dt)
  %ds_ok = icmp ult i32 %dsym, 30
  br i1 %ds_ok, label %match_dist, label %fail

match_dist:
  %di64 = zext i32 %dsym to i64
  %dbp = getelementptr [30 x i16], ptr @c_dist_base, i64 0, i64 %di64
  %dep = getelementptr [30 x i8], ptr @c_dist_extra, i64 0, i64 %di64
  %db16 = load i16, ptr %dbp, align 2
  %de8 = load i8, ptr %dep, align 1
  %db = zext i16 %db16 to i32
  %de = zext i8 %de8 to i32
  %dex = call i32 @br_read_bits(ptr %br, i32 %de)
  %mdist = add i32 %db, %dex

  %op_m = load i64, ptr %out_pos, align 8
  %mdist64 = zext i32 %mdist to i64
  %mlen64 = zext i32 %mlen to i64
  %dist_ok = icmp ule i64 %mdist64, %op_m
  %end_m = add i64 %op_m, %mlen64
  %fit_m = icmp sle i64 %end_m, %dst_cap
  %mok = and i1 %dist_ok, %fit_m
  br i1 %mok, label %copy_loop, label %fail

copy_loop:
  %k = phi i64 [ 0, %match_dist ], [ %k1, %copy_loop ]
  %cur_dst = add i64 %op_m, %k
  %cur_src = sub i64 %cur_dst, %mdist64
  %sp_m = getelementptr i8, ptr %dst, i64 %cur_src
  %dp_m = getelementptr i8, ptr %dst, i64 %cur_dst
  %mb = load i8, ptr %sp_m, align 1
  store i8 %mb, ptr %dp_m, align 1
  %k1 = add i64 %k, 1
  %kmore = icmp slt i64 %k1, %mlen64
  br i1 %kmore, label %copy_loop, label %copy_done

copy_done:
  store i64 %end_m, ptr %out_pos, align 8
  br label %huff_loop

block_done:
  %is_final = icmp ne i32 %bfinal, 0
  br i1 %is_final, label %success, label %block_loop

success:
  %fin_len = load i64, ptr %out_pos, align 8
  store i64 %fin_len, ptr %out_len, align 8
  ret i32 1

fail:
  ret i32 0
}

; ============================================================================
; RFC 1950 zlib Decompress & RFC 1952 gzip Decompress
; ============================================================================

define dso_local i32 @lml_zlib_decompress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr %out_len) nounwind {
entry:
  %ok_len = icmp sge i64 %src_len, 6
  br i1 %ok_len, label %chk_hdr, label %fail
chk_hdr:
  %b0 = load i8, ptr %src, align 1
  %p1 = getelementptr i8, ptr %src, i64 1
  %b1 = load i8, ptr %p1, align 1
  %cm = and i8 %b0, 15
  %is_deflate = icmp eq i8 %cm, 8
  %b0_32 = zext i8 %b0 to i32
  %b1_32 = zext i8 %b1 to i32
  %hdr0 = shl i32 %b0_32, 8
  %hdr = or i32 %hdr0, %b1_32
  %rem31 = urem i32 %hdr, 31
  %mod_ok = icmp eq i32 %rem31, 0
  %fdict = and i8 %b1, 32
  %no_dict = icmp eq i8 %fdict, 0
  %h01 = and i1 %is_deflate, %mod_ok
  %hok = and i1 %h01, %no_dict
  br i1 %hok, label %do_inf, label %fail
do_inf:
  %raw_p = getelementptr i8, ptr %src, i64 2
  %raw_len = sub i64 %src_len, 6
  %inf_ok = call i32 @lml_inflate_raw(ptr %raw_p, i64 %raw_len, ptr %dst, i64 %dst_cap, ptr %out_len)
  %iok = icmp ne i32 %inf_ok, 0
  br i1 %iok, label %chk_adler, label %fail
chk_adler:
  %olen = load i64, ptr %out_len, align 8
  %calc = call i32 @lml_adler32(ptr %dst, i64 %olen)
  %ao = sub i64 %src_len, 4
  %ap0 = getelementptr i8, ptr %src, i64 %ao
  %ao1 = add i64 %ao, 1
  %ao2 = add i64 %ao, 2
  %ao3 = add i64 %ao, 3
  %ap1 = getelementptr i8, ptr %src, i64 %ao1
  %ap2 = getelementptr i8, ptr %src, i64 %ao2
  %ap3 = getelementptr i8, ptr %src, i64 %ao3
  %a0 = load i8, ptr %ap0, align 1
  %a1 = load i8, ptr %ap1, align 1
  %a2 = load i8, ptr %ap2, align 1
  %a3 = load i8, ptr %ap3, align 1
  %a0_32 = zext i8 %a0 to i32
  %a1_32 = zext i8 %a1 to i32
  %a2_32 = zext i8 %a2 to i32
  %a3_32 = zext i8 %a3 to i32
  %s0 = shl i32 %a0_32, 24
  %s1 = shl i32 %a1_32, 16
  %s2 = shl i32 %a2_32, 8
  %e01 = or i32 %s0, %s1
  %e23 = or i32 %s2, %a3_32
  %exp_adler = or i32 %e01, %e23
  %eq = icmp eq i32 %calc, %exp_adler
  br i1 %eq, label %ok, label %fail
ok:
  ret i32 1
fail:
  ret i32 0
}

; Gzip decompress allocating output buffer (*out_buf via @lml_alloc, caller calls @lml_free).
define dso_local i32 @lml_gzip_decompress(ptr %src, i64 %src_len, ptr %out_buf, ptr %out_len) nounwind {
entry:
  %r = call i32 @lml_gzip_decompress_capped(ptr %src, i64 %src_len, i64 0, ptr %out_buf, ptr %out_len)
  ret i32 %r
}

define dso_local i32 @lml_gzip_decompress_capped(ptr %src, i64 %src_len, i64 %max_out, ptr %out_buf, ptr %out_len) nounwind {
entry:
  %ok_len = icmp sge i64 %src_len, 18
  br i1 %ok_len, label %chk_magic, label %fail
chk_magic:
  %m0 = load i8, ptr %src, align 1
  %p1 = getelementptr i8, ptr %src, i64 1
  %p2 = getelementptr i8, ptr %src, i64 2
  %p3 = getelementptr i8, ptr %src, i64 3
  %m1 = load i8, ptr %p1, align 1
  %cm = load i8, ptr %p2, align 1
  %flg = load i8, ptr %p3, align 1
  %ok0 = icmp eq i8 %m0, 31 ; 0x1F
  %ok1 = icmp eq i8 %m1, -117 ; 0x8B
  %ok2 = icmp eq i8 %cm, 8
  %a01 = and i1 %ok0, %ok1
  %a012 = and i1 %a01, %ok2
  br i1 %a012, label %parse_hdr, label %fail
parse_hdr:
  ; Skip FEXTRA (4), FNAME (8), FCOMMENT (16), FHCRC (2)
  %has_ex = and i8 %flg, 4
  %b_ex = icmp ne i8 %has_ex, 0
  br i1 %b_ex, label %skip_ex, label %chk_name
skip_ex:
  %ex_lo_p = getelementptr i8, ptr %src, i64 10
  %ex_hi_p = getelementptr i8, ptr %src, i64 11
  %ex_lo = load i8, ptr %ex_lo_p, align 1
  %ex_hi = load i8, ptr %ex_hi_p, align 1
  %ex_l64 = zext i8 %ex_lo to i64
  %ex_h64 = zext i8 %ex_hi to i64
  %ex_hs = shl i64 %ex_h64, 8
  %ex_len = or i64 %ex_l64, %ex_hs
  %pos_ex = add i64 12, %ex_len
  %ex_oob = icmp sgt i64 %pos_ex, %src_len
  br i1 %ex_oob, label %fail, label %chk_name
chk_name:
  %pos1 = phi i64 [ 10, %parse_hdr ], [ %pos_ex, %skip_ex ]
  %has_nm = and i8 %flg, 8
  %b_nm = icmp ne i8 %has_nm, 0
  br i1 %b_nm, label %skip_nm, label %chk_cmt
skip_nm:
  %pn = phi i64 [ %pos1, %chk_name ], [ %pn1, %sn_ld ]
  %oob_n = icmp sge i64 %pn, %src_len
  br i1 %oob_n, label %fail, label %sn_ld
sn_ld:
  %np = getelementptr i8, ptr %src, i64 %pn
  %nb = load i8, ptr %np, align 1
  %pn1 = add i64 %pn, 1
  %nz = icmp ne i8 %nb, 0
  br i1 %nz, label %skip_nm, label %chk_cmt
chk_cmt:
  %pos2 = phi i64 [ %pos1, %chk_name ], [ %pn1, %sn_ld ]
  %has_cm = and i8 %flg, 16
  %b_cm = icmp ne i8 %has_cm, 0
  br i1 %b_cm, label %skip_cm, label %chk_hcrc
skip_cm:
  %pc = phi i64 [ %pos2, %chk_cmt ], [ %pc1, %sc_ld ]
  %oob_c = icmp sge i64 %pc, %src_len
  br i1 %oob_c, label %fail, label %sc_ld
sc_ld:
  %cp = getelementptr i8, ptr %src, i64 %pc
  %cb = load i8, ptr %cp, align 1
  %pc1 = add i64 %pc, 1
  %cz = icmp ne i8 %cb, 0
  br i1 %cz, label %skip_cm, label %chk_hcrc
chk_hcrc:
  %pos3 = phi i64 [ %pos2, %chk_cmt ], [ %pc1, %sc_ld ]
  %has_hc = and i8 %flg, 2
  %b_hc = icmp ne i8 %has_hc, 0
  %pos3_2 = add i64 %pos3, 2
  %pos = select i1 %b_hc, i64 %pos3_2, i64 %pos3
  %tail_start = sub i64 %src_len, 8
  %ok_pos = icmp slt i64 %pos, %tail_start
  br i1 %ok_pos, label %read_isize, label %fail
read_isize:
  ; Read ISIZE (little-endian u32 at src_len - 4)
  %is_off = sub i64 %src_len, 4
  %isp = getelementptr i8, ptr %src, i64 %is_off
  %isize32 = load i32, ptr %isp, align 1
  %isize = zext i32 %isize32 to i64
  %has_cap = icmp sgt i64 %max_out, 0
  %over_cap = icmp ugt i64 %isize, %max_out
  %reject_cap = and i1 %has_cap, %over_cap
  br i1 %reject_cap, label %fail, label %do_gz_alloc
do_gz_alloc:
  %alloc_sz0 = icmp eq i64 %isize, 0
  %alloc_sz = select i1 %alloc_sz0, i64 64, i64 %isize
  %buf = call ptr @lml_alloc_zero(i64 %alloc_sz)
  %buf_ok = icmp ne ptr %buf, null
  br i1 %buf_ok, label %do_gz_inf, label %fail
do_gz_inf:
  %raw_p = getelementptr i8, ptr %src, i64 %pos
  %raw_len = sub i64 %tail_start, %pos
  %inf_ok = call i32 @lml_inflate_raw(ptr %raw_p, i64 %raw_len, ptr %buf, i64 %alloc_sz, ptr %out_len)
  %iok = icmp ne i32 %inf_ok, 0
  br i1 %iok, label %chk_crc, label %fail_free
chk_crc:
  %olen = load i64, ptr %out_len, align 8
  %calc = call i32 @lml_crc32(ptr %buf, i64 %olen, i32 0)
  %crcp = getelementptr i8, ptr %src, i64 %tail_start
  %exp_crc = load i32, ptr %crcp, align 1
  %eq = icmp eq i32 %calc, %exp_crc
  br i1 %eq, label %ok, label %fail_free
ok:
  store ptr %buf, ptr %out_buf, align 8
  ret i32 1
fail_free:
  call void @lml_free(ptr %buf)
  ret i32 0
fail:
  ret i32 0
}

; ============================================================================
; BitWriter & RFC 1951 DEFLATE Compressor (LZ77 + Fixed Huffman, Stored fallback)
; ============================================================================

define internal void @bw_write_bits(ptr %bw, i32 %val, i32 %nbits) nounwind {
entry:
  %z = icmp sle i32 %nbits, 0
  br i1 %z, label %done, label %do_w
do_w:
  %dstp = getelementptr %struct.BitWriter, ptr %bw, i64 0, i32 0
  %capp = getelementptr %struct.BitWriter, ptr %bw, i64 0, i32 1
  %posp = getelementptr %struct.BitWriter, ptr %bw, i64 0, i32 2
  %bufp = getelementptr %struct.BitWriter, ptr %bw, i64 0, i32 3
  %cntp = getelementptr %struct.BitWriter, ptr %bw, i64 0, i32 4
  %errp = getelementptr %struct.BitWriter, ptr %bw, i64 0, i32 5
  %dst = load ptr, ptr %dstp, align 8
  %cap = load i64, ptr %capp, align 8
  %pos0 = load i64, ptr %posp, align 8
  %buf0 = load i64, ptr %bufp, align 8
  %cnt0 = load i32, ptr %cntp, align 4

  %v64 = zext i32 %val to i64
  %sh = zext i32 %cnt0 to i64
  %vs = shl i64 %v64, %sh
  %buf1 = or i64 %buf0, %vs
  %cnt1 = add i32 %cnt0, %nbits
  br label %flush
flush:
  %pos = phi i64 [ %pos0, %do_w ], [ %pos_n, %emit ]
  %buf = phi i64 [ %buf1, %do_w ], [ %buf_n, %emit ]
  %cnt = phi i32 [ %cnt1, %do_w ], [ %cnt_n, %emit ]
  %ge8 = icmp sge i32 %cnt, 8
  br i1 %ge8, label %chk_cap, label %save
chk_cap:
  %fit = icmp slt i64 %pos, %cap
  br i1 %fit, label %emit, label %set_err
set_err:
  store i32 1, ptr %errp, align 4
  ret void
emit:
  %byte = trunc i64 %buf to i8
  %dp = getelementptr i8, ptr %dst, i64 %pos
  store i8 %byte, ptr %dp, align 1
  %pos_n = add i64 %pos, 1
  %buf_n = lshr i64 %buf, 8
  %cnt_n = sub i32 %cnt, 8
  br label %flush
save:
  store i64 %pos, ptr %posp, align 8
  store i64 %buf, ptr %bufp, align 8
  store i32 %cnt, ptr %cntp, align 4
  ret void
done:
  ret void
}

define internal void @bw_write_rev(ptr %bw, i32 %code, i32 %nbits) nounwind {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %loop ]
  %c = phi i32 [ %code, %entry ], [ %c1, %loop ]
  %rev = phi i32 [ 0, %entry ], [ %rev1, %loop ]
  %bit = and i32 %c, 1
  %rsh = shl i32 %rev, 1
  %rev1 = or i32 %rsh, %bit
  %c1 = lshr i32 %c, 1
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, %nbits
  br i1 %more, label %loop, label %done
done:
  call void @bw_write_bits(ptr %bw, i32 %rev1, i32 %nbits)
  ret void
}

define internal void @bw_emit_fixed_lit(ptr %bw, i32 %sym) nounwind {
entry:
  %lt144 = icmp slt i32 %sym, 144
  br i1 %lt144, label %r0, label %c1
r0:
  %code0 = add i32 %sym, 48
  call void @bw_write_rev(ptr %bw, i32 %code0, i32 8)
  ret void
c1:
  %lt256 = icmp slt i32 %sym, 256
  br i1 %lt256, label %r1, label %c2
r1:
  %d1 = sub i32 %sym, 144
  %code1 = add i32 %d1, 400
  call void @bw_write_rev(ptr %bw, i32 %code1, i32 9)
  ret void
c2:
  %lt280 = icmp slt i32 %sym, 280
  br i1 %lt280, label %r2, label %r3
r2:
  %code2 = sub i32 %sym, 256
  call void @bw_write_rev(ptr %bw, i32 %code2, i32 7)
  ret void
r3:
  %d3 = sub i32 %sym, 280
  %code3 = add i32 %d3, 192
  call void @bw_write_rev(ptr %bw, i32 %code3, i32 8)
  ret void
}

define internal void @bw_emit_match(ptr %bw, i32 %mlen, i32 %mdist) nounwind {
entry:
  ; Find length code 0..28
  br label %lloop
lloop:
  %li = phi i64 [ 0, %entry ], [ %li1, %lnext ]
  %li1 = add i64 %li, 1
  %is_last = icmp eq i64 %li, 28
  br i1 %is_last, label %lfound, label %lchk
lchk:
  %np = getelementptr [29 x i16], ptr @c_len_base, i64 0, i64 %li1
  %nv16 = load i16, ptr %np, align 2
  %nv = zext i16 %nv16 to i32
  %lt = icmp slt i32 %mlen, %nv
  br i1 %lt, label %lfound, label %lnext
lnext:
  br label %lloop
lfound:
  %lcode = trunc i64 %li to i32
  %lsym = add i32 %lcode, 257
  call void @bw_emit_fixed_lit(ptr %bw, i32 %lsym)
  %lbp = getelementptr [29 x i16], ptr @c_len_base, i64 0, i64 %li
  %lep = getelementptr [29 x i8], ptr @c_len_extra, i64 0, i64 %li
  %lb16 = load i16, ptr %lbp, align 2
  %le8 = load i8, ptr %lep, align 1
  %lb = zext i16 %lb16 to i32
  %le = zext i8 %le8 to i32
  %lex = sub i32 %mlen, %lb
  call void @bw_write_bits(ptr %bw, i32 %lex, i32 %le)

  ; Find distance code 0..29
  br label %dloop
dloop:
  %di = phi i64 [ 0, %lfound ], [ %di1, %dnext ]
  %di1 = add i64 %di, 1
  %dis_last = icmp eq i64 %di, 29
  br i1 %dis_last, label %dfound, label %dchk
dchk:
  %dnp = getelementptr [30 x i16], ptr @c_dist_base, i64 0, i64 %di1
  %dnv16 = load i16, ptr %dnp, align 2
  %dnv = zext i16 %dnv16 to i32
  %dlt = icmp slt i32 %mdist, %dnv
  br i1 %dlt, label %dfound, label %dnext
dnext:
  br label %dloop
dfound:
  %dcode = trunc i64 %di to i32
  call void @bw_write_rev(ptr %bw, i32 %dcode, i32 5)
  %dbp = getelementptr [30 x i16], ptr @c_dist_base, i64 0, i64 %di
  %dep = getelementptr [30 x i8], ptr @c_dist_extra, i64 0, i64 %di
  %db16 = load i16, ptr %dbp, align 2
  %de8 = load i8, ptr %dep, align 1
  %db = zext i16 %db16 to i32
  %de = zext i8 %de8 to i32
  %dex = sub i32 %mdist, %db
  call void @bw_write_bits(ptr %bw, i32 %dex, i32 %de)
  ret void
}

; Write stored-blocks fallback if fixed Huffman overflows or expands
define internal i32 @deflate_stored(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr %out_len) nounwind {
entry:
  br label %loop
loop:
  %spos = phi i64 [ 0, %entry ], [ %spos1, %copied ]
  %dpos = phi i64 [ 0, %entry ], [ %dpos1, %copied ]
  %rem = sub i64 %src_len, %spos
  %gt = icmp sgt i64 %rem, 65535
  %blk = select i1 %gt, i64 65535, i64 %rem
  %spos1 = add i64 %spos, %blk
  %is_last = icmp sge i64 %spos1, %src_len
  %need = add i64 %dpos, 5
  %dpos1 = add i64 %need, %blk
  %fit = icmp sle i64 %dpos1, %dst_cap
  br i1 %fit, label %emit, label %fail
emit:
  %hdr_b = select i1 %is_last, i8 1, i8 0
  %p0 = getelementptr i8, ptr %dst, i64 %dpos
  store i8 %hdr_b, ptr %p0, align 1
  %blk16 = trunc i64 %blk to i16
  %nblk16 = xor i16 %blk16, -1
  %d1 = add i64 %dpos, 1
  %d3 = add i64 %dpos, 3
  %p1 = getelementptr i8, ptr %dst, i64 %d1
  %p3 = getelementptr i8, ptr %dst, i64 %d3
  store i16 %blk16, ptr %p1, align 1
  store i16 %nblk16, ptr %p3, align 1
  %has_b = icmp sgt i64 %blk, 0
  br i1 %has_b, label %do_cpy, label %copied
do_cpy:
  %sp = getelementptr i8, ptr %src, i64 %spos
  %dp = getelementptr i8, ptr %dst, i64 %need
  call void @llvm.memcpy.p0.p0.i64(ptr %dp, ptr %sp, i64 %blk, i1 false)
  br label %copied
copied:
  br i1 %is_last, label %done, label %loop
done:
  store i64 %dpos1, ptr %out_len, align 8
  ret i32 1
fail:
  ret i32 0
}

; Raw RFC 1951 DEFLATE compress: fast 3-byte hash LZ77 + fixed Huffman (auto fallback to stored).
define dso_local i32 @lml_deflate_raw(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr %out_len) nounwind {
entry:
  %bw = alloca %struct.BitWriter, align 8
  %empty = icmp sle i64 %src_len, 0
  br i1 %empty, label %do_empty, label %init_lz

do_empty:
  %ok_e = call i32 @deflate_stored(ptr %src, i64 0, ptr %dst, i64 %dst_cap, ptr %out_len)
  ret i32 %ok_e

init_lz:
  ; 32768-entry hash table (128 KB) initialized to -1 (0xFF)
  %ht = call ptr @lml_alloc_zero(i64 131072)
  call void @llvm.memset.p0.i8.i64(ptr %ht, i8 -1, i64 131072, i1 false)
  %bw0 = getelementptr %struct.BitWriter, ptr %bw, i64 0, i32 0
  %bw1 = getelementptr %struct.BitWriter, ptr %bw, i64 0, i32 1
  %bw2 = getelementptr %struct.BitWriter, ptr %bw, i64 0, i32 2
  %bw3 = getelementptr %struct.BitWriter, ptr %bw, i64 0, i32 3
  %bw4 = getelementptr %struct.BitWriter, ptr %bw, i64 0, i32 4
  %bw5 = getelementptr %struct.BitWriter, ptr %bw, i64 0, i32 5
  store ptr %dst, ptr %bw0, align 8
  store i64 %dst_cap, ptr %bw1, align 8
  store i64 0, ptr %bw2, align 8
  store i64 0, ptr %bw3, align 8
  store i32 0, ptr %bw4, align 4
  store i32 0, ptr %bw5, align 4

  ; Emit BFINAL=1, BTYPE=01 (fixed Huffman) -> 3 bits = 0b011 = 3
  call void @bw_write_bits(ptr %bw, i32 3, i32 3)
  %limit = sub i64 %src_len, 3
  br label %loop

loop:
  %pos = phi i64 [ 0, %init_lz ], [ %pos_n, %next ]
  %done_in = icmp sge i64 %pos, %src_len
  br i1 %done_in, label %finish, label %chk_err

chk_err:
  %err = load i32, ptr %bw5, align 4
  %has_err = icmp ne i32 %err, 0
  br i1 %has_err, label %fallback, label %try_match

try_match:
  %can_h = icmp sle i64 %pos, %limit
  br i1 %can_h, label %do_hash, label %emit_lit

do_hash:
  %p0 = getelementptr i8, ptr %src, i64 %pos
  %pos1 = add i64 %pos, 1
  %pos2 = add i64 %pos, 2
  %p1 = getelementptr i8, ptr %src, i64 %pos1
  %p2 = getelementptr i8, ptr %src, i64 %pos2
  %b0 = load i8, ptr %p0, align 1
  %b1 = load i8, ptr %p1, align 1
  %b2 = load i8, ptr %p2, align 1
  %v0 = zext i8 %b0 to i32
  %v1 = zext i8 %b1 to i32
  %v2 = zext i8 %b2 to i32
  %h0 = shl i32 %v0, 10
  %h1 = shl i32 %v1, 5
  %h2 = xor i32 %h0, %h1
  %h3 = xor i32 %h2, %v2
  %h4 = mul i32 %h3, 2654435761
  %hidx = lshr i32 %h4, 17 ; 15-bit index [0..32767]
  %hidx64 = zext i32 %hidx to i64
  %hp = getelementptr i32, ptr %ht, i64 %hidx64
  %prev32 = load i32, ptr %hp, align 4
  %cur32 = trunc i64 %pos to i32
  store i32 %cur32, ptr %hp, align 4

  %valid_prev = icmp sge i32 %prev32, 0
  br i1 %valid_prev, label %chk_dist, label %emit_lit

chk_dist:
  %prev64 = zext i32 %prev32 to i64
  %dist = sub i64 %pos, %prev64
  %d_ok0 = icmp sgt i64 %dist, 0
  %d_ok1 = icmp sle i64 %dist, 32768
  %d_ok = and i1 %d_ok0, %d_ok1
  br i1 %d_ok, label %cmp_len, label %emit_lit

cmp_len:
  %rem_m = sub i64 %src_len, %pos
  %gt258 = icmp sgt i64 %rem_m, 258
  %max_m = select i1 %gt258, i64 258, i64 %rem_m
  br label %mloop

mloop:
  %ml = phi i64 [ 0, %cmp_len ], [ %ml1, %m_eq ]
  %mdone = icmp sge i64 %ml, %max_m
  br i1 %mdone, label %m_stop, label %m_cmp

m_cmp:
  %ca_i = add i64 %pos, %ml
  %cb_i = add i64 %prev64, %ml
  %ca_p = getelementptr i8, ptr %src, i64 %ca_i
  %cb_p = getelementptr i8, ptr %src, i64 %cb_i
  %ca = load i8, ptr %ca_p, align 1
  %cb = load i8, ptr %cb_p, align 1
  %same = icmp eq i8 %ca, %cb
  br i1 %same, label %m_eq, label %m_stop

m_eq:
  %ml1 = add i64 %ml, 1
  br label %mloop

m_stop:
  %ge3 = icmp sge i64 %ml, 3
  br i1 %ge3, label %emit_match, label %emit_lit

emit_match:
  %ml32 = trunc i64 %ml to i32
  %dist32 = trunc i64 %dist to i32
  call void @bw_emit_match(ptr %bw, i32 %ml32, i32 %dist32)
  %pos_m = add i64 %pos, %ml
  br label %next

emit_lit:
  %lp = getelementptr i8, ptr %src, i64 %pos
  %lb = load i8, ptr %lp, align 1
  %lsym = zext i8 %lb to i32
  call void @bw_emit_fixed_lit(ptr %bw, i32 %lsym)
  %pos_l = add i64 %pos, 1
  br label %next

next:
  %pos_n = phi i64 [ %pos_m, %emit_match ], [ %pos_l, %emit_lit ]
  br label %loop

finish:
  ; Emit EOB (256) and flush remaining bits
  call void @bw_emit_fixed_lit(ptr %bw, i32 256)
  %rcnt = load i32, ptr %bw4, align 4
  %has_rem = icmp sgt i32 %rcnt, 0
  br i1 %has_rem, label %pad_rem, label %chk_fin

pad_rem:
  %pad = sub i32 8, %rcnt
  call void @bw_write_bits(ptr %bw, i32 0, i32 %pad)
  br label %chk_fin

chk_fin:
  %ferr = load i32, ptr %bw5, align 4
  %fpos = load i64, ptr %bw2, align 8
  %fok = icmp eq i32 %ferr, 0
  br i1 %fok, label %ret_ok, label %fallback

ret_ok:
  call void @lml_free(ptr %ht)
  store i64 %fpos, ptr %out_len, align 8
  ret i32 1

fallback:
  call void @lml_free(ptr %ht)
  %sok = call i32 @deflate_stored(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr %out_len)
  ret i32 %sok
}

define dso_local i32 @lml_zlib_compress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr %out_len) nounwind {
entry:
  %raw_len = alloca i64, align 8
  %ok_cap = icmp sge i64 %dst_cap, 6
  br i1 %ok_cap, label %do_comp, label %fail
do_comp:
  ; Zlib header: CMF=0x78 (deflate, 32K window), FLG=0x01 ((0x7801 % 31) == 0)
  store i8 120, ptr %dst, align 1
  %p1 = getelementptr i8, ptr %dst, i64 1
  store i8 1, ptr %p1, align 1
  %body = getelementptr i8, ptr %dst, i64 2
  %body_cap = sub i64 %dst_cap, 6
  %dok = call i32 @lml_deflate_raw(ptr %src, i64 %src_len, ptr %body, i64 %body_cap, ptr %raw_len)
  %ok1 = icmp ne i32 %dok, 0
  br i1 %ok1, label %write_adler, label %fail
write_adler:
  %rlen = load i64, ptr %raw_len, align 8
  %ad = call i32 @lml_adler32(ptr %src, i64 %src_len)
  %off0 = add i64 %rlen, 2
  %off1 = add i64 %off0, 1
  %off2 = add i64 %off0, 2
  %off3 = add i64 %off0, 3
  %a0p = getelementptr i8, ptr %dst, i64 %off0
  %a1p = getelementptr i8, ptr %dst, i64 %off1
  %a2p = getelementptr i8, ptr %dst, i64 %off2
  %a3p = getelementptr i8, ptr %dst, i64 %off3
  %b0 = lshr i32 %ad, 24
  %b1 = lshr i32 %ad, 16
  %b2 = lshr i32 %ad, 8
  %c0 = trunc i32 %b0 to i8
  %c1 = trunc i32 %b1 to i8
  %c2 = trunc i32 %b2 to i8
  %c3 = trunc i32 %ad to i8
  store i8 %c0, ptr %a0p, align 1
  store i8 %c1, ptr %a1p, align 1
  store i8 %c2, ptr %a2p, align 1
  store i8 %c3, ptr %a3p, align 1
  %tot = add i64 %rlen, 6
  store i64 %tot, ptr %out_len, align 8
  ret i32 1
fail:
  ret i32 0
}
