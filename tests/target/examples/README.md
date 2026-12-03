# T4 example inventory

The inventory covers the executable examples in libiec61850 v1.6.2.1.
The source commit is `6e7a603c771d6124cd3cafea7ec38b7e0f2e7aaf`.
It defines 48 examples. The default build makes 39 of them. Seven need
mbedTLS and one needs SQLite. The example client without threads has its
own build file, but the upstream examples build never includes it.

Run this from the repository root in WSL Ubuntu 24.04 with the QNX 8.0 kit,
the guest runner and Tshark installed. Use an unused guest prefix.

```bash
export FOUNDATION_WORK="$HOME/build/libiec61850-qnx/12-d"
export GUEST_PREFIX=iec-12-d
set -o pipefail
bash scripts/examples-on-qnx.sh | tee "$HOME/build/libiec61850-qnx/12-d/t4-console.log"
```

The command prints the log folder. It writes `inventory.md` there and checks
it against the pinned source, the Ninja build graph and the run logs.
The table in this folder records a passing run. The build column covers
the x86_64 guest programs. A launch checks that the program started.
An exchange needs the expected data from a peer.

The data server runs in one guest. The Linux build of the client connects
through the forwarded port. It must read a measurement and receive the
expected report. The client has a 90 second limit.

The raw frame check reuses the Ethernet test with two guests. It checks the
sender and frame tag, three valid receipts and one rejected receipt with an
extra value. The raw check has a 240 second limit. Each guest gets two CPUs
and 2 GiB of memory. The runner releases both guests after the checks.
