"""Check the capture's first read before the browser loads the status page."""

from pathlib import Path
import runpy
import sys
import tempfile
from unittest.mock import Mock, patch

import capture
from capture import READ_PAGE, evaluate


ROOT = Path(__file__).resolve().parents[1]
Browser = runpy.run_path(str(ROOT / "tests/host/page/test_page.py"))["Browser"]


def test_delayed_fault(tmp_path):
    page = {"status": "Live relay log", "rows": [], "faults": [], "breaker": "Closed", "totals": []}
    first_fault = {**page, "faults": [["1", "Pickup", "—", "—"]]}
    read_page = Mock(side_effect=[page, page, first_fault, first_fault, first_fault])
    reads_at_frames = []

    def screenshot(*args):
        reads_at_frames.append(read_page.call_count)
        return {"data": ""}

    browser = Mock(call=screenshot)
    child = Mock(wait=Mock(return_value=0), poll=Mock(return_value=0))
    with (patch.object(capture, "RATE", 1), patch.dict(capture.CLIPS, {"02-timing": (2, "")}),
          patch.object(capture.subprocess, "Popen", return_value=child),
          patch.object(capture.time, "monotonic", return_value=0),
          patch.object(capture.time, "sleep")):
        capture.record(browser, read_page, "session", tmp_path, "02-timing")
    assert reads_at_frames == [3, 4], reads_at_frames
    print("PASS: the load recording starts after the first real fault appears")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        with Browser(Path(sys.argv[1]), Path(folder) / "profile") as browser:
            target = browser.call("Target.createTarget", {"url": "about:blank"})["targetId"]
            session = browser.call("Target.attachToTarget", {
                "targetId": target, "flatten": True,
            })["sessionId"]
            page = evaluate(browser, session, READ_PAGE)
            assert page["status"] == "", page
            print("PASS: reading a blank tab gives an empty status until the page loads")
        test_delayed_fault(Path(folder))
