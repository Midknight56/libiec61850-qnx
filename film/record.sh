#!/usr/bin/env bash
set -euo pipefail

relay=${GUEST_PREFIX}-1
breaker=${GUEST_PREFIX}-2
run=$FILM_WORK/recordings
build=$FOUNDATION_WORK
model=${FILM_MODEL:-$HOME/build/libiec61850-qnx/12-g/model/qwen2.5-0.5b-instruct-q4_0.gguf}
completion=${FILM_COMPLETION:-$HOME/build/libiec61850-qnx/12-g/model/llama-b9000/llama-completion}
export FILM_MODEL="$model" FILM_COMPLETION="$completion"
export PATH="$FILM_SOURCE/tools:$PATH" TERM=dumb

port() {
    qvm info "$1" | tr ' ' '\n' | sed -n "s/^$2=\([0-9]*\)$/\1/p"
}

terminal() {
    sshpass -p qnxuser ssh -tt -o LogLevel=ERROR -o StrictHostKeyChecking=no \
        -o UserKnownHostsFile=/dev/null -p "$(port "$1" ssh_port)" qnxuser@127.0.0.1 \
        'cd /tmp/film && export ENV=/dev/null PS1="QNX> " TERM=dumb && exec sh -i'
}

record_terminal() {
    local command
    printf -v command '%q ' asciinema rec --overwrite --quiet --cols 84 --rows 18 \
        -c "bash film/record.sh $1" "$run/$2.cast"
    script -qec "$command" /dev/null >"$run/$2.log" 2>&1
    [[ -s $run/$2.cast ]]
}

case ${1:-} in
    repeats)
        {
            sleep 0.8
            printf 'uname -a\n'
            sleep 0.9
            printf './run-relay\n'
            sleep 1
            printf 'exit\n'
        } | terminal "$relay"
        qvm sudo "$breaker" 'kill -s TERM $(cat /tmp/film/breaker.pid)'
        {
            sleep 0.8
            printf 'cat counts-breaker.log\n'
            sleep 1
            printf 'exit\n'
        } | terminal "$breaker"
        touch "$run/repeats.done"
        exit ;;
    client)
        {
            sleep 0.7
            printf './client | head -n 5\n'
            sleep 4
            printf 'exit 0\n'
        } | terminal "$breaker"
        touch "$run/client.done"
        exit ;;
    settings)
        cd "$run"
        export PS4='> '
        cat >apply <<'EOF'
#!/usr/bin/env bash
unshare -Urn python3 -B "$FILM_SOURCE/demo/ai/settings.py" \
    --checker "$FOUNDATION_WORK/relay-check" --state settings --model "$FILM_MODEL" \
    --completion "$FILM_COMPLETION" --sentence "$1" --show-candidate
result=$?
printf '\n'
head -n 1 settings/result.txt
exit "$result"
EOF
        chmod +x apply
        sleep 0.5
        ( set -x; ./apply "Trip if current is over 600 A for 100 ms" )
        cp settings/accepted.conf settings-before.conf
        sleep 1
        result=0
        ( set -x; ./apply "Trip over 11000 A after 100 ms with hysteresis of 20 A" ) || result=$?
        [[ $result == 1 ]]
        [[ $(cat settings/result.txt) == $'Rejected\nRELAY_ERR_PICKUP' ]]
        cmp settings-before.conf settings/accepted.conf
        printf '\nAccepted file unchanged.\n'
        cat settings/accepted.conf
        touch settings.done
        exit ;;
esac

browser=${CHROME:-}
if [[ -z $browser ]]; then
    candidates=("$HOME"/.cache/ms-playwright/chromium_headless_shell-*/chrome-headless-shell-linux64/chrome-headless-shell)
    browser=${candidates[-1]}
fi
[[ -x $browser && -r $model && -x $completion ]]
[[ ! -e $run ]] || mv "$run" "$(mktemp -d "$FILM_WORK/prior-recordings.XXXXXX")"
mkdir -p "$run"

