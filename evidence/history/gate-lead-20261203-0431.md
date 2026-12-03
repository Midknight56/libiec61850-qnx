# Full check run, 3 December 2026

Fresh copy of commit 1cd1954, run from 4:31 AM to 5:53 AM with `GUEST_LIMIT=4 GUEST_PREFIX=iec-gate bash scripts/gate.sh`.
Every time figure below was measured in the QEMU emulator on one x86_64 PC, beside the other guests on that PC.

```
| Test | Check | Result |
| --- | --- | --- |
| T1 | Build before and after the port | PASS |
| T0 | Start a fresh server and read its model | PASS |
| T2 | Check transport, worker threads and time calls | PASS |
| T3 | Exchange and decode raw frames | PASS |
| T4 | Build and exercise the example set | PASS |
| T5 | Check relay settings and fault rules | FAIL |
T5: make: Leaving directory '/home/qnx/build/gates/iec-20261203-0431/libiec61850-qnx/tests/host/relay' (see /home/qnx/build/gates/iec-20261203-0431/work/gate.KQozOK/T5.log)
| T6 | Receive all planted trips and stay quiet without faults | PASS |
| T7 | Deliver trips during load and restart | PASS |
| T8 | Check the page and settings helper | PASS |
| T9 | Verify the secure link | PASS |
1 of 10 rows red. Logs in /home/qnx/build/gates/iec-20261203-0431/work/gate.KQozOK
```

## T5 rerun

T5 failed in this run because the new `GUEST_LIMIT` setting reached the host guest pair test, which expects the default of 2.
Commit ebc7fee makes that test clear the setting. Only that test file changed after 1cd1954.
T5 then ran again from a fresh copy of ebc7fee with `GUEST_LIMIT=4` set, as in the full run:

```
PASS: event history wraps, preserves whole lines and tracks readers separately
PASS: source paths exist for sample pulses, the trip sender, the event device and the page
PASS: guest pair names, shared guest slots and active test pair.
PASS current traces (24 samples)
PASS settings parser (32 rejection cases)
PASS typed settings
PASS checker (5 cases)
exit 0
```

## Result lines from each row

### T0

```
PASS: Linux client read the guest measurement and received its report
```

### T1

```
PASS: C99 relay, breaker and dataset contracts
PASS: x86_64 library and examples, Linux client, aarch64 configuration
```

### T2

```
PASS: connected
PASS: read simpleIOGenericIO/GGIO1.AnIn1.mag.f = 0.389418
PASS: subscribed and received simpleIOGenericIO/LLN0.RP.EventsRCB01
PASS: disconnected
PASS: connected
PASS: read simpleIOGenericIO/GGIO1.AnIn2.mag.f = 0.985450
PASS: subscribed and received simpleIOGenericIO/LLN0.RP.EventsRCB01
PASS: disconnected
PASS: idle socket timeout
PASS: socket ready and byte read
PASS: signal preserves the socket timeout
PASS: semaphore waits for the worker post after a signal
PASS: worker created, signalled and joined
PASS: wall clock milliseconds match the Unix clock
PASS: wall clock nanoseconds match the Unix clock
PASS: wall clock setter reports denied permission
PASS: monotonic milliseconds use the monotonic clock
PASS: monotonic nanoseconds use the monotonic clock
PASS: two client sessions, sockets, worker and clocks
```

### T3

```
PASS: tagged messages from 52:54:00:42:b8:f1 for simpleIOGenericIO/LLN0$GO$gcbAnalogValues
PASS: subscriber accepted sequences 0 to 2 with 1234 and 5678 and rejected sequence 3 with an extra value
PASS: 4 GOOSE frames match
```

### T4

