# lml-pkg/lml-std

[Full module reference](docs/api/README.md) — signatures, contracts, targets, source and test links.

Zero-CRT / zero-libc LLVM IR standard library packages for [`lml`](https://github.com/lml-pkg/lml).

**Requires LLVM / Clang 23+** (CI pins LLVM 23.1.8 on Linux and 23.1.7 on Windows x64 (no official 23.1.8 x64 host archive); macOS uses Homebrew LLVM 23+).

Desktop, GUI, graphics, and platform-specific ecosystem packages live in [`lml-pkg/lml-ext`](https://github.com/lml-pkg/lml-ext).

[Full API reference](docs/api/README.md) · [Contract notes](docs/API.md) · [ABI](docs/ABI.md)

To refresh the module pages after editing an `; API:` comment or signature,
run `python3 ../lml/tools/api.py . --write` with the sibling `lml` checkout.
Omit `--write` to check for drift and missing direct tests.

## Packages

| Package | Platforms | Description |
|---|---|---|
| [`lml/core`](core/README.md) | Windows, Linux, macOS | Runtime primitives, heap, arena, `LmlByteBuf`, fmt, hash, PCG32 RNG, strings, UTF-8/UTF-16 |
| [`lml/math`](math/README.md) | Windows, Linux, macOS | Pure-IR IEEE-754 f64/f32 `libm` (`<=1 ULP` native f32), binary16 half-float, sRGB helpers |
| [`lml/compress`](compress/README.md) | Windows, Linux, macOS | CRC32, Adler-32, RFC 1951 DEFLATE inflate/deflate, zlib, and gzip |
| [`lml/json`](json/README.md) | Windows, Linux, macOS | JSON parsing, escaping and optional bit-preserving binary64 serialization |
| [`lml/cli`](cli/README.md) | Windows, Linux, macOS | Typed flags, CSV lists, exact option tables and Windows argument quoting |
| [`lml/fs`](fs/README.md) | Windows, Linux, macOS | File metadata, atomic and bounded I/O, buffered record reads, environment and standard directories |
| [`lml/net`](net/README.md) | Windows, Linux, macOS | IPv4 endpoints, loopback servers and timed TCP streams |
| [`lml/collections`](collections/README.md) | Windows, Linux, macOS | Checked vectors, ordered string lists and sorted string maps |
| [`lml/http1`](http1/README.md) | Windows, Linux, macOS | Static HTTP response framing and plaintext IPv4 JSON POST |
| [`lml/process`](process/README.md) | Windows, Linux, macOS | Shell-free commands, bounded output, timeouts, filters and Linux fork workers |
| [`lml/thread`](thread/README.md) | Windows, Linux, macOS | OS threads, futex wait/wake, monotonic clock, CPU count, `ParallelFor` / `ParallelFor2D` pool |
| [`lml/http`](http/README.md) | Windows, Linux | Thread-safe HTTP/HTTPS client (WinHTTP on Windows; OpenSSL 3 + POSIX sockets on Linux) |
| [`lml/test`](test/README.md) | Windows, Linux, macOS | Console unit test harness |

## Supported Targets

- **Windows** (`x64`, `arm64`): `/NODEFAULTLIB`, Win32 system DLLs only
- **Linux** (`x86_64`, `aarch64`): static zero-libc ELF via direct syscalls (`lml/http` links OpenSSL dynamically)
- **macOS** (`arm64`): `-nostdlib`, `/usr/lib/libSystem.B.dylib` only

## Usage

```sh
lml add lml/core github:lml-pkg/lml-std@main#core
lml decls -o build/deps.decls.ll
```

Run tests locally:

```sh
lml lint
lml test
```

See [docs/ABI.md](docs/ABI.md) for ABI and struct layout conventions.

## License

MIT — see [LICENSE](LICENSE).

The modified pbrt-ports sources identified by SPDX headers (including
`math/interval.ll`) retain [Apache-2.0](LICENSES/Apache-2.0.txt).

### Reproducible CI

`LML_BOOTSTRAP` in [CI](.github/workflows/ci.yml) selects an exact compiler
revision. Its **own** `lml.lock` supplies the bootstrap standard library in
`_lml/build/std`. The package under test still comes from this checkout with
its normal test dependencies. Update the compiler SHA only after verifying
that pair. [Upstream integration](https://github.com/lml-pkg/lml/actions/workflows/integration.yml)
checks all three branch tips independently.

## Optional Linux microbenchmarks

With Clang/LLVM 23 and a sibling `lml` checkout (or set `LML_DIR`), run:

```sh
tools/build-bench.sh
build/microbench --check
```

The kernels cover PCG32, scalar exp/log, four-lane exp and float-to-half.
One `exp4f` call processes four values; its call rate is not the lane rate.
`--check` verifies results without timing. To measure, replace `--check` with
separate verified physical performance-core IDs, one per worker, on an idle host.
See the [common runner](https://github.com/lml-pkg/lml/blob/main/tools/README.md#optional-linux-microbenchmarks)
for warm-up, units and interpretation. These host tools are not library dependencies.
