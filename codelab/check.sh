#!/usr/bin/env bash
set -eo pipefail

cd -- "$(dirname -- "$0")/.."
lab=codelab/markdown/iec61850-first-device/iec61850-first-device.md
if [[ ! -f $lab ]]; then
    echo "FAIL: missing $lab" >&2
    exit 1
fi

scratch=$(mktemp -d)
trap 'rm -f -- "$scratch/steps.sh" "$scratch/step.log"; rmdir -- "$scratch"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
step_log=$scratch/step.log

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
    elif line.startswith("## "):
        if commands:
            sys.exit(f"Missing output block in {section}")
        section = line[3:]
    elif line.startswith("```"):
        fence = line[3:]
        if fence not in {"bash", "text"}:
            sys.exit(f"Use a bash or text block in {section}")

if fence is not None or commands or not checks:
    sys.exit("Expected complete command and output blocks")
PY

show_error() {
    local status=$?
    if [[ -f $step_log ]]; then tail -n 60 "$step_log" >&2; fi
    exit "$status"
}
trap show_error ERR
source "$scratch/steps.sh"
echo 'PASS: all codelab output lines matched'