```
PASS: server_example_61400_25
PASS: server_example_access_control
PASS: server_example_config_file
PASS: server_example_deadband
PASS: server_example_dynamic
PASS: server_example_files
PASS: server_example_service_tracking
PASS: server_example_sg
PASS: server_example_simple
PASS: server_example_substitution
PASS: server_example_threadless
PASS: server_example_write_handler
PASS: basic
PASS: directory
PASS: dataset
PASS: reporting
PASS: reporting-async
PASS: async
PASS: control
PASS: file
PASS: file-async
PASS: journal
PASS: array-model
PASS: goose
PASS: goose-observer
PASS: goose-control
PASS: goose-control-async
PASS: sampled-values
33 of 39 built examples run and verified on QNX.
```

### T6

```
PASS: headless page shows live pickup, trip and breaker open in order
PASS: a device reader waited for the first pickup on the same open file after interruption
PASS: /dev/relay/events shows 1000 distinct trips and acknowledgements for 1000 planted faults
PASS: 2000 repeated trip frames counted only once per fault
PASS: relay priority 20, sender priority 21 and event writer priority 10 read back
PASS: separate 3600 second quiet run. 0 planted faults, 0 trips, 0 acknowledgements
```

### T7

```
The relay and breaker guests each have 2 CPUs and 2 GiB. The test is limited to 2 guests.
CPU load: 1 distinct trip, 6 ms pickup to trip, 2 ms trip to breaker acknowledgement. Active test guests: 2. Active guests on the host at start: 11. Measured in the QEMU emulator on an x86_64 PC.
Page traffic: 1 distinct trip, 6 ms pickup to trip, 2 ms trip to breaker acknowledgement. Active test guests: 2. Active guests on the host at start: 10. Measured in the QEMU emulator on an x86_64 PC.
After relay restart: 1 distinct trip, 6 ms pickup to trip, 2 ms trip to breaker acknowledgement. Active test guests: 2. Active guests on the host at start: 10. Measured in the QEMU emulator on an x86_64 PC.
PASS: 3 independent trips and 3 breaker acknowledgements.
The relay and breaker guests each have 2 CPUs and 2 GiB. The test is limited to 2 guests.
PASS: 1000 of 1000 trips delivered and acknowledged.
Pickup to trip: median 6 ms, worst 7 ms. Active test guests: 2. Active guests on the host at start: 10. Measured in the QEMU emulator on an x86_64 PC.
Trip to acknowledgement: median 2 ms, worst 6 ms. Active test guests: 2. Active guests on the host at start: 10. Measured in the QEMU emulator on an x86_64 PC.
PASS: both test guests stopped.
```

### T8

```
PASS: accepted settings and three checker rejections preserve the last accepted file
PASS: headless page shows pickup, trip and breaker open in order with A and ms
PASS: breaker stays closed until the acknowledgement newline arrives
PASS: page shows checker rejection and keeps accepted settings visible
```

### T9

```
PASS: all eight examples built.
PASS: logging server wrote the startup value 123 to its database.
PASS: trusted client read a value and disconnected.
PASS: server refused the unlisted client certificate.
PASS: untrusted client reported refusal and exited normally.
```

## Active guests on the PC during the run

Read every 5 minutes with `qvm list` while the run went on. Lane guests are this entry's and its sister entry's.

```
04:31:05 pc_active=10 lane_active=0
04:36:27 pc_active=8 lane_active=0
04:41:45 pc_active=12 lane_active=2
04:47:07 pc_active=11 lane_active=3
04:52:26 pc_active=9 lane_active=3
04:57:43 pc_active=11 lane_active=3
05:03:00 pc_active=10 lane_active=2
05:08:18 pc_active=9 lane_active=2
05:13:34 pc_active=9 lane_active=2
05:18:50 pc_active=6 lane_active=2
05:24:07 pc_active=8 lane_active=2
05:29:22 pc_active=11 lane_active=2
05:34:43 pc_active=12 lane_active=3
05:40:01 pc_active=11 lane_active=2
05:45:25 pc_active=12 lane_active=2
05:50:46 pc_active=10 lane_active=1
```

An earlier run at 4:16 AM lost its two T6 guests at 4:26 AM, when another job on the same PC stopped processes by name. It is counted as neither a pass nor a fail.
