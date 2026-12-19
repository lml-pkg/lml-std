; lml/cli -- exact option tables and Windows-style UTF-8 command lines.
%struct.LmlCliOption = type { ptr, i32, i32 } ; spelling, positive ID, value mode
%struct.LmlByteBuf = type { ptr, i32, i32 }

declare i32 @lml_str_len(ptr captures(address_is_null)) nounwind memory(argmem: read)
declare i32 @lml_str_eq(ptr captures(address_is_null), ptr captures(address_is_null)) nounwind memory(argmem: read)
declare i32 @lml_str_starts_with(ptr captures(address_is_null), ptr captures(address_is_null)) nounwind memory(argmem: read)
declare void @lml_buf_init(ptr)
declare void @lml_buf_clear(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_u8(ptr, i8)
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)

; Consume one exact, case-sensitive option. Include dashes in the spelling.
; Mode 0: switch. Mode 1: next word. Mode 2: suffix or next word (-j4 / -j 4).
; The first match wins. An empty word is a value, not a missing argument.
; Commit the index and borrowed value only on success. No argv sentinel needed.
; API: Match case-sensitive table spellings including dashes. Advance on a positive option ID only; 0=end, -1=unknown, -2=missing value, -3=invalid input.
define dso_local i32 @lml_cli_next_option(i32 %argc, ptr captures(address_is_null) %argv, ptr captures(address_is_null) %index, ptr captures(address_is_null) %table, i32 %count, ptr captures(address_is_null) %value) nounwind memory(argmem: readwrite) {
entry:
  %no_index = icmp eq ptr %index, null
  %bad_count = icmp slt i32 %count, 0
  %bad = or i1 %no_index, %bad_count
  br i1 %bad, label %invalid, label %range
range:
  %i = load i32, ptr %index, align 4
  %neg = icmp slt i32 %i, 0
  %past = icmp sgt i32 %i, %argc
  %outside = or i1 %neg, %past
  br i1 %outside, label %invalid, label %check_end
check_end:
  %end = icmp eq i32 %i, %argc
  br i1 %end, label %done, label %check_ptrs
check_ptrs:
  %no_args = icmp eq ptr %argv, null
  %no_table = icmp eq ptr %table, null
  %has_specs = icmp ne i32 %count, 0
  %absent = and i1 %has_specs, %no_table
  %missing_input = or i1 %no_args, %absent
  br i1 %missing_input, label %invalid, label %word
word:
  %slot = getelementptr ptr, ptr %argv, i32 %i
  %arg = load ptr, ptr %slot, align 8
  %null = icmp eq ptr %arg, null
  %next = add nuw nsw i32 %i, 1
  br i1 %null, label %invalid, label %loop
loop:
  %k = phi i32 [ 0, %word ], [ %inc, %advance ]
  %last = icmp eq i32 %k, %count
  br i1 %last, label %unknown, label %spec
spec:
  %row = getelementptr %struct.LmlCliOption, ptr %table, i32 %k
  %name = load ptr, ptr %row, align 8
  %idp = getelementptr %struct.LmlCliOption, ptr %row, i32 0, i32 1
  %mp = getelementptr %struct.LmlCliOption, ptr %row, i32 0, i32 2
  %id = load i32, ptr %idp, align 4
  %mode = load i32, ptr %mp, align 4
  %bad_id = icmp sle i32 %id, 0
  %bad_mode = icmp ugt i32 %mode, 2
  %bad_name = icmp eq ptr %name, null
  %bad_fields = or i1 %bad_id, %bad_mode
  %bad_row = or i1 %bad_fields, %bad_name
  br i1 %bad_row, label %invalid, label %spelling
spelling:
  %first = load i8, ptr %name, align 1
  %empty = icmp eq i8 %first, 0
  br i1 %empty, label %invalid, label %match
match:
  %eq = call i32 @lml_str_eq(ptr %arg, ptr %name)
  %exact = icmp ne i32 %eq, 0
  br i1 %exact, label %separate, label %check_mode
check_mode:
  %attached = icmp eq i32 %mode, 2
  br i1 %attached, label %prefix, label %advance
prefix:
  %hit = call i32 @lml_str_starts_with(ptr %arg, ptr %name)
  %matches = icmp ne i32 %hit, 0
  br i1 %matches, label %suffix, label %advance
suffix:
  %len = call i32 @lml_str_len(ptr %name)
  %fits = icmp sgt i32 %len, 0
  %tail = getelementptr i8, ptr %arg, i32 %len
  br i1 %fits, label %commit, label %invalid
advance:
  %inc = add nuw nsw i32 %k, 1
  br label %loop
separate:
  %switch = icmp eq i32 %mode, 0
  br i1 %switch, label %commit, label %check_next
check_next:
  %more = icmp slt i32 %next, %argc
  br i1 %more, label %take, label %missing
take:
  %vp = getelementptr ptr, ptr %argv, i32 %next
  %v = load ptr, ptr %vp, align 8
  %has_v = icmp ne ptr %v, null
  %after = add nuw nsw i32 %next, 1
  br i1 %has_v, label %commit, label %missing
commit:
  %result = phi ptr [ null, %separate ], [ %tail, %suffix ], [ %v, %take ]
  %pos = phi i32 [ %next, %separate ], [ %next, %suffix ], [ %after, %take ]
  store i32 %pos, ptr %index, align 4
  %store = icmp ne ptr %value, null
  br i1 %store, label %save, label %ok
save:
  store ptr %result, ptr %value, align 8
  br label %ok
ok:
  ret i32 %id
done:
  ret i32 0
unknown:
  ret i32 -1
missing:
  ret i32 -2
invalid:
  ret i32 -3
}

