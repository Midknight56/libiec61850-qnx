#!/usr/bin/env bash
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root" || exit 1
work=${FOUNDATION_WORK:-$HOME/lane5/foundation-12}
mkdir -p "$work" || exit 1
results=$(mktemp -d "$work/gate.XXXXXX") || exit 1
red=0
gate_case() {
    local id=$1 title=$2 message
    shift 2
    if "$@" >"$results/$id.log" 2>&1; then
        printf '| %s | %s | PASS |\n' "$id" "$title"
    else
        red=$((red + 1))
        message=$(tail -1 "$results/$id.log")
        printf '| %s | %s | FAIL |\n' "$id" "$title"
        printf '%s: %s (see %s/%s.log)\n' "$id" "$message" "$results" "$id" >&2
    fi
}
gate_todo() {
    printf '| %s | %s | RED (planned) |\n' "$1" "$2"
    red=$((red + 1))
}
build_check() {
    if bash tests/host/test-build.sh before >"$results/before.log" 2>&1; then return 1; fi
    grep -Fq 'linux/filter.h: No such file' "$results/before.log" &&
        grep -Fq 'linux/version.h: No such file' "$results/before.log" &&
        bash tests/host/test-build.sh after
}
guest_read() {
    bash scripts/skeleton.sh >"$results/client.txt" || { cat "$results/client.txt"; return 1; }
    cat "$results/client.txt"
    cp "$results/client.txt" evidence/skeleton.txt
}
printf '| Test | Check | Result |\n| --- | --- | --- |\n'
gate_case T1 'Build before and after the port' build_check
gate_case T0 'Start a fresh server and read its model' guest_read
# T2 uses the same client exchange as T0. Require its final success marker.
gate_case T2 'Read a measurement and receive a report' grep -Fx \
    'PASS: Linux client read the guest measurement and received its report' "$results/client.txt"
gate_todo T3 'Exchange and decode raw frames'
gate_todo T4 'Build and exercise the example set'
gate_todo T5 'Check relay settings and fault rules'
gate_todo T6 'Receive all planted trips and stay quiet without faults'
gate_todo T7 'Deliver trips during load and restart'
gate_todo T8 'Check the page and settings helper'
printf '%d of 9 rows red. Logs in %s\n' "$red" "$results"
(( red == 0 ))
