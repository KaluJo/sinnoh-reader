"""Publish one original practice line at a time to Sinnoh Studio."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import uuid


DEFAULT = Path.home() / "Library/Application Support/Sinnoh Studio/Dialogue.json"
WRITER = "sinnoh-studio-example"
MAX_BYTES = 65_536
DEMO = (
    ("Scout", "Wait! Did you hear that whistle?", {
        "ja": "待って！今の笛の音、聞こえた？",
        "ko": "잠깐! 방금 휘파람 소리 들었어?",
        "de": "Warte! Hast du den Pfiff gehört?",
        "gsw": "Wart! Häsch de Pfiff ghört?",
        "sv": "Vänta! Hörde du visslingen?",
    }),
    ("Ferry pilot", "The little boat leaves at sunset.", {
        "ja": "小さな船は日が沈むころに出ますよ。",
        "ko": "작은 배는 해 질 때 출발해요.",
        "de": "Das kleine Boot legt bei Sonnenuntergang ab.",
        "gsw": "S chliine Boot fahrt ab, wänn d Sunne undergaht.",
        "sv": "Den lilla båten går vid solnedgången.",
    }),
    ("Scout", "Pia, can you read the map?", {
        "ja": "ピア、地図は読める？",
        "ko": "피아, 지도 볼 줄 알아?",
        "de": "Pia, kannst du die Karte lesen?",
        "gsw": "Pia, chasch d Charte läse?",
        "sv": "Pia, kan du läsa kartan?",
    }),
    ("Pia", "We can take the shortcut through the orchard.", {
        "ja": "果樹園を抜ければ近道だよ。",
        "ko": "과수원을 가로질러 가면 더 빨라.",
        "de": "Wir können durch den Obstgarten abkürzen.",
        "gsw": "Mir chönd dur de Obstgarte abchürze.",
        "sv": "Vi kan ta genvägen genom fruktträdgården.",
    }),
)


def publish(output, text, speaker="", names=(), battle=False, translations=None):
    """Replace a snapshot in one step so the reader always sees valid JSON."""
    text = " ".join(text.split())
    if len(text) > 2_000:
        raise ValueError("Split the dialogue into lines of up to 2,000 characters.")
    if len(speaker) > 80 or len(names) > 32 or any(len(name) > 80 for name in names):
        raise ValueError("Use up to 32 names and up to 80 characters per name or speaker.")
    translations = translations or {}
    if any(not 1 <= len(code) <= 32 or len(line) > 2_000 for code, line in translations.items()):
        raise ValueError("Use short language codes and up to 2,000 characters per translation.")
    event = {
        "version": 1,
        "writer": WRITER,
        "id": uuid.uuid4().hex,
        "active": bool(text),
        "speaker": speaker,
        "text": text,
        "names": list(names),
        "battle": battle,
        "translations": translations,
    }
    data = json.dumps(event, ensure_ascii=False).encode("utf-8")
    if len(data) > MAX_BYTES:
        raise ValueError("The dialogue file exceeds 64 KB.")
    output.parent.mkdir(parents=True, exist_ok=True)
    if output.is_symlink():
        raise ValueError("Choose a file directly instead of using a link.")
    if output.exists():
        if not output.is_file() or output.stat().st_size > MAX_BYTES:
            raise ValueError("Choose a new file for this example.")
        previous = json.loads(output.read_bytes())
        if not isinstance(previous, dict) or previous.get("writer") != WRITER:
            raise ValueError("This file belongs to another program. Choose a new --output path.")
    with tempfile.NamedTemporaryFile(dir=output.parent, delete=False) as temp:
        try:
            temp.write(data)
            temp.close()
            os.replace(temp.name, output)
        finally:
            Path(temp.name).unlink(missing_ok=True)


def clipboard_text():
    # Bound the read even if the clipboard contains a large copied document.
    with subprocess.Popen(["/usr/bin/pbpaste", "-Prefer", "txt"], stdout=subprocess.PIPE) as process:
        data = process.stdout.read(MAX_BYTES + 1)
        if len(data) > MAX_BYTES:
            process.terminate()
            return ""
        if process.wait() != 0:
            raise ValueError("macOS could not read the clipboard.")
    return data.decode("utf-8", errors="replace").strip()


def watch_clipboard(output, send):
    if sys.platform != "darwin" or not sys.stdin.isatty():
        raise ValueError("Start clipboard mode in a Mac terminal.")
    print("This will read new text you copy in any app and write it to the selected file.")
    print("If you enable online services, Studio can send that text to your chosen providers.")
    print("Copy only dialogue while this runs. Press Control-C to stop and clear the file.")
    if input("Type YES to start: ").strip() != "YES":
        return
    previous = clipboard_text()
    publish(output, "")
    print("Listening for new text. Press Control-C to stop.", flush=True)
    try:
        while True:
            time.sleep(0.5)
            text = clipboard_text()
            if text == previous:
                continue
            previous = text
            if len(text) > 2_000:
                print("Skipped a long clipboard entry.", file=sys.stderr)
            elif text:
                send(text)
    finally:
        publish(output, "")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--demo", action="store_true", help="Advance through a short scene with Return.")
    mode.add_argument("--text", help="Publish one line.")
    mode.add_argument("--stdin", action="store_true", help="Publish each incoming line as it arrives.")
    mode.add_argument("--watch-clipboard", action="store_true", help="Opt in to following new copied text on macOS.")
    mode.add_argument("--clear", action="store_true", help="Mark the current bubble as closed.")
    parser.add_argument("--output", type=Path, default=DEFAULT, help="Destination file for this example.")
    parser.add_argument("--speaker", default="", help="Name to display above the dialogue.")
    parser.add_argument("--name", action="append", default=[], help="An optional name in the line. Repeat as needed.")
    parser.add_argument("--battle", action="store_true", help="Mark this line as battle dialogue.")
    parser.add_argument("--translation", action="append", default=[], metavar="LANG=LINE",
                        help="Include a translation with --text, for example 'ja=こんにちは！'. Repeat as needed.")
    args = parser.parse_args()
    if args.translation and args.text is None:
        parser.error("--translation goes with --text.")
    translations = {}
    for entry in args.translation:
        code, _, line = entry.partition("=")
        if not code.strip() or not line.strip():
            parser.error("Give each translation a language code and a line, for example 'de=Hallo!'.")
        translations[code.strip()] = line.strip()
    output = args.output.expanduser().absolute()
    print(f"Dialogue file: {output}", flush=True)

    def send(text):
        publish(output, text, args.speaker, args.name, args.battle, translations)

    try:
        if args.demo:
            for index, (speaker, text, localized) in enumerate(DEMO):
                if index:
                    input("Press Return for the next line. ")
                names = ["Pia", "ピア", "피아"] if "Pia" in text else []
                publish(output, text, speaker, names, translations=localized)
                print(f"{speaker}: {text}", flush=True)
        elif args.watch_clipboard:
            watch_clipboard(output, send)
        elif args.stdin:
            for line in sys.stdin:
                send(line)
        elif args.clear:
            publish(output, "")
        else:
            send(args.text)
    except (OSError, ValueError) as error:
        parser.error(str(error))
    except (EOFError, KeyboardInterrupt):
        print()


if __name__ == "__main__":
    main()
