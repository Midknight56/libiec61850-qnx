#!/usr/bin/env bash

guest_pair() {
    if [[ ! $1 =~ ^iec-g([1-9][0-9]{0,2})$ ]]; then
        echo 'Set GUEST_PREFIX to the first assigned guest, for example iec-g1.' >&2
        return 2
    fi
    relay_guest=$1
    breaker_guest=iec-g$((BASH_REMATCH[1] + 1))
}

guest_slot_free() {
    local needed=${1:-1}
    qvm list | awk -v needed="$needed" '
        /^(dcmtk|iec)-/ && $2 == "active" { active++ }
        END { exit (active + needed > 2) }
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
            if ($1 ~ /^(dcmtk|iec)-/) active++
            if ($1 == relay || $1 == breaker) pair++
        }
        END {
            if (active != 2 || pair != 2) {
                print "Expected both assigned guests and no other shared guests." > "/dev/stderr"
                exit 1
            }
            print (scope == "host" ? total : pair)
        }
    '
}
