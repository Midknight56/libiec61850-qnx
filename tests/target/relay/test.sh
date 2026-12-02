#!/usr/bin/env bash
set -eo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
root=$(cd -- "$here/../../.." && pwd)
export FOUNDATION_WORK=${FOUNDATION_WORK:-$HOME/lane5/l5-12-f}
export GUEST_PREFIX=${GUEST_PREFIX:-l5-12-f}
mode=${1:-all}
case $mode in all|faults|quiet) ;; *) echo "Usage: $0 [all|faults|quiet] [log directory]" >&2; exit 2 ;; esac
(( $# <= 2 )) || exit 2
[[ $GUEST_PREFIX =~ ^[a-z0-9][a-z0-9-]{0,28}$ ]] || exit 2
mkdir -p "$FOUNDATION_WORK"
output=${2:-$(mktemp -d "$FOUNDATION_WORK/t6.XXXXXX")}
mkdir -p "$output"
printf 'T6 logs in %s\n' "$output"

if [[ ! -f $root/demo/gridrelay/qnx/relay.c || ! -f $root/demo/breaker/breaker.c ]]; then
    echo 'FAIL: trip and acknowledgement check has no relay or breaker program'
    exit 1
fi

exec 7>"$FOUNDATION_WORK/t6.lock"
flock -n 7
source "$HOME/qnx800/qnxsdp-env.sh" >/dev/null
set -u
export QVM_TIMEOUT=${QVM_TIMEOUT:-30}
relay=$GUEST_PREFIX-1
breaker=$GUEST_PREFIX-2
pair=$root/scripts/run-two-guests.sh
chrome=${CHROME:-$HOME/.cache/qnx-browser/chrome-headless-shell-linux64/chrome-headless-shell}

bash "$root/scripts/build.sh" configure >"$output/build.log" 2>&1
cmake --build "$FOUNDATION_WORK/build-x86_64" --parallel "${BUILD_JOBS:-2}" \
    --target iec61850 >>"$output/build.log" 2>&1
make -C "$root/demo/gridrelay/qnx" guest >>"$output/build.log" 2>&1
if [[ $mode != quiet ]]; then
    make -C "$root/demo/page" guest OUT="$FOUNDATION_WORK" >>"$output/build.log" 2>&1
    [[ -x $chrome ]] || { echo 'Set CHROME to a headless browser program' >&2; exit 1; }
fi

pair_started=false
cleanup() {
    local status=$?
    if $pair_started; then
        bash "$pair" --down >"$output/guests-down.log" 2>&1 || status=1
        if ! qvm list | awk -v a="$relay" -v b="$breaker" '
            ($1 == a || $1 == b) && $2 == "active" { active = 1 }
            END { exit active }
        '; then
            echo 'FAIL: a T6 guest is still active' >&2
            status=1
        fi
    fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
bash "$pair" >"$output/cards.log"
pair_started=true
relay_card=$(awk -v name="$relay" '$1 == name {print $4}' "$output/cards.log")
breaker_card=$(awk -v name="$breaker" '$1 == name {print $4}' "$output/cards.log")
[[ $relay_card =~ ^[[:alnum:]_]+$ && $breaker_card =~ ^[[:alnum:]_]+$ ]]

cat >"$output/current.conf" <<'EOF'
pickup_a = 600
delay_ms = 5
curve = definite_time
hysteresis_a = 20
EOF
qvm ssh "$relay" 'mkdir -p /tmp/t6'
qvm ssh "$breaker" 'mkdir -p /tmp/t6'
qvm put "$relay" "$FOUNDATION_WORK/grid-relay" "$output/current.conf" /tmp/t6/
qvm put "$breaker" "$FOUNDATION_WORK/sim-breaker" /tmp/t6/
qvm sudo "$breaker" 'chmod +x /tmp/t6/sim-breaker'
qvm sudo "$relay" 'chmod +x /tmp/t6/grid-relay'

run_case() {
    local name=$1 value=$2 timeout=$3 port
    qvm sudo "$breaker" "cd /tmp/t6 && ./sim-breaker $breaker_card --test-reclose </dev/null >$name-breaker.log 2>&1 & echo \$! >/tmp/t6/breaker.pid"
    qvm ssh "$breaker" "i=0; until grep -qx 'Breaker ready: closed' /tmp/t6/$name-breaker.log; do i=\$((i+1)); [ \$i -lt 10 ] || exit 1; sleep 1; done"

    if [[ $name == faults ]]; then
        port=$(qvm info "$relay" | tr ' ' '\n' | sed -n 's/^port8080=\([0-9]*\)$/\1/p')
        [[ $port =~ ^[0-9]+$ ]]
        qvm put "$relay" "$FOUNDATION_WORK/relay-page-qnx" "$root/demo/page/index.html" \
            "$root/demo/page/page.js" "$root/demo/page/page.css" /tmp/t6/
        qvm ssh "$relay" 'cd /tmp/t6 && chmod +x relay-page-qnx && (./relay-page-qnx 8080 . faults.jsonl . </dev/null >page.log 2>&1 &)'
        qvm ssh "$relay" "i=0; until grep -qx 'Page port: 8080' /tmp/t6/page.log; do i=\$((i+1)); [ \$i -lt 10 ] || exit 1; sleep 1; done; grep -x 'Page priority: round robin 10' /tmp/t6/page.log"
    fi

    qvm sudo "$relay" "cd /tmp/t6 && (./grid-relay $relay_card current.conf $name.jsonl $name $value </dev/null >$name-relay.log 2>&1; echo \$? >$name.exit) </dev/null >/dev/null 2>&1 &"
    printf 'Started %s run with %s\n' "$name" "$value"
    if [[ $name == faults ]]; then
        python3 "$here/check.py" page "$root" "$output" "$chrome" "$port"
    fi
    QVM_TIMEOUT=$timeout qvm ssh "$relay" "until [ -s /tmp/t6/$name.exit ]; do sleep 1; done"
    qvm sudo "$breaker" 'kill -s TERM $(cat /tmp/t6/breaker.pid)'
    qvm ssh "$breaker" "i=0; until grep -q '^Breaker stopped:' /tmp/t6/$name-breaker.log; do i=\$((i+1)); [ \$i -lt 10 ] || exit 1; sleep 1; done"
    qvm get "$relay" "/tmp/t6/$name.exit" "$output"
    qvm get "$relay" "/tmp/t6/$name.jsonl" "$output"
    qvm get "$relay" "/tmp/t6/$name-relay.log" "$output"
    qvm get "$breaker" "/tmp/t6/$name-breaker.log" "$output"
    if [[ $(cat "$output/$name.exit") != 0 ]]; then
        cat "$output/$name-relay.log" >&2
        return 1
    fi
    python3 "$here/check.py" counts "$output" "$name" "$value"
}

if [[ $mode != quiet ]]; then run_case faults 1000 300; fi
if [[ $mode != faults ]]; then run_case quiet 3600 3900; fi
