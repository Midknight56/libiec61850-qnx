#!/usr/bin/env bash
set -eo pipefail
# Use this repository's own guest manager first.
PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)/tools:$PATH"
source ~/qnx800/qnxsdp-env.sh >/dev/null
set -u
cd "$(dirname "$0")/../../.."
export FOUNDATION_WORK="$HOME/build/libiec61850-qnx/12-g"
guest=iec-12-g-1
chrome=${CHROME:-$HOME/.cache/qnx-browser/chrome-headless-shell-linux64/chrome-headless-shell}
work=$FOUNDATION_WORK
mkdir -p "$work"
exec 9>"$work/guest.lock"
flock -n 9
if qvm list | awk -v name="$guest" '$1 == name && $2 == "active" {found = 1} END {exit !found}'; then
    echo "The page guest is already active" >&2
    exit 1
fi

make -C demo/page guest OUT="$work"
python3 -c 'from pathlib import Path; import sys; Path(sys.argv[1]).write_bytes(Path(sys.argv[2]).read_bytes().rstrip(b"\r\n"))' \
    "$work/events.jsonl" tests/host/page/core-events.jsonl
stop_guest() {
    qvm down "$guest" >"$work/guest-down.log" 2>&1
}
trap stop_guest EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
qvm up "$guest" --cpus 2 --mem 2G >"$work/guest-up.log" 2>&1
port=$(qvm info "$guest" | tr ' ' '\n' | sed -n 's/^port8080=\([0-9]*\)$/\1/p')
[[ $port =~ ^[0-9]+$ ]]
qvm ssh "$guest" 'mkdir -p /tmp/relay-page'
qvm put "$guest" "$work/relay-page-qnx" "$work/events.jsonl" \
    demo/page/index.html demo/page/page.js demo/page/page.css /tmp/relay-page/
qvm ssh "$guest" 'cd /tmp/relay-page && chmod +x relay-page-qnx && (./relay-page-qnx 8080 . events.jsonl . </dev/null >page.log 2>&1 &)'
qvm ssh "$guest" 'cd /tmp/relay-page; n=0; until grep -q "Page port: 8080" page.log; do n=$((n+1)); [ "$n" -lt 8 ] || { cat page.log; exit 1; }; sleep 1; done; grep -x "Page priority: round robin 10" page.log'
python3 tests/host/page/test_page.py . "$work" --chrome "$chrome" --guest-port "$port"
stop_guest
trap - EXIT
qvm list | awk -v name="$guest" '$1 == name && $2 == "active" {found = 1} END {exit found}'
echo "PASS: page guest stopped"
