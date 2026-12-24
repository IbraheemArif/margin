"""Check that every link and path in the docs leads somewhere. Needs Python and nothing else.

Use: python3 Scripts/check_docs.py

It looks at links and pictures between the files of this repository, at headings that links lead
to, at files and folders that are named in `code`, and at docs that are named in the comments of the
code. Addresses on the web are not opened, so that a check never fails because of somebody else.
"""

import re
import subprocess
import sys
from pathlib import Path, PurePosixPath
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parent.parent
FOLDERS = ("Sources", "Tests", "Scripts", "Resources", "Samples", "docs", ".github")

LINK = re.compile(r"\]\(<?([^)\s>]+)>?(?:\s+\"[^\"]*\")?\)|(?:src|srcset|href)=\"([^\"]+)\"")
CODE = re.compile(r"`([^`\n]+)`")
FENCE = re.compile(r"^```.*?^```", re.MULTILINE | re.DOTALL)
SCRIPT = re.compile(r"\bScripts/[\w./-]+\.(?:sh|py)\b")
NAMED_FILE = re.compile(r"[\w+.-]+\.(?:swift|sh|py)")
DOC_IN_CODE = re.compile(r"\bdocs/[\w./-]+\.md\b")


def all_files():
    """What belongs to the repository, also what is new and not committed yet."""
    command = ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"]
    listed = subprocess.run(command, cwd=ROOT, check=True, stdout=subprocess.PIPE).stdout
    return {name for name in listed.decode().split("\0") if name and (ROOT / name).is_file()}


def anchor(heading):
    """The name GitHub gives a heading."""
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", heading).strip().lower()
    return re.sub(r"[^\w\- ]", "", text).replace(" ", "-")


def anchors(text):
    found, seen = set(), {}
    for heading in re.findall(r"^#{1,6} +(.+?)\s*#*$", FENCE.sub("", text), re.MULTILINE):
        name = anchor(heading)
        count = seen.get(name, 0)
        seen[name] = count + 1
        found.add(f"{name}-{count}" if count else name)
    return found


def normal(path):
    """Without `.` and `..`. The Mac takes `a` for `A` and GitHub doesn't, so the disk isn't asked."""
    parts = []
    for part in path.parts:
        if part == "..":
            if not parts:
                return None
            parts.pop()
        elif part != ".":
            parts.append(part)
    return "/".join(parts)


def main():
    files = all_files()
    places = files | {str(up) for name in files for up in PurePosixPath(name).parents}
    names = {PurePosixPath(name).name for name in files}
    docs = {name: (ROOT / name).read_text(encoding="utf-8") for name in files if name.endswith(".md")}
    problems, count = [], 0

    for name, text in sorted(docs.items()):
        plain = FENCE.sub("", text)
        for match in LINK.finditer(plain):
            target = match.group(1) or match.group(2)
            if re.match(r"[a-z][a-z0-9+.-]*:", target, re.IGNORECASE):
                continue
            count += 1
            path, _, heading = unquote(target).partition("#")
            place = normal(PurePosixPath(name).parent / path) if path else name
            if place is None or (place or ".") not in places:
                problems.append(f"{name}: the link to {target} leads nowhere")
            elif heading and heading not in anchors(docs.get(place, "")):
                problems.append(f"{name}: {target} has no such heading")

        for code in CODE.findall(plain):
            code = code.rstrip("/")
            if code.startswith(tuple(folder + "/" for folder in FOLDERS)) and " " not in code:
                count += 1
                if code not in places:
                    problems.append(f"{name}: there is no {code}")
            elif NAMED_FILE.fullmatch(code):
                count += 1
                if code not in names:
                    problems.append(f"{name}: no file is called {code}")
        for script in SCRIPT.findall(text):
            count += 1
            if script not in files:
                problems.append(f"{name}: there is no {script}")

    for name in sorted(files):
        if name.endswith((".swift", ".sh", ".py", ".yml", ".h", ".m")):
            for doc in DOC_IN_CODE.findall((ROOT / name).read_text(encoding="utf-8")):
                count += 1
                if doc not in files:
                    problems.append(f"{name}: there is no {doc}")

    for problem in problems:
        print(f"FAILED: {problem}", file=sys.stderr)
    if problems:
        raise SystemExit(1)
    print(f"All {count} links and paths in {len(docs)} documents lead somewhere.")


if __name__ == "__main__":
    main()
