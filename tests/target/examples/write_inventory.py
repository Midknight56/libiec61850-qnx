#!/usr/bin/env python3
"""Write the example table from the build and the observed results."""

from pathlib import Path
import sys

from test_inventory import (
    DATA, DISABLED, HEADER, RAW, RULE, built_examples, check_data_exchange,
    check_raw_exchange, observed_launches, source_examples,
)


def verified(status, check, logs):
    if status != "0":
        return False
    try:
        check(logs)
    except (OSError, ValueError) as error:
        print(f"T4: {error}", file=sys.stderr)
        return False
    return True


def write(table, source, build, logs, data_status, raw_status):
    built = built_examples(build)
    launched = observed_launches(logs)
    exchanges = {}
    if verified(data_status, check_data_exchange, logs):
        exchanges.update(DATA)
    if verified(raw_status, check_raw_exchange, logs):
        exchanges.update(RAW)
    lines = [HEADER, RULE]
    for target, directory in sorted(source_examples(source).items(), key=lambda row: row[1]):
        status = "Built" if target in built else "Skipped"
        launch = exchange = "Not run"
        scope = DISABLED.get(target, "Build only. Outside the scripted exchanges.")
        if target in DATA or target in RAW:
            launch = (DATA | RAW)[target] if target in launched else "Unverified"
            exchange = "PASS" if target in exchanges else "Unverified"
            scope = ("Data read and report." if target in DATA
                     else "Tagged raw Ethernet frames and decoded values.")
        if target == "iec61850_client_example1":
            scope = "Data read and report from the Linux build."
        lines.append(f"| {directory} | {target} | {status} | {launch} | {exchange} | {scope} |")
    table.write_text("\n".join(lines) + "\n")


if __name__ == "__main__":
    write(*(Path(arg) for arg in sys.argv[1:5]), *sys.argv[5:])
