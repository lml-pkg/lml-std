# lml/compress

Cross-platform zero-CRT / zero-libc checksums and RFC 1951 DEFLATE / zlib / gzip codecs in pure LLVM IR.

- **Spec**: `github:lml-pkg/lml-std@main#compress`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`), macOS (`arm64`)
- **Dependencies**: [`lml/core`](../core/README.md)

## Key APIs

- **Checksums**: `@lml_crc32(ptr %data, i64 %len, i32 %init_crc) -> i32`, `@lml_adler32(ptr %data, i64 %len) -> i32`
- **Decompression**:
  - `@lml_inflate_raw(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr %out_len) -> i32`
  - `@lml_inflate_raw_alloc(ptr %src, i64 %src_len, ptr %out_buf, ptr %out_len) -> i32` (growable sink with 256 MiB ceiling; caller frees `*out_buf` with `@lml_free`)
  - `@lml_zlib_decompress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr %out_len) -> i32` (strict RFC 1950 validation: rejects trailing bytes before the Adler-32 trailer)
  - `@lml_zlib_decompress_alloc(ptr %src, i64 %src_len, ptr %out_buf, ptr %out_len) -> i32` (strict RFC 1950 validation with growable 256 MiB sink; caller frees `*out_buf` with `@lml_free`)
  - `@lml_gzip_decompress_alloc(ptr %src, i64 %src_len, ptr %out_buf, ptr %out_len) -> i32` (256 MiB default output cap; supports concatenated multi-member RFC 1952 streams)
  - `@lml_gzip_decompress_capped_alloc(ptr %src, i64 %src_len, i64 %max_out, ptr %out_buf, ptr %out_len) -> i32` (strictly enforces `max_out`, including `max_out == 0` which allows only 0-byte empty gzip streams; clears non-overlapping output slots on entry; verifies `FHCRC`, rejects reserved `FLG` bits and trailing garbage, and supports concatenated multi-member gzip streams)
- **Compression**:
  - `@lml_deflate_raw(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr %out_len) -> i32`
  - `@lml_zlib_compress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap, ptr %out_len) -> i32`

## Buffer requirements

Caller-bounded raw DEFLATE and zlib APIs require disjoint input and output buffers. If any byte of the input lies within the declared destination capacity, the call returns `0` before writing output. Adjacent buffers and empty ranges do not overlap. Provide separate storage for `out_len`.

Allocating decompressors (`@lml_inflate_raw_alloc`, `@lml_zlib_decompress_alloc`, and both gzip APIs) allocate their own output buffers. Supply distinct, aligned 8-byte slots for `out_buf` and `out_len` outside the input. They reject aliases before clearing either slot. On success, release the returned buffer with `@lml_free`.

Each gzip member has its own DEFLATE history. The output cap applies to the combined result. Zlib also limits backreferences to the window declared in its header.

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.
