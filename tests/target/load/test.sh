#!/usr/bin/env bash
set -euo pipefail
# Use this repository's own guest manager first.
PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)/tools:$PATH"
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
record=false
if [[ ${1:-} == --record ]]; then record=true; shift; fi
[[ $# == 0 ]] || { echo "Usage: $0 [--record]" >&2; exit 2; }
qvm() {
    if [[ $1 == up ]]; then
        wait_guest_slots 1 || return 1
    fi
    "$root/tools/qvm" "$@"
}
driver=$root/tests/target/relay/load-driver.sh
if [[ ! -f $driver ]]; then
    echo "T7 needs tests/target/relay/load-driver.sh from the relay package." >&2
    exit 1
fi
source "$root/scripts/run-two-guests.sh"
source "$root/tests/target/relay/guest-pair.sh"
export FOUNDATION_WORK=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/relay}
guest_pair "${GUEST_PREFIX:-iec-g1}"
export RELAY_GUEST=$relay_guest BREAKER_GUEST=$breaker_guest
mkdir -p "$FOUNDATION_WORK"
exec 8>"$FOUNDATION_WORK/$RELAY_GUEST.lock"
flock -n 8 || { echo "$RELAY_GUEST is in use" >&2; exit 1; }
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
wait_guest_slots 2
start_guest "$RELAY_GUEST" --mem 2G --cpus 2 --bus2
card=$(print_bus_card "$RELAY_GUEST")
read -r _ _ _ RELAY_BUS _ <<<"$card"
start_guest "$BREAKER_GUEST" --mem 2G --cpus 2 --bus2
card=$(print_bus_card "$BREAKER_GUEST")
read -r _ _ _ BREAKER_BUS _ <<<"$card"
export RELAY_BUS BREAKER_BUS
drive() { timeout 45 bash "$driver" "$@"; }
read_priorities() {
    # Read the priorities back on the relay guest while the batch load runs.
    {
        echo "Priorities read back with pidin on the relay guest, $1 batch:"
        # The relay runs as root, so pidin needs root to read its threads.
        qvm sudo "$RELAY_GUEST" 'for file in /tmp/t7-cpu-1.pid /tmp/t7-cpu-2.pid /tmp/t7/relay.pid; do pidin -p $(cat $file); done' ||
            echo "pidin could not be read"
    } >>"$LOAD_OUTPUT/priorities.txt" 2>&1
}
drive start

start_cpu
cpu_ready
cpu_guests=$(active_test_guests host)
drive fault cpu >"$LOAD_OUTPUT/cpu.jsonl"
cpu_ready
active_test_guests >/dev/null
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
page_guests=$(active_test_guests host)
drive fault page >"$LOAD_OUTPUT/page.jsonl"
active_test_guests >/dev/null
requests_after_fault=$(wc -l <"$LOAD_OUTPUT/page-requests.txt")
if (( requests_after_fault == requests_before_fault )); then
    echo "No successful page response was recorded during the fault check." >&2
    exit 1
fi
wait_for_request "$requests_after_fault"
stop_page

drive restart
restart_guests=$(active_test_guests host)
drive fault restart >"$LOAD_OUTPUT/restart.jsonl"
active_test_guests >/dev/null

drive batch-start
start_cpu
cpu_ready
batch_guests=$(active_test_guests host)
read_priorities normal
timeout 260 bash "$driver" batch-run
cpu_ready
active_test_guests >/dev/null
stop_cpu

environment='The relay and breaker guests each have 2 CPUs and 2 GiB. The test is limited to 2 guests.'
{
    echo 'CPU load batch with the relay priorities: relay 20, trip sender 21, event writer 10.'
    echo 'Two busy processes ran on the relay guest, started from a normal user shell.'
    echo "$environment"
    python3 "$here/check_batch.py" "$LOAD_OUTPUT/batch.jsonl" "$LOAD_OUTPUT/batch-breaker.log" 1000 "$batch_guests"
} >"$LOAD_OUTPUT/trip-delay.txt"

# Control: the same 1000 faults and the same busy load, with all relay threads at 10.
drive control-start
qvm ssh "$RELAY_GUEST" "grep -qx 'Priority setting: all relay threads at 10' /tmp/t7/relay.log"
start_cpu
cpu_ready
control_guests=$(active_test_guests host)
read_priorities control
timeout 260 bash "$driver" batch-run
cpu_ready
active_test_guests >/dev/null
stop_cpu
{
    echo 'Control batch with all relay threads at priority 10 and the same two busy processes.'
    echo "$environment"
    python3 "$here/check_batch.py" --control "$LOAD_OUTPUT/batch.jsonl" "$LOAD_OUTPUT/batch-breaker.log" 1000 "$control_guests"
} >"$LOAD_OUTPUT/trip-delay-no-priority.txt"
{
    echo 'Live relay events. Elapsed times use the relay clock.'
    echo "$environment"
    python3 "$here/check_receipts.py" --active-guests "$cpu_guests" "$page_guests" "$restart_guests" \
        "$LOAD_OUTPUT/cpu.jsonl" "$LOAD_OUTPUT/page.jsonl" "$LOAD_OUTPUT/restart.jsonl"
    echo 'PASS: 3 independent trips and 3 breaker acknowledgements.'
    cat "$LOAD_OUTPUT/trip-delay.txt"
    cat "$LOAD_OUTPUT/trip-delay-no-priority.txt"
    cat "$LOAD_OUTPUT/priorities.txt"
} >"$LOAD_OUTPUT/receipts.txt"

stop_guests
trap - EXIT
echo 'PASS: both test guests stopped.' >>"$LOAD_OUTPUT/receipts.txt"
if $record; then
    cp "$LOAD_OUTPUT/receipts.txt" "$here/receipts-after.txt"
    cp "$LOAD_OUTPUT/trip-delay.txt" "$root/evidence/tests-trip-delay.txt"
    cp "$LOAD_OUTPUT/trip-delay-no-priority.txt" "$root/evidence/tests-trip-delay-no-priority.txt"
    cp "$LOAD_OUTPUT/priorities.txt" "$root/evidence/tests-trip-delay-priorities.txt"
fi
cat "$LOAD_OUTPUT/receipts.txt"
