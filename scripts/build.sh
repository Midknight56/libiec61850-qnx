#!/usr/bin/env bash
set -eo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
work=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/foundation-12}
src=$work/_upstream/libiec61850
mode=${1:-all}
arch=${2:-x86_64}
jobs=${BUILD_JOBS:-2}
case $mode in all|host|qnx|configure) ;; *) echo "usage: $0 [all|host|qnx|configure] [x86_64|aarch64]" >&2; exit 2 ;; esac
case $arch in x86_64|aarch64) ;; *) echo "Unknown CPU: $arch" >&2; exit 2 ;; esac
bash "$root/scripts/fetch-upstream.sh" "$src"
options=(-G Ninja -DBUILD_TESTS=OFF -DBUILD_EXAMPLES=ON)
if [[ $mode != host ]]; then
    if [[ -z ${QNX_TARGET:-} ]]; then source "$HOME/qnx800/qnxsdp-env.sh" >/dev/null; fi
    dir=$work/build-$arch
    cmake -S "$src" -B "$dir" "${options[@]}" -DQNX_ARCH="$arch" \
        -DCMAKE_TOOLCHAIN_FILE="$root/cmake/qnx.toolchain.cmake"
    if [[ $mode != configure ]]; then
        cmake --build "$dir" --parallel "$jobs" --target iec61850 iec61850-shared examples/all
    fi
fi
if [[ $mode == host || $mode == all ]]; then
    dir=$work/build-host
    cmake -S "$src" -B "$dir" "${options[@]}" -DCMAKE_C_COMPILER=gcc -DCMAKE_CXX_COMPILER=g++
    cmake --build "$dir" --parallel "$jobs" --target iec61850_client_example1
    make -C "$root/tests/host" OUT="$work/build-tests" test
fi
