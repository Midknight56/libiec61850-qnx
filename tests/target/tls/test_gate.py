import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


class SecureLinkGate(unittest.TestCase):
    def test_gate_reports_secure_link_and_uses_fresh_work(self):
        original = Path(__file__).resolve().parents[3]
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            scripts = root / "scripts"
            scripts.mkdir()
            shutil.copyfile(original / "scripts/gate.sh", scripts / "gate.sh")
            stub = scripts / "examples-on-qnx.sh"
            stub.write_text(
                'set -eu\n'
                '[[ $1 == --tls && $FOUNDATION_WORK != "$PARENT_WORK" ]]\n'
                '[[ ! -e $FOUNDATION_WORK/seen ]]\n'
                'touch "$FOUNDATION_WORK/seen"\n'
                '[[ ${TLS_BAD_CERT:-0} == 0 ]] || { echo "Trusted certificate rejected"; exit 1; }\n'
            )
            work = str(root / "work")
            for bad, result, status in (("1", "FAIL", 1), ("0", "PASS", 0)):
                with self.subTest(bad=bad):
                    run = subprocess.run(
                        ["bash", scripts / "gate.sh", "--tls-only"], cwd=root,
                        env={**os.environ, "FOUNDATION_WORK": work, "PARENT_WORK": work, "TLS_BAD_CERT": bad},
                        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                    )
                    self.assertIn(f"| T9 | Verify the secure link | {result} |", run.stdout)
                    self.assertEqual(run.returncode, status)
                    if status:
                        self.assertIn("T9: Trusted certificate rejected", run.stdout)


if __name__ == "__main__":
    unittest.main()
