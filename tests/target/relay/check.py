"""Check guest event and receipt logs and the live page."""

import json
from pathlib import Path
import re
import runpy
import sys
import tempfile
from urllib.request import urlopen


def check_counts(output, name, value):
    relay = (output / f"{name}-relay.log").read_text()
    breaker = (output / f"{name}-breaker.log").read_text()
    log = (output / f"{name}.jsonl").read_bytes()
    records = [json.loads(line) for line in log.splitlines()]
    assert "Relay priority: round robin 20\n" in relay, relay
    assert "Writer priority: round robin 10\n" in relay, relay
    assert "Sender priority: round robin 21\n" in relay, relay
    assert "Breaker ready: closed\n" in breaker
    receipts = [int(seq) for seq in re.findall(r"^Breaker opened: (\d+)$", breaker, re.M)]
    duplicates = re.search(r"^Breaker stopped: (\d+) open, (\d+) duplicate trip frames$", breaker, re.M)
    assert duplicates and int(duplicates[1]) == len(receipts), breaker
    if name == "quiet":
        assert not records and not receipts and int(duplicates[2]) == 0
        assert f"Quiet completed: {value} seconds, 0 planted faults\n" in relay, relay
        print(f"PASS: separate {value} second quiet run. 0 planted faults, 0 trips, 0 acknowledgements")
        return

    assert f"Planted faults: {value}\n" in relay, relay
    first = (output / "first-event.jsonl").read_bytes()
    assert first and first == log.splitlines(keepends=True)[0], first
    assert len(records) == value * 4, len(records)
    assert log.endswith(b"\n")
    assert receipts == list(range(1, value + 1)), (len(receipts), len(set(receipts)))
    assert int(duplicates[2]) >= value, duplicates[2]
    previous = 0
    for index in range(value):
        events = records[4 * index:4 * index + 4]
        assert [event["kind"] for event in events] == ["pickup", "trip", "breaker_open", "reset"], events
        for event in events:
            assert set(event) == {"sequence", "time_ms", "kind", "current_a"}, event
            assert type(event["sequence"]) is int and event["sequence"] == index + 1, event
            assert type(event["time_ms"]) is int and event["time_ms"] >= previous, event
            assert event["current_a"] == (0 if event["kind"] == "reset" else 625), event
            previous = event["time_ms"]
        assert events[1]["time_ms"] - events[0]["time_ms"] >= 5, events
    print("PASS: a device reader waited for the first pickup on the same open file after interruption")
    print(f"PASS: /dev/relay/events shows {value} distinct trips and acknowledgements for {value} planted faults")
    print(f"PASS: {duplicates[2]} repeated trip frames counted only once per fault")
    print("PASS: relay priority 20, sender priority 21 and event writer priority 10 read back")


def check_page(root, output, chrome, port):
    tools = runpy.run_path(str(root / "tests/host/page/test_page.py"))
    url = f"http://127.0.0.1:{port}/"
    with tempfile.TemporaryDirectory(dir=output) as folder:
        with tools["Browser"](chrome, Path(folder) / "chrome") as browser:
            target = browser.call("Target.createTarget", {"url": url})["targetId"]
            session = browser.call("Target.attachToTarget", {
                "targetId": target, "flatten": True,
            })["sessionId"]

            def read_page():
                result = browser.call("Runtime.evaluate", {
                    "expression": """({
                        rows: [...document.querySelectorAll('#events tbody tr')]
                            .map(row => [...row.cells].map(cell => cell.textContent)),
                        status: document.querySelector('#connection')?.innerText,
                        breaker: document.querySelector('#breaker strong')?.innerText
                    })""",
                    "returnByValue": True,
                }, session)
                return result["result"].get("value")

            def has_open(page):
                return page and page.get("status") == "Live relay log" and page.get("breaker") == "Open"

            page = tools["until"](read_page, has_open)
            labels = {"pickup": "Pickup", "trip": "Trip", "breaker_open": "Breaker open", "reset": "Reset"}
            with urlopen(url + "events", timeout=5) as response:
                lines = response.read().decode().split("\n")[:-1]
            events = [json.loads(line) for line in lines]
            wire_rows = [[str(event["sequence"]), f'{event["time_ms"]} ms', labels[event["kind"]],
                          f'{event["current_a"]} A'] for event in events]
            rows = page["rows"]
            start = wire_rows.index(rows[0])
            assert rows == wire_rows[start:start + len(rows)], rows
            assert any(
                a[0] == b[0] == c[0] and [a[2], b[2], c[2]] == ["Pickup", "Trip", "Breaker open"]
                for a, b, c in zip(rows, rows[1:], rows[2:])
            ), rows
    print("PASS: headless page shows live pickup, trip and breaker open in order")


if sys.argv[1] == "counts":
    check_counts(Path(sys.argv[2]), sys.argv[3], int(sys.argv[4]))
elif sys.argv[1] == "page":
    check_page(Path(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4]), int(sys.argv[5]))
else:
    raise SystemExit("Unknown check")
