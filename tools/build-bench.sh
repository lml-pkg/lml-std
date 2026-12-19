#!/bin/sh
# Linux host-side throughput tool. No timed execution during the build.
set -eu
cd "$(dirname "$0")/.."
runner=${LML_DIR:-../lml}/tools
mkdir -p build
clang -std=c17 -O3 -ffp-contract=off -Wall -Wextra -Werror -Wno-override-module \
    -ffunction-sections -fdata-sections -Wl,--gc-sections -pthread -I"$runner" \
    "$runner/microbench.c" tools/kernels.c core/rng.ll math/*.ll -lm -o build/microbench
