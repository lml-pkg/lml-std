; tests/test_thread_linux.ll -- Architecture-independent Linux MT allocator tests
; (runs on both x86_64 and aarch64 under Zero-CRT).

declare void @lml_test_record(ptr, i32)
declare ptr @lml_alloc(i64)
declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare ptr @memset(ptr, i32, i64)
declare i32 @lml_thread_spawn(ptr, ptr, ptr, i64)
declare void @lml_thread_join(ptr)
declare void @lml_futex_wait(ptr, i32)
declare void @lml_futex_wake(ptr, i32)
declare hidden i64 @test_linux_read_rss_pages()

%struct.LmlThread = type { ptr, i64, i32, i32 }
%struct.AllocMtArg = type { i32, ptr }
%struct.AllocPcArg = type { i32, ptr, ptr }
%struct.BiasContendArg = type { ptr, ptr, ptr }

@t_alloc_mt = private unnamed_addr constant [23 x i8] c"thread/alloc_mt_stress\00", align 1
@t_alloc_xt = private unnamed_addr constant [29 x i8] c"thread/alloc_xthread_reclaim\00", align 1
@t_alloc_low = private unnamed_addr constant [30 x i8] c"thread/alloc_low_used_reclaim\00", align 1
@t_alloc_bias = private unnamed_addr constant [29 x i8] c"thread/alloc_bias_contention\00", align 1
@t_alloc_small_cap = private unnamed_addr constant [34 x i8] c"thread/alloc_small_cap_full_tail\00\00", align 1

@g_mt_sizes = private unnamed_addr constant [16 x i64] [
  i64 32,   i64 64,   i64 96,   i64 128,
  i64 192,  i64 256,  i64 384,  i64 512,
  i64 1024, i64 1536, i64 2048, i64 3072,
  i64 4096, i64 6144, i64 8192, i64 16384
], align 8

@g_pc_sizes = private unnamed_addr constant [8 x i64] [
  i64 32, i64 64, i64 256, i64 512, i64 1024, i64 4096, i64 8192, i64 16384
], align 8

define internal void @alloc_mt_worker(ptr %varg) nounwind {
entry:
  %live = alloca [32 x ptr], align 8
  %live_sz = alloca [32 x i64], align 8
  %live_tag = alloca [32 x i8], align 1
  %tid_p = getelementptr %struct.AllocMtArg, ptr %varg, i64 0, i32 0
  %err_pp = getelementptr %struct.AllocMtArg, ptr %varg, i64 0, i32 1
  %tid = load i32, ptr %tid_p, align 4
  %err_p = load ptr, ptr %err_pp, align 8
  %tid64 = zext i32 %tid to i64
  br label %init_loop
init_loop:
  %z = phi i64 [ 0, %entry ], [ %z1, %init_loop ]
  %zp = getelementptr [32 x ptr], ptr %live, i64 0, i64 %z
  store ptr null, ptr %zp, align 8
  %z1 = add i64 %z, 1
  %zmore = icmp ult i64 %z1, 32
  br i1 %zmore, label %init_loop, label %work_loop

work_loop:
  %i = phi i64 [ 0, %init_loop ], [ %i1, %work_next ]
  %done = icmp uge i64 %i, 4096
  br i1 %done, label %drain_loop, label %work_step
work_step:
  %slot = and i64 %i, 31
  %lp = getelementptr [32 x ptr], ptr %live, i64 0, i64 %slot
  %old = load ptr, ptr %lp, align 8
  %has_old = icmp ne ptr %old, null
  br i1 %has_old, label %verify_old, label %do_alloc
verify_old:
  %lsz_p = getelementptr [32 x i64], ptr %live_sz, i64 0, i64 %slot
  %ltg_p = getelementptr [32 x i8], ptr %live_tag, i64 0, i64 %slot
  %osz = load i64, ptr %lsz_p, align 8
  %otg = load i8, ptr %ltg_p, align 1
  %ob0 = load i8, ptr %old, align 1
  %olast_off = sub i64 %osz, 1
  %olast_p = getelementptr i8, ptr %old, i64 %olast_off
  %ob1 = load i8, ptr %olast_p, align 1
  %m0 = icmp eq i8 %ob0, %otg
  %m1 = icmp eq i8 %ob1, %otg
  %mok = and i1 %m0, %m1
  br i1 %mok, label %free_old, label %rec_old_err
rec_old_err:
  %eo0 = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %free_old
free_old:
  call void @lml_free(ptr %old)
  store ptr null, ptr %lp, align 8
  br label %do_alloc

do_alloc:
  %t5 = mul i64 %tid64, 5
  %mix = add i64 %i, %t5
  %sidx = and i64 %mix, 15
  %sz_p = getelementptr [16 x i64], ptr @g_mt_sizes, i64 0, i64 %sidx
  %sz = load i64, ptr %sz_p, align 8
  %is_odd = and i64 %i, 1
  %use_z = icmp ne i64 %is_odd, 0
  br i1 %use_z, label %call_z, label %call_a
call_z:
  %pz = call ptr @lml_alloc_zero(i64 %sz)
  br label %got_ptr
call_a:
  %pa = call ptr @lml_alloc(i64 %sz)
  br label %got_ptr
got_ptr:
  %p = phi ptr [ %pz, %call_z ], [ %pa, %call_a ]
  %nn = icmp ne ptr %p, null
  br i1 %nn, label %chk_new, label %rec_oom
rec_oom:
  %eo1 = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %work_next
chk_new:
  %p_addr = ptrtoaddr ptr %p to i64
  %low5 = and i64 %p_addr, 31
  %is_sm = icmp ule i64 %sz, 8192
  %exp_low = select i1 %is_sm, i64 0, i64 16
  %al_bad = icmp ne i64 %low5, %exp_low
  br i1 %al_bad, label %rec_al_err, label %chk_zero_opt
rec_al_err:
  %eo2 = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %chk_zero_opt
chk_zero_opt:
  br i1 %use_z, label %verify_z, label %stamp_blk
verify_z:
  %zb0 = load i8, ptr %p, align 1
  %zlast_off = sub i64 %sz, 1
  %zlast_p = getelementptr i8, ptr %p, i64 %zlast_off
  %zb1 = load i8, ptr %zlast_p, align 1
  %zor = or i8 %zb0, %zb1
  %zbad = icmp ne i8 %zor, 0
  br i1 %zbad, label %rec_z_err, label %stamp_blk
rec_z_err:
  %eo3 = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %stamp_blk
stamp_blk:
  %t31 = mul i64 %tid64, 31
  %tv = add i64 %t31, %i
  %t8 = trunc i64 %tv to i8
  %tag = xor i8 %t8, 90
  store i8 %tag, ptr %p, align 1
  %last_off = sub i64 %sz, 1
  %last_p = getelementptr i8, ptr %p, i64 %last_off
  store i8 %tag, ptr %last_p, align 1
  store ptr %p, ptr %lp, align 8
  %lsz_p2 = getelementptr [32 x i64], ptr %live_sz, i64 0, i64 %slot
  %ltg_p2 = getelementptr [32 x i8], ptr %live_tag, i64 0, i64 %slot
  store i64 %sz, ptr %lsz_p2, align 8
  store i8 %tag, ptr %ltg_p2, align 1
  br label %work_next
work_next:
  %i1 = add i64 %i, 1
  br label %work_loop

drain_loop:
  %d = phi i64 [ 0, %work_loop ], [ %d1, %drain_next ]
  %ddone = icmp uge i64 %d, 32
  br i1 %ddone, label %ret_w, label %drain_one
drain_one:
  %dp = getelementptr [32 x ptr], ptr %live, i64 0, i64 %d
  %dptr = load ptr, ptr %dp, align 8
  %dnn = icmp ne ptr %dptr, null
  br i1 %dnn, label %drain_chk, label %drain_next
drain_chk:
  %dsz_p = getelementptr [32 x i64], ptr %live_sz, i64 0, i64 %d
  %dtg_p = getelementptr [32 x i8], ptr %live_tag, i64 0, i64 %d
  %dsz = load i64, ptr %dsz_p, align 8
  %dtg = load i8, ptr %dtg_p, align 1
  %db0 = load i8, ptr %dptr, align 1
  %dlast_off = sub i64 %dsz, 1
  %dlast_p = getelementptr i8, ptr %dptr, i64 %dlast_off
  %db1 = load i8, ptr %dlast_p, align 1
  %dm0 = icmp eq i8 %db0, %dtg
  %dm1 = icmp eq i8 %db1, %dtg
  %dmok = and i1 %dm0, %dm1
  br i1 %dmok, label %drain_free, label %drain_err
drain_err:
  %eo4 = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %drain_free
drain_free:
  call void @lml_free(ptr %dptr)
  br label %drain_next
drain_next:
  %d1 = add i64 %d, 1
  br label %drain_loop
ret_w:
  ret void
}

