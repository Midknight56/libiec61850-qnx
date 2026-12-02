import os
import select
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import unittest
from contextlib import contextmanager
from pathlib import Path


TOOL = Path(__file__).resolve().parents[1]
ADDRESSES = bytes.fromhex("010ccd010001 525400421234")
PAYLOAD = bytes(range(46))
GOOSE = ADDRESSES + bytes.fromhex("88b8") + PAYLOAD
TAGGED_GOOSE = ADDRESSES + bytes.fromhex("8100 0001 88b8") + PAYLOAD
SV = ADDRESSES + bytes.fromhex("88ba") + PAYLOAD
TAGGED_SV = ADDRESSES + bytes.fromhex("88a8 0001 8100 0002 88ba") + PAYLOAD


class CaptureTest(unittest.TestCase):
    @contextmanager
    def listener(self, *options):
        interface = "127.0.0.1"
        group = "239.255.61.12"
        with tempfile.TemporaryDirectory() as directory, socket.socket(
            socket.AF_INET, socket.SOCK_DGRAM
        ) as sender:
            output = Path(directory) / "bus.pcap"
            sender.bind((interface, 0))
            sender.setsockopt(
                socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(interface)
            )
            address = (group, sender.getsockname()[1])
            with subprocess.Popen(
                [sys.executable, str(TOOL / "busdump.py"), str(output),
                 "--group", group, "--port", str(address[1]), "--interface", interface,
                 *options],
                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
            ) as capture:
                try:
                    self.assertTrue(select.select([capture.stdout], [], [], 5)[0])
                    if capture.stdout.readline().strip() != "Listening":
                        self.fail(capture.communicate(timeout=2)[1].strip())

                    def send(frame):
                        sender.sendto(frame, address)

                    yield capture, send, output
                finally:
                    if capture.poll() is None:
                        capture.kill()
                        capture.communicate()

    def check_capture(self, capture, output, frames, status=0):
        _, error = capture.communicate(timeout=6)
        self.assertEqual(capture.returncode, status, error)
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

    def test_goose_filter_skips_short_frames_and_sv(self):
        with self.listener("--count", "2", "--timeout", "4", "--ethertype", "GOOSE") as run:
            capture, send, output = run
            for frame in (b"short", ADDRESSES + bytes.fromhex("8100 0001 88"),
                          SV, GOOSE, TAGGED_GOOSE):
                send(frame)
            self.check_capture(capture, output, [GOOSE, TAGGED_GOOSE])

    def test_sv_filter_reads_nested_tags(self):
        with self.listener("--count", "2", "--timeout", "4", "--ethertype", "0x88ba") as run:
            capture, send, output = run
            for frame in (TAGGED_GOOSE, SV, TAGGED_SV):
                send(frame)
            self.check_capture(capture, output, [SV, TAGGED_SV])

    def test_timeout_keeps_all_types_without_filter(self):
        with self.listener("--timeout", "1") as (capture, send, output):
            send(GOOSE)
            send(SV)
            self.check_capture(capture, output, [GOOSE, SV])

    def test_timeout_before_count_leaves_valid_capture(self):
        with self.listener("--count", "2", "--timeout", "1") as (capture, send, output):
            send(GOOSE)
            self.check_capture(capture, output, [GOOSE], status=1)

    def test_interrupt_leaves_valid_capture(self):
        with self.listener("--timeout", "20") as (capture, _, output):
            capture.send_signal(signal.SIGINT)
            self.check_capture(capture, output, [])


class DecodeTest(unittest.TestCase):
    HEADER = "gocbRef\tstNum\tsqNum\tnumDatSetEntries\tinteger\tbinary_time\tboolean\n"
    FIRST = "example\t1\t0\t3\t1234,5678\t000000000000\t\n"
    SECOND = "example\t1\t1\t4\t1234,5678\t000000000000\t1\n"

    def compare(self, decoded):
        with tempfile.TemporaryDirectory() as directory:
            directory = Path(directory)
            capture = directory / "bus.pcap"
            capture.touch()
            expected = directory / "expected.tsv"
            expected.write_text(self.HEADER + self.FIRST + self.SECOND)
            reader = directory / "read_capture"
            reader.write_text('#!/bin/sh\nprintf "%s" "$DECODED"\n')
            reader.chmod(0o700)
            return subprocess.run(
                ["bash", str(TOOL / "decode_check.sh"), str(capture), str(expected)],
                env={**os.environ, "TSHARK": str(reader), "DECODED": decoded},
                capture_output=True, text=True, timeout=5,
            )

    def test_full_match(self):
        result = self.compare(self.FIRST + self.SECOND)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_mismatch_names_first_field(self):
        result = self.compare("example\t9\t8\t3\t1234,5678\t000000000000\t\n" + self.SECOND)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("frame 1 stNum", result.stderr)

    def test_missing_and_extra_frames(self):
        for decoded, message in ((self.FIRST, "frame 2 missing"),
                                 (self.FIRST + self.SECOND * 2, "frame 3 unexpected")):
            with self.subTest(message=message):
                result = self.compare(decoded)
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertIn(message, result.stderr)


if __name__ == "__main__":
    unittest.main()
