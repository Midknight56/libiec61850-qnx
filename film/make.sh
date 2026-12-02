#!/usr/bin/env bash
set -eo pipefail
cd -- "$(dirname -- "$0")/.."
root=$PWD
mode=${1:-capture}
work=${FILM_WORK:-$HOME/lane5/l5-sol-b/film}
mkdir -p "$work"
work=$(cd "$work" && pwd)
export FOUNDATION_WORK="$work/build" GUEST_PREFIX=l5-sol-b
export PYTHONDONTWRITEBYTECODE=1
export CHROME=${CHROME:-$HOME/.cache/qnx-browser/chrome-headless-shell-linux64/chrome-headless-shell}

collect() {
    [[ -x $CHROME ]]
    source "$HOME/qnx800/qnxsdp-env.sh" >/dev/null
    set -eo pipefail
    mkdir -p "$FOUNDATION_WORK" "$work/relay" "$work/settings"
    exec 8>"$work/capture.lock"
    flock -n 8
    # Use the checked in bytes so the guest launcher has Linux line endings.
    mkdir -p "$work/source"
    local git_command=git
    if ! git rev-parse --git-dir >/dev/null 2>&1; then git_command=git.exe; fi
    "$git_command" -c core.autocrlf=false archive HEAD demo scripts tests tools cmake patches qnx-hal |
        tar -xf - -C "$work/source"
    cd "$work/source"
    bash tests/target/relay/test.sh faults "$work/relay" >"$work/relay.log" 2>&1
    bash scripts/skeleton.sh >"$work/client.log" 2>&1
    make -C tests/host/relay relay-check OUT="$FOUNDATION_WORK" >"$work/settings-build.log" 2>&1
    make -C demo/page host OUT="$FOUNDATION_WORK" >"$work/page-build.log" 2>&1
    local model completion checker
    model=${FILM_MODEL:-$HOME/lane5/l5-12-g/model/qwen2.5-0.5b-instruct-q4_0.gguf}
    completion=${FILM_COMPLETION:-$HOME/lane5/l5-12-g/model/llama-b9000/llama-completion}
    checker="$FOUNDATION_WORK/relay-check"
    local helper=(unshare -Urn python3 -B demo/ai/settings.py --checker "$checker"
        --state "$work/settings" --model "$model" --completion "$completion" --show-candidate)
    "${helper[@]}" --sentence "Trip if current is over 600 A for 100 ms" \
        >"$work/settings-accept.log" 2>"$work/settings-accept.err"
    cp "$work/settings/accepted.conf" "$work/settings-before.conf"
    local result=0
    "${helper[@]}" --sentence "Trip over 11000 A after 100 ms with hysteresis of 20 A" \
        >"$work/settings-reject.log" 2>"$work/settings-reject.err" || result=$?
    [[ $result == 1 ]]
    cmp "$work/settings-before.conf" "$work/settings/accepted.conf"
    cd "$root"
}

media_tools() {
    local tools=${FILM_TOOLS:-}
    if [[ -n $tools ]]; then
        local libs=$tools/lib/x86_64-linux-gnu
        export PATH="$tools/bin:$PATH"
        export LD_LIBRARY_PATH="$libs:$libs/blas:$libs/lapack${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
        export TESSDATA_PREFIX="$tools/share/tesseract-ocr/5/tessdata"
    fi
    local program
    for program in ffmpeg ffprobe tesseract; do
        command -v "$program" >/dev/null || { printf 'Missing %s\n' "$program" >&2; return 1; }
    done
    python3 -c 'import PIL'
}

case $mode in
    collect) collect ;;
    capture) collect; media_tools; python3 -B film/capture.py "$work"; python3 -B film/check.py ;;
    render) media_tools; python3 -B film/capture.py "$work" ;;
    check) media_tools; python3 -B film/check.py ;;
    planted) media_tools; python3 -B film/render.py --planted ;;
    *) echo 'Usage: bash film/make.sh [capture|collect|render|check|planted]' >&2; exit 2 ;;
esac
