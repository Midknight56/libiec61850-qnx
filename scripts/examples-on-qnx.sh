#!/usr/bin/env bash
set -euo pipefail
# Use this repository's own guest manager first.
PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/tools:$PATH"

root=$(cd "$(dirname "$0")/.." && pwd)
tests=$root/tests/target/examples
if [[ ${1:-} == --tls ]]; then
    shift
    if (( $# > 1 )); then
        echo "Usage: $0 --tls [new log directory]" >&2
        exit 2
    fi
    export FOUNDATION_WORK=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/12-i}
    export GUEST_PREFIX=${GUEST_PREFIX:-iec-12-i}
    bash "$root/scripts/fetch-third-party.sh"
    exec 7>"$FOUNDATION_WORK/tls-build.lock"
    flock -n 7 || { echo "An example build is already running in $FOUNDATION_WORK" >&2; exit 1; }
    bash "$root/scripts/build.sh" qnx
    exec bash "$root/tests/target/tls/test.sh" "$@"
fi
export FOUNDATION_WORK=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/12-d}
export GUEST_PREFIX=${GUEST_PREFIX:-iec-12-d}
export QVM_TIMEOUT=${QVM_TIMEOUT:-30}
[[ $GUEST_PREFIX =~ ^[a-z0-9][a-z0-9-]{0,28}$ ]] || exit 2
if (( $# > 1 )); then
    echo "usage: $0 [new log directory]" >&2
    exit 2
fi

work=$FOUNDATION_WORK
build=$work/build-x86_64
guest=$GUEST_PREFIX-1
mkdir -p "$work"
exec 6>"$work/$GUEST_PREFIX.examples.lock"
flock -n 6 || { echo "$GUEST_PREFIX already has an example run" >&2; exit 1; }
if (( $# )); then
    mkdir -- "$1"
    logs=$(cd "$1" && pwd)
else
    logs=$(mktemp -d "$work/examples.XXXXXX")
fi
echo "T4 logs in $logs"
if ! bash "$root/scripts/build.sh" all >"$logs/build.log" 2>&1; then
    echo "Example build did not complete. See $logs/build.log" >&2
    exit 1
fi

active=$(qvm list)
if awk -v prefix="$GUEST_PREFIX" '
    ($1 == prefix "-1" || $1 == prefix "-2") && $2 == "active" { found=1 }
    END { exit !found }
' <<<"$active" || [[ -e $work/$GUEST_PREFIX.pair ]]; then
    echo "Use an unused guest prefix and work directory for T4." >&2
    exit 1
fi

pair=$root/scripts/run-two-guests.sh
cleanup() {
    local status=$? name
    if [[ -e $work/$GUEST_PREFIX.pair ]]; then
        bash "$pair" --down >>"$logs/cleanup.log" 2>&1 || status=1
    fi
    active=$(qvm list) || status=1
    for name in "$guest" "$GUEST_PREFIX-2"; do
        if awk -v name="$name" '$1 == name && $2 == "active" { found=1 } END { exit !found }' <<<"$active"; then
            qvm down "$name" >>"$logs/cleanup.log" 2>&1 || status=1
        fi
    done
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

run_data() (
    set -e
    source "$pair"
    exec 8>"$work/$GUEST_PREFIX.lock"
    flock -n 8
    started=()
    trap stop_started EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    start_guest "$guest" --cpus 2 --mem 2G
    local port server client
    port=$(qvm info "$guest" | tr ' ' '\n' | sed -n 's/^port8080=\([0-9]*\)$/\1/p')
    [[ $port =~ ^[0-9]+$ ]]
    server=$build/examples/server_example_basic_io/server_example_basic_io
    client=$work/build-host/examples/iec61850_client_example1/iec61850_client_example1
    qvm put "$guest" "$server" /tmp/
    qvm ssh "$guest" 'cd /tmp && chmod +x server_example_basic_io && (./server_example_basic_io 8080 </dev/null >examples-server.log 2>&1 &)'
    qvm ssh "$guest" '
        i=0
        until netstat -an | grep -Eq "[.:]8080[[:space:]].*LISTEN"; do
            i=$((i+1))
            [ "$i" -lt 15 ] || exit 1
            sleep 1
        done
        echo "Server listening on port 8080"
    ' >"$logs/server-ready.log"
    timeout 90 stdbuf -oL "$client" 127.0.0.1 "$port" >"$logs/client.log" 2>&1
)

set +e
run_data >"$logs/data.log" 2>&1
data_status=$?
# The raw peer check matches the sender and tag and checks the decoded values.
timeout 240 bash "$root/tests/target/ethernet/test.sh" "$logs/raw" >"$logs/raw.log" 2>&1
raw_status=$?
set -e

inventory=$logs/inventory.md
source_dir=$work/_upstream/libiec61850
export PYTHONDONTWRITEBYTECODE=1
python3 "$tests/write_inventory.py" "$inventory" "$source_dir" "$build" "$logs" "$data_status" "$raw_status"
echo "T4 inventory in $inventory"
if (( data_status || raw_status )); then
    printf 'T4 checks did not complete. Data exit %s, raw exit %s. See %s\n' "$data_status" "$raw_status" "$logs" >&2
    exit 1
fi
python3 "$tests/test_inventory.py" "$inventory" "$source_dir" "$build" "$logs"
