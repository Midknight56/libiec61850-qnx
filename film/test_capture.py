"""Check the capture's first read before the browser loads the status page."""

from pathlib import Path
import runpy
import sys
import tempfile

from capture import READ_PAGE, evaluate


ROOT = Path(__file__).resolve().parents[1]
Browser = runpy.run_path(str(ROOT / "tests/host/page/test_page.py"))["Browser"]

with tempfile.TemporaryDirectory() as folder, Browser(Path(sys.argv[1]), Path(folder)) as browser:
    target = browser.call("Target.createTarget", {"url": "about:blank"})["targetId"]
    session = browser.call("Target.attachToTarget", {
        "targetId": target, "flatten": True,
    })["sessionId"]
    page = evaluate(browser, session, READ_PAGE)
    assert page["status"] == "", page
    print("PASS: reading a blank tab gives an empty status until the page loads")
