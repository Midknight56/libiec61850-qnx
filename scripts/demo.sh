#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "$0")/.." && pwd)
source "$root/scripts/run-two-guests.sh"
source "$root/tests/target/relay/guest-pair.sh"

case $#:${1:-} in
    0:|1:--check|1:--breaker-totals|2:--settings) ;;
    *) echo 'Usage: bash scripts/demo.sh [--check | --breaker-totals | --settings FILE]' >&2; exit 2 ;;
esac
guest_pair "${GUEST_PREFIX:-iec-demo}"
limit=${GUEST_LIMIT:-2}
if [[ ! $limit =~ ^[1-9][0-9]?$ ]] || (( limit < 2 )); then
    echo 'Set GUEST_LIMIT to a number from 2 to 99.' >&2
    exit 2
fi

export FOUNDATION_WORK=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/demo}
FOUNDATION_WORK=$(realpath -m -- "$FOUNDATION_WORK")
if [[ $FOUNDATION_WORK == "$root" || $FOUNDATION_WORK == "$root/"* ]]; then
    echo 'Set FOUNDATION_WORK to a folder outside the repository.' >&2
    exit 2
fi
export QVM_TIMEOUT=${QVM_TIMEOUT:-10}
remote=/tmp/demo
output=$FOUNDATION_WORK/demo-files
started=()

prepare() (
    flock 8
    mkdir -p "$output"
    if [[ ! -f $output/current.conf ]]; then
        cat >"$output/current.conf" <<'EOF'
pickup_a = 600
delay_ms = 5
curve = definite_time
hysteresis_a = 20
EOF
    fi
    # A settings file with an out of range pickup, for the checker to reject.
    printf 'pickup_a = 11000\ndelay_ms = 5\ncurve = definite_time\nhysteresis_a = 20\n' \
        >"$output/too-high-pickup.conf"
    if [[ ! -x $FOUNDATION_WORK/relay-check ]]; then
        make -C "$root/tests/host/relay" relay-check OUT="$FOUNDATION_WORK" >/dev/null
    fi
    if [[ -x $FOUNDATION_WORK/grid-relay && -x $FOUNDATION_WORK/sim-breaker &&
          -x $FOUNDATION_WORK/relay-page-qnx && -x $FOUNDATION_WORK/relay-event-reader ]]; then
        return
    fi
    LOAD_OUTPUT=$output bash "$root/tests/target/relay/load-driver.sh" prepare
) 8>"$FOUNDATION_WORK/demo-build.lock"

stop_process() {
    local access=$1 guest=$2 name=$3
    qvm "$access" "$guest" "cd $remote 2>/dev/null || exit 0
        test -f $name.pid || exit 0
        pid=\$(cat $name.pid) && test \"\$pid\" -gt 1 && kill -s TERM \"\$pid\"" \
        >/dev/null 2>&1
}

cleanup() {
    local guest failed=0
    trap '' INT TERM
    for guest in "${started[@]}"; do
        if [[ $guest == "$relay_guest" ]]; then
            stop_process sudo "$guest" relay || true
            stop_process ssh "$guest" page || true
        else
            stop_process sudo "$guest" breaker || true
        fi
    done
    for guest in "${started[@]}"; do
        qvm down "$guest" || failed=1
    done
    rm -f -- "$output/lab.env"
    return "$failed"
}

