# Grid Relay Lab

## Tagline

See a grid protection relay detect a fault, send a trip and show the breaker opening on QNX.
<!-- 92 characters -->

## Judging criteria at a glance

**Technological Implementation**. Across 10 counted trip timing runs on QEMU test machines with 2 to 9 guests on the PC, 11 of 10000 breaker acknowledgements and 2 of 10000 trips were late. 10 of 10 checks pass in the final fresh run. They cover the port build, measurement reports, raw Ethernet messages, trip delivery and a secure link. Its trip timing check is a rerun on QEMU test machines with 0 of 1000 late, because the first try overlapped other load on the PC. That try is shown and not counted. [Check it](../../evidence/gate-20261203-final.md)

**Design**. The status page shows the breaker, each fault from pickup through trip to breaker open, the relay's event list and the settings checker's latest result. One command starts the lab and prints the page address. A quiet run of one hour with no faults recorded 0 trips. [Check it](../../evidence/gate-20261203-final.md)

**Potential Impact**. Protection engineers can rehearse trip exchanges before connecting field equipment, and the relay's own priority settings matter under load. In 2024, 26% of North American protection misoperations came from incorrect settings. [Source](../../evidence/sources-impact.md) With all relay threads at one priority instead, 3065 of 7000 breaker acknowledgements came later than the deadline across 7 runs. With its own settings, 11 of 10000 did across 10 runs. All runs were on QEMU test machines on one PC. In the 4:55 PM traced run, with 5 guests on the PC, the bus capture on the PC's clock saw the breaker's reply 2.7 to 9.6 ms after the trip frame. The relay's own clock recorded the same replies 9 to 33 ms after the trip, because the emulator gave the relay guest no CPU for a short spell. [Check it](../../evidence/tests-trip-delay-runs.md) · [Cause](../../evidence/t7-late-ack-cause.md)

**Innovation & AI Creativity**. A local AI language model turns plain text into proposed relay settings. The same checker used by the relay rejects invalid values. The settings check records 3 rejections that kept the last accepted file. [Check it](../../tests/host/page/test_page.py)

## In short

We ported libiec61850 to QNX so engineers can practice substation message exchanges. The demo sends a trip and shows the breaker's reply on a status page. A local language model proposes relay settings that the project checks before saving.

## What it does

The [IEC 61850 lab](../../codelab/markdown/iec61850-first-device/iec61850-first-device.md) shows how a client reads a measurement and receives an MMS report. MMS carries device readings over a network connection. The demo sends trips and breaker replies using GOOSE, an event message that travels directly over Ethernet.

A current generator inside the relay program provides its input. The relay detects a fault and sends a trip. The breaker replies when it opens and treats repeat messages as part of the original trip. The status page shows the order of events.

## How it was built

We used the QNX C compiler, `qcc`, in [`cmake/qnx.toolchain.cmake`](../../cmake/qnx.toolchain.cmake). The [platform patch](../../patches/0001-qnx-platform.patch) links the QNX socket library for network connections. The port sends and receives raw frames through the QNX packet device in [`qnx-hal/ethernet_qnx.c`](../../qnx-hal/ethernet_qnx.c).

The relay uses fixed priority thread scheduling in [`demo/gridrelay/qnx/relay.c`](../../demo/gridrelay/qnx/relay.c). The page sets its own lower priority in [`demo/page/server.c`](../../demo/page/server.c). The trip path records elapsed time with a clock that stays steady across changes to the wall clock, in [`demo/gridrelay/qnx/goose_link.c`](../../demo/gridrelay/qnx/goose_link.c).

## Challenges

The upstream build selected headers that the QNX kit does not provide. The [port changes](../../PORTING.md) select QNX socket, Ethernet and thread code. A report could omit the field name, so the [report patch](../../patches/0002-report-field-name.patch) supplies a name for the log to print. The [Ethernet filter](../../qnx-hal/ethernet_qnx.c) reads the message type inside a network tag so it can accept tagged frames.

The relay and breaker run in virtual machines. The checks cover the demo and its network exchanges. Physical devices and formal checks against the standard remain future work.

## What we learned

One trip can have several copies on the wire. Counting distinct fault sequences let us check trip delivery even when those copies arrived. The [relay check](../../tests/target/relay/green.txt) shows the result.

Checking each proposed settings file before saving it let the helper accept plain text while keeping the last good settings after a rejected request. The [settings check](../../tests/host/page/test_page.py) covers that path.

## What is next

Run the lab with physical substation devices on an isolated network. Check the port against the standard.

## Built with

* QNX
* C
* Python
* CMake
* QEMU
* Ethernet
* MMS
* GOOSE

## Upstream project URL

[libiec61850](https://github.com/mz-automation/libiec61850) ([source fetch script](../../scripts/fetch-upstream.sh))

Pull request URL: N/A until opened

## Codelab

[`codelab/markdown/iec61850-first-device/iec61850-first-device.md`](../../codelab/markdown/iec61850-first-device/iec61850-first-device.md)

## Video guide

* 00:00 Pickup, trip, then breaker open on the status page. [Captions](../../evidence/film/captions.srt)
* 00:12 The page shows three faults and the breaker totals. [Captions](../../evidence/film/captions.srt)
* 00:24 The page shows relay clock times for each fault while two busy processes run. [Captions](../../evidence/film/captions.srt)
* 00:32 The client reads a value and receives a report. [Captions](../../evidence/film/captions.srt)
* 00:38 The helper rejects the request and keeps the last good settings. [Captions](../../evidence/film/captions.srt)
* 00:46 The results card shows 10 of 10 checks passed, with T7 from a rerun. [Captions](../../evidence/film/captions.srt)
* 00:52 The film ends on the status page. [Captions](../../evidence/film/captions.srt)