define internal void @test_alloc_mt_stress() nounwind {
entry:
  %threads = alloca [8 x %struct.LmlThread], align 8
  %args = alloca [8 x %struct.AllocMtArg], align 8
  %errs = alloca i32, align 4
  store atomic i32 0, ptr %errs release, align 4
  br label %spawn_loop
spawn_loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %spawn_loop ]
  %ok_sp = phi i1 [ true, %entry ], [ %ok_sp2, %spawn_loop ]
  %ap = getelementptr [8 x %struct.AllocMtArg], ptr %args, i64 0, i64 %i
  %a_tid = getelementptr %struct.AllocMtArg, ptr %ap, i64 0, i32 0
  %a_err = getelementptr %struct.AllocMtArg, ptr %ap, i64 0, i32 1
  %i32 = trunc i64 %i to i32
  store i32 %i32, ptr %a_tid, align 4
  store ptr %errs, ptr %a_err, align 8
  %tp = getelementptr [8 x %struct.LmlThread], ptr %threads, i64 0, i64 %i
  %rc = call i32 @lml_thread_spawn(ptr %tp, ptr @alloc_mt_worker, ptr %ap, i64 0)
  %sp_ok = icmp ne i32 %rc, 0
  %ok_sp2 = and i1 %ok_sp, %sp_ok
  %i1 = add i64 %i, 1
  %more = icmp ult i64 %i1, 8
  br i1 %more, label %spawn_loop, label %join_loop
join_loop:
  %j = phi i64 [ 0, %spawn_loop ], [ %j1, %join_loop ]
  %tp2 = getelementptr [8 x %struct.LmlThread], ptr %threads, i64 0, i64 %j
  call void @lml_thread_join(ptr %tp2)
  %j1 = add i64 %j, 1
  %jmore = icmp ult i64 %j1, 8
  br i1 %jmore, label %join_loop, label %done
done:
  %ec = load atomic i32, ptr %errs acquire, align 4
  %no_err = icmp eq i32 %ec, 0
  %all = and i1 %ok_sp2, %no_err
  %res = zext i1 %all to i32
  call void @lml_test_record(ptr @t_alloc_mt, i32 %res)
  ret void
}

define internal void @pc_prod_worker(ptr %varg) nounwind {
entry:
  %id_p = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 0
  %arr_pp = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 1
  %err_pp = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 2
  %id = load i32, ptr %id_p, align 4
  %arr = load ptr, ptr %arr_pp, align 8
  %err_p = load ptr, ptr %err_pp, align 8
  %id64 = zext i32 %id to i64
  %base = mul i64 %id64, 1024
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %done = icmp uge i64 %i, 1024
  br i1 %done, label %ret_p, label %one
one:
  %sidx = and i64 %i, 7
  %sz_p = getelementptr [8 x i64], ptr @g_pc_sizes, i64 0, i64 %sidx
  %sz = load i64, ptr %sz_p, align 8
  %p = call ptr @lml_alloc(i64 %sz)
  %idx = add i64 %base, %i
  %sl = getelementptr ptr, ptr %arr, i64 %idx
  store ptr %p, ptr %sl, align 8
  %nn = icmp ne ptr %p, null
  br i1 %nn, label %stamp, label %oom
oom:
  %eo = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %next
stamp:
  %m0 = mul i64 %id64, 37
  %m1 = add i64 %m0, %i
  %t8 = trunc i64 %m1 to i8
  %tag = xor i8 %t8, -91
  store i8 %tag, ptr %p, align 1
  %loff = sub i64 %sz, 1
  %lp = getelementptr i8, ptr %p, i64 %loff
  store i8 %tag, ptr %lp, align 1
  br label %next
next:
  %i1 = add i64 %i, 1
  br label %loop
ret_p:
  ret void
}

