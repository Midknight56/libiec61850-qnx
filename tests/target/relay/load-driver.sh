#!/usr/bin/env bash
set -eo pipefail
# Use this repository's own guest manager first.
PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)/tools:$PATH"

root=$(cd -- "$(dirname -- "$0")/../../.." && pwd)
remote=/tmp/t7
export QVM_TIMEOUT=${QVM_TIMEOUT:-10}

fail() { echo "$*" >&2; exit 1; }

prepare() {
    source "$HOME/qnx800/qnxsdp-env.sh" >/dev/null
    bash "$root/scripts/build.sh" configure
    cmake --build "$FOUNDATION_WORK/build-x86_64" --parallel "${BUILD_JOBS:-2}" --target iec61850
    make -C "$root/demo/gridrelay/qnx" guest
    make -C "$root/demo/page" guest OUT="$FOUNDATION_WORK"
    qcc -Vgcc_ntox86_64 -std=c11 -Wall -Wextra -Werror -O2 \
        "$root/tests/target/relay/event_reader.c" -o "$FOUNDATION_WORK/relay-event-reader"
}

bus_mac() {
    local mac
    [[ $2 =~ ^[a-zA-Z0-9_]+$ ]] || fail "Invalid bus card for $1."
    mac=$(qvm ssh "$1" ifconfig "$2" | awk '$1 == "ether" {print $2}')
    [[ $mac =~ ^([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}$ ]] || fail "No unique bus address for $1."
    printf '%s\n' "$mac"
}

launch() {
    local access=$1 guest=$2 name=$3 ready=$4 deadline=$((SECONDS + 10))
    shift 4
    qvm "$access" "$guest" \
        "cd $remote && { exec $* </dev/null >$name.log 2>&1 & echo \$! >$name.pid; }"
    while (( SECONDS < deadline )); do
        if qvm ssh "$guest" "cd $remote && grep -qxF '$ready' $name.log"; then
            return
        fi
        sleep 0.1
    done
    qvm ssh "$guest" "cat $remote/$name.log" >&2
    fail "$name did not become ready."
}

start_relay() {
    local peer=$1
    shift
    [[ $RELAY_BUS =~ ^[a-zA-Z0-9_]+$ ]] || fail "Invalid relay bus card."
    local flat=
    # The control run puts all relay threads at one priority.
    if [[ -n ${RELAY_FLAT_PRIORITY:-} ]]; then
        [[ $RELAY_FLAT_PRIORITY =~ ^[1-9][0-9]?$ ]] || fail "Invalid flat relay priority."
        flat="GRID_FLAT_PRIORITY=$RELAY_FLAT_PRIORITY"
    fi
    launch sudo "$RELAY_GUEST" relay 'Relay ready: simulated current' \
        env GRID_PEER_MAC="$peer" $flat ./grid-relay "$RELAY_BUS" current.conf - "$@"
}

start_breaker() {
    local relay_mac
    relay_mac=$(bus_mac "$RELAY_GUEST" "$RELAY_BUS")
    [[ $BREAKER_BUS =~ ^[a-zA-Z0-9_]+$ ]] || fail "Invalid breaker bus card."
    launch sudo "$BREAKER_GUEST" breaker 'Breaker ready: closed' \
        env GRID_PEER_MAC="$relay_mac" ./sim-breaker "$BREAKER_BUS" --test-reclose
}

snapshot() {
    qvm ssh "$RELAY_GUEST" "$remote/relay-event-reader snapshot"
}

stop_remote() {
    local guest=$1 name=$2
    qvm sudo "$guest" "cd $remote && pid=\$(cat $name.pid) && kill -s TERM \"\$pid\" &&
        for attempt in 1 2 3 4 5; do
            kill -0 \"\$pid\" 2>/dev/null || exit 0
            sleep 1
        done
        exit 1"
}

page_url() {
    local port
    port=$(qvm info "$RELAY_GUEST" | tr ' ' '\n' | sed -n 's/^port8080=\([0-9]\{1,5\}\)$/\1/p')
    [[ $port =~ ^[0-9]{1,5}$ ]] || fail "No unique local page port."
    printf 'http://127.0.0.1:%s/events\n' "$port"
}

start() {
    local breaker_mac
    breaker_mac=$(bus_mac "$BREAKER_GUEST" "$BREAKER_BUS")
    cat >"$LOAD_OUTPUT/current.conf" <<'EOF'
pickup_a = 600
delay_ms = 5
curve = definite_time
hysteresis_a = 20
EOF
    qvm ssh "$RELAY_GUEST" "mkdir -p $remote"
    qvm ssh "$BREAKER_GUEST" "mkdir -p $remote"
    qvm put "$RELAY_GUEST" "$FOUNDATION_WORK/grid-relay" "$FOUNDATION_WORK/relay-page-qnx" \
        "$FOUNDATION_WORK/relay-event-reader" \
        "$LOAD_OUTPUT/current.conf" "$root/demo/page/index.html" "$root/demo/page/page.js" \
        "$root/demo/page/page.css" "$remote/"
    qvm put "$BREAKER_GUEST" "$FOUNDATION_WORK/sim-breaker" "$remote/"
    qvm ssh "$RELAY_GUEST" "cd $remote && chmod +x grid-relay relay-page-qnx relay-event-reader"
    qvm ssh "$BREAKER_GUEST" "chmod +x $remote/sim-breaker"
    start_breaker
    start_relay "$breaker_mac" 1
    launch ssh "$RELAY_GUEST" page 'Page port: 8080' ./relay-page-qnx 8080 . /dev/relay/events .
    curl -fsS --max-time 5 -o /dev/null "$(page_url)"
}

fault() {
    local before first deadline captured=$LOAD_OUTPUT/fault-snapshot.log
    local events=$LOAD_OUTPUT/fault-events.log
    before=$(snapshot | wc -l)
    first=$((before + 1))
    plant_fault
    : >"$events"
    deadline=$((SECONDS + 8))
    while (( SECONDS < deadline )); do
        if snapshot >"$captured"; then
            tail -n "+$first" "$captured" >"$events"
            # A reset follows the acknowledgement and returns current to zero.
            if grep -q '"kind":"reset"' "$events"; then
                cat "$events"
                return
            fi
        fi
        sleep 0.1
    done
    cat "$events"
    qvm ssh "$RELAY_GUEST" "cat $remote/relay.log" >&2
    fail "The relay did not complete the fault cycle."
}

restart() {
    local last first peer
    last=$(snapshot |
        sed -n 's/^{"sequence":\([0-9][0-9]*\),.*/\1/p' | tail -n 1)
    stop_remote "$RELAY_GUEST" relay
    # The breaker stays up and remembers the last trip number.
    first=$(( ${last:-0} % 4294967295 + 1 ))
    peer=$(bus_mac "$BREAKER_GUEST" "$BREAKER_BUS")
    start_relay "$peer" "$first"
}

plant_fault() {
    qvm sudo "$RELAY_GUEST" "cd $remote && kill -s USR1 \"\$(cat relay.pid)\""
}

batch_start() {
    local peer
    stop_remote "$RELAY_GUEST" relay
    stop_remote "$BREAKER_GUEST" breaker
    start_breaker
    peer=$(bus_mac "$BREAKER_GUEST" "$BREAKER_BUS")
    start_relay "$peer" batch 1000
}

batch_run() {
    local deadline=$((SECONDS + 240))
    plant_fault
    while (( SECONDS < deadline )); do
        if qvm ssh "$RELAY_GUEST" "grep -qx 'Planted faults: 1000' $remote/relay.log" &&
           snapshot >"$LOAD_OUTPUT/batch.jsonl" &&
           grep -Eq '^\{"sequence":1000,.*"kind":"reset"' "$LOAD_OUTPUT/batch.jsonl"; then
            qvm ssh "$BREAKER_GUEST" "cat $remote/breaker.log" >"$LOAD_OUTPUT/batch-breaker.log"
            return
        fi
        sleep 1
    done
    qvm ssh "$RELAY_GUEST" "tail -n 20 $remote/relay.log" >&2
    fail "The relay did not complete 1000 fault cycles."
}

case $#:${1:-}:${2:-} in
    1:prepare:)
        echo "Build log in $LOAD_OUTPUT/build.log" >&2
        prepare >"$LOAD_OUTPUT/build.log" 2>&1 ;;
    1:start:) start >&2 ;;
    1:page-url:) page_url ;;
    2:fault:cpu|2:fault:page|2:fault:restart) fault ;;
    1:restart:) restart >&2 ;;
    1:batch-start:) batch_start >&2 ;;
    1:control-start:) RELAY_FLAT_PRIORITY=10 batch_start >&2 ;;
    1:batch-run:) batch_run >&2 ;;
    *) echo "Usage: $0 prepare | start | page-url | fault {cpu|page|restart} | restart | batch-start | control-start | batch-run" >&2; exit 2 ;;
esac
