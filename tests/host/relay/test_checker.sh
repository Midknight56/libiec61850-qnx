#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
set -eu

checker=$1
case_dir=$(mktemp -d "$2/checker.XXXXXX")
trap 'rm -f -- "$case_dir/candidate" "$case_dir/output" "$case_dir/expected"; rmdir -- "$case_dir"' EXIT
candidate=$case_dir/candidate
output=$case_dir/output

printf 'pickup_a=600\ndelay_ms=100\ncurve=definite_time\nhysteresis_a=20\n' > "$candidate"
"$checker" "$candidate" > "$output" 2>&1
test ! -s "$output"

printf 'pickup_a=10001\ndelay_ms=100 A\nextra=1\n' > "$candidate"
status=0
"$checker" "$candidate" > "$output" 2>&1 || status=$?
test "$status" -eq 1
printf '%s\n' RELAY_ERR_FORMAT RELAY_ERR_UNKNOWN_KEY RELAY_ERR_MISSING RELAY_ERR_PICKUP \
    > "$case_dir/expected"
diff -u "$case_dir/expected" "$output"

dd if=/dev/zero bs=1025 count=1 status=none | tr '\000' x > "$candidate"
status=0
"$checker" "$candidate" > "$output" 2>&1 || status=$?
test "$status" -eq 1
printf '%s\n' RELAY_ERR_FORMAT > "$case_dir/expected"
diff -u "$case_dir/expected" "$output"

status=0
"$checker" > "$output" 2>&1 || status=$?
test "$status" -eq 2

status=0
"$checker" "$case_dir/missing" > "$output" 2>&1 || status=$?
test "$status" -eq 2

printf '%s\n' 'PASS checker (5 cases)'
