id: iec61850-first-device
title: Speak the grid's language from QNX: a first IEC 61850 device
summary: Build libiec61850 for QNX, read a measurement from a guest, and decode a GOOSE message sent between two guests.
categories: Networking
tags: intermediate
platforms: QEMU, Windows (WSL)
published: 2026-12-02
status: draft
authors: Adrian
feedback_link: https://github.com/qnx/codelabs/issues


# Speak the grid's language from QNX: a first IEC 61850 device

## Introduction
Duration: 1:00

### Overview

IEC 61850 defines how equipment in electrical substations names data and shares it. A QNX guest serves a simulated measurement. An Ubuntu client reads it and asks for a report over TCP, a network connection between two programs. Then two QNX guests exchange GOOSE, an event message that travels directly over Ethernet.

![The Ubuntu client reads from the first QNX guest. The two guests then exchange GOOSE and the host captures a copy.](lab-topology.png)

### Prerequisites

* Ubuntu 24.04 in Windows Subsystem for Linux (WSL). Open a fresh Bash terminal in the project checkout and keep it open for all the steps.
* QNX Software Development Platform 8.0 at `~/qnx800` and the x86_64 QNX Quick Start Target Image (QSTI) for QEMU. QEMU runs virtual machines, called guests here. Use a host with hardware virtualization and room for two guests.
* Git, CMake, Ninja, GNU Make, GCC, binutils, Python 3, OpenSSH client tools and `sshpass`.
* TShark 4.2.3 or newer. TShark reads saved network frames. Follow step 5 of the project's `BUILD.md` to install it. If you installed a separate copy, set `TSHARK` to its path before starting.