define internal void @pc_cons_worker(ptr %varg) nounwind {
entry:
  %id_p = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 0
  %arr_pp = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 1
  %err_pp = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 2
  %id = load i32, ptr %id_p, align 4
  %arr = load ptr, ptr %arr_pp, align 8
  %err_p = load ptr, ptr %err_pp, align 8
  ; Free a different producer's slice: (id + 1) & 3
  %id1 = add i32 %id, 1
  %src_id = and i32 %id1, 3
  %src64 = zext i32 %src_id to i64
  %base = mul i64 %src64, 1024
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %done = icmp uge i64 %i, 1024
  br i1 %done, label %ret_c, label %one
one:
  %idx = add i64 %base, %i
  %sl = getelementptr ptr, ptr %arr, i64 %idx
  %p = load ptr, ptr %sl, align 8
  %nn = icmp ne ptr %p, null
  br i1 %nn, label %verify, label %next
verify:
  %sidx = and i64 %i, 7
  %sz_p = getelementptr [8 x i64], ptr @g_pc_sizes, i64 0, i64 %sidx
  %sz = load i64, ptr %sz_p, align 8
  %m0 = mul i64 %src64, 37
  %m1 = add i64 %m0, %i
  %t8 = trunc i64 %m1 to i8
  %exp = xor i8 %t8, -91
  %b0 = load i8, ptr %p, align 1
  %loff = sub i64 %sz, 1
  %lp = getelementptr i8, ptr %p, i64 %loff
  %b1 = load i8, ptr %lp, align 1
  %ok0 = icmp eq i8 %b0, %exp
  %ok1 = icmp eq i8 %b1, %exp
  %ok = and i1 %ok0, %ok1
  br i1 %ok, label %do_free, label %bad
bad:
  %eo = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %do_free
do_free:
  call void @lml_free(ptr %p)
  br label %next
next:
  %i1 = add i64 %i, 1
  br label %loop
ret_c:
  ret void
}

define internal void @burst_prod_worker(ptr %varg) nounwind {
entry:
  %id_p = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 0
  %arr_pp = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 1
  %err_pp = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 2
  %id = load i32, ptr %id_p, align 4
  %arr = load ptr, ptr %arr_pp, align 8
  %err_p = load ptr, ptr %err_pp, align 8
  %id64 = zext i32 %id to i64
  %base = mul i64 %id64, 32768
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %done = icmp uge i64 %i, 32768
  br i1 %done, label %ret_b, label %one
one:
  %p = call ptr @lml_alloc(i64 64)
  %idx = add i64 %base, %i
  %sl = getelementptr ptr, ptr %arr, i64 %idx
  store ptr %p, ptr %sl, align 8
  %nn = icmp ne ptr %p, null
  br i1 %nn, label %touch, label %oom
oom:
  %eo = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %next
touch:
  %b = trunc i64 %i to i8
  store i8 %b, ptr %p, align 1
  %p63 = getelementptr i8, ptr %p, i64 63
  store i8 %b, ptr %p63, align 1
  br label %next
next:
  %i1 = add i64 %i, 1
  br label %loop
ret_b:
  ret void
}

define internal void @test_alloc_xthread_reclaim() nounwind {
entry:
  %th = alloca [4 x %struct.LmlThread], align 8
  %args = alloca [4 x %struct.AllocPcArg], align 8
  %errs = alloca i32, align 4
  store atomic i32 0, ptr %errs release, align 4
  ; Part A: 4 producers (4096 mixed blocks) -> join -> 4 consumers free remotely
  %arr1 = call ptr @lml_alloc_zero(i64 32768) ; 4096 * 8
  %a1_nn = icmp ne ptr %arr1, null
  br i1 %a1_nn, label %sp_prod1, label %fail
sp_prod1:
  %p1 = phi i64 [ 0, %entry ], [ %p1_n, %sp_prod1 ]
  %ok_p1 = phi i1 [ true, %entry ], [ %ok_p1_n, %sp_prod1 ]
  %ap1 = getelementptr [4 x %struct.AllocPcArg], ptr %args, i64 0, i64 %p1
  %ap1_0 = getelementptr %struct.AllocPcArg, ptr %ap1, i64 0, i32 0
  %ap1_1 = getelementptr %struct.AllocPcArg, ptr %ap1, i64 0, i32 1
  %ap1_2 = getelementptr %struct.AllocPcArg, ptr %ap1, i64 0, i32 2
  %p1_32 = trunc i64 %p1 to i32
  store i32 %p1_32, ptr %ap1_0, align 4
  store ptr %arr1, ptr %ap1_1, align 8
  store ptr %errs, ptr %ap1_2, align 8
  %tp1 = getelementptr [4 x %struct.LmlThread], ptr %th, i64 0, i64 %p1
  %rc1 = call i32 @lml_thread_spawn(ptr %tp1, ptr @pc_prod_worker, ptr %ap1, i64 0)
  %r1_ok = icmp ne i32 %rc1, 0
  %ok_p1_n = and i1 %ok_p1, %r1_ok
  %p1_n = add i64 %p1, 1
  %m_p1 = icmp ult i64 %p1_n, 4
  br i1 %m_p1, label %sp_prod1, label %jn_prod1
jn_prod1:
  %j1 = phi i64 [ 0, %sp_prod1 ], [ %j1_n, %jn_prod1 ]
  %tp1j = getelementptr [4 x %struct.LmlThread], ptr %th, i64 0, i64 %j1
  call void @lml_thread_join(ptr %tp1j)
  %j1_n = add i64 %j1, 1
  %m_j1 = icmp ult i64 %j1_n, 4
  br i1 %m_j1, label %jn_prod1, label %sp_cons1
sp_cons1:
  %c1 = phi i64 [ 0, %jn_prod1 ], [ %c1_n, %sp_cons1 ]
  %ok_c1 = phi i1 [ %ok_p1_n, %jn_prod1 ], [ %ok_c1_n, %sp_cons1 ]
  %ac1 = getelementptr [4 x %struct.AllocPcArg], ptr %args, i64 0, i64 %c1
  %tc1 = getelementptr [4 x %struct.LmlThread], ptr %th, i64 0, i64 %c1
  %rcc1 = call i32 @lml_thread_spawn(ptr %tc1, ptr @pc_cons_worker, ptr %ac1, i64 0)
  %rc1_ok = icmp ne i32 %rcc1, 0
  %ok_c1_n = and i1 %ok_c1, %rc1_ok
  %c1_n = add i64 %c1, 1
  %m_c1 = icmp ult i64 %c1_n, 4
  br i1 %m_c1, label %sp_cons1, label %jn_cons1
jn_cons1:
  %jc1 = phi i64 [ 0, %sp_cons1 ], [ %jc1_n, %jn_cons1 ]
  %tc1j = getelementptr [4 x %struct.LmlThread], ptr %th, i64 0, i64 %jc1
  call void @lml_thread_join(ptr %tc1j)
  %jc1_n = add i64 %jc1, 1
  %m_jc1 = icmp ult i64 %jc1_n, 4
  br i1 %m_jc1, label %jn_cons1, label %part_b

part_b:
  call void @lml_free(ptr %arr1)
  ; Part B: 4 producers allocate 4*32768*64B = 8 MiB and exit; main frees all remotely.
  %arr2 = call ptr @lml_alloc(i64 1048576) ; 131072 * 8
  %a2_nn = icmp ne ptr %arr2, null
  br i1 %a2_nn, label %fault_arr2, label %fail
fault_arr2:
  %fm = call ptr @memset(ptr %arr2, i32 1, i64 1048576)
  %rss0 = call i64 @test_linux_read_rss_pages()
  br label %sp_prod2
sp_prod2:
  %p2 = phi i64 [ 0, %fault_arr2 ], [ %p2_n, %sp_prod2 ]
  %ok_p2 = phi i1 [ %ok_c1_n, %fault_arr2 ], [ %ok_p2_n, %sp_prod2 ]
  %ap2 = getelementptr [4 x %struct.AllocPcArg], ptr %args, i64 0, i64 %p2
  %ap2_0 = getelementptr %struct.AllocPcArg, ptr %ap2, i64 0, i32 0
  %ap2_1 = getelementptr %struct.AllocPcArg, ptr %ap2, i64 0, i32 1
  %ap2_2 = getelementptr %struct.AllocPcArg, ptr %ap2, i64 0, i32 2
  %p2_32 = trunc i64 %p2 to i32
  store i32 %p2_32, ptr %ap2_0, align 4
  store ptr %arr2, ptr %ap2_1, align 8
  store ptr %errs, ptr %ap2_2, align 8
  %tp2 = getelementptr [4 x %struct.LmlThread], ptr %th, i64 0, i64 %p2
  %rc2 = call i32 @lml_thread_spawn(ptr %tp2, ptr @burst_prod_worker, ptr %ap2, i64 0)
  %r2_ok = icmp ne i32 %rc2, 0
  %ok_p2_n = and i1 %ok_p2, %r2_ok
  %p2_n = add i64 %p2, 1
  %m_p2 = icmp ult i64 %p2_n, 4
  br i1 %m_p2, label %sp_prod2, label %jn_prod2
jn_prod2:
  %j2 = phi i64 [ 0, %sp_prod2 ], [ %j2_n, %jn_prod2 ]
  %tp2j = getelementptr [4 x %struct.LmlThread], ptr %th, i64 0, i64 %j2
  call void @lml_thread_join(ptr %tp2j)
  %j2_n = add i64 %j2, 1
  %m_j2 = icmp ult i64 %j2_n, 4
  br i1 %m_j2, label %jn_prod2, label %snap_peak
snap_peak:
  %rss_peak = call i64 @test_linux_read_rss_pages()
  br label %free_all2
free_all2:
  %f2 = phi i64 [ 0, %snap_peak ], [ %f2_n, %free_all2 ]
  %fsl2 = getelementptr ptr, ptr %arr2, i64 %f2
  %fp2 = load ptr, ptr %fsl2, align 8
  call void @lml_free(ptr %fp2)
  %f2_n = add i64 %f2, 1
  %m_f2 = icmp ult i64 %f2_n, 131072
  br i1 %m_f2, label %free_all2, label %snap_after
snap_after:
  %rss_after = call i64 @test_linux_read_rss_pages()
  call void @lml_free(ptr %arr2)
  %ec = load atomic i32, ptr %errs acquire, align 4
  %no_err = icmp eq i32 %ec, 0
  %base_ok = and i1 %ok_p2_n, %no_err
  %has_proc = icmp sgt i64 %rss0, 0
  br i1 %has_proc, label %chk_rss, label %fin_no_proc
chk_rss:
  %peak_d = sub i64 %rss_peak, %rss0
  %after_d = sub i64 %rss_after, %rss0
  %grew = icmp sgt i64 %peak_d, 64
  %after_le = icmp sle i64 %after_d, 0
  %after_4x = mul i64 %after_d, 4
  %reclaimed = icmp slt i64 %after_4x, %peak_d
  %low_after = or i1 %after_le, %reclaimed
  %rss_ok = and i1 %grew, %low_after
  %all = and i1 %base_ok, %rss_ok
  %res = zext i1 %all to i32
  call void @lml_test_record(ptr @t_alloc_xt, i32 %res)
  ret void
fin_no_proc:
  %res_np = zext i1 %base_ok to i32
  call void @lml_test_record(ptr @t_alloc_xt, i32 %res_np)
  ret void
fail:
  call void @lml_test_record(ptr @t_alloc_xt, i32 0)
  ret void
}

