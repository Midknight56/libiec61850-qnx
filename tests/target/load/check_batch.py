"""Check the simulated relay and breaker receipts for a complete batch.

Pass rule, written before the runs it judges:
* Every one of the planted faults gives pickup, trip, breaker open and reset, in order.
* A trip is late when it comes more than PICKUP_DEADLINE_MS after its pickup. The relay
  settings ask for a 5 ms delay, so this allows 5 ms more.
* An acknowledgement is late when the breaker open comes more than ACK_DEADLINE_MS after
  the trip. 8 ms is the upper end of the trip command time in the sourced substation table.
* The run with the relay's normal priorities must have 0 late trips and 0 late
  acknowledgements. The control run (--control, all relay threads at one priority) is
  measured and reported; its late counts do not decide the result.
"""

import json
from pathlib import Path
import re
import statistics
import sys

PICKUP_DEADLINE_MS = 10
ACK_DEADLINE_MS = 8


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
    control = bool(args) and args[0] == "--control"
    if control:
        args = args[1:]
    try:
        if len(args) != 4:
            raise ValueError("usage: check_batch.py [--control] EVENTS BREAKER_LOG FAULTS ACTIVE_GUESTS")
        expected, guests = map(int, args[2:])
        if expected < 1 or guests < 2:
            raise ValueError("expected a positive fault count and at least 2 active guests on the host")
        pickup, ack = check(Path(args[0]), Path(args[1]), expected)
    except (OSError, ValueError) as error:
        print(f"FAIL: {error}", file=sys.stderr)
        return 1

    late_trips = sum(delay > PICKUP_DEADLINE_MS for delay in pickup)
    late_acks = sum(delay > ACK_DEADLINE_MS for delay in ack)
    print(f"PASS: {expected} of {expected} trips delivered and acknowledged.")
    for label, delays in (("Pickup to trip", pickup), ("Trip to acknowledgement", ack)):
        print(f"{label}: median {statistics.median(delays):g} ms, worst {max(delays)} ms. "
              f"Active test guests: 2. Active guests on the host at start: {guests}. "
              "Measured in the QEMU emulator on an x86_64 PC.")
    print(f"Trips later than {PICKUP_DEADLINE_MS} ms after pickup: {late_trips} of {expected}.")
    print(f"Acknowledgements later than {ACK_DEADLINE_MS} ms after the trip: {late_acks} of {expected}.")
    if control:
        print("Control run: measured and reported, not judged against the deadlines.")
        return 0
    if late_trips or late_acks:
        print(f"FAIL: {late_trips} late trips and {late_acks} late acknowledgements "
              "with the relay's normal priorities.", file=sys.stderr)
        return 1
    print("PASS: 0 late trips and 0 late acknowledgements with the relay's normal priorities.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
