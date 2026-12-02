"""Capture the first relay trip and read the real run records for the film."""

import argparse
import base64
import json
import os
from pathlib import Path
import re
import runpy
import select
import subprocess
import tempfile

from check import OUTPUT
import render


ROOT = Path(__file__).resolve().parents[1]
GATE = ROOT / "evidence/gate-lead-20261202-repo-qvm.md"
GATE_ORDER = ["T1", "T0", "T2", "T3", "T4", "T5", "T6", "T7", "T8"]


def require(pattern, text):
    match = re.search(pattern, text, re.M)
    if not match:
        raise ValueError(f"Recorded output did not match {pattern!r}")
    return match


def gate_state():
    receipt = GATE.read_text()
    rows = re.findall(r"^\| (T\d+) \| (.*?) \| (PASS) \|$", receipt, re.M)
    if [number for number, _, _ in rows] != GATE_ORDER:
        raise ValueError("Expected all nine passing checks in the lane receipt")
    return render.gate(rows)


def relay_records(work):
    relay = work / "relay"
    summary = (work / "relay.log").read_text()
    require(r"^PASS: headless page shows live pickup, trip and breaker open in order$", summary)
    faults, trips, opens, duplicates = map(int, require(
        r"^PASS: (\d+) planted faults, (\d+) distinct trips, (\d+) distinct open acknowledgements\n"
        r"PASS: (\d+) repeated trip frames counted only once per fault$", summary).groups())
    if faults != trips or faults != opens or duplicates < faults:
        raise ValueError("Relay counts do not match")
    lines = (relay / "faults.jsonl").read_bytes().splitlines(keepends=True)[:3]
    events = [json.loads(line) for line in lines]
    if ([event["kind"] for event in events] != ["pickup", "trip", "breaker_open"]
            or len({event["sequence"] for event in events}) != 1):
        raise ValueError("Expected three events for the first relay fault")
    elapsed = events[2]["time_ms"] - events[0]["time_ms"]
    if not 0 < elapsed < 100:
        raise ValueError("Expected the first fault to open the breaker within milliseconds")
    return lines, elapsed, render.repeats(faults, opens, duplicates)


def evaluate(browser, session, expression):
    result = browser.call("Runtime.evaluate", {
        "expression": expression, "returnByValue": True,
    }, session)
    if "exceptionDetails" in result:
        raise RuntimeError(result["exceptionDetails"])
    return result["result"].get("value")


def page_states(work, scratch, lines, elapsed):
    tools = runpy.run_path(str(ROOT / "tests/host/page/test_page.py"))
    events = scratch / "events.jsonl"
    events.touch()
    command = [work / "build/relay-page", "0", ROOT / "demo/page", events, scratch]
    with subprocess.Popen(command, stdout=subprocess.PIPE, text=True) as server:
        try:
            if not select.select([server.stdout], [], [], 10)[0]:
                raise TimeoutError("Status page did not start")
            start = server.stdout.readline() + server.stdout.readline()
            port = require(r"^Page port: (\d+)$", start)[1]
            return read_page_states(tools, f"http://127.0.0.1:{port}/", scratch, events, lines, elapsed)
        finally:
            server.terminate()
            server.wait(timeout=10)


def read_page_states(tools, url, scratch, events, lines, elapsed):
    images = []
    with tools["Browser"](os.environ["CHROME"], scratch / "profile") as browser:
        target = browser.call("Target.createTarget", {"url": url})["targetId"]
        session = browser.call("Target.attachToTarget", {
            "targetId": target, "flatten": True,
        })["sessionId"]
        browser.call("Emulation.setDeviceMetricsOverride", {
            "width": 1920, "height": 805, "deviceScaleFactor": 1, "mobile": False,
        }, session)
        tools["until"](lambda: evaluate(browser, session, "typeof render"), lambda x: x == "function")
        evaluate(browser, session, """(() => {
            const css = document.createElement('style');
            css.textContent = `
                html { scrollbar-width: none; }
                main { max-width: none; padding: 46px 96px; }
                h1 { font-size: 72px; }
                header p, #event-count { font-size: 29px; }
                header p { font-size: 0; margin: 12px 0 30px; }
                header p::after { content: 'Relay events from the run'; font-size: 35px; }
                .equipment { gap: 20px; }
                .equipment > div, .panel { padding: 22px 30px; }
                .equipment span { font-size: 30px; }
                .equipment strong { font-size: 45px; }
                h2 { font-size: 35px; margin: 0 0 12px; }
                th, td { font-size: 34px; padding: 9px 14px; }
                .panel:has(#accepted) { display: none; }
            `;
            document.head.append(css);
            document.querySelector('#source strong').textContent = 'Fault current';
        })()""")
        for index, (breaker, line) in enumerate(
                (("Closed", "Pickup"), ("Closed", "Trip sent"), ("Open", "Isolated")), 1):
            events.write_bytes(b"".join(lines[:index]))
            expected = [index, breaker, line]
            tools["until"](lambda: evaluate(browser, session, """[
                document.querySelectorAll('#events tbody tr').length,
                document.querySelector('#breaker strong').textContent,
                document.querySelector('#line strong').textContent
            ]"""), lambda value: value == expected)
            screenshot = browser.call("Page.captureScreenshot", {"format": "png"}, session)
            path = scratch / f"page-{index}.png"
            path.write_bytes(base64.b64decode(screenshot["data"]))
            images.append(render.fault(path, elapsed if index == len(lines) else None))
    return images


def client_states(work):
    receipt = (work / "client.log").read_text()
    require(r"^PASS: .* client read the guest measurement and received its report$", receipt)
    value = require(r"^read float value: (-?\d+\.\d+)$", receipt)[1]
    report = require(r"^received report for (\S+)$", receipt)[1]
    details = re.findall(r"^\s+([\w.]+: [01]) \(included for reason \d+\)$", receipt, re.M)
    if len(details) != 3:
        raise ValueError("Expected three report values")
    return [render.client(value), render.client(value, report, details)]


def settings_states(work):
    accepted = (work / "settings/accepted.conf").read_text().strip()
    before = (work / "settings-before.conf").read_text().strip()
    candidate = (work / "settings-reject.log").read_text().strip()
    good = (work / "settings-accept.log").read_text().strip()
    result = (work / "settings/result.txt").read_text()
    require(r"^pickup_a = 11000$", candidate)
    require(r"^Rejected\nRELAY_ERR_PICKUP\n$", result)
    if good != before or before != accepted or candidate == accepted:
        raise ValueError("Accepted settings changed during rejection")
    return [
        render.settings("Trip if current is over 600 A for 100 ms", good, before),
        render.settings("Trip over 11000 A after 100 ms with hysteresis of 20 A",
                        candidate, accepted, result.splitlines()[1]),
    ]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("work", type=Path)
    args = parser.parse_args()
    lines, elapsed, repeats = relay_records(args.work)
    with tempfile.TemporaryDirectory() as directory:
        scratch = Path(directory)
        states = {
            "01-fault": page_states(args.work, scratch, lines, elapsed),
            "02-repeats": [repeats],
            "03-client": client_states(args.work),
            "04-settings": settings_states(args.work),
            "05-gate": [gate_state()],
        }
        render.write_clips(states, scratch, OUTPUT)


if __name__ == "__main__":
    main()
