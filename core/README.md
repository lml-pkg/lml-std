# lml/core

Cross-platform runtime primitives, memory allocators, growable byte buffer, math helpers, and ASCII/UTF-8/UTF-16 string utilities.

- **Spec**: `github:lml-pkg/lml-std@main#core`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`), macOS (`arm64`)

`lml_os_pid()` returns the current process ID as a 32-bit value. IDs can be reused after exit. Use an owned token from `lml/process` when waiting for a child.

## Platform Backends

- **Windows** (`core_win.ll`, `core_win_x64.ll` / `core_win_arm64.ll`): `ProcessHeap` allocators, `WriteFile` stdout/stderr, `ExitProcess`, `_fltused`, `__chkstk`. Links `kernel32.lib`.
- **Linux** (`core_linux.ll`, `core_linux_x64.ll` / `core_linux_arm64.ll`): zero-TLS mimalloc-inspired sharded 64 KiB page allocator (28 geometric 32B-aligned small bins up to 8 KiB, 32 stack-hashed futex shards, lock-free `xthread_free` remote frees with O(1) reclamation, eager `MADV_DONTNEED` purging, 4 per-bucket 16–128 KiB medium caches, direct `mmap`/`mremap` large path), direct `syscall`/`svc #0` wrappers (`@lml_linux_syscall{1..6}_by_id`), startup `argc`/`argv`/`envp`.
  - Intentional allocator tradeoffs: empty non-sole 64 KiB pages are eagerly purged with `MADV_DONTNEED` (retaining 1 warm empty page per active `(shard, bin)` to minimize steady-state RSS on bursty workloads at the cost of minor page faults when re-expanding); the global purged VA cache is capped at 64 slots (4 MiB VA, with excess pages returned via `munmap` to bound VMA count); the 4 medium buckets (16/32/64/128 KiB) cache at most 16/16/16/8 blocks (~2.75 MiB worst-case RSS) to avoid repeated `mmap`/`munmap` churn on transient medium buffers.
- **macOS** (`core_macos.ll`, `core_macos_arm64.ll`): `libSystem.B.dylib` `calloc`/`realloc`/`free`, `EINTR`-safe `write`, `_exit`, `@lml_macos_stat`, startup `argc`/`argv`/`envp`.

## Key Types & APIs

- **Memory & Arena**: `@memset`, `@memcpy`, `@memmove` (`no-builtins`), `@lml_alloc_zero` (zero-filled), `@lml_realloc` (newly grown bytes uninitialized across all OSes), `@lml_free`, `@lml_arena_init`, `@lml_arena_alloc`, `@lml_arena_alloc_zero`, `@lml_arena_reset`, `@lml_arena_free`
- **ByteBuf & Fmt** (`%struct.LmlByteBuf = { ptr, i32, i32 }`): `@lml_buf_init`, `@lml_buf_clear`, `@lml_buf_free`, `@lml_buf_reserve_additional`, `@lml_buf_push_u8`, `@lml_buf_push_bytes`, `@lml_buf_push_cstr`, `@lml_buf_push_u32_dec`, `@lml_buf_push_u64_hex16`, `@lml_parse_i64`, `@lml_parse_i64_slice`, `@lml_parse_f64`, `@lml_parse_f64_slice`, `@lml_parse_f32`, `@lml_fmt_u64`, `@lml_fmt_i64`, `@lml_fmt_f64`, `@lml_fmt_f64_general`, `@lml_fmt_f32`
- **Hash & RNG**: `@lml_murmur_hash64a`, `@lml_mix_bits`, `@lml_hash_u64`, `@lml_hash_f32`, `@lml_os_random_bytes` (OS CSPRNG: Linux `getrandom(2)`, Windows `bcryptprimitives.dll!ProcessPrng` via `LOAD_LIBRARY_SEARCH_SYSTEM32`, macOS `arc4random_buf`), `@lml_rng_init_default`, `@lml_rng_set_sequence`, `@lml_rng_uniform_u32`, `@lml_rng_uniform_u32_below`, `@lml_rng_uniform_f32`, `@lml_rng_uniform_f64`, `@lml_rng_advance`
- **Math**: `@lml_fmin`, `@lml_fmax`, `@lml_fclamp`, `@lml_iclamp`, `@lml_floor_f32_to_i32_saturating`, `@lml_ceil_f32_to_i32_saturating`, `@lml_round_f32_to_i32_saturating`, `@lml_pack_win32_point`
- **UTF-8 / ASCII strings**: `@lml_str_len`, `@lml_str_eq`, `@lml_str_eq_ascii_icase`, `@lml_str_cmp`, `@lml_str_cmp_ascii_icase`, `@lml_str_starts_with`, `@lml_str_ends_with`, `@lml_str_find`, `@lml_str_copy`, `@lml_str_append`, `@lml_str_trim_inplace`
- **UTF-16 strings & codec**: `@lml_wstr_*`, `@lml_wstr_lower_bmp_into`, `@lml_utf8_to_utf16_buf` / `_alloc`, `@lml_utf16_to_utf8_buf` / `_alloc`
- **Process / I/O**: `@lml_stdout_write`, `@lml_stderr_write`, `@lml_exit`, `@lml_arch_name`, `@lml_os_pid`, `@lml_os_random_bytes`

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.

