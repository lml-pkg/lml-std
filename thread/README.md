# lml/thread

Zero-CRT / zero-libc OS threads, futex wait/wake, monotonic clock, CPU count, and lock-free `ParallelFor` / `ParallelFor2D` worker thread pool.

- **Spec**: `github:lml-pkg/lml-std@main#thread`
- **Platforms**: Linux (`x86_64`) — Windows, macOS, and Linux `aarch64` backends planned
- **Dependencies**: [`lml/core`](../core/README.md)

## Key Types & APIs

- **Thread handle** (`%struct.LmlThread = type { ptr, i64, i32, i32 }`, 24 bytes)
- **OS threads & sync**: `@lml_thread_spawn(ptr %out_thread, ptr %fn, ptr %arg, i64 %stack_bytes) -> i32`, `@lml_thread_join(ptr %handle)`, `@lml_thread_yield()`, `@lml_thread_num_cpus() -> i32`, `@lml_futex_wait(ptr %addr, i32 %expected)`, `@lml_futex_wake(ptr %addr, i32 %count)`
- **Monotonic clock & sleep**: `@lml_time_now_ns() -> i64`, `@lml_time_now_sec() -> double`, `@lml_time_sleep_ns(i64 %ns)`
- **Parallel thread pool**: `@lml_parallel_init(i32 %nthreads)`, `@lml_parallel_cleanup()`, `@lml_parallel_num_threads() -> i32`, `@lml_parallel_for(i64 %start, i64 %end, i64 %chunk, ptr %fn, ptr %ctx)`, `@lml_parallel_for_2d(i32 %x0, i32 %y0, i32 %x1, i32 %y1, ptr %fn, ptr %ctx)`

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.