define internal i32 @buf_push_rep(ptr %buf, i8 %ch, i32 %n) nounwind {
entry:
  %neg = icmp slt i32 %n, 0
  br i1 %neg, label %fail, label %check
check:
  %pos = icmp sgt i32 %n, 0
  br i1 %pos, label %loop, label %ok
loop:
  %i = phi i32 [ 0, %check ], [ %i1, %step ]
  %r = call i32 @lml_buf_push_u8(ptr %buf, i8 %ch)
  %bad = icmp eq i32 %r, 0
  br i1 %bad, label %fail, label %step
step:
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, %n
  br i1 %more, label %loop, label %ok
ok:
  ret i32 1
fail:
  ret i32 0
}

; Append a Windows command line to an initialized, non-aliasing LmlByteBuf.
; A failed append may leave a partial line, which must not be executed.
; API: Append quoted UTF-8 words to an initialized ByteBuf, not a shell command. Returns 1 on success; discard partial output on 0. Do not alias inputs.
define dso_local i32 @lml_cli_quote_windows(i32 %argc, ptr captures(address_is_null) %argv, ptr %out_buf) nounwind {
entry:
  %negative = icmp slt i32 %argc, 0
  %null = icmp eq ptr %out_buf, null
  %bad = or i1 %negative, %null
  br i1 %bad, label %fail, label %count
count:
  %any = icmp sgt i32 %argc, 0
  br i1 %any, label %check, label %ok
check:
  %has_argv = icmp ne ptr %argv, null
  br i1 %has_argv, label %arg_loop, label %fail
arg_loop:
  %ai = phi i32 [ 0, %check ], [ %ai1, %arg_next ]
  %gt0 = icmp sgt i32 %ai, 0
  br i1 %gt0, label %push_sp, label %get_arg
push_sp:
  %ps = call i32 @lml_buf_push_u8(ptr %out_buf, i8 32)
  %ps_bad = icmp eq i32 %ps, 0
  br i1 %ps_bad, label %fail, label %get_arg
get_arg:
  %slot = getelementptr ptr, ptr %argv, i32 %ai
  %arg = load ptr, ptr %slot, align 8
  %present = icmp ne ptr %arg, null
  br i1 %present, label %measure, label %fail
measure:
  %alen = call i32 @lml_str_len(ptr %arg)
  %invalid = icmp slt i32 %alen, 0
  br i1 %invalid, label %fail, label %need_quote
need_quote:
  %is_emp = icmp eq i32 %alen, 0
  br i1 %is_emp, label %quote_arg, label %chk_need_q
chk_need_q:
  %qi = phi i32 [ 0, %need_quote ], [ %qi1, %chk_nq_step ]
  %qdone = icmp sge i32 %qi, %alen
  br i1 %qdone, label %raw_arg, label %chk_nq_rd
chk_nq_rd:
  %qi64 = zext i32 %qi to i64
  %qp = getelementptr i8, ptr %arg, i64 %qi64
  %qc = load i8, ptr %qp, align 1
  %c_sp = icmp eq i8 %qc, 32
  %c_tb = icmp eq i8 %qc, 9
  %c_qt = icmp eq i8 %qc, 34
  %c_nl = icmp eq i8 %qc, 10
  %c_cr = icmp eq i8 %qc, 13
  %ca = or i1 %c_sp, %c_tb
  %cb = or i1 %c_qt, %c_nl
  %cc = or i1 %ca, %cb
  %need = or i1 %cc, %c_cr
  br i1 %need, label %quote_arg, label %chk_nq_step
chk_nq_step:
  %qi1 = add i32 %qi, 1
  br label %chk_need_q
raw_arg:
  %pr = call i32 @lml_buf_push_bytes(ptr %out_buf, ptr %arg, i32 %alen)
  %pr_bad = icmp eq i32 %pr, 0
  br i1 %pr_bad, label %fail, label %arg_next
quote_arg:
  %qo = call i32 @lml_buf_push_u8(ptr %out_buf, i8 34)
  %qo_bad = icmp eq i32 %qo, 0
  br i1 %qo_bad, label %fail, label %qloop
qloop:
  %k = phi i32 [ 0, %quote_arg ], [ %k1, %qstep ]
  %bs = phi i32 [ 0, %quote_arg ], [ %bs_n, %qstep ]
  %kend = icmp sge i32 %k, %alen
  br i1 %kend, label %qclose, label %qrd
qrd:
  %k64 = zext i32 %k to i64
  %kp = getelementptr i8, ptr %arg, i64 %k64
  %kc = load i8, ptr %kp, align 1
  %is_bs = icmp eq i8 %kc, 92
  br i1 %is_bs, label %q_bs, label %q_chk_qt
q_bs:
  %bs_inc = add i32 %bs, 1
  br label %qstep
q_chk_qt:
  %is_qt = icmp eq i8 %kc, 34
  br i1 %is_qt, label %q_qt, label %q_other
q_qt:
  %bs2 = shl i32 %bs, 1
  %bs2p1 = add i32 %bs2, 1
  %r1 = call i32 @buf_push_rep(ptr %out_buf, i8 92, i32 %bs2p1)
  %r1_bad = icmp eq i32 %r1, 0
  br i1 %r1_bad, label %fail, label %q_qt2
q_qt2:
  %r2 = call i32 @lml_buf_push_u8(ptr %out_buf, i8 34)
  %r2_bad = icmp eq i32 %r2, 0
  br i1 %r2_bad, label %fail, label %qstep
q_other:
  %r3 = call i32 @buf_push_rep(ptr %out_buf, i8 92, i32 %bs)
  %r3_bad = icmp eq i32 %r3, 0
  br i1 %r3_bad, label %fail, label %q_oth2
q_oth2:
  %r4 = call i32 @lml_buf_push_u8(ptr %out_buf, i8 %kc)
  %r4_bad = icmp eq i32 %r4, 0
  br i1 %r4_bad, label %fail, label %qstep
qstep:
  %bs_n = phi i32 [ %bs_inc, %q_bs ], [ 0, %q_qt2 ], [ 0, %q_oth2 ]
  %k1 = add i32 %k, 1
  br label %qloop
qclose:
  %ebs2 = shl i32 %bs, 1
  %r5 = call i32 @buf_push_rep(ptr %out_buf, i8 92, i32 %ebs2)
  %r5_bad = icmp eq i32 %r5, 0
  br i1 %r5_bad, label %fail, label %qclose2
qclose2:
  %r6 = call i32 @lml_buf_push_u8(ptr %out_buf, i8 34)
  %r6_bad = icmp eq i32 %r6, 0
  br i1 %r6_bad, label %fail, label %arg_next
arg_next:
  %ai1 = add i32 %ai, 1
  %more = icmp slt i32 %ai1, %argc
  br i1 %more, label %arg_loop, label %ok
ok:
  ret i32 1
fail:
  ret i32 0
}

