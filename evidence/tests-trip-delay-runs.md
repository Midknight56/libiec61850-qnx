# Every T7 batch run since the pass rule was committed

The [pass rule](../tests/target/load/README.md#pass-rule) was committed in 06620d7 at 6:09 AM on 3 December 2026, before the first control run. It needs 0 late trips and 0 late acknowledgements in the batch with the relay's normal priorities (relay 20, trip sender 21, event writer 10).

After the 6:56 AM failure, the number of reruns was set at 3 before they ran. No run is left out. Each batch plants 1000 faults while two busy processes load the relay guest. A trip is late when it comes more than 10 ms after its pickup. An acknowledgement is late when the breaker open comes more than 8 ms after the trip.

All figures were measured in the QEMU emulator on one x86_64 PC. "Guests" is the number of active guests on the PC at the start of the batch, including the 2 test guests.

## Normal priorities

| Run start | Commit | Late trips | Late acknowledgements | Worst pickup to trip | Median and worst trip to acknowledgement | Guests | Log |
| --- | --- | ---: | ---: | ---: | --- | ---: | --- |
| 6:09 AM | 06620d7 | 0 of 1000 | 0 of 1000 | 6 ms | 2 ms, 6 ms | 9 | [0609](t7-runs/0609-trip-delay.txt) |
| 6:56 AM, full run | 0673f66 | 0 of 1000 | 2 of 1000 | 6 ms | 2 ms, 60 ms | 5 | [0656](t7-runs/0656-trip-delay.txt) |
| 10:57 AM | fc0edd6 | 0 of 1000 | 1 of 1000 | 6 ms | 2 ms, 9 ms | 3 | [1057](t7-runs/1057-trip-delay.txt) |
| 11:01 AM | fc0edd6 | 0 of 1000 | 0 of 1000 | 6 ms | 2 ms, 6 ms | 4 | [1101](t7-runs/1101-trip-delay.txt) |
| 11:07 AM | fc0edd6 | 0 of 1000 | 0 of 1000 | 6 ms | 4 ms, 8 ms | 2 | [1107](t7-runs/1107-trip-delay.txt) |

Total: 3 of 5000 acknowledgements were late across 5 runs (0, 2, 1, 0, 0). 0 of 5000 trips were late. T7 failed in the 6:56 AM and 10:57 AM runs and passed in the other 3.

The three late acknowledgements took 12 ms, 60 ms and 9 ms. Each was a single event on the path from the relay to the simulated breaker and back. Their cause is not known.

## Control: all relay threads at priority 10

The control batch runs only when the normal batch passes, so the 6:56 AM and 10:57 AM runs have none.

| Run start | Late trips | Late acknowledgements | Median and worst trip to acknowledgement | Guests |
| --- | ---: | ---: | --- | ---: |
| 6:09 AM | 20 of 1000 | 547 of 1000 | 9 ms, 67 ms | 10 |
| 11:01 AM | 2 of 1000 | 453 of 1000 | 8 ms, 47 ms | 4 |
| 11:07 AM | 2 of 1000 | 400 of 1000 | 8 ms, 15 ms | 2 |

Total: 1400 of 3000 acknowledgements and 24 of 3000 trips were late across 3 control runs.

## Priorities read back

From the 10:57 AM run on, T7 reads the priorities with `pidin` while the batch runs. The relay threads read back at 20, 21 and 10 in the normal batch and at 10 in the control. The 6:56 AM run read only the two busy shells, because `pidin` ran as the normal user and the relay runs as root. Commit fc0edd6 reads them as root.
