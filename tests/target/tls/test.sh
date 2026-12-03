#!/usr/bin/env bash
set -Eeuo pipefail
# Use this repository's own guest manager first.
PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)/tools:$PATH"
export LC_ALL=C

work=${FOUNDATION_WORK:-$HOME/build/libiec61850-qnx/12-i}
guest=${TLS_GUEST:-iec-g3}
export QVM_TIMEOUT=120
build=$work/build-x86_64/examples
[[ $guest =~ ^[a-z0-9][a-z0-9-]{0,30}$ ]] || exit 2
bad_cert=${TLS_BAD_CERT:-0}
[[ $bad_cert == 0 || $bad_cert == 1 ]] || exit 2

if (( $# > 1 )); then
    echo "Usage: $0 [new log directory]" >&2
    exit 2
fi

examples=(
    tls_server_example/tls_server_example
    tls_client_example/tls_client_example
    server_example_logging/server_example_logging
    r_goose_publisher_example/r_goose_publisher_example
    r_goose_receiver_example/r_goose_subscriber_example
    rsv_publisher_example/r_sv_publisher_example
    rsv_subscriber_example/r_sv_subscriber_example
    sntp_example/sntp_example
)
for example in "${examples[@]}"; do
    if [[ ! -x $build/$example ]]; then
        printf 'FAIL: missing example binary %s\n' "$example" >&2
        exit 1
    fi
done
echo 'PASS: all eight examples built.'

if [[ ! -f /mnt/d/Projects/qnx-entries/_data/lane5-machines-ok ]]; then
    echo 'Guest run awaits machine approval.' >&2
    exit 1
fi

mkdir -p "$work"
exec 8>"$work/$guest.tls.lock"
flock -n 8
active=$(qvm list)
if awk -v guest="$guest" '$1 == guest && $2 == "active" { found=1 } END { exit !found }' <<<"$active"; then
    echo "Use an unused guest name." >&2
    exit 1
fi

if (( $# )); then
    mkdir -- "$1"
    logs=$(cd "$1" && pwd)
else
    logs=$(mktemp -d "$work/tls.XXXXXX")
fi
echo "Logs in $logs"

umask 077
certs=$(mktemp -d "$work/certs.XXXXXX")
started=0
staged=0
cleanup() {
    local status=$? active
    trap - EXIT
    if (( staged )); then
        QVM_TIMEOUT=10 qvm ssh "$guest" 'cd /tmp/iec-tls && rm -f ./*.key ./*.pem trusted/client.* trusted/root_CA1.pem untrusted/client.* untrusted/root_CA1.pem' \
            >"$logs/cleanup.log" 2>&1 || status=1
    fi
    if (( started )); then
        qvm down "$guest" >>"$logs/cleanup.log" 2>&1 || status=1
        active=$(qvm list) || status=1
        if awk -v guest="$guest" '$1 == guest && $2 == "active" { found=1 } END { exit !found }' <<<"$active"; then
            status=1
        fi
    fi
    rm -f -- "$certs"/* || status=1
    rmdir -- "$certs" || status=1
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'printf "FAIL: check stopped at line %s. See %s\n" "$LINENO" "$logs" >&2' ERR

generate_certs() (
    cd "$certs"
    cat > req.cnf <<'CONF'
[req]
distinguished_name = dn
[dn]
[ca]
basicConstraints = critical, CA:TRUE
keyUsage = critical, keyCertSign, cRLSign
CONF
    openssl req -config req.cnf -extensions ca -x509 -newkey rsa:2048 -nodes -sha256 -days 2 \
        -subj '/CN=Acceptance root' -keyout root.key -out root_CA1.pem
    for name in server_CA1_1 client_CA1_1 client_CA1_2 unknown; do
        openssl req -config req.cnf -new -newkey rsa:2048 -nodes -sha256 -subj "/CN=$name" \
            -keyout "$name.key" -out "$name.csr"
        openssl x509 -req -in "$name.csr" -CA root_CA1.pem -CAkey root.key \
            -CAcreateserial -days 2 -sha256 -out "$name.pem"
    done
    openssl verify -CAfile root_CA1.pem ./*.pem
)

guest_run() {
    qvm ssh "$guest" "cd /tmp/iec-tls && $1"
}

run_client() {
    local name=$1 status=0
    guest_run "cd $name && ulimit -c 0 || exit 125
        ../tls_client_example 127.0.0.1
        status=\$?
        exit \"\$status\"" >"$logs/$name.log" 2>&1 || status=$?
    printf '%s\n' "$status" >"$logs/$name.exit"
    return "$status"
}

ready() {
    guest_run '
        i=0
        until netstat -an | grep -Eq "[.:]'"$1"'[[:space:]].*LISTEN"; do
            i=$((i+1))
            [ "$i" -lt 15 ] || exit 1
            sleep 1
        done
    '
}

stop_example() {
    guest_run '
        pid=$(cat '"$1"'.pid) || exit 1
        kill -INT "$pid" || exit 1
        i=0
        while kill -0 "$pid" 2>/dev/null; do
            i=$((i+1))
            [ "$i" -lt 15 ] || exit 1
            sleep 1
        done
    '
}

generate_certs >"$logs/certificates.log" 2>&1
started=1
qvm up "$guest" --cpus 2 --mem 2G 2>&1 | sed -E 's/ \([0-9]+ s\)$//' >"$logs/guest.log"
qvm ssh "$guest" 'umask 077; mkdir /tmp/iec-tls'
staged=1
qvm put "$guest" \
    "$build/tls_server_example/tls_server_example" \
    "$build/tls_client_example/tls_client_example" \
    "$build/server_example_logging/server_example_logging" \
    "$certs"/{root_CA1.pem,server_CA1_1.key,server_CA1_1.pem,client_CA1_1.key,client_CA1_1.pem,client_CA1_2.pem,unknown.key,unknown.pem} \
    /tmp/iec-tls/
guest_run 'chmod +x tls_server_example tls_client_example server_example_logging'
guest_run '
    umask 077
    mkdir trusted untrusted &&
    cp client_CA1_1.key trusted/client.key &&
    cp client_CA1_1.pem trusted/client.crt &&
    ln -s ../root_CA1.pem trusted/root_CA1.pem &&
    cp unknown.key untrusted/client.key &&
    cp unknown.pem untrusted/client.crt &&
    ln -s ../root_CA1.pem untrusted/root_CA1.pem
'
if (( bad_cert )); then
    guest_run 'cp unknown.pem client_CA1_1.pem'
fi
guest_run '(./server_example_logging 8080 </dev/null >logging.log 2>&1 & echo $! >logging.pid)'
ready 8080
stop_example logging
qvm get "$guest" /tmp/iec-tls/logging.log "$logs/"
qvm get "$guest" /tmp/iec-tls/log_status.db "$logs/"

python3 - "$logs/log_status.db" <<'PY'
from pathlib import Path
import sqlite3
import sys

database = Path(sys.argv[1]).resolve().as_uri()
with sqlite3.connect(f"{database}?mode=ro", uri=True) as conn:
    if conn.execute("PRAGMA integrity_check").fetchone() != ("ok",):
        sys.exit("FAIL: log database integrity check.")
    value = conn.execute("""
        SELECT d.value
        FROM Entries e JOIN EntryData d ON d.entryID = e.entryID
        WHERE d.dataRef LIKE '%$SPCSO1$stVal' AND d.value = X'85017B'
    """).fetchone()
    if value is None:
        sys.exit("FAIL: startup entry with value 123 missing from log database.")
print("PASS: logging server wrote the startup value 123 to its database.")
PY

guest_run '(./tls_server_example </dev/null >server.log 2>&1 & echo $! >server.pid)'
ready 3782

if ! run_client trusted ||
   ! grep -Fq 'Session established with cipher suite' "$logs/trusted.log" ||
   ! grep -Eq '^read float value: -?[0-9]+\.[0-9]+$' "$logs/trusted.log"; then
    stop_example server
    qvm get "$guest" /tmp/iec-tls/server.log "$logs/"
    if (( bad_cert )) && grep -Fq 'trusted individual certificate not available' "$logs/server.log"; then
        echo 'FAIL: the server refused the planted certificate.' >&2
    else
        echo 'FAIL: the trusted client did not complete a secure read.' >&2
    fi
    exit 1
fi

untrusted_status=0
run_client untrusted || untrusted_status=$?

stop_example server
qvm get "$guest" /tmp/iec-tls/server.log "$logs/"
[[ $(grep -Fxc 'Connection opened' "$logs/server.log") == 1 ]]
[[ $(grep -Fxc 'Connection closed' "$logs/server.log") == 1 ]]
echo 'PASS: trusted client read a value and disconnected.'

grep -Fq 'trusted individual certificate not available' "$logs/server.log"
if grep -Eq '^read float value:|^ERROR' "$logs/untrusted.log"; then
    echo 'FAIL: untrusted client read a value or had a setup error.' >&2
    exit 1
fi
echo 'PASS: server refused the unlisted client certificate.'
if (( untrusted_status )); then
    echo "FAIL: untrusted client exited with status $untrusted_status." >&2
    exit 1
fi
grep -Fxq 'Failed to connect to 127.0.0.1' "$logs/untrusted.log"
echo 'PASS: untrusted client reported refusal and exited normally.'
