"""T8 checks against the visible page and the real core checker."""

import argparse
import json
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile
import time
from urllib.request import urlopen


GOOD = b"pickup_a = 600\ndelay_ms = 100\ncurve = definite_time\nhysteresis_a = 20\n"
REJECTED = [
    (GOOD.replace(b"600", b"11000").replace(b"100\n", b"60001\n"),
     {"RELAY_ERR_PICKUP", "RELAY_ERR_DELAY"}),
    (GOOD.replace(b"hysteresis_a = 20\n", b""), {"RELAY_ERR_MISSING"}),
    (b"here are your settings:\n" + GOOD, {"RELAY_ERR_FORMAT"}),
]


def run_helper(root, work, state, output):
    candidate = state.parent / "model-output"
    candidate.write_bytes(output)
    return subprocess.run(
        [sys.executable, root / "demo/ai/settings.py", "--checker", work / "relay-check",
         "--state", state, "--model-output", candidate],
        capture_output=True, text=True, timeout=10,
    )


def test_settings(root, work, scratch):
    state = scratch / "settings"
    accepted = state / "accepted.conf"
    report = state / "result.txt"
    result = run_helper(root, work, state, REJECTED[0][0])
    assert result.returncode == 1, result.stderr
    assert not accepted.exists()
    result = run_helper(root, work, state, GOOD)
    assert result.returncode == 0, result.stderr
    assert accepted.read_bytes() == GOOD
    assert report.read_text().strip() == "Accepted"
    for output, errors in REJECTED:
        result = run_helper(root, work, state, output)
        assert result.returncode == 1, (result.returncode, result.stderr)
        assert set(result.stderr.splitlines()) == errors, result.stderr
        assert errors <= set(report.read_text().splitlines()), report.read_text()
        assert accepted.read_bytes() == GOOD
    print("PASS: accepted settings and three checker rejections preserve the last accepted file")


class Browser:
    def __init__(self, chrome, profile):
        browser_in, self.send = os.pipe()
        self.read, browser_out = os.pipe()
        self.process = subprocess.Popen(
            ["bash", "-c", 'exec 3<&"$1" 4>&"$2"; shift 2; exec "$@"',
             "chrome", str(browser_in), str(browser_out), chrome,
             "--headless", "--remote-debugging-pipe", "--disable-gpu",
             f"--user-data-dir={profile}"],
            pass_fds=(browser_in, browser_out), stderr=subprocess.DEVNULL,
        )
        os.close(browser_in)
        os.close(browser_out)
        self.buffer = bytearray()
        self.request = 0

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        os.close(self.send)
        os.close(self.read)
        self.process.terminate()
        self.process.wait(timeout=10)

    def call(self, method, params=None, session=None):
        self.request += 1
        message = {"id": self.request, "method": method, "params": params or {}}
        if session is not None:
            message["sessionId"] = session
        os.write(self.send, json.dumps(message).encode() + b"\0")
        while True:
            while b"\0" not in self.buffer:
                if not select.select([self.read], [], [], 5)[0]:
                    raise TimeoutError(f"Browser did not reply to {method}")
                chunk = os.read(self.read, 65536)
                if not chunk:
                    raise RuntimeError("Browser closed its control pipe")
                self.buffer.extend(chunk)
            packet, _, self.buffer = self.buffer.partition(b"\0")
            response = json.loads(packet)
            if response.get("id") == self.request:
                assert "error" not in response, response
                return response["result"]


def until(read, check):
    for _ in range(80):
        value = read()
        if check(value):
            return value
        time.sleep(0.1)
    raise AssertionError(value)


