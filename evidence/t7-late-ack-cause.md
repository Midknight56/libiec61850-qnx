# Why some T7 acknowledgements came late

All runs here were on QEMU test machines on one x86_64 PC, with 3 to 5 guests active at the start of each run. Two clocks appear below. The PC's clock times the bus capture. The relay's clock, inside the relay guest, times the relay's own records.

Short answer: the relay guest stopped running for short spells, all inside one burst of less than half a second, while the PC kept running. The breaker's reply was on the network 2.7 to 9.6 ms after the trip frame, before the relay recorded it 9 to 33 ms after the trip. QNX priorities order the work inside a guest. They cannot give a guest CPU time that the emulator on the PC does not give it. The [8 ms pass rule](../tests/target/load/README.md#pass-rule) is unchanged.

## How we looked

We ran T7 4 more times on 3 December 2026, at 3:10 PM, 4:35 PM, 4:55 PM and 5:01 PM. Each run held the PC's timing lock, and 3 to 5 guests were active at the start. During each run, two extra recorders ran on the PC:

* A packet capture recorded every GOOSE frame [the trip and status messages] between the relay guest and the breaker guest as it passed the emulator's network socket, with the PC's clock.
* A small probe on the PC wrote down any pause of more than 5 ms in its own 1 ms loop. It shows whether the whole PC stopped.

The test code was the same. The trace copy only saved the normal batch log before the control batch could overwrite it. The 3:10 PM run lost its capture to a file permission error, so its capture is missing. All 4 runs are in the [table of every T7 run](tests-trip-delay-runs.md).

## What the 4:55 PM run shows

The 4:55 PM run failed: 2 late trips and 8 late acknowledgements of 1000 ([run log](t7-runs/1655-trip-delay.txt)). All 9 faults with a late time are faults 37 to 53. They came within 0.42 s, at 4:59 PM. The other 991 faults in that run, and every fault in the other 3 runs, were on time.

The relay sends each trip three times. In a normal fault the repeats leave about 4 ms and 12 ms after the first trip frame (fault 500 below). The trip sender is the highest priority thread in the relay guest, at 21. The two busy processes run at 10.

| Fault | Relay clock: trip to acknowledgement | On the bus: breaker reply after the first trip frame | On the bus: third trip frame |
| ---: | ---: | ---: | ---: |
| 37 | 9 ms | 2.7 ms | 13.7 ms |
| 39 | 11 ms | 7.2 ms | 11.4 ms |
| 40 | 9 ms (pickup to trip 22 ms) | 5.5 ms | 10.1 ms |
| 41 | 10 ms | 5.0 ms | 12.8 ms |
| 42 | 24 ms | 5.7 ms | 22.6 ms |
| 48 | 12 ms | 6.3 ms | 12.6 ms |
| 50 | 6 ms (pickup to trip 14 ms) | 2.8 ms | 12.2 ms |
| 52 | 16 ms | 9.6 ms | 21.0 ms |
| 53 | 33 ms | 5.5 ms | 32.6 ms |
| 500, normal | 2 ms | 1.4 ms | 12.0 ms |

Every frame and time above is in the [bus trace](t7-runs/1655-bus-trace.txt). The two clocks are lined up by the GOOSE state number of each fault.

## What it means

1. **The breaker's reply came before the relay saw it.** Its reply reached the PC's network 2.7 to 9.6 ms after the trip frame. The relay wrote it down 9 to 33 ms after the trip. Fault 52's reply took 9.6 ms even on the network, past the 8 ms rule, so the bus times alone do not clear every late acknowledgement.
2. **The relay guest was not running.** In faults 42, 52 and 53 the third trip frame left at 22.6, 21.0 and 32.6 ms instead of about 12 ms. That frame comes from the priority 21 thread, which nothing inside the guest can hold back. The receiving thread was late by about the same amount. Both threads stopped together, so the guest's CPUs stopped.
3. **The PC did not stop.** The probe on the PC logged 0 pauses of more than 5 ms during the whole run ([bus trace](t7-runs/1655-bus-trace.txt), line 3). Only the relay guest lost time.

So the late acknowledgements and the 2 late trips came from the emulator. The relay guest's two virtual CPUs got no time on the PC for a short burst while other guests ran. We have not found which program on the PC took that time. On a device of its own, the relay would not share its CPUs with other guests. We have not tested that.

The earlier late acknowledgements (12 ms, 60 ms and 9 ms, in the 6:56 AM and 10:57 AM runs) had no bus capture, so we cannot show the same for them.
