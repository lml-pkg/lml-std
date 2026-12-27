# lml/cli

Zero-CRT argument parsing on all supported hosts. Depends only on `lml/core`.

- `lml_cli_match_flag` and `lml_cli_arg_{str,i32,f32,bool}` match names without dashes, case-insensitively, with one or two dashes on input. They support `=value`. `lml_cli_parse_csv_i32s` and `lml_cli_parse_csv_f32s` require an exact element count.
- `lml_cli_next_option` is a separate, **case-sensitive** interface for tools with a fixed grammar. See the [ABI](../docs/ABI.md#option-tables-and-command-lines-lmlcli).

Supply an array of `{ ptr spelling, i32 id, i32 mode }` rows. Include dashes in the nonempty spelling. Aliases can share a positive ID. The first matching row wins. Put longer spellings before an overlapping prefix.

| Mode | Example | Value |
|---|---|---|
| 0 | `--debug` | null |
| 1 | `--out file` | next word, even if empty or beginning with a dash |
| 2 | `-j4` or `-j 4` | nonempty suffix, otherwise next word |

Start the cursor at the first option. A positive result is the ID; the cursor then points past the consumed words. `0` means end, `-1` unknown word, `-2` missing value, `-3` invalid cursor, input or visited row. These results leave both cursor and output untouched. The caller decides how to handle positional arguments, repeated options, `--`, empty values and numeric limits. No sentinel is needed after the last argument.

`lml_cli_quote_windows` appends a UTF-8 command line to an initialized `LmlByteBuf`; input strings must not alias it. Discard a partial line on failure. `lml_cli_split_windows` treats spaces and tabs outside double quotes as separators, handles backslashes before quotes, and accepts doubled quotes inside a quoted word. It uses the same rules for every word, including the first. A null or empty line emits nothing. Return nonzero from the callback to continue; zero stops immediately. Both functions return 1 on success and 0 on error or callback rejection. They do not implement shell expansion or escaping.

## Environment and input lines

`lml_cli_env_read` accepts a nonempty name without `=`. It returns the full UTF-8 byte length, zero for a present empty value, or −1 for a missing or invalid name. A positive capacity includes the terminating NUL. For valid UTF-8, truncation stops at a code point boundary. Pass a null output for a length query.

Start `lml_cli_stdin_read_line` with a zeroed reader and an initialized byte buffer. Each successful line includes its LF when present. Clean EOF also delivers any final unterminated line once. Failure discards partial input. After the reader returns zero the buffer is empty and reading stops.
