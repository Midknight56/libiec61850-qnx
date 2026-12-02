#!/usr/bin/env bash
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root" || exit 1
export FOUNDATION_WORK=${FOUNDATION_WORK:-$HOME/lane5/foundation-12}
export GUEST_PREFIX=${GUEST_PREFIX:-l5-f12}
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
    source scripts/run-two-guests.sh
    [[ $GUEST_PREFIX =~ ^[a-z0-9][a-z0-9-]{0,28}$ ]] || return 2
    exec 8>"$work/$GUEST_PREFIX.lock"
    flock -n 8 || { echo "$GUEST_PREFIX is in use" >&2; return 1; }
    started=()
    capture_pid=
    cleanup_bus() {
        local status=$? name
        if [[ -n $capture_pid ]]; then
            kill -INT "$capture_pid" 2>/dev/null || true
            wait "$capture_pid" 2>/dev/null || true
        fi
        for name in "${started[@]}"; do qvm down "$name" || status=1; done
        exit "$status"
    }
    trap cleanup_bus EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    publisher=$GUEST_PREFIX-1
    subscriber=$GUEST_PREFIX-2
    examples=$work/build-x86_64/examples
    for example in goose_publisher goose_subscriber; do
        test -x "$examples/$example/${example}_example"
    done
    start_guest "$publisher" --mem 2G --cpus 2 --bus2
    pub_card=$(print_bus_card "$publisher")
    start_guest "$subscriber" --mem 2G --cpus 2 --bus2
    sub_card=$(print_bus_card "$subscriber")
    # The card helper prints NAME second card IFACE (MAC).
    read -r _ _ _ pub_if pub_mac <<<"$pub_card"
    read -r _ _ _ sub_if _ <<<"$sub_card"
    pub_mac=${pub_mac:1:-1}
    bus_address() { qvm info "$1" | awk '$1 == "bus2=multicast" { print $2 }'; }
    bus=$(bus_address "$publisher")
    [[ $bus == *:* && $bus == "$(bus_address "$subscriber")" ]]
    qvm put "$publisher" "$examples/goose_publisher/goose_publisher_example" /tmp/
    qvm put "$subscriber" "$examples/goose_subscriber/goose_subscriber_example" /tmp/
    qvm sudo "$subscriber" "/tmp/goose_subscriber_example $sub_if </dev/null >/tmp/gate-subscriber.log 2>&1 &"
    python3 -B host/busdump/busdump.py "$results/bus.pcap" --group "${bus%:*}" --port "${bus##*:}" \
        --timeout 12 --ethertype GOOSE >"$results/capture.log" 2>&1 &
    capture_pid=$!
    for attempt in {1..50}; do
        grep -qx Listening "$results/capture.log" && break
        sleep 0.1
    done
    grep -qx Listening "$results/capture.log" || { cat "$results/capture.log"; return 1; }
    timeout 30 qvm sudo "$publisher" "/tmp/goose_publisher_example $pub_if"
    wait "$capture_pid"
    capture_pid=
    qvm get "$subscriber" /tmp/gate-subscriber.log "$results"
    bash tests/probes/12-C3/test.sh "$results/gate-subscriber.log"
    {
        printf 'gocbRef\tstNum\tsqNum\tnumDatSetEntries\tinteger\tbinary_time\tboolean\n'
        for sequence in 0 1 2; do
            printf 'simpleIOGenericIO/LLN0$GO$gcbAnalogValues\t1\t%s\t3\t1234,5678\t000000000000\t\n' "$sequence"
        done
        printf 'simpleIOGenericIO/LLN0$GO$gcbAnalogValues\t1\t3\t4\t1234,5678\t000000000000\t1\n'
    } >"$results/bus-expected.tsv"
    bash host/busdump/decode_check.sh "$results/bus.pcap" "$results/bus-expected.tsv" "$pub_mac"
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
if [[ ${1:-} == --bus && $# == 2 ]]; then
    results=$2
    bus_exchange
    exit $?
fi
results=$(mktemp -d "$work/gate.XXXXXX") || exit 1
printf '| Test | Check | Result |\n| --- | --- | --- |\n'
gate_case T1 'Build before and after the port' build_check
gate_case T0 'Start a fresh server and read its model' guest_read
# T2 uses the same client exchange as T0. Require its final success marker.
gate_case T2 'Read a measurement and receive a report' grep -Fx \
    'PASS: Linux client read the guest measurement and received its report' "$results/client.txt"
gate_case T3 'Exchange and decode raw frames' bash "$root/scripts/gate.sh" --bus "$results"
gate_package T4 'Build and exercise the example set' scripts/examples-on-qnx.sh bash scripts/examples-on-qnx.sh
gate_case T5 'Check relay settings and fault rules' make -C tests/host/relay OUT="$work/relay-core" test
gate_package T6 'Receive all planted trips and stay quiet without faults' tests/target/relay/test.sh bash tests/target/relay/test.sh
gate_package T7 'Deliver trips during load and restart' tests/target/relay/load-driver.sh bash tests/target/load/test.sh
gate_package T8 'Check the page and settings helper' tests/host/page/Makefile make -C tests/host/page test
printf '%d of 9 rows red. Logs in %s\n' "$red" "$results"
(( red == 0 ))
