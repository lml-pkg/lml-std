; tests/test_macos.ll -- macOS allocator test + main entry.

declare void @lml_test_record(ptr, i32)
declare ptr @lml_alloc_zero(i64)
declare ptr @lml_realloc(ptr, i64)
declare void @lml_free(ptr)
declare void @lml_macos_save_startup(i32, ptr, ptr)
declare void @lml_exit(i32)
declare i32 @std_test_run()

@t_mac_mem = private unnamed_addr constant [23 x i8] c"macos/alloc_realloc_ok\00", align 1

declare void @test_thread_common()
declare i64 @lml_tcp_connect_ipv4(i32, i32, i32)
declare i32 @lml_tcp_send_all(i64, ptr, i64)

define dso_local void @test_std_platform_extra() nounwind {
entry:
  call void @macos_contract()
  call void @macos_tcp_flags()
  call void @test_thread_common()
  %p_sm = call ptr @lml_alloc_zero(i64 48)
  %sm_ok = icmp ne ptr %p_sm, null
  br i1 %sm_ok, label %grow1, label %fail
grow1:
  store i8 90, ptr %p_sm, align 1
  %p_lg = call ptr @lml_realloc(ptr %p_sm, i64 4096)
  %lg_ok = icmp ne ptr %p_lg, null
  br i1 %lg_ok, label %grow2, label %fail
grow2:
  %v1 = load i8, ptr %p_lg, align 1
  %p_xl = call ptr @lml_realloc(ptr %p_lg, i64 16384)
  %xl_ok = icmp ne ptr %p_xl, null
  br i1 %xl_ok, label %done, label %fail
done:
  %v2 = load i8, ptr %p_xl, align 1
  call void @lml_free(ptr %p_xl)
  %m1 = icmp eq i8 %v1, 90
  %m2 = icmp eq i8 %v2, 90
  %mok = and i1 %m1, %m2
  %moki = zext i1 %mok to i32
  call void @lml_test_record(ptr @t_mac_mem, i32 %moki)
  ret void
fail:
  call void @lml_test_record(ptr @t_mac_mem, i32 0)
  ret void
}

define dso_local i32 @main(i32 %argc, ptr %argv, ptr %envp) nounwind {
entry:
  call void @lml_macos_save_startup(i32 %argc, ptr %argv, ptr %envp)
  %rc = call i32 @std_test_run()
  call void @lml_exit(i32 %rc)
  unreachable
}

declare i32 @getpid()
declare i32 @mkdir(ptr, i16 zeroext)

define i64 @std_temp_seed() nounwind {
entry:
  %pid = call i32 @getpid()
  %seed = zext i32 %pid to i64
  ret i64 %seed
}

define i1 @std_mkdir_exclusive(ptr %path) nounwind {
entry:
  %rc = call i32 @mkdir(ptr %path, i16 zeroext 448)
  %ok = icmp eq i32 %rc, 0
  ret i1 %ok
}

declare ptr @lml_arch_macos_triple()
declare i32 @lml_macos_fstat(i32, ptr)
declare ptr @lml_macos_opendir(ptr)
declare ptr @lml_macos_readdir(ptr)
declare i32 @lml_macos_stat(ptr, ptr)
declare i32 @lml_os_argc()
declare ptr @lml_os_argv()
declare ptr @lml_os_envp()
declare i32 @lml_str_find(ptr, ptr)
@t_macos = private unnamed_addr constant [25 x i8] c"macos/platform contracts\00"
@suffix = private unnamed_addr constant [20 x i8] c"arm64-apple-macos11\00"
@dot = private unnamed_addr constant [2 x i8] c".\00"
declare i32 @closedir(ptr)
declare i32 @dirfd(ptr)

