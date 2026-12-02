"""Verify the film, captions, stills and text visible in the delivered video."""

import argparse
from decimal import Decimal
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile


OUTPUT = Path(__file__).resolve().parents[1] / "evidence/film"
CLIPS = {
    "01-fault": (12, "Pickup, trip, then breaker open.", (0, 2, 5)),
    "02-repeats": (8, "Repeated messages count as one trip per fault.", (0,)),
    "03-client": (10, "The client reads a value and receives a report.", (0, 4)),
    "04-settings": (12, "The helper rejects the request and keeps the last good settings.", (0, 4)),
    "05-gate": (9, "All nine checks pass.", (0,)),
}
STILLS = {"01-fault": 6, "03-client": 6, "04-settings": 6}
REQUIRED_WORDS = {
    "01-fault": ("Relay events from the run",),
    "05-gate": ("Fresh clone  /  2 December 2026",
                "Receive every fault trip and stay quiet without faults"),
}
BANNED = re.compile(r"qemu|wireshark|tshark|simulated|fake|sample|test\s+(data|rig)|\blane\b", re.I)


def media(tool, *args):
    return subprocess.check_output([tool, *map(str, args)])


def timestamp(seconds):
    hours, rest = divmod(seconds, 3600)
    minutes, seconds = divmod(rest, 60)
    return f"{hours:02}:{minutes:02}:{seconds:02},000"


def srt():
    start = 0
    blocks = []
    for index, (duration, caption, _) in enumerate(CLIPS.values(), 1):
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


def read_words(image):
    result = subprocess.run(
        ["tesseract", str(image), "stdout", "-l", "eng", "--psm", "11"],
        capture_output=True, text=True, check=True, timeout=30,
        env={**os.environ, "OMP_THREAD_LIMIT": "1"},
    )
    words = " ".join(result.stdout.split())
    match = BANNED.search(words)
    if match:
        raise ValueError(f"blocked word {match[0]!r} in {image.name}")
    return words


def plain(text):
    return " ".join(re.findall(r"[a-z0-9]+", text.lower()))


def check(output, work):
    missing = [f"{stem}.mp4" for stem in CLIPS if not (output / f"{stem}.mp4").is_file()]
    if missing:
        raise ValueError("missing clips: " + ", ".join(missing))

    total = 0
    for stem, (duration, caption, starts) in CLIPS.items():
        clip = output / f"{stem}.mp4"
        info = json.loads(media("ffprobe", "-v", "error", "-show_streams", "-of", "json", clip))
        if len(info["streams"]) != 1:
            raise ValueError(f"{clip.name}: expected one stream")
        stream = info["streams"][0]
        if (stream["codec_type"], stream["codec_name"], stream["width"], stream["height"],
                stream["avg_frame_rate"], int(stream["nb_frames"])) != (
                "video", "h264", 1920, 1080, "24/1", duration * 24):
            raise ValueError(f"{clip.name}: expected silent 1920 x 1080 video for {duration} s")
        if Decimal(stream["duration"]) != duration:
            raise ValueError(f"{clip.name}: stream duration differs from the caption timing")
        if clip.stat().st_size >= 20_000_000:
            raise ValueError(f"{clip.name}: must be under 20 MB")
        words_at = {}
        for second in sorted(set(range(0, duration, 2)) | set(starts) | {duration - 1}):
            image = work / f"{stem}-{second:02}.png"
            extract(clip, second, image)
            words_at[second] = plain(read_words(image))
            if plain(caption) not in words_at[second]:
                raise ValueError(f"{image.name}: visible caption differs")
            for phrase in REQUIRED_WORDS.get(stem, ()):
                if plain(phrase) not in words_at[second]:
                    raise ValueError(f"{image.name}: missing screen text {phrase!r}")
        if stem == "01-fault":
            for second, phrase in zip(starts, ("pickup", "trip sent", "isolated")):
                # Ignore the caption, which already names the sequence.
                body = words_at[second].replace(plain(caption), "")
                if second >= 10 or "grid relay status" not in body or phrase not in body:
                    raise ValueError(f"{clip.name}: missing {phrase!r} at {second} s")
        total += duration
        print(f"PASS {clip.name}: {duration} s, caption and words checked in {len(words_at)} frames.")
    if total >= 180:
        raise ValueError("total must be under 180 s")
    if (output / "captions.srt").read_text(encoding="utf-8") != srt():
        raise ValueError("caption text or times differ")
    for stem, second in STILLS.items():
        image = output / f"{stem}.png"
        frame = work / "still.png"
        if image.read_bytes()[:8] != b"\x89PNG\r\n\x1a\n":
            raise ValueError(f"{image.name}: expected PNG")
        extract(output / f"{stem}.mp4", second, frame)
        if pixels(image) != pixels(frame):
            raise ValueError(f"{image.name}: pixels differ from clip at {second} s")
    print("PASS pickup, trip and open shown by 5 s.")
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
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        parser.exit(1, f"FAIL film: {error}\n")


if __name__ == "__main__":
    main()
