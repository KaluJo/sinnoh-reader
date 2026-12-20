"""Build a private list of possible next lines for one game, entirely offline.

Pair any game with NAME.scenes.json, NAME.dialogue.txt or NAME.dialogue.tsv.
Use the game's filename without its last extension for NAME. In a text file,
put one bubble on each line and a blank line between scenes. In a table,
name the columns "scene" and "text". JSON takes a list of lists of lines.

For GB, GBC, GBA and DS files, read the title or game code where available.
DS files can also supply ordinary named .txt or .tsv dialogue. Two specific
Platinum editions can use an existing Reader v2 export. The tool never runs
game code or decodes protected data. Other systems use the filename alone.
"""
import argparse
import csv
import hashlib
import io
import json
import os
from pathlib import Path
import re
import stat
import struct
import sys
import tempfile
import time


MAX_BYTES = 40_000_000
WRITER = "sinnoh-studio-index-1"
# The first three code characters identify the game across editions.
# Main series IDs: https://github.com/mamesj/fulldex/blob/v1.9.1/README.md
DS_GAMES = {"ADA": "Diamond", "APA": "Pearl", "CPU": "Platinum", "IPK": "HeartGold",
            "IPG": "SoulSilver", "IRB": "Black", "IRA": "White", "IRE": "Black 2", "IRD": "White 2",
            "C2S": "Explorers of Sky"}
GBA_GAMES = {"AXV": "Ruby", "AXP": "Sapphire", "BPE": "Emerald", "BPR": "FireRed", "BPG": "LeafGreen"}
GBC_GAMES = {"AAU": "Gold", "AAX": "Silver", "BYT": "Crystal"}
GB_TITLES = {"POKEMON RED": "Red", "POKEMON BLUE": "Blue", "POKEMON GREEN": "Green",
             "POKEMON YELLOW": "Yellow", "POKEMON_GLD": "Gold", "POKEMON_SLV": "Silver",
             "PM_CRYSTAL": "Crystal", "POKEMON GOLD": "Gold", "POKEMON SILVER": "Silver"}
GBA_TITLES = {"POKEMON RUBY": "Ruby", "POKEMON SAPP": "Sapphire", "POKEMON EMER": "Emerald",
              "POKEMON FIRE": "FireRed", "POKEMON LEAF": "LeafGreen"}
LANGUAGES = {"D": "de", "E": "en", "O": "en", "P": "en", "U": "en", "F": "fr",
             "I": "it", "S": "es", "J": "ja", "K": "ko"}
LANGUAGE_MARKERS = {"de": ("deutsch", "german", "de"), "en": ("english", "en"),
                    "ja": ("japanese", "ja"), "ko": ("korean", "ko"),
                    "fr": ("french", "fr"), "es": ("spanish", "es"), "it": ("italian", "it")}
HEADER_OFFSETS = {".nds": 0, ".gba": 0xA0, ".gb": 0x134, ".gbc": 0x134}
CONTROL = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")
SECRET = re.compile(
    r"(?i)(?:-----BEGIN [^\r\n]*PRIVATE KEY|\b(?:sk-|ghp_|github_pat_|AKIA|AIza)[A-Za-z0-9_-]{15,}"
    r"|\bbearer\s+\S{12,}|(?:api[-_ ]?key|password|access[-_ ]?token|client[-_ ]?secret)[\"']?\s*[:=])"
)


def regular(path):
    info = path.lstat()
    if not stat.S_ISREG(info.st_mode):
        raise ValueError("Choose a regular file directly. Links and special files are unsupported.")
    return info


def open_input(path):
    regular(path)
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    if not stat.S_ISREG(os.fstat(fd).st_mode):
        os.close(fd)
        raise ValueError("Choose a regular file.")
    return os.fdopen(fd, "rb")


def load_data(path):
    with open_input(path) as file:
        raw = file.read(MAX_BYTES + 1)
    if len(raw) > MAX_BYTES:
        raise ValueError("The dialogue file exceeds 40 MB.")
    return raw


