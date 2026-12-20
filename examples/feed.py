"""Publish one original practice line at a time to Sinnoh Studio."""

import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time
import unicodedata
import uuid


DEFAULT = Path.home() / "Library/Application Support/Sinnoh Studio/Dialogue.json"
WRITER = "sinnoh-studio-example"
MAX_BYTES = 65_536
# Keep this in step with StudioInputPrivacy. This catches common accidents,
# not every password. Clipboard approval is required even when it passes.
SENSITIVE = re.compile(
    r"-----BEGIN [^\r\n]*PRIVATE KEY|(?<![a-z0-9])(?:sk[-_]|gh[pousr]_|github_pat_|AKIA|ASIA|AIza|xox[baprs]-|hf_)[A-Za-z0-9_-]{12,}"
    r"|\bbearer\s+\S{12,}|://[^/\s:@]+:[^/\s@]+@"
    r"|(?:api[-_ ]?key|password|passwd|token|client[-_ ]?secret|authorization|(?:secret|private|subscription)[-_ ]?key)[\"']?\s*[:=]"
    r"|\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}"
    r"|[a-f0-9]{32,}|(?<![a-z0-9_-])(?=[a-z0-9_-]*[0-9])[a-z0-9_-]{40,}(?![a-z0-9_-])",
    re.IGNORECASE | re.ASCII,
)


def looks_private(text):
    clean = unicodedata.normalize("NFKC", text)
    return SENSITIVE.search(re.sub(r"[\u200b-\u200f\u2060\ufeff]", "", clean)) is not None


# Phrase positions track meaning, even where the words change places.
DEMO = (
    ("Scout", {
        "de": ("Warte! Hast du den Pfiff gehört?", ["Warte", "Hast du", "den Pfiff", "gehört"]),
        "en": ("Wait! Did you hear that whistle?", ["Wait", "Did you", "that whistle", "hear"]),
        "gsw": ("Wart! Häsch de Pfiff ghört?", ["Wart", "Häsch", "de Pfiff", "ghört"]),
        "sv": ("Vänta! Hörde du visslingen?", ["Vänta", "du", "visslingen", "Hörde"]),
        "ja": ("待って！今の笛の音、聞こえた？", ["待って", "", "今の笛の音", "聞こえた"]),
        "zh-Hans": ("等等！你听到刚才那声汽笛了吗？", ["等等", "你", "刚才那声汽笛", "听到"]),
        "zh-Hant": ("等等！你聽到剛才那聲汽笛了嗎？", ["等等", "你", "剛才那聲汽笛", "聽到"]),
        "ko": ("잠깐! 방금 휘파람 소리 들었어?", ["잠깐", "", "방금 휘파람 소리", "들었어"]),
    }),
    ("Ferry pilot", {
        "de": ("Das kleine Boot fährt bei Sonnenuntergang.", ["Das kleine Boot", "fährt", "bei Sonnenuntergang"]),
        "en": ("The little boat leaves at sunset.", ["The little boat", "leaves", "at sunset"]),
        "gsw": ("S chliine Boot fahrt, wänn d Sunne undergaht.", ["S chliine Boot", "fahrt", "wänn d Sunne undergaht"]),
        "sv": ("Den lilla båten går vid solnedgången.", ["Den lilla båten", "går", "vid solnedgången"]),
        "ja": ("小さな船は日が沈むころに出ますよ。", ["小さな船は", "出ますよ", "日が沈むころに"]),
        "zh-Hans": ("小船太阳下山时出发。", ["小船", "出发", "太阳下山时"]),
        "zh-Hant": ("小船太陽下山時出發。", ["小船", "出發", "太陽下山時"]),
        "ko": ("작은 배는 해 질 때 출발해요.", ["작은 배는", "출발해요", "해 질 때"]),
    }),
    ("Scout", {
        "de": ("Pia, kannst du die Karte lesen?", ["Pia", "kannst du", "die Karte", "lesen"]),
        "en": ("Pia, can you read the map?", ["Pia", "can you", "the map", "read"]),
        "gsw": ("Pia, chasch d Charte läse?", ["Pia", "chasch", "d Charte", "läse"]),
        "sv": ("Pia, kan du läsa kartan?", ["Pia", "kan du", "kartan", "läsa"]),
        "ja": ("ピア、地図は読める？", ["ピア", "", "地図は", "読める"]),
        "zh-Hans": ("皮娅，你会看地图吗？", ["皮娅", "你会", "地图", "看"]),
        "zh-Hant": ("皮婭，你會看地圖嗎？", ["皮婭", "你會", "地圖", "看"]),
        "ko": ("피아, 지도 볼 줄 알아?", ["피아", "줄 알아", "지도", "볼"]),
    }),
    ("Pia", {
        "de": ("Wir können durch den Obstgarten abkürzen.", ["Wir können", "durch den Obstgarten", "abkürzen"]),
        "en": ("We can take the shortcut through the orchard.", ["We can", "through the orchard", "take the shortcut"]),
        "gsw": ("Mir chönd dur de Obstgarte abchürze.", ["Mir chönd", "dur de Obstgarte", "abchürze"]),
        "sv": ("Vi kan ta genvägen genom fruktträdgården.", ["Vi kan", "genom fruktträdgården", "ta genvägen"]),
        "ja": ("果樹園を抜ければ近道だよ。", ["", "果樹園を抜ければ", "近道だよ"]),
        "zh-Hans": ("我们可以穿过果园抄近路。", ["我们可以", "穿过果园", "抄近路"]),
        "zh-Hant": ("我們可以穿過果園抄近路。", ["我們可以", "穿過果園", "抄近路"]),
        "ko": ("과수원을 가로질러 가면 더 빨라.", ["", "과수원을 가로질러 가면", "더 빨라"]),
    }),
)


