# lml Standard Library ABI & Coding Conventions

This document defines the binary interface, struct layouts, target-aware manifest schema, Linux syscall dispatch table, and LLVM IR authoring rules shared across `lml-pkg/lml-std` packages and projects built with `lml-pkg/lml`.

See [API calling contracts](API.md) for ownership, units, failure modes and examples for the renamed functions.

## Targets & Linking Contract

Portable `.ll` modules omit hardcoded `target datalayout` and `target triple` headers; `lml` passes `-target <triple> -Wno-override-module` to `clang` for the active build target:

| Target | Triple | Linker | Runtime Contract | Zero-CRT Check |
|---|---|---|---|---|
| `windows-x64` | `x86_64-pc-windows-msvc` | `lld-link /MACHINE:X64 /NODEFAULTLIB` | Win32 system DLLs only (`KERNEL32.dll` minimum) | `llvm-readobj --coff-imports` rejects `ucrt*`, `vcruntime*`, `msvcrt*`, `api-ms-win-crt*` |
| `windows-arm64` | `aarch64-pc-windows-msvc` | `lld-link /MACHINE:ARM64 /NODEFAULTLIB` | Win32 system DLLs only (`KERNEL32.dll` minimum) | `llvm-readobj --coff-imports` rejects `ucrt*`, `vcruntime*`, `msvcrt*`, `api-ms-win-crt*` |
| `linux-x64` | `x86_64-unknown-linux-gnu` | `ld.lld -static` (or dynamic `clang` when `allowCrt: true` / `libs` is used) | Direct Linux kernel `syscall` (zero libc, zero dynamic loader); `lml/http` links OpenSSL dynamically (`allowCrt: true`) | `llvm-readobj --needed-libs` rejects `libc.`, `libstdc++`, `libgcc`, `ld-linux` |
| `linux-arm64` | `aarch64-unknown-linux-gnu` | `ld.lld -static` (or dynamic `clang` when `allowCrt: true` / `libs` is used) | Direct Linux kernel `svc #0` (zero libc, zero dynamic loader); `lml/http` links OpenSSL dynamically (`allowCrt: true`) | `llvm-readobj --needed-libs` rejects `libc.`, `libstdc++`, `libgcc`, `ld-linux` |
| `macos-arm64` | `arm64-apple-macos11` | `clang -nostdlib -lSystem` | `/usr/lib/libSystem.B.dylib` only (zero `libc++`) | `otool -L` rejects `libc++`, `libstdc++`, `libgcc`, `/opt/homebrew`, `/usr/local` |

- **Runtime intrinsics**: `lml/core` provides `no-builtins` `@memset`, `@memcpy`, `@memmove` kept alive via `@llvm.compiler.used`, plus per-OS/arch backends:
  - Windows: `core_win.ll` (`@_fltused`, `Heap*`, partial-write-safe `WriteFile`, `LCMapStringW`) + `core_win_x64.ll` / `core_win_arm64.ll` (arch-specific `__chkstk` stack probe).
  - Linux: `core_linux.ll` (thread-safe TTAS+yield slab + `mmap` heap, startup `argc`/`argv`/`envp`) + `core_linux_x64.ll` / `core_linux_arm64.ll` (unified bounds-checked `@lml_linux_syscall{1..6}_by_id`, `@lml_sys_o_directory() -> i32`).
  - macOS: `core_macos.ll` (`libSystem.B.dylib` `calloc`/`realloc`/`free`, `write`, `_exit`) + `core_macos_arm64.ll` (`@lml_macos_stat` / `@lml_macos_fstat` / `@lml_macos_opendir` / `@lml_macos_readdir`).
