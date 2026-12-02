# SPDX-License-Identifier: GPL-3.0-or-later
"""Check a local model proposal before making it available to the relay."""

import argparse
import fcntl
import os
from pathlib import Path
import subprocess
import sys
import tempfile


SYSTEM_PROMPT = """Turn the request into exactly four plain text settings lines.
Use amperes for pickup and hysteresis, and whole milliseconds for delay.
Use definite_time for curve. If the request does not say hysteresis, set hysteresis_a = 20.
An ampere threshold or a time delay is never a hysteresis value.
Copy the requested values even if they are out of range.
If pickup or delay is missing, omit that line. Do not guess.
Never use markdown or explanations. Replace the placeholders in this template:
pickup_a = PICKUP
delay_ms = DELAY
curve = definite_time
hysteresis_a = HYSTERESIS"""


def model_output(args):
    if args.model_output is not None:
        with args.model_output.open("rb") as supplied:
            return supplied.read(1025)

    model = args.model.resolve(strict=True)
    sentence = args.sentence
    if not sentence.strip() or len(sentence) > 512 or "<|" in sentence:
        raise ValueError("Enter a sentence of 1 to 512 characters.")
    prompt = (f"<|im_start|>system\n{SYSTEM_PROMPT}<|im_end|>\n"
              f"<|im_start|>user\n{sentence}<|im_end|>\n<|im_start|>assistant\n")
    environment = {name: value for name, value in os.environ.items()
                   if not name.startswith("LLAMA_ARG_")}
    result = subprocess.run(
        [args.completion, "--offline", "-m", model, "-no-cnv", "--no-display-prompt",
         "--temp", "0", "-n", "128", "-c", "1024", "-t", "2",
         "-ngl", "0", "-p", prompt],
        env=environment, stdin=subprocess.DEVNULL, capture_output=True, timeout=120,
        check=True,
    )
    # The completion program adds this marker after the final model token.
    output = result.stdout.removesuffix(b" [end of text]\n\n\n")
    return output[:1025]


def publish_result(state, message):
    with tempfile.NamedTemporaryFile(dir=state, delete=False) as file:
        temporary = Path(file.name)
        try:
            file.write(message.encode())
            file.close()
            temporary.replace(state / "result.txt")
        finally:
            temporary.unlink(missing_ok=True)


def check_settings(args):
    state = args.state
    state.mkdir(parents=True, exist_ok=True)
    with (state / ".settings.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            output = model_output(args)
            with tempfile.NamedTemporaryFile(dir=state, delete=False) as file:
                candidate = Path(file.name)
                try:
                    file.write(output)
                    file.close()
                    result = subprocess.run(
                        [args.checker.resolve(), candidate], capture_output=True,
                        text=True, timeout=10,
                    )
                    if result.returncode == 0:
                        candidate.replace(state / "accepted.conf")
                finally:
                    candidate.unlink(missing_ok=True)
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            print(f"Settings helper error: {error}", file=sys.stderr)
            publish_result(state, "Settings helper error\n")
            return 2

        if result.returncode == 0:
            publish_result(state, "Accepted\n")
        elif result.returncode == 1:
            publish_result(state, "Rejected\n" + result.stderr)
            print(result.stderr, end="", file=sys.stderr)
        else:
            publish_result(state, "Settings checker error\n")
            print(result.stderr, end="", file=sys.stderr)
            return 2

        if args.show_candidate:
            sys.stdout.buffer.write(output)
        return result.returncode


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--checker", type=Path, required=True)
    parser.add_argument("--state", type=Path, required=True)
    parser.add_argument("--completion", default="llama-completion")
    parser.add_argument("--model", type=Path)
    parser.add_argument("--show-candidate", action="store_true")
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--model-output", type=Path)
    source.add_argument("--sentence")
    args = parser.parse_args()
    if args.sentence is not None and args.model is None:
        parser.error("--sentence requires --model")
    return check_settings(args)


if __name__ == "__main__":
    sys.exit(main())
