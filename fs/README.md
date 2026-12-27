# lml/fs

Cross-platform zero-CRT / zero-libc filesystem, atomic file I/O, environment variables, and standard user directories.

- **Spec**: `github:lml-pkg/lml-std@main#fs`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`), macOS (`arm64`)
- **Dependencies**: [`lml/core`](../core/README.md)
- **System libraries**: `kernel32.lib` (Windows); none / direct kernel syscalls (Linux); `libSystem.B.dylib` (macOS)

## Key APIs

All paths are NUL-terminated UTF-8 strings. Metadata, environment, and standard path queries return `1` on success and `0` on failure. The bounded reader and atomic writer also accept an optional `ptr %out_err` for the OS error code (`GetLastError()` on Windows, `errno` on Linux/macOS).

- **Metadata & directories**: `@lml_fs_exists`, `@lml_fs_is_file`, `@lml_fs_is_dir`, `@lml_fs_mkdir_p`, `@lml_fs_remove`, `@lml_fs_rename`
- **File I/O**: `@lml_fs_read_file_append_to_buf` (with max-byte cap), `@lml_fs_write_file_atomic` (temp file + mode + atomic replace, preserving failure error code)
- **Streaming File Descriptors**: `@lml_fs_open(ptr %path, i32 %flags, i32 %mode) -> i64` (`0`=read, `1`=write/trunc, `2`=rdwr/creat, `3`=append; `O_CLOEXEC`/non-inheritable), `@lml_fs_read`, `@lml_fs_write`, `@lml_fs_seek`, `@lml_fs_close`
- **Environment & standard paths**: `@lml_fs_get_env`, `@lml_fs_user_config_dir`, `@lml_fs_user_runtime_dir`, `@lml_fs_exe_path`

## Buffer and path behavior

- Environment and user directory queries require room for the entire UTF-8 result and its terminating NUL. A short buffer returns `0` and is cleared when writable. Linux ignores empty and relative XDG directory values.
- `lml_fs_get_env` accepts a present but empty value. Names must be nonempty and cannot contain `=`. Windows user directories must be nonempty. Only a missing `APPDATA` or `LOCALAPPDATA` allows fallback to `USERPROFILE` or `TEMP`, respectively. Empty or truncated directory values fail.
- Windows path expansion errors, including errors in the temporary name of an atomic write, are reported through `out_err`. A path that exceeds the expansion buffer reports `ERROR_FILENAME_EXCED_RANGE` (206); descriptor and directory enumeration APIs return `-ENAMETOOLONG` (-36).
- `@lml_fs_list_dir` reports symbolic links and Windows reparse points with `is_dir = 0`. A nonzero callback result stops the scan successfully. Enumeration errors return negative errno values.
- `@lml_fs_write` returns the number of bytes already written if a later write fails. With no progress it returns a negative errno. `@lml_fs_write_file_direct_status` returns `0` only after writing the full input and closing the file successfully.
- `@lml_fs_read_file_alloc` reads through EOF and returns a NUL-terminated allocation. Free the result using `@lml_free`, as with `@lml_path_dirname_alloc` and `@lml_path_join_alloc`.
- The allocating path helpers recognize both separators and preserve UNC share roots. Only ASCII letters followed by a colon identify drives. Joining `C:foo` to a base on drive C appends `foo`. A different drive leaves `C:foo` intact. With a base such as `/tmp`, the relative filename stays literal as `/tmp/C:foo`. Rooted paths such as `C:/foo` replace the base. Extended Windows paths use backslashes.

## Native paths and regular files

- `lml_fs_get_cwd(out, cap)` returns the byte length without the NUL, **not** a boolean. On failure it returns zero and clears writable output.
- `lml_path_resolve_lexical(base, rel, out, cap)` returns 1 for a complete absolute path. On failure it returns 0 and clears writable output. A null or empty base selects the working directory. A fully absolute `rel` replaces the base. Resolution is lexical, **not** a check for symlinks or directory confinement.
- On POSIX, only `/` separates components. Resolution folds `.` and `..` and allows at most 128 live components. The working directory and combined input must fit in 1024 and 2048 bytes respectively, including the terminator. Windows uses strict UTF-8 conversion and `GetFullPathNameW`, with a 1024-byte input and 1024-unit UTF-16 buffer. It rejects drive-relative components such as `C:file`.
- `lml_path_is_absolute` tests host syntax. `lml_path_normalize_separators_inplace` edits a writable path in place: it collapses POSIX separators or converts Windows slashes, trimming trailing separators except at the root.
- For **display**, `lml_path_basename_into` and `lml_path_stem_into` recognize both slash styles. For positive capacities they copy at most `cap - 1` bytes, stopping at a UTF-8 code point boundary for valid UTF-8 input, and terminate the output. The latter drops the final dot and suffix from that copy. Use nonoverlapping buffers.
- `lml_fs_is_file` tests regular files on POSIX and non-directory attributes on Windows. `lml_fs_open_regular(path)` validates the actual read-only descriptor (disk file on Windows) and returns a negative error on failure. POSIX uses `O_NONBLOCK` so a FIFO without a writer cannot block the open. Close a successful result with `lml_fs_close`. This is not a no-follow API; use `lml_fs_open` for device or stream inputs.

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.