; ============================================================================
; Regression: low-used (1..31 blocks) pages locally trimmed on producer thread
; and finished remotely by another thread must be reclaimed (RSS drop).
; ============================================================================

; Each worker allocates 40 * 127 = 5080 blocks of 512B (bin 11, cap=127 >= 32,
; ~2.5 MiB across 40 64 KiB pages), faults every block, frees 122 blocks per page
; locally (leaving used=5 in 1..31 to exercise free_local -> page_seed_bias),
; and hands the 200 surviving pointers to the main thread for remote freeing.
define internal void @low_used_prod_worker(ptr %varg) nounwind {
entry:
  %id_p = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 0
  %keep_pp = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 1
  %err_pp = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 2
  %id = load i32, ptr %id_p, align 4
  %keep = load ptr, ptr %keep_pp, align 8
  %err_p = load ptr, ptr %err_pp, align 8
  %id64 = zext i32 %id to i64
  %keep_base = mul i64 %id64, 200
  ; Temporary pointer array (5080 * 8 = 40640 B, medium/mmap so separate from 512B bin).
  %tmp = call ptr @lml_alloc_zero(i64 40640)
  %tmp_nn = icmp ne ptr %tmp, null
  br i1 %tmp_nn, label %alloc_loop, label %oom_tmp
oom_tmp:
  %et = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  ret void

alloc_loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %alloc_next ]
  %done_a = icmp uge i64 %i, 5080
  br i1 %done_a, label %trim_loop, label %alloc_one
alloc_one:
  %p = call ptr @lml_alloc(i64 512)
  %sl = getelementptr ptr, ptr %tmp, i64 %i
  store ptr %p, ptr %sl, align 8
  %nn = icmp ne ptr %p, null
  br i1 %nn, label %touch, label %oom_blk
oom_blk:
  %eo = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %alloc_next
touch:
  %b = trunc i64 %i to i8
  store i8 %b, ptr %p, align 1
  %p511 = getelementptr i8, ptr %p, i64 511
  store i8 %b, ptr %p511, align 1
  br label %alloc_next
alloc_next:
  %i1 = add i64 %i, 1
  br label %alloc_loop

trim_loop:
  %j = phi i64 [ 0, %alloc_loop ], [ %j1, %trim_next ]
  %k = phi i64 [ 0, %alloc_loop ], [ %k_next, %trim_next ]
  %done_t = icmp uge i64 %j, 5080
  br i1 %done_t, label %finish, label %trim_one
trim_one:
  %tsl = getelementptr ptr, ptr %tmp, i64 %j
  %tp = load ptr, ptr %tsl, align 8
  %rem = urem i64 %j, 127
  %is_keep = icmp ult i64 %rem, 5
  br i1 %is_keep, label %do_keep, label %do_local_free
