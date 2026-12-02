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
    local peer=$1 first=$2
    [[ $RELAY_BUS =~ ^[a-zA-Z0-9_]+$ ]] || fail "Invalid relay bus card."
    qvm sudo "$RELAY_GUEST" ": >$remote/events.jsonl"
    launch sudo "$RELAY_GUEST" relay 'Relay ready: simulated current' \
        env GRID_PEER_MAC="$peer" ./grid-relay "$RELAY_BUS" current.conf events.jsonl "$first"
}

page_url() {
    local port
    port=$(qvm info "$RELAY_GUEST" | tr ' ' '\n' | sed -n 's/^port8080=\([0-9]\{1,5\}\)$/\1/p')
    [[ $port =~ ^[0-9]{1,5}$ ]] || fail "No unique local page port."
    printf 'http://127.0.0.1:%s/events\n' "$port"
}

start() {
    local relay_mac breaker_mac
    relay_mac=$(bus_mac "$RELAY_GUEST" "$RELAY_BUS")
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
        "$LOAD_OUTPUT/current.conf" "$root/demo/page/index.html" "$root/demo/page/page.js" \
        "$root/demo/page/page.css" "$remote/"
    qvm put "$BREAKER_GUEST" "$FOUNDATION_WORK/sim-breaker" "$remote/"
    qvm ssh "$RELAY_GUEST" "cd $remote && chmod +x grid-relay relay-page-qnx"
    qvm ssh "$BREAKER_GUEST" "chmod +x $remote/sim-breaker"
    launch sudo "$BREAKER_GUEST" breaker 'Breaker ready: closed' \
        env GRID_PEER_MAC="$relay_mac" ./sim-breaker "$BREAKER_BUS" --test-reclose
    start_relay "$breaker_mac" 1
    launch ssh "$RELAY_GUEST" page 'Page port: 8080' ./relay-page-qnx 8080 . events.jsonl .
    curl -fsS --max-time 5 -o /dev/null "$(page_url)"
}

fault() {
    local before first deadline snapshot=$LOAD_OUTPUT/fault-snapshot.log
    local events=$LOAD_OUTPUT/fault-events.log
    before=$(qvm sudo "$RELAY_GUEST" \
        "cd $remote && wc -l <events.jsonl && kill -s USR1 \"\$(cat relay.pid)\"")
    before=${before//[[:space:]]/}
    [[ $before =~ ^[0-9]+$ ]] || fail "Could not count the relay events."
    first=$((before + 1))
    : >"$events"
    deadline=$((SECONDS + 8))
    while (( SECONDS < deadline )); do
        if qvm ssh "$RELAY_GUEST" "cat $remote/events.jsonl" >"$snapshot"; then
            tail -n "+$first" "$snapshot" | awk '/^\{.*\}$/' >"$events"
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
    qvm sudo "$RELAY_GUEST" "cd $remote && pid=\$(cat relay.pid) && kill -s TERM \"\$pid\" &&
        for attempt in 1 2 3 4 5; do
            kill -0 \"\$pid\" 2>/dev/null || exit 0
            sleep 1
        done
        exit 1"
    last=$(qvm ssh "$RELAY_GUEST" "cat $remote/events.jsonl" |
        sed -n 's/^{"sequence":\([0-9][0-9]*\),.*/\1/p' | tail -n 1)
    # The breaker stays up and remembers the last trip number.
    first=$(( ${last:-0} % 4294967295 + 1 ))
    peer=$(bus_mac "$BREAKER_GUEST" "$BREAKER_BUS")
    start_relay "$peer" "$first"
}

case $#:${1:-}:${2:-} in
    1:prepare:)
        echo "Build log in $LOAD_OUTPUT/build.log" >&2
        prepare >"$LOAD_OUTPUT/build.log" 2>&1 ;;
    1:start:) start >&2 ;;
    1:page-url:) page_url ;;
    2:fault:cpu|2:fault:page|2:fault:restart) fault ;;
    1:restart:) restart >&2 ;;
    *) echo "Usage: $0 prepare | start | page-url | fault {cpu|page|restart} | restart" >&2; exit 2 ;;
esac
