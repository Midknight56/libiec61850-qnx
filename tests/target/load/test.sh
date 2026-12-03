#!/usr/bin/env bash
set -euo pipefail
# Use this repository's own guest manager first.
PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)/tools:$PATH"
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
record=false
if [[ ${1:-} == --record ]]; then record=true; shift; fi
[[ $# == 0 ]] || { echo "Usage: $0 [--record]" >&2; exit 2; }
gate=/mnt/d/Projects/qnx-entries/_data/lane5-machines-ok
require_gate() {
    [[ -f $gate ]] || { echo "Guest authorization file is absent: $gate" >&2; return 1; }
}
qvm() {
    if [[ $1 == up ]]; then require_gate || return 1; fi
    "$root/tools/qvm" "$@"
}
require_gate
driver=$root/tests/target/relay/load-driver.sh
if [[ ! -f $driver ]]; then
    echo "T7 needs tests/target/relay/load-driver.sh from the relay package." >&2
    exit 1
fi
source "$root/scripts/run-two-guests.sh"
export FOUNDATION_WORK=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/12-T-relay-events}
export QVM_MAX=3
prefix=${GUEST_PREFIX:-iec}
[[ $prefix =~ ^[a-z0-9][a-z0-9-]{0,27}$ ]] || exit 2
if [[ -n ${GUEST_PREFIX:-} ]]; then
    export RELAY_GUEST=$prefix-1 BREAKER_GUEST=$prefix-2
else
    export RELAY_GUEST=$prefix-g1 BREAKER_GUEST=$prefix-g2
fi
mkdir -p "$FOUNDATION_WORK"
exec 8>"$FOUNDATION_WORK/$prefix.lock"
flock -n 8 || { echo "$prefix is in use" >&2; exit 1; }
export LOAD_OUTPUT
LOAD_OUTPUT=$(mktemp -d "$FOUNDATION_WORK/load.XXXXXX")
echo "Logs: $LOAD_OUTPUT" >&2

started=()
cpu_active=0
page_pid=
cpu_worker() {
    qvm ssh "$RELAY_GUEST" "$1"
}
start_cpu() {
    cpu_active=1
    cpu_worker 'for index in 1 2; do
        (while :; do :; done) </dev/null >/dev/null 2>&1 &
        echo "$!" >"/tmp/t7-cpu-$index.pid"
    done'
}
cpu_ready() {
    cpu_worker 'kill -0 "$(cat /tmp/t7-cpu-1.pid)" &&
        kill -0 "$(cat /tmp/t7-cpu-2.pid)"'
}
stop_cpu() {
    cpu_worker 'for file in /tmp/t7-cpu-1.pid /tmp/t7-cpu-2.pid; do
        if [ -f "$file" ]; then
            kill "$(cat "$file")" 2>/dev/null || :
            rm -f "$file"
        fi
    done'
    cpu_active=0
}
stop_page() {
    if [[ -n $page_pid ]]; then
        touch "$LOAD_OUTPUT/page.stop"
        wait "$page_pid"
        page_pid=
    fi
}
stop_guests() {
    local status=0 guest
    for guest in "${started[@]}"; do qvm down "$guest" >&2 || status=1; done
    qvm list | awk -v relay="$RELAY_GUEST" -v breaker="$BREAKER_GUEST" '
        ($1 == relay || $1 == breaker) && $2 == "active" { active = 1 }
        END { exit active }
    ' || status=1
    if (( status == 0 )); then started=(); fi
    return "$status"
}
cleanup() {
    local status=$?
    stop_page || status=1
    if (( cpu_active )); then stop_cpu || status=1; fi
    if (( ${#started[@]} )); then stop_guests || status=1; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

timeout 300 bash "$driver" prepare
start_guest "$RELAY_GUEST" --mem 2G --cpus 2 --bus2
card=$(print_bus_card "$RELAY_GUEST")
read -r _ _ _ RELAY_BUS _ <<<"$card"
start_guest "$BREAKER_GUEST" --mem 2G --cpus 2 --bus2
card=$(print_bus_card "$BREAKER_GUEST")
read -r _ _ _ BREAKER_BUS _ <<<"$card"
export RELAY_BUS BREAKER_BUS
drive() { timeout 45 bash "$driver" "$@"; }
drive start

active_guests() {
    qvm list | awk -v relay="$RELAY_GUEST" -v breaker="$BREAKER_GUEST" '
        $2 == "active" {
            total++
            if ($1 == relay || $1 == breaker) pair++
        }
        END {
            if (pair != 2 || total > 3) exit 1
            print total
        }
    '
}
same_guests() {
    local current
    current=$(active_guests)
    if [[ $current != "$1" ]]; then
        echo 'Active guest count changed during the measured phase.' >&2
        return 1
    fi
}

start_cpu
cpu_ready
cpu_guests=$(active_guests)
drive fault cpu >"$LOAD_OUTPUT/cpu.jsonl"
cpu_ready
same_guests "$cpu_guests"
stop_cpu

page_url=$(drive page-url)
[[ $page_url =~ ^http://127\.0\.0\.1:[0-9]{1,5}/events$ ]] || {
    echo "The relay driver must return the local status page events URL." >&2
    exit 1
}
: >"$LOAD_OUTPUT/page-requests.txt"
(
    while [[ ! -e $LOAD_OUTPUT/page.stop ]]; do
        if status=$(curl -fsS --max-time 3 -o /dev/null -w '%{http_code}' "$page_url") &&
            [[ $status == 200 ]]; then
            echo OK >>"$LOAD_OUTPUT/page-requests.txt"
        else
            sleep 0.1
        fi
    done
) 2>"$LOAD_OUTPUT/page-client.log" &
page_pid=$!
wait_for_request() {
    local previous=$1 attempt
    for attempt in {1..100}; do
        if (( $(wc -l <"$LOAD_OUTPUT/page-requests.txt") > previous )); then return 0; fi
        sleep 0.1
    done
    echo "No new page response. See $LOAD_OUTPUT/page-client.log." >&2
    return 1
}
wait_for_request 0
requests_before_fault=$(wc -l <"$LOAD_OUTPUT/page-requests.txt")
page_guests=$(active_guests)
drive fault page >"$LOAD_OUTPUT/page.jsonl"
same_guests "$page_guests"
requests_after_fault=$(wc -l <"$LOAD_OUTPUT/page-requests.txt")
if (( requests_after_fault == requests_before_fault )); then
    echo "No successful page response was recorded during the fault check." >&2
    exit 1
fi
wait_for_request "$requests_after_fault"
stop_page

drive restart
restart_guests=$(active_guests)
drive fault restart >"$LOAD_OUTPUT/restart.jsonl"
same_guests "$restart_guests"

drive batch-start
start_cpu
cpu_ready
batch_guests=$(active_guests)
timeout 260 bash "$driver" batch-run
cpu_ready
same_guests "$batch_guests"
stop_cpu

environment='The relay and breaker guests each have 2 CPUs and 2 GiB. The run allows up to 3 active guests.'
{
    echo 'CPU load batch. Two busy processes ran on the relay guest.'
    echo "$environment"
    python3 "$here/check_batch.py" "$LOAD_OUTPUT/batch.jsonl" "$LOAD_OUTPUT/batch-breaker.log" 1000 "$batch_guests"
} >"$LOAD_OUTPUT/trip-delay.txt"
{
    echo 'Live relay events. Elapsed times use the relay clock.'
    echo "$environment"
    python3 "$here/check_receipts.py" --active-guests "$cpu_guests" "$page_guests" "$restart_guests" \
        "$LOAD_OUTPUT/cpu.jsonl" "$LOAD_OUTPUT/page.jsonl" "$LOAD_OUTPUT/restart.jsonl"
    echo 'PASS: 3 independent trips and 3 breaker acknowledgements.'
    cat "$LOAD_OUTPUT/trip-delay.txt"
} >"$LOAD_OUTPUT/receipts.txt"

stop_guests
trap - EXIT
echo 'PASS: both test guests stopped.' >>"$LOAD_OUTPUT/receipts.txt"
if $record; then
    cp "$LOAD_OUTPUT/receipts.txt" "$here/receipts-after.txt"
    cp "$LOAD_OUTPUT/trip-delay.txt" "$root/evidence/tests-trip-delay.txt"
fi
cat "$LOAD_OUTPUT/receipts.txt"