## Numeric behavior

- Decimal parsers round directly to binary32 or binary64, with ties to even. The bounded parser accepts a non-NUL-terminated slice.
- Each `lml_fmt_*` call appends a complete number or leaves the buffer unchanged. The void API does not report allocation failure.
- `lml_fmt_f64` and `lml_fmt_f32` round ties away from zero and use scientific notation for magnitudes at least `2^64`. `lml_fmt_f32_fixed` always uses fixed notation and rounds ties to even. All three accept 0–12 fractional digits. `lml_fmt_f64_general` rounds ties to even at 1–15 significant digits, then chooses notation and trims fractional zeros. Precision below the range selects 6, and precision above it selects the maximum.
- `lml_fmin` and `lml_fmax` select the numeric operand when only one is NaN. For opposite signed zeros, the minimum is negative and the maximum positive. `lml_fclamp(v, lo, hi)` applies these rules as `min(max(v, lo), hi)`.
- `lml_rng_uniform_u32_below(rng,b)` draws uniformly from `[0,b)` for positive unsigned `b`. Bounds 0 and 1 return zero without consuming a draw.
- Uniform floats use the high 24 or 53 random bits on an evenly spaced grid in `[0, 1)`. This changes the floating-point sequence while preserving the PCG32 integer stream and draw counts.

## Strings and Linux syscalls

- `lml_str_find` and `lml_wstr_find_bmp_icase` use linear time and constant extra space. They switch from a direct scan to Two-Way search when many candidate prefixes match.
- String copies and appends support overlap and truncate valid UTF-8 and UTF-16 at character boundaries. Capacity includes the terminator. Append returns 0 for nonpositive capacity and returns the capacity unchanged if the destination has no terminator within it. Neither case writes to the destination.
- `lml_str_len` and `lml_wstr_len` return `-1` above `INT32_MAX` code units. For oversized NUL-terminated inputs, searches return `-1`, suffix tests return false, and UTF conversion returns `-1` for buffer calls or null for allocating calls. Allocating conversions also reject output longer than `INT32_MAX`.
- UTF-16 case-insensitive comparison and search share locale-independent single-unit BMP folding. Search offsets count original UTF-16 units. Lowercasing writes at most `cap` units without adding a terminator or splitting a surrogate pair. Multi-unit case expansions and supplementary case mappings are unsupported.
- On Linux, `lml_linux_syscall5_by_id` and `lml_linux_syscall6_by_id` return `-EINVAL` for `clone` (ID 6) with a nonzero child stack. Use an architecture-specific trampoline for that case. Fork-like calls with a zero child stack are passed through.

