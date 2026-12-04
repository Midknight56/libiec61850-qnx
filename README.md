# Grid Relay Lab

An IEC 61850 library port and a simulated grid protection relay on QNX 8.0. [Port notes](PORTING.md), [first device guide](codelab/markdown/iec61850-first-device/iec61850-first-device.md)

## Judging criteria at a glance

**Technological Implementation**. [Across all 11 counted T7 runs](evidence/tests-trip-delay-runs.md#normal-priorities), 2 of 11000 trips and 11 of 11000 breaker acknowledgements were late, on QEMU test machines with 2 to 9 guests on the PC, by the relay's own clock. 10 of 10 checks pass in one declared run from a fresh clone of 94784d2 ([declared run](evidence/gate-20261204.md)). A client reads an MMS measurement and receives a report from the QNX server. The port exchanges tagged GOOSE messages over raw Ethernet. It builds 39 example programs and runs 33 of them on QNX. A secure link refuses an unlisted client certificate. [Build log](evidence/foundation-green.txt), [port notes](PORTING.md).

**Design**. The status page shows what an engineer watches on a relay panel: the source, the breaker and the line, each fault's pickup to trip and trip to acknowledgement times, the relay's event list, breaker opens and duplicate trip frames, the last accepted settings and the checker's latest result. One command, `bash scripts/demo.sh`, starts the lab and prints the page address, a command to plant a fault and the commands that put the breaker totals and a settings rejection on the page. T6 reads 1000 of 1000 planted faults back from /dev/relay/events and records 0 trips in a 3600 second quiet run. Across 11 counted T7 runs, the relay delivered 11000 of 11000 planted trips. 2 of 11000 trips came more than 10 ms after pickup, both in one burst when the emulator stopped the relay guest. We measured it on QEMU test machines with 2 to 9 guests active on the PC. [All T7 runs](evidence/tests-trip-delay-runs.md), [Declared run](evidence/gate-20261204.md), [live page check](tests/target/relay/green.txt), [load test](tests/target/load/README.md).

**Potential Impact**. The users are protection engineers who set and test substation relays. In 2024, 26% of North American protection misoperations came from incorrect settings, and 34 of 60 large transmission events involved a misoperation. Grid Relay Lab lets an engineer rehearse IEC 61850 reports and GOOSE trip messages on QNX before touching field equipment, and its checker refuses out of range settings before they are saved. Under CPU load, with the relay's own priorities, 2 of 11000 trips were late across 11 counted runs on QEMU test machines with 2 to 9 guests on the PC. 11 of 11000 breaker acknowledgements came more than 8 ms after the trip. In the 4:55 PM traced run, on QEMU test machines with 5 guests on the PC, the bus capture on the PC's clock saw the breaker's reply 2.7 to 9.6 ms after the trip frame. The relay's own clock in its guest recorded the same replies 9 to 33 ms after the trip, because the emulator gave the relay guest no CPU for a short spell. The slowest single reply, 60 ms, came in an earlier run with no capture. With all relay threads at one priority, 3428 of 8000 were late. [Sources](evidence/sources-impact.md), [NERC report](https://www.nerc.com/globalassets/programs/rapa/pa/nerc_sor_2025_technical_assessment.pdf#page=48), [all T7 runs](evidence/tests-trip-delay-runs.md), [late acknowledgement cause](evidence/t7-late-ack-cause.md), [pass rule](tests/target/load/README.md#pass-rule).

**Innovation & AI Creativity**. A local language model turns a sentence into proposed relay settings. The relay's own checker verifies fields and limits before any settings file is published. T8 uses fixed model output to test that rejection preserves the last accepted file. A saved live run with the real model accepted 2 of 3 sentences and the checker rejected the out of range one. [Live model run](evidence/tests-model-smoke.txt), [Declared run](evidence/gate-20261204.md), [settings helper](demo/ai/README.md), [page and settings test](tests/host/page/test_page.py).

## In short

Protection engineers need to see whether a report reaches a client and a trip reaches a breaker under load. On QNX, a server sends a simulated measurement and report. A relay and simulated breaker exchange GOOSE trip and open messages. A page shows what happened. QNX gives the relay priority over page work while its clock tracks elapsed time. [Server run](evidence/skeleton.txt), [relay run](tests/target/relay/green.txt), [port notes](PORTING.md).

## Run it

From the root of a fresh copy, use a host set up as described in [BUILD.md](BUILD.md). It needs the QNX 8.0 kit and image, the guest manager [tools/qvm](tools/qvm) from this repository, a browser that runs without a window, and `tshark` 4.2.3 or newer to decode the capture. The recorded decoder version is 4.6.9. [Kit record](evidence/first-checks/12-C1-C2.md), [decoder notes](evidence/first-checks/12-C3-C4.md), [decoder version](evidence/first-checks/12-C3-C4.md#L35).

```bash
source "$HOME/qnx800/qnxsdp-env.sh"
FOUNDATION_WORK=$(mktemp -d "$HOME/iec61850.XXXXXX") || exit 1
export FOUNDATION_WORK
export GUEST_PREFIX="iec61850-$$"
bash scripts/gate.sh
```

`bash scripts/demo.sh` starts the relay, breaker and page for you to use.

With the lab running, use a second terminal in the repository folder, with the same `FOUNDATION_WORK` and `GUEST_PREFIX` if you set them:

* Plant a fault with the command the lab prints. The page shows pickup, trip and breaker open.
* Run `bash scripts/demo.sh --breaker-totals`. The breaker stops, reports its opens and duplicate trip frames, and starts again. The page shows those totals.
* Then run the `bash scripts/demo.sh --settings` command the lab prints. Its file asks for an 11000 A pickup. The relay's checker rejects it, and the page shows the rejection with no accepted settings. [Saved demo check](tests/target/demo/green.txt)

`bash scripts/demo.sh --check` runs these steps by itself. [Saved demo check](tests/target/demo/green.txt).

`FOUNDATION_WORK` holds the sources fetched by the build, the build files and the logs. The script builds the code and starts and stops its own virtual machines. It prints the check table and the path to the logs.

## Check it

| Claim | Where to look |
| --- | --- |
| Declared fresh run of the full check table | [`evidence/gate-20261204.md`](evidence/gate-20261204.md) |
| Fresh run of 3 December, T7 from a rerun | [`evidence/gate-20261203-final.md`](evidence/gate-20261203-final.md) |
| Earlier fresh run, T7 failed | [`evidence/gate-lead-20261203-fresh.md`](evidence/gate-lead-20261203-fresh.md) |
| Data read and report from a fresh server | [`evidence/skeleton.txt`](evidence/skeleton.txt) |
| Port changes and why they were needed | [`PORTING.md`](PORTING.md) |
| Tagged frames and rejection of a frame with an extra value | [`tests/target/ethernet/green.txt`](tests/target/ethernet/green.txt) |
| Example build, launch and exchange status | [`tests/target/examples/inventory.md`](tests/target/examples/inventory.md) |
| Simulated trips, breaker replies and live page order | [`tests/target/relay/green.txt`](tests/target/relay/green.txt) |
| Trip delivery during load and after restart | [`tests/target/load/test.sh`](tests/target/load/test.sh) |
| Page and settings checks | [`tests/host/page/test_page.py`](tests/host/page/test_page.py) |
| Lab steps for reading a report and capturing a frame | [`codelab/markdown/iec61850-first-device/iec61850-first-device.md`](codelab/markdown/iec61850-first-device/iec61850-first-device.md) |

## Honest limits

QNX runtime checks used only QEMU on an x86_64 host. Every relay time figure was taken with the relay's own clock inside its virtual machine. The one exception is the bus capture in the [late acknowledgement cause](evidence/t7-late-ack-cause.md), which used the PC's clock. The relay uses simulated inputs and a simulated breaker. Time figures were taken while other guests ran on the same PC. Each gate and T7 figure has its guest count beside it in its log or in the run table. The film's clock times carry the QEMU label and no guest count. The gate leaves physical hardware, field devices, formal IEC conformance and live model generation outside its scope. [Target record](evidence/first-checks/12-C1-C2.md), [gate script](scripts/gate.sh), [declared run with guest counts](evidence/gate-20261204.md).

## Licence

The repository uses the [GNU General Public License, version 3](LICENSE).
