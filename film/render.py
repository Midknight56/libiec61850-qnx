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

from check import BROWSER_CLIPS, CARD_NOTE, CLIPS, HOLD_SOURCE, OUTPUT, RATE, STILLS, TERMINAL, digest, extract, sources, srt


SIZE = (1920, 1080)
BODY_HEIGHT = 956
# The control room look: charcoal page, amber accent, red for trip and green for closed.
# The terminal stays black with light text, as a real QNX screen does.
BG = "#23262b"
PANEL = "#2e3238"
EDGE = "#4a4f57"
TEXT = "#e9e6df"
MUTED = "#c3beb2"
AMBER = "#ffb000"
GREEN = "#3fb950"
RED_TEXT = "#ff7a7e"
BAR = "#1a1c20"
TERMINAL_BG = "#000000"
FONT_DIR = Path("/usr/share/fonts/truetype/dejavu")
GATE = OUTPUT.parent / "gate-20261204.md"
GATE_ORDER = ["T1", "T0", "T2", "T3", "T4", "T5", "T6", "T7", "T8", "T9"]
GATE_DATE = "4 December 2026"
# Clips that show live relay clock times carry the note beside their caption.
TIMED = {*BROWSER_CLIPS, "06-page"}
# The film sets a long pickup delay on purpose so each step stays on screen. film/record.sh writes these values.
FILM_DELAY_MS = {"01-fault": 1500, "02-repeats": 1500, "02-timing": 1000, "06-page": 1000}


def font(size, face="Sans"):
    return ImageFont.truetype(FONT_DIR / f"DejaVu{face}.ttf", size)


def label(draw, position, text, size, color=TEXT, face="Sans"):
    draw.text(position, text, font=font(size, face), fill=color)


def canvas(stem):
    image = Image.new("RGB", SIZE, TERMINAL_BG if stem in TERMINAL else BG)
    draw = ImageDraw.Draw(image)
    draw.rectangle((0, BODY_HEIGHT, 1920, 1080), fill=BAR)
    draw.line((0, BODY_HEIGHT, 1920, BODY_HEIGHT), fill=AMBER, width=3)
    draw.text((960, 1018), CLIPS[stem][1], font=font(42), fill=TEXT, anchor="mm")
    if stem in TIMED:
        draw.text((1890, 1068), f"Timings on a {CARD_NOTE}", font=font(22), fill=MUTED, anchor="rs")
    if stem in FILM_DELAY_MS:
        draw.text((30, 1068), f"Film setting: {FILM_DELAY_MS[stem]} ms delay from pickup to trip",
                  font=font(22), fill=MUTED, anchor="ls")
    return image, draw


def gate_rows():
    text = GATE.read_text(encoding="utf-8")
    rows = re.findall(r"^\| (T\d+) \| (.*?) \| (PASS|FAIL) \|$", text, re.M)
    if [number for number, _, _ in rows] != GATE_ORDER:
        raise ValueError("Expected every gate row in the project receipt")
    failed = [number for number, _, result in rows if result == "FAIL"]
    if failed or "0 of 1000 late breaker acknowledgements" not in text:
        raise ValueError("The card expects the final receipt with every row passed")
    return rows


def gate_card():
    rows = gate_rows()
    image, draw = canvas("05-gate")
    draw.rectangle((90, 56, 98, 196), fill=AMBER)
    label(draw, (122, 60), "Project check results", 72, face="Sans-Bold")
    label(draw, (126, 160), f"Fresh clone  /  {GATE_DATE}  /  timings on a {CARD_NOTE}", 36, MUTED)
    draw.rectangle((90, 232, 1830, 912), fill=PANEL, outline=EDGE, width=2)
    label(draw, (128, 251), "Check", 30, MUTED, "Sans-Bold")
    label(draw, (1620, 251), "Result", 30, MUTED, "Sans-Bold")
    for index, (number, title, result) in enumerate(rows):
        y = 312 + index * 54
        draw.line((128, y - 10, 1792, y - 10), fill=EDGE)
        label(draw, (128, y), number, 33, AMBER, "SansMono")
        if number == "T6":
            title = "Receive every fault trip and stay quiet without faults"
        label(draw, (245, y), title, 33)
        label(draw, (1620, y), result, 33, GREEN if result == "PASS" else RED_TEXT, "Sans-Bold")
    label(draw, (128, 842), "T7 in this run: 0 of 1000 breaker acknowledgements came more than 8 ms after the trip.",
          26, MUTED)
    label(draw, (128, 876), "All 11 counted runs: 11 of 11000 acknowledgements and 2 of 11000 trips late.",
          26, MUTED)
    return image


def media(output, *inputs):
    subprocess.run(
        ["ffmpeg", "-v", "error", "-y", *inputs, "-an",
         "-c:v", "libx264", "-threads", "2", "-preset", "fast", "-crf", "16",
         "-pix_fmt", "yuv420p", "-movflags", "+faststart", output], check=True,
    )


def browser_clip(stem, source, scratch, output):
    image, _ = canvas(stem)
    caption = scratch / f"{stem}-caption.png"
    image.crop((0, BODY_HEIGHT, SIZE[0], SIZE[1])).save(caption)
    body = "fps=24"
    if stem == "06-page":
        last = CLIPS[HOLD_SOURCE][0] * RATE - 1
        body = f"trim=start_frame={last},setpts=PTS-STARTPTS,tpad=stop_mode=clone:stop={CLIPS[stem][0] * RATE},fps=24"
    media(output, "-i", source, "-loop", "1", "-framerate", "24", "-i", caption,
          "-filter_complex", f"[0:v]{body}[body];[body][1:v]vstack=shortest=1",
          "-t", str(CLIPS[stem][0]))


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
        color = AMBER if line.startswith(("QNX> ", "> ")) else TEXT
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
    files = {name for stem in BROWSER_CLIPS for name in sources(stem)[1]}
    for filename in files:
        shutil.copyfile(run / filename, source / filename)
    timing_receipt = source / "02-timing.json"
    timing = json.loads(timing_receipt.read_text())
    timing["busy_processes"] = {
        when: [int(pid) for pid in (run / f"load-{when}.txt").read_text().splitlines()]
        for when in ("before", "after")
    }
    timing_receipt.write_text(json.dumps(timing, indent=2) + "\n")
    (source / "02-repeats.cast").unlink(missing_ok=True)
    shutil.copyfile(run / "shutdown.txt", OUTPUT / "shutdown.txt")

    for stem in BROWSER_CLIPS:
        browser_clip(stem, source / f"{stem}.mp4", scratch, OUTPUT / f"{stem}.mp4")
    for stem in TERMINAL:
        terminal_clip(stem, source / f"{stem}.cast", scratch, OUTPUT / f"{stem}.mp4")
    gate = scratch / "gate.png"
    gate_card().save(gate)
    media(OUTPUT / "05-gate.mp4", "-loop", "1", "-framerate", "24", "-i", gate,
          "-t", str(CLIPS["05-gate"][0]))
    browser_clip("06-page", source / f"{HOLD_SOURCE}.mp4", scratch, OUTPUT / "06-page.mp4")

    for stem, second in STILLS.items():
        extract(OUTPUT / f"{stem}.mp4", second, OUTPUT / f"{stem}.png")
    (OUTPUT / "captions.srt").write_text(srt(), encoding="utf-8")

    manifest = {}
    for stem in CLIPS:
        kind, candidates = sources(stem)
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
