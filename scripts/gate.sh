#!/usr/bin/env bash
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root" || exit 1
export FOUNDATION_WORK=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/foundation-12}
export GUEST_PREFIX=${GUEST_PREFIX:-iec-f12}
work=$FOUNDATION_WORK
mkdir -p "$work" || exit 1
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
}
bus_exchange() (
    set -euo pipefail
    export TSHARK=${TSHARK:-tshark}
    local_version=$("$TSHARK" --version | sed -n '1s/.* \([0-9]\+\.[0-9]\+\.[0-9]\+\).*/\1/p')
    if [[ -z $local_version ]] || ! dpkg --compare-versions "$local_version" ge 4.2.3; then
        echo 'T3 needs tshark 4.2.3 or newer. See build-files/ports/libiec61850/README.md.'
        return 1
    fi
    python3 -B -m unittest discover -s host/busdump/tests
    ethernet=$results/ethernet
    bash tests/target/ethernet/test.sh "$ethernet"
    control='simpleIOGenericIO/LLN0$GO$gcbAnalogValues'
    pub_mac=$(awk -F '\t' -v control="$control" '$4 == control { print $1; exit }' "$ethernet/sender.tsv")
    {
        printf 'gocbRef\tstNum\tsqNum\tnumDatSetEntries\tinteger\tbinary_time\tboolean\n'
        for sequence in 0 1 2; do
            printf 'simpleIOGenericIO/LLN0$GO$gcbAnalogValues\t1\t%s\t3\t1234,5678\t000000000000\t\n' "$sequence"
        done
        printf 'simpleIOGenericIO/LLN0$GO$gcbAnalogValues\t1\t3\t4\t1234,5678\t000000000000\t1\n'
    } >"$results/bus-expected.tsv"
    bash host/busdump/decode_check.sh "$ethernet/bus.pcap" "$results/bus-expected.tsv" "$pub_mac"
)
gate_package() {
    local id=$1 title=$2 entry=$3
    shift 3
    if [[ -f $entry ]]; then
        gate_case "$id" "$title" "$@"
    else
        gate_todo "$id" "$title"
    fi
}
secure_link() (
    export FOUNDATION_WORK
    FOUNDATION_WORK=$(mktemp -d "$results/secure-link.XXXXXX") || exit 1
    bash "$root/scripts/examples-on-qnx.sh" --tls "$FOUNDATION_WORK/logs"
)
if [[ ${1:-} == --bus && $# == 2 ]]; then
    results=$2
    bus_exchange
    exit $?
fi
results=$(mktemp -d "$work/gate.XXXXXX") || exit 1
printf '| Test | Check | Result |\n| --- | --- | --- |\n'
if [[ ${1:-} == --tls-only && $# == 1 ]]; then
    gate_case T9 'Verify the secure link' secure_link
    (( red == 0 ))
    exit $?
fi
gate_case T1 'Build before and after the port' build_check
gate_case T0 'Start a fresh server and read its model' guest_read
if [[ -f tests/target/transport/test.sh ]]; then
    gate_case T2 'Check transport, worker threads and time calls' bash tests/target/transport/test.sh
else
    gate_case T2 'Read a measurement and receive a report' grep -Fx \
        'PASS: Linux client read the guest measurement and received its report' "$results/client.txt"
fi
gate_package T3 'Exchange and decode raw frames' tests/target/ethernet/test.sh bash "$root/scripts/gate.sh" --bus "$results"
gate_package T4 'Build and exercise the example set' scripts/examples-on-qnx.sh bash scripts/examples-on-qnx.sh
gate_case T5 'Check relay settings and fault rules' make -C tests/host/relay OUT="$work/relay-core" test
gate_package T6 'Receive all planted trips and stay quiet without faults' tests/target/relay/test.sh bash tests/target/relay/test.sh
# T7 measures timing. Set TIMING_LOCK to a lock file to keep other timing runs off the PC while it runs.
gate_package T7 'Deliver trips during load and restart' tests/target/relay/load-driver.sh ${TIMING_LOCK:+flock "$TIMING_LOCK"} bash tests/target/load/test.sh
gate_package T8 'Check the page and settings helper' tests/host/page/Makefile make -C tests/host/page OUT="$work/page" test
gate_case T9 'Verify the secure link' secure_link
printf '%d of 10 rows red. Logs in %s\n' "$red" "$results"
(( red == 0 ))
