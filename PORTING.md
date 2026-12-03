# Porting libiec61850 to QNX 8.0

[BUILD.md](BUILD.md) gives the build and run steps.

## Source selection

The unmodified libiec61850 build selected Linux socket and Ethernet sources.
The [build log](evidence/before-build.txt#L21-L29) shows
`fatal error: linux/filter.h: No such file or directory` and
`fatal error: linux/version.h: No such file or directory`.
QNX 8.0 builds against its own headers and libraries. It exposes raw Ethernet
through the Berkeley Packet Filter (BPF).
[QNX cross build guide](https://qnx.com/developers/docs/8.0/com.qnx.doc.neutrino.prog/topic/devel_SELFORCROSS.html).
[QNX packet device](https://qnx.com/developers/docs/8.0/com.qnx.doc.neutrino.utilities/topic/b/bpf.html).

The [platform patch](patches/0001-qnx-platform.patch#L9-L17) selects the port's
BSD based [socket](qnx-hal/socket_qnx.c), [Ethernet](qnx-hal/ethernet_qnx.c)
and [thread](qnx-hal/thread_qnx.c) sources for QNX. It keeps the Unix time code
and the common memory code. The [build check](evidence/gate-lead-20261202-fresh.md#L3)
records `| T1 | Build before and after the port | PASS |`.

## Compiler drivers

The [first build notes](evidence/first-checks/12-C1-C2.md#L31-L33) say
“the compiler name `QCC` was absent from the kit path.” The
[QNX compiler reference](https://www.qnx.com/developers/docs/8.0/com.qnx.doc.neutrino.utilities/topic/q/qcc.html)
lists `qcc` for C and `q++` for C++.

The [compiler settings](cmake/qnx.toolchain.cmake) set those drivers and use
`gcc_ntox86_64` for x86_64 or `gcc_ntoaarch64le` for Arm. The
[build check](evidence/foundation-green.txt#L14) records
`PASS: x86_64 library and examples, Linux client, aarch64 configuration`.
The [separate library build](build-files/ports/libiec61850/after.txt#L3) reports
`PASS: pinned source built and staged static and shared libraries for both CPUs`.

## Socket readiness

The first BSD socket build reported
`error: 'POLL_IN' undeclared (first use in this function); did you mean 'POLLIN'?`.
[Build notes](evidence/first-checks/12-C1-C2.md#L29).
The [QNX poll reference](https://qnx.com/developers/docs/8.0/com.qnx.doc.neutrino.lib_ref/topic/p/poll.html)
defines `POLLIN` for data that can be read without waiting.

The [socket code](qnx-hal/socket_qnx.c#L152) requests `POLLIN`.
The [transport check](tests/target/transport/after.txt#L12) reports
`PASS: socket ready and byte read`.

## Directory entries

The [build log](evidence/before-build.txt#L36-L39) shows
`error: 'struct dirent' has no member named 'd_type'` and
`error: 'DT_DIR' undeclared (first use in this function)`.
[QNX fstatat](https://www.qnx.com/developers/docs/8.0/com.qnx.doc.neutrino.lib_ref/topic/f/fstatat.html)
can read an entry's attributes relative to an open directory.
`AT_SYMLINK_NOFOLLOW` reads the link itself if the entry is a symbolic link.

The [platform patch](patches/0001-qnx-platform.patch#L56-L67) calls `fstatat`
on the open directory and uses `S_ISDIR` to check the entry type.
The [probe build](evidence/first-checks/12-C1-C2.md#L39-L43) reports
`Built 39 example programs.` This check covers compilation.

## Link libraries

The [first link notes](evidence/first-checks/12-C3-C4.md#L23-L27) record
`cannot find -lrt`. QNX 8.0 uses `libsocket` for sockets, `libm` for math,
and the standard C library for threads and clocks.
[QNX link options](https://www.qnx.com/developers/docs/8.0/com.qnx.doc.neutrino.prog/topic/devel_LINKINGYOUR.html).
[QNX math reference](https://qnx.com/developers/docs/8.0/com.qnx.doc.neutrino.lib_ref/topic/s/sin.html).
[QNX thread reference](https://qnx.com/developers/docs/8.0/com.qnx.doc.neutrino.lib_ref/topic/p/pthread_create.html).
[QNX clock reference](https://qnx.com/developers/docs/8.0/com.qnx.doc.neutrino.lib_ref/topic/c/clock_gettime.html).

The [platform patch](patches/0001-qnx-platform.patch#L25-L36) links both forms
of the platform library with `socket`. It links both forms of
[libiec61850 with `m`](patches/0001-qnx-platform.patch#L80-L82). The
[probe build](evidence/first-checks/12-C1-C2.md#L39-L43) records
`Linking C shared library src/libiec61850.so.1.6.2` and
`Linking C static library src/libiec61850.a`.

## Report logging

The [first guest run notes](docs/HANDOFF-foundation.md#L40) record
“its client received no report” after connecting and reading a value.
The example logger passed an absent field name to `printf` with `%s`
during a whole report read. The [QNX printf reference](https://qnx.com/developers/docs/8.0/com.qnx.doc.neutrino.lib_ref/topic/p/printf.html)
requires a valid pointer for the string.

The [report patch](patches/0002-report-field-name.patch#L9-L10) supplies
`(all)` when the field name is absent. The
[fresh guest check](evidence/skeleton.txt#L9) reports
`PASS: Linux client read the guest measurement and received its report`.

## Socket timeout across a signal

The [first transport check](tests/target/transport/before.txt#L13) reports
`FAIL: signal preserves the socket timeout`. The
[QNX poll reference](https://qnx.com/developers/docs/8.0/com.qnx.doc.neutrino.lib_ref/topic/p/poll.html)
says that a signal can interrupt the wait and set `EINTR`.

The [socket code](qnx-hal/socket_qnx.c#L163-L187) sets one deadline using a
monotonic clock (a clock that cannot be set back). On `EINTR`, it waits only
for the time left until that deadline. The
[repeat check](tests/target/transport/after.txt#L11-L13) reports
`PASS: signal preserves the socket timeout`. The idle and ready paths pass
in the same run.

## Semaphore wait across a signal

The [first transport check](tests/target/transport/before.txt#L14) reports
`FAIL: semaphore waits for the worker post after a signal`.
A semaphore lets one thread wait until another thread posts to it. The
[QNX semaphore guide](https://qnx.com/developers/docs/8.0/com.qnx.doc.neutrino.sys_arch/topic/kernel_Semaphores.html)
shows how to retry an interrupted wait on `EINTR`.

The [thread code](qnx-hal/thread_qnx.c#L37-L43) retries `sem_wait` on that
error. The [repeat check](tests/target/transport/after.txt#L14-L15) reports
`PASS: semaphore waits for the worker post after a signal` and
`PASS: worker created, signalled and joined`.

## Monotonic nanoseconds

The [first transport check](tests/target/transport/before.txt#L19) reports
`FAIL: monotonic nanoseconds use the monotonic clock`. The library read
the wall clock for that call. The [QNX clock reference](https://qnx.com/developers/docs/8.0/com.qnx.doc.neutrino.lib_ref/topic/c/clock_gettime.html)
defines `CLOCK_MONOTONIC` as a clock that cannot be adjusted.

The [time patch](patches/0003-monotonic-nanoseconds.patch#L5-L11) switches
`Hal_getMonotonicTimeInNs` from `CLOCK_REALTIME` to `CLOCK_MONOTONIC`.
The [repeat check](tests/target/transport/after.txt#L20) reports
`PASS: monotonic nanoseconds use the monotonic clock`.

## Packet device and flags

The [first Ethernet run](tests/target/ethernet/red.txt#L1-L2) reports
`Error opening BPF file handle!`. The port tried numbered device paths.
[Probe patch](tests/probes/12-C3/ethernet-bsd.patch).
QNX 8.0 documents [`/dev/bpf` as the packet device](https://qnx.com/developers/docs/8.0/com.qnx.doc.neutrino.utilities/topic/b/bpf.html)
and [`fcntl` for reading and setting file status flags](https://www.qnx.com/developers/docs/8.0/com.qnx.doc.neutrino.lib_ref/topic/f/fcntl.html).

The [Ethernet code](qnx-hal/ethernet_qnx.c#L262-L278) opens `/dev/bpf` for
reading and writing. It reads the current flags with `F_GETFL` and uses
`F_SETFL` to add `O_NONBLOCK` while keeping the other flags.
The [repeat run](tests/target/ethernet/green.txt#L2) reports
`PASS: subscriber accepted sequences 0 to 2 with 1234 and 5678 and rejected sequence 3 with an extra value`.
That exchange exercises the device and flags together.

## Tagged Ethernet frames

The [first Ethernet run](tests/target/ethernet/red.txt#L2) reports
`FAIL: expected three valid receipts and one rejected dataset from the subscriber`.
It stopped at the device open. The [QNX network guide](https://qnx.com/developers/docs/8.0/com.qnx.doc.neutrino.io_sock/topic/services.html)
documents IEEE 802.1Q virtual networks (VLANs). With a VLAN tag, the
outer Ethernet type marks the tag. The inner type identifies the payload.
[Filter change](tests/probes/12-C3/ethernet-bsd.patch).

The [Ethernet filter](qnx-hal/ethernet_qnx.c#L232-L236) checks the inner
type when the outer type is `0x8100`. This lets the subscriber receive
tagged GOOSE messages (Ethernet event messages). The
[repeat run](tests/target/ethernet/green.txt#L1-L2) reports
`PASS: tagged messages from 52:54:00:42:7d:0c for simpleIOGenericIO/LLN0$GO$gcbAnalogValues`.
The same run checks the values and rejects the extra dataset entry.

## Capture decode on the host

The [decode probe](evidence/first-checks/12-C3-C4.md#L32-L34) records that
host tshark 4.2.2 stopped after the first integer with
`recursion_depth <= 100`. The
[Wireshark 4.2.3 release notes](https://www.wireshark.org/download/automated/.release/wireshark-release-notes-4.2.3.html)
list the GOOSE decoder fix.

[BUILD.md step 5](BUILD.md#L16-L25) requires tshark 4.2.3 or newer for T3.
Set `TSHARK` to use a specific copy. The
[gate result](evidence/gate-lead-20261202-fresh.md#L6) records
`| T3 | Exchange and decode raw frames | PASS |`.
The [decoder check used 4.6.9](evidence/first-checks/12-C3-C4.md#L35).

## Example programs

The [example inventory](tests/target/examples/inventory.md) covers 48
upstream examples. The [saved T4 run](tests/target/examples/green.txt#L1-L8)
reports `PASS T4: 48 examples, 39 built, 9 skipped.` and
`PASS T4: 4 launches and 4 example rows with verified exchanges.`
Three examples ran on QNX x86_64. The client in the data exchange ran on
Linux. Build status refers to the QNX example build.

| Program target | Build | Launch | Exchange | Reason or scope |
| --- | --- | --- | --- | --- |
| `goose_observer` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `goose_publisher_example` | Built | PASS (QNX) | PASS | Tagged raw Ethernet frames and decoded values. |
| `goose_subscriber_example` | Built | PASS (QNX) | PASS | Tagged raw Ethernet frames and decoded values. |
| `sv_9_2_LE_example` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `iec61850_client_example1` | Built | PASS (Linux) | PASS | Data read and report from the Linux build. |
| `iec61850_client_example2` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `iec61850_client_example4` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `iec61850_client_example5` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `iec61850_client_example_ClientGooseControl` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `iec61850_client_example_ClientGooseControlAsync` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `iec61850_client_example_array` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `iec61850_client_async` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `client_example_control` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `file-tool` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `iec61850_client_example_log` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `iec61850_client_no_thread` | Skipped | Not run | Not run | The upstream examples build does not include this directory. |
| `iec61850_client_example_rcbAsync` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `iec61850_client_example_reporting` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `iec61850_client_file_async` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `iec61850_sv_client_example` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `mms_utility` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `r_goose_publisher_example` | Skipped | Not run | Not run | Needs mbedTLS for Transport Layer Security (TLS). |
| `r_goose_subscriber_example` | Skipped | Not run | Not run | Needs mbedTLS for Transport Layer Security (TLS). |
| `r_sv_publisher_example` | Skipped | Not run | Not run | Needs mbedTLS for Transport Layer Security (TLS). |
| `r_sv_subscriber_example` | Skipped | Not run | Not run | Needs mbedTLS for Transport Layer Security (TLS). |
| `server_example_61400_25` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `server_example_access_control` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `server_example_basic_io` | Built | PASS (QNX) | PASS | Data read and report. |
| `server_example_ca` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `server_example_config_file` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `server_example_control` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `server_example_deadband` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `server_example_dynamic` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `server_example_files` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `server_example_goose` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `server_example_logging` | Skipped | Not run | Not run | Needs the upstream bundled SQLite source. |
| `server_example_password_auth` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `server_example_service_tracking` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `server_example_sg` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `server_example_simple` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `server_example_substitution` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `server_example_threadless` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `server_example_write_handler` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `sntp_example` | Skipped | Not run | Not run | Needs mbedTLS for Transport Layer Security (TLS). |
| `sv_publisher_example` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `sv_subscriber_example` | Built | Not run | Not run | Build only. Outside the scripted exchanges. |
| `tls_client_example` | Skipped | Not run | Not run | Needs mbedTLS for Transport Layer Security (TLS). |
| `tls_server_example` | Skipped | Not run | Not run | Needs mbedTLS for Transport Layer Security (TLS). |

### Secure link examples print a missing peer address

After the server refuses a client certificate it closes the link, and
`TLSConnection_getPeerAddress` returns no address. Both secure link examples pass
that value straight to `printf` with `%s`. The Linux C library prints `(null)`;
the QNX C library stops the program with a segmentation fault (exit 139). The
[peer address patch](patches/0004-null-peer-address.patch) prints `unknown peer`
instead. It changes only the two example programs, not the library.

## Relay events device

The status page used to read the relay's events from a file. The relay now serves them as `/dev/relay/events`, a resource manager [a program that answers file calls for a path] in [event_device.c](demo/gridrelay/qnx/event_device.c). It keeps up to 512 KiB of whole lines. Each open starts at the oldest line. A reader can wait on the open file for the next event, and a reader that falls behind gets `EOVERFLOW`. The relay thread runs at priority 20, the trip sender at 21 and the event writer at 10, so the event writer runs below the trip path. The [live check](evidence/tests-relay-events-live.txt) records 1000 distinct trips and acknowledgements for 1000 planted faults, repeated trip frames counted once, and the three priorities read back. The [delay results](evidence/tests-trip-delay.txt) give pickup to trip and trip to acknowledgement times under processor load, measured in the QEMU emulator with the active guest count.
