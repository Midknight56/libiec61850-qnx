"""Check the capture sources, silent clips, captions, stills and every frame."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from decimal import Decimal
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile


OUTPUT = Path(__file__).resolve().parents[1] / "evidence/film"
CLIPS = {
    "01-fault": (12, "Pickup, trip, then breaker open."),
    "02-repeats": (12, "Repeated messages count as one trip per fault."),
    "03-client": (10, "The client reads a value and receives a report."),
    "04-settings": (12, "The helper rejects the request and keeps the last good settings."),
    "05-gate": (9, "9 of 10 gate checks pass."),
}
GATE_ROWS = 9
STILLS = {"01-fault": 6, "03-client": 4, "04-settings": 10}
REQUIRED = {
    "02-repeats": ("uname -a", "Planted faults: 3", "Breaker stopped: 3 open, 6 duplicate trip frames"),
    "03-client": ("PASS: read", "Subscribed and received"),
    "04-settings": ("11000", "Rejected", "Accepted file unchanged."),
    "05-gate": ("Fresh clone  /  3 December 2026",
                "Receive every fault trip and stay quiet without faults"),
}
BANNED = re.compile(
    r"\b(?:qemu|wireshark|tshark|simulated|fake|sample|lane|worker|lead|chromium|chrome|"
    r"playwright|asciinema|ffmpeg|ffprobe|tesseract|qvm|qwen\d*|llama|linux|ubuntu|"
    r"windows|openssh)\b|test\s+(data|rig)", re.I,
)


def media(tool, *args):
    result = subprocess.run([tool, *map(str, args)], capture_output=True, check=True)
    return result.stdout


def digest(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def timestamp(seconds):
    hours, rest = divmod(seconds, 3600)
    minutes, seconds = divmod(rest, 60)
    return f"{hours:02}:{minutes:02}:{seconds:02},000"


def srt():
    start = 0
    blocks = []
    for index, (duration, caption) in enumerate(CLIPS.values(), 1):
        end = start + duration
        blocks.append(f"{index}\n{timestamp(start)} --> {timestamp(end)}\n{caption}\n")
        start = end
    return "\n".join(blocks)


def extract(clip, second, image):
    media("ffmpeg", "-v", "error", "-y", "-ss", second, "-i", clip,
          "-frames:v", 1, "-threads", 1, image)


def pixels(path):
    return media("ffmpeg", "-v", "error", "-i", path, "-frames:v", 1,
                 "-pix_fmt", "rgb24", "-f", "md5", "-")


def read_words(image, stem=None):
    # Block mode keeps the event columns together. Sparse mode also reads isolated headings.
    layouts = ("6", "11") if stem == "01-fault" else ("11",)
    reads = []
    for layout in layouts:
        result = subprocess.run(
            ["tesseract", str(image), "stdout", "-l", "eng", "--psm", layout],
            capture_output=True, text=True, check=True, timeout=30,
            env={**os.environ, "OMP_THREAD_LIMIT": "1"},
        )
        words = " ".join(result.stdout.split())
        checked = re.sub(r"(?<=transport, )worker(?= threads and time calls)",
                         "", words, flags=re.I) if stem == "05-gate" else words
        match = BANNED.search(checked)
        if match:
            raise ValueError(f"blocked word {match[0]!r} in {image.name}")
        reads.append(plain(words))
    return " ".join(reads)


def plain(text):
    return " ".join(re.findall(r"[a-z0-9]+", text.lower()))


def check_manifest(output, work):
    manifest_path = output / "capture-manifest.json"
    if not manifest_path.is_file():
        raise ValueError("first 10 s have no live capture record")
    manifest = json.loads(manifest_path.read_text())
    for stem in CLIPS:
        entry = manifest[stem]
        if stem == "01-fault":
            expected = "browser capture", {"capture/01-fault.mp4", "capture/01-fault.json"}
        elif stem == "05-gate":
            expected = "card", set()
        else:
            expected = "terminal recording", {f"capture/{stem}.cast"}
        if (entry["source"], set(entry["files"])) != expected:
            raise ValueError(f"{stem}: incorrect capture sources")
        if entry["clip_sha256"] != digest(output / f"{stem}.mp4"):
            raise ValueError(f"{stem}: clip differs from the manifest")
        for path, sha256 in entry["files"].items():
            if sha256 != digest(output / path):
                raise ValueError(f"{stem}: capture differs from the manifest")

    capture = output / "capture/01-fault"
    record = json.loads(capture.with_suffix(".json").read_text())
    rate = record["capture_rate"]
    duration = CLIPS["01-fault"][0]
    times = record["frame_times_s"]
    if (rate != 12 or record["relay_port"] != 8080 or len(times) != duration * rate
            or not 0 < record["pickup_observed_frame"] < record["open_observed_frame"] < 10 * rate
            or any(abs(at - index / rate) > 0.451 for index, at in enumerate(times))
            or any(a >= b for a, b in zip(times, times[1:]))):
        raise ValueError("first 10 s have no live capture record")

    stats = work / "source-match.txt"
    media("ffmpeg", "-v", "error", "-filter_complex_threads", 2,
          "-i", capture.with_suffix(".mp4"), "-i", output / "01-fault.mp4", "-lavfi",
          f"[0:v]fps=24[a];[1:v]crop=1920:956:0:0[b];[a][b]ssim=stats_file={stats}",
          "-f", "null", "-")
    scores = [float(value) for value in re.findall(r"All:([\d.]+)", stats.read_text())]
    if len(scores) != duration * 24 or min(scores) < 0.995:
        raise ValueError("opening pictures do not match the timed browser capture")
    print(f"PASS all {len(scores)} opening frames match the live browser capture.")
    return record


def read_frames(stem, clip, work, count):
    hashes = media("ffmpeg", "-v", "error", "-threads", 2, "-i", clip,
                   "-f", "framemd5", "-").decode()
    first = {}
    keys = []
    for index, row in enumerate(line for line in hashes.splitlines() if not line.startswith("#")):
        key = row.rsplit(",", 1)[1].strip()
        keys.append(key)
        first.setdefault(key, index)
    if len(keys) != count:
        raise ValueError(f"{clip.name}: expected {count} decoded frames")
    selection = "+".join(f"eq(n,{index})" for index in first.values())
    media("ffmpeg", "-v", "error", "-threads", 2, "-i", clip, "-vf", f"select='{selection}'",
          "-fps_mode", "passthrough", "-threads", 1, work / f"{stem}-%04d.png")
    images = sorted(work.glob(f"{stem}-*.png"))
    if len(images) != len(first):
        raise ValueError(f"{clip.name}: unique frame count differs")
    with ThreadPoolExecutor(max_workers=6) as pool:
        reads = pool.map(lambda image: read_words(image, stem), images)
        words = dict(zip(first, reads))
    return [words[key] for key in keys], len(first)


def check_opening(body, record):
    if any("source" not in frame.split() or "current generator" not in frame for frame in body):
        raise ValueError("source box text missing in the opening clip")
    print(f"PASS source box shows Current generator in all {len(body)} opening frames.")
    first_ten = body[:240]
    if any("grid relay status" not in frame or "live relay log" not in frame for frame in first_ten):
        raise ValueError("live page headings missing in the first 10 s")
    pickup = next((i for i, frame in enumerate(first_ten)
                   if "pickup" in frame and "breaker open" not in frame), None)
    events = record["rows"]
    if ([row[2] for row in events] != ["Pickup", "Trip", "Breaker open", "Reset"]
            or len({row[0] for row in events}) != 1):
        raise ValueError("expected pickup, trip, open and reset for one fault")
    clock_rows = [plain(" ".join(row[:3])) for row in events[:3]]
    opened = next((i for i, frame in enumerate(first_ten)
                   if all(row in frame for row in clock_rows) and "isolated" in frame), None)
    if pickup is None or opened is None or pickup >= opened:
        raise ValueError("pickup and the three clock rows must appear in order by 10 s")
    print(f"PASS pickup at {pickup / 24:.2f} s and open with all three clock rows at {opened / 24:.2f} s of film.")


def check(output, work):
    missing = [f"{stem}.mp4" for stem in CLIPS if not (output / f"{stem}.mp4").is_file()]
    if missing:
        raise ValueError("missing clips: " + ", ".join(missing))
    opening = check_manifest(output, work)
    total = 0
    for stem, (duration, caption) in CLIPS.items():
        clip = output / f"{stem}.mp4"
        info = json.loads(media("ffprobe", "-v", "error", "-show_streams", "-of", "json", clip))
        if len(info["streams"]) != 1:
            raise ValueError(f"{clip.name}: expected one stream")
        stream = info["streams"][0]
        if (stream["codec_type"], stream["codec_name"], stream["width"], stream["height"],
                stream["avg_frame_rate"], int(stream["nb_frames"])) != (
                "video", "h264", 1920, 1080, "24/1", duration * 24):
            raise ValueError(f"{clip.name}: expected silent 1920 x 1080 video for {duration} s")
        if Decimal(stream["duration"]) != duration or clip.stat().st_size >= 20_000_000:
            raise ValueError(f"{clip.name}: length or file size differs")
        words, unique = read_frames(stem, clip, work, duration * 24)
        caption = plain(caption)
        if any(caption not in frame for frame in words):
            raise ValueError(f"{clip.name}: visible caption differs")
        body = [frame.replace(caption, "") for frame in words]
        if stem == "01-fault":
            check_opening(body, opening)
        for phrase in REQUIRED.get(stem, ()):
            if not any(plain(phrase) in frame for frame in body):
                raise ValueError(f"{clip.name}: missing screen text {phrase!r}")
        if stem == "05-gate" and any(frame.split().count("pass") != GATE_ROWS or frame.split().count("fail") != 1
                                     for frame in body):
            raise ValueError(f"{clip.name}: expected 9 passing rows and 1 failed row")
        total += duration
        print(f"PASS {clip.name}: {duration} s, all {len(words)} frames checked ({unique} distinct).")
    if total >= 180:
        raise ValueError("total must be under 180 s")
    if (output / "captions.srt").read_text(encoding="utf-8") != srt():
        raise ValueError("caption text or times differ")
    if {file.relative_to(output) for file in output.rglob("*.png")} != {
            Path(f"{stem}.png") for stem in STILLS}:
        raise ValueError("expected exactly the three delivered stills")
    for stem, second in STILLS.items():
        image = output / f"{stem}.png"
        frame = work / "still.png"
        if image.read_bytes()[:8] != b"\x89PNG\r\n\x1a\n":
            raise ValueError(f"{image.name}: expected PNG")
        extract(output / f"{stem}.mp4", second, frame)
        if pixels(image) != pixels(frame):
            raise ValueError(f"{image.name}: pixels differ from clip at {second} s")
    print(f"PASS {len(CLIPS)} silent clips, {len(STILLS)} matching stills and exact captions. Total {total} s.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=OUTPUT)
    parser.add_argument("--frame", type=Path, help="Check one frame with the same word rule.")
    args = parser.parse_args()
    try:
        if args.frame:
            read_words(args.frame)
        else:
            with tempfile.TemporaryDirectory() as directory:
                check(args.output, Path(directory))
    except subprocess.CalledProcessError as error:
        detail = error.stderr.decode(errors="replace").strip() if error.stderr else str(error)
        parser.exit(1, f"FAIL film: {detail}\n")
    except (KeyError, OSError, ValueError, subprocess.SubprocessError) as error:
        parser.exit(1, f"FAIL film: {error}\n")


if __name__ == "__main__":
    main()
