#!/usr/bin/env bash
set -euo pipefail

relay=${GUEST_PREFIX}-1
breaker=${GUEST_PREFIX}-2
run=$FILM_WORK/recordings
build=$FOUNDATION_WORK
export PATH="$FILM_SOURCE/tools:$PATH"

wait_line() {
    local guest=$1 pattern=$2 log=$3
    for _ in {1..40}; do
        if qvm ssh "$guest" "grep -q '$pattern' /tmp/film/$log"; then return; fi
        sleep 0.2
    done
    printf 'Missing record in %s on %s.\n' "$log" "$guest" >&2
    return 1
}

stop_process() {
    qvm sudo "$1" "kill -s TERM \$(cat /tmp/film/$2.pid)"
}

capture_page() {
    python3 -B film/capture.py "$FILM_SOURCE" "$run" "$FILM_BROWSER" "$(port "$relay" port8080)" "$1" |
        tee -a "$run/browser.log"
}

encode_page() {
    ffmpeg -v error -y -framerate 12 -i "$run/$1-frames/%04d.png" -an \
        -c:v libx264 -threads 2 -preset fast -crf 0 -pix_fmt yuv420p "$run/$1.mp4"
}

port() {
    qvm info "$1" | tr ' ' '\n' | sed -n "s/^$2=\([0-9]*\)$/\1/p"
}

case ${1:-} in
    trigger)
        if [[ $2 == 02-timing ]]; then
            # Start the fault source on camera without leaving it idle in the lock queue.
            qvm sudo "$relay" "cd /tmp/film && {
                env GRID_PEER_MAC=$FILM_BREAKER_MAC ./grid-relay $FILM_RELAY_CARD \
                    load.conf events.jsonl faults 3 </dev/null >relay-load.log 2>&1 &
                echo \$! >relay.pid
            }"
            exit
        fi
        qvm sudo "$relay" 'kill -s USR1 $(cat /tmp/film/relay.pid)'
        if [[ $2 == 02-repeats ]]; then
            wait_line "$relay" '^Planted faults: 3$' relay-repeats.log
            stop_process "$breaker" breaker
            wait_line "$breaker" '^Breaker stopped:' breaker-repeats.log
            qvm get "$breaker" /tmp/film/breaker-repeats.log "$run"
            qvm put "$relay" "$run/breaker-repeats.log" /tmp/film/
            qvm ssh "$relay" 'cd /tmp/film && mv breaker-repeats.log breaker.log'
        fi
        exit ;;
    timing)
        # The two normal user loops match the busy processes used in T7.
        stop_load() {
            qvm ssh "$relay" 'for file in /tmp/film/cpu-1.pid /tmp/film/cpu-2.pid; do
                if [ -f "$file" ]; then
                    kill "$(cat "$file")" 2>/dev/null || :
                    rm -f "$file"
                fi
            done'
        }
        check_load() {
            qvm ssh "$relay" 'kill -0 "$(cat /tmp/film/cpu-1.pid)" &&
                kill -0 "$(cat /tmp/film/cpu-2.pid)" &&
                cat /tmp/film/cpu-1.pid /tmp/film/cpu-2.pid'
        }
        trap stop_load EXIT
        trap 'exit 130' INT
        trap 'exit 143' TERM
        qvm ssh "$relay" 'for index in 1 2; do
            (while :; do :; done) </dev/null >/dev/null 2>&1 &
            echo "$!" >"/tmp/film/cpu-$index.pid"
        done'
        check_load >"$run/load-before.txt"
        capture_page 02-timing
        check_load >"$run/load-after.txt"
        cmp "$run/load-before.txt" "$run/load-after.txt"
        exit ;;
esac

browser=${CHROME:-}
if [[ -z $browser ]]; then
    candidates=("$HOME"/.cache/ms-playwright/chromium_headless_shell-*/chrome-headless-shell-linux64/chrome-headless-shell)
    browser=${candidates[-1]}
fi
[[ -x $browser ]]
export FILM_BROWSER="$browser"
[[ ! -e $run ]] || mv "$run" "$(mktemp -d "$FILM_WORK/prior-recordings.XXXXXX")"
mkdir -p "$run"

pair=$FILM_SOURCE/scripts/run-two-guests.sh
cleanup() {
    local status=$?
    trap - EXIT
    if (( status != 0 )) && [[ -f $run/load-before.txt ]]; then
        QVM_TIMEOUT=10 qvm ssh "$relay" 'cat /tmp/film/relay-load.log' >"$run/load-relay.log" 2>&1 || :
        QVM_TIMEOUT=10 qvm ssh "$breaker" 'cat /tmp/film/breaker-load.log' >"$run/load-breaker.log" 2>&1 || :
        QVM_TIMEOUT=10 qvm ssh "$relay" 'cat /tmp/film/events.jsonl' >"$run/load-events.jsonl" 2>&1 || :
    fi
    bash "$pair" --down >"$run/guest-stop.log" 2>&1 || status=1
    local name state
    for name in "$relay" "$breaker"; do
        state=$(qvm list | awk -v name="$name" '$1 == name {print $2}')
        if [[ $state == inactive ]]; then
            printf 'Guest %s down. State inactive.\n' "$name" | tee -a "$run/shutdown.txt"
        else
            printf 'Guest %s state %s.\n' "$name" "${state:-unknown}" >&2
            status=1
        fi
    done
    exit "$status"
}
if qvm list | awk -v a="$relay" -v b="$breaker" '
    ($1 == a || $1 == b) && $2 == "active" {found = 1} END {exit !found}'; then
    echo 'A film guest is already active.' >&2
    exit 1