- **Allocator contract**: `@lml_alloc_zero` always returns zero-initialized memory; `@lml_realloc` preserves existing bytes up to `min(old, new)` and leaves newly grown bytes uninitialized across Windows, Linux, and macOS.
- **No CRT `libm` dependency**: Use `lml/math` pure-IR IEEE-754 f64/f32 `libm` (`@lml_sin`, `@lml_cos`, `@lml_tan`, `@lml_exp`, `@lml_log`, `@lml_pow`, `@lml_cbrt`, `@lml_hypot`, `@lml_atan`, `@lml_erf`, `@lml_fmod`, `@lml_sinf`, `@lml_cosf`, `@lml_expf`, `@lml_logf`, binary16 half-float & sRGB helpers), `lml/core` helpers (`@lml_floor_f32_to_i32_saturating`, `@lml_ceil_f32_to_i32_saturating`, `@lml_round_f32_to_i32_saturating`, `@lml_fclamp`), and hardware-lowered LLVM intrinsics (`@llvm.sqrt.*`, `@llvm.fabs.*`).

## Packages Overview

| Package | Platforms | Runtime / Notes |
|---|---|---|
| `lml/core` | `windows`, `linux`, `macos` | Zero-CRT heap, arena, `LmlByteBuf`, fmt, hash, PCG32 RNG, UTF-8/UTF-16, syscalls |
| `lml/math` | `windows`, `linux`, `macos` | Pure-IR IEEE-754 f64/f32 `libm`, binary16 half-float, sRGB helpers |
| `lml/compress` | `windows`, `linux`, `macos` | CRC32 (`.rodata` table), Adler-32, RFC 1951 DEFLATE inflate/deflate, zlib, capped gzip |
| `lml/json` | `windows`, `linux`, `macos` | Streaming RFC 8259 JSON parser & escaper |
| `lml/cli` | `windows`, `linux`, `macos` | [Argv and option parsing](../cli/README.md), only `lml/core` required |
| `lml/collections` | `windows`, `linux`, `macos` | [Vectors, lists and string maps](../collections/README.md) |
| `lml/fs` | `windows`, `linux`, `macos` | Filesystem, exclusive creation and atomic replacement via a short sibling name, streaming FD I/O, env vars, standard dirs |
| `lml/process` | `windows`, `linux`, `macos` | [Commands](../process/README.md), child waits, bounded capture, timeouts and filters on all targets. Fork workers require Linux. |
| `lml/thread` | `windows`, `linux`, `macos` | [Threads, wait/wake, monotonic clock, CPU count and parallel loops](../thread/README.md) |
| `lml/net` | `windows`, `linux`, `macos` | [IPv4 endpoint parsing and TCP](../net/README.md) |
| `lml/http1` | `windows`, `linux`, `macos` | [HTTP/1 response framing and plaintext JSON POST](../http1/README.md) |
| `lml/http` | `windows`, `linux` | Thread-safe refcount-pinned HTTP/HTTPS client (`winhttp.lib` on Windows; dynamic OpenSSL 3 + POSIX sockets on Linux) |
| `lml/test` | `windows`, `linux`, `macos` | Console unit test harness |

## LLVM 23+ IR Rules (Checked by `opt -passes=verify` & `lml lint`)

`lml-std` targets **LLVM / Clang 23+** exclusively (no LLVM 18–22 backward compatibility):

1. **Exact `float` literals**: Use exact dyadic decimals or LLVM 23 native IEEE bit literals (`float f0x3F800000`, `double f0x3FF0000000000000`). Use signed specials for infinity/NaNs or native bits for exact payloads. Do not emit deprecated double-encoded `0x` literals.
2. **Entry-block `alloca` only**: All `alloca` instructions must appear in the function's `entry:` basic block.
3. **Modern LLVM 23 attributes & idioms**:
   - Every `define` must specify `nounwind`.
   - Use `poison` instead of `undef`, and avoid removed intrinsics (`@llvm.convert.{to,from}.fp16`).
   - Use `memory(none)`, `memory(read)`, `memory(argmem: write)`, and `memory(argmem: readwrite)` — never deprecated `readonly`, `readnone`, or `writeonly`.
   - Use `captures(none)` on strictly non-escaping, non-null-checked pointer parameters and `captures(address_is_null)` when only a null check affects behavior — never deprecated `nocapture`, and never `captures(none)` on pointers passed to `ptrtoint`, stored to memory/struct, or returned.
   - Use `ptrtoaddr` for pure non-escaping address arithmetic (alignment offsets, overlap checks, stack bounds); keep `ptrtoint` for Linux `@lml_linux_syscall*_by_id` kernel syscalls.

