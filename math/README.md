# lml/math

Cross-platform zero-CRT / zero-libc IEEE-754 math library in pure LLVM IR.

- **Spec**: `github:lml-pkg/lml-std@main#math`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`), macOS (`arm64`)
- **Dependencies**: none (pure portable IR; avoids `@llvm.sin`/`cos`/`exp`/`log`/`pow`/`floor`/`ceil` calls that lower to libc/libm)

## Key APIs

- **Double precision (`libm_f64.ll`)**: `@lml_trunc`, `@lml_floor`, `@lml_ceil`, `@lml_rint`, `@lml_ldexp`, `@lml_exp`, `@lml_exp2`, `@lml_expm1`, `@lml_log`, `@lml_log2`, `@lml_log1p`, `@lml_sincos`, `@lml_sin`, `@lml_cos`, `@lml_tan`, `@lml_atan`, `@lml_atan2`, `@lml_asin`, `@lml_acos`, `@lml_sinh`, `@lml_cosh`, `@lml_tanh`, `@lml_fmod`, `@lml_hypot`, `@lml_pow`, `@lml_cbrt`, `@lml_erf`
- **Single precision (`libm_f32.ll`)**: `@lml_floorf`, `@lml_ceilf`, `@lml_sinf`, `@lml_cosf`, `@lml_sincosf`, `@lml_tanf`, `@lml_asinf`, `@lml_acosf`, `@lml_atanf`, `@lml_atan2f`, `@lml_expf`, `@lml_exp2f`, `@lml_expm1f`, `@lml_logf`, `@lml_log2f`, `@lml_log1pf`, `@lml_powf`, `@lml_cbrtf`, `@lml_hypotf`, `@lml_fmodf`, `@lml_frexpf`, `@lml_ldexpf`, `@lml_sinhf`, `@lml_coshf`, `@lml_tanhf`, `@lml_erff`, `@lml_erfinvf` (clamps inputs to `[-0.99999, 0.99999]` following pbrt-v4 `ErfInv`, returning finite values at `±1` rather than `±Inf`/`NaN`), `@lml_fast_expf`
- **4-wide SIMD `<4 x float>` (`libm_f32.ll`)**: `@lml_exp4f`, `@lml_log4f`, `@lml_fast_exp4f`, `@lml_fast_log4f`, `@lml_pow4f`, `@lml_sincos4f`
- **IEEE-754 binary16, transfer & numerical helpers (`float_bits.ll`)**: `@lml_half_to_f32`, `@lml_f32_to_half`, `@lml_next_float_up`, `@lml_next_float_down`, `@lml_lerpf`, `@lml_safe_sqrtf`, `@lml_safe_asinf`, `@lml_safe_acosf`, `@lml_diff_of_products`, `@lml_sum_of_products`, `@lml_quadratic`, `@lml_find_interval_f32`, `@lml_srgb_to_linear`, `@lml_linear_to_srgb`

## Accuracy and edge cases

The kernels assume round-to-nearest, ties-to-even and gradual underflow.

- `expf`, `exp4f`, `log2f`, `sincos4f`, `tanf`, `atan2f` and `erfinvf` target at most 1 ULP. For `erfinvf` the reference uses the clamped input.
- `fast_expf` and `fast_exp4f` use split scaling for exponents from −150 through 128. They preserve subnormal results down to the binary32 rounding threshold near −103.97208.
- `fast_log4f` shares the `log4f` kernel. Its absolute error bound is `3.82e-6` for positive finite inputs, including subnormals and final binary32 rounding. Both signed zeros give −∞, +∞ gives +∞, and negative inputs and NaNs give NaN.
- `pow4f` accepts nonnegative bases. Odd integer exponents preserve the sign of −0, including a result of −∞ for negative odd exponents.
- `quadratic` returns zero and leaves both outputs untouched for non-finite coefficients or roots that are non-finite after conversion to binary32.

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.

### Conservative binary32 bounds

`lml_{add,sub,mul,div}_round_{up,down}(float, float)` evaluates in binary32
then steps **one representable value** outward, even for exact results. This is
not a change to the hardware rounding mode. NaNs propagate, outward infinities
stay infinite, inward infinities step to the largest finite magnitude, and
either signed zero steps to the appropriate signed minimum subnormal.

`lml_interval_from_error(v, error)` requires nonnegative absolute error;
zero error preserves both copies of `v` exactly, including negative zero.
`lml_interval_add`, `lml_interval_sub`, `lml_interval_mul` operate on ordered
closed pairs `{float low, float high}`. Multiplication considers all four
corners. Undefined operations (e.g. zero times infinity) produce NaN bounds,
not a validated enclosure. Use IEEE arithmetic without fast-math or FTZ.
