#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
export FOUNDATION_WORK="$HOME/build/libiec61850-qnx/12-g"
work=$FOUNDATION_WORK
model=${1:?Give the local model file}
completion=${2:?Give the local completion program}
state=$(mktemp -d "$work/model-smoke.XXXXXX")
make -C tests/host/relay relay-check OUT="$work"

check_sentence() {
    local sentence=$1
    local status=0
    printf '\nRequest: %s\nCandidate:\n' "$sentence"
    unshare -Urn python3 demo/ai/settings.py --checker "$work/relay-check" \
        --state "$state" --model "$model" --completion "$completion" \
        --show-candidate --sentence "$sentence" 2>"$state/errors.txt" || status=$?
    printf '\nChecker result:\n'
    cat "$state/result.txt"
    if (( status > 1 )); then
        cat "$state/errors.txt" >&2
        return "$status"
    fi
}

check_sentence "Trip if current is over 600 A for 100 ms"
check_sentence "Trip over 750 A after 250 ms with hysteresis of 30 A"
check_sentence "Trip over 11000 A after 100 ms with hysteresis of 20 A"
