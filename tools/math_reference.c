// Independent test oracle, not linked into the library or the bootstrap.
#include <float.h>
#include <math.h>
#include <mpfr.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef float f4 __attribute__((vector_size(16)));
typedef struct {
  char *data;
  int32_t length, capacity;
} Buffer;
extern float lml_sinf(float), lml_cosf(float), lml_tanf(float), lml_expf(float),
    lml_expf_approx(float);
extern float lml_logf(float), lml_log2f(float), lml_erff(float),
    lml_erfinvf(float);
extern float lml_powf(float, float), lml_atan2f(float, float);
extern float lml_expm1f(float), lml_log1pf(float), lml_sinhf(float),
    lml_coshf(float), lml_tanhf(float);
extern float lml_hypotf(float, float), lml_ldexpf(float, int32_t);
extern float lml_half_to_f32(uint16_t);
extern uint16_t lml_f32_to_half(float);
extern f4 lml_exp4f(f4), lml_log4f(f4), lml_exp4f_approx(f4),
    lml_pow4f_nonnegative_base(f4, f4);
extern void lml_sincos4f(f4, f4 *, f4 *);
extern int lml_parse_f32(const char *, const char **, float *);
extern int lml_parse_f64(const char *, const char **, double *);
extern void lml_buf_init(Buffer *), lml_buf_clear(Buffer *),
    lml_buf_free(Buffer *);
extern void lml_fmt_f64_general(Buffer *, double, int32_t);

static uint32_t bits(float x) {
  uint32_t u;
  memcpy(&u, &x, 4);
  return u;
}
static float fp(uint32_t u) {
  float x;
  memcpy(&x, &u, 4);
  return x;
}
static uint32_t key(float x) {
  uint32_t u = bits(x);
  return u >> 31 ? ~u : u ^ 0x80000000u;
}
static uint32_t distance(float a, float b) {
  if (isnan(a) && isnan(b))
    return 0;
  if (bits(a) == bits(b))
    return 0;
  if (!isfinite(a) || !isfinite(b))
    return UINT32_MAX;
  uint32_t i = key(a), j = key(b);
  return i > j ? i - j : j - i;
}
static uint32_t state = 0xc0ffee;
static uint32_t word(void) {
  state ^= state << 13;
  state ^= state >> 17;
  state ^= state << 5;
  return state;
}
static unsigned failures;
static void bad(const char *name, float x, float y, float got, float want) {
  if (failures++ < 8)
    fprintf(stderr, "%s(%a,%a): %a expected %a\n", name, x, y, got, want);
}
static void half(void) {
  for (uint32_t h = 0; h < 65536; ++h) {
    unsigned e = (h >> 10) & 31, m = h & 1023;
    float want = e == 31 ? (m ? NAN : INFINITY)
                         : ldexpf(e ? 1024 + m : m, e ? (int)e - 25 : -24);
    if (h >> 15)
      want = -want;
    float x = lml_half_to_f32(h);
    // Preserve NaN sign and payload on round-trip, quiet signaling NaNs.
    if (distance(x, want) || lml_f32_to_half(x) != (isnan(want) ? h | 512 : h))
      bad("half", h, 0, x, want);
  }
  // All positive finite bin boundaries, including the overflow tie, and
  // mirrors.
  for (unsigned h = 0; h < 0x7c00; ++h) {
    float left = lml_half_to_f32(h);
    float right = h == 0x7bff ? 65536 : lml_half_to_f32(h + 1);
    float mid = (left + right) * 0.5f;
    float samples[3] = {nextafterf(mid, 0), mid, nextafterf(mid, INFINITY)};
    for (unsigned sign = 0; sign <= 1; ++sign)
      for (unsigned i = 0; i < 3; ++i) {
        float x = sign ? -samples[i] : samples[i];
        unsigned want = (sign << 15) | (h + (i == 1 ? h & 1 : i == 2));
        unsigned got = lml_f32_to_half(x);
        if (got != want)
          bad("round-half", x, h, got, want);
      }
  }
  puts("binary16: 65536 decode + round-trip patterns and 190464 midpoint "
       "probes");
}
static void decimals(unsigned n) {
  Buffer b;
  lml_buf_init(&b);
  char buf[64];
  const char *end;
  for (unsigned i = 0; i < n; ++i) {
    uint32_t u = word();
    if ((u & 0x7f800000) == 0x7f800000)
      u ^= 0x00800000;
    float x = fp(u), a = 0;
    uint64_t raw = (uint64_t)word() << 32;
    raw |= word();
    if ((raw >> 52 & 2047) == 2047)
      raw ^= UINT64_C(1) << 52;
    double y, d = 0;
    memcpy(&y, &raw, 8);
    snprintf(buf, sizeof(buf), "%.9g", x);
    if (!lml_parse_f32(buf, &end, &a) || *end || bits(a) != bits(x))
      bad("decimal32", x, 0, a, x);
    snprintf(buf, sizeof(buf), "%.17g", y);
    if (!lml_parse_f64(buf, &end, &d) || *end || memcmp(&d, &y, 8))
      if (failures++ < 8)
        fprintf(stderr, "decimal64(%s): %a expected %a\n", buf, d, y);
    // General formatting supports 15 significant digits, sufficient to
    // round-trip binary32 but NOT all binary64 inputs.
    lml_buf_clear(&b);
    lml_fmt_f64_general(&b, x, 9);
    if (!b.length || !lml_parse_f32(b.data, &end, &a) || *end ||
        bits(x) != bits(a))
      bad("general9", x, 0, a, x);
  }
  lml_buf_free(&b);
  printf("decimal: %u each for binary32/binary64 parsing and general9 "
         "round-trip\n",
         n);
}

