#!/usr/bin/env bash
set -euo pipefail
# Use this repository's own guest manager first.
PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)/tools:$PATH"
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
export FOUNDATION_WORK=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/12-a}
prefix=${GUEST_PREFIX:-iec-12-a}
[[ $prefix =~ ^[a-z0-9][a-z0-9-]{0,28}$ ]] || exit 2
guest=$prefix-1
work=$FOUNDATION_WORK
src=$work/_upstream/libiec61850
build=$work/build-x86_64
server=$build/examples/server_example_basic_io/server_example_basic_io
binary=$work/transport-check
mkdir -p "$work"
exec 8>"$work/$prefix.lock"
flock -n 8 || { echo "$prefix is in use" >&2; exit 1; }

if [[ -z ${QNX_TARGET:-} ]]; then
    set +u
    source "$HOME/qnx800/qnxsdp-env.sh" >/dev/null
    set -u
fi
if ! bash "$root/scripts/build.sh" qnx >"$work/transport-build.log" 2>&1; then
    tail -30 "$work/transport-build.log" >&2
    exit 1
fi
qcc -Vgcc_ntox86_64 -std=gnu11 -Wall -Wextra -Werror \
    -I"$src/hal/inc" -I"$src/src/iec61850/inc" -I"$src/src/mms/inc" \
    -I"$src/src/common/inc" -I"$src/src/logging" \
    "$here/transport.c" "$build/src/libiec61850.a" "$build/hal/libhal.a" -lsocket -lm -o "$binary"

source "$root/scripts/run-two-guests.sh"
started=()
trap stop_started EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
start_guest "$guest" --cpus 2 --mem 2G
qvm put "$guest" "$server" "$binary" /tmp/
qvm ssh "$guest" 'cd /tmp && chmod +x server_example_basic_io transport-check && (./server_example_basic_io 8080 </dev/null >transport-server.log 2>&1 &)'
qvm ssh "$guest" 'i=0; until netstat -an | grep -E "[.:]8080[[:space:]].*LISTEN" >/dev/null; do i=$((i+1)); [ "$i" -lt 15 ] || { cat /tmp/transport-server.log; exit 1; }; sleep 1; done'
QVM_TIMEOUT=45 qvm ssh "$guest" /tmp/transport-check
