#!/usr/bin/env bash
set -eo pipefail

probe=$(cd "$(dirname "$0")" && pwd)
work=$HOME/build/libiec61850-qnx/sol-c
mkdir -p "$work"
if [[ ! -d $work/upstream/.git ]]; then
    git clone --depth 1 --branch v1.6.2.1 https://github.com/mz-automation/libiec61850.git "$work/upstream"
fi
tag=$(git -C "$work/upstream" rev-parse 'v1.6.2.1^{commit}')
test "$(git -C "$work/upstream" rev-parse HEAD)" = "$tag"

mode=${1:?Usage: build.sh before|after}
source_dir=$work/upstream
test -z "$(git -C "$source_dir" status --porcelain)"
case "$mode" in
    before) ;;
    after)
        source_dir=$work/upstream-qnx
        if [[ ! -e $source_dir/.git ]]; then
            git -C "$work/upstream" worktree add --detach "$source_dir" "$tag"
        fi
        test "$(git -C "$source_dir" rev-parse HEAD)" = "$tag"
        if git -C "$source_dir" apply --ignore-space-change --check "$probe/qnx-case.patch" 2>/dev/null; then
            git -C "$source_dir" apply --ignore-space-change "$probe/qnx-case.patch"
        fi
        git -C "$source_dir" apply --ignore-space-change --reverse --check "$probe/qnx-case.patch"
        ;;
    *) exit 2 ;;
esac

source "$HOME/qnx800/qnxsdp-env.sh"
build=$work/build-qnx-$mode
cmake -S "$source_dir" -B "$build" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$probe/qcc-x86_64.cmake" \
    -DBUILD_TESTS=OFF -DBUILD_EXAMPLES=ON
cmake --build "$build" --parallel 4 --target iec61850 iec61850-shared examples/all
test -s "$build/src/libiec61850.a"
test -s "$build/src/libiec61850.so"
test -x "$build/examples/server_example_basic_io/server_example_basic_io"

targets=$(ninja -C "$build" -t targets all | awk -F ': ' '$1 ~ /^examples\// && $2 ~ /^C_EXECUTABLE_LINKER/ {print $1}')
count=0
while IFS= read -r target; do
    test -x "$build/$target"
    count=$((count + 1))
done <<< "$targets"
printf 'Built %d example programs.\n' "$count"
