#!/usr/bin/env bash
set -euo pipefail

if (( $# < 2 || $# > 3 )); then
    echo "Usage: bash decode_check.sh CAPTURE EXPECTED [PUBLISHER_MAC]" >&2
    exit 2
fi

capture=$1
expected=$2
filter=goose
if (( $# == 3 )); then
    if [[ ! $3 =~ ^([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}$ ]]; then
        echo "Invalid publisher MAC address" >&2
        exit 2
    fi
    filter+=" && eth.src == $3"
fi

decoded=$(mktemp)
trap 'rm -f -- "$decoded"' EXIT
"${TSHARK:-tshark}" -n -r "$capture" -Y "$filter" -T fields \
    -e goose.gocbRef -e goose.stNum -e goose.sqNum -e goose.numDatSetEntries \
    -e goose.integer -e goose.binary_time -e goose.boolean >"$decoded"

awk -F '\t' -v decoded="$decoded" '
    function fail(message) {
        print message > "/dev/stderr"
        failed = 1
        exit 1
    }
    function value(field, text) {
        if (field == "boolean" && tolower(text) ~ /^(true|false|[01])(,(true|false|[01]))*$/) {
            text = tolower(text)
            gsub(/true/, "1", text)
            gsub(/false/, "0", text)
        }
        return text
    }
    BEGIN {
        header = "gocbRef\tstNum\tsqNum\tnumDatSetEntries\tinteger\tbinary_time\tboolean"
        columns = split(header, fields)
    }
    {
        sub(/\r$/, "")
        if (NR == 1) {
            if ($0 != header) fail("Invalid expected file header")
            next
        }
        frame = NR - 1
        if (NF != columns) fail("Invalid expected file row for frame " frame)
        result = (getline line < decoded)
        if (result < 0) fail("Cannot read decoded fields")
        if (result == 0) fail("frame " frame " missing")
        actual_columns = split(line, actual)
        for (i = 1; i <= columns; i++) {
            if (i > actual_columns || ("=" value(fields[i], $i)) != ("=" value(fields[i], actual[i]))) {
                fail(sprintf("frame %d %s expected [%s], got [%s]", frame, fields[i], $i, actual[i]))
            }
        }
        if (actual_columns > columns) fail("Unexpected decoded fields for frame " frame)
    }
    END {
        if (failed) exit 1
        if (!frame) fail("Expected file has no GOOSE frames")
        result = (getline line < decoded)
        if (result < 0) fail("Cannot read decoded fields")
        if (result > 0) fail("frame " (frame + 1) " unexpected")
        printf "PASS: %d GOOSE frames match\n", frame
    }
' <"$expected"
