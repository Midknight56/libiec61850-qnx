#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/12-T-relay-events}
mkdir -p "$work"
out=$(mktemp -d "$work/receipt.XXXXXX")
trap 'rm -f -- "$out/cpu.jsonl" "$out/page.jsonl" "$out/restart.jsonl"; rmdir -- "$out"' EXIT

cat >"$out/cpu.jsonl" <<'EOF'
{"sequence":1,"time_ms":100,"kind":"pickup","current_a":700}
{"sequence":1,"time_ms":120,"kind":"trip","current_a":700}
{"sequence":1,"time_ms":120,"kind":"trip","current_a":700}
{"sequence":2,"time_ms":125,"kind":"breaker_open","current_a":700}
EOF
cat >"$out/page.jsonl" <<'EOF'
{"sequence":2,"time_ms":200,"kind":"pickup","current_a":700}
{"sequence":2,"time_ms":230,"kind":"trip","current_a":700}
{"sequence":2,"time_ms":240,"kind":"breaker_open","current_a":700}
EOF
cat >"$out/restart.jsonl" <<'EOF'
{"sequence":1,"time_ms":300,"kind":"pickup","current_a":700}
{"sequence":1,"time_ms":330,"kind":"trip","current_a":700}
{"sequence":1,"time_ms":335,"kind":"breaker_open","current_a":700}
EOF

check() {
    python3 "$here/check_receipts.py" "$out/cpu.jsonl" "$out/page.jsonl" "$out/restart.jsonl"
}
if result=$(check 2>&1); then
    echo "FAIL: CPU load accepted a fault without its acknowledgement"
    exit 1
fi
if [[ $result != 'CPU load: missing breaker acknowledgement for sequence 1' ]]; then
    printf 'FAIL: receipt assertion did not run as expected\n%s\n' "$result"
    exit 1
fi
printf '%s\n' '{"sequence":1,"time_ms":126,"kind":"breaker_open","current_a":700}' >>"$out/cpu.jsonl"
result=$(check)
echo 'Saved example events. These times come from the test data.'
grep -Fx 'CPU load: 1 distinct trip, 20 ms pickup to trip, 6 ms trip to breaker acknowledgement' <<<"$result"
grep -Fx 'Page traffic: 1 distinct trip, 30 ms pickup to trip, 10 ms trip to breaker acknowledgement' <<<"$result"
grep -Fx 'After relay restart: 1 distinct trip, 30 ms pickup to trip, 5 ms trip to breaker acknowledgement' <<<"$result"
result=$(python3 "$here/check_receipts.py" --active-guests 7 6 8 "$out/cpu.jsonl" "$out/page.jsonl" "$out/restart.jsonl")
grep -Fxq 'Page traffic: 1 distinct trip, 30 ms pickup to trip, 10 ms trip to breaker acknowledgement. Active test guests: 2. Active guests on the host at start: 6. Measured in the QEMU emulator on an x86_64 PC.' <<<"$result"

sed -i 's/"sequence":2/"sequence":1/g' "$out/page.jsonl"
if result=$(check 2>&1) || [[ $result != 'Page traffic: sequence 1 reused before restart' ]]; then
    printf 'FAIL: check accepted a reused sequence or returned the wrong error\n%s\n' "$result"
    exit 1
fi
echo "PASS: rejects wrong and reused sequences and counts repeated trips once"
