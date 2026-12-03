#!/usr/bin/env python3
"""Write the inventory from the pinned source, build graph and guest logs."""

import argparse
from pathlib import Path
import subprocess
import sys

from run_checks import CASES, verified_cases
from test_inventory import DISABLED, built_examples, require, source_examples

HEADER = "| Example directory | Target | Build | Run on QNX | Evidence or reason |"
RULE = "| --- | --- | --- | --- | --- |"
LIMITS = {
    "iec61850_client_example5": "The password client has no success output and stays open.",
    "server_example_password_auth": "Needs a client that can read a value with a password.",
    "iec61850_client_example_array": "The client does not print the returned array.",
    "iec61850_client_example_log": "The client expects TestIEDGenericIO. The log server exposes simpleIOGenericIO.",
    "iec61850_sv_client_example": "The client expects Volt. The sample server exposes MSVCB01.",
    "sv_9_2_LE_example": "Needs a client that enables its MSVCB01 sample stream.",
}


def render(source, build, logs):
    built = built_examples(build)
    targets = source_examples(source)
    require(built == {target: directory for target, directory in targets.items()
                      if target not in DISABLED}, "expected the default example build")
    cases = list(verified_cases(logs))
    lines = [HEADER, RULE]
    count = 0
    for target, directory in sorted(targets.items(), key=lambda row: row[1]):
        proof = [case for case in cases if target in CASES[case]]
        build_status = "Built" if target in built else "Skipped"
        result = "Pending"
        detail = "Guest run pending."
        if proof:
            result, detail = "PASS", ", ".join(f"`{case}`" for case in proof)
            count += target in built
            if target not in built:
                build_status = "Separate build"
        elif target in DISABLED:
            result, detail = "Outside default build", DISABLED[target]
        elif target in LIMITS:
            result, detail = "No check", LIMITS[target]
        else:
            attempted = [case for case in CASES if target in CASES[case] and (logs / case).is_dir()]
            if attempted:
                result, detail = "Unverified", ", ".join(f"`{case}`" for case in attempted)
        lines.append(f"| {directory} | {target} | {build_status} | {result} | {detail} |")
    lines.extend(("", f"{count} of {len(built)} built examples run and verified on QNX."))
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("table", "source", "build", "logs"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    try:
        table = render(args.source, args.build, args.logs)
        args.table.write_text(table)
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"FAIL T4: {error}")
    print(table.splitlines()[-1])