def publish(output, text, speaker="", names=(), battle=False, translations=None, phrases=None, game=""):
    """Replace a snapshot in one step so the reader always sees valid JSON."""
    text = " ".join(text.split())
    if len(game.encode()) > 1024 or not (game or " ").isprintable():
        raise ValueError("Give the game a short name on one line.")
    if len(text) > 2_000:
        raise ValueError("Split the dialogue into lines of up to 2,000 characters.")
    if len(speaker) > 80 or len(names) > 32 or any(len(name) > 80 for name in names):
        raise ValueError("Use up to 32 names and up to 80 characters per name or speaker.")
    translations = translations or {}
    if any(looks_private(value) for value in (text, speaker, game, *names, *translations, *translations.values())):
        raise ValueError("Skipped a possible password or service key. Use dialogue only.")
    if any(not 1 <= len(code) <= 32 or len(line) > 2_000 for code, line in translations.items()):
        raise ValueError("Use short language codes and up to 2,000 characters per translation.")
    phrases = phrases or {}
    groups = len(next(iter(phrases.values()), []))
    for code, parts in phrases.items():
        sentence = translations.get(code, text)
        if not 1 <= len(code) <= 32 or not isinstance(parts, list) or len(parts) != groups or groups > 6:
            raise ValueError("Match up to six phrases and keep the same number of slots in each language.")
        if any(not isinstance(p, str) or (p and (not p.strip() or p not in sentence)) for p in parts):
            raise ValueError(f"Use exact text for each {code} phrase or an empty string for a missing phrase.")
    event = {
        "version": 1,
        "writer": WRITER,
        "game": game,
        "id": uuid.uuid4().hex,
        "active": bool(text),
        "speaker": speaker,
        "text": text,
        "names": list(names),
        "battle": battle,
        "translations": translations,
        "phrases": phrases,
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
    print("This checks new text you copy in any app. It asks before sharing each copy with Studio.")
    print("Studio may send approved text to your online services. Copy only dialogue.")
    print("Press Control-C to stop and clear the dialogue file.")
    if input("Type YES to start: ").strip() != "YES":
        return
    previous = clipboard_text()
    publish(output, "")
    print("Waiting for your next copy. Copied text stays hidden here.", flush=True)
    try:
        while True:
            time.sleep(0.5)
            text = clipboard_text()
            if text == previous:
                continue
            previous = text
            publish(output, "")
            if len(text) > 2_000:
                print("Skipped a long clipboard entry.", file=sys.stderr)
            elif looks_private(text):
                print("Skipped a possible password or service key.", file=sys.stderr)
            elif text:
                choice = input(f"Share the last copy ({len(text)} characters)? Type SEND or press Return to skip. ")
                if choice.strip() == "SEND":
                    if clipboard_text() == text:
                        send(text)
                    else:
                        print("Skipped. The clipboard changed while you were deciding.")
    finally:
        publish(output, "")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--demo", action="store_true", help="Advance through a short scene with Return.")
    parser.add_argument("--demo-source", choices=tuple(DEMO[0][1]), default="en",
                        help="Original language for the demo. Defaults to English.")
    parser.add_argument("--interval", type=float, help="Seconds between demo lines. Leave out to use Return.")
    mode.add_argument("--text", help="Publish one line.")
    mode.add_argument("--stdin", action="store_true", help="Publish each incoming line as it arrives.")
    mode.add_argument("--watch-clipboard", action="store_true", help="Approve each new copy in Terminal on macOS.")
    mode.add_argument("--clear", action="store_true", help="Mark the current bubble as closed.")
    parser.add_argument("--output", type=Path, default=DEFAULT, help="Destination file for this example.")
    parser.add_argument("--game", default="", help="Game filename for matching scenes, such as Ferry.nds.")
    parser.add_argument("--speaker", default="", help="Name to display above the dialogue.")
    parser.add_argument("--name", action="append", default=[], help="An optional name in the line. Repeat as needed.")
    parser.add_argument("--battle", action="store_true", help="Mark this line as battle dialogue.")
    parser.add_argument("--translation", action="append", default=[], metavar="LANG=LINE",
                        help="Include a translation with --text, for example 'ja=こんにちは！'. Repeat as needed.")
    args = parser.parse_args()
    if args.interval is not None and (not args.demo or not 0.1 <= args.interval <= 3_600):
        parser.error("Use --interval with --demo and choose 0.1 to 3,600 seconds.")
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
        publish(output, text, args.speaker, args.name, args.battle, translations, game=args.game)

    try:
        if args.demo:
            for index, (speaker, lines) in enumerate(DEMO):
                if index:
                    if args.interval is None:
                        input("Press Return for the next line. ")
                    else:
                        time.sleep(args.interval)
                text = lines[args.demo_source][0]
                localized = {code: line for code, (line, _) in lines.items() if code != args.demo_source}
                phrases = {code: parts for code, (_, parts) in lines.items()}
                names = ["Pia", "ピア", "皮娅", "皮婭", "피아"] if "Pia" in lines["en"][0] else []
                publish(output, text, speaker, names, translations=localized, phrases=phrases, game=args.game)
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
