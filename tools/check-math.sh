#!/bin/sh
# Optional Linux x86-64 maintainer test; never part of an LML package.
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
tmp=$(mktemp -d build/math.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
# Do not interpose core's standalone memcpy/memset/memmove on the oracle.
llvm-extract --delete --func=memcpy --func=memset --func=memmove core/core.ll -o "$tmp/core.bc"
clang -std=c17 -O2 -Werror -Wall -Wextra -Wno-override-module -ffp-contract=off -fno-builtin-fma -fno-builtin-fmaf \
    tools/math_reference.c tools/math_reference.ll math/*.ll core/fmt.ll "$tmp/core.bc" \
    core/core_linux.ll core/core_linux_x64.ll -lmpfr -lgmp -lm -o "$tmp/check"
"$tmp/check" "$@"
