#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
root=$PWD
mode=${1:-capture}
work=${FILM_WORK:-$HOME/build/libiec61850-qnx/12-X/film}
mkdir -p "$work"
work=$(cd "$work" && pwd)
export FOUNDATION_WORK="$work/build" GUEST_PREFIX=${GUEST_PREFIX:-l5-sol-x}
export FILM_WORK="$work" FILM_SOURCE="$work/source"
export PYTHONDONTWRITEBYTECODE=1
unset DISPLAY WAYLAND_DISPLAY

build() {
    mkdir -p "$FILM_SOURCE"
    local git_command=git
    if ! git rev-parse --git-dir >/dev/null 2>&1; then git_command=git.exe; fi
    "$git_command" -c core.autocrlf=false archive HEAD demo scripts tests tools cmake patches qnx-hal |
        tar -xf - -C "$FILM_SOURCE"
    set +u
    source "$HOME/qnx800/qnxsdp-env.sh" >/dev/null
    set -euo pipefail
    cd "$FILM_SOURCE"
    bash scripts/build.sh configure
    cmake --build "$FOUNDATION_WORK/build-x86_64" --parallel "${BUILD_JOBS:-2}" --target iec61850
    make -C demo/gridrelay/qnx guest
    make -C demo/page guest OUT="$FOUNDATION_WORK"
    cd "$root"
}

case $mode in
    build|capture|collect|render|check|planted) ;;
    *) echo 'Usage: bash film/make.sh [build|capture|collect|render|check|planted]' >&2; exit 2 ;;
esac

if [[ $mode == build || $mode == capture || $mode == collect ]]; then
    exec 8>"$work/capture.lock"
    flock -n 8
fi
if [[ $mode == build || $mode == capture ]]; then
    echo "Build log is in $work/build.log."
    build >"$work/build.log" 2>&1
    echo "Film build ready."
fi
if [[ $mode == capture || $mode == collect ]]; then
    bash film/record.sh
fi
if [[ $mode == capture || $mode == render ]]; then
    python3 -B film/render.py "$work"
fi
if [[ $mode == capture || $mode == check ]]; then
    python3 -B film/check.py
fi
if [[ $mode == planted ]]; then
    python3 -B film/render.py --planted
fi
