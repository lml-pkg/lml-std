# lml/math

Cross-platform zero-CRT / zero-libc IEEE-754 math library in pure LLVM IR.

- **Spec**: `github:lml-pkg/lml-std@main#math`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`), macOS (`arm64`)
- **Dependencies**: none (pure portable IR; avoids `@llvm.sin`/`cos`/`exp`/`log`/`pow`/`floor`/`ceil` calls that lower to libc/libm)

## Compiler runtime

LLVM 23 can lower a fused multiply-add or an integral rounding intrinsic to a function call on a baseline CPU. The package includes hidden, zero-CRT definitions for `fma`, `floor`, `ceil`, `trunc`, `roundeven` and their `float` variants in `compiler_rt.ll`. Use LLVM intrinsics at the call site so targets with native instructions can still use them. The helpers use the default IEEE rounding mode and do not maintain floating-point exception flags or NaN payloads. The fused operation retains the full product and rounds once to the requested precision, including subnormal results.

## Key APIs

- **Double precision (`libm_f64.ll`)**: `@lml_trunc`, `@lml_floor`, `@lml_ceil`, `@lml_rint`, `@lml_ldexp`, `@lml_exp`, `@lml_exp2`, `@lml_expm1`, `@lml_log`, `@lml_log2`, `@lml_log1p`, `@lml_sincos`, `@lml_sin`, `@lml_cos`, `@lml_tan`, `@lml_atan`, `@lml_atan2`, `@lml_asin`, `@lml_acos`, `@lml_sinh`, `@lml_cosh`, `@lml_tanh`, `@lml_fmod`, `@lml_hypot`, `@lml_pow`, `@lml_cbrt`, `@lml_erf`
- **Single precision (`libm_f32.ll`)**: `@lml_floorf`, `@lml_ceilf`, `@lml_sinf`, `@lml_cosf`, `@lml_sincosf`, `@lml_tanf`, `@lml_asinf`, `@lml_acosf`, `@lml_atanf`, `@lml_atan2f`, `@lml_expf`, `@lml_exp2f`, `@lml_expm1f`, `@lml_logf`, `@lml_log2f`, `@lml_log1pf`, `@lml_powf`, `@lml_cbrtf`, `@lml_hypotf`, `@lml_fmodf`, `@lml_frexpf`, `@lml_ldexpf`, `@lml_sinhf`, `@lml_coshf`, `@lml_tanhf`, `@lml_erff`, `@lml_erfinvf` (clamps inputs to `[-0.99999, 0.99999]` following pbrt-v4 `ErfInv`, returning finite values at `±1` rather than `±Inf`/`NaN`), `@lml_expf_approx`
- **4-wide SIMD `<4 x double>` (`libm_f64.ll`)**: `@lml_exp4`, `@lml_log4`
- **4-wide SIMD `<4 x float>` (`libm_f32.ll`)**: `@lml_exp4f`, `@lml_log4f`, `@lml_exp4f_approx`, `@lml_pow4f_nonnegative_base`, `@lml_sincos4f`
- **IEEE-754 binary16, transfer & numerical helpers (`float_bits.ll`)**: `@lml_half_to_f32`, `@lml_f32_to_half`, `@lml_next_float_up`, `@lml_next_float_down`, `@lml_lerpf`, `@lml_safe_sqrtf`, `@lml_safe_asinf`, `@lml_safe_acosf`, `@lml_diff_of_products`, `@lml_sum_of_products`, `@lml_quadratic`, `@lml_find_interval_f32`, `@lml_srgb_to_linear`, `@lml_linear_to_srgb`

## Accuracy and edge cases

The kernels assume round-to-nearest, ties-to-even and gradual underflow.

- `expf`, `exp4f`, `log2f`, `sincos4f`, `tanf`, `atan2f` and `erfinvf` target at most 1 ULP. For `erfinvf` the reference uses the clamped input.
- `expf_approx` and `exp4f_approx` use split scaling for exponents from −150 through 128. They preserve subnormal results down to the binary32 rounding threshold near −103.97208.
- The absolute error bound for `log4f` is `3.82e-6` for positive finite inputs, including subnormals and final binary32 rounding. Both signed zeros give −∞, +∞ gives +∞, and negative inputs and NaNs give NaN.
- `pow4f_nonnegative_base` accepts nonnegative bases. Odd integer exponents preserve the sign of −0, including a result of −∞ for negative odd exponents.
- `lerpf` and `lerp_f64` use the endpoints exactly at 0 and 1 and extrapolate
  outside this interval. The binary32 path evaluates the products in binary64
  and recovers addition errors when they could affect rounding. The binary64
  path uses compensated arithmetic near overflow, underflow and cancellation.
  Ordinary binary64 results can still differ from a single exact rounding.
- `quadratic` returns zero and leaves both outputs untouched for non-finite coefficients or roots that are non-finite after conversion to binary32.

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.

### Conservative binary32 and binary64 bounds

The `lml_{add,sub,mul,div}_then_next_{up,down}(float, float)` functions
evaluate in binary32 and then step **one representable value** outward,
even for exact results. Append `_f64` to the scalar and interval functions
for binary64 arithmetic and `double` endpoints. The hardware rounding mode
stays unchanged. NaNs propagate, outward infinities
stay infinite, inward infinities step to the largest finite magnitude, and
either signed zero steps to the appropriate signed minimum subnormal.

`lml_interval_from_error(v, error)` requires nonnegative absolute error;
zero error preserves both copies of `v` exactly, including negative zero.
`lml_interval_add`, `lml_interval_sub`, `lml_interval_mul` operate on ordered
closed pairs `{float low, float high}`. Multiplication considers all four
corners. Undefined operations (e.g. zero times infinity) produce NaN bounds,
not a validated enclosure. Use IEEE arithmetic without fast-math or FTZ.

## Independent accuracy test

On Linux x86-64 with Clang/LLVM 23 (including `llvm-extract`), MPFR and GMP
development headers installed, run from the **repository root**:

```sh
tools/check-math.sh         # CI-sized deterministic sample
tools/check-math.sh --deep  # larger mantissa and decimal sweeps
```

The standalone test links MPFR and a host C harness. Neither the published
package nor the bootstrap depends on them. It removes standalone replacements for host memory
routines from the temporary test copy. It exercises:

- Every binary16 pattern including signed zeros and NaN quieting, plus
  below/at/above every finite rounding midpoint (both signs and overflow).
- All finite binary32 exponent buckets with seeded mantissas, powers of two,
  exceptional inputs, four-lane mixes and both signs of `powf` bases. MPFR
  uses 192 bits and round-to-nearest. Inverse erf is checked against MPFR
  `erf` by bisection over adjacent input encodings and a midpoint test.
- Binary32 and binary64 interpolation at overflow midpoints with tiny
  perturbations of either sign, and binary64 cancellation across exponents.
  This sweep uses 4,300-bit MPFR arithmetic before rounding to the result type.
- Binary64 `exp4` and `log4`: exact lane bits against the scalar kernel on
  the same target, plus independent MPFR checks (sampled maxima: 1 and 2
  ULP respectively, also measured on the original scalar implementation).
  Include the overflow boundary, subnormal inputs and outputs, signed zeros,
  infinities, NaNs and neighbors of range reduction boundaries.
- At most 1 ULP for sampled binary32 scalar and SIMD reference comparisons except
  `log4f` (absolute error `3.82e-6`) and approximate exponential (check
  vector vs scalar bits, not the accuracy of the approximation). Separate
  lane mismatch counts are not failures when both results satisfy their
  reference bounds. NaNs match by class, and zero signs are checked.
- Decimal parsing of 9/17-digit host reference strings for binary32/64
  and binary32 round-trips through `lml_fmt_f64_general` at 9 digits.

These are reproducible sample maxima, **not** proofs over all inputs.
The first few violations include hexadecimal inputs for regression tests.

### Packed arithmetic and contraction

`exp4` and `log4` use vector range reduction and the scalar Horner order.
Splitting the exponential scale into two normal powers of two leaves only
one potentially subnormal rounding. Logarithms normalize subnormals before
extracting the exponent. Neither function calls a scalar fallback.

`llvm.fmuladd` permits target-dependent contraction; it is not a guarantee of
single rounding. The baseline x86-64 target must also work without hardware
FMA or a runtime `fma` symbol. Do not contract the separate additions and
subtractions used for rounding or compensation. Inspect the final code, not
just the input vector type (see `tools/test_packed_math.py` in **lml**).

For pairs of scalar outputs prefer `lml_sincos` to independent reductions.
A four-lane binary64 sincos would also need quadrant and full-range reduction
including heterogeneous large lanes. For power, composing `exp4(y*log4(x))`
can amplify log error and misses signed zeros, negative bases and exceptional
exponents. Neither is exposed as a new vector API without a distinct domain,
measured demand and an independent accuracy suite.
