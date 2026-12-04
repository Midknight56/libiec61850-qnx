"""Record the status page while its relay and breaker run."""

import argparse
import base64
import json
from pathlib import Path
import runpy
import subprocess
import tempfile
import time
from urllib.request import urlopen

from check import BROWSER_CLIPS, CLIPS, RATE, fault_rows

WIDTH = 1920
BODY_HEIGHT = 956
STYLE = """
    main { max-width: none; padding: 32px 96px; }
    h1 { font-size: 72px; }
    header p { font-size: 35px; margin: 12px 0 24px; }
    #event-count { font-size: 29px; }
    .equipment { gap: 20px; }
    .equipment > div, .panel { padding: 14px 30px; }
    .equipment span { font-size: 30px; }
    .equipment strong { font-size: 45px; }
    h2 { font-size: 31px; margin: 0 0 12px; }
    th, td { font-size: 30px; padding: 5px 14px; }
    #fault-empty { font-size: 30px; }
    #settings-panel pre, #settings-panel .label { font-size: 24px; }
    header { margin-bottom: 24px; }
    .diagram { margin-bottom: 24px; }
    .diagram > div:not(.wire) { padding: 22px 30px; }
    .diagram span { font-size: 28px; margin-bottom: 8px; }
    .diagram strong { font-size: 33px; white-space: nowrap; }
    .diagram > .wire { flex-basis: 100px; height: 12px; }
"""
SUMMARY = """
    #relay-events, #settings-panel { display: none; }
    #faults th, #faults td { font-size: 38px; padding: 14px 24px; }
    #faults-heading { font-size: 36px; }
    #breaker-counts > div { padding: 10px 30px; }
    #breaker-counts strong { font-size: 52px; }
"""
REPEATS = """
    #faults th:nth-child(n+3), #faults td:nth-child(n+3) { display: none; }
"""
READ_PAGE = """({
    status: document.querySelector('#connection')?.textContent ?? "",
    breaker: document.querySelector('#breaker strong')?.textContent,
    rows: Array.from(document.querySelectorAll('#events tbody tr'),
                     row => Array.from(row.cells, cell => cell.textContent)),
    faults: Array.from(document.querySelectorAll('#faults tbody tr'),
                       row => Array.from(row.cells, cell => cell.textContent)),
    totals: Array.from(document.querySelectorAll('#breaker-counts:not([hidden]) strong'),
                       cell => cell.textContent)
})"""
LABELS = {"pickup": "Pickup", "trip": "Trip", "breaker_open": "Breaker open",
          "reset": "Reset"}


def evaluate(browser, session, expression):
    result = browser.call("Runtime.evaluate", {
        "expression": expression, "returnByValue": True,
    }, session)
    if "exceptionDetails" in result:
        raise ValueError("Could not read the live page")
    return result["result"].get("value")


def wait_for_first_fault(read_page, trigger):
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        if trigger.poll() not in (None, 0):
            raise ValueError("Fault trigger did not complete")
        if read_page()["faults"]:
            return
        time.sleep(0.1)
    raise ValueError("The live page did not receive a fault before recording")


def record(browser, read_page, session, folder, stem):
    command = ["bash", "film/record.sh", "trigger", stem]
    trigger = None
    frames = []
    observed = {"pickup": None, "open": None, "totals": None, "faults": {}}
    try:
        if stem == "02-timing":
            trigger = subprocess.Popen(command)
            wait_for_first_fault(read_page, trigger)
        start = time.monotonic()
        for index in range(RATE * CLIPS[stem][0]):
            time.sleep(max(0, start + index / RATE - time.monotonic()))
            if index == RATE and trigger is None:
                trigger = subprocess.Popen(command)
            frame_time = time.monotonic() - start
            if frame_time - index / RATE > 0.45:
                raise ValueError("Browser could not hold the capture rate")
            shot = browser.call("Page.captureScreenshot", {"format": "png"}, session)
            (folder / f"{index:04d}.png").write_bytes(base64.b64decode(shot["data"]))
            page = read_page()
            if page["status"] != "Live relay log":
                raise ValueError(f"Frame {index} lost the live relay log")
            if [row[2] for row in page["rows"]] == ["Pickup"] and observed["pickup"] is None:
                observed["pickup"] = index
            if page["breaker"] == "Open" and observed["open"] is None:
                observed["open"] = index
            if page["totals"] and observed["totals"] is None:
                observed["totals"] = index
            for sequence, latest, *_ in page["faults"]:
                if latest == "Breaker open":
                    observed["faults"].setdefault(sequence, index)
            frames.append(round(frame_time, 3))
        if trigger is None or trigger.wait(timeout=8):
            raise ValueError("Fault trigger did not complete")
    finally:
        if trigger is not None and trigger.poll() is None:
            trigger.kill()
            trigger.wait()
    return frames, observed


