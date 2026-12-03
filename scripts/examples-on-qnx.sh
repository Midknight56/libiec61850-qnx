#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "$0")/.." && pwd)
export PATH="$root/tools:$PATH"
tests=$root/tests/target/examples
export LC_ALL=C
export QVM_TIMEOUT=${QVM_TIMEOUT:-90}

if [[ ${1:-} == --tls ]]; then
    shift
    export FOUNDATION_WORK=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/12-U/secure-link}
    bash "$root/scripts/fetch-third-party.sh"
    exec 7>"$FOUNDATION_WORK/tls-build.lock"
    flock -n 7
    bash "$root/scripts/build.sh" qnx
    exec bash "$root/tests/target/tls/test.sh" "$@"
fi

export FOUNDATION_WORK=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/12-U/examples}
work=$FOUNDATION_WORK
build=$work/build-x86_64
source_dir=$work/_upstream/libiec61850
guest=${EXAMPLES_GUEST:-iec-g1}
peer=${EXAMPLES_PEER:-iec-g2}
[[ $guest =~ ^[a-z0-9][a-z0-9-]{0,30}$ && $peer =~ ^[a-z0-9][a-z0-9-]{0,30}$ && $guest != "$peer" ]] || exit 2
build_only=0
if [[ ${1:-} == --build-only ]]; then
    build_only=1
    shift
fi
if (( $# > 1 )); then
    echo "Usage: $0 [--build-only] [new log directory]" >&2
    exit 2
fi

mkdir -p "$work"
exec 6>"$work/examples.lock"
flock -n 6
if (( $# )); then
    mkdir -- "$1"
    logs=$(cd "$1" && pwd)
else
    logs=$(mktemp -d "$work/examples.XXXXXX")
fi
echo "T4 logs in $logs"
if ! bash "$root/scripts/build.sh" qnx >"$logs/build.log" 2>&1; then
    echo "Example build did not complete. See $logs/build.log" >&2
    exit 1
fi
inventory=$logs/inventory.md
write_inventory() {
    python3 -B "$tests/write_inventory.py" "$inventory" "$source_dir" "$build" "$logs"
}
if (( build_only )); then
    write_inventory
    exit 0
fi
write_inventory >/dev/null
if [[ ! -f /mnt/d/Projects/qnx-entries/_data/lane5-machines-ok ]]; then
    echo "Guest run awaits machine approval. See $inventory" >&2
    exit 1
fi

journal_work=$work/journal-build
(
    export FOUNDATION_WORK=$journal_work
    bash "$root/scripts/fetch-third-party.sh"
    bash "$root/scripts/build.sh" configure
    source "$HOME/qnx800/qnxsdp-env.sh" >/dev/null
    cmake --build "$journal_work/build-x86_64" --parallel "${BUILD_JOBS:-2}" --target server_example_logging
) >"$logs/journal-build.log" 2>&1 || {
    echo "Logging example build did not complete. See $logs/journal-build.log" >&2
    exit 1
}

source "$root/scripts/run-two-guests.sh"
active=$(qvm list)
for name in "$guest" "$peer"; do
    if awk -v name="$name" '$1 == name && $2 == "active" { busy=1 } END { exit !busy }' <<<"$active"; then
        echo "Use unused guest names." >&2
        exit 1
    fi
done
started=()
cleanup() {
    local status=$? name remaining
    trap - EXIT
    for name in "${started[@]}"; do
        qvm down "$name" >>"$logs/cleanup.log" 2>&1 || status=1
    done
    remaining=$(qvm list) || status=1
    for name in "${started[@]}"; do
        if awk -v name="$name" '$1 == name && $2 == "active" { found=1 } END { exit !found }' <<<"$remaining"; then
            echo "Guest still active after shutdown: $name" >>"$logs/cleanup.log"
            status=1
        fi
    done
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
start_guest "$guest" --cpus 2 --mem 2G --bus2
start_guest "$peer" --cpus 2 --mem 2G --bus2
read -r _ _ _ card _ <<<"$(print_bus_card "$guest")"
read -r _ _ _ peer_card _ <<<"$(print_bus_card "$peer")"
[[ $card =~ ^[[:alnum:]_]+$ && $peer_card =~ ^[[:alnum:]_]+$ ]]

for name in "$guest" "$peer"; do qvm ssh "$name" 'mkdir /tmp/iec-examples'; done
shopt -s nullglob
qvm put "$guest" "$build"/examples/*/*example* \
    "$build/examples/iec61850_client_example_async/iec61850_client_async" \
    "$build/examples/iec61850_client_file_async/iec61850_client_file_async" \
    "$build/examples/mms_utility/mms_utility" \
    "$build/examples/iec61850_client_example_files/file-tool" \
    "$journal_work/build-x86_64/examples/server_example_logging/server_example_logging" \
    "$source_dir/examples/server_example_config_file/model.cfg" /tmp/iec-examples/
qvm put "$peer" "$build/examples/goose_subscriber/goose_subscriber_example" \
    "$build/examples/goose_observer/goose_observer" \
    "$build/examples/sv_subscriber/sv_subscriber_example" /tmp/iec-examples/
qvm ssh "$guest" 'chmod +x /tmp/iec-examples/*'
qvm ssh "$peer" 'chmod +x /tmp/iec-examples/*'

cases=$(PYTHONPATH="$tests" python3 -B -c 'from run_checks import CASES; print("\n".join(CASES))')
failed=0
while read -r case_name; do
    if bash "$tests/run_case.sh" "$case_name" "$logs/$case_name" "$guest" "$peer" "$card" "$peer_card" \
        >"$logs/$case_name.log" 2>&1; then
        touch "$logs/$case_name/complete"
        printf 'PASS: %s\n' "$case_name"
    else
        printf 'FAIL: example check %s. See %s/%s.log\n' "$case_name" "$logs" "$case_name" >&2
        failed=1
    fi
done <<<"$cases"

write_inventory
(( failed == 0 ))
