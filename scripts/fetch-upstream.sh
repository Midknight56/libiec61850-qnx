#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
root=$(cd "$(dirname "$0")/.." && pwd)
work=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/foundation-12}
dest=${1:-$work/_upstream/libiec61850}
tag=v1.6.2.1
pin=6e7a603c771d6124cd3cafea7ec38b7e0f2e7aaf
if [[ ! -d "$dest/.git" ]]; then
    git -c advice.detachedHead=false clone --depth 1 --branch "$tag" \
        https://github.com/mz-automation/libiec61850.git "$dest"
fi
cd "$dest"
exec 9>.git/qnx-fetch.lock
flock 9
if [[ $(git rev-parse HEAD) != "$pin" || $(git rev-parse "$tag^{commit}") != "$pin" ]]; then
    echo "Expected $tag at $pin in $dest" >&2
    exit 1
fi

# Prepare the whole ordered patch set against the tag in a separate index.
# Move between known trees only. Local edits and staged user files are kept.
old_tree=$(git rev-parse 'HEAD^{tree}')
if [[ -e .git/qnx-port-tree ]]; then read -r old_tree <.git/qnx-port-tree; fi
if [[ $(git write-tree) != "$old_tree" ]] || ! git diff --quiet; then
    echo "Local edits in $dest. Use a clean destination." >&2
    exit 1
fi
tmp=$(mktemp -d .git/qnx-index.XXXXXX)
trap 'rm -f "$tmp/index" "$tmp/index.lock"; rmdir "$tmp"' EXIT
tree=$(
    set -e
    export GIT_INDEX_FILE=$tmp/index
    git read-tree HEAD
    for patch in "$root"/patches/*.patch; do
        git apply --cached --ignore-space-change "$patch"
    done
    git write-tree
)
git read-tree -m -u "$old_tree" "$tree"
printf '%s\n' "$tree" >.git/qnx-port-tree
mkdir -p hal/qnx
for file in "$root"/qnx-hal/*.c; do
    target=hal/qnx/${file##*/}
    if ! cmp -s "$file" "$target"; then cp "$file" "$target"; fi
done
echo "Ready: $tag $pin"
