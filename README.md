# lml-pkg/lml-std

Zero-CRT / zero-libc LLVM IR standard library packages for [`lml`](https://github.com/lml-pkg/lml).

## Packages

| Package | Platforms | Description |
|---|---|---|
| [`lml/core`](core/README.md) | Windows, Linux, macOS | Runtime primitives, heap, `LmlByteBuf`, math, strings, UTF-8/UTF-16 |
| [`lml/json`](json/README.md) | Windows, Linux, macOS | Streaming RFC 8259 JSON parser & string escaper |
| [`lml/gfx`](gfx/README.md) | Windows, Linux, macOS | Software SDF 2D canvas (+ Windows GDI DIB & font cache) |
| [`lml/test`](test/README.md) | Windows, Linux, macOS | Console unit test harness |
| [`lml/win`](win/README.md) | Windows | DPI, monitors, placement, theme/DWM, startup, single-instance |
| [`lml/tray`](tray/README.md) | Windows | System tray icon (`NOTIFYICONDATAW` v4) & taskbar recovery |
| [`lml/http`](http/README.md) | Windows | Thread-safe WinHTTP client |

## Supported Targets

- **Windows** (`x64`, `arm64`): `/NODEFAULTLIB`, Win32 system DLLs only
- **Linux** (`x86_64`, `aarch64`): static zero-libc ELF via direct syscalls
- **macOS** (`arm64`, `x86_64`): `-nostdlib`, `/usr/lib/libSystem.B.dylib` only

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
