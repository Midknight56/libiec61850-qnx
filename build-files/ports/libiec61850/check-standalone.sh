#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
scratch=$(mktemp -d /tmp/libiec61850-standalone.XXXXXX)
trap 'rm -rf -- "$scratch"' EXIT

cp -a "$here" "$scratch/port"
make -C "$scratch/port/nto-x86_64-o" FOUNDATION_WORK="$scratch/work"
test -s "$scratch/work/recipe/x86_64/src/libiec61850.a"
test -s "$scratch/work/recipe/x86_64/src/libiec61850.so"
echo "PASS: isolated port built both x86_64 libraries"

diff -r "$root/patches" "$here/patches"
diff -r "$root/qnx-hal" "$here/qnx-hal"
cmp "$root/cmake/qnx.toolchain.cmake" "$here/cmake/qnx.toolchain.cmake"
echo "PASS: port patches, hardware support and toolchain match the repository"