typedef struct {
  const char *name;
  unsigned limit, count, worst;
  float x, y;
} Stat;
#define STAT(id, bound) static Stat id = {.name = #id, .limit = bound}
static void compare(Stat *stat, float x, float y, float value, float ref) {
  unsigned ulp = distance(value, ref);
  ++stat->count;
  if (ulp > stat->worst) {
    stat->worst = ulp;
    stat->x = x;
    stat->y = y;
  }
  if (ulp > stat->limit || (value == 0 && ref == 0 && bits(value) != bits(ref)))
    bad(stat->name, x, y, value, ref);
}
static mpfr_t a, b, r;
#define R MPFR_RNDN
static float unary(int (*fn)(mpfr_ptr, mpfr_srcptr, mpfr_rnd_t), float x) {
  mpfr_set_flt(a, x, R);
  fn(r, a, R);
  return mpfr_get_flt(r, R);
}
static float binary(int (*fn)(mpfr_ptr, mpfr_srcptr, mpfr_srcptr, mpfr_rnd_t),
                    float x, float y) {
  mpfr_set_flt(a, x, R);
  mpfr_set_flt(b, y, R);
  fn(r, a, b, R);
  return mpfr_get_flt(r, R);
}
// Binary search over ordered positive binary32 encodings using MPFR erf.
// Test the midpoint of the final adjacent floats to round the inverse.
static float inverse(float x) {
  if (x == 0)
    return x;
  mpfr_set_flt(a, fminf(fabsf(x), 0x1.fffffep-1f), R);
  uint32_t lo = 0, hi = bits(4.0f);
  while (hi - lo > 1) {
    uint32_t mid = lo + (hi - lo) / 2;
    mpfr_set_flt(b, fp(mid), R);
    mpfr_erf(r, b, R);
    if (mpfr_cmp(r, a) < 0)
      lo = mid;
    else
      hi = mid;
  }
  mpfr_set_d(b, 0.5 * ((double)fp(lo) + fp(hi)), R);
  mpfr_erf(r, b, R);
  int cmp = mpfr_cmp(r, a);
  return copysignf(fp(cmp > 0 || (!cmp && !(lo & 1)) ? lo : hi), x);
}

STAT(sine, 1);
STAT(cosine, 1);
STAT(tangent, 1);
STAT(exponential, 1);
STAT(logarithm, 1);
STAT(log2x, 1);
STAT(arctan, 1);
STAT(power, 1);
STAT(error_fn, 1);
STAT(inverse_erf, 1);
STAT(sin4, 1);
STAT(cos4, 1);
STAT(exp4, 1);
STAT(pow4, 1);
STAT(expm1x, 1);
STAT(log1px, 1);
STAT(hypotxy, 1);
STAT(sinhx, 1);
STAT(coshx, 1);
STAT(tanhx, 1);
STAT(ldexpx, 0);
STAT(approx_lanes, 0);
static Stat *stats[] = {&sine,   &cosine,  &tangent, &exponential, &logarithm,
                        &log2x,  &arctan,  &power,   &error_fn,    &inverse_erf,
                        &sin4,   &cos4,    &exp4,    &pow4,        &expm1x,
                        &log1px, &hypotxy, &sinhx,   &coshx,       &tanhx,
                        &ldexpx, &approx_lanes};
