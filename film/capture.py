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


RATE = 12
LENGTH = 12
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
"""
READ_PAGE = """({
    status: document.querySelector('#connection')?.textContent,
    breaker: document.querySelector('#breaker strong')?.textContent,
    rows: Array.from(document.querySelectorAll('#events tbody tr'),
                     row => Array.from(row.cells, cell => cell.textContent))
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


def record(browser, read_page, session, folder, guest):
    start = time.monotonic()
    trigger = None
    frames = []
    pickup = opened = None
    try:
        for index in range(RATE * LENGTH):
            time.sleep(max(0, start + index / RATE - time.monotonic()))
            if index == RATE:
                trigger = subprocess.Popen(
                    ["qvm", "sudo", guest, "kill -s USR1 $(cat /tmp/film/relay.pid)"],
                )
            frame_time = time.monotonic() - start
            if frame_time - index / RATE > 0.45:
                raise ValueError("Browser could not hold the capture rate")
            shot = browser.call("Page.captureScreenshot", {"format": "png"}, session)
            (folder / f"{index:04d}.png").write_bytes(base64.b64decode(shot["data"]))
            page = read_page()
            if [row[2] for row in page["rows"]] == ["Pickup"] and pickup is None:
                pickup = index
            if page["breaker"] == "Open" and opened is None:
                opened = index
            frames.append(round(frame_time, 3))
        if trigger is None or trigger.wait(timeout=8):
            raise ValueError("Fault trigger did not complete")
    finally:
        if trigger is not None and trigger.poll() is None:
            trigger.kill()
            trigger.wait()
    if pickup is None or opened is None or not pickup < opened < 10 * RATE:
        raise ValueError("Opening did not capture pickup and open before 10 s")
    return frames, pickup, opened


def capture(args, folder):
    helpers = runpy.run_path(str(args.source / "tests/host/page/test_page.py"))
    url = f"http://127.0.0.1:{args.port}/"
    with helpers["Browser"](args.browser, folder / "profile") as browser:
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
        evaluate(browser, session, f"""(() => {{
            const css = document.createElement('style');
            css.textContent = {json.dumps(STYLE)};
            document.head.append(css);
        }})()""")
        assert read_page() == {"status": "Live relay log", "breaker": "Closed", "rows": []}
        frame_times, pickup, opened = record(browser, read_page, session, folder, args.guest)
        with urlopen(url + "events", timeout=5) as response:
            events = [json.loads(line) for line in response]
        rows = [[str(event["sequence"]), f'{event["time_ms"]} ms', LABELS[event["kind"]],
                 f'{event["current_a"]} A'] for event in events]
        assert [event["kind"] for event in events] == ["pickup", "trip", "breaker_open", "reset"]
        assert len({event["sequence"] for event in events}) == 1
        assert read_page()["rows"] == rows
        assert evaluate(browser, session,
                        "document.querySelector('main').getBoundingClientRect().bottom") <= BODY_HEIGHT
        browser_pid = browser.process.pid
    if browser.process.returncode is None:
        raise RuntimeError("Browser process still active")
    browser_left = [path for path in Path("/proc").glob("[0-9]*/cmdline")
                    if str(folder / "profile").encode() in process_args(path)]
    if browser_left:
        raise RuntimeError("Browser profile still in use")
    print(f"Browser closed. Process {browser_pid} exited. Profile has no running processes.")

    subprocess.run(
        ["ffmpeg", "-v", "error", "-y", "-framerate", str(RATE),
         "-i", folder / "%04d.png", "-an", "-c:v", "libx264", "-threads", "2",
         "-preset", "fast", "-crf", "0", "-pix_fmt", "yuv420p", args.output / "01-fault.mp4"],
        check=True,
    )
    receipt = {"capture_rate": RATE, "frame_times_s": frame_times,
               "pickup_observed_frame": pickup, "open_observed_frame": opened,
               "relay_port": 8080, "rows": rows}
    (args.output / "01-fault.json").write_text(json.dumps(receipt, indent=2) + "\n")
    print(f"Captured {len(frame_times)} live browser frames with the four relay rows.")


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
    parser.add_argument("guest")
    parser.add_argument("port", type=int)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="film-browser-", dir=args.output.parent) as scratch:
        capture(args, Path(scratch))