define internal void @macos_contract() nounwind {
entry:
  %st = alloca [256 x i8], align 16
  %triple = call ptr @lml_arch_macos_triple()
  %index = call i32 @lml_str_find(ptr %triple, ptr @suffix)
  %abi = icmp eq i32 %index, 0
  %count = call i32 @lml_os_argc()
  %args = call ptr @lml_os_argv()
  %env = call ptr @lml_os_envp()
  %started = icmp sgt i32 %count, 0
  %argv = icmp ne ptr %args, null
  %envp = icmp ne ptr %env, null
  %a = and i1 %started, %argv
  %b = and i1 %envp, %abi
  %bad_tcp = call i64 @lml_tcp_connect_ipv4(i32 0, i32 0, i32 1)
  %bad_send = call i32 @lml_tcp_send_all(i64 -1, ptr null, i64 -1)
  %t1 = icmp eq i64 %bad_tcp, -1
  %t2 = icmp eq i32 %bad_send, 0
  %tb = and i1 %t1, %t2
  %b2 = and i1 %b, %tb
  %startup = and i1 %a, %b2
  %rc = call i32 @lml_macos_stat(ptr @dot, ptr %st)
  %exists = icmp eq i32 %rc, 0
  %dir = call ptr @lml_macos_opendir(ptr @dot)
  %open = icmp ne ptr %dir, null
  br i1 %open, label %read, label %done
read:
  %fd = call i32 @dirfd(ptr %dir)
  %fs = call i32 @lml_macos_fstat(i32 %fd, ptr %st)
  %valid = icmp eq i32 %fs, 0
  %item = call ptr @lml_macos_readdir(ptr %dir)
  %found = icmp ne ptr %item, null
  %closed = call i32 @closedir(ptr %dir)
  %ok = and i1 %found, %valid
  %both = and i1 %exists, %ok
  %all = and i1 %startup, %both
  br label %done
done:
  %passed = phi i1 [ false, %entry ], [ %all, %read ]
  %result = zext i1 %passed to i32
  call void @lml_test_record(ptr @t_macos, i32 %result)
  ret void
}

; Use the host shell as a known executable, including under user-mode QEMU.
@command_sh = private constant [8 x i8] c"/bin/sh\00"

define hidden ptr @std_command_exe(ptr captures(none) %scratch) nounwind memory(none) {
entry:
  ret ptr @command_sh
}

@t_tcp_flags = private constant [27 x i8] c"macos/TCP descriptor flags\00"

declare i32 @fcntl(i32, i32, ...)
declare i32 @getsockopt(i32, i32, i32, ptr, ptr)
declare i64 @lml_tcp_listen_loopback(i32, ptr)
declare i64 @lml_tcp_close(i64)
declare hidden i64 @test_accept_peer(i64, i64)

define internal i1 @socket_flags(i64 %socket, i32 %expected) nounwind {
entry:
  %value = alloca i32, align 4
  %size = alloca i32, align 4
  %fd = trunc i64 %socket to i32
  %flags = call i32 (i32, i32, ...) @fcntl(i32 %fd, i32 1) ; F_GETFD
  %status = call i32 (i32, i32, ...) @fcntl(i32 %fd, i32 3) ; F_GETFL
  %both = or i32 %flags, %status
  %valid = icmp sge i32 %both, 0
  %bit = and i32 %flags, 1
  %cloexec = icmp ne i32 %bit, 0
  %nonblock = and i32 %status, 4
  %mode = icmp eq i32 %nonblock, %expected
  store i32 0, ptr %value, align 4
  store i32 4, ptr %size, align 4
  %rc = call i32 @getsockopt(i32 %fd, i32 65535, i32 4130, ptr %value, ptr %size)
  %got = icmp eq i32 %rc, 0
  %opt = load i32, ptr %value, align 4
  %enabled = icmp ne i32 %opt, 0
  %sigpipe = and i1 %got, %enabled
  %safe = and i1 %valid, %cloexec
  %usable = and i1 %mode, %sigpipe
  %ok = and i1 %safe, %usable
  ret i1 %ok
}

define internal void @macos_tcp_flags() nounwind {
entry:
  %port = alloca i32, align 4
  store i32 0, ptr %port, align 4
  %listener = call i64 @lml_tcp_listen_loopback(i32 0, ptr %port)
  %listening = icmp sge i64 %listener, 0
  br i1 %listening, label %connect, label %done
connect:
  %p = load i32, ptr %port, align 4
  %client = call i64 @lml_tcp_connect_ipv4(i32 16777343, i32 %p, i32 1)
  %connected = icmp sge i64 %client, 0
  br i1 %connected, label %accept, label %close_listener
accept:
  %peer = call i64 @test_accept_peer(i64 %listener, i64 1000000000)
  %accepted = icmp sge i64 %peer, 0
  br i1 %accepted, label %check, label %close_client
check:
  %a = call i1 @socket_flags(i64 %listener, i32 4)
  %b = call i1 @socket_flags(i64 %client, i32 0)
  %c = call i1 @socket_flags(i64 %peer, i32 4)
  %both = and i1 %a, %b
  %all = and i1 %both, %c
  call i64 @lml_tcp_close(i64 %peer)
  br label %close_client
close_client:
  %flags = phi i1 [ false, %accept ], [ %all, %check ]
  call i64 @lml_tcp_close(i64 %client)
  br label %close_listener
close_listener:
  %ok = phi i1 [ false, %connect ], [ %flags, %close_client ]
  call i64 @lml_tcp_close(i64 %listener)
  br label %done
done:
  %passed = phi i1 [ false, %entry ], [ %ok, %close_listener ]
  %result = zext i1 %passed to i32
  call void @lml_test_record(ptr @t_tcp_flags, i32 %result)
  ret void
}