static unsigned lane_diff[5];
static double max_log4_error;
static void group(f4 values, f4 exponents) {
  f4 positive, ss, cc;
  for (int j = 0; j < 4; ++j)
    positive[j] = fabsf(values[j]);
  f4 ee = lml_exp4f(values), ll = lml_log4f(values),
     ap = lml_exp4f_approx(values);
  f4 pp = lml_pow4f_nonnegative_base(positive, exponents);
  lml_sincos4f(values, &ss, &cc);
  for (int j = 0; j < 4; ++j) {
    float x = values[j], y = exponents[j];
    float s = unary(mpfr_sin, x), c = unary(mpfr_cos, x),
          e = unary(mpfr_exp, x);
    float p = binary(mpfr_pow, fabsf(x), y);
    float ls = lml_sinf(x), lc = lml_cosf(x), le = lml_expf(x),
          lp = lml_powf(fabsf(x), y), lg = lml_logf(x);
    compare(&sine, x, 0, ls, s);
    compare(&cosine, x, 0, lc, c);
    compare(&tangent, x, 0, lml_tanf(x), unary(mpfr_tan, x));
    compare(&exponential, x, 0, le, e);
    compare(&log2x, x, 0, lml_log2f(x), unary(mpfr_log2, x));
    compare(&arctan, x, y, lml_atan2f(x, y), binary(mpfr_atan2, x, y));
    compare(&power, fabsf(x), y, lp, p);
    compare(&power, -fabsf(x), y, lml_powf(-fabsf(x), y),
            binary(mpfr_pow, -fabsf(x), y));
    compare(&error_fn, x, 0, lml_erff(x), unary(mpfr_erf, x));
    compare(&expm1x, x, 0, lml_expm1f(x), unary(mpfr_expm1, x));
    compare(&log1px, x, 0, lml_log1pf(x), unary(mpfr_log1p, x));
    compare(&hypotxy, x, y, lml_hypotf(x, y), binary(mpfr_hypot, x, y));
    compare(&sinhx, x, 0, lml_sinhf(x), unary(mpfr_sinh, x));
    compare(&coshx, x, 0, lml_coshf(x), unary(mpfr_cosh, x));
    compare(&tanhx, x, 0, lml_tanhf(x), unary(mpfr_tanh, x));
    compare(&sin4, x, 0, ss[j], s);
    compare(&cos4, x, 0, cc[j], c);
    compare(&exp4, x, 0, ee[j], e);
    compare(&pow4, x, y, pp[j], p);
    compare(&approx_lanes, x, 0, ap[j], lml_expf_approx(x));
    float log_ref = unary(mpfr_log, x);
    compare(&logarithm, x, 0, lg, log_ref);
    if (isfinite(log_ref)) {
      double err = fabs((double)ll[j] - mpfr_get_d(r, R));
      if (!isfinite(err) || err > 3.82e-6)
        bad("log4", x, 0, ll[j], log_ref);
      if (err > max_log4_error)
        max_log4_error = err;
    } else if (distance(ll[j], log_ref))
      bad("log4 special", x, 0, ll[j], log_ref);
    float scalar[] = {ls, lc, le, lg, lp},
          lanes[] = {ss[j], cc[j], ee[j], ll[j], pp[j]};
    for (int k = 0; k < 5; ++k)
      lane_diff[k] += distance(scalar[k], lanes[k]) != 0;
  }
}
static void extra_edges(void) {
  // Targeted IEEE-754 edge cases for the 10 optimized FP32 kernels.
  const float edge_vals[] = {0.0f, -0.0f, INFINITY, -INFINITY, NAN,
                             FLT_TRUE_MIN, -FLT_TRUE_MIN, FLT_MIN, -FLT_MIN,
                             FLT_MAX, -FLT_MAX, 1.0f, -1.0f, -0.99999994f,
                             88.7228317f, 88.7228394f, -103.972076f, -103.972084f,
                             89.4159851f, 89.4159927f, -89.4159851f, -89.4159927f,
                             -17.3286781f, -17.3286800f, 9.0109129f, 9.0109138f,
                             -9.0109129f, -9.0109138f, 0x1p-12f, -0x1p-12f,
                             0x1p-25f, -0x1p-25f, 0.34657356f, -0.34657356f};
  const int32_t exps[] = {-1000, -300, -150, -149, -126, -1, 0, 1, 3, 127, 150, 300, 1000};
  const size_t nv = sizeof(edge_vals) / sizeof(*edge_vals);
  for (size_t i = 0; i < nv; ++i) {
    float x = edge_vals[i];
    compare(&exponential, x, 0, lml_expf(x), unary(mpfr_exp, x));
    compare(&expm1x, x, 0, lml_expm1f(x), unary(mpfr_expm1, x));
    compare(&log2x, x, 0, lml_log2f(x), unary(mpfr_log2, x));
    compare(&log1px, x, 0, lml_log1pf(x), unary(mpfr_log1p, x));
    compare(&sinhx, x, 0, lml_sinhf(x), unary(mpfr_sinh, x));
    compare(&coshx, x, 0, lml_coshf(x), unary(mpfr_cosh, x));
    compare(&tanhx, x, 0, lml_tanhf(x), unary(mpfr_tanh, x));
    for (size_t k = 0; k < sizeof(exps) / sizeof(*exps); ++k)
      compare(&ldexpx, x, (float)exps[k], lml_ldexpf(x, exps[k]), ldexpf(x, exps[k]));
  }
  const float pair_vals[] = {0.0f, -0.0f, 1.0f, -1.0f, INFINITY, -INFINITY, NAN,
                             FLT_TRUE_MIN, -FLT_TRUE_MIN, FLT_MAX, -FLT_MAX,
                             3.0f, -4.0f, 1e20f, -1e20f};
  const size_t np = sizeof(pair_vals) / sizeof(*pair_vals);
  for (size_t i = 0; i < np; ++i)
    for (size_t j = 0; j < np; ++j) {
      float x = pair_vals[i], y = pair_vals[j];
      compare(&arctan, x, y, lml_atan2f(x, y), binary(mpfr_atan2, x, y));
      compare(&hypotxy, x, y, lml_hypotf(x, y), binary(mpfr_hypot, x, y));
    }
}
extern double lml_exp(double), lml_log(double);
extern void check_math4(const double *, double *, double *);