The layout follows [Quick Start Target Image on Windows Subsystem for Linux](https://qnx.github.io/codelabs/qsti-qemu-on-wsl/) and [Quick Start Target Image on Ubuntu](https://qnx.github.io/codelabs/setup-qsti-qemu-on-ubuntu/).

---

## Build the Library and Examples
Duration: 5:00

The recipe fetches a fixed source revision and stages the x86_64 libraries. Link each example to the static libraries so each guest needs only the example files. Build the Ubuntu client from the same project.

```bash
set -eo pipefail
export LC_ALL=C
export TSHARK=${TSHARK:-tshark}
version=$("$TSHARK" --version | awk 'NR == 1 { sub(/[^0-9.].*$/, "", $3); sub(/\.$/, "", $3); print $3 }')
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || ! printf '%s\n' 4.2.3 "$version" | sort -V -C; then
    echo 'Install TShark 4.2.3 or newer.' >&2
    exit 1
fi
parent=${FOUNDATION_WORK:-$HOME/iec61850-lab}
mkdir -p "$parent"
FOUNDATION_WORK=$(mktemp -d "$parent/run.XXXXXX")
export FOUNDATION_WORK
printf 'Build and logs: %s\n' "$FOUNDATION_WORK"
source "$HOME/qnx800/qnxsdp-env.sh" >/dev/null
make -C build-files/ports/libiec61850/nto-x86_64-o install >"$FOUNDATION_WORK/recipe.log" 2>&1 \
    || { tail -n 40 "$FOUNDATION_WORK/recipe.log"; exit 1; }
stage=$FOUNDATION_WORK/recipe/x86_64/stage/usr/local
examples=$FOUNDATION_WORK/recipe/upstream/examples
link_example() {
    local output=$1
    shift
    qcc -Vgcc_ntox86_64 -I"$stage/include/libiec61850" "$@" \
        "$stage/lib/libiec61850.a" "$stage/lib/libhal.a" -lsocket -lm \
        -o "$FOUNDATION_WORK/$output"
}
readelf -h "$stage/lib/libiec61850.so" | awk '/Machine:/{ $1=$1; print }'
link_example server_example_basic_io "$examples/server_example_basic_io/server_example_basic_io.c" \
    "$examples/server_example_basic_io/static_model.c"
link_example goose_publisher_example "$examples/goose_publisher/goose_publisher_example.c"
link_example goose_subscriber_example "$examples/goose_subscriber/goose_subscriber_example.c"
bash scripts/build.sh host >"$FOUNDATION_WORK/host-build.log" 2>&1 \
    || { tail -n 40 "$FOUNDATION_WORK/host-build.log"; exit 1; }
```

You will see the work folder and this processor type from the shared library. The build logs stay in that folder.

```text
Machine: Advanced Micro Devices X86-64
```

---

## Start the First Guest
Duration: 3:00

Use a second terminal for the QEMU launch. Follow the QSTI codelab for your host through the image download and launch steps. Skip the bridge setup. Make these changes to the QEMU launch options for this lab.

1. Use `-drive file=output/disk-qemu,if=ide,format=raw` and add `-snapshot`. Both guests can then use the same image without saving writes to it.
2. Replace the bridge network option and its value with `-netdev user,id=net0,hostfwd=tcp:127.0.0.1:2222-:22,hostfwd=tcp:127.0.0.1:8080-:8080`. Keep the first network card on `net0`. This makes SSH and the example server reachable from Ubuntu.
3. Add `-netdev socket,id=goose,mcast=239.255.61.81:6185,localaddr=127.0.0.1` and `-device virtio-net-pci,netdev=goose,mac=52:54:00:61:85:01`. This second network card puts GOOSE frames on a virtual Ethernet link on the host.
4. Use `-display none` and `-device virtio-vga`. Keep the serial console in this terminal. Keep the image's kernel and random number device options. If your launch command has a `-pidfile` option, remove it so the two launches can use separate terminals.

Wait for the login prompt in the QNX console. Leave it running. Return to the project terminal. If you changed the host ports, set `QSTI_PORT` for SSH and `QSTI_MMS_PORT` for the server before the next block. Use a fresh image with the `qnxuser` account and its documented password.

---

## Read a Measurement and Receive a Report
Duration: 4:00

Copy the server into a new temporary folder on the first guest. Start it on guest port 8080. The host client uses the port you forwarded in the launch step. Enter the guest password at the prompt.

<!-- fresh guest: publisher -->

```bash
if [[ ! -v SSHPASS ]]; then
    read -rsp 'Guest password: ' SSHPASS
    printf '\n'
fi
export SSHPASS
port=${QSTI_PORT:-2222}
ssh_options=(-o StrictHostKeyChecking=accept-new \
    -o "UserKnownHostsFile=$FOUNDATION_WORK/known_hosts")
guest() {
    local ssh_port=$1
    shift
    sshpass -e ssh -p "$ssh_port" "${ssh_options[@]}" qnxuser@127.0.0.1 "$@"
}
copy() {
    local ssh_port=$1 destination=$2
    shift 2
    sshpass -e scp -q -P "$ssh_port" "${ssh_options[@]}" "$@" "qnxuser@127.0.0.1:$destination"
}
publisher_dir=$(guest "$port" 'mktemp -d /tmp/iec61850.XXXXXX')
copy "$port" "$publisher_dir/" "$FOUNDATION_WORK/server_example_basic_io"
guest "$port" "cd '$publisher_dir' && chmod +x server_example_basic_io && {
    ./server_example_basic_io 8080 </dev/null >server.log 2>&1 & echo \$! >server.pid
}"
guest "$port" "
    cd '$publisher_dir'
    i=0
    until netstat -an | grep -Eq '[.:]8080[[:space:]].*LISTEN'; do
        i=\$((i+1))
        [ \"\$i\" -lt 15 ] || { cat server.log; exit 1; }
        sleep 1
    done
    echo 'Server listening on port 8080'
"
client=$FOUNDATION_WORK/build-host/examples/iec61850_client_example1/iec61850_client_example1
timeout 90 "$client" 127.0.0.1 "${QSTI_MMS_PORT:-8080}" >"$FOUNDATION_WORK/client.log" 2>&1 \
    || { cat "$FOUNDATION_WORK/client.log"; exit 1; }
grep -Fx 'Connected' "$FOUNDATION_WORK/client.log"
grep -E '^read float value: -?[0-9]+\.[0-9]+$' "$FOUNDATION_WORK/client.log"
grep -m 1 -Fx 'received report for simpleIOGenericIO/LLN0.RP.EventsRCB01' "$FOUNDATION_WORK/client.log"
```

You will see a `read float value:` line after `Connected`. The client reads `simpleIOGenericIO/GGIO1.AnIn1.mag.f`. The simulated measurement changes, so the decimal number can vary. The client also prints the report name.

```text
Server listening on port 8080
Connected
received report for simpleIOGenericIO/LLN0.RP.EventsRCB01
```

---

## Send and Receive GOOSE
Duration: 5:00

Start a second QSTI guest in a third terminal. Use the first guest's launch settings with two changes. Replace the `net0` network option and its value with `-netdev user,id=net0,hostfwd=tcp:127.0.0.1:2223-:22`. Change the second card address to `52:54:00:61:85:02`. Both guests use the same virtual Ethernet link. Wait for the second guest's login prompt. If you chose a different SSH port for the second guest, set `QSTI_SECOND_PORT` in the project terminal.

Use the image's `sudo` command to enable the second cards and let the GOOSE examples read and write Ethernet frames. A card's MAC address identifies it even if the operating system gives it a different name. Start the subscriber and capture, then run the publisher.

<!-- fresh guest: subscriber -->

```bash
second_port=${QSTI_SECOND_PORT:-2223}
publisher_mac=52:54:00:61:85:01
subscriber_mac=52:54:00:61:85:02
admin() {
    local ssh_port=$1
    shift
    printf '%s\n' "$SSHPASS" | guest "$ssh_port" "sudo -S -p '' sh -c '$*'"
}
card_for() {
    guest "$1" ifconfig -a | awk -v mac="$2" '
        /^[^[:space:]]+:/ { card = $1; sub(/:$/, "", card) }
        tolower($1) == "ether" && tolower($2) == mac { print card }
    '
}
publisher_card=$(card_for "$port" "$publisher_mac")
subscriber_card=$(card_for "$second_port" "$subscriber_mac")
[[ $publisher_card =~ ^[a-zA-Z0-9_]+$ && $subscriber_card =~ ^[a-zA-Z0-9_]+$ ]]
admin "$port" "ifconfig $publisher_card up"
admin "$second_port" "ifconfig $subscriber_card up"

subscriber_dir=$(guest "$second_port" 'mktemp -d /tmp/iec61850.XXXXXX')
copy "$port" "$publisher_dir/" "$FOUNDATION_WORK/goose_publisher_example"
copy "$second_port" "$subscriber_dir/" "$FOUNDATION_WORK/goose_subscriber_example"
guest "$port" "chmod +x '$publisher_dir/goose_publisher_example'"
guest "$second_port" "chmod +x '$subscriber_dir/goose_subscriber_example'"
capture=$FOUNDATION_WORK/bus.pcap
python3 tests/probes/12-C4/capture.py "$capture" \
    --group 239.255.61.81 --port 6185 --interface 127.0.0.1 --timeout 12 \
    >"$FOUNDATION_WORK/capture.log" 2>&1 &
capture_pid=$!
for attempt in {1..50}; do
    grep -qx Listening "$FOUNDATION_WORK/capture.log" && break
    kill -0 "$capture_pid" 2>/dev/null || break
    sleep 0.1
done
grep -x Listening "$FOUNDATION_WORK/capture.log"
admin "$second_port" "cd $subscriber_dir; ./goose_subscriber_example $subscriber_card \
    </dev/null >subscriber.log 2>&1 & echo \$! >subscriber.pid"
sleep 1
admin "$port" "$publisher_dir/goose_publisher_example $publisher_card" \
    >"$FOUNDATION_WORK/publisher.log" 2>&1
admin "$second_port" "cd $subscriber_dir; kill -s INT \$(cat subscriber.pid)"
wait "$capture_pid" || { cat "$FOUNDATION_WORK/capture.log"; exit 1; }
guest "$second_port" "cat '$subscriber_dir/subscriber.log'" >"$FOUNDATION_WORK/subscriber.log"
awk '
    /^GOOSE event:$/ { event++ }
    /^  message is valid$/ && event >= 1 && event <= 3 { valid++ }
    /^  message is INVALID$/ && event == 4 { rejected++ }
    END { exit !(event == 4 && valid == 3 && rejected == 1) }
' "$FOUNDATION_WORK/subscriber.log"
grep -m 1 '^  message is valid$' "$FOUNDATION_WORK/subscriber.log"
grep -m 1 '^  allData:' "$FOUNDATION_WORK/subscriber.log"
grep -m 1 '^  message is INVALID$' "$FOUNDATION_WORK/subscriber.log"
```

The subscriber accepts the first three messages. The last message adds an extra value and the subscriber rejects it. The first accepted message carries two integers and an example date and time.

```text
Listening
  message is valid
  allData: {1234,19840101000000.000Z,5678}
  message is INVALID
```

---

## Decode One Captured Frame
Duration: 2:00

Filter for the publisher's address and sequence number zero. TShark prints five fields from the matching Ethernet frame.

```bash
"$TSHARK" -n -r "$capture" \
    -Y "eth.src == $publisher_mac && goose.sqNum == 0" -T fields \
    -E separator=, -E occurrence=f -e vlan.etype -e goose.gocbRef \
    -e goose.stNum -e goose.sqNum -e goose.numDatSetEntries
```

You will see one row. In order, the fields are the protocol, the GOOSE control block name, the state number, the sequence number and the number of values. The protocol field `0x88b8` marks the Ethernet data as GOOSE. The last field tells you the message carries three values.

```text
0x88b8,simpleIOGenericIO/LLN0$GO$gcbAnalogValues,1,0,3
```

---

## Next Steps
Duration: 1:00

Stop the example server. Quit QEMU in each launch terminal using the QEMU monitor or by stopping the launch process. The logs and capture stay in the work folder printed in the build step.

```bash
guest "$port" "cd '$publisher_dir' && kill \$(cat server.pid)"
unset SSHPASS
printf 'Example server stopped.\n'
```

```text
Example server stopped.
```
