; lml/compress (deflate.ll) -- Zero-CRT pure LLVM IR implementation of:
;   - IEEE 802.3 CRC32 (@lml_crc32) with compile-time .rodata lookup table
;   - Adler-32 (@lml_adler32)
;   - Full RFC 1951 DEFLATE Inflate (stored, fixed Huffman, dynamic Huffman)
;   - RFC 1950 zlib decompress & compress (LZ77 hash-chain + fixed Huffman / stored)
;   - RFC 1952 gzip decompress with strict incremental output-cap enforcement

declare ptr @lml_alloc_zero(i64)
declare ptr @lml_realloc(ptr, i64)
declare void @lml_free(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)

; Bit reader state: { ptr src, i64 len, i64 pos, i64 bitbuf, i32 bitcnt, i32 err }
%struct.BitReader = type { ptr, i64, i64, i64, i32, i32 }

; Output sink: { ptr dst, i64 cap, i64 pos, i64 max_cap, i32 growable }
%struct.OutSink = type { ptr, i64, i64, i64, i32 }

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
; CRC32 (IEEE 802.3, reflected polynomial 0xEDB88320, .rodata constant table)
; & Adler-32
; ============================================================================

@c_crc32_table = private unnamed_addr constant [256 x i32] [
  i32 0, i32 1996959894, i32 -301047508, i32 -1727442502, i32 124634137, i32 1886057615, i32 -379345611, i32 -1637575261,
  i32 249268274, i32 2044508324, i32 -522852066, i32 -1747789432, i32 162941995, i32 2125561021, i32 -407360249, i32 -1866523247,
  i32 498536548, i32 1789927666, i32 -205950648, i32 -2067906082, i32 450548861, i32 1843258603, i32 -187386543, i32 -2083289657,
  i32 325883990, i32 1684777152, i32 -43845254, i32 -1973040660, i32 335633487, i32 1661365465, i32 -99664541, i32 -1928851979,
  i32 997073096, i32 1281953886, i32 -715111964, i32 -1570279054, i32 1006888145, i32 1258607687, i32 -770865667, i32 -1526024853,
  i32 901097722, i32 1119000684, i32 -608450090, i32 -1396901568, i32 853044451, i32 1172266101, i32 -589951537, i32 -1412350631,
  i32 651767980, i32 1373503546, i32 -925412992, i32 -1076862698, i32 565507253, i32 1454621731, i32 -809855591, i32 -1195530993,
  i32 671266974, i32 1594198024, i32 -972236366, i32 -1324619484, i32 795835527, i32 1483230225, i32 -1050600021, i32 -1234817731,
  i32 1994146192, i32 31158534, i32 -1731059524, i32 -271249366, i32 1907459465, i32 112637215, i32 -1614814043, i32 -390540237,
  i32 2013776290, i32 251722036, i32 -1777751922, i32 -519137256, i32 2137656763, i32 141376813, i32 -1855689577, i32 -429695999,
  i32 1802195444, i32 476864866, i32 -2056965928, i32 -228458418, i32 1812370925, i32 453092731, i32 -2113342271, i32 -183516073,
  i32 1706088902, i32 314042704, i32 -1950435094, i32 -54949764, i32 1658658271, i32 366619977, i32 -1932296973, i32 -69972891,
  i32 1303535960, i32 984961486, i32 -1547960204, i32 -725929758, i32 1256170817, i32 1037604311, i32 -1529756563, i32 -740887301,
  i32 1131014506, i32 879679996, i32 -1385723834, i32 -631195440, i32 1141124467, i32 855842277, i32 -1442165665, i32 -586318647,
  i32 1342533948, i32 654459306, i32 -1106571248, i32 -921952122, i32 1466479909, i32 544179635, i32 -1184443383, i32 -832445281,
  i32 1591671054, i32 702138776, i32 -1328506846, i32 -942167884, i32 1504918807, i32 783551873, i32 -1212326853, i32 -1061524307,
  i32 -306674912, i32 -1698712650, i32 62317068, i32 1957810842, i32 -355121351, i32 -1647151185, i32 81470997, i32 1943803523,
  i32 -480048366, i32 -1805370492, i32 225274430, i32 2053790376, i32 -468791541, i32 -1828061283, i32 167816743, i32 2097651377,
  i32 -267414716, i32 -2029476910, i32 503444072, i32 1762050814, i32 -144550051, i32 -2140837941, i32 426522225, i32 1852507879,
  i32 -19653770, i32 -1982649376, i32 282753626, i32 1742555852, i32 -105259153, i32 -1900089351, i32 397917763, i32 1622183637,
  i32 -690576408, i32 -1580100738, i32 953729732, i32 1340076626, i32 -776247311, i32 -1497606297, i32 1068828381, i32 1219638859,
  i32 -670225446, i32 -1358292148, i32 906185462, i32 1090812512, i32 -547295293, i32 -1469587627, i32 829329135, i32 1181335161,
  i32 -882789492, i32 -1134132454, i32 628085408, i32 1382605366, i32 -871598187, i32 -1156888829, i32 570562233, i32 1426400815,
  i32 -977650754, i32 -1296233688, i32 733239954, i32 1555261956, i32 -1026031705, i32 -1244606671, i32 752459403, i32 1541320221,
  i32 -1687895376, i32 -328994266, i32 1969922972, i32 40735498, i32 -1677130071, i32 -351390145, i32 1913087877, i32 83908371,
  i32 -1782625662, i32 -491226604, i32 2075208622, i32 213261112, i32 -1831694693, i32 -438977011, i32 2094854071, i32 198958881,
  i32 -2032938284, i32 -237706686, i32 1759359992, i32 534414190, i32 -2118248755, i32 -155638181, i32 1873836001, i32 414664567,
  i32 -2012718362, i32 -15766928, i32 1711684554, i32 285281116, i32 -1889165569, i32 -127750551, i32 1634467795, i32 376229701,
  i32 -1609899400, i32 -686959890, i32 1308918612, i32 956543938, i32 -1486412191, i32 -799009033, i32 1231636301, i32 1047427035,
  i32 -1362007478, i32 -640263460, i32 1088359270, i32 936918000, i32 -1447252397, i32 -558129467, i32 1202900863, i32 817233897,
  i32 -1111625188, i32 -893730166, i32 1404277552, i32 615818150, i32 -1160759803, i32 -841546093, i32 1423857449, i32 601450431,
  i32 -1285129682, i32 -1000256840, i32 1567103746, i32 711928724, i32 -1274298825, i32 -1022587231, i32 1510334235, i32 755167117
], align 16

