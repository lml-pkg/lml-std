# lml/process

[API signatures and tests](../docs/api/process.md) · [ABI layouts](../docs/ABI.md#shared-struct-layouts-lp64--llp64--identical-across-all-5-targets)

## Commands on Windows, Linux and macOS

Pass an explicit executable path and a counted array of NUL-terminated pointers, including `argv[0]`. No trailing null pointer is needed for counted calls. Use an absolute path when specifying a working directory. The caller resolves tool names. The library inherits the environment, invokes no shell, and quotes Windows arguments using `lml_cli_quote_windows`. Use valid UTF-8 on Windows. Pass null for `cwd` to retain the current working directory.

The caller supplies a separate `LmlProcessResult` with three `i32` fields.

| Field | Meaning |
|---|---|
| `exit_code` | Normal exit code, including 127. The initial value is -1. Windows preserves all 32 bits. |
| `signal` | POSIX terminating signal, or zero on normal exit and on Windows. |
| `os_error` | Native launch or wait error if available, otherwise zero. |

`lml_process_run(exe, argc, argv, cwd, capture, stdout_only, max_bytes, timeout_ms, result)` waits synchronously. Read the return status before using the child result.

| Status | Meaning |
|---|---|
| 1 | Finished. Check both `exit_code` and `signal` to decide whether the command succeeded. |
| 0 | Invalid arguments or launch failure, including a missing executable or an invalid working directory. |
| -1 | Transfer, allocation or wait failure after launch. |
| -2 | Deadline expired. |
| -3 | Captured output exceeded `max_bytes`. |

Null `capture` inherits standard streams. Otherwise output appends to an initialized `LmlByteBuf`. Nonzero `stdout_only` discards stderr. Zero combines stdout and stderr in one pipe. Keep input paths, arguments and result storage separate from the output. The nonnegative limit counts newly captured bytes. Zero accepts only empty output. The standard buffer capacity limit still applies. A failed operation restores the original bytes and length. The allocation may move.

A nonnegative `timeout_ms` starts after launch. Zero waits indefinitely. The same budget covers draining output and waiting after EOF. On timeout, excess output or failed transfer the library closes its pipe, requests termination of the direct child and waits for it. Scheduling and cleanup can extend elapsed time. Descendants are outside this lifetime contract. A descendant retaining a pipe may delay EOF.

`lml_process_spawn(exe, argc, argv, cwd, result)` inherits standard handles and returns a positive token on launch, zero on error. Each successful launch requires one wait. `lml_process_wait(token, result)` returns 1 on collection, 0 on failure. `lml_process_wait_any(tokens, count, result)` ignores zero slots and waits only on the supplied tokens. It returns the consumed token or zero for an empty set or failure. Remove that token from the array before reuse. Use distinct, exclusively owned live tokens. On POSIX keep normal child reaping enabled and save startup arguments and environment with the core runtime.

## Filters

`lml_process_run_filter(argv, bytes, len, out)` takes a **null-terminated** pointer vector with the executable path in `argv[0]`. It feeds input to stdin, closes stdin when done, captures stdout and discards stderr. Use a separate initialized `LmlByteBuf`. Success requires a complete transfer and exit code zero. Failure returns 0 with empty output.

On Linux and macOS, stdin writes and stdout reads are multiplexed via `ppoll`/`poll` in `PIPE_BUF`-bounded chunks so streaming filters (such as `/bin/cat`) handle inputs larger than the OS pipe buffer without deadlocking. On Windows, input is written sequentially before reading stdout, so use only bounded filters that drain stdin before filling stdout. If a reader closes early, the filter and Linux worker writer report a failed transfer. On POSIX they use `lml_fs_write_pipe_all` to handle SIGPIPE on the writing thread.

## Linux workers

`lml_process_fork_workers(count, child, parent, ctx)` is Linux-only. Call from a single-threaded process with no runtime locks held. At least two workers are started. Both callbacks have signature `void(i32 index, i32 count, i32 fd, ptr ctx)`. A child writes to the borrowed pipe with `lml_process_fd_write_all`; the parent drains it with `lml_process_fd_read_all` (appends through EOF). The runtime closes pipes and waits. Return 1 means all workers exited successfully, not that the callbacks accepted the data. Return 0 permits a caller-defined fallback, including on Windows and macOS.
