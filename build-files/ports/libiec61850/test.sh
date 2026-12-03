#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/12-h}
make -C "$here" FOUNDATION_WORK="$work" install
pin=6e7a603c771d6124cd3cafea7ec38b7e0f2e7aaf
src=$work/recipe/upstream
[[ $(git -C "$src" rev-parse HEAD) == "$pin" ]]
for cpu in x86_64 aarch64; do
    case $cpu in
        x86_64) machine="Advanced Micro Devices X86-64" ;;
        aarch64) machine=AArch64 ;;
    esac
    dir="$work/recipe/$cpu/src"
    stage="$work/recipe/$cpu/stage/usr/local"
    test -s "$dir/libiec61850.a"
    test -s "$dir/libiec61850.so"
    test -s "$stage/include/libiec61850/iec61850_dynamic_model.h"
    cmp "$dir/libiec61850.a" "$stage/lib/libiec61850.a"
    cmp "$dir/libiec61850.so" "$stage/lib/libiec61850.so"
    readelf -h "$dir/libiec61850.so" | grep -F "Machine:" | grep -F "$machine"
    readelf -h "$dir/libiec61850.a" | awk -v machine="$machine" '
        /Machine:/ { count++; if (!index($0, machine)) wrong = 1 }
        END { exit (!count || wrong) }
    '
done
echo "PASS: pinned source built and staged static and shared libraries for both CPUs"