define dso_local i32 @lml_crc32(ptr captures(address_is_null) %data, i64 %len, i32 %init_crc) nounwind memory(read) {
entry:
  %c0 = xor i32 %init_crc, -1
  %empty = icmp sle i64 %len, 0
  %is_null = icmp eq ptr %data, null
  %skip = or i1 %empty, %is_null
  br i1 %skip, label %done, label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %loop ]
  %c = phi i32 [ %c0, %entry ], [ %cn, %loop ]
  %bp = getelementptr i8, ptr %data, i64 %i
  %b = load i8, ptr %bp, align 1
  %b32 = zext i8 %b to i32
  %x0 = xor i32 %c, %b32
  %idx = and i32 %x0, 255
  %idx64 = zext i32 %idx to i64
  %tp = getelementptr [256 x i32], ptr @c_crc32_table, i64 0, i64 %idx64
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

define dso_local i32 @lml_adler32(ptr captures(address_is_null) %data, i64 %len) nounwind memory(read) {
entry:
  %empty = icmp sle i64 %len, 0
  %is_null = icmp eq ptr %data, null
  %skip = or i1 %empty, %is_null
  br i1 %skip, label %done, label %outer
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
; BitReader, OutSink & Canonical Huffman Decoder (RFC 1951 Inflate)
; ============================================================================

define internal void @br_refill(ptr captures(none) %br, i32 %need) nounwind {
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

define internal i32 @br_read_bits(ptr captures(none) %br, i32 %n) nounwind {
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
  %underflow = icmp slt i32 %cnt, %n
  br i1 %underflow, label %set_eof, label %consume
set_eof:
  %errp = getelementptr %struct.BitReader, ptr %br, i64 0, i32 5
  store i32 1, ptr %errp, align 4
  ret i32 0
consume:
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

define internal i1 @br_has_err(ptr captures(none) %br) nounwind memory(read) {
entry:
  %errp = getelementptr %struct.BitReader, ptr %br, i64 0, i32 5
  %ev = load i32, ptr %errp, align 4
  %bad = icmp ne i32 %ev, 0
  ret i1 %bad
}

define internal i64 @br_avail_bytes(ptr captures(none) %br) nounwind memory(read) {
entry:
  %lenp = getelementptr %struct.BitReader, ptr %br, i64 0, i32 1
  %posp = getelementptr %struct.BitReader, ptr %br, i64 0, i32 2
  %cntp = getelementptr %struct.BitReader, ptr %br, i64 0, i32 4
  %len = load i64, ptr %lenp, align 8
  %pos = load i64, ptr %posp, align 8
  %cnt = load i32, ptr %cntp, align 4
  %rem_src = sub i64 %len, %pos
  %cnt_b32 = lshr i32 %cnt, 3
  %cnt_b = zext i32 %cnt_b32 to i64
  %tot = add i64 %rem_src, %cnt_b
  ret i64 %tot
}

define internal void @br_align_byte(ptr captures(none) %br) nounwind memory(argmem: readwrite) {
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

; Ensures OutSink has capacity for %add additional bytes without exceeding max_cap.
; Returns 1 on success, 0 on cap violation or OOM.
define internal i32 @out_ensure(ptr captures(none) %sink, i64 %add) nounwind {
entry:
  %is_z = icmp eq i64 %add, 0
  br i1 %is_z, label %ret1, label %chk_max
chk_max:
  %posp = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 2
  %maxp = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 3
  %pos = load i64, ptr %posp, align 8
  %max_cap = load i64, ptr %maxp, align 8
  %rem_max = sub i64 %max_cap, %pos
  %over_max = icmp ugt i64 %add, %rem_max
  br i1 %over_max, label %ret0, label %chk_cap
chk_cap:
  %need = add i64 %pos, %add
  %capp = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 1
  %cap = load i64, ptr %capp, align 8
  %fits = icmp ule i64 %need, %cap
  br i1 %fits, label %ret1, label %chk_grow
chk_grow:
  %growp = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 4
  %grow = load i32, ptr %growp, align 4
  %can_grow = icmp ne i32 %grow, 0
  br i1 %can_grow, label %calc_nc, label %ret0
calc_nc:
  %cap0 = icmp eq i64 %cap, 0
  %nc_init0 = select i1 %cap0, i64 256, i64 %cap
  %init_gt = icmp ugt i64 %nc_init0, %max_cap
  %nc_init = select i1 %init_gt, i64 %max_cap, i64 %nc_init0
  %half_max = lshr i64 %max_cap, 1
  br label %grow_loop
grow_loop:
  %nc = phi i64 [ %nc_init, %calc_nc ], [ %nc_next, %grow_step ]
  %enough = icmp uge i64 %nc, %need
  br i1 %enough, label %do_realloc, label %grow_step
grow_step:
  %near_max = icmp ugt i64 %nc, %half_max
  %nc2 = shl i64 %nc, 1
  %nc_next = select i1 %near_max, i64 %max_cap, i64 %nc2
  br label %grow_loop
do_realloc:
  %dstp = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 0
  %old = load ptr, ptr %dstp, align 8
  %newp = call ptr @lml_realloc(ptr %old, i64 %nc)
  %ok = icmp ne ptr %newp, null
  br i1 %ok, label %save, label %ret0
save:
  store ptr %newp, ptr %dstp, align 8
  store i64 %nc, ptr %capp, align 8
  br label %ret1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; Build canonical Huffman table from lengths[0..nsyms-1] (0..15) with RFC 1951 Kraft validation.
; mode: 0 = code-length tree (must be complete),
;       1 = literal/length tree (complete or single 1-bit code),
;       2 = distance tree (complete, empty, or single 1-bit code).
; Returns 1 if valid, 0 if invalid/oversubscribed/incomplete.
define internal i32 @huff_build(ptr captures(none) %ht, ptr captures(none) %lens, i32 %nsyms, i32 %mode) nounwind memory(argmem: readwrite) {
entry:
  %offs = alloca [16 x i32], align 4
  %cnt_base = getelementptr %struct.HuffTable, ptr %ht, i64 0, i32 0, i64 0
  call void @llvm.memset.p0.i8.i64(ptr %cnt_base, i8 0, i64 64, i1 false)
  %empty_s = icmp sle i32 %nsyms, 0
  br i1 %empty_s, label %fail, label %cnt_loop

cnt_loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %cnt_ok ]
  %i64 = sext i32 %i to i64
  %lp = getelementptr i8, ptr %lens, i64 %i64
  %lv = load i8, ptr %lp, align 1
  %lv_bad = icmp ugt i8 %lv, 15
  br i1 %lv_bad, label %fail, label %cnt_ok

cnt_ok:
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
  %o0 = getelementptr [16 x i32], ptr %offs, i64 0, i64 0
  store i32 0, ptr %o0, align 4
  br label %kraft_loop

kraft_loop:
  %len = phi i64 [ 1, %chk_counts ], [ %len1, %kraft_ok ]
  %acc = phi i32 [ 0, %chk_counts ], [ %acc1, %kraft_ok ]
  %left = phi i32 [ 1, %chk_counts ], [ %left1, %kraft_ok ]
  %max_l = phi i32 [ 0, %chk_counts ], [ %max_l1, %kraft_ok ]
  %op = getelementptr [16 x i32], ptr %offs, i64 0, i64 %len
  store i32 %acc, ptr %op, align 4
  %cp2 = getelementptr %struct.HuffTable, ptr %ht, i64 0, i32 0, i64 %len
  %c2 = load i32, ptr %cp2, align 4
  %left_sh = shl i32 %left, 1
  %left1 = sub i32 %left_sh, %c2
  %oversub = icmp slt i32 %left1, 0
  br i1 %oversub, label %fail, label %kraft_ok

kraft_ok:
  %has_c2 = icmp ne i32 %c2, 0
  %len32 = trunc i64 %len to i32
  %max_l1 = select i1 %has_c2, i32 %len32, i32 %max_l
  %acc1 = add i32 %acc, %c2
  %len1 = add i64 %len, 1
  %kmore = icmp sle i64 %len1, 15
  br i1 %kmore, label %kraft_loop, label %chk_kraft

chk_kraft:
  %is_complete = icmp eq i32 %left1, 0
  br i1 %is_complete, label %fill_loop, label %chk_incomp

chk_incomp:
  ; Incomplete tree (left1 > 0):
  ; - mode 0 (CODES): always invalid
  ; - mode 1 (LENS): valid only if single 1-bit code (max_l1 == 1)
  ; - mode 2 (DISTS): valid if empty (max_l1 == 0) or single 1-bit code (max_l1 == 1)
  %is_codes = icmp eq i32 %mode, 0
  br i1 %is_codes, label %fail, label %chk_incomp_ld

chk_incomp_ld:
  %is_lens = icmp eq i32 %mode, 1
  %lens_ok = icmp eq i32 %max_l1, 1
  %dists_ok = icmp ule i32 %max_l1, 1
  %incomp_ok = select i1 %is_lens, i1 %lens_ok, i1 %dists_ok
  br i1 %incomp_ok, label %fill_loop, label %fail

fill_loop:
  %si = phi i32 [ 0, %chk_kraft ], [ 0, %chk_incomp_ld ], [ %si1, %fill_next ]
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

fail:
  ret i32 0
}

; Decode one canonical Huffman symbol from BitReader (returns symbol or -1 on error/EOF)
define internal i32 @huff_decode(ptr captures(none) %br, ptr captures(none) %ht) nounwind {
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
  %no_bit = icmp sgt i32 %len, %cnt0
  br i1 %no_bit, label %eof_fail, label %step

step:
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

eof_fail:
  %errp = getelementptr %struct.BitReader, ptr %br, i64 0, i32 5
  store i32 1, ptr %errp, align 4
  ret i32 -1

fail:
  ret i32 -1
}

; Build RFC 1951 fixed Huffman tables
define internal void @build_fixed_tables(ptr captures(none) %lt, ptr captures(none) %dt) nounwind memory(argmem: readwrite) {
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
  %ok1 = call i32 @huff_build(ptr %lt, ptr %lp0, i32 288, i32 1)
  %ok2 = call i32 @huff_build(ptr %dt, ptr %dp0, i32 32, i32 2)
  ret void
}

; Shared RFC 1951 inflate core writing into OutSink (fixed or growable).
; If out_consumed != null, writes byte-aligned consumed input byte count on success.
; Returns 1 on success, 0 on error/EOF/cap overflow.
define internal i32 @inflate_core(ptr %src, i64 %src_len, ptr captures(none) %sink, ptr captures(address_is_null) %out_consumed) nounwind {
entry:
  %br = alloca %struct.BitReader, align 8
  %lt = alloca %struct.HuffTable, align 4
  %dt = alloca %struct.HuffTable, align 4
  %ct = alloca %struct.HuffTable, align 4
  %clens = alloca [19 x i8], align 1
  %all_lens = alloca [320 x i8], align 1

  %neg_src = icmp slt i64 %src_len, 0
  %null_src = icmp eq ptr %src, null
  %pos_src = icmp sgt i64 %src_len, 0
  %bad_src = and i1 %null_src, %pos_src
  %bad_in = or i1 %neg_src, %bad_src
  br i1 %bad_in, label %fail, label %init_br

init_br:
  %br0 = getelementptr %struct.BitReader, ptr %br, i64 0, i32 0
  %br1 = getelementptr %struct.BitReader, ptr %br, i64 0, i32 1
  %br2 = getelementptr %struct.BitReader, ptr %br, i64 0, i32 2
  %br3 = getelementptr %struct.BitReader, ptr %br, i64 0, i32 3
  %br4 = getelementptr %struct.BitReader, ptr %br, i64 0, i32 4
  %br5 = getelementptr %struct.BitReader, ptr %br, i64 0, i32 5
  store ptr %src, ptr %br0, align 8
  store i64 %src_len, ptr %br1, align 8
  store i64 0, ptr %br2, align 8
  store i64 0, ptr %br3, align 8
  store i32 0, ptr %br4, align 4
  store i32 0, ptr %br5, align 4

  %sink_dstp = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 0
  %sink_posp = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 2
  br label %block_loop

block_loop:
  %bfinal = call i32 @br_read_bits(ptr %br, i32 1)
  %btype = call i32 @br_read_bits(ptr %br, i32 2)
  %bh_err = call i1 @br_has_err(ptr %br)
  br i1 %bh_err, label %fail, label %chk_stored

chk_stored:
  %is_stored = icmp eq i32 %btype, 0
  br i1 %is_stored, label %do_stored, label %chk_fixed

do_stored:
  call void @br_align_byte(ptr %br)
  %s_lo = call i32 @br_read_bits(ptr %br, i32 8)
  %s_hi = call i32 @br_read_bits(ptr %br, i32 8)
  %ns_lo = call i32 @br_read_bits(ptr %br, i32 8)
  %ns_hi = call i32 @br_read_bits(ptr %br, i32 8)
  %sh_err = call i1 @br_has_err(ptr %br)
  br i1 %sh_err, label %fail, label %stored_hdr_chk

stored_hdr_chk:
  %shi = shl i32 %s_hi, 8
  %slen = or i32 %s_lo, %shi
  %nshi = shl i32 %ns_hi, 8
  %nslen = or i32 %ns_lo, %nshi
  %xchk = xor i32 %slen, %nslen
  %chk_ok = icmp eq i32 %xchk, 65535
  br i1 %chk_ok, label %stored_copy, label %fail

stored_copy:
  %slen64 = zext i32 %slen to i64
  %avail_s = call i64 @br_avail_bytes(ptr %br)
  %has_in_s = icmp uge i64 %avail_s, %slen64
  br i1 %has_in_s, label %stored_ensure, label %fail

stored_ensure:
  %ens_s = call i32 @out_ensure(ptr %sink, i64 %slen64)
  %fit_s = icmp ne i32 %ens_s, 0
  br i1 %fit_s, label %stored_loop_chk, label %fail

stored_loop_chk:
  %sz_zero = icmp eq i64 %slen64, 0
  br i1 %sz_zero, label %block_done, label %stored_prep

stored_prep:
  %op_s = load i64, ptr %sink_posp, align 8
  %dst_s = load ptr, ptr %sink_dstp, align 8
  %end_s = add i64 %op_s, %slen64
  br label %stored_loop

stored_loop:
  %si = phi i64 [ 0, %stored_prep ], [ %si1, %stored_store ]
  %sb32 = call i32 @br_read_bits(ptr %br, i32 8)
  %sb_err = call i1 @br_has_err(ptr %br)
  br i1 %sb_err, label %fail, label %stored_store

stored_store:
  %sb = trunc i32 %sb32 to i8
  %dp_i = add i64 %op_s, %si
  %dp = getelementptr i8, ptr %dst_s, i64 %dp_i
  store i8 %sb, ptr %dp, align 1
  %si1 = add i64 %si, 1
  %smore = icmp slt i64 %si1, %slen64
  br i1 %smore, label %stored_loop, label %stored_done

stored_done:
  store i64 %end_s, ptr %sink_posp, align 8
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
  %dh_err = call i1 @br_has_err(ptr %br)
  br i1 %dh_err, label %fail, label %dyn_bounds

dyn_bounds:
  %hlit = add i32 %hlit0, 257
  %hdist = add i32 %hdist0, 1
  %hclen = add i32 %hclen0, 4
  ; RFC 1951 §3.2.7: HLIT <= 286, HDIST <= 30
  %hlit_ok = icmp sle i32 %hlit, 286
  %hdist_ok = icmp sle i32 %hdist, 30
  %hd_ok = and i1 %hlit_ok, %hdist_ok
  br i1 %hd_ok, label %dyn_cl_init, label %fail

dyn_cl_init:
  %cl0 = getelementptr [19 x i8], ptr %clens, i64 0, i64 0
  call void @llvm.memset.p0.i8.i64(ptr %cl0, i8 0, i64 19, i1 false)
  br label %cl_loop

cl_loop:
  %ci = phi i32 [ 0, %dyn_cl_init ], [ %ci1, %cl_store ]
  %cv32 = call i32 @br_read_bits(ptr %br, i32 3)
  %cl_err = call i1 @br_has_err(ptr %br)
  br i1 %cl_err, label %fail, label %cl_store

cl_store:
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
  %cb_ok = call i32 @huff_build(ptr %ct, ptr %cl0, i32 19, i32 0)
  %cb_good = icmp ne i32 %cb_ok, 0
  %tot_syms = add i32 %hlit, %hdist
  %tot_ok = icmp sle i32 %tot_syms, 316
  %cl_all_ok = and i1 %cb_good, %tot_ok
  br i1 %cl_all_ok, label %al_loop, label %fail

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
  br i1 %is17, label %rep17, label %chk18

rep17:
  %e17 = call i32 @br_read_bits(ptr %br, i32 3)
  %cnt17 = add i32 %e17, 3
  br label %do_rep

chk18:
  %is18 = icmp eq i32 %csym, 18
  br i1 %is18, label %rep18, label %fail

rep18:
  %e18 = call i32 @br_read_bits(ptr %br, i32 7)
  %cnt18 = add i32 %e18, 11
  br label %do_rep

do_rep:
  %rep_v = phi i8 [ %prev_v, %rep16_ok ], [ 0, %rep17 ], [ 0, %rep18 ]
  %rep_n = phi i32 [ %cnt16, %rep16_ok ], [ %cnt17, %rep17 ], [ %cnt18, %rep18 ]
  %rep_err = call i1 @br_has_err(ptr %br)
  br i1 %rep_err, label %fail, label %do_rep_chk

do_rep_chk:
  %ai_end = add i32 %ai, %rep_n
  %rep_fit = icmp sle i32 %ai_end, %tot_syms
  br i1 %rep_fit, label %rep_fill, label %fail

rep_fill:
  %ri = phi i32 [ %ai, %do_rep_chk ], [ %ri1, %rep_fill ]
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
  ; EOB symbol (256) must have non-zero code length in a dynamic block
  %eob_p = getelementptr [320 x i8], ptr %all_lens, i64 0, i64 256
  %eob_l = load i8, ptr %eob_p, align 1
  %has_eob = icmp ne i8 %eob_l, 0
  br i1 %has_eob, label %al_build_tables, label %fail

al_build_tables:
  %al0 = getelementptr [320 x i8], ptr %all_lens, i64 0, i64 0
  %hlit64 = sext i32 %hlit to i64
  %dl0 = getelementptr [320 x i8], ptr %all_lens, i64 0, i64 %hlit64
  %bl_ok = call i32 @huff_build(ptr %lt, ptr %al0, i32 %hlit, i32 1)
  %bd_ok = call i32 @huff_build(ptr %dt, ptr %dl0, i32 %hdist, i32 2)
  %bl_b = icmp ne i32 %bl_ok, 0
  %bd_b = icmp ne i32 %bd_ok, 0
  %bt_ok = and i1 %bl_b, %bd_b
  br i1 %bt_ok, label %huff_loop, label %fail

; Main symbol decoding loop (fixed & dynamic blocks)
huff_loop:
  %sym = call i32 @huff_decode(ptr %br, ptr %lt)
  %s_err = icmp slt i32 %sym, 0
  br i1 %s_err, label %fail, label %sym_chk

sym_chk:
  %is_lit_b = icmp slt i32 %sym, 256
  br i1 %is_lit_b, label %emit_lit, label %chk_eob

emit_lit:
  %ens_l = call i32 @out_ensure(ptr %sink, i64 1)
  %fit_l = icmp ne i32 %ens_l, 0
  br i1 %fit_l, label %store_lit, label %fail

store_lit:
  %op_l = load i64, ptr %sink_posp, align 8
  %dst_l = load ptr, ptr %sink_dstp, align 8
  %lp_d = getelementptr i8, ptr %dst_l, i64 %op_l
  %sb_l = trunc i32 %sym to i8
  store i8 %sb_l, ptr %lp_d, align 1
  %op_l1 = add i64 %op_l, 1
  store i64 %op_l1, ptr %sink_posp, align 8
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
  %lex_err = call i1 @br_has_err(ptr %br)
  br i1 %lex_err, label %fail, label %match_len_ok

match_len_ok:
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
  %dex_err = call i1 @br_has_err(ptr %br)
  br i1 %dex_err, label %fail, label %match_dist_ok

match_dist_ok:
  %mdist = add i32 %db, %dex
  %op_m = load i64, ptr %sink_posp, align 8
  %mdist64 = zext i32 %mdist to i64
  %mlen64 = zext i32 %mlen to i64
  %dist_ok = icmp ule i64 %mdist64, %op_m
  br i1 %dist_ok, label %match_ensure, label %fail

match_ensure:
  %ens_m = call i32 @out_ensure(ptr %sink, i64 %mlen64)
  %fit_m = icmp ne i32 %ens_m, 0
  br i1 %fit_m, label %copy_prep, label %fail

copy_prep:
  %dst_m = load ptr, ptr %sink_dstp, align 8
  %end_m = add i64 %op_m, %mlen64
  br label %copy_loop

copy_loop:
  %k = phi i64 [ 0, %copy_prep ], [ %k1, %copy_loop ]
  %cur_dst = add i64 %op_m, %k
  %cur_src = sub i64 %cur_dst, %mdist64
  %sp_m = getelementptr i8, ptr %dst_m, i64 %cur_src
  %dp_m = getelementptr i8, ptr %dst_m, i64 %cur_dst
  %mb = load i8, ptr %sp_m, align 1
  store i8 %mb, ptr %dp_m, align 1
  %k1 = add i64 %k, 1
  %kmore = icmp slt i64 %k1, %mlen64
  br i1 %kmore, label %copy_loop, label %copy_done

copy_done:
  store i64 %end_m, ptr %sink_posp, align 8
  br label %huff_loop

block_done:
  %is_final = icmp ne i32 %bfinal, 0
  br i1 %is_final, label %success, label %block_loop

success:
  call void @br_align_byte(ptr %br)
  %has_oc = icmp ne ptr %out_consumed, null
  br i1 %has_oc, label %store_cons, label %ret1
store_cons:
  %fpos = load i64, ptr %br2, align 8
  %fcnt = load i32, ptr %br4, align 4
  %fbytes32 = lshr i32 %fcnt, 3
  %fbytes = zext i32 %fbytes32 to i64
  %cons = sub i64 %fpos, %fbytes
  store i64 %cons, ptr %out_consumed, align 8
  br label %ret1
ret1:
  ret i32 1

fail:
  ret i32 0
}

; Raw RFC 1951 DEFLATE inflate into caller buffer.
; Returns 1 on success, 0 on error/overflow. Writes decompressed length to *out_len.
define dso_local i32 @lml_inflate_raw(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr captures(address_is_null) %out_len) nounwind {
entry:
  %sink = alloca %struct.OutSink, align 8
  %neg_cap = icmp slt i64 %dst_cap, 0
  %null_ol = icmp eq ptr %out_len, null
  %null_dst = icmp eq ptr %dst, null
  %pos_cap = icmp sgt i64 %dst_cap, 0
  %bad_dst = and i1 %null_dst, %pos_cap
  %b01 = or i1 %neg_cap, %null_ol
  %bad = or i1 %b01, %bad_dst
  br i1 %bad, label %fail, label %run

run:
  %s0 = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 0
  %s1 = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 1
  %s2 = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 2
  %s3 = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 3
  %s4 = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 4
  store ptr %dst, ptr %s0, align 8
  store i64 %dst_cap, ptr %s1, align 8
  store i64 0, ptr %s2, align 8
  store i64 %dst_cap, ptr %s3, align 8
  store i32 0, ptr %s4, align 4
  %ok = call i32 @inflate_core(ptr %src, i64 %src_len, ptr %sink, ptr null)
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %success, label %fail

success:
  %fin_len = load i64, ptr %s2, align 8
  store i64 %fin_len, ptr %out_len, align 8
  ret i32 1

fail:
  ret i32 0
}

; ============================================================================
; RFC 1950 zlib Decompress & RFC 1952 gzip Decompress
; ============================================================================

define dso_local i32 @lml_zlib_decompress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr captures(address_is_null) %out_len) nounwind {
entry:
  %sink = alloca %struct.OutSink, align 8
  %consumed = alloca i64, align 8
  %null_src = icmp eq ptr %src, null
  %short_s = icmp slt i64 %src_len, 6
  %neg_cap = icmp slt i64 %dst_cap, 0
  %null_ol = icmp eq ptr %out_len, null
  %null_dst = icmp eq ptr %dst, null
  %pos_cap = icmp sgt i64 %dst_cap, 0
  %bad_dst = and i1 %null_dst, %pos_cap
  %b01 = or i1 %null_src, %short_s
  %b23 = or i1 %neg_cap, %null_ol
  %b03 = or i1 %b01, %b23
  %bad_arg = or i1 %b03, %bad_dst
  br i1 %bad_arg, label %fail, label %chk_hdr
chk_hdr:
  %b0 = load i8, ptr %src, align 1
  %p1 = getelementptr i8, ptr %src, i64 1
  %b1 = load i8, ptr %p1, align 1
  %cm = and i8 %b0, 15
  %is_deflate = icmp eq i8 %cm, 8
  ; RFC 1950 §2.2: CINFO = (CMF >> 4) must be <= 7 (max 32 KiB window)
  %cinfo = lshr i8 %b0, 4
  %cinfo_ok = icmp ule i8 %cinfo, 7
  %b0_32 = zext i8 %b0 to i32
  %b1_32 = zext i8 %b1 to i32
  %hdr0 = shl i32 %b0_32, 8
  %hdr = or i32 %hdr0, %b1_32
  %rem31 = urem i32 %hdr, 31
  %mod_ok = icmp eq i32 %rem31, 0
  %fdict = and i8 %b1, 32
  %no_dict = icmp eq i8 %fdict, 0
  %h01 = and i1 %is_deflate, %cinfo_ok
  %h23 = and i1 %mod_ok, %no_dict
  %hok = and i1 %h01, %h23
  br i1 %hok, label %do_inf, label %fail
do_inf:
  %s0 = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 0
  %s1 = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 1
  %s2 = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 2
  %s3 = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 3
  %s4 = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 4
  store ptr %dst, ptr %s0, align 8
  store i64 %dst_cap, ptr %s1, align 8
  store i64 0, ptr %s2, align 8
  store i64 %dst_cap, ptr %s3, align 8
  store i32 0, ptr %s4, align 4
  store i64 0, ptr %consumed, align 8
  %raw_p = getelementptr i8, ptr %src, i64 2
  %raw_len = sub i64 %src_len, 6
  %inf_ok = call i32 @inflate_core(ptr %raw_p, i64 %raw_len, ptr %sink, ptr %consumed)
  %iok = icmp ne i32 %inf_ok, 0
  %cons = load i64, ptr %consumed, align 8
  %exact_end = icmp eq i64 %cons, %raw_len
  %inf_exact = and i1 %iok, %exact_end
  br i1 %inf_exact, label %chk_adler, label %fail
chk_adler:
  %olen = load i64, ptr %s2, align 8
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
  %s0a = shl i32 %a0_32, 24
  %s1a = shl i32 %a1_32, 16
  %s2a = shl i32 %a2_32, 8
  %e01 = or i32 %s0a, %s1a
  %e23 = or i32 %s2a, %a3_32
  %exp_adler = or i32 %e01, %e23
  %eq = icmp eq i32 %calc, %exp_adler
  br i1 %eq, label %ok, label %fail
ok:
  store i64 %olen, ptr %out_len, align 8
  ret i32 1
fail:
  ret i32 0
}

; Gzip decompress allocating output buffer (*out_buf via @lml_alloc, caller calls @lml_free).
; Enforces a 256 MiB default cap (268435456 bytes) against decompression bombs.
define dso_local i32 @lml_gzip_decompress(ptr %src, i64 %src_len, ptr captures(address_is_null) %out_buf, ptr captures(address_is_null) %out_len) nounwind {
entry:
  %r = call i32 @lml_gzip_decompress_capped(ptr %src, i64 %src_len, i64 268435456, ptr %out_buf, ptr %out_len)
  ret i32 %r
}

; RFC 1952 gzip decompress with strict output cap (max_out == 0 allows only 0-byte empty streams),
; reserved FLG bit rejection, FHCRC verification, trailing-garbage rejection, and concatenated
; multi-member gzip support (RFC 1952 §2.2).
define dso_local i32 @lml_gzip_decompress_capped(ptr %src, i64 %src_len, i64 %max_out, ptr captures(address_is_null) %out_buf, ptr captures(address_is_null) %out_len) nounwind {
entry:
  %sink = alloca %struct.OutSink, align 8
  %consumed = alloca i64, align 8
  %has_ob = icmp ne ptr %out_buf, null
  br i1 %has_ob, label %z_ob, label %chk_ol
z_ob:
  store ptr null, ptr %out_buf, align 8
  br label %chk_ol
chk_ol:
  %has_ol = icmp ne ptr %out_len, null
  br i1 %has_ol, label %z_ol, label %validate
z_ol:
  store i64 0, ptr %out_len, align 8
  br label %validate
validate:
  %null_s = icmp eq ptr %src, null
  %null_ob = icmp eq ptr %out_buf, null
  %null_ol = icmp eq ptr %out_len, null
  %neg_cap = icmp slt i64 %max_out, 0
  %short_s = icmp slt i64 %src_len, 18
  %b01 = or i1 %null_s, %null_ob
  %b23 = or i1 %null_ol, %neg_cap
  %b03 = or i1 %b01, %b23
  %bad_arg = or i1 %b03, %short_s
  br i1 %bad_arg, label %fail, label %init_sink
init_sink:
  ; Growable sink starting empty (0 bytes pre-allocated), bounded strictly by %max_out
  %s0 = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 0
  %s1 = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 1
  %s2 = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 2
  %s3 = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 3
  %s4 = getelementptr %struct.OutSink, ptr %sink, i64 0, i32 4
  store ptr null, ptr %s0, align 8
  store i64 0, ptr %s1, align 8
  store i64 0, ptr %s2, align 8
  store i64 %max_out, ptr %s3, align 8
  store i32 1, ptr %s4, align 4
  br label %member_loop

member_loop:
  %mstart = phi i64 [ 0, %init_sink ], [ %next_mstart, %member_next ]
  %rem_m = sub i64 %src_len, %mstart
  %short_m = icmp slt i64 %rem_m, 18
  br i1 %short_m, label %fail_free, label %chk_magic
chk_magic:
  %mptr = getelementptr i8, ptr %src, i64 %mstart
  %m0 = load i8, ptr %mptr, align 1
  %p1 = getelementptr i8, ptr %mptr, i64 1
  %p2 = getelementptr i8, ptr %mptr, i64 2
  %p3 = getelementptr i8, ptr %mptr, i64 3
  %m1 = load i8, ptr %p1, align 1
  %cm = load i8, ptr %p2, align 1
  %flg = load i8, ptr %p3, align 1
  %ok0 = icmp eq i8 %m0, 31 ; 0x1F
  %ok1 = icmp eq i8 %m1, -117 ; 0x8B
  %ok2 = icmp eq i8 %cm, 8
  ; RFC 1952 §2.3.1: reserved FLG bits (0xE0) must be zero
  %rsv = and i8 %flg, -32
  %ok3 = icmp eq i8 %rsv, 0
  %a01 = and i1 %ok0, %ok1
  %a23 = and i1 %ok2, %ok3
  %hdr_ok = and i1 %a01, %a23
  br i1 %hdr_ok, label %parse_hdr, label %fail_free
parse_hdr:
  %hpos0 = add i64 %mstart, 10
  %has_ex = and i8 %flg, 4
  %b_ex = icmp ne i8 %has_ex, 0
  br i1 %b_ex, label %skip_ex, label %chk_name
skip_ex:
  %ex_hdr_end = add i64 %hpos0, 2
  %ex_hdr_oob = icmp sgt i64 %ex_hdr_end, %src_len
  br i1 %ex_hdr_oob, label %fail_free, label %rd_xlen
rd_xlen:
  %ex_lo_p = getelementptr i8, ptr %src, i64 %hpos0
  %ex_hi_i = add i64 %hpos0, 1
  %ex_hi_p = getelementptr i8, ptr %src, i64 %ex_hi_i
  %ex_lo = load i8, ptr %ex_lo_p, align 1
  %ex_hi = load i8, ptr %ex_hi_p, align 1
  %ex_l64 = zext i8 %ex_lo to i64
  %ex_h64 = zext i8 %ex_hi to i64
  %ex_hs = shl i64 %ex_h64, 8
  %ex_len = or i64 %ex_l64, %ex_hs
  %pos_ex = add i64 %ex_hdr_end, %ex_len
  %ex_oob = icmp sgt i64 %pos_ex, %src_len
  br i1 %ex_oob, label %fail_free, label %chk_name
chk_name:
  %pos1 = phi i64 [ %hpos0, %parse_hdr ], [ %pos_ex, %rd_xlen ]
  %has_nm = and i8 %flg, 8
  %b_nm = icmp ne i8 %has_nm, 0
  br i1 %b_nm, label %skip_nm, label %chk_cmt
skip_nm:
  %pn = phi i64 [ %pos1, %chk_name ], [ %pn1, %sn_ld ]
  %oob_n = icmp sge i64 %pn, %src_len
  br i1 %oob_n, label %fail_free, label %sn_ld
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
  br i1 %oob_c, label %fail_free, label %sc_ld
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
  br i1 %b_hc, label %verify_hcrc, label %chk_body_bounds
verify_hcrc:
  %pos3_2 = add i64 %pos3, 2
  %hc_oob = icmp sgt i64 %pos3_2, %src_len
  br i1 %hc_oob, label %fail_free, label %do_hcrc
do_hcrc:
  %hdr_bytes = sub i64 %pos3, %mstart
  %hcrc32 = call i32 @lml_crc32(ptr %mptr, i64 %hdr_bytes, i32 0)
  %calc_hc16 = and i32 %hcrc32, 65535
  %hc0_p = getelementptr i8, ptr %src, i64 %pos3
  %hc1_i = add i64 %pos3, 1
  %hc1_p = getelementptr i8, ptr %src, i64 %hc1_i
  %hc0 = load i8, ptr %hc0_p, align 1
  %hc1 = load i8, ptr %hc1_p, align 1
  %hc0_32 = zext i8 %hc0 to i32
  %hc1_32 = zext i8 %hc1 to i32
  %hc1_sh = shl i32 %hc1_32, 8
  %exp_hc16 = or i32 %hc0_32, %hc1_sh
  %hc_eq = icmp eq i32 %calc_hc16, %exp_hc16
  br i1 %hc_eq, label %chk_body_bounds, label %fail_free
chk_body_bounds:
  %pos = phi i64 [ %pos3, %chk_hcrc ], [ %pos3_2, %do_hcrc ]
  %tail_lim = sub i64 %src_len, 8
  %ok_pos = icmp slt i64 %pos, %tail_lim
  br i1 %ok_pos, label %do_gz_inf, label %fail_free
do_gz_inf:
  %m_out_start = load i64, ptr %s2, align 8
  store i64 0, ptr %consumed, align 8
  %raw_p = getelementptr i8, ptr %src, i64 %pos
  %raw_avail = sub i64 %tail_lim, %pos
  %inf_ok = call i32 @inflate_core(ptr %raw_p, i64 %raw_avail, ptr %sink, ptr %consumed)
  %iok = icmp ne i32 %inf_ok, 0
  br i1 %iok, label %chk_trailer, label %fail_free
chk_trailer:
  %cons = load i64, ptr %consumed, align 8
  %tr_off = add i64 %pos, %cons
  %buf_cur = load ptr, ptr %s0, align 8
  %m_out_end = load i64, ptr %s2, align 8
  %m_len = sub i64 %m_out_end, %m_out_start
  %m_len32 = trunc i64 %m_len to i32
  ; Read little-endian CRC32 (at tr_off) and ISIZE (at tr_off + 4) immediately after DEFLATE stream
  %crcp = getelementptr i8, ptr %src, i64 %tr_off
  %is_off = add i64 %tr_off, 4
  %isp = getelementptr i8, ptr %src, i64 %is_off
  %exp_crc = load i32, ptr %crcp, align 1
  %exp_isize = load i32, ptr %isp, align 1
  %isize_eq = icmp eq i32 %m_len32, %exp_isize
  %m_empty = icmp eq i64 %m_len, 0
  br i1 %m_empty, label %crc_empty, label %crc_nonempty
crc_empty:
  %crc_eq_e = icmp eq i32 0, %exp_crc
  %tr_ok_e = and i1 %isize_eq, %crc_eq_e
  br i1 %tr_ok_e, label %member_next, label %fail_free
crc_nonempty:
  %m_slice = getelementptr i8, ptr %buf_cur, i64 %m_out_start
  %calc = call i32 @lml_crc32(ptr %m_slice, i64 %m_len, i32 0)
  %crc_eq_n = icmp eq i32 %calc, %exp_crc
  %tr_ok_n = and i1 %isize_eq, %crc_eq_n
  br i1 %tr_ok_n, label %member_next, label %fail_free
member_next:
  %next_mstart = add i64 %tr_off, 8
  %all_done = icmp eq i64 %next_mstart, %src_len
  br i1 %all_done, label %ensure_nonnull, label %member_loop
ensure_nonnull:
  %buf0 = load ptr, ptr %s0, align 8
  %olen = load i64, ptr %s2, align 8
  %is_empty_buf = icmp eq ptr %buf0, null
  br i1 %is_empty_buf, label %alloc_empty, label %ok
alloc_empty:
  %buf_e = call ptr @lml_alloc_zero(i64 1)
  %be_ok = icmp ne ptr %buf_e, null
  br i1 %be_ok, label %ok, label %fail
ok:
  %buf_fin = phi ptr [ %buf0, %ensure_nonnull ], [ %buf_e, %alloc_empty ]
  store ptr %buf_fin, ptr %out_buf, align 8
  store i64 %olen, ptr %out_len, align 8
  ret i32 1
fail_free:
  %buf_f = load ptr, ptr %s0, align 8
  %has_buf = icmp ne ptr %buf_f, null
  br i1 %has_buf, label %do_free, label %fail
do_free:
  call void @lml_free(ptr %buf_f)
  br label %fail
fail:
  ret i32 0
}

; ============================================================================
; BitWriter & RFC 1951 DEFLATE Compressor (LZ77 + Fixed Huffman, Stored fallback)
; ============================================================================

define internal void @bw_write_bits(ptr captures(none) %bw, i32 %val, i32 %nbits) nounwind {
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

define internal void @bw_write_rev(ptr captures(none) %bw, i32 %code, i32 %nbits) nounwind {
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

define internal void @bw_emit_fixed_lit(ptr captures(none) %bw, i32 %sym) nounwind {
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

define internal void @bw_emit_match(ptr captures(none) %bw, i32 %mlen, i32 %mdist) nounwind {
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

; Write stored-blocks fallback if fixed Huffman overflows, expands, or OOMs
define internal i32 @deflate_stored(ptr captures(none) %src, i64 %src_len, ptr captures(none) %dst, i64 %dst_cap, ptr captures(none) %out_len) nounwind memory(argmem: readwrite) {
entry:
  %neg_s = icmp slt i64 %src_len, 0
  %neg_c = icmp slt i64 %dst_cap, 0
  %bad_arg = or i1 %neg_s, %neg_c
  br i1 %bad_arg, label %fail, label %loop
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
define dso_local i32 @lml_deflate_raw(ptr captures(address_is_null) %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr captures(address_is_null) %out_len) nounwind {
entry:
  %bw = alloca %struct.BitWriter, align 8
  %neg_s = icmp slt i64 %src_len, 0
  %neg_c = icmp slt i64 %dst_cap, 0
  %null_ol = icmp eq ptr %out_len, null
  %null_d = icmp eq ptr %dst, null
  %pos_c = icmp sgt i64 %dst_cap, 0
  %bad_d = and i1 %null_d, %pos_c
  %null_s = icmp eq ptr %src, null
  %pos_s = icmp sgt i64 %src_len, 0
  %bad_s = and i1 %null_s, %pos_s
  %b01 = or i1 %neg_s, %neg_c
  %b23 = or i1 %null_ol, %bad_d
  %b03 = or i1 %b01, %b23
  %bad = or i1 %b03, %bad_s
  br i1 %bad, label %fail_arg, label %chk_empty

fail_arg:
  ret i32 0

chk_empty:
  %empty = icmp eq i64 %src_len, 0
  br i1 %empty, label %do_empty, label %init_lz

do_empty:
  %ok_e = call i32 @deflate_stored(ptr %src, i64 0, ptr %dst, i64 %dst_cap, ptr %out_len)
  ret i32 %ok_e

init_lz:
  ; 32768-entry hash table (128 KB) initialized to -1 (0xFF); fall back to stored on OOM
  %ht = call ptr @lml_alloc_zero(i64 131072)
  %ht_null = icmp eq ptr %ht, null
  br i1 %ht_null, label %oom_fallback, label %ht_ok

oom_fallback:
  %sok_oom = call i32 @deflate_stored(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr %out_len)
  ret i32 %sok_oom

ht_ok:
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
  %pos = phi i64 [ 0, %ht_ok ], [ %pos_n, %next ]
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

define dso_local i32 @lml_zlib_compress(ptr captures(address_is_null) %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr captures(address_is_null) %out_len) nounwind {
entry:
  %raw_len = alloca i64, align 8
  %neg_s = icmp slt i64 %src_len, 0
  %null_s = icmp eq ptr %src, null
  %pos_s = icmp sgt i64 %src_len, 0
  %bad_s = and i1 %null_s, %pos_s
  %short_cap = icmp slt i64 %dst_cap, 6
  %null_d = icmp eq ptr %dst, null
  %null_ol = icmp eq ptr %out_len, null
  %e01 = or i1 %neg_s, %bad_s
  %e23 = or i1 %short_cap, %null_d
  %e03 = or i1 %e01, %e23
  %bad_arg = or i1 %e03, %null_ol
  br i1 %bad_arg, label %fail, label %do_comp
do_comp:
  %body = getelementptr i8, ptr %dst, i64 2
  %body_cap = sub i64 %dst_cap, 6
  %dok = call i32 @lml_deflate_raw(ptr %src, i64 %src_len, ptr %body, i64 %body_cap, ptr %raw_len)
  %ok1 = icmp ne i32 %dok, 0
  br i1 %ok1, label %write_adler, label %fail
write_adler:
  ; Zlib header: CMF=0x78 (deflate, 32K window), FLG=0x01 ((0x7801 % 31) == 0)
  store i8 120, ptr %dst, align 1
  %p1 = getelementptr i8, ptr %dst, i64 1
  store i8 1, ptr %p1, align 1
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
