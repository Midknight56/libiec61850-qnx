# Trip receipt under load

Run these commands in Ubuntu from the root of the entry.

```bash
export FOUNDATION_WORK=~/build/libiec61850-qnx/12-h
export GUEST_PREFIX=iec-12-h
bash tests/target/load/test_receipts.sh
bash tests/target/load/test.sh
```

The first command checks saved example events on the host. The second needs
the relay, simulated breaker and status page. It starts two virtual machines
with 2 CPUs and 2 GiB each. It checks a fault while two processes keep the
relay CPUs busy, one while requests run against the status page, and one
after relay restart. Each fault must have one distinct trip and an
acknowledgement. The two elapsed times come from the relay's event clock.
The shell saves all three event logs and stops the load processes and guests
on exit.

## Input from the relay package

T7 needs `tests/target/relay/load-driver.sh`. The test supplies
`RELAY_GUEST`, `BREAKER_GUEST`, `RELAY_BUS`, `BREAKER_BUS` and
`LOAD_OUTPUT`. The bus variables are available after both guests start.

| Command | Expected behavior |
| --- | --- |
| `prepare` | Build the demo and page before the guests start. |
| `start` | Put the programs on the guests. Start the relay, breaker and page. Wait until they are ready. |
| `page-url` | Print the local URL for `/events` on the forwarded page port. Serve the relay log from the relay guest. |
| `fault cpu`, `fault page`, `fault restart` | Start each case with low simulated current and a closed breaker. Plant one fault. Print only new events from the relay log to standard output. Include the complete acknowledgement line if it arrives. Send other messages to standard error. |
| `restart` | Stop the first relay process. Start a fresh relay and confirm it is ready. Leave the breaker running. |

Use the relay event format in `demo/gridrelay/core/SETTINGS.md`. Keep
the sequence across the CPU and page cases. A fresh relay may start its
sequence again after restart.
