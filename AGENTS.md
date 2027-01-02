# AGENTS.md — `lml-std` Project Rules

This repository holds the cross-platform Zero-CRT / zero-libc LLVM IR standard library (`lml/core`, `lml/math`, `lml/compress`, `lml/json`, `lml/fs`, `lml/thread`, `lml/http`, `lml/test`) for [`lml`](https://github.com/lml-pkg/lml).

## Toolchain & LLVM 23+ IR Target

- **Minimum toolchain**: **LLVM / Clang 23+** (CI pins LLVM 23.1.8 on Linux and 23.1.7 on Windows x64 (no official 23.1.8 x64 host archive); macOS uses Homebrew LLVM 23+). Do **not** maintain backward compatibility with LLVM 18–22.
- **No deprecated attributes or syntax**:
  - Never use `undef` — always use `poison`.
  - Never use deprecated `readonly`, `readnone`, `writeonly`, or `nocapture`.
  - Never use removed intrinsics such as `@llvm.convert.to.fp16` / `@llvm.convert.from.fp16`.
  - Use opaque `ptr` only; omit hardcoded `target datalayout` and `target triple` in portable `.ll` modules (`clang` receives `-target <triple> -Wno-override-module`).
- **Modern LLVM 23 attributes**:
  - Every `define` must include `nounwind` (directly or via an attribute group).
  - Apply `memory(none)`, `memory(read)`, `memory(argmem: write)`, or `memory(argmem: readwrite)` wherever strictly sound.
  - Apply `captures(none)` on pointer parameters **only** when neither the address, nullness, nor provenance escapes (never null-checked with observable outcome, never passed to `ptrtoint`, never stored to memory/struct, never returned, and never passed to a capturing callee).
  - Use `captures(address_is_null)` when a pointer parameter is checked against `null` (`icmp eq ptr %p, null`) and does not otherwise escape its address or provenance.
  - Use `ptrtoaddr` for pure non-escaping address arithmetic (alignment offsets, overlap checks, stack-range probes). Keep `ptrtoint` for Linux `@lml_sys*` kernel syscalls because the kernel dereferences/captures the pointer address.
- **Entry-block `alloca` & exact `float` literals**:
  - All `alloca` instructions must live in the function's `entry:` basic block.
  - Use exact dyadic decimals or LLVM 23 native IEEE bit literals (`float f0x3F800000`, `double f0x3FF0000000000000`). Use signed specials for infinity/NaNs or native bits for exact payloads. Do not emit deprecated double-encoded `0x` literals.

## Zero-CRT / Zero-Libc & ABI Stability

- **Windows** (`x86_64-pc-windows-msvc`, `aarch64-pc-windows-msvc`): `/NODEFAULTLIB`, Win32 system DLLs only (`kernel32.lib`, plus `winhttp.lib` for `lml/http`). Reject `ucrt*`, `vcruntime*`, `msvcrt*`, `api-ms-win-crt*`.
- **Linux** (`x86_64-unknown-linux-gnu`, `aarch64-unknown-linux-gnu`): static zero-libc ELF via `ld.lld -static -e _start` and direct syscalls (`NeededLibraries []`). Only `lml/http` links dynamically (`-lssl -lcrypto`, `allowCrt: true`).
- **macOS** (`arm64-apple-macos11`): `-nostdlib -lSystem`, `/usr/lib/libSystem.B.dylib` only (reject `libc++`, `libstdc++`, `libgcc`, `/opt/homebrew`, `/usr/local`).
- **No CRT `libm` calls**: Avoid `@llvm.sin`/`cos`/`exp`/`log`/`pow`/`floor`/`ceil` calls that lower to `libm`; use `lml/math` pure-IR implementations and hardware-lowered intrinsics (`@llvm.sqrt.*`, `@llvm.fabs.*`, `@llvm.fmuladd.*`, `@llvm.copysign.*`).
- **Public ABI compatibility**: Preserve all exported function signatures, parameter/return types, calling conventions, and struct layouts documented in [docs/ABI.md](docs/ABI.md) across `lml`, `lml-ext`, and downstream projects. Keep public signatures consistent across OS/arch backends.

## Intentional Design Invariants (Do Not Revert Without Approval)

- **`thread/thread_macos.ll` `lml_futex_wake` uses `pthread_cond_broadcast`**: macOS futex emulation maps wait addresses onto a 64-entry shared hash bucket table (`@g_mac_futex`). Because distinct wait addresses can collide in the same bucket, replacing `pthread_cond_broadcast` with `pthread_cond_signal` can wake the wrong address and cause lost wakeups/deadlocks.
- **`core/core_linux.ll` allocator eager purge & bounded cache tradeoffs**: eager `MADV_DONTNEED` on empty 64 KiB pages, a 64-slot purged VA cache (overflow `munmap`ped), and a bounded medium size-class cache (512 KiB per class) are intentional simplicity/RSS tradeoffs for Zero-CRT static binaries documented in `core/README.md` rather than unbounded retention pools.

## Verification Before Finishing

With LLVM 23 (`clang`, `opt`, `ld.lld`, `llvm-readobj`) on `PATH`:

1. Verify every `.ll` module with `opt -passes=verify -disable-output <file>` (0 warnings/errors).
2. Run `lml lint` across all package and test directories and `lml test` (when `lml` is available).
3. Cross-compile every `.ll` module with `clang -x ir -target <triple> -O0/-O2 -fno-stack-protector -Wno-override-module -c` across all applicable target triples (`x86_64`/`aarch64` Windows & Linux, `arm64` macOS) with 0 warnings/errors.
4. Build and run static Zero-CRT `test_std` (`-O0` and `-O2`, verifying `NeededLibraries []`) and dynamic `tests/test_netmath_regress.ll` (`-O0` and `-O2`).