## Shared Struct Layouts (LP64 / LLP64 — identical across all 5 targets)

| Package | Type | Definition | Size |
|---|---|---|---|
| `lml/core` | `%struct.LmlByteBuf` | `{ ptr, i32, i32 }` (`data`, `len`, `cap`) | 16 B |
| `lml/collections` | `%struct.LmlStrList` | `{ ptr, i32, i32 }` (`data`, `len`, `cap` in entries) | 16 B |
| `lml/fs` | `%struct.LmlFileInfo` | `{ i32, i32, i64, i64 }` (`kind`, `mtime_ns`, `size`, `mtime_sec`) | 24 B |
| `lml/fs` | `%struct.LmlFileReader` | `{ i64, i32, i32, [4096 x i8] }` (`fd`, `position`, `length`, `buffer`) | 4112 B |
| `lml/process` | `%struct.LmlProcessResult` | `{ i32, i32, i32 }` (`exit_code`, `signal`, `os_error`) | 12 B |
| `lml/core` | `%struct.LmlArena` | `{ ptr, ptr, i64, i64 }` (`cur`, `free_list`, `block_size`, `total_alloc`) | 32 B |
| `lml/core` | `%struct.LmlRng` | `{ i64, i64 }` (`state`, `inc`) | 16 B |
| `lml/json` | `%struct.LmlJsonCursor` | `{ ptr, i32, i32 }` (`data`, `len`, `pos`) | 16 B |
| `lml/thread` | `%struct.LmlThread` | `{ ptr, i64, i32, i32 }` (`stack_base`, `stack_size`, `ctid_futex`, `ptid`) | 24 B |
| `lml/http` | `%struct.LmlHttpSession` | `{ ptr }` (refcount-pinned session wrapper on Windows & Linux) | 8 B |

## Core Bounded Slice Parsers (`lml/core`, `core/fmt.ll`)

For non-NUL-terminated binary slices `(ptr %s, i64 %len)`, use the bounded parsers:

```llvm
declare i32 @lml_parse_i64_slice(ptr %s, i64 %len, ptr %out_end, ptr %out_val)
declare i32 @lml_parse_f64_slice(ptr %s, i64 %len, ptr %out_end, ptr %out_val)
```

- Never reads at or past `%s + %len`; returns `0` if `%s == null` or `%len <= 0`.
- Skips leading ASCII whitespace (` `, `\t`, `\n`, `\r`) strictly within `[%s, %s + %len)`.
- `@lml_parse_i64` / `@lml_parse_i64_slice`: strict signed 64-bit overflow check (`INT64_MIN..INT64_MAX`, returns `0` on overflow).
- `@lml_parse_f64` / `@lml_parse_f64_slice`: preserves IEEE-754 subnormals down to `5e-324` (`0x0000000000000001`), and accepts case-insensitive `NaN`, `Inf`, and `Infinity` with optional `+`/`-` sign.

## Option tables and command lines (`lml/cli`)

```llvm
%struct.LmlCliOption = type { ptr, i32, i32 } ; literal spelling, positive ID, value mode
declare i32 @lml_cli_next_option(i32 %argc, ptr %argv, ptr %index, ptr %table, i32 %count, ptr %out_value)
declare i32 @lml_cli_quote_windows(i32 %argc, ptr %argv, ptr %out_buf)
declare i32 @lml_cli_split_windows(ptr %line, ptr %emit, ptr %ctx)
```

The option index is an `i32` cursor. Only a positive result advances it. The optional output borrows from `argv`. `emit` has signature `i32 (ptr ctx, ptr token)` and must copy a token before returning if it needs to keep it. See [lml/cli](../cli/README.md) for value modes and errors.

## Native path and file helpers (`lml/fs`)