static uint64_t bits64(double x) {
  uint64_t u;
  memcpy(&u, &x, sizeof u);
  return u;
}

extern float lml_lerpf(float, float, float);
extern double lml_lerp_f64(double, double, double);

static void check_lerp(mpfr_t exact, int width, double t, double x, double y) {
  int inexact = mpfr_set_d(exact, y, MPFR_RNDN);
  inexact |= mpfr_sub_d(exact, exact, x, MPFR_RNDN);
  inexact |= mpfr_mul_d(exact, exact, t, MPFR_RNDN);
  inexact |= mpfr_add_d(exact, exact, x, MPFR_RNDN);
  double want = width == 32 ? mpfr_get_flt(exact, MPFR_RNDN)
                            : mpfr_get_d(exact, MPFR_RNDN);
  double got = width == 32 ? lml_lerpf(t, x, y) : lml_lerp_f64(t, x, y);
  if ((inexact || bits64(got) != bits64(want)) && failures++ < 8)
    fprintf(stderr, "lerp%d(%a,%a,%a): %a expected %a (inexact=%d)\n",
            width, t, x, y, got, want, inexact);
}

static void interpolation(void) {
  // A binary64 product can span bits 2^-2148 through 2^2047.
  // Round only once, including when a tiny endpoint breaks a tie.
  mpfr_t exact;
  mpfr_init2(exact, 4300);
  for (int s = -1; s <= 1; s += 2) {
    // 31 * 1082401 = 2^25 - 1, so t*y is the binary32 overflow midpoint.
    for (int k = -4; k <= 123; ++k) {
      float t = ldexpf(31, k), y = ldexpf(1082401, 103 - k);
      check_lerp(exact, 32, t, s * FLT_TRUE_MIN, y);
      check_lerp(exact, 32, -t, s, -y);
    }
    // (2^27 - 1) * (2^27 + 1) gives the corresponding binary64 case.
    for (int k = 2; k <= 1023; ++k) {
      double t = ldexp(0x1.ffffffcp-1, k);
      double y = ldexp(0x1.0000002p0, 1024 - k);
      check_lerp(exact, 64, t, s * DBL_TRUE_MIN, y);
      check_lerp(exact, 64, -t, s, -y);
    }
    // Move the same near-cancellation through normal and subnormal results.
    for (int k = -1020; k <= 970; ++k) {
      double x = ldexp(s * 0x1.ffffffffffffdp-1, k);
      double y = ldexp(s * 0x1.7fffffffffffep52, k);
      check_lerp(exact, 64, -0x1.5555555555556p-53, x, y);
    }
  }
  mpfr_clear(exact);
}

