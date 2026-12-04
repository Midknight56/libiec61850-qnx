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
    "02-timing": (8, "Two busy processes run while the relay handles faults."),
    "03-client": (6, "The client reads a value and receives a report."),
    "04-settings": (8, "The helper rejects the request and keeps the last good settings."),
    "05-gate": (6, "10 of 10 gate checks pass."),
    "06-page": (3, "The status page shows each fault and its relay times."),
}
GATE_ROWS = 10
BROWSER_CLIPS = ("01-fault", "02-repeats", "02-timing")
TERMINAL = ("03-client", "04-settings")
HOLD_SOURCE = "02-timing"
RATE = 12
STILLS = {"01-fault": 6, "03-client": 4, "04-settings": 7}
REQUIRED = {
    "03-client": ("PASS: read", "Subscribed and received"),
    "04-settings": ("11000", "Rejected", "Accepted file unchanged."),
    "05-gate": ("Fresh clone  /  4 December 2026",
                "Receive every fault trip and stay quiet without faults",
                "T7 Deliver trips during load and restart PASS",
                "QEMU test machine", "0 of 1000 breaker acknowledgements", "11 of 11000 acknowledgements"),
    **{stem: ("Timings on a QEMU test machine", f"Film setting: {delay} ms delay from pickup to trip")
       for stem, delay in (("01-fault", 1500), ("02-repeats", 1500), ("02-timing", 1000), ("06-page", 1000))},
}
BANNED = re.compile(
    r"\b(?:qemu|wireshark|tshark|simulated|fake|sample|lane|worker|lead|chromium|chrome|"
    r"playwright|asciinema|ffmpeg|ffprobe|tesseract|qvm|qwen\d*|llama|linux|ubuntu|"
    r"windows|openssh)\b|test\s+(data|rig)", re.I,
)
# Cards with a timing number say where it was measured. This note is the one place QEMU may appear.
CARD_NOTE = "QEMU test machine"


def blocked(value):
    return BANNED.search(re.sub(re.escape(CARD_NOTE), "", value, flags=re.I))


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
    layouts = ("6", "11") if stem in (*BROWSER_CLIPS, "06-page") else ("11",)
    if stem == "05-gate":
        layouts = ("6",)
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
        match = blocked(checked)
        if match:
            raise ValueError(f"blocked word {match[0]!r} in {image.name}")
        reads.append(plain(words))
    return " ".join(reads)


def plain(text):
    text = re.sub(r"(?<=\d)(?=ms\b)", " ", text, flags=re.I)
    return " ".join(re.findall(r"[a-z0-9]+", text.lower()))


def sources(stem):
    if stem in BROWSER_CLIPS:
        return "browser capture", (f"{stem}.mp4", f"{stem}.json")
    if stem in TERMINAL:
        return "terminal recording", (f"{stem}.cast",)
    if stem == "06-page":
        return "browser hold", (f"{HOLD_SOURCE}.mp4",)
    return "card", ()


def fault_rows(events, count):
    rows = []
    if len(events) != count * 4:
        raise ValueError(f"expected {count} complete fault cycles")
    for start in range(0, len(events), 4):
        cycle = events[start:start + 4]
        sequence = cycle[0]["sequence"]
        if ([event["kind"] for event in cycle] != ["pickup", "trip", "breaker_open", "reset"]
                or {event["sequence"] for event in cycle} != {sequence}
                or sequence != len(rows) + 1):
            raise ValueError("unexpected relay event order")
        times = [event["time_ms"] for event in cycle]
        if times != sorted(times):
            raise ValueError("relay clock went backwards during a fault")
        pickup, trip, opened, _ = times
        rows.append([str(sequence), "Breaker open", f"{trip - pickup} ms", f"{opened - trip} ms"])
    return rows


def check_record(stem, record):
    duration = CLIPS[stem][0]
    times = record["frame_times_s"]
    if (record["capture_rate"] != RATE or record["relay_port"] != 8080
            or len(times) != duration * RATE
            or any(abs(at - index / RATE) > 0.451 for index, at in enumerate(times))
            or any(a >= b for a, b in zip(times, times[1:]))):
        raise ValueError(f"{stem}: invalid live capture frame times")
    count = 1 if stem == "01-fault" else 3
    if record["page"]["faults"] != fault_rows(record["events"], count):
        raise ValueError(f"{stem}: page rows differ from the relay clock records")
    observed = record["observed"]
    opens = list(observed["faults"].values())
    if (list(observed["faults"]) != [str(i) for i in range(1, count + 1)]
            or opens[0] < 0 or any(a > b for a, b in zip(opens, opens[1:]))
            or opens[-1] >= (duration - 1) * RATE):
        raise ValueError(f"{stem}: faults did not appear in order during capture")
    if stem == "01-fault" and (observed["pickup"] is None or not 0 < observed["pickup"] < opens[0]):
        raise ValueError("the opening pickup must appear before the breaker opens")
    if stem == "02-repeats":
        log = record["breaker_log"]
        totals = re.findall(r"^Breaker stopped: (\d+) open, (\d+) duplicate trip frames\r?\n$", log, re.M)
        if (totals != [(str(count), str(count * 2))]
                or re.findall(r"^Breaker opened: (\d+)$", log, re.M) != list(observed["faults"])
                or record["page"]["totals"] != list(totals[0])
                or observed["totals"] is None
                or not opens[-1] <= observed["totals"] < (duration - 1) * RATE):
            raise ValueError("repeat totals differ from what the breaker and page reported")
    if stem == "02-timing":
        busy = record["busy_processes"]
        if (len(set(busy["before"])) != 2 or busy["before"] != busy["after"]
                or any(pid <= 0 for pid in busy["before"])):
            raise ValueError("the same two busy processes must be present before and after capture")


