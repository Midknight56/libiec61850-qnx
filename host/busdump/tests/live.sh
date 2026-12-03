#!/usr/bin/env bash
set -euo pipefail
# Use this repository's own guest manager first.
PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)/tools:$PATH"

tool=$(cd -- "$(dirname -- "$0")/.." && pwd)
probe="$tool/../../tests/probes/12-C3"
work="$HOME/build/libiec61850-qnx/sol-d"
build="$work/build/examples"
mkdir -p "$work"
output=$(mktemp -d "$work/busdump-live.XXXXXX")
publisher=iec-d-1
subscriber=iec-d-2
publisher_example="$build/goose_publisher/goose_publisher_example"
subscriber_example="$build/goose_subscriber/goose_subscriber_example"
guests=()
capture_pid=
export QVM_TIMEOUT=20

echo "Logs and capture: $output"
if [[ ! -x $publisher_example || ! -x $subscriber_example ]]; then
    bash "$probe/build.sh" >"$output/build.log" 2>&1
fi

cleanup() {
    local status=$? guest
    if [[ -n $capture_pid ]]; then
        kill -INT "$capture_pid" 2>/dev/null || true
        wait "$capture_pid" 2>/dev/null || true
    fi
    for guest in "${guests[@]}"; do
        qvm down "$guest"
    done
    if (( ${#guests[@]} )); then
        qvm list >"$output/guests-after.log"
        for guest in "${guests[@]}"; do
            if ! awk -v guest="$guest" '$1 == guest && $2 == "inactive" { found = 1 }
                END { exit !found }' "$output/guests-after.log"; then
                echo "Could not confirm $guest is inactive" >&2
                status=1
            fi
        done
    fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

start_guest() {
    local name=$1 attempt log="$output/$1-start.log"
    for attempt in {0..15}; do
        if qvm up "$name" --bus2 >"$log" 2>&1; then
            guests+=("$name")
            return
        fi
        if ! grep -Fq 'limit reached: 10 machines are up' "$log"; then
            if qvm list | awk -v guest="$name" '$1 == guest && $2 == "active" { found = 1 }
                END { exit !found }' && ! grep -Fq 'is already up' "$log"; then
                guests+=("$name")
            fi
            echo "Could not start $name. See $log" >&2
            return 1
        fi
        if (( attempt == 15 )); then
            echo "All 10 guest slots stayed in use. See $log" >&2
            return 1
        fi
        echo "All 10 guest slots are in use. Retrying $name in two minutes."
        sleep 120
    done
}

bus_mac() {
    sed -n 's/.*second card, mac \([^)]*\)).*/\1/p' "$output/$1-info.log"
}

bus_interface() {
    awk -v mac="$1" '
        /^[^[:space:]]/ { iface = $1; sub(/:$/, "", iface) }
        $1 == "ether" && $2 == mac { print iface; found = 1 }
        END { exit !found }
    ' "$2"
}

for guest in "$publisher" "$subscriber"; do
    start_guest "$guest"
    qvm info "$guest" >"$output/$guest-info.log"
    qvm ssh "$guest" 'ifconfig -a' >"$output/$guest-network.log" 2>&1
done
publisher_mac=$(bus_mac "$publisher")
publisher_if=$(bus_interface "$publisher_mac" "$output/$publisher-network.log")
subscriber_if=$(bus_interface "$(bus_mac "$subscriber")" "$output/$subscriber-network.log")
bus=$(awk '$1 == "bus2=multicast" { print $2 }' "$output/$publisher-info.log")
subscriber_bus=$(awk '$1 == "bus2=multicast" { print $2 }' "$output/$subscriber-info.log")
if [[ -z $bus || $bus != "$subscriber_bus" ]]; then
    echo "The two guests need the same multicast address and port" >&2
    exit 1
fi

qvm sudo "$publisher" "ifconfig $publisher_if up"
qvm sudo "$subscriber" "ifconfig $subscriber_if up"
qvm put "$publisher" "$publisher_example" /tmp/
qvm put "$subscriber" "$subscriber_example" /tmp/
qvm sudo "$subscriber" "/tmp/goose_subscriber_example $subscriber_if </dev/null >/tmp/busdump-subscriber.log 2>&1 & echo \$! >/tmp/busdump-subscriber.pid"

python3 "$tool/busdump.py" "$output/bus.pcap" --group "${bus%:*}" --port "${bus##*:}" \
    --timeout 12 --ethertype GOOSE >"$output/capture.log" 2>&1 &
capture_pid=$!
for attempt in {1..50}; do
    if grep -qx Listening "$output/capture.log"; then
        break
    fi
    sleep 0.1
done
if ! grep -qx Listening "$output/capture.log"; then
    cat "$output/capture.log" >&2
    exit 1
fi
qvm sudo "$publisher" "/tmp/goose_publisher_example $publisher_if" >"$output/publisher.log" 2>&1
wait "$capture_pid"
capture_pid=
qvm sudo "$subscriber" 'kill -s INT $(cat /tmp/busdump-subscriber.pid)'
qvm get "$subscriber" /tmp/busdump-subscriber.log "$output"
bash "$probe/test.sh" "$output/busdump-subscriber.log"

{
    printf 'gocbRef\tstNum\tsqNum\tnumDatSetEntries\tinteger\tbinary_time\tboolean\n'
    for sequence in 0 1 2; do
        printf 'simpleIOGenericIO/LLN0$GO$gcbAnalogValues\t1\t%s\t3\t1234,5678\t000000000000\t\n' "$sequence"
    done
    printf 'simpleIOGenericIO/LLN0$GO$gcbAnalogValues\t1\t3\t4\t1234,5678\t000000000000\t1\n'
} >"$output/expected.tsv"

bash "$tool/decode_check.sh" "$output/bus.pcap" "$output/expected.tsv" "$publisher_mac"