def browser_check(chrome, scratch, url, finish_line, reject=None, breaker_log=None):
    with Browser(chrome, scratch / "chrome") as browser:
        target = browser.call("Target.createTarget", {"url": url})["targetId"]
        session = browser.call("Target.attachToTarget", {
            "targetId": target, "flatten": True,
        })["sessionId"]

        def read_page():
            result = browser.call("Runtime.evaluate", {
                "expression": """({
                    rows: [...document.querySelectorAll('#events tbody tr')]
                          .map(row => [...row.cells].map(cell => cell.textContent)),
                    equipment: ['source', 'breaker', 'line'].map(id =>
                        document.getElementById(id)?.innerText),
                    faults: [...document.querySelectorAll('#faults tbody tr')]
                            .map(row => [...row.cells].map(cell => cell.textContent)),
                    counts: [...document.querySelectorAll('#breaker-counts:not([hidden]) strong')]
                            .map(cell => cell.textContent),
                    settings: document.getElementById('accepted')?.innerText,
                    result: document.getElementById('settings-result')?.innerText
                })""",
                "returnByValue": True,
            }, session)
            return result["result"].get("value")

        rows = [["1", "1000 ms", "Pickup", "600 A"], ["1", "1100 ms", "Trip", "625.5 A"]]
        page = until(read_page, lambda value: value and value["rows"] == rows)
        assert page["equipment"] == ["Source\nCurrent generator", "Breaker\nClosed", "Line\nTrip sent"], page
        if reject is not None:
            expected = GOOD.decode().strip()
            until(read_page, lambda value: (value["settings"] or "").strip() == expected)
            reject()
            page = until(read_page, lambda value: "RELAY_ERR_FORMAT" in value["result"])
            assert page["settings"].strip() == expected, page
        finish_line()
        rows.append(["1", "1104 ms", "Breaker open", "625.5 A"])
        page = until(read_page, lambda value: value["rows"] == rows)
        assert page["equipment"] == ["Source\nCurrent generator", "Breaker\nOpen", "Line\nIsolated"], page
        print("PASS: headless page shows pickup, trip and breaker open in order with A and ms")
        print("PASS: breaker stays closed until the acknowledgement newline arrives")
        if reject is not None:
            print("PASS: page shows checker rejection and keeps accepted settings visible")
        if breaker_log is not None:
            assert page["faults"] == [["1", "Breaker open", "100 ms", "4 ms"]], page
            assert page["counts"] == [], page
            breaker_log.write_text("Breaker opened: 1\nBreaker stopped: 1 open, 2 duplicate trip frames")
            with urlopen(url + "breaker-log", timeout=5) as response:
                assert response.read() == breaker_log.read_bytes()
            assert read_page()["counts"] == []
            with breaker_log.open("a") as stream:
                stream.write("\n")
            until(read_page, lambda value: value["counts"] == ["1", "2"])
            breaker_log.write_text("Breaker stopped: 4 open, 7 duplicate trip frames\n")
            until(read_page, lambda value: value["counts"] == ["4", "7"])
            breaker_log.unlink()
            until(read_page, lambda value: value["counts"] == [])
            print("PASS: fault delays and changing breaker totals come from complete records")


def host_page(root, work, scratch, chrome):
    state = scratch / "settings"
    result = run_helper(root, work, state, GOOD)
    assert result.returncode == 0, result.stderr
    log = scratch / "events.jsonl"
    fixture = (Path(__file__).parent / "core-events.jsonl").read_bytes()
    log.write_bytes(fixture.rstrip(b"\r\n"))

    with subprocess.Popen(
        [work / "relay-page", "0", root / "demo/page", log, state], stdout=subprocess.PIPE,
        text=True,
    ) as server:
        try:
            assert server.stdout.readline().strip() == "Page priority: nice 10"
            port = server.stdout.readline().strip().removeprefix("Page port: ")
            url = f"http://127.0.0.1:{port}/"
            with urlopen(url, timeout=5) as response:
                assert response.status == 200
            def finish():
                with log.open("ab") as stream:
                    stream.write(b"\n")

            def reject():
                result = run_helper(root, work, state, REJECTED[2][0])
                assert result.returncode == 1, result.stderr

            browser_check(chrome, scratch, url, finish, reject, state / "breaker.log")
        finally:
            server.terminate()
            server.wait(timeout=5)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("work", type=Path)
    parser.add_argument("--chrome", type=Path)
    parser.add_argument("--settings", action="store_true")
    parser.add_argument("--guest-port", type=int)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(dir=args.work) as folder:
        if args.settings:
            test_settings(args.root, args.work, Path(folder))
        elif args.guest_port is not None:
            def finish_guest_line():
                subprocess.run(
                    ["qvm", "ssh", "iec-12-g-1", "echo >> /tmp/relay-page/events.jsonl"],
                    check=True, timeout=10,
                )

            browser_check(args.chrome, Path(folder),
                          f"http://127.0.0.1:{args.guest_port}/", finish_guest_line)
        else:
            host_page(args.root, args.work, Path(folder), args.chrome)
