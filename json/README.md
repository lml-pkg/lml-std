# lml/json

Streaming RFC 8259 JSON cursor parser and string escaper.

- **Spec**: `github:lml-pkg/lml-std@main#json`
- **Platforms**: Windows, Linux, macOS
- **Dependencies**: [`lml/core`](../core/README.md)

## Key Types & APIs

- **Type**: `%struct.LmlJsonCursor = { ptr, i32, i32 }` (`data`, `len`, `pos`)
- **Cursor navigation**: `@lml_json_init`, `@lml_json_peek_byte`, `@lml_json_advance_byte`, `@lml_json_skip_ws`, `@lml_json_consume_if_byte`, `@lml_json_match_literal`
  - `lml_json_advance_byte` stops at the end of the buffer. `lml_json_match_literal` consumes an exact byte prefix and restores the cursor on mismatch; it does not check the token delimiter.
- **Parsing**:
  - `@lml_json_parse_string_append_to_buf` / `@lml_json_parse_string_cstr` (supports `\uXXXX` and UTF-16 surrogate pairs; rolls back cursor and `out_buf` on failure; `@lml_json_parse_string_cstr` rejects `dst == null`, `cap <= 0`, truncation `len >= cap`, and embedded NUL `\u0000`)
  - `@lml_json_parse_bool`, `@lml_json_parse_i64` (require valid JSON value delimiter after the token; roll back cursor on failure)
  - `@lml_json_skip_value` (unsigned recursion depth cap `0..32`, delimiter-enforced)
- **Serialization**: `@lml_json_append_escaped_string` (escapes control bytes `0x00..0x1F`, `"`, `\`; rejects `len < 0` or `len > 0 && utf8 == null`)
- **UTF-8 Note**: Both parsing and escaping pass raw non-ASCII bytes (`0x80..0xFF`) through verbatim without UTF-8 validation. Callers requiring strict UTF-8 validation on unescaped bytes should validate the buffer separately.

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.

`lml_json_write_f64` and the corresponding key/value writer use 15 significant
digits, not a lossless binary64 round trip. The largest magnitudes round toward
zero to `1.79769313486231e308` (with the original sign) so the result stays in
range for `lml_json_parse_f64`. Infinities and NaNs are rejected.

Use `lml_json_write_f64_roundtrip` or `lml_json_write_kv_f64_roundtrip` for
lossless finite binary64 interchange. These writers emit up to 17 significant
digits, preserving signed zero. A 0 return restores the original contents,
including removal of any new comma and key. Keep the key separate from output
storage. For strict raw input encoding, check `lml_utf8_validate` alongside
the JSON grammar check.
