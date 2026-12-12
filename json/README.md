# lml/json

Streaming RFC 8259 JSON cursor parser and string escaper.

- **Spec**: `github:lml-pkg/lml-std@main#json`
- **Platforms**: Windows, Linux, macOS
- **Dependencies**: [`lml/core`](../core/README.md)

## Key Types & APIs

- **Type**: `%struct.LmlJsonCursor = { ptr, i32, i32 }` (`data`, `len`, `pos`)
- **Cursor navigation**: `@lml_json_init`, `@lml_json_peek`, `@lml_json_adv`, `@lml_json_skip_ws`, `@lml_json_expect_char`, `@lml_json_match_lit`
- **Parsing**:
  - `@lml_json_parse_string` / `@lml_json_parse_string_cstr` (supports `\uXXXX` and UTF-16 surrogate pairs)
  - `@lml_json_parse_bool`, `@lml_json_parse_i64`
  - `@lml_json_skip_value` (bounded recursion depth)
- **Serialization**: `@lml_json_append_escaped_string`

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.
