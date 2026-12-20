"""Run with python3 -I -B Tests/index_game_test.py. All inputs are synthetic."""
import contextlib
import io
import json
import os
from pathlib import Path
import stat
import struct
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "examples"))
import index_game as index


def cartridge(path, code=b"IRBO", files=()):
    """Synthetic DS header and one directory of plain text fixtures."""
    header = bytearray(512)
    header[12:16] = code
    names = struct.pack("<IHH", 8, 0, 1)
    for name, _ in files:
        names += bytes([len(name)]) + name.encode("ascii")
    names += b"\0"
    start = len(header) + len(names)
    offset = start + 8 * len(files)
    entries = bytearray()
    payload = bytearray()
    for _, data in files:
        entries.extend(struct.pack("<II", offset, offset + len(data)))
        offset += len(data)
        payload.extend(data)
    struct.pack_into("<4I", header, 64, len(header), len(names), start, len(entries))
    path.write_bytes(header + names + entries + payload)


class GameIndex(unittest.TestCase):
    def setUp(self):
        workspace = tempfile.TemporaryDirectory()
        self.addCleanup(workspace.cleanup)
        self.home = Path(workspace.name)
        self.game = self.home / "Travel.nds"
        self.output = self.home / "private" / "cache.json"
        self.reader = self.home / "Library/Application Support/Sinnoh Reader/GameScriptIndex.json"
        self.reader.parent.mkdir(parents=True)
        home = patch.object(Path, "home", return_value=self.home)
        home.start()
        self.addCleanup(home.stop)
        cartridge(self.game)

    def build(self, **kwargs):
        with contextlib.redirect_stdout(io.StringIO()):
            return index.build(self.game, self.output, **kwargs)

    def result(self):
        return json.loads(self.output.read_bytes())

    def test_header_and_filename(self):
        for code, title, lang in [(b"ADAF", "Diamond", "fr"), (b"APAS", "Pearl", "es"),
                                   (b"IPKJ", "HeartGold", "ja"), (b"IPGD", "SoulSilver", "de"),
                                   (b"IRBO", "Black", "en"), (b"IRAJ", "White", "ja"),
                                   (b"IREK", "Black 2", "ko"), (b"IRDD", "White 2", "de")]:
            cartridge(self.game, code)
            self.assertEqual(index.identify(self.game, None), (code.decode(), title, lang))
        self.game = self.home / "White 2 Deutsch.nds"
        cartridge(self.game, b"\0" * 4)
        self.assertEqual(index.identify(self.game, None), ("", "White 2", "de"))
        self.assertEqual(index.identify(self.game, "fr")[-1], "fr")

    def test_seven_game_profiles(self):
        # An unrelated filename makes sure the four-byte game code is enough.
        for extension, code, title, language in [
                (".nds", "IRBJ", "Black", "ja"),
                (".nds", "IPGE", "SoulSilver", "en"),
                (".nds", "IRAJ", "White", "ja"),
                (".nds", "CPUJ", "Platinum", "ja"),
                (".gba", "BPRE", "FireRed", "en"),
                (".gba", "BPEE", "Emerald", "en"),
                (".nds", "C2SE", "Explorers of Sky", "en")]:
            with self.subTest(game=title):
                self.game = self.home / ("Travel" + extension)
                offset = 0xac if extension == ".gba" else 0x0c
                self.game.write_bytes(bytes(offset) + code.encode("ascii"))
                self.game.with_suffix(".dialogue.txt").write_text("Ready?\nLet's go.")
                self.assertTrue(self.build())
                result = self.result()
                self.assertEqual((result["gameCode"], result["title"], result["language"]),
                                 (code, title, language))

    def test_earlier_cartridge_titles(self):
        script = self.home / "lines.txt"
        script.write_text("First.\nSecond.")
        for suffix, header, title, language in [
                (".gb", b"POKEMON RED", "Red", ""),
                (".gbc", b"POKEMON YELLOW\0\x80", "Yellow", ""),
                (".gbc", b"POKEMON_GLDAAUD\x80", "Gold", "de"),
                (".gbc", b"POKEMON_SLVAAXJ\x80", "Silver", "ja"),
                (".gbc", b"PM_CRYSTAL\0BYTE\xc0", "Crystal", "en"),
                (".gba", b" " * 12 + b"AXVE", "Ruby", "en"),
                (".gba", b" " * 12 + b"AXPJ", "Sapphire", "ja"),
                (".gba", b" " * 12 + b"BPEF", "Emerald", "fr"),
                (".gba", b" " * 12 + b"BPRD", "FireRed", "de"),
                (".gba", b" " * 12 + b"BPGI", "LeafGreen", "it")]:
            with self.subTest(title=title):
                self.game = self.home / ("Travel" + suffix)
                self.game.write_bytes(bytes(0xa0 if suffix == ".gba" else 0x134) + header.ljust(16, b"\0"))
                self.build(script=script)
                result = self.result()
                self.assertEqual((result["title"], result["language"]), (title, language))

    def test_arbitrary_files_are_never_opened(self):
        for suffix in (".iso", ".xci", ".3ds", ".other", ""):
            with self.subTest(suffix=suffix):
                self.game = self.home / ("Ferry" + suffix)
                self.game.write_bytes(b"unread")
                other = self.game.with_suffix(".dialogue.txt")
                other.unlink(missing_ok=True)
                with self.assertRaises(ValueError):
                    self.build()
                other.write_text("At the pier.\nAt the ferry.")
                original = index.open_input

                def guard(path):
                    self.assertNotEqual(path, self.game)
                    return original(path)

                with patch.object(index, "open_input", guard):
                    self.assertTrue(self.build())
                self.assertEqual(self.result()["game"], self.game.name)
                self.assertEqual(self.result()["title"], "Ferry")
                self.assertEqual(self.result()["source"], "plain-text")

    def test_plain_resources(self):
        cartridge(self.game, files=[
            ("dialogue.en.txt", "Hi!\n Ready?\n\nSee you.\nBye!".encode("utf-8-sig")),
            ("dialogue.de.txt", b"Other language.\nSkip this."),
            ("notes.txt", b"Unrelated.\nDo not include me."),
            ("story.tsv", "scene\ttext\na\tOne.\na\tTwo.\nb\tThree.\nb\tFour.".encode("utf-16")),
            ("script.bin", b"\x00\x01")])
        self.assertTrue(self.build())
        result = self.result()
        self.assertEqual(result["source"], "embedded-plain-text")
        self.assertEqual(result["scenes"], [["Hi!", "Ready?"], ["See you.", "Bye!"],
                                           ["One.", "Two."], ["Three.", "Four."]])
        self.assertNotIn(str(self.home), self.output.read_text())
        self.assertEqual(stat.S_IMODE(self.output.stat().st_mode), 0o600)

    def test_named_sidecars_and_refresh(self):
        script = self.game.with_suffix(".dialogue.txt")
        script.write_bytes("One\nTwo\n\nSingle".encode("utf-16-le"))
        self.assertTrue(self.build())
        stamp = self.output.stat().st_mtime_ns
        self.assertFalse(self.build())
        self.assertEqual(stamp, self.output.stat().st_mtime_ns)
        self.assertEqual(self.result()["scenes"], [["One", "Two"]])
        script.write_bytes("Now\nNext".encode("utf-16-be"))
        self.assertTrue(self.build())
        self.assertEqual(self.result()["scenes"], [["Now", "Next"]])
        cartridge(self.game, b"IRAO")
        self.assertTrue(self.build())
        self.assertEqual(self.result()["title"], "White")
        self.game.with_suffix(".scenes.json").write_text(json.dumps(
            {"version": 1, "game": self.game.name, "scenes": [["第一", "第二"]]}))
        self.assertTrue(self.build())
        self.assertEqual(self.result()["scenes"], [["第一", "第二"]])
        self.assertTrue(self.build(script=script))
        self.assertEqual(self.result()["scenes"], [["Now", "Next"]])

    def test_reader_boundaries_and_identity(self):
        self.game = self.home / "Following Platinum - Deutsch.nds"
        with self.game.open("wb") as file:
            file.write(b"POKEMON PL\0\0CPUE01")
            file.truncate(128 * 1024 * 1024)
        self.reader.write_text(json.dumps({"version": 2, "german": [
            [0, 4, 0, "One"], [0, 4, 1, "Two"], [0, 5, 0, "Three"],
            [0, 5, 1, "\ue0001\ue001"], [0, 5, 2, "Four"], [0, 5, 3, "Five"],
            [0, 5, 5, "Six"], [2, 5, 0, "Seven"], [2, 5, 1, "Eight"]
        ], "english": [[1, 0, 0, "Other"], [1, 0, 1, "Edition"]]}))
        self.assertTrue(self.build())
        self.assertEqual(self.result()["source"], "reader-export-de")
        self.assertEqual(self.result()["scenes"], [["One", "Two"], ["Four", "Five"], ["Seven", "Eight"]])
        original_stamp = self.reader.stat().st_mtime_ns
        os.utime(self.game, ns=(original_stamp, original_stamp + 2_000_000_000))
        with self.assertRaises(ValueError):
            self.build(script=self.reader)
        for offset, value in [(30, b"\1"), (12, b"CPUD"), (0, b"UNKNOWN")]:
            with self.game.open("r+b") as file:
                file.write(b"POKEMON PL\0\0CPUE01".ljust(32, b"\0"))
                file.seek(offset)
                file.write(value)
            self.reader.touch()
            with self.assertRaises(ValueError):
                self.build(script=self.reader)
        self.game = self.home / "Platinum.nds"
        cartridge(self.game, b"CPUE")
        with self.assertRaises(ValueError):
            self.build()

    def test_unsafe_inputs_preserve_last_success(self):
        script = self.home / "scene.json"
        script.write_text('[["First","Second"]]')
        self.build(script=script)
        previous = self.output.read_bytes()
        for bad in ["", "[]", "[1]", '{"game":"different.nds","scenes":[["First","Second"]]}',
                    '[["Hi","password=example"]]', '[["Hey","api_key=example"]]',
                    json.dumps([["Hey", "z" * 2001]]), json.dumps([["A", "B", None]])]:
            script.write_text(bad)
            with self.assertRaises(ValueError):
                self.build(script=script)
            self.assertEqual(self.output.read_bytes(), previous)
        script.write_text('[["One","Two"]]')
        linked = self.home / "linked.json"
        linked.symlink_to(script)
        with self.assertRaises(ValueError):
            self.build(script=linked)
        with self.assertRaises(ValueError):
            index.build(self.game, linked, script)
        linked_game = self.home / "linked.nds"
        linked_game.symlink_to(self.game)
        with self.assertRaises(ValueError):
            index.build(linked_game, self.output, script)
        with self.assertRaises(ValueError):
            index.build(self.game, script, script)
        unrelated = self.home / "keep.json"
        unrelated.write_text("{}")
        with self.assertRaises(ValueError):
            index.build(self.game, unrelated, script)
        self.assertEqual(unrelated.read_text(), "{}")

    def test_invalid_file_table_and_limits(self):
        cartridge(self.game, files=[("dialogue.txt", b"Now\nNext")])
        with patch.object(index, "MAX_BYTES", 32), self.assertRaises(ValueError):
            self.build()
        self.assertFalse(self.output.exists())
        with self.game.open("r+b") as file:
            file.seek(64)
            file.write(struct.pack("<I", 500_000))
        with self.assertRaises(ValueError):
            self.build()
        self.assertFalse(self.output.exists())

    def test_watch_retries_when_text_arrives(self):
        changes = iter([0, 1, 2])

        def wait(seconds):
            self.assertEqual(seconds, 2)
            turn = next(changes)
            if turn == 2:
                raise KeyboardInterrupt()
            self.game.with_suffix(".dialogue.txt").write_text(f"First\nNext {turn}")

        with patch.object(index.time, "sleep", wait), patch.object(
                sys, "argv", ["index_game.py", str(self.game), "--output", str(self.output), "--watch"]
        ), contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            index.main()
        self.assertEqual(self.result()["scenes"], [["First", "Next 1"]])


if __name__ == "__main__":
    unittest.main()
