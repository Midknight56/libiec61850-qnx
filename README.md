# Grid Relay Lab

An IEC 61850 library port and a simulated grid protection relay on QNX 8.0. [Port notes](PORTING.md), [first device guide](codelab/markdown/iec61850-first-device/iec61850-first-device.md)

## Judging criteria at a glance

**Technological Implementation**. 9 of 10 checks pass in the final fresh run. T7 failed there because 2 of 1000 breaker acknowledgements were late. A client reads an MMS measurement and receives a report from the QNX server. The port exchanges tagged GOOSE messages over raw Ethernet. It builds 39 example programs and runs 33 of them on QNX. A secure link refuses an unlisted client certificate. [Fresh run](evidence/gate-lead-20261203-fresh.md), [build log](evidence/foundation-green.txt), [port notes](PORTING.md).

**Design**. An engineer can follow a simulated fault on the status page from pickup through trip to breaker open. T6 reads 1000 of 1000 planted faults back from /dev/relay/events and records 0 trips in a 3600 second quiet run. Across 5 T7 runs, the relay delivered 5000 of 5000 planted trips, with a worst of 6 ms from pickup to trip. We measured it in QEMU with 2 to 9 guests active on the PC. [All T7 runs](evidence/tests-trip-delay-runs.md), [Fresh run](evidence/gate-lead-20261203-fresh.md), [live page check](tests/target/relay/green.txt), [load test](tests/target/load/README.md).

**Potential Impact**. Substation automation and grid protection engineers use IEC 61850 MMS reports to monitor equipment and GOOSE messages to carry trip signals. They can rehearse those exchanges before connecting field equipment. A real time base fits because trip handling has deadlines. QNX can let urgent work interrupt less urgent work. T0 and T3 check the report and frame exchange. Weather outages alone cost the US economy $18 billion to $33 billion a year on average from 2003 to 2012. A substation paper lists 2 to 8 ms to send and receive a trip command on real relay hardware. In 5 T7 runs our software relay's trip to breaker acknowledgement had a median of 2 to 4 ms, in QEMU with 2 to 9 guests on the PC. The two are not like for like. Under CPU load, with the relay's own priority settings, 0 of 5000 trips came more than 10 ms after pickup. 3 of 5000 acknowledgements came more than 8 ms after the trip (0, 2, 1, 0 and 0 per run), at 12, 60 and 9 ms. We do not know what caused those three. With all relay threads at one priority, 1400 of 3000 acknowledgements and 24 of 3000 trips were late across 3 control runs. [Sources and our figure](evidence/sources-impact.md), [all T7 runs](evidence/tests-trip-delay-runs.md), [with priorities](evidence/tests-trip-delay.txt), [one priority](evidence/tests-trip-delay-no-priority.txt), [pass rule](tests/target/load/README.md#pass-rule), [Fresh run](evidence/gate-lead-20261203-fresh.md), [first device guide](codelab/markdown/iec61850-first-device/iec61850-first-device.md), [MMS reporting](https://www.gevernova.com/electrification/sites/default/files/resources/products/manuals/g500/SWM0124-IEC-61850-Server-User-Guide-V540-R0.pdf#page=26), [substation network guidance](https://webstore.iec.ch/en/publication/64801), [trip delivery requirements](https://selinc.com/api/download/130125/#page=5), [priority scheduling](https://www.qnx.com/developers/docs/8.0/com.qnx.doc.neutrino.prog/topic/overview_PRIOR.html).

**Innovation & AI Creativity**. A local language model turns a sentence into proposed relay settings. The relay's own checker verifies fields and limits before any settings file is published. T8 uses fixed model output to test that rejection preserves the last accepted file. A saved live run with the real model accepted 2 of 3 sentences and the checker rejected the out of range one. [Live model run](evidence/tests-model-smoke.txt), [Fresh run](evidence/gate-lead-20261203-fresh.md), [settings helper](demo/ai/README.md), [page and settings test](tests/host/page/test_page.py).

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

`FOUNDATION_WORK` holds the sources fetched by the build, the build files and the logs. The script builds the code and starts and stops its own virtual machines. It prints the check table and the path to the logs.

## Check it

| Claim | Where to look |
| --- | --- |
| Fresh run of the full check table | [`evidence/gate-lead-20261203-fresh.md`](evidence/gate-lead-20261203-fresh.md) |
| Data read and report from a fresh server | [`evidence/skeleton.txt`](evidence/skeleton.txt) |
| Port changes and why they were needed | [`PORTING.md`](PORTING.md) |
| Tagged frames and rejection of a frame with an extra value | [`tests/target/ethernet/green.txt`](tests/target/ethernet/green.txt) |
| Example build, launch and exchange status | [`tests/target/examples/inventory.md`](tests/target/examples/inventory.md) |
| Simulated trips, breaker replies and live page order | [`tests/target/relay/green.txt`](tests/target/relay/green.txt) |
| Trip delivery during load and after restart | [`tests/target/load/test.sh`](tests/target/load/test.sh) |
| Page and settings checks | [`tests/host/page/test_page.py`](tests/host/page/test_page.py) |
| Lab steps for reading a report and capturing a frame | [`codelab/markdown/iec61850-first-device/iec61850-first-device.md`](codelab/markdown/iec61850-first-device/iec61850-first-device.md) |

## Honest limits

QNX runtime checks used only QEMU on an x86_64 host. Every time figure was measured in a virtual machine. The relay uses simulated inputs and a simulated breaker. Time figures were taken while other guests ran on the same PC, and each figure has its guest count beside it. The gate leaves physical hardware, field devices, formal IEC conformance and live model generation outside its scope. [Target record](evidence/first-checks/12-C1-C2.md), [gate script](scripts/gate.sh), [fresh run with guest counts](evidence/gate-lead-20261203-fresh.md).

## Licence

The repository uses the [GNU General Public License, version 3](LICENSE).
