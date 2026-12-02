import select
import socket
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


class CaptureTest(unittest.TestCase):
    def test_loopback_multicast_preserves_two_raw_ethernet_frames(self):
        group = "239.255.61.12"
        interface = "127.0.0.1"
        frames = [
            bytes.fromhex("010ccd010001 525400421234 88b8") + bytes([value]) * 46
            for value in (1, 2)
        ]
        program = Path(__file__).with_name("capture.py")
        with tempfile.TemporaryDirectory() as temp, socket.socket(
            socket.AF_INET, socket.SOCK_DGRAM
        ) as sender:
            output = Path(temp) / "test.pcap"
            sender.bind((interface, 0))
            port = sender.getsockname()[1]
            sender.setsockopt(
                socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(interface)
            )
            with subprocess.Popen(
                [
                    sys.executable, str(program), str(output),
                    "--group", group, "--port", str(port), "--interface", interface,
                    "--count", "2", "--timeout", "5",
                ],
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
            ) as capture:
                try:
                    self.assertTrue(select.select([capture.stdout], [], [], 5)[0])
                    ready = capture.stdout.readline().strip()
                    if not ready:
                        self.fail(capture.communicate(timeout=2)[1].strip())
                    self.assertEqual(ready, "Listening")
                    for frame in frames:
                        sender.sendto(frame, (group, port))
                    _, errors = capture.communicate(timeout=8)
                    self.assertEqual(capture.returncode, 0, errors)
                finally:
                    if capture.poll() is None:
                        capture.kill()
                        capture.communicate()

            with output.open("rb") as pcap:
                self.assertEqual(
                    struct.unpack("<IHHIIII", pcap.read(24)),
                    (0xA1B2C3D4, 2, 4, 0, 0, 65535, 1),
                )
                for frame in frames:
                    seconds, micros, saved, original = struct.unpack("<IIII", pcap.read(16))
                    self.assertGreater(seconds, 0)
                    self.assertLess(micros, 1_000_000)
                    self.assertEqual((saved, original), (len(frame), len(frame)))
                    self.assertEqual(pcap.read(saved), frame)
                self.assertEqual(pcap.read(), b"")


if __name__ == "__main__":
    unittest.main()
