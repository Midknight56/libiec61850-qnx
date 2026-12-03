#!/bin/sh
set -eu
root=$1
relay=$root/demo/gridrelay/qnx/relay.c
check() {
    file=$1
    shift
    for symbol do
        if ! grep -Fq "$symbol" "$file"; then
            printf 'FAIL: %s is missing %s\n' "${file##*/}" "$symbol"
            failed=1
        fi
    done
}
failed=0
check "$relay" timer_create SIGEV_PULSE_INIT MsgReceivePulse
check "$relay" MsgSendPulse
check "$root/demo/gridrelay/qnx/event_device.c" resmgr_attach iofunc_read_verify MsgReply
check "$root/demo/page/server.c" /dev/relay/events O_NONBLOCK
[ "$failed" -eq 0 ]
echo "PASS: source paths exist for sample pulses, the trip sender, the event device and the page"
