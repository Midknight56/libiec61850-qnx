"""Check the relay event log for each load and restart phase."""

import json
import sys
from pathlib import Path


def receipt(path):
    events = [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]
    for event in events:
        if (
            not isinstance(event, dict)
            or type(event.get("sequence")) is not int
            or not 0 <= event["sequence"] <= 0xFFFFFFFF
            or type(event.get("time_ms")) is not int
            or event["time_ms"] < 0
            or not isinstance(event.get("kind"), str)
        ):
            raise ValueError("invalid relay event")

    trips = {event["sequence"] for event in events if event["kind"] == "trip"}
    if len(trips) != 1 or 0 in trips:
        raise ValueError(f"expected one independent trip, found {len(trips)}")
    sequence = trips.pop()
    matching = [event for event in events if event["sequence"] == sequence]
    for kind, label in (
        ("pickup", "pickup"),
        ("trip", "trip"),
        ("breaker_open", "breaker acknowledgement"),
    ):
        if not any(event["kind"] == kind for event in matching):
            raise ValueError(f"missing {label} for sequence {sequence}")

    pickup, trip, ack = (
        next((index, event["time_ms"]) for index, event in enumerate(matching)
             if event["kind"] == kind)
        for kind in ("pickup", "trip", "breaker_open")
    )
    if not pickup[0] < trip[0] < ack[0] or not pickup[1] <= trip[1] <= ack[1]:
        raise ValueError(f"events out of order for sequence {sequence}")
    return sequence, trip[1] - pickup[1], ack[1] - trip[1]


def main(paths):
    phases = ("CPU load", "Page traffic", "After relay restart")
    active_guests = []
    if len(paths) == 7 and paths[0] == "--active-guests":
        active_guests, paths = paths[1:4], paths[4:]
        if any(not value.isascii() or not value.isdecimal() or int(value) < 2 for value in active_guests):
            print("Expected at least 2 active guests on the host for each phase", file=sys.stderr)
            return 2
    if len(paths) != len(phases):
        print("Usage: check_receipts.py [--active-guests CPU PAGE RESTART] CPU_LOG PAGE_LOG RESTART_LOG",
              file=sys.stderr)
        return 2
    reports = []
    cpu_sequence = None
    for index, (phase, path) in enumerate(zip(phases, paths)):
        try:
            sequence, pickup_to_trip, trip_to_ack = receipt(Path(path))
            if phase == "CPU load":
                cpu_sequence = sequence
            elif phase == "Page traffic" and sequence == cpu_sequence:
                raise ValueError(f"sequence {sequence} reused before restart")
        except (OSError, ValueError) as error:
            print(f"{phase}: {error}", file=sys.stderr)
            return 1
        report = (
            f"{phase}: 1 distinct trip, {pickup_to_trip} ms pickup to trip, "
            f"{trip_to_ack} ms trip to breaker acknowledgement"
        )
        if active_guests:
            report += (f". Active test guests: 2. Active guests on the host at start: {active_guests[index]}. "
                       "Measured in the QEMU emulator on an x86_64 PC.")
        reports.append(report)
    print("\n".join(reports))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