do_keep:
  %kidx = add i64 %keep_base, %k
  %ksl = getelementptr ptr, ptr %keep, i64 %kidx
  store ptr %tp, ptr %ksl, align 8
  %k1 = add i64 %k, 1
  br label %trim_next
do_local_free:
  call void @lml_free(ptr %tp)
  br label %trim_next
trim_next:
  %k_next = phi i64 [ %k1, %do_keep ], [ %k, %do_local_free ]
  %j1 = add i64 %j, 1
  br label %trim_loop

finish:
  call void @lml_free(ptr %tmp)
  ret void
}

define internal void @test_alloc_low_used_reclaim() nounwind {
entry:
  %th = alloca [4 x %struct.LmlThread], align 8
  %args = alloca [4 x %struct.AllocPcArg], align 8
  %errs = alloca i32, align 4
  store atomic i32 0, ptr %errs release, align 4
  ; 4 threads * 200 kept pointers = 800 * 8 = 6400 B (fault before baseline RSS).
  %keep = call ptr @lml_alloc(i64 6400)
  %k_nn = icmp ne ptr %keep, null
  br i1 %k_nn, label %prep, label %fail
prep:
  %fm = call ptr @memset(ptr %keep, i32 0, i64 6400)
  %rss0 = call i64 @test_linux_read_rss_pages()
  br label %sp_loop
sp_loop:
  %i = phi i64 [ 0, %prep ], [ %i1, %sp_loop ]
  %ok_sp = phi i1 [ true, %prep ], [ %ok_sp1, %sp_loop ]
  %ap = getelementptr [4 x %struct.AllocPcArg], ptr %args, i64 0, i64 %i
  %a0 = getelementptr %struct.AllocPcArg, ptr %ap, i64 0, i32 0
  %a1 = getelementptr %struct.AllocPcArg, ptr %ap, i64 0, i32 1
  %a2 = getelementptr %struct.AllocPcArg, ptr %ap, i64 0, i32 2
  %i32 = trunc i64 %i to i32
  store i32 %i32, ptr %a0, align 4
  store ptr %keep, ptr %a1, align 8
  store ptr %errs, ptr %a2, align 8
  %tp = getelementptr [4 x %struct.LmlThread], ptr %th, i64 0, i64 %i
  %rc = call i32 @lml_thread_spawn(ptr %tp, ptr @low_used_prod_worker, ptr %ap, i64 0)
  %rc_ok = icmp ne i32 %rc, 0
  %ok_sp1 = and i1 %ok_sp, %rc_ok
  %i1 = add i64 %i, 1
  %more = icmp ult i64 %i1, 4
  br i1 %more, label %sp_loop, label %jn_loop
jn_loop:
  %j = phi i64 [ 0, %sp_loop ], [ %j1, %jn_loop ]
  %tpj = getelementptr [4 x %struct.LmlThread], ptr %th, i64 0, i64 %j
  call void @lml_thread_join(ptr %tpj)
  %j1 = add i64 %j, 1
  %jmore = icmp ult i64 %j1, 4
  br i1 %jmore, label %jn_loop, label %snap_peak
snap_peak:
  %rss_peak = call i64 @test_linux_read_rss_pages()
  br label %free_rem
free_rem:
  %f = phi i64 [ 0, %snap_peak ], [ %f1, %free_rem ]
  %fsl = getelementptr ptr, ptr %keep, i64 %f
  %fp = load ptr, ptr %fsl, align 8
  call void @lml_free(ptr %fp)
  %f1 = add i64 %f, 1
  %fmore = icmp ult i64 %f1, 800
  br i1 %fmore, label %free_rem, label %snap_after
snap_after:
  %rss_after = call i64 @test_linux_read_rss_pages()
  call void @lml_free(ptr %keep)
  %ec = load atomic i32, ptr %errs acquire, align 4
  %no_err = icmp eq i32 %ec, 0
  %base_ok = and i1 %ok_sp1, %no_err
  %has_proc = icmp sgt i64 %rss0, 0
  br i1 %has_proc, label %chk_rss, label %fin_no_proc
chk_rss:
  %peak_d = sub i64 %rss_peak, %rss0
  %after_d = sub i64 %rss_after, %rss0
  %grew = icmp sgt i64 %peak_d, 64
  %after_le = icmp sle i64 %after_d, 0
  %after_4x = mul i64 %after_d, 4
  %reclaimed = icmp slt i64 %after_4x, %peak_d
  %low_after = or i1 %after_le, %reclaimed
  %rss_ok = and i1 %grew, %low_after
  %all = and i1 %base_ok, %rss_ok
  %res = zext i1 %all to i32
  call void @lml_test_record(ptr @t_alloc_low, i32 %res)
  ret void
fin_no_proc:
  %res_np = zext i1 %base_ok to i32
  call void @lml_test_record(ptr @t_alloc_low, i32 %res_np)
  ret void
fail:
  call void @lml_test_record(ptr @t_alloc_low, i32 0)
  ret void
}

; ============================================================================
; Regression: repeated stale-bias + concurrent remote-free contention + >16 full
; page rotation on 512B pages -> zero corruption and zero permanent stranding.
; ============================================================================

define internal void @bias_contend_prod(ptr %varg) nounwind {
entry:
  %tmp = alloca [600 x ptr], align 8
  %arr_pp = getelementptr %struct.BiasContendArg, ptr %varg, i64 0, i32 0
  %rdy_pp = getelementptr %struct.BiasContendArg, ptr %varg, i64 0, i32 1
  %err_pp = getelementptr %struct.BiasContendArg, ptr %varg, i64 0, i32 2
  %arr = load ptr, ptr %arr_pp, align 8
  %rdy = load ptr, ptr %rdy_pp, align 8
  %err_p = load ptr, ptr %err_pp, align 8
  ; Allocate 3072 blocks of 512B (~24 full pages -> pushes past full-list depth 16).
  br label %alloc_loop
alloc_loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %alloc_next ]
  %done_a = icmp uge i64 %i, 3072
  br i1 %done_a, label %signal_cons, label %alloc_one
alloc_one:
  %p = call ptr @lml_alloc(i64 512)
  %sl = getelementptr ptr, ptr %arr, i64 %i
  store ptr %p, ptr %sl, align 8
  %nn = icmp ne ptr %p, null
  br i1 %nn, label %stamp, label %oom
oom:
  %eo = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %alloc_next
stamp:
  %t8 = trunc i64 %i to i8
  %tag = xor i8 %t8, 85
  store i8 %tag, ptr %p, align 1
  %p511 = getelementptr i8, ptr %p, i64 511
  store i8 %tag, ptr %p511, align 1
  br label %alloc_next
alloc_next:
  %i1 = add i64 %i, 1
  br label %alloc_loop

