# lml/gfx

Portable software SDF 2D canvas and color math, with Windows GDI double-buffering and multi-DPI font rendering.

- **Spec**: `github:lml-pkg/lml-std@main#gfx`
- **Platforms**: Windows, Linux, macOS (`gfx_canvas.ll`); Windows adds `gfx_win.ll` (`gdi32.lib`, `user32.lib`)
- **Dependencies**: [`lml/core`](../core/README.md)

## Portable Canvas (`gfx_canvas.ll`)

- **Type**: `%struct.LmlCanvas = { ptr, i32, i32, i32, i32, i32, i32, i32 }` (`pixels`, `w`, `h`, `stride`, clip rect)
- **Color & sRGB**: `@lml_color_to_colorref`, `@lml_color_scaled`, `@lml_color_over`, `@lml_blend_pixel`, `@lml_srgb_linear`, `@lml_relative_luminance`
- **Drawing**: `@lml_rounded_box_sdf`, `@lml_canvas_init`, `@lml_canvas_set_clip`, `@lml_canvas_reset_clip`, `@lml_canvas_clear`, `@lml_canvas_fill_rect`, `@lml_canvas_fill_rrect`, `@lml_canvas_stroke_rrect`, `@lml_canvas_fill_circle`, `@lml_canvas_stroke_circle`

## Windows GDI Backend (`gfx_win.ll`)

- **Types**: `%struct.LmlDib`, `%struct.LmlFontSpec`, `%struct.LmlFontSet`, `%struct.LmlFontCache`
- **32-bit top-down DIB**: `@lml_dib_init`, `@lml_dib_destroy`, `@lml_dib_ensure`, `@lml_dib_begin_canvas`, `@lml_dib_present`
- **Fonts & ClearType text**: `@lml_icon_font_family`, `@lml_font_create`, `@lml_font_cache_init` / `_destroy` / `_get`, `@lml_measure_text`, `@lml_draw_text`, `@lml_draw_glyph`

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.
