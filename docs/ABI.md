# lml Standard Library ABI & Coding Conventions

This document defines the binary interface, struct layouts, target-aware manifest schema, and LLVM IR authoring rules shared across `lml-pkg/lml-std` packages and projects built with `lml-pkg/lml`.

## Targets & Linking Contract

Portable `.ll` modules omit hardcoded `target datalayout` and `target triple` headers; `lml` passes `-target <triple> -Wno-override-module` to `clang` for the active build target:

| Target | Triple | Linker | Runtime Contract | Zero-CRT Check |
|---|---|---|---|---|
| `windows-x64` | `x86_64-pc-windows-msvc` | `lld-link /MACHINE:X64 /NODEFAULTLIB` | Win32 system DLLs only (`KERNEL32.dll` minimum) | `llvm-readobj --coff-imports` rejects `ucrt*`, `vcruntime*`, `msvcrt*`, `api-ms-win-crt*` |
| `windows-arm64` | `aarch64-pc-windows-msvc` | `lld-link /MACHINE:ARM64 /NODEFAULTLIB` | Win32 system DLLs only (`KERNEL32.dll` minimum) | `llvm-readobj --coff-imports` rejects `ucrt*`, `vcruntime*`, `msvcrt*`, `api-ms-win-crt*` |
| `linux-x64` | `x86_64-unknown-linux-gnu` | `ld.lld -static` | Direct Linux kernel `syscall` (zero libc, zero dynamic loader) | `llvm-readobj --needed-libs` rejects `libc.`, `libstdc++`, `libgcc`, `ld-linux` |
| `linux-arm64` | `aarch64-unknown-linux-gnu` | `ld.lld -static` | Direct Linux kernel `svc #0` (zero libc, zero dynamic loader) | `llvm-readobj --needed-libs` rejects `libc.`, `libstdc++`, `libgcc`, `ld-linux` |
| `macos-arm64` | `arm64-apple-macos11` | `clang -nostdlib -lSystem` | `/usr/lib/libSystem.B.dylib` only (zero `libc++`) | `otool -L` rejects `libc++`, `libstdc++`, `libgcc`, `/opt/homebrew`, `/usr/local` |
| `macos-x64` | `x86_64-apple-macos11` | `clang -nostdlib -lSystem` | `/usr/lib/libSystem.B.dylib` only (zero `libc++`) | `otool -L` rejects `libc++`, `libstdc++`, `libgcc`, `/opt/homebrew`, `/usr/local` |

- **Runtime intrinsics**: `lml/core` provides `no-builtins` `@memset`, `@memcpy`, `@memmove` kept alive via `@llvm.compiler.used`, plus per-OS/arch backends:
  - Windows: `core_win.ll` (`@_fltused`, `Heap*`, `WriteFile`, `LCMapStringW`) + `core_win_x64.ll` / `core_win_arm64.ll` (arch-specific `__chkstk` stack probe).
  - Linux: `core_linux.ll` (thread-safe slab + `mmap` heap, startup `argc`/`argv`/`envp`) + `core_linux_x64.ll` / `core_linux_arm64.ll` (unified `@lml_sys1..6`).
  - macOS: `core_macos.ll` (`libSystem.B.dylib` `calloc`/`realloc`/`free`, `write`, `_exit`) + `core_macos_arm64.ll` / `core_macos_x64.ll`.
- **Allocator contract**: `@lml_alloc_zero` always returns zero-initialized memory; `@lml_realloc` preserves existing bytes up to `min(old, new)` and leaves newly grown bytes uninitialized across Windows, Linux, and macOS.
- **No `powf` / `sinf` / `floorf`**: Use `lml/core` CRT-free math helpers (`@lml_floor_i32`, `@lml_ceil_i32`, `@lml_round_i32`, `@lml_fclamp`, etc.) and hardware-lowered LLVM intrinsics (`@llvm.sqrt.f32`, `@llvm.fabs.f32`).

## LLVM 20+ Compatibility Rules (Checked by `lml lint`)

1. **Exact `float` literals**: Every `float` constant must be either an exact dyadic decimal (`0.0`, `1.0`, `5.000000e-01`, `1.250000e+00`, integers) or an exact IEEE-754 hex double literal (`0x...`) whose lower 29 bits are zero.
2. **Entry-block `alloca` only**: All `alloca` instructions must appear in the function's `entry:` basic block.

## Shared Struct Layouts (LP64 / LLP64 — identical across all 6 targets)

| Package | Type | Definition | Size |
|---|---|---|---|
| `lml/core` | `%struct.LmlByteBuf` | `{ ptr, i32, i32 }` (`data`, `len`, `cap`) | 16 B |
| `lml/json` | `%struct.LmlJsonCursor` | `{ ptr, i32, i32 }` (`data`, `len`, `pos`) | 16 B |
| `lml/gfx`, `lml/win`, `lml/tray` | `%struct.LmlRect` | `{ i32, i32, i32, i32 }` (`left`, `top`, `right`, `bottom`) | 16 B |
| `lml/win` | `%struct.LmlPoint` | `{ i32, i32 }` (`x`, `y`) | 8 B |
| `lml/win` | `%struct.LmlWorkArea` | `{ i32, i32, i32, i32, float, i32 }` (`l,t,r,b,scale,valid`) | 24 B |
| `lml/gfx` | `%struct.LmlCanvas` | `{ ptr, i32, i32, i32, i32, i32, i32, i32 }` (`pixels,w,h,stride,cl,ct,cr,cb`) | 40 B |
| `lml/gfx` | `%struct.LmlDib` | `{ ptr, ptr, ptr, ptr, i32, i32 }` (`dc,bmp,old,bits,w,h`) | 40 B |
| `lml/gfx` | `%struct.LmlFontSpec` | `{ ptr, float, i32 }` (`family_w,dip_size,weight`) | 16 B |
| `lml/gfx` | `%struct.LmlFontSet` | `{ i32, [8 x ptr] }` (`dpi,hfonts[8]`) | 72 B |
| `lml/gfx` | `%struct.LmlFontCache` | `{ i32, i32, [4 x %struct.LmlFontSet] }` (`set_cnt,spec_cnt,sets[4]`) | 296 B |
| `lml/tray` | `%struct.LmlTray` | `{ ptr, i32, i32, i32, i32, ptr, [128 x i16] }` | 288 B |
| `lml/http` | `%struct.LmlHttpSession` | `{ ptr }` (atomic `HINTERNET`) | 8 B |
