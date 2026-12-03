"""Render the recordings with captions and the final project check table."""

import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

from PIL import Image, ImageDraw, ImageFont

from check import CLIPS, OUTPUT, STILLS, digest, extract, srt


SIZE = (1920, 1080)
BODY_HEIGHT = 956
BG = "#101c22"
PANEL = "#17282f"
EDGE = "#39515a"
TEXT = "#edf4f6"
MUTED = "#b9cbd0"
MINT = "#97edce"
FONT_DIR = Path("/usr/share/fonts/truetype/dejavu")
GATE = OUTPUT.parent / "gate-lead-20261203-fresh.md"
GATE_ORDER = ["T1", "T0", "T2", "T3", "T4", "T5", "T6", "T7", "T8", "T9"]
GATE_DATE = "3 December 2026"
TERMINAL = ("02-repeats", "03-client", "04-settings")


def font(size, face="Sans"):
    return ImageFont.truetype(FONT_DIR / f"DejaVu{face}.ttf", size)


def label(draw, position, text, size, color=TEXT, face="Sans"):
    draw.text(position, text, font=font(size, face), fill=color)


def canvas(stem):
    image = Image.new("RGB", SIZE, BG)
    draw = ImageDraw.Draw(image)
    draw.rectangle((0, BODY_HEIGHT, 1920, 1080), fill="#0b1419")
    draw.line((0, BODY_HEIGHT, 1920, BODY_HEIGHT), fill=EDGE, width=2)
    draw.text((960, 1018), CLIPS[stem][1], font=font(42), fill=TEXT, anchor="mm")
    return image, draw


def gate_rows():
    text = GATE.read_text(encoding="utf-8")
    rows = re.findall(r"^\| (T\d+) \| (.*?) \| (PASS|FAIL) \|$", text, re.M)
    if [number for number, _, _ in rows] != GATE_ORDER:
        raise ValueError("Expected every gate row in the project receipt")
    reruns = []
    for number, _, result in rows:
        if result == "FAIL":
            section = re.search(rf"^## {number} rerun$(.*?)(?=^## )", text, re.M | re.S)
            if not section or "FAIL" in section[1] or not re.search(r"^exit 0$", section[1], re.M):
                raise ValueError(f"{number} failed and has no passing rerun in the receipt")
            reruns.append(number)
    return [(number, title, "PASS") for number, title, _ in rows], reruns


def gate_card():
    rows, reruns = gate_rows()
    image, draw = canvas("05-gate")
    label(draw, (90, 60), "Project check results", 72, face="Sans-Bold")
    label(draw, (94, 160), f"Fresh clone  /  {GATE_DATE}", 36, MUTED)
    draw.rounded_rectangle((90, 232, 1830, 912), radius=14, fill=PANEL, outline=EDGE, width=2)
    label(draw, (128, 251), "Check", 30, MUTED, "Sans-Bold")
    label(draw, (1620, 251), "Result", 30, MUTED, "Sans-Bold")
    for index, (number, title, result) in enumerate(rows):
        y = 312 + index * 54
        draw.line((128, y - 10, 1792, y - 10), fill=EDGE)
        label(draw, (128, y), number, 33, MINT, "SansMono")
        if number == "T6":
            title = "Receive every fault trip and stay quiet without faults"
        label(draw, (245, y), title, 33)
        label(draw, (1620, y), result, 33, MINT, "Sans-Bold")
    if reruns:
        label(draw, (128, 860), f"{' and '.join(reruns)} ran again on a fresh clone after a fix to the test itself.",
              28, MUTED)
    return image


def media(output, *inputs):
    subprocess.run(
        ["ffmpeg", "-v", "error", "-y", *inputs, "-an",
         "-c:v", "libx264", "-threads", "2", "-preset", "fast", "-crf", "16",
         "-pix_fmt", "yuv420p", "-movflags", "+faststart", output], check=True,
    )


def browser_clip(source, scratch, output):
    image, _ = canvas("01-fault")
    caption = scratch / "caption.png"
    image.crop((0, BODY_HEIGHT, SIZE[0], SIZE[1])).save(caption)
    media(output, "-i", source, "-loop", "1", "-framerate", "24", "-i", caption,
          "-filter_complex", "[0:v]fps=24[body];[body][1:v]vstack=shortest=1",
          "-t", str(CLIPS["01-fault"][0]))


