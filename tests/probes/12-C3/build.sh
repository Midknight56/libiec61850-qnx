#!/usr/bin/env bash
set -eo pipefail

probe=$(cd -- "$(dirname -- "$0")" && pwd)
work=$HOME/build/libiec61850-qnx/sol-d
tag=v1.6.2.1
mkdir -p "$work"
if [[ ! -d "$work/upstream/.git" ]]; then
    git clone --depth 1 --branch "$tag" https://github.com/mz-automation/libiec61850.git "$work/upstream"
fi

source_dir=$work/source
mkdir -p "$source_dir"
git -C "$work/upstream" archive "$tag" | tar -x -C "$source_dir"

sed -i 's/MATCHES "FreeBSD"/MATCHES "FreeBSD|QNX"/' "$source_dir/hal/CMakeLists.txt"
sed -i -e 's/-lpthread/-lsocket/' -e '/^[[:space:]]*-lrt[[:space:]]*$/d' "$source_dir/hal/CMakeLists.txt"
sed -i -e '/^[[:space:]]*-lpthread[[:space:]]*$/d' -e '/^[[:space:]]*-lrt[[:space:]]*$/d' "$source_dir/src/CMakeLists.txt"
sed -i 's/\bPOLL_IN\b/POLLIN/g' "$source_dir/hal/socket/bsd/socket_bsd.c"
sed -i -e '/^#include <dirent.h>/a\#include <fcntl.h>' \
    -e '/if (dir->d_type == DT_DIR)/i\                struct stat entry;' \
    "$source_dir/hal/filesystem/linux/file_provider_linux.c"
sed -i 's/dir->d_type == DT_DIR/fstatat(dirfd(directory->handle), dir->d_name, \&entry, AT_SYMLINK_NOFOLLOW) == 0 \&\& S_ISDIR(entry.st_mode)/' \
    "$source_dir/hal/filesystem/linux/file_provider_linux.c"
patch -d "$source_dir" -p1 < "$probe/ethernet-bsd.patch"

source "$HOME/qnx800/qnxsdp-env.sh"
cmake -S "$source_dir" -B "$work/build" \
    -DCMAKE_SYSTEM_NAME=QNX \
    -DCMAKE_C_COMPILER=qcc -DCMAKE_C_COMPILER_TARGET=gcc_ntox86_64 \
    -DCMAKE_CXX_COMPILER=q++ -DCMAKE_CXX_COMPILER_TARGET=gcc_ntox86_64 \
    -DBUILD_TESTS=OFF -DBUILD_EXAMPLES=ON
cmake --build "$work/build" --parallel 4 --target goose_publisher_example goose_subscriber_example
