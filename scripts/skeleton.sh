#!/usr/bin/env bash
set -euo pipefail
# Use this repository's own guest manager first.
PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/tools:$PATH"
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/scripts/run-two-guests.sh"
work=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/foundation-12}
prefix=${GUEST_PREFIX:-iec-f12}
[[ $prefix =~ ^[a-z0-9][a-z0-9-]{0,28}$ ]] || exit 2
guest=$prefix-1
server=$work/build-x86_64/examples/server_example_basic_io/server_example_basic_io
client=$work/build-host/examples/iec61850_client_example1/iec61850_client_example1
if [[ ! -x $client || ! -x $server ]]; then bash "$root/scripts/build.sh"; fi
exec 8>"$work/$prefix.lock"
flock -n 8 || { echo "$prefix is in use" >&2; exit 1; }
started=()
trap stop_started EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
start_guest "$guest"
port=$(qvm info "$guest" | tr ' ' '\n' | sed -n 's/^port8080=\([0-9]*\)$/\1/p')
[[ $port =~ ^[0-9]+$ ]]
qvm put "$guest" "$server" /tmp/
qvm ssh "$guest" 'cd /tmp && chmod +x server_example_basic_io && (./server_example_basic_io 8080 </dev/null >server.log 2>&1 &)'
qvm ssh "$guest" 'i=0; until netstat -an | grep -E "[.:]8080[[:space:]].*LISTEN" >/dev/null; do i=$((i+1)); [ "$i" -lt 15 ] || { cat /tmp/server.log; exit 1; }; sleep 1; done'
log=$work/skeleton-client.txt
timeout 90 stdbuf -oL "$client" 127.0.0.1 "$port" >"$log" 2>&1
head -n 8 "$log"
grep -qx 'Connected' "$log"
grep -Eq '^read float value: -?[0-9]+\.[0-9]+$' "$log"
grep -qx 'received report for simpleIOGenericIO/LLN0.RP.EventsRCB01' "$log"
if grep -Ei 'failed to connect|failed to read|report activation failed|Error triggering' "$log"; then exit 1; fi
echo "PASS: Linux client read the guest measurement and received its report"