def identify(game, language):
    if SECRET.search(game.name) or CONTROL.search(game.name) or "\n" in game.name or "\r" in game.name:
        raise ValueError("Choose a game with an ordinary filename.")
    regular(game)
    words = re.findall("[a-z0-9]+", game.stem.lower())
    suffix = game.suffix.lower()
    code, title = "", None
    if suffix in HEADER_OFFSETS:
        # Title fields: https://gbdev.io/pandocs/The_Cartridge_Header.html
        # https://problemkaputt.de/gbatek.htm#gbacartridgeheader
        with open_input(game) as file:
            file.seek(HEADER_OFFSETS[suffix])
            header = file.read(16)
        if len(header) != 16:
            raise ValueError("The cartridge header is incomplete.")
        if suffix in {".gb", ".gbc"}:
            color = bool(header[15] & 0x80)
            if color and re.fullmatch(b"[A-Z0-9]{4}", header[11:15]):
                code = header[11:15].decode("ascii")
            name = header[:11 if code else (15 if color else 16)].split(b"\0")[0].strip()
            title = GBC_GAMES.get(code[:3]) or GB_TITLES.get(name.decode("ascii", "replace"))
        else:
            if re.fullmatch(b"[A-Z0-9]{4}", header[12:16]):
                code = header[12:16].decode("ascii")
            if suffix == ".nds":
                title = DS_GAMES.get(code[:3])
            else:
                name = header[:12].split(b"\0")[0].strip().decode("ascii", "replace")
                title = GBA_GAMES.get(code[:3]) or GBA_TITLES.get(name)
        if not title:
            tokens = " " + " ".join(words) + " "
            choices = list(DS_GAMES.values()) if suffix == ".nds" else (
                list(GBA_GAMES.values()) if suffix == ".gba" else list(GB_TITLES.values()))
            title = next((candidate for candidate in sorted(choices, key=len, reverse=True)
                          if f" {candidate.lower()} " in tokens), None)
            if suffix == ".nds" and "platin" in words:
                title = "Platinum"
    # Fan translations often retain the header of the original edition.
    if not language:
        language = next((lang for lang, markers in LANGUAGE_MARKERS.items()
                         if any(word in markers for word in words)), LANGUAGES.get(code[-1:], ""))
    return code, title or game.stem, language


def reader_matches(game, language, source):
    # Reader v2 contains two specific editions and no per-file checksum. Both
    # share the same US header. Never attach this export to stock Platinum, a
    # later revision or an arbitrary renamed game based on a partial ID alone.
    edition = {"de": "Following Platinum - Deutsch.nds", "en": "Following Renegade Platinum.nds"}
    if edition.get(language) != game.name or regular(game).st_size != 128 * 1024 * 1024:
        return False
    with open_input(game) as file:
        header = file.read(32)
    return (header[:18] == b"POKEMON PL\0\0CPUE01" and header[30] == 0
            and regular(game).st_mtime_ns <= regular(source).st_mtime_ns)


def find_source(game, script, title, language):
    if script is not None:
        if script.suffix.lower() not in {".txt", ".tsv", ".json"}:
            raise ValueError("Choose a .txt, .tsv or .json dialogue file.")
        regular(script)
        return script
    for suffix in (".scenes.json", ".dialogue.txt", ".dialogue.tsv"):
        candidate = game.with_suffix(suffix)
        if candidate.exists() or candidate.is_symlink():
            regular(candidate)
            return candidate
    reader = Path.home() / "Library/Application Support/Sinnoh Reader/GameScriptIndex.json"
    if (game.suffix.lower() == ".nds" and title == "Platinum"
            and reader.exists() and reader_matches(game, language, reader)):
        return reader
    return None


