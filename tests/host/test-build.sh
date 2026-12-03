#!/usr/bin/env bash
# T1 compares the unmodified build diagnostics with the port of the same tag.
set -eo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
work=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/foundation-12}
pin=6e7a603c771d6124cd3cafea7ec38b7e0f2e7aaf
mkdir -p "$work"
case ${1:-} in
    before)
        src=$work/baseline
        if [[ ! -e "$src" ]]; then
            git clone --quiet --depth 1 --branch v1.6.2.1 https://github.com/mz-automation/libiec61850.git "$src"
        fi
        [[ $(git -C "$src" rev-parse HEAD) == "$pin" && -z $(git -C "$src" status --porcelain) ]]
        source "$HOME/qnx800/qnxsdp-env.sh" >/dev/null
        cmake -G Ninja -S "$src" -B "$work/build-before" -DCMAKE_SYSTEM_NAME=QNX \
            -DCMAKE_SYSTEM_PROCESSOR=x86_64 -DCMAKE_C_COMPILER=qcc -DCMAKE_CXX_COMPILER=q++ \
            -DCMAKE_C_COMPILER_TARGET=gcc_ntox86_64 -DCMAKE_CXX_COMPILER_TARGET=gcc_ntox86_64 \
            -DBUILD_TESTS=OFF >"$work/configure-before.log" 2>&1
        cmake --build "$work/build-before" --parallel 2 --target hal -- -k 0
        ;;
    after)
        bash "$root/scripts/build.sh" all
        bash "$root/scripts/build.sh" configure aarch64
        test -s "$work/build-x86_64/src/libiec61850.a"
        test -s "$work/build-x86_64/src/libiec61850.so"
        test -x "$work/build-x86_64/examples/server_example_basic_io/server_example_basic_io"
        test -x "$work/build-host/examples/iec61850_client_example1/iec61850_client_example1"
        echo "PASS: x86_64 library and examples, Linux client, aarch64 configuration"
        ;;
    *) echo "usage: $0 before|after" >&2; exit 2 ;;
esac
