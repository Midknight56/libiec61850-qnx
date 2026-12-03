#!/usr/bin/env python3
"""Check the exact outputs used to count guest examples."""

import argparse
import re
import sys
from pathlib import Path

REPORT = r"received report for simpleIOGenericIO/LLN0\.RP\.EventsRCB"
MMS = "mms_utility"
DOMAINS = {
    "server_example_61400_25": "WINDWTG",
    "server_example_access_control": "simpleIOGenericIO",
    "server_example_config_file": "simpleIOGenericIO",
    "server_example_deadband": "IED1LD1",
    "server_example_dynamic": "testmodelSENSORS",
    "server_example_files": "simpleIOGenericIO",
    "server_example_service_tracking": "simpleIOGenericIO",
    "server_example_sg": "DEMOPROT",
    "server_example_simple": "SampleIEDDevice1",
    "server_example_substitution": "IED1LD1",
    "server_example_threadless": "simpleIOGenericIO",
    "server_example_write_handler": "ied1Inverter",
}
CASES = {
    **{server: (server, MMS) for server in DOMAINS},
    "basic": ("server_example_basic_io", "iec61850_client_example1"),
    "directory": ("server_example_basic_io", "iec61850_client_example2"),
    "dataset": ("server_example_basic_io", "iec61850_client_example4"),
    "reporting": ("server_example_basic_io", "iec61850_client_example_reporting"),
    "reporting-async": ("server_example_basic_io", "iec61850_client_example_rcbAsync"),
    "async": ("server_example_basic_io", "iec61850_client_async"),
    "control": ("server_example_control", "client_example_control"),
    "file": ("server_example_control", "file-tool"),
    "file-async": ("server_example_control", "iec61850_client_file_async"),
    "journal": ("server_example_logging", MMS),
    "array-model": ("server_example_ca", MMS),
    "goose": ("goose_publisher_example", "goose_subscriber_example"),
    "goose-observer": ("goose_publisher_example", "goose_observer"),
    "goose-control": ("server_example_goose", "iec61850_client_example_ClientGooseControl"),
    "goose-control-async": ("server_example_goose", "iec61850_client_example_ClientGooseControlAsync"),
    "sampled-values": ("sv_publisher_example", "sv_subscriber_example"),
}
PATTERNS = {
    **{case: (r"^MMS connected\.$", rf"^{domain}$") for case, domain in DOMAINS.items()},
    "basic": (r"^read float value: -?\d+\.\d+$", rf"^{REPORT}01$"),
    "directory": (r"^LD: simpleIOGenericIO$", r"^ +LN: GGIO1$"),
    "dataset": (r"^  GGIO1\.AnIn1\.mag\.f: -?\d+\.\d+$",),
    "reporting": (rf"^{REPORT}(?:01)? with rptId Events1$",
                  r"^  \S+ \(included for reason [1-9]\d*\): (?!no value$)\S.*$"),
    "reporting-async": (r"^RptID = Events1$", r"^Success triggering a GI report$",
                        r"^simpleIOGenericIO/GGIO1\.AnIn2\.mag\.f: -?\d+\.\d+$"),
    "async": (r"^LD: simpleIOGenericIO variables:$", r"^control: ID: \d+ type: \d+ err: 0 success: 1$"),
    "control": tuple(
        rf"^simpleIOGenericIO/GGIO1\.SPCSO{i} operated successfully$" for i in (1, 2, 3, 4, 9)
    ) + (r"^Received CommandTermination\+\.$",),
    "file": (r"^received 26 bytes$",),
    "file-async": (r"^Received 26 bytes$", r"^File transfer complete \(err:0\)$"),
    "journal": (r"^EntryID: \S", r"^   variable-tag: .*SPCSO1\$stVal\n   variable-value: 123$"),
    "array-model": (r"^Read SUCCESS$", r"^\{.+\}$"),
    "goose-observer": (r"^  appId: 1000$", r"^  goCbRef: simpleIOGenericIO/LLN0\$GO\$gcbAnalogValues$",
                       r"^  AllData: \{1234,19840101000000\.000Z,5678\}$"),
    "goose-control": (r"^GoEna Value: 1$", r"^GoID Value: events$", r"^GoEna Value: 0$"),
    "goose-control-async": (r"^GoEna Value : +1$", r"^GoEna Value : +0$",
                           r"^GoDatset Value: simpleIOGenericIO/LLN0\$Events3$"),
}
ERROR = re.compile(r"failed|not found|service error|err(?:or)?[=:]\s*[1-9]\d*|^Error ", re.I | re.M)
EXPECTED_NOTICE = {
    "goose-observer": "  vlanTag: NOT found",
    "goose-control-async": "Error triggering a report (code: 26)",
}
SAMPLE = re.compile(
    r"^  svID=\(svpub([12])\)\n  smpCnt: (\d+)\n  confRev: 1\n"
    r"   DATA\[0\]: (\d+\.\d+)\n   DATA\[1\]: (\d+\.\d+)$", re.M
)


def check_output(case, log):
    output = log.read_text()
    lines = output.splitlines()
    notice = EXPECTED_NOTICE.get(case)
    if any(ERROR.search(line) for line in lines if line != notice):
        raise ValueError(f"{case}: program reported an error")
    if case == "goose":
        frames = output.split("GOOSE event:\n")[1:]
        if len(frames) != 4:
            raise ValueError("goose: expected four frames")
        for i, frame in enumerate(frames):
            validity = "valid" if i < 3 else "INVALID"
            for line in (f"  stNum: 1 sqNum: {i}", f"  message is {validity}",
                         "  allData: {1234,19840101000000.000Z,5678}"):
                if line not in frame.splitlines():
                    raise ValueError(f"goose: frame {i} lacks {line.strip()}")
    elif case == "sampled-values":
        for stream, counter, first, second in SAMPLE.findall(output):
            index = int(counter) - 1
            factor = int(stream)
            if (0 <= index < 100 and
                    abs(float(first) - factor * (1234.5678 + 1.1 * index)) < 0.02 and
                    abs(float(second) - factor * (0.12345 + 0.1 * index)) < 0.001):
                break
        else:
            raise ValueError("sampled-values: missing a complete sample with the expected values")
    else:
        for pattern in PATTERNS[case]:
            if not re.search(pattern, output, re.M):
                raise ValueError(f"{case}: missing expected output {pattern}")
        if case == "file":
            if log.with_name("received.txt").read_bytes() != b"file service sample value\n":
                raise ValueError("file: received contents differ")


def verified_cases(logs):
    for case in CASES:
        folder = logs / case
        if (folder / "complete").is_file():
            check_output(case, folder / "client.log")
            yield case


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("case", choices=CASES)
    parser.add_argument("log", type=Path)
    args = parser.parse_args()
    try:
        check_output(args.case, args.log)
    except (OSError, ValueError) as error:
        sys.exit(f"FAIL: {error}")
    print(f"PASS: {args.case}")
