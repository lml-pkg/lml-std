# lml/fs

Cross-platform zero-CRT / zero-libc filesystem, atomic file I/O, environment variables, and standard user directories.

- **Spec**: `github:lml-pkg/lml-std@main#fs`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`), macOS (`arm64`, `x86_64`)
- **Dependencies**: [`lml/core`](../core/README.md)
- **System libraries**: `kernel32.lib` (Windows); none / direct kernel syscalls (Linux); `libSystem.B.dylib` (macOS)

## Key APIs

All paths are NUL-terminated UTF-8 strings. Metadata, environment, and standard path queries return `1` on success and `0` on failure. The bounded reader and atomic writer also accept an optional `ptr %out_err` for the OS error code (`GetLastError()` on Windows, `errno` on Linux/macOS).

- **Metadata & directories**: `@lml_fs_exists`, `@lml_fs_is_dir`, `@lml_fs_mkdir_p`, `@lml_fs_remove`, `@lml_fs_rename`
- **File I/O**: `@lml_fs_read_file` (with max-byte cap), `@lml_fs_write_file_atomic` (temp file + mode + atomic replace, preserving failure error code)
- **Streaming File Descriptors**: `@lml_fs_open(ptr %path, i32 %flags, i32 %mode) -> i64` (`0`=read, `1`=write/trunc, `2`=rdwr/creat, `3`=append; `O_CLOEXEC`/non-inheritable), `@lml_fs_read`, `@lml_fs_write`, `@lml_fs_seek`, `@lml_fs_close`
- **Environment & standard paths**: `@lml_fs_get_env`, `@lml_fs_user_config_dir`, `@lml_fs_user_runtime_dir`, `@lml_fs_exe_path`

## Buffer and path behavior

- Environment and user directory queries require room for the entire UTF-8 result and its terminating NUL. A short buffer returns `0` and is cleared when writable. Linux ignores empty and relative XDG directory values.
- `@lml_fs_list_dir` reports symbolic links and Windows reparse points with `is_dir = 0`. A nonzero callback result stops the scan successfully. Enumeration errors return negative errno values.
- `@lml_fs_write` returns the number of bytes already written if a later write fails. With no progress it returns a negative errno. `@lml_fs_write_file_raw` returns `0` only after writing the full input and closing the file successfully.
- `@lml_fs_read_file_alloc` reads through EOF and returns a NUL-terminated allocation. Free the result using `@lml_free`, as with `@lml_path_dirname` and `@lml_path_join`.
- Path helpers recognize both separators and preserve UNC share roots. Only ASCII letters followed by a colon identify drives. Joining `C:foo` to a base on drive C appends `foo`. A different drive leaves `C:foo` intact. With a base such as `/tmp`, the relative filename stays literal as `/tmp/C:foo`. Rooted paths such as `C:/foo` replace the base. Extended Windows paths use backslashes.

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.
