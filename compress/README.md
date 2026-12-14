# lml/compress

Cross-platform zero-CRT / zero-libc checksums and RFC 1951 DEFLATE / zlib / gzip codecs in pure LLVM IR.

- **Spec**: `github:lml-pkg/lml-std@main#compress`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`), macOS (`arm64`, `x86_64`)
- **Dependencies**: [`lml/core`](../core/README.md)

## Key APIs

- **Checksums**: `@lml_crc32(ptr %data, i64 %len, i32 %init_crc) -> i32`, `@lml_adler32(ptr %data, i64 %len) -> i32`
- **Decompression** (caller-bounded output buffers):
  - `@lml_inflate_raw(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr %out_len) -> i32`
  - `@lml_zlib_decompress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr %out_len) -> i32` (strict RFC 1950 validation: rejects trailing bytes before the Adler-32 trailer)
  - `@lml_gzip_decompress(ptr %src, i64 %src_len, ptr %out_buf, ptr %out_len) -> i32` (256 MiB default output cap; supports concatenated multi-member RFC 1952 streams)
  - `@lml_gzip_decompress_capped(ptr %src, i64 %src_len, i64 %max_out, ptr %out_buf, ptr %out_len) -> i32` (strictly enforces `max_out`, including `max_out == 0` which allows only 0-byte empty gzip streams; zeroes `*out_buf`/`*out_len` on entry; verifies `FHCRC`, rejects reserved `FLG` bits and trailing garbage, and supports concatenated multi-member gzip streams)
- **Compression**:
  - `@lml_deflate_raw(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr %out_len) -> i32`
  - `@lml_zlib_compress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr %out_len) -> i32`

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.
