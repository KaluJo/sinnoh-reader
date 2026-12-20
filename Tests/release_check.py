"""Check selected Git files, or a downloaded release, without sending data anywhere."""
import hashlib
import os
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
# Only the original app icon, fox story and ferry tutorial have been reviewed.
ART = {
    "Studio.icns": "cf610f929faae70ecc60181881c65dc82a1daf4920e1e16543db01ffc61afc67",
    "docs/play-ja.png": "354a3bde39c0dda412b9b74ac37ba21d5cfad53cfb51fa5642dc6aba0ac58a8c",
    "docs/play-zh-Hans.png": "67eb9bbad8e2eb1b2ddca3c5d7e9ef5c24e07de19d332efbfc6747dc02113d55",
    "docs/play-ko.png": "dc63e00ce987f3cb92c0a52c9a0ba23d1110b8631983e6abb3d093d428921df7",
    "docs/trail-story.png": "9339e49c1bef31710f1fb04fe9db623f081c350f90cbb2e8756140c5058bc237",
    "docs/ferry.gif": "552c45503e776f55a6b3509aaddaf0281bc1263a9f35170e8699ceb3c44e22b3",
}
ROOT_TEXT = {".gitignore", "LICENSE", "Info.plist", "Package.swift", "build.command",
             "check.command", "README.md", "CONTRIBUTING.md", "SECURITY.md"}
CODE = re.compile(r"(?:Sources/(?:Studio/)?\w+\.swift|Tests/\w+\.(?:swift|py)|examples/\w+\.py|docs/[\w-]+\.md)")
PRIVATE = re.compile(
    r"/(?:Users|home)/[^/\s]+/|-----BEGIN [A-Z ]*PRIVATE KEY-----"
    r"|(?:sk[-_]|gh[pousr]_|github_pat_|AKIA|AIza|xox[baprs]-|hf_)[\w-]{16,}"
    r"|(?:api[_-]?key|access_token|client_secret|password)\s*[\"']?\s*[:=]\s*[\"']?[\w.-]{16,}"
    r"|https?://[^/\s@:]+:[^/\s@]+@|[A-Za-z0-9+/]{280,}", re.I)


def inspect(name, data):
    if name in ART:
        return None if hashlib.sha256(data).hexdigest() == ART[name] else "unreviewed artwork"
    if name not in ROOT_TEXT and not CODE.fullmatch(name):
        return "unexpected file"
    if len(data) > 512_000 or b"\0" in data:
        return "large or binary content"
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        return "invalid text"
    if PRIVATE.search(text):
        return "possible private data"
    if name == "LICENSE" and not all(x in text for x in ("MIT License", "Copyright", "AS IS")):
        return "check license notice"
    return None


def files():
    if (ROOT / ".git").exists():
        def git(*args):
            return subprocess.check_output(["git", *args], cwd=ROOT)
        for entry in git("ls-files", "--stage", "-z").split(b"\0"):
            if not entry:
                continue
            info, path = entry.split(b"\t", 1)
            mode, blob, stage = info.split()
            if mode not in {b"100644", b"100755"} or stage != b"0":
                raise SystemExit("Release checks require ordinary files without merge conflicts.")
            if int(git("cat-file", "-s", blob)) > 2_000_000:
                raise SystemExit("Review oversized file: " + os.fsdecode(path))
            yield os.fsdecode(path), git("cat-file", "blob", blob)
    else:
        for folder, dirs, names in os.walk(ROOT):
            for d in dirs.copy():
                if (Path(folder) / d).is_symlink():
                    raise SystemExit("Check linked directory: " + d)
                if d in {".build", ".swiftpm", "__pycache__"}:
                    dirs.remove(d)
            for name in names:
                path = Path(folder) / name
                if path.is_symlink() or not path.is_file() or path.stat().st_size > 2_000_000:
                    raise SystemExit("Check linked or oversized file: " + name)
                if name != ".DS_Store":
                    yield path.relative_to(ROOT).as_posix(), path.read_bytes()


if __name__ == "__main__":
    for name, data in [("scene.nds", b"x"), ("voice.wav", b"x"), ("examples/feed.py", b"\0"),
                       ("docs/ferry.gif", b"changed"), ("docs/test.md", b"sk-" + b"q" * 35),
                       ("docs/test.md", b"/Users/" + b"example/private"), ("clip.json", b"{}")]:
        if not inspect(name, data):
            sys.exit("A sample private file passed the check.")
    seen, failures = set(), []
    for name, data in files():
        seen.add(name)
        issue = inspect(name, data)
        if issue:
            failures.append(f"{name} ({issue})")
    for name in sorted((ROOT_TEXT | set(ART)) - seen):
        failures.append(f"{name} (missing)")
    if failures:
        sys.exit("Review these release files before sharing:\n" + "\n".join(failures))
    print(f"Reviewed {len(seen)} files, including {len(ART)} approved images and the license.")