def terminal_events(path):
    with path.open(encoding="utf-8") as recording:
        header = json.loads(next(recording))
        if (header["version"], header["width"], header["height"]) != (2, 84, 18):
            raise ValueError(f"{path.name}: unexpected terminal size or format")
        for record in recording:
            at, kind, text = json.loads(record)
            if kind != "o":
                continue
            # Both terminals can add a carriage return on the way to a newline.
            text = re.sub(r"\r+\n", "\n", text)
            if re.search(r"[\x00-\x09\x0b-\x1f\x7f]", text):
                raise ValueError(f"{path.name}: unexpected terminal control sequence {text!r}")
            yield at, text


def terminal_image(stem, body):
    image, draw = canvas(stem)
    for index, line in enumerate(body.split("\n")[-18:]):
        face = "SansMono"
        size = 34
        color = MINT if line.startswith(("QNX> ", "> ")) else TEXT
        if font(size, face).getlength(line) > SIZE[0] - 128:
            raise ValueError(f"{stem}: terminal line does not fit: {line!r}")
        label(draw, (64, 48 + index * 47), line, size, color, face)
    return image


def terminal_clip(stem, source, scratch, output):
    events = iter(terminal_events(source))
    pending = next(events, None)
    duration = CLIPS[stem][0]
    body = ""
    folder = scratch / stem
    folder.mkdir()
    previous = None
    for index in range(duration * 24):
        while pending and pending[0] <= index / 24:
            body += pending[1]
            pending = next(events, None)
        frame = folder / f"{index:04d}.png"
        if previous is None or body != previous[0]:
            terminal_image(stem, body).save(frame)
            previous = body, frame
        else:
            frame.hardlink_to(previous[1])
    if pending:
        raise ValueError(f"{source.name}: terminal output exceeds the clip")
    media(output, "-framerate", "24", "-i", folder / "%04d.png")


def render(work, scratch):
    run = work / "recordings"
    source = OUTPUT / "capture"
    source.mkdir(parents=True, exist_ok=True)
    files = ("01-fault.mp4", "01-fault.json", *(f"{stem}.cast" for stem in TERMINAL))
    for filename in files:
        shutil.copyfile(run / filename, source / filename)
    shutil.copyfile(run / "shutdown.txt", OUTPUT / "shutdown.txt")

    opening = source / "01-fault.mp4"
    browser_clip(opening, scratch, OUTPUT / opening.name)
    for stem in TERMINAL:
        terminal_clip(stem, source / f"{stem}.cast", scratch, OUTPUT / f"{stem}.mp4")
    gate = scratch / "gate.png"
    gate_card().save(gate)
    media(OUTPUT / "05-gate.mp4", "-loop", "1", "-framerate", "24", "-i", gate,
          "-t", str(CLIPS["05-gate"][0]))

    for stem, second in STILLS.items():
        extract(OUTPUT / f"{stem}.mp4", second, OUTPUT / f"{stem}.png")
    (OUTPUT / "captions.srt").write_text(srt(), encoding="utf-8")

    manifest = {}
    for stem in CLIPS:
        if stem == "01-fault":
            candidates = ("01-fault.mp4", "01-fault.json")
            kind = "browser capture"
        elif stem in TERMINAL:
            candidates = (f"{stem}.cast",)
            kind = "terminal recording"
        else:
            candidates = ()
            kind = "card"
        manifest[stem] = {
            "source": kind,
            "files": {f"capture/{name}": digest(source / name) for name in candidates},
            "clip_sha256": digest(OUTPUT / f"{stem}.mp4"),
        }
    (OUTPUT / "capture-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")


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
    parser.add_argument("work", type=Path, nargs="?")
    parser.add_argument("--planted", action="store_true")
    args = parser.parse_args()
    if args.planted:
        sys.exit(planted())
    if args.work is None:
        parser.error("a recording directory is required")
    with tempfile.TemporaryDirectory(prefix="film-render-", dir=args.work) as directory:
        render(args.work, Path(directory))
