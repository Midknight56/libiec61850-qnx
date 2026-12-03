#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "$0")/../../.." && pwd)
cd "$root"

# Catch any guest manager calls before they can start a guest.
qvm() { echo 'Unexpected guest manager call' >&2; exit 99; }
export -f qvm

bash -n scripts/demo.sh

expect_refusal() {
    local description=$1 prefix=$2 status=0 output
    shift 2
    output=$(GUEST_PREFIX="$prefix" bash scripts/demo.sh "$@" 2>&1) || status=$?
    if [[ $status != 2 || $output == *'Unexpected guest manager call'* ]]; then
        printf 'FAIL: %s returned %s\n%s\n' "$description" "$status" "$output" >&2
        return 1
    fi
    printf 'PASS: %s refused with exit 2\n' "$description"
}

expect_refusal 'Invalid guest prefix' 'Invalid prefix'
expect_refusal 'Unknown subcommand' iec-demo unknown
