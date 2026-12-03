"""Check the simulated relay and breaker receipts for a complete batch."""

import json
from pathlib import Path
import re
import statistics
import sys


def check(events_path, breaker_path, expected):
    events = [json.loads(line) for line in events_path.read_text().splitlines()]
    if len(events) != 4 * expected:
        raise ValueError(f"expected {4 * expected} events, found {len(events)}")
    deliveries = [
        int(value) for value in re.findall(r"^Breaker opened: (\d+)$", breaker_path.read_text(), re.M)
    ]
    if deliveries != list(range(1, expected + 1)):
        raise ValueError("breaker deliveries do not match the planted faults in order")

    pickup_delays, ack_delays = [], []
    last = 0
    for index in range(expected):
        cycle = events[4 * index:4 * index + 4]
        kinds = ("pickup", "trip", "breaker_open", "reset")
        for kind, event in zip(kinds, cycle):
            if (not isinstance(event, dict) or event.get("kind") != kind
                    or type(event.get("sequence")) is not int or event["sequence"] != index + 1
                    or type(event.get("time_ms")) is not int or event["time_ms"] < last):
                raise ValueError(f"invalid or out of order {kind} for fault {index + 1}")
            last = event["time_ms"]
        pickup, trip, ack, _ = (event["time_ms"] for event in cycle)
        pickup_delays.append(trip - pickup)
        ack_delays.append(ack - trip)
    return pickup_delays, ack_delays


def main(args):
    try:
        if len(args) != 4:
            raise ValueError("usage: check_batch.py EVENTS BREAKER_LOG FAULTS ACTIVE_GUESTS")
        expected, guests = map(int, args[2:])
        if expected < 1 or guests < 2:
            raise ValueError("expected a positive fault count and at least 2 active guests on the host")
        pickup, ack = check(Path(args[0]), Path(args[1]), expected)
    except (OSError, ValueError) as error:
        print(f"FAIL: {error}", file=sys.stderr)
        return 1

    print(f"PASS: {expected} of {expected} trips delivered and acknowledged.")
    for label, delays in (("Pickup to trip", pickup), ("Trip to acknowledgement", ack)):
        print(f"{label}: median {statistics.median(delays):g} ms, worst {max(delays)} ms. "
              f"Active test guests: 2. Active guests on the host at start: {guests}. "
              "Measured in the QEMU emulator on an x86_64 PC.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