// Check exact scalar equivalence independently of the MPFR error bound.
static void packed64(unsigned per) {
  uint64_t worst[2] = {0};
  const double edge[][4] = {
      {0, -0.0, INFINITY, -INFINITY}, {NAN, -1, DBL_TRUE_MIN, DBL_MAX},
      // Pre-vectorization log also differed by two ULP on these inputs.
      {0x1.7c70091000001p+0, 0x1.669b4ec000001p-1, DBL_MIN, -DBL_TRUE_MIN},
      {1, nextafter(1, 0), nextafter(1, 2), nextafter(DBL_MIN, 0)},
      {0x1.62e42fefa39efp+9, -0x1.74910d52d3052p+9, -744, -708},
      {0x1.62e42fefa39f0p+9, -0x1.74910d52d3051p+9, -746, 710}};
  unsigned count = 0;
  for (int i = -(int)(sizeof edge / sizeof *edge); i < (int)(512 * per); ++i) {
    double x[4], e[4], l[4];
    if (i < 0) {
      memcpy(x, edge[-1 - i], sizeof x);
    } else {
      double t = i < 4096 ? (i - 2048) * 0x1.62e42fefa39efp-2
                          : (double)word() * 0x1p-32 * 1456 - 746;
      x[0] = t;
      x[1] = nextafter(t, -INFINITY);
      x[2] = nextafter(t, INFINITY);
      x[3] = ldexp(1.0 + (double)word() * 0x1p-32, (i % 2098) - 1074);
    }
    check_math4(x, e, l);
    for (int j = 0; j < 4; ++j) {
      ++count;
      for (int op = 0; op < 2; ++op) {
        double y = op ? l[j] : e[j];
        double scalar = op ? lml_log(x[j]) : lml_exp(x[j]);
        mpfr_set_d(a, x[j], MPFR_RNDN);
        (op ? mpfr_log : mpfr_exp)(r, a, MPFR_RNDN);
        double ref = mpfr_get_d(r, MPFR_RNDN);
        uint64_t p = bits64(y), q = bits64(ref);
        uint64_t d = p > q ? p - q : q - p;
        if (isnan(y) && isnan(ref))
          d = 0;
        else if ((!isfinite(y) || !isfinite(ref) || y == 0 || ref == 0) && p != q)
          d = UINT64_MAX;
        if (d > worst[op])
          worst[op] = d;
        if (p != bits64(scalar) || d > (op ? 2u : 1u)) {
          if (failures++ < 8)
            fprintf(stderr, "%s4(%a): %a scalar=%a reference=%a\n",
                    op ? "log" : "exp", x[j], y, scalar, ref);
        }
      }
    }
  }
  printf("FP64 lanes=%u max_ulp exp4=%llu log4=%llu\n", count,
         (unsigned long long)worst[0], (unsigned long long)worst[1]);
}

