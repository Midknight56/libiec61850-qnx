import argparse
import signal
import socket
import struct
import time
from pathlib import Path


ETHERTYPES = {"GOOSE": 0x88B8, "SV": 0x88BA}
VLAN_TYPES = {0x8100, 0x88A8, 0x9100}
PCAP_HEADER = struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1)


def positive_int(value):
    number = int(value)
    if number < 1:
        raise argparse.ArgumentTypeError("expected a positive integer")
    return number


def parse_ethertype(value):
    named_type = ETHERTYPES.get(value.upper())
    if named_type is not None:
        return named_type
    number = int(value, 0)
    if not 0x0600 <= number <= 0xFFFF:
        raise argparse.ArgumentTypeError("EtherType must be between 0x0600 and 0xffff")
    return number


def frame_type(frame):
    offset = 12
    while len(frame) >= offset + 2:
        kind = struct.unpack_from("!H", frame, offset)[0]
        if kind not in VLAN_TYPES:
            return kind
        offset += 4
    return None


def capture_frames(args, output, receiver):
    stopped = False

    def request_stop(signum, frame):
        nonlocal stopped
        stopped = True

    signal.signal(signal.SIGINT, request_stop)
    output.write(PCAP_HEADER)
    deadline = time.monotonic() + args.timeout if args.timeout else None
    count = 0
    print("Listening", flush=True)
    while not stopped and (args.count is None or count < args.count):
        remaining = 0.25 if deadline is None else deadline - time.monotonic()
        if remaining <= 0:
            break
        receiver.settimeout(min(0.25, remaining))
        try:
            frame = receiver.recv(65535)
        except TimeoutError:
            continue
        kind = frame_type(frame)
        if kind is None or (args.ethertype is not None and kind != args.ethertype):
            continue
        seconds, nanos = divmod(time.time_ns(), 1_000_000_000)
        record = struct.pack("<IIII", seconds, nanos // 1000, len(frame), len(frame))
        output.write(record + frame)
        count += 1

    print(f"Captured {count} Ethernet frames")
    return int(not stopped and args.count is not None and count != args.count)


def main():
    parser = argparse.ArgumentParser(description="Save QEMU multicast frames to an Ethernet pcap.")
    parser.add_argument("output", type=Path, help="path to the capture file")
    parser.add_argument("--group", default="230.0.0.61", help="multicast IPv4 address")
    parser.add_argument("--port", type=positive_int, default=1234, help="multicast UDP port")
    parser.add_argument("--interface", default="0.0.0.0", help="local IPv4 address")
    parser.add_argument("--count", type=positive_int, help="stop after this many matching frames")
    parser.add_argument("--timeout", type=positive_int, help="stop after this many seconds")
    parser.add_argument("--ethertype", type=parse_ethertype, help="GOOSE, SV, or a number such as 0x88b8")
    args = parser.parse_args()
    if args.port > 65535:
        parser.error("port must be at most 65535")
    if args.count is None and args.timeout is None:
        args.timeout = 15

    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as receiver:
            receiver.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            receiver.bind((args.group, args.port))
            membership = socket.inet_aton(args.group) + socket.inet_aton(args.interface)
            receiver.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, membership)
            with args.output.open("wb") as output:
                return capture_frames(args, output, receiver)
    except OSError as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    raise SystemExit(main())
