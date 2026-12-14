# lml/math

Cross-platform zero-CRT / zero-libc IEEE-754 math library in pure LLVM IR.

- **Spec**: `github:lml-pkg/lml-std@main#math`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`), macOS (`arm64`, `x86_64`)
- **Dependencies**: none (pure portable IR; avoids `@llvm.sin`/`cos`/`exp`/`log`/`pow`/`floor`/`ceil` calls that lower to libc/libm)

## Key APIs

- **Double precision (`libm_f64.ll`)**: `@lml_trunc`, `@lml_floor`, `@lml_ceil`, `@lml_rint`, `@lml_ldexp`, `@lml_exp`, `@lml_exp2`, `@lml_expm1`, `@lml_log`, `@lml_log2`, `@lml_log1p`, `@lml_sincos`, `@lml_sin`, `@lml_cos`, `@lml_tan`, `@lml_atan`, `@lml_atan2`, `@lml_asin`, `@lml_acos`, `@lml_sinh`, `@lml_cosh`, `@lml_tanh`, `@lml_fmod`, `@lml_hypot`, `@lml_pow`, `@lml_cbrt`, `@lml_erf`
- **Single precision (`libm_f32.ll`)**: `@lml_floorf`, `@lml_ceilf`, `@lml_sinf`, `@lml_cosf`, `@lml_sincosf`, `@lml_tanf`, `@lml_asinf`, `@lml_acosf`, `@lml_atanf`, `@lml_atan2f`, `@lml_expf`, `@lml_exp2f`, `@lml_expm1f`, `@lml_logf`, `@lml_log2f`, `@lml_log1pf`, `@lml_powf`, `@lml_cbrtf`, `@lml_hypotf`, `@lml_fmodf`, `@lml_frexpf`, `@lml_ldexpf`, `@lml_sinhf`, `@lml_coshf`, `@lml_tanhf`, `@lml_erff`, `@lml_erfinvf` (clamps inputs to `[-0.99999, 0.99999]` following pbrt-v4 `ErfInv`, returning finite values at `±1` rather than `±Inf`/`NaN`), `@lml_fast_expf`
- **4-wide SIMD `<4 x float>` (`libm_f32.ll`)**: `@lml_exp4f`, `@lml_log4f`, `@lml_fast_exp4f`, `@lml_fast_log4f`, `@lml_pow4f`, `@lml_sincos4f`
- **IEEE-754 binary16, transfer & numerical helpers (`float_bits.ll`)**: `@lml_half_to_f32`, `@lml_f32_to_half`, `@lml_next_float_up`, `@lml_next_float_down`, `@lml_lerpf`, `@lml_safe_sqrtf`, `@lml_safe_asinf`, `@lml_safe_acosf`, `@lml_diff_of_products`, `@lml_sum_of_products`, `@lml_quadratic`, `@lml_find_interval_f32`, `@lml_srgb_to_linear`, `@lml_linear_to_srgb`

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.