@empty_arg = private constant [1 x i8] zeroinitializer

; Emit UTF-8 arguments using Windows backslash/quote rules on any host.
; emit(ctx, token) returns nonzero to continue. The token expires on return.
; API: Emit temporary UTF-8 words via callback. Nonzero continues; 0 rejects the word and ends the split with 0. Success returns 1.
define dso_local i32 @lml_cli_split_windows(ptr captures(address_is_null) %cmdline_u8, ptr captures(address_is_null) %emit, ptr %ctx) nounwind {
entry:
  %tok = alloca %struct.LmlByteBuf, align 8
  call void @lml_buf_init(ptr %tok)
  %no_emit = icmp eq ptr %emit, null
  br i1 %no_emit, label %fail, label %check
check:
  %is_null = icmp eq ptr %cmdline_u8, null
  br i1 %is_null, label %done, label %prep
prep:
  %len = call i32 @lml_str_len(ptr %cmdline_u8)
  %valid = icmp sge i32 %len, 0
  br i1 %valid, label %loop, label %fail
loop:
  %i = phi i32 [ 0, %prep ], [ %i_next, %next_tok ]
  br label %skip_ws
skip_ws:
  %p = phi i32 [ %i, %loop ], [ %p1, %sw_step ]
  %eof = icmp sge i32 %p, %len
  br i1 %eof, label %done, label %sw_rd
sw_rd:
  %p64 = zext i32 %p to i64
  %cp = getelementptr i8, ptr %cmdline_u8, i64 %p64
  %c = load i8, ptr %cp, align 1
  %s1 = icmp eq i8 %c, 32
  %s2 = icmp eq i8 %c, 9
  %ws = or i1 %s1, %s2
  br i1 %ws, label %sw_step, label %read_tok
sw_step:
  %p1 = add i32 %p, 1
  br label %skip_ws
read_tok:
  call void @lml_buf_clear(ptr %tok)
  br label %tloop
tloop:
  %j = phi i32 [ %p, %read_tok ], [ %j_n, %tstep ]
  %inq = phi i32 [ 0, %read_tok ], [ %inq_n, %tstep ]
  %teof = icmp sge i32 %j, %len
  br i1 %teof, label %push_tok, label %trd
trd:
  %j64 = zext i32 %j to i64
  %jp = getelementptr i8, ptr %cmdline_u8, i64 %j64
  %jc = load i8, ptr %jp, align 1
  %is_bs = icmp eq i8 %jc, 92
  br i1 %is_bs, label %cnt_bs, label %chk_q
cnt_bs:
  %bj = phi i32 [ %j, %trd ], [ %bj1, %cnt_bs_step ]
  %beof = icmp sge i32 %bj, %len
  br i1 %beof, label %bs_done, label %cnt_bs_rd
cnt_bs_rd:
  %bj64 = zext i32 %bj to i64
  %bjp = getelementptr i8, ptr %cmdline_u8, i64 %bj64
  %bjc = load i8, ptr %bjp, align 1
  %still_bs = icmp eq i8 %bjc, 92
  br i1 %still_bs, label %cnt_bs_step, label %bs_done
cnt_bs_step:
  %bj1 = add i32 %bj, 1
  br label %cnt_bs
bs_done:
  %nb = sub i32 %bj, %j
  %has_next = icmp slt i32 %bj, %len
  br i1 %has_next, label %bs_chk_qt, label %bs_plain
bs_chk_qt:
  %bq64 = zext i32 %bj to i64
  %bqp = getelementptr i8, ptr %cmdline_u8, i64 %bq64
  %bqc = load i8, ptr %bqp, align 1
  %next_qt = icmp eq i8 %bqc, 34
  br i1 %next_qt, label %bs_before_qt, label %bs_plain
bs_before_qt:
  %half = lshr i32 %nb, 1
  %pr_h = call i32 @buf_push_rep(ptr %tok, i8 92, i32 %half)
  %pr_h_ok = icmp ne i32 %pr_h, 0
  br i1 %pr_h_ok, label %bs_after_rep, label %fail
bs_after_rep:
  %odd = and i32 %nb, 1
  %is_odd = icmp ne i32 %odd, 0
  %bj_p1 = add i32 %bj, 1
  br i1 %is_odd, label %bs_lit_qt, label %handle_quote
bs_lit_qt:
  %plq = call i32 @lml_buf_push_u8(ptr %tok, i8 34)
  %plq_ok = icmp ne i32 %plq, 0
  br i1 %plq_ok, label %tstep, label %fail
bs_plain:
  %pr_p = call i32 @buf_push_rep(ptr %tok, i8 92, i32 %nb)
  %pr_p_ok = icmp ne i32 %pr_p, 0
  br i1 %pr_p_ok, label %tstep, label %fail
chk_q:
  %is_q = icmp eq i8 %jc, 34
  br i1 %is_q, label %handle_quote, label %chk_sp
handle_quote:
  ; "" inside quotes yields literal '"' and stays in quotes.
  %qpos = phi i32 [ %bj, %bs_after_rep ], [ %j, %chk_q ]
  %qnext = add i32 %qpos, 1
  %in_q_now = icmp ne i32 %inq, 0
  %has_qnext = icmp slt i32 %qnext, %len
  %chk_dbl = and i1 %in_q_now, %has_qnext
  br i1 %chk_dbl, label %chk_dbl_rd, label %tog_q
chk_dbl_rd:
  %qn64 = zext i32 %qnext to i64
  %qnp = getelementptr i8, ptr %cmdline_u8, i64 %qn64
  %qnc = load i8, ptr %qnp, align 1
  %is_dbl_q = icmp eq i8 %qnc, 34
  br i1 %is_dbl_q, label %emit_dbl_q, label %tog_q
emit_dbl_q:
  %pdq = call i32 @lml_buf_push_u8(ptr %tok, i8 34)
  %pdq_ok = icmp ne i32 %pdq, 0
  %qnext2 = add i32 %qpos, 2
  br i1 %pdq_ok, label %tstep, label %fail
tog_q:
  %inv = xor i32 %inq, 1
  br label %tstep
chk_sp:
  %not_q = icmp eq i32 %inq, 0
  %sp1 = icmp eq i8 %jc, 32
  %sp2 = icmp eq i8 %jc, 9
  %is_sp = or i1 %sp1, %sp2
  %stop = and i1 %not_q, %is_sp
  br i1 %stop, label %push_tok, label %push_ch
push_ch:
  %pb = call i32 @lml_buf_push_u8(ptr %tok, i8 %jc)
  %pb_ok = icmp ne i32 %pb, 0
  %jc_n = add i32 %j, 1
  br i1 %pb_ok, label %tstep, label %fail
tstep:
  %j_n = phi i32 [ %bj_p1, %bs_lit_qt ], [ %bj, %bs_plain ], [ %qnext2, %emit_dbl_q ], [ %qnext, %tog_q ], [ %jc_n, %push_ch ]
  %inq_n = phi i32 [ %inq, %bs_lit_qt ], [ %inq, %bs_plain ], [ 1, %emit_dbl_q ], [ %inv, %tog_q ], [ %inq, %push_ch ]
  br label %tloop
push_tok:
  %data = load ptr, ptr %tok, align 8
  %empty = icmp eq ptr %data, null
  %arg = select i1 %empty, ptr @empty_arg, ptr %data
  %accepted = call i32 %emit(ptr %ctx, ptr %arg)
  %keep = icmp ne i32 %accepted, 0
  br i1 %keep, label %next_tok, label %fail
next_tok:
  %i_next = add i32 %j, 0
  br label %loop
fail:
  call void @lml_buf_free(ptr %tok)
  ret i32 0
done:
  call void @lml_buf_free(ptr %tok)
  ret i32 1
}
