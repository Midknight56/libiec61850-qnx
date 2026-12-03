#!/usr/bin/env bash

guest_pair() {
    # Any valid guest name works. A name ending in a number N pairs with N + 1
    # (iec-g1 and iec-g2). Any other name gets -relay and -breaker added.
    if [[ ! $1 =~ ^[a-z0-9][a-z0-9-]{0,21}$ ]]; then
        echo 'Set GUEST_PREFIX to a guest name of lower case letters, digits and dashes, for example iec-g1.' >&2
        return 2
    fi
    if [[ $1 =~ ^(.*[^0-9])([1-9][0-9]{0,2})$ ]]; then
        relay_guest=$1
        breaker_guest=${BASH_REMATCH[1]}$((BASH_REMATCH[2] + 1))
    else
        relay_guest=$1-relay
        breaker_guest=$1-breaker
    fi
}

guest_slot_free() {
    # GUEST_LIMIT is how many test guests this PC may run at once (default 2).
    local needed=${1:-1} limit=${GUEST_LIMIT:-2}
    [[ $limit =~ ^[1-9][0-9]?$ ]] || { echo 'Set GUEST_LIMIT to a number from 1 to 99.' >&2; return 2; }
    qvm list | awk -v needed="$needed" -v limit="$limit" '
        /^(dcmtk|iec)-/ && $2 == "active" { active++ }
        END { exit (active + needed > limit) }
    '
}

wait_guest_slots() {
    local needed=$1
    until guest_slot_free "$needed"; do
        echo 'Waiting for the assigned guest slots.' >&2
        sleep 15
    done
}

active_test_guests() {
    qvm list | awk -v relay="$relay_guest" -v breaker="$breaker_guest" -v scope="${1:-test}" '
        $2 == "active" {
            total++
            if ($1 == relay || $1 == breaker) pair++
        }
        END {
            if (pair != 2) {
                print "Expected both test guests to be active." > "/dev/stderr"
                exit 1
            }
            print (scope == "host" ? total : pair)
        }
    '
}