Use `lml_alloc_zero_with_hugepage_hint(i64 bytes)` for large buffers expected to be fully
populated. It has exactly the zero-initialization and `lml_free`/`lml_realloc`
contract of `lml_alloc_zero`. `lml_advise_hugepage(ptr, i64 bytes)` is a hint
for a valid private range, not an alignment or allocation guarantee. Linux
tries MADV_HUGEPAGE for at least 2 MiB. Null, small, Windows and macOS calls
are no-ops. Failure of the hint never fails the allocation.

## LLVM 23 memory libcalls

These are **bitcode definitions** of `memcpy`, `memmove` and `memset`, not
imports from a system C runtime. They satisfy both ordinary calls and calls
introduced late when the backend lowers a memory intrinsic. LLVM 23's
[LTO libfunc handling](https://github.com/llvm/llvm-project/pull/164916)
is automatic on supported paths. Keep both protections in `core.ll`:

- `@llvm.compiler.used` preserves definitions through compiler optimization.
  It is not a request to the linker to force-load an archive. In isolated
  full and local thin LTO probes with dynamic lengths on Linux/Windows x64
  and ARM64, removing it still linked all three primitives. Full LTO changed
  layout, not the leaf bodies. This does not establish the same guarantee for
  Mach-O or distributed ThinLTO. A platform-specific exception buys little.
- `"no-builtins"` on the primitives addresses a different risk: folding their
  bodies back into calls to the very operations they implement. Do not remove
  it based on a successful link.

`python3 tools/check-memory.py` (from the repository root) extracts the real
leaves and checks optimized x64 and ARM64 Linux code for calls and direct
recursive tail branches. This is a code-generation check, not an execution
claim for other CPUs. The portable `test_core_math.ll` also calls these leaves
through volatile function pointers: 258 lengths (0..257), disjoint copies,
non-byte fill values, and eight gaps in both directions for moves. It checks
returned pointers and every destination and guard byte against its original
index, without using another copy as the oracle.

### Fixed-size and SIMD review

At `3a4c1bc` the 61 direct/intrinsic copy, move and fill call sites in tracked
IR (including tests) included 7 literal-size copy intrinsics, 4 literal-size
fill intrinsics and 15 literal-size direct fills. No fixed move was replaced.
In temporary copies only, force the 11 intrinsic sites to `llvm.memcpy.inline`
/ `llvm.memset.inline`, retaining widths, operands and alignment. Compile each
of the five affected modules from stdin at `-x ir -O3 -march=x86-64-v3
-ffp-contract=off` with Clang 23.1.8 and compare `.text` via `llvm-objcopy`.
Four were identical. `compress/deflate.ll` grew from 23,134 to 24,302 bytes;
its fills include a 4,096-byte table. Total: 44,618 → 45,786 bytes. No
production change: fewer potential calls are not evidence of a speedup.

Inspection of the extracted `-O3` leaves showed XMM operations on generic
x86-64 and paired Q-register stores on AArch64. Do not hardcode wider ISA
requirements. The short move paths must load overlapping lanes before stores;
for larger moves the direction and preloaded edge matter. Direct ABI calls
return a pointer; the inline intrinsics return void. They are not drop-in
replacements, and no non-overlap assumption is made for `memmove`.

## Bounded bytes and exact decimal output

`lml_slice_eq` and `lml_slice_starts_with` take two pointer/length pairs and an `icase` flag. Embedded zero bytes count as data. A null slice is valid at length zero. The `_cstr` variants take a non-null terminated string for the second argument. A nonzero flag folds only ASCII letters. `lml_slice_index_byte` returns the first zero-based byte offset or -1.

`lml_utf8_validate(bytes, len, bad_offset)` checks the entire slice. It returns 1 and stores -1 on success. On failure it returns 0 and stores the byte offset of the first malformed sequence. The output pointer is optional. A literal U+FFFD is valid.

`lml_fmt_f64_roundtrip(buf, value)` appends a finite value with up to 17 significant decimal digits. Parsing with `lml_parse_f64_slice` recovers the original bits, including negative zero. It returns 1 on success and 0 for nonfinite input or allocation failure, preserving earlier output. It makes no shortest-string guarantee.