signal_cons:
  store atomic i32 1, ptr %rdy release, align 4
  call void @lml_futex_wake(ptr %rdy, i32 1)
  ; Concurrently with consumer freeing odd indices remotely, free first half of even indices
  ; locally (seeding bias on low-used pages), then allocate 600 fresh blocks (creating stale
  ; bias + exercising sweep_full rotation), then free them and the remaining even indices.
  br label %free_even_1
free_even_1:
  %e1 = phi i64 [ 0, %signal_cons ], [ %e1_n, %fe1_next ]
  %done_e1 = icmp uge i64 %e1, 1536
  br i1 %done_e1, label %grow_stale, label %fe1_one
fe1_one:
  %esl1 = getelementptr ptr, ptr %arr, i64 %e1
  %ep1 = load ptr, ptr %esl1, align 8
  %enn1 = icmp ne ptr %ep1, null
  br i1 %enn1, label %fe1_chk, label %fe1_next
fe1_chk:
  %et1 = trunc i64 %e1 to i8
  %ex1 = xor i8 %et1, 85
  %eb10 = load i8, ptr %ep1, align 1
  %ep1t = getelementptr i8, ptr %ep1, i64 511
  %eb11 = load i8, ptr %ep1t, align 1
  %ok10 = icmp eq i8 %eb10, %ex1
  %ok11 = icmp eq i8 %eb11, %ex1
  %ok1 = and i1 %ok10, %ok11
  br i1 %ok1, label %fe1_free, label %fe1_bad
fe1_bad:
  %ee1 = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %fe1_free
fe1_free:
  call void @lml_free(ptr %ep1)
  br label %fe1_next
fe1_next:
  %e1_n = add i64 %e1, 2
  br label %free_even_1

grow_stale:
  %g = phi i64 [ 0, %free_even_1 ], [ %g1, %gs_next ]
  %done_g = icmp uge i64 %g, 600
  br i1 %done_g, label %free_stale, label %gs_one
gs_one:
  %gp = call ptr @lml_alloc(i64 512)
  %gsl = getelementptr [600 x ptr], ptr %tmp, i64 0, i64 %g
  store ptr %gp, ptr %gsl, align 8
  %gnn = icmp ne ptr %gp, null
  br i1 %gnn, label %gs_stamp, label %gs_oom
gs_oom:
  %eg = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %gs_next
gs_stamp:
  %gt = trunc i64 %g to i8
  store i8 %gt, ptr %gp, align 1
  br label %gs_next
gs_next:
  %g1 = add i64 %g, 1
  br label %grow_stale

free_stale:
  %fs = phi i64 [ 0, %grow_stale ], [ %fs1, %fs_next ]
  %done_fs = icmp uge i64 %fs, 600
  br i1 %done_fs, label %free_even_2, label %fs_one
fs_one:
  %fsl = getelementptr [600 x ptr], ptr %tmp, i64 0, i64 %fs
  %fp = load ptr, ptr %fsl, align 8
  call void @lml_free(ptr %fp)
  br label %fs_next
fs_next:
  %fs1 = add i64 %fs, 1
  br label %free_stale

free_even_2:
  %e2 = phi i64 [ 1536, %free_stale ], [ %e2_n, %fe2_next ]
  %done_e2 = icmp uge i64 %e2, 3072
  br i1 %done_e2, label %ret_p, label %fe2_one
fe2_one:
  %esl2 = getelementptr ptr, ptr %arr, i64 %e2
  %ep2 = load ptr, ptr %esl2, align 8
  %enn2 = icmp ne ptr %ep2, null
  br i1 %enn2, label %fe2_chk, label %fe2_next
fe2_chk:
  %et2 = trunc i64 %e2 to i8
  %ex2 = xor i8 %et2, 85
  %eb20 = load i8, ptr %ep2, align 1
  %ep2t = getelementptr i8, ptr %ep2, i64 511
  %eb21 = load i8, ptr %ep2t, align 1
  %ok20 = icmp eq i8 %eb20, %ex2
  %ok21 = icmp eq i8 %eb21, %ex2
  %ok2 = and i1 %ok20, %ok21
  br i1 %ok2, label %fe2_free, label %fe2_bad
fe2_bad:
  %ee2 = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %fe2_free
fe2_free:
  call void @lml_free(ptr %ep2)
  br label %fe2_next
fe2_next:
  %e2_n = add i64 %e2, 2
  br label %free_even_2

ret_p:
  ret void
}

define internal void @bias_contend_cons(ptr %varg) nounwind {
entry:
  %arr_pp = getelementptr %struct.BiasContendArg, ptr %varg, i64 0, i32 0
  %rdy_pp = getelementptr %struct.BiasContendArg, ptr %varg, i64 0, i32 1
  %err_pp = getelementptr %struct.BiasContendArg, ptr %varg, i64 0, i32 2
  %arr = load ptr, ptr %arr_pp, align 8
  %rdy = load ptr, ptr %rdy_pp, align 8
  %err_p = load ptr, ptr %err_pp, align 8
  br label %wait_ready
wait_ready:
  %rv = load atomic i32, ptr %rdy acquire, align 4
  %go = icmp ne i32 %rv, 0
  br i1 %go, label %free_odd, label %do_wait
do_wait:
  call void @lml_futex_wait(ptr %rdy, i32 0)
  br label %wait_ready

free_odd:
  %o = phi i64 [ 1, %wait_ready ], [ %o_n, %fo_next ]
  %done_o = icmp uge i64 %o, 3072
  br i1 %done_o, label %ret_c, label %fo_one
fo_one:
  %osl = getelementptr ptr, ptr %arr, i64 %o
  %op = load ptr, ptr %osl, align 8
  %onn = icmp ne ptr %op, null
  br i1 %onn, label %fo_chk, label %fo_next
fo_chk:
  %ot = trunc i64 %o to i8
  %ox = xor i8 %ot, 85
  %ob0 = load i8, ptr %op, align 1
  %opt = getelementptr i8, ptr %op, i64 511
  %ob1 = load i8, ptr %opt, align 1
  %ok0 = icmp eq i8 %ob0, %ox
  %ok1 = icmp eq i8 %ob1, %ox
  %ok = and i1 %ok0, %ok1
  br i1 %ok, label %fo_free, label %fo_bad
fo_bad:
  %eo = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %fo_free
fo_free:
  call void @lml_free(ptr %op)
  br label %fo_next
fo_next:
  %o_n = add i64 %o, 2
  br label %free_odd

ret_c:
  ret void
}

