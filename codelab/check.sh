#!/usr/bin/env bash
set -eo pipefail
# Use this repository's own guest manager first.
PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/tools:$PATH"

cd -- "$(dirname -- "$0")/.."
lab=codelab/markdown/iec61850-first-device/iec61850-first-device.md
if [[ ! -f $lab ]]; then
    echo "FAIL: missing $lab" >&2
    exit 1
fi
if grep -q 'qvm' "$lab"; then
    echo 'FAIL: the guide requires the private guest helper' >&2
    exit 1
fi

export FOUNDATION_WORK=$HOME/build/libiec61850-qnx/12-k
export GUEST_PREFIX=iec-12-k
mkdir -p "$FOUNDATION_WORK"
exec 8>"$FOUNDATION_WORK/check.lock"
flock -n 8 || { echo 'FAIL: the codelab check is already running' >&2; exit 1; }
for name in "$GUEST_PREFIX-1" "$GUEST_PREFIX-2"; do
    if systemctl is-active --quiet "qvm-$name.service"; then
        echo "FAIL: test guest name is already in use: $name" >&2
        exit 1
    fi
done

scratch=$(mktemp -d "$FOUNDATION_WORK/check.XXXXXX")
started=()
stop_test_guests() {
    local status=$? name
    for name in "${started[@]}"; do
        if systemctl is-active --quiet "qvm-$name.service"; then
            qvm down "$name" >/dev/null 2>&1 || status=1
        fi
        if systemctl is-active --quiet "qvm-$name.service"; then
            echo "FAIL: test guest is still running: $name" >&2
            status=1
        fi
    done
    rm -f -- "$scratch/steps.sh" "$scratch/step.log"
    rmdir -- "$scratch"
    if (( status == 0 )); then
        echo 'Test guests stopped.'
        echo 'PASS: all codelab output lines matched'
    fi
    exit "$status"
}
trap stop_test_guests EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
step_log=$scratch/step.log

start_test_guest() {
    local role=$1 name=$GUEST_PREFIX-1 mac=52:54:00:61:85:01
    local attempt message info
    if [[ $role == subscriber ]]; then
        name=$GUEST_PREFIX-2
        mac=52:54:00:61:85:02
    fi
    started+=("$name")
    for ((attempt=1; attempt<=60; attempt++)); do
        if message=$(qvm up "$name" -- \
            -netdev socket,id=goose,mcast=239.255.61.81:6185,localaddr=127.0.0.1 \
            -device "virtio-net-pci,netdev=goose,mac=$mac" 2>&1); then
            break
        fi
        case $message in
            *'limit reached:'*|*' MB free '*)
                if (( attempt < 60 )); then sleep 5; continue; fi ;;
        esac
        printf 'FAIL: could not allocate the %s test guest.\n' "$role" >&2
        printf '%s\n' "$message" >"$FOUNDATION_WORK/$name-start.log"
        return 1
    done
    info=$(qvm info "$name")
    if [[ $role == publisher ]]; then
        QSTI_PORT=$(sed -n 's/^ssh_port=\([0-9]*\) .*/\1/p' <<<"$info")
        QSTI_MMS_PORT=$(sed -n 's/.* port8080=\([0-9]*\) .*/\1/p' <<<"$info")
        test -n "$QSTI_PORT" && test -n "$QSTI_MMS_PORT" || return 1
        export SSHPASS=qnxuser
    else
        QSTI_SECOND_PORT=$(sed -n 's/^ssh_port=\([0-9]*\) .*/\1/p' <<<"$info")
        test -n "$QSTI_SECOND_PORT"
    fi
}

check_output() {
    local section=$1 line number=0 found
    while IFS= read -r line; do
        found=$(awk -v start="$number" '
            NR == FNR { expected = $0; next }
            FNR > start && $0 == expected { print FNR; exit }
        ' <(printf '%s\n' "$line") "$step_log")
        if [[ -z $found ]]; then
            printf 'FAIL: %s is missing this output line: %s\n' "$section" "$line" >&2
            return 1
        fi
        number=$found
    done
    cat "$step_log"
}

python3 - "$lab" >"$scratch/steps.sh" <<'PY'
import shlex
import sys
from pathlib import Path

lab = Path(sys.argv[1])
section = ""
fence = None
commands = []
block = []
checks = 0
guest = ""
guests = []
for line in lab.read_text(encoding="utf-8").splitlines():
    if fence is not None:
        if line != "```":
            block.append(line)
            continue
        if not block:
            sys.exit(f"Empty {fence} block in {section}")
        if fence == "bash":
            commands.append("\n".join(block))
        elif fence == "text":
            if not commands:
                sys.exit(f"Output without commands in {section}")
            print(f"printf '%s\\n' {shlex.quote(section)}")
            print("{")
            print("\n".join(commands))
            print('} >"$step_log" 2>&1')
            print(f"check_output {shlex.quote(section)} <<'CODELAB_OUTPUT'")
            print("\n".join(block))
            print("CODELAB_OUTPUT")
            checks += 1
            commands.clear()
        fence, block = None, []
    elif line.startswith("<!-- fresh guest: ") and line.endswith(" -->"):
        guest = line.removeprefix("<!-- fresh guest: ").removesuffix(" -->")
        if guest not in {"publisher", "subscriber"} or guest in guests or commands:
            sys.exit(f"Invalid guest marker in {section}")
        guests.append(guest)
        commands.append(f"start_test_guest {guest}")
    elif line.startswith("## "):
        if commands:
            sys.exit(f"Missing output block in {section}")
        section = line[3:]
    elif line.startswith("```"):
        fence = line[3:]
        if fence not in {"bash", "text"}:
            sys.exit(f"Use a bash or text block in {section}")

if fence is not None or commands or checks != 5 or guests != ["publisher", "subscriber"]:
    sys.exit("Expected complete command and output blocks")
PY

show_error() {
    local status=$?
    if [[ -f $step_log ]]; then tail -n 60 "$step_log" >&2; fi
    exit "$status"
}
trap show_error ERR
source "$scratch/steps.sh"