// Use a single exact operation in MPFR. Even DBL_MAX squared plus
// DBL_TRUE_MIN and the reverse scale gap fit in 3328 bits.
static void fused(unsigned per) {
  mpfr_t x, y, z, value;
  mpfr_inits2(3328, x, y, z, value, (mpfr_ptr)0);
  unsigned count = 2048 * per;
  for (int width = 32; width <= 64; width += 32) {
    for (unsigned i = 0; i < count; ++i) {
      double args[3];
      for (unsigned k = 0; k < 3; ++k) {
        if (width == 32) {
          args[k] = fp(word());
        } else {
          uint64_t raw = word();
          raw = (raw << 32) | word();
          memcpy(&args[k], &raw, sizeof raw);
        }
      }
      // Force near cancellation for a third of the cases and exercise
      // low-bit rounding decisions with a tiny addend in another third.
      if (i % 3 == 1)
        args[2] = width == 32 ? -(float)(args[0] * args[1]) : -args[0] * args[1];
      if (i % 3 == 2)
        args[2] = copysign(width == 32 ? FLT_TRUE_MIN : DBL_TRUE_MIN, args[2]);
      mpfr_set_d(x, args[0], MPFR_RNDN);
      mpfr_set_d(y, args[1], MPFR_RNDN);
      mpfr_set_d(z, args[2], MPFR_RNDN);
      int rounded = mpfr_fma(value, x, y, z, MPFR_RNDN);
      double want = width == 32 ? mpfr_get_flt(value, MPFR_RNDN)
                                : mpfr_get_d(value, MPFR_RNDN);
      double got = width == 32 ? fmaf(args[0], args[1], args[2])
                               : fma(args[0], args[1], args[2]);
      if ((rounded || (isnan(want) ? !isnan(got) : bits64(want) != bits64(got)))
          && failures++ < 8)
        fprintf(stderr, "fma%d(%a,%a,%a): %a expected %a\n",
                width, args[0], args[1], args[2], got, want);
    }
    printf("fma%d: %u MPFR cases\n", width, count);
  }
  mpfr_clears(x, y, z, value, (mpfr_ptr)0);
}

int main(int argc, char **argv) {
  if (argc > 2 || (argc == 2 && strcmp(argv[1], "--deep"))) {
    fputs("usage: check-math.sh [--deep]\n", stderr);
    return 2;
  }
  unsigned per = argc == 2 ? 128 : 8;
  mpfr_inits2(192, a, b, r, (mpfr_ptr)0);
  printf("MPFR %s at %ld bits, seed=0xc0ffee\n", mpfr_get_version(),
         (long)mpfr_get_prec(a));
  half();
  decimals(512 * per);
  extra_edges();
  const f4 special[] = {{0, -0.0f, INFINITY, -INFINITY},
                        {NAN, -1, 1, FLT_MAX},
                        {-FLT_MIN, FLT_MIN, FLT_TRUE_MIN, -FLT_TRUE_MIN},
                        {88.72284f, -103.97208f, -90, 88},
                        {0.99999994f, 1.00000012f, 8192, -8192}};
  for (size_t i = 0; i < sizeof(special) / sizeof(*special); ++i)
    group(special[i], (f4){-1, 2, 0.5f, 0});
  for (unsigned e = 0; e < 255; ++e)
    for (unsigned i = 0; i < per; ++i) {
      uint32_t u = (e << 23) | (word() & 0x7fffff);
      float x = fp(u), y = 0.25f * ((int)(word() % 65) - 32);
      uint32_t lo = i ? word() & 0x7fffff : 0;
      uint32_t hi = i ? word() & 0x7fffff : 0x7fffff;
      group((f4){x, -x, fp((e << 23) | lo), fp((e << 23) | hi)},
            (f4){y, -y, 3, -2});
    }
  for (unsigned i = 0; i <= 128 * per; ++i) {
    float x = 2.0f * i / (128 * per) - 1;
    compare(&inverse_erf, x, 0, lml_erfinvf(x), inverse(x));
  }
  for (size_t i = 0; i < sizeof(stats) / sizeof(*stats); ++i) {
    Stat *s = stats[i];
    printf("%-14s %8u max_ulp=%u x=%a y=%a\n", s->name, s->count, s->worst,
           s->x, s->y);
  }
  printf("log4 max_abs=%.10g; unequal SIMD vs scalar (sin/cos/exp/log/pow): "
         "%u/%u/%u/%u/%u\n",
         max_log4_error, lane_diff[0], lane_diff[1], lane_diff[2], lane_diff[3],
         lane_diff[4]);
  interpolation();
  packed64(per);
  fused(per);
  mpfr_clears(a, b, r, (mpfr_ptr)0);
  mpfr_free_cache();
  printf("violations: %u\n", failures);
  return failures ? 1 : 0;
}
