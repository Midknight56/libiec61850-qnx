# Final check run, 3 December 2026

Fresh clone of commit ff3f1a3, as declared in [gate-final-declared.md](gate-final-declared.md). The run went from 5:12 PM to 6:48 PM with `TIMING_LOCK=/tmp/qnx-timing.lock GUEST_LIMIT=4 GUEST_PREFIX=iec-gate bash scripts/gate.sh`. It started with 2 guests active on the PC. T7 ran inside the timing lock. Every time figure below was measured on QEMU test machines on one x86_64 PC, beside the other guests on that PC.

The PC owner started a game on the same PC during T7, at about 6:43 PM. That T7 result is shown below but not counted. T7 ran again from a fresh clone of ff3f1a3 after the game, from 10:01 PM to 10:07 PM, inside the timing lock, with 0 other guests active at the start. The T7 row in the table is that rerun.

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
| T7 | Deliver trips during load and restart | PASS |
| T8 | Check the page and settings helper | PASS |
| T9 | Verify the secure link | PASS |
```

10 of 10 rows passed. The T7 rerun had 0 of 1000 late trips and 0 of 1000 late breaker acknowledgements. Across the 10 counted T7 runs since the pass rule, 11 of 10000 breaker acknowledgements and 2 of 10000 trips were late, all on QEMU test machines. Every T7 run since the pass rule was committed, counted or not, is listed in [tests-trip-delay-runs.md](tests-trip-delay-runs.md).

## Rows run again on later commits

After this run, `scripts/demo.sh` gained the steps that put the breaker totals and a settings rejection on the page, in commits 80af61d and fe27832. Outside the evidence, film and text files, `scripts/demo.sh` is the only file that differs from ff3f1a3. The rows that use the demo or the page ran again from fresh clones and passed. The other rows stand at ff3f1a3. None of these rows is timed.

| Row | Commit | When | Guests active at start | Result |
| --- | --- | --- | ---: | --- |
| T8 | 80af61d | 10:25 PM, 3 December | 1 | PASS |
| T6 | 80af61d | 11:10 PM, 3 December, to 12:12 AM, 4 December | 1 | PASS |
| Demo check | fe27832 | 10:46 PM, 3 December | 0 | PASS |
| Film check | fe27832 | 10:48 PM to 11:10 PM, 3 December | 0 | PASS |

fe27832 only stops the demo check from printing the expected 404 answer for a page with no accepted settings, so T6 and T8 were not run again on it.

### T6 at 80af61d

```
PASS: headless page shows live pickup, trip and breaker open in order
PASS: a device reader waited for the first pickup on the same open file after interruption
PASS: /dev/relay/events shows 1000 distinct trips and acknowledgements for 1000 planted faults
PASS: 2000 repeated trip frames counted only once per fault
PASS: relay priority 20, sender priority 21 and event writer priority 10 read back
PASS: separate 3600 second quiet run. 0 planted faults, 0 trips, 0 acknowledgements
```

### T8 at 80af61d

```
PASS: accepted settings and three checker rejections preserve the last accepted file
PASS: headless page shows pickup, trip and breaker open in order with A and ms
PASS: breaker stays closed until the acknowledgement newline arrives
PASS: page shows checker rejection and keeps accepted settings visible
PASS: fault delays and changing breaker totals come from complete records
```

### Demo check at fe27832

```
PASS: page serves the breaker totals: Breaker stopped: 1 open, 2 duplicate trip frames
PASS: page serves the checker rejection of the 11000 A pickup and no accepted settings
PASS: demo started, one fault went from pickup to breaker open, page answered
```

The full demo output is in [tests/target/demo/green.txt](../tests/target/demo/green.txt).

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
PASS: tagged messages from 52:54:00:42:92:b6 for simpleIOGenericIO/LLN0$GO$gcbAnalogValues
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
PASS: fault delays and changing breaker totals come from complete records
```

### T9

```
PASS: all eight examples built.
PASS: logging server wrote the startup value 123 to its database.
PASS: trusted client read a value and disconnected.
PASS: server refused the unlisted client certificate.
PASS: untrusted client reported refusal and exited normally.
```

### T7, rerun after the game (counted)

