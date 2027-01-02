# lml/fs

Cross-platform zero-CRT / zero-libc filesystem, atomic file I/O, environment variables, and standard user directories.

- **Spec**: `github:lml-pkg/lml-std@main#fs`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`), macOS (`arm64`)
- **Dependencies**: [`lml/core`](../core/README.md)
- **System libraries**: `kernel32.lib` (Windows); none / direct kernel syscalls (Linux); `libSystem.B.dylib` (macOS)

## Key APIs

All paths are NUL-terminated UTF-8 strings. Boolean file tests, environment and standard path queries return `1` on success and `0` on failure. The bounded reader and both file writers below accept an optional `ptr %out_err` for the OS error code (`GetLastError()` on Windows, `errno` on Linux/macOS).

- **Metadata & directories**: `@lml_fs_exists`, `@lml_fs_is_file`, `@lml_fs_is_dir`, `@lml_fs_mkdir_p`, `@lml_fs_remove`, `@lml_fs_rename`
- **File I/O**: `@lml_fs_read_file_append_to_buf` (with max-byte cap), `@lml_fs_write_file_atomic` (replace), `@lml_fs_write_file_exclusive` (create only)
- **Streaming File Descriptors**: `@lml_fs_open(ptr %path, i32 %flags, i32 %mode) -> i64` (`0`=read, `1`=write/trunc, `2`=rdwr/creat, `3`=append; `O_CLOEXEC`/non-inheritable), `@lml_fs_read`, `@lml_fs_write`, `@lml_fs_seek`, `@lml_fs_close`
- **Environment & standard paths**: `@lml_fs_get_env`, `@lml_fs_user_config_dir`, `@lml_fs_user_runtime_dir`, `@lml_fs_exe_path`

## File creation and replacement

Both writers accept `(path, data, len, mode, out_err)`. The parent directory must exist. A zero length allows null data. Return 1 means the write and close completed. On failure they return 0 and report the native error before cleanup. A supplied error output receives zero on success. On POSIX a positive mode sets explicit permissions. Otherwise the file is created with 0644 subject to the process umask. Windows ignores mode.

- `lml_fs_write_file_atomic` writes to a short, exclusively created sibling and replaces the destination only after a successful close. A full-length destination component needs no room for a suffix. POSIX uses one parent descriptor throughout. This operation does not request a durability flush.
- `lml_fs_write_file_exclusive` fails if an entry already exists. A new file is visible during writing. If the write or close fails the library attempts to remove the file it created.

## Buffer and path behavior

- Environment and user directory queries require room for the entire UTF-8 result and its terminating NUL. A short buffer returns `0` and is cleared when writable. Linux ignores empty and relative XDG directory values.
- `lml_fs_get_env` accepts a present but empty value. Names must be nonempty and cannot contain `=`. Windows user directories must be nonempty. Only a missing `APPDATA` or `LOCALAPPDATA` allows fallback to `USERPROFILE` or `TEMP`, respectively. Empty or truncated directory values fail.
- Windows path expansion errors, including errors in the temporary name of an atomic write, are reported through `out_err`. A path that exceeds the expansion buffer reports `ERROR_FILENAME_EXCED_RANGE` (206); descriptor and directory enumeration APIs return `-ENAMETOOLONG` (-36).
- `@lml_fs_list_dir` reports symbolic links and Windows reparse points with `is_dir = 0`. A nonzero callback result stops the scan successfully. Enumeration errors return negative errno values.
- `lml_fs_std_handle(stream)` borrows an `i64` file handle for stdin (0), stdout (1) or stderr (2). Other selectors return `-EINVAL` (-22). POSIX returns the descriptor number. Windows looks up the current handle with [GetStdHandle](https://learn.microsoft.com/en-us/windows/console/getstdhandle) and returns `-EBADF` (-9) for a missing or invalid handle. Never close a borrowed handle. Look it up again after redirection and check every transfer, since a descriptor can be closed or redirected. Use `lml_fs_write_pipe_all` for an output pipe whose reader may disconnect.
- `@lml_fs_write` returns the number of bytes already written if a later write fails. With no progress it returns a negative errno. `@lml_fs_write_file_direct_status` returns `0` only after writing the full input and closing the file successfully.
- `@lml_fs_read_file_alloc` reads through EOF and returns a NUL-terminated allocation. Free the result using `@lml_free`, as with `@lml_path_dirname_alloc` and `@lml_path_join_alloc`.
- The allocating path helpers recognize both separators and preserve UNC share roots. Only ASCII letters followed by a colon identify drives. Joining `C:foo` to a base on drive C appends `foo`. A different drive leaves `C:foo` intact. With a base such as `/tmp`, the relative filename stays literal as `/tmp/C:foo`. Rooted paths such as `C:/foo` replace the base. Extended Windows paths use backslashes.

## Native paths and regular files

- `lml_fs_get_cwd(out, cap)` returns the byte length without the NUL, **not** a boolean. On failure it returns zero and clears writable output.
- `lml_path_resolve_lexical(base, rel, out, cap)` returns 1 for a complete absolute path. On failure it returns 0 and clears writable output. A null or empty base selects the working directory. A fully absolute `rel` replaces the base. Resolution is lexical, **not** a check for symlinks or directory confinement.
- On POSIX, only `/` separates components. Resolution folds `.` and `..` and allows at most 128 live components. The working directory and combined input must fit in 1024 and 2048 bytes respectively, including the terminator. Windows uses strict UTF-8 conversion and `GetFullPathNameW`, with a 1024-byte input and 1024-unit UTF-16 buffer. It rejects partially-qualified components such as drive-relative `C:file`, drive-root-relative `\file` / `/file`, and incomplete UNC prefixes.
- `lml_path_is_absolute` tests host syntax. `lml_path_normalize_separators_inplace` edits a writable path in place: it collapses POSIX separators or converts Windows slashes, trimming trailing separators except at the root.
- For **display**, `lml_path_basename_into` and `lml_path_stem_into` recognize both slash styles. For positive capacities they copy at most `cap - 1` bytes, stopping at a UTF-8 code point boundary for valid UTF-8 input, and terminate the output. The latter drops the final dot and suffix from that copy. Use nonoverlapping buffers.
- `lml_fs_is_file` tests regular files on POSIX and non-directory attributes on Windows. `lml_fs_open_regular(path)` validates the actual read-only descriptor (disk file on Windows) and returns a negative error on failure. POSIX uses `O_NONBLOCK` so a FIFO without a writer cannot block the open. Close a successful result with `lml_fs_close`. This is not a no-follow API; use `lml_fs_open` for device or stream inputs.

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.

## Metadata

`lml_fs_stat(path, follow, info, os_error)` returns 1 on success, 0 when the path is absent and -1 for other failures. With `follow=0` it inspects the final link or Windows reparse point, trimming trailing separators and preserving roots. Parent directory links can still be followed. `lml_fs_fstat(fd, info, os_error)` inspects a borrowed open descriptor and returns 1 or -1 without moving the file offset.

Both functions update the caller's `LmlFileInfo` only on success. A separate optional `i32` receives the native error if available, otherwise zero.

| Field in ABI order | Type | Meaning |
|---|---|---|
| `kind` | `i32` | 1 regular file, 2 directory, 3 link or reparse point, 4 other |
| `mtime_ns` | `i32` | Fractional nanoseconds from 0 through 999999999, or -1 if unavailable |
| `size` | `i64` | Regular-file byte count, or -1 if unavailable or a different kind |
| `mtime_sec` | `i64` | Signed Unix seconds, rounded down before adding `mtime_ns` |

## Checked transfers and records

- `lml_fs_read_exact(fd, data, length, progress)` returns 1 for a complete transfer, 0 for EOF before any data, 2 for partial EOF, or a negative error.
- `lml_fs_write_all(fd, data, length, progress)` returns 1 on success or a negative error even after a partial transfer. Both functions take `i64` lengths and optionally store the transferred byte count through a separate `i64` pointer. A zero-length transfer succeeds without accessing data.
- `lml_fs_write_pipe_all(fd, data, length, progress)` has the same transfer and progress contract as `lml_fs_write_all`. Use it for pipes that may lose the reader. POSIX temporarily blocks SIGPIPE on the writing thread, preserves a signal that was already pending, and restores the original mask. The ordinary file writer leaves signal handling to the caller.
- `lml_fs_reader_init(reader, fd)` borrows a descriptor. Use the same `LmlFileReader` until finished with its buffered data. Mixing reads or seeks on the descriptor may skip buffered bytes. The caller closes the descriptor.
- `lml_fs_read_until(reader, delim, limit, buf)` replaces an initialized byte buffer and includes the delimiter on success. The limit must be positive. Status 1 means the delimiter was found, 0 means initial EOF, and 2 means an unterminated final fragment. Reaching the limit without a delimiter immediately returns -75. Continue with the same reader, even if the next call finds EOF. Negative errors preserve the fragment already transferred.
- `lml_fs_read_regular_append_to_buf(path, buf, limit)` checks the opened file, appends up to the byte limit and closes it. It returns 1 on complete success, including an exact fit, or 0 with the previous contents restored. A zero limit permits an empty file.
