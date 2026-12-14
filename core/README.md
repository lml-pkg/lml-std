# lml/core

Cross-platform runtime primitives, memory allocators, growable byte buffer, math helpers, and ASCII/UTF-8/UTF-16 string utilities.

- **Spec**: `github:lml-pkg/lml-std@main#core`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`), macOS (`arm64`, `x86_64`)

## Platform Backends

- **Windows** (`core_win.ll`, `core_win_x64.ll` / `core_win_arm64.ll`): `ProcessHeap` allocators, `WriteFile` stdout/stderr, `ExitProcess`, `LCMapStringW`, `_fltused`, `__chkstk`. Links `kernel32.lib`.
- **Linux** (`core_linux.ll`, `core_linux_x64.ll` / `core_linux_arm64.ll`): lock-safe slab + `mmap` allocator, direct `syscall`/`svc #0` wrappers (`@lml_sys1..6`), startup `argc`/`argv`/`envp`.
- **macOS** (`core_macos.ll`, `core_macos_arm64.ll` / `core_macos_x64.ll`): `libSystem.B.dylib` `calloc`/`realloc`/`free`, `EINTR`-safe `write`, `_exit`, `@lml_macos_stat`, startup `argc`/`argv`/`envp`.

## Key Types & APIs

- **Memory & Arena**: `@memset`, `@memcpy`, `@memmove` (`no-builtins`), `@lml_alloc_zero` (zero-filled), `@lml_realloc` (newly grown bytes uninitialized across all OSes), `@lml_free`, `@lml_arena_init`, `@lml_arena_alloc`, `@lml_arena_alloc_zero`, `@lml_arena_reset`, `@lml_arena_free`
- **ByteBuf & Fmt** (`%struct.LmlByteBuf = { ptr, i32, i32 }`): `@lml_buf_init`, `@lml_buf_clear`, `@lml_buf_free`, `@lml_buf_reserve`, `@lml_buf_push_u8`, `@lml_buf_push_bytes`, `@lml_buf_push_cstr`, `@lml_buf_push_u32_dec`, `@lml_buf_push_u64_hex16`, `@lml_parse_i64`, `@lml_parse_i64_n`, `@lml_parse_f64`, `@lml_parse_f64_n`, `@lml_parse_f32`, `@lml_fmt_u64`, `@lml_fmt_i64`, `@lml_fmt_f64`, `@lml_fmt_f32`
- **Hash & RNG**: `@lml_murmur_hash64a`, `@lml_mix_bits`, `@lml_hash_u64`, `@lml_hash_f32`, `@lml_rng_init_default`, `@lml_rng_set_sequence`, `@lml_rng_uniform_u32`, `@lml_rng_uniform_u32_bound`, `@lml_rng_uniform_f32`, `@lml_rng_uniform_f64`, `@lml_rng_advance`
- **Math**: `@lml_fmin`, `@lml_fmax`, `@lml_fclamp`, `@lml_iclamp`, `@lml_floor_i32`, `@lml_ceil_i32`, `@lml_round_i32`, `@lml_pack_point`
- **UTF-8 / ASCII strings**: `@lml_str_len`, `@lml_str_eq`, `@lml_str_eq_icase`, `@lml_str_cmp`, `@lml_str_cmp_icase`, `@lml_str_starts_with`, `@lml_str_ends_with`, `@lml_str_find`, `@lml_str_copy`, `@lml_str_append`, `@lml_str_trim_inplace`
- **UTF-16 strings & codec**: `@lml_wstr_*`, `@lml_wstr_tolower_buf`, `@lml_utf8_to_utf16_buf` / `_alloc`, `@lml_utf16_to_utf8_buf` / `_alloc`
- **Process / I/O**: `@lml_stdout_write`, `@lml_stderr_write`, `@lml_exit`, `@lml_arch_name`

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.
