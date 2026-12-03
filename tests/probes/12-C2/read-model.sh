#!/usr/bin/env bash
set -euo pipefail
# Use this repository's own guest manager first.
PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)/tools:$PATH"

work=$HOME/build/libiec61850-qnx/sol-c
guest=iec-c-1
guest_port=8102
host_port=${1:-24102}

cmake -S "$work/upstream" -B "$work/linux" -G Ninja \
    -DBUILD_TESTS=OFF -DBUILD_EXAMPLES=ON
cmake --build "$work/linux" --parallel 4 --target iec61850_client_example1

info=$(qvm info "$guest")
ssh_port=$(sed -n 's/^ssh_port=\([0-9]*\).*/\1/p' <<< "$info")
test -n "$ssh_port"
control_dir=$(mktemp -d)
remote=(ssh -S "$control_dir/socket" -p "$ssh_port" qnxuser@127.0.0.1)
cleanup() {
    "${remote[@]}" -O exit >/dev/null 2>&1 || true
    rm -f -- "$control_dir/socket"
    rmdir "$control_dir"
}
trap cleanup EXIT
sshpass -e "${remote[@]}" -M -fNT -o ExitOnForwardFailure=yes \
    -o ConnectTimeout=8 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    -L "127.0.0.1:$host_port:127.0.0.1:$guest_port"

client=$work/linux/examples/iec61850_client_example1/iec61850_client_example1
timeout "${CLIENT_TIMEOUT:-80}" stdbuf -oL "$client" 127.0.0.1 "$host_port" | awk '
    { print; fflush() }
    /^Connected$/ { connected = 1 }
    /^read float value: -?[0-9]+\.[0-9]+$/ { value = 1 }
    /^received report for / { report = 1 }
    /^Failed to connect|^Failed to read value|^failed to read dataset/ { exit 1 }
    END { if (!(connected && value && report)) exit 1 }
'
