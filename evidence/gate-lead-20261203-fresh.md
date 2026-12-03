# Full check run, 3 December 2026

Fresh copy of commit 0673f66, run from 6:56 AM to 8:14 AM with `GUEST_LIMIT=4 GUEST_PREFIX=iec-gate bash scripts/gate.sh`.
5 guests were active on the PC when it started. Every time figure below was measured in the QEMU emulator on one x86_64 PC, beside the other guests on that PC.

```
| Test | Check | Result |
| --- | --- | --- |
| T1 | Build before and after the port | PASS |
| T0 | Start a fresh server and read its model | PASS |
| T2 | Check transport, worker threads and time calls | PASS |
| T3 | Exchange and decode raw frames | PASS |
| T4 | Build and exercise the example set | PASS |
| T5 | Check relay settings and fault rules | PASS |
| T6 | Receive all planted trips and stay quiet without faults | PASS |
| T7 | Deliver trips during load and restart | FAIL |
T7: FAIL: 0 late trips and 2 late acknowledgements with the relay's normal priorities. (see /home/qnx/build/gates/iec-final-20261203-0656/work/gate.5ugjAx/T7.log)
| T8 | Check the page and settings helper | PASS |
| T9 | Verify the secure link | PASS |
1 of 10 rows red. Logs in /home/qnx/build/gates/iec-final-20261203-0656/work/gate.5ugjAx
```

9 of 10 rows passed. T7 failed in this run: 2 of 1000 breaker acknowledgements came more than 8 ms after the trip, at 12 ms and 60 ms. The cause of the two delays is not known. All T7 runs since the pass rule was committed are listed in [tests-trip-delay-runs.md](tests-trip-delay-runs.md).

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
PASS: read simpleIOGenericIO/GGIO1.AnIn1.mag.f = 0.295520
PASS: subscribed and received simpleIOGenericIO/LLN0.RP.EventsRCB01
PASS: disconnected
PASS: connected
PASS: read simpleIOGenericIO/GGIO1.AnIn2.mag.f = 0.963558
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
PASS: tagged messages from 52:54:00:42:6c:3f for simpleIOGenericIO/LLN0$GO$gcbAnalogValues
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

### T5

```
PASS: event history wraps, preserves whole lines and tracks readers separately
PASS: source paths exist for sample pulses, the trip sender, the event device and the page
PASS: guest pair names, shared guest slots and active test pair.
PASS current traces (24 samples)
PASS settings parser (32 rejection cases)
PASS typed settings
PASS checker (5 cases)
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

### T7

```
CPU load batch with the relay priorities: relay 20, trip sender 21, event writer 10.
Two busy processes ran on the relay guest, started from a normal user shell.
The relay and breaker guests each have 2 CPUs and 2 GiB. The test is limited to 2 guests.
PASS: 1000 of 1000 trips delivered and acknowledged.
Pickup to trip: median 6 ms, worst 6 ms. Active test guests: 2. Active guests on the host at start: 5. Measured in the QEMU emulator on an x86_64 PC.
Trip to acknowledgement: median 2 ms, worst 60 ms. Active test guests: 2. Active guests on the host at start: 5. Measured in the QEMU emulator on an x86_64 PC.
Trips later than 10 ms after pickup: 0 of 1000.
Acknowledgements later than 8 ms after the trip: 2 of 1000.

No control batch: T7 stops after the normal batch fails.

Priorities read back with pidin on the relay guest, normal batch:
     pid tid name                         prio STATE          Blocked                     
 2105374   1 bin/bash                      10r RUNNING                                    
     pid tid name                         prio STATE          Blocked                     
 2105375   1 bin/bash                      10r RUNNING                                    
piddspinfo: introspection_get_proc_info() failed: Operation not permitted
     pid tid name                         prio STATE          Blocked                     
```

## Active guests on the PC during the run

Read every 5 minutes with `qvm list` while the run went on. Lane guests are this entry's and its sister entry's.

```
06:54:33 pc_active=8 lane_active=1
06:59:49 pc_active=5 lane_active=2
07:05:04 pc_active=6 lane_active=2
07:10:20 pc_active=5 lane_active=2
07:15:34 pc_active=6 lane_active=2
07:20:49 pc_active=6 lane_active=2
07:26:05 pc_active=5 lane_active=2
07:31:20 pc_active=5 lane_active=2
07:36:35 pc_active=5 lane_active=2
07:41:50 pc_active=5 lane_active=2
07:47:04 pc_active=4 lane_active=2
07:52:19 pc_active=5 lane_active=2
07:57:33 pc_active=5 lane_active=2
08:02:48 pc_active=3 lane_active=2
08:08:03 pc_active=5 lane_active=2
08:13:18 pc_active=4 lane_active=1
```
