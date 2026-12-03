#!/usr/bin/env bash
set -euo pipefail

probe=$(cd -- "$(dirname -- "$0")" && pwd)
build=$HOME/build/libiec61850-qnx/sol-d/build

if [[ $# == 0 ]]; then
    bash "$probe/build.sh"
    for example in goose_publisher goose_subscriber; do
        binary="$build/examples/$example/${example}_example"
        test -x "$binary"
        file "$binary" | grep -E 'ELF 64-bit.*x86-64.*ldqnx'
    done
    echo 'PASS: both QNX GOOSE examples built'
else
    awk '
        /GOOSE event:/ { sequence = 0; valid = 0 }
        /stNum: 1 sqNum: 0$/ { sequence = 1 }
        /message is valid$/ { valid = 1 }
        /allData: .*1234.*5678/ && sequence && valid { received = 1 }
        END { exit !received }
    ' "$1"
    echo 'PASS: subscriber received the first valid message and both integers'
fi
