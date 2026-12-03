# Simulated relay and breaker

Both programs use the test network on the second card. The relay accepts a settings file and appends events to the given log. The settings file uses the four keys in `../core/SETTINGS.md`. The page takes the same event log as its third argument.

```bash
source ~/qnx800/qnxsdp-env.sh
export FOUNDATION_WORK="$HOME/build/libiec61850-qnx/12-f"
bash scripts/build.sh configure
cmake --build "$FOUNDATION_WORK/build-x86_64" --target iec61850
make -C demo/gridrelay/qnx guest
```

Run these commands on the test guests. Use the card name reported by the guest launcher. Run the relay and breaker with access to the raw frame device. Set `GRID_PEER_MAC` to the other guest's card address when multiple pairs share the network.

```bash
./sim-breaker CARD
./grid-relay CARD /path/to/settings/accepted.conf /path/to/events.jsonl
./relay-page-qnx 8080 /path/to/page /path/to/events.jsonl /path/to/settings
```

Send `USR1` to the relay to plant one simulated fault. The breaker starts closed and stays open after a trip. The test harness can close it with `USR1`. Send `HUP` to the relay after replacing its settings file. It checks the file and applies valid settings between fault cycles.

The test harness can pass `--test-reclose` to the breaker to close it after each acknowledgement. Pass `faults COUNT` as the last arguments to the relay for a series of simulated faults. An optional first sequence number follows the count. Pass `quiet SECONDS` for a steady zero current. Start a fresh event file for each test session. Each session uses its own relay clock.

From the repository root, run both parts of T6. Use `faults` or `quiet` as the first argument to run just that part.

```bash
bash tests/target/relay/test.sh
```
