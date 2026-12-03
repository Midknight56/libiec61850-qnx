#!/usr/bin/env bash
# Use this repository's own guest manager first.
PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/tools:$PATH"
# Also supplies guest start and cleanup functions to skeleton.sh.
set -euo pipefail

start_guest() {
    local name=$1 message attempt
    shift
    for ((attempt=0; attempt<=15; attempt++)); do
        if message=$(qvm up "$name" "$@" 2>&1); then
            started+=("$name")
            return 0
        fi
        case $message in
            *'limit reached:'*)
                echo "$message" >&2
                (( attempt < 15 )) || return 1
                sleep 120 ;;
            *'did not answer ssh'*|*'stopped while booting'*)
                started+=("$name")
                echo "$message" >&2; return 1 ;;
            *) echo "$message" >&2; return 1 ;;
        esac
    done
}

stop_started() {
    local name
    for name in "${started[@]}"; do qvm down "$name"; done
}

print_bus_card() {
    local name=$1 mac card
    mac=$(qvm info "$name" | sed -n 's/^bus2=.*second card, mac \([^)]*\)).*/\1/p')
    [[ -n $mac ]]
    card=$(qvm ssh "$name" ifconfig -a | awk -v mac="$mac" '
        /^[^[:space:]]+:/ {card=$1; sub(/:$/, "", card)}
        tolower($1) == "ether" && tolower($2) == tolower(mac) {print card}
    ')
    [[ $card =~ ^[a-zA-Z0-9_]+$ ]] || { echo "No unique card for $mac on $name" >&2; return 1; }
    qvm sudo "$name" ifconfig "$card" up
    printf '%s second card %s (%s)\n' "$name" "$card" "$mac"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    prefix=${GUEST_PREFIX:-iec-f12}
    [[ $prefix =~ ^[a-z0-9][a-z0-9-]{0,28}$ ]] || exit 2
    names=("$prefix-1" "$prefix-2")
    work=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/foundation-12}
    mkdir -p "$work"
    exec 8>"$work/$prefix.lock"
    flock -n 8 || { echo "$prefix is in use" >&2; exit 1; }
    owner="$work/$prefix.pair"
    case ${1:-} in
        --down)
            if [[ -f $owner ]]; then
                for name in "${names[@]}"; do qvm down "$name"; done
                rm -f "$owner"
            fi ;;
        '')
            [[ ! -e $owner ]] || { echo "Use --down to release the existing pair" >&2; exit 1; }
            started=()
            trap stop_started EXIT
            trap 'exit 130' INT
            trap 'exit 143' TERM
            for name in "${names[@]}"; do start_guest "$name" --bus2; print_bus_card "$name"; done
            touch "$owner"
            trap - EXIT ;;
        *) echo "usage: $0 [--down]" >&2; exit 2 ;;
    esac
fi
