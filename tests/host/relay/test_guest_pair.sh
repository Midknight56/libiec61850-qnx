#!/usr/bin/env bash
set -eo pipefail
root=$(cd -- "$(dirname -- "$0")/../../.." && pwd)
source "$root/tests/target/relay/guest-pair.sh"
unset GUEST_LIMIT # the checks below expect the default limit of 2

guest_pair iec-g1
[[ $relay_guest == iec-g1 && $breaker_guest == iec-g2 ]]
guest_pair iec-g3
[[ $relay_guest == iec-g3 && $breaker_guest == iec-g4 ]]
guest_pair iec-f12
[[ $relay_guest == iec-f12 && $breaker_guest == iec-f13 ]]
guest_pair iec-gate
[[ $relay_guest == iec-gate-relay && $breaker_guest == iec-gate-breaker ]]
if guest_pair Bad_Name 2>/dev/null; then exit 1; fi
guest_pair iec-g1

listing='NAME STATE SSH
dcmtk-g2 inactive 22200
iec-g1 active 22210
iec-g2 active 22220
another-g1 active 22230'
qvm() { [[ $1 == list ]] && printf '%s\n' "$listing"; }
[[ $(active_test_guests) == 2 ]]
if [[ $(active_test_guests host) != 3 ]]; then
    echo 'FAIL: the host count must include the other active guest.'
    exit 1
fi
if guest_slot_free; then exit 1; fi

listing=${listing/iec-g2 active/iec-g2 inactive}
guest_slot_free
if guest_slot_free 2; then exit 1; fi
if active_test_guests 2>/dev/null; then exit 1; fi

listing+=$'\ndcmtk-g1 active 22240'
if guest_slot_free; then exit 1; fi
if active_test_guests 2>/dev/null; then exit 1; fi
GUEST_LIMIT=4 guest_slot_free 2
if GUEST_LIMIT=4 guest_slot_free 3; then exit 1; fi
if GUEST_LIMIT=x guest_slot_free 2>/dev/null; then exit 1; fi

echo 'PASS: guest pair names, shared guest slots and active test pair.'
