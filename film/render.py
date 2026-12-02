"""Format the captured states and write silent clips and stills."""

import argparse
from pathlib import Path
import subprocess
import sys
import tempfile

from PIL import Image, ImageDraw, ImageFont

from check import CLIPS, OUTPUT, STILLS, extract, srt


SIZE = (1920, 1080)
BG = "#101c22"
PANEL = "#17282f"
EDGE = "#39515a"
TEXT = "#edf4f6"
MUTED = "#b9cbd0"
MINT = "#97edce"
AMBER = "#ffca91"
FONT_DIR = Path("/usr/share/fonts/truetype/dejavu")


def font(size, face="Sans"):
    return ImageFont.truetype(FONT_DIR / f"DejaVu{face}.ttf", size)


def label(draw, position, text, size, color=TEXT, face="Sans"):
    draw.text(position, text, font=font(size, face), fill=color)


def box(draw, rectangle):
    draw.rounded_rectangle(rectangle, radius=14, fill=PANEL, outline=EDGE, width=2)


def canvas(stem):
    image = Image.new("RGB", SIZE, BG)
    draw = ImageDraw.Draw(image)
    draw.rectangle((0, 957, 1920, 1080), fill="#0b1419")
    draw.line((0, 956, 1920, 956), fill=EDGE, width=2)
    draw.text((960, 1018), CLIPS[stem][1], font=font(42), fill=TEXT, anchor="mm")
    return image, draw


def header(draw, title, subtitle):
    label(draw, (90, 60), title, 72, face="Sans-Bold")
    label(draw, (94, 160), subtitle, 36, MUTED)


def fault(screenshot, elapsed=None):
    image, draw = canvas("01-fault")
    image.paste(Image.open(screenshot).convert("RGB"), (0, 0))
    if elapsed is not None:
        box(draw, (96, 820, 1824, 918))
        label(draw, (130, 846), "Pickup to breaker open", 37, MUTED)
        label(draw, (690, 836), f"{elapsed} ms", 53, MINT, "Sans-Bold")
    return image


def repeats(faults, opened, repeats):
    image, draw = canvas("02-repeats")
    header(draw, "Trip messages and breaker receipts", "Counts from the relay and breaker run")
    for index, (title, count) in enumerate((
            ("Faults", faults), ("Repeated trip messages", repeats), ("Breaker opens", opened))):
        x = 90 + index * 590
        box(draw, (x, 310, x + 560, 655))
        label(draw, (x + 36, 355), title, 33, MUTED)
        label(draw, (x + 36, 434), f"{count:,}", 106, MINT, "Sans-Bold")
    label(draw, (94, 755), "The breaker opened once for each fault.", 44)
    return image


def client(value, report=None, details=()):
    image, draw = canvas("03-client")
    header(draw, "Client read and report", "Client output from the server connection")
    box(draw, (90, 250, 1830, 437))
    label(draw, (128, 286), "Value read", 34, MUTED)
    label(draw, (128, 334), value, 60, MINT, "SansMono-Bold")
    if report is not None:
        box(draw, (90, 467, 1830, 881))
        label(draw, (128, 505), "Report received", 39, MINT, "Sans-Bold")
        label(draw, (128, 573), report, 38, TEXT, "SansMono")
        for index, line in enumerate(details):
            label(draw, (128, 650 + index * 58), line, 34, MUTED, "SansMono")
    return image


def settings(request, candidate, accepted, rejected=None):
    image, draw = canvas("04-settings")
    header(draw, "Settings helper", request)
    for x, title, values in (
            (90, "Proposed settings", candidate), (979, "Last accepted settings", accepted)):
        box(draw, (x, 285, x + 851, 678))
        label(draw, (x + 38, 320), title, 39, MUTED, "Sans-Bold")
        for index, line in enumerate(values.splitlines()):
            label(draw, (x + 38, 401 + 53 * index), line, 37, TEXT, "SansMono")
    status = "Accepted" if rejected is None else "Rejected"
    label(draw, (96, 741), status, 55, MINT if rejected is None else AMBER, "Sans-Bold")
    if rejected is not None:
        label(draw, (96, 823), rejected, 35, TEXT, "SansMono")
        label(draw, (979, 752), "Accepted file unchanged", 39, MINT)
    return image


def gate(rows):
    image, draw = canvas("05-gate")
    header(draw, "Project check results", "Fresh clone  /  2 December 2026")
    box(draw, (90, 232, 1830, 912))
    label(draw, (128, 251), "Check", 30, MUTED, "Sans-Bold")
    label(draw, (1620, 251), "Result", 30, MUTED, "Sans-Bold")
    for index, (number, title, result) in enumerate(rows):
        y = 319 + index * 63
        draw.line((128, y - 12, 1792, y - 12), fill=EDGE)
        label(draw, (128, y), number, 35, MINT, "SansMono")
        if number == "T6":
            title = "Receive every fault trip and stay quiet without faults"
        label(draw, (245, y), title, 35)
        label(draw, (1620, y), result, 35, MINT, "Sans-Bold")
    return image


def write_clips(states, scratch, output):
    output.mkdir(parents=True, exist_ok=True)
    for stem, (duration, _, starts) in CLIPS.items():
        if len(states[stem]) != len(starts):
            raise ValueError(f"{stem}: expected {len(starts)} picture states")
        segments = []
        for index, (image, begin, end) in enumerate(zip(states[stem], starts, (*starts[1:], duration))):
            frame = scratch / f"{stem}.{index}.png"
            segment = frame.with_suffix(".mp4")
            image.save(frame)
            subprocess.run(
                ["ffmpeg", "-v", "error", "-y", "-loop", "1", "-framerate", "24", "-i", frame,
                 "-t", str(end - begin), "-an", "-c:v", "libx264", "-threads", "2",
                 "-preset", "fast", "-crf", "17", "-pix_fmt", "yuv420p", segment],
                check=True,
            )
            segments.append(segment.name)
        listing = scratch / "segments.txt"
        listing.write_text("".join(f"file '{segment}'\n" for segment in segments))
        clip = output / f"{stem}.mp4"
        subprocess.run(
            ["ffmpeg", "-v", "error", "-y", "-f", "concat", "-i", listing, "-c", "copy",
             "-movflags", "+faststart", clip], check=True,
        )
        if stem in STILLS:
            extract(clip, STILLS[stem], output / f"{stem}.png")
    (output / "captions.srt").write_text(srt(), encoding="utf-8")


def planted():
    with tempfile.TemporaryDirectory() as directory:
        frame = Path(directory) / "planted.png"
        with Image.open(OUTPUT / "01-fault.png") as still:
            image = still.copy()
        draw = ImageDraw.Draw(image)
        draw.rectangle((650, 105, 1260, 225), fill=BG)
        label(draw, (690, 117), "LANE", 70, TEXT, "Sans-Bold")
        image.save(frame)
        return subprocess.run([sys.executable, "-B", Path(__file__).with_name("check.py"),
                               "--frame", frame]).returncode


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--planted", action="store_true", required=True)
    parser.parse_args()
    sys.exit(planted())
