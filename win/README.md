# lml/win

Windows desktop helpers for single-instance locking, DPI/monitors, popup placement, theme/accent queries, DWM styling, and startup registry entries.

- **Spec**: `github:lml-pkg/lml-std@main#win`
- **Platforms**: Windows (`x64`, `arm64`)
- **Dependencies**: [`lml/core`](../core/README.md)
- **System libraries**: `kernel32.lib`, `user32.lib`, `advapi32.lib`, `shcore.lib`, `dwmapi.lib`

## Key Types & APIs

- **Types**: `%struct.LmlRect`, `%struct.LmlPoint`, `%struct.LmlWorkArea`
- **Process**: `@lml_single_instance_acquire`, `@lml_single_instance_release`, `@lml_trim_working_set`, `@lml_bring_to_foreground`
- **DPI & Placement**: `@lml_enable_per_monitor_dpi`, `@lml_system_scale`, `@lml_icon_sizes`, `@lml_work_area_for_point`, `@lml_work_area_near_cursor`, `@lml_place_shift_into`, `@lml_place_center`, `@lml_place_near_point`
- **Theme & DWM**: `@lml_theme_apps_dark`, `@lml_theme_system_dark`, `@lml_theme_accent_rgb`, `@lml_theme_set_menu_dark` (dark `uxtheme` context menus), `@lml_dwm_apply_window`
- **Startup & Input**: `@lml_startup_is_enabled`, `@lml_startup_set_enabled`, `@lml_key_is_down`, `@lml_point_in_rect`, `@lml_cursor_in_rect`

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.
