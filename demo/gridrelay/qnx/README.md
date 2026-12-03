# Simulated relay and breaker

Both programs use the test network on the second card. The settings file uses the four keys in `../core/SETTINGS.md`.
The relay serves recent events through `/dev/relay/events`. The status page opens the device for each request.
It reads the events available now and closes the device. A reader can also keep the device open and wait for more events.
Each open starts at the oldest retained line. The relay keeps up to 512 KiB of whole lines in memory and removes the oldest lines when it needs space.
A reader that falls behind receives `EOVERFLOW` and can read again from the first line still available.

```bash
source ~/qnx800/qnxsdp-env.sh
export FOUNDATION_WORK="$HOME/build/libiec61850-qnx/12-T-relay-events"
bash scripts/build.sh configure
cmake --build "$FOUNDATION_WORK/build-x86_64" --target iec61850
make -C demo/gridrelay/qnx guest
```

Run these commands on the test guests. Use the card name reported by the guest launcher. Run the relay and breaker with access to the raw frame device. Set `GRID_PEER_MAC` to the other guest's card address when multiple pairs share the network.

```bash
./sim-breaker CARD
./grid-relay CARD /path/to/settings/accepted.conf -
./relay-page-qnx 8080 /path/to/page /dev/relay/events /path/to/settings
```

Send `USR1` to the relay to plant one simulated fault. The breaker starts closed and stays open after a trip. The test harness can close it with `USR1`. Send `HUP` to the relay after replacing its settings file. It checks the file and applies valid settings between fault cycles.

The test harness can pass `--test-reclose` to the breaker to close it after each acknowledgement.
Pass `faults COUNT` for an immediate series of simulated faults.
Pass `batch COUNT` to start the series with `USR1` and keep the device available until the relay stops.
An optional first sequence number follows the count. Pass `quiet SECONDS` for a steady zero current.
For tests that read events after the relay exits, replace the third argument of the relay with a file path.
Use a fresh file for each test. Each relay process uses its own clock.

From the repository root, run both parts of T6. Use `faults` or `quiet` as the first argument to run just that part.

```bash
bash tests/target/relay/test.sh
```

The fault run checks an interrupted read, a new event on the same open file, all 1000 fault cycles from the device, and the order on the status page.