def check_text(text):
    if SECRET.search(text):
        raise ValueError("A possible credential was found. Supply a dialogue-only file.")
    if CONTROL.search(text):
        raise ValueError("Use an ordinary plain-text dialogue file.")


def decode_text(data):
    if data.startswith((b"\xff\xfe", b"\xfe\xff")):
        encoding = "utf-16"
    elif len(data) >= 4 and data[1::2].count(0) > len(data) // 4:
        encoding = "utf-16-le"
    elif len(data) >= 4 and data[::2].count(0) > len(data) // 4:
        encoding = "utf-16-be"
    else:
        encoding = "utf-8-sig"
    try:
        text = data.decode(encoding)
    except UnicodeError:
        raise ValueError("Use UTF-8 text or a UTF-16 file with a byte-order mark.") from None
    check_text(text)
    return text


def text_scenes(text):
    """One bubble per line. Blank lines separate conversations."""
    scene = []
    for line in text.splitlines():
        if line.strip():
            scene.append(line)
        elif scene:
            yield scene
            scene = []
    if scene:
        yield scene


def table_scenes(text):
    """Optional tab-separated table. A change in the scene column starts a new conversation."""
    rows = csv.reader(io.StringIO(text), delimiter="\t")
    header = [field.strip().lower() for field in next(rows, [])]
    if "text" not in header:
        raise ValueError("A dialogue table needs a text column.")
    column = header.index("text")
    section = header.index("scene") if "scene" in header else None
    previous = None
    group = []
    for row in rows:
        if row and len(row) != len(header):
            raise ValueError("Check the columns in the dialogue table.")
        scene = row[section] if row and section is not None else None
        if group and (scene != previous or not row or not row[column].strip()):
            yield group
            group = []
        if row and row[column].strip():
            group.append(row[column])
        previous = scene
    if group:
        yield group


