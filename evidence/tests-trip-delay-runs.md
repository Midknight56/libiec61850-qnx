# Every T7 batch run since the pass rule was committed

The [pass rule](../tests/target/load/README.md#pass-rule) was committed in 06620d7 at 6:09 AM on 3 December 2026, before the first control run. It needs 0 late trips and 0 late acknowledgements in the batch with the relay's normal priorities (relay 20, trip sender 21, event writer 10).

After the 6:56 AM failure, the number of reruns was set at 3 before they ran. The 4 runs from 3:10 PM to 5:01 PM were traced runs, made to find the cause of the late acknowledgements (see [the cause](t7-late-ack-cause.md)). The 6:40 PM run was T7 of the [final check run](gate-20261203-final.md) at ff3f1a3. The PC owner started a game on the same PC during it, so it is listed but not counted. The 10:01 PM run is the T7 rerun that counts for the final check run. The 2:41 AM run on 4 December is T7 of the [declared full run](gate-20261204.md) at 94784d2. No run is left out. Each batch plants 1000 faults while two busy processes load the relay guest. A trip is late when it comes more than 10 ms after its pickup. An acknowledgement is late when the breaker open comes more than 8 ms after the trip.

All figures were measured in the QEMU emulator on one x86_64 PC. "Guests" is the number of active guests on the PC at the start of the batch, including the 2 test guests.

## Normal priorities

| Run start | Commit | Late trips | Late acknowledgements | Worst pickup to trip | Median and worst trip to acknowledgement | Guests | Log |
| --- | --- | ---: | ---: | ---: | --- | ---: | --- |
| 6:09 AM | 06620d7 | 0 of 1000 | 0 of 1000 | 6 ms | 2 ms, 6 ms | 9 | [0609](t7-runs/0609-trip-delay.txt) |
| 6:56 AM, full run | 0673f66 | 0 of 1000 | 2 of 1000 | 6 ms | 2 ms, 60 ms | 5 | [0656](t7-runs/0656-trip-delay.txt) |
| 10:57 AM | fc0edd6 | 0 of 1000 | 1 of 1000 | 6 ms | 2 ms, 9 ms | 3 | [1057](t7-runs/1057-trip-delay.txt) |
| 11:01 AM | fc0edd6 | 0 of 1000 | 0 of 1000 | 6 ms | 2 ms, 6 ms | 4 | [1101](t7-runs/1101-trip-delay.txt) |
| 11:07 AM | fc0edd6 | 0 of 1000 | 0 of 1000 | 6 ms | 4 ms, 8 ms | 2 | [1107](t7-runs/1107-trip-delay.txt) |
| 3:10 PM, traced | 0cc583e | 0 of 1000 | 0 of 1000 | 6 ms | 2 ms, 4 ms | 5 | [1510](t7-runs/1510-trip-delay.txt) |
| 4:35 PM, traced | 50eef91 | 0 of 1000 | 0 of 1000 | 6 ms | 4 ms, 4 ms | 4 | [1635](t7-runs/1635-trip-delay.txt) |
| 4:55 PM, traced | 50eef91 | 2 of 1000 | 8 of 1000 | 22 ms | 2 ms, 33 ms | 5 | [1655](t7-runs/1655-trip-delay.txt) |
| 5:01 PM, traced | 50eef91 | 0 of 1000 | 0 of 1000 | 6 ms | 2 ms, 4 ms | 3 | [1701](t7-runs/1701-trip-delay.txt) |
| 6:40 PM, final run, not counted: owner's game started during the run | ff3f1a3 | 0 of 1000 | 0 of 1000 | 6 ms | 4 ms, 6 ms | 2 | [1840](t7-runs/1840-trip-delay.txt) |
| 10:01 PM, final run T7 rerun | ff3f1a3 | 0 of 1000 | 0 of 1000 | 6 ms | 2 ms, 6 ms | 2 | [2201](t7-runs/2201-trip-delay.txt) |
| 2:41 AM, 4 December, declared run | 94784d2 | 0 of 1000 | 0 of 1000 | 6 ms | 2 ms, 4 ms | 2 | [0241](t7-runs/0241-trip-delay.txt) |

Total over the 11 counted runs: 11 of 11000 acknowledgements were late (0, 2, 1, 0, 0, 0, 0, 8, 0, 0, 0). 2 of 11000 trips were late, both in the 4:55 PM run. T7 failed in the 6:56 AM, 10:57 AM and 4:55 PM runs and passed in the other 8. The 6:40 PM run, not counted, had 0 late trips and 0 late acknowledgements.

The first three late acknowledgements took 12 ms, 60 ms and 9 ms. The 4:55 PM run caught 8 more and 2 late trips, all in one burst of less than half a second, with a bus capture running. The capture shows the breaker's reply on the network 2.7 to 9.6 ms after the trip frame, while the relay recorded it 9 to 33 ms after the trip and the relay guest's own threads stopped. The relay guest was not given CPU time by the emulator for a short spell. [The cause, in detail](t7-late-ack-cause.md).

## Control: all relay threads at priority 10

The control batch runs only when the normal batch passes, so the 6:56 AM, 10:57 AM and 4:55 PM runs have none.

| Run start | Late trips | Late acknowledgements | Median and worst trip to acknowledgement | Guests |
| --- | ---: | ---: | --- | ---: |
| 6:09 AM | 20 of 1000 | 547 of 1000 | 9 ms, 67 ms | 10 |
| 11:01 AM | 2 of 1000 | 453 of 1000 | 8 ms, 47 ms | 4 |
| 11:07 AM | 2 of 1000 | 400 of 1000 | 8 ms, 15 ms | 2 |
| 3:10 PM, traced | 0 of 1000 | 403 of 1000 | 8 ms, 16 ms | 5 |
| 4:35 PM, traced | 0 of 1000 | 465 of 1000 | 8 ms, 16 ms | 4 |
| 5:01 PM, traced | 0 of 1000 | 422 of 1000 | 8 ms, 20 ms | 4 |
| 6:40 PM, not counted: owner's game started during the run | 3 of 1000 | 449 of 1000 | 8 ms, 16 ms | 2 |
| 10:01 PM, final run T7 rerun | 0 of 1000 | 375 of 1000 | 8 ms, 13 ms | 2 |
| 2:41 AM, 4 December, declared run | 0 of 1000 | 363 of 1000 | 8 ms, 16 ms | 2 |

Total over the 8 counted control runs: 3428 of 8000 acknowledgements and 24 of 8000 trips were late. Control logs: [1510](t7-runs/1510-trip-delay-no-priority.txt), [1635](t7-runs/1635-trip-delay-no-priority.txt), [1701](t7-runs/1701-trip-delay-no-priority.txt), [1840](t7-runs/1840-trip-delay-no-priority.txt), [2201](t7-runs/2201-trip-delay-no-priority.txt), [0241](t7-runs/0241-trip-delay-no-priority.txt).

## Priorities read back

From the 10:57 AM run on, T7 reads the priorities with `pidin` while the batch runs. The relay threads read back at 20, 21 and 10 in the normal batch and at 10 in the control. The 6:56 AM run read only the two busy shells, because `pidin` ran as the normal user and the relay runs as root. Commit fc0edd6 reads them as root.