define internal void @test_alloc_bias_contention() nounwind {
entry:
  %th_p = alloca %struct.LmlThread, align 8
  %th_c = alloca %struct.LmlThread, align 8
  %arg = alloca %struct.BiasContendArg, align 8
  %rdy = alloca i32, align 4
  %errs = alloca i32, align 4
  store atomic i32 0, ptr %errs release, align 4
  ; 3072 * 8 = 24576 B pointer array (fault before baseline RSS).
  %arr = call ptr @lml_alloc(i64 24576)
  %a_nn = icmp ne ptr %arr, null
  br i1 %a_nn, label %prep, label %fail
prep:
  %fm = call ptr @memset(ptr %arr, i32 0, i64 24576)
  %a0 = getelementptr %struct.BiasContendArg, ptr %arg, i64 0, i32 0
  %a1 = getelementptr %struct.BiasContendArg, ptr %arg, i64 0, i32 1
  %a2 = getelementptr %struct.BiasContendArg, ptr %arg, i64 0, i32 2
  store ptr %arr, ptr %a0, align 8
  store ptr %rdy, ptr %a1, align 8
  store ptr %errs, ptr %a2, align 8
  %rss0 = call i64 @test_linux_read_rss_pages()
  br label %round_loop

round_loop:
  %r = phi i32 [ 0, %prep ], [ %r1, %round_next ]
  %ok_r = phi i1 [ true, %prep ], [ %ok_r1, %round_next ]
  %done_r = icmp uge i32 %r, 6
  br i1 %done_r, label %done_rounds, label %run_round
run_round:
  store atomic i32 0, ptr %rdy release, align 4
  %rc_c = call i32 @lml_thread_spawn(ptr %th_c, ptr @bias_contend_cons, ptr %arg, i64 0)
  %rc_p = call i32 @lml_thread_spawn(ptr %th_p, ptr @bias_contend_prod, ptr %arg, i64 0)
  %c_ok = icmp ne i32 %rc_c, 0
  %p_ok = icmp ne i32 %rc_p, 0
  %both_sp = and i1 %c_ok, %p_ok
  br i1 %both_sp, label %join_both, label %abort_round
join_both:
  call void @lml_thread_join(ptr %th_p)
  call void @lml_thread_join(ptr %th_c)
  br label %round_next
abort_round:
  br i1 %p_ok, label %jn_p_only, label %chk_c_only
jn_p_only:
  call void @lml_thread_join(ptr %th_p)
  br label %chk_c_only
chk_c_only:
  br i1 %c_ok, label %wake_c_only, label %round_next
wake_c_only:
  store atomic i32 1, ptr %rdy release, align 4
  call void @lml_futex_wake(ptr %rdy, i32 1)
  call void @lml_thread_join(ptr %th_c)
  br label %round_next
round_next:
  %step_ok = phi i1 [ true, %join_both ], [ false, %chk_c_only ], [ false, %wake_c_only ]
  %ok_r1 = and i1 %ok_r, %step_ok
  %r1 = add i32 %r, 1
  br label %round_loop

done_rounds:
  %rss_after = call i64 @test_linux_read_rss_pages()
  call void @lml_free(ptr %arr)
  %ec = load atomic i32, ptr %errs acquire, align 4
  %no_err = icmp eq i32 %ec, 0
  %base_ok = and i1 %ok_r, %no_err
  %has_proc = icmp sgt i64 %rss0, 0
  br i1 %has_proc, label %chk_rss, label %fin_no_proc
chk_rss:
  ; 6 rounds allocate ~9.4 MiB total; zero permanent stranding means steady-state
  ; delta stays small (at most a handful of warm sole pages across shards).
  %after_d = sub i64 %rss_after, %rss0
  %bounded = icmp sle i64 %after_d, 384
  %all = and i1 %base_ok, %bounded
  %res = zext i1 %all to i32
  call void @lml_test_record(ptr @t_alloc_bias, i32 %res)
  ret void
fin_no_proc:
  %res_np = zext i1 %base_ok to i32
  call void @lml_test_record(ptr @t_alloc_bias, i32 %res_np)
  ret void
fail:
  call void @lml_test_record(ptr @t_alloc_bias, i32 0)
  ret void
}

; ============================================================================
; Regression: small-cap bins (bin 23 = 4096B cap=15, bin 27 = 8192B cap=7)
; bias seeding capped to min(32, cap) + O(1) full_tail rotation past depth 16.
; ============================================================================

; Producer allocates 24 full pages of 8192B (24*7 = 168 blocks, bin 27 cap=7)
; and 24 full pages of 4096B (24*15 = 360 blocks, bin 23 cap=15, >16 full pages).
; For bin 27: trims 3 blocks/page locally (used=4 < 7 -> seeds bias=7-4=3) and
; hands 96 surviving pointers to main for remote reclamation.
; For bin 23: triggers >16 full-list O(1) tail rotations by allocating 4 more pages,
; revives deep full pages, verifies tags, and frees all cleanly.
define internal void @small_cap_prod_worker(ptr %varg) nounwind {
entry:
  %keep_pp = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 1
  %err_pp = getelementptr %struct.AllocPcArg, ptr %varg, i64 0, i32 2
  %keep = load ptr, ptr %keep_pp, align 8
  %err_p = load ptr, ptr %err_pp, align 8
  %arr8k = alloca [168 x ptr], align 8
  %arr4k = alloca [420 x ptr], align 8
  ; Part 1: 168 blocks of 8192B (24 full pages, cap=7)
  br label %a8_loop
a8_loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %a8_next ]
  %done8 = icmp uge i64 %i, 168
  br i1 %done8, label %t8_loop, label %a8_one
a8_one:
  %p8 = call ptr @lml_alloc(i64 8192)
  %sl8 = getelementptr [168 x ptr], ptr %arr8k, i64 0, i64 %i
  store ptr %p8, ptr %sl8, align 8
  %nn8 = icmp ne ptr %p8, null
  br i1 %nn8, label %a8_stamp, label %a8_oom
a8_oom:
  %e8 = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %a8_next
a8_stamp:
  %tg8 = trunc i64 %i to i8
  %t8 = xor i8 %tg8, 51
  store i8 %t8, ptr %p8, align 1
  %p8e = getelementptr i8, ptr %p8, i64 8191
  store i8 %t8, ptr %p8e, align 1
  br label %a8_next
a8_next:
  %i1 = add i64 %i, 1
  br label %a8_loop

t8_loop:
  %j = phi i64 [ 0, %a8_loop ], [ %j1, %t8_next ]
  %k = phi i64 [ 0, %a8_loop ], [ %k_next, %t8_next ]
  %done_t8 = icmp uge i64 %j, 168
  br i1 %done_t8, label %a4_loop, label %t8_one
t8_one:
  %tsl8 = getelementptr [168 x ptr], ptr %arr8k, i64 0, i64 %j
  %tp8 = load ptr, ptr %tsl8, align 8
  %rem8 = urem i64 %j, 7
  %keep8 = icmp ult i64 %rem8, 4
  br i1 %keep8, label %t8_keep, label %t8_free
