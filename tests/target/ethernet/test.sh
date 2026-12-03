#!/usr/bin/env bash
set -euo pipefail
# Use this repository's own guest manager first.
PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)/tools:$PATH"

root=$(cd -- "$(dirname -- "$0")/../../.." && pwd)
export FOUNDATION_WORK=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/12-b}
export GUEST_PREFIX=${GUEST_PREFIX:-iec-12-b}
export QVM_TIMEOUT=${QVM_TIMEOUT:-30}
publisher=$GUEST_PREFIX-1
subscriber=$GUEST_PREFIX-2
control='simpleIOGenericIO/LLN0$GO$gcbAnalogValues'
pair=$root/scripts/run-two-guests.sh
tshark=${TSHARK:-tshark}

check_receipts() {
    awk '
        function check_event() {
            if (event && (sequence != event - 1 || valid != (event < 4) || !values))
                bad = 1
        }
        /^GOOSE event:$/ {
            check_event()
            event++
            sequence = valid = -1
            values = 0
        }
        /^  stNum: 1 sqNum: [0-3]$/ { sequence = $NF }
        /^  message is valid$/ { valid = 1 }
        /^  message is INVALID$/ { valid = 0 }
        /^  allData: \{1234,19840101000000\.000Z,5678\}$/ { values = 1 }
        END { check_event(); exit (event != 4 || bad) }
    ' "$1"
}

check_sender() {
    awk -F '\t' -v mac="$2" -v control="$control" '
        $4 != control { next }
        tolower($1) != tolower(mac) { bad = 1; next }
        $2 != "0x8100" || $3 != "0x88b8" || $5 != 1 || $6 != count ||
            $7 != (count < 3 ? 3 : 4) { bad = 1 }
        { count++ }
        END { exit (count != 4 || bad) }
    ' "$1"
}

if (( $# > 1 )); then
    echo "usage: $0 [log directory]" >&2
    exit 2
fi
mkdir -p "$FOUNDATION_WORK"
exec 7>"$FOUNDATION_WORK/ethernet.lock"
flock -n 7 || { echo 'An Ethernet test is already using this work directory' >&2; exit 1; }
output=${1:-$(mktemp -d "$FOUNDATION_WORK/ethernet.XXXXXX")}
mkdir -p "$output"
printf 'Ethernet test logs in %s\n' "$output"

capture_pid=
cleanup() {
    local status=$?
    if [[ -n $capture_pid ]]; then
        kill "$capture_pid" 2>/dev/null || true
        wait "$capture_pid" 2>/dev/null || true
    fi
    bash "$pair" --down || status=1
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

command -v "$tshark" >/dev/null || { echo 'Tshark is required to match the publisher and tag' >&2; exit 1; }
bash "$root/scripts/build.sh" configure >"$output/build.log" 2>&1
source "$HOME/qnx800/qnxsdp-env.sh" >/dev/null
build=$FOUNDATION_WORK/build-x86_64
cmake --build "$build" --parallel "${BUILD_JOBS:-2}" \
    --target goose_publisher_example goose_subscriber_example >>"$output/build.log" 2>&1

bash "$pair" >"$output/cards.log"
publisher_card=$(awk -v guest="$publisher" '$1 == guest { print $4 }' "$output/cards.log")
subscriber_card=$(awk -v guest="$subscriber" '$1 == guest { print $4 }' "$output/cards.log")
publisher_mac=$(qvm info "$publisher" | sed -n 's/^bus2=.*second card, mac \([^)]*\)).*/\1/p')
[[ $publisher_card =~ ^[a-zA-Z0-9_]+$ && $subscriber_card =~ ^[a-zA-Z0-9_]+$ ]]
[[ $publisher_mac =~ ^([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}$ ]]
qvm put "$publisher" "$build/examples/goose_publisher/goose_publisher_example" /tmp/
qvm put "$subscriber" "$build/examples/goose_subscriber/goose_subscriber_example" /tmp/

python3 "$root/tests/probes/12-C4/capture.py" "$output/bus.pcap" --timeout 15 \
    >"$output/capture.log" 2>&1 &
capture_pid=$!
for attempt in {1..50}; do
    if grep -qx Listening "$output/capture.log"; then
        break
    fi
    kill -0 "$capture_pid" 2>/dev/null || break
    sleep 0.1
done
grep -qx Listening "$output/capture.log" || { cat "$output/capture.log" >&2; exit 1; }

qvm sudo "$subscriber" "/tmp/goose_subscriber_example $subscriber_card </dev/null >/tmp/ethernet.log 2>&1 & echo \$! >/tmp/ethernet.pid"
sleep 1
qvm sudo "$publisher" "/tmp/goose_publisher_example $publisher_card" >"$output/publisher.log" 2>&1
qvm sudo "$subscriber" 'kill -s INT $(cat /tmp/ethernet.pid) 2>/dev/null || true'
wait "$capture_pid" || true
capture_pid=
qvm get "$subscriber" /tmp/ethernet.log "$output"

if ! check_receipts "$output/ethernet.log"; then
    grep -F 'Error opening BPF file handle!' "$output/publisher.log" || true
    echo 'FAIL: expected three valid receipts and one rejected dataset from the subscriber'
    exit 1
fi

"$tshark" -n -r "$output/bus.pcap" -Y goose -T fields -E occurrence=f \
    -e eth.src -e eth.type -e vlan.etype -e goose.gocbRef -e goose.stNum -e goose.sqNum \
    -e goose.numDatSetEntries >"$output/sender.tsv" 2>"$output/tshark.log"
if ! check_sender "$output/sender.tsv" "$publisher_mac"; then
    echo 'FAIL: expected four tagged messages for this sender and control reference'
    exit 1
fi
printf 'PASS: tagged messages from %s for %s\n' "$publisher_mac" "$control"
echo 'PASS: subscriber accepted sequences 0 to 2 with 1234 and 5678 and rejected sequence 3 with an extra value'