```
CPU load: 1 distinct trip, 6 ms pickup to trip, 4 ms trip to breaker acknowledgement. Active test guests: 2. Active guests on the host at start: 2. Measured in the QEMU emulator on an x86_64 PC.
Page traffic: 1 distinct trip, 6 ms pickup to trip, 4 ms trip to breaker acknowledgement. Active test guests: 2. Active guests on the host at start: 2. Measured in the QEMU emulator on an x86_64 PC.
After relay restart: 1 distinct trip, 6 ms pickup to trip, 4 ms trip to breaker acknowledgement. Active test guests: 2. Active guests on the host at start: 2. Measured in the QEMU emulator on an x86_64 PC.
PASS: 3 independent trips and 3 breaker acknowledgements.
CPU load batch with the relay priorities: relay 20, trip sender 21, event writer 10.
PASS: 1000 of 1000 trips delivered and acknowledged.
Pickup to trip: median 6 ms, worst 6 ms. Active test guests: 2. Active guests on the host at start: 2. Measured in the QEMU emulator on an x86_64 PC.
Trip to acknowledgement: median 2 ms, worst 6 ms. Active test guests: 2. Active guests on the host at start: 2. Measured in the QEMU emulator on an x86_64 PC.
Trips later than 10 ms after pickup: 0 of 1000.
Acknowledgements later than 8 ms after the trip: 0 of 1000.
PASS: 0 late trips and 0 late acknowledgements with the relay's normal priorities.
Control batch with all relay threads at priority 10 and the same two busy processes.
PASS: 1000 of 1000 trips delivered and acknowledged.
Pickup to trip: median 7 ms, worst 9 ms. Active test guests: 2. Active guests on the host at start: 2. Measured in the QEMU emulator on an x86_64 PC.
Trip to acknowledgement: median 8 ms, worst 13 ms. Active test guests: 2. Active guests on the host at start: 2. Measured in the QEMU emulator on an x86_64 PC.
Trips later than 10 ms after pickup: 0 of 1000.
Acknowledgements later than 8 ms after the trip: 375 of 1000.
Control run: measured and reported, not judged against the deadlines.
PASS: both test guests stopped.
```

### T7 during the game (not counted)

Owner's game started during the run. Shown for the record only.

```
CPU load: 1 distinct trip, 6 ms pickup to trip, 2 ms trip to breaker acknowledgement. Active test guests: 2. Active guests on the host at start: 2. Measured in the QEMU emulator on an x86_64 PC.
Page traffic: 1 distinct trip, 6 ms pickup to trip, 2 ms trip to breaker acknowledgement. Active test guests: 2. Active guests on the host at start: 2. Measured in the QEMU emulator on an x86_64 PC.
After relay restart: 1 distinct trip, 6 ms pickup to trip, 4 ms trip to breaker acknowledgement. Active test guests: 2. Active guests on the host at start: 2. Measured in the QEMU emulator on an x86_64 PC.
PASS: 3 independent trips and 3 breaker acknowledgements.
CPU load batch with the relay priorities: relay 20, trip sender 21, event writer 10.
PASS: 1000 of 1000 trips delivered and acknowledged.
Pickup to trip: median 6 ms, worst 6 ms. Active test guests: 2. Active guests on the host at start: 2. Measured in the QEMU emulator on an x86_64 PC.
Trip to acknowledgement: median 4 ms, worst 6 ms. Active test guests: 2. Active guests on the host at start: 2. Measured in the QEMU emulator on an x86_64 PC.
Trips later than 10 ms after pickup: 0 of 1000.
Acknowledgements later than 8 ms after the trip: 0 of 1000.
PASS: 0 late trips and 0 late acknowledgements with the relay's normal priorities.
Control batch with all relay threads at priority 10 and the same two busy processes.
PASS: 1000 of 1000 trips delivered and acknowledged.
Pickup to trip: median 7 ms, worst 12 ms. Active test guests: 2. Active guests on the host at start: 2. Measured in the QEMU emulator on an x86_64 PC.
Trip to acknowledgement: median 8 ms, worst 16 ms. Active test guests: 2. Active guests on the host at start: 2. Measured in the QEMU emulator on an x86_64 PC.
Trips later than 10 ms after pickup: 3 of 1000.
Acknowledgements later than 8 ms after the trip: 449 of 1000.
Control run: measured and reported, not judged against the deadlines.
PASS: both test guests stopped.
```

## Active guests on the PC during the runs

Read every 5 minutes with `qvm list`. entry_active counts this entry's guests and its sister entry's.

```
17:13:08 pc_active=3 entry_active=1
17:18:24 pc_active=4 entry_active=2
17:23:41 pc_active=3 entry_active=1
17:28:58 pc_active=4 entry_active=2
17:34:15 pc_active=4 entry_active=2
17:39:34 pc_active=6 entry_active=2
17:44:56 pc_active=4 entry_active=2
17:50:16 pc_active=3 entry_active=2
17:55:34 pc_active=3 entry_active=2
18:00:51 pc_active=4 entry_active=2
18:06:09 pc_active=4 entry_active=2
18:11:27 pc_active=3 entry_active=2
18:16:48 pc_active=3 entry_active=2
18:22:08 pc_active=3 entry_active=2
18:27:28 pc_active=1 entry_active=0
18:32:49 pc_active=1 entry_active=0
18:38:10 pc_active=0 entry_active=0
18:43:28 pc_active=2 entry_active=2
18:48:51 pc_active=0 entry_active=0
```

During the T7 rerun:

```
22:02:55 pc_active=2 entry_active=2
22:08:11 pc_active=0 entry_active=0
```
