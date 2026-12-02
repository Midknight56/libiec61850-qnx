#!/usr/bin/env python3
"""Check the T4 inventory against the pinned source, build and run logs."""

import argparse
from collections import Counter
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys


PIN = "6e7a603c771d6124cd3cafea7ec38b7e0f2e7aaf"
HEADER = "| Example directory | Target | Build | Launch | Exchange | Dependency or scope |"
RULE = "| --- | --- | --- | --- | --- | --- |"
WITH_TLS = {
    "r_goose_publisher_example", "r_goose_subscriber_example", "r_sv_publisher_example",
    "r_sv_subscriber_example", "sntp_example", "tls_client_example", "tls_server_example",
}
DISABLED = dict.fromkeys(WITH_TLS, "Needs mbedTLS for Transport Layer Security (TLS).")
DISABLED.update({
    "server_example_logging": "Needs the upstream bundled SQLite source.",
    "iec61850_client_no_thread": "The upstream examples build does not include this directory.",
})
DATA = {"server_example_basic_io": "PASS (QNX)", "iec61850_client_example1": "PASS (Linux)"}
RAW = dict.fromkeys(("goose_publisher_example", "goose_subscriber_example"), "PASS (QNX)")
TLS_EXCHANGE = {"tls_client_example", "tls_server_example"}
TLS_LAUNCH = dict.fromkeys(TLS_EXCHANGE | {"server_example_logging"}, "PASS (QNX)")
LAUNCH_OUTPUT = {
    "server_example_basic_io": ("server-ready.log", r"^Server listening on port 8080$"),
    "iec61850_client_example1": ("client.log", r"^Connecting to 127\.0\.0\.1:[0-9]+$"),
    "goose_publisher_example": ("raw/publisher.log", r"^Using interface [A-Za-z0-9_]+$"),
    "goose_subscriber_example": ("raw/ethernet.log", r"^Set interface id: [A-Za-z0-9_]+$"),
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def source_examples(source):
    definitions = subprocess.check_output(
        ["git", "-C", source, "grep", "-iE", r"^[[:space:]]*add_executable[[:space:]]*\(",
         PIN, "--", "examples/*/CMakeLists.txt"],
        text=True,
    )
    entries = {}
    for line in definitions.splitlines():
        _, path, command = line.split(":", 2)
        name = re.search(r"\(\s*([\w-]+)", command)
        require(name, f"Cannot read executable name in {path}")
        target = name[1]
        directory = PurePosixPath(path).parent.name
        require(target not in entries or entries[target] == directory,
                f"Duplicate target {target} in source")
        entries[target] = directory
    return entries


def built_examples(build):
    graph = subprocess.check_output(["ninja", "-C", build, "-t", "targets", "all"], text=True)
    entries = {}
    for line in graph.splitlines():
        path, _, rule = line.partition(": ")
        if not path.startswith("examples/") or not rule.startswith("C_EXECUTABLE_LINKER"):
            continue
        artifact = Path(path)
        require((build / artifact).is_file() and (build / artifact).stat().st_size > 0,
                f"Missing built artifact {artifact}")
        require(artifact.name not in entries, f"Duplicate target {artifact.name} in build")
        entries[artifact.name] = artifact.parent.name
    return entries


def read_table(table):
    require(table.is_file(), f"missing inventory table: {table.name}")
    lines = table.read_text().splitlines()
    require(lines[:2] == [HEADER, RULE], "unexpected inventory columns")
    rows = {}
    for line in lines[2:]:
        cells = [cell.strip() for cell in line.strip().split("|")]
        require(len(cells) == 8 and not cells[0] and not cells[-1], f"invalid row: {line}")
        directory, target, build, launch, exchange, reason = cells[1:-1]
        require(target not in rows, f"duplicate row for {target}")
        rows[target] = (directory, build, launch, exchange, reason)
    return rows


def observed_launches(logs):
    found = set()
    for target, (filename, pattern) in LAUNCH_OUTPUT.items():
        path = logs / filename
        if path.is_file() and re.search(pattern, path.read_text(), re.MULTILINE):
            found.add(target)
    return found


def check_data_exchange(logs):
    client = (logs / "client.log").read_text()
    for pattern in (r"^Connected$", r"^read float value: -?[0-9]+\.[0-9]+$",
                    r"^received report for simpleIOGenericIO/LLN0\.RP\.EventsRCB01$"):
        require(re.search(pattern, client, re.MULTILINE), f"missing client output: {pattern}")
    require(not re.search(r"failed|error triggering", client, re.IGNORECASE), "client reported an error")


def check_raw_exchange(logs):
    raw = (logs / "raw.log").read_text().splitlines()
    require(any(re.fullmatch(r"PASS: tagged messages from (?:[\da-fA-F]{2}:){5}[\da-fA-F]{2} "
                             r"for simpleIOGenericIO/LLN0\$GO\$gcbAnalogValues", line)
                for line in raw), "missing tagged message proof")
    require("PASS: subscriber accepted sequences 0 to 2 with 1234 and 5678 and rejected sequence 3 "
            "with an extra value" in raw, "missing subscriber receipt proof")


def verify(table, source, build, logs, tls=False):
    rows = read_table(table)
    expected = source_examples(source)
    built = built_examples(build)
    skipped = {"iec61850_client_no_thread"} if tls else DISABLED.keys()
    launches = DATA | RAW | (TLS_LAUNCH if tls else {})
    exchanges = LAUNCH_OUTPUT.keys() | (TLS_EXCHANGE if tls else set())
    require(set(rows) == set(expected),
            f"missing rows {sorted(expected.keys() - rows.keys())}; "
            f"extra rows {sorted(rows.keys() - expected.keys())}")
    require(built == {target: directory for target, directory in expected.items()
                      if target not in skipped}, "configured build differs from the selected example set")
    for target, (directory, status, launch, exchange, reason) in rows.items():
        require(directory == expected[target], f"{target}: wrong source directory")
        require(status == ("Built" if target in built else "Skipped"), f"{target}: wrong build result")
        runtime = launches.get(target, "Not run")
        require(launch == runtime, f"{target}: wrong launch result")
        require(exchange == ("PASS" if target in exchanges else "Not run"),
                f"{target}: wrong exchange result")
        if target in skipped:
            require(reason == DISABLED[target], f"{target}: missing or wrong dependency")

    if tls:
        subprocess.run([sys.executable, Path(__file__).resolve().parents[1] / "tls" / "verify.py",
                        logs], check=True)
    else:
        missing_launches = LAUNCH_OUTPUT.keys() - observed_launches(logs)
        require(not missing_launches, f"missing launch proof for {sorted(missing_launches)}")
        check_data_exchange(logs)
        check_raw_exchange(logs)
    counts = Counter(row[1] for row in rows.values())
    print(f"PASS T4: {len(rows)} examples, {counts['Built']} built, {counts['Skipped']} skipped.")
    if tls:
        print("PASS T4: 3 added launches and 2 added exchange rows verified.")
    else:
        print("PASS T4: 4 launches and 4 example rows with verified exchanges.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tls", action="store_true", help="check the expanded build and TLS run logs")
    for argument in ("table", "source", "build", "logs"):
        parser.add_argument(argument, type=Path)
    args = parser.parse_args()
    try:
        verify(args.table, args.source, args.build, args.logs, tls=args.tls)
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"FAIL T4: {error}")
