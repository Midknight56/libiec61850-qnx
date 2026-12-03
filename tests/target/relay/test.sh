#!/usr/bin/env bash
set -eo pipefail
# Use this repository's own guest manager first.
PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)/tools:$PATH"
trap 'echo "T6 stopped at line $LINENO with status $?" >&2' ERR

here=$(cd -- "$(dirname -- "$0")" && pwd)
root=$(cd -- "$here/../../.." && pwd)
gate=/mnt/d/Projects/qnx-entries/_data/lane5-machines-ok
require_gate() {
    [[ -f $gate ]] || { echo "Guest authorization file is absent: $gate" >&2; return 1; }
}
qvm() {
    if [[ $1 == up ]]; then require_gate || return 1; fi
    "$root/tools/qvm" "$@"
}
require_gate
export FOUNDATION_WORK=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/12-T-relay-events}
export QVM_MAX=3
mode=${1:-all}
case $mode in all|faults|quiet) ;; *) echo "Usage: $0 [all|faults|quiet] [log directory]" >&2; exit 2 ;; esac
(( $# <= 2 )) || exit 2
prefix=${GUEST_PREFIX:-iec}
[[ $prefix =~ ^[a-z0-9][a-z0-9-]{0,27}$ ]] || exit 2
if [[ -n ${GUEST_PREFIX:-} ]]; then
    relay=$prefix-1 breaker=$prefix-2
else
    relay=$prefix-g1 breaker=$prefix-g2
fi
mkdir -p "$FOUNDATION_WORK"
output=${2:-$(mktemp -d "$FOUNDATION_WORK/t6.XXXXXX")}
mkdir -p "$output"
printf 'T6 logs in %s\n' "$output"

if [[ ! -f $root/demo/gridrelay/qnx/relay.c || ! -f $root/demo/breaker/breaker.c ]]; then
    echo 'FAIL: trip and acknowledgement check has no relay or breaker program'
    exit 1
fi

exec 7>"$FOUNDATION_WORK/$prefix.lock"
flock -n 7 || { echo "$prefix is in use" >&2; exit 1; }
source "$HOME/qnx800/qnxsdp-env.sh" >/dev/null
set -u
export QVM_TIMEOUT=${QVM_TIMEOUT:-30}
source "$root/scripts/run-two-guests.sh"
chrome=${CHROME:-$HOME/.cache/qnx-browser/chrome-headless-shell-linux64/chrome-headless-shell}

bash "$root/scripts/build.sh" configure >"$output/build.log" 2>&1
cmake --build "$FOUNDATION_WORK/build-x86_64" --parallel "${BUILD_JOBS:-2}" \
    --target iec61850 >>"$output/build.log" 2>&1
make -C "$root/demo/gridrelay/qnx" guest >>"$output/build.log" 2>&1
qcc -Vgcc_ntox86_64 -std=c11 -Wall -Wextra -Werror -O2 "$here/event_reader.c" \
    -o "$FOUNDATION_WORK/relay-event-reader" >>"$output/build.log" 2>&1
if [[ $mode != quiet ]]; then
    make -C "$root/demo/page" guest OUT="$FOUNDATION_WORK" >>"$output/build.log" 2>&1
    [[ -x $chrome ]] || { echo 'Set CHROME to a headless browser program' >&2; exit 1; }
fi

started=()
relay_job=
breaker_job=
reader_job=
cleanup() {
    local status=$? guest
    for guest in "${started[@]}"; do
        qvm down "$guest" >>"$output/guests-down.log" 2>&1 || status=1
    done
    if ! qvm list | awk -v a="$relay" -v b="$breaker" '
        ($1 == a || $1 == b) && $2 == "active" { active = 1 }
        END { exit active }
    '; then
        echo 'FAIL: a relay test guest is still active' >&2
        status=1
    fi
    if [[ -n $relay_job ]]; then wait "$relay_job" 2>/dev/null || true; fi
    if [[ -n $breaker_job ]]; then wait "$breaker_job" 2>/dev/null || true; fi
    if [[ -n $reader_job ]]; then wait "$reader_job" 2>/dev/null || true; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
start_guest "$relay" --mem 2G --cpus 2 --bus2
print_bus_card "$relay" >"$output/cards.log"
start_guest "$breaker" --mem 2G --cpus 2 --bus2
print_bus_card "$breaker" >>"$output/cards.log"
relay_card=$(awk -v name="$relay" '$1 == name {print $4}' "$output/cards.log")
breaker_card=$(awk -v name="$breaker" '$1 == name {print $4}' "$output/cards.log")
relay_mac=$(awk -v name="$relay" '$1 == name {gsub(/[()]/, "", $5); print $5}' "$output/cards.log")
breaker_mac=$(awk -v name="$breaker" '$1 == name {gsub(/[()]/, "", $5); print $5}' "$output/cards.log")
[[ $relay_card =~ ^[[:alnum:]_]+$ && $breaker_card =~ ^[[:alnum:]_]+$ ]]
mac_pattern='^([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}$'
[[ $relay_mac =~ $mac_pattern && $breaker_mac =~ $mac_pattern ]]

cat >"$output/current.conf" <<'EOF'
pickup_a = 600
delay_ms = 5
curve = definite_time
hysteresis_a = 20
EOF
qvm ssh "$relay" 'mkdir -p /tmp/t6'
qvm ssh "$breaker" 'mkdir -p /tmp/t6'
qvm put "$relay" "$FOUNDATION_WORK/grid-relay" "$FOUNDATION_WORK/relay-event-reader" "$output/current.conf" /tmp/t6/
qvm put "$breaker" "$FOUNDATION_WORK/sim-breaker" /tmp/t6/
qvm sudo "$breaker" 'chmod +x /tmp/t6/sim-breaker'
qvm ssh "$relay" 'chmod +x /tmp/t6/grid-relay /tmp/t6/relay-event-reader'

wait_line() {
    local job=$1 line=$2 log=$3 attempts=$4
    for ((attempt=0; attempt<attempts; ++attempt)); do
        if grep -qxF "$line" "$log"; then return; fi
        kill -0 "$job" 2>/dev/null || break
        sleep 0.2
    done
    cat "$log" >&2
    return 1
}

run_case() {
    local name=$1 value=$2 timeout=$3 port
    QVM_TIMEOUT=$timeout qvm sudo "$breaker" "echo \$\$ >/tmp/t6/breaker.pid; exec env GRID_PEER_MAC=$relay_mac /tmp/t6/sim-breaker $breaker_card --test-reclose" \
        >"$output/$name-breaker.log" 2>&1 &
    breaker_job=$!
    wait_line "$breaker_job" 'Breaker ready: closed' "$output/$name-breaker.log" 50

    local input=quiet mirror=/tmp/t6/quiet.jsonl
    if [[ $name == faults ]]; then
        input=batch mirror=-
        port=$(qvm info "$relay" | tr ' ' '\n' | sed -n 's/^port8080=\([0-9]*\)$/\1/p')
        [[ $port =~ ^[0-9]+$ ]]
        qvm put "$relay" "$FOUNDATION_WORK/relay-page-qnx" "$root/demo/page/index.html" \
            "$root/demo/page/page.js" "$root/demo/page/page.css" /tmp/t6/
        qvm ssh "$relay" 'cd /tmp/t6 && chmod +x relay-page-qnx && (./relay-page-qnx 8080 . /dev/relay/events . </dev/null >page.log 2>&1 &)'
        qvm ssh "$relay" "i=0; until grep -qx 'Page port: 8080' /tmp/t6/page.log; do i=\$((i+1)); [ \$i -lt 10 ] || exit 1; sleep 1; done; grep -x 'Page priority: round robin 10' /tmp/t6/page.log"
    fi

    QVM_TIMEOUT=$timeout qvm sudo "$relay" "echo \$\$ >/tmp/t6/relay.pid; exec env GRID_PEER_MAC=$breaker_mac /tmp/t6/grid-relay $relay_card /tmp/t6/current.conf $mirror $input $value" \
        >"$output/$name-relay.log" 2>&1 &
    relay_job=$!
    printf 'Started %s run with %s\n' "$name" "$value"
    if [[ $name == faults ]]; then
        wait_line "$relay_job" 'Relay ready: simulated current' "$output/$name-relay.log" 50
        qvm ssh "$relay" '/tmp/t6/relay-event-reader wait' >"$output/first-event.jsonl" 2>"$output/reader.log" &
        reader_job=$!
        wait_line "$reader_job" 'Reader waiting for pickup' "$output/reader.log" 50
        qvm sudo "$relay" 'kill -s USR1 $(cat /tmp/t6/relay.pid)'
        wait "$reader_job"
        reader_job=
        python3 "$here/check.py" page "$root" "$output" "$chrome" "$port"
        wait_line "$relay_job" "Planted faults: $value" "$output/$name-relay.log" 1000
        local count=0
        for _ in {1..10}; do
            qvm ssh "$relay" '/tmp/t6/relay-event-reader snapshot' >"$output/$name.jsonl"
            count=$(wc -l <"$output/$name.jsonl")
            if (( count >= 4 * value )); then break; fi
            sleep 0.2
        done
        qvm sudo "$relay" 'kill -s TERM $(cat /tmp/t6/relay.pid)'
    fi
    if ! wait "$relay_job"; then
        cat "$output/$name-relay.log" >&2
        return 1
    fi
    relay_job=
    qvm sudo "$breaker" 'kill -s TERM $(cat /tmp/t6/breaker.pid)'
    wait "$breaker_job"
    breaker_job=
    if [[ $name == quiet ]]; then
        qvm get "$relay" "$mirror" "$output"
    fi
    python3 "$here/check.py" counts "$output" "$name" "$value"
}

if [[ $mode != quiet ]]; then run_case faults 1000 300; fi
if [[ $mode != faults ]]; then run_case quiet 3600 3900; fi
