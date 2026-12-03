#!/usr/bin/env python3
"""Verify the inventory against the source, build and guest logs."""

import argparse
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys


PIN = "6e7a603c771d6124cd3cafea7ec38b7e0f2e7aaf"
WITH_TLS = {
    "r_goose_publisher_example", "r_goose_subscriber_example", "r_sv_publisher_example",
    "r_sv_subscriber_example", "sntp_example", "tls_client_example", "tls_server_example",
}
DISABLED = dict.fromkeys(WITH_TLS, "Needs mbedTLS for Transport Layer Security (TLS).")
DISABLED.update({
    "server_example_logging": "Needs the upstream bundled SQLite source.",
    "iec61850_client_no_thread": "The upstream examples build does not include this directory.",
})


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


if __name__ == "__main__":
    from write_inventory import render

    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("table", "source", "build", "logs"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    try:
        require(args.table.read_text() == render(args.source, args.build, args.logs),
                "inventory differs from its build or run logs")
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"FAIL T4: {error}")
    print("PASS T4: inventory matches the build and run logs.")