def capture(args, folder, profile):
    helpers = runpy.run_path(str(args.source / "tests/host/page/test_page.py"))
    url = f"http://127.0.0.1:{args.port}/"
    with helpers["Browser"](args.browser, profile) as browser:
        target = browser.call("Target.createTarget", {"url": "about:blank"})["targetId"]
        session = browser.call("Target.attachToTarget", {
            "targetId": target, "flatten": True,
        })["sessionId"]
        browser.call("Emulation.setDeviceMetricsOverride", {
            "width": WIDTH, "height": BODY_HEIGHT, "deviceScaleFactor": 1, "mobile": False,
        }, session)
        browser.call("Page.navigate", {"url": url}, session)

        def read_page():
            return evaluate(browser, session, READ_PAGE)

        helpers["until"](read_page, lambda page: page["status"] == "Live relay log")
        assert evaluate(browser, session, "location.origin") == url.rstrip("/")
        assert evaluate(browser, session,
                        "document.querySelector('#source strong').innerText") == "Current generator"
        style = STYLE
        if args.stem == "01-fault":
            style += "section[aria-labelledby=faults-heading] { display: none; }"
        else:
            style += SUMMARY
        if args.stem == "02-repeats":
            style += REPEATS
        evaluate(browser, session, f"""(() => {{
            const css = document.createElement('style');
            css.textContent = {json.dumps(style)};
            document.head.append(css);
        }})()""")
        assert read_page() == {"status": "Live relay log", "breaker": "Closed", "rows": [],
                               "faults": [], "totals": []}
        frame_times, observed = record(browser, read_page, session, folder, args.stem)
        with urlopen(url + "events", timeout=5) as response:
            event_log = response.read()
        (args.output / f"{args.stem}-events.jsonl").write_bytes(event_log)
        events = [json.loads(line) for line in event_log.splitlines()]
        page = read_page()
        expected_rows = [[str(event["sequence"]), f'{event["time_ms"]} ms', LABELS[event["kind"]],
                          f'{event["current_a"]} A'] for event in events]
        assert page["rows"] == expected_rows
        assert page["faults"] == fault_rows(events, 1 if args.stem == "01-fault" else 3)
        breaker_log = None
        if args.stem == "02-repeats":
            with urlopen(url + "breaker-log", timeout=5) as response:
                breaker_log = response.read().decode()
            assert breaker_log == (args.output / "breaker-repeats.log").read_text()
        assert evaluate(browser, session,
                        "document.querySelector('main').getBoundingClientRect().bottom") <= BODY_HEIGHT
        browser_pid = browser.process.pid
    if browser.process.returncode is None:
        raise RuntimeError("Browser process still active")
    browser_left = [path for path in Path("/proc").glob("[0-9]*/cmdline")
                    if str(profile).encode() in process_args(path)]
    if browser_left:
        raise RuntimeError("Browser profile still in use")
    print(f"Browser closed. Process {browser_pid} exited. Profile has no running processes.")

    receipt = {"capture_rate": RATE, "frame_times_s": frame_times,
               "observed": observed, "relay_port": 8080, "events": events,
               "breaker_log": breaker_log, "page": page}
    (args.output / f"{args.stem}.json").write_text(json.dumps(receipt, indent=2) + "\n")
    print(f"Captured {len(frame_times)} live browser frames for {args.stem}.")


def process_args(path):
    try:
        return path.read_bytes()
    except (FileNotFoundError, ProcessLookupError, PermissionError):
        return b""


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("browser", type=Path)
    parser.add_argument("port", type=int)
    parser.add_argument("stem", choices=BROWSER_CLIPS)
    args = parser.parse_args()
    frames = args.output / f"{args.stem}-frames"
    frames.mkdir()
    with tempfile.TemporaryDirectory(prefix="film-browser-", dir=args.output.parent) as scratch:
        capture(args, frames, Path(scratch) / "profile")