def ds_files(file):
    """Yield names and offsets for plain NitroFS files without loading the cartridge image."""
    # Layout reference: https://ndspy.readthedocs.io/en/latest/api/rom.html
    total = os.fstat(file.fileno()).st_size

    def block(start, size):
        if not 0 <= start <= total - size or not 0 <= size <= 4_194_304:
            raise ValueError("The DS file table is incomplete or too large.")
        file.seek(start)
        data = file.read(size)
        if len(data) != size:
            raise ValueError("The DS file changed during reading.")
        return data

    if total < 80:
        return
    name_start, name_size, data_start, data_size = struct.unpack("<4I", block(64, 16))
    if not name_size or not data_size:
        return
    names, data = block(name_start, name_size), block(data_start, data_size)
    if len(names) < 8 or len(data) % 8:
        raise ValueError("Invalid DS file table.")
    folders = struct.unpack_from("<H", names, 6)[0]
    if not 1 <= folders <= min(4096, len(names) // 8):
        raise ValueError("Invalid DS folder count.")
    # Each folder table record gives a name-list offset and the first file ID.
    stack = [(0, "")]
    visited = set()
    entries = 0
    while stack:
        folder, prefix = stack.pop()
        if folder in visited or not 0 <= folder < folders or len(prefix) > 1024:
            raise ValueError("Invalid DS directory tree.")
        visited.add(folder)
        position, file_id = struct.unpack_from("<IH", names, 8 * folder)
        if position < 8 * folders:
            raise ValueError("Invalid DS filename table.")
        while position < len(names):
            marker = names[position]
            position += 1
            if not marker:
                break
            entries += 1
            length = marker & 127
            end = position + length
            if entries > 70_000 or not length or end + (2 if marker & 128 else 0) > len(names):
                raise ValueError("Invalid DS filename entry.")
            name = names[position:end].decode("latin-1")
            position = end
            if name in {".", ".."} or "/" in name or "\\" in name or CONTROL.search(name):
                raise ValueError("Invalid DS resource name.")
            if marker & 128:
                child = struct.unpack_from("<H", names, position)[0]
                position += 2
                stack.append((child - 0xF000, prefix + name + "/"))
            else:
                if file_id >= len(data) // 8:
                    raise ValueError("Invalid DS file number.")
                start, stop = struct.unpack_from("<II", data, 8 * file_id)
                if not start <= stop <= total:
                    raise ValueError("The DS file table refers to missing data.")
                file_id += 1
                yield prefix + name, start, stop - start
        else:
            raise ValueError("Incomplete DS filename table.")


def embedded_scenes(game, language):
    # Only named text files. Do not scan raw game bytes for strings or interpret scripts.
    remaining = MAX_BYTES
    with open_input(game) as file:
        for name, start, size in ds_files(file):
            lower = name.lower()
            if not lower.endswith((".txt", ".tsv")) or not re.search(
                    r"(?:^|[/_.-])(?:dialog(?:ue)?s?|texts?|messages?|scripts?|scenes?|story|chat)(?:$|[/_.0-9-])", lower):
                continue
            tags = set(re.findall("[a-z]+", lower))
            marked = {code for code, names in LANGUAGE_MARKERS.items() if tags.intersection(names)}
            if language and marked and language not in marked:
                continue
            remaining -= size
            if remaining < 0:
                raise ValueError("Plain dialogue exceeds 40 MB. Choose a smaller --script export.")
            file.seek(start)
            text = decode_text(file.read(size))
            if lower.endswith(".tsv"):
                yield from table_scenes(text)
            else:
                yield from text_scenes(text)


def reader_scenes(rows):
    """Keep consecutive pages of one message. A gap or unresolved name ends the scene."""
    scene = []
    previous = None
    for row in rows:
        if not (isinstance(row, list) and len(row) >= 4 and isinstance(row[3], str)
                and all(type(n) is int and n >= 0 for n in row[:3])):
            raise ValueError("This Reader export contains an invalid page.")
        bank, message, page, line = row[:4]
        contiguous = previous == (bank, message, page - 1)
        # Standalone menus and unknown placeholders are unsafe guesses for the next line.
        usable = bool(line.strip()) and "\ue000" not in line and "\ue001" not in line
        if scene and (not contiguous or not usable):
            yield scene
            scene = []
        if usable:
            scene.append(re.sub(r"-[ \t]*\n[ \t]*", "-", line))
        previous = (bank, message, page)
    if scene:
        yield scene


def read_script(script, game, code, title, language):
    text = decode_text(load_data(script))
    if script.suffix.lower() == ".txt":
        return "plain-text", text_scenes(text)
    if script.suffix.lower() == ".tsv":
        return "dialogue-table", table_scenes(text)
    try:
        data = json.loads(text)
    except (ValueError, RecursionError):
        raise ValueError("The dialogue JSON is incomplete or invalid.") from None
    if isinstance(data, list):
        return "provided-scenes", data
    if (not isinstance(data, dict) or data.get("game", game.name) != game.name
            or data.get("gameCode", code) != code):
        raise ValueError("Choose dialogue matching the selected game.")
    if data.get("version") == 2 and title == "Platinum":
        section = {"de": "german", "en": "english"}.get(language)
        if reader_matches(game, language, script) and section and isinstance(data.get(section), list):
            return "reader-export-" + language, reader_scenes(data[section])
        raise ValueError("Choose a matching English or German Reader export.")
    if data.get("version", 1) != 1 or not isinstance(data.get("scenes"), list):
        raise ValueError("Use a list of scenes, each containing a list of dialogue lines.")
    return "provided-scenes", data["scenes"]


def clean_scenes(groups):
    scenes = []
    total = 0
    for group in groups:
        if not isinstance(group, list):
            raise ValueError("Each scene must be a list of lines.")
        scene = []
        for line in group:
            if not isinstance(line, str):
                raise ValueError("Each dialogue line must be text.")
            check_text(line)
            line = " ".join(line.split())
            if len(line) > 2_000:
                raise ValueError("Split long lines into bubbles of 2,000 characters or fewer.")
            if line:
                scene.append(line)
        if len(scene) > 1:
            total += len(scene)
            if total > 250_000:
                raise ValueError("Choose at most 250,000 dialogue lines.")
            scenes.append(scene)
    if not scenes:
        raise ValueError("No consecutive plain dialogue found. Supply --script with at least two lines in one scene.")
    return scenes


def revision(paths, language):
    fields = [WRITER, "message-pages-v3", language]
    for item in paths:
        info = regular(item)
        fields.append([item.name, info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns, info.st_ctime_ns])
    return hashlib.sha256(json.dumps(fields).encode()).hexdigest()


def build(game, output, script=None, language=None):
    code, title, language = identify(game, language)
    source = find_source(game, script, title, language)
    inputs = [game] + ([source] if source else [])
    signature = revision(inputs, language)
    if output.suffix.lower() != ".json" or output.is_symlink():
        raise ValueError("Use a new .json file for the private index.")
    if output.exists():
        if any(output.samefile(item) for item in inputs):
            raise ValueError("Choose a different file for the index.")
        try:
            existing = json.loads(load_data(output))
        except (ValueError, RecursionError):
            raise ValueError("Choose a new output file. The current file is not a readable index.") from None
        if not isinstance(existing, dict) or existing.get("writer") != WRITER:
            raise ValueError("Choose a new output file to avoid replacing unrelated data.")
        if existing.get("revision") == signature and existing.get("game") == game.name:
            return False
    if source:
        if source.samefile(game):
            raise ValueError("Choose a separate dialogue file.")
        source_type, groups = read_script(source, game, code, title, language)
    elif game.suffix.lower() == ".nds":
        source_type, groups = "embedded-plain-text", embedded_scenes(game, language)
    else:
        raise ValueError("Pair this game with a .scenes.json or .dialogue.txt file, or choose --script.")
    scenes = clean_scenes(groups)
    result = {"version": 1, "game": game.name, "source": source_type, "gameCode": code,
              "title": title, "language": language, "writer": WRITER, "revision": signature, "scenes": scenes}
    payload = json.dumps(result, ensure_ascii=False, separators=(",", ":")).encode()
    if len(payload) > MAX_BYTES:
        raise ValueError("Index exceeds 40 MB. Use a smaller set of scenes.")
    output.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    with tempfile.NamedTemporaryFile(dir=output.parent, delete=False) as temp:
        try:
            temp.write(payload)
            temp.close()
            if signature != revision(inputs, language):
                raise ValueError("The source changed while reading it. Run the command again.")
            os.replace(temp.name, output)
        finally:
            Path(temp.name).unlink(missing_ok=True)
    print(f"Indexed {title} ({code or 'file name'}, {language or 'undetermined'}). "
          f"{len(scenes):,} scenes, {sum(map(len, scenes)):,} lines from {source_type}.", flush=True)
    return True


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("game", type=Path, help="Your game file on this computer")
    parser.add_argument("--output", type=Path, required=True, help="Private .json index for this game")
    parser.add_argument("--script", type=Path, help="A .txt conversation list, .tsv table or .json scene export")
    parser.add_argument("--language", choices=sorted(set(LANGUAGES.values())), help="Override the game language")
    parser.add_argument("--watch", action="store_true", help="Check the game and text every two seconds")
    args = parser.parse_args()
    last_error = None
    try:
        while True:
            try:
                changed = build(args.game, args.output, args.script, args.language)
                if not changed and not args.watch:
                    print("Index is current.")
                last_error = None
            except (ValueError, OSError, csv.Error) as error:
                message = error.strerror if isinstance(error, OSError) else str(error)
                if not args.watch:
                    parser.error(message)
                if message != last_error:
                    print(f"Waiting for an updated file. {message}", file=sys.stderr, flush=True)
                last_error = message
            if not args.watch:
                break
            time.sleep(2)
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
