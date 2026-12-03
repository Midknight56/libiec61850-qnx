#!/usr/bin/env bash
set -euo pipefail
# Use this repository's own guest manager first.
PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)/tools:$PATH"

probe=$(cd -- "$(dirname -- "$0")" && pwd)
build=$HOME/build/libiec61850-qnx/sol-d/build/examples
output=${1:?give a log directory on the WSL disk}
publisher=iec-d-1
subscriber=iec-d-2
mkdir -p "$output"

bus_mac() {
    qvm info "$1" | sed -n 's/.*second card, mac \([^)]*\)).*/\1/p'
}

bus_interface() {
    awk -v mac="$1" '
        /^[^[:space:]]/ { iface = $1; sub(/:$/, "", iface) }
        $1 == "ether" && $2 == mac { print iface; found = 1 }
        END { exit !found }
    ' "$2"
}

for guest in "$publisher" "$subscriber"; do
    qvm ssh "$guest" 'ifconfig -a; ls -l /dev/bpf*' >"$output/$guest-network.log" 2>&1
done
publisher_mac=$(bus_mac "$publisher")
publisher_if=$(bus_interface "$publisher_mac" "$output/$publisher-network.log")
subscriber_if=$(bus_interface "$(bus_mac "$subscriber")" "$output/$subscriber-network.log")
printf '%s %s %s\n' "$publisher" "$publisher_if" "$publisher_mac"
printf '%s %s\n' "$subscriber" "$subscriber_if"

qvm sudo "$publisher" "ifconfig $publisher_if up"
qvm sudo "$subscriber" "ifconfig $subscriber_if up"
qvm put "$publisher" "$build/goose_publisher/goose_publisher_example" /tmp/
qvm put "$subscriber" "$build/goose_subscriber/goose_subscriber_example" /tmp/

stop_subscriber() {
    qvm sudo "$subscriber" 'kill -s INT $(cat /tmp/c3-subscriber.pid)' 2>/dev/null || true
}

trap stop_subscriber EXIT
qvm sudo "$subscriber" "/tmp/goose_subscriber_example $subscriber_if </dev/null >/tmp/c3-subscriber.log 2>&1 & echo \$! >/tmp/c3-subscriber.pid"
python3 "$probe/../12-C4/capture.py" "$output/bus.pcap" --timeout 12 \
    >"$output/capture.log" 2>&1 &
capture_pid=$!

for attempt in {1..50}; do
    if grep -qx Listening "$output/capture.log"; then
        break
    fi
    sleep 0.1
done
if grep -qx Listening "$output/capture.log"; then
    qvm sudo "$publisher" "/tmp/goose_publisher_example $publisher_if" >"$output/publisher.log" 2>&1 || true
fi

wait "$capture_pid" || true
stop_subscriber
trap - EXIT
qvm get "$subscriber" /tmp/c3-subscriber.log "$output"

c3=0
c4=0
bash "$probe/test.sh" "$output/c3-subscriber.log" | tee "$output/c3-result.log" || c3=$?
bash "$probe/../12-C4/check_goose.sh" "$output/bus.pcap" "$publisher_mac" \
    | tee "$output/c4-result.log" || c4=$?
printf 'C3 exit %s, C4 exit %s\n' "$c3" "$c4"
exit "$((c3 != 0 || c4 != 0))"