t8_keep:
  %ksl8 = getelementptr ptr, ptr %keep, i64 %k
  store ptr %tp8, ptr %ksl8, align 8
  %k1 = add i64 %k, 1
  br label %t8_next
t8_free:
  call void @lml_free(ptr %tp8)
  br label %t8_next
t8_next:
  %k_next = phi i64 [ %k1, %t8_keep ], [ %k, %t8_free ]
  %j1 = add i64 %j, 1
  br label %t8_loop

  ; Part 2: 420 blocks of 4096B (28 full pages -> 12+ rotations of >16 full list)
a4_loop:
  %m = phi i64 [ 0, %t8_loop ], [ %m1, %a4_next ]
  %done4 = icmp uge i64 %m, 420
  br i1 %done4, label %f4_loop, label %a4_one
a4_one:
  %p4 = call ptr @lml_alloc(i64 4096)
  %sl4 = getelementptr [420 x ptr], ptr %arr4k, i64 0, i64 %m
  store ptr %p4, ptr %sl4, align 8
  %nn4 = icmp ne ptr %p4, null
  br i1 %nn4, label %a4_stamp, label %a4_oom
a4_oom:
  %e4 = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %a4_next
a4_stamp:
  %tg4 = trunc i64 %m to i8
  %t4 = xor i8 %tg4, -86
  store i8 %t4, ptr %p4, align 1
  %p4e = getelementptr i8, ptr %p4, i64 4095
  store i8 %t4, ptr %p4e, align 1
  br label %a4_next
a4_next:
  %m1 = add i64 %m, 1
  br label %a4_loop

  ; Free all 420 4096B blocks in reverse order (unlinking tail, middle, and head of full[23])
f4_loop:
  %r = phi i64 [ 420, %a4_loop ], [ %r_dec, %f4_next ]
  %done_f4 = icmp eq i64 %r, 0
  br i1 %done_f4, label %ret_w, label %f4_one
f4_one:
  %r_dec = sub i64 %r, 1
  %fsl4 = getelementptr [420 x ptr], ptr %arr4k, i64 0, i64 %r_dec
  %fp4 = load ptr, ptr %fsl4, align 8
  %fnn4 = icmp ne ptr %fp4, null
  br i1 %fnn4, label %f4_chk, label %f4_next
f4_chk:
  %ftg4 = trunc i64 %r_dec to i8
  %fex4 = xor i8 %ftg4, -86
  %fb0 = load i8, ptr %fp4, align 1
  %fp4e = getelementptr i8, ptr %fp4, i64 4095
  %fb1 = load i8, ptr %fp4e, align 1
  %fok0 = icmp eq i8 %fb0, %fex4
  %fok1 = icmp eq i8 %fb1, %fex4
  %fok = and i1 %fok0, %fok1
  br i1 %fok, label %f4_free, label %f4_bad
f4_bad:
  %eb4 = atomicrmw add ptr %err_p, i32 1 seq_cst, align 4
  br label %f4_free
f4_free:
  call void @lml_free(ptr %fp4)
  br label %f4_next
f4_next:
  br label %f4_loop

ret_w:
  ret void
}

define internal void @test_alloc_small_cap_and_tail() nounwind {
entry:
  %th = alloca %struct.LmlThread, align 8
  %arg = alloca %struct.AllocPcArg, align 8
  %keep = alloca [96 x ptr], align 8
  %errs = alloca i32, align 4
  store atomic i32 0, ptr %errs release, align 4
  %z = call ptr @memset(ptr %keep, i32 0, i64 768)
  %a0 = getelementptr %struct.AllocPcArg, ptr %arg, i64 0, i32 0
  %a1 = getelementptr %struct.AllocPcArg, ptr %arg, i64 0, i32 1
  %a2 = getelementptr %struct.AllocPcArg, ptr %arg, i64 0, i32 2
  store i32 0, ptr %a0, align 4
  store ptr %keep, ptr %a1, align 8
  store ptr %errs, ptr %a2, align 8
  %rss0 = call i64 @test_linux_read_rss_pages()
  %rc = call i32 @lml_thread_spawn(ptr %th, ptr @small_cap_prod_worker, ptr %arg, i64 0)
  %sp_ok = icmp ne i32 %rc, 0
  br i1 %sp_ok, label %join_w, label %fail
join_w:
  call void @lml_thread_join(ptr %th)
  %rss_peak = call i64 @test_linux_read_rss_pages()
  ; Remotely free all 96 kept 8192B blocks (4 per page across 24 pages).
  br label %rem_loop
rem_loop:
  %f = phi i64 [ 0, %join_w ], [ %f1, %rem_next ]
  %done_f = icmp uge i64 %f, 96
  br i1 %done_f, label %snap_after, label %rem_one
rem_one:
  %fsl = getelementptr [96 x ptr], ptr %keep, i64 0, i64 %f
  %fp = load ptr, ptr %fsl, align 8
  %fnn = icmp ne ptr %fp, null
  br i1 %fnn, label %rem_free, label %rem_next
rem_free:
  call void @lml_free(ptr %fp)
  br label %rem_next
rem_next:
  %f1 = add i64 %f, 1
  br label %rem_loop
snap_after:
  %rss_after = call i64 @test_linux_read_rss_pages()
  %ec = load atomic i32, ptr %errs acquire, align 4
  %no_err = icmp eq i32 %ec, 0
  %has_proc = icmp sgt i64 %rss0, 0
  br i1 %has_proc, label %chk_rss, label %fin_no_proc
chk_rss:
  %peak_d = sub i64 %rss_peak, %rss0
  %after_d = sub i64 %rss_after, %rss0
  %grew = icmp sgt i64 %peak_d, 32
  %after_le = icmp sle i64 %after_d, 32
  %after_2x = mul i64 %after_d, 2
  %reclaimed = icmp slt i64 %after_2x, %peak_d
  %low_after = or i1 %after_le, %reclaimed
  %rss_ok = and i1 %grew, %low_after
  %all = and i1 %no_err, %rss_ok
  %res = zext i1 %all to i32
  call void @lml_test_record(ptr @t_alloc_small_cap, i32 %res)
  ret void
fin_no_proc:
  %res_np = zext i1 %no_err to i32
  call void @lml_test_record(ptr @t_alloc_small_cap, i32 %res_np)
  ret void
fail:
  call void @lml_test_record(ptr @t_alloc_small_cap, i32 0)
  ret void
}

define hidden void @test_linux_alloc_mt() nounwind {
entry:
  call void @test_alloc_mt_stress()
  call void @test_alloc_xthread_reclaim()
  call void @test_alloc_low_used_reclaim()
  call void @test_alloc_bias_contention()
  call void @test_alloc_small_cap_and_tail()
  ret void
}
