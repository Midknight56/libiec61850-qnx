#!/usr/bin/env bash
set -euo pipefail

case_name=$1
case_logs=$2
guest=$3
peer=$4
card=$5
peer_card=$6
port=8080
folder=/tmp/iec-examples/check-$case_name
tests=$(cd -- "$(dirname -- "$0")" && pwd)
programs=()

remote() {
    local machine=$1 privilege=$2
    shift 2
    qvm "$privilege" "$machine" "cd $folder && $*"
}

start() {
    local machine=$1 privilege=$2 name=$3
    shift 3
    remote "$machine" "$privilege" "(../$name $* </dev/null >$name.log 2>&1 & echo \$! >$name.pid)"
    programs+=("$machine $privilege $name")
}

stop() {
    local machine=$1 privilege=$2 name=$3
    remote "$machine" "$privilege" "
        pid=\$(cat $name.pid) || exit 1
        kill -INT \"\$pid\" 2>/dev/null || exit 1
        tries=0
        while kill -0 \"\$pid\" 2>/dev/null; do
            tries=\$((tries + 1))
            [ \"\$tries\" -lt 12 ] || exit 1
            sleep 1
        done
        rm $name.pid"
}

cleanup() {
    local status=$? program machine privilege name
    trap - EXIT
    for program in "${programs[@]}"; do
        read -r machine privilege name <<<"$program"
        remote "$machine" "$privilege" "if [ -f $name.pid ]; then kill -TERM \$(cat $name.pid) 2>/dev/null || true; fi" ||
            status=1
        qvm get "$machine" "$folder/$name.log" "$case_logs/$name.log" || status=1
    done
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir "$case_logs"
qvm ssh "$guest" "mkdir $folder"

listen() {
    local privilege=$1 name=$2
    shift 2
    start "$guest" "$privilege" "$name" "$@"
    remote "$guest" ssh "
        tries=0
        until netstat -an | grep -Eq \"[.:]$port[[:space:]].*LISTEN\"; do
            tries=\$((tries + 1))
            [ \"\$tries\" -lt 15 ] || exit 1
            sleep 1
        done"
}

client() {
    local name=$1
    shift
    remote "$guest" ssh "../$name $*" >"$case_logs/client.log" 2>&1
}

mms() {
    client mms_utility -h 127.0.0.1 -p "$port" "$@"
}

case "$case_name" in
    basic|directory|dataset|reporting|reporting-async)
        listen ssh server_example_basic_io "$port"
        case "$case_name" in
            basic) client iec61850_client_example1 127.0.0.1 "$port" ;;
            directory) client iec61850_client_example2 127.0.0.1 "$port" ;;
            dataset) client iec61850_client_example4 127.0.0.1 "$port" ;;
            reporting-async) QVM_TIMEOUT=150 client iec61850_client_example_rcbAsync 127.0.0.1 "$port" ;;
            reporting)
                name=iec61850_client_example_reporting
                start "$guest" ssh "$name" 127.0.0.1 "$port"
                sleep 4
                stop "$guest" ssh "$name"
                qvm get "$guest" "$folder/$name.log" "$case_logs/client.log"
                ;;
        esac
        stop "$guest" ssh server_example_basic_io
        ;;
    control)
        listen ssh server_example_control "$port"
        client client_example_control 127.0.0.1 "$port"
        stop "$guest" ssh server_example_control
        ;;
    async)
        listen ssh server_example_basic_io "$port"
        client iec61850_client_async 127.0.0.1 "$port"
        stop "$guest" ssh server_example_basic_io
        ;;
    file|file-async)
        port=102
        printf 'file service sample value\n' >"$case_logs/sample.txt"
        remote "$guest" ssh 'mkdir vmd-filestore'
        qvm put "$guest" "$case_logs/sample.txt" "$folder/vmd-filestore/"
        listen sudo server_example_control "$port"
        if [[ $case_name == file ]]; then
            client file-tool -h 127.0.0.1 -p "$port" get sample.txt
            qvm get "$guest" "$folder/sample.txt" "$case_logs/received.txt"
        else
            client iec61850_client_file_async 127.0.0.1 sample.txt
        fi
        stop "$guest" sudo server_example_control
        ;;
    journal)
        listen ssh server_example_logging "$port"
        mms -j 'simpleIOGenericIO/LLN0\$EventLog'
        stop "$guest" ssh server_example_logging
        ;;
    array-model)
        listen ssh server_example_ca "$port"
        mms -a testComplexArray -r 'MHAI1\$MX\$HA\$phsAHar'
        stop "$guest" ssh server_example_ca
        ;;
    goose-control|goose-control-async)
        port=102
        listen sudo server_example_goose --ifc "$card"
        name=iec61850_client_example_ClientGooseControl
        if [[ $case_name == goose-control-async ]]; then name+=Async; fi
        client "$name" 127.0.0.1 "$port"
        stop "$guest" sudo server_example_goose
        ;;
    server_example_*)
        if [[ $case_name == server_example_config_file ]]; then
            remote "$guest" ssh 'cp ../model.cfg .'
        fi
        if [[ $case_name == server_example_service_tracking ]]; then
            port=102
            listen sudo "$case_name" "$card"
            mms -d
            stop "$guest" sudo "$case_name"
        else
            listen ssh "$case_name" "$port"
            mms -d
            stop "$guest" ssh "$case_name"
        fi
        ;;
    goose|goose-observer|sampled-values)
        qvm ssh "$peer" "mkdir $folder"
        case "$case_name" in
            goose) receiver=goose_subscriber_example ;;
            goose-observer) receiver=goose_observer ;;
            sampled-values) receiver=sv_subscriber_example ;;
        esac
        start "$peer" sudo "$receiver" "$peer_card"
        sleep 1
        if [[ $case_name == sampled-values ]]; then
            start "$guest" sudo sv_publisher_example "$card"
            sleep 2
            stop "$guest" sudo sv_publisher_example
        else
            remote "$guest" sudo "../goose_publisher_example $card" >"$case_logs/publisher.log" 2>&1
            if grep -Eqi 'failed|error' "$case_logs/publisher.log"; then exit 1; fi
        fi
        stop "$peer" sudo "$receiver"
        qvm get "$peer" "$folder/$receiver.log" "$case_logs/client.log"
        ;;
    *) exit 2 ;;
esac

python3 -B "$tests/run_checks.py" "$case_name" "$case_logs/client.log"
