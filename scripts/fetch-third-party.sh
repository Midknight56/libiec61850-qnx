#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd -P)
work=$(realpath -m "${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/12-i}")
src=$(realpath -m "$work/_upstream/libiec61850")
cache=$(realpath -m "$work/archives")
for path in "$work" "$src" "$cache"; do
    if [[ $path == "$root" || $path == "$root/"* ]]; then
        echo "Use a work directory outside the project tree." >&2
        exit 1
    fi
done
for path in "$work" "${src%/*}" "$cache"; do
    while [[ $path != / && -n $path ]]; do
        if [[ -e $path/.git || -L $path/.git ]]; then
            echo "Use a work directory outside any Git checkout." >&2
            exit 1
        fi
        path=${path%/*}
    done
done

mkdir -p "$cache"
exec 8>"$work/third-party.lock"
flock 8
bash "$root/scripts/fetch-upstream.sh" "$src"
third_party=$src/third_party
if [[ $(realpath -m "$third_party/mbedtls") != "$third_party/mbedtls" ]]; then
    echo "Use an upstream tree with its own dependency directories." >&2
    exit 1
fi

stage=$(mktemp -d "$work/third-party.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
fetch() {
    local url=$1 hash=$2 file=$3
    if [[ ! -f $cache/$file ]]; then
        curl --fail --location --silent --show-error --retry 2 \
            --proto '=https' --proto-redir '=https' -o "$stage/$file" "$url"
        printf '%s  %s\n' "$hash" "$stage/$file" | sha256sum --check --status
        mv -- "$stage/$file" "$cache/$file"
    fi
    printf '%s  %s\n' "$hash" "$cache/$file" | sha256sum --check
}

install_source() {
    local prepared=$1 target=$2
    if [[ -e $target || -L $target ]]; then
        if [[ -L $target ]] || ! diff -qr --no-dereference -- "$prepared" "$target"; then
            echo "Existing source differs at $target. Use a clean work directory." >&2
            return 1
        fi
    else
        mv -T -- "$prepared" "$target"
    fi
}

mbedtls=mbedtls-3.6.0.tar.gz
sqlite=sqlite-amalgamation-3460100.zip
fetch https://github.com/Mbed-TLS/mbedtls/archive/refs/tags/v3.6.0.tar.gz \
    32c500e73ee878e193e7d66bf5e4c34fb42bb968a6c9f9488aa466b16f6f3bff "$mbedtls"
fetch https://www.sqlite.org/2024/sqlite-amalgamation-3460100.zip \
    77823cb110929c2bcb0f5d48e4833b5c59a8a6e40cdea3936b99e199dbbe5784 "$sqlite"

tar -xzf "$cache/$mbedtls" -C "$stage" --no-same-owner
mkdir "$stage/sqlite"
unzip -q -j "$cache/$sqlite" 'sqlite-amalgamation-3460100/sqlite3.c' \
    'sqlite-amalgamation-3460100/sqlite3.h' -d "$stage/sqlite"

install_source "$stage/mbedtls-3.6.0" "$third_party/mbedtls/mbedtls-3.6.0"
install_source "$stage/sqlite" "$third_party/sqlite"
