# Trip receipt under load

Run these commands in Ubuntu from the root of the entry.
Use a checkout on the Linux disk so the guest launcher keeps Unix line endings.

```bash
bash tests/target/load/test_receipts.sh
bash tests/target/load/test_batch.sh
bash tests/target/load/test.sh --record
```

The first two commands check example events on the host. The third needs
the relay, simulated breaker and status page. It starts two virtual machines
with 2 CPUs and 2 GiB each. It checks a fault while two processes keep the
relay CPUs busy, one while requests run against the status page, and one
after relay restart. Each fault must have one distinct trip and an
acknowledgement. The two elapsed times come from the relay's event clock.
It then plants 1000 faults under CPU load with a fresh relay and breaker.
It checks the event device and the breaker log against all 1000 sequence numbers.
It reports the median and worst delays for the batch and the guest counts at the start of each phase.
Then it runs a control batch: the same 1000 faults and the same busy load, but with
all relay threads at priority 10, the same priority as the busy processes. This
compares the relay's own priority settings on the same system. It is not a
comparison with another system.

## Pass rule

This rule was written before the first control run.

* All 1000 faults in each batch must give pickup, trip, breaker open and reset in order.
* A trip is late when it comes more than 10 ms after its pickup. The settings ask for a 5 ms delay.
* An acknowledgement is late when the breaker open comes more than 8 ms after the trip.
  8 ms is the upper end of the trip command time in the
  [sourced substation table](../../../evidence/sources-impact.md).
* With the relay's normal priorities (relay 20, trip sender 21, event writer 10) the
  batch must have 0 late trips and 0 late acknowledgements, or T7 fails.
* The control batch is measured and reported. Its late counts do not decide the result.
The shell saves the raw event logs and stops the load processes and guests on exit.
With `--record`, it replaces `receipts-after.txt` with the live summary and writes
`evidence/tests-trip-delay.txt` after the checks pass and the guests stop.

## Input from the relay package

T7 needs `tests/target/relay/load-driver.sh`. The test supplies
`RELAY_GUEST`, `BREAKER_GUEST`, `RELAY_BUS`, `BREAKER_BUS` and
`LOAD_OUTPUT`. The bus variables are available after both guests start.

| Command | Expected behavior |
| --- | --- |
| `prepare` | Build the demo and page before the guests start. |
| `start` | Put the programs on the guests. Start the relay, breaker and page. Wait until they are ready. |
| `page-url` | Print the local URL for `/events` on the forwarded page port. The page reads `/dev/relay/events`. |
| `fault cpu`, `fault page`, `fault restart` | Start each case with low simulated current and a closed breaker. Plant one fault. Print the new events from the device after reset. |
| `restart` | Stop the first relay process. Start a fresh relay and confirm it is ready. Leave the breaker running. |
| `batch-start` | Start a fresh relay and breaker for the batch. |
| `batch-run` | Plant the full batch. Save events from the device and the independent breaker log. |

Use the relay event format in `demo/gridrelay/core/SETTINGS.md`. Keep
the sequence across the CPU and page cases. A fresh relay may start its
sequence again after restart.
