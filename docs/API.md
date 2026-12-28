# Standard library API: calling contracts

[Full module reference](api/README.md) — signatures, contracts, targets, source and test links.

This guide covers the renamed entry points. See [ABI and target tables](ABI.md) for
layouts, supported targets and the Linux syscall ID table. The LLVM types are
unchanged, but these are new link names: update both declarations and call sites
and rebuild consumers together. There are no compatibility aliases.

## Core: allocations and buffers

| Function | What the caller must know |
|---|---|
| `lml_alloc_zero_with_hugepage_hint` | Free a successful zeroed allocation with `lml_free`. The hint is not an alignment or page-size guarantee. |
| `lml_buf_reserve_additional` | Reserve **additional** bytes in `LmlByteBuf`, plus space for NUL. The 128 MiB cap includes the terminator. |
| `lml_buf64_reserve_additional` | Same append convention for `LmlByteBuf64`, with checked `i64` lengths. |

For example, reserving 8 more bytes at length 12 requires capacity **at least 21**.
A successful reserve returns 1 without changing the length. Check for failure (0)
before writing and reload the data pointer after any call that can grow the buffer.

## Core: text and numbers

| Function | What the caller must know |
|---|---|
| `lml_str_eq_ascii_icase`, `lml_str_cmp_ascii_icase` | Byte strings. Fold ASCII letters only, not arbitrary UTF-8 code points. |
| `lml_wstr_eq_bmp_icase`, `lml_wstr_find_bmp_icase` | Compare folded UTF-16 units without expanding characters. Search returns an index in code units, or −1. |
| `lml_wstr_lower_bmp_into` | Lowercase into a bounded UTF-16 buffer. Use the returned length; this does not append a terminator. |
| `lml_wstr_format_u32_dec` | Format unsigned decimal digits, not a Unicode code point. Capacity is in UTF-16 units. |
| `lml_parse_i64_slice`, `lml_parse_f64_slice` | Pass a byte count, not a terminator. Check the end pointer if the entire slice must be a number. |
| `lml_floor_f32_to_i32_saturating`, `lml_ceil_f32_to_i32_saturating`, `lml_round_f32_to_i32_saturating` | Clamp overflow to the signed endpoints; NaN maps to zero. Round breaks ties away from zero. |

## Core: Linux dispatch

The first `i32` argument is an **LML table ID**, not a native syscall number.
The suffix counts the remaining `i64` arguments. An unknown ID returns `-ENOSYS`.
See [the table and stack restrictions](ABI.md) before using these low-level calls.

- `lml_linux_syscall1_by_id`, `lml_linux_syscall2_by_id`, `lml_linux_syscall3_by_id`
- `lml_linux_syscall4_by_id`, `lml_linux_syscall5_by_id`, `lml_linux_syscall6_by_id`

## Files and paths

Use NUL-terminated UTF-8 paths. See [filesystem limits and status codes](../fs/README.md).

| Function | What the caller must know |
|---|---|
| `lml_path_dirname_alloc`, `lml_path_join_alloc` | The returned path is a separate allocation, even for a simple copy. Check for null and release with `lml_free`. |
| `lml_path_resolve_lexical` | Write an absolute path into the supplied buffer. This does not follow symlinks or establish that the file exists. |
| `lml_path_normalize_separators_inplace` | Supply writable storage. Separator rules are platform-specific. |
| `lml_fs_read_file_append_to_buf` | Appends bytes to the existing buffer. Clear it first if replacing the contents. |
| `lml_fs_write_file_direct_status` | Writes without atomic replacement. **0** means the whole write and close succeeded. `lml_fs_write_file_atomic` and `lml_fs_write_file_exclusive` return **1** on success. |

## JSON and compression

| Function | What the caller must know |
|---|---|
| `lml_json_peek_byte` | Inspect a byte without advancing the cursor. |
| `lml_json_consume_if_byte` | Skip whitespace, then consume the requested byte only on a match. A mismatch can still advance past whitespace. |
| `lml_json_parse_string_append_to_buf` | Append decoded bytes to a non-null output. On failure the original output length is restored. |
| `lml_gzip_decompress_alloc` | Default output limit: 256 MiB. Pass distinct, aligned pointer and length slots outside the input. Free the output with `lml_free`. |
| `lml_gzip_decompress_capped_alloc` | Same ownership, with a byte ceiling across all members. Zero permits only empty output. See [compression](../compress/README.md). |

## HTTP

| Function | What the caller must know |
|---|---|
| `lml_http_request_w` | Text arguments use UTF-16; the body is bytes. Use `lml_http_request_u8` for UTF-8 text. A received response does not imply a 2xx status. |
| `lml_http_session_borrow_handle` | Borrow a Windows session handle or Linux `SSL_CTX` without acquiring a reference. Do not release it or race its use with `lml_http_session_close`. |

## Math

The interval helpers perform ordinary FP32 arithmetic **then take one representable
step** in the indicated direction. This differs from changing the hardware rounding
mode: even `1.0 + 1.0` steps past 2.0. See [interval operations](../math/interval.ll).

| Operation | Upper bound | Lower bound |
|---|---|---|
| Addition | `lml_add_then_next_up` | `lml_add_then_next_down` |
| Subtraction | `lml_sub_then_next_up` | `lml_sub_then_next_down` |
| Multiplication | `lml_mul_then_next_up` | `lml_mul_then_next_down` |
| Division | `lml_div_then_next_up` | `lml_div_then_next_down` |

- `lml_pow4f_nonnegative_base` requires a nonnegative base in each lane. Do not substitute it for general scalar powers with negative bases.
- `lml_expf_approx` and `lml_exp4f_approx` use the degree-six approximation, not the default exponential kernels.
- `lml_log4f` is the only four-lane natural logarithm. The former forwarding wrapper had no separate approximation. See [accuracy and exceptional inputs](../math/README.md).

## Threads and tests

| Function | What the caller must know |
|---|---|
| `lml_time_monotonic_ns`, `lml_time_monotonic_sec` | Linux monotonic clock for elapsed time: `i64` nanoseconds or `double` seconds, not Unix time. |
| `lml_thread_affinity_cpu_count` | Linux logical CPUs allowed by the current thread's affinity, not physical cores or pool size. Falls back to 1 on failure. |
| `lml_test_passed_count`, `lml_test_failed_count` | Read cumulative counts, not a boolean or the runner exit code. |

## Maintaining the reference

Keep the `; API:` line immediately above each public definition up to date.
With a sibling checkout of `lml`, run `python3 ../lml/tools/api.py . --write`,
then `python3 ../lml/tools/api.py .` and the actual tests. The checker records
static calls, not runtime coverage. [Scope and limits](https://github.com/lml-pkg/lml/blob/main/tools/README.md).