def check_manifest(output, work):
    manifest_path = output / "capture-manifest.json"
    if not manifest_path.is_file():
        raise ValueError("missing capture manifest")
    manifest = json.loads(manifest_path.read_text())
    for stem in CLIPS:
        entry = manifest[stem]
        source, files = sources(stem)
        if entry["source"] != source or set(entry["files"]) != {f"capture/{name}" for name in files}:
            raise ValueError(f"{stem}: incorrect capture sources")
        if entry["clip_sha256"] != digest(output / f"{stem}.mp4"):
            raise ValueError(f"{stem}: clip differs from the manifest")
        for path, sha256 in entry["files"].items():
            if sha256 != digest(output / path):
                raise ValueError(f"{stem}: capture differs from the manifest")

    records = {}
    for stem in BROWSER_CLIPS:
        record = json.loads((output / "capture" / f"{stem}.json").read_text())
        check_record(stem, record)
        records[stem] = record
        check_source(output, work, stem, stem, "fps=24")
    last = CLIPS[HOLD_SOURCE][0] * RATE - 1
    hold = CLIPS["06-page"][0] * RATE
    check_source(output, work, "06-page", HOLD_SOURCE,
                 f"trim=start_frame={last},setpts=PTS-STARTPTS,tpad=stop_mode=clone:stop={hold},fps=24")
    return records


def check_source(output, work, stem, source, prepare):
    stats = work / f"{stem}-source-match.txt"
    media("ffmpeg", "-v", "error", "-filter_complex_threads", 2,
          "-i", output / "capture" / f"{source}.mp4", "-i", output / f"{stem}.mp4", "-lavfi",
          f"[0:v]{prepare}[a];[1:v]crop=1920:956:0:0[b];[a][b]ssim=stats_file={stats}:shortest=1",
          "-f", "null", "-")
    scores = [float(value) for value in re.findall(r"All:([\d.]+)", stats.read_text())]
    if len(scores) != CLIPS[stem][0] * 24 or min(scores) < 0.995:
        raise ValueError(f"{stem}: pictures differ from the live capture")
    print(f"PASS {stem}: all {len(scores)} frames match the live browser source.")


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
    images = sorted(work.glob(f"{stem}-[0-9][0-9][0-9][0-9].png"))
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
    events = record["page"]["rows"]
    if ([row[2] for row in events] != ["Pickup", "Trip", "Breaker open", "Reset"]
            or len({row[0] for row in events}) != 1):
        raise ValueError("expected pickup, trip, open and reset for one fault")
    clock_rows = [plain(" ".join(row[:3])) for row in events[:3]]
    opened = next((i for i, frame in enumerate(first_ten)
                   if all(row in frame for row in clock_rows) and "isolated" in frame), None)
    if pickup is None or opened is None or pickup >= opened:
        raise ValueError("pickup and the three clock rows must appear in order by 10 s")
    print(f"PASS pickup at {pickup / 24:.2f} s and open with all three clock rows at {opened / 24:.2f} s of film.")


def check_fault_page(stem, body, record):
    headings = ["grid relay status", "live relay log", "fault sequence", "latest event"]
    timing = stem != "02-repeats"
    if timing:
        headings += ["pickup to trip", "trip to acknowledgement"]
    if any(not all(heading in frame for heading in headings) for frame in body):
        raise ValueError(f"{stem}: missing page headings")
    last_second = body[-24:]
    rows = record["page"]["faults"]
    phrases = [plain(" ".join(row if timing else row[:2])) for row in rows]
    previous = -1
    for phrase in phrases:
        first = next((i for i, frame in enumerate(body) if phrase in frame), -1)
        if first < 0 or (stem == "02-repeats" and first <= previous):
            raise ValueError(f"{stem}: missing or out of order fault row {phrase!r}")
        previous = first
    if not timing:
        opens, duplicates = record["page"]["totals"]
        phrases.append(f"breaker opens duplicate trip frames {opens} {duplicates}")
    if any(not all(phrase in frame for phrase in phrases) for frame in last_second):
        raise ValueError(f"{stem}: missing final fault rows or breaker totals")
    print(f"PASS {stem}: all three fault rows and {'relay clock delays' if timing else 'breaker totals'} visible.")


def check(output, work):
    missing = [f"{stem}.mp4" for stem in CLIPS if not (output / f"{stem}.mp4").is_file()]
    if missing:
        raise ValueError("missing clips: " + ", ".join(missing))
    records = check_manifest(output, work)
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
            check_opening(body, records[stem])
        elif stem in ("02-repeats", "02-timing", "06-page"):
            check_fault_page(stem, body, records[HOLD_SOURCE if stem == "06-page" else stem])
        for phrase in REQUIRED.get(stem, ()):
            if not any(plain(phrase) in frame for frame in body):
                raise ValueError(f"{clip.name}: missing screen text {phrase!r}")
        if stem == "05-gate" and any(frame.split().count("pass") != GATE_ROWS or frame.split().count("fail") != 0
                                     for frame in body):
            raise ValueError(f"{clip.name}: expected 10 passing rows and no failed row")
        total += duration
        print(f"PASS {clip.name}: {duration} s, all {len(words)} frames checked ({unique} distinct).")
    if total >= 60:
        raise ValueError("total must be under 60 s")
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