pair=$FILM_SOURCE/scripts/run-two-guests.sh
cleanup() {
    local status=$?
    trap - EXIT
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
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
bash "$pair" >"$run/cards.log" 2>"$run/guest-start.log"
read -r relay_card relay_mac < <(awk -v name="$relay" '$1 == name {gsub(/[()]/, "", $5); print $4, $5}' "$run/cards.log")
read -r breaker_card breaker_mac < <(awk -v name="$breaker" '$1 == name {gsub(/[()]/, "", $5); print $4, $5}' "$run/cards.log")
[[ $relay_card =~ ^[[:alnum:]_]+$ && $breaker_card =~ ^[[:alnum:]_]+$ ]]
mac='^([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}$'
[[ $relay_mac =~ $mac && $breaker_mac =~ $mac ]]

cat >"$run/current.conf" <<'EOF'
pickup_a = 600
delay_ms = 1500
curve = definite_time
hysteresis_a = 20
EOF
sed 's/1500/5/' "$run/current.conf" >"$run/count.conf"
cat >"$run/run-relay" <<EOF
#!/bin/sh
printf '%s\n' qnxuser | sudo -S -p '' env GRID_PEER_MAC=$breaker_mac \
    ./grid-relay $relay_card count.conf counts.jsonl faults 3 >counts-relay.log 2>&1 || exit
grep -x 'Planted faults: 3' counts-relay.log
EOF
examples=$build/build-x86_64/examples
cp "$examples/server_example_basic_io/server_example_basic_io" "$run/server"
qvm ssh "$relay" 'mkdir -p /tmp/film'
qvm ssh "$breaker" 'mkdir -p /tmp/film'
qvm sudo "$relay" 'hostname relay'
qvm sudo "$breaker" 'hostname breaker'
qvm put "$relay" "$build/grid-relay" "$build/relay-page-qnx" "$run/current.conf" \
    "$run/count.conf" "$run/run-relay" \
    "$FILM_SOURCE/demo/page/"{index.html,page.js,page.css} /tmp/film/
qvm put "$breaker" "$build/sim-breaker" "$build/client" "$run/server" /tmp/film/
qvm ssh "$relay" 'cd /tmp/film && chmod +x grid-relay relay-page-qnx run-relay'
qvm ssh "$breaker" 'cd /tmp/film && chmod +x sim-breaker client server'

start_breaker() {
    qvm sudo "$breaker" "cd /tmp/film && {
        env GRID_PEER_MAC=$relay_mac ./sim-breaker $breaker_card ${2:-} </dev/null >$1 2>&1 &
        echo \$! >breaker.pid
    }"
    qvm ssh "$breaker" "i=0; until grep -qx 'Breaker ready: closed' /tmp/film/$1; do
        i=\$((i+1)); [ \$i -lt 10 ] || exit 1; sleep 1; done"
}

start_breaker breaker-live.log
qvm sudo "$relay" "cd /tmp/film && {
    env GRID_PEER_MAC=$breaker_mac ./grid-relay $relay_card current.conf events.jsonl </dev/null >relay-live.log 2>&1 &
    echo \$! >relay.pid
}"
qvm ssh "$relay" 'cd /tmp/film && (./relay-page-qnx 8080 . events.jsonl . </dev/null >page.log 2>&1 &)'
qvm ssh "$relay" 'cd /tmp/film; i=0; until grep -q "^Relay ready:" relay-live.log && grep -qx "Page port: 8080" page.log; do i=$((i+1)); [ "$i" -lt 10 ] || exit 1; sleep 1; done'
python3 -B film/capture.py "$FILM_SOURCE" "$run" "$browser" "$relay" "$(port "$relay" port8080)" |
    tee "$run/browser.log"
sed -n '/^Browser closed\./p' "$run/browser.log" >"$run/shutdown.txt"

qvm sudo "$relay" 'kill -s TERM $(cat /tmp/film/relay.pid)'
qvm sudo "$breaker" 'kill -s TERM $(cat /tmp/film/breaker.pid)'
qvm ssh "$breaker" 'i=0; until grep -q "^Breaker stopped:" /tmp/film/breaker-live.log; do i=$((i+1)); [ "$i" -lt 10 ] || exit 1; sleep 1; done'
start_breaker counts-breaker.log --test-reclose
record_terminal repeats 02-repeats
[[ -f $run/repeats.done ]]
qvm get "$relay" /tmp/film/counts-relay.log "$run"
qvm get "$relay" /tmp/film/counts.jsonl "$run"
qvm get "$breaker" /tmp/film/counts-breaker.log "$run"
python3 -B "$FILM_SOURCE/tests/target/relay/check.py" counts "$run" counts 3 >"$run/relay-check.txt"

qvm ssh "$breaker" 'cd /tmp/film && (./server 8080 </dev/null > server.log 2>&1 &)'
qvm ssh "$breaker" 'i=0; until netstat -an | grep -E "[.:]8080[[:space:]].*LISTEN" >/dev/null; do i=$((i+1)); [ "$i" -lt 10 ] || exit 1; sleep 1; done'
record_terminal client 03-client
[[ -f $run/client.done ]]
grep -q 'PASS: read simpleIOGenericIO/GGIO1.AnIn1.mag.f' "$run/03-client.log"
grep -q 'PASS: subscribed and received simpleIOGenericIO/LLN0.RP.EventsRCB01' "$run/03-client.log"
record_terminal settings 04-settings
[[ -f $run/settings.done ]]
