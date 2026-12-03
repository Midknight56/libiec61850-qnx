"""Check the entry draft against the work order."""

import re
from pathlib import Path
from urllib.error import URLError
from urllib.parse import unquote, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener


ROOT = Path(__file__).resolve().parents[2]
DRAFT = ROOT / "docs/devpost/DRAFT.md"
HEADINGS = (
    "Tagline", "Judging criteria at a glance", "In short", "What it does",
    "How it was built", "Challenges", "What we learned", "What is next",
    "Built with", "Upstream project URL", "Pull request URL", "Codelab",
    "Video guide",
)
LINK = re.compile(r"\[([^\]\n]+)\]\(([^\s)]+)\)")
URL = re.compile(r"https?://[^\s<>\[\]()]+", re.IGNORECASE)
CRITERION = re.compile(r"^\*\*([^*\n]+)\*\*\.\s+(.+)$", re.MULTILINE)
COMMENT = re.compile(r"<!--.*?-->", re.DOTALL)
CODE = re.compile(r"`([^`\n]*)`")
# Product words such as AI, model and agent are allowed. Tool and vendor names and our process words are not.
BANNED = re.compile(
    r"\b(?:workers?|lanes?|lead|cl[a]ude|cod[e]x|chatgp[t]|simulated|"
    r"samples?|fake|test\s+data)\b", re.IGNORECASE,
)
WORD_DASH = re.compile(r"[^\W\d_][-‐‑‒–—][^\W\d_]", re.UNICODE)


class NoRedirect(HTTPRedirectHandler):
    """Count a redirect as a non 200 response without another request."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def visible(text):
    text = LINK.sub(r"\1", text)
    text = URL.sub("", text)
    return CODE.sub(lambda match: "" if "/" in match[1] else match[1], text)


def repo_file(target):
    parts = urlsplit(target)
    if parts.scheme or parts.netloc or parts.path.startswith("/"):
        return False
    path = (DRAFT.parent / unquote(parts.path)).resolve()
    return path.is_relative_to(ROOT) and path.is_file()


def check_entry_links(sections):
    errors = []
    upstream = sections.get("Upstream project URL", "")
    if upstream and not URL.search(upstream):
        errors.append("missing upstream project link")

    lab = sections.get("Codelab", "")
    if lab and not any(
        target.startswith("../../codelab/markdown/") and repo_file(target)
        for _, target in LINK.findall(lab)
    ):
        errors.append("missing codelab file link")

    video = sections.get("Video guide", "")
    if video:
        captions = (ROOT / "evidence/film/captions.srt").read_text(encoding="utf-8")
        starts = re.findall(r"^(\d\d:\d\d:\d\d),\d{3} --> ", captions, re.MULTILINE)
        clips = [re.fullmatch(r"\* (\d\d:\d\d(?::\d\d)?) (\S.*)", line)
                 for line in video.splitlines() if line.strip()]
        if (not starts or any(clip is None for clip in clips)
                or [clip[1] for clip in clips] != [start.removeprefix("00:") for start in starts]):
            errors.append("video guide clip starts differ from captions.srt")
    return errors


def check(text):
    errors = []
    title = re.match(r"^# (?!.*QNX)(?!.*working name)(.+?)\s*$", text, re.MULTILINE)
    if not title or title.start() != 0:
        errors.append("missing title, or the title names QNX")

    parts = re.split(r"^## (.+)$|^(Pull request URL):(?= )", text, flags=re.MULTILINE)
    sections = {(a or b): body.strip() for a, b, body in zip(parts[1::3], parts[2::3], parts[3::3])}
    found = [a or b for a, b in zip(parts[1::3], parts[2::3])]
    for name in HEADINGS:
        if not COMMENT.sub("", sections.get(name, "")).strip():
            errors.append(f"missing field: {name}")
    if all(name in sections for name in HEADINGS) and tuple(found) != HEADINGS:
        errors.append("fields are out of order or repeated")

    tagline = sections.get("Tagline", "").splitlines()
    if tagline:
        if len(tagline[0]) >= 200:
            errors.append("tagline must be under 200 characters")
        if tagline[1:] != [f"<!-- {len(tagline[0])} characters -->"]:
            errors.append("tagline character count is missing or wrong")

    readme = (ROOT / "README.md").read_text(encoding="utf-8")
    block = readme.partition("## Judging criteria at a glance\n")[2].split("\n## ", 1)[0]
    names = [name for name, _ in CRITERION.findall(block)]
    criteria = sections.get("Judging criteria at a glance", "")
    rows = CRITERION.findall(criteria)
    if not names or [name for name, _ in rows] != names:
        errors.append("criteria names or order differ from README.md")
    for name, paragraph in rows:
        links = [target for label, target in LINK.findall(paragraph) if label == "Check it"]
        if len(links) != 1 or not repo_file(links[0]):
            errors.append(f"invalid Check it file for {name}")
        if not re.search(r"(?<!\w)[+-]?\d[\d,]*(?!\w)", visible(paragraph)):
            errors.append(f"expected a number as proof for {name}")

    prose = visible(COMMENT.sub("", text)).replace("**Innovation & AI Creativity**.", "", 1)
    for match in BANNED.finditer(prose):
        errors.append(f"banned word: {match[0]}")
    for match in WORD_DASH.finditer(prose):
        errors.append(f"dash between words: {match[0]}")

    if "Pull request URL" in sections and sections["Pull request URL"] != "N/A until opened":
        errors.append("pull request line must say N/A until opened")

    errors.extend(check_entry_links(sections))
    for label, target in LINK.findall(text):
        if urlsplit(target).scheme:
            if not URL.fullmatch(target):
                errors.append(f"invalid external link for {label}: {target}")
        elif not repo_file(target):
            errors.append(f"invalid local link for {label}: {target}")

    urls = sorted(set(URL.findall(text)))
    if len(urls) > 10:
        errors.append("more than 10 external links")
    elif not errors:
        opener = build_opener(NoRedirect())
        for url in urls:
            try:
                with opener.open(Request(url, method="HEAD"), timeout=15) as response:
                    if response.status != 200:
                        errors.append(f"HTTP {response.status}: {url}")
            except (URLError, TimeoutError, ValueError) as error:
                errors.append(f"link check failed for {url}: {error}")
    return errors, len(urls)


def main():
    text = DRAFT.read_text(encoding="utf-8") if DRAFT.exists() else ""
    errors, links = check(text)
    for error in errors:
        print(f"FAIL: {error}")
    if errors:
        return 1
    print(f"PASS: {len(HEADINGS) + 1} fields, criteria, wording and links ({links} external)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
