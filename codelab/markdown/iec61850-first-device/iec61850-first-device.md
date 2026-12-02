
id: iec61850-first-device
title: Speak the grid's language from QNX: a first IEC 61850 device
summary: Build libiec61850 for QNX, read a measurement from a guest, and decode a GOOSE message sent between two guests.
categories: Networking
tags: intermediate
platforms: QEMU, Windows (WSL)
published: YYYY-MM-DD
status: draft
authors: Adrian
feedback_link: https://github.com/qnx/codelabs/issues


# Speak the grid's language from QNX: a first IEC 61850 device

## Introduction
Duration: 1:00

### Overview

IEC 61850 defines how equipment in electrical substations names data and shares it. In this lab, a QNX guest serves a simulated measurement. An Ubuntu client reads it and asks for a report over TCP, a network connection between two programs. Then two QNX guests exchange GOOSE, an event message that travels directly over Ethernet.

![The Ubuntu client reads from one QNX guest. In a separate run, two QNX guests exchange GOOSE and the Ubuntu host captures a copy.](lab-topology.png)

### Prerequisites

* A checkout of `libiec61850-qnx`. Start in its root folder in an Ubuntu 24.04 Bash shell.
* QNX Software Development Platform 8.0 at `~/qnx800` and the x86_64 QNX Quick Start Target Image for QEMU. QEMU runs virtual machines, called guests here. Use an Ubuntu host with hardware virtualization. [Quick Start Target Image on Windows Subsystem for Linux](https://qnx.github.io/codelabs/qsti-qemu-on-wsl/).
* The lab's `qvm` helper on your Ubuntu PATH. It starts guests with fresh disks and exposes their secure shell (SSH) and lab ports on the host's local address. Set `QVM_IMG` to the folder with `ifs.bin` and `disk-qemu` if the image is outside `~/qsti/qemu/output`.
* Git, CMake, Ninja, GNU Make, GCC, binutils, Python 3 and TShark 4.2.3 or newer. TShark reads saved network frames. Follow step 5 of the project's `BUILD.md` for the package source. If you installed a separate copy, set `TSHARK` to its path before starting.

The layout follows [Quick Start Target Image on Windows Subsystem for Linux](https://qnx.github.io/codelabs/qsti-qemu-on-wsl/) and [Quick Start Target Image on Ubuntu](https://qnx.github.io/codelabs/setup-qsti-qemu-on-ubuntu/).

---

## Build the Library and Examples
Duration: 5:00

1. Run this block in a fresh Bash shell. It checks that the guest names are free and that TShark is new enough. It makes a new folder for each run on the Ubuntu disk.
2. Load the QNX development kit and build with the port recipe. The recipe fetches a fixed source revision and puts the x86_64 libraries in the work folder. The next command links the static libraries into the server, so you can copy just one file to the guest. The host script builds the client for Ubuntu.

```bash
set -eo pipefail
export LC_ALL=C
export FOUNDATION_WORK=${FOUNDATION_WORK:-$HOME/lane5/l5-12-k}
export GUEST_PREFIX=${GUEST_PREFIX:-l5-12-k}
[[ $GUEST_PREFIX =~ ^[a-z0-9][a-z0-9-]{0,28}$ ]]
qvm list | awk -v prefix="$GUEST_PREFIX" '
    ($1 == prefix "-1" || $1 == prefix "-2") && $2 == "active" {
        print "Choose a guest name that is free: " $1
        busy = 1
    }
    END { exit busy }
'
export TSHARK=${TSHARK:-tshark}
version=$("$TSHARK" --version | awk 'NR == 1 { sub(/[^0-9.].*$/, "", $3); sub(/\.$/, "", $3); print $3 }')
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || ! printf '%s\n' 4.2.3 "$version" | sort -V -C; then
    echo 'Install TShark 4.2.3 or newer.' >&2
    exit 1
fi
mkdir -p "$FOUNDATION_WORK"
FOUNDATION_WORK=$(mktemp -d "$FOUNDATION_WORK/run.XXXXXX")
printf 'Build and logs: %s\n' "$FOUNDATION_WORK"
source "$HOME/qnx800/qnxsdp-env.sh" >/dev/null
make -C build-files/ports/libiec61850/nto-x86_64-o install >"$FOUNDATION_WORK/recipe.log" 2>&1 \
    || { tail -n 40 "$FOUNDATION_WORK/recipe.log"; exit 1; }
stage=$FOUNDATION_WORK/recipe/x86_64/stage/usr/local
server_src=$FOUNDATION_WORK/recipe/upstream/examples/server_example_basic_io
server=$FOUNDATION_WORK/server_example_basic_io
readelf -h "$stage/lib/libiec61850.so" | awk '/Machine:/{ $1=$1; print }'
qcc -Vgcc_ntox86_64 -I"$stage/include/libiec61850" \
    "$server_src/server_example_basic_io.c" "$server_src/static_model.c" \
    "$stage/lib/libiec61850.a" "$stage/lib/libhal.a" -lsocket -lm -o "$server"
bash scripts/build.sh host >"$FOUNDATION_WORK/host-build.log" 2>&1 || { tail -n 40 "$FOUNDATION_WORK/host-build.log"; exit 1; }
```

You will see the work folder and the processor type from the shared library. The two build logs stay in the work folder.

```text
Machine: Advanced Micro Devices X86-64
```

---

## Read a Measurement and Receive a Report
Duration: 4:00

1. Start one QNX guest. Copy `server_example_basic_io` to its temporary folder and start it on port 8080.
2. Wait for the server to listen. Run the Ubuntu client against the local port that QEMU forwards to the guest.

```bash
(
    source scripts/run-two-guests.sh
    started=()
    trap stop_started EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    guest=$GUEST_PREFIX-1
    start_guest "$guest"
    port=$(qvm info "$guest" | tr ' ' '\n' | sed -n 's/^port8080=\([0-9]*\)$/\1/p')
    test -n "$port"
    qvm put "$guest" "$server" /tmp/
    qvm ssh "$guest" 'cd /tmp && chmod +x server_example_basic_io && (./server_example_basic_io 8080 </dev/null >server.log 2>&1 &)'
    qvm ssh "$guest" '
        i=0
        until netstat -an | grep -Eq "[.:]8080[[:space:]].*LISTEN"; do
            i=$((i+1))
            [ "$i" -lt 15 ] || { cat /tmp/server.log; exit 1; }
            sleep 1
        done
        echo "Server listening on port 8080"
    '
    client=$FOUNDATION_WORK/build-host/examples/iec61850_client_example1/iec61850_client_example1
    timeout 90 "$client" 127.0.0.1 "$port" >"$FOUNDATION_WORK/client.log" 2>&1 \
        || { cat "$FOUNDATION_WORK/client.log"; exit 1; }
    grep -Fx 'Connected' "$FOUNDATION_WORK/client.log"
    grep -E '^read float value: -?[0-9]+\.[0-9]+$' "$FOUNDATION_WORK/client.log"
    grep -m 1 -Fx 'received report for simpleIOGenericIO/LLN0.RP.EventsRCB01' "$FOUNDATION_WORK/client.log"
)
```

You will see the connection open and a `read float value:` line with a decimal number. The client reads `simpleIOGenericIO/GGIO1.AnIn1.mag.f`. The server changes the sample value, so the number can vary. The client then requests a report and prints its name. The guest stops when the block ends.

```text
Server listening on port 8080
Connected
received report for simpleIOGenericIO/LLN0.RP.EventsRCB01
```

---

## Send and Receive GOOSE
Duration: 4:00

1. Run the Ethernet check. It uses `scripts/run-two-guests.sh` to start two fresh guests and bring up a second network card on each. These cards share a virtual Ethernet network.
2. The check starts the capture and `goose_subscriber_example` before it runs `goose_publisher_example`. It saves the subscriber log and the frames. It also stops both guests.

```bash
capture=$FOUNDATION_WORK/goose
bash tests/target/ethernet/test.sh "$capture"
grep -m 1 '^  allData:' "$capture/ethernet.log"
```

You will see three messages accepted. The fourth has an extra value, which the subscriber rejects. The last line shows the first accepted set of values. It contains two integers and a saved example date and time.

```text
PASS: subscriber accepted sequences 0 to 2 with 1234 and 5678 and rejected sequence 3 with an extra value
  allData: {1234,19840101000000.000Z,5678}
```

---

## Decode One Captured Frame
Duration: 2:00

1. Read the publisher's network card address from the check results. Use it to find that publisher's frame with sequence number zero in `bus.pcap`.
2. Ask TShark to print five fields in order.

```bash
publisher_mac=$(awk 'NR == 1 {print $1}' "$capture/sender.tsv")
"$TSHARK" -n -r "$capture/bus.pcap" \
    -Y "eth.src == $publisher_mac && goose.sqNum == 0" -T fields \
    -E separator=, -E occurrence=f -e vlan.etype -e goose.gocbRef \
    -e goose.stNum -e goose.sqNum -e goose.numDatSetEntries
```

You will see one row. The five fields identify the Ethernet protocol, the GOOSE control block, the state number, the sequence number and the number of values. The first field, `0x88b8`, marks the Ethernet payload as GOOSE. The last field shows that this frame carries three values.

```text
0x88b8,simpleIOGenericIO/LLN0$GO$gcbAnalogValues,1,0,3
```

---

## Next Steps
Duration: 1:00

You have built an IEC 61850 server for QNX, read its data from Ubuntu, and traced a GOOSE message from the publisher to the capture file and subscriber. The logs and capture stay in the work folder printed in the build step.
