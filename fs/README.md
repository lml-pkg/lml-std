# lml/fs

Cross-platform zero-CRT / zero-libc filesystem, atomic file I/O, environment variables, and standard user directories.

- **Spec**: `github:lml-pkg/lml-std@main#fs`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`), macOS (`arm64`, `x86_64`)
- **Dependencies**: [`lml/core`](../core/README.md)
- **System libraries**: `kernel32.lib` (Windows); none / direct kernel syscalls (Linux); `libSystem.B.dylib` (macOS)

## Key APIs

All paths are NUL-terminated UTF-8 strings. Functions return `1` on success and `0` on failure; read/write functions accept an optional `ptr %out_err` receiving the OS error code (`GetLastError()` on Windows, `errno` on Linux/macOS).

- **Metadata & directories**: `@lml_fs_exists`, `@lml_fs_is_dir`, `@lml_fs_mkdir_p`, `@lml_fs_remove`, `@lml_fs_rename`
- **File I/O**: `@lml_fs_read_file` (with max-byte cap), `@lml_fs_write_file_atomic` (temp file + mode + atomic replace, preserving failure error code)
- **Streaming File Descriptors**: `@lml_fs_open(ptr %path, i32 %flags, i32 %mode) -> i64` (`0`=read, `1`=write/trunc, `2`=rdwr/creat, `3`=append; `O_CLOEXEC`/non-inheritable), `@lml_fs_read`, `@lml_fs_write`, `@lml_fs_seek`, `@lml_fs_close`
- **Environment & standard paths**: `@lml_fs_get_env`, `@lml_fs_user_config_dir`, `@lml_fs_user_runtime_dir`, `@lml_fs_exe_path`

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.
