import argparse
import socket
import struct
import time
from pathlib import Path


def positive_int(value):
    number = int(value)
    if number < 1:
        raise argparse.ArgumentTypeError("expected a positive integer")
    return number


def main():
    parser = argparse.ArgumentParser(description="Save QEMU multicast frames to an Ethernet pcap.")
    parser.add_argument("output", type=Path)
    parser.add_argument("--group", default="230.0.0.61")
    parser.add_argument("--port", type=positive_int, default=1234)
    parser.add_argument("--interface", default="0.0.0.0", help="local IPv4 address")
    parser.add_argument("--count", type=positive_int, help="stop after this many frames")
    parser.add_argument("--timeout", type=positive_int, default=15, help="total capture window in seconds")
    args = parser.parse_args()
    if args.port > 65535:
        parser.error("port must be at most 65535")

    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as receiver:
            receiver.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            receiver.bind((args.group, args.port))
            membership = socket.inet_aton(args.group) + socket.inet_aton(args.interface)
            receiver.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, membership)
            with args.output.open("wb") as output:
                output.write(struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
                count = 0
                deadline = time.monotonic() + args.timeout
                print("Listening", flush=True)
                while args.count is None or count < args.count:
                    remaining = deadline - time.monotonic()
                    if remaining <= 0:
                        break
                    receiver.settimeout(remaining)
                    try:
                        frame = receiver.recv(65535)
                    except TimeoutError:
                        break
                    if len(frame) < 14:
                        continue
                    seconds, nanos = divmod(time.time_ns(), 1_000_000_000)
                    output.write(struct.pack("<IIII", seconds, nanos // 1000, len(frame), len(frame)))
                    output.write(frame)
                    count += 1
    except OSError as error:
        parser.exit(1, f"{error}\n")

    print(f"Captured {count} Ethernet frames")
    return int(count == 0 or (args.count is not None and count != args.count))


if __name__ == "__main__":
    raise SystemExit(main())