```llvm
declare i32 @lml_fs_get_cwd(ptr %out, i32 %cap)
declare i32 @lml_path_resolve_lexical(ptr %base, ptr %rel, ptr %out, i32 %cap)
declare i32 @lml_path_is_absolute(ptr %path)
declare void @lml_path_normalize_separators_inplace(ptr %path)
declare void @lml_path_basename_into(ptr %path, ptr %out, i32 %cap)
declare void @lml_path_stem_into(ptr %path, ptr %out, i32 %cap)
declare i32 @lml_fs_is_file(ptr %path)
declare i64 @lml_fs_open_regular(ptr %path)
```

`get_cwd` returns a byte count, `resolve` a success flag, `open_regular` a caller-owned read descriptor or negative errno. Unlike the allocating, portable path helpers, native resolution uses host separators. See [limits and semantics](../fs/README.md#native-paths-and-regular-files).

## Cross-Platform Streaming File Descriptor API (`lml/fs`)

Available identically on Windows (`fs_win.ll`), Linux (`fs_linux.ll`), and macOS (`fs_macos.ll`):

```llvm
declare i64 @lml_fs_open(ptr %path, i32 %flags, i32 %mode)
declare i64 @lml_fs_read(i64 %fd, ptr %buf, i64 %len)
declare i64 @lml_fs_write(i64 %fd, ptr %buf, i64 %len)
declare i64 @lml_fs_seek(i64 %fd, i64 %offset, i32 %whence)
declare i32 @lml_fs_close(i64 %fd)
```

- `%flags`: strictly `0` (read-only), `1` (write/create/trunc), `2` (read-write/create), `3` (write/create/append); any other value returns `-22` (`-EINVAL`). Handles are opened non-inheritable (`O_CLOEXEC` on Linux/macOS, `bInheritHandle = FALSE` on Windows).
- `%whence`: strictly `0` (`SEEK_SET`), `1` (`SEEK_CUR`), `2` (`SEEK_END`); any other value returns `-22` (`-EINVAL`).
- Returns non-negative handle/fd or byte count on success, or negative `-errno` on failure. For a nonempty request, `@lml_fs_write` returns the bytes already written (`%off > 0`) if a subsequent write fails or makes no progress. Before any progress it returns negative errno on failure or `-5` (`-EIO`) on a zero-byte write.
- On all three platforms, `@lml_fs_list_dir` classifies entries without following symbolic links. It reports links and Windows reparse points with `is_dir = 0` even when the target is a directory.

See [metadata and checked transfers](../fs/README.md#metadata) for status codes, caller-owned descriptors and the behavior at a record boundary. The checked functions return `i32` status and can store a separate `i64` transfer count.

## Process execution (`lml/process`)

Use a counted `ptr` array of NUL-terminated arguments, including `argv[0]`. A successful `lml_process_spawn` returns an owned positive `i64` token. Pass the token exactly once to `lml_process_wait` or remove the consumed token returned by `lml_process_wait_any`. Synchronous `lml_process_run` also supports bounded output and a millisecond deadline. The [module guide](../process/README.md) describes results, stream modes, lifetime and cleanup.

## Linux Syscall Table (`lml/core`, Indices `0..34`)

`@lml_linux_syscall{1..6}_by_id(i32 %id, i64 ...)` bounds-checks `%id < 35` (unsigned) and returns `-38` (`-ENOSYS`) for out-of-range IDs. `@lml_sys_o_directory() -> i32` returns `65536` (`0200000`) on `x86_64` and `16384` (`040000`) on `aarch64` (`O_NOFOLLOW` is `O_DIRECTORY << 1` on both).

`@lml_linux_syscall5_by_id` and `@lml_linux_syscall6_by_id` reject `clone` (ID 6) with a nonzero child stack (second syscall argument), returning `-22` (`-EINVAL`). Use an architecture-specific trampoline to enter the child on a new stack.

| ID | Syscall | `x86_64` | `aarch64` | ID | Syscall | `x86_64` | `aarch64` |
|---:|---|---:|---:|---:|---|---:|---:|
| 0 | `read` | 0 | 63 | 15 | `unlinkat` | 263 | 35 |
| 1 | `write` | 1 | 64 | 16 | `dup3` | 292 | 24 |
| 2 | `close` | 3 | 57 | 17 | `pipe2` | 293 | 59 |
| 3 | `mmap` | 9 | 222 | 18 | `renameat2` | 316 | 276 |
| 4 | `munmap` | 11 | 215 | 19 | `statx` | 332 | 291 |
| 5 | `mremap` | 25 | 216 | 20 | `fchmod` | 91 | 52 |
| 6 | `clone` | 56 | 220 | 21 | `readlinkat` | 267 | 78 |
| 7 | `execve` | 59 | 221 | 22 | `geteuid` | 107 | 175 |
| 8 | `wait4` | 61 | 260 | 23 | `lseek` | 8 | 62 |
| 9 | `getcwd` | 79 | 17 | 24 | `mprotect` | 10 | 226 |
| 10 | `chdir` | 80 | 49 | 25 | `sched_yield` | 24 | 124 |
| 11 | `getdents64` | 217 | 61 | 26 | `futex` | 202 | 98 |
| 12 | `exit_group` | 231 | 94 | 27 | `sched_getaffinity` | 204 | 123 |
| 13 | `openat` | 257 | 56 | 28 | `clock_gettime` | 228 | 113 |
| 14 | `mkdirat` | 258 | 34 | 29 | `nanosleep` | 35 | 101 |

Additional IDs (x86_64 / AArch64): 30 `madvise` (28 / 233), 31 `socket`
(41 / 198), 32 `setsockopt` (54 / 208), 33 `connect` (42 / 203), 34 `sendto`
(44 / 206). IDs 0–29 are unchanged.

## Thread Pool Concurrency Contract (`lml/thread`)

- On Linux x86-64 and AArch64, `@lml_thread_spawn` invokes `clone(2)` directly without `CLONE_SETTLS`. Workers have no independent libc thread-local storage. Use only zero-libc code in spawned threads and worker callbacks. Avoid glibc and OpenSSL calls that depend on TLS, including `errno`, pthread state and thread-local allocation.
- `@lml_parallel_for` / `@lml_parallel_for_2d` use unsigned offset arithmetic (`total = (u64)end - (u64)start`) and `i64` 2D tile coordinates to prevent signed overflow near `INT64_MAX` / `INT32_MAX`.
- External calls to `@lml_parallel_init`, `@lml_parallel_cleanup`, `@lml_parallel_for` and `@lml_parallel_for_2d` serialize on the pool mutex. Cleanup waits for active work to finish before reclaiming workers. Only one external caller participates as ID 0 at a time.
- Within a callback, nested parallel calls execute inline and preserve the caller's ID (0 or worker ID 1 through N−1). Initialization and cleanup from callbacks are ignored, including on ID 0. Avoid waiting inside a callback for another external call that needs the pool mutex.

### Outward rounding (`lml/math`)

`%struct.LmlInterval = type { float, float }` (low, high), passed/returned by value.
`lml_interval_from_error(float, float)` constructs it. `lml_interval_{add,sub,mul}`
take two intervals and return one. The scalar functions
`lml_{add,sub,mul,div}_then_next_{up,down}` take two `float` operands and
return a `float`. Append `_f64` to these scalar and interval names for the
`double` versions using `%struct.LmlInterval64 = type { double, double }`.
See [math](../math/README.md) for edge cases.

`lml/core`: `ptr @lml_alloc_zero_with_hugepage_hint(i64)` returns `lml_free`-owned zeroed storage;
`void @lml_advise_hugepage(ptr, i64)` is optional advice only;
`i32 @lml_os_random_bytes(ptr, i64)` fills bytes from the OS CSPRNG (`getrandom`, `bcryptprimitives.dll!ProcessPrng`, `arc4random_buf`), returning `1` on success (`len == 0` succeeds immediately) and `0` on invalid arguments or OS failure.

The [IPv4 parser and TCP functions](../net/README.md) in `lml/net` support
Windows and Linux on x86-64 and Arm64, and macOS on Arm64. TCP uses Winsock
on Windows, direct syscalls on Linux and libSystem on macOS.
