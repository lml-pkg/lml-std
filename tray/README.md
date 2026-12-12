# lml/tray

Windows system tray icon wrapper (`NOTIFYICONDATAW` v4) with icon/tooltip updates, rect lookup, and `TaskbarCreated` recovery.

- **Spec**: `github:lml-pkg/lml-std@main#tray`
- **Platforms**: Windows (`x64`, `arm64`)
- **Dependencies**: [`lml/core`](../core/README.md)
- **System libraries**: `user32.lib`, `shell32.lib`

## Key Types & APIs

- **Types**: `%struct.LmlRect`, `%struct.LmlTray`
- **Lifecycle**: `@lml_tray_init`, `@lml_tray_add`, `@lml_tray_remove`
- **Updates & Queries**: `@lml_tray_set_icon`, `@lml_tray_set_tooltip`, `@lml_tray_get_rect`, `@lml_tray_register_taskbar_msg`

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.