boot_guest() {
    local name=$1 job status interrupted=0 retry_wait
    # Finish the start call so cleanup knows whether this run owns the guest.
    trap 'interrupted=130; retry_wait=1' INT
    trap 'interrupted=143; retry_wait=1' TERM
    (
        trap '' INT TERM
        started=()
        if start_guest "$name" --mem 2G --cpus 2 --bus2; then
            exit 0
        fi
        if (( ${#started[@]} )); then exit 3; fi
        exit 1
    ) &
    job=$!
    while true; do
        retry_wait=0
        status=0
        wait "$job" || status=$?
        (( status > 128 && retry_wait )) || break
    done
    if (( status == 0 || status == 3 )); then started+=("$name"); fi
    trap 'exit 130' INT
    trap 'exit 143' TERM
    if (( interrupted )); then exit "$interrupted"; fi
    return "$status"
}

launch() {
    local access=$1 guest=$2 name=$3 ready=$4
    shift 4
    qvm "$access" "$guest" \
        "cd $remote && { exec $* </dev/null >$name.log 2>&1 & echo \$! >$name.pid; }"
    local deadline=$((SECONDS + 10))
    while (( SECONDS < deadline )); do
        if qvm ssh "$guest" "cd $remote && grep -qxF '$ready' $name.log"; then
            return
        fi
        sleep 0.1
    done
    echo "The $name did not become ready." >&2
    return 1
}

deploy() {
    qvm ssh "$relay_guest" "mkdir -p $remote"
    qvm ssh "$breaker_guest" "mkdir -p $remote"
    qvm put "$relay_guest" "$FOUNDATION_WORK/grid-relay" "$FOUNDATION_WORK/relay-page-qnx" \
        "$FOUNDATION_WORK/relay-event-reader" "$output/current.conf" "$root/demo/page/index.html" \
        "$root/demo/page/page.js" "$root/demo/page/page.css" "$remote/"
    qvm put "$breaker_guest" "$FOUNDATION_WORK/sim-breaker" "$remote/"
    qvm ssh "$relay_guest" "cd $remote && chmod +x grid-relay relay-page-qnx relay-event-reader"
    qvm ssh "$breaker_guest" "chmod +x $remote/sim-breaker"
}

wait_for_fault() {
    local deadline=$((SECONDS + 8)) events
    while (( SECONDS < deadline )); do
        if events=$(qvm ssh "$relay_guest" "$remote/relay-event-reader snapshot") &&
            awk '
                /^\{"sequence":1,/ {
                    if ($0 ~ /"kind":"pickup"/) pickup = 1
                    if ($0 ~ /"kind":"trip"/ && pickup) trip = 1
                    if ($0 ~ /"kind":"breaker_open"/ && trip) opened = 1
                }
                END { exit !opened }
            ' <<<"$events"; then
            return
        fi
        sleep 0.1
    done
    echo 'The event reader did not see pickup, trip and breaker open for fault 1.' >&2
    return 1
}

# The breaker prints its totals when it stops. Stop it, give its log to the page, start it again.
breaker_totals() {
    local deadline=$((SECONDS + 10))
    stop_process sudo "$breaker_guest" breaker
    until qvm ssh "$breaker_guest" "grep -q '^Breaker stopped:' $remote/breaker.log"; do
        if (( SECONDS >= deadline )); then
            echo 'The breaker did not report its totals.' >&2
            return 1
        fi
        sleep 0.2
    done
    qvm get "$breaker_guest" "$remote/breaker.log" "$output"
    qvm ssh "$relay_guest" "mkdir -p $remote/new"
    qvm put "$relay_guest" "$output/breaker.log" "$remote/new/"
    qvm ssh "$relay_guest" "mv $remote/new/breaker.log $remote/breaker.log"
    grep '^Breaker stopped:' "$output/breaker.log"
    launch sudo "$breaker_guest" breaker 'Breaker ready: closed' \
        env "GRID_PEER_MAC=$relay_mac" ./sim-breaker "$breaker_card" --test-reclose
    echo 'The breaker is running again with new totals.'
}

# Check a settings file with the relay's own checker and show the result on the page.
settings_step() {
    local status=0 files=("$output/settings/result.txt")
    python3 "$root/demo/ai/settings.py" --checker "$FOUNDATION_WORK/relay-check" \
        --state "$output/settings" --model-output "$1" || status=$?
    if (( status > 1 )); then return "$status"; fi
    if [[ -f $output/settings/accepted.conf ]]; then files+=("$output/settings/accepted.conf"); fi
    qvm ssh "$relay_guest" "mkdir -p $remote/new"
    qvm put "$relay_guest" "${files[@]}" "$remote/new/"
    qvm ssh "$relay_guest" "cd $remote/new && mv ${files[*]##*/} $remote/"
    cat "$output/settings/result.txt"
}

if [[ ${1:-} == --breaker-totals || ${1:-} == --settings ]]; then
    if [[ ! -f $output/lab.env ]]; then
        echo 'Start the lab first with: bash scripts/demo.sh' >&2
        exit 1
    fi
    source "$output/lab.env"
    if [[ $1 == --breaker-totals ]]; then breaker_totals; else settings_step "$2"; fi
    exit
fi

mkdir -p "$FOUNDATION_WORK"
prepare
rm -rf -- "$output/settings" "$output/breaker.log"
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
wait_guest_slots 2
echo 'Starting the relay and breaker guests.'
boot_guest "$relay_guest"
boot_guest "$breaker_guest"
read -r _ _ _ relay_card relay_mac < <(print_bus_card "$relay_guest")
read -r _ _ _ breaker_card breaker_mac < <(print_bus_card "$breaker_guest")
relay_mac=${relay_mac:1:-1}
breaker_mac=${breaker_mac:1:-1}

deploy
printf 'breaker_card=%q\nrelay_mac=%q\n' "$breaker_card" "$relay_mac" >"$output/lab.env"
launch sudo "$breaker_guest" breaker 'Breaker ready: closed' \
    env "GRID_PEER_MAC=$relay_mac" ./sim-breaker "$breaker_card" --test-reclose
launch sudo "$relay_guest" relay 'Relay ready: simulated current' \
    env "GRID_PEER_MAC=$breaker_mac" ./grid-relay "$relay_card" current.conf - 1
launch ssh "$relay_guest" page 'Page port: 8080' ./relay-page-qnx 8080 . /dev/relay/events .

port=$(qvm info "$relay_guest" | tr ' ' '\n' | sed -n 's/^port8080=\([0-9]\{1,5\}\)$/\1/p')
if [[ ! $port =~ ^[0-9]{1,5}$ ]]; then
    echo 'No unique local page port.' >&2
    exit 1
fi
url="http://127.0.0.1:$port/"
fault='kill -s USR1 "$(cat /tmp/demo/relay.pid)"'
printf 'Open the lab page at %s\n' "$url"
printf "From the repository folder, plant a fault with:\ntools/qvm sudo %s '%s'\n" "$relay_guest" "$fault"
printf 'Show the breaker totals on the page (the breaker restarts with new totals):\nbash scripts/demo.sh --breaker-totals\n'
printf 'Check a settings file. This one asks for an 11000 A pickup, so the checker rejects it:\nbash scripts/demo.sh --settings %s\n' "$output/too-high-pickup.conf"
printf 'Press Ctrl+C to stop the lab.\n'

if [[ ${1:-} == --check ]]; then
    qvm sudo "$relay_guest" "$fault"
    wait_for_fault
    status=$(curl -fsS --max-time 5 -o /dev/null -w '%{http_code}' "$url")
    if [[ $status != 200 ]]; then
        echo "Expected HTTP 200 from the page. Received $status." >&2
        exit 1
    fi
    breaker_totals
    totals=$(curl -fsS --max-time 5 "${url}breaker-log" | grep '^Breaker stopped:')
    if [[ ! $totals =~ ^Breaker\ stopped:\ 1\ open,\ [0-9]+\ duplicate\ trip\ frames$ ]]; then
        echo "Expected the page to serve the breaker totals for 1 open. Received: $totals" >&2
        exit 1
    fi
    settings_step "$output/too-high-pickup.conf"
    result=$(curl -fsS --max-time 5 "${url}settings-result")
    if [[ $result != Rejected* || $result != *RELAY_ERR_PICKUP* ]]; then
        echo "Expected the page to serve the pickup rejection. Received: $result" >&2
        exit 1
    fi
    # The page answers 404 while no settings file has been accepted. Any other answer fails.
    settings_status=$(curl -s --max-time 5 -o /dev/null -w '%{http_code}' "${url}settings" || :)
    if [[ $settings_status != 404 ]]; then
        echo "Expected HTTP 404 for the empty settings panel. Received ${settings_status:-no answer}." >&2
        exit 1
    fi
    cleanup
    trap - EXIT
    echo "PASS: page serves the breaker totals: $totals"
    echo 'PASS: page serves the checker rejection of the 11000 A pickup and HTTP 404 for accepted settings'
    echo 'PASS: demo started, one fault went from pickup to breaker open, page answered'
else
    while true; do sleep 1; done
fi