fi
qvm list | awk '$2 == "active" {active++} END {exit (active > 10)}' ||
    { echo 'More than ten guests are active.' >&2; exit 1; }
awk '/^MemAvailable:/ {exit ($2 < 16 * 1024 * 1024)}' /proc/meminfo ||
    { echo 'Less than 16 GiB is available.' >&2; exit 1; }
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
bash "$pair" >"$run/cards.log" 2>"$run/guest-start.log"
read -r relay_card relay_mac < <(awk -v name="$relay" '$1 == name {gsub(/[()]/, "", $5); print $4, $5}' "$run/cards.log")
read -r breaker_card breaker_mac < <(awk -v name="$breaker" '$1 == name {gsub(/[()]/, "", $5); print $4, $5}' "$run/cards.log")
[[ $relay_card =~ ^[[:alnum:]_]+$ && $breaker_card =~ ^[[:alnum:]_]+$ ]]
mac='^([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}$'
[[ $relay_mac =~ $mac && $breaker_mac =~ $mac ]]
export FILM_RELAY_CARD="$relay_card" FILM_BREAKER_MAC="$breaker_mac"

cat >"$run/current.conf" <<'EOF'
pickup_a = 600
delay_ms = 1500
curve = definite_time
hysteresis_a = 20
EOF
# Space the faults so the viewer can read each row as it appears.
sed 's/1500/1000/' "$run/current.conf" >"$run/load.conf"
qvm ssh "$relay" 'mkdir -p /tmp/film'
qvm ssh "$breaker" 'mkdir -p /tmp/film'
qvm sudo "$relay" 'hostname relay'
qvm sudo "$breaker" 'hostname breaker'
qvm put "$relay" "$build/grid-relay" "$build/relay-page-qnx" "$run/current.conf" \
    "$run/load.conf" \
    "$FILM_SOURCE/demo/page/"{index.html,page.js,page.css} /tmp/film/
qvm put "$breaker" "$build/sim-breaker" /tmp/film/
qvm ssh "$relay" 'cd /tmp/film && chmod +x grid-relay relay-page-qnx'
qvm ssh "$breaker" 'cd /tmp/film && chmod +x sim-breaker'

start_breaker() {
    qvm sudo "$breaker" "cd /tmp/film && {
        env GRID_PEER_MAC=$relay_mac ./sim-breaker $breaker_card ${2:-} </dev/null >$1 2>&1 &
        echo \$! >breaker.pid
    }"
    wait_line "$breaker" '^Breaker ready: closed$' "$1"
}

start_relay() {
    local name=$1 settings=$2
    shift 2
    qvm ssh "$relay" 'cd /tmp/film && : >events.jsonl && rm -f breaker.log'
    qvm sudo "$relay" "cd /tmp/film && {
        env GRID_PEER_MAC=$breaker_mac ./grid-relay $relay_card $settings events.jsonl $* </dev/null >relay-$name.log 2>&1 &
        echo \$! >relay.pid
    }"
    wait_line "$relay" '^Relay ready:' "relay-$name.log"
}

stop_relay() {
    stop_process "$relay" relay
    qvm sudo "$relay" 'pid=$(cat /tmp/film/relay.pid)
        for attempt in 1 2 3 4 5; do
            kill -0 "$pid" 2>/dev/null || exit 0
            sleep 1
        done
        exit 1'
}

start_breaker breaker-live.log
start_relay live current.conf
qvm ssh "$relay" 'cd /tmp/film && (./relay-page-qnx 8080 . events.jsonl . </dev/null >page.log 2>&1 &)'
wait_line "$relay" '^Page port: 8080$' page.log
capture_page 01-fault
encode_page 01-fault
stop_relay
stop_process "$breaker" breaker
wait_line "$breaker" '^Breaker stopped:' breaker-live.log

start_breaker breaker-repeats.log --test-reclose
start_relay repeats current.conf batch 3
capture_page 02-repeats
encode_page 02-repeats
stop_relay

start_breaker breaker-load.log --test-reclose
qvm ssh "$relay" 'cd /tmp/film && : >events.jsonl && rm -f breaker.log'
flock /tmp/qnx-timing.lock bash film/record.sh timing
encode_page 02-timing
stop_process "$breaker" breaker
wait_line "$breaker" '^Breaker stopped:' breaker-load.log
sed -n '/^Browser closed\./p' "$run/browser.log" >"$run/shutdown.txt"
