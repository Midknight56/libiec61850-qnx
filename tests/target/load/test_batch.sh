#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/12-T-relay-events}
mkdir -p "$work"
out=$(mktemp -d "$work/batch-check.XXXXXX")
trap 'rm -f -- "$out/events.jsonl" "$out/breaker.log"; rmdir -- "$out"' EXIT

python3 - "$out" <<'PY'
import json
import sys
from pathlib import Path

out = Path(sys.argv[1])
with (out / "events.jsonl").open("w") as events, (out / "breaker.log").open("w") as breaker:
    for seq in range(1, 1001):
        at = seq * 100
        trip = at + (5 if seq <= 500 else 6)
        for kind, time in (("pickup", at), ("trip", trip), ("breaker_open", trip + 2), ("reset", trip + 12)):
            print(json.dumps({"sequence": seq, "kind": kind, "time_ms": time, "current_a": 0}), file=events)
        print(f"Breaker opened: {seq}", file=breaker)
PY

check() {
    python3 "$here/check_batch.py" "$out/events.jsonl" "$out/breaker.log" 1000 2
}
report=$(check)
grep -Fxq "PASS: 1000 of 1000 trips delivered and acknowledged." <<<"$report"
if ! report=$(python3 "$here/check_batch.py" "$out/events.jsonl" "$out/breaker.log" 1000 7); then
    echo 'FAIL: the batch report must accept more than two active guests on the host.'
    exit 1
fi
grep -Fq 'Active test guests: 2. Active guests on the host at start: 7.' <<<"$report"
report=$(check)
grep -Fxq "Pickup to trip: median 5.5 ms, worst 6 ms. Active test guests: 2. Active guests on the host at start: 2. Measured in the QEMU emulator on an x86_64 PC." <<<"$report"
grep -Fxq "Trip to acknowledgement: median 2 ms, worst 2 ms. Active test guests: 2. Active guests on the host at start: 2. Measured in the QEMU emulator on an x86_64 PC." <<<"$report"
echo "PASS: batch fixture counts 1000 distinct deliveries and calculates both medians and maxima"
sed -i '${s/1000/999/;}' "$out/breaker.log"
if result=$(check 2>&1) || [[ $result != *"breaker deliveries do not match"* ]]; then
    printf 'FAIL: expected a delivery mismatch\n%s\n' "$result"
    exit 1
fi
sed -i '${s/999/1000/;}' "$out/breaker.log"
sed -i '/"sequence": 1000, "kind": "breaker_open"/d' "$out/events.jsonl"
if result=$(check 2>&1) || [[ $result != *"expected 4000 events, found 3999"* ]]; then
    printf 'FAIL: expected a missing acknowledgement\n%s\n' "$result"
    exit 1
fi
echo "PASS: missing deliveries and acknowledgements are rejected"
