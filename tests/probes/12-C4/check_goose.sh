#!/usr/bin/env bash
set -euo pipefail

capture=${1:?capture file required}
publisher_mac=${2:?publisher MAC address required}
tshark=${TSHARK:-tshark}
[[ $publisher_mac =~ ^([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}$ ]]

fields=$("$tshark" -n -r "$capture" -Y "goose && eth.src == $publisher_mac" \
    -T fields -e goose.gocbRef -e goose.stNum -e goose.sqNum \
    -e goose.numDatSetEntries -e goose.integer -e goose.binary_time -e goose.boolean)
printf '%s\n' "$fields"
printf '%s\n' "$fields" | awk -F '\t' '
    $1 != "simpleIOGenericIO/LLN0$GO$gcbAnalogValues" ||
    $2 != 1 || $3 != NR - 1 || $5 != "1234,5678" ||
    $6 != "000000000000" { bad = 1 }
    NR <= 3 && ($4 != 3 || $7 != "") { bad = 1 }
    NR == 4 && ($4 != 4 || ($7 != 1 && tolower($7) != "true")) { bad = 1 }
    END { exit (NR != 4 || bad) }
'
echo 'PASS: four GOOSE frames match the publisher values'
