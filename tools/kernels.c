// Host-only ABI calls, with inputs varied inside each timing loop.
#include "microbench.h"
#include <math.h>
typedef float f4 __attribute__((vector_size(16)));
struct rng {
  uint64_t state, increment;
};
extern void lml_rng_set_sequence(struct rng *, uint64_t, uint64_t);
extern uint32_t lml_rng_uniform_u32(struct rng *);
extern float lml_expf(float), lml_logf(float);
extern f4 lml_exp4f(f4);
extern uint16_t lml_f32_to_half(float);
static inline float input(size_t i) {
  return (float)(i & 4095) * 0x1p-10f - 2.0f;
}
static double random_u32(size_t n) {
  struct rng r;
  lml_rng_set_sequence(&r, 54, 42);
  uint64_t sum = 0;
  for (size_t i = 0; i < n; i++)
    sum += lml_rng_uniform_u32(&r);
  return (double)sum;
}
static double exp1(size_t n) {
  double sum = 0;
  for (size_t i = 0; i < n; i++)
    sum += lml_expf(input(i));
  return sum;
}
static double log1(size_t n) {
  double sum = 0;
  for (size_t i = 0; i < n; i++)
    sum += lml_logf(2.5f + input(i));
  return sum;
}
static double exp4(size_t n) {
  double sum = 0;
  for (size_t i = 0; i < n; i++) {
    size_t k = 4 * i;
    f4 v = lml_exp4f((f4){input(k), input(k + 1), input(k + 2), input(k + 3)});
    sum += (double)v[0] + v[1] + v[2] + v[3];
  }
  return sum;
}
static double half(size_t n) {
  uint64_t sum = 0;
  for (size_t i = 0; i < n; i++)
    sum += lml_f32_to_half(input(i));
  return (double)sum;
}
int check_results(void) {
  struct rng r;
  lml_rng_set_sequence(&r, 54, 42);
  return lml_rng_uniform_u32(&r) == 0xa15c02b7u && lml_expf(0) == 1 &&
         lml_logf(1) == 0 && lml_f32_to_half(1) == 0x3c00 &&
         fabs(exp4(256) - exp1(1024)) < 0.0001;
}
const struct kernel kernels[] = {{"rng_uniform_u32", 1u << 24, random_u32},
                                 {"expf", 1u << 22, exp1},
                                 {"logf", 1u << 22, log1},
                                 {"exp4f", 1u << 20, exp4},
                                 {"f32_to_half", 1u << 23, half}};
const size_t num_kernels = sizeof(kernels) / sizeof(kernels[0]);
