#!/usr/bin/env bash
set -euo pipefail
# Use this repository's own guest manager first.
PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)/tools:$PATH"
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
driver=$root/tests/target/relay/load-driver.sh
if [[ ! -f $driver ]]; then
    echo "T7 needs tests/target/relay/load-driver.sh from the relay package." >&2
    exit 1
fi
source "$root/scripts/run-two-guests.sh"
export FOUNDATION_WORK=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/12-h}
export GUEST_PREFIX=${GUEST_PREFIX:-iec-12-h}
[[ $GUEST_PREFIX =~ ^[a-z0-9][a-z0-9-]{0,28}$ ]] || exit 2
export RELAY_GUEST=$GUEST_PREFIX-1
export BREAKER_GUEST=$GUEST_PREFIX-2
mkdir -p "$FOUNDATION_WORK"
exec 8>"$FOUNDATION_WORK/$GUEST_PREFIX.lock"
flock -n 8 || { echo "$GUEST_PREFIX is in use" >&2; exit 1; }
export LOAD_OUTPUT
LOAD_OUTPUT=$(mktemp -d "$FOUNDATION_WORK/load.XXXXXX")
echo "Logs: $LOAD_OUTPUT"

started=()
cpu_active=0
page_pid=
cpu_worker() {
    qvm ssh "$RELAY_GUEST" "$1"
}
stop_cpu() {
    cpu_worker 'for file in /tmp/t7-cpu-1.pid /tmp/t7-cpu-2.pid; do
        if [ -f "$file" ]; then
            kill "$(cat "$file")" 2>/dev/null || :
            rm -f "$file"
        fi
    done'
}
stop_page() {
    if [[ -n $page_pid ]]; then
        touch "$LOAD_OUTPUT/page.stop"
        wait "$page_pid"
        page_pid=
    fi
}
cleanup() {
    local status=$? guest
    stop_page || status=1
    if (( cpu_active )); then stop_cpu || status=1; fi
    for guest in "${started[@]}"; do qvm down "$guest" || status=1; done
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

cpu_active=1
cpu_worker 'for index in 1 2; do
    (while :; do :; done) </dev/null >/dev/null 2>&1 &
    echo "$!" >"/tmp/t7-cpu-$index.pid"
done'
cpu_ready() {
    cpu_worker 'kill -0 "$(cat /tmp/t7-cpu-1.pid)" &&
        kill -0 "$(cat /tmp/t7-cpu-2.pid)"'
}
cpu_ready
drive fault cpu >"$LOAD_OUTPUT/cpu.jsonl"
cpu_ready
stop_cpu
cpu_active=0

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
drive fault page >"$LOAD_OUTPUT/page.jsonl"
requests_after_fault=$(wc -l <"$LOAD_OUTPUT/page-requests.txt")
if (( requests_after_fault == requests_before_fault )); then
    echo "No successful page response was recorded during the fault check." >&2
    exit 1
fi
wait_for_request "$requests_after_fault"
stop_page

drive restart
drive fault restart >"$LOAD_OUTPUT/restart.jsonl"
echo 'Virtual test environment. Two guests, each with 2 CPUs and 2 GiB. Elapsed times use the relay clock.'
python3 "$here/check_receipts.py" "$LOAD_OUTPUT/cpu.jsonl" "$LOAD_OUTPUT/page.jsonl" "$LOAD_OUTPUT/restart.jsonl"
echo 'PASS: 3 independent trips and 3 breaker acknowledgements'
